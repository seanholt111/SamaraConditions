# Nearshore bathymetry survey: Sámara and Carrillo (0–500 m)

Accessed 2027-01-01. Tags: [M] stated by the source, [C] my arithmetic, [E] my estimate. The one-row-per-source table is `sources.csv`. Saved texts are in `data/`: the IHO 2024 report, three Keck papers, the ICT atlas PDF and text, CoastSat polygons and README, and the CoastSeg bounding boxes.

## Bottom line
- **No official chart resolves the bay.** Costa Rica makes no charts of its own. US NGA acts as primary charting authority, but no formal agreement exists. NGA and UKHO produce charts and ENCs only for selected ports (IHO technical visit, Aug 2024; `data/iho_cr_tv_2024.txt`).
- **Charts covering this coast are small scale.** NGA 21550 (1:300,000, ed. 1 1985) and NGA 21560 (1:300,000). UKHO 1021 is 1:750,000.
- **No harbour or approach plan exists** for Bahía Sámara or Puerto Carrillo.
- **Best existing depths:** the SINAMOT (UNA) tsunami model for Sámara (site MS5) used high-resolution surveyed bathymetry. It came from the authors and/or IMARES-UCR, and some of it is owned by MOPT. The paper says: "the bathymetric data has several owners and restricted use". It is available on request only (Chacón-Barrantes et al. 2025, Geosciences 15(10):396).
- **Only measured slope found for either beach:** Playa Carrillo, "a consistent slope of ~2°" (≈3.5 %, or 1:29 [C]). Hand level and stadia rod, June–July 2013, ±0.2 m (Prescott 2014, Keck Symposium, p.4).
- **Sámara has only a qualitative description:** "pendiente muy suave" (ICT Atlas de Playas, Fig. G-26, p.52).
- **Global slope datasets do not cover Costa Rica.** This includes CoastSat Pacific Rim v1.7, Vos 2020 and CoastSeg v2.0, which I checked in the files themselves [C].

## A. Charts
- **NGA 21550, Cabo Velas to Cabo Blanco.** 1:300,000, published 1985, $21 print-on-demand (East View). One vendor says NGA has cancelled it.
- **NGA 21560, Punta Guiones to Punta Burica.** 1:300,000 (DNC catalogue snippet; dnc.nga.mil returned HTTP 503).
- **NGA 21546, Puntarenas and Puerto Caldera.** 1:15,000, ed. 4, 2012. This is the nearest harbour-scale chart.
- **UKHO charts.** UKHO 1021 is 1:750,000, ed. 2, Dec 2016 (Weilbach). UKHO 2497 Golfo de Nicoya is 1:150,000.
- **Free viewing.** I found no free NGA scans. NGA says foreign-water DNC libraries are not public "due to foreign copyright restrictions". The DNC product is being replaced by ENCs on a restricted portal, with sunset on 1 Oct 2026.
- **ENC cells.** IC-ENC and PRIMAR cell lists and prices were not found (not verified).
- **Sounding spacing.** At 1:300,000 the printed soundings sit roughly 1–3 km apart [E: typical 3–10 mm spacing on paper]. So nothing falls inside 500 m of the beach.
- **Age.** All chart data predate the 2012 uplift.

## B. Recreational apps
- **Viewers.** Navionics and C-MAP web viewers need JavaScript, so I could not see any contours inside the bays (not verified). I did not scrape tiles.
- **Navionics price.** $39.99–$99.99/yr by region, from a competitor's guide (secondary source).
- **C-MAP price.** The app costs about $14.99–$19.99/yr. Genesis Social is free and Genesis Edge is $99/yr (C-MAP page).
- **Savvy Navvy price.** £45 or £85/yr.
- **Licences.** The Garmin/Navionics EULA page text did not load, and the C-MAP EULA returned 403. So I have not read what either licence says about extraction. Assume extraction and redistribution are prohibited [E].

## C. Institutions and contacts (institutional pages only)
- **SINAMOT, Universidad Nacional (Heredia), Physics Dept.** Ask for the Sámara MS5 model grid, its resolution, datum and survey date, and who owns it. They were the corresponding author in Geosciences 2025.
- **IMARES-UCR and MOPT División Marítimo Portuaria.** They own the surveys.
- **CIMAR-UCR.** Holds the digitised charts. Its MIO-CIMAR forecasts are at miocimar.ucr.ac.cr.
- **IGN/SNIT** (snitcr.go.cr). Land contours are 10 m at 1:5,000 and 2 m at 1:1,000 (2010 production). No bathymetry service was found.
- **SINAC, Área de Conservación Tempisque.** A commission is planning management of Isla Chora. No published plan or map was found.
- **ICT atlas.** The atlas cites a CNE-2012 aerial survey at 1 m resolution, which could be an imagery source (ask CNE).
- **Coastal zoning plans.** No approved plan regulador was found for Sámara or Carrillo. Sámara falls under Nicoya; Carrillo is reportedly under Hojancha (JICA table).

## D. Science numbers (exact citations)
- **Prescott, C. (2014), Keck 27th Symposium, "Relationship between beach morphology and coseismic coastal uplift".**
  - Carrillo slope is ~2° and consistent, with two berms (p.4).
  - Across all beaches, the slope is 2–8° near MSL and steepens to 4–12° at the berm (p.3).
  - Geomorphic uplift from berm offsets runs from 0.46 m (San Juanillo) to 1.15 m at Carrillo (p.4). That is about twice the GPS value.
  - Elevations are referenced to MSL using the daily tide curve; uncertainty is ±0.2 m.
- **Marshall et al. 2013, quoted in the Keck overview (p.2).** "Playa Carrillo is the site of maximum observed geomorphic uplift (0.7 m)".
- **Martini (2014), Keck.** The Carrillo mortality band was "minimum-limiting", meaning uplift exceeded the organisms' vertical range.
- **Proyecto Corales, Sámara.** Corals are placed about 10 m deep. This comes from a La República search snippet only.
- **No bathymetry found.** I found none for Isla Chora or the Sámara reef in CIMAR or Rev. Biol. Trop. 2025 (that issue covers Culebra and Papagayo).

## E. Satellite
- **Band-ratio SDB.** Median absolute error is about 0.4 m for 0–5 m in clear water (Caballero & Stumpf, via a search summary). Turbid water causes false shoaling. The method needs calibration depths, which the family's wading data could supply.
- **S2Shores.** RMSE 6–9 m, and it works only in about 10–100 m of water. Not usable here.
- **ICESat-2 ATL24.** Version 3, Oct 2018 to present. About 0.5 m RMS (Parrish 2019, secondary summary). The depth limit is about 1 Secchi depth.
- **Commercial SDB.** TCarta and EOMAP sell per km², but I found no published price.

## F. Field methods
Tide-correct everything with the NOAA Puntarenas 9684403 predictions. Best days are 23–26 Jan 2027, with lows of about −0.8 to −1.15 ft between 09:10 and 11:30.

**Intertidal slope at Carrillo.** On a ~2° beach, a 1 m tide drop exposes about 29 m of beach [C: 1/tan 2°].

**Recommended family protocol:**
1. **Fix a landmark** on each beach pin.
2. **Emery-profile from the landmark to the waterline** at the spring low, taking about 45 minutes with 2 adults.
3. **Wade the line to chest depth.** Use a marked pole, or a handheld sounder where the water is more than 0.8 m deep. Record phone GPS and clock time at each point.
4. **Repeat the waterline-distance tape** at 3–4 tide stages.

**Sounders and sonar:**
- DepthTrax minimum is 2.5 ft; Vexilar LPS-1 minimum is 1.8 ft.
- The Deeper PRO+ 2 reads from 15 cm, has GPS, reaches 100 m from shore and exports CSV.
- Use sonar from a SUP only in calm conditions, beyond the break, with an adult and no kids in the water nearby.

**Drones.** The DGAC says no flights within 8 km of an aerodrome without permission. Carrillo aerodrome (MRCR) is 3.0–5.8 km from Sámara and less than 1 km from Playa Carrillo, so recreational drone mapping of both beaches is effectively not allowed.

## G. Precedents
- **CoastSat datasets.** These are GeoJSON transects with slope attributes under CC BY 4.0, which is a good format model for the app. Use 100 m transects, plus attributes for slope, orientation and tidal range.
- **CoastSnap.** Fixed phone-cradle photo stations, rectified with surveyed ground control points (Harley et al. 2019).
- **Surfline and MSW.** Their per-site formats are not public (not verified).
