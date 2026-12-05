#!/usr/bin/env python3
from pathlib import Path
import json, plistlib, shutil, subprocess

root = Path(__file__).resolve().parents[1]
resources = root / 'Resources/Imported'
assert (resources / 'mhrs.sqlite').is_file(), 'Run scripts/import_resources.py first.'
assert (resources / 'sunbreak-monster-states.json').is_file(), 'Run Scripts/import_monster_states.py first.'
assert (resources / 'sunbreak-anomaly-materials.json').is_file(), 'Run scripts/import_anomaly_materials.py first.'
assert (resources / 'sunbreak-decoration-unlocks.json').is_file(), 'Run scripts/import_decoration_unlocks.py first.'
assert (resources / 'sunbreak-combat-provenance.json').is_file(), 'Run scripts/import_sunbreak_combat.py after import_motions.py.'
for game in ('sunbreak', 'iceborne', 'wilds'):
    assert (resources / f'{game}-motions.json').is_file(), 'Run scripts/import_motions.py first.'
    if game != 'sunbreak': assert (resources / f'{game}.sqlite').is_file(), 'Run scripts/import_games.py first.'
subprocess.run(['swift','build','-c','release'], cwd=root, check=True)
bin_dir = Path(subprocess.check_output(['swift','build','-c','release','--show-bin-path'], cwd=root, text=True).strip())
app = root / 'dist/MHRS Dex Mac.app'
# Only the generated bundle inside this repository is replaced.
if app.exists(): shutil.rmtree(app)
macos = app / 'Contents/MacOS'; macos.mkdir(parents=True)
bundle_resources = app / 'Contents/Resources'; bundle_resources.mkdir()
shutil.copy2(bin_dir/'MHRSDexMac', macos/'MHRSDexMac')
helpers = app / 'Contents/Helpers'; helpers.mkdir()
shutil.copy2(bin_dir/'MHRSDexUpdater', helpers/'MHRSDexUpdater')
subprocess.run(['codesign','--force','--sign','-','--timestamp=none',str(helpers/'MHRSDexUpdater')],check=True)
shutil.copytree(resources, bundle_resources/'Data')
# Keep source attribution without including the builder's local directory.
provenance_file = bundle_resources/'Data/provenance.json'
provenance = json.loads(provenance_file.read_text())
source = provenance.get('source')
if isinstance(source, str) and Path(source).is_absolute():
    provenance['source'] = Path(source).name
    provenance_file.write_text(json.dumps(provenance, ensure_ascii=False, indent=2) + '\n')
info = {'CFBundleName':'MHRS Dex Mac','CFBundleDisplayName':'MHRS Dex Mac','CFBundleIdentifier':'app.phoenix.mhrsdex.mac','CFBundleExecutable':'MHRSDexMac','CFBundlePackageType':'APPL','CFBundleShortVersionString':'0.4.1','CFBundleVersion':'14','LSMinimumSystemVersion':'14.0','NSHighResolutionCapable':True,'LSApplicationCategoryType':'public.app-category.reference','NSHumanReadableCopyright':'Local independent Mac application. Data: Ping’s MHRS Dex, Gathering Hall Studios, MHDB, kuroyonhon, MHRice. Monster Hunter content: CAPCOM / respective rights holders.'}
index = json.loads((resources/'image-index.json').read_text())
icon = resources / index['ui-n.$this.Icon']
shutil.copyfile(icon,bundle_resources/'AppIcon.png')
info['CFBundleIconFile'] = 'AppIcon.png'
with (app/'Contents/Info.plist').open('wb') as f: plistlib.dump(info,f)
subprocess.run(['codesign','--force','--sign','-','--timestamp=none',str(app)],check=True)
subprocess.run(['codesign','--verify','--deep','--strict',str(app)],check=True)
print(app)
