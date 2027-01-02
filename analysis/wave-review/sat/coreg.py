"""Per-scene co-registration check against a median reference, on stable land features.
Usage (from sat/): ../.venv/bin/python -I coreg.py  -> data/coreg.json {scene_id: {dx, dy, peak, n_land}}
Method: NIR 10 m window; land mask = pixels >= 250 m inland of the OSM coastline (so beach/tide never enters) and
not cloud/shadow in SCL. Feature = gradient magnitude of NIR (roads, field and forest edges, cliffs). Reference =
pixel-wise median of the feature over all scenes with corridor cloud < 0.1. Shift = peak of the masked normalised
cross-correlation over +-3 px (30 m), refined by a parabolic fit (sub-pixel). dx east, dy north, in metres: the scene
content is displaced by (dx, dy) relative to the reference, so a feature at reference position p is at p + (dx, dy)."""
import sys, os, json
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L

S = [s for s in json.load(open(os.path.join(L.DATA, 'scenes_all.json'))) if s['cloud_corridor'] < 0.4]
ways = L.load_coast(os.path.join(L.GEO, 'data/osm_bay.json'), os.path.join(L.GEO, 'data/osm_coast_wide.json'))
A, B = L.segments(ways)
r0, c0, H, W = L.win_rc(10)
ee = L.WIN_E0 + (np.arange(W) + 0.5) * 10; nn = L.WIN_N1 - (np.arange(H) + 0.5) * 10
E, N = np.meshgrid(ee, nn)
mf = os.path.join(L.DATA, 'landmask250.npy')
if os.path.exists(mf):
    land = np.load(mf)
else:
    # distance to coastline on a 20 m grid then upsample
    la, lo = L.utm2ll(E[::2, ::2], N[::2, ::2]); x, y = L.xy(la, lo)
    P = np.c_[x.ravel(), y.ravel()]
    Ev = B - A; L2 = (Ev ** 2).sum(1); L2[L2 == 0] = 1e-12
    dmin = np.full(len(P), np.inf)
    for i in range(0, len(A), 200):
        a = A[i:i+200]; e = Ev[i:i+200]; l2 = L2[i:i+200]
        t = np.clip(((P[:, None, :] - a[None]) * e[None]).sum(2) / l2[None], 0, 1)
        q = a[None] + e[None] * t[..., None]
        dmin = np.minimum(dmin, np.hypot(*(q - P[:, None, :]).transpose(2, 0, 1)).min(1))
    wat = np.array([L.is_water_xy(px, py, A, B) for px, py in P])
    land = ((~wat) & (dmin > 250)).reshape(x.shape)
    land = np.repeat(np.repeat(land, 2, 0), 2, 1)[:H, :W]
    np.save(mf, land)

def feat(it):
    a = L.reflectance(it, 'nir'); a = np.nan_to_num(a, nan=np.nanmedian(a))
    gy, gx = np.gradient(a); return np.hypot(gx, gy)

def cloudmask(it):
    scl = L.read_band(it, 'scl'); m = np.isin(scl, [0, 1, 3, 8, 9, 10])
    return np.repeat(np.repeat(m, 2, 0), 2, 1)[:H, :W]

if __name__ == '__main__':
    F = {}; C = {}
    for s in S:
        F[s['id']] = feat(s['item']); C[s['id']] = cloudmask(s['item'])
    ref = np.median(np.stack([F[s['id']] for s in S if s['cloud_corridor'] < 0.1]), 0)
    R = 3; out = {}
    for s in S:
        f = F[s['id']]; m = land & ~C[s['id']]
        # erode a margin so shifts stay inside
        m[:R] = m[-R:] = False; m[:, :R] = m[:, -R:] = False
        cc = np.full((2 * R + 1, 2 * R + 1), np.nan)
        for dy in range(-R, R + 1):
            for dx in range(-R, R + 1):
                # scene pixel at (r - dy, c + dx) <-> reference (r, c): dy north-positive, dx east-positive
                g = np.roll(np.roll(f, dy, 0), -dx, 1)
                a = g[m]; b = ref[m]
                if a.size < 2000: continue
                a = a - a.mean(); b = b - b.mean()
                cc[dy + R, dx + R] = (a * b).sum() / np.sqrt((a * a).sum() * (b * b).sum())
        if np.all(np.isnan(cc)):
            out[s['id']] = dict(dx=None, dy=None, peak=None, n_land=int(m.sum())); continue
        iy, ix = np.unravel_index(np.nanargmax(cc), cc.shape)
        def par(v0, v1, v2):
            d = v0 - 2 * v1 + v2; return 0.0 if (d == 0 or np.isnan(d)) else 0.5 * (v0 - v2) / d
        sx = ix - R + (par(cc[iy, ix-1], cc[iy, ix], cc[iy, ix+1]) if 0 < ix < 2*R else 0)
        sy = iy - R + (par(cc[iy-1, ix], cc[iy, ix], cc[iy+1, ix]) if 0 < iy < 2*R else 0)
        edge = ix in (0, 2 * R) or iy in (0, 2 * R)
        out[s['id']] = dict(dx=round(float(sx) * 10, 1), dy=round(float(sy) * 10, 1), peak=round(float(np.nanmax(cc)), 3),
                            n_land=int(m.sum()), at_edge=bool(edge))
    json.dump(out, open(os.path.join(L.DATA, 'coreg.json'), 'w'), indent=0)
    d = np.array([[v['dx'], v['dy'], v['peak']] for v in out.values() if v['dx'] is not None])
    good = d[d[:, 2] > 0.5]
    print('scenes', len(out), 'peak>0.5', len(good))
    print('dx pct 5/50/95', np.percentile(good[:, 0], [5, 50, 95]), 'dy', np.percentile(good[:, 1], [5, 50, 95]))
    print('radial shift median %.1f m, 90th pct %.1f m' % (np.median(np.hypot(good[:, 0], good[:, 1])), np.percentile(np.hypot(good[:, 0], good[:, 1]), 90)))
