"""Section summaries for the report: profiles (pin transect + neighbours), surf-zone width by tide and wave class,
reef whitewater by tide and swell. Usage (from sat/): ../.venv/bin/python -I summarize.py
-> sections.json, surf_summary.csv, reef_summary.csv, quicklooks/surf_vs_tide.png
Tide classes (m MLLW, Puntarenas): low < 0.7, mid 0.7-1.6, high > 1.6. Wave classes: Open-Meteo total Hs < 0.8, 0.8-1.1, >= 1.1 m
(available 2022-01-01 on). Widths < 20 m are censored; medians/percentiles are reported as '<20' when they fall below 20."""
import sys, os, json, csv
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

SECT = {'P1 Samara NW': ('P1', ['S0200', 'S0400', 'P1', 'S_W500']),
        'P2 Samara town': ('P2', ['S0800', 'S_town', 'P2', 'S1000']),
        'P3 Samara SE': ('P3', ['S3000', 'S3200', 'P3', 'S_E500', 'S3400']),
        'P4 Carrillo W (SW stretch)': ('P4', ['CSW0000', 'P4', 'CSW0400']),
        'P5 Carrillo middle': ('P5', ['C0200', 'P5', 'C0400', 'C0600']),
        'P6 Carrillo E (owner pin)': ('P6', ['C1200', 'C_Epin', 'P6'])}
P = json.load(open(os.path.join(L.HERE, 'profiles.json')))['transects']
PO = json.load(open(os.path.join(L.HERE, 'profiles_ndwi.json')))['transects']
S = pd.read_csv(os.path.join(L.HERE, 'surf_width.csv'))
S['tclass'] = pd.cut(S.tide_m, [-9, 0.7, 1.6, 9], labels=['low', 'mid', 'high'])
S['hclass'] = pd.cut(S.Hs_total_m, [0, 0.8, 1.1, 9], right=False, labels=['Hs<0.8', '0.8-1.1', '>=1.1'])

def cens(v, q):
    x = np.quantile(v, q); return '<20' if x < 20 else int(round(x))

out = {}
rows = []
for name, (pin, nb) in SECT.items():
    p = P[pin]; li = p['linear']; po = PO[pin]['linear']
    nbs = [P[t]['linear']['tanb'] for t in nb if P[t].get('usable') and P[t].get('linear', {}).get('tanb')]
    sec = dict(pin=pin, neighbours=nb, usable=p['usable'], n_scenes=p['n_used'], z_range_m=[p['z_min_m'], p['z_max_m']],
               z_range_ft=[p['z_min_ft'], p['z_max_ft']], x_range_m=p['x_range_m'],
               tanb=li['tanb'], tanb_16_84=[li['tanb_16_50_84'][0], li['tanb_16_50_84'][2]], one_in=li['one_in'],
               one_in_16_84=li['one_in_16_84'], m_per_ft=li['m_uncovered_per_ft_tide'], ft_per_ft=li['ft_uncovered_per_ft_tide'],
               rms_x_m=li['rms_x_m'], neighbour_tanb_range=[min(nbs), max(nbs)] if nbs else None,
               otsu_tanb=po['tanb'], otsu_one_in=po['one_in'],
               two_segment=p['two_segment'], dry=p['season_dry_DecApr'], wet=p['season_wet_MayNov'],
               calm=p['calm_Hs_lt_0p8'], swell=p['swell_Hs_ge_1p0'])
    g = S[S.transect.isin(nb)]
    sw = {}
    for cls, gg in g.groupby('tclass', observed=True):
        v = gg.inner_width_m_num.values; o = gg.outer_ww_from_wl_m_num.values
        sw[str(cls)] = dict(n=int(len(v)), n_scenes=int(gg.scene.nunique()), frac_ge20=round(float((v >= 20).mean()), 2),
                            median=cens(v, .5), p75=cens(v, .75), p90=cens(v, .9), outer_p90=cens(o, .9))
        rows.append(dict(section=name, group='tide_' + str(cls), **sw[str(cls)]))
    for cls, gg in g.groupby('hclass', observed=True):
        v = gg.inner_width_m_num.values
        d_ = dict(n=int(len(v)), n_scenes=int(gg.scene.nunique()), frac_ge20=round(float((v >= 20).mean()), 2), median=cens(v, .5), p75=cens(v, .75), p90=cens(v, .9),
                  outer_p90=cens(gg.outer_ww_from_wl_m_num.values, .9))
        sw['waves_' + str(cls)] = d_; rows.append(dict(section=name, group='waves_' + str(cls), **d_))
    # simple regression: width (censored at 0) vs tide and Hs
    gg = g.dropna(subset=['Hs_total_m'])
    if len(gg) > 30:
        A = np.c_[np.ones(len(gg)), gg.tide_m, gg.Hs_total_m]
        coef, *_ = np.linalg.lstsq(A, gg.inner_width_m_num.values, rcond=None)
        sw['ols_width_m'] = dict(intercept=round(coef[0], 1), per_m_tide=round(coef[1], 1), per_m_Hs=round(coef[2], 1), n=int(len(gg)))
    sec['surf'] = sw
    out[name] = sec
json.dump(out, open(os.path.join(L.HERE, 'sections.json'), 'w'), indent=1)
with open(os.path.join(L.HERE, 'surf_summary.csv'), 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)

# reef summary
R = pd.read_csv(os.path.join(L.HERE, 'reef_breaking.csv'))
R['tclass'] = pd.cut(R.tide_m, [-9, 0.7, 1.6, 9], labels=['low', 'mid', 'high'])
R['hclass'] = pd.cut(R.Hs_total_m, [0, 0.8, 1.1, 9], right=False, labels=['Hs<0.8', '0.8-1.1', '>=1.1'])
groups = {'R1 west (patches -1..-3)': ['R1', 'R2', 'R3'], 'R2 OSM loop': ['Rloop'], 'R3 east (patches -4..-6)': ['R4', 'R5', 'R6'], 'R4 rocks (patch -7)': ['R7']}
for gname, ks in groups.items():
    def agg(row):
        v = [row[f'{k}_breaking'] for k in ks]
        if all(x == 'cloud' for x in v): return 'cloud'
        return 'strong' if 'strong' in v else ('yes' if 'yes' in v else 'no')
    R[gname] = R.apply(agg, axis=1)
rr = []
for by in ('tclass', 'hclass'):
    for cls, gg in R.groupby(by, observed=True):
        rec = dict(split=by, cls=str(cls), n_scenes=int(len(gg)))
        for gname in groups:
            v = gg[gname]; ok = v[v != 'cloud']
            rec[gname] = f"{int(ok.isin(['yes', 'strong']).sum())}/{len(ok)} (strong {int((ok == 'strong').sum())})"
        rr.append(rec)
with open(os.path.join(L.HERE, 'reef_summary.csv'), 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=list(rr[0])); w.writeheader(); w.writerows(rr)
# 2-way (tide x waves) for the loop and east groups
two = R.dropna(subset=['Hs_total_m']).groupby(['tclass', 'hclass'], observed=True)
print('\nReef breaking, tide x wave class (yes/n non-cloud):')
for (tc, hc), gg in two:
    print(f'  {tc:5s} {hc:8s} ' + '  '.join(f"{g[:2]}:{int(gg[g].isin(['yes','strong']).sum())}/{int((gg[g]!='cloud').sum())} s{int((gg[g]=='strong').sum())}" for g in groups))
R[['scene', 'datetime_local', 'tide_m', 'tide_ft', 'swell_H_m', 'swell_T_s', 'swell_dir_deg', 'Hs_total_m'] + list(groups)].to_csv(
    os.path.join(L.HERE, 'reef_table.csv'), index=False)

# plot: inner width vs tide coloured by Hs for the six sections
fig, axs = plt.subplots(2, 3, figsize=(13, 6.5), sharex=True, sharey=True)
for a, (name, (pin, nb)) in zip(axs.ravel(), SECT.items()):
    g = S[S.transect.isin(nb)]
    sc = a.scatter(g.tide_m, g.inner_width_m_num.clip(lower=0), c=g.Hs_total_m, cmap='viridis', vmin=0.5, vmax=1.4, s=8)
    a.axhspan(0, 20, color='0.85', zorder=0); a.text(-0.4, 8, 'unresolved (<20 m)', fontsize=7, color='0.4')
    a.set_title(name, fontsize=9); a.grid(alpha=0.3)
fig.colorbar(sc, ax=axs, label='Open-Meteo total Hs (m); grey = no wave data (pre-2022)')
fig.supxlabel('tide (m above MLLW, Puntarenas prediction)'); fig.supylabel('inner surf-zone width from waterline (m)')
fig.savefig(os.path.join(L.HERE, 'quicklooks', 'surf_vs_tide.png'), dpi=80); plt.close(fig)
for name, sec in out.items():
    print(name, json.dumps({k: sec[k] for k in ('tanb', 'tanb_16_84', 'one_in', 'one_in_16_84', 'm_per_ft', 'z_range_m', 'n_scenes', 'rms_x_m', 'neighbour_tanb_range', 'otsu_one_in')}))
    for k, v in sec['surf'].items(): print('    ', k, v)
print(pd.DataFrame(rr).to_string())
