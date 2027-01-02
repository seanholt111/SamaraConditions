"""Task 2: waterline position per scene per transect, three water indices for comparison.
Usage (from sat/): ../.venv/bin/python -I waterline.py   -> waterlines.csv, data/sampled.npz, scenes.csv
Per scene: reflectance windows (cached), co-registration shift from data/coreg.json (applied when peak > 0.5),
scene QA: glint/haze = median SWIR1 over open water (transect samples 400-800 m) > 0.035.
Per transect: bands sampled bilinearly every 2 m from -200 to +800 m (after shifting by the scene offset);
SCL (nearest) cloud/shadow/cirrus fraction over -200..+300 m; indices
   NDWI  = (green - nir)/(green + nir)          (McFeeters; 10 m)
   MNDWI = (green - swir16)/(green + swir16)    (Xu; swir16 is 20 m)
   NIR   = -nir  (sign flipped so 'water' is high for all three)
Threshold per scene and beach = Otsu on the pooled non-vegetated (NDVI < 0.3) samples from -200 to +300 m over all
the beach's transects (CoastSat-style sand/water split), clipped to a plausible range.
Waterline = the most landward upward crossing (land -> water going seaward) in -180..+350 m that has >= 80 % water
samples in the next 50 m and a land-side mean below threshold over the previous 20 m; sub-pixel by linear
interpolation between the 2 m samples.
PRIMARY index = 'ndwi25': NDWI threshold 25 % of the way from the local sand level to the bay-water level (catches the
thin swash film, which Otsu-NDWI misses on surf days). QA 'good' uses the primary index. Contrast QA: median index 30-100 m seaward minus 10-50 m landward > 0.15
(NDWI/MNDWI) or > 0.03 reflectance (NIR)."""
import sys, os, json, csv, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L

GLINT_SWIR = 0.035
PRIMARY = 'ndwi25'   # chosen after visual checks (see NOTES.md); 'ndwi' (Otsu) kept as the seaward-edge alternative
S = [s for s in json.load(open(os.path.join(L.DATA, 'scenes_all.json'))) if s['cloud_corridor'] < 0.4]
ALL = json.load(open(os.path.join(L.DATA, 'scenes_all.json')))
CO = json.load(open(os.path.join(L.DATA, 'coreg.json')))
T = L.load_transects()
BANDS = ['blue', 'green', 'red', 'nir', 'swir16']
XS = L.XS; NX = len(XS)

def otsu(v, lo, hi):
    v = v[np.isfinite(v)]
    if v.size < 50: return np.nan
    h, e = np.histogram(v, bins=128); c = 0.5 * (e[1:] + e[:-1]); p = h / h.sum()
    w0 = np.cumsum(p); w1 = 1 - w0; m = np.cumsum(p * c); mt = m[-1]
    with np.errstate(divide='ignore', invalid='ignore'):
        sb = (mt * w0 - m) ** 2 / (w0 * w1)
    return float(np.clip(c[np.nanargmax(sb)], lo, hi))

def crossing(I, t, contrast_min):
    ok = np.isfinite(I)
    i0 = np.searchsorted(XS, -180); i1 = np.searchsorted(XS, 350)
    for i in range(max(i0, 10), i1):
        if not (ok[i] and ok[i + 1]): continue
        if I[i] < t <= I[i + 1]:
            nxt = I[i + 1:i + 26]; prv = I[i - 10:i + 1]
            if np.mean(nxt >= t) < 0.8 or np.nanmean(prv) >= t: continue
            x = XS[i] + (t - I[i]) / (I[i + 1] - I[i]) * (XS[i + 1] - XS[i])
            sea = np.nanmedian(I[(XS > x + 30) & (XS < x + 100)]); land = np.nanmedian(I[(XS > x - 50) & (XS < x - 10)])
            return float(x), float(sea - land), bool(sea - land > contrast_min)
    return np.nan, np.nan, False

if __name__ == '__main__':
    tE = []; tN = []
    for t in T:
        e, n = L.transect_utm(t); tE.append(e); tN.append(n)
    tE = np.array(tE); tN = np.array(tN)
    SAMP = np.full((len(S), len(T), len(BANDS), NX), np.nan, np.float32)
    SCLS = np.zeros((len(S), len(T), NX), np.uint8)
    rows = []; scene_rows = []
    beach = np.array([t['beach'] for t in T])
    for k, s in enumerate(S):
        it = s['item']; co = CO.get(s['id'], {})
        use_shift = co.get('peak') is not None and co['peak'] > 0.5 and not co.get('at_edge')
        dx, dy = (co['dx'], co['dy']) if use_shift else (0.0, 0.0)
        R = {b: L.reflectance(it, b) for b in BANDS}; scl = L.read_band(it, 'scl')
        for j in range(len(T)):
            e = tE[j] + dx; n = tN[j] + dy
            for bi, b in enumerate(BANDS):
                SAMP[k, j, bi] = L.bilinear(R[b], e, n, L.RES[b])
            SCLS[k, j] = L.nearest(scl, e, n, 20)
        Bl, G, Rd, N, W = [SAMP[k, :, i] for i in range(5)]
        with np.errstate(divide='ignore', invalid='ignore'):
            IDX = {'ndwi': (G - N) / (G + N), 'mndwi': (G - W) / (G + W), 'nir': -N}
            ndvi = (N - Rd) / (N + Rd)
        glint = float(np.nanmedian(W[:, XS >= 400]))
        glinted = glint > GLINT_SWIR
        corr = (XS >= -200) & (XS <= 300)
        thr = {}
        for b in ('samara', 'carrillo'):
            m = (beach == b)[:, None] & corr[None, :] & (ndvi < 0.3)
            thr[b] = {'ndwi': otsu(IDX['ndwi'][m], 0.0, 0.4), 'mndwi': otsu(IDX['mndwi'][m], 0.0, 0.5),
                      'nir': otsu(IDX['nir'][m], -0.12, -0.03)}
        when = dt.datetime.fromisoformat(it['datetime'].replace('Z', '+00:00'))
        for j, t in enumerate(T):
            sc = SCLS[k, j][corr]
            cloudf = float(np.isin(sc, [3, 8, 9, 10]).mean()); nodata = float(np.isin(sc, [0, 1]).mean())
            r = dict(scene=s['id'], datetime_utc=it['datetime'], datetime_local=(when - dt.timedelta(hours=6)).strftime('%Y-%m-%dT%H:%M'),
                     transect=t['id'], beach=t['beach'], tide_m=s['tide_m'], tide_ft=round(s['tide_m'] * L.M2FT, 3),
                     cloud_frac=round(cloudf, 3), nodata_frac=round(nodata, 3), glint_swir=round(glint, 4),
                     shift_e=dx, shift_n=dy)
            # foam-robust variant: MNDWI threshold at 70 % of the way from the sand level (median of non-vegetated
            # samples landward of the NDWI waterline) to the bay-water level (median 150-400 m seaward)
            I = IDX['mndwi'][j]; xn = crossing(IDX['ndwi'][j], thr[t['beach']]['ndwi'], 0.15)[0]
            if np.isfinite(xn):
                lm = (XS < xn - 20) & (XS > xn - 120) & (ndvi[j] < 0.3); wm = (XS > 150) & (XS < 400)
                thr_hi = np.nanmedian(I[lm]) + 0.7 * (np.nanmedian(I[wm]) - np.nanmedian(I[lm])) if lm.sum() > 5 else np.nan
            else:
                thr_hi = np.nan
            thr[t['beach']]['mndwihi'] = thr_hi
            # level-based NDWI thresholds: fraction f of the way from the sand level (median NDWI of non-vegetated
            # samples 30-150 m landward of the Otsu crossing) to the bay-water level (median 150-400 m seaward)
            J = IDX['ndwi'][j]
            for f_, nm_ in ((0.25, 'ndwi25'), (0.5, 'ndwi50')):
                if np.isfinite(xn):
                    lm = (XS < xn - 30) & (XS > xn - 150) & (ndvi[j] < 0.3); wm = (XS > 150) & (XS < 400)
                    thr[t['beach']][nm_] = (np.nanmedian(J[lm]) + f_ * (np.nanmedian(J[wm]) - np.nanmedian(J[lm]))) if lm.sum() > 5 else np.nan
                else:
                    thr[t['beach']][nm_] = np.nan
            for nm in ('ndwi', 'mndwi', 'nir', 'mndwihi', 'ndwi25', 'ndwi50'):
                src = IDX['mndwi'][j] if nm == 'mndwihi' else (J if nm.startswith('ndwi') else IDX[nm][j])
                if not np.isfinite(thr[t['beach']][nm]):
                    x, c, okc = np.nan, np.nan, False
                else:
                    x, c, okc = crossing(src, thr[t['beach']][nm], 0.03 if nm == 'nir' else (0.10 if nm == 'ndwi25' else 0.15))
                r[f'xw_{nm}'] = round(x, 1) if np.isfinite(x) else ''
                r[f'thr_{nm}'] = round(thr[t['beach']][nm], 3); r[f'contrast_{nm}'] = round(c, 3) if np.isfinite(c) else ''
                r[f'ok_{nm}'] = int(bool(okc) and np.isfinite(x))
            # cloud test in a window around the primary waterline (SCL over-flags bright sand as cloud and wet sand as shadow)
            xp = r[f'xw_{PRIMARY}']
            if xp != '':
                wm = (XS >= xp - 60) & (XS <= xp + 150); sw_ = SCLS[k, j][wm]
                cl_w = float(np.isin(sw_, [8, 9, 10]).mean()); sh_w = float((sw_ == 3).mean())
            else:
                cl_w = sh_w = 1.0
            r['cloud_wl'] = round(cl_w, 3); r['shadow_wl'] = round(sh_w, 3)
            cloudy = cl_w > 0.1 or sh_w > 0.2
            r['good'] = int(r[f'ok_{PRIMARY}'] and not cloudy and nodata < 0.01 and not glinted)
            r['reject'] = ';'.join(n for n, c in [('cloud', cloudy), ('nodata', nodata >= 0.01), ('glint', glinted),
                                                  ('no_crossing', not r[f'ok_{PRIMARY}'])] if c)
            rows.append(r)
        scene_rows.append(dict(id=s['id'], collection=s['collection'], datetime_utc=s['datetime_utc'], datetime_local=s['datetime_local'],
                               cloud_tile=s['cloud_tile'], cloud_corridor=s['cloud_corridor'], tide_m=s['tide_m'],
                               tide_ft=round(s['tide_m'] * L.M2FT, 3), glint_swir=round(glint, 4),
                               shift_e=dx, shift_n=dy, coreg_peak=co.get('peak'),
                               n_good_transects=sum(r['good'] for r in rows if r['scene'] == s['id'])))
        if k % 25 == 0: print(k, s['id'], 'glint %.3f' % glint, thr)
    np.savez_compressed(os.path.join(L.DATA, 'sampled.npz'), samp=SAMP, scl=SCLS, xs=XS,
                        scenes=np.array([s['id'] for s in S]), transects=np.array([t['id'] for t in T]), bands=np.array(BANDS))
    with open(os.path.join(L.HERE, 'waterlines.csv'), 'w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
    # scenes.csv: all searched dates; 'used' = contributes >= 1 good waterline
    used = {r['id']: r for r in scene_rows}
    with open(os.path.join(L.HERE, 'scenes.csv'), 'w', newline='') as f:
        fn = ['id', 'collection', 'datetime_utc', 'datetime_local', 'cloud_tile', 'cloud_corridor', 'tide_m', 'tide_ft',
              'glint_swir', 'shift_e', 'shift_n', 'coreg_peak', 'n_good_transects', 'used', 'reason']
        w = csv.DictWriter(f, fieldnames=fn); w.writeheader()
        for s in ALL:
            r = used.get(s['id'])
            if r is None:
                r = dict(id=s['id'], collection=s['collection'], datetime_utc=s['datetime_utc'], datetime_local=s['datetime_local'],
                         cloud_tile=s['cloud_tile'], cloud_corridor=s['cloud_corridor'], tide_m=s['tide_m'],
                         tide_ft=round(s['tide_m'] * L.M2FT, 3), n_good_transects=0, used=0, reason='SCL cloud over corridor >= 0.4')
            else:
                r = dict(r); r['used'] = int(r['n_good_transects'] > 0)
                r['reason'] = '' if r['used'] else ('glint/haze' if r['glint_swir'] > GLINT_SWIR else 'no good transect')
            w.writerow(r)
    g = [r for r in rows if r['good']]
    print('rows', len(rows), 'good', len(g), 'scenes used', sum(1 for r in scene_rows if r['n_good_transects'] > 0))
