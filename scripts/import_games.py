#!/usr/bin/env python3
"""Build offline catalogs from pinned public data snapshots; never execute upstream code.

Usage: python3 scripts/import_games.py --cache /private/tmp/mhdex-research
Original source files and SHA-256 manifests are retained in the cache for auditing.
"""
import argparse
import collections
import csv
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import urllib.request
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[1]
PINS = {
    'world': ('gatheringhallstudios/MHWorldData', 'be7362213d7d1e30b794e3b58d3f87712035658d'),
    'wilds': ('LartTyler/mhdb-wilds-data', 'c50a1eb892f4a1ad9bb35c147801658804be2cc2'),
}
LANGS = ['en', 'zh-Hans', 'zh-Hant', 'ja', 'ko', 'de', 'fr', 'it', 'es']
TYPES = ['great-sword', 'long-sword', 'sword-and-shield', 'dual-blades', 'hammer', 'hunting-horn', 'lance', 'gunlance', 'switch-axe', 'charge-blade', 'insect-glaive', 'light-bowgun', 'heavy-bowgun', 'bow']
PARTS = ['head', 'chest', 'arms', 'waist', 'legs']
ELEMENTS = ['fire', 'water', 'thunder', 'ice', 'dragon', 'poison', 'paralysis', 'sleep', 'blast']
EL_NAMES = ['火', '水', '雷', '冰', '龙', '毒', '麻痹', '睡眠', '爆破']
COLORS = ['red', 'orange', 'yellow', 'green', 'blue', 'white', 'purple']
BLOAT = [4.8, 3.3, 1.4, 1.4, 5.2, 4.2, 2.3, 2.3, 3.5, 3.6, 3.1, 1.3, 1.5, 1.2]

def num(x):
    try: return float(x) if '.' in str(x) else int(x or 0)
    except (ValueError, TypeError): return 0

def encoded(x): return json.dumps(x, ensure_ascii=False, separators=(',', ':'))

def fetch(url): return urllib.request.urlopen(url, timeout=60).read()

def acquire(cache, game):
    repo, sha = PINS[game]
    tree_file = cache / (game + '-tree.json')
    tree = json.loads(tree_file.read_text()) if tree_file.exists() else json.loads(fetch(f'https://api.github.com/repos/{repo}/git/trees/{sha}?recursive=1'))
    assert tree['sha'] == sha, 'Cache belongs to a different snapshot; use a new --cache directory.'
    tree_file.write_text(encoded(tree))
    wanted = [x for x in tree['tree'] if x['type'] == 'blob' and (x['path'] in ['README.md', 'LICENSE'] or (x['path'].startswith('source_data/') and x['path'].endswith(('.csv', '.json'))) or (x['path'].startswith('output/merged/') and x['path'].endswith('.json')))]
    hashes = {}
    for item in wanted:
        path = cache / game / item['path']; path.parent.mkdir(parents=True, exist_ok=True)
        if not path.exists(): path.write_bytes(fetch(f'https://raw.githubusercontent.com/{repo}/{sha}/{item["path"]}'))
        data = path.read_bytes()
        assert hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() == item['sha'], f'Corrupted cached source: {path}'
        hashes[item['path']] = hashlib.sha256(data).hexdigest()
    manifest = {'repository': f'https://github.com/{repo}', 'commit': sha, 'importedAt': datetime.now(timezone.utc).isoformat(), 'sha256': hashes}
    return manifest

class CatalogBuilder:
    def __init__(self): self.rows = {}; self.by_name = collections.defaultdict(dict)
    def add(self, category, ident, names, **fields):
        assert ident > 0 and (category, ident) not in self.rows
        f = {str(k): str(v) for k, v in fields.items()}
        for i, lang in enumerate(LANGS): f['name_' + str(i)] = names.get(lang) or names.get('en') or next(iter(names.values()))
        f['english'] = names.get('en', f['name_0'])
        row = {'fields': f, 'detail': {'stats': [], 'sections': []}, 'hitzones': []}
        self.rows[category, ident] = row; self.by_name[category][f['english']] = ident
        return row
    def section(self, row, title, columns, values):
        if values: row['detail']['sections'].append({'title': title, 'columns': columns, 'rows': values})
    def link(self, category, ident, *cells): return {'cells': ['@name', *map(str, cells)], 'target': {'category': category, 'id': ident}}
    def name(self, category, ident): return self.rows.get((category, ident), {}).get('fields', {}).get('name_1', f'#{ident}')
    def skills(self, row, values):
        row['fields']['Skills'] = encoded(values)
        self.section(row, '装备技能', ['技能', '等级'], [self.link('skills', int(k), f'Lv.{v}') for k, v in values.items()])
    def materials(self, row, values, title='生产与强化素材'):
        self.section(row, title, ['素材', '数量'], [self.link('items', int(k), v) for k, v in values.items() if ('items', int(k)) in self.rows])
    def write(self, game, metadata):
        directory = ROOT / 'Resources/Imported'; directory.mkdir(parents=True, exist_ok=True)
        path = directory / (game + '.sqlite'); temp = path.with_suffix('.sqlite.tmp')
        if temp.exists(): temp.unlink()
        db = sqlite3.connect(temp)
        db.execute('CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL)')
        db.execute('CREATE TABLE entries (category TEXT NOT NULL, id INTEGER NOT NULL, fields TEXT NOT NULL, detail TEXT NOT NULL, hitzones TEXT NOT NULL, PRIMARY KEY(category,id))')
        for key, value in metadata.items(): db.execute('INSERT INTO metadata VALUES (?,?)', (key, str(value)))
        for (category, ident), row in self.rows.items():
            db.execute('INSERT INTO entries VALUES (?,?,?,?,?)', (category, ident, encoded(row['fields']), encoded(row['detail']), encoded(row['hitzones'])))
        db.commit(); assert db.execute('PRAGMA integrity_check').fetchone()[0] == 'ok'; db.close(); temp.replace(path)
        counts = dict(collections.Counter(k[0] for k in self.rows)); print(game, counts, flush=True)
        return counts

def slots(values): return {f'Slot{i+1}': x for i, x in enumerate((list(values) + [0, 0, 0])[:3])}
def sharp(values): return {'SharpValues': encoded(values), 'SharpLevel': max([i for i, x in enumerate(values) if x] or [2])}
def description(row, names):
    for i, lang in enumerate(LANGS): row['fields']['description_' + str(i)] = (names.get(lang) or names.get('en') or '').replace('\r\n', '')

def world(cache):
    c = CatalogBuilder(); base = cache / 'world/source_data'
    def read(file): return list(csv.DictReader((base / file).open(encoding='utf-8-sig')))
    # The upstream Chinese column is Traditional Chinese. Use macOS ICU for the Simplified option.
    all_text = sorted({v for file in base.rglob('*.csv') for r in csv.DictReader(file.open(encoding='utf-8-sig')) for k, v in r.items() if k.endswith('_zh') and v})
    swift = 'import Foundation; let a = try! JSONSerialization.jsonObject(with: FileHandle.standardInput.readDataToEndOfFile()) as! [String]; let b = a.map { $0.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? $0 }; FileHandle.standardOutput.write(try! JSONSerialization.data(withJSONObject: b))'
    simplified = dict(zip(all_text, json.loads(subprocess.check_output(['swift', '-e', swift], input=encoded(all_text).encode()))))
    def localized(r, prefix='name'):
        result = {l: r.get(prefix + '_' + l, '') for l in LANGS}
        result['zh-Hant'] = r.get(prefix + '_zh', '')
        result['zh-Hans'] = simplified.get(result['zh-Hant'], result['zh-Hant'])
        return result
    def translated(file): return {x['name_en']: x for x in read(file)}
    skills = read('skills/skill_base.csv'); skill_ids = {x['name_en']: i+1 for i, x in enumerate(skills)}
    levels = collections.defaultdict(list)
    for x in read('skills/skill_levels.csv'): levels[x['base_name_en']].append(x)
    tr = translated('skills/skill_base_translations.csv')
    for x in skills:
        name = x['name_en']; t = tr.get(name, x); lv = levels[name]
        row = c.add('skills', skill_ids[name], localized(t), MaxLv=max([num(y['level']) for y in lv] or [1]), SkillKind='armor')
        description(row, localized(t, 'description'))
        c.section(row, '技能等级', ['等级', '效果'], [{'cells': [y['level'], localized(y, 'description').get('zh-Hans') or y['description_en']]} for y in lv])
    def skill_values(r): return {skill_ids[r[f'skill{i}_name']]: num(r[f'skill{i}_level']) for i in [1, 2] if r.get(f'skill{i}_name') in skill_ids}
    tr = translated('items/item_base_translations.csv')
    for x in read('items/item_base.csv'):
        row = c.add('items', num(x['id']), localized(tr.get(x['name_en'], x)), Rare=x['rarity'], Max=x['carry_limit'])
        description(row, localized(tr.get(x['name_en'], x), 'description'))
        row['detail']['stats'] = [['售价', x['sell_price']], ['购买价', x['buy_price'] or '—']]
    def materials(r): return {c.by_name['items'][r[f'item{i}_name']]: num(r[f'item{i}_qty']) for i in range(1, 5) if r.get(f'item{i}_name') in c.by_name['items']}
    tr = translated('weapons/weapon_base_translations.csv')
    sharpness = {(x['base_name_en'], x['weapon_type']): x for x in read('weapons/weapon_sharpness.csv')}
    for x in read('weapons/weapon_base.csv'):
        typ = TYPES.index(x['weapon_type']) + 1; element = x['element1'].lower(); attack = num(x['attack'])
        sv = sharpness.get((x['name_en'], x['weapon_type']), {})
        row = c.add('weapons', num(x['id']), localized(tr.get(x['name_en'], x)), Wpn_Type_ID=typ, Rare=x['rarity'], Atk=attack, TrueRaw=round(attack/BLOAT[typ-1], 6), Affinity=num(x['affinity'])/100, Def=num(x['defense']), Element=element, ElementValue=num(x['element1_attack'])/10, ElementHidden=int(x['element_hidden'] == 'TRUE'), **slots(num(x[f'slot_{i}']) for i in [1,2,3]), **sharp([num(sv.get(k)) for k in COLORS]))
        row['detail']['stats'] = [['实际攻击', str(round(attack/BLOAT[typ-1], 2))], ['属性', (EL_NAMES[ELEMENTS.index(element)] if element in ELEMENTS else '无') + ' ' + (x['element1_attack'] or '0') + ('（隐藏）' if x['element_hidden'] == 'TRUE' else '')]]
        panels=[]
        for n in [1,2]:
            e=x[f'element{n}'].lower(); value=num(x[f'element{n}_attack'])
            if e in ELEMENTS and value: panels.append(EL_NAMES[ELEMENTS.index(e)]+' '+str(value)+('（隐藏）' if x['element_hidden']=='TRUE' else ''))
        row['fields']['ElementPanels']=encoded(panels)
        if x.get('skill') in skill_ids: c.skills(row, {skill_ids[x['skill']]: 1})
    for x in read('weapons/weapon_craft.csv'):
        ident = c.by_name['weapons'].get(x['base_name_en'])
        if ident: c.materials(c.rows['weapons', ident], materials(x), '生产素材' if x['type'] == 'Create' else '强化素材')
    for x in read('weapons/weapon_base.csv'):
        prev = c.by_name['weapons'].get(x['previous_en'])
        if prev: c.section(c.rows['weapons', num(x['id'])], '强化来源', ['武器'], [c.link('weapons', prev)])
    armor_sets = read('armors/armorset_base.csv'); armor_info = {}
    bonuses = {x['name_en']: x for x in read('armors/armorset_bonus_base.csv')}
    for x in armor_sets:
        for p in PARTS:
            if x.get(p): armor_info[x[p]] = x
    tr = translated('armors/armor_base_translations.csv')
    armor_skills = {x['base_name_en']: skill_values(x) for x in read('armors/armor_skills_ext.csv')}
    for x in read('armors/armor_base.csv'):
        info = armor_info.get(x['name_en'], {}); part = PARTS.index(x['type']) + 1
        row = c.add('armor', num(x['id']), localized(tr.get(x['name_en'], x)), Rare=x['rarity'], Part=part, MorF={'male':1,'female':2}.get(x['gender'],3), Rank={'LR':1,'HR':2,'MR':3}.get(info.get('rank'),3 if num(x['rarity'])>=9 else 2), Def=x['defense_base'], MaxDef=x['defense_augment_max'] or x['defense_max'], **slots(num(x[f'slot_{i}']) for i in [1,2,3]), **{'Res_'+e.title():num(x['defense_'+e]) for e in ELEMENTS[:5]})
        c.skills(row, armor_skills.get(x['name_en'], {}))
        bonus = bonuses.get(info.get('bonus'), {}); specs = []
        for i in [1,2]:
            if bonus.get(f'skill{i}_name') in skill_ids:
                sid = skill_ids[bonus[f'skill{i}_name']]; pieces = num(bonus[f'skill{i}_required'])
                specs.append({'key': info['bonus'], 'pieces': pieces, 'skill': sid, 'level':1})
        row['fields']['Bonuses'] = encoded(specs)
        c.section(row, '套装效果', ['技能', '所需件数'], [c.link('skills', b['skill'], b['pieces']) for b in specs])
    for x in read('armors/armor_craft_ext.csv'):
        ident = c.by_name['armor'].get(x['base_name_en'])
        if ident: c.materials(c.rows['armor', ident], materials(x))
    for cat, directory, prefix in [('decorations','decorations','decoration'),('charms','charms','charm')]:
        tr = translated(f'{directory}/{prefix}_base_translations.csv')
        for x in read(f'{directory}/{prefix}_base.csv'):
            row = c.add(cat, num(x['id']), localized(tr.get(x['name_en'],x)), Rare=x['rarity'], Slot=num(x.get('slot')), AllowedOn='any')
            c.skills(row, skill_values(x))
            row['fields']['summary'] = ' · '.join(c.name('skills', k) + f' Lv.{v}' for k,v in skill_values(x).items())
    tr = translated('monsters/monster_base_translations.csv')
    for x in read('monsters/monster_base.csv'):
        c.add('monsters', num(x['id']), localized(tr.get(x['name_en'], x)), summary='大型怪物' if x['size']=='large' else '小型怪物')
    part_names = {'Head':'头部','Neck':'颈部','Body':'躯干','Back':'背部','Tail':'尾部','Wings':'翅膀','Forelegs':'前脚','Hindlegs':'后脚','Legs':'脚部','Chest':'胸部','Abdomen':'腹部'}
    for x in read('monsters/monster_hitzones.csv'):
        ident = c.by_name['monsters'].get(x['base_name_en'])
        if ident:
            zone = {k: num(x[k]) for k in ['cut','impact','shot',*ELEMENTS[:5]]}; zone['name'] = part_names.get(x['hitzone_en'],x['hitzone_en'])
            c.rows['monsters',ident]['hitzones'].append(zone)
    rewards = collections.defaultdict(list)
    for x in read('monsters/monster_rewards.csv'):
        mid, iid = c.by_name['monsters'].get(x['base_name_en']), c.by_name['items'].get(x['item_en'])
        if mid and iid: rewards[mid].append(c.link('items',iid,x['rank']+' · '+x['condition_en'],x['stack'],x['percentage']+'%' if x['percentage'] else '—'))
    for mid, values in rewards.items(): c.section(c.rows['monsters',mid], '素材掉落', ['素材','条件','数量','概率'],values)
    for x in read('locations/location_base.csv'): c.add('locations',num(x['id']),localized(x))
    tr = translated('quests/quest_base_translations.csv')
    for x in read('quests/quest_base.csv'):
        row = c.add('quests',num(x['id']),localized(tr.get(x['name_en'],x)),Rank={'LR':1,'HR':2,'MR':3}.get(x['rank'],0),summary=x['rank']+' · ★'+x['stars'])
        row['detail']['stats'] = [['报酬',x['zenny']+' z'],['任务类型',x['category']]]
        loc = c.by_name['locations'].get(x['location_en'])
        if loc: c.section(row,'狩猎场',['地图'],[c.link('locations',loc)])
    for file,cat,key,title,cols in [('quests/quest_monsters.csv','monsters','monster_en','目标怪物',['怪物','数量']),('quests/quest_rewards.csv','items','item_en','任务报酬',['素材','数量','概率'])]:
        groups=collections.defaultdict(list)
        for x in read(file):
            ident=c.by_name[cat].get(x[key]); qid=num(x['base_id'])
            if ident and ('quests',qid) in c.rows:
                cells=[x['quantity']] if cat=='monsters' else [x['stack'],x['percentage']+'%' if x['percentage'] else '—']
                groups[qid].append(c.link(cat,ident,*cells))
        for ident,values in groups.items(): c.section(c.rows['quests',ident],title,cols,values)
    return c

def wilds(cache):
    c=CatalogBuilder(); base=cache/'wilds/output/merged'
    def read(n): return json.loads((base/(n+'.json')).read_text())
    def ident(raw): return (int(raw) & 0xffffffff) + 1
    skill_source = {x['game_id']:x for x in read('Skill')}
    skill_ids = {x:ident(x) for x in skill_source}
    def skills(values): return {skill_ids[int(k)]:v for k,v in values.items() if int(k) in skill_ids and skill_source[int(k)]['kind'] not in ['group','set']}
    for raw,x in skill_source.items():
        row=c.add('skills',ident(raw),x['names'],MaxLv=max([r['level'] for r in x['ranks']] or [1]),SkillKind=x['kind']);description(row,x.get('descriptions',{}))
        c.section(row,'技能等级',['等级','效果'],[{'cells':[str(r['level']),r['descriptions'].get('zh-Hans') or r['descriptions']['en']]} for r in x['ranks']])
    for x in read('Item'):
        row=c.add('items',ident(x['game_id']),x['names'],Rare=x['rarity'],Max=x['max_count']);description(row,x['descriptions'])
        row['detail']['stats']=[['售价',str(x['sell_price'])],['购买价',str(x.get('buy_price') or '—')]]
    def material(row, recipe): c.materials(row,{ident(k):v for k,v in (recipe or {}).get('inputs',{}).items()})
    for file in (base/'weapons').glob('*.json'):
        for x in json.loads(file.read_text()):
            if x.get('kind') == 'sword-shield': x['kind'] = 'sword-and-shield'
            if x.get('kind') not in TYPES or 'attack_raw' not in x: continue
            typ=TYPES.index(x['kind'])+1; wid=typ*100000+int(x['game_id']); specials=x.get('specials',[]); e=specials[0] if specials else {}
            row=c.add('weapons',wid,x['names'],Wpn_Type_ID=typ,Rare=x['rarity'],Atk=x['attack_raw'],TrueRaw=x['attack_raw'],Affinity=x['affinity']/100,Def=x.get('defense',0),Element=e.get('element',e.get('status','')),ElementValue=e.get('raw',0),ElementHidden=int(e.get('hidden',False)),**slots(x.get('slots',[])),**sharp([x.get('sharpness',{}).get(k,0) for k in COLORS]));description(row,x['descriptions']);c.skills(row,skills(x.get('skills',{})));material(row,x.get('crafting'))
            row['detail']['stats']=[['攻击口径','实际攻击（倍率已去除）']]
            panels=[]
            for e in specials:
                kind=e.get('element',e.get('status','')); row['detail']['stats'].append([EL_NAMES[ELEMENTS.index(kind)] if kind in ELEMENTS else kind,str(e.get('raw',0)*10)+'（显示值）'])
                if kind in ELEMENTS and e.get('raw',0): panels.append(EL_NAMES[ELEMENTS.index(kind)]+' '+str(e['raw']*10)+('（隐藏）' if e.get('hidden') else ''))
            row['fields']['ElementPanels']=encoded(panels)
            prev=x.get('crafting',{}).get('previous_id')
            if prev: c.section(row,'强化来源',['武器'],[c.link('weapons',typ*100000+int(prev))])
    for x in read('Armor'):
        for piece in x['pieces']:
            part=PARTS.index(piece['kind'])+1; aid=ident(x['game_id'])*10+part
            row=c.add('armor',aid,piece['names'],Part=part,MorF=3,Rare=x['rarity'],Rank=1 if x['rarity']<=4 else 2,Def=piece['defense']['base'],MaxDef=piece['defense']['max'],**slots(piece['slots']),**{'Res_'+k.title():v for k,v in piece['resistances'].items()});description(row,piece['descriptions']);c.skills(row,skills(piece['skills']));material(row,piece.get('crafting'))
            specs=[]
            for key in ['set_bonus','group_bonus']:
                bonus=x.get(key)
                if bonus and bonus['skill_id'] in skill_ids:
                    for rank in bonus['ranks']: specs.append({'key':str(bonus['skill_id']), 'pieces':rank['pieces'],'skill':skill_ids[bonus['skill_id']], 'level':rank['skill_level']})
            row['fields']['Bonuses']=encoded(specs)
            c.section(row,'套装／组合效果',['技能','所需件数','等级'],[c.link('skills',b['skill'],b['pieces'],b['level']) for b in specs])
    for x in read('Accessory'):
        row=c.add('decorations',ident(x['game_id']),x['names'],Rare=x['rarity'],Slot=x['level'],AllowedOn=x['allowed_on']);description(row,x['descriptions']);c.skills(row,skills(x['skills']))
        row['fields']['summary']=('武器珠' if x['allowed_on']=='weapon' else '防具珠')+' · '+' · '.join(c.name('skills',k)+f' Lv.{v}' for k,v in skills(x['skills']).items())
        row['detail']['stats']=[['孔位限制','武器孔' if x['allowed_on']=='weapon' else '防具孔']]
    for x in read('Amulet'):
        if x.get('is_random'): continue
        for r in x['ranks']:
            row=c.add('charms',ident(x['game_id'])*10+r['level'],r['names'],Rare=r['rarity']);description(row,r['descriptions']);c.skills(row,skills(r['skills']));material(row,r.get('recipe'))
            row['fields']['summary']=' · '.join(c.name('skills',k)+f' Lv.{v}' for k,v in skills(r['skills']).items())
    parts={x['part']:x['names'].get('zh-Hans') or x['names'].get('en') or x['part'] for x in read('PartNames')}
    for x in read('LargeMonsters'):
        row=c.add('monsters',ident(x['game_id']),x['names'],summary=x['species']);description(row,x['descriptions'])
        row['detail']['stats']=[['基础体力',str(x['base_health'])],['体力说明','任务倍率未计入']]
        for i,p in enumerate(x.get('parts',[])):
            m=p['multipliers']; zone={k:round(m.get(v,0)*100,5) for k,v in [('cut','slash'),('impact','blunt'),('shot','pierce')]+[(e,e) for e in ELEMENTS[:5]]};zone['name']=parts.get(p['part'],p['part'])
            row['hitzones'].append(zone)
        c.section(row,'素材掉落',['素材','条件','数量','概率'],[c.link('items',ident(r['item_id']),r['rank']+' · '+r['kind'],r['amount'],str(r['chance'])+'%') for r in x.get('rewards',[]) if ('items',ident(r['item_id'])) in c.rows])
    for x in read('Stage'):
        row=c.add('locations',ident(x['game_id']),x['names'])
        c.section(row,'营地',['营地','区域','环境'],[{'cells':[p['names'].get('zh-Hans',p['names']['en']),str(p['area']),p['risk']]} for p in x.get('camps',[])])
    return c

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--cache',type=Path,default=ROOT/'extra/evidence/game-sources');args=parser.parse_args();args.cache.mkdir(parents=True,exist_ok=True)
    for key,build,game in [('world',world,'iceborne'),('wilds',wilds,'wilds')]:
        manifest=acquire(args.cache,key); c=build(args.cache)
        # Disambiguate repeated part/state labels without inventing state meanings.
        for (category,_),row in c.rows.items():
            if category=='monsters':
                counts=collections.Counter(z['name'] for z in row['hitzones']);seen=collections.Counter()
                for z in row['hitzones']:
                    name=z['name'];seen[name]+=1
                    if counts[name]>1:z['name']+=f' · 记录 {seen[name]}'
        assert {int(r['fields']['Wpn_Type_ID']) for (cat,_),r in c.rows.items() if cat=='weapons'} == set(range(1,15)), 'Missing a weapon class'
        meta={'source':manifest['repository'],'snapshot':manifest['commit'][:12], 'notes': '中文由源站繁体转换；部分条目回退英文。' if game=='iceborne' else '解包快照；仅大型怪物。未收录任务与随机护石的全组合。'}
        manifest['counts']=c.write(game,meta)
        dest=ROOT/'Resources/Imported'/f'{game}-provenance.json';dest.write_text(json.dumps(manifest,ensure_ascii=False,indent=2))
        (ROOT/'Resources/Imported'/f'{game}-LICENSE.txt').write_bytes((args.cache/key/'LICENSE').read_bytes())

if __name__=='__main__':main()
