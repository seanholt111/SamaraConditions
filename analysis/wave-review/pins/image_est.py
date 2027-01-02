"""Hand-entered [E] estimates read by eye from Esri World Imagery (one undated mosaic; tide, swell and season at capture
UNKNOWN). z17 crops data/v17_P*.png (1.18 m/px, normal drawn with 50 m ticks) and z16 views data/v16_sam_front.png
(2.66 m/px) and data/v16_car_front.png (2.35 m/px) with normal and +-30 deg lines to 1.5 km.
Positions are metres along the pin's recommended shore-normal, relative to the OSM coastline (0); negative = landward.
Typical reading error +-10-15 m at z17, +-30 m at z16, plus any imagery georeferencing offset (not assessed)."""
EST = {
 'P1': dict(
    vegetation_line_m=-210, dry_wet_boundary_m=-150, waterline_m=-55, uncertainty_m=20,
    image_shore_normal_deg=130, image_shore_normal_unc_deg=7,
    whitewater_lines_m=[[-60, -40]],
    front_normal='Only a thin shore-break/swash line at about -60 to -40 m. Seaward of it, uniform dark water with no breaking and no visible bottom features along the normal out to 1.5 km; the nearest breaking on or near the normal is the R3 patch group about 1.6-1.7 km ESE (just past 1.5 km).',
    front_pm30='-30 deg (86 deg): dark inner-bay water, no breaking to 1.5 km. +30 deg (146 deg): no breaking until the east tail of the mid-bay reef loop (OSM way 469791216) at about 0.9 km. Outside the +-30 deg cone: whitewater on rocks 100-250 m SW along the shore (west-end rocks) and the R1 reef patches 0.4-0.6 km SSW.',
    first_reef_or_rock_in_cone_m=900, first_reef_note='+30 deg edge only (the mid-bay loop); none along the normal within 1.5 km',
    hazards_image='West-end rock outcrops with whitewater ~100-250 m SW along the shore; Rio Lagarto estuary tidal flat/channels begin ~110 m NE of the pin along the shore and run to ~360 m NE (this is where the river actually crosses the beach; the OSM river end is drawn at +313 m). Large open brown field behind the beach (by eye only; not identified as the Campo Ferial in any data).',
    boats='none seen'),
 'P2': dict(
    vegetation_line_m=-185, dry_wet_boundary_m=-125, waterline_m=-95, uncertainty_m=15,
    image_shore_normal_deg=159, image_shore_normal_unc_deg=5,
    whitewater_lines_m=[[-110, -80]],
    front_normal='Shore break/swash at about -110 to -80 m (i.e. the OSM line is ~90 m out in the water). Seaward: uniform dark water, no breaking, along the normal to 1.5 km. The normal runs down the central channel just east of the mid-bay reef loop.',
    front_pm30='+30 deg (187 deg) crosses the west part of the mid-bay loop (whitewater in image) at about 0.9-1.05 km; +15 deg crosses it at ~1.05 km; -30 deg (127 deg) reaches the R3 breaking patches at ~1.4-1.5 km. No rock or breaker line inside 0.85 km in the cone.',
    first_reef_or_rock_in_cone_m=900, first_reef_note='+30 deg edge (mid-bay loop); none on the normal within 1.5 km',
    hazards_image='Rio Lagarto estuary flat begins ~140 m west along the shore; no rocks within 500 m; busy town beach.',
    boats='none seen in the z17 crop'),
 'P3': dict(
    vegetation_line_m=-150, dry_wet_boundary_m=-105, waterline_m=-20, uncertainty_m=15,
    image_shore_normal_deg=221, image_shore_normal_unc_deg=5,
    whitewater_lines_m=[[-25, -15]],
    front_normal='Thin swash line at the waterline only. Seaward: light turquoise water over what looks like sand bottom, with pale and dark mottled patches (one darker patch ~40-60 m out just left of the normal: seagrass, rock or shadow, cannot tell) to ~0.5 km; a faint whitewater streak at ~0.6-0.65 km (estimated patch R3/R4 area); whitewater on the rocks NE of Isla Chora at ~1.1-1.3 km.',
    front_pm30='+30 deg (248 deg) passes the R3 breaking patches at ~0.5-0.6 km. -30 deg (188 deg): shallow turquoise water toward Punta Indio, rocks along that shore beyond ~0.8 km.',
    first_reef_or_rock_in_cone_m=500, first_reef_note='R3 patches on the +30 deg side ~0.5 km; on the normal ~0.63 km (estimated patch -6 in reef_est.py)',
    hazards_image='Several small boats moored 60-250 m offshore to the WSW/SW; no rocks or stream mouths within 500 m along the shore (Rio Mala Noche ~610 m NW; rocky shore starts ~700 m SE).',
    boats='about 6-10 small boats/moorings 60-250 m out'),
 'P4': dict(
    vegetation_line_m=-115, dry_wet_boundary_m=-35, waterline_m=-15, uncertainty_m=15,
    image_shore_normal_deg=123, image_shore_normal_unc_deg=5,
    whitewater_lines_m=[[-20, 0]],
    front_normal='Swash/shore break at -20 to 0 m (OSM line at its seaward edge). Seaward: turquoise water over light (sandy-looking) bottom to ~100 m, then deeper blue-green; no breaker line along the normal to 1.5 km. Mid-bay curly foam streaks at ~0.6-0.8 km are drifting foam, not a fixed break.',
    front_pm30='+13 deg (138 deg): one small isolated whitewater patch (~20 m) at ~255 m (9.8654,-85.4977): possible rock/shoal or a single broken wave. +30 deg (155 deg): the west-entrance whitewater band (carrillo_reef.py -101) at ~0.5-0.7 km; brownish mottled (rock/sand?) nearshore zone 100-150 m S near the rock platform. -30 deg (95 deg): open bay, no breaking.',
    first_reef_or_rock_in_cone_m=255, first_reef_note='isolated small whitewater patch at +13 deg; continuous band at +30 deg from ~0.5 km',
    hazards_image='West rock platform ~280 m S along the shore (sand continues to chain s~9300); Quebrada Sangrado mouth 200 m N.',
    boats='none seen'),
 'P5': dict(
    vegetation_line_m=-85, dry_wet_boundary_m=-45, waterline_m=-25, uncertainty_m=10,
    image_shore_normal_deg=184, image_shore_normal_unc_deg=4,
    whitewater_lines_m=[[-25, 20], [35, 45]],
    front_normal='Widest surf band of the six pins: continuous whitewater from -25 to about +20 m (OSM line in the middle of it), a faint second line at ~+40 m. Beach cusps at the dry/wet boundary. Seaward: turquoise, no bottom features or breaking along the normal to 1.5 km except drifting foam streaks at ~1.0-1.3 km.',
    front_pm30='A darker mottled patch ~170 m SE (~130 deg, outside the cone): rock, seagrass or deeper water, unknown. +30 deg (216 deg) reaches the west-entrance whitewater band at ~1.1-1.4 km; -30 deg (156 deg) reaches the SE point rocks at ~1.5 km.',
    first_reef_or_rock_in_cone_m=1130, first_reef_note='+30 deg edge (west entrance band); nothing on the normal within 1.5 km',
    hazards_image='Unnamed drain mouth ~100 m E; Quebrada Dormilona mouth ~460 m W; no rocks within 500 m along the shore.',
    boats='none seen'),
 'P6': dict(
    vegetation_line_m=-105, dry_wet_boundary_m=-60, waterline_m=-35, uncertainty_m=15,
    image_shore_normal_deg=255, image_shore_normal_unc_deg=10,
    whitewater_lines_m=[[-35, 35]],
    front_normal='Surf/swash band from the waterline (-35 m) to about +35 m (OSM line inside it). Seaward: green-turquoise water with no breaker line or visible rock along the normal until the west-entrance whitewater band at ~1.5 km. I could not confirm the "pale patch 100-150 m SW" of CARRILLO-RESEARCH.md as a distinct feature.',
    front_pm30='-30 deg (220 deg): open bay entrance, no breaking to 1.5 km. +30 deg (280 deg): open bay to the west beach (~1.4 km), no breaking.',
    first_reef_or_rock_in_cone_m=1500, first_reef_note='west entrance band on the normal at ~1.5 km',
    hazards_image='Quebrada Bermudez lagoon/outlet crossing the sand 80-100 m S; dark rocks ~170-200 m S at the OSM coastline spike; rocky SE point beyond ~300 m S.',
    boats='none seen'),
}
