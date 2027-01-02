# Sámara wave-energy review

Adversarial review of the wave numbers in SamaraConditions, written 1 January 2027 (Costa Rica time). Review only: no app code was changed. Scripts and data tables are in the repo under `analysis/wave-review/` on branch `claude/wave-energy-review`.

Every figure below is tagged:

- **[M] measured**: read straight from a named source (the app's published files, the Open-Meteo archive, OpenStreetMap, a Surf-Forecast page).
- **[C] computed**: worked out by a script in `analysis/wave-review/` from measured inputs.
- **[E] estimated**: my judgement, with the reasoning given. Not checked against the beach.

Nobody measured the surf at Sámara on any of these days. The only field evidence is the owner's report and one note from 11 October.

---

## 1. Verdict in plain English

**The app does not tell you how big the waves are. It tells you how each day compares with the other six days in the same forecast.** The top quarter of every week is called "big" and the bottom quarter "calm", whatever the actual size. December is the smallest-wave month of the year at Sámara, so since you arrived "big" has usually meant "the least small day of a small week".

Three things are wrong, in this order:

1. **The words are graded on a curve.** When I shrank every wave in the test week to ankle height (about 20 cm) and ran the app's own code, it still printed "Waves big" on the same two days. Since 5 December the app has said "big" on 10 of 28 mornings. Half of those days had swell under 0.8 m. Against a fixed year-round scale, only 5 would have been "big".
2. **The app never asks which direction the swell is coming from.** The forecast point is about 6 km out in open ocean and can be reached by swell from almost any seaward direction. The town beach can only be reached directly by swell from the south to south-west. From 22 to 25 December the app said "big" four days running while the swell it was measuring came from the west, which runs along the coast and can barely bend into the bay. The south-west swell on those days was 0.2 to 0.5 m. **This is my best single explanation of "the app said powerful and it was boring", and you can check it from memory** (section 7).
3. **The energy number exaggerates differences.** It grows with the square of the wave height times the square of the time between waves. A day shown as "twice the energy" has surf only about 30% taller. A small swell with a long gap between waves can outscore a taller, punchier one.

The rest matters less: the reef calculation is four guesses fed into a formula built for harbour breakwaters, the forecast point moved without anyone noticing, and the label for a day often changes as the day approaches.

**The same flaw also works the other way, and that direction matters for the kids.** In a big-swell week the app will still call the smallest day "calm" and still print calm windows. Replaying the app's rule over five years of model data, it would have called days with swell up to 1.4 m "calm" [C]. The bigger swell season (April to June) falls inside your stay.

**What I could not establish:** how much the reef and the bay actually take out of the waves. No free depth map resolves the bay, and nobody has measured the reef. Only your field notes can settle that.

---

## 2. What the app does today

1. Once an hour, GitHub asks Open-Meteo's marine forecast for two numbers per hour, swell height and swell period, at one point (`pipeline/src/samara/fetch.py:13`, `:40-43`). It does not ask for direction, the second swell, wind waves or total sea.
2. It turns each hour into "kJ": `E = ρ g² H² T² / (16π) / 1000` (`pipeline/src/samara/energy.py:17`).
3. It pools the hours from 6am to 9pm across the seven forecast days and takes the 25th and 75th percentiles of that pool (`pipeline/src/samara/build.py:265-288`). The live job recomputes these every run (`build.py:577`, `pinned_week=None`).
4. Each day gets a word: its own median below the week's 25th percentile is "calm", above the 75th is "big", otherwise "normal" (`build.py:96-101`, `:192`, `:227`). The phone prints it as "Tide · Calm at shore … · Waves big" (`ios/SamaraCore/Sources/SamaraCore/Conditions.swift:178`).
5. A reef formula multiplies the offshore energy by a fraction that depends on tide (`pipeline/src/samara/shore.py:26-60`). That is the blue fill on the Week → Sea chart. The "calm line" is the same formula at a 3 ft tide under the week's median swell (`shore.py:63-70`, `build.py:278`).

The app never uses the word "powerful". Its strongest claims are "Waves big", "no calm", and a tall blue fill on the Sea chart.

There is no Swift copy of the wave maths today: the phone only draws. Build 5 plans to port it to Swift (`BOARD.md`, NEXT BATCH). **Fix the method before porting it, or the same faults will exist in two languages.**

---

## 3. Findings, ranked by how much each inflates the reading

| # | Finding | How much it inflates | Confidence |
|---|---|---|---|
| 1 | Words are relative to the week | Unlimited: label is independent of size. 10 "big" days since arrival, 5 on a fixed scale [C] | High |
| 2 | Swell direction ignored | 3.4× to 6× on west-swell days (22–25 Dec) [C]; roughly neutral averaged over the month | High for the numbers, medium for the beach effect |
| 3 | H²T² form, one swell partition | "2× energy" is 1.3× surf height [C]; jumps 1.3× when the model swaps partitions [C] | High |
| 4 | Open-ocean model point; point moved; models disagree | About 1.4× between old and new point [E]; 0.6× to 3.1× between models [C] | Medium |
| 5 | Reef model unvalidated | Unknown sign. Passes 28–45% of offshore energy [C]; chart is mostly a tide curve | Low (no data to test it) |
| 6 | Label changes as the day approaches | Not inflation. 29–64% of days changed label [C] | High |
| 7 | Constant is 2× the textbook value | 2.0× on absolute kJ [C]; no effect on words | High |
| 8 | Errors that pull the other way | Mean period reads about 1.5× low [C]; second swell ignored | High |

### Finding 1. "Big" means "bigger than the rest of this week", not big

**Evidence.**

- The rule is `build.py:96-101`: compare the day's median with the week's own quartiles. The quartiles come from the same seven forecast days (`build.py:265-288`).
- **Scale test [C]** (`audit/label_scale_test.py`, which runs the unmodified pipeline on the repo's frozen November week with every swell height multiplied by k):

  | Every wave × | Week median swell | "Big" threshold (Q3) | Wave words, Wed → Tue |
  |---|---|---|---|
  | 0.25 | 0.20 m | 12 kJ | normal, calm, **big, big**, normal, normal, normal |
  | 0.5 | 0.41 m | 49 kJ | same |
  | 1 | 0.82 m | 197 kJ | same |
  | 2 | 1.64 m | 788 kJ | same |
  | 3 | 2.46 m | 1,773 kJ | same |

  The words are identical at every scale. At ×0.25 the app also prints "no calm" on three days of 20 cm waves. At ×3 it still calls Thursday "calm" and prints calm windows on four days.
- **What the family actually saw [C from 439 published files in git, `history/SUMMARY.md`]:** from 5 Dec to 1 Jan the morning file said big 10 days, normal 11, calm 7.

  | "Big" day | Day energy | That week's "big" line (Q3) | Daytime swell (median) | Period |
  |---|---|---|---|---|
  | 5 Dec | 165 kJ | 119 kJ | 0.93 m | 10.4 s |
  | 9 Dec | 149 kJ | 148 kJ | **0.63 m** | 12.6 s |
  | 10 Dec | 170 kJ | 159 kJ | **0.77 m** | 11.9 s |
  | 16 Dec | 269 kJ | 249 kJ | 0.92 m | 12.6 s |
  | 17 Dec | 263 kJ | 175 kJ | 0.93 m | 13.4 s |
  | 18 Dec | 194 kJ | 173 kJ | **0.77 m** | 13.0 s |
  | 22 Dec | 179 kJ | 176 kJ | **0.61 m** | 13.9 s |
  | 23 Dec | 201 kJ | 165 kJ | 0.80 m | 12.8 s |
  | 24 Dec | 176 kJ | 88 kJ | 0.80 m | 11.9 s |
  | 25 Dec | **85 kJ** | 68 kJ | **0.61 m** | 11.2 s |

- These are the words in the first file generated each day. Before the hourly refresh began on 18 December that file was often generated at midday or later. Taking the file live at 7am instead changes the word on 5 of the 28 days [C].
- The line for "big" moved between 68 and 249 kJ over those four weeks, and the line for "calm" between 35 and 142 kJ [C].
- **Christmas Day was "big" at 85 kJ. 11 December was "calm" at 95 kJ** [C]. Fifteen such inverted pairs exist since arrival.
- Every one of the 439 published files contained at least one "big" day [C]. A week with no big day is impossible under this rule.
- **December is the small season [C from the Open-Meteo archive 2022–2026, `om/SUMMARY.md`]:** the median December day sits at the 22nd percentile of all days in the year. Monthly median energy at this point is 70 kJ in December and 187 kJ in May.
- Replaying the rule over five years [C, `audit/relative_label_hindcast.py`]: a December "big" day has a median swell of 0.80 m. A May "calm" day also has a median swell of 0.80 m.
- **Your own earlier note:** on 11 October (1.12 m at 11.8 s, 343 kJ, high tide) you called the water "a little intense" for the 4- and 6-year-old (`tide-energy.md`, `reef-threshold.md` in `/workspace/family-environment/2026-11-11/`). Every "big" day since arrival had less energy than that day (85 to 269 kJ).
- Tonight's published file calls Tuesday 5 January "big" at 0.75 m and 130 kJ [M, `docs/conditions.json`]. Surf-Forecast rates every slot that day 1, 0, 1 out of 10 [M, fetched 20:34 on 1 Jan].

**Fix.** Grade against a fixed scale, not against the week. As a first step, use year-round thresholds from the five-year archive at this point: 71 kJ and 193 kJ are the 25th and 75th percentiles of daily medians [C]. Later, replace them with thresholds set from your field notes (section 7). If a "compared with this week" hint is still wanted, show it as a separate small arrow, never as the main word.

**Estimated effect [C, `audit/fix_effects.py`].** On the same published numbers, "big" days since arrival fall from 10 to 5 and "calm" days rise from 7 to 9. Six of the ten (5, 9, 10, 22, 24 and 25 December) stop being "big". One day the app called "normal" (14 December, 195 kJ) becomes "big".

The calm line (`shore.py:63-70`) and the "Low tide only" filter (`pipeline/src/samara/windows.py:127`) use the same week-relative numbers and need the same fix.

### Finding 2. The app ignores swell direction, and the forecast point sees much more ocean than the beach does

**Evidence.**

- The request asks only for `swell_wave_height,swell_wave_period` (`fetch.py:41`).
- **Geometry [C from the OpenStreetMap coastline, `geo/GEO.md`]:**
  - The forecast point now in use is at 9.8333 N, 85.5 W, 5.9 km from the town beach, in open water. Swell can reach it in a straight line from 97° to 291°, an arc of 195°.
  - The town stretch of beach can be reached in a straight line only from 149° to 227° (81°). Counting the reef patches visible in satellite imagery, 38° [E].
  - Bearings from 240° to 300° hit land within 60 to 510 m of the town beach.
- **The brief said the beach faces south-south-west. That is true of the bay mouth (201°) and of the beach as a whole (196°). The town stretch faces 159° to 175°, south-south-east to south** [C]. It is turned further away from west swell than assumed.
- `swell_wave_height` is one swell train, the tallest one, not all the swell [C]. Open-Meteo reports a second one separately. In December 2026 the tallest train came from west of 250° in 36% of daytime hours [C]. That is unusual: the figure was 5% to 24% in the four previous Decembers [C].
- **Christmas week [C, `audit/join_days.py`, `audit/fix_effects.py`].** On 22, 23, 24 and 25 December the swell the app measured came from 260° to 272° for every daytime hour:

  | Day | App said | App's swell | Its direction | Swell from the south-west that day | App energy ÷ energy that could point into the bay |
  |---|---|---|---|---|---|
  | 22 Dec | big, 179 kJ | 0.61 m | 272° | 0.33–0.43 m | 3.4× to 4.0× |
  | 23 Dec | big, 201 kJ | 0.80 m | 262° | 0.46 m | 3.5× |
  | 24 Dec | big, 176 kJ | 0.80 m | 261° | 0.43 m | 4.3× |
  | 25 Dec | big, 85 kJ | 0.61 m | 262° | 0.23 m | 6.0× |

  On 22 and 23 December a second model (NOAA's) gave 16 to 20 kJ for the same point where the app published 179 and 201 kJ [C, `om/SUMMARY.md` section d].
- The other six "big" days (5, 9, 10, 16, 17, 18 December) were south-west swells of 0.55 to 0.93 m [C]. Direction does not explain those. Finding 1 does.

**Honest limits.**

- "Cannot reach in a straight line" is not "cannot reach". Waves bend toward shallow water. An idealised calculation for swell arriving 80° off the beach's facing direction leaves about half the height, so about a fifth of the energy, and beyond about 90° there is no direct path [C, `geo/out/shoal.txt`]. West swell is 100° to 110° off the town beach. I estimate it delivers well under a fifth of its energy there [E].
- Averaged over the month, adding the second swell and removing out-of-window swell roughly cancel: in the archive, in-window energy from both trains is 0.72× to 0.97× of the single-train energy the app's method counts, depending on the window [C]. **Direction is not a steady bias. It makes the app badly wrong on particular days**, which matches "sometimes off by a fair bit".

**Fix.** Request `swell_wave_direction` and the three `secondary_swell_wave_*` fields. Count each swell train only by how well its direction points into the bay: full weight from about 160° to 215°, fading to zero by about 250° [E; fit the fade to field notes]. Add the two trains' contributions.

**Estimated effect [C].** With a fixed scale (Finding 1) plus a direction window, "big" days since arrival fall from 10 to 2 (window 149–227°) or 4 (149–242°). 22–25 December become "calm" either way. 16 and 17 December stay "big" in both.

### Finding 3. The energy number exaggerates differences and rewards long-period swell

**Evidence.**

- The formula is `energy.py:17`: energy in one wavelength of crest, proportional to H² × T².
- What a child on a boogie board feels is closer to breaking-wave height. On an open beach that grows as (H² × T)^0.4 [C, standard Komar–Gaughan relation, `audit/formula_audit.py`]. So the app's kJ grows like surf height to the power 2.5:

  | Change | App kJ | Open-beach breaker height |
  |---|---|---|
  | Same height, period 10 s → 14 s | ×1.96 | ×1.14 |
  | Same height, period 10 s → 18 s | ×3.24 | ×1.27 |
  | Height 0.6 → 0.85 m, same period | ×2.01 | ×1.32 |

- Real case [C]: 22 December scored 179 kJ ("big") with 0.61 m at 13.9 s. 6 December scored 108 kJ ("normal") with 0.84 m at 8.75 s. The shorter, smaller-scoring day had the taller wave.
- The model swaps which swell train is "the tallest" about once every four days [C]. At a swap the period jumps by a median 1.25 s and the energy by a median 1.29× (up to 1.8×), with no change in the sea [C].
- The underlying model is 3-hourly. The hourly values are straight-line fill-ins [C].

**Fix.** Show a height-like number instead of kJ, for example an "open-beach surf height" index built from in-window H and T with the 0.4 power, or at least H² × T (wave power). Sum the swell trains so a swap does not cause a jump.

**Estimated effect [E].** A day that now shows twice the kJ would show about 1.3× the index, so the spread of day-to-day values shrinks sharply. Long-period, small-height days stop ranking above taller short-period days.

### Finding 4. The forecast point is open ocean, it moved without notice, and models disagree

**Evidence.**

- **The point moved.** The saved response from 11 November resolved to 9.875 N, 85.54166 W [M, `data/snapshot-marine.json`]. Tonight the identical request resolves to 9.833336 N, 85.5 W [M, `data/probe/app_exact.json`]. All 24 hours published for 1 January match the new point exactly [C].
- The published file and the in-app Sources sheet still name the old point (`build.py:318-319`, `ios/SamaraConditions/SourcesSheet.swift:20`).
- The old point's coordinates are on land, 159 m inland [C]. That grid square was 49% land and contained both the beach and the reef. The new square is 11.5% land and its centre is 2.7 km from the nearest coast [C].
- The old point is no longer reachable, so the two cannot be compared directly. Two proxies both give about 1.4× more energy at the old point: the next square west reads 1.39× the current one [C], and the saved November forecast reads 1.39× today's archive for the same hours [C, mixes forecast error with the move]. Published heights ran mostly 1.1× to 1.2× the archive up to 25 December and 0.9× to 1.05× from 26 December, but 6–8 and 19–21 December were also near 1.0× [C]. That is too noisy to date the move.
- **Depth at the current point is 14 m to 34 m depending on the dataset** [M: GEBCO 14 m, SRTM15+ 17 m, GMRT 34 m]. The model square is about 9 km wide. It contains no reef, no Isla Chora and no bay.
- **Models disagree [C, 5 Dec–1 Jan daily means]:** against the model the app uses (Météo-France), NOAA's reads 0.6× to 0.8× the energy and Germany's reads 3.1×. Height alone ranges from 0.70× to 1.64×.
- Surf-Forecast's numbers for 1–7 January run opposite to the app's: correlation −0.84 over 20 time blocks [C, `ratings/stats.json`]. It shows 7 January as the week's strongest day (171–206 kJ). The app shows it as the weakest and calls it "calm" (40 kJ) [M].

**Fix.** Name the model in the request (`models=meteofrance_wave`) so a provider change cannot switch it silently. Store the resolved latitude and longitude from each response in `conditions.json` and flag a change. Fetch NOAA's model as well and show or average the two.

**Estimated effect [E].** Removes one silent step of about 1.4×. Averaging the two models would have pulled 22–23 December down by roughly 40% before any direction fix (archive values 94–102 kJ and 16–20 kJ) [C].

### Finding 5. The reef ("shore") model is unvalidated, and its chart mostly draws the tide

**Evidence.**

- Four guessed inputs: reef crest 1.0 ft, width 30 m, slope 1:3, gap leak 0.30 (`shore.py:17-20`; flagged as guesses in `docs/source/design-spec-v1.md:163-166`).
- The formula is a fit for rubble-mound harbour breakwaters (`design-spec-v1.md:168`). The reef here is a broken line about 2.3 km long, about 1 km off the beach, with an estimated 950 m central channel showing no breaking in satellite imagery [E, `geo/GEO.md`]. It is not a continuous wall.
- At high tide the result is just the formula's published upper limit, `0.93 − 0.006 × width ÷ height` (`shore.py:41`). That limit lets through less of a small wave than of a large one: 32% of the energy of a 0.4 m wave, 65% of a 1.0 m wave [C]. Physically a 0.4 m wave over 2.4 m of water crosses untouched. This is an artefact.
- There is no depth-limited breaking, no direction, no bending of waves across the bay, and no loss over the 1.6 km of shallow bay (`design-spec-v1.md:169` lists these as not modelled).
- A fixed 9% always gets through (`shore.py:54`), including on west-swell days.
- Since arrival the model passed 28% to 45% of offshore energy on a typical day, median 38% [C].
- Within one day the blue fill varies by a median 6.1× between low and high tide, while the offshore energy varies by 1.35× [C]. **The Sea chart is mostly a picture of the tide.** It shows a tall fill at every high tide whether or not there is swell.

**What I cannot say.** Whether 38% is too high or too low. No free depth map resolves the bay: one shows it as land, two show a spurious 100–200 m hole where the reef is [M]. The reef rose 0.45 to 0.7 m in the 2012 earthquake (`reef-threshold.md`, published sources), so older surf guides describe a different reef.

**Fix.** Do not present this as "energy at the shore" until field notes support it. Replace it with: in-window swell (Finding 2) × a simple tide factor fitted to your notes. Add a depth cap: a wave crossing the reef cannot be taller than about 0.55 to 0.78 × the water depth over the crest. Measure the crest height at a spring low (section 7).

**Estimated effect.** Unknown until calibrated [E].

### Finding 6. The label for a day changes as the day gets closer

- Since arrival, the word shown on the day differed from the word shown one day earlier on 29% of days, three days earlier on 32%, and five days earlier on 64% [C].
- Since the hourly refresh started on 18 December, the word changed during the day on 6 of 15 dates [C]. On 31 December it read "calm" from midnight to 5am, "big" from 6am to 6pm (day energy revised from 64 to 145 kJ), then "normal" [M from the published files].
- On 5 December, arrival day, the file live at midday was the previous day's, re-sent unchanged [C].

**Fix.** After the fixes above, most of this disappears because a fixed scale does not shift when the week's pool shifts. Also hold the day's word steady unless the underlying value moves by more than a set margin.

### Finding 7. The constant is twice the textbook value

The formula uses ρgH²/8, which is right for one regular wave of height H. Open-Meteo gives significant wave height, for which the energy is ρgHs²/16. The app's kJ are exactly 2.00× the textbook figure [C, `audit/formula_audit.py`]. This does not change any word or chart shape. It matters only if the kJ are compared with outside numbers or given fixed thresholds. The app's kJ were 0.6× Surf-Forecast's in October and 1.15× in January [C], so the two are not interchangeable.

**Fix.** Document it, or move to the height index in Finding 3 and drop kJ from the screen.

### Finding 8. Errors that pull the other way

The reading is not uniformly too high. Two choices make it too low on some days:

- **Mean period, not peak period.** Surf sites quote peak period, which is about 1.2× the mean [C: 1.22 and 1.16 in two models]. Squared, that makes the app's kJ read about 1.5× lower than a peak-period figure.
- **The second swell is dropped.** In 24% of daytime hours since arrival the second swell train carried more energy than the first [C]. On 20 December the app said "normal" at 0.66 m. The archive has two trains that day, 0.66 m from 216° and 0.51 m from 182°, both pointing into the bay: 0.83 m together [C].

So the app is sometimes too high by 3× to 6× and sometimes too low. The errors are large and day-specific, not a constant offset. A single correction factor will not fix it.

### Smaller points

- Hourly values are treated as hour-midpoint values, a 30-minute shift (`build.py:104-110`). Negligible.
- Tides are Puntarenas predictions, inside the Gulf of Nicoya. Timing and range at Sámara on the open coast may differ. Not checked [E].
- The Sea chart's fixed 210 kJ height clips 9.5% of offshore hours and no shore hours since arrival [C]. Fine for December, too low for May.
- The day median uses 6am to 9pm, which includes four dark hours (`build.py:192`).

---

## 4. Backtest: days where the formula says big and the evidence says small

**Since arrival, app versus model archive [C]:**

| Date | App said | App energy | Swell the app measured | From | South-west swell that day |
|---|---|---|---|---|---|
| 22 Dec | big | 179 kJ | 0.61 m at 13.9 s | 272° (west) | 0.33–0.43 m |
| 23 Dec | big | 201 kJ | 0.80 m at 12.8 s | 262° (west) | 0.46 m |
| 24 Dec | big | 176 kJ | 0.80 m at 11.9 s | 261° (west) | 0.43 m |
| 25 Dec | big | 85 kJ | 0.61 m at 11.2 s | 262° (west) | 0.23 m |
| 9 Dec | big | 149 kJ | 0.63 m at 12.6 s | 232° | 0.55 m or less |
| 12–15 Dec | normal | 129–195 kJ | 0.66–0.70 m at 12.3–13.5 s | 268–273° (west) | 0.37–0.47 m |

**This week, app versus Surf-Forecast [M, both fetched 1 Jan 2027, about 20:05 and 20:34]:**

| Date | App word and energy | Surf-Forecast rating (AM / PM / night, out of 10) | Surf-Forecast energy |
|---|---|---|---|
| Mon 4 Jan | normal, 117 kJ | 1 / 0 / 1 | 72 / 67 / 62 kJ |
| **Tue 5 Jan** | **big, 130 kJ** | **1 / 0 / 1** | 62 / 47 / 100 kJ |
| Thu 7 Jan | calm, 40 kJ | 2 / 0 / 2 | 196 / 171 / 206 kJ |

Surf-Forecast rates every Sámara slot from 1 to 7 January between 0 and 2. Its own legend reads "100 kJ: Just about surfable at many breaks" and "200-1000 kJ: Increasingly punchy waves" [M].

**October 11–17, 2026 (saved files, 53 three-hour slots) [C]:** here the app and Surf-Forecast mostly agree. The app's two "big" days (12 and 13 October, 536–573 kJ, swell 1.2–1.5 m) were Surf-Forecast's best-rated days (up to 4 out of 10). The disagreements were afternoon slots where Surf-Forecast marked wind or tide as marginal, for example 17 October from noon: app 606–648 kJ, Surf-Forecast 2 to 3 with a white star. The week-relative rule does less harm when the week contains genuinely large swell.

**Gaps in the backtest.**

- There are no Surf-Forecast ratings for December. The Internet Archive holds no captures of those pages [M]. I did not substitute anything.
- Surf-Forecast ratings are model output too, from open-water numbers. Its own page says breaking waves are often smaller at less exposed spots. It calls Sámara "exposed" while guidebooks call it reef-protected and calm. Agreement with it is not proof of anything at the beach.

---

## 5. What I could not establish

- **The real loss across the reef and bay.** Needs depth data that does not exist publicly, or your notes.
- **The reef crest height.** Still a guess at 1.0 ft.
- **When the forecast point moved.** Sometime between 11 November and 1 January.
- **Which wave model is closest to reality here.** They differ by up to 5× in energy and there is no buoy.
- **Whether west swell delivers a little or nothing to the town beach.** Geometry says little. Your memory of Christmas week is the test.

---

## 6. Recommended order of fixes

| Order | Change | Files | Effect on "big" days since arrival |
|---|---|---|---|
| 1 | Fixed year-round scale instead of week quartiles | `build.py:96-101`, `:265-288`; `shore.py:63-70`; `windows.py:127` | 10 → 5 [C] |
| 2 | Fetch direction and second swell; weight by direction into the bay | `fetch.py:41`; `build.py:352-397`; `energy.py` | 10 → 2 to 4 with fix 1 [C] |
| 3 | Show a height-like index, not kJ | `energy.py:17`; Sea chart labels | Shrinks spread; ends period-driven rankings [E] |
| 4 | Name the model, record the resolved point, add a second model | `fetch.py:37-47`; `build.py:318-319`; `SourcesSheet.swift:20` | Removes silent 1.4× steps [E] |
| 5 | Replace the reef formula with a tide factor fitted to field notes, plus a depth cap | `shore.py` | Unknown until calibrated |
| 6 | Hold the day's word steady | `build.py` | Fewer flips |

Fixes 1 and 2 are small and address most of the complaint. Do them before the Swift port. Until they ship, an honest interim wording would be "bigger than the rest of this week", not "big".

**Keep a floor for big days.** Whatever replaces the week rule must never call a day "calm" above an absolute level. Your 11 October note (343 kJ, "a little intense" for small children at high tide) is the only anchor so far.

---

## 7. Validation plan using the family's field notes

**First, a check you can do today from memory or photos.** This review predicts:

- **22–25 December were flat or nearly flat**, although the app said "big" all four days.
- **16–18 December and 5 December were the best wave days of the trip so far.**
- **12–15 December were small**, although the app showed 129 to 195 kJ.

If Christmas week had real waves at the town beach, my direction finding is wrong and the reef or the model is the larger problem. Photo timestamps would be enough to tell.

**Then, a log.** Each time someone is at the water, record:

| Field | How |
|---|---|
| Date and time | Automatic |
| Where on the beach | Town / middle / east end (they face different ways) |
| Wave height where the kids ride | Ankle / knee / waist / chest on an adult |
| Boogie-board fun | 1 (nothing to ride) to 5 (great) |
| Too much for the kids? | Yes / no |
| Where waves are breaking | Only at the shore / also out on the reef |
| Wind on the water | Glassy / light chop / choppy |
| Seconds between waves (optional) | Count ten waves, divide |
| One photo from the same spot | Optional |

Tide and the model values for that hour are filled in automatically.

**How much is needed.** About 25 to 30 entries spread over different swell sizes, directions and tides. Two a day for two to three weeks does it. Include flat days: they carry as much information as good days.

**How the notes decide things.**

1. For each entry, compute four candidates for that hour: the current kJ, the current word, the direction-weighted height index (fixes 2 and 3), and the Surf-Forecast rating.
2. Rank-correlate each with "fun" and with observed height. **The new index must beat the current kJ, and should reach a rank correlation of about 0.6 or better** [E, a reasonable bar for 30 noisy observations].
3. Hard rules: no entry logged as fun 1–2 may fall on a day the app calls "big", and no entry logged "too much for the kids" may fall in a window the app calls "calm".
4. Set the word thresholds from the notes: "big" starts where "too much" first appears, "calm" ends where height passes knee.
5. Fit the tide factor by comparing entries on the same day at different tides.
6. Use west-swell days to set how fast the direction weight fades.

**One measurement for the reef.** The bundled tide table shows daylight lows of −0.8 to −1.15 ft on 23–26 January, between about 9:10 and 11:30am [M, `data/tides-puntarenas-2026-2027.json`]. From the beach at those times, note whether the reef line shows dry rock, and at what clock time it first covers. That gives the crest height the model has been guessing.

**Build 5 already includes field notes.** The log above could be that feature.

---

## 8. Critique of the Playa Carrillo proposal

`/workspace/cr-conditions-app/carrillo/CARRILLO-RESEARCH.md` proposes `E_carrillo = Σ E_i × S(direction_i) × T(tide)` over the two swell trains, with a hand-drawn shelter curve S and T = 1.

**What it gets right.**

- It uses direction and both swell trains. That is the main thing Sámara is missing.
- It separates measured geometry from estimated factors and says its shelter values are guesses.
- It notices every request resolves to the same offshore point (9.833, −85.5).
- It flags the crocodile warning at the pin, 86 m from the Quebrada Bermúdez mouth.

**Problems, most serious first.**

1. **It inherits the week-relative scale.** It says to compute Carrillo's own week quartiles and calm line "the same way". That repeats Finding 1: Carrillo would also have a "big" day every week. Both beaches need one fixed scale, or the toggle will show "big" at Carrillo and "calm" at Sámara for reasons that have nothing to do with the water.
2. **Its swell statistics mix years with and without a second swell.** It says the secondary partition is "present in 26% of Dec–Apr hours" and carries 9.5% of swell energy. The archive only has a second swell from 13 April 2025 onward [M, `om/SUMMARY.md`]. The 26% is the share of the record that has the field at all, not a property of the sea. Where the field exists it is present in every hour, and it carried more energy than the primary in 24% of hours this December [C]. Its medians (95.8 kJ offshore, 25.3 kJ at the pin, ratio 0.24) are blended across the two regimes and should be recomputed on data from April 2025 on.
3. **The shelter curve is uncalibrated.** The window edges (198° and 242°) are measured. Every S value is a guess, including the 0.60 ceiling inside the open window. Nothing supports losing 40% of the energy of a swell with a clear line to the beach, and nothing supports keeping 15% to 22% of south swell behind a headland. The headline result ("similar to Sámara at mid tide, calmer at high tide") is a comparison of two sets of guesses.
4. **It compares against Sámara's shore fraction as if that were known.** The Sámara figures it quotes (0.09 / 0.21 / 0.54) come from the unvalidated breakwater formula in Finding 5.
5. **It keeps H²T² kJ.** Finding 3 applies unchanged.
6. **Its primary-swell picture may not hold in a given month.** It reports 69% of Dec–Apr hours with the primary from less than 198°, over five years. In December 2026 the primary came from west of 227° in 52% of daytime hours [C]. At the pin, whose window is 198–242°, that changes the answer completely. A model that works on the five-year average can still be wrong for weeks at a time.
7. **T = 1 is asserted, not shown.** The depth data it relies on returns positive elevations within 1 km of the Carrillo shore, so it cannot show there is no shallow bar. Published sources disagree on whether Carrillo's entrance reef matters. Tide should stay in the field log until notes say otherwise.
8. **The pin may not be where the family swims.** The pin's window is 198–242°. Mid-beach is 164–226°. Those are different beaches for a south swell. The document raises this as an open question. It should be answered before any curve is fitted.
9. **A sharp window edge will make the reading jump.** The model's swell directions are interpolated between 3-hourly steps and swap between trains. A curve that goes from 0.22 to 0.60 over 12° will flicker. Use a smooth curve and sum the trains before labelling.

**Recommendation.** Keep the structure (per-train energy × direction weight). Build Sámara and Carrillo on the same direction-aware, fixed-scale method, with one shelter curve each. Treat every shelter value as a starting guess. Log the same field notes at both beaches on the same days: the ratio between them is far easier to measure than either absolute.

---

## 9. How to reproduce

From the repo root, on branch `claude/wave-energy-review`:

```
# pipeline tests (unchanged; 8 pass)
python3 -m venv .venv && .venv/bin/pip install -r pipeline/requirements.txt
cd pipeline && PYTHONPATH=src ../.venv/bin/python -m pytest tests -q && cd ..

# formula and scale tests (use the unmodified pipeline)
PYTHONPATH=pipeline/src .venv/bin/python analysis/wave-review/audit/formula_audit.py
PYTHONPATH=pipeline/src .venv/bin/python analysis/wave-review/audit/label_scale_test.py

# what the app published, from git history
python3 analysis/wave-review/history/extract_published.py
python3 analysis/wave-review/history/summarize.py

# Open-Meteo archive (downloads about 47 MB, cached)
O=$PWD/analysis/wave-review/om; (cd /tmp && python3 -I $O/fetch_om.py $O/data && python3 -I $O/analyse_om.py $O/data $O $PWD/data/snapshot-marine.json)

# joins and fix estimates
python3 -I analysis/wave-review/audit/join_days.py analysis/wave-review
python3 -I analysis/wave-review/audit/fix_effects.py analysis/wave-review 149 227
python3 -I analysis/wave-review/audit/relative_label_hindcast.py analysis/wave-review
```

Geography and ratings scripts have their own re-run notes in `geo/GEO.md` and `ratings/SUMMARY.md`. Raw downloads are not committed.

**Sources read outside the repo (read-only):** `/workspace/family-wx/samara/` (October Surf-Forecast ratings and swell files), `/workspace/family-environment/2026-11-11/` (`tide-energy.md`, `reef-threshold.md`, `fixture-week-note.md`), `/workspace/cr-conditions-app/carrillo/`.

**External data:** Open-Meteo Marine API (CC BY 4.0); OpenStreetMap via Overpass (© OpenStreetMap contributors); GMRT, GEBCO 2020 and SRTM15+ depth grids; Surf-Forecast.com Playa Sámara pages (three requests); Internet Archive index (three requests).
