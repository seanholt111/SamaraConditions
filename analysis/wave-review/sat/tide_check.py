"""Compare NOAA hi/lo predictions at Puntarenas (9684403, reference) with open-coast subordinate stations
Bahia de Culebra (TWC0349, 10.63 N -85.67) and Puerto Herradura (TWC0345, 9.65 N -84.67), to bound the
Puntarenas-vs-Samara tide error. Usage (from sat/): ../.venv/bin/python -I tide_check.py  -> data/tide/hilo_*.json, prints stats."""
import os, sys, json, time, datetime as dt
import numpy as np, requests
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L
H = {'User-Agent': 'wave-review/1.0'}
MONTHS = [(2023, 2), (2024, 12), (2025, 6), (2026, 1)]
def hilo(st, y, m):
    f = os.path.join(L.DATA, 'tide', f'hilo_{st}_{y}{m:02d}.json')
    if not os.path.exists(f):
        end = dt.date(y + (m == 12), m % 12 + 1, 1) - dt.timedelta(days=1)
        url = ('https://api.tidesandcurrents.noaa.gov/api/prod/datagetter?product=predictions&application=wave_review'
               f'&station={st}&datum=MLLW&time_zone=gmt&units=metric&format=json&interval=hilo&begin_date={y}{m:02d}01&end_date={end:%Y%m%d}')
        for k in range(8):
            try:
                r = requests.get(url, headers=H, timeout=120); r.raise_for_status(); j = r.json(); assert 'predictions' in j; break
            except Exception as e:
                print('retry', st, y, m, str(e)[:80]); time.sleep(10 * (k + 1))
        else:
            raise RuntimeError('NOAA fetch failed')
        json.dump(j, open(f, 'w'))
    j = json.load(open(f))
    return [(dt.datetime.strptime(p['t'], '%Y-%m-%d %H:%M'), float(p['v']), p['type']) for p in j['predictions']]
for st in ('TWC0349', 'TWC0345'):
    dts = []; rr = []; dz = []
    for y, m in MONTHS:
        P = hilo('9684403', y, m); S = hilo(st, y, m)
        for t, v, ty in P:
            c = [s for s in S if s[2] == ty and abs((s[0] - t).total_seconds()) < 3 * 3600]
            if c: dts.append((c[0][0] - t).total_seconds() / 60); dz.append((c[0][1], v))
        for a, b in zip(P, P[1:]):
            pass
    dz = np.array(dz)
    # range ratio from consecutive hi-lo pairs
    def ranges(X):
        return np.array([abs(a[1] - b[1]) for a, b in zip(X, X[1:])])
    ratio = []
    for y, m in MONTHS:
        P = hilo('9684403', y, m); S = hilo(st, y, m)
        n = min(len(P), len(S)) - 1
        rp = ranges(P)[:n]; rs = ranges(S)[:n]
        if len(P) == len(S) and all(p[2] == s[2] for p, s in zip(P, S)): ratio += list(rs / rp)
    print(f'{st}: time offset vs Puntarenas median {np.median(dts):.0f} min (IQR {np.percentile(dts,25):.0f}..{np.percentile(dts,75):.0f}), n={len(dts)}; '
          f'range ratio median {np.median(ratio):.3f} (IQR {np.percentile(ratio,25):.3f}..{np.percentile(ratio,75):.3f}), n={len(ratio)}; '
          f'regression sub = a + b*Punt: b={np.polyfit(dz[:,1], dz[:,0], 1)[0]:.3f}')
