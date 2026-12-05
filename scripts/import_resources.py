#!/usr/bin/env python3
"""Import the user's locally extracted game data; never edit the source folder."""
from pathlib import Path
import argparse, hashlib, json, shutil, sqlite3

parser = argparse.ArgumentParser()
parser.add_argument('source', nargs='?', type=Path, default=Path.home() / 'Downloads/MHRS Dex_v1.3Build6_逆向分析')
args = parser.parse_args()
source = Path(args.source).resolve()
target = Path(__file__).resolve().parents[1] / 'Resources' / 'Imported'
target.mkdir(parents=True, exist_ok=True)
db = source / 'database/mhrs.sqlite'
with sqlite3.connect(db.as_uri() + '?mode=ro', uri=True) as connection:
    assert connection.execute('PRAGMA quick_check').fetchall() == [('ok',)]
shutil.copyfile(db, target / 'mhrs.sqlite')
families = {'Image_MHRS_ImgFile.Resource WpnImg': 'weapon', 'Image_MHRS_ImgFile.Resource AmrImgM': 'armorM', 'Image_MHRS_ImgFile.Resource AmrImgF': 'armorF', 'Image_MHRS_ImgFile.Resource PaliWpnImg': 'buddyWeapon', 'Image_MHRS_ImgFile.Resource PaliAmrImg': 'buddyArmor', 'MHRS_Dex.Resource Image': 'common'}
index = {}
for record in json.loads((source / 'evidence/image-manifest.json').read_text()):
    original = source / record['file']
    family = families.get(record['resource'], 'ui-' + record['resource'])
    relative = Path('images') / family / original.name
    destination = target / relative
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(original, destination)
    key = family + '.' + record['key']
    assert key not in index
    index[key] = str(relative)
(target / 'image-index.json').write_text(json.dumps(index, ensure_ascii=False, indent=2) + '\n')
shutil.copytree(source / 'language', target / 'language', dirs_exist_ok=True)
(target / 'provenance.json').write_text(json.dumps({'source_version': 'MHRS Dex 1.3 Build 6', 'game_data_version': '16.0.1', 'database_sha256': hashlib.sha256(db.read_bytes()).hexdigest(), 'images': len(index), 'source': str(source)}, ensure_ascii=False, indent=2) + '\n')
print(f'Imported database and {len(index)} images into {target}')
