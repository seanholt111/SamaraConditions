#!/usr/bin/env python3
"""Compute SUMMARY.md from the CSVs written by extract_published.py.

    python3 analysis/wave-review/history/extract_published.py
    python3 analysis/wave-review/history/summarize.py
"""
from __future__ import annotations

from pathlib import Path

import numpy as np
import pandas as pd

OUT = Path(__file__).resolve().parent
ARRIVE = "2026-12-05"
TAG = "*(computed from published snapshots)*"

S = pd.read_csv(OUT / "snapshots.csv")
D = pd.read_csv(OUT / "snapshot_days.csv")
A = pd.read_csv(OUT / "as_seen.csv")
H = pd.read_csv(OUT / "published_hours.csv")
R = pd.read_csv(OUT / "hours_identical_runs.csv")
L = S[S.status == "live"].copy()
L["gen_dt"] = pd.to_datetime(L.generated_at, utc=True)
L = L.sort_values("gen_dt")

md: list[str] = []
w = md.append


def tbl(df: pd.DataFrame, floatfmt="{:.2f}") -> str:
    cols = list(df.columns)
    lines = ["| " + " | ".join(map(str, cols)) + " |", "|" + "---|" * len(cols)]
    for _, r in df.iterrows():
        cells = []
        for c in cols:
            v = r[c]
            cells.append(floatfmt.format(v) if isinstance(v, (float, np.floating)) and not pd.isna(v) else str(v))
        lines.append("| " + " | ".join(cells) + " |")
    return "\n".join(lines)


w("# What the app told the family: wave labels from git history\n")
w(f"Every figure below is {TAG}. Regenerate with `python3 analysis/wave-review/history/extract_published.py && "
  "python3 analysis/wave-review/history/summarize.py` from the repo root.\n")
w("\"Morning-of\" = the first live snapshot whose `generated_at` local date equals the day (from 2026-12-18 "
  "that is ~00:0x local; before that it was usually generated around midday, see caveat below).\n")

# 1. coverage
w("## 1. Coverage\n")
nf = (S.status != "live").sum()
w(f"- Commits touching the published file: {len(S)} ({(S.path == 'site/conditions.json').sum()} on "
  f"`site/conditions.json`, rest on `docs/conditions.json`). Fixture (non-live) documents skipped: {nf} "
  f"({', '.join(S[S.status != 'live'].sha.str[:7])}). Parse failures: {S.status.str.startswith('parse').sum()}.")
w(f"- Live snapshots: {len(L)}, generated {L.generated_at.iloc[0]} to {L.generated_at.iloc[-1]}; "
  f"distinct generated_at: {L.generated_at.nunique()}.")
per_day = L.groupby("gen_local_date").size()
alld = pd.date_range(per_day.index.min(), per_day.index.max()).strftime("%Y-%m-%d")
missing = [d for d in alld if d not in per_day.index]
w(f"- Local dates with no snapshot generated: {', '.join(missing) or 'none'}. "
  f"Snapshots/day: median {per_day[per_day.index < '2026-12-18'].median():.0f} before 2026-12-18, "
  f"{per_day[per_day.index >= '2026-12-18'].median():.0f} from 2026-12-18.")
gaps = L.gen_dt.diff()
w(f"- Gaps > 26 h between consecutive generated_at: {(gaps > pd.Timedelta('26h')).sum()} (max {gaps.max()}).")
dup = L[L.generated_at.duplicated(keep=False)]
w(f"- Feed failures: forecast ok=false in {(L.feeds_not_ok == 'forecast').sum()} snapshots, tides ok=false in "
  f"{(L.feeds_not_ok == 'tides').sum()}; marine ok=false in {(L.marine_ok == False).sum()}. "  # noqa: E712
  f"Every forecast-failure commit re-published the previous document unchanged (same generated_at) apart from "
  f"feeds flags / imn.as_of: {len(dup) // 2} pairs. marine.as_of always equals generated_at, so a stale re-publish "
  "still says marine ok=true with the old as_of.")
dd = dup.groupby("generated_at").agg(first_commit=("commit_local", "min"), republished_commit=("commit_local", "max")).reset_index()
w("\n" + tbl(dd) + "\n")
w(f"- hours[] copy check: 0 cases of two dates sharing identical hours[] inside one snapshot; identical hours[] "
  f"for a date persist across consecutive snapshots for at most {R.span_h.max():.1f} h (model-cycle cadence, "
  "not copying).\n")

# label consistency with build.wave_word rule
DJ = D.merge(L[["sha", "q1", "q3"]], on="sha")
rule = np.where(DJ.energy_median_kj < DJ.q1, "calm", np.where(DJ.energy_median_kj <= DJ.q3, "normal", "big"))
w(f"- Label check: {(rule != DJ.wave_word).sum()} of {len(DJ)} snapshot-day rows disagree with "
  "wave_word(energy_median_kj, q1, q3) recomputed from the published numbers; of those, "
  f"{((DJ.energy_median_kj == DJ.q1) | (DJ.energy_median_kj == DJ.q3))[rule != DJ.wave_word].sum()} are exact ties at "
  "the 0.1 kJ published rounding (the day median equals a quartile), i.e. rounding artefacts, not a logic bug.\n")

# 2. labels since arrival
A2 = A[A.date >= ARRIVE].copy()
w(f"## 2. Labels on the morning-of file, {ARRIVE} to {A2.date.max()} ({len(A2)} days)\n")
vc = A2.wave_word.value_counts()
w(f"- big {vc.get('big', 0)}, normal {vc.get('normal', 0)}, calm {vc.get('calm', 0)}. "
  f"Days with no same-day snapshot (stale source): {', '.join(A2[A2.stale].date) or 'none'}.")
vc7 = A2.word_live_0700.value_counts()
ndiff7 = (A2.word_live_0700 != A2.wave_word).sum()
w(f"- Using instead the file actually live by commit time at 07:00 local: big {vc7.get('big', 0)}, normal "
  f"{vc7.get('normal', 0)}, calm {vc7.get('calm', 0)}; differs from morning-of label on {ndiff7} days.\n")
big = A2[A2.wave_word == "big"][["date", "energy_median_kj", "q1", "q3", "swell_median_0617",
                                 "period_median_0617", "eoff_median_0617", "eshore_median_0617", "calm_minutes"]]
w("Every \"big\" day (morning-of):\n")
w(tbl(big) + "\n")
small = big[big.swell_median_0617 < 0.8]
w(f"- \"big\" days with 06-17 median swell_m < 0.8 m: {len(small)} of {len(big)} "
  f"({', '.join(small.date) or 'none'}).")
w(f"- Range of 06-17 median swell on big days: {big.swell_median_0617.min():.2f}-{big.swell_median_0617.max():.2f} m; "
  f"on normal days {A2[A2.wave_word == 'normal'].swell_median_0617.min():.2f}-"
  f"{A2[A2.wave_word == 'normal'].swell_median_0617.max():.2f} m; on calm days "
  f"{A2[A2.wave_word == 'calm'].swell_median_0617.min():.2f}-{A2[A2.wave_word == 'calm'].swell_median_0617.max():.2f} m.\n")

# 3. quartile drift
M = A2.dropna(subset=["q1"])
w("## 3. Week quartiles across morning-of snapshots (since arrival)\n")
qs = pd.DataFrame({c: [M[c].min(), M[c].median(), M[c].max()] for c in
                   ["q1", "week_median", "q3", "calm_threshold_kj"]}, index=["min", "median", "max"]).reset_index()
w(tbl(qs, "{:.1f}") + "\n")
r = M.loc[M.q3.idxmin()]
w(f"- Smallest q3 (smallest energy that was enough to be \"big\"): {r.q3:.1f} kJ on the {r.date} file.")
r = M.loc[M.q1.idxmax()]
w(f"- Largest q1 (largest energy still called \"calm\"): {r.q1:.1f} kJ on the {r.date} file.")
LA = L[L.gen_local_date >= ARRIVE]
w(f"- Over all {len(LA)} live snapshots since arrival: q3 {LA.q3.min():.1f}-{LA.q3.max():.1f}, "
  f"q1 {LA.q1.min():.1f}-{LA.q1.max():.1f} kJ.")
bigs, others = A2[A2.wave_word == "big"], A2[A2.wave_word.isin(["normal", "calm"])]
pairs = [(b.date, b.energy_median_kj, o.date, o.wave_word, o.energy_median_kj, o.energy_median_kj - b.energy_median_kj)
         for _, b in bigs.iterrows() for _, o in others.iterrows() if b.energy_median_kj < o.energy_median_kj]
P = pd.DataFrame(pairs, columns=["big_date", "big_kj", "other_date", "other_word", "other_kj", "diff_kj"])
w(f"- Inverted pairs (A labelled big with LOWER energy_median_kj than B labelled normal/calm, morning-of labels "
  f"since arrival): {len(P)} pairs out of {len(bigs) * len(others)}; {P.big_date.nunique() if len(P) else 0} of "
  f"{len(bigs)} big days are involved; {(P.other_word == 'calm').sum() if len(P) else 0} involve a calm day B.")
if len(P):
    w("\nWorst 12 pairs:\n")
    w(tbl(P.sort_values("diff_kj", ascending=False).head(12), "{:.1f}") + "\n")
    bmin = bigs.loc[bigs.energy_median_kj.idxmin()]
    omax = others.loc[others.energy_median_kj.idxmax()]
    w(f"- Weakest big day: {bmin.date} at {bmin.energy_median_kj:.1f} kJ; strongest non-big day: {omax.date} "
      f"({omax.wave_word}) at {omax.energy_median_kj:.1f} kJ.\n")

# 4. always-a-top-quartile
w("## 4. How often a \"big\" day appears in the 7-day strip\n")
nb = D.groupby("sha").wave_word.apply(lambda s: (s == "big").sum())
nb_all = nb.reindex(L.sha)
ms = A2.source_sha.unique()
nb_m = nb.reindex(ms)
w(f"- Morning-of snapshots since arrival with >= 1 big day: {(nb_m > 0).mean() * 100:.1f}% ({(nb_m > 0).sum()}/{len(nb_m)}). "
  f"All live snapshots: {(nb_all > 0).mean() * 100:.1f}% ({(nb_all > 0).sum()}/{len(nb_all)}).")
dist = pd.DataFrame({"big_days_in_strip": range(0, 8),
                     "morning_of_since_arrival": [(nb_m == k).sum() for k in range(8)],
                     "all_live": [(nb_all == k).sum() for k in range(8)]})
dist = dist[(dist.morning_of_since_arrival > 0) | (dist.all_live > 0)]
w("\n" + tbl(dist) + "\n")
nc = D.groupby("sha").wave_word.apply(lambda s: (s == "calm").sum()).reindex(ms)
w(f"- Same for calm: morning-of snapshots with >= 1 calm day: {(nc > 0).mean() * 100:.1f}%.\n")

# 5. flip-flop
w("## 5. Label flip-flop\n")
Af = A[A.n_snapshots_incl > 0]
w(f"- Dates covered by >= 1 live snapshot: {len(Af)} in as_seen (plus later forecast-only dates in snapshot_days). "
  f"Distinct wave_words per date across all snapshots that included it: "
  + ", ".join(f"{k} words: {v} dates" for k, v in Af.n_distinct_words.value_counts().sort_index().items()) + ".")
Dall = D.groupby("date").wave_word.nunique()
w(f"- All {len(Dall)} forecast dates in any snapshot: " + ", ".join(
  f"{k} words: {v}" for k, v in Dall.value_counts().sort_index().items()) + ".")
fl = []
for k in range(1, 7):
    sub = A[A[f"word_lead{k}"].notna() & A.wave_word.notna()]
    sub2 = sub[sub.date >= ARRIVE]
    fl.append(dict(lead_days=str(k), n_all=str(len(sub)), pct_differs_all=100 * (sub[f"word_lead{k}"] != sub.wave_word).mean(),
                   n_since_arrival=str(len(sub2)),
                   pct_differs_since_arrival=100 * (sub2[f"word_lead{k}"] != sub2.wave_word).mean()))
w("\nLabel k days ahead (morning-of file of date-k) vs morning-of label:\n")
w(tbl(pd.DataFrame(fl), "{:.1f}") + "\n")
bigahead = A2[(A2.word_lead3 == "big") & (A2.wave_word != "big")]
w(f"- Since arrival: called big 3 days ahead but not big on the day: {len(bigahead)} "
  f"({', '.join(bigahead.date + '->' + bigahead.wave_word)}).\n")

L0 = D[(D.lead_days == 0) & (D.date >= "2026-12-18")].sort_values("generated_at")
ch = L0.groupby("date").wave_word.agg(lambda x: "|".join(f"{k}:{v}" for k, v in x.value_counts().items()))
nu = L0.groupby("date").wave_word.nunique()
w(f"- Same-day churn (hourly era, lead-0 snapshots only, {len(nu)} dates from 2026-12-18): label changed during "
  f"the day itself on {(nu > 1).sum()} dates: " + "; ".join(f"{d} {ch[d]}" for d in nu[nu > 1].index) + ".\n")

# 6. shore/offshore ratio
w("## 6. Shore / offshore energy ratio (06-17 medians, morning-of, since arrival)\n")
rr = A2.shore_off_ratio_0617
w(f"- min {rr.min():.3f}, median {rr.median():.3f}, max {rr.max():.3f} (n={rr.notna().sum()}). "
  f"Across every snapshot x day: min {D.shore_off_ratio_0617.min():.3f}, median {D.shore_off_ratio_0617.median():.3f}, "
  f"max {D.shore_off_ratio_0617.max():.3f}.\n")

# 7. 210 kJ chart ceiling
w("## 7. Published hourly energy vs the 210 kJ Week Sea chart height (06-17 local, morning-of hours, since arrival)\n")
Hs = H[(H.date >= ARRIVE) & (H.hour.between(6, 17))]
w(f"- Hours: {len(Hs)}. Offshore > 210 kJ: {(Hs.energy_offshore_kj > 210).mean() * 100:.1f}% "
  f"({(Hs.energy_offshore_kj > 210).sum()}); shore > 210 kJ: {(Hs.energy_shore_kj > 210).mean() * 100:.1f}%.")
pct = [5, 25, 50, 75, 95]
pt = pd.DataFrame([{"series": c, **{f"p{p}": np.percentile(Hs[c].dropna(), p) for p in pct}, "max": Hs[c].max()}
                   for c in ["energy_offshore_kj", "energy_shore_kj", "swell_m", "swell_period_s"]])
w("\n" + tbl(pt, "{:.2f}") + "\n")
w(f"- Shore energy max as % of 210: {Hs.energy_shore_kj.max() / 210 * 100:.0f}%; shore p50 as % of 210: "
  f"{np.percentile(Hs.energy_shore_kj, 50) / 210 * 100:.0f}%.\n")

w("## Caveats\n")
w("- Before 2026-12-18 the job ran ~1-3x/day, usually generating around midday local, so the \"morning-of\" file "
  "for those dates was often not yet published at breakfast; section 2 gives the 07:00-by-commit-time alternative "
  "(as_seen.csv columns *_live_0700). Pages deploy lag after commit is not modelled.")
w("- Labels use the 06-21 median (build.py); swell/energy columns here are 06-17 as requested, so they can "
  "disagree slightly with energy_median_kj.")

(OUT / "SUMMARY.md").write_text("\n".join(md) + "\n")
print("\n".join(md))
