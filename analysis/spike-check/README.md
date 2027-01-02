# Spike check: the Carrillo east night spikes

Question: is the Carrillo east ~31 kJ spike on the evening of 2027-01-02 (and the 18 kJ hours at
01:00 the same day) sea state, or an artifact of the Open-Meteo inputs?

Files

- `fetch.py` downloads the raw Open-Meteo Marine hourly data 2026-12-05..2027-01-08 for
  meteofrance_wave (the pipeline's model), ecmwf_wam025, ncep_gfswave016, ncep_gfswave025, gwam and
  era5_ocean into `data/` (fetched 2027-01-02 about 05:13 CR). The meteofrance_wave file is value for
  value the input of the committed `docs/beaches.json` and `docs/history/beaches-history.json`.
- `analyse.py` (no network) writes `out/report.txt` (all numbers below) and `out/hourly.csv` (every
  pin and hour, kJ without and with the fix). Run from the repo root:
  `.venv/bin/python -I analysis/spike-check/analyse.py .`

Findings (numbers in `out/report.txt`)

1. **The in-between hours are interpolation.** meteofrance_wave is stored every 3 hours (CR 00, 03,
   ..., 21). Every in-between hour of every height and direction variable is the straight line
   between the two steps (558 of 558 per variable; directions along the shorter arc; periods use a
   smoother curve). The bearings 208/227 deg (primary) and 253/233 deg (secondary) at 19:00-20:00,
   and 217/244 deg at 01:00-02:00, are not reported by the model at any step.
2. **Nothing changes in the total sea.** Over 18:00-21:00 on 2027-01-02 meteofrance_wave total
   height stays 0.96 m and direction 228-229 deg; the two swell trains' offshore kJ stays 91.5-93.2;
   the partitions hold 95% of the total energy both before and after. ECMWF WAM total direction
   stays 220-222 deg, GWAM swell 213-215 deg. What changes is the split: 189 deg / 8.5 s + 272 deg /
   12.45 s becomes 246 deg / 9.9 s + 214 deg / 10.85 s. The periods change as well, so it is a
   re-split of the same sea, not a swap of labels.
3. **The settled state (214 deg from 21:00 to 03:00) is model output and stays unresolved.** GFS
   wave 0.16 deg shows no train near 214 deg that night (191, 263-267, 185 deg); GFS wave 0.25 deg shows
   small trains at 225 deg (0.36 m, 19:00-20:00) and 210-243 deg (0.14-0.20 m) later. Through
   December the secondary slot keeps moving between three clusters near 185, 225 and 270 deg, so
   three swell systems with two slots is a plausible reading; the data cannot show how much energy
   really arrives from 214 deg. At the reference tide, with a 0.70 m / 8.5 s train fixed at 189 deg,
   moving a 0.62 m / 10.8 s train from 270 deg to 215 deg takes Carrillo east from 4.1 to 19.2 kJ, so
   the split alone moves the pin several-fold.
4. **The 49 kJ history hour is not this artifact.** 2026-12-16 18:00-22:00: primary swell 0.82-0.84 m
   / 13.4 s from 224 deg at every step, total direction 225 deg; GFS 0.25 deg 216-232 deg, GWAM 219 deg,
   ECMWF total 229-230 deg, ERA5 227-228 deg. A long-period swell inside the clear window, as far as
   these models tell. Unchanged by the fix.
5. **Frequency.** 2026-12-05..2027-01-08: a swell slot turns at least 20 deg between steps in 83 of 279
   3-hour intervals (30 of 35 days); 15 deg: 90, 30 deg: 68, 45 deg: 35. Before the fix, Carrillo
   east had 35 in-between hours in history (3 in the later forecast days) more than 2 kJ above both
   neighbouring steps; the other pins had at most 1. After: 11 and 1, all checked by hand to be the
   tide acting on a reported step's trains at the reef-sensitive pin.

What was changed: `pipeline/src/samara/beach/clean.py` (`find_reassignments`,
`hold_reassigned_partitions`), called from `samara.beach.days.assemble_days`
(`hold_reassignments=True`). The rule is in the module docstring and in the contract doc's
"Known input behaviour" paragraph. Model maths, pins and the Swift parity fixture are unchanged.
Tests: `pipeline/tests/test_beach_clean.py` with the raw slice
`pipeline/tests/fixtures/spike/marine_2027-01-01_03.json`.

Not changed: the settled re-split state (point 3). Dealing with it needs a model-side choice, for
example flagging hours where a pin's kJ changes several-fold between steps while the total height,
period and direction do not, or a wider directional spread for partitions; either would need the
Swift port to match.
