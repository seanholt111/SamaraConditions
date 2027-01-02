"""Task 5: surf-zone (whitewater) width along transects and reef whitewater per patch.
Usage (from sat/): ../.venv/bin/python -I surf.py   -> surf_width.csv, reef_breaking.csv, surf_summary.json,
                                                      quicklooks/surf_*.png
Inputs: data/sampled.npz and waterlines.csv (waterline.py), profiles.json (profile.py), ../om/data/default.csv
(Open-Meteo Marine, local time, nearest hour), ../geo/reef_est.py patches + OSM loop 469791216.
Whitewater test (10 m bands, per scene): background = bay water samples 300-800 m out on that beach's transects;
bgN = 20th pct of NIR, sN = (50th - 20th pct)/0.84; bgB likewise for blue.
    whitewater = NIR > bgN + max(0.03, 6 sN)  AND  blue > bgB + 0.03  AND  (blue-red)/(blue+red) > -0.08  AND  swir16 < 0.06
    (foam is near-neutral and dark in SWIR; exposed reef rock and wet sand are bright in NIR/SWIR and reddish; checked on the
    OSM loop at -0.39 m tide: rock NIR 0.16, SWIR 0.11, blue<red). Runs shorter than 10 m (5 samples) are dropped.
Reef patches: fraction of 10 m pixels within 50 m of the patch polyline (30 m of the OSM loop outline) that are whitewater;
'yes' = >= 3 px and >= 5 %, 'strong' = >= 20 %; 'cloud' if > 20 % SCL cloud/shadow.
Reference shoreline: x_ref = min(detected waterline (primary index ndwi25), profile-fit waterline at the scene tide) - 10 m, so swash foam
landward of the NDWI line is included. Inner surf zone = the whitewater band connected to x_ref (gaps <= 20 m allowed),
starting within 20 m of x_ref; its seaward edge minus the detected waterline = inner width. Outermost whitewater =
farthest whitewater sample within 500 m of x_ref, excluding samples within 60 m of a reef patch; distance is from the
detected waterline. A width < 20 m (2 pixels) is recorded as '<20'."""
import sys, os, json, csv, math, importlib.util
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

Z = np.load(os.path.join(L.DATA, 'sampled.npz'))
SAMP, XS = Z['samp'], Z['xs']; SIDS = list(Z['scenes']); TIDS = list(Z['transects']); BANDS = list(Z['bands'])
iB, iG, iR, iN, iW = [BANDS.index(b) for b in ('blue', 'green', 'red', 'nir', 'swir16')]
WL = pd.read_csv(os.path.join(L.HERE, 'waterlines.csv'))
PR = json.load(open(os.path.join(L.HERE, 'profiles.json')))['transects']
T = {t['id']: t for t in L.load_transects()}
SC = {s['id']: s for s in json.load(open(os.path.join(L.DATA, 'scenes_all.json')))}
om = pd.read_csv(os.path.join(L.HERE, '..', 'om', 'data', 'default.csv'), parse_dates=['time']).set_index('time')
spec = importlib.util.spec_from_file_location('reef_est', os.path.join(L.GEO, 'reef_est.py')); RE = importlib.util.module_from_spec(spec); spec.loader.exec_module(RE)
PATCH = {f'R{-k}': v for k, v in RE.REEF.items()}
for e in json.load(open(os.path.join(L.GEO, 'data/osm_bay.json')))['elements']:
    if e['id'] == 469791216: PATCH['Rloop'] = [(p['lat'], p['lon']) for p in e['geometry']]
PATCH_GROUP = {'R1': 'R1 west', 'R2': 'R1 west', 'R3': 'R1 west', 'Rloop': 'R2 OSM loop', 'R4': 'R3 east', 'R5': 'R3 east', 'R6': 'R3 east', 'R7': 'R4 rocks SSW of R3'}

def seg_dist(px, py, poly):
    """distance (m) from points (UTM) to a polyline given in lat/lon"""
    e, n = L.utm([p[0] for p in poly], [p[1] for p in poly]); e = np.asarray(e); n = np.asarray(n)
    d = np.full(np.shape(px), np.inf)
    for i in range(len(e) - 1):
        ax, ay, bx, by = e[i], n[i], e[i+1], n[i+1]; vx, vy = bx - ax, by - ay; L2 = vx * vx + vy * vy or 1e-9
        t = np.clip(((px - ax) * vx + (py - ay) * vy) / L2, 0, 1)
        d = np.minimum(d, np.hypot(px - (ax + t * vx), py - (ay + t * vy)))
    return d

# reef proximity mask along transects
REEFNEAR = {}
for tid in TIDS:
    e, n = L.transect_utm(T[tid]); m = np.zeros(len(XS), bool)
    for k, poly in PATCH.items(): m |= seg_dist(e, n, poly) < 60
    REEFNEAR[tid] = m

def runs(mask, min_len=5):
    out = []; i = 0; n = len(mask)
    while i < n:
        if mask[i]:
            j = i
            while j < n and mask[j]: j += 1
            if j - i >= min_len: out.append((i, j - 1))
            i = j
        else: i += 1
    return out

def om_at(local):
    h = pd.Timestamp(local).round('h')
    if h not in om.index: return {}
    r = om.loc[h]
    f = lambda k: (None if pd.isna(r[k]) else float(r[k]))
    return dict(swell_H_m=f('swell_wave_height'), swell_T_s=f('swell_wave_period'), swell_dir_deg=f('swell_wave_direction'),
                sec_swell_H_m=f('secondary_swell_wave_height'), sec_swell_T_s=f('secondary_swell_wave_period'),
                sec_swell_dir_deg=f('secondary_swell_wave_direction'), Hs_total_m=f('wave_height'), T_mean_s=f('wave_period'),
                dir_mean_deg=f('wave_direction'), om_hour_local=str(h))

good = WL[WL.good == 1]
rows = []; bgstat = {}
for sid, gs in good.groupby('scene'):
    k = SIDS.index(sid)
    for beach, gb in gs.groupby('beach'):
        js = [TIDS.index(t) for t in T if T[t]['beach'] == beach]
        far = (XS >= 300)
        N = SAMP[k, js][:, iN][:, far].ravel(); Bv = SAMP[k, js][:, iB][:, far].ravel()
        N = N[np.isfinite(N)]; Bv = Bv[np.isfinite(Bv)]
        p20, p50 = np.percentile(N, [20, 50]); b20, b50 = np.percentile(Bv, [20, 50])
        thrN = p20 + max(0.03, 6 * (p50 - p20) / 0.84); thrB = b20 + 0.03
        bgstat[(sid, beach)] = (thrN, thrB, p20, b20)
        for _, r in gb.iterrows():
            j = TIDS.index(r.transect); pr = PR.get(r.transect, {})
            nir = SAMP[k, j, iN]; blu = SAMP[k, j, iB]; red = SAMP[k, j, iR]; swi = SAMP[k, j, iW]
            with np.errstate(invalid='ignore', divide='ignore'):
                ww = (nir > thrN) & (blu > thrB) & ((blu - red) / (blu + red) > -0.08) & (swi < 0.06)
            xw = float(r.xw_ndwi25)
            xfit = pr['linear']['x_at_z0_m'] - r.tide_m / pr['linear']['tanb'] if 'linear' in pr else np.nan
            xref = np.nanmin([xw, xfit]) - 10
            keep = np.zeros(len(XS), bool)
            for a, b in runs(ww): keep[a:b + 1] = True
            # inner band connected to xref
            i0 = int(np.searchsorted(XS, xref)); inner_edge = np.nan
            cand = [(a, b) for a, b in runs(keep) if XS[b] >= xref and XS[a] <= xref + 20]
            if cand:
                a, b = cand[0]; edge = b
                for a2, b2 in runs(keep):
                    if a2 > edge and XS[a2] - XS[edge] <= 20: edge = b2
                inner_edge = float(XS[edge])
            beachww = keep & ~REEFNEAR[r.transect] & (XS >= xref) & (XS <= xref + 500)
            outer = float(XS[np.where(beachww)[0].max()]) if beachww.any() else np.nan
            reef_ww = bool((keep & REEFNEAR[r.transect]).any())
            iw = inner_edge - xw if np.isfinite(inner_edge) else np.nan
            ow = outer - xw if np.isfinite(outer) else np.nan
            iw_fit = inner_edge - xfit if np.isfinite(inner_edge) else np.nan
            fmt = lambda v: ('<20' if (not np.isfinite(v) or v < 20) else round(v, 0))
            rec = dict(scene=sid, datetime_utc=r.datetime_utc, datetime_local=r.datetime_local, transect=r.transect, beach=beach,
                       tide_m=r.tide_m, tide_ft=r.tide_ft, xw_m=round(xw, 1), xw_fit_m=round(float(xfit), 1),
                       inner_width_m=fmt(iw), inner_width_ft=(fmt(iw) if fmt(iw) == '<20' else round(iw * L.M2FT, 0)),
                       inner_width_m_num=round(max(iw, 0), 1) if np.isfinite(iw) else 0.0,
                       inner_width_from_fit_m=round(iw_fit, 1) if np.isfinite(iw_fit) else '',
                       outer_ww_x_m=round(outer, 1) if np.isfinite(outer) else '',
                       outer_ww_from_wl_m=fmt(ow), outer_ww_from_wl_ft=(fmt(ow) if fmt(ow) == '<20' else round(ow * L.M2FT, 0)),
                       outer_ww_from_wl_m_num=round(max(ow, 0), 1) if np.isfinite(ow) else 0.0,
                       reef_ww_on_transect=int(reef_ww), thr_nir=round(thrN, 4), thr_blue=round(thrB, 4))
            rec.update(om_at(r.datetime_local)); rows.append(rec)
cols = list(dict.fromkeys(k for r in rows for k in r))
with open(os.path.join(L.HERE, 'surf_width.csv'), 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=cols); w.writeheader(); w.writerows(rows)
print('surf rows', len(rows))

# ---------------- reef patches: 2-D whitewater fraction ----------------
r0, c0, H, W = L.win_rc(10)
ee = L.WIN_E0 + (np.arange(W) + 0.5) * 10; nn = L.WIN_N1 - (np.arange(H) + 0.5) * 10
E, Nn = np.meshgrid(ee, nn)
PM = {}
for kx, poly in PATCH.items():
    d = seg_dist(E, Nn, poly); PM[kx] = d < (30 if kx == 'Rloop' else 50)
reef_rows = []
for sid in sorted(set(good.scene)):
    if (sid, 'samara') not in bgstat: continue
    it = SC[sid]['item']; thrN, thrB, _, _ = bgstat[(sid, 'samara')]
    nir = L.reflectance(it, 'nir'); blu = L.reflectance(it, 'blue'); red = L.reflectance(it, 'red'); scl = L.read_band(it, 'scl')
    swi = np.repeat(np.repeat(L.reflectance(it, 'swir16'), 2, 0), 2, 1)[:H, :W]
    scl10 = np.repeat(np.repeat(scl, 2, 0), 2, 1)[:H, :W]
    with np.errstate(invalid='ignore', divide='ignore'):
        ww = (nir > thrN) & (blu > thrB) & ((blu - red) / (blu + red) > -0.08) & (swi < 0.06)
    s = SC[sid]; rec = dict(scene=sid, datetime_local=s['datetime_local'], tide_m=s['tide_m'], tide_ft=round(s['tide_m'] * L.M2FT, 2))
    rec.update({k: v for k, v in om_at(s['datetime_local']).items() if k in ('swell_H_m', 'swell_T_s', 'swell_dir_deg', 'Hs_total_m', 'sec_swell_H_m', 'sec_swell_dir_deg')})
    for kx, m in PM.items():
        cl = np.isin(scl10[m], [3, 8, 9, 10]).mean()
        frac = float(ww[m].mean()); npx = int(ww[m].sum())
        rec[f'{kx}_ww_frac'] = round(frac, 3)
        rec[f'{kx}_breaking'] = ('cloud' if cl > 0.2 else ('strong' if frac >= 0.2 else ('yes' if (npx >= 3 and frac >= 0.05) else 'no')))
    reef_rows.append(rec)
cols = list(dict.fromkeys(k for r in reef_rows for k in r))
with open(os.path.join(L.HERE, 'reef_breaking.csv'), 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=cols); w.writeheader(); w.writerows(reef_rows)
print('reef rows', len(reef_rows))
