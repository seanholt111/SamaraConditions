"""Compare the model with the satellite whitewater measurements and fit the
one free 'local factor' per pin.

  .venv/bin/python -I breaking/calibrate.py breaking/pins_input.json sat/surf_width.csv <out dir>

Measured: for each cloud-free Sentinel-2 scene (about 10:20 local) the distance
from the detected waterline to the outermost whitewater on the pin's transect
(10 m pixels; anything under 20 m is recorded as '<20').
Modelled: break distance of the set waves (highest tenth) for the same hour's
Open-Meteo swell and tide, central parameters, for a trial local factor k.
Fit: two values of k bracket the factor - one that matches the share of scenes
with a surf zone >= 20 m, one that matches the 90th-percentile width (a
comparison of distributions; pairwise skill is reported separately).
"""
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent))
import model  # noqa: E402

FT = 0.3048
pins = json.load(open(sys.argv[1]))["pins"]
sw = pd.read_csv(sys.argv[2])
out = Path(sys.argv[3])
out.mkdir(parents=True, exist_ok=True)
CENSOR = 20.0
MAXD = 250.0   # beyond this the 'outermost whitewater' is the outer reef, not the beach break


def frame(g):
    return pd.DataFrame({
        "swell_wave_height": g.swell_H_m.values, "swell_wave_period": g.swell_T_s.values,
        "swell_wave_direction": g.swell_dir_deg.values,
        "secondary_swell_wave_height": g.sec_swell_H_m.values, "secondary_swell_wave_period": g.sec_swell_T_s.values,
        "secondary_swell_wave_direction": g.sec_swell_dir_deg.values,
        "wind_wave_height": np.zeros(len(g)), "wind_wave_period": np.zeros(len(g)),
        "wind_wave_direction": np.zeros(len(g)),
    })


def predict(pin, g, k, set_factor):
    kw = model.central_kwargs(pin)
    kw["k_local"] = k
    r = model.one_run(pin, model.trains_from_frame(frame(g)), g.tide_m.values, **kw, set_factor=set_factor)
    d = r["dist_m"]
    return np.where(np.isfinite(d), d, 0.0), r["hb_m"]


def stats(x):
    x = np.maximum(np.asarray(x, float), 0)
    return np.array([np.mean(x >= CENSOR), np.percentile(np.maximum(x, CENSOR), 75),
                     np.percentile(np.maximum(x, CENSOR), 90)])


rows, pairs = [], []
ks = np.round(np.arange(0.10, 1.51, 0.02), 2)
for pin in pins:
    tid = pin["profile"]["sat_transect"]
    g = sw[(sw.transect == tid) & sw.swell_H_m.notna()].copy()
    g = g[(g.outer_ww_from_wl_m_num <= MAXD)]
    if len(g) < 15:
        rows.append({"pin": pin["key"], "transect": tid, "n": len(g), "note": "too few scenes"})
        continue
    meas = g.outer_ww_from_wl_m_num.values
    ms = stats(meas)
    preds = {kk: predict(pin, g, kk, model.H10_OVER_HS)[0] for kk in ks}

    def fit(idx):
        """Two fits: k_share matches the share of scenes with >= 20 m of surf
        (the typical day); k_p90 matches the 90th-percentile width (the bigger
        days).  Measurement noise widens the measured spread, so k_share <= k_p90
        is expected; together they bracket the factor."""
        m = stats(meas[idx])
        s = np.array([stats(preds[kk][idx]) for kk in ks])
        k_share = ks[int(np.argmin(np.abs(s[:, 0] - m[0])))]
        k_p90 = ks[int(np.argmin(np.abs(np.log(s[:, 2] / m[2]))))] if m[2] > CENSOR else k_share
        return k_share, k_p90

    all_idx = np.arange(len(g))
    k_share, k_p90 = fit(all_idx)
    rng = np.random.default_rng(7)
    boots = np.array([fit(rng.integers(0, len(g), len(g))) for _ in range(300)])
    k_lo, k_hi = sorted([k_share, k_p90])
    k = float(np.round(np.sqrt(k_lo * k_hi), 2))
    k = float(ks[int(np.argmin(np.abs(ks - k)))])
    ps = stats(preds[k])
    p_fit, hb_fit = predict(pin, g, k, model.H10_OVER_HS)
    p_one, hb_one = predict(pin, g, 1.0, model.H10_OVER_HS)
    both = (meas >= CENSOR) | (p_fit >= CENSOR)
    rk = pd.Series(np.maximum(meas, CENSOR)).rank().corr(pd.Series(np.maximum(p_fit, CENSOR)).rank())
    hit = np.mean((meas >= CENSOR) == (p_fit >= CENSOR))
    rows.append({
        "pin": pin["key"], "transect": tid, "n": len(g),
        "measured_share_ge20m": round(ms[0], 2), "measured_p75_m": round(ms[1], 0), "measured_p90_m": round(ms[2], 0),
        "uncalibrated_share_ge20m": round(stats(p_one)[0], 2), "uncalibrated_p75_m": round(stats(p_one)[1], 0),
        "uncalibrated_p90_m": round(stats(p_one)[2], 0), "uncalibrated_median_breaker_ft": round(np.median(hb_one) / FT, 1),
        "k_share": k_share, "k_share_p16": float(np.percentile(boots[:, 0], 16)),
        "k_share_p84": float(np.percentile(boots[:, 0], 84)),
        "k_p90": k_p90, "k_p90_p16": float(np.percentile(boots[:, 1], 16)),
        "k_p90_p84": float(np.percentile(boots[:, 1], 84)),
        "k_mid": k, "k_lo": float(min(k_lo, np.percentile(boots[:, 0], 16))),
        "k_hi": float(max(k_hi, np.percentile(boots[:, 1], 84))),
        "fitted_share_ge20m": round(ps[0], 2), "fitted_p75_m": round(ps[1], 0), "fitted_p90_m": round(ps[2], 0),
        "fitted_median_breaker_ft": round(np.median(hb_fit) / FT / model.H10_OVER_HS, 1),
        "rank_corr": round(float(rk), 2), "agree_ge20m": round(float(hit), 2),
    })
    for (_, r), pf, po in zip(g.iterrows(), p_fit, p_one):
        pairs.append({"pin": pin["key"], "scene": r.scene, "local_time": r.datetime_local, "tide_ft": r.tide_ft,
                      "swell_H_m": r.swell_H_m, "swell_T_s": r.swell_T_s, "swell_dir_deg": r.swell_dir_deg,
                      "measured_m": r.outer_ww_from_wl_m_num, "model_fitted_m": round(float(pf), 1),
                      "model_uncalibrated_m": round(float(po), 1)})
res = pd.DataFrame(rows)
res.to_csv(out / "calibration.csv", index=False)
pd.DataFrame(pairs).to_csv(out / "calibration_pairs.csv", index=False)
print(res.T.to_string())
