"""Exploration helper: roads/waterways ending near the coastline, coastline ways in the two bays.
Usage: python -I explore.py data/osm_pins.json data/osm_coast_wide.json data/osm_bay.json"""
import sys, json, math
sys.path.insert(0, __import__('os').path.dirname(__file__))
import geo_lib as G
fp, fw, fb = sys.argv[1:4]
ways = G.load_coast(fp, fw, fb)
A, B = G.segments(ways)
box = lambda la, lo: 9.853 <= la <= 9.886 and -85.548 <= lo <= -85.475
print('coastline ways touching boxes:')
for wid, g in ways.items():
    if any(box(*p) for p in g):
        print(' ', wid, len(g), g[0], g[-1])
els = json.load(open(fp))['elements']
for e in els:
    t = e.get('tags', {})
    if e['type'] != 'way' or not ('highway' in t or 'waterway' in t): continue
    g = [(p['lat'], p['lon']) for p in e['geometry']]
    for end in (g[0], g[-1]):
        d, q = G.nearest_on_segments(end, A, B)
        if d < 120 and box(*end):
            print('%s %s %-12s %-25s end %.6f,%.6f  %3.0f m from coast' % ('HWY' if 'highway' in t else 'WTR', e['id'], t.get('highway', t.get('waterway')), t.get('name', ''), end[0], end[1], d))
