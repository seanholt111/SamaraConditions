"""Shared helpers for the depth-source survey (depth/).
- OSM coastline (geo/data/osm_bay.json + osm_coast_wide.json) via geo/geo_lib.py projection.
- signed distance to the coastline: + seaward (water side), - landward.
- bay assignment by the two boxes given in the brief.
- six pin transects read from sat/transects.csv (origin on the OSM coastline, computed normal).
- NOAA CO-OPS 9684403 (Puntarenas) 6-minute tide predictions, MLLW, metres, GMT (cached per day)."""
import os, sys, csv, json, datetime
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, 'data'); OUT = os.path.join(HERE, 'out')
WR = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(WR, 'geo')); import geo_lib as G  # noqa: E402
sys.path.insert(0, HERE); from fetch import get  # noqa: E402

BOX = {'samara': (-85.548, 9.853, -85.500, 9.886), 'carrillo': (-85.510, 9.853, -85.475, 9.876)}
# Overlap lon -85.510..-85.500 is Punta Carrillo-side; assign by the nearer beach segment below.
BEACH = {'samara': ((9.87547, -85.53394), (9.86759, -85.50706)), 'carrillo': ((9.8705, -85.4951), (9.8672, -85.4840))}

_ways = G.load_coast(os.path.join(WR, 'geo/data/osm_bay.json'), os.path.join(WR, 'geo/data/osm_coast_wide.json'))
A, B = G.segments(_ways)


def in_box(lat, lon, b):
    return (lon >= b[0]) & (lon <= b[2]) & (lat >= b[1]) & (lat <= b[3])


def _seg_dist(px, py, a, b):
    ex, ey = b[0] - a[0], b[1] - a[1]; L2 = max(ex * ex + ey * ey, 1e-12)
    t = np.clip(((px - a[0]) * ex + (py - a[1]) * ey) / L2, 0, 1)
    return np.hypot(px - a[0] - t * ex, py - a[1] - t * ey)


def bay_of(lat, lon):
    lat = np.asarray(lat, float); lon = np.asarray(lon, float)
    inS = in_box(lat, lon, BOX['samara']); inC = in_box(lat, lon, BOX['carrillo'])
    x, y = G.xy(lat, lon)
    d = {}
    for k, (p, q) in BEACH.items():
        a = np.array([float(v) for v in G.xy(*p)]); b = np.array([float(v) for v in G.xy(*q)])
        d[k] = _seg_dist(x, y, a, b)
    out = np.full(lat.shape, '', dtype=object)
    out[inS & ~inC] = 'samara'; out[inC & ~inS] = 'carrillo'
    both = inS & inC
    out[both] = np.where(d['samara'][both] < d['carrillo'][both], 'samara', 'carrillo')
    return out


def coast_dist(lat, lon, chunk=4000):
    """unsigned distance (m) from each point to the nearest OSM coastline segment (vectorised)."""
    x, y = G.xy(np.asarray(lat, float), np.asarray(lon, float)); x = np.atleast_1d(x); y = np.atleast_1d(y)
    E = B - A; L2 = (E ** 2).sum(1); L2[L2 == 0] = 1e-12
    out = np.empty(len(x))
    # only segments within 3 km of the data bbox
    m = ((np.minimum(A[:, 0], B[:, 0]) < x.max() + 3000) & (np.maximum(A[:, 0], B[:, 0]) > x.min() - 3000) &
         (np.minimum(A[:, 1], B[:, 1]) < y.max() + 3000) & (np.maximum(A[:, 1], B[:, 1]) > y.min() - 3000))
    a, e, l2 = A[m], E[m], L2[m]
    for i in range(0, len(x), chunk):
        px = x[i:i + chunk, None]; py = y[i:i + chunk, None]
        t = np.clip(((px - a[:, 0]) * e[:, 0] + (py - a[:, 1]) * e[:, 1]) / l2, 0, 1)
        out[i:i + chunk] = np.hypot(px - a[:, 0] - t * e[:, 0], py - a[:, 1] - t * e[:, 1]).min(1)
    return out


def is_water(lat, lon, chunk=2000):
    """Vectorised version of geo_lib.is_water (parity of crossings of a due-south ray)."""
    x, y = G.xy(np.atleast_1d(np.asarray(lat, float)), np.atleast_1d(np.asarray(lon, float)))
    x = np.atleast_1d(x); y = np.atleast_1d(y)
    ex, ey = B[:, 0] - A[:, 0], B[:, 1] - A[:, 1]
    m = (np.minimum(A[:, 0], B[:, 0]) <= x.max()) & (np.maximum(A[:, 0], B[:, 0]) >= x.min())
    a0, a1, ex, ey = A[m, 0], A[m, 1], ex[m], ey[m]
    den = ey  # dx=0, dy=-1  ->  den = dx*ey - dy*ex = ex ... keep geo_lib's algebra explicit below
    den = 0.0 * ey - (-1.0) * ex
    out = np.empty(len(x), bool)
    with np.errstate(divide='ignore', invalid='ignore'):
        for i in range(0, len(x), chunk):
            ox = x[i:i + chunk, None]; oy = y[i:i + chunk, None]
            wx, wy = a0 - ox, a1 - oy
            t = (wx * ey - wy * ex) / den; u = (wx * (-1.0) - wy * 0.0) / den
            n = ((np.abs(den) > 1e-12) & (t > 0) & (u >= 0) & (u < 1)).sum(1)
            out[i:i + chunk] = n % 2 == 0
    return out


# Beach chains (same OSM ways and end points as sat/transects.py)
CHAINS = {'samara': [431125168, 431125167], 'carrillo': [416255292]}


def _beach_poly(beach):
    pts = []
    for k, wid in enumerate(CHAINS[beach]):
        g = _ways[wid]; pts += g if k == 0 else g[1:]
    P = np.array(pts); x, y = G.xy(P[:, 0], P[:, 1]); X = np.c_[x, y]
    ends = [np.array([float(v) for v in G.xy(*p)]) for p in BEACH[beach]]
    i0, i1 = sorted(int(np.hypot(*(X - e).T).argmin()) for e in ends)
    return X[i0:i1 + 1]


BEACH_POLY = {k: _beach_poly(k) for k in CHAINS}


def beach_dist(lat, lon, beach):
    """unsigned distance (m) to the OSM beach line (between the beach end points) of `beach`."""
    x, y = G.xy(np.atleast_1d(np.asarray(lat, float)), np.atleast_1d(np.asarray(lon, float)))
    P = BEACH_POLY[beach]; best = np.full(len(np.atleast_1d(x)), np.inf)
    for a, b in zip(P[:-1], P[1:]):
        best = np.minimum(best, _seg_dist(np.atleast_1d(x), np.atleast_1d(y), a, b))
    return best


def signed_coast_dist(lat, lon):
    d = coast_dist(lat, lon); w = is_water(lat, lon)
    return np.where(w, d, -d)


def pins():
    rows = [r for r in csv.DictReader(open(os.path.join(WR, 'sat', 'transects.csv'))) if r['kind'] == 'pin']
    return {r['id']: dict(beach=r['beach'], lat=float(r['lat']), lon=float(r['lon']), normal=float(r['normal_deg'])) for r in rows}


# provisional normals from the brief, for reference only (the computed ones in sat/transects.csv are used)
BRIEF_NORMALS = {'S_W500': 131, 'S_town': 160, 'S_E500': 230, 'C_W200': 150, 'C_mid': 187, 'C_Epin': 248}


def profile_points(pin, step=25, maxd=800):
    d = np.arange(0, maxd + 1, step)
    pts = [G.offset((pin['lat'], pin['lon']), pin['normal'], float(s)) for s in d]
    return d, np.array([p[0] for p in pts]), np.array([p[1] for p in pts])


_tide_cache = {}


def tide_day(day):
    """day = 'YYYYMMDD' -> (np.array of datetime64[s] UTC, np.array of m above MLLW) 6-minute predictions."""
    if day in _tide_cache: return _tide_cache[day]
    url = ('https://api.tidesandcurrents.noaa.gov/api/prod/datagetter?product=predictions&application=wave_review'
           f'&station=9684403&datum=MLLW&time_zone=gmt&units=metric&format=json&interval=6&begin_date={day}&end_date={day}')
    p, s = get(f'tide/tide6_{day}.json', url)
    if s not in (200, 'cached'): raise RuntimeError(f'tide fetch failed {day} {s}')
    pr = json.load(open(p))['predictions']
    t = np.array([np.datetime64(r['t'].replace(' ', 'T') + ':00') for r in pr]); v = np.array([float(r['v']) for r in pr])
    _tide_cache[day] = (t, v); return t, v


def tide_at(times):
    """times: iterable of numpy datetime64 (UTC). Linear interpolation of 6-min predictions (m above MLLW)."""
    times = np.asarray(times, dtype='datetime64[s]'); out = np.full(len(times), np.nan)
    days = sorted(set(str(t)[:10].replace('-', '') for t in times))
    T = []; V = []
    for dd in days:
        nd = (datetime.datetime.strptime(dd, '%Y%m%d') + datetime.timedelta(days=1)).strftime('%Y%m%d')
        for x in (dd, nd):
            t, v = tide_day(x); T.append(t); V.append(v)
    T = np.concatenate(T); V = np.concatenate(V); o = np.argsort(T); T = T[o]; V = V[o]
    tt = T.astype('int64').astype(float)
    return np.interp(times.astype('int64').astype(float), tt, V)


MSL_ABOVE_MLLW = 4.57 * 0.3048  # Puntarenas 9684403 accepted datums (feet, MLLW = -4.57 ft relative to MSL = 0)

# Local tide model fitted by icesat2_grade.py [C]: ICESat-2 sea-surface ellipsoidal height over the bays vs the
# Puntarenas prediction, 19 passes 2018-2025: h = 0.76 * tide_P(MLLW) + 9.60 m, residual sd 0.13 m, r = 0.98.
# => local tide above local MLLW ~ 0.76 * tide_P ; local MLLW ~ 9.60 m above the WGS84 ellipsoid (ITRF/ATL03 frame).
TIDE_RATIO = 0.76
MLLW_ELLIP = 9.60
