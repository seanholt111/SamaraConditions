"""Scene list: one 16PFR L2A item per acquisition date, tide at acquisition time, SCL cloud screen over the beaches.
Usage (from sat/): ../.venv/bin/python -I scenes.py   -> data/scenes_all.json, scenes.csv (first pass; waterline.py adds 'used')
Preference: collection sentinel-2-c1-l2a (consistent baseline 05.xx) over sentinel-2-l2a; newest processing.
Tide: NOAA CO-OPS 9684403 Puntarenas predictions, 6-minute, MLLW, metres, GMT; linear between 6-min points.
Cloud screen: SCL classes 3 (cloud shadow), 8, 9 (cloud med/high), 10 (cirrus), 0/1 (nodata/saturated) counted on the
20 m SCL pixels under the transect samples from -200 m to +300 m (the intertidal + inner surf corridor)."""
import sys, os, json, csv, time, datetime as dt
import numpy as np, requests
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L

H = {'User-Agent': 'wave-review/1.0'}

def items():
    best = {}
    for pri, coll in [(0, 'sentinel-2-c1-l2a'), (1, 'sentinel-2-l2a')]:
        for it in json.load(open(os.path.join(L.DATA, f'stac_{coll}.json'))):
            if it['tile'] != 'MGRS-16PFR': continue
            if not all(b in it['assets'] for b in L.RES): continue
            it['collection'] = coll
            key = it['datetime'][:10]
            rank = (pri, -float(it['baseline']), it['id'])
            if key not in best or rank < best[key][0]: best[key] = (rank, it)
    return [v[1] for k, v in sorted(best.items())]

def tide_month(y, m):
    f = os.path.join(L.DATA, 'tide', f'tide_{y}{m:02d}.json'); os.makedirs(os.path.dirname(f), exist_ok=True)
    if not os.path.exists(f):
        end = (dt.date(y + (m == 12), m % 12 + 1, 1) - dt.timedelta(days=1))
        url = ('https://api.tidesandcurrents.noaa.gov/api/prod/datagetter?product=predictions&application=wave_review'
               f'&station=9684403&datum=MLLW&time_zone=gmt&units=metric&format=json&interval=6'
               f'&begin_date={y}{m:02d}01&end_date={end:%Y%m%d}')
        for k in range(5):
            try:
                r = requests.get(url, headers=H, timeout=90); r.raise_for_status(); j = r.json(); break
            except Exception as e:
                print('tide retry', y, m, e); time.sleep(5 * (k + 1))
        else:
            raise RuntimeError('tide fetch failed')
        assert 'predictions' in j, str(j)[:200]
        json.dump(j, open(f, 'w')); time.sleep(0.3)
    j = json.load(open(f))
    t = np.array([dt.datetime.strptime(p['t'], '%Y-%m-%d %H:%M').replace(tzinfo=dt.timezone.utc).timestamp() for p in j['predictions']])
    v = np.array([float(p['v']) for p in j['predictions']])
    return t, v

def tide_at(when):
    t, v = tide_month(when.year, when.month)
    return float(np.interp(when.timestamp(), t, v))

def corridor_pixels():
    rc = set()
    xs = np.arange(-200, 300.1, 10.0)
    for t in L.load_transects():
        e, n = L.transect_utm(t, xs)
        c = np.floor((e - L.WIN_E0) / 20).astype(int); r = np.floor((L.WIN_N1 - n) / 20).astype(int)
        rc |= set(zip(r.tolist(), c.tolist()))
    r, c = np.array(sorted(rc)).T; return r, c

if __name__ == '__main__':
    its = items(); print('dates', len(its))
    R, C = corridor_pixels()
    out = []
    for k, it in enumerate(its):
        when = dt.datetime.fromisoformat(it['datetime'].replace('Z', '+00:00'))
        try:
            scl = L.read_band(it, 'scl')
        except Exception as e:
            print('SCL fail', it['id'], e); continue
        s = scl[R, C]
        bad = np.isin(s, [0, 1, 3, 8, 9, 10]).mean()
        cls = {int(c): int((s == c).sum()) for c in np.unique(s)}
        z = tide_at(when)
        rec = dict(id=it['id'], collection=it['collection'], datetime_utc=it['datetime'],
                   datetime_local=(when - dt.timedelta(hours=6)).strftime('%Y-%m-%dT%H:%M'),
                   cloud_tile=round(it['eo:cloud_cover'] if 'eo:cloud_cover' in it else it['cloud'], 1),
                   cloud_corridor=round(float(bad), 3), scl_classes=cls, tide_m=round(z, 3),
                   baseline=it['baseline'], sun_el=it['sun_el'], sun_az=it['sun_az'], item=it)
        out.append(rec)
        if k % 20 == 0: print(k, it['id'], rec['cloud_corridor'], rec['tide_m'])
    json.dump(out, open(os.path.join(L.DATA, 'scenes_all.json'), 'w'))
    print('n scenes', len(out), 'corridor cloud<0.3:', sum(r['cloud_corridor'] < 0.3 for r in out))
