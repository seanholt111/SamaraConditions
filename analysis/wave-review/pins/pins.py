"""Six beach pins: snapping, shore-normals, straight-line swell windows, along-shore position, features.
Usage (from analysis/wave-review/pins/):
  ../.venv/bin/python -I pins.py data/osm_pins.json data/osm_coast_wide.json data/osm_bay.json OUTDIR
Writes OUTDIR/pins_geometry.json, OUTDIR/pins_table.txt, OUTDIR/overlay_<id>.json (for crop.py).
Image-derived [E] values come from image_est.py (typed in by hand after looking at the crops).
Projection: geo_lib local equirectangular (error < 0.5 % within 50 km)."""
import sys, os, json, math
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import geo_lib as G, pins_lib as P
from reef_est import REEF as SAM_REEF
from carrillo_reef import CARR_REEF, UNCERT_M
try:
    from image_est import EST
except ImportError:
    EST = {}

fp, fw, fb, outdir = sys.argv[1:5]
ways, els = P.load_all(fp, fw, fb)
X, Y, S, W = P.chain(ways)
LOOP = 469791216
A_land, B_land = G.segments(ways, exclude=(LOOP,))
A_osm, B_osm = G.segments(ways)
A_reef, B_reef = G.segments({**ways, **SAM_REEF, **CARR_REEF})
MAXD = 20000.0

def elem(t, i):
    for e in els:
        if e['type'] == t and e['id'] == i: return e
beach = {}
for bid, key in ((54645026, 'samara'), (84955925, 'carrillo')):
    g = np.array([(p['lat'], p['lon']) for p in elem('way', bid)['geometry']])
    w = tuple(map(float, g[g[:, 1].argmin()])); e = tuple(map(float, g[g[:, 1].argmax()])); so = tuple(map(float, g[g[:, 0].argmin()]))
    beach[key] = dict(way=bid, west_vertex=w, east_vertex=e, south_vertex=so)
sw_s = P.snap(beach['samara']['west_vertex'], X, Y, S, W)[2]
se_s = P.snap(beach['samara']['east_vertex'], X, Y, S, W)[2]
cw_s = P.snap(beach['carrillo']['west_vertex'], X, Y, S, W)[2]
ce_s = P.snap(beach['carrillo']['south_vertex'], X, Y, S, W)[2]
beach['samara'].update(s_west=sw_s, s_east=se_s, length_m=se_s - sw_s,
    ends_rule='west/east = chain points nearest the W-most / E-most vertex of OSM beach way 54645026 (same as geo/beach.py)')
beach['carrillo'].update(s_west=cw_s, s_east=ce_s, length_m=ce_s - cw_s,
    ends_rule='west = chain point nearest the W-most vertex of OSM beach way 84955925; east = its S-most vertex, which lies on the coastline (the E-most vertex is 142 m inland)')

# --- town access: Calle Principal (way 31795769) continues Vía 150 / Ruta del Sol south to the beach
cp = [(p['lat'], p['lon']) for p in elem('way', 31795769)['geometry']]
cp.sort(key=lambda p: -p[0])              # north -> south
end = cp[-1]; brg_last, _ = G.bearing_dist(cp[-2], end)
hit = G.ray_first_hit(end, brg_last, np.c_[X[:-1], Y[:-1]], np.c_[X[1:], Y[1:]], 2000)
town_nominal = G.offset(end, brg_last, hit)

PINS = [
    dict(id='P1', name='Samara north-west end (Cangrejal / field end)', beach='samara', s_nom=sw_s + 350,
         why='350 m along the coastline from the beach west end: on open sand in front of the large open field west of the '
             'Rio Lagarto estuary, ~150 m past the west-end rocks and ~150 m short of the estuary tidal flats (s_rel ~470-720 m). '
             'Campo Ferial is not mapped in OSM; the 400-600 m band asked for falls on the estuary fan, so it was moved west.',
         rec_window=150, rec_reason='150 m: the 300/500 m windows reach the artificial-looking OSM jog at the west-end rocks (s_rel < 215 m)'),
    dict(id='P2', name='Samara town centre (Calle Principal beach access)', beach='samara', nominal=town_nominal,
         why='Calle Principal (OSM way 31795769) is the continuation of Via 150 / Ruta del Sol south to the beach; its last '
             'segment was extended (bearing %.0f deg) %.0f m from its end (%.6f, %.6f) to the coastline.' % (brg_last, hit, end[0], end[1])),
    dict(id='P3', name='Samara south-east end (Matapalo / Isla Chora side)', beach='samara', s_nom=se_s - 500,
         why='500 m along the coastline from the beach east end: open sand ~610 m past the Rio Mala Noche mouth and ~450 m '
             'short of the rocks where the beach turns south toward Punta Indio.'),
    dict(id='P4', name='Carrillo west end (near the west point)', beach='carrillo', s_nom=cw_s + 200,
         why='200 m along the coastline from the beach west end: open sand ~150 m north of the west rock platform, '
             '~200 m south of the Quebrada Sangrado mouth and ~600 m from the Quebrada Dormilona mouth.'),
    dict(id='P5', name='Carrillo middle', beach='carrillo', s_nom=(cw_s + ce_s) / 2,
         why='Midpoint by along-coastline distance of the OSM Playa Carrillo beach extent.'),
    dict(id='P6', name="Carrillo east end (owner's pin)", beach='carrillo', nominal=(9.8671847, -85.4839768),
         why="Owner's pin, snapped perpendicular onto the coastline.",
         rec_window=150, rec_reason='150 m: the 300/500 m windows run past the Quebrada Bermudez mouth into the OSM coastline spike at the east corner'),
]

# stream mouths: waterway way ends lying on the chain (< 2 m)
mouths = []
for e in els:
    t = e.get('tags', {})
    if e['type'] == 'way' and 'waterway' in t and 'geometry' in e:
        g = [(p['lat'], p['lon']) for p in e['geometry']]
        for q in (g[0], g[-1]):
            la, lo, s, d, w = P.snap(q, X, Y, S, W)
            if d < 2: mouths.append(dict(name=t.get('name', '(unnamed %s)' % t['waterway']), osm_way=e['id'], lat=la, lon=lo, s=s))
named = []
for e in els:
    t = e.get('tags', {})
    if e['type'] == 'node' and (('place' in t or 'natural' in t or t.get('tourism') in ('viewpoint', 'camp_site')
                                 or t.get('leisure') in ('park', 'playground', 'sports_centre')) and t.get('name')
                                or 'emergency' in t or 'lifeguard' in str(t).lower()):
        named.append(dict(name=t.get('name', ''), tags={k: t[k] for k in ('place', 'natural', 'tourism', 'leisure', 'amenity', 'emergency') if k in t},
                          lat=e['lat'], lon=e['lon']))

def sweep(p, A, B, normal):
    hits = {b: G.ray_first_hit(p, b, A, B, MAXD) for b in range(360)}
    sec = G.sectors([b for b, h in hits.items() if h is None])
    secs = []
    for a, b in sec:
        c = (a + b) / 2
        secs.append(dict(from_deg=a % 360, to_deg=b % 360, width_deg=b - a + 1, centre_deg=round(c % 360, 1),
                         centre_minus_normal=round(P.angdiff(c, normal), 1)))
    openb = [b for b, h in hits.items() if h is None]
    if openb:
        v = np.array([[math.sin(math.radians(b)), math.cos(math.radians(b))] for b in openb]).mean(0)
        cm = math.degrees(math.atan2(v[0], v[1])) % 360
    else: cm = None
    main = max(secs, key=lambda d: d['width_deg']) if secs else None
    return hits, dict(sectors=secs, total_open_deg=len(openb),
                      main_sector_centre_deg=main['centre_deg'] if main else None,
                      main_centre_minus_normal=main['centre_minus_normal'] if main else None,
                      open_bearing_mean_deg=None if cm is None else round(cm, 1),
                      open_mean_minus_normal=None if cm is None else round(P.angdiff(cm, normal), 1),
                      open_bearings_minus_normal={b: round(P.angdiff(b, normal)) for b in openb})

def first_reef_along(p, brg):
    """distance to first estimated reef line (Samara REEF + loop 469791216 + Carrillo lines) along a ray, <=1.5 km"""
    rw = {**SAM_REEF, **CARR_REEF, LOOP: ways[LOOP]}
    A, B = G.segments(rw)
    return G.ray_first_hit(p, brg, A, B, 1500)

out = []
for pin in PINS:
    if 'nominal' in pin:
        la, lo, s, dmove, wid = P.snap(pin['nominal'], X, Y, S, W); nominal = pin['nominal']
    else:
        s = pin['s_nom']; la, lo = P.at_s(s, X, Y, S); nominal = (la, lo); dmove = 0.0
        wid = int(W[np.searchsorted(S, s)])
    norms = {}
    for L in (150, 300, 500):
        b, rms, n = P.normal(s, L / 2, X, Y, S, A_osm, B_osm); norms[L] = dict(bearing=round(b, 1), rms_m=round(rms, 1))
    bs = [norms[L]['bearing'] for L in norms]
    rw = pin.get('rec_window', 300)
    ref = norms[rw]['bearing']; spread = max(abs(P.angdiff(b, ref)) for b in bs)
    rec = ref
    start = G.offset((la, lo), rec, 50)
    wet = G.is_water(start, A_osm, B_osm)
    res = dict(id=pin['id'], name=pin['name'], beach=pin['beach'], lat=round(la, 6), lon=round(lo, 6), osm_way=wid,
               nominal=[round(nominal[0], 6), round(nominal[1], 6)], moved_m=round(dmove, 1), why=pin['why'],
               s_chain_m=round(s, 1),
               alongshore_from_west_end_m=round(s - beach[pin['beach']]['s_west'], 1),
               alongshore_to_east_end_m=round(beach[pin['beach']]['s_east'] - s, 1),
               shore_normal_deg={'%d_m' % L: norms[L] for L in norms},
               shore_normal_recommended_deg=rec, shore_normal_window_recommended='%d_m' % rw, shore_normal_window_reason=pin.get('rec_reason', '300 m: long enough to smooth OSM vertex jitter, short enough for the crescent curvature'),
               shore_normal_spread_deg=round(spread, 1),
               ray_start=dict(lat=round(start[0], 6), lon=round(start[1], 6), offset_m=50, bearing=rec, is_water=wet))
    for key, (A, B) in (('land_only', (A_land, B_land)), ('osm_as_mapped', (A_osm, B_osm)), ('with_reef', (A_reef, B_reef))):
        hits, summ = sweep(start, A, B, rec)
        summ['first_hit_m_every_5deg_90_300'] = {b: (None if hits[b] is None else round(hits[b])) for b in range(90, 301, 5)}
        res['window_' + key] = summ
    res['estimated_reef_line_along_rays_m'] = {('normal%+d' % k): (lambda d: None if d is None else round(d))(first_reef_along(start, (rec + k) % 360))
                                             for k in (-30, -15, 0, 15, 30)}
    res['estimated_reef_note'] = 'distance from the ray start (50 m seaward) to the first hand-digitised reef line (geo/reef_est.py, carrillo_reef.py, loop 469791216), within 1.5 km [C from E]'
    near = []
    for m in mouths:
        ds = m['s'] - s
        if abs(ds) <= 500: near.append(dict(kind='stream/river mouth (OSM waterway end on coastline)', **m, alongshore_offset_m=round(ds), direction='east/along +s' if ds > 0 else 'west/along -s'))
    for n in named:
        b, d = G.bearing_dist((la, lo), (n['lat'], n['lon']))
        if d <= 500: near.append(dict(kind='OSM named node', name=n['name'], tags=n['tags'], lat=n['lat'], lon=n['lon'], straight_dist_m=round(d), bearing_from_pin=round(b)))
    res['osm_features_within_500m'] = near
    est = dict(EST.get(pin['id'], {}))
    for k in list(est):
        if k.endswith('_m') and isinstance(est[k], (int, float)): est[k[:-2] + '_ft'] = round(est[k] * 3.2808)
    if est:
        est['beach_width_vegetation_to_waterline_m'] = est['waterline_m'] - est['vegetation_line_m']
        est['dry_sand_width_m'] = est['dry_wet_boundary_m'] - est['vegetation_line_m']
        est['wet_sand_width_m'] = est['waterline_m'] - est['dry_wet_boundary_m']
        est['osm_line_seaward_of_waterline_m'] = -est['waterline_m']
        est['tag'] = '[E] by eye from one undated Esri World Imagery mosaic (z17 1.18 m/px; z16 ~2.5 m/px); tide/swell at capture unknown'
    res['image_estimates'] = est or 'not yet entered'
    out.append(res)
    # overlay for crop.py: normal and +-30 deg lines to 1.5 km, with 25 m ticks along the normal from -300 to +300 m
    lines = [[list(G.offset((la, lo), (rec + k) % 360, -300 if k == 0 else 0)), list(G.offset((la, lo), (rec + k) % 360, 1500))] for k in (-30, 0, 30)]
    pts = [[*G.offset((la, lo), rec, dd), '%+d' % dd] for dd in range(-300, 301, 50)]
    pts += [[*G.offset((la, lo), rec, dd), '%d' % dd] for dd in (500, 1000, 1500)]
    pts += [[la, lo, pin['id']]]
    json.dump(dict(lines=lines, points=pts), open(os.path.join(outdir, 'overlay_%s.json' % pin['id']), 'w'))

doc = dict(
    meta=dict(script='pins/pins.py', inputs=[fp, fw, fb, 'reef_est.py (copied from geo/)', 'carrillo_reef.py', 'image_est.py'],
              projection='local equirectangular about 9.87N -85.52E (geo_lib)', chain_ways=list(P.CHAIN_IDS), chain_length_m=round(float(S[-1])),
              loop_469791216='treated as reef, not land, in land_only and with_reef; as land in osm_as_mapped',
              window_rule='1-deg ray sweep from 50 m seaward of the pin along the recommended (300 m window) normal; open = no crossing within 20 km',
              tags='pin positions, normals, windows, distances [C from OSM]; image_estimates [E]; reef lines [E]',
              beaches=beach, stream_mouths=mouths, carrillo_reef_lines=dict(lines=CARR_REEF, uncertainty_m=UNCERT_M),
              samara_reef_lines=SAM_REEF),
    pins=out)
json.dump(doc, open(os.path.join(outdir, 'pins_geometry.json'), 'w'), indent=1, default=lambda o: o.tolist() if hasattr(o, 'tolist') else str(o))

# readable table
L = []
fmt = lambda secs: ', '.join('%d-%d' % (d['from_deg'], d['to_deg']) for d in secs) or 'none'
for r in out:
    n = r['shore_normal_deg']
    L.append('%s  %s' % (r['id'], r['name']))
    L.append('  pin %.6f, %.6f  OSM way %d  moved %.1f m from nominal %.6f, %.6f' % (r['lat'], r['lon'], r['osm_way'], r['moved_m'], *r['nominal']))
    L.append('  along-shore: %.0f m from W end, %.0f m to E end (chain s=%.0f)' % (r['alongshore_from_west_end_m'], r['alongshore_to_east_end_m'], r['s_chain_m']))
    L.append('  normal 150/300/500 m: %.1f / %.1f / %.1f  -> use %.1f +- %.1f' % (n['150_m']['bearing'], n['300_m']['bearing'], n['500_m']['bearing'], r['shore_normal_recommended_deg'], r['shore_normal_spread_deg']))
    for k in ('land_only', 'osm_as_mapped', 'with_reef'):
        w = r['window_' + k]
        L.append('  window %-13s %-40s total %3d deg; main centre %s (%+s vs normal); mean open %s (%+s)' % (k, fmt(w['sectors']), w['total_open_deg'], w['main_sector_centre_deg'], w['main_centre_minus_normal'], w['open_bearing_mean_deg'], w['open_mean_minus_normal']))
    h = r['window_land_only']['first_hit_m_every_5deg_90_300']; hr = r['window_with_reef']['first_hit_m_every_5deg_90_300']
    L.append('  first land (m), 5-deg: ' + ' '.join('%d:%s' % (b, 'open' if h[b] is None else h[b]) for b in range(90, 301, 5)))
    L.append('  first land/reef (m):   ' + ' '.join('%d:%s' % (b, 'open' if hr[b] is None else hr[b]) for b in range(90, 301, 5)))
    L.append('  est. reef line along normal-30/-15/0/+15/+30 (m from ray start): ' + str(r['estimated_reef_line_along_rays_m']))
    e = r['image_estimates']
    if isinstance(e, dict):
        L.append('  [E] image: vegetation %d m, dry/wet %d m, waterline %d m rel. OSM line (+-%d); beach width veg->water %d m; image normal %d+-%d' % (e['vegetation_line_m'], e['dry_wet_boundary_m'], e['waterline_m'], e['uncertainty_m'], e['beach_width_vegetation_to_waterline_m'], e['image_shore_normal_deg'], e['image_shore_normal_unc_deg']))
        L.append('  [E] front: ' + e['front_normal']); L.append('  [E] +-30: ' + e['front_pm30']); L.append('  [E] hazards: ' + e['hazards_image'])
    for f in r['osm_features_within_500m']:
        L.append('  near: %s %s %s' % (f['kind'], f['name'], ('along-shore %+d m' % f['alongshore_offset_m']) if 'alongshore_offset_m' in f else ('%d m at %d deg' % (f['straight_dist_m'], f['bearing_from_pin']))))
    L.append('')
open(os.path.join(outdir, 'pins_table.txt'), 'w').write('\n'.join(L))
print('\n'.join(L))
