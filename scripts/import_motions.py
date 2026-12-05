#!/usr/bin/env python3
"""Import the factual motion tables for all 14 weapons from kuroyonhon.

Nested explanatory tables must not truncate the surrounding motion table.
Keep source names/values and links; never turn an unrecognised formula into zero.
"""
from pathlib import Path
from html.parser import HTMLParser
from urllib.request import Request, urlopen
from datetime import datetime, timezone
import argparse, hashlib, json, math, re, unicodedata

GAMES = {'sunbreak': 'mhrisesb', 'iceborne': 'mhwib', 'wilds': 'mhwilds'}

# Search aliases only; retain the source name, rather than presenting a guessed
# translation as an official localisation.
ALIASES = {'螺旋斬': '螺旋斩', '鉄蟲斬糸': '铁虫斩丝', '乱舞': '乱舞', '鬼人化': '鬼人化',
           '縦斬り': '纵斩', '溜め斬り': '蓄力斩', '真・溜め斬り': '真蓄力斩', 'なぎ払い': '横扫',
           '斬り上げ': '上捞斩', '二段斬り': '二连斩', '車輪斬り': '回旋斩', '兜割': '登龙',
           '気刃': '气刃', '居合': '居合', '見切り': '看破', '回転': '回旋', '突き': '突刺',
           'ジャストラッシュ': '精准突击', '飛影': '飞影', '昇竜撃': '升龙击', '降竜': '降龙',
           'インパクトクレーター': '天地大冲撞', 'インパクトバースト': '冲击爆裂',
           'アンカーレイジ': '锚泊蓄能', '流転': '流转', 'フルバースト': '全弹发射',
           'フルバレットファイア': '超级全弹发射', '属性解放': '属性解放', '高出力': '高出力',
           '通常弾': '通常弹', '貫通弾': '贯通弹', '散弾': '散弹', '徹甲榴弾': '彻甲榴弹',
           '火炎弾': '火炎弹', '水冷弾': '水冷弹', '電撃弾': '电击弹', '氷結弾': '冰结弹',
           '滅龍弾': '灭龙弹', '剛射': '刚射', '竜の一矢': '龙之一矢', '竜の千々矢': '龙之千矢',
           '鬼人強化': '鬼人强化', '集中': '集中', '傷': '伤口', 'ジャンプ': '跳跃', '斧': '斧', '剣': '剑'}


def element_summary(values):
    if len(set(values)) == 1: return f'×{values[0]:g}'
    if len(values) <= 5: return ' / '.join(f'×{v:g}' for v in values)
    runs = []; start = 0
    for i in range(1, len(values) + 1):
        if i == len(values) or values[i] != values[start]:
            span = str(start + 1) if i == start + 1 else f'{start + 1}–{i}'
            runs.append(f'第 {span} 击 ×{values[start]:g}'); start = i
    return '；'.join(runs)


def normalize(row, index):
    value = unicodedata.normalize('NFKC', row['value']).replace('x', '×').replace('ｘ', '×')
    parts = value.split('・')
    types = row['kind'].split('・')
    reasons = []
    if any(t not in ('切断', '打撃', '弾') for t in types): reasons.append('含固定伤害、炮击、瓶或猎虫，需专用公式。')
    if len(types) not in (1, len(parts)): reasons.append('混合伤害类型尚不能逐击对应。')
    hits = []
    for i, part in enumerate(parts):
        if not re.fullmatch(r'\d+(?:\.\d+)?(?:×\d+(?:\.\d+)?)*', part):
            reasons.append('原表使用专用公式或可变命中参数，不能直接套用普通动作值。'); break
        numbers = [float(v) for v in part.split('×')]
        hits.append({'motionValue': math.prod(numbers), 'elementMultiplier': 0 if row['weaponType'] in (12, 13) else 1,
                     'damageType': {'切断': 0, '打撃': 1, '弾': 2}.get(types[i] if len(types) == len(parts) else types[0], 0),
                     'physicalMultiplier': 1, 'canCrit': True})
    # These are explicitly repeated bullets, not one hit with a multiplied MV.
    if row['name'] == '鉄蟲糸技「機関鉄蟲弾」': hits = [dict(hits[0], motionValue=10) for _ in range(20)]
    if '機関竜弾' in row['name'] or row['name'] == '回復機関': reasons.append('机枪连续命中会逐段变化，需专用连射公式。')
    facts = []
    for line in row['note'].splitlines():
        match = re.fullmatch(r'(?:(\d+)ヒット目の)?(属性補正|斬れ味補正)(?:は)?([\d.]+)倍', line.strip())
        if match:
            position, kind, amount = match.groups(); amount = float(amount)
            indices = [int(position) - 1] if position else range(len(hits))
            for i in indices:
                if i < len(hits): hits[i]['elementMultiplier' if kind == '属性補正' else 'physicalMultiplier'] = amount
            facts.append((f'第 {position} 击' if position else '全段') + ('属性补正' if kind == '属性補正' else '物理斩味额外补正') + f' ×{amount:g}')
    if row['game'] == 'sunbreak' and '鉄蟲斬糸' in row['name'] and ('追撃' in row['name'] or '炸裂' in row['name']):
        for hit in hits: hit['canCrit'] = False
        facts.append('此段不产生会心')
    # Do not guess context-dependent rules hidden in explanatory prose. They
    # remain selectable with their source values, and no misleading total.
    if any(s in row['note'] for s in ('斬れ味補正なし', '斬れ味補正無効', '斬れ味補正が1.05', '斬れ味補正1.05倍で固定', '斬れ味補正（物理属性両方）が無効')):
        reasons.append('此动作有特殊斩味规则，暂仅展示原表数据。')
    if row['weaponType'] == 8 and ('竜杭' in row['name'] or '爆杭' in row['name']): reasons.append('龙杭需炮击等级等专用参数。')
    group = row['group'].replace('モーション一覧', '').strip('（）') or '通常'
    group = group.replace('鬼人強化', '鬼人强化').replace('赤エキス取得時', '红灯').replace('貫通ビン', '贯通瓶').replace('獣', '兽')
    elemental = [hit['elementMultiplier'] for hit in hits]
    element_text = element_summary(elemental) if elemental and not reasons else '\n'.join(f for f in facts if '属性' in f) or '依原表专用公式'
    return {'id': f'{row["game"]}-{row["weaponType"]}-{index}', 'weaponType': row['weaponType'], 'name': row['name'],
            'aliases': ' '.join(v for k, v in ALIASES.items() if k in row['name']), 'group': group, 'source': row['source'],
            'rawMotion': row['value'], 'damageKind': row['kind'], 'elementText': element_text,
            'notes': '；'.join(f for f in facts if '属性补正' not in f), 'unavailable': ' '.join(dict.fromkeys(reasons)) or None, 'hits': hits if not reasons else []}


class MotionTables(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.stack = []; self.tables = []; self.heading = ''; self.in_heading = False

    def handle_starttag(self, tag, attrs):
        if re.fullmatch('h[1-4]', tag): self.in_heading = True; self.heading = ''
        if tag == 'table': self.stack.append({'group': self.heading.strip(), 'rows': [], 'row': None, 'cell': None})
        if not self.stack: return
        t = self.stack[-1]
        if tag == 'tr': t['row'] = []
        if tag in ('td', 'th'): t['cell'] = ''
        if tag == 'br' and t['cell'] is not None: t['cell'] += '\n'

    def handle_data(self, text):
        if self.in_heading: self.heading += text
        if self.stack and self.stack[-1]['cell'] is not None: self.stack[-1]['cell'] += text

    def handle_endtag(self, tag):
        if re.fullmatch('h[1-4]', tag): self.in_heading = False
        if not self.stack: return
        t = self.stack[-1]
        if tag in ('td', 'th') and t['cell'] is not None:
            if t['row'] is not None: t['row'].append(re.sub(r'[ \t\r]+', ' ', t['cell']).strip())
            t['cell'] = None
        if tag == 'tr' and t['row'] is not None: t['rows'].append(t['row']); t['row'] = None
        if tag == 'table':
            self.stack.pop()
            if t['rows'] and t['rows'][0][:4] == ['モーション名', '値', '属性', '補足']: self.tables.append(t)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--cache', type=Path, default=Path('extra/evidence/game-sources/motions'))
    parser.add_argument('--output', type=Path, default=Path('Resources/Imported'))
    args = parser.parse_args(); args.cache.mkdir(parents=True, exist_ok=True); args.output.mkdir(parents=True, exist_ok=True)
    provenance = {'source': 'kuroyonhon motion tables', 'checkedAt': datetime.now(timezone.utc).isoformat(), 'files': []}
    for game, site in GAMES.items():
        motions = []
        for weapon in range(1, 15):
            url = f'https://kuroyonhon.com/{site}/memo/{weapon + (2 if game == "wilds" else 1)}.php'
            path = args.cache / f'{site}-{weapon}.html'
            if not path.exists():
                with urlopen(Request(url, headers={'User-Agent': 'MH-Dex-local-data-import/0.2'}), timeout=45) as response: path.write_bytes(response.read())
            data = path.read_bytes(); tables = MotionTables(); tables.feed(data.decode('utf-8'))
            count = 0
            for table in tables.tables:
                for row in table['rows'][1:]:
                    assert len(row) == 4, (url, row)
                    motions.append({'game': game, 'weaponType': weapon, 'group': table['group'], 'name': row[0], 'value': row[1], 'kind': row[2], 'note': row[3], 'source': url})
                    count += 1
            assert count > 10, (url, count)
            provenance['files'].append({'url': url, 'sha256': hashlib.sha256(data).hexdigest(), 'rows': count})
        # Raw extraction is only a local build-time audit, not bundled prose.
        (args.cache / f'{game}-rows.json').write_text(json.dumps(motions, ensure_ascii=False, indent=2))
        normalized = [normalize(row, i) for i, row in enumerate(motions)]
        (args.output / f'{game}-motions.json').write_text(json.dumps(normalized, ensure_ascii=False, separators=(',', ':')) + '\n')
        print(game, len(motions), 'calculable', sum(not x['unavailable'] for x in normalized), flush=True)
    (args.output / 'motions-provenance.json').write_text(json.dumps(provenance, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__': main()
