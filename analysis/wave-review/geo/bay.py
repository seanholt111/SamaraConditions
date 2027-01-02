"""Q2: bay geometry -- headlands, mouth, Isla Chora, reef patches and gaps.
Usage: python3 -I bay.py data/osm_bay.json data/osm_coast_wide.json > out/bay.txt
Reef patches are ESTIMATED (digitised by eye from Esri World Imagery z16 mosaic16.png, single undated image,
whitewater = where waves were breaking at image time; position +-30 m). OSM has NO natural=reef/shoal or
seamark in the bay; way 469791216 is a closed natural=coastline loop (no name/source) that the imagery shows as
an unvegetated, awash reef with breaking waves, so it is listed here as a reef patch.
Equirectangular projection (geo_lib)."""
import sys, math
import numpy as np
sys.path.insert(0, __import__('os').path.dirname(__file__))
import geo_lib as G
from reef_est import REEF  # same estimated patches as exposure.py

osm_bay, osm_wide = sys.argv[1:3]
ways = G.load_coast(osm_bay, osm_wide)

def dense(poly, step=5):
    x, y = G.xy([p[0] for p in poly], [p[1] for p in poly]); X = []; Y = []
    for i in range(len(x) - 1):
        n = max(1, int(math.hypot(x[i+1]-x[i], y[i+1]-y[i]) // step))
        for k in range(n + 1):
            X.append(x[i] + (x[i+1]-x[i]) * k / n); Y.append(y[i] + (y[i+1]-y[i]) * k / n)
    return np.c_[X, Y]
def mind(P, Q):
    d = np.hypot(P[:, None, 0] - Q[None, :, 0], P[:, None, 1] - Q[None, :, 1])
    i, j = np.unravel_index(d.argmin(), d.shape)
    return d[i, j], G.ll(*P[i]), G.ll(*Q[j])
def area(poly):
    x, y = G.xy([p[0] for p in poly], [p[1] for p in poly])
    return 0.5 * abs(np.dot(x, np.roll(y, 1)) - np.dot(y, np.roll(x, 1)))
def fmt(p): return '%.5f,%.5f' % (float(p[0]), float(p[1]))

chora = ways[19778929]; loop = ways[469791216]
main = [p for p in ways[431125168] + ways[431125167]]
MAIN = dense(main)
# headlands
west_cands = [p for p in ways[431125168] if -85.545 <= p[1] <= -85.533]
WH = min(west_cands, key=lambda p: p[0])
east_cands = [p for p in ways[431125167] if -85.512 <= p[1] <= -85.500]
EH = min(east_cands, key=lambda p: p[0])
print('Headlands (measured OSM coastline vertices; names: OSM has none for the W point; E point is the south tip')
print('  of the headland carrying OSM node natural=peak "Punta Indio" 9.86385,-85.50668)')
print('  West headland (southernmost coastline vertex, lon -85.545..-85.533): %s' % fmt(WH))
print('  East headland (southernmost coastline vertex, lon -85.512..-85.500, Punta Indio tip): %s' % fmt(EH))
b, d = G.bearing_dist(WH, EH)
print('  Bay mouth chord W->E: %.0f m, bearing %.0f deg; mouth-normal (seaward) %.0f deg (computed)' % (d, b, (b + 90) % 360))
cen = (9.879261, -85.527225)
db = MAIN; dmax = 0
# bay depth (indentation): max distance from mouth chord to shoreline
x1, y1 = G.xy(*WH); x2, y2 = G.xy(*EH); t = np.array([x2 - x1, y2 - y1]); t /= np.linalg.norm(t); n = np.array([-t[1], t[0]])
ind = ((MAIN - [x1, y1]) @ n).max()
print('  Max indentation of shoreline behind mouth chord: %.0f m (computed)' % ind)
print('\nIsla Chora (OSM way 19778929, source SINAC 2019; measured/computed):')
cl = np.array(chora)
print('  extent lat %.5f-%.5f lon %.5f-%.5f; centroid %.5f,%.5f; area %.1f ha; E-W %.0f m, N-S %.0f m' % (
    cl[:, 0].min(), cl[:, 0].max(), cl[:, 1].min(), cl[:, 1].max(), cl[:, 0].mean(), cl[:, 1].mean(), area(chora) / 1e4,
    (cl[:, 1].max() - cl[:, 1].min()) * G.KX, (cl[:, 0].max() - cl[:, 0].min()) * G.KY))
dC, pa, pb = mind(dense(chora), MAIN)
print('  gap Isla Chora <-> mainland (Punta Indio side): %.0f m (%s to %s)' % (dC, fmt(pa), fmt(pb)))
b, d = G.bearing_dist(cen, (cl[:, 0].mean(), cl[:, 1].mean()))
print('  from central beach pt: %.0f m at %.0f deg' % (d, b))
dl = np.array(loop)
print('\nMid-bay OSM loop 469791216 (treated as reef patch): extent lat %.5f-%.5f lon %.5f-%.5f, area %.1f ha, E-W %.0f m' % (
    dl[:, 0].min(), dl[:, 0].max(), dl[:, 1].min(), dl[:, 1].max(), area(loop) / 1e4, (dl[:, 1].max() - dl[:, 1].min()) * G.KX))
patches = {'R1 W (est)': REEF[-1] + REEF[-2] + REEF[-3], 'R2 mid (OSM loop)': loop, 'R3 E (est)': REEF[-4] + REEF[-5] + REEF[-6],
           'R4 Chora-NW rocks (est)': REEF[-7], 'Isla Chora': chora}
D = {k: dense(v) for k, v in patches.items()}
print('\nReef patches: W-E span, distance to central beach pt and to nearest shoreline (estimated positions):')
for k, v in patches.items():
    a = np.array(v); cx = (a[:, 0].mean(), a[:, 1].mean())
    dS, _, _ = mind(D[k], MAIN)
    b, d = G.bearing_dist(cen, cx)
    print('  %-24s lon %.4f..%.4f lat %.4f..%.4f  E-W %4.0f m | centre %.0f m @ %.0f deg from central beach | %.0f m to shore' % (
        k, a[:, 1].min(), a[:, 1].max(), a[:, 0].min(), a[:, 0].max(), (a[:, 1].max() - a[:, 1].min()) * G.KX, d, b, dS))
print('\nGaps (edge-to-edge minimum distances; estimated, +-50 m):')
pairs = [('West headland shore', 'R1 W (est)'), ('R1 W (est)', 'R2 mid (OSM loop)'), ('R2 mid (OSM loop)', 'R3 E (est)'),
         ('R3 E (est)', 'East shore'), ('R3 E (est)', 'R4 Chora-NW rocks (est)'), ('R3 E (est)', 'Isla Chora'),
         ('Isla Chora', 'East shore')]
WEST = dense([p for p in ways[431125168] if p[1] < -85.531]); EAST = dense([p for p in ways[431125167] if p[1] > -85.512 and p[0] < 9.8735])
D['West headland shore'] = WEST; D['East shore'] = EAST
for a_, b_ in pairs:
    d, pa, pb = mind(D[a_], D[b_]); print('  %-24s <-> %-24s %5.0f m  (%s / %s)' % (a_, b_, d, fmt(pa), fmt(pb)))
# reef line overall
allr = np.array(REEF[-1] + REEF[-2] + REEF[-3] + loop + REEF[-4] + REEF[-5] + REEF[-6])
b, d = G.bearing_dist((allr[allr[:, 1].argmin()]), (allr[allr[:, 1].argmax()]))
print('\nOverall reef line (W-most to E-most patch): %.0f m long, bearing %.0f deg; summed patch E-W widths ~%.0f m' % (
    d, b, sum(np.ptp(np.array(patches[k])[:, 1]) * G.KX for k in ('R1 W (est)', 'R2 mid (OSM loop)', 'R3 E (est)'))))
