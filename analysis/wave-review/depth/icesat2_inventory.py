"""One row per ICESat-2 pass over the wide box (CMR ATL03 list) with: crossing time, OpenAltimetry result,
beams with photons in the bays, matching ATL24 granules (collection versions), ATL13 granule present.
Run from depth/: ../.venv/bin/python -I icesat2_inventory.py -> out/icesat2_granules.csv"""
import json, os, re, sys
import pandas as pd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D, icesat2_load as L
G = L.granule_times()
def entries(s): return json.load(open(os.path.join(D.DATA, f'cmr_{s}.json')))['feed']['entry']
a24 = {}
for e in entries('ATL24'):
    m = re.match(r'ATL24_(\d{4})(\d\d)(\d\d)\d{6}_(\d{4})', e['title']); k = (f"{m[1]}-{m[2]}-{m[3]}", int(m[4]))
    v = re.search(r'/ATL24/(\d{3})/', ' '.join(l['href'] for l in e['links'])); a24.setdefault(k, set()).add(v[1] if v else '?')
a13 = set()
for e in entries('ATL13'):
    m = re.match(r'ATL13_(\d{4})(\d\d)(\d\d)', e['title']); a13.add(f"{m[1]}-{m[2]}-{m[3]}")
T = pd.read_csv(os.path.join(D.OUT, 'icesat2_tracks.csv'))
P = pd.read_csv(os.path.join(D.OUT, 'icesat2_points.csv'))
rows = []
for k, g in sorted(G.items()):
    f = os.path.join(D.DATA, 'oa', f'atl03_{k[0]}_{k[1]:04d}.json'); sz = os.path.getsize(f) if os.path.exists(f) else None
    t = T[(T.date == k[0]) & (T.rgt == k[1])]
    p = P[(P.date == k[0]) & (P.rgt == k[1])]
    rows.append(dict(date=k[0], rgt=k[1], cycle=g['cycle'], atl03_granule=g['title'], crossing_utc=str(L.crossing_time(g)),
                     local_time_cr=str(L.crossing_time(g) - pd.Timedelta(hours=6).to_numpy())[11:16], openaltimetry_bytes=sz,
                     beams_with_bay_water=';'.join(f"{r.beam}({r.strength},{r.bay},{r.n_surface} surf)" for r in t.itertuples()),
                     bottom_windows_AB=int(p.grade.isin(['A', 'B']).sum()), bottom_windows_C=int((p.grade == 'C').sum()),
                     atl24_versions=','.join(sorted(a24.get(k, []))), atl13_same_day=k[0] in a13))
df = pd.DataFrame(rows); df.to_csv(os.path.join(D.OUT, 'icesat2_granules.csv'), index=False)
pd.set_option('display.width', 250); print(df.drop(columns=['atl03_granule']).to_string())
