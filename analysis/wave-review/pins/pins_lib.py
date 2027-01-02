"""Shared helpers for the six-pin geometry (imports geo_lib copied from ../geo).
Coastline chain: OSM natural=coastline ways 431125168 -> 431125167 -> 416255292 joined end-to-start
(Sámara bay, Punta Indio, Carrillo bay, SE point), densified every 5 m; s = metres along the chain."""
import sys, os, json, math
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import geo_lib as G

CHAIN_IDS = (431125168, 431125167, 416255292)

def load_all(osm_pins, osm_wide, osm_bay):
    ways = G.load_coast(osm_pins, osm_wide, osm_bay)
    els = {}
    for f in (osm_pins, osm_bay):
        for e in json.load(open(f))['elements']:
            els[(e['type'], e['id'])] = e
    return ways, list(els.values())

def chain(ways, step=5.0):
    pts = list(ways[CHAIN_IDS[0]])
    wid_of = [CHAIN_IDS[0]] * len(pts)
    for w in CHAIN_IDS[1:]:
        g = ways[w]; assert abs(g[0][0] - pts[-1][0]) < 1e-7 and abs(g[0][1] - pts[-1][1]) < 1e-7, w
        pts += g[1:]; wid_of += [w] * (len(g) - 1)
    x, y = G.xy([p[0] for p in pts], [p[1] for p in pts])
    X, Y, W = [], [], []
    for i in range(len(x) - 1):
        L = math.hypot(x[i+1]-x[i], y[i+1]-y[i]); n = max(1, int(math.ceil(L / step)))
        for k in range(n):
            X.append(x[i] + (x[i+1]-x[i]) * k / n); Y.append(y[i] + (y[i+1]-y[i]) * k / n); W.append(wid_of[i+1])
    X.append(x[-1]); Y.append(y[-1]); W.append(wid_of[-1])
    X = np.array(X); Y = np.array(Y)
    S = np.r_[0, np.cumsum(np.hypot(np.diff(X), np.diff(Y)))]
    return X, Y, S, np.array(W)

def snap(p, X, Y, S, W):
    """Exact projection of p onto the densified chain (segment-wise). Returns (lat, lon, s, dist, way)."""
    x, y = (float(v) for v in G.xy(*p))
    A = np.c_[X[:-1], Y[:-1]]; B = np.c_[X[1:], Y[1:]]; E = B - A
    L2 = (E ** 2).sum(1); L2[L2 == 0] = 1e-12
    t = np.clip(((np.array([x, y]) - A) * E).sum(1) / L2, 0, 1)
    Q = A + E * t[:, None]; d = np.hypot(Q[:, 0] - x, Q[:, 1] - y); i = int(d.argmin())
    la, lo = G.ll(Q[i, 0], Q[i, 1])
    s = S[i] + t[i] * (S[i+1] - S[i])
    return float(la), float(lo), float(s), float(d[i]), int(W[i+1])

def at_s(s, X, Y, S):
    x = float(np.interp(s, S, X)); y = float(np.interp(s, S, Y)); la, lo = G.ll(x, y); return float(la), float(lo)

def normal(s0, half, X, Y, S, Aw, Bw):
    """PCA seaward normal of chain points with |s-s0|<=half. Returns (bearing, rms, n_pts)."""
    m = np.abs(S - s0) <= half
    P = np.c_[X[m], Y[m]]; c = P.mean(0)
    _, _, vt = np.linalg.svd(P - c); t = vt[0]
    n = np.array([t[1], -t[0]])
    x0 = float(np.interp(s0, S, X)); y0 = float(np.interp(s0, S, Y))
    la, lo = G.ll(x0 + 100 * n[0], y0 + 100 * n[1])
    if not G.is_water((float(la), float(lo)), Aw, Bw): n = -n
    rms = float(np.sqrt((((P - c) @ n) ** 2).mean()))
    return math.degrees(math.atan2(n[0], n[1])) % 360, rms, int(m.sum())

def angdiff(a, b):
    return (a - b + 180) % 360 - 180
