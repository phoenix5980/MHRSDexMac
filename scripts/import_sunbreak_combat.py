#!/usr/bin/env python3
"""Compile factual Sunbreak motion/weapon tables. Never evaluate source expressions.

Uses public kuroyonhon tables, with an explicit grammar for each damage family.
Unknown rows abort the import instead of being replaced with zero damage.
Existing IDs/order are retained so saved selections survive updates.
"""
from pathlib import Path
from html.parser import HTMLParser
import argparse, hashlib, json, math, re, unicodedata
from datetime import datetime, timezone
from urllib.request import Request, urlopen
from import_motions import MotionTables, normalize, element_summary

# Independent datamine cross-check: Dtlnor/aradi, MHRise SB Motion Value,
# https://docs.google.com/spreadsheets/d/1KSH0Uf-DsbFixdldQvcH-5zFXpX303dIzThTYMVH33Q
# Ammo rows 45-60, 68-74; Bow 57-105; SA 2-9. Values are facts,
# not a copy of the workbook. The original workbook remains in the evidence cache.


class AllTables(MotionTables):
    def handle_endtag(self, tag):
        # The parent intentionally retains only motion tables. Preserve other
        # tables separately, without flattening nested tables into their cells.
        table = self.stack[-1] if tag == 'table' and self.stack else None
        super().handle_endtag(tag)
        if table and table['rows'] and table not in self.tables:
            self.tables.append(table)


def hit(mv=0, element=1, kind=0, **extra):
    return dict(motionValue=mv, elementMultiplier=element, damageType=kind,
                physicalMultiplier=1, canCrit=True, **extra)


def compile_row(row, index):
    result = normalize(row, index)
    w, name, note = row['weaponType'], row['name'], row['note']
    value = unicodedata.normalize('NFKC', row['value']).replace('x', '×')
    kinds = row['kind'].split('・'); parts = value.split('・')
    hits = []
    for i, part in enumerate(parts):
        kind = kinds[min(i, len(kinds)-1)] if len(kinds) > 1 else kinds[0]
        tags = []
        if re.fullmatch(r'\d+(?:\.\d+)?(?:×\d+(?:\.\d+)?)*', part):
            h = hit(math.prod(float(n) for n in part.split('×')), 0 if w in (12,13) else 1,
                    {'切断':0,'打撃':1,'弾':2,'虫':0,'固定':0}[kind])
            if kind == '虫': h['formula'] = 'kinsect'; h['canCrit'] = False
        elif 'パワー' in part:
            h = hit(float(part.split('×')[0]) * 100, 0, formula='kinsectFixed'); h['canCrit'] = False
        elif part == '覚蟲撃': h = hit(formula='awakenedKinsect')
        elif re.fullmatch(r'固定[\d.]+×攻撃力\+火\d+', part):
            mv, fire = re.fullmatch(r'固定([\d.]+)×攻撃力\+火(\d+)', part).groups()
            h = hit(float(mv)*100, 1, formula='ammoFixed', fixedElement=float(fire), elementType=1); h['canCrit'] = False
        elif re.fullmatch(r'\d+火\d+', part):
            mv,fire = re.fullmatch(r'(\d+)火(\d+)',part).groups()
            h = hit(float(mv),1,1,fixedElement=float(fire),elementType=1); h['canCrit'] = False
        elif '攻撃力' in part or '倍率' in part:
            # Only multiplication of raw, sharpness and an explicit constant.
            factors = part.replace('攻撃力','').replace('倍率','').replace('斬れ味','').strip('×').split('×')
            nums = [float(x) for x in factors if x]
            h = hit(math.prod(nums)*100, 0 if w != 9 else 1, formula='rawFixedSharp' if '斬れ味' in part else 'rawFixed')
            h['canCrit'] = False
        elif w == 8 and part in ('炸裂','爆発'):
            h = hit(0,0,formula='shellAction'); h['canCrit'] = False
        else: raise ValueError((w,name,part,kind))
        if w == 8 and (kind == '固定' or '竜杭' in name or '爆杭' in name): h = hit(0,0,formula='shellAction')
        if w == 10 and kind == '固定' and part == '0': h = hit(0,0,formula='phialAction')
        if w == 14 and part == '0': h = hit(0,1,2,formula='bowAction')
        if '粉塵纏' in name: tags.append('powder')
        if w == 6 and h.get('formula') == 'rawFixedSharp': tags.append('sound')
        if w == 9:
            # Action names describe the starting mode; transformation finishes in the other mode.
            sword = name.startswith('剣：') or any(x in name for x in ['属性解放','零距離','圧縮解放','飛翔竜剣','属性充填'])
            if '変形' in name or 'なぎ払い' in name:
                sword = name.startswith('斧：') and ('二段変形' not in name or i == 1)
                morph = ('二段変形' not in name or i == (1 if name.startswith('斧：') else 0))
                if morph: tags.append('morph')
            if sword: tags.append('sword')
        if w == 10 and ('変形斬り' in name or '高圧廻填斬り' in name): tags.append('morph')
        if '抜刀スキル対応' in note and '鉄蟲糸技' not in name:
            if 'ヒット目は抜刀' not in note or f'{i+1}ヒット目は抜刀' in note: tags.append('draw')
        charged = ((w in (1,2,3,5,7,8,10,13) and any(x in name for x in ['溜め','溜1','溜2','溜3','溜4','威合気刃解放'])) or w==14 and '溜' in name)
        if w == 1:
            charged = bool(re.search(r'(?:溜め斬り|激昂斬)[123]',name)) or any(x in name for x in ['落下突き','溜めすぎ'])
        if w == 5:
            charged = charged or any(x in name for x in ['重ね','鉄蟲回転攻撃','ダッシュブレイカー','溜め返し','回転強アッパー'])
            if '勇' in name and '重ね' in name and i == len(parts)-1:charged=False
        if w == 7 and 'カウンター突き' in name:charged=True
        if w == 10 and '高圧' in name:charged=False
        if w == 13 and '徹甲榴弾' in name:charged=False
        if charged:tags.append('charged')
        if w in (12,13):
            if '徹甲榴弾' in name: tags.append('sticky')
            elif '竜撃弾' in name: tags.append('wyvernAmmo')
            elif '拡散弾' in name: tags.append('cluster')
            elif any(s in name for s in ['起爆竜弾','反撃竜弾','機関竜弾','回復機関','狙撃竜弾','回復狙撃']): tags.append('specialAmmo')
            elif '通常弾' in name: tags.append('normalAmmo')
            elif re.search(r'LV\d貫通弾',name): tags.append('pierceAmmo')
            elif '散弾' in name: tags.append('spreadAmmo')
            for eid, elem in enumerate(['火炎','水冷','電撃','氷結','滅龍'],1):
                if elem+'弾' in name:
                    h.update(formula='elementAmmo', elementType=eid, fixedElement=(44 if eid==5 else 22) if '貫通' in name else (80 if eid==5 else 40),elementMultiplier=1)
                    tags.append('elementAmmo')
            if '貫通' in name: tags.append('piercing')
            if h.get('formula') != 'ammoFixed' and kind == '弾': tags.append('projectile')
            if '斬裂弾' in name and i > 0: tags.append('slicingBurst')
            if '放散弾' in name: tags.append('noDistance')
            if any(x in name for x in ['毒弾','麻痺弾','睡眠弾','減気弾','捕獲用麻酔弾']) or i == 0 and any(x in name for x in ['徹甲榴弾','拡散弾','斬裂弾']):
                h['canCrit'] = False
            for jp,status in [('毒弾',6),('麻痺弾',7),('睡眠弾',8)]:
                if jp in name:h.update(statusType=status,statusValue=80 if 'LV2' in name else 40,statusMultiplier=1)
            if '減気弾' in name:
                h.update(stun=30 if 'LV2' in name else 20,exhaust=100 if 'LV2' in name else 50)
                tags.append('exhaustAmmo')
        if w==14 and '竜の一矢' in name: tags += ['dragonPiercer','piercing','charged']
        if w==14 and '甲矢突き' in name: tags.append('stakePlant')
        if w==14 and '一手' in name: tags.append('piercingBind')
        if '鉄蟲糸技' in name: tags.append('silkbind')
        h['tags'] = tags
        hits.append(h)
    # Per-hit corrections belong to hits, including the hits using special formulae.
    for line in note.splitlines():
        match = re.fullmatch(r'(?:(\d+)ヒット目の)?(属性補正|斬れ味補正)(?:は)?([\d.]+)倍',line.strip())
        if match:
            pos,kind,amount=match.groups()
            for i in ([int(pos)-1] if pos else range(len(hits))):
                hits[i]['elementMultiplier' if kind=='属性補正' else 'physicalMultiplier']=float(amount)
        for key,jp in [('stun','気絶値'),('exhaust','減気値')]:
            match=re.fullmatch(r'(?:(\d+)ヒット目の)?'+jp+r'(?:は)?([\d.]+)',line.strip())
            if match:
                pos,amount=match.groups()
                for i in ([int(pos)-1] if pos else range(len(hits))):hits[i][key]=float(amount)
    if w==4 and '鉄蟲斬糸' in name and ('追撃' in name or '炸裂' in name):
        for h in hits:h['canCrit']=False
    if w==9:
        for h in hits:
            if h.get('formula')=='rawFixedSharp':h['statusMultiplier']=1 if '簡易' in name else 1.5
    if w==7 and '加速中' in name:
        for h in hits:h['physicalMultiplier']*=1.1
    if any(x in note for x in ['斬れ味補正なし','斬れ味補正無効','斬れ味補正（物理属性両方）が無効']):
        for h in hits: h['rawSharpness']=1; h['elementalSharpness']=1
    if '斬れ味補正が1.05' in note or '斬れ味補正1.05倍で固定' in note:
        for h in hits:h['rawSharpness']=1.05
    # These multiplications encode a bullet count, not one multiplied hit.
    if name in ['機関竜弾','回復機関','鉄蟲糸技「機関鉄蟲弾」']:
        mv,count=map(int,value.split('×'));hits=[dict(hits[0],motionValue=mv,physicalMultiplier=(1.2**min(i//2,4) if count==50 else 1)) for i in range(count)]
    if '拡散弾' in name:
        count=int(re.search(r'[xｘ×](\d)',name).group(1));hits=[hits[0]]+[dict(hits[1]) for _ in range(count)]
    if w==8 and any(h.get('formula')=='shellAction' for h in hits):
        hits=([hit(30,1)] if '空中フルバースト' in name else [])+[hit(0,0,formula='shellAction')]
    result.update(hits=hits,unavailable=None,elementText=element_summary([h['elementMultiplier'] for h in hits]))
    if any(h.get('formula') for h in hits):result['elementText']='按专用公式自动计算，见逐击明细'
    return result


def main():
    ap=argparse.ArgumentParser();ap.add_argument('--cache',type=Path,default=Path('extra/evidence/game-sources/sunbreak-complete'));args=ap.parse_args()
    args.cache.mkdir(parents=True,exist_ok=True)
    rows=[];tables={};sources=[]
    for w in range(1,15):
        url=f'https://kuroyonhon.com/mhrisesb/memo/{w+1}.php'
        file=args.cache/f'weapon-{w}.html'
        if not file.exists():
            with urlopen(Request(url,headers={'User-Agent':'MHRSDexMac factual table importer'}),timeout=45) as response:file.write_bytes(response.read())
        sources.append(dict(url=url,sha256=hashlib.sha256(file.read_bytes()).hexdigest()))
        parser=AllTables();parser.feed(file.read_text());tables[w]=parser.tables
        for t in parser.tables:
            if t['rows'][0][:4] != ['モーション名','値','属性','補足']:continue
            for r in t['rows'][1:]:rows.append(dict(game='sunbreak',weaponType=w,group=t['group'],name=r[0],value=r[1],kind=r[2],note=r[3],source=f'https://kuroyonhon.com/mhrisesb/memo/{w+1}.php'))
    motions=[compile_row(r,i) for i,r in enumerate(rows)]
    dest=Path('Resources/Imported/sunbreak-motions.json')
    old=json.loads(dest.read_text());assert [(x['id'],x['name']) for x in old[:1110]]==[(x['id'],x['name']) for x in motions], 'Source order changed; migrate saved IDs explicitly'
    def table(w,group,header=None):
        return next(t['rows'] for t in tables[w] if t['group']==group and (header is None or t['rows'][0][0]==header))
    shells=[]
    for group in ['砲撃、フルバースト、溜め砲撃','竜撃砲','竜杭砲','爆杭砲','鉄蟲糸技「フルバレットファイア」']:
        shells.append({r[0]:[int(x) if x else 0 for x in r[1:]] for r in table(8,group) [1:] if r[0]})
    lines=['// Generated factual tables; source: https://kuroyonhon.com/mhrisesb/memo/9.php', 'import Foundation', '', 'enum SunbreakWeaponData {', '    // shell, fire, full burst, fire, charged, fire, charged 2, fire, wyvern, fire, stake MV, stake blast, fire, erupting blast, fire, FBF MV1, MV2', '    static let shells: [[Double]] = [']
    for typ in ['通常型','拡散型','放射型']:
        for lv in range(1,9):
            key=f'{typ}LV{lv}';v=shells[0][key]+shells[1][key]+shells[2][key]+shells[3][key][:2]+shells[4][key]
            lines.append('        '+json.dumps(v)+',')
    lines+=['    ]', '    // Bow arrow MVs by catalog BowCharge ID (1...15). Source: memo/15.php', '    static let arrows: [[Double]] = [']
    for r in table(14,'矢のモーション一覧')[1:]:lines.append('        '+json.dumps([int(x) for x in r[1].split('・')])+',')
    lines+=['    ]', '    // Kinsect species groups, levels 1...15. Source: memo/12.php', '    static let kinsectNames = '+json.dumps([t['group'] for t in tables[11] if t['rows'][0]==['LV','パワー','スピード','回復']],ensure_ascii=False), '    static let kinsectPower: [[Double]] = [']
    for t in tables[11]:
        if t['rows'][0]==['LV','パワー','スピード','回復']:lines.append('        '+json.dumps([int(r[1]) for r in t['rows'][1:]])+',')
    lines+=['    ]', '    // Awakened Kinsect Attack: cut/blunt, type, extract count; [MV, hit count].', '    static let awakened: [[[[Double]]]] = [']
    for t in tables[11]:
        if t['group']=='鉄蟲糸技「覚蟲撃」' and 'ver13' in t['rows'][0][0]:
            groups=[]
            for r in t['rows'][1:]:
                vals=[]
                for x in r[1:5]:
                    n=unicodedata.normalize('NFKC',x).replace('x','×').split('×');vals.append([int(n[0]),int(n[1]) if len(n)>1 else 1])
                groups.append(vals)
            lines.append('        '+json.dumps(groups)+',')
    lines+=['    ]','}'];Path('Sources/DexCore/SunbreakWeaponData.swift').write_text('\n'.join(lines)+'\n')
    # Independent items make the food / Bombardier effects selectable too.
    for w in range(1,15):
        for key,name,mv,formula in [('kunai','投掷苦无',5,'kunai'),('small','小桶爆弹',20,'bomb'),('large','大桶爆弹',80,'bomb'),('mega','大桶爆弹 G',150,'bomb'),('supply','支给用大桶爆弹',150,'bomb'),('intrepid','刚心爆炸',300,'intrepid'),('hellfire','鬼火爆炸',50,'hellfire')]:
            motions.append(dict(id=f'sunbreak-{w}-item-{key}',weaponType=w,name=name,aliases='爆弹 苦无 bomb kunai',group='道具',source='https://kuroyonhon.com/mhrisesb/d/dame.php',rawMotion=str(mv),damageKind='固定',elementText='无属性',notes='独立道具伤害；不会叠加武器会心和斩味。',unavailable=None,hits=[hit(mv,0,formula=formula)]))
    dest.write_text(json.dumps(motions,ensure_ascii=False,separators=(',',':'))+'\n')
    sources += [dict(url='https://kuroyonhon.com/mhrisesb/program/skill.php'),dict(url='https://kuroyonhon.com/mhrisesb/program/sskill.php'),dict(url='https://kuroyonhon.com/mhrisesb/memo/16.php'),dict(url='https://docs.google.com/spreadsheets/d/1KSH0Uf-DsbFixdldQvcH-5zFXpX303dIzThTYMVH33Q',tables=['Bow','Arrow','Ammo','CB','SA'])]
    (dest.parent/'sunbreak-combat-provenance.json').write_text(json.dumps(dict(checkedAt=datetime.now(timezone.utc).isoformat(),sourceMotions=len(rows),itemActions=len(motions)-len(rows),formulaVersion=1,files=sources),ensure_ascii=False,indent=2)+'\n')
    print(f'{len(rows)} source motions + {len(motions)-len(rows)} item actions; all rows compiled with explicit formula families')


if __name__=='__main__':main()
