"""Estimate what each proposed fix would have done to the Dec 5 2026 - Jan 1 2027 labels.

Inputs: audit/joined_days.csv (from join_days.py) and om/data/default.csv (Open-Meteo archive,
default model = MFWAM, current cell, 2022-01-01 .. 2027-01-01).
Run from the repo root:
  python3 -I analysis/wave-review/audit/fix_effects.py analysis/wave-review [lo_deg hi_deg]
lo/hi = the swell window of the beach in degrees (directions swell can come FROM); default 150 250.
All numbers are COMPUTED; the thresholds proposed here are illustrations, not calibrated values.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
import pandas as pd

K = 1025 * 9.81 ** 2 / (16 * math.pi) / 1000
G = 9.81


def hb(h, t):
    """Komar-Gaughan open-beach breaker height, m."""
    return 0.39 * G ** 0.2 * (t * h * h) ** 0.4


def main(root: Path, lo: float, hi: float) -> None:
    om = pd.read_csv(root / "om" / "data" / "default.csv")
    om["date"] = om.time.str[:10]
    om["hour"] = om.time.str[11:13].astype(int)
    om["E"] = K * om.swell_wave_height ** 2 * om.swell_wave_period ** 2
    win = om[(om.hour >= 6) & (om.hour <= 21)]
    daily = win.groupby("date").E.median()
    q1, med, q3 = np.percentile(daily.dropna(), [25, 50, 75])
    p90 = np.percentile(daily.dropna(), 90)
    print(f"Whole-record (2022-2026, {len(daily)} days) daily 06-21 median energy at the current cell: Q1 {q1:.0f}, median {med:.0f}, Q3 {q3:.0f}, p90 {p90:.0f} kJ")

    d = pd.read_csv(root / "audit" / "joined_days.csv")
    d = d[d.date >= "2026-12-05"].copy()
    n = len(d)

    def word(e, a, b):
        return "calm" if e < a else ("big" if e > b else "normal")

    d["A_fixed_pub"] = [word(e, q1, q3) for e in d.energy_median_kj]
    # south-window energy from the archive partitions (primary + secondary inside [lo, hi])
    hrs = om[(om.date >= "2026-12-05") & (om.hour >= 6) & (om.hour <= 17)].copy()
    s1 = hrs.swell_wave_direction.between(lo, hi)
    s2 = hrs.secondary_swell_wave_direction.between(lo, hi)
    e1 = K * hrs.swell_wave_height ** 2 * hrs.swell_wave_period ** 2
    e2 = K * hrs.secondary_swell_wave_height ** 2 * hrs.secondary_swell_wave_period ** 2
    hrs["E_win"] = e1.where(s1, 0).fillna(0) + e2.where(s2, 0).fillna(0)
    hrs["H_win"] = np.sqrt((hrs.swell_wave_height ** 2).where(s1, 0).fillna(0) + (hrs.secondary_swell_wave_height ** 2).where(s2, 0).fillna(0))
    # energy-weighted period of the in-window partitions
    num = (hrs.swell_wave_height ** 2 * hrs.swell_wave_period).where(s1, 0).fillna(0) + (hrs.secondary_swell_wave_height ** 2 * hrs.secondary_swell_wave_period).where(s2, 0).fillna(0)
    hrs["T_win"] = num / (hrs.H_win ** 2).replace(0, np.nan)
    hrs["Hb_win"] = hb(hrs.H_win, hrs.T_win.fillna(0))
    hrs["Hb_pub_equiv"] = hb(hrs.swell_wave_height, hrs.swell_wave_period)
    g = hrs.groupby("date").agg(E_win=("E_win", "median"), H_win=("H_win", "median"), T_win=("T_win", "median"), Hb_win=("Hb_win", "median"), Hb_primary=("Hb_pub_equiv", "median")).reset_index()
    d = d.merge(g, on="date", how="left")
    d["B_fixed_window"] = [word(e, q1, q3) for e in d.E_win]

    pd.set_option("display.width", 250)
    print(f"\nSwell window used: {lo:.0f}-{hi:.0f} deg. Labels for the {n} days since arrival:")
    print("  app as published (week-relative):        ", d.wave_word.value_counts().to_dict())
    print("  A. same published kJ, fixed all-year Q1/Q3:", d.A_fixed_pub.value_counts().to_dict())
    print("  B. A + only swell inside the window:      ", d.B_fixed_window.value_counts().to_dict())
    print("\nPer day (E in the app's kJ; H_win = in-window swell height; Hb = open-beach breaker-height index, no reef loss):")
    print(d[["date", "wave_word", "energy_median_kj", "A_fixed_pub", "E_win", "B_fixed_window", "pub_swell_m", "H_win", "T_win", "Hb_primary", "Hb_win"]].round(2).to_string(index=False))
    big = d[d.wave_word == "big"]
    print(f"\n'big' days as published: {len(big)}; of those still 'big' under A: {(big.A_fixed_pub == 'big').sum()}, under B: {(big.B_fixed_window == 'big').sum()}")
    print(f"Median published energy on 'big' days {big.energy_median_kj.median():.0f} kJ = percentile {100 * (daily < big.energy_median_kj.median()).mean():.0f} of all days in the record")
    for e in (343.0, 84.9, 129.8):
        print(f"  {e:.1f} kJ sits at percentile {100 * (daily < e).mean():.0f} of all daily medians 2022-2026")


if __name__ == "__main__":
    lo = float(sys.argv[2]) if len(sys.argv) > 3 else 150.0
    hi = float(sys.argv[3]) if len(sys.argv) > 3 else 250.0
    main(Path(sys.argv[1]), lo, hi)
