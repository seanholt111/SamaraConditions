# Sentinel-2 waterline profiles and surf-zone width (Sámara, Carrillo)

Tags: [M] measured (dataset), [C] computed (script), [E] estimated (method stated).

## Data
- Sentinel-2 L2A COGs from Earth Search STAC (`sentinel-2-c1-l2a` preferred, `sentinel-2-l2a` fills gaps). MGRS tile **16PFR**, UTM 16N (EPSG:32616). 16PFS stops at northing 1,090,200, south of the bay, so it is not used. Overpass is 16:20 UTC (10:20 local) every time.
- 264 acquisition dates (2019-01 to 2026-12) have tile cloud < 40 %. 230 pass the SCL corridor screen; 137 are used (the rest are mostly sun-glinted, see below). Only an 680 x 360 px (6.8 x 3.6 km) window is read per band and cached as `data/win/*.npy` (about 590 MB).
- DN offset: `earthsearch:boa_offset_applied` is honoured. c1 items carry no flag but still contain the +1000 offset (checked on clear water).
- Tide: NOAA CO-OPS 9684403 Puntarenas, 6-min predictions, MLLW, linear between points (`data/tide/`).
- Waves: `../om/data/default.csv` (Open-Meteo, local time, nearest hour; from 2022 only).
- Depth control for SDB, read-only: `../depth/out/csb_points.csv`, `../depth/out/icesat2_points.csv` (another helper's products).

## Method, in brief
1. `transects.py` builds transects from -200 to +800 m about the OSM coastline, every 200 m along Sámara (S*), Carrillo (C*) and the Carrillo SW stretch (CSW*, added later). Normals come from a PCA of the coastline within ±250/±200 m. The old pins are S_town, S_W500, S_E500, C_W200, C_mid and C_Epin. The final pins **P1–P6** (kind `pin6`) use the exact points and normals from `../pins/pins_geometry.json`.
2. `coreg.py` measures scene-to-median shifts on inland edges: median 0.9 m, 90th percentile 2.9 m [C]. Shifts are applied when the correlation peak is > 0.5. Absolute geolocation against OSM is not checked (Sentinel-2 spec is about 5 m).
3. `waterline.py` samples bands bilinearly every 2 m. It detects the crossing with six variants and keeps all of them in `waterlines.csv`.
   - The **primary is `ndwi25`**: an NDWI threshold set 25 % of the way from the local sand level to the bay-water level.
   - Why this one: zoomed chips (`quicklooks/*_town.png`) show that MNDWI and NIR lock onto the wet/dry-sand line, 20–30 m landward of the water. MNDWI has the lowest scatter, but that low scatter is misleading. Otsu-NDWI sits at the seaward edge of the swash/shorebreak foam on surf days. `ndwi25` follows the landward edge of the swash water film and is within about one pixel of Otsu-NDWI on calm days.
   - Otsu-NDWI is kept as the alternative (`profiles_ndwi.json`).
   - QA: glint (bay SWIR1 > 0.035) drops about 75 scenes, mostly in the wet season. Cloud/shadow uses SCL in a window from -60 to +150 m around the line, because SCL calls bright sand "cloud" and wet sand "shadow". Crossings also need persistence and contrast.
4. `profile.py` regresses x on z (x is the noisy variable). It fits a linear model, a continuous two-segment model (BIC, supported if ΔBIC > 6) and 0.25 m bin medians. It runs 1000 scene bootstraps and the sensitivity splits: dry (Dec–Apr) vs wet, calm (Hs < 0.8 m) vs swell (Hs ≥ 1 m).
5. `surf.py` uses this whitewater test: NIR > bay background + max(0.03, 6σ), blue > background + 0.03, (B−R)/(B+R) > −0.08 and SWIR1 < 0.06. The last two reject exposed reef rock and wet sand.
   - Inner band: foam connected to the shoreline, with gaps up to 20 m allowed. Outermost: the last foam within 500 m, excluding 60 m around reef patches.
   - Widths under 20 m are written as `<20`.
   - Reef patches come from `../geo/reef_est.py` plus OSM loop 469791216. 'yes' means ≥ 3 px and ≥ 5 % of the buffer is white; 'strong' means ≥ 20 %.
6. `sdb.py` computes the Stumpf ratio ln(1000B)/ln(1000G), median over 34 calm, clear scenes. It is calibrated on CSB pixels shallower than 10 m (r = −0.89, RMS 1.1 m), and ICESat-2 A/B points are held out as a check (bias −0.23 m, RMS 1.0 m).
7. `upper.py` finds the vegetation line (NDVI ≥ 0.3 for 20 m) and the brightest dry sand per transect.
8. `summarize.py` writes per-section tables; `tide_check.py` compares NOAA subordinate stations.

## Caveats
- **Tide frame.** All slopes use Puntarenas-predicted heights. NOAA's open-coast subordinates (Bahía Culebra TWC0349, Puerto Herradura TWC0345) are Puntarenas × 1.000, −2 to −6 min, which is not an independent check. The depth helper's ICESat-2 sea-surface fit gives local ≈ 0.76 × Puntarenas, and Open-Meteo gives 0.82 ×. If that is right, true tan β ≈ 0.78 × the values here, and "metres uncovered per foot of tide" ≈ 1.28 × the values here (Puntarenas-frame feet). Timing error adds scatter.
- The waterline is not still-water level. It includes set-up and swash: `ndwi25` is near the upper swash edge, Otsu-NDWI near its lower edge. They differ by about 15 m in x (median), and Otsu slopes are 0–25 % steeper. Treat this as a systematic ±10–15 % on slope, on top of the tide scale.
- 10 m pixels: the edge position is ±10 m per scene. Fit scatter (RMS in x) is 6–12 m at good transects.
- Seasonal bias: 85 % of usable scenes are dry season (wet-season scenes are glinted). Wet-season fits (n = 14–17) are about 5–10 % flatter, and at 1 m elevation the waterline sits 0–14 m further landward. That is suggestive, not conclusive.
- Unusable transects:
  - S0000 is the river mouth and rocks.
  - S2800 crosses the intertidal reef platform (exposed at −0.4 m).
  - S2600 is marginal.
- Below −0.39 m (the lowest tide at the 10:20 overpass) and above +2.30 m, nothing is measured. SDB is [E] with about 1 m RMS, and it reads 1.2–1.7 m too deep right at the low-tide waterline. Use it for shape only within about 100 m of shore.
- Surf widths are daytime snapshots (10:20 local) and censored below 20 m. Wave data exist only from 2022 (about 90 scenes), mostly Hs 0.8–1.1 m. Only 7 scenes have Hs ≥ 1.1 m.

## Re-run (from `analysis/wave-review/sat/`, all with `../.venv/bin/python -I`)
```
stac_search.py data          # STAC items -> data/stac_*.json
transects.py                 # transects.csv
scenes.py                    # tides, SCL screen -> data/scenes_all.json (cached windows reused)
fetch_bands.py 0.4 nir green swir16 red blue
coreg.py                     # data/coreg.json
waterline.py                 # waterlines.csv, scenes.csv, data/sampled.npz
profile.py ; profile.py ndwi # profiles.json / profiles_summary.csv (+ _ndwi alternative)
surf.py                      # surf_width.csv, reef_breaking.csv
summarize.py                 # sections.json, surf_summary.csv, reef_summary.csv, reef_table.csv
sdb.py                       # sdb_profiles.csv, sdb.json, sdb_control_pixels.csv
upper.py                     # upper_beach.csv
tide_check.py                # NOAA subordinate-station comparison (prints)
quicklook.py SCENE_ID ...    # chips; QL_UP=10 QL_BOX=town:661400,662500,1092150,1092650 for zoom
```
