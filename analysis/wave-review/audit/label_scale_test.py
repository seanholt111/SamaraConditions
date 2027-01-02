"""Does the app's wording depend on how big the waves actually are?

Takes the repo's frozen fixture week (data/hourly-all-days.csv, 11-17 Nov 2026), multiplies
EVERY swell height in the week by a factor, recomputes energy with the app's own energy_kj,
and runs the app's own assemble() (same code path as the live job: pinned_week=None).
Prints the wave word and calm window for each day at each scale.

Review-only. Run from the repo root:
    PYTHONPATH=pipeline/src .venv/bin/python analysis/wave-review/audit/label_scale_test.py
All numbers are COMPUTED by the unmodified pipeline code on scaled copies of the fixture.
"""
from __future__ import annotations

import copy
import json
from datetime import datetime

from samara.build import CR, ROOT, assemble, extrema_from_noaa, hours_from_all_days, stamp
from samara.energy import energy_kj

SCALES = [0.25, 0.5, 1.0, 2.0, 3.0]


def load():
    days = hours_from_all_days(ROOT / "data" / "hourly-all-days.csv", ROOT / "data" / "this-week-daily.csv")
    noaa = json.loads((ROOT / "data" / "noaa_hilo_fixture.json").read_text())
    extrema = extrema_from_noaa([{"t": r["t"], "ft": float(r["v"]), "type": r["type"]} for r in noaa["predictions"]])
    return days, extrema


def scaled(days, k):
    out = copy.deepcopy(days)
    for hours in out:
        for h in hours:
            h["swell_m"] *= k
            h["energy_offshore_kj"] = energy_kj(h["swell_m"], h["swell_period_s"])
    return out


def clock(iso: str) -> str:
    t = datetime.fromisoformat(iso)
    return f"{(t.hour - 1) % 12 + 1}:{t.minute:02d}{'a' if t.hour < 12 else 'p'}"


def main() -> None:
    days, extrema = load()
    as_of = datetime(2026, 11, 11, 5, 2, tzinfo=CR)
    feeds = {n: {"as_of": stamp(as_of), "ok": True, "source": n} for n in ("forecast", "marine", "imn", "tides")}
    docs = {}
    for k in SCALES:
        docs[k] = assemble(scaled(days, k), extrema, [], feeds, as_of, pinned_week=None)
    print("Every wave in the week multiplied by k. Height in m is the week median swell; kJ are the app's numbers.\n")
    print(f"{'k':>5} {'Hs med':>7} {'Q1':>7} {'median':>7} {'Q3':>7} {'calm line':>9} | wave word per day (Wed..Tue)")
    for k in SCALES:
        w = docs[k]["week"]
        words = " ".join(f"{d['wave_word']:<6}" for d in docs[k]["days"])
        print(f"{k:5.2f} {w['hs_median_m']:7.2f} {w['energy_q1_kj']:7.1f} {w['energy_median_kj']:7.1f} {w['energy_q3_kj']:7.1f} {w['calm_threshold_kj']:9.1f} | {words}")
    print("\nCalm windows (what the Sea ribbon and the Today header print):")
    for k in SCALES:
        cells = []
        for d in docs[k]["days"]:
            spans = d["calm_windows"]
            cells.append(" + ".join(f"{clock(s['start'])}-{clock(s['end'])}" for s in spans) if spans else "no calm")
        print(f"{k:5.2f} | " + " | ".join(cells))
    print("\nFriday 13 Nov at each scale (the day the unscaled week calls 'big'):")
    for k in SCALES:
        d = docs[k]["days"][2]
        hrs = [h for h in d["hours"] if 6 <= datetime.fromisoformat(h["time"]).hour <= 17]
        hs = sorted(h["swell_m"] for h in hrs)[len(hrs) // 2]
        shore_max = max(h["energy_shore_kj"] for h in hrs)
        print(f"  k={k:4.2f}: daytime swell ~{hs:.2f} m, day median {d['energy_median_kj']:7.1f} kJ, max shore {shore_max:7.1f} kJ -> 'Waves {d['wave_word']}'")


if __name__ == "__main__":
    main()
