"""Build a compact offline index from hvdwolf/SpeedAlert_Databases.

Source databases CC BY 4.0, originally OpenStreetMap contributors (ODbL).
Only camera records are extracted. There are no live/mobile reports here.
Usage: python3 tools/cameras.py [download-cache]
Requires Python 3, 7z and curl. Files in the cache can be reused after errors.
"""
from pathlib import Path
import collections
import hashlib
import json
import re
import sqlite3
import subprocess
import sys
import time

base = Path(__file__).resolve().parents[1]
cache = Path(sys.argv[1]) if len(sys.argv)>1 else base/'.dart_tool'/'cameras'
cache.mkdir(parents=True,exist_ok=True)
out = base/'assets'/'drive'
out.mkdir(parents=True,exist_ok=True)
repo = 'hvdwolf/SpeedAlert_Databases'
request = ['curl','-fsSL','--max-time','45','--retry','2','--proto','=https']
sources = json.loads(subprocess.check_output(request+[
    'https://api.github.com/repos/'+repo+'/releases?per_page=30']))
groups = set()
index = set()
provenance = {}
types = collections.Counter()
for release in sources:
    tag = release['tag_name']
    if not re.fullmatch('[a-z_]+-[0-9]{6}',tag):
        continue
    area = tag.rsplit('-',1)[0]
    if area in groups or release['prerelease'] or release['draft']:
        continue
    groups.add(area)
    used = {}
    for asset in release['assets']:
        filename = asset['name']
        if not re.fullmatch('[a-z]{2}-camera[.]sqlite[.]7z', filename):
            continue
        path = cache / (tag+'-'+filename)
        digest = asset['digest']
        if not digest or not digest.startswith('sha256:'):
            raise ValueError(f'Missing digest for {filename}')
        if not path.exists():
            time.sleep(.28)
            subprocess.run(request+[asset['browser_download_url'],'-o',str(path)],check=True)
        if hashlib.sha256(path.read_bytes()).hexdigest()!=digest[7:]:
            path.unlink()
            raise ValueError(f'Bad digest for {filename}, retry the download')
        data = subprocess.check_output(['7z','e','-so',str(path),filename[:-3]])
        db = cache / 'camera.sqlite'
        db.write_bytes(data)
        conn = sqlite3.connect(db.resolve().as_uri()+'?mode=ro&immutable=1',uri=True)
        count = 0
        for lat,lon,kind in conn.execute('select lat,lon,type from cameras'):
            if not (-90<lat<90 and -180<lon<180) or (lat==0 and lon==0):
                continue
            index.add((round(lat*1e6),round(lon*1e6),1 if kind=='redlight' else 0))
            count += 1
            types[kind]+=1
        conn.close()
        used[filename[:2]]=count
        print(tag,filename,count,flush=True)
    if used:
        provenance[tag]=used
if len(index)<5000 or not any('de' in group for group in provenance.values()):
    raise ValueError('Incomplete release listing, keeping existing camera data')
(out/'cameras.json').write_text(json.dumps(sorted(index), separators=(',',':'))+'\n')
(out/'camera_sources.json').write_text(json.dumps(provenance,indent=2,sort_keys=True)+'\n')
print(len(index),types)
