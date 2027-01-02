"""Fetch the raw Open-Meteo Marine inputs for the spike check, one file per wave model.

Usage:  python3 -I fetch.py <data_dir> [start] [end]
Defaults: 2026-12-05 .. 2027-01-08 at the app's marine point (9.875, -85.54166, cell_selection=sea).
Never re-downloads a file that already exists in <data_dir>; delete it to refresh.
The files saved next to this script (data/) were fetched on 2027-01-02 (Costa Rica).
"""
import json
import os
import sys
import time
import urllib.parse
import urllib.request

BASE = "https://marine-api.open-meteo.com/v1/marine"
LAT, LON = 9.875, -85.54166
VARS = [
    "wave_height", "wave_direction", "wave_period", "wave_peak_period",
    "wind_wave_height", "wind_wave_period", "wind_wave_direction",
    "swell_wave_height", "swell_wave_period", "swell_wave_direction", "swell_wave_peak_period",
    "secondary_swell_wave_height", "secondary_swell_wave_period", "secondary_swell_wave_direction",
    "tertiary_swell_wave_height", "tertiary_swell_wave_period", "tertiary_swell_wave_direction",
]
MODELS = ["meteofrance_wave", "ecmwf_wam025", "ncep_gfswave016", "ncep_gfswave025", "gwam", "era5_ocean"]


def url_for(model, start, end):
    q = [("latitude", LAT), ("longitude", LON), ("hourly", ",".join(VARS)),
         ("timezone", "America/Costa_Rica"), ("start_date", start), ("end_date", end),
         ("cell_selection", "sea"), ("models", model)]
    return BASE + "?" + urllib.parse.urlencode(q, safe=",")


def main():
    out = sys.argv[1]
    start = sys.argv[2] if len(sys.argv) > 2 else "2026-12-05"
    end = sys.argv[3] if len(sys.argv) > 3 else "2027-01-08"
    os.makedirs(out, exist_ok=True)
    for model in MODELS:
        path = os.path.join(out, f"{model}.json")
        if os.path.exists(path):
            print("have", path)
            continue
        url = url_for(model, start, end)
        req = urllib.request.Request(url, headers={"User-Agent": "spike-check/1.0"})
        with urllib.request.urlopen(req, timeout=90) as r:
            payload = json.loads(r.read())
        if payload.get("error"):
            print(model, "error:", payload.get("reason"))
            continue
        payload["_url"] = url
        payload["_fetched_at"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
        with open(path, "w") as f:
            json.dump(payload, f, separators=(",", ":"))
        print("wrote", path)
        time.sleep(1)


if __name__ == "__main__":
    main()
