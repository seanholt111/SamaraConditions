"""Q7 support: monthly swell-direction climatology at the model cell 9.833336,-85.5 from an Open-Meteo Marine
hourly history (data/om_hist.json, 2022-01-01..2026-12-31, copied from the Carrillo folder; model = Open-Meteo
'best match' marine blend, request metadata elevation 0.0). Directions are 'coming from', degrees.
Usage: python3 -I climate.py data/om_hist.json > out/climate.txt
Sectors: BEACH = 149-227 (central-beach straight-line window, land only, exposure.py S1);
         CELL  = 97-291 (cell window); W-WNW = 260-300; S-SSW 180-215."""
import sys, json
import numpy as np
d = json.load(open(sys.argv[1])); h = d['hourly']
t = np.array(h['time']); mon = np.array([int(s[5:7]) for s in t])
def arr(k): return np.array([np.nan if v is None else v for v in h[k]], dtype=float)
sd, sh, sp = arr('swell_wave_direction'), arr('swell_wave_height'), arr('swell_wave_period')
wd, wh = arr('wave_direction'), arr('wave_height')
def inside(a, lo, hi): return (a >= lo) & (a <= hi)
print('Primary swell (swell_wave_*) by month at %.4f,%.4f, 2022-2026 hourly (computed):' % (d['latitude'], d['longitude']))
print(' mon  n     medDir  medHs  medTp | %in beach 149-227  %W-WNW 260-300  %S-SSW 180-215  %>227  %<149 | mean Hs when in beach window / outside')
for m in range(1, 13):
    k = (mon == m) & ~np.isnan(sd)
    a = sd[k]; H = sh[k]
    inb = inside(a, 149, 227)
    print(' %2d  %5d  %5.0f  %5.2f  %5.1f | %5.0f  %14.0f  %14.0f  %6.0f  %5.0f | %.2f / %.2f' % (
        m, k.sum(), np.median(a), np.nanmedian(H), np.nanmedian(sp[k]), 100 * inb.mean(), 100 * inside(a, 260, 300).mean(),
        100 * inside(a, 180, 215).mean(), 100 * (a > 227).mean(), 100 * (a < 149).mean(), np.nanmean(H[inb]), np.nanmean(H[~inb])))
for lab, ms in (('Dec-Feb', (12, 1, 2)), ('May-Oct', (5, 6, 7, 8, 9, 10))):
    k = np.isin(mon, ms) & ~np.isnan(sd)
    hist, edges = np.histogram(sd[k], bins=np.arange(0, 361, 15))
    print('\n%s primary swell direction histogram (15-deg bins, %% of hours):' % lab)
    print('  ' + ' '.join('%d-%d:%.0f' % (edges[i], edges[i + 1], 100 * hist[i] / k.sum()) for i in range(len(hist)) if hist[i]))
    kk = np.isin(mon, ms) & ~np.isnan(wd)
    print('  total-sea wave_direction: %% in beach window 149-227 = %.0f, median %.0f' % (100 * inside(wd[kk], 149, 227).mean(), np.median(wd[kk])))
