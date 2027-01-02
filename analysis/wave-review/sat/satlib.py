"""Shared helpers for the Sentinel-2 waterline / surf-zone analysis.
Projection helpers copied from ../geo/geo_lib.py (local equirectangular about 9.87 N, -85.52 E) so that
sat/ is self-contained. Raster work is in UTM 16N (EPSG:32616), the native Sentinel-2 grid of tile 16PFR."""
import json, math, os
import numpy as np
from pyproj import Transformer

LAT0, LON0 = 9.87, -85.52
KX = 111320.0 * math.cos(math.radians(LAT0)); KY = 110574.0
HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, 'data')
GEO = os.path.join(HERE, '..', 'geo')

def xy(lat, lon):
    return (np.asarray(lon) - LON0) * KX, (np.asarray(lat) - LAT0) * KY

def ll(x, y):
    return LAT0 + np.asarray(y) / KY, LON0 + np.asarray(x) / KX

def load_coast(*files):
    ways = {}
    for f in files:
        for e in json.load(open(f))['elements']:
            if e['type'] == 'way' and e.get('tags', {}).get('natural') == 'coastline' and 'geometry' in e:
                ways[e['id']] = [(p['lat'], p['lon']) for p in e['geometry']]
    return ways

def segments(ways):
    A = []; B = []
    for g in ways.values():
        x, y = xy([p[0] for p in g], [p[1] for p in g])
        A.append(np.c_[x[:-1], y[:-1]]); B.append(np.c_[x[1:], y[1:]])
    return np.vstack(A), np.vstack(B)

def is_water_xy(ox, oy, A, B):
    """Parity test with a due-south ray (see geo_lib.is_water)."""
    ex, ey = B[:, 0] - A[:, 0], B[:, 1] - A[:, 1]
    dx, dy = 0.0, -1.0
    den = dx * ey - dy * ex
    with np.errstate(divide='ignore', invalid='ignore'):
        wx, wy = A[:, 0] - ox, A[:, 1] - oy
        t = (wx * ey - wy * ex) / den; u = (wx * dy - wy * dx) / den
    n = int(((np.abs(den) > 1e-12) & (t > 0) & (u >= 0) & (u < 1)).sum())
    return n % 2 == 0

# UTM
_to_utm = Transformer.from_crs(4326, 32616, always_xy=True)
_to_ll = Transformer.from_crs(32616, 4326, always_xy=True)
def utm(lat, lon):
    return _to_utm.transform(np.asarray(lon), np.asarray(lat))
def utm2ll(e, n):
    lon, lat = _to_ll.transform(np.asarray(e), np.asarray(n)); return lat, lon

# Analysis window on the 16PFR 10 m grid (tile origin 600000, 1100040). Multiples of 20 m so the 20 m bands align.
WIN_E0, WIN_E1 = 660000.0, 666800.0
WIN_N0, WIN_N1 = 1089800.0, 1093400.0
TILE_E0, TILE_N1 = 600000.0, 1100040.0

def win_rc(res):
    """(row_off, col_off, height, width) of the analysis window on a grid of resolution res."""
    c0 = int(round((WIN_E0 - TILE_E0) / res)); r0 = int(round((TILE_N1 - WIN_N1) / res))
    w = int(round((WIN_E1 - WIN_E0) / res)); h = int(round((WIN_N1 - WIN_N0) / res))
    return r0, c0, h, w

def bilinear(img, e, n, res):
    """Bilinear sample of a window array (pixel-centre registered) at UTM e,n. NaN outside."""
    c = (np.asarray(e) - WIN_E0) / res - 0.5; r = (WIN_N1 - np.asarray(n)) / res - 0.5
    c0 = np.floor(c).astype(int); r0 = np.floor(r).astype(int); fc = c - c0; fr = r - r0
    H, W = img.shape
    ok = (c0 >= 0) & (r0 >= 0) & (c0 < W - 1) & (r0 < H - 1)
    c0 = np.clip(c0, 0, W - 2); r0 = np.clip(r0, 0, H - 2)
    v = (img[r0, c0] * (1 - fc) * (1 - fr) + img[r0, c0 + 1] * fc * (1 - fr) +
         img[r0 + 1, c0] * (1 - fc) * fr + img[r0 + 1, c0 + 1] * fc * fr)
    return np.where(ok, v, np.nan)

def nearest(img, e, n, res):
    c = np.floor((np.asarray(e) - WIN_E0) / res).astype(int); r = np.floor((WIN_N1 - np.asarray(n)) / res).astype(int)
    H, W = img.shape; ok = (c >= 0) & (r >= 0) & (c < W) & (r < H)
    return np.where(ok, img[np.clip(r, 0, H - 1), np.clip(c, 0, W - 1)], 0)

M2FT = 3.28084

# ---- raster window reading with on-disk cache (COG range requests) ----
os.environ.setdefault('GDAL_HTTP_USERAGENT', 'wave-review/1.0')
os.environ.setdefault('GDAL_DISABLE_READDIR_ON_OPEN', 'EMPTY_DIR')
os.environ.setdefault('CPL_VSIL_CURL_ALLOWED_EXTENSIONS', '.tif')
os.environ.setdefault('GDAL_HTTP_MAX_RETRY', '4'); os.environ.setdefault('GDAL_HTTP_RETRY_DELAY', '2')
RES = {'blue': 10, 'green': 10, 'red': 10, 'nir': 10, 'swir16': 20, 'scl': 20}

def read_band(item, band):
    """Return the analysis-window array (uint16/uint8) for item[band], cached as data/win/<id>_<band>.npy."""
    import rasterio
    from rasterio.windows import Window
    d = os.path.join(DATA, 'win'); os.makedirs(d, exist_ok=True)
    f = os.path.join(d, f"{item['id']}_{band}.npy")
    if os.path.exists(f):
        return np.load(f)
    r0, c0, h, w = win_rc(RES[band])
    with rasterio.open('/vsicurl/' + item['assets'][band]) as src:
        assert src.crs.to_epsg() == 32616 and abs(src.bounds.left - TILE_E0) < 1 and abs(src.bounds.top - TILE_N1) < 1
        a = src.read(1, window=Window(c0, r0, w, h))
    np.save(f, a); return a

def reflectance(item, band):
    """BOA reflectance. Baseline >= 04.00 carries a +1000 DN offset (BOA_ADD_OFFSET = -1000); older baselines none."""
    a = read_band(item, band).astype(np.float32)
    # Earth Search flags items whose DNs already had the offset removed ('earthsearch:boa_offset_applied').
    # c1 items carry no flag; their DNs still include the offset (checked: clear-water NIR DN ~1000-1100).
    applied = bool(item.get('offset_applied'))
    off = 1000.0 if (float(item['baseline']) >= 4.0 and not applied) else 0.0
    r = (a - off) / 10000.0
    r[a == 0] = np.nan
    return r

def load_transects():
    import csv
    return list(csv.DictReader(open(os.path.join(HERE, 'transects.csv'))))

XS = np.arange(-200.0, 800.0 + 1e-6, 2.0)   # cross-shore sample positions (m seaward of OSM line)

def transect_utm(t, xs=XS):
    e0, n0 = utm(float(t['lat']), float(t['lon']))
    # bearing in the local equirectangular frame ~ true bearing; grid convergence at -85.5 (1.5 deg E of CM) is ~0.26 deg
    b = math.radians(float(t['normal_deg']) - GRID_CONV)
    return e0 + xs * math.sin(b), n0 + xs * math.cos(b)

# UTM grid convergence at the site (deg): true bearing - grid bearing
GRID_CONV = math.degrees(math.atan(math.tan(math.radians(-85.51 + 87.0)) * math.sin(math.radians(9.87))))
