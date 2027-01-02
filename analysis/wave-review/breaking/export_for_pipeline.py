"""Export the review model's pin inputs, uncertainty draws and parity vectors
for the Build 5 pipeline and Swift ports.

Run from the repo root with the review venv (needs pandas):
  analysis/wave-review/.venv/bin/python -I analysis/wave-review/breaking/export_for_pipeline.py

Writes
  pipeline/src/samara/beach/data/pins.json    trimmed pin inputs + fixed reference kJ
  pipeline/src/samara/beach/data/draws.json   the 400 uncertainty draws (seed 20270101)
  ios/SamaraCore/Tests/SamaraCoreTests/Resources/beach-parity.json
                                              hindcast inputs and expected outputs
The draws are the exact values model.run_pin() draws, in the same order, so a
port that reads them reproduces the review model's 10th-90th percentile range
without sharing numpy's random generator.  Energies are exported on the
textbook constant (rho g^2 H^2 T^2 / (32 pi)), i.e. this model's kJ.
"""
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))
import model  # noqa: E402
import wavephys as wp  # noqa: E402
from tide import TideTable  # noqa: E402

SEED = 20270101
N = model.N_DRAWS
SHORT = {"samara_north": "Sámara N", "samara_town": "Sámara town", "samara_south": "Sámara S",
         "carrillo_west": "Carrillo W", "carrillo_middle": "Carrillo mid", "carrillo_east": "Carrillo E"}
HINDCAST = ROOT / "pipeline" / "tests" / "fixtures" / "hindcast"
PARITY_DAYS = ["2026-12-31", "2027-01-01"]


def r(a, nd=6):
    return [None if not np.isfinite(x) else round(float(x), nd) for x in np.asarray(a, float)]


def main():
    src = json.load(open(HERE / "pins_input.json"))["pins"]
    scale = json.load(open(HERE / "out" / "kj_scale.json"))
    # ratio textbook / constant in wavephys.  wavephys.K_APP is the textbook
    # constant since Build 5, so this is 1.0; kept so the export stays right
    # whichever constant wavephys carries.
    ratio = (wp.RHO * wp.G ** 2 / (32 * np.pi) / 1000.0) / wp.K_APP
    # out/kj_scale.json was computed before Build 5 on the old 16 pi app
    # constant, so its kJ are halved here (not re-derived from K_APP)
    scale_ratio = 0.5

    pins_out, draws_pins, common = [], {}, None
    for p in src:
        prof = p["profile"]
        pr = {k: prof[k] for k in ("tanb_table_frame", "z_min_table_m", "z_max_table_m", "segments_table", "sub_factor")
              if k in prof}
        s = scale["pins"][p["key"]]
        pins_out.append({
            "id": p["id"], "key": p["key"], "name": p["name"].split(" (")[0], "short_name": SHORT[p["key"]],
            "beach": p["beach"], "lat": p["lat"], "lon": p["lon"],
            "shore_normal_deg": p["shore_normal_deg"], "shore_normal_pm_deg": p.get("shore_normal_pm_deg", 0.0),
            "sectors_land": p["sectors_land"], "sectors_clear": p["sectors_clear"],
            "k_local": {k: p["k_local"][k] for k in ("lo", "mid", "hi")},
            "reef_crest_m": {k: p["reef_crest_m"][k] for k in ("lo", "mid", "hi")},
            "profile": pr,
            "reference_kj": {k: round(s["kj_beach_" + k] * scale_ratio, 2) for k in ("q1", "median", "q3", "p90")},
        })
        # the same sequence of draws as model.run_pin
        rng = np.random.default_rng(SEED)
        dr = {k: model.draw(k, N, rng) for k in model.PARAMS}
        kl = p["k_local"]
        kloc = rng.triangular(kl["lo"], kl["mid"], kl["hi"], N)
        sfp = prof.get("sub_factor")
        subf = model.draw((sfp["lo"], sfp["mid"], sfp["hi"], "lognorm"), N, rng) if sfp else dr["sub_factor"]
        rc = p["reef_crest_m"]
        crest = rng.triangular(rc["lo"], rc["mid"], rc["hi"], N)
        nsd = p.get("shore_normal_pm_deg", 0.0)
        noise = np.array([rng.normal(0, nsd) for _ in range(N)])
        if common is None:
            common = {k: r(v, 9) for k, v in dr.items() if k != "sub_factor"}
        draws_pins[p["key"]] = {"k_local": r(kloc, 9), "sub_factor": r(subf, 9), "reef_crest_m": r(crest, 9),
                                "normal_noise_deg": r(noise, 9)}

    data = ROOT / "pipeline" / "src" / "samara" / "beach" / "data"
    data.mkdir(parents=True, exist_ok=True)
    json.dump({
        "version": 1,
        "note": "Model inputs per pin, from analysis/wave-review/breaking/pins_input.json. reference_kj = fixed "
                "year-round reference values of the daily beach kJ on the textbook constant.",
        "reference": {"period": scale["period"], "rule": scale["rule"], "tide_table_m": 1.4},
        "pins": pins_out,
    }, open(data / "pins.json", "w"), ensure_ascii=False, indent=1)
    json.dump({
        "version": 1, "seed": SEED, "n": N,
        "note": "Uncertainty draws of the review model (model.run_pin), in draw order. common: shared by all pins; "
                "pins: per-pin draws. normal offset of draw i = common.normal_offset_deg[i] + pins[key].normal_noise_deg[i].",
        "common": common, "pins": draws_pins,
    }, open(data / "draws.json", "w"), separators=(",", ":"))

    # parity vectors: both hindcast days, all six pins, all 24 hours
    marine = pd.DataFrame(json.load(open(HINDCAST / "marine_fresh.json"))["hourly"])
    marine["time"] = pd.to_datetime(marine.time)
    tt = TideTable(ROOT / "data" / "tides-puntarenas-2026-2027.json")
    cases = []
    for date in PARITY_DAYS:
        df = marine[marine.time.dt.strftime("%Y-%m-%d") == date].reset_index(drop=True)
        assert len(df) == 24
        tide_ft = tt.height_ft(df.time)
        trains = {}
        for name, pre in (("swell", "swell_wave"), ("swell2", "secondary_swell_wave"), ("windsea", "wind_wave")):
            trains[name] = {"h": r(df[pre + "_height"]), "t": r(df[pre + "_period"]), "dir": r(df[pre + "_direction"])}
        for p in src:
            res = model.run_pin(p, df, tide_ft * model.FT, seed=SEED)
            c, pc = res["central"], res["pct"]
            mid = model.one_run(p, model.trains_from_frame(df), np.full(24, 1.4), **model.central_kwargs(p))
            mask = (df.time.dt.hour >= 6) & (df.time.dt.hour <= 21)
            btype = []
            for xi, d, hb in zip(c["xi_b"], c["dist_m"], c["hb_m"]):
                if not np.isfinite(xi):
                    btype.append("flat")
                elif xi < 0.4:
                    btype.append("spilling")
                elif xi <= 2.0:
                    btype.append("shore_dump" if d < 50 * model.FT else "plunging")
                else:
                    btype.append("surging")
            cases.append({
                "pin": p["key"], "date": date, "times": list(df.time.dt.strftime("%Y-%m-%dT%H:%M")),
                "tide_table_ft": r(tide_ft, 9), "trains": trains,
                "expect": {
                    "kj": r(c["kj_beach"] * ratio, 9), "kj_offshore": r(c["kj_cell"] * ratio, 9),
                    "breaker_m": r(c["hb_m"], 9), "break_m": r(c["dist_m"], 9),
                    "break_m_p10": r(pc["dist_m_p10"], 9), "break_m_p90": r(pc["dist_m_p90"], 9),
                    "iribarren": r(c["xi_b"], 9), "breaker_type": btype,
                    "kj_ref_daily": round(float(np.median(mid["kj_beach"][mask])) * ratio, 9),
                },
            })
    out = ROOT / "ios" / "SamaraCore" / "Tests" / "SamaraCoreTests" / "Resources" / "beach-parity.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    json.dump({"note": "Review-model outputs (textbook kJ) for the two hindcast days; generated by "
                       "analysis/wave-review/breaking/export_for_pipeline.py", "seed": SEED, "cases": cases},
              open(out, "w"), separators=(",", ":"))
    print("wrote", data / "pins.json", data / "draws.json", out)


if __name__ == "__main__":
    main()
