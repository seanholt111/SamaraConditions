"""Join what the app published each morning with the Open-Meteo archive for the same hours.

Inputs (built by the helper scripts in ../history and ../om):
  history/published_hours.csv  - hourly swell_m / period / kJ from the morning-of published file
  history/as_seen.csv          - per date: label, week quartiles
  om/data/default.csv          - Open-Meteo Marine archive, default model (MFWAM), current cell
Run from the repo root:
  python3 -I analysis/wave-review/audit/join_days.py analysis/wave-review
Outputs audit/joined_days.csv and prints tables. Everything is COMPUTED from those files.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
import pandas as pd

K = 1025 * 9.81 ** 2 / (16 * math.pi) / 1000  # app constant, kJ per (m^2 s^2)


def main(root: Path) -> None:
    pub = pd.read_csv(root / "history" / "published_hours.csv")
    seen = pd.read_csv(root / "history" / "as_seen.csv")
    om = pd.read_csv(root / "om" / "data" / "default.csv")
    om["date"] = om["time"].str[:10]
    om["hour"] = om["time"].str[11:13].astype(int)
    om = om[(om.date >= "2026-11-12") & (om.date <= "2027-01-01")]
    j = pub.merge(om, on=["date", "hour"], how="left")
    j["h_ratio"] = j.swell_m / j.swell_wave_height
    j["t_diff"] = j.swell_period_s - j.swell_wave_period
    day = j[(j.hour >= 6) & (j.hour <= 17)]

    def agg(g: pd.DataFrame) -> pd.Series:
        e1 = K * g.swell_wave_height ** 2 * g.swell_wave_period ** 2
        e2 = K * g.secondary_swell_wave_height ** 2 * g.secondary_swell_wave_period ** 2
        south1 = g.swell_wave_direction.between(150, 250)
        south2 = g.secondary_swell_wave_direction.between(150, 250)
        e_south = e1.where(south1, 0).fillna(0) + e2.where(south2, 0).fillna(0)
        e_west = e1.where(~south1, 0).fillna(0) + e2.where(~south2, 0).fillna(0)
        h_south = np.sqrt((g.swell_wave_height ** 2).where(south1, 0).fillna(0) + (g.secondary_swell_wave_height ** 2).where(south2, 0).fillna(0))
        return pd.Series({
            "pub_swell_m": g.swell_m.median(),
            "pub_period_s": g.swell_period_s.median(),
            "pub_E_kj": g.energy_offshore_kj.median(),
            "arch_swell_m": g.swell_wave_height.median(),
            "arch_period_s": g.swell_wave_period.median(),
            "arch_dir_primary": g.swell_wave_direction.median(),
            "arch_sec_m": g.secondary_swell_wave_height.median(),
            "arch_sec_period_s": g.secondary_swell_wave_period.median(),
            "arch_sec_dir": g.secondary_swell_wave_direction.median(),
            "arch_total_hs_m": g.wave_height.median(),
            "share_primary_west": float((~south1).mean()),
            "arch_E_primary_kj": e1.median(),
            "arch_E_southwindow_kj": e_south.median(),
            "arch_E_west_kj": e_west.median(),
            "arch_h_southwindow_m": h_south.median(),
            "pub_over_arch_h": g.h_ratio.median(),
            "pub_minus_arch_T": g.t_diff.median(),
        })

    d = day.groupby("date").apply(agg, include_groups=False).reset_index()
    d = d.merge(seen[["date", "wave_word", "energy_median_kj", "q1", "week_median", "q3", "generated_at", "stale"]], on="date", how="left")
    d.to_csv(root / "audit" / "joined_days.csv", index=False, float_format="%.3f")
    pd.set_option("display.width", 260)
    pd.set_option("display.max_columns", 40)
    pd.set_option("display.max_rows", 200)
    show = d[d.date >= "2026-12-05"]
    print("Per day since arrival (06-17 medians). pub = what the app published that morning; arch = archive at the current cell")
    print(show[["date", "wave_word", "energy_median_kj", "q3", "pub_swell_m", "pub_period_s", "arch_swell_m", "arch_period_s", "arch_dir_primary", "arch_sec_m", "arch_sec_period_s", "arch_sec_dir", "share_primary_west", "arch_E_primary_kj", "arch_E_southwindow_kj", "arch_h_southwindow_m"]].round(2).to_string(index=False))
    print("\nPublished vs archive (same hours), by fortnight: median height ratio and period difference")
    d["fortnight"] = d.date.str[:8] + np.where(d.date.str[8:].astype(int) <= 15, "01-15", "16-31")
    print(d.groupby("fortnight")[["pub_over_arch_h", "pub_minus_arch_T"]].median().round(3).to_string())
    big = show[show.wave_word == "big"]
    print("\n'big' days since arrival: share of daytime hours with the primary swell from outside 150-250 deg:")
    print(big[["date", "share_primary_west", "arch_dir_primary", "pub_swell_m", "arch_h_southwindow_m"]].round(2).to_string(index=False))
    print("\nBy label since arrival (means): ")
    print(show.groupby("wave_word")[["pub_swell_m", "pub_period_s", "pub_E_kj", "share_primary_west", "arch_E_southwindow_kj", "arch_h_southwindow_m", "arch_total_hs_m"]].mean().round(2).to_string())
    print("\nSpearman rank correlation since arrival, published day energy vs archive south-window energy:", round(show.pub_E_kj.rank().corr(show.arch_E_southwindow_kj.rank()), 2))
    print("Spearman, published day energy vs archive primary energy:", round(show.pub_E_kj.rank().corr(show.arch_E_primary_kj.rank()), 2))


def cell_trace(root: Path) -> None:
    """Daily median ratio published/archive swell height over all 24 h: a step change dates a cell move."""
    pub = pd.read_csv(root / "history" / "published_hours.csv")
    om = pd.read_csv(root / "om" / "data" / "default.csv")
    om["date"] = om["time"].str[:10]
    om["hour"] = om["time"].str[11:13].astype(int)
    j = pub.merge(om, on=["date", "hour"])
    j["r"] = j.swell_m / j.swell_wave_height
    j["exact"] = (j.swell_m - j.swell_wave_height).abs() < 0.011
    t = j.groupby("date").agg(ratio=("r", "median"), share_equal=("exact", "mean"), gen=("generated_at", "first"))
    print("\nDaily published/archive swell-height ratio and share of hours equal within 0.01 m:")
    print(t.round(2).to_string())


if __name__ == "__main__":
    main(Path(sys.argv[1]))
    cell_trace(Path(sys.argv[1]))
