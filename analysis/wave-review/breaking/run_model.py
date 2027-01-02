"""Run the break-distance model for every pin.

  .venv/bin/python -I breaking/run_model.py <repo root> <pins_input.json> <out dir>

Writes
  hourly_<pin key>.csv   every hour 5 Dec 2026 - 1 Jan 2027 (Costa Rica time)
  backtest_days.csv      one row per pin per day (daylight 06:00-17:00)
  examples.csv / .json   the two example days at low / mid / high tide
  kj_scale.json          fixed year-round scale of the direction-weighted kJ
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import model  # noqa: E402
import wavephys as wp  # noqa: E402
from tide import TideTable  # noqa: E402

FT = 0.3048
root = Path(sys.argv[1]).resolve()
pins = json.load(open(sys.argv[2]))["pins"]
out = Path(sys.argv[3])
out.mkdir(parents=True, exist_ok=True)

arch = pd.read_csv(root / "analysis/wave-review/om/data/default.csv", parse_dates=["time"])
tt = TideTable(root / "data/tides-puntarenas-2026-2027.json")

# ---- example days: medians of the 2022-2026 archive, see breaking/examples_note in the report
EXAMPLES = {
    "december": {
        "label": "Typical December day",
        "basis": "daytime medians, Decembers 2022-2026 (primary) and 2025-2026 (secondary)",
        "swell_wave_height": 0.70, "swell_wave_period": 8.8, "swell_wave_direction": 192,
        "secondary_swell_wave_height": 0.38, "secondary_swell_wave_period": 12.1, "secondary_swell_wave_direction": 227,
    },
    "south_swell": {
        "label": "Typical April-June south-swell day",
        "basis": "daytime medians of April-June hours with the primary swell from 180-225 deg (83% of hours), "
                 "2022-2026 (primary) and 2025-2026 (secondary)",
        "swell_wave_height": 0.96, "swell_wave_period": 9.7, "swell_wave_direction": 190,
        "secondary_swell_wave_height": 0.50, "secondary_swell_wave_period": 11.7, "secondary_swell_wave_direction": 231,
    },
    "south_swell_strong": {
        "label": "Strong April-June south swell (top quarter)",
        "basis": "medians of the top quarter (by energy) of April-June south-swell hours, 2022-2026",
        "swell_wave_height": 1.18, "swell_wave_period": 11.9, "swell_wave_direction": 196,
        "secondary_swell_wave_height": 0.40, "secondary_swell_wave_period": 7.65, "secondary_swell_wave_direction": 232,
    },
}
# tide levels: medians of the lows and highs in the bundled table (Dec 2026 - Jun 2027)
lows = tt.ft[tt.kind == "L"]
highs = tt.ft[tt.kind == "H"]
TIDES_FT = {"low": float(np.median(lows)), "mid": float((np.median(lows) + np.median(highs)) / 2),
            "high": float(np.median(highs))}
TIDES_FT["spring_low"] = float(np.percentile(lows, 5))
TIDES_FT["spring_high"] = float(np.percentile(highs, 95))


def frame_for(example, n):
    d = {k: [v] * n for k, v in example.items() if k not in ("label", "basis")}
    d.update({"wind_wave_height": [0.0] * n, "wind_wave_period": [0.0] * n, "wind_wave_direction": [0.0] * n})
    return pd.DataFrame(d)


def rows_from(res, i):
    c, o, p = res["central"], res["outer"], res["pct"]
    typ = str(model.plain_type(c["xi_b"][i], c["dist_m"][i], c["hb_m"][i]))
    return {
        "breaker_ft": round(float(c["hb_m"][i] / FT), 2),
        "breaker_ft_lo": round(float(p["hb_m_p10"][i] / FT), 2),
        "breaker_ft_hi": round(float(p["hb_m_p90"][i] / FT), 2),
        "break_depth_ft": round(float(c["depth_b_m"][i] / FT), 2),
        "break_dist_ft": round(float(c["dist_m"][i] / FT), 0),
        "break_dist_ft_lo": round(float(p["dist_m_p10"][i] / FT), 0),
        "break_dist_ft_hi": round(float(p["dist_m_p90"][i] / FT), 0),
        "set_wave_dist_ft": round(float(o["dist_m"][i] / FT), 0),
        "iribarren": round(float(c["xi_b"][i]), 2),
        "type": str(wp.breaker_type(c["xi_b"][i])) if np.isfinite(c["xi_b"][i]) else "flat",
        "plain": typ,
        "share_spilling": round(float(p["share_spilling"][i]), 2),
        "share_plunging": round(float(p["share_plunging"][i]), 2),
        "share_surging": round(float(p["share_surging"][i]), 2),
        "kj_cell": round(float(c["kj_cell"][i]), 0),
        "kj_window": round(float(c["kj_window"][i]), 0),
        "kj_pin": round(float(c["kj_pin"][i]), 0),
        "kj_pin_lo": round(float(p["kj_pin_p10"][i]), 0),
        "kj_pin_hi": round(float(p["kj_pin_p90"][i]), 0),
        "kj_beach": round(float(c["kj_beach"][i]), 1),
        "kj_beach_lo": round(float(p["kj_beach_p10"][i]), 1),
        "kj_beach_hi": round(float(p["kj_beach_p90"][i]), 1),
    }


# ---- 1. examples
ex_rows = []
tide_names = ["low", "mid", "high"]
for pin in pins:
    for key, ex in EXAMPLES.items():
        df = frame_for(ex, len(tide_names))
        tide_m = np.array([TIDES_FT[t] for t in tide_names]) * FT
        res = model.run_pin(pin, df, tide_m)
        for i, tn in enumerate(tide_names):
            ex_rows.append({"pin": pin["key"], "example": key, "tide": tn, "tide_ft": round(TIDES_FT[tn], 2),
                            **rows_from(res, i)})
ex = pd.DataFrame(ex_rows)
ex.to_csv(out / "examples.csv", index=False)
json.dump({"examples": EXAMPLES, "tides_ft": TIDES_FT, "rows": ex_rows}, open(out / "examples.json", "w"), indent=1)

# ---- 2. back-test hours, 5 Dec 2026 - 1 Jan 2027
bt = arch[(arch.time >= "2026-12-05") & (arch.time < "2027-01-02")].reset_index(drop=True)
tide_ft = tt.height_ft(bt.time)
day_rows = []
for pin in pins:
    res = model.run_pin(pin, bt, tide_ft * FT)
    rows = [rows_from(res, i) for i in range(len(bt))]
    h = pd.DataFrame(rows)
    h.insert(0, "time_cr", bt.time.dt.strftime("%Y-%m-%d %H:%M"))
    h.insert(1, "tide_ft", np.round(tide_ft, 2))
    for c in ["swell_wave_height", "swell_wave_period", "swell_wave_direction", "secondary_swell_wave_height",
              "secondary_swell_wave_period", "secondary_swell_wave_direction"]:
        h[c] = bt[c]
    h.to_csv(out / f"hourly_{pin['key']}.csv", index=False)
    h["date"] = bt.time.dt.date
    h["hour"] = bt.time.dt.hour
    dayl = h[(h.hour >= 6) & (h.hour <= 17)]
    for date, g in dayl.groupby("date"):
        lo = g.loc[g.tide_ft.idxmin()]
        hi = g.loc[g.tide_ft.idxmax()]
        day_rows.append({
            "pin": pin["key"], "date": str(date),
            "kj_cell_median": round(g.kj_cell.median(), 0), "kj_window_median": round(g.kj_window.median(), 0),
            "kj_pin_median": round(g.kj_pin.median(), 0), "kj_beach_median": round(g.kj_beach.median(), 1),
            "breaker_ft_median": round(g.breaker_ft.median(), 1),
            "low_hour": int(lo.hour), "low_tide_ft": lo.tide_ft, "dist_at_low_ft": lo.break_dist_ft,
            "dist_at_low_lo": lo.break_dist_ft_lo, "dist_at_low_hi": lo.break_dist_ft_hi, "plain_at_low": lo.plain,
            "high_hour": int(hi.hour), "high_tide_ft": hi.tide_ft, "dist_at_high_ft": hi.break_dist_ft,
            "dist_at_high_lo": hi.break_dist_ft_lo, "dist_at_high_hi": hi.break_dist_ft_hi, "plain_at_high": hi.plain,
            "hours_shore_dump": int((g.plain == "shore dump").sum()),
            "hours_rolls_in": int((g.plain == "rolls in").sum()),
            "hours_pitches": int((g.plain == "pitches").sum()),
            "hours_surges": int((g.plain == "surges").sum()),
            "hours_ripples": int((g.plain == "ripples").sum()),
        })
pd.DataFrame(day_rows).to_csv(out / "backtest_days.csv", index=False)

# ---- 3. fixed year-round scale for the direction-weighted kJ
# Secondary swell exists in the archive only from 2025-04-13, so the scale uses
# 2025-04-13 .. 2026-12-31 (20.6 months; each calendar month appears at least once,
# April-December twice).  Daily value = median of the 06:00-21:00 hours, as the app does.
sc = arch[(arch.time >= "2025-04-13") & (arch.time < "2027-01-01")].reset_index(drop=True)
scale = {"period": "2025-04-13..2026-12-31", "rule": "daily median of 06:00-21:00 hours; quartiles over days, "
         "each calendar month weighted equally", "pins": {}}
for pin in pins:
    kw = model.central_kwargs(pin)
    # tide: the bundled table only starts in Dec 2026, so the scale uses a fixed mid-tide level
    # (1.4 m on the table); the reef cap therefore sits at its mid-tide value here.
    r = model.one_run(pin, model.trains_from_frame(sc), np.full(len(sc), 1.4), **kw)
    d = pd.DataFrame({"t": sc.time, "kj_pin": r["kj_pin"], "kj_cell": r["kj_cell"], "kj_beach": r["kj_beach"],
                      "kj_window": r["kj_window"], "hb_ft": r["hb_m"] / FT})
    d = d[(d.t.dt.hour >= 6) & (d.t.dt.hour <= 21)]
    daily = d.groupby(d.t.dt.date).median(numeric_only=True)
    daily["month"] = pd.to_datetime(daily.index).month
    w = 1.0 / daily.groupby("month")["kj_pin"].transform("size")

    def wq(v, q):
        o = np.argsort(v.values)
        cw = np.cumsum(w.values[o]) / w.sum()
        return float(np.interp(q, cw, v.values[o]))

    scale["pins"][pin["key"]] = {
        "kj_pin_q1": round(wq(daily.kj_pin, 0.25), 0), "kj_pin_median": round(wq(daily.kj_pin, 0.5), 0),
        "kj_pin_q3": round(wq(daily.kj_pin, 0.75), 0), "kj_pin_p90": round(wq(daily.kj_pin, 0.9), 0),
        "kj_beach_q1": round(wq(daily.kj_beach, 0.25), 1), "kj_beach_median": round(wq(daily.kj_beach, 0.5), 1),
        "kj_beach_q3": round(wq(daily.kj_beach, 0.75), 1), "kj_beach_p90": round(wq(daily.kj_beach, 0.9), 1),
        "kj_window_q1": round(wq(daily.kj_window, 0.25), 0), "kj_window_median": round(wq(daily.kj_window, 0.5), 0),
        "kj_window_q3": round(wq(daily.kj_window, 0.75), 0),
        "kj_cell_q1": round(wq(daily.kj_cell, 0.25), 0), "kj_cell_median": round(wq(daily.kj_cell, 0.5), 0),
        "kj_cell_q3": round(wq(daily.kj_cell, 0.75), 0),
        "breaker_ft_median": round(wq(daily.hb_ft, 0.5), 1), "days": int(len(daily)),
        "monthly_median_kj_pin": {int(m): round(float(v), 0) for m, v in daily.groupby("month").kj_pin.median().items()},
        "monthly_median_kj_beach": {int(m): round(float(v), 1) for m, v in daily.groupby("month").kj_beach.median().items()},
        "monthly_median_breaker_ft": {int(m): round(float(v), 1) for m, v in daily.groupby("month").hb_ft.median().items()},
    }
json.dump(scale, open(out / "kj_scale.json", "w"), indent=1)

# ---- 4. day labels on the fixed scale, 5 Dec - 1 Jan (same rule as the scale: 06:00-21:00 median at the
#         reference mid-tide level, so a day's label does not depend on when its high tide falls)
lab_rows = []
for pin in pins:
    kw = model.central_kwargs(pin)
    r = model.one_run(pin, model.trains_from_frame(bt), np.full(len(bt), 1.4), **kw)
    d = pd.DataFrame({"t": bt.time, "kj_beach": r["kj_beach"], "kj_cell": r["kj_cell"], "hb_ft": r["hb_m"] / FT})
    d = d[(d.t.dt.hour >= 6) & (d.t.dt.hour <= 21)]
    daily = d.groupby(d.t.dt.date).median(numeric_only=True)
    s = scale["pins"][pin["key"]]
    for date, row in daily.iterrows():
        lab = "big" if row.kj_beach > s["kj_beach_q3"] else ("calm" if row.kj_beach < s["kj_beach_q1"] else "normal")
        lab_rows.append({"pin": pin["key"], "date": str(date), "kj_beach_day": round(row.kj_beach, 1),
                         "kj_cell_day": round(row.kj_cell, 0), "breaker_ft_day": round(row.hb_ft, 1), "label_fixed": lab})
labels = pd.DataFrame(lab_rows)
labels.to_csv(out / "backtest_day_labels.csv", index=False)
print(labels.pivot(index="date", columns="pin", values="label_fixed").to_string())
print(labels.groupby("pin").label_fixed.value_counts().unstack(fill_value=0).to_string())
print("wrote", out)
print(ex[ex.example != "south_swell_strong"][["pin", "example", "tide", "tide_ft", "breaker_ft", "break_depth_ft",
      "break_dist_ft", "break_dist_ft_lo", "break_dist_ft_hi", "set_wave_dist_ft", "iribarren", "plain", "kj_beach",
      "kj_pin", "kj_cell"]].to_string(index=False))
