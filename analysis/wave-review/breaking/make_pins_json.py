"""Write the machine-readable pins.json for the report.

  .venv/bin/python -I breaking/make_pins_json.py pins/pins_geometry.json breaking/pins_input.json breaking/out <pins.json>
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import model  # noqa: E402

geo = {p["id"]: p for p in json.load(open(sys.argv[1]))["pins"]}
pins = json.load(open(sys.argv[2]))["pins"]
outdir = Path(sys.argv[3])
ex = json.load(open(outdir / "examples.json"))
scale = json.load(open(outdir / "kj_scale.json"))
R = model.PARAMS["tide_scale"][1]
doc = {
    "generated": "2027-01-01 (America/Costa_Rica)",
    "status": "analysis estimate, not used by the app; see BREAKING-AND-BATHYMETRY.md",
    "tags": {"M": "measured", "C": "computed from measured inputs", "E": "estimated"},
    "units": {"angles": "degrees clockwise from north; swell directions are where the swell comes FROM",
              "distances": "feet from the waterline", "tide": "feet on the app's Puntarenas tide table"},
    "tide_scale": {"value": R, "range": list(model.PARAMS["tide_scale"][:3:2]),
                   "meaning": "real tide height at this coast = value x the Puntarenas table height [C]"},
    "example_days": ex["examples"], "example_tides_ft": ex["tides_ft"],
    "pins": [],
}
for p in pins:
    g = geo[p["id"]]
    prof = p["profile"]
    s_true = prof["tanb_table_frame"] * R
    rows = [r for r in ex["rows"] if r["pin"] == p["key"]]
    examples = {}
    for r in rows:
        examples.setdefault(r["example"], {})[r["tide"]] = {
            "tide_ft": r["tide_ft"], "breaker_height_ft": r["breaker_ft"],
            "breaker_height_ft_range": [r["breaker_ft_lo"], r["breaker_ft_hi"]],
            "break_depth_ft": r["break_depth_ft"],
            "break_distance_ft": r["break_dist_ft"],
            "break_distance_ft_range": [r["break_dist_ft_lo"], r["break_dist_ft_hi"]],
            "set_wave_break_distance_ft": r["set_wave_dist_ft"],
            "iribarren": r["iribarren"], "breaker_type": r["type"], "plain_words": r["plain"],
            "kj_at_model_cell": r["kj_cell"], "kj_direction_weighted": r["kj_pin"], "kj_at_beach": r["kj_beach"],
        }
    doc["pins"].append({
        "id": p["id"], "key": p["key"], "name": p["name"], "beach": p["beach"],
        "lat": p["lat"], "lon": p["lon"], "on_osm_way": p["osm_way"], "how_chosen": g["why"],
        "moved_from_nominal_m": g["moved_m"],
        "alongshore_from_west_end_m": round(p["alongshore_from_west_end_m"]),
        "shore_normal_deg": round(p["shore_normal_deg"], 1), "shore_normal_pm_deg": round(p["shore_normal_pm_deg"], 1),
        "shore_normal_source": "[C] line fit to the OSM coastline (pins/pins.py)"
                               + ("; averaged with the imagery reading [E]" if p["key"] == "samara_north" else ""),
        "window_deg": p["sectors_land"], "window_clear_of_reef_deg": p["sectors_clear"],
        "window_source": "[C] 1-degree straight-line ray sweep from 50 m off the pin, open = no land within 20 km; "
                         "reef/rock lines digitised by eye from one image [E]",
        "slope": round(s_true, 4), "slope_one_in": round(1 / s_true),
        "slope_table_frame": prof["tanb_table_frame"], "slope_table_frame_16_84": [prof["tanb_16"], prof["tanb_84"]],
        "slope_levels_covered_table_ft": [round(prof["z_min_table_m"] / 0.3048, 1), round(prof["z_max_table_m"] / 0.3048, 1)],
        "slope_source": f"[C] {prof['source']}, {prof['n_scenes']} scenes 2019-2026; true slope = table-frame slope x "
                        f"{R} tide scale; realistic uncertainty about +-25%",
        "slope_bend": prof.get("segments_note"),
        "local_height_factor": p["k_local"],
        "reef_crest_m_above_local_tide_zero": p["reef_crest_m"],
        "kj_at_beach_fixed_scale": {k: v for k, v in scale["pins"][p["key"]].items() if k.startswith("kj_beach")},
        "kj_scale_period": scale["period"],
        "examples": examples,
    })
json.dump(doc, open(sys.argv[4], "w"), indent=1, ensure_ascii=False)
print("wrote", sys.argv[4], len(doc["pins"]), "pins")
