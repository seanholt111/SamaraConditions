"""Fetch Esri World Imagery tiles for a lat/lon box, sequentially, skipping ones already on disk.
Usage: python -I fetch_tiles.py OUTDIR Z S N W E [MAXNEW]
Tiles saved as OUTDIR/t_X_Y.jpg (same naming as ../geo/data/tiles16)."""
import sys, os, math, time, requests
out, Z = sys.argv[1], int(sys.argv[2]); S, N, W, E = (float(v) for v in sys.argv[3:7])
MAXNEW = int(sys.argv[7]) if len(sys.argv) > 7 else 40
def tile(lat, lon):
    n = 2 ** Z; return int((lon + 180) / 360 * n), int((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n)
x0, y0 = tile(N, W); x1, y1 = tile(S, E)
os.makedirs(out, exist_ok=True); new = 0
for x in range(x0, x1 + 1):
    for y in range(y0, y1 + 1):
        f = os.path.join(out, 't_%d_%d.jpg' % (x, y))
        if os.path.exists(f): continue
        if new >= MAXNEW: print('MAXNEW reached'); sys.exit(0)
        r = requests.get('https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/%d/%d/%d' % (Z, y, x),
                         headers={'User-Agent': 'wave-review/1.0'}, timeout=30)
        if r.status_code == 200 and r.content[:2] == b'\xff\xd8':
            open(f, 'wb').write(r.content); new += 1
        else: print('fail', x, y, r.status_code)
        time.sleep(0.4)
print('tiles x %d-%d y %d-%d, new %d' % (x0, x1, y0, y1, new))
