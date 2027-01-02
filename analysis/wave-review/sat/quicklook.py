"""Quick-look chips: true colour (and NIR) crops of each beach with the OSM coastline and the detected waterlines.
Usage (from sat/): ../.venv/bin/python -I quicklook.py SCENE_ID [...]   -> quicklooks/<date>_<beach>.png
Markers per transect: yellow = NDWI, cyan = MNDWI (Otsu), magenta = NIR, orange = MNDWI high threshold (foam-as-water), green = NDWI 25 % level threshold; white dots = OSM coastline origin;
red squares = outermost beach whitewater, blue bars = seaward edge of the inner surf band (if surf_width.csv exists)."""
import sys, os, json, csv
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L

SC = {s['id']: s for s in json.load(open(os.path.join(L.DATA, 'scenes_all.json')))}
T = {t['id']: t for t in L.load_transects()}
WL = list(csv.DictReader(open(os.path.join(L.HERE, 'waterlines.csv'))))
SW = list(csv.DictReader(open(os.path.join(L.HERE, 'surf_width.csv')))) if os.path.exists(os.path.join(L.HERE, 'surf_width.csv')) else []
BOX = {'samara': (660600, 663800, 1090600, 1092700), 'carrillo': (664900, 666700, 1090500, 1091900)}
UP = int(os.environ.get('QL_UP', '4'))
if os.environ.get('QL_BOX'):   # e.g. QL_BOX=town:661300,662700,1091850,1092550
    nm, v = os.environ['QL_BOX'].split(':'); BOX = {nm: tuple(float(a) for a in v.split(','))}
    BEACH_OF = {nm: os.environ.get('QL_BEACH', 'samara')}
else:
    BEACH_OF = {k: k for k in BOX}
ways = L.load_coast(os.path.join(L.GEO, 'data/osm_bay.json'))
def to_px(e, n, box):
    return ((np.asarray(e) - box[0]) / 10 * UP, (box[3] - np.asarray(n)) / 10 * UP)
for sid in sys.argv[1:]:
    s = SC[sid]; it = s['item']
    R = {b: L.reflectance(it, b) for b in ('blue', 'green', 'red', 'nir')}
    for beach, box in BOX.items():
        c0 = int((box[0] - L.WIN_E0) / 10); c1 = int((box[1] - L.WIN_E0) / 10)
        r0 = int((L.WIN_N1 - box[3]) / 10); r1 = int((L.WIN_N1 - box[2]) / 10)
        rgb = np.dstack([R[b][r0:r1, c0:c1] for b in ('red', 'green', 'blue')])
        rgb = np.clip((rgb - 0.0) / 0.25, 0, 1) ** 0.6
        nir = np.clip(R['nir'][r0:r1, c0:c1] / 0.3, 0, 1) ** 0.6
        im1 = Image.fromarray((np.nan_to_num(rgb) * 255).astype(np.uint8)).resize(((c1 - c0) * UP, (r1 - r0) * UP), Image.NEAREST)
        im2 = Image.fromarray((np.nan_to_num(nir) * 255).astype(np.uint8)).convert('RGB').resize(im1.size, Image.NEAREST)
        out = Image.new('RGB', (im1.size[0], im1.size[1] * 2 + 20)); out.paste(im1, (0, 20)); out.paste(im2, (0, im1.size[1] + 20))
        d = ImageDraw.Draw(out)
        d.text((4, 4), f"{sid}  {s['datetime_local']} local  tide {s['tide_m']:.2f} m ({s['tide_m']*L.M2FT:.1f} ft) MLLW  top: true colour, bottom: NIR", fill=(255, 255, 255))
        for yoff in (20, im1.size[1] + 20):
            for wid, g in ways.items():
                e, n = L.utm([p[0] for p in g], [p[1] for p in g]); px, py = to_px(e, n, box)
                d.line(list(zip(px, py + yoff)), fill=(255, 255, 255), width=1)
            for r in WL:
                if r['scene'] != sid or r['beach'] != BEACH_OF[beach]: continue
                t = T[r['transect']]
                e, n = L.transect_utm(t, np.array([-200.0, 800.0])); px, py = to_px(e, n, box)
                d.line([(px[0], py[0] + yoff), (px[1], py[1] + yoff)], fill=(90, 90, 90), width=1)
                for nm, col in (('ndwi', (255, 255, 0)), ('mndwi', (0, 255, 255)), ('nir', (255, 0, 255)), ('mndwihi', (255, 128, 0)), ('ndwi25', (0, 255, 0))):
                    if r[f'xw_{nm}'] == '': continue
                    e, n = L.transect_utm(t, np.array([float(r[f'xw_{nm}'])])); px, py = to_px(e, n, box)
                    d.ellipse([px[0] - 3, py[0] + yoff - 3, px[0] + 3, py[0] + yoff + 3], outline=col, width=2)
                if r['good'] != '1':
                    e, n = L.transect_utm(t, np.array([0.0])); px, py = to_px(e, n, box)
                    d.text((px[0] + 4, py[0] + yoff), 'x', fill=(255, 0, 0))
            for r in SW:
                if r['scene'] != sid or r['beach'] != BEACH_OF[beach] or r['outer_ww_x_m'] in ('', 'nan'): continue
                e, n = L.transect_utm(T[r['transect']], np.array([float(r['outer_ww_x_m'])])); px, py = to_px(e, n, box)
                d.rectangle([px[0] - 2, py[0] + yoff - 2, px[0] + 2, py[0] + yoff + 2], outline=(255, 60, 60), width=2)
                if r['inner_width_m'] != '<20':
                    e, n = L.transect_utm(T[r['transect']], np.array([float(r['xw_m']) + float(r['inner_width_m_num'])])); px, py = to_px(e, n, box)
                    d.line([px[0] - 4, py[0] + yoff, px[0] + 4, py[0] + yoff], fill=(0, 120, 255), width=3)
        f = os.path.join(L.HERE, 'quicklooks', f"{s['datetime_local'][:10]}_{beach}.png"); out.save(f); print(f)
