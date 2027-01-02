"""Upper beach above the highest measured waterline (z ~2.3 m): vegetation line and dry-sand position per transect.
Usage (from sat/): ../.venv/bin/python -I upper.py   -> upper_beach.csv
Per good scene and transect (data/sampled.npz, waterlines.csv good rows):
  veg_x  = first x landward of the waterline (scanning landward) where NDVI >= 0.3 holds for >= 20 m (10 samples).
           Trees/gardens/grass; buildings and roads are NOT vegetation, so on built frontage veg_x may sit further inland
           than the real back-beach (seawall, road). 10 m pixels: edge position +-10 m.
  drysand_x = x of maximum SWIR1 reflectance between veg_x and the waterline (brightest = driest sand).
Medians and IQR over scenes; also the linear profile extrapolated to z = 2.5, 2.8, 3.1 m (Puntarenas frame) for comparison
(extrapolation, [E]: assumes the measured slope continues above 2.3 m)."""
import sys, os, json, csv
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L

Z = np.load(os.path.join(L.DATA, 'sampled.npz')); SAMP, XS = Z['samp'], Z['xs']
SIDS = list(Z['scenes']); TIDS = list(Z['transects']); BANDS = list(Z['bands'])
iR, iN, iW = BANDS.index('red'), BANDS.index('nir'), BANDS.index('swir16')
WL = pd.read_csv(os.path.join(L.HERE, 'waterlines.csv')); WL = WL[WL.good == 1]
PR = json.load(open(os.path.join(L.HERE, 'profiles.json')))['transects']
rows = []
for tid, g in WL.groupby('transect'):
    j = TIDS.index(tid); vx = []; dx = []
    for _, r in g.iterrows():
        k = SIDS.index(r.scene); a = SAMP[k, j]
        with np.errstate(invalid='ignore', divide='ignore'):
            ndvi = (a[iN] - a[iR]) / (a[iN] + a[iR])
        xw = float(r.xw_ndwi25); i0 = int(np.searchsorted(XS, xw))
        veg = None
        for i in range(i0, 9, -1):
            if np.all(ndvi[i - 10:i + 1] >= 0.3): veg = i; break
        if veg is None: continue
        vx.append(float(XS[veg]))
        seg = slice(veg, i0)
        if i0 - veg > 2:
            sw = a[iW][seg]
            if np.isfinite(sw).any(): dx.append(float(XS[veg + int(np.nanargmax(sw))]))
    p = PR.get(tid, {}); li = p.get('linear', {})
    rec = dict(transect=tid, n_scenes=len(vx))
    if vx:
        rec.update(veg_x_median_m=round(float(np.median(vx)), 1), veg_x_p25=round(float(np.percentile(vx, 25)), 1), veg_x_p75=round(float(np.percentile(vx, 75)), 1),
                   drysand_x_median_m=round(float(np.median(dx)), 1) if dx else '')
    if li.get('tanb'):
        for zz in (2.3, 2.5, 2.8, 3.1):
            rec[f'x_at_z{zz}_m_E'] = round(li['x_at_z0_m'] - zz / li['tanb'], 1)
        if vx: rec['room_z2.3_to_veg_m'] = round(rec['x_at_z2.3_m_E'] - rec['veg_x_median_m'], 1)
    rows.append(rec)
cols = list(dict.fromkeys(k for r in rows for k in r))
with open(os.path.join(L.HERE, 'upper_beach.csv'), 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=cols); w.writeheader(); w.writerows(rows)
for r in rows:
    if r['transect'] in ('P1', 'P2', 'P3', 'P4', 'P5', 'P6'): print(r)
