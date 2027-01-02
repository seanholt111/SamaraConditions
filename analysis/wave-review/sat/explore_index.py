"""Exploration: plot NIR, NDWI(green,nir), MNDWI(green,swir16) along a few transects for chosen scenes, plus
an NIR/false-colour chip. Used to choose the water index (see NOTES). Output: quicklooks/explore_<scene>.png
Usage (from sat/): ../.venv/bin/python -I explore_index.py SCENE_ID [SCENE_ID ...]"""
import sys, os, json
import numpy as np
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L

SC = {s['id']: s for s in json.load(open(os.path.join(L.DATA, 'scenes_all.json')))}
T = {t['id']: t for t in L.load_transects()}
TIDS = ['S0400', 'S_town', 'S1600', 'S2800', 'C0400', 'C1000']
for sid in sys.argv[1:]:
    s = SC[sid]; it = s['item']
    G = L.reflectance(it, 'green'); N = L.reflectance(it, 'nir'); W = L.reflectance(it, 'swir16'); Bl = L.reflectance(it, 'blue'); Rd = L.reflectance(it, 'red')
    fig, ax = plt.subplots(len(TIDS) + 1, 1, figsize=(10, 3 * (len(TIDS) + 1)))
    rgb = np.dstack([np.clip(N / 0.35, 0, 1), np.clip(G / 0.15, 0, 1), np.clip(G / 0.15, 0, 1)])
    ax[0].imshow(rgb, extent=[L.WIN_E0, L.WIN_E1, L.WIN_N0, L.WIN_N1])
    for tid in TIDS:
        e, n = L.transect_utm(T[tid]); ax[0].plot(e, n, 'y-', lw=0.8); ax[0].text(e[-1], n[-1], tid, color='y', fontsize=7)
    ax[0].set_title(f"{sid} {s['datetime_local']} local  tide {s['tide_m']:.2f} m MLLW")
    for k, tid in enumerate(TIDS):
        e, n = L.transect_utm(T[tid])
        g = L.bilinear(G, e, n, 10); nn = L.bilinear(N, e, n, 10)
        sw = L.bilinear(W, e, n, 20); g20 = g
        bl = L.bilinear(Bl, e, n, 10); rd = L.bilinear(Rd, e, n, 10)
        a = ax[k + 1]
        a.plot(L.XS, nn, 'r', label='NIR'); a.plot(L.XS, g, 'g', label='green'); a.plot(L.XS, sw, 'm', label='swir16'); a.plot(L.XS, bl, color='navy', ls='--', label='blue'); a.plot(L.XS, rd, color='orange', ls='--', label='red')
        a2 = a.twinx()
        a2.plot(L.XS, (g - nn) / (g + nn), 'b', label='NDWI'); a2.plot(L.XS, (g20 - sw) / (g20 + sw), 'c', label='MNDWI'); a2.plot(L.XS, 3*(bl - rd) / (bl + rd), 'k', label='3*BR')
        a2.axhline(0, color='k', lw=0.5); a2.set_ylim(-1, 1)
        a.axvline(0, color='k', ls=':'); a.set_xlim(-200, 500); a.set_title(tid, fontsize=8)
        if k == 0: a.legend(loc='upper right', fontsize=7); a2.legend(loc='lower right', fontsize=7)
    fig.tight_layout(); fig.savefig(os.path.join(L.HERE, 'quicklooks', f'explore_{sid}.png'), dpi=70); plt.close(fig)
    print('wrote', sid)
