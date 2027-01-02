"""Transparent sea-surface / seafloor separation for ICESat-2 ATL03 photons in the two bays.
Run from depth/: ../.venv/bin/python -I icesat2_bathy.py
Inputs : out/icesat2_photons.pkl (icesat2_load.py).
Outputs: out/icesat2_points.csv (one row per along-track window with an accepted bottom), out/icesat2_windows.csv
(every water window with the test values and the reason), out/icesat2_tracks.csv (per-beam summary),
out/icesat2_surface_vs_tide.csv, out/plots/is2_<date>_<rgt>_<beam>.png

Method [E] (ATL24 classes need an Earthdata login, so none are used):
 1. Water photons = inside a bay box and seaward of the OSM coastline (dist_coast_m > 0).
 2. Sea surface: per beam, mode of photon heights (0.1 m bins) of water photons. Beams whose mode is outside
    8-14 m WGS84 ellipsoidal height (cloud tops; the geoid here is ~ +10-12 m) are skipped. Per window, the local
    surface S = median of photons within mode +-1.5 m (needs >= 10).  Heights are ATL03 h_ph (WGS84 ellipsoid).
 3. Background noise density lam: photons per (m height x m along-track) in the air slab S+5..S+40 m over water.
 4. Bottom: photons 1-40 m below S, in 80 m along-track windows (20 m step). 0.5 m histogram, then a 1.5 m running
    sum s3. Candidate = max of s3 whose centre is >= MIN_APP (2.5 m) below S. Accepted if
      a) s3 >= 7 and s3 >= noise3 + 5*sqrt(noise3), noise3 = lam*1.5*WIN (Poisson background);
      b) s3 >= 1.5 x the best s3 more than 2 m away (a single dominant layer);
      c) RISE test: s3 >= 2 x (the 1.5 m block directly shallower) + 2. Water-column backscatter (turbidity)
         produces a cloud whose density DECAYS downward from the surface; a seafloor makes density RISE.
    Bottoms shallower than MIN_APP (~1.9 m true) cannot be told apart from the surface tail and are not reported.
 4d. Continuity: keep a detection only if a detection in a non-overlapping window (|ds| between WIN and 2*WIN)
    of the same beam has an apparent depth within 2 m; else 'isolated'.
 5. ATLAS afterpulses lie ~0.5, ~2.3 and ~4.2 m below strong surface returns (ATL03 / ATL24 ATBDs): detections
    with apparent depth 2.0-2.7 or 3.9-4.6 m are flagged 'afterpulse?' and not counted.
 6. Refraction: depth = apparent depth x 0.7416 (n ~ 1.34, near-nadir; Parrish et al. 2019). Horizontal
    refraction shift (< 1 m here) ignored.
 7. z_mllw = tide(Puntarenas 9684403 prediction, MLLW, at the estimated crossing time) - depth."""
import os, sys
import numpy as np, pandas as pd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

REFR = 0.7416; WIN = 80.0; STEP = 20.0; BIN = 0.5
MIN_APP = 2.5
SURF_OK = (8.0, 14.0)
df = pd.read_pickle(os.path.join(D.OUT, 'icesat2_photons.pkl'))
os.makedirs(os.path.join(D.OUT, 'plots'), exist_ok=True)
x, y = D.G.xy(df.lat.values, df.lon.values); df['x'] = x; df['y'] = y


def along(g):
    X = np.c_[g.x.values, g.y.values]; c = X.mean(0); v = np.linalg.svd(X - c, full_matrices=False)[2][0]
    if v[1] < 0: v = -v
    return (X - c) @ v


def test_window(sub, S, lam):
    edges = np.arange(S - 40, S - 1.0 + 1e-9, BIN)
    hb, _ = np.histogram(sub.h, bins=edges)
    s3 = np.convolve(hb, [1, 1, 1], mode='same').astype(float)      # centre bin +-1 -> 1.5 m
    centres = edges[:-1] + BIN / 2
    allowed = centres <= S - MIN_APP
    if not allowed.any(): return None
    k = int(np.where(allowed, s3, -1).argmax()); c = s3[k]
    noise3 = lam * 1.5 * WIN
    far = np.abs(centres - centres[k]) > 2.0
    second = float(s3[far].max()) if far.any() else 0.0
    above = float(s3[k + 3]) if k + 3 < len(s3) else 0.0
    ok = (c >= 7) and (c >= noise3 + 5 * np.sqrt(max(noise3, 0.04))) and (c >= 1.5 * second) and (c >= 2 * above + 2)
    return dict(peak3=c, noise3=round(noise3, 2), second3=second, above3=above, peak_h=centres[k], ok=ok)


tracks = []; wins = []; pts = []; surf_rows = []
for (date, rgt, beam), g in df.groupby(['date', 'rgt', 'beam']):
    g = g.copy(); g['s'] = along(g)
    wat = g[(g.bay != '') & (g.dist_coast_m > 0)]
    if len(wat) < 50: continue
    t_utc = g.t_utc.iloc[0]
    hist, edges = np.histogram(wat.h, bins=np.arange(-20, 40, 0.1))
    mode = edges[hist.argmax()] + 0.05
    air = wat[(wat.h > mode + 5) & (wat.h < mode + 40)]
    lam = len(air) / (35.0 * max(wat.s.max() - wat.s.min(), 1.0))
    tide = float(D.tide_at(np.array([np.datetime64(t_utc, 's')]))[0])
    near = wat[(wat.h > mode - 1.5) & (wat.h < mode + 1.5)]
    surf_ok = SURF_OK[0] <= mode <= SURF_OK[1]
    surf_rows.append(dict(date=date, rgt=rgt, beam=beam, t_utc=str(t_utc), surface_ok=surf_ok, surface_mode_h=round(mode, 2),
                          surface_median_h=round(float(near.h.median()), 3) if len(near) else np.nan, n_surface=len(near),
                          tide_mllw_pred=round(tide, 3)))
    beam_rows = []
    for s0 in (np.arange(wat.s.min(), wat.s.max() - WIN / 2, STEP) if surf_ok else []):
        w = wat[(wat.s >= s0) & (wat.s < s0 + WIN)]
        if len(w) == 0: continue
        row = dict(date=date, rgt=rgt, beam=beam, s0=round(s0, 1), n=len(w), lat=float(w.lat.median()), lon=float(w.lon.median()),
                   bay=w.bay.mode().iloc[0], dist_coast_m=float(w.dist_coast_m.median()), dist_beach_m=float(w.dist_beach_m.median()))
        sw = w[(w.h > mode - 1.5) & (w.h < mode + 1.5)]
        if len(sw) < 10: row['status'] = 'no surface'; wins.append(row); continue
        S = float(sw.h.median()); row['surface_h'] = S
        sub = w[(w.h < S - 1.0) & (w.h > S - 40)]; row['n_sub'] = len(sub)
        if len(sub) < 7: row['status'] = 'no bottom (too few sub-surface photons)'; wins.append(row); continue
        r = test_window(sub, S, lam)
        if r is None: row['status'] = 'no bottom'; wins.append(row); continue
        row.update({k: v for k, v in r.items() if k != 'ok'})
        if not r['ok']: row['status'] = 'no bottom (no significant rising layer)'; wins.append(row); continue
        bot = sub[(sub.h > r['peak_h'] - 0.75) & (sub.h < r['peak_h'] + 0.75)]
        bh = float(bot.h.median()); dap = S - bh; dep = dap * REFR
        flag = (2.0 <= dap <= 2.7) or (3.9 <= dap <= 4.6)
        row.update(status='afterpulse?' if flag else 'bottom', bottom_h=bh, depth_apparent_m=dap, depth_m=dep,
                   z_mllw_m=tide - dep, tide_mllw_m=tide, n_bottom=len(bot), noise=lam * 1.5 * WIN)
        wins.append(row); beam_rows.append(row)
    cand = [r for r in beam_rows if r['status'] == 'bottom']
    for r in cand:
        if not any(WIN <= abs(q['s0'] - r['s0']) <= 2 * WIN and abs(q['depth_apparent_m'] - r['depth_apparent_m']) <= 2.0 for q in cand):
            r['status'] = 'isolated'
    ndet = nflag = 0
    for r in beam_rows:
        if r['status'] == 'afterpulse?': nflag += 1
        if r['status'] != 'bottom': continue
        ndet += 1
        pts.append(dict(lat=round(r['lat'], 6), lon=round(r['lon'], 6), time_utc=str(t_utc), date=date, rgt=rgt, beam=beam,
                        surface_h=round(r['surface_h'], 2), bottom_h=round(r['bottom_h'], 2), depth_apparent_m=round(r['depth_apparent_m'], 2),
                        depth_m=round(r['depth_m'], 2), tide_mllw_m=round(tide, 2), z_mllw_m=round(r['z_mllw_m'], 2),
                        n_bottom_photons=r['n_bottom'], noise_expect=round(r['noise'], 2), dist_seaward_m=round(r['dist_coast_m'], 0),
                        dist_beach_m=round(r['dist_beach_m'], 0), bay=r['bay'], window_m=WIN))
    tracks.append(dict(date=date, rgt=rgt, beam=beam, t_utc=str(t_utc), surface_ok=surf_ok, bay=','.join(sorted(set(wat.bay))),
                       n_water_photons=len(wat), n_surface=len(near), surface_mode_h=round(mode, 2), noise_per_m2=round(lam, 4),
                       lon_med=round(float(wat.lon.median()), 5), min_dist_beach_m=round(float(wat.dist_beach_m.min()), 0),
                       max_dist_coast_m=round(float(wat.dist_coast_m.max()), 0), windows_bottom=ndet, windows_afterpulse=nflag,
                       n_bottom_photons=int(sum(r['n_bottom'] for r in beam_rows if r['status'] == 'bottom')), tide_mllw_m=round(tide, 2)))
    if len(near) < 30: continue
    fig, ax = plt.subplots(figsize=(11, 4.2))
    box = g[(g.lat > 9.845) & (g.lat < 9.895)]
    cmap = {1: '0.75', 2: '0.6', 3: 'tab:orange', 4: 'tab:green', 5: 'tab:blue', 0: '0.8'}
    for cf, gg in box.groupby('conf'):
        ax.scatter(gg.lat, gg.h - mode, s=1, c=cmap.get(cf, 'k'), label={1: 'noise', 2: 'buffer', 3: 'low', 4: 'medium', 5: 'high'}.get(cf, cf))
    for r in beam_rows:
        ax.plot(r['lat'], r['bottom_h'] - mode, {'bottom': 'r_', 'afterpulse?': 'm_', 'isolated': 'c_'}[r['status']], ms=9, mew=2)
    bs = box.sort_values('lat'); sg = np.sign(bs.dist_coast_m.values); la = bs.lat.values
    for i in np.where(np.diff(sg) != 0)[0]: ax.axvline(la[i], color='k', lw=0.6, ls=':')
    ax.set_ylim(-25, 12); ax.set_xlim(9.845, 9.895)
    ax.set_xlabel('latitude (deg N)  -  dotted = OSM coastline crossings'); ax.set_ylabel('h - sea-surface mode (m, apparent)')
    ax.set_title(f'ICESat-2 ATL03 {date} RGT {rgt} {beam} ~{str(t_utc)[11:16]} UTC lon~{wat.lon.median():.4f} '
                 f'{",".join(sorted(set(wat.bay)))}  red=bottom cyan=isolated magenta=afterpulse band (apparent, before refraction)', fontsize=8)
    ax.legend(markerscale=6, fontsize=7, loc='lower left', ncol=5)
    fig.tight_layout(); fig.savefig(os.path.join(D.OUT, 'plots', f'is2_{date}_{rgt:04d}_{beam}.png'), dpi=110); plt.close(fig)

T = pd.DataFrame(tracks); T['pair'] = T.beam.str[:3]; T['strength'] = ''
for (d, r, p), gg in T.groupby(['date', 'rgt', 'pair']):
    if len(gg) == 2:
        ratio = gg.n_surface.max() / max(gg.n_surface.min(), 1)
        T.loc[gg.n_surface.idxmax(), 'strength'] = 'strong' if ratio > 2 else 'strong?'
        T.loc[gg.n_surface.idxmin(), 'strength'] = 'weak' if ratio > 2 else 'weak?'
T.to_csv(os.path.join(D.OUT, 'icesat2_tracks.csv'), index=False)
W = pd.DataFrame(wins); W.to_csv(os.path.join(D.OUT, 'icesat2_windows.csv'), index=False)
pd.DataFrame(surf_rows).to_csv(os.path.join(D.OUT, 'icesat2_surface_vs_tide.csv'), index=False)
cols = ['lat', 'lon', 'time_utc', 'date', 'rgt', 'beam', 'surface_h', 'bottom_h', 'depth_apparent_m', 'depth_m', 'tide_mllw_m', 'z_mllw_m',
        'n_bottom_photons', 'noise_expect', 'dist_seaward_m', 'dist_beach_m', 'bay', 'window_m']
PT = pd.DataFrame(pts, columns=cols); PT.to_csv(os.path.join(D.OUT, 'icesat2_points.csv'), index=False)
pd.set_option('display.width', 250)
print(T[['date', 'rgt', 'beam', 'strength', 't_utc', 'surface_ok', 'bay', 'n_water_photons', 'n_surface', 'noise_per_m2', 'lon_med',
         'min_dist_beach_m', 'windows_bottom', 'windows_afterpulse', 'n_bottom_photons']].to_string())
print('\nwindow status counts by bay:\n', W.groupby(['bay', 'status']).size().to_string())
print('\naccepted bottom windows:', len(PT))
if len(PT):
    print(PT.groupby(['bay', 'date', 'rgt', 'beam']).agg(n=('depth_m', 'size'), dmin=('depth_m', 'min'), dmax=('depth_m', 'max'),
          zmin=('z_mllw_m', 'min'), zmax=('z_mllw_m', 'max'), beach_min=('dist_beach_m', 'min'), beach_max=('dist_beach_m', 'max'),
          lon=('lon', 'median'), nph=('n_bottom_photons', 'sum')).round(2).to_string())
