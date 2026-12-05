#!/usr/bin/env python3
"""Import Sunbreak anomaly material sources without modifying the original Dex DB."""
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from html import unescape
from pathlib import Path
from urllib.request import urlopen
import argparse
import hashlib
import json
import re
import sqlite3


def plain(html):
    return ' '.join(unescape(re.sub(r'<[^>]*>', ' ', html)).split())


def fetch(url, path):
    if not path.exists():
        path.write_bytes(urlopen(url, timeout=40).read())
    return path.read_text()


def parse_rewards(html, monster_id, url, items):
    appearance = re.search(r'Appear as afflicted at A\d+ \(Lv(\d+)\)', plain(html))
    rows = []
    for section in re.findall(r'<section id="s-mystery-reward-[^"]+">.*?</section>', html, re.S):
        if not (set(map(int, re.findall(r'item/normal_(\d+)\.html', section))) & items.keys()):
            continue
        title = plain(re.search(r'<h2>(.*?)</h2>', section, re.S)[1])
        levels = re.fullmatch(r'Anomaly investigation reward \(lv(\d+) ~ lv(\d+)\)', title)
        if levels:
            assert appearance, (url, title)
            kind = 'investigation'
            lower = max(1, int(levels[1]), int(appearance[1]))
            upper = int(levels[2])
            if lower > upper:
                continue
        else:
            assert title in ('Anomaly quest reward', 'Special investigation reward'), (url, title)
            kind = 'quest' if title == 'Anomaly quest reward' else 'special'
            lower = upper = None
        for table in re.findall(r'<table>.*?</table>', section, re.S):
            header = plain(re.search(r'<thead>(.*?)</thead>', table, re.S)[1])
            for tr in re.findall(r'<tr>.*?</tr>', table, re.S):
                item = re.search(r'href="item/normal_(\d+)\.html"', tr)
                if not item or int(item[1]) not in items:
                    continue
                item_id = int(item[1])
                japanese = unescape(re.search(r'lang="ja"><span>([^<]+)</span>', tr)[1])
                assert japanese == items[item_id], (item_id, japanese, items[item_id])
                if header == 'Carve & part break Probability':
                    method = 'carve'
                else:
                    assert header == 'Quest bonus rewards Get one Probability', (url, header)
                    method = 'bonus'
                cells = re.findall(r'<td>(.*?)</td>', tr, re.S)
                quantity = re.match(r'(\d+)x ', plain(cells[0]))
                probability = re.fullmatch(r'(\d+)%', plain(cells[1]))
                assert quantity and probability, (url, tr)
                rows.append(dict(itemID=item_id, monsterID=monster_id, kind=kind,
                                 minLevel=lower, maxLevel=upper, method=method,
                                 quantity=int(quantity[1]), probability=int(probability[1]), source=url))
    return rows


def summarize(rows):
    # Availability is independent of the quantity distribution in each reward band.
    # Retain those exact distributions in evidence, not as a misleading single rate.
    groups = defaultdict(list)
    for row in rows:
        rate = row['probability'] if row['method'] == 'carve' else None
        key = (row['itemID'], row['monsterID'], row['kind'], row['method'], rate, row['source'])
        groups[key].append((row['minLevel'], row['maxLevel']))
    result = []
    for (item, monster, kind, method, rate, source), ranges in groups.items():
        merged = []
        for lower, upper in sorted(set(ranges)):
            if merged and lower is not None and lower <= merged[-1][1] + 1:
                merged[-1][1] = max(merged[-1][1], upper)
            else:
                merged.append([lower, upper])
        for lower, upper in merged:
            result.append(dict(itemID=item, monsterID=monster, kind=kind, method=method,
                               minLevel=lower, maxLevel=upper, carveChance=rate, source=source))
    order = {'investigation': 0, 'quest': 1, 'special': 2}
    return sorted(result, key=lambda r: (r['itemID'], r['monsterID'], order[r['kind']],
                                         r['minLevel'] or 0, r['method']))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--cache', type=Path, default=Path('extra/evidence/game-sources/monster-states'))
    parser.add_argument('--output', type=Path, default=Path('Resources/Imported'))
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect((args.output / 'mhrs.sqlite').resolve().as_uri() + '?mode=ro', uri=True)
    monsters = {r[1]: r[0] for r in db.execute('SELECT Mon_ID,Mon_Name_3 FROM ID_Mon_Name WHERE Mon_ID>0')}
    items = dict(db.execute("SELECT Itm_ID,Itm_Name_3 FROM ID_Itm_Name WHERE Itm_Name_1 LIKE '怪异化的%' OR Itm_Name_1 LIKE '破怪的%'"))
    index_url = 'https://mhrise.mhrice.info/monster.html'
    index = fetch(index_url, args.cache / 'rice-index.html').split('<h2>Small monsters</h2>')[0]
    links = []
    for li in re.findall(r'<li\b.*?</li>', index, re.S):
        link = re.search(r'href="(monster/\d+_\d+\.html)"', li)
        name = re.search(r'lang="ja"><span>([^<]+)</span>', li)
        if link and name:
            jp = unescape(name[1])
            assert jp in monsters, jp
            links.append((monsters[jp], 'https://mhrise.mhrice.info/' + link[1]))
    assert len(links) == 78 and len(items) == 54, (len(links), len(items))

    def read(link):
        monster_id, url = link
        path = args.cache / ('rice-' + url.rsplit('/', 1)[1])
        return parse_rewards(fetch(url, path), monster_id, url, items)

    with ThreadPoolExecutor(max_workers=4) as pool:
        rows = [r for batch in pool.map(read, links) for r in batch]
    assert {r['itemID'] for r in rows} == items.keys(), 'Missing material sources'
    assert len({r['monsterID'] for r in rows}) == 57
    (args.cache / 'anomaly-rewards-raw.json').write_text(json.dumps(rows, ensure_ascii=False, indent=2) + '\n')
    result = summarize(rows)
    path = args.output / 'sunbreak-anomaly-materials.json'
    path.write_text(json.dumps(result, ensure_ascii=False, separators=(',', ':')) + '\n')
    provenance = dict(imported=datetime.now(timezone.utc).isoformat(), source=index_url,
                      rules='Availability by acquisition method; entry levels clamped to monster minimum. Quantity distributions retained in raw evidence.',
                      materialCount=len(items), monsterCount=57, rows=len(result),
                      sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                      sources={p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(args.cache.glob('rice-*.html'))})
    (args.output / 'anomaly-materials-provenance.json').write_text(json.dumps(provenance, ensure_ascii=False, indent=2) + '\n')
    print(f'Imported {len(items)} materials / 57 monsters / {len(result)} availability rows ({len(rows)} raw reward rows).')


if __name__ == '__main__':
    main()
