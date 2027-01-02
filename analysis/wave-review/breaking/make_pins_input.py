"""Join the measured pin geometry (pins/pins_geometry.json), the satellite
beach-profile fits (sat/profiles_summary.csv) and the per-pin choices in
breaking/assumptions.json into the one input file the model reads.

  .venv/bin/python -I breaking/make_pins_input.py pins/pins_geometry.json sat/profiles_summary.csv \
        breaking/assumptions.json breaking/pins_input.json [breaking/out/calibration.csv]

Two passes: first without the calibration file (local factor 1.0) to run
calibrate.py, then with it.
"""
import csv
import json
import sys

geo = json.load(open(sys.argv[1]))
sat = {r["id"]: r for r in csv.DictReader(open(sys.argv[2]))}
assume = json.load(open(sys.argv[3]))
# optional 5th argument: breaking/out/calibration.csv -> calibrated local factors replace the placeholders
calib = {r["pin"]: r for r in csv.DictReader(open(sys.argv[5]))} if len(sys.argv) > 5 else {}
KEYS = {"P1": "samara_north", "P2": "samara_town", "P3": "samara_south",
        "P4": "carrillo_west", "P5": "carrillo_middle", "P6": "carrillo_east"}
out = {"note": "built by breaking/make_pins_input.py; geometry [C] from OSM (pins/), beach slope [C] from Sentinel-2 "
               "waterlines (sat/), local factor and reef level per breaking/assumptions.json",
       "pins": []}
for p in geo["pins"]:
    key = KEYS[p["id"]]
    a = assume["pins"][key]
    t = sat[a["sat_transect"]]
    k_local = dict(a["k_local"])
    if key in calib and calib[key].get("k_mid"):
        c = calib[key]
        k_local = {"lo": float(c["k_lo"]), "mid": float(c["k_mid"]), "hi": float(c["k_hi"]),
                   "source": f"fitted to Sentinel-2 whitewater extent on transect {c['transect']}, {c['n']} scenes "
                             "(breaking/calibrate.py)"}
        if float(c["measured_share_ge20m"]) < 0.15:
            # surf zone almost never reaches the 20 m detection limit: the fit is an upper bound
            k_local["lo"] = round(0.5 * k_local["mid"], 2)
            k_local["source"] += "; upper bound only (surf zone rarely reaches the 20 m detection limit)"
    normal = a.get("shore_normal_deg", p["shore_normal_recommended_deg"])
    land = [[s["from_deg"], s["to_deg"]] for s in p["window_land_only"]["sectors"]]
    clear = [[s["from_deg"], s["to_deg"]] for s in p["window_with_reef"]["sectors"]]
    prof = {
        "source": f"Sentinel-2 waterline positions against Puntarenas tide, transect {t['id']} (sat/profiles_summary.csv)",
        "sat_transect": t["id"], "n_scenes": int(float(t["n_used"])),
        "tanb_table_frame": float(t["tanb"]), "tanb_16": float(t["tanb_16"]), "tanb_84": float(t["tanb_84"]),
        "z_min_table_m": float(t["z_min_m"]), "z_max_table_m": float(t["z_max_m"]),
        "rms_x_m": float(t["rms_x_m"]), "x_at_z0_m": float(t["x_at_z0_m"]),
    }
    # a bend in the measured stretch is used only where the fit strongly supports it (delta-BIC > 10)
    if t.get("seg2_dBIC") not in (None, "", "nan") and float(t["seg2_dBIC"]) > 10:
        prof["segments_table"] = [[prof["z_max_table_m"], float(t["seg2_zb"]), float(t["seg2_up"])],
                                  [float(t["seg2_zb"]), prof["z_min_table_m"], float(t["seg2_lo"])]]
        prof["segments_note"] = f"two slopes, bend at {t['seg2_zb']} m on the tide table (delta-BIC {t['seg2_dBIC']})"
    if "sub_factor" in a:
        prof["sub_factor"] = a["sub_factor"]
    out["pins"].append({
        "id": p["id"], "key": key, "name": a["name"], "beach": p["beach"],
        "lat": p["lat"], "lon": p["lon"], "osm_way": p["osm_way"],
        "alongshore_from_west_end_m": p["alongshore_from_west_end_m"],
        "shore_normal_deg": normal,
        "shore_normal_pm_deg": a.get("shore_normal_pm_deg", p["shore_normal_spread_deg"]),
        "shore_normal_osm": {k: v["bearing"] for k, v in p["shore_normal_deg"].items()},
        "shore_normal_image_deg": p["image_estimates"].get("image_shore_normal_deg"),
        "sectors_land": land, "sectors_clear": clear,
        "k_local": k_local, "reef_crest_m": a["reef_crest_m"], "profile": prof,
        "image_estimates": p["image_estimates"],
    })
json.dump(out, open(sys.argv[4], "w"), indent=1)
for p in out["pins"]:
    print(p["key"], p["shore_normal_deg"], p["sectors_land"], p["sectors_clear"], p["profile"]["sat_transect"],
          p["profile"]["tanb_table_frame"], p["k_local"])
