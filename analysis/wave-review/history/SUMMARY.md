# What the app told the family: wave labels from git history

Every figure below is *(computed from published snapshots)*. Regenerate with `python3 analysis/wave-review/history/extract_published.py && python3 analysis/wave-review/history/summarize.py` from the repo root.

"Morning-of" = the first live snapshot whose `generated_at` local date equals the day (from 2026-12-18 that is ~00:0x local; before that it was usually generated around midday, see caveat below).

## 1. Coverage

- Commits touching the published file: 441 (1 on `site/conditions.json`, rest on `docs/conditions.json`). Fixture (non-live) documents skipped: 2 (5ccc7ee, b0cd8b3). Parse failures: 0.
- Live snapshots: 439, generated 2026-11-12T10:53:29-06:00 to 2027-01-01T20:05:04-06:00; distinct generated_at: 431.
- Local dates with no snapshot generated: 2026-12-01, 2026-12-14. Snapshots/day: median 2 before 2026-12-18, 25 from 2026-12-18.
- Gaps > 26 h between consecutive generated_at: 11 (max 1 days 08:57:06).
- Feed failures: forecast ok=false in 8 snapshots, tides ok=false in 7; marine ok=false in 0. Every forecast-failure commit re-published the previous document unchanged (same generated_at) apart from feeds flags / imn.as_of: 8 pairs. marine.as_of always equals generated_at, so a stale re-publish still says marine ok=true with the old as_of.

| generated_at | first_commit | republished_commit |
|---|---|---|
| 2026-11-18T13:25:59-06:00 | 2026-11-18T13:26:06-06:00 | 2026-11-19T13:01:42-06:00 |
| 2026-11-30T18:07:41-06:00 | 2026-11-30T18:07:44-06:00 | 2026-12-02T02:01:40-06:00 |
| 2026-12-02T03:04:47-06:00 | 2026-12-02T03:04:49-06:00 | 2026-12-03T06:40:09-06:00 |
| 2026-12-04T13:44:24-06:00 | 2026-12-04T13:44:28-06:00 | 2026-12-05T12:48:23-06:00 |
| 2026-12-20T09:07:29-06:00 | 2026-12-20T09:07:34-06:00 | 2026-12-20T09:42:55-06:00 |
| 2026-12-21T11:08:44-06:00 | 2026-12-21T11:08:47-06:00 | 2026-12-21T12:05:54-06:00 |
| 2026-12-21T15:04:52-06:00 | 2026-12-21T15:04:55-06:00 | 2026-12-21T16:07:11-06:00 |
| 2026-12-30T09:02:32-06:00 | 2026-12-30T09:02:34-06:00 | 2026-12-30T10:07:34-06:00 |

- hours[] copy check: 0 cases of two dates sharing identical hours[] inside one snapshot; identical hours[] for a date persist across consecutive snapshots for at most 12.0 h (model-cycle cadence, not copying).

- Label check: 31 of 3073 snapshot-day rows disagree with wave_word(energy_median_kj, q1, q3) recomputed from the published numbers; of those, 31 are exact ties at the 0.1 kJ published rounding (the day median equals a quartile), i.e. rounding artefacts, not a logic bug.

## 2. Labels on the morning-of file, 2026-12-05 to 2027-01-01 (28 days)

- big 10, normal 11, calm 7. Days with no same-day snapshot (stale source): 2026-12-14.
- Using instead the file actually live by commit time at 07:00 local: big 9, normal 13, calm 6; differs from morning-of label on 5 days.

Every "big" day (morning-of):

| date | energy_median_kj | q1 | q3 | swell_median_0617 | period_median_0617 | eoff_median_0617 | eshore_median_0617 | calm_minutes |
|---|---|---|---|---|---|---|---|---|
| 2026-12-05 | 165.40 | 56.10 | 118.50 | 0.93 | 10.40 | 183.65 | 52.16 | 0.00 |
| 2026-12-09 | 148.70 | 90.00 | 147.60 | 0.63 | 12.60 | 131.15 | 51.63 | 280.00 |
| 2026-12-10 | 169.80 | 113.70 | 158.80 | 0.77 | 11.93 | 164.70 | 54.81 | 270.00 |
| 2026-12-16 | 269.40 | 89.50 | 249.20 | 0.92 | 12.57 | 265.15 | 76.72 | 110.00 |
| 2026-12-17 | 263.20 | 97.10 | 175.20 | 0.93 | 13.35 | 294.70 | 81.03 | 55.00 |
| 2026-12-18 | 194.40 | 81.90 | 173.10 | 0.77 | 13.00 | 193.00 | 72.36 | 170.00 |
| 2026-12-22 | 178.50 | 35.10 | 175.50 | 0.61 | 13.88 | 156.85 | 70.84 | 160.00 |
| 2026-12-23 | 200.60 | 36.00 | 165.20 | 0.80 | 12.78 | 201.40 | 72.23 | 0.00 |
| 2026-12-24 | 176.40 | 40.20 | 88.30 | 0.80 | 11.90 | 177.90 | 56.37 | 0.00 |
| 2026-12-25 | 84.90 | 45.00 | 67.80 | 0.61 | 11.18 | 89.95 | 28.32 | 265.00 |

- "big" days with 06-17 median swell_m < 0.8 m: 5 of 10 (2026-12-09, 2026-12-10, 2026-12-18, 2026-12-22, 2026-12-25).
- Range of 06-17 median swell on big days: 0.61-0.93 m; on normal days 0.48-0.84 m; on calm days 0.52-0.64 m.

## 3. Week quartiles across morning-of snapshots (since arrival)

| index | q1 | week_median | q3 | calm_threshold_kj |
|---|---|---|---|---|
| min | 35.1 | 53.7 | 67.7 | 14.1 |
| median | 63.8 | 91.4 | 147.2 | 22.7 |
| max | 142.0 | 177.8 | 249.2 | 36.3 |

- Smallest q3 (smallest energy that was enough to be "big"): 67.7 kJ on the 2026-12-29 file.
- Largest q1 (largest energy still called "calm"): 142.0 kJ on the 2026-12-12 file.
- Over all 397 live snapshots since arrival: q3 64.0-249.2, q1 30.3-142.0 kJ.
- Inverted pairs (A labelled big with LOWER energy_median_kj than B labelled normal/calm, morning-of labels since arrival): 15 pairs out of 180; 7 of 10 big days are involved; 1 involve a calm day B.

Worst 12 pairs:

| big_date | big_kj | other_date | other_word | other_kj | diff_kj |
|---|---|---|---|---|---|
| 2026-12-25 | 84.9 | 2026-12-14 | normal | 195.3 | 110.4 |
| 2026-12-25 | 84.9 | 2026-12-12 | normal | 157.5 | 72.6 |
| 2026-12-25 | 84.9 | 2026-12-13 | normal | 142.1 | 57.2 |
| 2026-12-09 | 148.7 | 2026-12-14 | normal | 195.3 | 46.6 |
| 2026-12-25 | 84.9 | 2026-12-15 | normal | 129.3 | 44.4 |
| 2026-12-25 | 84.9 | 2026-12-19 | normal | 118.4 | 33.5 |
| 2026-12-05 | 165.4 | 2026-12-14 | normal | 195.3 | 29.9 |
| 2026-12-10 | 169.8 | 2026-12-14 | normal | 195.3 | 25.5 |
| 2026-12-25 | 84.9 | 2026-12-06 | normal | 107.8 | 22.9 |
| 2026-12-24 | 176.4 | 2026-12-14 | normal | 195.3 | 18.9 |
| 2026-12-22 | 178.5 | 2026-12-14 | normal | 195.3 | 16.8 |
| 2026-12-25 | 84.9 | 2026-12-11 | calm | 94.8 | 9.9 |

- Weakest big day: 2026-12-25 at 84.9 kJ; strongest non-big day: 2026-12-14 (normal) at 195.3 kJ.

## 4. How often a "big" day appears in the 7-day strip

- Morning-of snapshots since arrival with >= 1 big day: 100.0% (28/28). All live snapshots: 100.0% (439/439).

| big_days_in_strip | morning_of_since_arrival | all_live |
|---|---|---|
| 1 | 8 | 161 |
| 2 | 20 | 277 |
| 3 | 0 | 1 |

- Same for calm: morning-of snapshots with >= 1 calm day: 100.0%.

## 5. Label flip-flop

- Dates covered by >= 1 live snapshot: 51 in as_seen (plus later forecast-only dates in snapshot_days). Distinct wave_words per date across all snapshots that included it: 1 words: 5 dates, 2 words: 33 dates, 3 words: 13 dates.
- All 57 forecast dates in any snapshot: 1 words: 8, 2 words: 35, 3 words: 14.

Label k days ahead (morning-of file of date-k) vs morning-of label:

| lead_days | n_all | pct_differs_all | n_since_arrival | pct_differs_since_arrival |
|---|---|---|---|---|
| 1 | 50 | 26.0 | 28 | 28.6 |
| 2 | 49 | 36.7 | 28 | 39.3 |
| 3 | 48 | 37.5 | 28 | 32.1 |
| 4 | 47 | 51.1 | 28 | 46.4 |
| 5 | 46 | 67.4 | 28 | 64.3 |
| 6 | 43 | 69.8 | 26 | 57.7 |

- Since arrival: called big 3 days ahead but not big on the day: 1 (2027-01-01->normal).

- Same-day churn (hourly era, lead-0 snapshots only, 15 dates from 2026-12-18): label changed during the day itself on 6 dates: 2026-12-19 normal:19|big:6; 2026-12-21 normal:21|calm:6; 2026-12-22 normal:19|big:5; 2026-12-26 normal:20|big:5; 2026-12-27 normal:20|calm:5; 2026-12-31 big:14|calm:6|normal:5.

## 6. Shore / offshore energy ratio (06-17 medians, morning-of, since arrival)

- min 0.275, median 0.377, max 0.452 (n=28). Across every snapshot x day: min 0.113, median 0.379, max 0.473.

## 7. Published hourly energy vs the 210 kJ Week Sea chart height (06-17 local, morning-of hours, since arrival)

- Hours: 336. Offshore > 210 kJ: 9.5% (32); shore > 210 kJ: 0.0%.

| series | p5 | p25 | p50 | p75 | p95 | max |
|---|---|---|---|---|---|---|
| energy_offshore_kj | 38.38 | 61.90 | 111.40 | 172.88 | 261.60 | 317.50 |
| energy_shore_kj | 4.66 | 15.52 | 27.56 | 64.37 | 114.32 | 197.84 |
| swell_m | 0.52 | 0.58 | 0.66 | 0.78 | 0.93 | 0.98 |
| swell_period_s | 7.80 | 9.00 | 11.35 | 12.60 | 13.75 | 15.10 |

- Shore energy max as % of 210: 94%; shore p50 as % of 210: 13%.

## Caveats

- Before 2026-12-18 the job ran ~1-3x/day, usually generating around midday local, so the "morning-of" file for those dates was often not yet published at breakfast; section 2 gives the 07:00-by-commit-time alternative (as_seen.csv columns *_live_0700). Pages deploy lag after commit is not modelled.
- Labels use the 06-21 median (build.py); swell/energy columns here are 06-17 as requested, so they can disagree slightly with energy_median_kj.
