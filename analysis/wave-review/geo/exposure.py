"""Q3: straight-line swell windows (1-degree rays) from beach, outside-reef and model-cell points.
Usage: python3 -I exposure.py data/osm_bay.json data/osm_coast_wide.json > out/exposure.txt
A bearing is 'open' if a ray from the point toward that bearing travels >= MAXD without crossing an OSM
natural=coastline segment. Open bearing b means swell travelling FROM b can reach the point in a straight line
(no diffraction/refraction considered -- in reality energy also bends around headlands and over reefs).
Scenarios:
  S1 'land'   : OSM coastline incl. Isla Chora and Punta Indio islets, EXCLUDING way 469791216
                (a closed 'coastline' loop in mid-bay that imagery shows as unvegetated reef with whitewater).
  S1osm       : OSM exactly as mapped (469791216 treated as land).
  S2 'reef'   : S1 + estimated reef/whitewater patches digitised by eye from Esri World Imagery (z16, one
                undated image; ESTIMATED, +-30 m) + way 469791216. Gaps between patches stay open."""
import sys, math
import numpy as np
sys.path.insert(0, __import__('os').path.dirname(__file__))
import geo_lib as G

osm_bay, osm_wide = sys.argv[1:3]
MAXD = 20000.0
ways = G.load_coast(osm_bay, osm_wide)
from reef_est import REEF
A1, B1 = G.segments(ways, exclude=(469791216,))
A0, B0 = G.segments(ways)
A2, B2 = G.segments({**ways, **REEF})

central = (9.879261, -85.527225)      # from beach.py: coastline pt nearest OSM 'Sámara' village node
pts = {
    'beach_central(town)': G.offset(central, 159.3, 50),
    'beach_apex(9.8799,-85.5232)': G.offset((9.87990, -85.52320), 180.0, 50),
    'beach_east_end': G.offset((9.87003, -85.50894), 241.6, 50),
    'beach_west_end': G.offset((9.87570, -85.53161), 129.1, 50),
    'outside_reef(9.8650,-85.5225)': (9.8650, -85.5225),
    'cell_old 9.875,-85.54166': (9.875, -85.54166),
    'cell_MFWAM/GFS016 9.8333,-85.5': (9.833336, -85.5),
    'cell_0.25deg 9.75,-85.5': (9.75, -85.5),
    'cell_ECMWF-WAM probe 9.876977,-85.59439': (9.876977, -85.59439),
}
KEY = [188, 200, 215, 225, 240, 255, 270, 280, 290, 300]
def run(p, A, B):
    hits = {b: G.ray_first_hit(p, b, A, B, MAXD) for b in range(360)}
    return hits, G.sectors([b for b, h in hits.items() if h is None])
print('MAXD = %.0f km; bearings = direction swell comes FROM (computed)\n' % (MAXD / 1000))
for name, p in pts.items():
    wet = G.is_water(p, A0, B0)
    dn, q = G.nearest_on_segments(p, A0, B0)
    print('%s  (%.5f, %.5f)  water=%s  nearest coastline %.0f m at %.5f,%.5f' % (name, p[0], p[1], wet, dn, q[0], q[1]))
    if not wet:
        print('   ON LAND per OSM coastline -> no straight-line swell window defined at this exact point\n'); continue
    for sc, (A, B) in (('S1 land', (A1, B1)), ('S1osm', (A0, B0)), ('S2 reef', (A2, B2))):
        hits, sec = run(p, A, B)
        w = sum(e - s + 1 for s, e in sec)
        print('   %-8s open: %s  (total %d deg)' % (sc, ', '.join('%d-%d' % (s % 360, e % 360) for s, e in sec) or 'none', w))
        if sc == 'S1 land':
            print('            key bearings (first land hit m, or OPEN): ' +
                  ' '.join('%d:%s' % (b, 'OPEN' if hits[b] is None else '%.0f' % hits[b]) for b in KEY))
    print()
