"""Task 1: cross-shore transects every 200 m along Samara and Carrillo, plus six named pin transects.
Usage (from sat/): ../.venv/bin/python -I transects.py   -> transects.csv
Origin = point on the OSM coastline (mapped low-water line, source PGS;Bing). Normal = seaward perpendicular of a
principal-axis line through the densified coastline within +-250 m (Samara) / +-200 m (Carrillo) along-shore,
clipped to the beach ends. Samples run from -200 m (landward) to +800 m (seaward)."""
import math, csv, os
import sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L

ways = L.load_coast(os.path.join(L.GEO, 'data/osm_bay.json'), os.path.join(L.GEO, 'data/osm_coast_wide.json'))
A, B = L.segments(ways)

BEACHES = {
    'samara': dict(chain=[431125168, 431125167], w=(9.87547, -85.53394), e=(9.86759, -85.50706), half=250),
    'carrillo': dict(chain=[416255292], w=(9.8705, -85.4951), e=(9.8672, -85.4840), half=200),
    # added on request: the Carrillo sand continues SW of C0000 (OSM beach way 84955925 west vertex); coastline = tail of way 431125167
    'carrillo_sw': dict(chain=[431125167], w=(9.8658217, -85.5007085), e=(9.8704921, -85.4950567), half=200, label='carrillo', prefix='CSW'),
}
# final pins from ../pins/pins_geometry.json (lead's message): exact origin and normal, kind='pin6'
PIN6 = [('P1', 'samara', 9.876198, -85.531248, 116), ('P2', 'samara', 9.879045, -85.527758, 157),
        ('P3', 'samara', 9.871714, -85.510179, 218), ('P4', 'carrillo', 9.867149, -85.499279, 125),
        ('P5', 'carrillo', 9.870950, -85.490952, 186), ('P6', 'carrillo', 9.867202, -85.483922, 250)]

def densify(chain):
    pts = []
    for k, wid in enumerate(chain):
        g = ways[wid]; pts += g if k == 0 else g[1:]
    cx, cy = L.xy([p[0] for p in pts], [p[1] for p in pts])
    X = []; Y = []
    for i in range(len(cx) - 1):
        d = math.hypot(cx[i+1]-cx[i], cy[i+1]-cy[i]); n = max(1, int(d // 2))
        for k in range(n):
            X.append(cx[i] + (cx[i+1]-cx[i]) * k / n); Y.append(cy[i] + (cy[i+1]-cy[i]) * k / n)
    X = np.array(X); Y = np.array(Y)
    return X, Y, np.r_[0, np.cumsum(np.hypot(np.diff(X), np.diff(Y)))]

rows = []
for beach, cfg in BEACHES.items():
    X, Y, S = densify(cfg['chain'])
    def idx(p):
        x, y = L.xy(*p); return int(np.hypot(X - x, Y - y).argmin())
    iw, ie = idx(cfg['w']), idx(cfg['e'])
    s0, s1 = S[iw], S[ie]; length = s1 - s0
    def normal_at(s):
        m = (S >= max(s - cfg['half'], s0)) & (S <= min(s + cfg['half'], s1))
        P = np.c_[X[m], Y[m]]; c = P.mean(0)
        t = np.linalg.svd(P - c)[2][0]; n = np.array([t[1], -t[0]])
        i = int(np.abs(S - s).argmin()); o = np.array([X[i], Y[i]])
        if not L.is_water_xy(*(o + 150 * n), A, B): n = -n
        assert L.is_water_xy(*(o + 150 * n), A, B)
        return o, math.degrees(math.atan2(n[0], n[1])) % 360
    pins = {}
    if beach == 'samara':
        x, y = L.xy(9.8792, -85.5272); pins['S_town'] = S[int(np.hypot(X - x, Y - y).argmin())] - s0
        pins['S_W500'] = 500.0; pins['S_E500'] = length - 500.0
    elif beach == 'carrillo':
        pins['C_W200'] = 200.0; pins['C_mid'] = length / 2
        x, y = L.xy(9.8671847, -85.4839768); pins['C_Epin'] = S[int(np.hypot(X - x, Y - y).argmin())] - s0
    pre = cfg.get('prefix', beach[0].upper())
    reg = [(f"{pre}{int(a):04d}", a, '') for a in np.arange(0, length + 1e-6, 200.0)]
    if length - reg[-1][1] > 60: reg.append((f"{pre}{int(length):04d}", length, 'end'))
    for k, a in pins.items(): reg.append((k, a, 'pin'))
    for tid, a, kind in reg:
        o, brg = normal_at(s0 + a)
        la, lo = L.ll(*o)
        rows.append(dict(id=tid, beach=cfg.get('label', beach), segment=beach, kind=kind or 'regular', along_m=round(float(a), 1),
                         lat=round(float(la), 6), lon=round(float(lo), 6), normal_deg=round(brg, 1),
                         beach_len_m=round(float(length), 0)))
    print(beach, 'length %.0f m' % length)
for pid, b, la, lo, nb in PIN6:
    rows.append(dict(id=pid, beach=b, segment='pin6', kind='pin6', along_m='', lat=la, lon=lo, normal_deg=float(nb), beach_len_m=''))

with open(os.path.join(L.HERE, 'transects.csv'), 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
for r in rows: print(r)
# distance from pin target coordinates to pin transect origin
for name, p in [('S_town', (9.8792, -85.5272)), ('C_Epin', (9.8671847, -85.4839768))]:
    r = [r for r in rows if r['id'] == name][0]
    x1, y1 = L.xy(*p); x2, y2 = L.xy(r['lat'], r['lon']); print(name, 'origin offset from target %.0f m' % math.hypot(x1-x2, y1-y2))
