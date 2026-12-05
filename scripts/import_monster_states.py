#!/usr/bin/env python3
"""Import Sunbreak rage/phase hitzones from kuroyonhon and eligibility from MHRice.

Keep source snapshots and hashes. Do not infer an independent form from enrage.
"""
from pathlib import Path
from html.parser import HTMLParser
from urllib.request import urlopen
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import argparse, hashlib, json, re, sqlite3

GROUP_NAMES = {'肉質': '通常形态', '怒り': '通常形态', '怒り時': '通常形态', '通常時怒り': '通常形态',
    '起床時': '清醒', '睡眠(初期)時': '初始睡眠', '帯電状態': '带电', '怒り(帯電状態)': '带电',
    '帯電状態(最初の状態)': '带电（初始形态）', '解除時': '解除带电', '氷纏い': '冰衣', '怒り氷纏い': '冰衣',
    '水やられ': '水异常', '怒り水やられ': '水异常', '泡纏い中': '泡泡包裹', '水やられ泡纏い中': '水异常＋泡泡包裹',
    'ガード時': '防御', 'チャージ中': '蓄力', '透明時': '隐形', '覚醒後': '觉醒',
    '一極鬼火状態/二極鬼火状態': '单极／双极鬼火', '血氣烈昂状態': '血气烈昂', '血氣蝕烈状態': '血气蚀烈'}
TRANSLATIONS = {'劫炎状態': '劫炎', '闘気硬化': '斗气硬化', '血氣活性': '血气活性', '鬼火纏い': '鬼火缠绕',
    '二極鬼火状態': '双极鬼火', '粉纏い': '粉尘缠绕', '泥纏い時': '泥附着', '破壊後': '破坏后',
    '纏い時': '缠绕时', '帯電': '带电', '発電器官': '发电器官', '風袋': '风袋', '赤熱': '赤热',
    '溶熱': '熔热', '繭状態': '茧化', '膨張時': '膨胀', '龍気纏い': '龙气缠绕', '糸あり': '有丝', '糸なし': '无丝',
    '段階': '阶段', '前脚': '前肢', '後脚': '后肢', '尻尾': '尾巴', '先端': '尖', '先': '尖', '根本': '根部',
    '背中': '背部', '翼脚': '翼足', '翼腕': '翼臂', '腕刃': '臂刃', '刃翼': '刃翼', '髪ヒレ': '头鳍',
    '背ビレ': '背鳍', 'ヒレ': '鳍', 'ヤド': '背壳', '大岩玉': '大岩球', '泥玉': '泥球', '脚': '腿',
    '頭': '头部', '首': '颈部', '胴': '躯干', '腹': '腹部', '胸': '胸部', '尻': '臀部', '腕': '臂',
    '傘': '伞', '触覚': '触角', '壺': '壶', '氷塊': '冰块', 'チャージ中': '蓄力中', '回転中': '旋转中', 'と': '与', 'の': ''}


def translate(text):
    # One pass avoids translating newly inserted Chinese a second time.
    pattern = '|'.join(re.escape(k) for k in sorted(TRANSLATIONS, key=len, reverse=True))
    return re.sub(pattern, lambda m: TRANSLATIONS[m[0]], text).replace('（', '(').replace('）', ')')


def normalize(monster):
    groups = monster.pop('groups'); has_rage = any('怒り' in g['name'] for g in groups)
    forms = []
    for i, group in enumerate(groups):
        title = group['name']; assert title in GROUP_NAMES, title
        state = ('enraged' if '怒り' in title else 'normal') if has_rage else None
        # Independent transformations can coexist with ordinary rage.
        if monster['id'] == 92 and title.startswith('血氣'): state = None
        if monster['id'] == 77 and title == 'チャージ中': state = 'enraged'
        key = GROUP_NAMES[title]
        if title in ('肉質', '怒り', '怒り時', '通常時怒り', '起床時', '帯電状態(最初の状態)'): key = 'base'
        zones = []
        for row in group['rows']:
            source_name = row[0].replace('（', '(').replace('）', ')')
            base = source_name.split('(')[0].replace('破壊後', '')
            zone = dict(zip(['cut', 'impact', 'shot', 'fire', 'water', 'thunder', 'ice', 'dragon'], map(float, row[1:])))
            zone.update(key=base + '|' + source_name, name=translate(source_name))
            zones.append(zone)
        assert zones and len({z['key'] for z in zones}) == len(zones), (monster['name'], title)
        forms.append({'id': str(i), 'key': key, 'name': GROUP_NAMES[title], 'sourceName': title, 'state': state, 'zones': zones})
    monster['forms'] = forms
    return monster


class Tables(HTMLParser):
    def __init__(self):
        super().__init__(); self.tables = []; self.table = None; self.row = None; self.cell = None
    def handle_starttag(self, tag, attrs):
        if tag == 'table': self.table = {'attrs': dict(attrs), 'rows': []}
        if tag == 'tr': self.row = []
        if tag in ('td', 'th'): self.cell = []
        if tag == 'br' and self.cell is not None: self.cell.append(' ')
    def handle_data(self, text):
        if self.cell is not None: self.cell.append(text)
    def handle_endtag(self, tag):
        if tag in ('td', 'th') and self.cell is not None:
            if self.row is not None: self.row.append(' '.join(''.join(self.cell).split()))
            self.cell = None
        if tag == 'tr' and self.row is not None:
            if self.table is not None: self.table['rows'].append(self.row)
            self.row = None
        if tag == 'table' and self.table is not None:
            self.tables.append(self.table); self.table = None


def fetch(url, path):
    if not path.exists(): path.write_bytes(urlopen(url, timeout=40).read())
    return path.read_text()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--cache', type=Path, default=Path('extra/evidence/game-sources/monster-states'))
    parser.add_argument('--output', type=Path, default=Path('Resources/Imported'))
    args = parser.parse_args(); args.cache.mkdir(parents=True, exist_ok=True)
    index = fetch('https://kuroyonhon.com/mhrisesb/monster.php', args.cache / 'kuro-index.html')
    # Only large monsters precede the small-monster heading in the source index.
    index = index.split('小型')[0]
    links = re.findall(r'href="\./monster/(\d+)\.php"[^>]*>([^<]+)</a>', index)
    rice = fetch('https://mhrise.mhrice.info/monster.html', args.cache / 'rice-index.html')
    rice_links = {}
    for item in re.findall(r'<li\b.*?</li>', rice, re.S):
        link = re.search(r'href="(monster/\d+_\d+\.html)"', item)
        name = re.search(r'lang="ja"><span>([^<]+)</span>', item)
        if link and name: rice_links[name[1]] = 'https://mhrise.mhrice.info/' + link[1]
    db = sqlite3.connect(args.output / 'mhrs.sqlite')
    names = {r[1]: (r[0], r[2]) for r in db.execute('SELECT Mon_ID,Mon_Name_3,Mon_Name_1 FROM ID_Mon_Name WHERE Mon_ID>0')}
    def read(item):
        source_id, jp = item
        url = f'https://kuroyonhon.com/mhrisesb/monster/{source_id}.php'
        html = fetch(url, args.cache / f'kuro-{source_id}.html')
        tables = Tables(); tables.feed(html)
        rage = [t['rows'][1][2] for t in tables.tables if t['rows'] and t['rows'][0] == ['値', '時間', '防御補正']]
        assert len(rage) == 1, (jp, rage)
        groups = []; group = None
        for table in tables.tables:
            if table['attrs'].get('class') != 'niku': continue
            for row in table['rows']:
                if len(row) == 1:
                    group = {'name': row[0], 'rows': []}; groups.append(group)
                elif len(row) >= 9 and row[0] != '部位':
                    assert group is not None
                    group['rows'].append(row[:9])
        rice_url = rice_links[jp]
        rice_html = fetch(rice_url, args.cache / f'rice-{rice_url.rsplit("/", 1)[1]}')
        rice_text = ' '.join(re.sub('<[^>]*>', ' ', rice_html).split())
        rice_rage = re.search(r'Defense\s*\(enraged\)\s*x([\d.]+)', rice_text)
        assert rice_rage and float(rice_rage[1]) == float(rage[0]), (jp, rage, rice_rage)
        afflicted = 'Appear as afflicted at' in rice_html and 'Afflicted stats' in rice_html
        assert jp in names, jp
        return {'id': names[jp][0], 'name': names[jp][1], 'japanese': jp, 'source': url,
                'eligibilitySource': rice_url, 'enragedMultiplier': float(rage[0]),
                'canAfflict': afflicted, 'groups': groups}
    with ThreadPoolExecutor(max_workers=4) as pool: monsters = list(pool.map(read, links))
    (args.cache / 'parsed.json').write_text(json.dumps(monsters, ensure_ascii=False, indent=2) + '\n')
    output = [normalize(m) for m in monsters]
    assert len(output) == 78 and len({m['id'] for m in output}) == 78
    path = args.output / 'sunbreak-monster-states.json'
    path.write_text(json.dumps(output, ensure_ascii=False, separators=(',', ':')) + '\n')
    provenance = {'retrieved': datetime.now(timezone.utc).isoformat(),
        'rules': 'Enraged defense verified against both sources. Afflicted uses rage once. Independent forms remain explicit.',
        'sha256': hashlib.sha256(path.read_bytes()).hexdigest(),
        'sources': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(args.cache.glob('*.html'))}}
    (args.output / 'monster-states-provenance.json').write_text(json.dumps(provenance, ensure_ascii=False, indent=2) + '\n')
    print('Imported:', len(output), 'afflicted:', sum(m['canAfflict'] for m in output),
          'forms:', sum(len(m['forms']) for m in output), 'zones:', sum(len(f['zones']) for m in output for f in m['forms']))


if __name__ == '__main__': main()
