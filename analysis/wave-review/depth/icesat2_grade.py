"""Attach a manual visual grade to each accepted ICESat-2 bottom window and summarise per bay / pin.
Run from depth/ after icesat2_bathy.py: ../.venv/bin/python -I icesat2_grade.py  (rewrites out/icesat2_points.csv)
Grades [E] come from looking at out/plots/is2_*.png (judgement, documented here):
  A = coherent seafloor layer sloping up to the shoreline over > 300 m, clearly separate from the surface;
  B = plausible layer (sloping / consistent with a repeat pass) but sparse or partly inside backscatter;
  C = doubtful: inside a water-column backscatter cloud that extends deeper, or flat and parallel to the surface
      near the afterpulse bands; do not use."""
import os, sys
import numpy as np, pandas as pd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D

GRADE = {
    ('2019-02-05', 599, 'gt1l'): ('A', 'Carrillo W: layer from ~-2 m (apparent) at shore to ~-10 m 700 m out, ATL03 low-conf photons'),
    ('2024-04-26', 599, 'gt2r'): ('B', 'Carrillo mid/E: sparse layer sloping from shore to ~-12 m apparent'),
    ('2024-04-26', 599, 'gt1r'): ('B', 'Samara town-SE: layer ~-5..-8 m apparent 100-500 m off, rising to ~-2 m near reef line 9.871N'),
    ('2018-11-02', 530, 'gt1r'): ('B', 'Samara SE (Isla Chora lee): lower edge of night photon cloud ~-6..-7.5 m apparent'),
    ('2024-04-22', 530, 'gt1r'): ('B', 'open coast S of Samara SE headland; repeats 2025-04-20 gt1r'),
    ('2025-04-20', 530, 'gt1r'): ('B', 'open coast S of Samara SE headland; repeats 2024-04-22 gt1r'),
    ('2021-07-28', 530, 'gt1r'): ('C', 'inside dense night backscatter cloud extending to -20 m'),
    ('2025-01-24', 599, 'gt3l'): ('C', 'inside backscatter cloud near rocks'),
    ('2025-04-20', 530, 'gt2l'): ('C', 'flat layer at shoreline, close to afterpulse band'),
    ('2025-04-20', 530, 'gt2r'): ('C', 'flat layer parallel to surface near afterpulse band'),
    ('2025-01-19', 530, 'gt2l'): ('C', 'two windows near rocks'),
}
P = pd.read_csv(os.path.join(D.OUT, 'icesat2_points.csv'))
P['grade'] = [GRADE.get((d, r, b), ('?', ''))[0] for d, r, b in zip(P.date, P.rgt, P.beam)]
P['grade_note'] = [GRADE.get((d, r, b), ('?', ''))[1] for d, r, b in zip(P.date, P.rgt, P.beam)]
P['z_mllw_local_m'] = (P.surface_h - P.depth_m - D.MLLW_ELLIP).round(2)  # ellipsoidal bottom minus local-MLLW height (fit below)
P.to_csv(os.path.join(D.OUT, 'icesat2_points.csv'), index=False)
pd.set_option('display.width', 220)
print(P.groupby(['bay', 'grade', 'date', 'beam']).agg(n=('depth_m', 'size'), depth_min=('depth_m', 'min'), depth_max=('depth_m', 'max'),
      z_min=('z_mllw_m', 'min'), z_max=('z_mllw_m', 'max'), beach_min=('dist_beach_m', 'min'), beach_max=('dist_beach_m', 'max'),
      lon=('lon', 'median'), photons=('n_bottom_photons', 'sum'), tide=('tide_mllw_m', 'first')).round(2).to_string())
G = P[P.grade.isin(['A', 'B'])]
print('\nA/B windows within 0-500 m of the beach line:')
print(G[G.dist_beach_m <= 500].groupby(['bay', 'date', 'beam', 'grade']).agg(n=('depth_m', 'size'), dmin=('depth_m', 'min'), dmax=('depth_m', 'max'),
      zmin=('z_mllw_local_m', 'min'), zmax=('z_mllw_local_m', 'max'), bmin=('dist_beach_m', 'min'), bmax=('dist_beach_m', 'max'), photons=('n_bottom_photons', 'sum')).round(2).to_string())
print('\nnearest A/B window to each pin:')
for k, p in D.pins().items():
    x, y = D.G.xy(G.lat.values, G.lon.values); px, py = D.G.xy(p['lat'], p['lon']); dd = np.hypot(x - px, y - py)
    i = int(dd.argmin()); r = G.iloc[i]
    print(f"  {k}: {dd[i]:.0f} m  ({r.date} {r.beam} grade {r.grade}, depth {r.depth_m} m, z_mllw {r.z_mllw_m} m, {r.dist_beach_m:.0f} m from beach)")
# sea surface vs predicted tide (datum-chain check)
S = pd.read_csv(os.path.join(D.OUT, 'icesat2_surface_vs_tide.csv'))
S = S[S.surface_ok & (S.n_surface >= 300)].groupby(['date', 'rgt']).agg(h=('surface_median_h', 'median'), tide=('tide_mllw_pred', 'first')).reset_index()
a, b = np.polyfit(S.tide, S.h, 1); res = S.h - (a * S.tide + b)
print(f"\nsea-surface ellipsoidal height vs Puntarenas predicted tide over {len(S)} passes: slope {a:.2f}, intercept {b:.2f} m, "
      f"residual sd {res.std():.2f} m; corr {np.corrcoef(S.tide, S.h)[0,1]:.2f}")
print(f"implied ellipsoidal height of MLLW (intercept) {b:.2f} m; of MSL {b + a * D.MSL_ABOVE_MLLW:.2f} m")
S.to_csv(os.path.join(D.OUT, 'icesat2_surface_vs_tide_pass.csv'), index=False)
