"""Shared helpers for the Sámara geography review (numpy only).
Projection: local equirectangular about LAT0/LON0 (x east, y north, metres):
  x = (lon-LON0)*111320*cos(LAT0), y = (lat-LAT0)*110574.
Error vs geodesic < ~0.5 % within ~50 km and < ~2 % at 200 km at this latitude; fine for bearings/distances here.
Bearings are compass degrees (0=N, 90=E), true north."""
import json, math
import numpy as np

LAT0, LON0 = 9.87, -85.52
KX = 111320.0 * math.cos(math.radians(LAT0)); KY = 110574.0

def xy(lat, lon):
    return (np.asarray(lon) - LON0) * KX, (np.asarray(lat) - LAT0) * KY

def ll(x, y):
    return LAT0 + np.asarray(y) / KY, LON0 + np.asarray(x) / KX

def bearing_dist(p, q):
    """p,q = (lat,lon). returns (bearing p->q deg, distance m)"""
    x1, y1 = xy(*p); x2, y2 = xy(*q)
    dx, dy = float(x2 - x1), float(y2 - y1)
    return (math.degrees(math.atan2(dx, dy)) % 360, math.hypot(dx, dy))

def offset(p, brg, d):
    x, y = xy(*p); b = math.radians(brg)
    la, lo = ll(x + d * math.sin(b), y + d * math.cos(b)); return float(la), float(lo)

def load_coast(*files, extra_ways=None):
    """Return dict way_id -> list[(lat,lon)] for natural=coastline, deduped across files."""
    ways = {}
    for f in files:
        for e in json.load(open(f))['elements']:
            if e['type'] == 'way' and e.get('tags', {}).get('natural') == 'coastline' and 'geometry' in e:
                ways[e['id']] = [(p['lat'], p['lon']) for p in e['geometry']]
    if extra_ways:
        ways.update(extra_ways)
    return ways

def segments(ways, exclude=()):
    A = []; B = []
    for wid, g in ways.items():
        if wid in exclude: continue
        x, y = xy([p[0] for p in g], [p[1] for p in g])
        A.append(np.c_[x[:-1], y[:-1]]); B.append(np.c_[x[1:], y[1:]])
    return np.vstack(A), np.vstack(B)

def ray_first_hit(p, brg, A, B, maxd):
    """Distance (m) along ray from p (lat,lon) at bearing brg to first segment crossing, or None within maxd."""
    ox, oy = xy(*p); ox, oy = float(ox), float(oy)
    b = math.radians(brg); dx, dy = math.sin(b), math.cos(b)
    ex, ey = B[:, 0] - A[:, 0], B[:, 1] - A[:, 1]
    den = dx * ey - dy * ex
    with np.errstate(divide='ignore', invalid='ignore'):
        wx, wy = A[:, 0] - ox, A[:, 1] - oy
        t = (wx * ey - wy * ex) / den          # along ray
        u = (wx * dy - wy * dx) / den          # along segment
    ok = (np.abs(den) > 1e-12) & (t > 1e-6) & (u >= 0) & (u <= 1) & (t <= maxd)
    return float(t[ok].min()) if ok.any() else None

def is_water(p, A, B):
    """Parity test with a due-south ray to 9.0N (no land south of the Nicoya coast along these longitudes
    inside the extract). Odd crossings = point is on land side? Coastline ways have land on the left;
    a point at sea south of the coast is crossed 0 times (even) -> water."""
    ox, oy = xy(*p); ox, oy = float(ox), float(oy)
    ex, ey = B[:, 0] - A[:, 0], B[:, 1] - A[:, 1]
    dx, dy = 0.0, -1.0
    den = dx * ey - dy * ex
    with np.errstate(divide='ignore', invalid='ignore'):
        wx, wy = A[:, 0] - ox, A[:, 1] - oy
        t = (wx * ey - wy * ex) / den; u = (wx * dy - wy * dx) / den
    n = int(((np.abs(den) > 1e-12) & (t > 0) & (u >= 0) & (u < 1)).sum())
    return n % 2 == 0

def nearest_on_segments(p, A, B):
    ox, oy = xy(*p); P = np.array([float(ox), float(oy)])
    E = B - A; L2 = (E ** 2).sum(1); L2[L2 == 0] = 1e-12
    t = np.clip(((P - A) * E).sum(1) / L2, 0, 1)
    Q = A + E * t[:, None]; d = np.hypot(*(Q - P).T); i = int(d.argmin())
    la, lo = ll(Q[i, 0], Q[i, 1]); return float(d[i]), (float(la), float(lo))

def sectors(bearings_open, step=1):
    """Group a sorted list of open bearings into contiguous [start,end] sectors (wrap-aware)."""
    s = sorted(bearings_open); out = []
    for b in s:
        if out and b - out[-1][1] == step: out[-1][1] = b
        else: out.append([b, b])
    if len(out) > 1 and out[0][0] == 0 and out[-1][1] == 360 - step:
        out[0][0] = out[-1][0] - 360; out.pop()
    return out
