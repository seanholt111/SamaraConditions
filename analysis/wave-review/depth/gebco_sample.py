"""GEBCO_2026 elevation + TID (source type identifier) at every 15 arc-second cell centre in the two bay boxes,
via the public GEBCO WMS GetFeatureInfo (text/plain), one request per cell with both layers.
Run from depth/: ../.venv/bin/python -I gebco_sample.py  -> out/gebco2026_cells.csv
Cell centres: GEBCO 15" grid, centres at (n + 0.5) / 240 deg."""
import os, re, sys, csv
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D
from fetch import get

U = ('https://wms.gebco.net/mapserv?service=WMS&version=1.1.1&request=GetFeatureInfo&srs=EPSG:4326'
     '&bbox={w},{s},{e},{n}&width=3&height=3&x=1&y=1&styles=&layers=GEBCO_LATEST_2,GEBCO_LATEST_TID'
     '&query_layers=GEBCO_LATEST_2,GEBCO_LATEST_TID&info_format=text/plain&feature_count=1')
d = 1 / 240.0
cells = set()
for b in D.BOX.values():
    for la in np.arange(np.floor(b[1] / d) * d + d / 2, b[3], d):
        for lo in np.arange(np.floor(b[0] / d) * d + d / 2, b[2], d):
            if b[1] <= la <= b[3] and b[0] <= lo <= b[2]: cells.add((round(la, 6), round(lo, 6)))
rows = []
for la, lo in sorted(cells):
    p, s = get(f'gebco/gfi/{la:.5f}_{lo:.5f}.txt', U.format(w=lo - d / 2, s=la - d / 2, e=lo + d / 2, n=la + d / 2), timeout=60)
    t = open(p).read()
    vals = dict(re.findall(r"Layer '(\w+)'.*?value_list = '([^']*)'", t, re.S))
    rows.append(dict(lat=la, lon=lo, elev_m=vals.get('GEBCO_LATEST_2'), tid=vals.get('GEBCO_LATEST_TID')))
lat = np.array([r['lat'] for r in rows]); lon = np.array([r['lon'] for r in rows])
wet = D.is_water(lat, lon); dc = D.coast_dist(lat, lon); bay = D.bay_of(lat, lon)
for r, w, c, b in zip(rows, wet, dc, bay):
    r.update(osm_water=bool(w), dist_coast_m=round(float(c if w else -c)), bay=b)
with open(os.path.join(D.OUT, 'gebco2026_cells.csv'), 'w', newline='') as f:
    wr = csv.DictWriter(f, fieldnames=list(rows[0])); wr.writeheader(); wr.writerows(rows)
import collections
for b in ('samara', 'carrillo'):
    rb = [r for r in rows if r['bay'] == b]
    print(b, 'cells', len(rb), 'TID counts (all):', collections.Counter(r['tid'] for r in rb),
          '| OSM-water cells 0-500 m seaward:', collections.Counter(r['tid'] for r in rb if r['osm_water'] and r['dist_coast_m'] <= 500),
          '| elev range (water cells):', [r['elev_m'] for r in rb if r['osm_water']][:40])
