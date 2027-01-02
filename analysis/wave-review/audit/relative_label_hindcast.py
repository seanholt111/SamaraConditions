"""What the app's week-relative rule does across the seasons.

Uses the Open-Meteo archive (om/data/default.csv, MFWAM, current cell, 2022-2026) as if it were a
perfect 7-day forecast: for each day D the pool is D..D+6, hours 06-21, quartiles by numpy linear
percentile, and D is labelled calm / normal / big exactly as build.py wave_word() does.
Run from the repo root:  python3 -I analysis/wave-review/audit/relative_label_hindcast.py analysis/wave-review
All numbers are COMPUTED from the archive; they are not what the app published.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
import pandas as pd

K = 1025 * 9.81 ** 2 / (16 * math.pi) / 1000


def main(root: Path) -> None:
    om = pd.read_csv(root / "om" / "data" / "default.csv")
    om["date"] = pd.to_datetime(om.time.str[:10])
    om["hour"] = om.time.str[11:13].astype(int)
    om["E"] = K * om.swell_wave_height ** 2 * om.swell_wave_period ** 2
    w = om[(om.hour >= 6) & (om.hour <= 21)].dropna(subset=["E"])
    by = {d: g for d, g in w.groupby("date")}
    days = sorted(by)
    rows = []
    for i, d in enumerate(days[:-6]):
        pool = np.concatenate([by[x].E.values for x in days[i:i + 7]])
        q1, med, q3 = np.percentile(pool, [25, 50, 75])
        e = float(np.median(by[d].E.values))
        hs = float(np.median(by[d].swell_wave_height.values))
        t = float(np.median(by[d].swell_wave_period.values))
        word = "calm" if round(e, 1) < round(q1, 1) else ("normal" if round(e, 1) <= round(q3, 1) else "big")
        rows.append((d, word, e, hs, t, q1, q3))
    r = pd.DataFrame(rows, columns=["date", "word", "E", "hs", "T", "q1", "q3"])
    r["month"] = r.date.dt.month
    print(f"{len(r)} days, 2022-01-01 .. {r.date.max().date()}. Share of days by label (whole record):", r.word.value_counts(normalize=True).round(3).to_dict())
    print("\nPer calendar month: share of days labelled big / calm, and what 'big' and 'calm' meant in metres and kJ (medians)")
    out = []
    for m, g in r.groupby("month"):
        b, c = g[g.word == "big"], g[g.word == "calm"]
        out.append((m, len(g), round(100 * len(b) / len(g)), round(100 * len(c) / len(g)), round(b.hs.median(), 2), round(b.E.median()), round(c.hs.median(), 2), round(c.E.median()), round(g.E.median())))
    print(pd.DataFrame(out, columns=["month", "days", "%big", "%calm", "big: Hs m", "big: kJ", "calm: Hs m", "calm: kJ", "all: kJ"]).to_string(index=False))
    big, calm = r[r.word == "big"], r[r.word == "calm"]
    print(f"\n'big' days: energy range {big.E.min():.0f}-{big.E.max():.0f} kJ, swell {big.hs.min():.2f}-{big.hs.max():.2f} m")
    print(f"'calm' days: energy range {calm.E.min():.0f}-{calm.E.max():.0f} kJ, swell {calm.hs.min():.2f}-{calm.hs.max():.2f} m")
    print(f"share of 'calm' days with more energy than the median 'big' day of December ({r[(r.word=='big')&(r.month==12)].E.median():.0f} kJ): {100*(calm.E > r[(r.word=='big')&(r.month==12)].E.median()).mean():.0f}%")
    print(f"'calm' days with swell >= 1.0 m: {(calm.hs >= 1.0).sum()} of {len(calm)}; with >= 1.2 m: {(calm.hs >= 1.2).sum()}; with energy >= 343 kJ (the 11 Oct 'a little intense' day): {(calm.E >= 343).sum()}")
    print(f"'big' days with swell < 0.7 m: {(big.hs < 0.7).sum()} of {len(big)}; with energy < 100 kJ: {(big.E < 100).sum()}")
    print("\nTen largest days the rule would have called 'calm':")
    print(calm.sort_values("E", ascending=False).head(10).assign(date=lambda x: x.date.dt.strftime("%Y-%m-%d"))[["date", "E", "hs", "T", "q1", "q3"]].round(2).to_string(index=False))
    print("\nTen smallest days the rule would have called 'big':")
    print(big.sort_values("E").head(10).assign(date=lambda x: x.date.dt.strftime("%Y-%m-%d"))[["date", "E", "hs", "T", "q1", "q3"]].round(2).to_string(index=False))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
