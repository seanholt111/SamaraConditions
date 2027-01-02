"""Line up Surf-Forecast (SF) ratings against the app's wave-energy formula.

Run from analysis/wave-review/ (never from inside ratings/data):
  python3 -I ratings/analyze.py /workspace/family-wx/samara \
      /workspace/code/SamaraConditions/docs/conditions.json ratings/data

Inputs are read-only. Outputs (ratings/): oct_ratings.csv, oct_days.csv,
jan_forecast_compare.csv, jan_days.csv, stats.json, tables.md.
All HTML/JSON is parsed as data only.
"""
from __future__ import annotations
import json, math, re, sys
from datetime import datetime, timedelta
from pathlib import Path

import numpy as np
import pandas as pd
from bs4 import BeautifulSoup

HERE = Path(__file__).resolve().parent
RHO, G = 1025.0, 9.81


def e_kj(h, t):
    """App formula: E = rho g^2 H^2 T^2 / (16 pi) / 1000 (kJ per m crest)."""
    return RHO * G * G * h * h * t * t / (16 * math.pi) / 1000.0


def star(fill):
    # same rule as /workspace/family-wx/fetch_sf_ratings.py::_star
    if not fill:
        return 'none'
    return 'white' if '0%, 100%' in fill and fill.startswith('hsl(0') else 'gold'


def corr(a, b):
    a, b = pd.Series(a, dtype=float), pd.Series(b, dtype=float)
    m = a.notna() & b.notna()
    if m.sum() < 3:
        return {'n': int(m.sum()), 'pearson': None, 'spearman': None}
    return {'n': int(m.sum()), 'pearson': round(float(a[m].corr(b[m])), 3),
            # Spearman = Pearson on average ranks (no scipy on this box)
            'spearman': round(float(a[m].rank().corr(b[m].rank())), 3)}


def label(med, q1, q3):  # identical to pipeline/src/samara/build.py::wave_word
    return 'calm' if med < q1 else ('normal' if med <= q3 else 'big')


def pct(v, p):
    return float(np.percentile(np.asarray(v, float), p, method='linear'))


# ---------------------------------------------------------------- October
def october(src: Path):
    swell = {}
    for f in sorted(src.glob('swell*-samara-2026-10-*.json')):
        d = json.loads(f.read_text())
        swell[f.name] = {'fetched': datetime.fromisoformat(d['fetched']),
                         'by_time': {r['time']: r for r in d['hourly']}}
    days = [f'2026-10-{d}' for d in range(11, 18)]

    def pick(day):
        noon = datetime.fromisoformat(day + 'T12:00')
        cands = [(abs((v['fetched'] - noon).total_seconds()), -v['fetched'].timestamp(), k)
                 for k, v in swell.items() if f'{day}T12:00' in v['by_time']]
        return sorted(cands)[0][2]

    wk = swell['swell7-samara-2026-10-11.json']['by_time']
    pool = [e_kj(r['m'], r['period_s']) for t, r in wk.items()
            if t[:10] in days and 6 <= int(t[11:13]) <= 21]
    q1, qm, q3 = pct(pool, 25), pct(pool, 50), pct(pool, 75)
    pool_stored = [r['energy_kj'] for t, r in wk.items() if t[:10] in days and 6 <= int(t[11:13]) <= 21]

    rows, drows = [], []
    sfweek = json.loads((src / 'sfweek-playa-samara-2026-10-11.json').read_text())
    for day in days:
        rf = src / f'sfrating-playa-samara-{day}.json'
        r = json.loads(rf.read_text())
        sf_name = pick(day)
        sw = swell[sf_name]['by_time']
        for s in r['slots']:
            t = s['center'][:16]
            a = sw.get(t); b = wk.get(t)
            sfk = float(s['sf_energy_kj']) if s['sf_energy_kj'] not in (None, '') else None
            ek = e_kj(a['m'], a['period_s']) if a else None
            ew = e_kj(b['m'], b['period_s']) if b else None
            rows.append({
                'date': day, 'slot_centre': t, 'slot_label': s['label'],
                'sf_rating': s['rating'], 'sf_star': s['star'], 'sf_energy_kj': sfk,
                'sf_file': rf.name, 'sf_issued_local': r['issued_local'], 'sf_fetched': r['fetched'],
                'om_file': sf_name, 'om_fetched': swell[sf_name]['fetched'].isoformat(timespec='minutes'),
                'om_swell_m': a and a['m'], 'om_period_s': a and a['period_s'], 'om_dir_deg': a and a['dir_deg'],
                'app_kj': None if ek is None else round(ek, 1),
                'app_kj_file_stored': a and a['energy_kj'],
                'app_kj_wkfile_oct11': None if ew is None else round(ew, 1),
                'ratio_app_over_sf': None if (ek is None or not sfk) else round(ek / sfk, 3),
                'in_0621': 6 <= int(t[11:13]) <= 21,
            })
        # day-level: median over 06-21 of the week file (pipeline) and of the closest file
        med_wk = pct([e_kj(v['m'], v['period_s']) for k, v in wk.items()
                      if k[:10] == day and 6 <= int(k[11:13]) <= 21], 50)
        med_cl = pct([e_kj(v['m'], v['period_s']) for k, v in sw.items()
                      if k[:10] == day and 6 <= int(k[11:13]) <= 21], 50)
        sl = [s for s in r['slots'] if 6 <= int(s['center'][11:13]) <= 21]
        rts = [s['rating'] for s in sl if isinstance(s['rating'], int)]
        wb = sfweek['by_date'].get(day, {})
        drows.append({
            'date': day, 'app_median_kj_wkfile_oct11': round(med_wk, 1),
            'app_label_wkfile_oct11': label(med_wk, q1, q3),
            'app_median_kj_closest': round(med_cl, 1), 'closest_om_file': sf_name,
            'app_label_closest_vs_oct11_quartiles': label(med_cl, q1, q3),
            'sf3h_n_slots_0621': len(sl), 'sf3h_mean_rating_0621': round(float(np.mean(rts)), 2) if rts else None,
            'sf3h_max_rating_0621': max(rts) if rts else None,
            'sf3h_gold_slots_0621': sum(s['star'] == 'gold' for s in sl),
            'sf3h_median_sf_kj_0621': pct([float(s['sf_energy_kj']) for s in sl], 50) if sl else None,
            'sfweek_oct11_AM': f"{wb.get('AM', {}).get('rating')} {wb.get('AM', {}).get('star')}",
            'sfweek_oct11_PM': f"{wb.get('PM', {}).get('rating')} {wb.get('PM', {}).get('star')}",
            'sfweek_oct11_Night': f"{wb.get('Night', {}).get('rating')} {wb.get('Night', {}).get('star')}",
            'sfweek_oct11_peak': max([v['rating'] for v in wb.values() if isinstance(v.get('rating'), int)], default=None),
        })
    df = pd.DataFrame(rows)
    df['app_top_quartile'] = df['app_kj'] > q3
    df['app_top_quartile_wkfile'] = df['app_kj_wkfile_oct11'] > q3
    df['flag_big_vs_small'] = df['app_top_quartile'] & ((df['sf_rating'] <= 2) | df['sf_star'].isin(['white', 'none']))
    dd = pd.DataFrame(drows)
    d6 = df[df.in_0621]
    stats = {
        'week_quartiles_swell7_oct11_formula': {'q1': round(q1, 1), 'median': round(qm, 1), 'q3': round(q3, 1), 'n': len(pool)},
        'week_quartiles_swell7_oct11_stored_energy_kj': {'q1': pct(pool_stored, 25), 'median': pct(pool_stored, 50),
                                                         'q3': pct(pool_stored, 75)},
        'slots_all': {'app_kj_vs_sf_rating': corr(df.app_kj, df.sf_rating),
                      'app_kj_vs_sf_kj': corr(df.app_kj, df.sf_energy_kj),
                      'wkfile_app_kj_vs_sf_rating': corr(df.app_kj_wkfile_oct11, df.sf_rating),
                      'sf_kj_vs_sf_rating': corr(df.sf_energy_kj, df.sf_rating)},
        'slots_0621': {'app_kj_vs_sf_rating': corr(d6.app_kj, d6.sf_rating),
                       'app_kj_vs_sf_kj': corr(d6.app_kj, d6.sf_energy_kj),
                       'sf_kj_vs_sf_rating': corr(d6.sf_energy_kj, d6.sf_rating)},
        'days': {'app_median_closest_vs_sf_mean_rating': corr(dd.app_median_kj_closest, dd.sf3h_mean_rating_0621),
                 'app_median_wk_vs_sfweek_peak': corr(dd.app_median_kj_wkfile_oct11, dd.sfweek_oct11_peak)},
        'ratio_app_over_sf': {'median': round(float(df.ratio_app_over_sf.median()), 3),
                              'min': round(float(df.ratio_app_over_sf.min()), 3),
                              'max': round(float(df.ratio_app_over_sf.max()), 3), 'n': int(df.ratio_app_over_sf.notna().sum())},
        'max_abs_diff_formula_vs_stored_kj': round(float((df.app_kj - df.app_kj_file_stored).abs().max()), 1),
    }
    return df, dd, stats


# ---------------------------------------------------------------- January
def parse_sf_table(path: Path):
    html = path.read_text(encoding='utf-8', errors='replace')
    s = BeautifulSoup(html, 'html.parser')
    iss = re.search(r'Issued:\s*(.{0,60}?)\(local time\)', re.sub(r'<[^>]+>|&thinsp;', ' ', html))
    iss = ' '.join(iss.group(1).split()) if iss else None
    days = []
    for td in s.find('tr', attrs={'data-row': 'days'}).find_all('td'):
        days += [td.get('data-date')] * int(td.get('colspan') or 1)

    def row(name):
        tr = s.find('tr', attrs={'data-row': name})
        return [td.get_text(' ', strip=True) for td in tr.find_all('td')] if tr else []
    times = row('time')
    rat = []
    for td in s.find('tr', attrs={'data-row': 'rating'}).find_all('td'):
        d = td.find(class_='star-rating__rating'); u = td.find('use')
        txt = d.get_text(strip=True) if d else td.get_text(strip=True)
        rat.append((int(txt) if txt.isdigit() else None, star(u.get('fill') if u else None)))
    sw, en, wi, ws = row('swell'), row('wave-energy'), row('wind'), row('wind-state')
    comps = [(row(f'swell{i}'), row(f'wave-energy{i}')) for i in (1, 2, 3, 4)]
    out = []
    for i, t in enumerate(times):
        m = re.match(r'([\d.]+)\s+([NSEW]+)\s+(\d+)', sw[i] or '')
        w = re.match(r'(\d+)\s+([NSEW]+)', wi[i] or '')
        comp_e = [float(e[i]) for _, e in comps if i < len(e) and re.fullmatch(r'\d+', e[i] or '')]
        out.append({'date': days[i], 'sf_time': t, 'sf_rating': rat[i][0], 'sf_star': rat[i][1],
                    'sf_wave_m': float(m.group(1)) if m else None, 'sf_dir': m and m.group(2),
                    'sf_period_s': int(m.group(3)) if m else None,
                    'sf_energy_kj': float(en[i]) if re.fullmatch(r'\d+', en[i] or '') else None,
                    'sf_max_component_kj': max(comp_e) if comp_e else None,
                    'sf_wind_kmh': int(w.group(1)) if w else None, 'sf_wind_dir': w and w.group(2),
                    'sf_wind_state': ws[i] if i < len(ws) else None,
                    'sf_components': ' | '.join(f'{c[i]}:{e[i]}kJ' for c, e in comps if i < len(c) and c[i] not in ('', '—'))})
    return out, iss


def january(cond_path: Path, data: Path):
    cond = json.loads(cond_path.read_text())
    wk = cond['week']
    byday = {d['date']: d for d in cond['days']}
    hours = {}
    for d in cond['days']:
        for h in d['hours']:
            hours[h['time'][:13]] = h
    rows = []
    blocks = {'AM': (6, 12), 'PM': (12, 18), 'Night': (18, 24)}
    for fname, mode in (('sf_latest_3h.html', '3h'), ('sf_latest_six_day.html', 'six_day')):
        recs, iss = parse_sf_table(data / fname)
        for r in recs:
            if mode == '3h':
                hh = datetime.strptime(r['sf_time'], '%I %p').hour
                hrs = [hh]
            else:
                a, b = blocks[r['sf_time']]
                hrs = list(range(a, b))
            ah = [hours.get(f"{r['date']}T{h:02d}") for h in hrs]
            ah = [h for h in ah if h and h.get('swell_m') is not None]
            day = byday.get(r['date'])
            shore = [h['energy_shore_kj'] for h in ah if h['energy_shore_kj'] is not None]
            rows.append({'sf_table': mode, 'sf_file': fname, 'sf_issued_local': iss, **r,
                         'app_hours': f'{hrs[0]:02d}-{hrs[-1]:02d}' if len(hrs) > 1 else f'{hrs[0]:02d}',
                         'app_swell_m': round(float(np.mean([h['swell_m'] for h in ah])), 2) if ah else None,
                         'app_period_s': round(float(np.mean([h['swell_period_s'] for h in ah])), 2) if ah else None,
                         'app_offshore_kj': round(float(np.mean([h['energy_offshore_kj'] for h in ah])), 1) if ah else None,
                         'app_shore_kj': round(float(np.mean(shore)), 1) if shore else None,
                         'app_shore_kj_max': max(shore) if shore else None,
                         'app_day_wave_word': day and day['wave_word'],
                         'app_day_median_kj': day and day['energy_median_kj']})
    df = pd.DataFrame(rows)
    df['ratio_app_off_over_sf'] = (df.app_offshore_kj / df.sf_energy_kj).round(3)
    df['app_off_above_week_q3'] = df.app_offshore_kj > wk['energy_q3_kj']
    df['flag_app_big_sf_le2'] = ((df.app_day_wave_word == 'big') | df.app_off_above_week_q3) & (df.sf_rating <= 2)
    dl = []
    for d in cond['days']:
        dh = [h for h in d['hours'] if 6 <= int(h['time'][11:13]) <= 21 and h.get('energy_shore_kj') is not None]
        sub = df[(df.date == d['date']) & (df.sf_table == 'six_day')]
        sub3 = df[(df.date == d['date']) & (df.sf_table == '3h')]
        dl.append({'date': d['date'], 'app_wave_word': d['wave_word'], 'app_median_kj': d['energy_median_kj'],
                   'app_off_min_0621': min(h['energy_offshore_kj'] for h in dh),
                   'app_off_max_0621': max(h['energy_offshore_kj'] for h in dh),
                   'app_shore_min_0621': min(h['energy_shore_kj'] for h in dh),
                   'app_shore_max_0621': max(h['energy_shore_kj'] for h in dh),
                   'shore_above_calm_all_day': all(h['energy_shore_kj'] > wk['calm_threshold_kj'] for h in dh),
                   'hours_shore_above_calm': sum(h['energy_shore_kj'] > wk['calm_threshold_kj'] for h in dh),
                   'sf6_ratings': ' '.join(f"{t}:{r}{'g' if s == 'gold' else ('w' if s == 'white' else '-')}"
                                           for t, r, s in zip(sub.sf_time, sub.sf_rating, sub.sf_star)),
                   'sf6_max_rating': sub.sf_rating.max() if len(sub) else None,
                   'sf6_energy_kj': ' '.join(str(int(x)) for x in sub.sf_energy_kj),
                   'sf3h_ratings': ' '.join(str(int(x)) for x in sub3.sf_rating) if len(sub3) else ''})
    dl = pd.DataFrame(dl)
    j6 = df[df.sf_table == 'six_day']
    stats = {'week': wk, 'six_day_app_off_vs_sf_rating': corr(j6.app_offshore_kj, j6.sf_rating),
             'six_day_app_off_vs_sf_kj': corr(j6.app_offshore_kj, j6.sf_energy_kj),
             'six_day_app_shore_vs_sf_rating': corr(j6.app_shore_kj, j6.sf_rating),
             'ratio_app_off_over_sf_median': round(float(df.ratio_app_off_over_sf.median()), 3),
             'sf_headline_energy_equals_max_component': bool((df.sf_energy_kj == df.sf_max_component_kj).all()),
             'conditions_generated_at': cond['generated_at']}
    return df, dl, stats


def md(df, cols):
    d = df[cols].copy()
    return '| ' + ' | '.join(cols) + ' |\n|' + '---|' * len(cols) + '\n' + '\n'.join(
        '| ' + ' | '.join('' if (isinstance(v, float) and math.isnan(v)) or v is None else str(v) for v in r) + ' |'
        for r in d.itertuples(index=False))


if __name__ == '__main__':
    src, cond, data = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    o, od, ost = october(src)
    j, jd, jst = january(cond, data)
    o.to_csv(HERE / 'oct_ratings.csv', index=False)
    od.to_csv(HERE / 'oct_days.csv', index=False)
    j.to_csv(HERE / 'jan_forecast_compare.csv', index=False)
    jd.to_csv(HERE / 'jan_days.csv', index=False)
    (HERE / 'stats.json').write_text(json.dumps({'october': ost, 'january': jst}, indent=1, default=str))
    t = ['## October slots (06-21 only)\n', md(o[o.in_0621], ['slot_centre', 'sf_rating', 'sf_star', 'sf_energy_kj',
         'om_swell_m', 'om_period_s', 'om_dir_deg', 'app_kj', 'app_kj_wkfile_oct11', 'ratio_app_over_sf', 'flag_big_vs_small']),
         '\n\n## October days\n', md(od, list(od.columns)),
         '\n\n## January six_day vs app\n', md(j[j.sf_table == 'six_day'], ['date', 'sf_time', 'sf_rating', 'sf_star',
         'sf_wave_m', 'sf_period_s', 'sf_dir', 'sf_energy_kj', 'sf_wind_kmh', 'sf_wind_dir', 'sf_wind_state', 'app_swell_m',
         'app_period_s', 'app_offshore_kj', 'app_shore_kj', 'app_shore_kj_max', 'app_day_wave_word', 'flag_app_big_sf_le2']),
         '\n\n## January 3h vs app\n', md(j[j.sf_table == '3h'], ['date', 'sf_time', 'sf_rating', 'sf_star', 'sf_wave_m',
         'sf_period_s', 'sf_dir', 'sf_energy_kj', 'sf_wind_kmh', 'sf_wind_state', 'app_swell_m', 'app_period_s',
         'app_offshore_kj', 'app_shore_kj', 'app_day_wave_word', 'flag_app_big_sf_le2']),
         '\n\n## January days\n', md(jd, list(jd.columns)), '\n']
    (HERE / 'tables.md').write_text(''.join(t))
    print(json.dumps({'october': ost, 'january': jst}, indent=1, default=str))
