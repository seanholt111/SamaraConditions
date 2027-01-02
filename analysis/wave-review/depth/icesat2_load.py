"""Load OpenAltimetry ATL03 JSON files into one photon table (parquet-free: cached .npz per pass).
Columns: date, rgt, beam, conf (0 N/A,1 noise,2 buffer,3 low,4 medium,5 high), lat, lon, h (WGS84 ellipsoid, m; ATL03 h_ph)
plus bay, dist_coast_m (signed, + seaward of the OSM coastline), dist_beach_m (to the beach line of that bay).
Crossing time: ATL03 JSON from OpenAltimetry has no per-photon time. It is estimated by linear interpolation
of latitude between the CMR granule's time_start/time_end and its latitude extent [E] (error ~ seconds)."""
import glob, json, os, re, sys
import numpy as np, pandas as pd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D

CONF = {'N/A': 0, 'Noise': 1, 'Buffer': 2, 'Low': 3, 'Medium': 4, 'High': 5}


def granule_times():
    out = {}
    for e in json.load(open(os.path.join(D.DATA, 'cmr_ATL03.json')))['feed']['entry']:
        m = re.match(r'ATL03_(\d{4})(\d\d)(\d\d)\d{6}_(\d{4})(\d\d)(\d\d)', e['title'])
        key = (f"{m[1]}-{m[2]}-{m[3]}", int(m[4]))
        poly = np.array(e['polygons'][0][0].split(), float).reshape(-1, 2)
        out[key] = dict(t0=np.datetime64(e['time_start'][:19]), t1=np.datetime64(e['time_end'][:19]),
                        lat_min=poly[:, 0].min(), lat_max=poly[:, 0].max(), region=int(m[6]), cycle=int(m[5]), title=e['title'])
    return out


def crossing_time(g, lat=9.87):
    frac = (lat - g['lat_min']) / (g['lat_max'] - g['lat_min'])
    if g['region'] >= 4: frac = 1 - frac  # descending granules (regions 4-10 near the equator heading south)
    dt = (g['t1'] - g['t0']).astype('timedelta64[s]').astype(float)
    return g['t0'] + np.timedelta64(int(round(frac * dt)), 's')


def load_all():
    cache = os.path.join(D.OUT, 'icesat2_photons.pkl')
    if os.path.exists(cache): return pd.read_pickle(cache)
    G = granule_times(); rows = []
    for f in sorted(glob.glob(os.path.join(D.DATA, 'oa', 'atl03_*.json'))):
        m = re.search(r'atl03_(\d{4}-\d\d-\d\d)_(\d{4})\.json', f); key = (m[1], int(m[2]))
        try: js = json.load(open(f))
        except Exception as e: print('bad json', f, e); continue
        for b in js if isinstance(js, list) else []:
            for s in b['series']:
                if not s['data']: continue
                a = np.array(s['data'], float)
                rows.append(pd.DataFrame(dict(date=key[0], rgt=key[1], beam=b['beam_name'], conf=CONF.get(s['name'], -1),
                                              lat=a[:, 0], lon=a[:, 1], h=a[:, 2])))
    df = pd.concat(rows, ignore_index=True)
    df['bay'] = D.bay_of(df.lat.values, df.lon.values)
    df['dist_coast_m'] = D.signed_coast_dist(df.lat.values, df.lon.values).astype('float32')
    df['dist_beach_m'] = np.nan
    for b in ('samara', 'carrillo'):
        m = df.bay.values == b
        if m.any(): df.loc[m, 'dist_beach_m'] = D.beach_dist(df.lat.values[m], df.lon.values[m], b)
    tx = {k: crossing_time(g) for k, g in G.items()}
    df['t_utc'] = [tx[(d, r)] for d, r in zip(df.date, df.rgt)] if len(df) < 0 else df.set_index(['date', 'rgt']).index.map(lambda k: tx[k]).values
    df.to_pickle(cache); return df


if __name__ == '__main__':
    df = load_all()
    print('photons', len(df))
    w = df[(df.bay != '') & (df.dist_coast_m > 0)]
    s = w.groupby(['date', 'rgt', 'beam', 'bay']).agg(n=('h', 'size'), n_hi=('conf', lambda c: (c == 5).sum()),
                                                      lon=('lon', 'median'), dcoast_max=('dist_coast_m', 'max'),
                                                      dbeach_min=('dist_beach_m', 'min'), t=('t_utc', 'first')).reset_index()
    pd.set_option('display.width', 200)
    print(s.to_string())
    s.to_csv(os.path.join(D.OUT, 'icesat2_beam_inventory.csv'), index=False)
    allp = df.groupby(['date', 'rgt']).size()
    print('\npasses with any photons in the wide box:', (allp > 0).sum(), 'of 60 files')
