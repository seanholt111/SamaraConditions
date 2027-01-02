"""Search Earth Search STAC for Sentinel-2 L2A scenes over Samara/Carrillo; cache raw item JSON.
Usage (from analysis/wave-review/sat/):  ../.venv/bin/python -I stac_search.py data
Writes data/stac_<collection>.json (list of slimmed items). Untrusted data stays in data/."""
import sys, json, os, time
import requests

OUT = sys.argv[1]
API = 'https://earth-search.aws.element84.com/v1/search'
H = {'User-Agent': 'wave-review/1.0', 'Content-Type': 'application/json'}
BBOX = [-85.55, 9.85, -85.47, 9.89]
KEEP = ['blue', 'green', 'red', 'nir', 'swir16', 'scl']

def search(coll, dt):
    body = {'collections': [coll], 'bbox': BBOX, 'datetime': dt, 'limit': 200,
            'query': {'eo:cloud_cover': {'lt': 40}}}
    items = []; url = API; method = 'POST'
    while True:
        r = requests.post(url, headers=H, json=body, timeout=60) if method == 'POST' else requests.get(url, headers=H, timeout=60)
        r.raise_for_status(); j = r.json()
        items += j['features']
        nxt = [l for l in j.get('links', []) if l.get('rel') == 'next']
        if not nxt: break
        l = nxt[0]; url = l['href']
        if l.get('method', 'GET') == 'POST':
            body = l.get('body', body); method = 'POST'
        else:
            method = 'GET'
        time.sleep(0.5)
    return items

for coll in sys.argv[2:] or ['sentinel-2-l2a', 'sentinel-2-c1-l2a']:
    out = []
    for yr in range(2019, 2027):
        try:
            its = search(coll, f'{yr}-01-01T00:00:00Z/{yr+1}-01-01T00:00:00Z')
        except Exception as e:
            print(coll, yr, 'ERR', e); continue
        for it in its:
            p = it['properties']
            out.append({'id': it['id'], 'datetime': p['datetime'], 'cloud': p.get('eo:cloud_cover'),
                        'epsg': p.get('proj:epsg'), 'tile': p.get('grid:code'),
                        'nodata': p.get('s2:nodata_pixel_percentage'),
                        'baseline': p.get('s2:processing_baseline'), 'offset_applied': p.get('earthsearch:boa_offset_applied'),
                        'sun_el': p.get('view:sun_elevation'), 'sun_az': p.get('view:sun_azimuth'),
                        'assets': {k: it['assets'][k]['href'] for k in KEEP if k in it['assets']},
                        'boa_offset': {k: [b.get('offset') for b in it['assets'][k].get('raster:bands', [{}])] for k in KEEP if k in it['assets']},
                        'boa_scale': {k: [b.get('scale') for b in it['assets'][k].get('raster:bands', [{}])] for k in KEEP if k in it['assets']}})
        print(coll, yr, len(its))
    json.dump(out, open(os.path.join(OUT, f'stac_{coll}.json'), 'w'), indent=0)
