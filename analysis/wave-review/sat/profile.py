"""Task 3: intertidal profile per transect from (waterline x_w, tide z) pairs.
Usage (from sat/): ../.venv/bin/python -I profile.py [index]   (index default ndwi25)  -> profiles.json, profiles_summary.csv,
    quicklooks/profiles_<beach>.png
x_w is the noisy variable (10 m pixels, swash), so fits regress x on z: x = c + b z, tan(beta) = -1/b.
 (a) linear; outliers removed by iterated 3*MAD (max 3 passes).
 (b) two-segment, continuous at break elevation z_b (grid over the 20-80 % z quantiles); BIC vs linear, supported if dBIC > 6.
 (c) binned median x per 0.25 m tide bin (n >= 3), giving z(x).
Bootstrap (1000 resamples of scenes) -> 16/50/84 % of slopes and z_b. Sensitivity: dry (Dec-Apr) vs wet (May-Nov) season;
calm subset (Open-Meteo total Hs < 0.8 m, 2022+ only); co-registration on vs off is already in waterlines.csv shift columns."""
import sys, os, json, csv
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

IDX = sys.argv[1] if len(sys.argv) > 1 else 'ndwi25'
rng = np.random.default_rng(42)
d = pd.read_csv(os.path.join(L.HERE, 'waterlines.csv'))
good = d[(d.cloud_wl <= 0.1) & (d.shadow_wl <= 0.2) & (d.nodata_frac < 0.01) & (d.glint_swir <= 0.035) & (d[f'ok_{IDX}'] == 1)].copy()
good['x'] = good[f'xw_{IDX}'].astype(float); good['z'] = good.tide_m
good['month'] = pd.to_datetime(good.datetime_utc).dt.month
good['year'] = pd.to_datetime(good.datetime_utc).dt.year
om = pd.read_csv(os.path.join(L.HERE, '..', 'om', 'data', 'default.csv'), parse_dates=['time']).set_index('time')
good['hour'] = pd.to_datetime(good.datetime_local).dt.round('h')
good = good.join(om[['wave_height', 'swell_wave_height']], on='hour')
T = L.load_transects()

def robust_lin(z, x):
    m = np.ones(len(x), bool)
    for _ in range(3):
        b, c = np.polyfit(z[m], x[m], 1); r = x - (c + b * z)
        s = 1.4826 * np.median(np.abs(r[m])); m_new = np.abs(r) < max(3 * s, 10.0)
        if (m_new == m).all(): break
        m = m_new
    b, c = np.polyfit(z[m], x[m], 1)
    return b, c, m

def lin(z, x):
    b, c = np.polyfit(z, x, 1); r = x - (c + b * z); return b, c, float((r ** 2).sum())

def seg2(z, x, zgrid):
    best = None
    for zb in zgrid:
        up = np.maximum(z - zb, 0); lo = np.minimum(z - zb, 0)
        A = np.c_[np.ones_like(z), up, lo]
        coef, *_ = np.linalg.lstsq(A, x, rcond=None); rss = float(((x - A @ coef) ** 2).sum())
        if (z > zb).sum() < 5 or (z < zb).sum() < 5: continue
        if best is None or rss < best[0]: best = (rss, zb, coef)
    return best

def tanb(b): return -1.0 / b if b < 0 else np.nan
def pct(v): v = np.asarray(v, float); v = v[np.isfinite(v)]; return [round(float(q), 4) for q in np.percentile(v, [16, 50, 84])] if v.size > 20 else None

out = {}; summ = []
for t in T:
    g = good[good.transect == t['id']]
    rec = dict(id=t['id'], beach=t['beach'], kind=t['kind'], along_m=(float(t['along_m']) if t['along_m'] != '' else None), n_scenes=int(len(g)))
    if len(g) < 12:
        rec['usable'] = False; rec['why'] = 'too few good scenes'; out[t['id']] = rec; summ.append(rec); continue
    z = g.z.values; x = g.x.values
    b, c, m = robust_lin(z, x)
    zi, xi = z[m], x[m]; n = len(zi)
    _, _, rss1 = lin(zi, xi)
    rms = float(np.sqrt(rss1 / n))
    zgrid = np.quantile(zi, np.linspace(0.2, 0.8, 25))
    s2 = seg2(zi, xi, zgrid)
    bic1 = n * np.log(rss1 / n) + 2 * np.log(n); bic2 = n * np.log(s2[0] / n) + 4 * np.log(n) if s2 else np.inf
    # bootstrap
    bs1 = []; bs_up = []; bs_lo = []; bs_zb = []
    for _ in range(1000):
        k = rng.integers(0, n, n)
        bb, _, _ = lin(zi[k], xi[k]); bs1.append(tanb(bb))
        if s2:
            r2 = seg2(zi[k], xi[k], zgrid[::3])
            if r2: bs_zb.append(r2[1]); bs_up.append(tanb(r2[2][1])); bs_lo.append(tanb(r2[2][2]))
    # binned median profile
    bins = np.arange(np.floor(zi.min() * 4) / 4, zi.max() + 0.25, 0.25); prof = []
    for lo_ in bins:
        mm = (zi >= lo_) & (zi < lo_ + 0.25)
        if mm.sum() >= 3:
            prof.append(dict(z_mid_m=round(lo_ + 0.125, 3), x_median_m=round(float(np.median(xi[mm])), 1),
                             x_iqr_m=[round(float(np.percentile(xi[mm], 25)), 1), round(float(np.percentile(xi[mm], 75)), 1)], n=int(mm.sum())))
    # sensitivities
    def sub(mask):
        if mask.sum() < 12: return None
        bb, cc, _ = lin(zi[mask], xi[mask]); bsv = []
        for _ in range(300):
            k = rng.choice(np.where(mask)[0], mask.sum()); bsv.append(tanb(lin(zi[k], xi[k])[0]))
        return dict(n=int(mask.sum()), tanb=round(tanb(bb), 4), tanb_16_84=[round(float(q), 4) for q in np.nanpercentile(bsv, [16, 84])],
                    x_at_1m=round(float(cc + bb * 1.0), 1))
    gi = g[m]
    dry = gi.month.isin([12, 1, 2, 3, 4]).values
    calm = (gi.wave_height < 0.8).values; swelly = (gi.wave_height >= 1.0).values
    tb = tanb(b)
    rec.update(dict(
        n_used=n, n_outliers=int((~m).sum()), z_min_m=round(float(zi.min()), 2), z_max_m=round(float(zi.max()), 2),
        z_min_ft=round(float(zi.min()) * L.M2FT, 2), z_max_ft=round(float(zi.max()) * L.M2FT, 2),
        x_range_m=[round(float(c + b * zi.max()), 1), round(float(c + b * zi.min()), 1)],
        linear=dict(tanb=round(tb, 4), tanb_16_50_84=pct(bs1), one_in=round(1 / tb, 1) if tb > 0 else None,
                    one_in_16_84=[round(1 / q, 1) for q in pct(bs1)[::-2]] if pct(bs1) else None,
                    m_uncovered_per_ft_tide=round(0.3048 / tb, 1), ft_uncovered_per_ft_tide=round(1 / tb, 1),
                    x_at_z0_m=round(float(c), 1), rms_x_m=round(rms, 1)),
        two_segment=(dict(z_break_m=round(float(s2[1]), 2), z_break_16_50_84=pct(bs_zb),
                          tanb_upper=round(tanb(s2[2][1]), 4), tanb_upper_16_50_84=pct(bs_up),
                          tanb_lower=round(tanb(s2[2][2]), 4), tanb_lower_16_50_84=pct(bs_lo),
                          x_break_m=round(float(s2[2][0]), 1), rms_x_m=round(float(np.sqrt(s2[0] / n)), 1),
                          dBIC=round(float(bic1 - bic2), 1), supported=bool(bic1 - bic2 > 6)) if s2 else None),
        binned=prof,
        season_dry_DecApr=sub(dry), season_wet_MayNov=sub(~dry),
        calm_Hs_lt_0p8=sub(calm), swell_Hs_ge_1p0=sub(swelly),
    ))
    wid = (pct(bs1)[2] - pct(bs1)[0]) / pct(bs1)[1] if pct(bs1) else 9
    rec['usable'] = bool(n >= 20 and (zi.max() - zi.min()) >= 1.5 and rms < 20 and wid < 0.6)
    rec['why'] = '' if rec['usable'] else f'n={n}, zspan={zi.max()-zi.min():.1f}, rms={rms:.0f}, rel.width={wid:.2f}'
    out[t['id']] = rec; summ.append(rec)
    print(f"{t['id']:7s} n={n:3d} z {zi.min():5.2f}..{zi.max():4.2f}  tanb {tb:.4f} (1:{1/tb:4.0f}) rms {rms:4.1f}  "
          f"2seg zb={s2[1]:.2f} up {tanb(s2[2][1]):.3f} lo {tanb(s2[2][2]):.3f} dBIC {bic1-bic2:5.1f}  usable {rec['usable']}")

json.dump(dict(index=IDX, method=__doc__, transects=out), open(os.path.join(L.HERE, f'profiles{"" if IDX == "ndwi25" else "_" + IDX}.json'), 'w'), indent=1)

# compact summary csv
fn = ['id', 'beach', 'kind', 'along_m', 'n_used', 'z_min_m', 'z_max_m', 'tanb', 'tanb_16', 'tanb_84', 'one_in', 'm_per_ft', 'rms_x_m',
      'x_at_z0_m', 'x_at_z2p5_m', 'seg2_zb', 'seg2_up', 'seg2_lo', 'seg2_dBIC', 'dry_tanb', 'wet_tanb', 'dry_x1', 'wet_x1', 'calm_tanb', 'calm_x1', 'swell_x1', 'usable']
with open(os.path.join(L.HERE, f'profiles_summary{"" if IDX == "ndwi25" else "_" + IDX}.csv'), 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=fn); w.writeheader()
    for r in summ:
        if 'linear' not in r: w.writerow({k: r.get(k, '') for k in fn}); continue
        li = r['linear']; s2 = r['two_segment'] or {}; tb = li['tanb']
        g = lambda k, kk: (r[k] or {}).get(kk, '') if r.get(k) else ''
        w.writerow(dict(id=r['id'], beach=r['beach'], kind=r['kind'], along_m=r['along_m'], n_used=r['n_used'], z_min_m=r['z_min_m'], z_max_m=r['z_max_m'],
                        tanb=tb, tanb_16=li['tanb_16_50_84'][0], tanb_84=li['tanb_16_50_84'][2], one_in=li['one_in'], m_per_ft=li['m_uncovered_per_ft_tide'],
                        rms_x_m=li['rms_x_m'], x_at_z0_m=li['x_at_z0_m'], x_at_z2p5_m=round(li['x_at_z0_m'] - 2.5 / tb, 1),
                        seg2_zb=s2.get('z_break_m', ''), seg2_up=s2.get('tanb_upper', ''), seg2_lo=s2.get('tanb_lower', ''), seg2_dBIC=s2.get('dBIC', ''),
                        dry_tanb=g('season_dry_DecApr', 'tanb'), wet_tanb=g('season_wet_MayNov', 'tanb'),
                        dry_x1=g('season_dry_DecApr', 'x_at_1m'), wet_x1=g('season_wet_MayNov', 'x_at_1m'),
                        calm_tanb=g('calm_Hs_lt_0p8', 'tanb'), calm_x1=g('calm_Hs_lt_0p8', 'x_at_1m'), swell_x1=g('swell_Hs_ge_1p0', 'x_at_1m'),
                        usable=r['usable']))

# plots: scatter + fits for pins and a few others
for beach in ('samara', 'carrillo'):
    ids = [t['id'] for t in T if t['beach'] == beach and t['kind'] in ('pin', 'regular', 'end', 'pin6')]
    nc = 5; nr = int(np.ceil(len(ids) / nc))
    fig, axs = plt.subplots(nr, nc, figsize=(3.2 * nc, 2.6 * nr), sharey=True); axs = np.atleast_1d(axs).ravel()
    for a, tid in zip(axs, ids):
        g = good[good.transect == tid]; r = out[tid]
        a.scatter(g.x, g.z, s=5, c=np.where(g.month.isin([12, 1, 2, 3, 4]), '#c0392b', '#2471a3'), alpha=0.6)
        if 'linear' in r:
            zz = np.linspace(r['z_min_m'], r['z_max_m'], 10); tb = r['linear']['tanb']
            if tb and tb > 0: a.plot(r['linear']['x_at_z0_m'] - zz / tb, zz, 'k-', lw=1)
            for p in r['binned']: a.plot(p['x_median_m'], p['z_mid_m'], 'ko', ms=3, mfc='none')
            oi = r['linear']['one_in']; a.set_title(f"{tid} 1:{oi:.0f} rms {r['linear']['rms_x_m']:.0f} m" if oi else f"{tid} no slope", fontsize=8)
        else:
            a.set_title(tid, fontsize=8)
        a.set_xlim(-160, 160); a.axvline(0, color='0.6', lw=0.5); a.grid(alpha=0.3)
    for a in axs[len(ids):]: a.axis('off')
    fig.supxlabel('waterline x (m seaward of OSM coastline)'); fig.supylabel('tide z (m above MLLW, Puntarenas)')
    fig.suptitle(f'{beach}: waterline vs tide ({IDX}); red = Dec-Apr, blue = May-Nov; line = linear fit, circles = 0.25 m bin medians', fontsize=9)
    fig.tight_layout(); fig.savefig(os.path.join(L.HERE, 'quicklooks', f'profiles_{beach}{"" if IDX == "ndwi25" else "_" + IDX}.png'), dpi=80); plt.close(fig)
