"""Q4 bathymetry + model-cell geometry.
Usage:
  python3 -I bathy.py points out/bathy_points.txt            # writes lat,lon list for the GEBCO query
  python3 -I bathy.py analyse data/osm_bay.json data/osm_coast_wide.json data/gmrt.tif data/srtm15plus.csv data/gebco_*.json > out/bathy.txt
Datasets:
  GMRT GridServer GeoTIFF (copied from the Carrillo folder): 368x316 grid, 0.000551 x 0.000543 deg (~60 m) spacing,
    extent lon -85.6013..-85.3986, lat 9.7792..9.9507. Grid spacing is NOT the source resolution; where no
    multibeam exists GMRT falls back to GEBCO-class (~450 m) data, and here it clearly fails nearshore (bay = +1..+3 m).
  SRTM15+ v1 via NOAA CoastWatch ERDDAP (srtm15plus; 15 arc-second, ~460 m, pixel-registered), nearest pixel.
  GEBCO 2020 via api.opentopodata.org (15 arc-second = ~460 m grid), bilinear-ish interpolation by the API.
Footprint: MFWAM 1/12 deg cell = centre +-0.041667 deg. Land fraction via OSM coastline parity test on a 101x101 grid.
Equirectangular projection (geo_lib)."""
import sys, json, math
import numpy as np
sys.path.insert(0, __import__('os').path.dirname(__file__))
import geo_lib as G

CELLS = {'old 9.875,-85.54166 (MFWAM, saved 2026-11-11)': (9.875, -85.54166),
         'new 9.833336,-85.5 (MFWAM / GFS 0.16)': (9.833336, -85.5),
         '0.25deg 9.75,-85.5': (9.75, -85.5)}
HALF = 0.5 / 12
CENTRAL = (9.879261, -85.527225); NORMAL = 159.3; CHORD_N = 196.0
OUTSIDE_REEF = (9.8650, -85.5225)

def profile_pts(brg):
    return [G.offset(CENTRAL, brg, d) for d in range(0, 10001, 250)]

def point_list():
    P = []
    for c in CELLS.values():
        P.append(c)
    for name, c in list(CELLS.items())[:2]:
        for la in np.linspace(c[0] - HALF, c[0] + HALF, 7):
            for lo in np.linspace(c[1] - HALF, c[1] + HALF, 7): P.append((float(la), float(lo)))
    P += profile_pts(NORMAL) + profile_pts(CHORD_N) + [OUTSIDE_REEF]
    return P

if sys.argv[1] == 'points':
    P = point_list()
    open(sys.argv[2], 'w').write('\n'.join('%.6f,%.6f' % p for p in P)); print(len(P), 'points'); sys.exit()

osm_bay, osm_wide, tif, srtm = sys.argv[2:6]; gebco_files = sys.argv[6:]
ways = G.load_coast(osm_bay, osm_wide); A, B = G.segments(ways)
from PIL import Image
im = Image.open(tif); Z = np.array(im, dtype=float)
dx, dy = im.tag_v2[33550][0], im.tag_v2[33550][1]; x0, y0 = im.tag_v2[33922][3], im.tag_v2[33922][4]
def gmrt(lat, lon):
    c = (lon - x0) / dx - 0.5; r = (y0 - lat) / dy - 0.5
    r0, c0 = int(np.floor(r)), int(np.floor(c)); fr, fc = r - r0, c - c0
    if r0 < 0 or c0 < 0 or r0 + 1 >= Z.shape[0] or c0 + 1 >= Z.shape[1]: return float('nan')
    q = Z[r0:r0 + 2, c0:c0 + 2]
    return float((q[0, 0] * (1 - fc) + q[0, 1] * fc) * (1 - fr) + (q[1, 0] * (1 - fc) + q[1, 1] * fc) * fr)
GEB = {}
for f in gebco_files:
    for r in json.load(open(f)).get('results', []):
        GEB[(round(r['location']['lat'], 5), round(r['location']['lng'], 5))] = r['elevation']
GK = np.array(list(GEB.keys())); GV = np.array(list(GEB.values()), dtype=float)
def gebco(p):
    d = np.abs(GK[:, 0] - p[0]) + np.abs(GK[:, 1] - p[1]); i = int(d.argmin())
    return GV[i] if d[i] < 2e-5 else float('nan')
SR = np.array([[float(v) for v in l.split(',')] for l in open(srtm).read().splitlines()[2:] if l.strip()])
def srtm15(p):  # nearest 15-arcsec (0.004167 deg, ~460 m) pixel centre
    d = np.hypot(SR[:, 0] - p[0], SR[:, 1] - p[1]); i = int(d.argmin())
    return SR[i, 2] if d[i] < 0.0035 else float('nan')
print('GEBCO points loaded: %d' % len(GEB))

print('\n== Model cells (computed from OSM coastline; depths measured from GMRT / GEBCO2020) ==')
for name, c in CELLS.items():
    wet = G.is_water(c, A, B); dn, q = G.nearest_on_segments(c, A, B)
    bb, db = G.bearing_dist(c, CENTRAL); bm, dm = G.bearing_dist(c, OUTSIDE_REEF)
    print('%s\n  on water: %s | nearest coastline %.0f m at %.5f,%.5f (bearing %.0f)' % (
        name, wet, dn, q[0], q[1], G.bearing_dist(c, q)[0]))
    print('  to central beach pt: %.0f m @ %.0f deg | to bay mouth/outside-reef pt 9.8650,-85.5225: %.0f m @ %.0f deg' % (db, bb, dm, bm))
    print('  depth at centre: GMRT %.1f m, GEBCO2020 %s m, SRTM15+ %s m' % (gmrt(*c), gebco(c), srtm15(c)))
    if name.startswith('0.25'): continue
    la = np.linspace(c[0] - HALF, c[0] + HALF, 101); lo = np.linspace(c[1] - HALF, c[1] + HALF, 101)
    wetm = np.array([[G.is_water((a, o), A, B) for o in lo] for a in la])
    gm = np.array([[gmrt(a, o) for o in lo] for a in la])
    print('  footprint lat %.4f..%.4f lon %.4f..%.4f (%.1f x %.1f km): land fraction %.1f %% (OSM, 101x101 samples)' % (
        c[0] - HALF, c[0] + HALF, c[1] - HALF, c[1] + HALF, 2 * HALF * G.KX / 1000, 2 * HALF * G.KY / 1000, 100 * (1 - wetm.mean())))
    w = gm[wetm]
    print('  GMRT over wet part: mean %.1f m, median %.1f, min %.1f, max %.1f; wet samples with GMRT >= 0 m: %.0f %%' % (
        np.nanmean(w), np.nanmedian(w), np.nanmin(w), np.nanmax(w), 100 * np.mean(w >= 0)))
    # GEBCO 7x7 footprint samples
    g7 = []
    for a in np.linspace(c[0] - HALF, c[0] + HALF, 7):
        for o in np.linspace(c[1] - HALF, c[1] + HALF, 7):
            if G.is_water((float(a), float(o)), A, B): g7.append(gebco((float(a), float(o))))
    g7 = np.array(g7, dtype=float)
    s15 = np.array([srtm15((a, o)) for a in la[::5] for o in lo[::5] if G.is_water((a, o), A, B)])
    print('  SRTM15+ over wet part (21x21 samples, %d wet): mean %.1f m, min %.1f, max %.1f; wet samples >= 0 m: %.0f %%' % (
        len(s15), np.nanmean(s15), np.nanmin(s15), np.nanmax(s15), 100 * np.mean(s15 >= 0)))
    print('  GEBCO2020 over wet part (7x7 samples, %d wet): mean %.1f m, min %.1f, max %.1f' % (len(g7), np.nanmean(g7), np.nanmin(g7), np.nanmax(g7)))
    # footprint distance to beach / reef
    def rect_dist(p):
        x, y = G.xy(*p); cx, cy = G.xy(*c); hx, hy = HALF * G.KX, HALF * G.KY
        return math.hypot(max(abs(float(x - cx)) - hx, 0), max(abs(float(y - cy)) - hy, 0))
    print('  footprint edge -> central beach pt: %.0f m; -> outside-reef pt: %.0f m (0 = inside footprint)' % (rect_dist(CENTRAL), rect_dist(OUTSIDE_REEF)))

for brg, lab in ((NORMAL, 'local 500 m normal at town'), (CHORD_N, 'whole-beach chord normal')):
    print('\n== Depth profile from central beach pt %.5f,%.5f along %.1f deg (%s) ==' % (CENTRAL + (brg, lab)))
    print('  dist_m   lat       lon        water  GMRT_m  GEBCO2020_m  SRTM15+_m')
    for d, p in zip(range(0, 10001, 250), profile_pts(brg)):
        print('  %6d  %.5f  %.5f  %-5s  %7.1f  %8.1f  %8.1f' % (d, p[0], p[1], G.is_water(p, A, B), gmrt(*p), gebco(p), srtm15(p)))
print('\nOutside-reef pt %s: GMRT %.1f m, GEBCO2020 %s m, SRTM15+ %s m' % (OUTSIDE_REEF, gmrt(*OUTSIDE_REEF), gebco(OUTSIDE_REEF), srtm15(OUTSIDE_REEF)))
