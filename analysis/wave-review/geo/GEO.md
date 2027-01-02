# Playa Sámara: geography and coastal physics behind the wave numbers

This is a read-only review. Every number below carries a tag saying where it came from:

- **[M]** measured, from the dataset named in brackets.
- **[C]** computed by a script in this folder. The inputs are named.
- **[E]** estimated. The method is stated.
- **[D]** descriptive, quoted or paraphrased from the cited URL.

**Projection.** Distances and bearings use a local equirectangular projection centred on 9.87 N, -85.52 E (`geo_lib.py`). Compared with true geodesic distances, the error is under about 0.5 % within 50 km. All bearings are compass degrees relative to true north. A swell bearing is the direction the swell comes **from**.

## Re-running

Run everything from `analysis/wave-review/geo/` (not from inside `data/`). All downloads are in `data/`, and the outputs are in `out/*.txt`.

```
python3 -I beach.py   data/osm_bay.json data/osm_coast_wide.json            > out/beach.txt
python3 -I bay.py     data/osm_bay.json data/osm_coast_wide.json            > out/bay.txt
python3 -I exposure.py data/osm_bay.json data/osm_coast_wide.json           > out/exposure.txt
python3 -I bathy.py points out/bathy_points.txt      # point list used for the GEBCO query
python3 -I bathy.py analyse data/osm_bay.json data/osm_coast_wide.json data/gmrt.tif data/srtm15plus.csv data/gebco_00.json data/gebco_01.json > out/bathy.txt
python3 -I shoal.py 14 17 34                                                > out/shoal.txt
python3 -I climate.py data/om_hist.json                                     > out/climate.txt
python3 -I mosaic.py data/tiles data/osm_bay.json data/mosaic_crop.png 9.855 9.884 -85.545 -85.500
TZ_LEVEL=16 python3 -I mosaic.py data/tiles16 data/osm_bay.json data/mosaic16.png 9.8585 9.8775 -85.5375 -85.5075
```

`reef_est.py` holds the reef patches, digitised by eye. `pdftext.py` is a crude PDF text extractor.

### Data used

| File | Source | Fetched | Resolution and notes |
|---|---|---|---|
| `osm_coast_wide.json` | Overpass, `natural=coastline` | tonight | bbox 9.0–10.9 N, -86.3 to -84.6. 537 ways. |
| `osm_bay.json` | Overpass | tonight | Reef, shoal, rock, cape, bay, beach, seamark and place features for the bay. |
| `osm.json`, `osm2.json`, `gmrt.tif`, `om_hist.json`, `sf_*.html` | Copied from `/workspace/cr-conditions-app/carrillo/data/` | earlier | |
| `gmrt.tif` | GMRT | earlier | Grid spacing 0.00055° (about 60 m). Covers -85.60 to -85.40, 9.78–9.95. The grid spacing is not the resolution of the source data. |
| `srtm15plus.csv` | NOAA CoastWatch ERDDAP `srtm15plus` v1 | tonight | 15″ (about 460 m). |
| `gebco_00.json`, `gebco_01.json` | GEBCO 2020 via api.opentopodata.org | tonight | 15″ (about 460 m). 181 points. |
| `tiles/` (z15, about 4.8 m/px) and `tiles16/` (z16, about 2.4 m/px) | Esri World Imagery | tonight | One undated image, with a visible seam at -85.5225. Used only to locate whitewater. |

## Q1. Shoreline

**Method.** I joined OSM coastline ways 431125168 and 431125167 into one chain (the mapped low-water line, source "PGS;Bing") and densified it every 10 m. I clipped it to the points nearest the two ends of the OSM beach polygon (way 54645026). I then fitted a principal-axis (PCA) line to the points in a 500 m along-shore window. The seaward normal is whichever perpendicular has water 150 m out. In the imagery, the OSM coastline sits about 50–100 m seaward of the dry sand.

**Extent.**

| Item | Value | Tag |
|---|---|---|
| West end | 9.87547, -85.53394 | [M OSM beach polygon] |
| East end | 9.86759, -85.50706 | [M OSM beach polygon] |
| Length along the coastline | 3.72 km | [C] |
| Straight chord between the ends | 3.07 km, bearing 106° | [C] |

**Which end is which.** OSM places the neighbourhoods differently from the task brief:

- **West end:** Cangrejal (9.8781, -85.5346). Río Lagarto reaches the sea at about 9.878, -85.534.
- **East end:** Matapalo I and II (9.8805, -85.5167 and 9.8745, -85.5105). Río Mala Noche reaches the sea at about 9.874, -85.515.
- The east end runs toward Punta Indio and Isla Chora.
- Río Buenavista and Playa Buenavista are outside the bay, about 1.5 km further west, at -85.55.

So "Matapalo/Cangrejal end" in the brief mixes the two ends.

**Shore-normal bearings (the direction the beach faces, seaward).** The beach is a tight crescent, so the bearing changes along it. All values [C].

| Window (500 m) | Centre | Faces |
|---|---|---|
| West end | 9.8757, -85.5316 | 129° (SE) |
| Town, nearest the OSM "Sámara" village node | 9.8792, -85.5272 | **159° (SSE)** |
| Designer's beach point 9.8826, -85.5257 | 9.8798, -85.5251 | 170° (S) |
| Apex, s = 1.25–1.5 km along the beach | 9.8799, -85.523 | 175–186° (S) |
| East end | 9.8700, -85.5089 | 242° (WSW) |
| Perpendicular to the whole-beach chord | | **196° (SSW)** |

The brief's "faces roughly SSW" is true only for the beach as a whole (196°). The town section faces SSE to S (159–175°). The bearing rotates steadily from 130° at the west end to 240° at the east end (see the 250 m table in `out/beach.txt`).

## Q2. The bay

**Headlands** (from OSM coastline vertices).

- **West headland:** 9.87282, -85.54183 [M]. OSM gives it no name. It is a low rocky shore running west along about 9.873 N.
- **East headland:** the south tip of Punta Indio, at 9.85972, -85.50725 [M].
  - The name comes from an OSM node tagged `natural=peak` "Punta Indio" at 9.8638, -85.5067, plus "Hacienda Punta Indio" on the same landmass.
  - OSM also has a "Calle Punta El Indio" near Carrillo (-85.47), so the name may be used loosely.
  - Two small OSM islets lie just off the tip, at 9.8595, -85.5052 and 9.8586, -85.5034.

**Mouth and bay shape.**

| Item | Value | Tag |
|---|---|---|
| Mouth chord | 4.06 km, bearing 111° | [C] |
| Mouth opening faces | 201° (SSW) | [C] |
| How far the shore sits behind the mouth chord (maximum) | 1.59 km | [C] |
| OSM `natural=bay` node "Bahía Sámara" | 9.8714, -85.5204 | [M] |

**Isla Chora** (OSM way 19778929, source SINAC 2019; also an OSM wildlife-refuge relation).

| Item | Value | Tag |
|---|---|---|
| Centroid | 9.8617, -85.5146 | [M] |
| Extent | 9.8601–9.8633 N, -85.5159 to -85.5130 | [M] |
| Size | 311 m (E–W) × 346 m (N–S), 5.7 ha | [C] |
| Position from the town beach point | 2.38 km at 145° | [C] |
| Gap to the Punta Indio mainland | 267 m | [C] |

It sits inside the mouth chord, at the south-east corner of the bay, and is not on the reef line.

**Reef.** OSM has no `natural=reef`, `shoal` or `bare_rock` feature and no seamark in the bay [M].

- OSM way 469791216 is an untagged, closed `natural=coastline` loop in mid-bay: 9.8683–9.8713 N, -85.5301 to -85.5261, 439 m wide E–W, 6.9 ha.
- In the imagery that loop has no vegetation and waves breaking over it. I treat it as an awash reef patch that was mis-tagged as an island [E from imagery].

From whitewater in one image, I digitised a broken reef line at about 9.867–9.873 N [E, ±30–50 m; whitewater depends on the tide and swell when the image was taken]:

| Segment | What it is | Size or gap | Tag |
|---|---|---|---|
| West shore to R1 | West gap | 120 m | [E] |
| R1 (-85.5336 to -85.5324) | West patches | 130 m wide | [E] |
| R1 to R2 | Gap | 295 m | [E] |
| R2 | The OSM loop | 440 m wide | [E] |
| **R2 to R3** | **Central channel, dark water, no breaking** | **950 m** | [E] |
| R3 (-85.5178 to -85.5137) | East patches | 450 m wide | [E] |
| R3 to east shore | Gap | 380 m | [E] |
| R3 to Isla Chora | Gap | 390 m (rocks R4 sit 290 m SSW of R3) | [E] |
| Isla Chora to mainland | Channel east of Chora | 267 m | [C from OSM] |

- The whole line runs about 2.3 km at bearing 108°. About 1.0 km of it shows breaking [E].
- Distance from the town beach point to the reef: R2 is 1.05 km at 188°, R1 is 1.07 km at 216°, and R3 is 1.71 km at 132° [C from the estimated positions].
- The guidebook figure of "a reef about a kilometre out" agrees with this [D, Rough Guides].

## Q3. Straight-line swell windows (`exposure.py`)

**Method.** I cast a ray every 1°. A bearing counts as "open" if the ray travels at least 20 km without crossing the OSM coastline. I ran three scenarios:

- **S1:** land only. Includes Isla Chora and the islets, and excludes the reef loop 469791216.
- **S1osm:** OSM exactly as mapped, with the loop counted as land.
- **S2:** S1 plus every reef patch I estimated, with the gaps between patches left open.

Beach start points are 50 m seaward of the coastline. All sectors are [C].

**Three cautions for reading the table:**

- Rays from the beach hit the beach's own curving shore very quickly, at 63–500 m for bearings of 240° and beyond.
- Energy also reaches the beach by refraction and diffraction, which a straight-line test ignores. So "closed" means "needs strong bending or passes over reef".
- The old cell point lies **on land**, about 159 m inland, so no window is defined for it.

| Point | S1 land | S1osm | S2 with reef | 188° | 215° | 270–300° |
|---|---|---|---|---|---|---|
| Beach, town section (faces 159°) | 149–227 (81°) | 149–174, 200–227 | 149–174, 200–208, 215 (38°) | open; blocked by R2 in S1osm and S2 | open; a sliver in S2 | **blocked** (land 60–130 m away) |
| Beach apex (faces 180°) | 159–240 (86°) | 159–195, 219–240 | 159–195 (43°) | open | open in S1 only | blocked |
| Beach east end (faces 242°) | 197–206, 222–275 | | 197–206, 243–257 | blocked (Chora side) | blocked | 270 open; 280–300 blocked |
| Beach west end (faces 129°) | 134–203 | | 134–140, 169–191 | open | blocked | blocked |
| Outside the reef, 9.8650, -85.5225 | 124–283 (160°) | same | same | open | open | 270–280 open; 290 and 300 blocked (2.1–2.8 km) |
| **Old cell 9.875, -85.54166** | ON LAND | | | | | |
| **MFWAM / GFS 0.16° cell 9.8333, -85.5** | **97–291 (195°)** | same | same | open | open | 270–290 open; 300 blocked at 10.7 km |
| 0.25° cell 9.75, -85.5 | 69–321 (254°) | | | open | open | open |
| ECMWF-WAM probe cell 9.876977, -85.59439 | 103–289 (186°) | | | open | open | 270–280 open; 290 and 300 blocked |

**What this means.**

- The current model cell is open to swell from 97–291°. That is 2.4 times the width of the town beach's land-only window (149–227°) and about 5 times the width of the reef scenario (38°).
- W–WNW swell (270–300°) reaches the cell in a straight line up to 291°. It cannot reach the town beach in a straight line.
- Swell from 188° and 215° reaches every cell and reaches the beach past the land. Once the reef is included, 188° is blocked and 215° only just passes through the west gap.

## Q4. The model cells (`bathy.py`)

### Position and land

| Cell | Water? | Nearest coastline | To the town beach point | To outside the reef | MFWAM footprint (±0.0417°, 9.1 × 9.2 km) that is land |
|---|---|---|---|---|---|
| 9.875, -85.54166 | **No, on land** | 159 m at 138° | 1.65 km at 73° | 2.37 km at 118° | **49 %**. The footprint contains both the beach and the reef. |
| 9.8333, -85.5 | Yes | 2.73 km (the Punta Indio islets, at 352°) | **5.89 km at 330°** | 4.28 km at 325° | 11.5 %. The footprint edge is 0.47 km from the beach and contains the outside-the-reef point. |
| 9.75, -85.5 | Yes | 11.6 km | 14.6 km at 348° | 12.95 km at 349° | |

Land test: OSM parity on a 101 × 101 sample grid [C].

### Depth at the cell

| Cell | GMRT | GEBCO 2020 | SRTM15+ |
|---|---|---|---|
| 9.8333, -85.5 | −34 m | −14 m | −17 m |
| 9.875, -85.54 (the land point) | +44 m | +26 m | +38 m |
| 9.75, -85.5 | n/a | −83 m | −89 m |

All values [M].

**Mean depth over the wet part of the footprint** [M]:

| Footprint | GMRT | SRTM15+ | GEBCO 2020 (7 × 7 samples) |
|---|---|---|---|
| 9.8333, -85.5 | −38 m (18 % of wet samples read ≥ 0) | −45 m | −42 m |
| 9.875, -85.54 | −13 m (33 % of wet samples read ≥ 0) | −47 m | −59 m |

### Depth profile from the town beach (`out/bathy.txt`)

The datasets disagree badly inside about 3.5 km of the beach. **None of them resolves the bay or the reef**:

- GMRT puts the whole bay at **+1 to +3 m**, as if it were land.
- GEBCO and SRTM15+ show an implausible **100–200 m hole** 1–2.5 km off the beach, right where the reef is awash.

Further out the datasets converge only roughly, along 159°:

| Distance from the beach | GMRT | GEBCO 2020 | SRTM15+ |
|---|---|---|---|
| 4 km | −9.5 m | −18 m | −10 m |
| 6 km (near the cell) | −47 m | −10 m | −13 m |
| 10 km | −92 m | −79 m | −72 m |

Along 196° the three agree within a few metres from 5.5 km outward (about −36 m at 5.5 km, −94 to −97 m at 9–10 km).

**Conclusion:** the depth at the cell is somewhere between about 14 and 34 m [M, uncertain by a factor of 2]. A nautical chart would be needed to settle it.

### The "elevation: 72.0" in the Open-Meteo response

Every saved probe response reports `elevation: 72.0`, even though they resolve to five different cells (`data/probe/*.json`). The Carrillo history file, which came from a different request point, reports 0.0.

So the value is Open-Meteo's land-elevation lookup at the **requested point** (9.875, -85.54166), not a property of any wave cell. That is consistent with the request point being on land: OSM puts it 159 m inland, and GMRT and SRTM15+ read +44 m and +38 m there. **It says nothing about water depth.** [C/E]

## Q5. Idealised shoaling and breaking (`shoal.py`)

All of these are [C, idealised]. They are linear Airy theory with:

- the dispersion relation solved by Newton's method;
- group speed `Cg = nC`;
- energy-flux shoaling, where the height at depth h is the cell height scaled by the square root of (Cg at the cell ÷ Cg at h);
- breaking when `H ≥ 0.78 h`;
- H0 found by un-shoaling the cell height back to deep water;
- Komar–Gaughan: `H_b = 0.39 g^0.2 (T H0²)^0.4`.

**Wave properties at the cell.**

| T (s) | L0 (m) | At h = 14 m: h/L0 | At h = 34 m: h/L0 |
|---|---|---|---|
| 8 | 100 | 0.14 | 0.34 |
| 10 | 156 | 0.09 | 0.22 |
| 12 | 225 | 0.06 | 0.15 |
| 14 | 306 | 0.046 (shallow) | 0.11 |
| 16 | 400 | 0.035 (shallow) | 0.085 |

At the cell, every period is **intermediate depth**, except 14–16 s at 14 m, which count as shallow. Group speed at the cell is 7.5–10.5 m/s at 14 m and 6.8–13.9 m/s at 34 m.

**Breaker height on an open beach with no shelter** (shore-normal approach, cell depth 17 m). Each cell shows H_b by the 0.78 rule, then Komar–Gaughan in brackets:

| H at cell | T = 8 s | T = 10 s | T = 12 s | T = 14 s | T = 16 s |
|---|---|---|---|---|---|
| 0.5 m | 0.79 (0.87) | 0.85 (0.94) | 0.88 (0.99) | 0.90 (1.01) | 0.92 (1.03) |
| 0.75 m | 1.09 (1.21) | 1.17 (1.31) | 1.22 (1.36) | 1.25 (1.40) | 1.27 (1.42) |
| 1.0 m | 1.38 (1.52) | 1.48 (1.64) | 1.54 (1.72) | 1.58 (1.76) | 1.60 (1.79) |
| 1.5 m | 1.93 (2.10) | 2.06 (2.27) | 2.14 (2.37) | 2.19 (2.44) | 2.22 (2.48) |

- The breaker height works out to 1.3–1.8 times the height at the cell (Ks_b).
- With a cell depth of 34 m the result is 3–8 % higher; with 14 m, 0–3 % lower. Full tables are in `out/shoal.txt`.

**Refraction only** (Snell's law on straight, parallel depth contours; H0 = 1 m; all periods give nearly the same result):

| Deep-water angle to the shore-normal θ0 | 0° | 20° | 40° | 60° | 80° |
|---|---|---|---|---|---|
| Kr at breaking | 1.00 | 0.97 | 0.88 | 0.71 | 0.42 |
| H_b ÷ H_b at 0° | 1.00 | 0.98 | 0.90 | 0.76 | 0.50 |

Past about 80–90° there is no direct path to the shore.

Applied to the town section (faces 159°), this straight-contour idealisation gives:

- 188° swell is 29° off the normal, so H_b falls by about 5 %.
- 215° swell is 56° off, so about 20 %.
- 270° swell is 111° off, so it has no direct path.

These factors leave out the reef and the shallow bay, which are almost certainly the dominant losses.

## Q6. What the sources say

**Sámara**

- **Rough Guides** ([roughguides.com/costa-rica/samara](https://roughguides.com/costa-rica/samara)) [D]: "The long, gorgeous stretch of sand is protected by a reef about a kilometre out." It adds that the reef takes the Pacific's power out of the waves, and calls the surf good for beginners with some of the area's calmest water.
- **Frommers** [D, search snippet only; the page returned 403]: the waves are muffled by an offshore reef and the headlands on each side, which makes it a good place to learn.
- **Wannasurf** [D, search snippet only; the page returned a database error]: a beginner-to-intermediate longboard wave, with bigger surf out on the reef or the island.
- **Culture Trip** [D, search snippet only]: without swell and a high tide, the beach can be completely flat.
- **Surf-Forecast break guide** (`data/sf_Playa-Samara.html`, [surf-forecast.com/breaks/Playa-Samara](https://www.surf-forecast.com/breaks/Playa-Samara)) [D]: "an exposed beach and reef break that has fairly consistent surf". It gives the best swell as SSW, the best wind as N, and warns of "shallow outside reefs". It says December is clean 69 % of the time and "too small" only 3 %.
  - **This disagrees with the guidebooks.** Surf-Forecast's statistics appear to come from offshore model data, the same kind of data the app uses.
- **Scientific or official sources:** I found no CIMAR, UCR or SINAC reef study of Sámara or Isla Chora. Two searches turned up only work on Bahía Culebra and Papagayo. OSM shows Isla Chora as a wildlife refuge, with SINAC as the source.

**Carrillo**

- **World Beach Guide** ([worldbeachguide.com](https://www.worldbeachguide.com/costa-rica/playa-carrillo.htm)) [D]: "fairly sheltered by rocky headlands making the surf somewhat smaller than other spots on the coast".
- **Rough Guides** [D]: safe for swimming, with a reef to snorkel.
- **Tico Times** [D, search snippet only; the page redirected]: says a reef at the bay mouth produces 7–8 ft waves in a good swell.
- **Bookaway** [D, search snippet only]: sends beginners to Sámara and experienced surfers to Carrillo.

**Where sources disagree:**

- Some call Carrillo the calmer place to swim; others say its reef has the bigger surf.
- Surf-Forecast calls Sámara "exposed" and "consistent"; the guidebooks call it protected and calm.

## Q7. Regional swell climate

**Published sources [D]:**

- Surf-industry sources (Witch's Rock Surf Camp, via search) describe:
  - South Pacific swell, 170–240°, as the main consistent source from about March to December;
  - North Pacific long-period swell, November to April;
  - steep 300°+ "Tehuano"-angle swell, November to April.
- The closest peer-reviewed source I could read is Lizano (2015, Rev. Biol. Trop. 63 Suppl. 1, [redalyc 44943930003](https://www.redalyc.org/pdf/449/44943930003.pdf)). It covers the South Pacific coast of Costa Rica, not Nicoya. From WAVEWATCH III reanalysis for 1997–2008, it reports offshore wave direction as 62 % SW, 33 % S and 3 % W.
- I could not retrieve Lizano (2007) "Climatología del viento y oleaje frente a las costas de Costa Rica". Both copies failed: core.ac.uk returned 403 and the UCR repository returned 500.
- The Papagayo offshore wind season (Dec–Mar, NE wind) is **not sourced here**.

**Computed from the app's own cell** [C, `climate.py`]. This uses the Open-Meteo marine best-match history at 9.8333, -85.5, hourly, 2022–2026.

| Season | Median primary-swell direction | Share inside the beach's land-only window (149–227°) | Share from W–WNW (260–300°) | Median Hs |
|---|---|---|---|---|
| Dec–Feb | 192–193° | 76–84 % | 9–16 % | 0.62–0.70 m |
| May–Oct | 191–200° | 73–94 % | 0–7 % | 0.90–0.98 m |

**So, for December:** about 12 % of hours have a W–WNW primary swell, which the beach cannot receive in a straight line. The large majority (76 %) comes from about 190°, which passes the land but runs straight into the mid-bay reef (R2, at 188° from the town beach). The geometry explains part of the "claimed powerful, was boring" problem:

- the cell's wider 97–291° window;
- WNW swell, in December–February only;
- the reef across the mouth, probably the main factor;
- the 1.6 km of shallow bay behind it.

No bathymetric dataset I could get resolves the reef and the bay, so I cannot give a modelled loss across the reef.
