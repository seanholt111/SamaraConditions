# Where the waves break, and how to get the sea floor — Sámara and Carrillo

Follow-up to `REVIEW.md`. Written 1 January 2027 (Costa Rica time). Analysis only: nothing in the app, the pipeline or `docs/conditions.json` was changed.

**How to read the tags.** Every figure carries one of three tags, as in `REVIEW.md`:

- **[M] measured** — read directly from a dataset or a published source, which is named.
- **[C] computed** — arithmetic on measured inputs by a script in `analysis/wave-review/`, which is named.
- **[E] estimated** — a judgement, a fitted number, or a formula applied outside the conditions it was tested in. Every [E] has a range.

**Two kinds of feet.** Tide heights are quoted as the app shows them, in feet on the Puntarenas tide table ("table feet"). Wave heights, water depths and distances are real feet. Section 4 explains why those are not the same thing at this coast.

**The break distances in this document are model estimates, not measurements.** The one measured check available — how far whitewater reaches in 137 satellite images — was used to tune the model, and it only resolves distances of 66 ft or more. Section 10.2 lists what the owner can measure on the beach in ten minutes to confirm or correct them.

---

## 1. The short version

1. **kJ stays the headline.** Fix 3 of the review ("show a height-like index instead") is withdrawn. Section 2 gives a corrected kJ: every swell train counted, weighted by the share of it that points into the beach's open window, capped where it has to cross the reef, and scaled by a per-pin factor fitted to satellite images. It is read against a fixed year-round scale. On that basis the 28 days since arrival at Sámara town come out 0 big / 7 normal / 21 calm [C], against 10 / 11 / 7 as published [M].
2. **Break distance, typical December day [E]:**
   - Sámara town: waves of about 1.1–1.7 ft break about **80–110 ft** from the waterline (plausible range 50–200 ft) and roll in (spilling) at every tide.
   - Carrillo east (the owner's pin): waves of about 2.1–2.5 ft break about **80–95 ft** out (range 50–160 ft) and pitch (plunging).
   - Sámara south end and Carrillo west end: small waves, about 1.1–1.6 ft, breaking only **40–50 ft** out (range 20–100 ft). That is shore dump, or the edge of it.
3. **Why Sámara rolls and Carrillo dumps [C].** The beach at Sámara town rises 1 ft in every 65 ft. Carrillo rises 1 ft in every 37–40 ft, and Sámara's south end 1 ft in every 34 ft. On the flatter beach the same wave breaks farther out and crumbles; on the steeper one it breaks closer in and throws.
4. **The tide here is smaller than the app's table says [C].** Satellite laser heights of the sea surface on 19 days put the real tide at 0.76 of the Puntarenas prediction; a tide model gives 0.82. A table reading of 8.3 ft is about 6.5 ft of real water above local low tide.
5. **Sea-floor data.** No chart or public depth grid resolves either bay. The real depths found are satellite laser points and anchored boats' echo-sounder logs: 2–7 m (6–23 ft) below low water, mostly 150–700 m (500–2,300 ft) from shore. None is in the surf zone at any pin, and none is within 1.1 km of the Sámara town pin [C]. The zone that matters for break distance is the part of the beach the tide covers and uncovers, and that was measured here from 137 satellite images. The cheapest way to improve it is a family survey at the spring low tides of 23–26 January (section 10).
6. **Six pins** are fixed in section 3 and in `pins.json`. One needs the owner's eye: "Campo Ferial" is not on OpenStreetMap, so the Sámara north pin was placed by reading the satellite image.

![Map of the six pins and their swell windows](breaking/figures/pins-map.png)

---

## 2. kJ stays — how to compute it so it matches the beach

the owner's decision: wave energy in kJ remains the headline number. Break distance and breaker height may be shown beside it, never instead of it.

### 2.1 What is wrong with the number today (from `REVIEW.md`)

- It uses only the tallest swell train. The second train is dropped.
- It ignores direction. A swell from the west counts the same as one from the south, although the west swell cannot see the beach.
- It is taken at an open-ocean grid point 5.9 km offshore [C] and never reduced for the reef or the bay.
- It is labelled against the current week, so a flat week still produces "big" days.

### 2.2 The corrected number, step by step

For each hour and each pin:

1. **Take every train.** Primary swell, secondary swell and wind sea from Open-Meteo, each with height H, period T and direction.
2. **Keep the app's formula and constant.** E = ρ g² H² T² / (16π) / 1000, the same line as `pipeline/src/samara/energy.py:17`. It reproduces the 11 October anchor (1.12 m, 11.8 s → 343 kJ) [C, `breaking/selftest.py`]. The review showed this constant is twice the textbook one. I recommend keeping it: it matches Surf-Forecast's scale and the owner's own reference day, and a fixed scale makes the choice of constant harmless. Halving it is a one-line change if wanted.
3. **Weight by direction.** A swell train is a spread of directions, not one ray. The share of its energy that lies inside the pin's open window is counted; the rest is dropped. The spread is taken as a bell curve 15° wide (range 10–25°) [E].
4. **Cap what crosses the reef.** Energy arriving over a mapped reef or rock line cannot carry waves taller than about 0.55 of the water depth over the reef at that hour (range 0.40–0.70) [E]. At low tide that removes most of it; at high tide little.
5. **Apply the pin's local factor.** One number per pin, fitted to satellite images (section 6), for losses the first steps cannot see: friction over the reef shelf, the bay spreading the energy along a longer shore, and any bias in the wave model. Energy goes with its square.
6. **Add the trains.** The result is "kJ at the beach".
7. **Read it against a fixed year-round scale** for that pin: calm below the lower quartile, big above the upper quartile, of the daily values over a full year.

### 2.3 The fixed scale per pin

Daily value = median of the 06:00–21:00 hours, as the app does now, with the tide held at its middle level (4.6 table ft). That way a day's label reflects the swell and not the hour its high tide happens to fall. The hourly number uses the real tide. Computed from the Open-Meteo archive from 13 April 2025 (the first day the second swell train exists) to 31 December 2026, 628 days, each calendar month weighted equally [C, `breaking/run_model.py`].

| Pin | kJ at the beach: calm below | median | big above | 90th pct | Median breaker, ft | Dec median kJ | May median kJ |
|---|---|---|---|---|---|---|---|
| Sámara north end | 6.6 | 10.1 | 15.8 | 22.5 | 1.3 | 6.3 | 14.4 |
| Sámara town center | 6.4 | 9.0 | 12.8 | 17.8 | 1.5 | 5.4 | 12.0 |
| Sámara south end | 5.3 | 8.1 | 11.2 | 15.6 | 1.5 | 4.7 | 10.8 |
| Carrillo west end | 5.8 | 10.2 | 16.7 | 23.7 | 1.6 | 7.8 | 14.8 |
| Carrillo middle | 15.6 | 23.3 | 37.9 | 53.1 | 2.5 | 13.1 | 34.6 |
| Carrillo east end | 18.7 | 31.9 | 55.9 | 86.1 | 2.5 | 13.7 | 46.4 |

- All values are [C] from [E] inputs: the local factor moves them up or down together, by a factor of about 2 either way at Sámara.
- The labels do not depend on the local factor. A day is "big" or "calm" relative to the same pin's own year, and the factor cancels.
- The absolute values let the owner compare pins: on a typical day Carrillo east carries about 3.5 times the energy of Sámara town (31.9 against 9.0 kJ) [C].
- At Sámara the hour matters as much as the day. The same December swell gives 3 kJ at the town pin at low tide and 11 kJ at high tide, because high water lets more of it over the reef [E, section 7.2]. The hourly figure should be shown, not only the day label.
- Twenty months is a short record. April–December appear twice, January–March once. Recompute the scale each year.

### 2.4 Check against the two things the owner told us

- **"Claiming powerful waves when it was pretty boring."** December's median at Sámara town is 5.4 kJ, below the calm line of 6.4 [C]. On the fixed scale most December days are calm, which is what he saw.
- **11 October, 8.95 ft tide, "a little intense" for a 4- and a 6-year-old.** The archive swell that day was 0.90–1.04 m at 12 s from 230–233° plus 0.62–0.72 m at about 10 s from 177° [M].
  - As a whole day at Sámara town it scores 10.6 kJ: "normal", a little above the median of 9.0 [C].
  - At the 8.95 ft tide itself (3 pm) the hourly figure is 17 kJ, with breakers of about 2.0 ft (range 1.4–2.8) about 115 ft out [E]. That is 1.6 times the same day's mid-tide value, and as high as the top tenth of day values at that pin (17.8).
  - So the corrected number accounts for that afternoon through the tide hour, not through the day label. It is one more reason to show the hourly figure.

---

## 3. The six pins

All six sit exactly on the OpenStreetMap coastline [C, `pins/pins.py`]. That line is close to the low-tide line: the satellite profiles put it between −0.6 and +1.5 table feet depending on the pin [C, `sat/`].

| Pin | Lat, lon [C] | Faces [C] | Open to swell from, land only [C] | …of which clear of reef/rock lines [E] | Beach slope, real [C] | Local factor [C] |
|---|---|---|---|---|---|---|
| Sámara north end | 9.876198, -85.531248 | 123° ± 8° | 136–209° | 136–145°, 174–193° | 1:70 (1:54 on the tide table) | 0.40 (0.26–0.66) |
| Sámara town center | 9.879045, -85.527758 | 157° ± 1° | 147–225° | 147–171°, 197–206° | 1:65 (1:51 on the tide table) | 0.34 (0.22–0.50) |
| Sámara south end | 9.871714, -85.510179 | 218° ± 1° | 183–196°, 212–272° | 183–196°, 225–236° | 1:34 (1:27 on the tide table) | 0.30 (0.15–0.34) |
| Carrillo west end | 9.867149, -85.499279 | 125° ± 1° | 125–178° | 125–157°, 175–178° | 1:37 (1:28 on the tide table) | 0.84 (0.74–1.06) |
| Carrillo middle | 9.870950, -85.490952 | 186° ± 2° | 161–223° | 161–198° | 1:40 (1:31 on the tide table) | 0.52 (0.34–0.72) |
| Carrillo east end (the owner's pin) | 9.867202, -85.483922 | 250° ± 5° | 199–243° | 205–230° | 1:38 (1:29 on the tide table) | 0.70 (0.58–0.92) |

How to read the columns:

- **Faces** — the compass bearing a person looks along when standing with their back square to the shore. Line fit to the coastline over 300 m (150 m at the two pins where a longer fit runs into a mapping artefact).
- **Open to swell from** — bearings along which a straight line from 50 m off the pin reaches 20 km of open ocean without touching land. Straight lines only: real swell bends round headlands, which the direction spread in section 2 partly allows for.
- **Clear of reef/rock lines** — the part of that window that also misses the reef and rock lines. Those lines were traced by eye from a single undated satellite image, ±30–40 m [E].
- **Beach slope** — from satellite waterlines (section 5). "Real" is the physical slope; "on the tide table" is what you would work out using the app's tide heights.
- **Local factor** — the fitted height factor from section 6.

### Pin by pin

**Sámara north end** — 9.876198, −85.531248

- *How chosen:* 350 m along the shore from the west end of the beach, on open sand in front of a large open field. "Campo Ferial" is not mapped in OpenStreetMap. The 400–600 m band falls on the Río Lagarto tidal flats, so the pin sits just west of them. **the owner should confirm this is the spot he means.**
- *Facing:* the coastline fit gives 116°, the image 130° ± 7°. I use 123° ± 8° [E].
- *In front [E]:* a thin shore break, then dark water with no breaking for 1.5 km (4,900 ft) along the normal. The mid-bay reef lies about 900 m (2,950 ft) out to the right.
- *Nearby:* rocks with whitewater 100–250 m to the south-west; the Río Lagarto flats begin about 110 m to the north-east.
- *Beach shape:* the only pin with a bend in the profile. Above 5.2 table ft it flattens to 1:116 (real); below it is 1:59 [C]. That is the river-mouth flat.

**Sámara town center** — 9.879045, −85.527758

- *How chosen:* Calle Principal (the continuation of Route 150 into town) was extended 179 m along its last bearing to the coastline.
- *In front [E]:* shore break only. The normal runs down the clear channel between the reef patches. The mid-bay reef is 870–1,050 m out (2,850–3,450 ft) to the right of the normal; the eastern patches are about 1,360 m out to the left.
- *Nearby:* Río Lagarto mouth about 190 m west. No rocks within 500 m.

**Sámara south end** — 9.871714, −85.510179

- *How chosen:* 500 m along the shore from the east end of the beach.
- *In front [E]:* light turquoise water over what looks like sand, with mottled patches. Six to ten small boats moored 60–250 m out. Reef patches break 510–630 m out (1,690–2,080 ft).
- *Nearby:* Río Mala Noche about 610 m north-west; rocky shore from about 700 m south-east.
- *Note:* this end is open to the west (212–272°), unlike the town. West swells that miss the town can arrive here.

**Carrillo west end** — 9.867149, −85.499279

- *How chosen:* 200 m along the shore from the west end of the sand, clear of the rock platform.
- *In front [E]:* sandy. One isolated patch of whitewater about 255 m out (840 ft). The west-entrance reef band starts about 500 m out to the right.
- *Nearby:* Quebrada Sangrado mouth about 200 m north; the west rock platform 150–280 m south (the two estimates on file differ).
- *Note:* its window (125–178°) misses the usual south-south-west swell. It is the most sheltered of the six from the open ocean.

**Carrillo middle** — 9.870950, −85.490952

- *How chosen:* the midpoint of the sand by distance along the shore. The sand is about 2.5 km long in OpenStreetMap, not the 1.4 km in the earlier `CARRILLO-RESEARCH.md`; that figure was the stretch from Quebrada Dormilona to the owner's pin.
- *In front [E]:* the widest surf band of the six in the image. Nothing fixed breaks along the normal.
- *Nearby:* an unnamed drain about 100 m east; Quebrada Dormilona about 460 m west.

**Carrillo east end (the owner's pin)** — 9.867202, −85.483922

- *How chosen:* the owner's point 9.8671847, −85.4839768 moved 6.3 m onto the coastline.
- *Facing:* 250° ± 5° (`CARRILLO-RESEARCH.md` had 248°).
- *In front [E]:* a surf band about 70 m wide in the image. Clear water along the normal for about 1.5 km.
- *Nearby:* Quebrada Bermúdez mouth about 90 m to the south (`CARRILLO-RESEARCH.md` carries a crocodile warning for it); dark rocks 170–200 m south.

---

## 4. The tide at this coast is smaller than the table says

The app uses NOAA's predictions for Puntarenas, which is about 77 km to the east, inside the Gulf of Nicoya [C]. Gulfs amplify the tide.

| Check | Result | Tag |
|---|---|---|
| ICESat-2 satellite laser: sea-surface height in the two bays on 19 days (2018–2025), against the Puntarenas prediction for the same minute | Real tide = 0.76 × table; middle-68% range 0.73–0.79; correlation 0.98; scatter 0.13 m | [C] from [M], `depth/out/icesat2_surface_vs_tide_pass.csv` |
| Open-Meteo's modelled sea level at the wave grid point, against the bundled Puntarenas table, 768 hours, 1 Dec 2026 – 1 Jan 2027 | Real tide = 0.82 × table; correlation 0.995; best match at zero hours' shift | [C] |

I use **0.78 (range 0.72–0.84)** [E].

What it means:

- The app's "8.3 ft" high tide is about 6.5 ft above local low water. Its "−1.1 ft" spring low is about −0.9 ft [C].
- The timing looks right to within the hour. Finer than that was not tested.
- Nothing in the app is wrong as a timetable. It matters wherever a tide height is turned into a depth: the reef threshold, and the break distances here.
- A cheap confirmation: a marked pole in calm water at the south end of Sámara, read at low and at the next high. The table difference times 0.78 should match.

---

## 5. How the break distance is worked out

### 5.1 The chain, in plain words

1. **Offshore waves.** Height, period and direction of each swell train at the wave-model grid point 9.8333, −85.5 (Open-Meteo, Météo-France model). [M]
2. **Undo the grid point's own depth.** The model height there already includes a small shoaling effect; it is removed to get the deep-water height. Three public depth grids give 14, 17 and 34 m there [M]; I use 20 m [E]. Effect on height: under 10% [C].
3. **Direction window and reef cap.** As in section 2.
4. **Turning toward the beach (refraction).** Waves arriving at an angle to the shore bend to face it and stretch out along the crest as they do. Snell's law for straight, parallel depth contours gives the height loss: none head-on, up to about 3% at 20° off square, 12% at 40°, 29% at 60° [C].
5. **Local factor.** Section 6.
6. **Breaker height.** Komar & Gaughan (1972): H_b = 0.39 · g^0.2 · (T · H₀²)^0.4. A long-period swell stands up more than a short one of the same offshore height. Scatter in the data it was fitted to: about ±15–20% [M, from the paper].
7. **Break depth.** A wave breaks when its height reaches a set fraction of the water depth. I use Weggel's (1972) slope-dependent fraction: 0.78 on a flat bottom, rising on steeper beaches. On these beaches it comes out between 0.85 and 1.1 [C].
8. **Distance from the waterline.** Take the beach profile (5.2), put the water at the hour's tide, and find how far out the water reaches the break depth.
9. **Breaker type.** The Iribarren number: beach slope divided by the square root of wave steepness (breaker height over deep-water wavelength). Battjes' classes: below 0.4 spilling, 0.4–2.0 plunging, above 2.0 surging.

Two wave sizes are reported:

- **The typical wave** — the "significant" height, roughly what an observer calls the wave height. This is the headline distance.
- **The set waves** — the mean of the highest tenth, 1.27 times taller [M, Rayleigh statistics]. They break farther out. That is the outer edge of the break zone.

### 5.2 The beach profile

For surf of 1–3 ft the break depth is 1–4 ft. That is not "bathymetry" in the chart sense: it is the strip of sand the tide covers and uncovers twice a day. No chart shows it. It can be measured from space:

- Sentinel-2 passes at about 10:20 local time every five days. Each clear image shows where the waterline was. The tide table says how high the water was at that minute. Many images at many tide heights trace the beach surface.
- 264 dates from 2019 to 2026 were checked; **137 were usable** [M]. Of the 127 rejected, 93 were lost to sun glint or haze and 34 to cloud [M, `sat/scenes.csv`].
- Each pin has 98–128 waterline positions, spanning −1.3 to 7.5 table feet [M].
- The waterline was taken as the landward edge of the swash film, checked by eye on image chips. Position scatter about the fitted line: 6–12 m [C].
- **The beaches are straight planes between those levels.** A two-slope fit is justified only at Sámara north. There is no steep step over a flat terrace at any pin [C].

| Pin | Slope on the tide table [C] | Real slope (× 0.78) [C] | Feet of beach uncovered per table-foot of falling tide [C] |
|---|---|---|---|
| Sámara north | 1:54 | 1:70 | 54 |
| Sámara town | 1:51 | 1:65 | 51 |
| Sámara south | 1:27 | 1:34 | 27 |
| Carrillo west | 1:28 | 1:37 | 28 |
| Carrillo middle | 1:31 | 1:40 | 31 |
| Carrillo east | 1:29 | 1:38 | 29 |

- Statistical ranges are tight, about ±3%. The realistic uncertainty is **±25%** [E]: the tide scale, the choice of waterline definition (an alternative gives slopes up to 25% steeper), wave set-up, and the season (wet-season images give slopes 5–10% flatter, on few scenes).
- **Independent check.** The only published survey of either beach found "a consistent slope of ~2°" at Carrillo in June–July 2013 with hand level and rod (Prescott 2014, Keck Geology Consortium 27th Symposium). That is 1:29 [C]. The satellite value is 1:28 to 1:31 on the table, 1:37 to 1:40 real.

**Above and below the measured stretch** the profile is extrapolated:

- *Above 7.5 table ft* (the top of the beach, reached only near high tide): taken as 1.5 times steeper, range 1–3 times [E]. At Sámara town and Carrillo east only about 28 m of sand separates the 7.5 ft line from the vegetation [C], so the top of the beach must be steeper there than the rest.
- *Below −1.3 table ft* (under the lowest waterline seen): at Sámara 1.5 times steeper, range 0.8–2.5; at Carrillo the same slope, range 0.6–1.5 [E]. The real depths in section 9 support this: the bottom off Sámara drops away faster below low tide; off Carrillo it carries on at about the beach's own slope to 5–7 m depth.

![Beach cross-sections at the six pins](breaking/figures/beach-profiles.png)

### 5.3 Every assumption and its range

The "plausible range" beside each distance is the 10th–90th percentile of 400 runs in which all of these were varied together [C, `breaking/model.py`].

| Assumption | Central value | Range used | Tag |
|---|---|---|---|
| Wave-model height error and breaker-formula scatter, combined | ×1.0 | ×0.75–1.30 | [E] |
| Depth at the wave grid point | 20 m | 14–34 m | [E]; three public grids give 14, 17 and 34 m [M] |
| Directional spread of a swell train | 15° | 10–25° | [E] |
| Directional spread of wind sea | 30° | 20–40° | [E] |
| Period used in the breaker formula, as a multiple of the model's mean period | 1.1 | 1.0–1.2 | [E] |
| Shore-normal bearing | per pin | ±10° plus the pin's own spread | [C]/[E] |
| Local height factor | per pin (section 6) | per pin | [C] fitted |
| Reef crest level, above local low-water zero | 0.0 m | −0.6 to +0.5 m | [E] |
| Tallest wave a reef lets over, as a fraction of the depth on it | 0.55 | 0.40–0.70 | [E] |
| Break-depth fraction (Weggel) | per slope | ×0.80–1.25 | [E] |
| Beach slope | per pin | ×0.80–1.25 | [C]/[E] |
| Upper-beach and below-low-tide slope factors | 1.5; 1.5 or 1.0 | as above | [E] |
| Real tide as a fraction of the table | 0.78 | 0.72–0.84 | [C]/[E] |
| Water-level error (weather, wave set-up, tide timing) | 0 | ±0.2 m | [E] |

Left out entirely, and why it matters:

- **Wind.** An offshore wind holds the wave face up and makes it pitch later and harder. An onshore wind crumbles it early. The breaker type here is for calm air.
- **Sand bars, troughs and cusps.** A straight profile cannot show them. A bar makes waves break at one fixed line whatever the tide.
- **River-mouth shoals** at the Lagarto (Sámara north and town) and the Bermúdez (Carrillo east).
- **Seasonal sand movement.** Beaches steepen and flatten through the year.
- **The outer reef break at Sámara.** The reef 2,850–3,450 ft off the town breaks in 56 of 57 low-tide images and 31 of 39 high-tide images, strongly in 45 and 9 of them [M, `sat/reef_summary.csv`]. That is a second, separate break line far beyond where anyone boogie-boards. The distances in this document are for the inner break at the sand.

---

## 6. The check against satellite images, and the local factor

The same Sentinel-2 images show whitewater. For each image and each pin the distance from the waterline to the outermost foam was measured [M, `sat/surf_width.csv`].

What that measurement can and cannot do:

- Pixels are 10 m. Anything under 20 m (66 ft) is recorded as "under 66 ft".
- Every image is at about 10:20 in the morning.
- Tides above 7.5 table ft never coincide with an overpass.
- Wave data exist from 2022, so 66–80 images per pin can be compared with the model [M].
- Thin foam from small crumbling waves may not show at this pixel size. If so, the measured widths are too short, the fitted factors too small, and the distances in this document too short. This is the main way the document could be wrong, and it errs toward understating.

**What the images say on their own [M]:** the surf zone is narrow. Whitewater reaches 66 ft or more in 68% of images at Sámara town, 75% at Carrillo middle, 59% at Carrillo east, 45% at Sámara north, 26% at Carrillo west and 9% at Sámara south. The 90th-percentile width is 85–200 ft where it can be measured at all.

**What the formulas say with no local tuning [C]:** much wider. At Sámara town they predict 66 ft or more in 89% of images and a 90th-percentile width of 358 ft, against 200 ft measured. The formulas assume nothing is lost between the open ocean and the sand; at Sámara a reef and a wide bay are in the way.

**The fit.** One number per pin multiplies the wave height. Two values bracket it: one that reproduces the share of images with 66 ft or more of surf, one that reproduces the 90th-percentile width. The central value is their geometric mean [C, `breaking/calibrate.py`].

| Pin | Scenes | Measured: share with ≥ 66 ft of surf | Measured 90th pct width, ft | Formulas alone: share / 90th pct, ft | Fitted local factor | After fitting: share / 90th pct, ft | Rank correlation | Agree on ≥ 66 ft or not |
|---|---|---|---|---|---|---|---|---|
| Sámara north end | 71 | 45% | 184 | 80% / 266 | 0.40 (0.26–0.66) | 68% / 144 | 0.52 | 58% |
| Sámara town center | 79 | 68% | 200 | 89% / 358 | 0.34 (0.22–0.50) | 75% / 154 | 0.49 | 61% |
| Sámara south end | 80 | 9% | < 66 | 90% / 167 | 0.30 (0.26–0.34) | 8% / < 66 | 0.25 | 89% |
| Carrillo west end | 66 | 26% | 85 | 45% / 92 | 0.84 (0.74–1.06) | 30% / 79 | 0.35 | 71% |
| Carrillo middle | 68 | 75% | 180 | 84% / 256 | 0.52 (0.34–0.72) | 78% / 151 | 0.33 | 71% |
| Carrillo east end | 73 | 59% | 148 | 88% / 174 | 0.70 (0.58–0.92) | 67% / 128 | 0.22 | 59% |

How to read it:

- **Sámara needs a factor of about 0.3–0.4.** Only about a tenth of the energy the formulas expect arrives as breaking waves at the sand (0.34² ≈ 0.12) [C]. The app's own reef model assumes 0.30 for what gets through the reef gap (`shore.py`, `kd`), so the two agree.
- **Carrillo needs 0.5–0.85.** Less is lost; there is no outer reef across the bay mouth.
- **Sámara south is an upper bound.** The surf there almost never reaches the 66 ft detection limit, so the factor could be lower than 0.30. The fit's own range is 0.26–0.34; the model uses 0.15–0.34 to allow for that.
- **Skill hour by hour is modest.** Rank correlation between model and measurement is 0.22–0.52. The model gets the typical width right by construction; it is only partly able to say which day is wider. Ten-metre pixels are part of the reason.
- The fit uses images from all seasons, and only swell of 0.6–1.4 m total. Bigger swells are untested.

**A note on where the error sits.** A companion document in the same folder, `GROUND-TRUTH.md`, was written by a separate job and has not been checked by this one. It compares Open-Meteo's total wave height with 13 satellite radar passes within 50 km of Sámara in December 2026 and reports an average difference of −0.01 m. If that holds, the offshore wave height is not the weak link. The weak link is the step from the open ocean to the sand, which is what the local factor stands in for.

---

## 7. Worked examples

### 7.1 The example days

Built from the Open-Meteo archive, daytime hours [C, medians; the combination of medians is a representative day, not one that occurred]:

| Day | Primary swell | Second swell | kJ at the grid point, both trains |
|---|---|---|---|
| Typical December | 0.70 m, 8.8 s, from 192° (Decembers 2022–2026) | 0.38 m, 12.1 s, from 227° (Decembers 2025–2026) | 116 |
| Typical April–June south swell | 0.96 m, 9.7 s, from 190° (hours with the primary from 180–225°, which is 83% of April–June) | 0.50 m, 11.7 s, from 231° | 237 |
| Strong April–June south swell | 1.18 m, 11.9 s, from 196° (top quarter by energy) | 0.40 m, 7.7 s, from 232° | 405 |

The typical December day built this way is a little livelier than December's median day: 8 kJ at Sámara town at mid tide, against a December median of 5.4 [C]. Medians of each ingredient do not add up to a median day. The December distances are, if anything, on the generous side.

Tide levels are the medians of the bundled table, December 2026 – June 2027 [C]: low 0.9 ft, mid 4.6 ft, high 8.3 ft (table feet).

In every table: the bold figure is the central estimate for the typical wave; the bracket is the 10–90% range; "set waves" is the outer edge of the break zone. All [E].

### 7.2 Typical December day

| Pin | Tide | Breaker height, ft | Breaks this far from the waterline, ft | Set waves break at, ft | Iribarren no. | Type | kJ at the beach |
|---|---|---|---|---|---|---|---|
| Sámara north end | low (0.9 ft) | 1.0 (0.6–1.6) | **64** (38–116) | 82 | 0.38 | rolls in (spilling) | 5 |
|  | mid (4.6 ft) | 1.2 (0.7–1.9) | **77** (46–153) | 97 | 0.35 | rolls in (spilling) | 8 |
|  | high (8.3 ft) | 1.3 (0.8–2.1) | **160** (78–303) | 211 | 0.19 | rolls in (spilling) | 11 |
| Sámara town center | low (0.9 ft) | 1.1 (0.8–1.6) | **79** (51–137) | 101 | 0.34 | rolls in (spilling) | 3 |
|  | mid (4.6 ft) | 1.5 (1.0–2.2) | **107** (68–183) | 136 | 0.30 | rolls in (spilling) | 8 |
|  | high (8.3 ft) | 1.7 (1.2–2.4) | **110** (60–204) | 144 | 0.30 | rolls in (spilling) | 11 |
| Sámara south end | low (0.9 ft) | 1.2 (0.8–1.5) | **42** (23–62) | 53 | 0.65 | shore dump (plunging) | 4 |
|  | mid (4.6 ft) | 1.4 (0.9–1.7) | **49** (27–74) | 63 | 0.63 | shore dump (plunging) | 6 |
|  | high (8.3 ft) | 1.4 (0.9–1.8) | **42** (18–73) | 56 | 0.71 | shore dump (plunging) | 6 |
| Carrillo west end | low (0.9 ft) | 1.1 (0.9–1.7) | **41** (28–74) | 52 | 0.58 | shore dump (plunging) | 4 |
|  | mid (4.6 ft) | 1.3 (1.1–2.1) | **50** (34–89) | 64 | 0.52 | pitches (plunging) | 7 |
|  | high (8.3 ft) | 1.6 (1.2–2.3) | **50** (29–99) | 66 | 0.55 | pitches (plunging) | 10 |
| Carrillo middle | low (0.9 ft) | 2.1 (1.5–2.9) | **87** (54–158) | 111 | 0.38 | rolls in (spilling) | 14 |
|  | mid (4.6 ft) | 2.4 (1.7–3.3) | **103** (64–168) | 131 | 0.37 | rolls in (spilling) | 21 |
|  | high (8.3 ft) | 2.6 (1.8–3.5) | **100** (57–175) | 130 | 0.39 | rolls in (spilling) | 24 |
| Carrillo east end | low (0.9 ft) | 2.1 (1.6–2.9) | **81** (54–150) | 103 | 0.48 | pitches (plunging) | 18 |
|  | mid (4.6 ft) | 2.4 (1.8–3.3) | **94** (62–156) | 120 | 0.45 | pitches (plunging) | 27 |
|  | high (8.3 ft) | 2.5 (1.9–3.5) | **86** (49–162) | 113 | 0.49 | pitches (plunging) | 29 |

### 7.3 Typical April–June south-swell day

| Pin | Tide | Breaker height, ft | Breaks this far from the waterline, ft | Set waves break at, ft | Iribarren no. | Type | kJ at the beach |
|---|---|---|---|---|---|---|---|
| Sámara north end | low (0.9 ft) | 1.4 (0.9–2.2) | **89** (51–152) | 109 | 0.35 | rolls in (spilling) | 13 |
|  | mid (4.6 ft) | 1.5 (1.0–2.4) | **97** (61–190) | 124 | 0.34 | rolls in (spilling) | 16 |
|  | high (8.3 ft) | 1.7 (1.1–2.7) | **215** (115–362) | 267 | 0.18 | rolls in (spilling) | 22 |
| Sámara town center | low (0.9 ft) | 1.4 (1.0–2.1) | **103** (66–169) | 124 | 0.32 | rolls in (spilling) | 7 |
|  | mid (4.6 ft) | 1.7 (1.2–2.5) | **125** (83–214) | 159 | 0.29 | rolls in (spilling) | 12 |
|  | high (8.3 ft) | 2.1 (1.5–3.0) | **139** (80–252) | 181 | 0.29 | rolls in (spilling) | 19 |
| Sámara south end | low (0.9 ft) | 1.6 (1.0–1.9) | **54** (29–78) | 65 | 0.59 | pitches (plunging) | 8 |
|  | mid (4.6 ft) | 1.8 (1.1–2.2) | **62** (34–91) | 78 | 0.57 | pitches (plunging) | 11 |
|  | high (8.3 ft) | 1.9 (1.1–2.3) | **56** (26–93) | 74 | 0.63 | pitches (plunging) | 12 |
| Carrillo west end | low (0.9 ft) | 1.5 (1.2–2.3) | **58** (39–110) | 73 | 0.53 | pitches (plunging) | 10 |
|  | mid (4.6 ft) | 1.7 (1.4–2.6) | **65** (44–116) | 83 | 0.50 | pitches (plunging) | 14 |
|  | high (8.3 ft) | 2.1 (1.6–3.1) | **70** (43–136) | 92 | 0.50 | pitches (plunging) | 23 |
| Carrillo middle | low (0.9 ft) | 2.8 (2.0–3.9) | **118** (69–212) | 150 | 0.36 | rolls in (spilling) | 32 |
|  | mid (4.6 ft) | 3.0 (2.1–4.2) | **129** (79–214) | 164 | 0.35 | rolls in (spilling) | 39 |
|  | high (8.3 ft) | 3.3 (2.3–4.5) | **129** (76–223) | 167 | 0.36 | rolls in (spilling) | 47 |
| Carrillo east end | low (0.9 ft) | 2.5 (1.9–3.5) | **97** (63–185) | 123 | 0.45 | pitches (plunging) | 29 |
|  | mid (4.6 ft) | 2.8 (2.1–3.9) | **110** (73–185) | 140 | 0.43 | pitches (plunging) | 40 |
|  | high (8.3 ft) | 3.0 (2.3–4.2) | **107** (65–195) | 139 | 0.44 | pitches (plunging) | 48 |

### 7.4 Strong April–June south swell

| Pin | Tide | Breaker height, ft | Breaks this far from the waterline, ft | Set waves break at, ft | Iribarren no. | Type | kJ at the beach |
|---|---|---|---|---|---|---|---|
| Sámara north end | low (0.9 ft) | 1.5 (0.9–2.4) | **94** (55–165) | 113 | 0.42 | pitches (plunging) | 23 |
|  | mid (4.6 ft) | 1.6 (0.9–2.5) | **101** (61–196) | 128 | 0.40 | pitches (plunging) | 27 |
|  | high (8.3 ft) | 1.7 (1.1–2.9) | **217** (116–369) | 269 | 0.21 | rolls in (spilling) | 36 |
| Sámara town center | low (0.9 ft) | 1.6 (1.2–2.4) | **118** (75–194) | 138 | 0.36 | rolls in (spilling) | 15 |
|  | mid (4.6 ft) | 1.9 (1.3–2.7) | **136** (88–234) | 173 | 0.32 | rolls in (spilling) | 19 |
|  | high (8.3 ft) | 2.2 (1.6–3.1) | **144** (84–262) | 187 | 0.33 | rolls in (spilling) | 28 |
| Sámara south end | low (0.9 ft) | 1.8 (1.1–2.2) | **60** (33–87) | 71 | 0.63 | pitches (plunging) | 13 |
|  | mid (4.6 ft) | 1.9 (1.2–2.4) | **66** (36–98) | 84 | 0.58 | pitches (plunging) | 14 |
|  | high (8.3 ft) | 1.9 (1.2–2.4) | **60** (28–98) | 79 | 0.63 | pitches (plunging) | 16 |
| Carrillo west end | low (0.9 ft) | 1.5 (1.2–2.4) | **57** (38–109) | 73 | 0.66 | pitches (plunging) | 14 |
|  | mid (4.6 ft) | 1.6 (1.3–2.5) | **61** (42–113) | 78 | 0.63 | pitches (plunging) | 17 |
|  | high (8.3 ft) | 1.9 (1.4–2.9) | **61** (39–122) | 80 | 0.66 | pitches (plunging) | 23 |
| Carrillo middle | low (0.9 ft) | 3.1 (2.2–4.3) | **132** (77–243) | 168 | 0.41 | pitches (plunging) | 59 |
|  | mid (4.6 ft) | 3.3 (2.4–4.6) | **141** (89–239) | 179 | 0.39 | rolls in (spilling) | 66 |
|  | high (8.3 ft) | 3.6 (2.5–4.9) | **142** (85–247) | 183 | 0.40 | pitches (plunging) | 79 |
| Carrillo east end | low (0.9 ft) | 3.0 (2.3–4.2) | **116** (72–224) | 148 | 0.42 | pitches (plunging) | 56 |
|  | mid (4.6 ft) | 3.2 (2.4–4.5) | **125** (83–211) | 159 | 0.40 | rolls in (spilling) | 63 |
|  | high (8.3 ft) | 3.4 (2.6–4.7) | **119** (74–216) | 156 | 0.43 | pitches (plunging) | 73 |

### 7.5 What the examples show

- **Tide changes the distance less than expected.** The beaches are straight planes, so a wave that breaks in 2 ft of water breaks the same distance from the waterline wherever the waterline is. The waterline itself moves a long way — about 375 ft at Sámara town between the median low and high [C] — but the break line moves with it.
- **At Sámara the break is a little farther out at mid and high tide.** More water over the reef lets more wave through.
- **Near the very top of the tide the break moves in**, because the top of the beach is steeper. That part rests on an extrapolated slope [E].
- **Sámara north at high tide** shows 160–220 ft. That comes from the flat upper stretch by the river mouth and is the least certain figure in the tables.
- **Shore dump is about place more than day.** Sámara south and Carrillo west are steep and sheltered: small waves breaking 40–70 ft out and pitching. Sámara town is the opposite at every tide. Carrillo middle and east sit on the boundary between rolling and pitching (Iribarren 0.35–0.49); long-period days pitch, short-period days roll.
- **A bigger swell moves the break out, not in.** On the strong south-swell day Carrillo east breaks 116–125 ft out at 3.0–3.4 ft.

![Break distance against tide, all six pins](breaking/figures/break-distance-vs-tide.png)

One chart per pin is in `figures/` (`break-distance-vs-tide-<pin>.png`), with a cross-section per pin (`beach-profile-<pin>.png`).

---

## 8. Back-test: 5 December 2026 – 1 January 2027

Every hour of the 28 days since arrival was run through the model with the archive's swell trains and the bundled tide table [C, `breaking/run_model.py`; hourly files `breaking/out/hourly_<pin>.csv`].

| Pin | Median breaker, ft (range of daily medians) | Break distance at the day's low tide, ft: median (range) | …at the day's high tide | Days big / normal / calm on the fixed scale | Daylight hours by type: rolls in / pitches / shore dump / under 1 ft |
|---|---|---|---|---|---|
| Sámara north end | 0.6 (0.0–1.5) | 50 (11–91) | 97 (24–221) | 1 / 8 / 19 | 103 / 17 / 0 / 177 |
| Sámara town center | 0.9 (0.4–1.7) | 56 (17–101) | 69 (16–145) | 0 / 7 / 21 | 124 / 43 / 1 / 157 |
| Sámara south end | 1.3 (1.0–1.7) | 31 (6–54) | 48 (21–69) | 0 / 20 / 8 | 0 / 93 / 173 / 70 |
| Carrillo west end | 0.5 (0.0–1.9) | 40 (6–65) | 42 (4–87) | 1 / 10 / 17 | 16 / 84 / 53 / 90 |
| Carrillo middle | 1.5 (0.6–2.8) | 59 (10–114) | 67 (17–129) | 1 / 6 / 21 | 82 / 152 / 24 / 70 |
| Carrillo east end | 1.9 (1.3–3.0) | 64 (9–126) | 76 (19–124) | 3 / 11 / 14 | 18 / 262 / 41 / 15 |

- "Under 1 ft" means the breaker is below 0.3 m, whatever its type.
- The day labels use the fixed scale of section 2.3.

### Day by day, Sámara town and Carrillo east

"App said" and "published kJ" are what the app showed [M, `history/`]. Everything else is the model [E].

The kJ and the label are day values at the reference mid tide (section 2.3). The breaker height is the median of the daylight hours at the real tide, and the two distances are at that day's daylight low and high tide. A dash means the model has no breaking wave at that hour.

| Date | App said (as published) | Published kJ | Sámara town: kJ at beach · label · breaker ft · break ft at low→high tide | Carrillo east: kJ at beach · label · breaker ft · break ft at low→high tide |
|---|---|---|---|---|
| 12-05 | big | 165 | 11.5 · normal · 1.7 · 101→145 | 34.1 · normal · 2.7 · 92→117 |
| 12-06 | normal | 108 | 6.1 · calm · 1.4 · 84→124 | 23.6 · normal · 2.6 · 73→96 |
| 12-07 | normal | 62 | 4.7 · calm · 1.4 · 75→112 | 8.7 · calm · 1.6 · 52→67 |
| 12-08 | calm | 53 | 3.4 · calm · 1.2 · 79→89 | 13.7 · calm · 1.3 · 52→42 |
| 12-09 | big | 149 | 2.7 · calm · 0.6 · 32→46 | 27.5 · normal · 2.2 · 74→97 |
| 12-10 | big | 170 | 4.1 · calm · 1.1 · 55→67 | 41.8 · normal · 2.3 · 72→117 |
| 12-11 | calm | 95 | 1.4 · calm · 0.5 · 21→16 | 19.7 · normal · 2.0 · 63→68 |
| 12-12 | normal | 158 | 3.7 · calm · 0.5 · 17→80 | 12.2 · calm · 1.6 · 49→69 |
| 12-13 | normal | 142 | 2.7 · calm · 0.4 · 32→– | 21.9 · normal · 1.6 · 66→19 |
| 12-14 | normal | 195 | 4.8 · calm · 0.8 · 35→49 | 33.8 · normal · 2.3 · 73→82 |
| 12-15 | normal | 129 | 5.0 · calm · 0.7 · 35→60 | 39.2 · normal · 2.1 · 72→90 |
| 12-16 | big | 269 | 6.7 · normal · 1.0 · 66→80 | 70.1 · big · 3.0 · 111→124 |
| 12-17 | big | 263 | 9.4 · normal · 1.2 · 74→102 | 66.4 · big · 3.0 · 126→122 |
| 12-18 | big | 194 | 10.2 · normal · 1.4 · 88→126 | 56.0 · big · 2.9 · 106→120 |
| 12-19 | normal | 118 | 6.3 · calm · 1.2 · 63→99 | 29.3 · normal · 2.5 · 78→112 |
| 12-20 | normal | 91 | 8.6 · normal · 1.5 · 91→130 | 35.4 · normal · 2.7 · 100→110 |
| 12-21 | calm | 49 | 2.4 · calm · 0.7 · 71→54 | 13.8 · calm · 2.3 · 91→87 |
| 12-22 | big | 178 | 4.3 · calm · 0.6 · 27→54 | 20.5 · normal · 1.9 · 59→80 |
| 12-23 | big | 201 | 5.3 · calm · 0.8 · 47→72 | 12.2 · calm · 2.0 · 67→71 |
| 12-24 | big | 176 | 3.4 · calm · 0.8 · 56→34 | 11.8 · calm · 1.9 · 50→61 |
| 12-25 | big | 85 | 1.3 · calm · 0.6 · 28→26 | 7.9 · calm · 1.4 · 45→35 |
| 12-26 | normal | 53 | 2.0 · calm · 0.6 · 40→25 | 7.6 · calm · 1.3 · 29→32 |
| 12-27 | normal | 48 | 3.5 · calm · 0.9 · 38→56 | 15.5 · calm · 1.6 · 55→68 |
| 12-28 | calm | 32 | 4.6 · calm · 1.2 · 56→57 | 6.8 · calm · 1.4 · 45→38 |
| 12-29 | calm | 38 | 3.0 · calm · 0.5 · –→69 | 6.2 · calm · 1.5 · 9→37 |
| 12-30 | calm | 56 | 5.3 · calm · 1.0 · 67→58 | 7.5 · calm · 1.3 · 45→95 |
| 12-31 | calm | 64 | 6.5 · normal · 1.4 · 81→123 | 9.5 · calm · 1.6 · 52→66 |
| 01-01 | normal | 74 | 6.5 · normal · 1.4 · 83→126 | 10.3 · calm · 1.6 · 55→72 |

What it says, and what the owner can check against memory or photos:

- **Sámara town never had a big day.** The largest was 5 December, about 1.7 ft. Of the ten days the app called big, six come out calm here (9, 10, 22, 23, 24, 25 December) and four normal (5, 16, 17, 18 December).
- **22–25 December were the flattest stretch the app called big.** The primary swell was from the west (260–272°), outside the town's window. Model: 0.6–0.8 ft at the town.
- **16–18 December were the best days of the stay at Carrillo east**: about 3 ft, breaking 105–125 ft out, pitching. If the family was at Carrillo on one of those days and it was ordinary, the Carrillo factor is too high.
- **The two beaches do not move together.** On 9–11 December Carrillo east has 2.0–2.3 ft while Sámara town has 0.5–1.1 ft, because the swell direction suited one window and not the other.
- **25–29 December were the shore-dump days at Carrillo east**: small waves, 1.3–1.5 ft, breaking 30–45 ft out at one end of the tide or the other.

This is a hindcast from a tuned model, not a validation. The validation is the owner's own notes for these days.

---

## 9. Sea-floor data: everything found, and what was fetched

Full tables with links: `survey/sources.csv` (41 rows: charts, institutions, papers, vendors, field methods) and `depth/sources_tried.csv` (every download attempted). Accessed 1 January 2027.

### 9.1 What was actually fetched

| Source | What it really contains in these bays | Resolution | Licence as stated | Cost | Verdict |
|---|---|---|---|---|---|
| **Sentinel-2 waterlines** (this work) | The beach surface between −1.3 and 7.5 table ft at every pin | 10 m pixels; about ±0.2 m in height after fitting [E] | Copernicus open data | Free | **Used.** The only source covering the break zone |
| **ICESat-2 laser photons** (NASA, via OpenAltimetry, no login) | Sea floor visible on six passes. Depths below local low water [C]: 5.0–7.5 m, 263–721 m off the beach at Carrillo west (5 Feb 2019, the clearest pass); 4.9–7.1 m, 166–357 m off the east half of Carrillo (26 Apr 2024); 1.8–4.4 m within 13–190 m of the shore 1.2 km east of Sámara town (26 Apr 2024, lower confidence); 3.8–5.2 m behind Isla Chora | 0.7 m along a line; the lines are fixed tracks, irregularly 0.3–0.9 km apart | NASA open data | Free | **Partly usable.** Murky water hides the surf zone. No usable sea-floor point within 1.1 km of the Sámara town pin or 1.5 km of the north pin |
| **Crowd-sourced boat soundings** (NOAA/IHO) | Three vessels, 2025–2026. After tide correction [C]: about 3.8 m below low water at the anchorage off Sámara south (from 314 m off the beach); about 4.8 m off Carrillo west (from 353 m); a track out to 20 m depth | Points along boat tracks | Public | Free | **Partly usable.** Boats at anchor; the depth is below the hull sensor, not the surface, so it reads about 1 m shallow against the laser (0.6–2.2 m in 12 comparisons, with the laser passes six to seven years older) [C] |
| Satellite colour-ratio depth (this work) | A relative depth picture out to 600 m, tuned on the soundings above | 10 m | — | Free | **Shape only.** At the low-tide line it reads 1.2–1.7 m too deep at five pins and 0.7 m too shallow at the sixth [C] |
| GEBCO 2026 | 115 of 126 bay cells are flagged as land; the other 11 as "predicted from satellite gravity". No measured cell [M] | 460 m | Not for navigation | Free | Not usable |
| ETOPO 2022, SRTM15+ | A false hole 300–390 m deep, 1.5–2 km offshore | 460 m | Open | Free | Not usable |
| GMRT | Shows the bay as land | 60 m | Open | Free | Not usable |
| Copernicus 30 m land model | Sets the beach itself to 0.00 m up to 150 m inland | 30 m | Open | Free | Not usable |
| NOAA survey archives | Nearest ship survey 6.7 km away; nearest multibeam 8.3 km | — | — | Free | Nothing here |
| Allen Coral Atlas, public layers | Reef-shape and sea-bed-type outlines (470 and 500+ shapes), no depths | 5–10 m | CC BY 4.0 | Free | Useful for redrawing the reef lines |
| OpenSeaMap crowd depths | Nothing in either bay | — | — | Free | Nothing here |

### 9.2 What could not be fetched, and what it would need

| Source | Why not | What it would need |
|---|---|---|
| ICESat-2 ATL24 (NASA's own sea-floor product; 101 files cross the area) | Download stops at a login page | A free NASA Earthdata account. Worth doing: it would replace my hand-sorted sea-floor points with NASA's classification |
| SlideRule Earth | Now requires a login | A GitHub or Earthdata login |
| Allen Coral Atlas depth layer | Download tool needs an account | A free account |
| Costa Rica's national geoportal (SNIT / IGN) | Three hosts unreachable from this machine | Trying from a Costa Rican connection. The survey found only land contours listed there |
| Navionics and C-MAP boating charts | Their web viewers and licence pages blocked automated reading | the owner opening the Navionics ChartViewer web page at Sámara and noting the nearest contour to the beach. Licence not read; assume depths cannot be copied into another app [E] |

### 9.3 What exists but is not public

- **The national tsunami programme's Sámara model** (SINAMOT, Universidad Nacional; Chacón-Barrantes et al. 2025, *Geosciences* 15(10):396) used a surveyed nearshore grid. The paper says "the bathymetric data has several owners and restricted use". It is the only known real survey of the bay. Whether it covers Carrillo, its resolution and its date (before or after the 2012 uplift) could not be verified. **A polite email to the authors is the single most valuable non-field step.**
- **Official charts** do not help. The US chart (NGA 21550) is 1:300,000 from 1985; the British one (1021) is 1:750,000. At those scales neither can carry more than a stray sounding inside either bay [E; the chart images themselves were not viewed]. A 2024 international hydrographic review found Costa Rica produces no charts of its own. All chart data predate the 2012 earthquake, which raised this coast; published figures for Carrillo run from 0.7 m to 1.15 m [M, Marshall; Prescott, Keck 2014].

### 9.4 Published numbers for these two beaches

- Carrillo beach face "~2°", June–July 2013 (Prescott 2014). Used as the check in section 5.2.
- Sámara: "pendiente muy suave" (very gentle slope), ICT *Atlas de Playas*, Fig. G-26. No number.
- Global satellite beach-slope datasets (CoastSat, Vos et al. 2020) have no transects in Costa Rica [C, files checked].

### 9.5 What real depth now exists, beach by beach

Distances are from the pin. Depths are below local low water (the logged or laser depth, corrected with the tide table × 0.76). All [C].

| Pin | Break zone (0–250 ft out) | Nearest real depths beyond it |
|---|---|---|
| Sámara north | Satellite waterlines | None within 1.5 km (5,100 ft) |
| Sámara town | Satellite waterlines | None within 1.1 km (3,800 ft) |
| Sámara south | Satellite waterlines | Boat soundings 3.2–4.4 m at 370–500 m (1,200–1,600 ft); laser 3.8–5.2 m at 670–760 m (2,200–2,500 ft) |
| Carrillo west | Satellite waterlines | Laser 5.0–6.8 m at 370–490 m (1,200–1,600 ft); boat soundings 3.0–6.1 m at the same distance |
| Carrillo middle | Satellite waterlines | Laser 4.9–7.1 m at 510–705 m (1,670–2,310 ft); boat soundings 6.1–6.6 m at about 500 m (1,630 ft) |
| Carrillo east | Satellite waterlines | Laser 4.9–7.1 m at 340–375 m (1,120–1,230 ft); boat soundings 5.3 m and deeper from 580 m (1,900 ft) |

One laser pass is worth a separate note. On 26 April 2024 it crossed shallow ground about 0.3 m below low water roughly 1,090 m off the Sámara shore [C, lower confidence]. That is consistent with a reef top near low-water level, which is what the model assumes (section 5.3). Whether that spot is on the mapped reef was not checked.

---

## 10. Recommended plan

### 10.1 Use first (already done here, free)

1. The satellite waterline profile at each pin, for the break zone.
2. The laser and boat depths, only to anchor the slope below low tide.
3. The whitewater widths, to tune one factor per pin.

### 10.2 Collect in the field — cheapest first

The spring low tides of **23–26 January 2027** fall in daylight: −0.8 to −1.15 table ft between about 9:10 and 11:30 am [M, bundled table]. That is the most beach the family will see uncovered until the next springs.

| Method | What it gives | Cost | Effort | Accuracy |
|---|---|---|---|---|
| **A. Pace the break.** Stand at the waterline, pace straight out to where most waves are breaking (or count paces along the beach to a point level with it). Note time, paces, wave height against an adult's knee / waist / chest, and "rolls" or "dumps". | Direct check of every number in this document | Free | 5 minutes a visit | ±10–15 ft; the most valuable item on this list |
| **B. Tape to the waterline.** From one fixed mark at each pin (a tree, a post), measure to the waterline at three or four tide stages in a day. Note the time. | The beach slope, directly. Expect about 51 ft per table-foot of tide at Sámara town and 29 ft at Carrillo east if the satellite value is right | A 100 ft tape, about $15 [E] | 2 minutes, four times a day | ±5 ft per reading |
| **C. Two-pole beach profile** (the Emery method) at spring low, from the mark to the waterline and on to chest depth with a marked pole. Two adults. | The real profile, including any bar or step the satellite cannot see, and the first 100–200 ft below low tide | $20–40 in lumber and tape [E] | 45 minutes per pin | ±5–20 cm |
| **D. Tide pole.** A marked pole in calm water, read at low and at the next high. | Confirms the 0.78 tide factor | Free | Two readings | ±5 cm |
| **E. Fixed photo point.** Same spot, same framing, each visit, with the time. | Waterline and break line over weeks; seasonal change | Free | Seconds | Qualitative unless a known distance is in frame |
| **F. Handheld depth sounder** from a paddleboard, beyond the break, calm days, adults only. | Depths from 1.8 ft (Vexilar LPS-1) or 2.5 ft (HawkEye DepthTrax) outward | $69–130 [M, vendor pages in `survey/sources.csv`] | An hour per beach | ±0.1–0.2 m plus tide correction |
| **G. Castable GPS sonar** (Deeper). Logs position, exports a table; the PRO+ 2 model is listed as reading from 15 cm. | A depth map out to about 100 m from where you stand or paddle | €489 for the CHIRP+ 2 at one EU retailer [M]; no US price verified | An hour per beach | Maker's claims not verified |

Not recommended:

- **Drone mapping.** Costa Rica's aviation notice bans flights within 8 km of an aerodrome without permission. The Carrillo airstrip is 3.0–5.8 km from Sámara beach and under 1 km from Playa Carrillo [C/E].
- **A watch depth gauge.** Apple states ±1 m for the Watch Ultra.
- **Taking a kayak or board through the surf zone to measure it.** The surf zone is the part already covered by methods A–C on foot.

### 10.3 How it feeds the app

**One small file per pin in the pipeline**, for example `data/beach-profiles.json`. Suggested content for each pin:

- `id`, `name`, `lat`, `lon`, `shore_normal_deg`, `window_deg`, `window_clear_deg` (as in `pins.json`).
- `tide_scale` — 0.78 until the tide-pole check replaces it.
- `profile` — a short list of points, distance from a fixed reference against real height, each stretch tagged with its source (`sentinel2-waterline`, `field-emery`, `icesat2`, `extrapolated`) and its date.
- `local_factor` — with low, central, high and the date and method of its last fit.
- `kj_scale` — the fixed quartiles for that pin and the period they were computed over.
- `observations` — the family's notes (date, time, paces, height word, type word).

**How it updates:**

1. *Once a year, or after a season that visibly changed the beach:* re-run the satellite scripts. They are cached and take minutes. The profile points tagged `sentinel2-waterline` are replaced.
2. *After a field profile:* its points replace the satellite ones over the stretch it covers, and are tagged with the survey date.
3. *Each January:* recompute the kJ scale with the extra year.

**How field notes calibrate it:**

- Each "pace the break" note is compared with the model's distance for that hour and pin.
- The local factor is nudged so the median ratio of observed to modelled distance is 1. Distance goes roughly with the factor to the power 0.8, so a break seen 25% farther out than modelled raises the factor by about a third [C].
- Ten notes per pin, spread over small and bigger days, would replace the satellite fit. Twenty would show whether the model ranks days correctly, which the satellite data cannot settle.
- Keep the notes even when they agree. Agreement is the evidence.

**What the app would show** (for the owner to decide; nothing is built):

- The headline stays kJ — "kJ at the beach" for the chosen pin — with calm / normal / big from the fixed scale.
- The same kJ per hour at the real tide, so a high-tide afternoon at Sámara shows as the livelier hour it is.
- Beside it, per hour: "breaks about 90 ft out · rolls in", with "shore dump" when a pitching wave breaks within 50 ft.
- The same hour at a second pin, so the family can pick a beach.

### 10.4 Order of work

1. the owner confirms or moves the Sámara north pin.
2. Field methods A, B and D on the next few beach days. They cost nothing and test the three weakest links: the local factor, the slope and the tide scale.
3. Method C on 23–26 January at the two pins the family uses most.
4. Email the tsunami-model authors for the Sámara grid.
5. Create a NASA Earthdata login and pull the ATL24 sea-floor files.
6. Only then decide whether the pipeline should carry break distance.

---

## 11. What was not done, and what is uncertain

- **No field measurement exists.** Every break distance is a model value tuned to satellite foam.
- **The satellite foam may be missing small waves.** If it is, real distances are longer than stated. Method A settles it in a few visits.
- **High tide is unobserved.** No image coincides with a tide above 7.5 table ft. Everything there rests on an extrapolated slope.
- **The reef is drawn by eye from one image**, and its crest level is a guess within a 1.1 m range.
- **Swells above 1.4 m total were not in the comparison.**
- **The Sámara north pin** may not be where the owner means.
- **Tide timing** at this coast relative to Puntarenas was checked only to the hour.
- **Carrillo east sits next to a creek mouth.** Creek-mouth shoals shift and are not in the model.
- **Prices and licences** marked "not verified" in `survey/sources.csv` were not confirmed on the vendor's own page.
- **The hourly figures jump.** When the swell direction in the wave model crosses the edge of a pin's window, or its first and second swell trains swap, the model's breaker can fall to nothing and come back within two or three hours (Sámara town on 13 and 29 December, for example). Real surf does not switch off like that. An app display should smooth over about three hours.
- **The fixed kJ scale covers 20 months.**

---

## 12. Files

Outside the repository, in `/workspace/cr-conditions-app/wave-review/`:

- `BREAKING-AND-BATHYMETRY.md` — this document.
- `pins.json` — the six pins, machine-readable, with the example break distances.
- `figures/` — `pins-map.png`, `beach-profiles.png`, `break-distance-vs-tide.png`, and one `beach-profile-<pin>.png` and one `break-distance-vs-tide-<pin>.png` per pin.
- `GROUND-TRUTH.md` and `ground-truth-sources/` are in the same folder but were written by a different job. This document does not depend on them.

In the repository, under `analysis/wave-review/` on branch `claude/wave-energy-review`:

| Folder | Contents |
|---|---|
| `pins/` | Pin choice, shore-normals, swell windows, what is in front (OpenStreetMap + one Esri image) |
| `sat/` | Sentinel-2 waterlines, beach profiles, whitewater widths, reef-breaking table |
| `depth/` | Every depth dataset tried; ICESat-2 and boat-sounding tables; the tide-scale check |
| `survey/` | Charts, institutions, papers, vendors and field methods, with links and licences |
| `breaking/` | The model (`wavephys.py`, `model.py`), its self-test, calibration, runs, figures and this report's source |

To reproduce, from `analysis/wave-review/` with `PY=.venv/bin/python -I`:

```
$PY breaking/selftest.py <repo root>
$PY breaking/make_pins_input.py pins/pins_geometry.json sat/profiles_summary.csv breaking/assumptions.json /tmp/pins_k1.json
$PY breaking/calibrate.py /tmp/pins_k1.json sat/surf_width.csv breaking/out
$PY breaking/make_pins_input.py pins/pins_geometry.json sat/profiles_summary.csv breaking/assumptions.json breaking/pins_input.json breaking/out/calibration.csv
$PY breaking/run_model.py <repo root> breaking/pins_input.json breaking/out
$PY breaking/fig_map.py pins/coast_for_plot.json breaking/pins_input.json breaking/figures/pins-map.png
$PY breaking/fig_breaking.py <repo root> breaking/pins_input.json breaking/figures
$PY breaking/make_pins_json.py pins/pins_geometry.json breaking/pins_input.json breaking/out breaking/pins.json
```

The analysis tools (matplotlib, rasterio and similar) live in a git-ignored environment under `analysis/wave-review/.venv`. They are not project dependencies.
