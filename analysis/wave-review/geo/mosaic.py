"""Stitch Esri World Imagery z15 tiles (geo/data/tiles) and overlay OSM coastline, beach, grid and points.
Usage: python3 -I mosaic.py data/tiles data/osm_bay.json data/mosaic_crop.png [S N W E]
Web-Mercator tile maths (exact for the tiles). Imagery ~4.8 m/px at z15 (this latitude).
Used only for visual identification of reef whitewater (descriptive, not measured)."""
import sys, os, json, math
from PIL import Image, ImageDraw
tdir, osmf, out = sys.argv[1:4]
S, N, Wl, E = (float(v) for v in sys.argv[4:8]) if len(sys.argv) > 7 else (9.855, 9.885, -85.545, -85.500)
Z = int(os.environ.get("TZ_LEVEL", "15"))
files = [f for f in os.listdir(tdir) if f.startswith('t_')]
xs = sorted({int(f.split('_')[1]) for f in files}); ys = sorted({int(f.split('_')[2].split('.')[0]) for f in files})
im = Image.new('RGB', (256 * len(xs), 256 * len(ys)))
for f in files:
    x = int(f.split('_')[1]); y = int(f.split('_')[2].split('.')[0])
    im.paste(Image.open(os.path.join(tdir, f)).convert('RGB'), ((x - xs[0]) * 256, (y - ys[0]) * 256))
def px(lat, lon):
    n = 2 ** Z
    x = (lon + 180) / 360 * n; y = (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n
    return ((x - xs[0]) * 256, (y - ys[0]) * 256)
x0, y0 = px(N, Wl); x1, y1 = px(S, E)
OW = 1400; sc = OW / (x1 - x0)
im = im.crop((int(x0), int(y0), int(x1), int(y1))).resize((OW, int((y1 - y0) * sc)), Image.LANCZOS)
def P(lat, lon):
    a, b = px(lat, lon); return ((a - int(x0)) * sc, (b - int(y0)) * sc)
d = ImageDraw.Draw(im)
osm = json.load(open(osmf))
for e in osm['elements']:
    t = e.get('tags', {})
    if e['type'] == 'way' and t.get('natural') in ('coastline', 'beach'):
        d.line([P(p['lat'], p['lon']) for p in e['geometry']],
               fill=(255, 255, 0) if t['natural'] == 'coastline' else (255, 0, 255), width=2)
step = 0.0025
lat = math.ceil(S / step) * step
while lat < N:
    d.line([P(lat, Wl), P(lat, E)], fill=(0, 255, 255), width=1)
    d.text((P(lat, Wl)[0] + 3, P(lat, Wl)[1] + 2), '%.4f' % lat, fill=(255, 255, 255)); lat += step
lon = math.ceil(Wl / step) * step
while lon < E:
    d.line([P(N, lon), P(S, lon)], fill=(0, 255, 255), width=1)
    d.text((P(N, lon)[0] + 3, 3), '%.4f' % lon, fill=(255, 255, 255)); lon += step
im.save(out)
print(out, im.size, 'bbox', S, N, Wl, E)
