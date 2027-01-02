"""Copernicus GLO-30 (EGM2008 heights) along the six pin transects on the DRY side: -200 m (landward) to +100 m.
Run from depth/: ../.venv/bin/python -I glo30_beach.py -> out/glo30_beach_profiles.csv"""
import os, sys
import numpy as np, pandas as pd, rasterio
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D
r = rasterio.open(os.path.join(D.DATA, 'glo30', 'glo30_box.tif')); a = r.read(1)
rows = []
for pid, p in D.pins().items():
    for d in range(-200, 101, 25):
        la, lo = D.G.offset((p['lat'], p['lon']), p['normal'], float(d))
        i, j = rasterio.transform.rowcol(r.transform, lo, la)
        rows.append(dict(pin=pid, dist_m=d, lat=round(la, 6), lon=round(lo, 6), glo30_egm2008_m=round(float(a[i, j]), 2)))
df = pd.DataFrame(rows); df.to_csv(os.path.join(D.OUT, 'glo30_beach_profiles.csv'), index=False)
print(df.pivot(index='dist_m', columns='pin', values='glo30_egm2008_m').to_string())
