"""Crowdsourced bathymetry (IHO DCDB / NOAA NCEI) points inside the two bay boxes.
Run from depth/: ../.venv/bin/python -I csb_analyse.py  -> out/csb_points.csv, out/csb_map.png, summary on stdout
DEPTH in the CSB files is as logged by the vessel (NCEI: not corrected for tide; transducer draft/offsets
unknown unless the provider applied them). z_mllw_m = tide(Puntarenas 9684403, MLLW) - DEPTH (no draft added).
QC [E]: drop DEPTH <= 0.3 m or > 100 m (the boxes contain no water deeper than ~35 m on any source; the
dropped values include 42949673 m, a uint32 overflow); then drop spikes deviating from the running median of
the same file (21 samples, time order) by > max(1.5 m, 20 %)."""
import glob, os, sys
import numpy as np, pandas as pd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

fs = sorted(glob.glob(os.path.join(D.DATA, 'csb', '*_pointData.csv')))
df = pd.concat([pd.read_csv(f) for f in fs], ignore_index=True)
print('files', len(fs), 'points total', len(df))
df = df.drop_duplicates(subset=['LON', 'LAT', 'DEPTH', 'TIME'])
inb = D.in_box(df.LAT.values, df.LON.values, D.BOX['samara']) | D.in_box(df.LAT.values, df.LON.values, D.BOX['carrillo'])
df = df[inb].copy(); print('unique points inside either bay box', len(df))
df['t'] = pd.to_datetime(df.TIME, utc=True, format='ISO8601').dt.tz_localize(None)
df = df.sort_values(['FILE_UUID', 't'])
ok = (df.DEPTH > 0.3) & (df.DEPTH <= 100)
med = df.DEPTH.where(ok).groupby(df.FILE_UUID).transform(lambda s: s.rolling(21, center=True, min_periods=5).median())
spike = (df.DEPTH - med).abs() > np.maximum(1.5, 0.2 * med)
df['qc'] = np.where(~ok, 'range', np.where(spike, 'spike', 'ok'))
print('QC counts by platform:\n', df.groupby(['PLATFORM_NAME', 'qc']).size().to_string())
df['bay'] = D.bay_of(df.LAT.values, df.LON.values)
df['dist_seaward_m'] = D.signed_coast_dist(df.LAT.values, df.LON.values).round(1)
df['dist_beach_m'] = np.nan
for b in ('samara', 'carrillo'):
    m = df.bay.values == b; df.loc[m, 'dist_beach_m'] = D.beach_dist(df.LAT.values[m], df.LON.values[m], b).round(1)
df['tide_mllw_m'] = D.tide_at(df.t.values.astype('datetime64[s]')).round(3)
df['z_mllw_m'] = (df.tide_mllw_m - df.DEPTH).round(2)
df['z_mllw_local_m'] = (D.TIDE_RATIO * df.tide_mllw_m - df.DEPTH).round(2)  # local tide ~0.76 x Puntarenas (depth_lib)
df = df.rename(columns={'LAT': 'lat', 'LON': 'lon', 'DEPTH': 'depth_logged_m', 'TIME': 'time_utc', 'PLATFORM_NAME': 'platform', 'PROVIDER': 'provider'})
cols = ['lat', 'lon', 'time_utc', 'platform', 'provider', 'depth_logged_m', 'qc', 'tide_mllw_m', 'z_mllw_m', 'z_mllw_local_m', 'dist_seaward_m', 'dist_beach_m', 'bay', 'FILE_UUID']
os.makedirs(D.OUT, exist_ok=True)
df[cols].sort_values('time_utc').to_csv(os.path.join(D.OUT, 'csb_points.csv'), index=False)
q = df[df.qc == 'ok'].copy()
for (bay, pl), g in q.groupby(['bay', 'platform']):
    n5 = ((g.dist_seaward_m >= 0) & (g.dist_seaward_m <= 500)).sum(); nb = (g.dist_beach_m <= 500).sum()
    print(f"{bay:9s} {pl:11s} QC-ok n={len(g):6d} | 0-500 m seaward of any OSM coast: {n5:6d} | within 500 m of the beach line: {nb:6d} | "
          f"min dist to beach {g.dist_beach_m.min():.0f} m | depth {g.depth_logged_m.min():.2f}..{g.depth_logged_m.max():.2f} | "
          f"{g.time_utc.min()[:16]}..{g.time_utc.max()[:16]}")
q['bbin'] = (q.dist_beach_m // 100 * 100).astype(int)
print('\nQC-ok depth by distance from the BEACH line (100 m bins):')
print(q.groupby(['bay', 'platform', 'bbin']).agg(n=('depth_logged_m', 'size'), depth_med=('depth_logged_m', 'median'),
      depth_min=('depth_logged_m', 'min'), depth_max=('depth_logged_m', 'max'), z_mllw_med=('z_mllw_m', 'median'), zloc_med=('z_mllw_local_m', 'median'),
      lat=('lat', 'median'), lon=('lon', 'median')).round(4).to_string())
P = D.pins()
print()
for k, p in P.items():
    dx, dy = D.G.xy(q.lat.values, q.lon.values); px, py = D.G.xy(p['lat'], p['lon'])
    dd = np.hypot(dx - px, dy - py); i = int(dd.argmin()); r = q.iloc[i]
    print(f"pin {k}: nearest QC-ok CSB point {dd[i]:.0f} m away at {r.lat:.5f},{r.lon:.5f} ({r.platform}, {r.time_utc[:16]}, logged depth {r.depth_logged_m} m, "
          f"z_mllw {r.z_mllw_m} m, {r.dist_beach_m:.0f} m from beach line); points within 500 m of pin: {(dd<500).sum()}")

fig, ax = plt.subplots(figsize=(10, 5.5))
for a, b in zip(D.A, D.B):
    la1, lo1 = D.G.ll(a[0], a[1]); la2, lo2 = D.G.ll(b[0], b[1]); ax.plot([lo1, lo2], [la1, la2], color='0.35', lw=0.8)
sc = ax.scatter(q.lon, q.lat, c=q.depth_logged_m, s=3, cmap='viridis_r', vmin=0, vmax=32)
for k, p in P.items():
    ax.plot(p['lon'], p['lat'], 'r^', ms=6); ax.annotate(k, (p['lon'], p['lat']), fontsize=7, xytext=(3, 4), textcoords='offset points')
ax.set_xlim(-85.55, -85.475); ax.set_ylim(9.853, 9.886); ax.set_aspect(1 / np.cos(np.radians(9.87)))
plt.colorbar(sc, label='logged depth, m (not tide-corrected)', shrink=0.8)
ax.set_title('Crowdsourced soundings (NOAA/IHO DCDB CSB), QC-passed; grey = OSM coastline; red = pins', fontsize=9)
fig.tight_layout(); fig.savefig(os.path.join(D.OUT, 'csb_map.png'), dpi=130)
