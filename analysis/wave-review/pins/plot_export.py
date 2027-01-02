"""Export clipped plot geometry and draw a quick check map.
Usage: ../.venv/bin/python -I plot_export.py data/osm_pins.json data/osm_coast_wide.json data/osm_bay.json pins_geometry.json OUTDIR
Writes OUTDIR/coast_for_plot.json (plain [lat, lon] lists clipped to two boxes) and OUTDIR/check_map.png."""
import sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import matplotlib; matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Wedge
import geo_lib as G, pins_lib as P
from reef_est import REEF
from carrillo_reef import CARR_REEF
fp, fw, fb, gj, outdir = sys.argv[1:6]
ways, els = P.load_all(fp, fw, fb)
geo = json.load(open(gj))
BOX = {'samara': dict(lat=[9.853, 9.886], lon=[-85.548, -85.500]), 'carrillo': dict(lat=[9.853, 9.876], lon=[-85.510, -85.475])}
def clip(g, b):
    inside = [b['lat'][0] <= la <= b['lat'][1] and b['lon'][0] <= lo <= b['lon'][1] for la, lo in g]
    runs, cur = [], []
    for i, p in enumerate(g):
        keep = inside[i] or (i > 0 and inside[i-1]) or (i + 1 < len(g) and inside[i+1])   # one point beyond edge for continuity
        if keep: cur.append([round(p[0], 7), round(p[1], 7)])
        elif cur: runs.append(cur); cur = []
    if cur: runs.append(cur)
    return [r for r in runs if len(r) > 1]
ISL = {19778929: 'Isla Chora', 19778900: 'islet off Punta Indio', 778031732: 'islet off Punta Indio'}
out = {'note': 'OSM (c) OpenStreetMap contributors, ODbL, Overpass 2027-01-02; reef patches are [E] by eye from Esri imagery. Lists of [lat, lon].',
       'boxes': BOX}
for k, b in BOX.items():
    d = dict(coastline=[], islands=[], reef_loop_469791216=[], reef_estimated=[], streams=[], beaches=[])
    for wid, g in ways.items():
        for r in clip(g, b):
            if wid == 469791216: d['reef_loop_469791216'].append(r)
            elif wid in ISL: d['islands'].append(dict(name=ISL[wid], osm_way=wid, line=r))
            else: d['coastline'].append(dict(osm_way=wid, line=r))
    for src, R in (('geo/reef_est.py', REEF), ('pins/carrillo_reef.py', CARR_REEF)):
        for rid, g in R.items():
            for r in clip(g, b): d['reef_estimated'].append(dict(id=rid, source=src, line=r))
    for e in els:
        t = e.get('tags', {})
        if e['type'] != 'way' or 'geometry' not in e: continue
        g = [(p['lat'], p['lon']) for p in e['geometry']]
        if 'waterway' in t:
            for r in clip(g, b): d['streams'].append(dict(name=t.get('name', ''), kind=t['waterway'], osm_way=e['id'], line=r))
        if t.get('natural') == 'beach':
            for r in clip(g, b): d['beaches'].append(dict(name=t.get('name', ''), osm_way=e['id'], line=r))
    out[k] = d
out['pins'] = [dict(id=p['id'], name=p['name'], lat=p['lat'], lon=p['lon'], normal_deg=p['shore_normal_recommended_deg'],
                    open_land=[[s['from_deg'], s['to_deg']] for s in p['window_land_only']['sectors']],
                    open_reef=[[s['from_deg'], s['to_deg']] for s in p['window_with_reef']['sectors']]) for p in geo['pins']]
json.dump(out, open(os.path.join(outdir, 'coast_for_plot.json'), 'w'))

fig, axs = plt.subplots(1, 2, figsize=(16, 7.5), gridspec_kw=dict(width_ratios=[48, 35]))
INK = '#333333'
for ax, k in zip(axs, ('samara', 'carrillo')):
    b = BOX[k]; d = out[k]
    def pl(line, **kw):
        x, y = G.xy([p[0] for p in line], [p[1] for p in line]); ax.plot(x, y, **kw)
    for c in d['beaches']: pl(c['line'], color='#d9c27a', lw=1)
    for c in d['streams']: pl(c['line'], color='#4a90c2', lw=0.8)
    for c in d['coastline']: pl(c['line'], color=INK, lw=1.2)
    for c in d['islands']: pl(c['line'], color=INK, lw=1.2)
    for c in d['reef_loop_469791216']: pl(c, color='#c0392b', lw=1.2, ls='--')
    for c in d['reef_estimated']: pl(c['line'], color='#c0392b', lw=2)
    for p in geo['pins']:
        if p['beach'] != k: continue
        x0, y0 = (float(v) for v in G.xy(p['lat'], p['lon']))
        for sec, col, R in ((p['window_land_only']['sectors'], '#9ecae1', 1400), (p['window_with_reef']['sectors'], '#3182bd', 1000)):
            for s in sec:
                a, e = s['from_deg'], s['from_deg'] + s['width_deg'] - 1
                # matplotlib wedge angles: counter-clockwise from +x; compass bearing b -> 90-b
                ax.add_patch(Wedge((x0, y0), R, 90 - e - 0.5, 90 - a + 0.5, color=col, alpha=0.45, lw=0))
        n = math.radians(p['shore_normal_recommended_deg'])
        ax.annotate('', xy=(x0 + 450 * math.sin(n), y0 + 450 * math.cos(n)), xytext=(x0, y0), arrowprops=dict(arrowstyle='->', color='#e6550d', lw=2))
        ax.plot(x0, y0, 'o', color='#e6550d', ms=7, mec='white')
        ax.text(x0 - 60 * math.sin(n), y0 - 60 * math.cos(n), '%s\n%.0f°' % (p['id'], p['shore_normal_recommended_deg']), color=INK, fontsize=9, ha='center', va='center',
                bbox=dict(fc='white', ec='none', alpha=0.7, pad=1))
    x0, y0 = G.xy(b['lat'][0], b['lon'][0]); x1, y1 = G.xy(b['lat'][1], b['lon'][1])
    ax.set_xlim(float(x0), float(x1)); ax.set_ylim(float(y0), float(y1)); ax.set_aspect('equal')
    ax.set_title({'samara': 'Bahía Sámara', 'carrillo': 'Playa Carrillo'}[k], color=INK)
    ax.set_xlabel('m east of 85.52 W'); ax.set_ylabel('m north of 9.87 N'); ax.grid(color='#eeeeee', lw=0.5)
from matplotlib.lines import Line2D
from matplotlib.patches import Patch
axs[0].legend(handles=[Line2D([], [], color=INK, label='OSM coastline'), Line2D([], [], color='#c0392b', lw=2, label='reef / whitewater [E]'),
                       Line2D([], [], color='#c0392b', ls='--', label='OSM loop 469791216 (reef)'), Patch(color='#9ecae1', alpha=.6, label='open window, land only (to 1.4 km)'),
                       Patch(color='#3182bd', alpha=.6, label='open window, with reef (to 1.0 km)'), Line2D([], [], color='#e6550d', marker='o', label='pin + shore-normal'),
                       Line2D([], [], color='#4a90c2', label='OSM stream'), Line2D([], [], color='#d9c27a', label='OSM beach polygon')], loc='lower left', fontsize=8)
fig.suptitle('Six beach pins: shore-normals and straight-line open swell windows (rays open to 20 km; wedges drawn short)', color=INK)
fig.tight_layout(); fig.savefig(os.path.join(outdir, 'check_map.png'), dpi=110)
print('wrote coast_for_plot.json, check_map.png')
