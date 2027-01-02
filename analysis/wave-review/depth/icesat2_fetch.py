"""Download ATL03 photons from the public OpenAltimetry API for every ICESat-2 pass that CMR lists
over the wide box. One request per (date, RGT); all beams and confidence classes returned.
Run from depth/:  ../.venv/bin/python -I icesat2_fetch.py
Inputs : data/cmr_ATL03.json (CMR granule search)   Outputs: data/oa/atl03_<date>_<rgt>.json"""
import json, re, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fetch import get, DATA

BOX = dict(minx=-85.56, miny=9.845, maxx=-85.47, maxy=9.895)
URL = ("https://openaltimetry.earthdatacloud.nasa.gov/data/api/icesat2/atl03?date={d}"
       "&minx={minx}&miny={miny}&maxx={maxx}&maxy={maxy}&trackId={t}&outputFormat=json&client=portal")

passes = []
for e in json.load(open(os.path.join(DATA, 'cmr_ATL03.json')))['feed']['entry']:
    m = re.match(r'ATL03_(\d{4})(\d\d)(\d\d)(\d{6})_(\d{4})(\d\d)', e['title'])
    passes.append((f"{m[1]}-{m[2]}-{m[3]}", int(m[5]), m[4], m[6]))
for d, t, hhmmss, cyc in sorted(set(passes)):
    p, s = get(f"oa/atl03_{d}_{t:04d}.json", URL.format(d=d, t=t, **BOX), timeout=180)
    print(d, t, hhmmss, 'cycle', cyc, s, os.path.getsize(p))
