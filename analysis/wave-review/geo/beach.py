"""Q1: Playa Sámara extent, length and shore-normal bearings from the OSM coastline.
Usage: python3 -I beach.py data/osm_bay.json data/osm_coast_wide.json > out/beach.txt
Method: chain OSM coastline ways 431125168 + 431125167 (the mapped low-water line in the bay, 'PGS;Bing'),
densify every 10 m, clip between the points nearest the two ends of the OSM beach polygon (way 54645026),
then fit a least-squares (principal-axis) line to the densified points in a 500 m along-shore window.
The seaward normal is the perpendicular whose 150 m offset point is water (parity test on the coastline).
Equirectangular projection (geo_lib)."""
import sys, json, math
import numpy as np
sys.path.insert(0, __import__('os').path.dirname(__file__))
import geo_lib as G

osm_bay, osm_wide = sys.argv[1:3]
ways = G.load_coast(osm_bay, osm_wide)
A, B = G.segments(ways)
chain = ways[431125168] + ways[431125167][1:]
cx, cy = G.xy([p[0] for p in chain], [p[1] for p in chain])
# densify
X = []; Y = []
for i in range(len(cx) - 1):
    L = math.hypot(cx[i+1]-cx[i], cy[i+1]-cy[i]); n = max(1, int(L // 10))
    for k in range(n):
        X.append(cx[i] + (cx[i+1]-cx[i]) * k / n); Y.append(cy[i] + (cy[i+1]-cy[i]) * k / n)
X = np.array(X); Y = np.array(Y)
S = np.r_[0, np.cumsum(np.hypot(np.diff(X), np.diff(Y)))]

beach = None
for e in json.load(open(osm_bay))['elements']:
    if e['id'] == 54645026: beach = [(p['lat'], p['lon']) for p in e['geometry']]
bl = np.array(beach)
west_end = tuple(bl[bl[:, 1].argmin()]); east_end = tuple(bl[bl[:, 1].argmax()])
def idx_near(p):
    x, y = G.xy(*p); return int(np.hypot(X - x, Y - y).argmin())
iw, ie = idx_near(west_end), idx_near(east_end)
print('OSM beach polygon 54645026 extremes (measured, OSM):')
print('  west end %.5f, %.5f   east end %.5f, %.5f' % (west_end + east_end))
la, lo = G.ll(X[iw], Y[iw]); print('  nearest coastline pt to W end: %.5f, %.5f (offset %.0f m)' % (la, lo, math.hypot(*(np.array(G.xy(*west_end)) - [X[iw], Y[iw]]))))
la, lo = G.ll(X[ie], Y[ie]); print('  nearest coastline pt to E end: %.5f, %.5f (offset %.0f m)' % (la, lo, math.hypot(*(np.array(G.xy(*east_end)) - [X[ie], Y[ie]]))))
print('  length along OSM coastline W->E end: %.0f m (computed)' % (S[ie] - S[iw]))
b, d = G.bearing_dist(west_end, east_end); print('  straight chord W->E end: %.0f m, bearing %.0f deg (computed)' % (d, b))
# beach polygon: seaward vs landward edge separation (how far coastline sits seaward of sand)

def normal_at(i0, half=250):
    m = (S >= S[i0] - half) & (S <= S[i0] + half) & (S >= S[iw]) & (S <= S[ie])
    P = np.c_[X[m], Y[m]]; c = P.mean(0)
    u, s, vt = np.linalg.svd(P - c); t = vt[0]           # along-shore direction
    n = np.array([t[1], -t[0]])
    la, lo = G.ll(*(c + 150 * n))
    if not G.is_water((float(la), float(lo)), A, B): n = -n
    la2, lo2 = G.ll(*(c + 150 * n)); assert G.is_water((float(la2), float(lo2)), A, B)
    brg = math.degrees(math.atan2(n[0], n[1])) % 360
    rms = float(np.sqrt(((P - c) @ n) ** 2).mean())
    clat, clon = G.ll(*c)
    return brg, (float(clat), float(clon)), m.sum() * 10, rms

village = (9.8834197, -85.5288998)   # OSM place=village 'Sámara' node 360265177
designer = (9.8826, -85.5257)
ic = idx_near(village); idd = idx_near(designer)
rows = [('west end window (first 500 m from W end)', iw + 25), ('central (nearest to OSM Sámara village node)', ic),
        ('central (nearest to designer beach point 9.8826,-85.5257)', idd), ('east end window (last 500 m to E end)', ie - 25)]
print('\nShore-normal (seaward) bearings, 500 m PCA window (computed):')
for name, i in rows:
    brg, c, L, rms = normal_at(i)
    print('  %-58s centre %.5f, %.5f  normal %5.1f deg  (window %d m, rms %.0f m)' % (name, c[0], c[1], brg, L, rms))
print('\nNormal every 250 m along the beach (W->E) (computed):')
s = S[iw] + 250
while s < S[ie] - 249:
    i = int(np.abs(S - s).argmin()); brg, c, L, rms = normal_at(i)
    print('  s=%5.0f m  %.5f, %.5f  normal %5.1f deg' % (s - S[iw], c[0], c[1], brg)); s += 250
# whole-beach chord normal
t = np.array([X[ie] - X[iw], Y[ie] - Y[iw]]); t /= np.linalg.norm(t); n = np.array([t[1], -t[0]])
print('\nWhole-beach chord normal: %.1f deg (computed; perpendicular to W-E chord, seaward)' % (math.degrees(math.atan2(n[0], n[1])) % 360))
cl = G.ll(X[ic], Y[ic]); print('CENTRAL_BEACH_PT %.6f %.6f' % (float(cl[0]), float(cl[1])))
