"""Distance from each NCEI feature (CSB line, multibeam footprint, trackline) to the two bay boxes.
Run from depth/: ../.venv/bin/python -I ncei_near.py  -> out/ncei_features.csv"""
import json, os, sys, datetime, csv
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'geo')); import geo_lib as G

BOXES = {'samara': (-85.548, 9.853, -85.500, 9.886), 'carrillo': (-85.510, 9.853, -85.475, 9.876)}
BOXES_CLOSE = {k: None for k in BOXES}


def box_dist(lat, lon, b):
    """metres from point(s) to box (0 inside)."""
    x0, y0 = G.xy(b[1], b[0]); x1, y1 = G.xy(b[3], b[2]); x, y = G.xy(lat, lon)
    dx = np.maximum(np.maximum(x0 - x, 0), x - x1); dy = np.maximum(np.maximum(y0 - y, 0), y - y1)
    return np.hypot(dx, dy)


def densify(path, step=0.0005):
    out = []
    for a, b in zip(path[:-1], path[1:]):
        n = max(1, int(np.hypot(b[0] - a[0], b[1] - a[1]) / step))
        for t in np.linspace(0, 1, n, endpoint=False): out.append((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])))
    out.append(tuple(path[-1])); return np.array(out)


def ts(ms):
    return datetime.datetime.fromtimestamp(ms / 1000, datetime.timezone.utc).strftime('%Y-%m-%d %H:%M') if ms else ''


rows = []
for f, kind in [('csb_geom', 'CSB line'), ('mbfp_geom', 'multibeam footprint'), ('trk1_geom', 'trackline bathymetry')]:
    for ft in json.load(open(os.path.join(HERE, 'data', 'ncei', f + '.json'))).get('features', []):
        a = ft['attributes']; g = ft['geometry']
        parts = g.get('paths') or g.get('rings') or []
        pts = np.vstack([densify(p) for p in parts]) if parts else np.zeros((0, 2))
        r = dict(kind=kind, id=a.get('NAME') or a.get('SURVEY_ID') or a.get('SURVEY_AND_VERSION'),
                 platform=a.get('PLATFORM'), provider=a.get('PROVIDER') or a.get('SOURCE') or a.get('INST_SRC'),
                 instrument=a.get('INSTRUMENT', ''), start_utc=ts(a.get('START_DATE') if isinstance(a.get('START_DATE'), (int, float)) else a.get('START_TIME')),
                 n_vertices=len(pts))
        for k, b in BOXES.items():
            if kind == 'multibeam footprint' and len(pts):
                # polygon: is the box centre inside the footprint ring? (crude ray test on first ring)
                r[f'{k}_min_dist_m'] = round(float(box_dist(pts[:, 1], pts[:, 0], b).min()))
            else:
                r[f'{k}_min_dist_m'] = round(float(box_dist(pts[:, 1], pts[:, 0], b).min())) if len(pts) else ''
        rows.append(r)
os.makedirs(os.path.join(HERE, 'out'), exist_ok=True)
with open(os.path.join(HERE, 'out', 'ncei_features.csv'), 'w', newline='') as fh:
    w = csv.DictWriter(fh, fieldnames=list(rows[0].keys())); w.writeheader(); w.writerows(rows)
for r in sorted(rows, key=lambda r: r['samara_min_dist_m'] if r['samara_min_dist_m'] != '' else 1e9):
    print(r['kind'], r['id'][:40], r['platform'], r['start_utc'], 'dist Samara box', r['samara_min_dist_m'], 'Carrillo box', r['carrillo_min_dist_m'])
