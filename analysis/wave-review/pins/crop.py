"""Stitch tiles (any zoom) and overlay OSM chain with along-shore ticks, streams, beach polygons, pins.
Usage: python -I crop.py TILEDIR Z OUT.png S N W E osm_pins.json osm_wide.json osm_bay.json [TICK_M] [extra.json]
extra.json (optional): {"points":[[lat,lon,label],...], "lines":[[[lat,lon],...],...]}"""
import sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw
import numpy as np
import pins_lib as P, geo_lib as G
tdir, Z, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
S, N, W, E = (float(v) for v in sys.argv[4:8]); fp, fw, fb = sys.argv[8:11]
TICK = float(sys.argv[11]) if len(sys.argv) > 11 else 100
extra = json.load(open(sys.argv[12])) if len(sys.argv) > 12 else {}
files = [f for f in os.listdir(tdir) if f.startswith('t_')]
xs = sorted({int(f.split('_')[1]) for f in files}); ys = sorted({int(f.split('_')[2].split('.')[0]) for f in files})
im = Image.new("RGB", (256 * (xs[-1] - xs[0] + 1), 256 * (ys[-1] - ys[0] + 1)))
for f in files:
    x = int(f.split('_')[1]); y = int(f.split('_')[2].split('.')[0])
    im.paste(Image.open(os.path.join(tdir, f)).convert('RGB'), ((x - xs[0]) * 256, (y - ys[0]) * 256))
def px(lat, lon):
    n = 2 ** Z; return (((lon + 180) / 360 * n - xs[0]) * 256, ((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n - ys[0]) * 256)
a0, b0 = px(N, W); a1, b1 = px(S, E)
im = im.crop((int(a0), int(b0), int(a1), int(b1)))
sc = min(1.0, 1400 / im.size[0]) if im.size[0] > 1400 else 1.0
if sc != 1.0: im = im.resize((int(im.size[0] * sc), int(im.size[1] * sc)), Image.LANCZOS)
def Q(lat, lon):
    a, b = px(lat, lon); return ((a - int(a0)) * sc, (b - int(b0)) * sc)
d = ImageDraw.Draw(im)
ways, els = P.load_all(fp, fw, fb)
for e in els:
    t = e.get('tags', {})
    if e['type'] == 'way' and 'geometry' in e and (t.get('natural') == 'beach' or 'waterway' in t):
        d.line([Q(p['lat'], p['lon']) for p in e['geometry']], fill=(255, 0, 255) if 'natural' in t else (0, 160, 255), width=1)
for wid, g in ways.items():
    d.line([Q(*p) for p in g], fill=(255, 255, 0), width=1)
X, Y, Ss, Ww = P.chain(ways)
s = 0.0
while s < Ss[-1]:
    la, lo = P.at_s(s, X, Y, Ss)
    if S <= la <= N and W <= lo <= E:
        q = Q(la, lo); d.ellipse([q[0]-2, q[1]-2, q[0]+2, q[1]+2], fill=(255, 0, 0)); d.text((q[0]+3, q[1]-12), '%d' % s, fill=(255, 255, 255))
    s += TICK
for ln in extra.get('lines', []):
    d.line([Q(*p) for p in ln], fill=(0, 255, 0), width=1)
for la, lo, lab in extra.get('points', []):
    q = Q(la, lo); d.ellipse([q[0]-3, q[1]-3, q[0]+3, q[1]+3], outline=(0, 255, 0)); d.text((q[0]+4, q[1]+2), lab, fill=(0, 255, 0))
GRID = float(os.environ.get('GRID', '0'))
if GRID:
    v = math.ceil(S / GRID) * GRID
    while v < N:
        d.line([Q(v, W), Q(v, E)], fill=(0, 255, 255), width=1); d.text((Q(v, W)[0] + 2, Q(v, W)[1] + 1), '%.4f' % v, fill=(0, 255, 255)); v += GRID
    v = math.ceil(W / GRID) * GRID
    while v < E:
        d.line([Q(N, v), Q(S, v)], fill=(0, 255, 255), width=1); d.text((Q(N, v)[0] + 2, 2), '%.4f' % v, fill=(0, 255, 255)); v += GRID
# 100 m scale bar
m_per_px = 156543.03 * math.cos(math.radians((S + N) / 2)) / 2 ** Z / sc
L = 100 / m_per_px; d.line([(10, im.size[1]-15), (10+L, im.size[1]-15)], fill=(255, 255, 255), width=3); d.text((12, im.size[1]-30), '100 m', fill=(255, 255, 255))
im.save(out); print(out, im.size, '%.2f m/px' % m_per_px)
