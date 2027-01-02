"""Markdown tables for the report, straight from the model outputs (so no
number is retyped by hand).

  .venv/bin/python -I breaking/make_tables.py breaking/pins.json breaking/out audit/joined_days.csv > breaking/out/tables.md
"""
import json
import sys
from pathlib import Path

import pandas as pd

doc = json.load(open(sys.argv[1]))
out = Path(sys.argv[2])
pub = pd.read_csv(sys.argv[3])
pins = doc["pins"]
names = {p["key"]: p["name"].replace(" (the owner's pin)", "") for p in pins}


def sect(rs):
    return ", ".join(f"{a}–{b}°" for a, b in rs if b - a >= 3)


print("## T1 pins\n")
print("| Pin | Lat, lon [C] | Faces [C] | Open to swell from, land only [C] | …of which clear of reef/rock lines [E] | "
      "Beach slope, real [C] | Local factor [C] |")
print("|---|---|---|---|---|---|---|")
for p in pins:
    k = p["local_height_factor"]
    print(f"| {p['name']} | {p['lat']:.6f}, {p['lon']:.6f} | {p['shore_normal_deg']:.0f}° ± {max(p['shore_normal_pm_deg'], 1):.0f}° | "
          f"{sect(p['window_deg'])} | {sect(p['window_clear_of_reef_deg'])} | 1:{p['slope_one_in']} "
          f"(1:{round(1 / p['slope_table_frame'])} on the tide table) | {k['mid']:.2f} ({k['lo']:.2f}–{k['hi']:.2f}) |")

for exk, title in (("december", "Typical December day"), ("south_swell", "Typical April–June south-swell day"),
                   ("south_swell_strong", "Strong April–June south swell")):
    print(f"\n## T2 {title}\n")
    print("| Pin | Tide | Breaker height, ft | Breaks this far from the waterline, ft | Set waves break at, ft | "
          "Iribarren no. | Type | kJ at the beach |")
    print("|---|---|---|---|---|---|---|---|")
    for p in pins:
        for t in ("low", "mid", "high"):
            e = p["examples"][exk][t]
            print(f"| {names[p['key']] if t == 'low' else ''} | {t} ({e['tide_ft']:.1f} ft) | {e['breaker_height_ft']:.1f} "
                  f"({e['breaker_height_ft_range'][0]:.1f}–{e['breaker_height_ft_range'][1]:.1f}) | "
                  f"**{e['break_distance_ft']:.0f}** ({e['break_distance_ft_range'][0]:.0f}–{e['break_distance_ft_range'][1]:.0f}) | "
                  f"{e['set_wave_break_distance_ft']:.0f} | {e['iribarren']:.2f} | {e['plain_words']} ({e['breaker_type']}) | "
                  f"{e['kj_at_beach']:.0f} |")

print("\n## T3 calibration\n")
c = pd.read_csv(out / "calibration.csv")
print("| Pin | Scenes | Measured: share with ≥ 66 ft of surf | Measured 90th pct width, ft | Formulas alone: share / 90th pct, ft | "
      "Fitted local factor | After fitting: share / 90th pct, ft | Rank correlation | Agree on ≥ 66 ft or not |")
print("|---|---|---|---|---|---|---|---|---|")
for _, r in c.iterrows():
    f = 3.28084
    print(f"| {names[r.pin]} | {r.n} | {r.measured_share_ge20m:.0%} | {'< 66' if r.measured_p90_m <= 20 else round(r.measured_p90_m * f)} | "
          f"{r.uncalibrated_share_ge20m:.0%} / {r.uncalibrated_p90_m * f:.0f} | {r.k_mid:.2f} ({r.k_lo:.2f}–{r.k_hi:.2f}) | "
          f"{r.fitted_share_ge20m:.0%} / {'< 66' if r.fitted_p90_m <= 20 else round(r.fitted_p90_m * f)} | {r.rank_corr:.2f} | {r.agree_ge20m:.0%} |")

print("\n## T4 back-test summary, 5 Dec 2026 – 1 Jan 2027 (28 days, daylight 06:00–17:00)\n")
d = pd.read_csv(out / "backtest_days.csv")
lab = pd.read_csv(out / "backtest_day_labels.csv")
print("| Pin | Median breaker, ft (range of daily medians) | Break distance at the day's low tide, ft: median (range) | "
      "…at the day's high tide | Days big / normal / calm on the fixed scale | Daylight hours by type: rolls in / pitches / shore dump / under 1 ft |")
print("|---|---|---|---|---|---|")
for p in pins:
    g = d[d.pin == p["key"]]
    l = lab[lab.pin == p["key"]].label_fixed.value_counts()
    tot = g[["hours_rolls_in", "hours_pitches", "hours_shore_dump", "hours_ripples"]].sum()
    print(f"| {names[p['key']]} | {g.breaker_ft_median.median():.1f} ({g.breaker_ft_median.min():.1f}–{g.breaker_ft_median.max():.1f}) | "
          f"{g.dist_at_low_ft.median():.0f} ({g.dist_at_low_ft.min():.0f}–{g.dist_at_low_ft.max():.0f}) | "
          f"{g.dist_at_high_ft.median():.0f} ({g.dist_at_high_ft.min():.0f}–{g.dist_at_high_ft.max():.0f}) | "
          f"{l.get('big', 0)} / {l.get('normal', 0)} / {l.get('calm', 0)} | "
          f"{tot.hours_rolls_in} / {tot.hours_pitches} / {tot.hours_shore_dump} / {tot.hours_ripples} |")

print("\n## T5 day by day\n")
print("| Date | App said (as published) | Published kJ | Sámara town: kJ at beach · label · breaker ft · break ft at low→high tide | "
      "Carrillo east: kJ at beach · label · breaker ft · break ft at low→high tide |")
print("|---|---|---|---|---|")
pub["date"] = pub["date"].astype(str)
for date in sorted(lab.date.unique()):
    pr = pub[pub.date == date]
    word = pr.wave_word.iloc[0] if len(pr) else "–"
    ekj = f"{pr.energy_median_kj.iloc[0]:.0f}" if len(pr) else "–"
    cells = []
    for key in ("samara_town", "carrillo_east"):
        a = lab[(lab.pin == key) & (lab.date == date)].iloc[0]
        b = d[(d.pin == key) & (d.date == date)].iloc[0]

        def f(v):
            return "–" if pd.isna(v) else f"{v:.0f}"
        cells.append(f"{a.kj_beach_day:.1f} · {a.label_fixed} · {b.breaker_ft_median:.1f} · {f(b.dist_at_low_ft)}→{f(b.dist_at_high_ft)}")
    print(f"| {date[5:]} | {word} | {ekj} | {cells[0]} | {cells[1]} |")

print("\n## T6 fixed kJ scale\n")
s = json.load(open(out / "kj_scale.json"))
print("| Pin | kJ at the beach: calm below | median | big above | 90th pct | Median breaker, ft | Dec median kJ | May median kJ |")
print("|---|---|---|---|---|---|---|---|")
for p in pins:
    v = s["pins"][p["key"]]
    m = v["monthly_median_kj_beach"]
    print(f"| {names[p['key']]} | {v['kj_beach_q1']:.1f} | {v['kj_beach_median']:.1f} | {v['kj_beach_q3']:.1f} | {v['kj_beach_p90']:.1f} | "
          f"{v['breaker_ft_median']:.1f} | {m['12']:.1f} | {m['5']:.1f} |")
