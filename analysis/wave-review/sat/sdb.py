"""Task 4: relative satellite-derived bathymetry (Stumpf log-ratio) seaward of the low-tide waterline.
Usage (from sat/): ../.venv/bin/python -I sdb.py   -> sdb_profiles.csv, sdb.json, data/sdb_ratio_median.npy, quicklooks/sdb_*.png
Scenes: non-glinted scenes used for waterlines, further restricted to CALM and CLEAR:
   calm  = >= 80 % of that scene's Samara transects have an inner surf width < 20 m (little foam);
   clear = bay-water green reflectance (median, transect samples 300-600 m) below the all-scene 50th percentile.
Per scene: R = ln(1000*blue)/ln(1000*green) (Stumpf et al. 2003, n = 1000) on the 10 m grid; masked where whitewater
(the surf.py test), land/intertidal (NDWI < 0.2), SCL cloud/shadow, or reflectance <= 0.001. Median over scenes.
Because scenes are at different tides, the median ratio mixes water depths differing by up to ~2.7 m; the ratio also
depends on bottom type (dark reef rock vs bright sand), so it is a RELATIVE index only.
Control check: depth/out/csb_points.csv (crowd-sourced soundings, QC ok, another helper's product, z_mllw) and
depth/out/icesat2_points.csv (grades A/B) are binned to the 10 m grid; a linear z = a + b R fit is reported with r and RMS,
and used only if |r| >= 0.7 over >= 30 control pixels spanning >= 3 m of depth. The calibration applied to the transects
uses CSB pixels shallower than 10 m (both bays); ICESat-2 A/B pixels are held out as an independent check. Output depths are [E]."""
import sys, os, json, csv
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

SW = pd.read_csv(os.path.join(L.HERE, 'surf_width.csv'))
SCN = pd.read_csv(os.path.join(L.HERE, 'scenes.csv')).set_index('id')
PR = json.load(open(os.path.join(L.HERE, 'profiles.json')))['transects']
SC = {s['id']: s for s in json.load(open(os.path.join(L.DATA, 'scenes_all.json')))}
Z = np.load(os.path.join(L.DATA, 'sampled.npz')); SIDS = list(Z['scenes']); XS = Z['xs']
used = SCN[(SCN.used == 1) & (SCN.glint_swir <= 0.035)].index
m = (XS >= 300) & (XS <= 600)
green_bay = {s: float(np.nanmedian(Z['samp'][SIDS.index(s), :, 1][:, m])) for s in used}
g50 = np.median(list(green_bay.values()))
calm = SW[SW.beach == 'samara'].groupby('scene').inner_width_m.apply(lambda v: (v == '<20').mean())
sel = [s for s in used if green_bay[s] < g50 and calm.get(s, 0) >= 0.8]
print('scenes used for SDB:', len(sel), 'of', len(used), '(calm & clear)')
r0, c0, H, W = L.win_rc(10)
ee = L.WIN_E0 + (np.arange(W) + 0.5) * 10; nn = L.WIN_N1 - (np.arange(H) + 0.5) * 10
stack = []
for s in sel:
    it = SC[s]['item']
    B, G, R, N = (L.reflectance(it, b) for b in ('blue', 'green', 'red', 'nir'))
    Sw = np.repeat(np.repeat(L.reflectance(it, 'swir16'), 2, 0), 2, 1)[:H, :W]
    scl = np.repeat(np.repeat(L.read_band(it, 'scl'), 2, 0), 2, 1)[:H, :W]
    with np.errstate(invalid='ignore', divide='ignore'):
        ndwi = (G - N) / (G + N)
        bgN = np.nanpercentile(N[ndwi > 0.3], 20); bgB = np.nanpercentile(B[ndwi > 0.3], 20)
        ww = (N > bgN + 0.03) & (B > bgB + 0.03) & ((B - R) / (B + R) > -0.08) & (Sw < 0.06)
        ratio = np.log(1000 * B) / np.log(1000 * G)
    bad = ww | (ndwi < 0.2) | np.isin(scl, [3, 8, 9, 10]) | (B <= 0.001) | (G <= 0.001) | ~np.isfinite(ratio)
    ratio[bad] = np.nan; stack.append(ratio.astype(np.float32))
stack = np.array(stack)
med = np.nanmedian(stack, 0); cnt = np.isfinite(stack).sum(0)
iqr = np.nanpercentile(stack, 75, 0) - np.nanpercentile(stack, 25, 0)
np.save(os.path.join(L.DATA, 'sdb_ratio_median.npy'), med)

# ---- control points ----
DEP = os.path.join(L.HERE, '..', 'depth', 'out')
ctl = []
if os.path.exists(os.path.join(DEP, 'csb_points.csv')):
    c = pd.read_csv(os.path.join(DEP, 'csb_points.csv'), usecols=['lat', 'lon', 'qc', 'z_mllw_m', 'bay', 'platform'])
    c = c[c.qc == 'ok']; c['src'] = 'csb'; ctl.append(c[['lat', 'lon', 'z_mllw_m', 'bay', 'src']])
if os.path.exists(os.path.join(DEP, 'icesat2_points.csv')):
    c = pd.read_csv(os.path.join(DEP, 'icesat2_points.csv'))
    c = c[c.grade.isin(['A', 'B'])]; c['src'] = 'icesat2'; ctl.append(c[['lat', 'lon', 'z_mllw_m', 'bay', 'src']])
res = {'n_scenes': len(sel), 'scenes': sel}
if ctl:
    C = pd.concat(ctl)
    e, n = L.utm(C.lat.values, C.lon.values)
    C['col'] = np.floor((e - L.WIN_E0) / 10).astype(int); C['row'] = np.floor((L.WIN_N1 - n) / 10).astype(int)
    C = C[(C.col >= 0) & (C.col < W) & (C.row >= 0) & (C.row < H)]
    P = C.groupby(['src', 'bay', 'row', 'col']).agg(z=('z_mllw_m', 'median'), n=('z_mllw_m', 'size')).reset_index()
    P['ratio'] = med[P.row, P.col]; P['cnt'] = cnt[P.row, P.col]
    P = P[np.isfinite(P.ratio) & (P.cnt >= 3)]
    P.to_csv(os.path.join(L.HERE, 'sdb_control_pixels.csv'), index=False)
    fits = {}
    for key, g in list(P.groupby(['bay', 'src'])) + [(('all', 'all'), P)]:
        key = '_'.join(key) if isinstance(key, tuple) else key
        if len(g) < 10: fits[key] = dict(n=int(len(g))); continue
        b, a = np.polyfit(g.ratio, g.z, 1); rr = np.corrcoef(g.ratio, g.z)[0, 1]
        fits[key] = dict(n=int(len(g)), a=round(float(a), 2), b=round(float(b), 2), r=round(float(rr), 3),
                         rms_m=round(float(np.sqrt(np.mean((g.z - (a + b * g.ratio)) ** 2))), 2),
                         z_range=[round(float(g.z.min()), 2), round(float(g.z.max()), 2)],
                         usable=bool(abs(rr) >= 0.7 and len(g) >= 30 and g.z.max() - g.z.min() >= 3))
    res['control_fits'] = fits
    # shallow calibration actually used: CSB pixels with z > -10 m (both bays); ICESat-2 A/B held out as a check
    g = P[(P.src == 'csb') & (P.z > -10)]
    cb, ca = np.polyfit(g.ratio, g.z, 1)
    hold = P[P.src == 'icesat2']; pr_ = ca + cb * hold.ratio
    CAL = dict(a=round(float(ca), 2), b=round(float(cb), 2), n=int(len(g)), r=round(float(np.corrcoef(g.ratio, g.z)[0, 1]), 3),
               rms_m=round(float(np.sqrt(np.mean((g.z - (ca + cb * g.ratio)) ** 2))), 2),
               ratio_range=[round(float(g.ratio.min()), 3), round(float(g.ratio.max()), 3)], z_range=[round(float(g.z.min()), 2), round(float(g.z.max()), 2)],
               icesat2_check=dict(n=int(len(hold)), bias_m=round(float((pr_ - hold.z).mean()), 2), rms_m=round(float(np.sqrt(((pr_ - hold.z) ** 2).mean())), 2)))
    res['calibration_used'] = CAL
    print(json.dumps(fits, indent=1)); print('CAL', CAL)
    fig, ax = plt.subplots(figsize=(6, 4.5))
    for (bay, src), g in P.groupby(['bay', 'src']):
        ax.scatter(g.ratio, g.z, s=8, label=f'{bay} {src} (n={len(g)})')
    ax.set_xlabel('median Stumpf ratio ln(1000B)/ln(1000G)'); ax.set_ylabel('control depth z (m MLLW)'); ax.legend(fontsize=7); ax.grid(alpha=.3)
    fig.tight_layout(); fig.savefig(os.path.join(L.HERE, 'quicklooks', 'sdb_control.png'), dpi=80); plt.close(fig)

# ---- transect profiles ----
rows = []
T = L.load_transects()
for t in T:
    p = PR.get(t['id'], {})
    if 'linear' not in p: continue
    e, n = L.transect_utm(t)
    rv = L.nearest(np.nan_to_num(med, nan=-9), e, n, 10).astype(float); rv[rv < -8] = np.nan
    iv = L.nearest(np.nan_to_num(iqr, nan=-9), e, n, 10).astype(float); iv[iv < -8] = np.nan
    x_lo = p['x_range_m'][1]
    for x in np.arange(0, 601, 20):
        i = np.searchsorted(XS, x_lo + x)
        if i >= len(XS): break
        w = slice(max(0, i - 5), i + 5)
        rows.append(dict(transect=t['id'], beach=t['beach'], dist_from_lowtide_wl_m=int(x), x_m=round(float(x_lo + x), 1),
                         ratio_median=round(float(np.nanmedian(rv[w])), 4) if np.isfinite(rv[w]).any() else '',
                         ratio_iqr=round(float(np.nanmedian(iv[w])), 4) if np.isfinite(iv[w]).any() else ''))
        rq = rows[-1]['ratio_median']
        if rq != '' and 'calibration_used' in res:
            zc = CAL['a'] + CAL['b'] * rq
            rows[-1]['z_sdb_mllw_m_E'] = round(zc, 2); rows[-1]['z_sdb_mllw_ft_E'] = round(zc * L.M2FT, 1)
            rows[-1]['extrapolated'] = int(not (CAL['ratio_range'][0] <= rq <= CAL['ratio_range'][1]))
        else:
            rows[-1]['z_sdb_mllw_m_E'] = ''; rows[-1]['z_sdb_mllw_ft_E'] = ''; rows[-1]['extrapolated'] = ''
with open(os.path.join(L.HERE, 'sdb_profiles.csv'), 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
json.dump(res, open(os.path.join(L.HERE, 'sdb.json'), 'w'), indent=1)
# map + profile plots
fig, axs = plt.subplots(1, 2, figsize=(14, 4.5), gridspec_kw=dict(width_ratios=[1.6, 1]))
im = axs[0].imshow(med, extent=[L.WIN_E0, L.WIN_E1, L.WIN_N0, L.WIN_N1], cmap='viridis', vmin=np.nanpercentile(med, 2), vmax=np.nanpercentile(med, 98))
fig.colorbar(im, ax=axs[0], label='median Stumpf ratio (higher = deeper, relative)'); axs[0].set_title(f'median over {len(sel)} calm clear scenes')
D = pd.DataFrame(rows); D['ratio_median'] = pd.to_numeric(D.ratio_median, errors='coerce')
for tid in ['S_W500', 'S_town', 'S_E500', 'C_W200', 'C_mid', 'C_Epin']:
    g = D[D.transect == tid]; axs[1].plot(g.dist_from_lowtide_wl_m, g.ratio_median, label=tid)
axs[1].set_xlabel('m seaward of the lowest measured waterline'); axs[1].set_ylabel('median Stumpf ratio'); axs[1].legend(fontsize=7); axs[1].grid(alpha=.3)
fig.tight_layout(); fig.savefig(os.path.join(L.HERE, 'quicklooks', 'sdb_map_profiles.png'), dpi=80); plt.close(fig)
