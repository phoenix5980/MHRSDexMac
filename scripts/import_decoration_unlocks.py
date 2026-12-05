#!/usr/bin/env python3
"""Import Sunbreak decoration unlock facts without changing the original Dex DB.

Uses only Python's standard library. Source HTML and the reconciliation report stay
in the evidence cache; the app receives stable Dex IDs and factual requirements.
"""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path
from urllib.request import Request, urlopen
import argparse
import hashlib
import json
import re
import sqlite3
import unicodedata

FORUM = 'https://forum.gamer.com.tw/C.php?bsn=5786&snA=167497'
RICE = 'https://mhrise.mhrice.info/'


class Node:
    def __init__(self, tag='', attrs=(), parent=None):
        self.tag, self.attrs, self.parent = tag, dict(attrs), parent
        self.children = []

    def text(self):
        return ''.join(c.text() if isinstance(c, Node) else c for c in self.children)

    def all(self, tag):
        return [c for x in self.children if isinstance(x, Node)
                for c in ([x] if x.tag == tag else []) + x.all(tag)]

    def cells(self):
        return [c for c in self.children if isinstance(c, Node) and c.tag in ('td', 'th')]

    def language(self, lang):
        return next((n.text().strip() for n in self.all('span') if n.attrs.get('lang') == lang), '')


class Document(HTMLParser):
    def __init__(self, html):
        super().__init__()
        self.root = self.current = Node()
        self.feed(html)

    def handle_starttag(self, tag, attrs):
        node = Node(tag, attrs, self.current)
        self.current.children.append(node)
        if tag not in ('area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input',
                       'link', 'meta', 'param', 'source', 'track', 'wbr'):
            self.current = node
        elif tag == 'br':
            self.current.children.append('\n')

    def handle_endtag(self, tag):
        parent = self.current
        while parent.parent and parent.tag != tag:
            parent = parent.parent
        if parent.parent:
            self.current = parent.parent

    def handle_data(self, data):
        self.current.children.append(data)


def normalize(value):
    return re.sub(r'\s+', '', unicodedata.normalize('NFKC', value))


def fetch(url, path):
    if not path.exists():
        request = Request(url, headers={'User-Agent': 'Mozilla/5.0'})
        path.write_bytes(urlopen(request, timeout=45).read())
    return Document(path.read_text()).root


def expanded_rows(table):
    """Resolve both kinds of merged cells; never carry a requirement past its span."""
    pending = {}
    for tr in table.all('tr'):
        row = {column: cell for column, (_, cell) in pending.items()}
        pending = {column: (remaining - 1, cell) for column, (remaining, cell) in pending.items()
                   if remaining > 1}
        column = 0
        for cell in tr.cells():
            while column in row:
                column += 1
            for _ in range(int(cell.attrs.get('colspan', 1))):
                row[column] = cell
                span = int(cell.attrs.get('rowspan', 1))
                if span > 1:
                    pending[column] = (span - 1, cell)
                column += 1
        yield [row[i] for i in sorted(row)]


def forum_rows(root):
    result = []
    for table in root.all('table'):
        rows = list(expanded_rows(table))
        if not any(len(row) == 4 and row[0].text().strip() == '裝飾品' for row in rows):
            continue
        rampage = '百龍飾品' in rows[0][0].text()
        for row in rows:
            if len(row) != 4 or not re.search(r'【[1-4]】', row[0].text()):
                continue
            result.append(dict(category='rampageDecorations' if rampage else 'decorations',
                               name=row[0].text().strip(), condition=row[3].text().strip()))
    return result


def rice_rows(root, url):
    result = []
    for section in root.all('section'):
        if section.attrs.get('id') != 's-decoration':
            continue
        for table in section.all('table'):
            for tr in table.all('tr'):
                cells = tr.cells()
                if not cells or cells[0].tag == 'th':
                    continue
                # Armor and rampage skills have different skill-level columns.
                headings = [n.text() for n in table.all('th')]
                data = dict(zip(headings, cells))
                name = data['Name'].language('zh-TW')
                if not name:
                    continue
                keys = []
                for li in data['Material'].all('li'):
                    if any(n.text() == 'Key' for n in li.all('span')):
                        keys.append(dict(name=li.language('ja'), chinese=li.language('zh-CN')))
                result.append(dict(name=name, japanese=data['Name'].language('ja'),
                                   gate=data['Unlock at'].text().strip(),
                                   monster=data['Key Monster'].language('ja'),
                                   monsterChinese=data['Key Monster'].language('zh-CN'),
                                   keys=keys, source=url))
    return result


def reference(category, identifier):
    return dict(category=category, id=identifier)


def requirement(kind, text, target=None, note=None):
    return dict(kind=kind, text=text, target=target, note=note)


def compile_unlocks(db, records, primary, drops):
    names = {}
    for category, prefix in [('decorations', 'Dco'), ('rampageDecorations', 'RampDco')]:
        for identifier, name in db.execute(f'SELECT N.{prefix}_ID,N.{prefix}_Name_2 FROM '
                                          f'ID_{prefix}_Name N JOIN DB_{prefix} D USING({prefix}_ID) '
                                          f'WHERE D.Valid=1 AND N.{prefix}_ID>0'):
            key = (category, normalize(name))
            assert key not in names, key
            names[key] = identifier
    forum = {(r['category'], normalize(r['name'])): r for r in records}
    assert len(forum) == len(records) == len(names) == 278
    assert forum.keys() == names.keys(), (forum.keys() - names.keys(), names.keys() - forum.keys())
    rice = {normalize(r['name']): r for r in primary}
    assert len(rice) == len(primary) == 278
    assert {key[1] for key in names} == rice.keys()
    monsters = {normalize(r[1]): r[0] for r in db.execute('SELECT Mon_ID,Mon_Name_3 FROM ID_Mon_Name WHERE Mon_ID>0')}
    monster_names = dict(db.execute('SELECT Mon_ID,Mon_Name_1 FROM ID_Mon_Name'))
    items = {normalize(r[1]): r[0] for r in db.execute('SELECT Itm_ID,Itm_Name_3 FROM ID_Itm_Name WHERE Itm_ID>0')}
    quests = dict(db.execute('SELECT Qst_ID,Qst_Name_1 FROM ID_Qst_Name'))
    # Quest titles are taken from the same localization as the app, not translated guesses.
    gates = {
        'Hub 4★': ('解锁集会所★4（上位）', 99),
        'Hub 5★': ('解锁集会所★5', 116),
        'Hub 6★': ('解锁集会所★6', 132),
        'Hub 7★': ('解锁集会所★7', 149),
        'Check:HRUnlock': ('解放 HR 上限', 150),
    }
    # These are access routes, NOT extra mandatory personal-rank unlock conditions.
    routes = {
        87: '主线流程：HR20 紧急任务「远古幻影」。',
        85: '主线流程：HR30 紧急任务讨伐钢龙。',
        89: '主线流程：HR40 紧急任务「炎国之王」。',
        101: '主线流程：完成集会所★7紧急任务「雷神」。',
        88: '自行开放常规任务需要 MR110；也可通过可参加的联机或怪异讨究任务取得素材。',
        86: '自行开放常规任务需要 MR120；也可通过可参加的联机或怪异讨究任务取得素材。',
        90: '自行开放常规任务需要 MR140；也可通过可参加的联机或怪异讨究任务取得素材。',
        104: '自行开放常规任务需要 MR160；也可通过可参加的联机或怪异讨究任务取得素材。',
        94: '自行开放常规任务需要 MR180；也可通过可参加的联机或怪异讨究任务取得素材。',
    }
    differences = {
        ('decorations', normalize('鐵壁珠Ⅱ【3】')): '配方开放按解包记录的 M★2 显示；参考帖写作完成 M★4 棘龙任务，二者有差异。',
        ('decorations', normalize('破龍珠Ⅱ【2】')): '解包记录要求 M★2；参考帖归在抵达埃尔迦德的一组，本条采用解包条件。',
        ('decorations', normalize('研磨珠【1】')): '关键怪物按解包记录为雌火龙；参考帖写作火龙。',
        ('decorations', normalize('背擊珠【2】')): '关键素材按解包标记为怪异化的凶锐牙；参考帖写作怪异化凶翼。',
    }
    result = []
    for key, identifier in sorted(names.items(), key=lambda pair: (pair[0][0], pair[1])):
        category, _ = key
        row, guide = rice[key[1]], forum[key]
        requirements, notes = [], []
        gate = row['gate']
        if gate in gates:
            title, quest_id = gates[gate]
            requirements.append(requirement('progression', title + '：完成紧急任务',
                                            reference('quests', quest_id)))
        elif gate.startswith('Quest:風神'):
            requirements.append(requirement('progression', '完成集会所★6的百龙夜行紧急任务', reference('quests', 133)))
        elif gate.startswith('MR '):
            level = int(re.fullmatch(r'MR (\d)★', gate)[1])
            text = '进入曙光，抵达埃尔迦德并开放大师位 M★1' if level == 1 else f'解锁大师位 M★{level} 任务'
            requirements.append(requirement('progression', text))
        else:
            assert gate == 'None', gate
        if row['monster']:
            monster = monsters[normalize(row['monster'])]
            condition = guide['condition']
            master = category == 'rampageDecorations' or any(marker in condition for marker in ('MR10', '破傀玉', '集會所M★'))
            if category == 'rampageDecorations':
                text = '取得该怪物的大师位素材'
            else:
                text = '狩猎大师位怪物' if master else '狩猎上位怪物'
            note = routes.get(monster)
            if master and monster in (85, 87, 89, 101):
                note = '需要大师位素材，上位素材不能代替。'
            if 'MR10' in condition and '破傀玉' not in condition:
                note = '主线通常在 MR10 后开放对应更新任务；需完成相应前置紧急任务。'
            if monster == 106:
                note = 'MR10 更新紧急任务「' + quests[558] + '」。'
            if monster == 92:
                note = 'MR10 后推进更新紧急任务，讨伐原初形态爵银龙。'
            requirements.append(requirement('monster', text, reference('monsters', monster), note))
        for material in row['keys']:
            item = items[normalize(material['name'])]
            eligible = [d for d in drops if d['itemID'] == item and d['kind'] == 'investigation']
            note = None
            if eligible:
                minimum = min(d['minLevel'] for d in eligible)
                names_at_minimum = sorted({monster_names[d['monsterID']] for d in eligible if d['minLevel'] == minimum})
                note = f'讨究素材获取：任务 Lv.{minimum} 起，' + '、'.join(names_at_minimum) + '。完整等级区间及其他获取方式见素材详情；这里的等级是任务等级。'
            elif item == 2805:
                note = '常规获取进度：大师位 M★3 起的任务报酬。配方触发条件为取得金刚原珠。'
            elif item == 2806:
                note = '推进大师位剧情至「黑中之白」后，可从后续高星大师位任务取得。配方触发条件为取得明王原珠。'
            requirements.append(requirement('material', '首次取得关键素材', reference('items', item), note))
        # This research flag is not exposed in MHRice's decoration table.
        extra_sources = []
        if category == 'rampageDecorations' and identifier == 29:
            assert not requirements and '111' in guide['condition']
            requirements.append(requirement('research', '怪异研究等级达到 Lv.111',
                                            note='指猎人的研究等级，不是参加一场 Lv.111 的讨究任务。'))
            extra_sources.append(dict(title='GameWith · 劫血龙珠解锁', url='https://gamewith.jp/mhrize/article/show/376388'))
        # The guide identifies the Apex material route. Keep it as a route note;
        # MHRice marks the monster, rather than the entire recipe, as the unlock key.
        if row['monsterChinese'] in ('霸主・火龙', '霸主・泡狐龙'):
            notes.append('可通过对应霸主的百龙夜行或可参加的单体／活动任务狩猎并取得素材；不要求只走百龙夜行。')
        if key in differences:
            notes.append(differences[key])
        assert requirements, key
        result.append(dict(entry=reference(category, identifier), requirements=requirements, notes=notes,
                           sources=[dict(title='MHRice · 解包解锁条件', url=row['source']),
                                    dict(title='巴哈姆特 · 全装饰品解锁参考', url=FORUM)] + extra_sources))
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--cache', type=Path, default=Path('extra/evidence/game-sources/decoration-unlocks'))
    parser.add_argument('--output', type=Path, default=Path('Resources/Imported'))
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect((args.output / 'mhrs.sqlite').resolve().as_uri() + '?mode=ro', uri=True)
    records = forum_rows(fetch(FORUM, args.cache / 'bahamut.html'))
    (args.cache / 'forum-rows.json').write_text(json.dumps(records, ensure_ascii=False, indent=2) + '\n')
    index = fetch(RICE + 'skill.html', args.cache / 'mhrice-skills.html')
    rampage_href = next(n.attrs['href'] for n in index.all('a') if 'go to rampage skill' in n.text())
    rampage = fetch(RICE + rampage_href, args.cache / 'mhrice-rampage.html')
    links = sorted({n.attrs['href'] for tree in (index, rampage) for li in tree.all('li')
                    if 'deco' in li.attrs.get('data-filter', '') for n in li.all('a')
                    if re.match(r'(?:skill|hyakuryu_skill)/[^/]+\.html$', n.attrs.get('href', ''))})

    def read(link):
        url = RICE + link
        return rice_rows(fetch(url, args.cache / (link.replace('/', '-') + '.html')), url)

    with ThreadPoolExecutor(max_workers=6) as pool:
        primary = [row for rows in pool.map(read, links) for row in rows]
    (args.cache / 'rice-rows.json').write_text(json.dumps(primary, ensure_ascii=False, indent=2) + '\n')
    research_source = fetch('https://gamewith.jp/mhrize/article/show/376388', args.cache / 'gamewith-bloodening.html')
    assert '傀異研究レベル111に到達' in normalize(research_source.text())
    drops = json.loads((args.output / 'sunbreak-anomaly-materials.json').read_text())
    entries = compile_unlocks(db, records, primary, drops)
    output = args.output / 'sunbreak-decoration-unlocks.json'
    output.write_text(json.dumps(dict(schemaVersion=1, entries=entries), ensure_ascii=False, indent=2) + '\n')
    sources = [args.cache / 'bahamut.html', args.cache / 'mhrice-skills.html', args.cache / 'mhrice-rampage.html',
               args.cache / 'gamewith-bloodening.html']
    sources += [args.cache / (link.replace('/', '-') + '.html') for link in links]
    proof = dict(importedAt=datetime.now(timezone.utc).isoformat(), sourceVersion='Rise/Sunbreak final 16.0.x',
                 normalCount=sum(e['entry']['category'] == 'decorations' for e in entries),
                 rampageCount=sum(e['entry']['category'] == 'rampageDecorations' for e in entries),
                 outputSHA256=hashlib.sha256(output.read_bytes()).hexdigest(),
                 anomalyDropsSHA256=hashlib.sha256((args.output / 'sunbreak-anomaly-materials.json').read_bytes()).hexdigest(),
                 sourceHashes={f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in sources},
                 policy='Resolve merged forum cells and match all 278 names. Prefer MHRice unlock flags, key monsters and Key-tagged materials; add research Lv111 from Bahamut/GameWith. Task levels come from the existing MHRice anomaly drop snapshot. Do not turn every recipe material into an unlock condition.')
    (args.output / 'decoration-unlocks-provenance.json').write_text(json.dumps(proof, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({k: proof[k] for k in ('normalCount', 'rampageCount', 'outputSHA256')}, ensure_ascii=False))


if __name__ == '__main__':
    main()
