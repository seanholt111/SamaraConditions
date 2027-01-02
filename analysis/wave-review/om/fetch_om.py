"""Fetch Open-Meteo Marine hourly history per wave model and per request point.

Usage: python3 -I fetch_om.py <data_dir>
Caches every raw response as JSON in <data_dir>/raw/; never re-downloads an existing file.
Writes tidy CSVs <data_dir>/<tag>.csv and <data_dir>/manifest.csv (resolved cells, first non-null date).
"""
import csv
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://marine-api.open-meteo.com/v1/marine"
UA = "wave-review/1.0"
APP_LAT, APP_LON = 9.875, -85.54166
VARS = [
    "wave_height", "wave_direction", "wave_period", "wave_peak_period",
    "wind_wave_height", "wind_wave_period", "wind_wave_direction", "wind_wave_peak_period",
    "swell_wave_height", "swell_wave_direction", "swell_wave_period", "swell_wave_peak_period",
    "secondary_swell_wave_height", "secondary_swell_wave_period", "secondary_swell_wave_direction",
    "tertiary_swell_wave_height", "tertiary_swell_wave_period", "tertiary_swell_wave_direction",
    "sea_level_height_msl",
]
MODELS = [None, "meteofrance_wave", "ncep_gfswave016", "ncep_gfswave025",
          "ecmwf_wam025", "ecmwf_wam", "gwam", "era5_ocean"]
YEARS = [("2022-01-01", "2022-12-31"), ("2023-01-01", "2023-12-31"), ("2024-01-01", "2024-12-31"),
         ("2025-01-01", "2025-12-31"), ("2026-01-01", "2027-01-01")]
RECENT = ("2026-10-01", "2027-01-01")
# (tag, lat, lon, cell_selection or None to omit)
ALT_POINTS = [
    ("alt_designer", 9.8826, -85.5257, "sea"),
    ("alt_carrillo", 9.8671847, -85.4839768, "sea"),
    ("alt_app_nocellsel", APP_LAT, APP_LON, None),
    ("alt_app_nearest", APP_LAT, APP_LON, "nearest"),
    ("alt_9.89_-85.56", 9.89, -85.56, "sea"),
    ("alt_9.875_-85.58", 9.875, -85.58, "sea"),
    ("alt_9.875_-85.56", 9.875, -85.56, "sea"),
    ("alt_9.9_-85.55", 9.9, -85.55, "sea"),
    ("alt_9.875_-85.54166_land", APP_LAT, APP_LON, "land"),
]


def url_for(lat, lon, start, end, model, cellsel, variables):
    q = [("latitude", lat), ("longitude", lon), ("hourly", ",".join(variables)),
         ("timezone", "America/Costa_Rica"), ("start_date", start), ("end_date", end)]
    if cellsel:
        q.append(("cell_selection", cellsel))
    if model:
        q.append(("models", model))
    return BASE + "?" + urllib.parse.urlencode(q, safe=",")


def get(url):
    for attempt in range(6):
        req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=90) as r:
                return r.status, r.read()
        except urllib.error.HTTPError as e:
            body = e.read()
            if e.code == 429:
                print("429, backing off 60 s", file=sys.stderr)
                time.sleep(60)
                continue
            return e.code, body
        except Exception as e:  # network hiccup
            print("error", e, "retrying", file=sys.stderr)
            time.sleep(10)
    return 0, b"{}"


def fetch(raw_dir, name, lat, lon, start, end, model, cellsel):
    path = os.path.join(raw_dir, name + ".json")
    if os.path.exists(path):
        with open(path) as f:
            return json.load(f)
    variables = list(VARS)
    while True:
        url = url_for(lat, lon, start, end, model, cellsel, variables)
        status, body = get(url)
        time.sleep(1.0)
        try:
            payload = json.loads(body)
        except Exception:
            payload = {"error": True, "reason": body[:300].decode("utf-8", "replace")}
        if status == 200:
            break
        reason = str(payload.get("reason", ""))
        bad = [v for v in variables if v in reason]
        print(f"{name}: HTTP {status}: {reason[:200]}", file=sys.stderr)
        if bad and len(variables) > 1:
            variables = [v for v in variables if v not in bad]
            continue
        payload = {"_status": status, "_url": url, **payload}
        with open(path, "w") as f:
            json.dump(payload, f)
        return payload
    payload["_url"] = url
    payload["_status"] = status
    with open(path, "w") as f:
        json.dump(payload, f)
    return payload


def main():
    data = sys.argv[1]
    raw = os.path.join(data, "raw")
    os.makedirs(raw, exist_ok=True)
    manifest = []
    jobs = []
    for m in MODELS:
        tag = m or "default"
        for s, e in YEARS:
            jobs.append((tag, f"{tag}_{s[:4]}", APP_LAT, APP_LON, s, e, m, "sea"))
    for tag, lat, lon, cs in ALT_POINTS:
        jobs.append((tag, f"{tag}_recent", lat, lon, RECENT[0], RECENT[1], None, cs))
    tidy = {}
    for tag, name, lat, lon, s, e, m, cs in jobs:
        p = fetch(raw, name, lat, lon, s, e, m, cs)
        h = p.get("hourly") or {}
        times = h.get("time") or []
        cols = {k: v for k, v in h.items() if k != "time"}
        nonnull_vars = [k for k, v in cols.items() if any(x is not None for x in v)]
        first = None
        last = None
        for i, t in enumerate(times):
            if any(cols[k][i] is not None for k in cols):
                first = first or t
                last = t
        manifest.append({
            "tag": tag, "chunk": name, "req_lat": lat, "req_lon": lon, "cell_selection": cs or "",
            "model": m or "", "start": s, "end": e, "status": p.get("_status"),
            "res_lat": p.get("latitude"), "res_lon": p.get("longitude"), "elevation": p.get("elevation"),
            "n_hours": len(times), "first_nonnull": first, "last_nonnull": last,
            "nonnull_vars": "|".join(nonnull_vars), "reason": str(p.get("reason", ""))[:200],
        })
        rows = tidy.setdefault(tag, {})
        for i, t in enumerate(times):
            rec = rows.setdefault(t, {})
            for k, v in cols.items():
                rec[k] = v[i]
            rec["_res_lat"] = p.get("latitude")
            rec["_res_lon"] = p.get("longitude")
        print(f"{name}: status={p.get('_status')} cell=({p.get('latitude')},{p.get('longitude')}) "
              f"first={first} last={last} vars={len(nonnull_vars)}")
    with open(os.path.join(data, "manifest.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(manifest[0].keys()))
        w.writeheader()
        w.writerows(manifest)
    for tag, rows in tidy.items():
        colset = []
        for rec in rows.values():
            for k in rec:
                if k not in colset:
                    colset.append(k)
        with open(os.path.join(data, f"{tag}.csv"), "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["time"] + colset)
            for t in sorted(rows):
                w.writerow([t] + ["" if rows[t].get(k) is None else rows[t].get(k) for k in colset])


if __name__ == "__main__":
    main()
