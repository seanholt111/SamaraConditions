# Build 5 data contract: per-beach forecast and history

Status: final for Build 5. Field names, shapes, enums and rounding are fixed. The JSON Schema is `pipeline/schema/beaches.schema.json`; the Swift types are `BeachesFile` in `ios/SamaraCore/Sources/SamaraCore/Beaches.swift`; the cross-checks are `pipeline/tests/test_beach_contract.py`.

## Files

| File | `kind` | Days | Written by |
|---|---|---|---|
| `docs/beaches.json` | `forecast` | exactly 7: the run date and the next 6 | `python -m samara beaches` |
| `docs/history/beaches-history.json` | `history` | every date from 2026-12-05 through the run date, no gaps | `python -m samara history` |
| `ios/SamaraCore/Tests/SamaraCoreTests/Resources/beaches.fixture.json` | `forecast` | a real forecast file, frozen for the Swift tests | copied from a `beaches` run |

`docs/conditions.json` (schema_version 1, `pipeline/schema/conditions.schema.json`) is unchanged and is still what the shipped app reads. A test checks that it still validates.

Both new files use one schema and one Day structure. A forecast file must have `week` and exactly 7 days. A history file has at least 1 day and no `week`.

## Conventions

- Times: ISO 8601 with seconds and the Costa Rica offset, `2027-01-02T06:00:00-06:00`. The schema rejects other offsets and `Z`.
- Dates: `YYYY-MM-DD` on the Costa Rica calendar.
- Hourly arrays: always 24 entries, index = hour 0–23 CR. A missing value is `null`.
- Rounding: kJ 2 decimals; feet 1; metres and seconds 2; degrees 0; km/h 1; percent 0; °C 1; UV 1; mm 1; Iribarren 2.
- Every object is closed (`additionalProperties: false`). No label, word, rating or quartile class can be added to a day, pin, summary or week entry.
- No string value anywhere is `calm`, `normal` or `big`, and no key contains `label`, `rating`, `suitab`, `word` or `quartile_class` (checked by the tests on the real files).

## Top level

| Field | Type / unit | Meaning | Used by |
|---|---|---|---|
| `schema_version` | int, `2` | | decoder |
| `kind` | `"forecast"` / `"history"` | | decoder |
| `generated_at` | time | when the file was built | Day sync pill `↻ 10:15a`, stale tint |
| `timezone` | `"America/Costa_Rica"` | | |
| `model` | object | wave model constants, below | Sources sheet (`i`) |
| `sources` | object | feeds, below | partial-feed states, Sources sheet |
| `pins` | array of exactly 6, order P1–P6 | static pin data | map pins, 6-pin bar, History filter |
| `days` | array of Day | | every screen |
| `week` | object, forecast only | `{"pins": {<key>: {peak_kj, peak_time, dump_hours}}}` over the 7 days | Week map and pin bar |

### `model`

| Field | Value / unit | Meaning |
|---|---|---|
| `name` | `"per-beach-breaking"` | |
| `version` | `"5.x.y"`, now `"5.0.0"` | |
| `energy_formula` | `"rho*g^2*Hs^2*T^2/(32*pi)/1000"` | textbook wave energy |
| `energy_constant` | kJ per m² s², 0.981 (rho 1025, g 9.81) | the schema accepts 0.975–0.985, so the old app constant (1.96) is rejected |
| `tide_scale` | `{lo 0.72, mid 0.78, hi 0.84}` | real tide as a fraction of the Puntarenas table |
| `reef_gamma` | `{lo 0.40, mid 0.55, hi 0.70}` | tallest wave over a reef as a fraction of the water depth on it |
| `reference_tide_table_m` | 1.4 m on the table | the tide used for `ref_kj` |
| `daily_reference_hours` | `[6, 21]`, inclusive | hours for `ref_kj` |
| `daylight_hours` | `[6, 18]`, inclusive (13 hours) | hours for `min_kj`, `max_kj`, `dump_hours_daylight` |
| `iribarren_spilling_below` | 0.4 | |
| `iribarren_plunging_to` | 2.0 | |
| `shore_dump_within_ft` | 50 ft | |
| `uncertainty_draws` | 400 | |
| `range_percentiles` | `[10, 90]` | |
| `breaker_types_assume_calm_air` | `true` | |

### `sources`

| Object | Fields | Used by |
|---|---|---|
| `marine` | `provider`, `model` (`"meteofrance_wave"`), `requested_lat`, `requested_lon`, `grid_lat`, `grid_lon` (null if not returned), `expected_grid_lat` (9.8333), `expected_grid_lon` (-85.5), `grid_changed` (bool: resolved grid differs from expected by more than 0.01°), `as_of` (time or null), `ok` | `ok == false`: grey the Energy and Break plots with "Wave feed unavailable" |
| `weather` | `provider`, `requested_lat`, `requested_lon`, `grid_lat`, `grid_lon`, `as_of`, `ok` | `ok == false`: grey Clouds·Rain·UV and WBGT |
| `tides` | `provider`, `station` (`"9684403"`), `datum` (`"MLLW"`), `ok` | Sources sheet (Puntarenas MLLW datum) |

Degrees are WGS84 latitude/longitude.

### `pins[]`

| Field | Type / unit | Meaning | Used by |
|---|---|---|---|
| `id` | `"P1"`…`"P6"` | | pin bar number (`1 NW` … `6 Car E`) |
| `key` | `samara_north`, `samara_town`, `samara_south`, `carrillo_west`, `carrillo_middle`, `carrillo_east` | key of `day.pins` and `week.pins` | everywhere |
| `name` | string | "Sámara town center" | VoiceOver, field note `pin_name` |
| `short_name` | string | "Sámara town" | chips, History jump cards |
| `beach` | `"samara"` / `"carrillo"` | | |
| `lat`, `lon` | degrees WGS84 | | map pin position and hit resolver |
| `shore_normal_deg` | degrees true | direction the beach faces | Sources sheet |
| `open_window_deg` | list of `[from, to]` degrees | bearings with no land in the way | Sources sheet |
| `clear_window_deg` | list of `[from, to]` degrees | the part that also misses mapped reef and rock lines | Sources sheet |
| `local_factor` | `{lo, mid, hi}`, dimensionless | height factor fitted to satellite images | Sources sheet |
| `reference_kj` | `{q1, median, q3, p90}`, kJ | fixed year-round quartiles of that pin's daily `ref_kj` | kJ colour range and axis choice |

`reference_kj` are plain reference numbers for the kJ scale. They are not a rating, and the files contain no calm/normal/big words.

## Day

| Field | Type / unit | Meaning | Used by |
|---|---|---|---|
| `date` | `"2027-01-02"` | CR date | day strip, History cell, lookups |
| `weekday` | `"Mon"`…`"Sun"` | | day strip `Sat 2`, Week row label |
| `data_kind` | `"forecast"` / `"hindcast"` | | sync pill `Forecast` / `Hindcast · <Day>` |
| `complete` | bool | all 24 hours have wave inputs and weather | `Example data` / gaps badge, History cell |
| `sunrise`, `sunset` | time or null | | daylight band on all 4 Day plots; Week sunset marks |
| `tide_extrema` | array of `{time, kind "H"/"L", table_ft, real_ft}` | every high/low on the date plus the last one before and the first one after | Break plot H/L pills `H 9:29a`, VoiceOver "Low tide 3:27 PM" |
| `times` | 24 times | 00:00 … 23:00 CR | shared time axis, scrub hour |
| `bay` | object of hourly arrays | shared by all pins, below | |
| `bay_summary` | object | daily numbers, below | Week left columns, VoiceOver |
| `pins` | object with the 6 pin keys | per-pin hourly arrays and `summary`, below | |

`tide_extrema[]`: `table_ft` = Puntarenas table, ft MLLW; `real_ft` = 0.78 × table, ft.

### `bay` hourly arrays

| Field | Unit | Used by |
|---|---|---|
| `tide_ft` | ft MLLW, Puntarenas table | Break plot tide curve (right axis 0/4/8), header `1.6 ft`, field note `tide_ft` |
| `tide_real_ft` | ft, 0.78 × table | Sources sheet; model input |
| `uv_index` | UV index | Clouds·Rain·UV curve and `UV 3` readout; Week Rain·UV rows |
| `wind_kmh` | km/h | Day map wind pill `14`; field note |
| `wind_gust_kmh` | km/h | wind pill `g24`; field note |
| `wind_from_deg` | degrees true, direction the wind comes from | wind pill arrow and `from NE`; field note |
| `cloud_pct` | % | Clouds·Rain·UV bars; Week Rain·UV rows |
| `rain_prob_pct` | % | Clouds·Rain·UV bars; Week Rain·UV rows |
| `rain_mm` | mm in the hour | Clouds·Rain·UV (optional) |
| `temp_c` | °C | WBGT input; Sources |
| `rh_pct` | % | WBGT input; Sources |
| `wbgt_sun_c` | °C | WBGT plot sun line, cool windows; Week Heat rows; field note |
| `wbgt_shade_c` | °C | WBGT plot shade line; Week Heat rows |
| `swell_m`, `swell2_m`, `windsea_m` | m, significant height at the offshore cell | model inputs; Sources |
| `swell_period_s`, `swell2_period_s`, `windsea_period_s` | s | model inputs |
| `swell_from_deg`, `swell2_from_deg`, `windsea_from_deg` | degrees true, direction the waves come from | model inputs |
| `kj_offshore` | kJ | sum of the three trains' textbook kJ before direction, reef and local factor; Sources |

### `bay_summary`

Each value is null if there is no data.

| Field | Unit | Over | Used by |
|---|---|---|---|
| `uv_max` | UV | 24 h | Week Rain·UV `UV 10`; VoiceOver "Peak UV 10" |
| `wind_kmh_min`, `wind_kmh_max` | km/h | 24 h | Week map wind pill `12–22` (min/max over the 7 days) |
| `gust_kmh_max` | km/h | 24 h | |
| `cloud_pct_mean` | % | 24 h | |
| `rain_prob_pct_max` | % | 24 h | Week Rain·UV left column rain figure |
| `rain_mm_total` | mm | 24 h | |
| `wbgt_sun_max_c` | °C | 24 h | Week Heat `31.6°` |

### `pins[key]` hourly arrays

| Field | Unit | Meaning | Used by |
|---|---|---|---|
| `kj` | kJ per metre of crest per wave | beach wave energy, textbook constant | Energy plot line; map shoreline glow and pin chips at the scrub hour; pin bar pips; Week Waves kJ line; field note `modeled_kj` |
| `breaker_ft` | ft | significant breaker height | Sources / detail |
| `break_ft` | ft from the waterline | break distance, central run (the design spec's "p50"); null when `flat` or no inputs | Break bars; header `32 ft`; Week Waves 3-hour bars; field note `modeled_break_ft_p50` |
| `break_ft_p10`, `break_ft_p90` | ft | 10th and 90th percentile of the 400 uncertainty runs | range whisker on the scrubbed bar |
| `iribarren` | dimensionless | surf similarity number | Sources / detail |
| `breaker_type` | `"spilling"`, `"plunging"`, `"shore_dump"`, `"surging"`, `"flat"` or null | see Model notes | bar colour (spill / plunge / dump); red `▲!` map glyph at the scrub hour; dashed red ring if dumping at another hour; pin bar `!`; field note `modeled_breaker_type` |

`flat` = no breaking wave reaches the pin (break distance null). `surging` (Iribarren above 2.0) is kept for completeness and is rare here. `null` = no inputs that hour.

### `pins[key].summary`

| Field | Unit | Meaning | Used by |
|---|---|---|---|
| `peak_kj`, `peak_time` | kJ, time | largest hourly kJ of the 24 hours and its hour | History calendar cell mini-bar and integer; 30-day sparkline; `Biggest` / `Calmest` jump cards |
| `min_kj`, `max_kj` | kJ | over daylight hours 06:00–18:00 | Week Waves `7–14 kJ`; VoiceOver "Daily range 7.1 to 14.2 kilojoules" |
| `ref_kj` | kJ | median of 06:00–21:00 with the tide held at the reference mid-tide (1.4 m table); the number comparable with `reference_kj` | Sources / comparisons with the pin's year |
| `dump_hours` | hours, 0–24 | hours of the 24 with `shore_dump` | Week Waves `▲ nh` badge (blank when 0); Day dashed ring |
| `dump_hours_daylight` | hours, 0–13 | same, 06:00–18:00 | |

## Week (forecast file only)

`week.pins[key]`: `peak_kj` (kJ, largest hourly kJ over the 7 days), `peak_time` (time), `dump_hours` (hours with `shore_dump` over the 7 days, 0–168).

Used by: Week map shoreline glow and chips (7-day peak kJ), Week pin bar `7d peak` pips, Week map red `▲!` when `dump_hours > 0`.

The Week rows (Waves, Heat, Rain·UV) read the 7 Day objects directly: hourly arrays for the plots and `summary` / `bay_summary` for the left columns.

## History

The history file has the same Day objects. Used by:

- Calendar cells: `days[].pins[selected].summary.peak_kj` (mini-bar colour and whole-kJ integer), `complete` for the `Example data` rule.
- 30-day sparkline: the last 30 `peak_kj` of the selected pin.
- Past-day view: the full Day object, rendered by `TodayView` in `.hindcast` mode (no map, no `now` line).
- The run date itself can be `"forecast"` in the history file while any of its hours is still ahead; it turns into `"hindcast"` on a later run.

## Field-note snapshot

Design spec section 8 field → contract source, at the note's `target_date_cr` and `target_hour_cr`:

| Snapshot field | Contract |
|---|---|
| `pin_id` | `pins[].id` (`"P6"`; the spec's integer is `BeachesFile.Pin.number`) |
| `pin_name` | `pins[].name` |
| `modeled_kj` | `day.pins[key].kj[hour]` |
| `modeled_break_ft_p50` | `day.pins[key].break_ft[hour]` |
| `modeled_breaker_type` | `day.pins[key].breaker_type[hour]` |
| `tide_ft` | `day.bay.tide_ft[hour]` (table ft MLLW) |
| `wind_kmh`, `wind_gust_kmh`, `wind_from_deg` | `day.bay.<same name>[hour]` |
| `wbgt_sun_c` | `day.bay.wbgt_sun_c[hour]` |

`app_version`, `device_id`, `created_at_utc`, `target_date_cr`, `target_hour_cr` and `note_text` come from the app, not the file.

## Design spec section 12 → contract names

| Design spec (section 12) | Contract |
|---|---|
| `pins[].id, name, short_name, lat, lon` | `pins[].id` (string `"P1"`, not Int), `name`, `short_name`, `lat`, `lon` |
| `hourly[].kj` | `days[].pins[key].kj[h]` |
| `hourly[].break_ft_p10, p50, p90` | `days[].pins[key].break_ft_p10[h]`, `break_ft[h]` (= p50), `break_ft_p90[h]` |
| `hourly[].breaker_type` (`spilling \| plunging \| shore_dump`) | `days[].pins[key].breaker_type[h]`, plus `surging`, `flat` and null |
| `hourly[].tide_ft` + `tides[]` (H/L) | `days[].bay.tide_ft[h]`; `days[].tide_extrema[]` (`kind` `H`/`L`, `table_ft`, `real_ft`) |
| `hourly[].wind_kmh, wind_gust_kmh, wind_from_deg` | `days[].bay.wind_kmh[h]`, `wind_gust_kmh[h]`, `wind_from_deg[h]` |
| `hourly[].uv_index` | `days[].bay.uv_index[h]` |
| `hourly[].cloud_pct, rain_prob_pct, rain_mm` | `days[].bay.cloud_pct[h]`, `rain_prob_pct[h]`, `rain_mm[h]` |
| `hourly[].wbgt_sun_c, wbgt_shade_c` | `days[].bay.wbgt_sun_c[h]`, `wbgt_shade_c[h]` |
| `day.sunrise, day.sunset` | `days[].sunrise`, `days[].sunset` (nullable) |
| `day.pins[].peak_kj, min_kj, dump_hours` | `days[].pins[key].summary.peak_kj`, `.min_kj` (and `.max_kj`), `.dump_hours` |
| `week_dump_hours` (section 6) | `week.pins[key].dump_hours` |
| 7-day peak kJ (section 6) | `week.pins[key].peak_kj` |
| `history[]` (Dec 5 → yesterday) | the separate file `docs/history/beaches-history.json`, Dec 5 → run date |
| `Feeds` stamp `marine.ok`, `tides.ok` | `sources.marine.ok`, `sources.tides.ok`, plus `sources.weather.ok` |
| `file.generatedAt` | `generated_at` |

## Not in the file: the app computes these

- Cool windows (`6:15–8:30a · 4:40–5p` on the WBGT plot and the Week Heat column). The new file has only hourly `wbgt_sun_c` / `wbgt_shade_c`, so the app would derive windows at hourly resolution. The minute-level windows stay in the old `conditions.json`.
- Week Waves 3-hour bars: the file is hourly; the rule for a 3-hour block (for example the largest `break_ft` and the most severe type in the block) is the app's choice.
- Week wind pill `from NE · 12–22`: the range is min/max of `bay_summary.wind_kmh_min/max` over the 7 days; no weekly wind direction is published.
- Week Rain·UV "peak cloud": `bay_summary` has `cloud_pct_mean`, not a maximum; a peak comes from `bay.cloud_pct`.
- IMN alerts: not in these files; they stay in `conditions.json`.

## Generating the files

From `pipeline/`:

```sh
PYTHONPATH=src ../.venv/bin/python -m samara beaches --out ../docs/beaches.json
PYTHONPATH=src ../.venv/bin/python -m samara history --out ../docs/history/beaches-history.json
```

Options: `beaches --date YYYY-MM-DD` (first day, default today in CR), `--days N` (the published file has 7). `history --start 2026-12-05 --end YYYY-MM-DD --rebuild`.

Both commands validate against `pipeline/schema/beaches.schema.json` before writing. Check by hand:

```sh
PYTHONPATH=src ../.venv/bin/python -m pytest tests/test_beach_contract.py -q
```

The Swift fixture is a copy of a real forecast file: `cp ../docs/beaches.json ../ios/SamaraCore/Tests/SamaraCoreTests/Resources/beaches.fixture.json`. It must stay a full 7-day forecast file, because the schema requires 7 days for `kind: forecast`.

`pipeline/src/samara/beach/data/pins.json` and `draws.json` are exported by `analysis/wave-review/breaking/export_for_pipeline.py`. Their Swift copies `ios/SamaraCore/Sources/SamaraCore/Resources/beach-pins.json` and `beach-draws.json` must be byte-identical; a test checks this. Note: `pins.json` calls the open window `sectors_land`; the published name is `open_window_deg`.

## History update path

From the docstring of `pipeline/src/samara/beach/history.py`:

> 1. Read the existing history file if there is one (`previous`).
> 2. Keep every stored day dated more than 3 days before the run date exactly as stored; archived model values for those days are stable, so they are not fetched again.
> 3. Fetch and compute only the dates that are missing from the file plus the recent ones (the run date and the 3 days before it), in as few requests as possible (contiguous runs, at most 31 days per request), and replace those days. A recomputed day that is incomplete never replaces a stored day that was complete.
> 4. Never drop a day that is already stored, even outside start..end; the date range of the result is continuous from its first stored/requested date through the last.
> 5. If any fetch fails or the result does not validate against pipeline/schema/beaches.schema.json, the previous file is kept unchanged.
>
> `--rebuild` ignores the stored days and recomputes every date from start through end.

Raw Open-Meteo downloads are cached under `pipeline/.cache/beach-history/` (git-ignored). Tides come from the bundled Puntarenas table `data/tides-puntarenas-2026-2027.json`.

## Scheduled workflow: not wired yet

`.github/workflows/conditions.yml` still builds only `docs/conditions.json` (04:17 and 05:17 CR). This job could not edit workflows. To publish the new files, add a step after "Test and build" and extend the `git add` line:

```yaml
      - name: Per-beach files
        continue-on-error: true   # never block the shipped app's conditions.json
        run: |
          cd pipeline
          PYTHONPATH=src python -m samara beaches --out ../docs/beaches.json
          PYTHONPATH=src python -m samara history --out ../docs/history/beaches-history.json
```

```yaml
          git add heartbeat.txt docs/conditions.json docs/beaches.json docs/history/beaches-history.json
```

For an hourly refresh, add a schedule line such as `- cron: "7 * * * *"` (the `concurrency` group already prevents overlapping runs).

## Model notes and honesty

- **Energy.** `kj` uses the textbook formula ρ g² Hs² T² / (32π) / 1000 with ρ = 1025 kg/m³ and g = 9.81 m/s². That is half the constant in the shipped app (`pipeline/src/samara/energy.py`, 16π). The old `conditions.json` is unchanged and keeps its own constant. Numbers from the two files are not comparable.
- **Fixed scale, no ratings.** kJ is on a fixed absolute scale. Each pin has plain reference numbers (`reference_kj`: q1, median, q3, p90 of a full year's daily `ref_kj`, 2025-04-13 to 2026-12-31, each month weighted equally). Nothing is labelled against the current week. There are no calm/normal/big words and no rating anywhere.
- **Direction.** Primary swell, secondary swell and wind sea are each weighted by the share of their energy inside the pin's open window, with a smooth spread around the mean direction (swell about 15°, range 10–25°; wind sea about 30°, range 20–40°). Energy from outside the window is dropped.
- **Reef cap.** Over mapped reef or rock, the wave height is capped at 0.55 × the water depth on the reef at that hour (range 0.40–0.70). At low tide this removes most of the energy at the reef-sheltered pins.
- **Tide.** The real tide here is taken as 0.78 × the Puntarenas table (range 0.72–0.84), from satellite sea-surface heights and modelled sea level. `tide_ft` is the table; `tide_real_ft` and `real_ft` are scaled. Timing is taken from the table.
- **Break distance is a model estimate, not a measurement.** It comes from the breaker height, a break-depth rule and a beach profile measured from satellite waterlines only between about −0.4 m and +2.3 m of tide; below low tide the slope is assumed. Almost none of the surf zone has a measured depth (about 4% of the water within 150 m of shore is within 50 m of a reliable sounding). So it is published as a range: `break_ft` is the central run and `break_ft_p10`–`break_ft_p90` the 10th–90th percentile of 400 runs that vary the uncertain inputs together. It is for the inner break at the sand, not the outer reef break off Sámara.
- **Breaker type.** From the Iribarren number (beach slope over the square root of wave steepness): below 0.4 spilling, 0.4–2.0 plunging, above 2.0 surging. A plunging wave that breaks within 50 ft of the waterline is `shore_dump`. `flat` means no breaking wave reaches the pin.
- **Known input behaviour: swell trains can be re-assigned.** The wave model (MeteoFrance MFWAM) is stored every 3 hours (CR 00, 03, …, 21); Open-Meteo fills the two hours in between with a straight line in height and direction (true for every in-between hour checked, 2026-12-05 to 2027-01-08). Between two 3-hourly steps the model often hands the primary or secondary swell slot to a different swell system (83 of 279 intervals in that period had a slot turn 20° or more), and the straight line then carries bearings no reported train has (for example 189° → 208° → 227° → 246° on the evening of 2027-01-02) while the total sea does not move. What is now done (`samara.beach.clean.hold_reassigned_partitions`, run inside `assemble_days` before the model): when a swell slot is present at both steps, turns at least 20° between them, and both in-between hours are exactly the straight line, both swell slots of the first in-between hour take the earlier step's height, period and direction and those of the second take the later step's. A single step that jumps away and straight back (for example 273° → 189° → 272° at 00:00 on 2027-01-02) is not widened: the hours beside it take the other step. The 3-hourly steps and the wind sea are never changed, and the published `bay` swell arrays are the values the model used. What remains: the 3-hourly steps themselves are model output and are kept. After a re-assignment the model can report a different split of the same total sea for several steps (from 21:00 on 2027-01-02 to 03:00 on 2027-01-03, 0.62 m / 10.8 s at 214° instead of 12.5 s at 272°, with the total height and direction unchanged); other wave models do not clearly confirm or rule out a train there. Because the pin windows are sharp, such a split can move a pin's kJ several-fold (Carrillo east about 3 → 28 kJ that evening). The check only sees the hours in the request, so the last two hours of a file (no later step) are used as delivered. The forecast build requests one extra day before its first date so that a single-step jump at 00:00 of the first day is recognised and the forecast and history files agree for that day. Details and evidence: `analysis/spike-check/`.
- **Breaker types assume calm air.** Wind's effect on breaker type is not modeled. An offshore wind makes waves pitch later and harder; an onshore wind crumbles them early. Sand bars, river-mouth shoals and seasonal sand changes are also not modeled.

## Developer appendix: shared APIs

`samara.beach.model` (numpy only):

```python
load_pins() -> list[dict]            # pipeline/src/samara/beach/data/pins.json, order P1..P6
load_draws() -> dict                 # pipeline/src/samara/beach/data/draws.json
run_pin(pin, trains, tide_table_ft, draws=None) -> dict of numpy arrays, one value per hour:
    # trains = {"swell": (h_m, period_s, from_deg), "swell2": (...), "windsea": (...)}; NaN = missing
    # tide_table_ft = Puntarenas table height per hour (NaN allowed -> outputs NaN / None)
    # keys: kj, kj_offshore, breaker_m, break_m, break_m_p10, break_m_p90, iribarren,
    #       breaker_type (list of str or None)
reference_kj(pin, trains) -> numpy array   # hourly kJ with the tide held at 1.4 m on the table
ENERGY_K, FT, TIDE_SCALE, DAYLIGHT_HOURS = (6, 18), REFERENCE_HOURS = (6, 21)
```

`samara.beach.days` (no network):

```python
assemble_days(dates, marine, weather, extrema, data_kind) -> list[dict]   # Day objects as above
    # dates: list of "YYYY-MM-DD"; marine / weather: Open-Meteo payload dicts (hourly arrays keyed by
    # Open-Meteo variable names, times local CR "YYYY-MM-DDTHH:MM"; weather also has daily sunrise/sunset);
    # extrema: list of samara.tides.Extremum; data_kind: "forecast"/"hindcast" or a callable date -> kind
build_document(kind, days, marine, weather, generated_at) -> dict          # top-level file
```

`samara.beach.fetch`: `fetch_marine(start, end)`, `fetch_weather(start, end, archive=False)` return Open-Meteo payload dicts with `_url`. The marine payload must contain `swell_wave_*`, `secondary_swell_wave_*`, `wind_wave_*` height/period/direction. The weather payload must contain hourly `temperature_2m, relative_humidity_2m, wind_speed_10m, wind_gusts_10m, wind_direction_10m, shortwave_radiation, surface_pressure, cloud_cover, precipitation, precipitation_probability, uv_index` (wind in km/h) and daily `sunrise, sunset`.

Swift (`SamaraCore`): `BeachesFile.decode(data)`, `file.encoded()`, `file.day("2027-01-02")`, `file.day(on: date)`, `file.pin("P6")` or `file.pin("carrillo_east")`, `file.pinDay(key, on: date)`, `day.pin(key)`, `day.orderedPins`, `day.hourIndex(of: date)`, `pinDay.hour(i)` (all per-pin values at one hour), `array.value(at: i)` (nil when missing or out of range). `breaker_type` decodes to `WaveBreakerType` (`BeachModel.swift`); an unknown string fails decoding.
