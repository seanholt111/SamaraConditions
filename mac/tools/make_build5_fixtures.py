#!/usr/bin/env python3
"""Deterministic generator for the Build 5 bundled fixtures (Job B, iPhone UI).

Writes, in the real Build 5 contract shape (`BeachesFile`, docs/DATA-CONTRACT-build5.md;
both files validate against pipeline/schema/beaches.schema.json):
    ios/SamaraConditions/Resources/beaches-v2.fixture.json       (kind "forecast", 7 days
                                                                  from 2027-01-02, with `week`)
    ios/SamaraConditions/Resources/beaches-history.fixture.json  (kind "history", 29 days
                                                                  2026-12-05 .. 2027-01-02)

EXAMPLE DATA ONLY. Apart from the tide extrema, the static pin data and two hindcast
day-time windows (below), every number here is an illustrative value made up to tell the
same story as the Build 5 design boards (home-v6/send-pick.jpg,
build5-assets/send-week-build5.jpg) so that UI screenshots resemble them. They are NOT
model output, NOT a forecast and NOT a measurement, and no threshold in this script is a
science threshold. The contract has no validation block; the app shows "Example data" on
every layer because the snapshot comes from the bundled fixture (FixtureBeachProvider).
The `sources[].provider` strings say "fixture: example data" as well.

Static pin data (ids, keys, names, coordinates, shore normals, windows, local factors,
reference kJ) and the model constants are copied from the published docs/beaches.json of
2027-01-02. The short names are the design-board ones ("Car E"), kept for the screenshots.

Real inputs used as-is
  * Tide highs/lows: the bundled NOAA CO-OPS 9684403 (Puntarenas) prediction table,
    ios/SamaraConditions/Resources/tides-puntarenas-2026-2027.json. Hourly tide_ft is a
    cosine interpolation between those extrema.
  * Hindcast daylight windows (06:00-18:00) from cr-conditions-app/hindcast:
      carrillo-east-2027-01-01-hourly.csv -> pin 6 on 2027-01-01
      samara-town-2026-12-31-hourly.csv   -> pin 2 on 2026-12-31
    kj = kj_beach / 2 (the CSV uses the old 2x constant; the textbook 32*pi value is
    half), break_ft_p10/p50/p90 = break_dist_ft_p10 / break_dist_ft / break_dist_ft_p90,
    breaker_type from the CSV, tide_ft = tide_table_ft, wind = wind_speed_10m /
    wind_gusts_10m / wind_direction_10m. Hours outside the CSV are synthetic and faded
    to join the CSV edge values.
  * Sunrise / sunset: NOAA solar-position equations for 9.88 N, -85.53 E, UTC-6.

Made-up model-input columns (swell_*, swell2_*, windsea_*, kj_offshore, temp_c, rh_pct,
breaker_ft, iribarren, ref_kj) are filled only so the files are complete; the app does not
draw them. tide_ft / table_ft are the Puntarenas table; tide_real_ft / real_ft = 0.78 x table.

kJ values are on the textbook (32*pi) scale, i.e. half the numbers printed on the
Round 6 boards (board 7.8 kJ -> 3.9 kJ), matching the Rev 2 spec copy ("3.9 kJ",
kjScaleMax 8). Set KJ_BOARD_SCALE = 2.0 to reproduce the board numbers instead.

Fixture labelling rule (illustrative, borrowed from the hindcast write-up, not an app
threshold): break p50 under 50 ft -> shore_dump, under 72 ft -> plunging, else spilling.

Deliberate edge cases (spec Rev 2 / 2b), to exercise the UI:
  * pin 6, 2027-01-02 20:00: kj 31 (19:00 12, 21:00 11), an off-scale night value for the
    fixed-axis clamp and "▲ 31 kJ" cap label (mirrors the known Open-Meteo artifact);
  * pin 6, 2026-12-19: a daylight peak of about 12.5 kJ, so the History cap shows;
  * pin 1, 2026-12-09 01:00-02:00: "flat" (kj 0.2, break 0 ft);
  * pin 4, 2027-01-05 12:00-14:00: "surging" around the 13:31 high tide.
As in the contract, summary.peak_kj is the 24-hour peak (so pin 6 on Jan 2 reads 31 kJ
there) and min_kj / max_kj are daylight-only (hours 06..18 inclusive); the app derives its
DAYLIGHT peak from the hourly kj, so the 20:00 value never sets the day's number.
Pin 6 on 2027-01-02 shore-dumps 15:00-18:00 (4 hours, so the 4 PM scrub shows a dump)
around the 16:28 low tide, and not at 10:00.

Python 3 standard library only; fixed seed; same output every run.

Usage: python3 mac/tools/make_build5_fixtures.py [--hindcast-dir DIR] [--out-dir DIR]
"""

import argparse
import csv
import json
import math
import os
import random
from datetime import date, datetime, timedelta, timezone

SEED = 20270102
KJ_BOARD_SCALE = 1.0  # 1.0 = textbook scale (Rev 2). 2.0 = Round 6 board numbers.
TZ = timezone(timedelta(hours=-6))
LAT, LON = 9.88, -85.53
GENERATED_AT = "2027-01-02T10:15:00-06:00"
FORECAST_DAYS = [date(2027, 1, 2) + timedelta(days=i) for i in range(7)]
# Past days Dec 5 .. Jan 1 drive the seeded story (do not change: the random draws depend
# on it). The history FILE also carries the run date, Jan 2, as the real one does.
HISTORY_DAYS = [date(2026, 12, 5) + timedelta(days=i) for i in range(28)]
HISTORY_FILE_DAYS = HISTORY_DAYS + [FORECAST_DAYS[0]]
TIDE_REAL_SCALE = 0.78  # contract model.tide_scale.mid

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RES = os.path.join(REPO, "ios", "SamaraConditions", "Resources")
TIDE_TABLE = os.path.join(RES, "tides-puntarenas-2026-2027.json")
DEFAULT_HINDCAST = "/workspace/cr-conditions-app/hindcast"

# Six pins. "id" is the pin number 1..6 used inside this script; the file gets "P1".."P6".
# Names, coordinates and the static fields below are copied from docs/beaches.json
# (2027-01-02); short names are the design-board ones.
PINS = [
    {"id": 1, "name": "Sámara north end", "short_name": "NW", "lat": 9.876198, "lon": -85.531248},
    {"id": 2, "name": "Sámara town center", "short_name": "Town", "lat": 9.879045, "lon": -85.527758},
    {"id": 3, "name": "Sámara south end", "short_name": "SE", "lat": 9.871714, "lon": -85.510179},
    {"id": 4, "name": "Carrillo west end", "short_name": "Car W", "lat": 9.867149, "lon": -85.499279},
    {"id": 5, "name": "Carrillo middle", "short_name": "Car M", "lat": 9.87095, "lon": -85.490952},
    {"id": 6, "name": "Carrillo east end", "short_name": "Car E", "lat": 9.867202, "lon": -85.483922},
]
PIN_STATIC = {
    1: dict(key="samara_north", beach="samara", shore_normal_deg=123,
            open_window_deg=[[136, 209]], clear_window_deg=[[136, 145], [174, 193]],
            local_factor={"lo": 0.26, "mid": 0.4, "hi": 0.66},
            reference_kj={"q1": 3.3, "median": 5.05, "q3": 7.9, "p90": 11.25}),
    2: dict(key="samara_town", beach="samara", shore_normal_deg=156.7,
            open_window_deg=[[136, 137], [147, 225]],
            clear_window_deg=[[136, 137], [147, 171], [197, 206], [213, 214]],
            local_factor={"lo": 0.22, "mid": 0.34, "hi": 0.5},
            reference_kj={"q1": 3.2, "median": 4.5, "q3": 6.4, "p90": 8.9}),
    3: dict(key="samara_south", beach="samara", shore_normal_deg=218.3,
            open_window_deg=[[183, 196], [212, 272]], clear_window_deg=[[183, 196], [225, 236]],
            local_factor={"lo": 0.15, "mid": 0.3, "hi": 0.34},
            reference_kj={"q1": 2.65, "median": 4.05, "q3": 5.6, "p90": 7.8}),
    4: dict(key="carrillo_west", beach="carrillo", shore_normal_deg=124.8,
            open_window_deg=[[125, 178]], clear_window_deg=[[125, 157], [175, 178]],
            local_factor={"lo": 0.74, "mid": 0.84, "hi": 1.06},
            reference_kj={"q1": 2.9, "median": 5.1, "q3": 8.35, "p90": 11.85}),
    5: dict(key="carrillo_middle", beach="carrillo", shore_normal_deg=185.9,
            open_window_deg=[[161, 223]], clear_window_deg=[[161, 198]],
            local_factor={"lo": 0.34, "mid": 0.52, "hi": 0.72},
            reference_kj={"q1": 7.8, "median": 11.65, "q3": 18.95, "p90": 26.55}),
    6: dict(key="carrillo_east", beach="carrillo", shore_normal_deg=250.4,
            open_window_deg=[[199, 243], [249, 249]], clear_window_deg=[[205, 230]],
            local_factor={"lo": 0.58, "mid": 0.7, "hi": 0.92},
            reference_kj={"q1": 9.35, "median": 15.95, "q3": 27.95, "p90": 43.05}),
}
MODEL = {
    "name": "per-beach-breaking", "version": "5.0.0",
    "energy_formula": "rho*g^2*Hs^2*T^2/(32*pi)/1000", "energy_constant": 0.9812101433973811,
    "tide_scale": {"lo": 0.72, "mid": 0.78, "hi": 0.84},
    "reef_gamma": {"lo": 0.4, "mid": 0.55, "hi": 0.7},
    "reference_tide_table_m": 1.4, "daily_reference_hours": [6, 21], "daylight_hours": [6, 18],
    "iribarren_spilling_below": 0.4, "iribarren_plunging_to": 2.0, "shore_dump_within_ft": 50,
    "uncertainty_draws": 400, "range_percentiles": [10, 90], "breaker_types_assume_calm_air": True,
}

# Illustrative per-pin shape. kJ at an extreme = scale * swell(t) * (1 + k * tide_ft);
# break p50 at an extreme = b0 + b1 * tide_ft. (Made up to resemble the boards.)
PIN_SHAPE = {
    1: dict(scale=2.10 / (1 + 0.30 * 1.908), k=0.30, b0=64.0, b1=5.0),
    2: dict(scale=2.55 / (1 + 0.30 * 1.908), k=0.30, b0=66.0, b1=4.8),
    3: dict(scale=1.95 / (1 + 0.25 * 1.908), k=0.25, b0=60.0, b1=5.2),
    4: dict(scale=2.70 / (1 + 0.20 * 1.908), k=0.20, b0=56.0, b1=6.0),
    5: dict(scale=4.40 / (1 + 0.10 * 1.908), k=0.10, b0=46.0, b1=7.0),
    6: dict(scale=3.90 / (1 + 0.2316 * 1.908), k=0.2316, b0=50.0, b1=6.9),
}

# Relative swell size at local noon of each day (1.0 = Sat Jan 2).
FORECAST_SWELL = [1.0, 0.9, 0.8, 0.5, 0.62, 0.85, 0.95]

# Story overrides for the forecast week: (pin, "yyyy-mm-dd HH:MM" tide event) -> p50 or kJ.
P50_FIXED = {(6, "2027-01-02 16:28"): 31.0, (6, "2027-01-02 10:33"): 101.5}
KJ_FIXED = {(6, "2027-01-02 16:28"): 3.85, (6, "2027-01-02 10:33"): 7.15}
# Low-tide events tuned (by search) to give an exact number of shore_dump hours that day.
DUMP_TARGETS = {
    (6, "2027-01-03 17:31"): 2,
    (6, "2027-01-07 08:42"): 2,
    (6, "2027-01-08 09:19"): 4,
    (5, "2027-01-02 16:28"): 2,
    (5, "2027-01-08 09:19"): 1,
}
DUMP_FT, PLUNGE_FT = 50.0, 72.0
DAYLIGHT_HOURS = range(6, 19)  # 06:00..18:00 local, the Rev 2 "day peak" window

# Deliberate edge cases (see docstring). (pin, date) -> {hour: overrides}
KJ_SPIKES = {(6, "2027-01-02"): {19: 12.0, 20: 31.0, 21: 11.0}}
HISTORY_CAP_DAY = (6, "2026-12-19", 12.5)  # pin, date, daylight peak kJ
FLAT_HOURS = {(1, "2026-12-09"): (1, 2)}
SURGING_HOURS = {(4, "2027-01-05"): (12, 13, 14)}

# Bay-wide day shapes for the forecast week (from the Week board readouts).
FC_WBGT = dict(  # peak sun, 4 PM sun, 4 PM shade, morning cool-window end (h)
    peak=[31.6, 31.9, 30.8, 30.2, 31.1, 31.7, 32.0],
    sun16=[28.6, 28.7, 28.3, 28.1, 28.4, 28.7, 28.8],
    shade16=[25.7, 25.8, 25.7, 25.6, 25.7, 25.8, 25.8],
    morning=[8.5, 8.333, 8.75, 9.0, 8.583, 8.417, 8.25],
    night=[24.5, 24.6, 24.4, 24.3, 24.5, 24.6, 24.7],
)
FC_CLOUD = dict(peak=[38, 26, 44, 20, 30, 52, 24], rain=[8, 0, 12, 0, 0, 18, 0],
                at=[16.0, 15.0, 15.5, 14.5, 15.0, 15.5, 14.5])
FC_UV = [10.65, 11.0, 9.3, 11.1, 10.4, 9.1, 11.2]
FC_WIND = dict(base=[10.15, 10.6, 9.8, 10.8, 11.2, 10.4, 10.9],
               amp=[11.85, 9.5, 6.5, 8.0, 7.2, 9.6, 10.2],
               dir0=[46.8, 50.0, 44.0, 55.0, 52.0, 47.0, 49.0])


# ---------------------------------------------------------------- helpers

def iso(dt):
    return dt.strftime("%Y-%m-%dT%H:%M:%S-06:00")


def local(d, hour=0.0):
    return datetime(d.year, d.month, d.day, tzinfo=TZ) + timedelta(hours=hour)


def hours_since_epoch(dt):
    return (dt - datetime(2026, 12, 1, tzinfo=TZ)).total_seconds() / 3600.0


def cosine_track(events, t):
    """events: sorted [(t_hours, value)]. Half-cosine between neighbours."""
    for (t0, v0), (t1, v1) in zip(events, events[1:]):
        if t0 <= t <= t1:
            phase = (t - t0) / (t1 - t0)
            return v0 + (v1 - v0) * (1 - math.cos(math.pi * phase)) / 2
    raise ValueError("time outside event range: %s" % t)


def sun_times(d):
    """NOAA solar calculator equations; returns (sunrise, sunset) local datetimes."""
    def event(rising):
        jd = date.toordinal(d) + 1721424.5 + 0.5 - (-6) / 24.0  # local noon as JD
        t = (jd - 2451545.0) / 36525.0
        for _ in range(3):
            l0 = (280.46646 + t * (36000.76983 + 0.0003032 * t)) % 360
            m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
            e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
            mr = math.radians(m)
            c = (math.sin(mr) * (1.914602 - t * (0.004817 + 0.000014 * t))
                 + math.sin(2 * mr) * (0.019993 - 0.000101 * t) + math.sin(3 * mr) * 0.000289)
            omega = 125.04 - 1934.136 * t
            lam = l0 + c - 0.00569 - 0.00478 * math.sin(math.radians(omega))
            eps0 = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
            eps = eps0 + 0.00256 * math.cos(math.radians(omega))
            decl = math.asin(math.sin(math.radians(eps)) * math.sin(math.radians(lam)))
            y = math.tan(math.radians(eps / 2)) ** 2
            l0r = math.radians(l0)
            eqt = 4 * math.degrees(y * math.sin(2 * l0r) - 2 * e * math.sin(mr)
                                   + 4 * e * y * math.sin(mr) * math.cos(2 * l0r)
                                   - 0.5 * y * y * math.sin(4 * l0r) - 1.25 * e * e * math.sin(2 * mr))
            latr = math.radians(LAT)
            cos_ha = (math.cos(math.radians(90.833)) / (math.cos(latr) * math.cos(decl))
                      - math.tan(latr) * math.tan(decl))
            ha = math.degrees(math.acos(cos_ha))
            utc_min = 720 - 4 * (LON + (ha if rising else -ha)) - eqt
            local_min = utc_min - 360
            jd_ev = date.toordinal(d) + 1721424.5 + (utc_min / 1440.0)
            t = (jd_ev - 2451545.0) / 36525.0
        return local(d) + timedelta(minutes=round(local_min))
    return event(True), event(False)


def classify(p50):
    if p50 < DUMP_FT:
        return "shore_dump"
    if p50 < PLUNGE_FT:
        return "plunging"
    return "spilling"


def map_breaker(text):
    text = (text or "").strip().lower()
    if "dump" in text or "surg" in text:
        return "shore_dump"
    if text.startswith("spill"):
        return "spilling"
    return "plunging"


# ---------------------------------------------------------------- inputs

def load_tides():
    with open(TIDE_TABLE, encoding="utf-8") as fh:
        table = json.load(fh)
    events = []
    for row in table["hilo"]:
        dt = datetime.strptime(row["t"], "%Y-%m-%d %H:%M").replace(tzinfo=TZ)
        events.append({"key": row["t"], "dt": dt, "t": hours_since_epoch(dt),
                       "ft": float(row["ft"]), "type": row["type"]})
    events.sort(key=lambda e: e["t"])
    return events


def load_csv(path):
    rows = {}
    with open(path, encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            hour = int(r["time_cr"][11:13])
            rows[hour] = {
                "kj": float(r["kj_beach"]) / 2.0 * KJ_BOARD_SCALE,
                "p10": float(r["break_dist_ft_p10"]),
                "p50": float(r["break_dist_ft"]),
                "p90": float(r["break_dist_ft_p90"]),
                "breaker": map_breaker(r["breaker_type"]),
                "tide": float(r["tide_table_ft"]),
                "wind": float(r["wind_speed_10m"]),
                "gust": float(r["wind_gusts_10m"]),
                "dir": float(r["wind_direction_10m"]),
            }
    return rows


# ---------------------------------------------------------------- model

class Fixture:
    def __init__(self, hindcast_dir):
        self.rng = random.Random(SEED)
        self.tides = load_tides()
        self.csv = {
            (6, "2027-01-01"): load_csv(os.path.join(hindcast_dir, "carrillo-east-2027-01-01-hourly.csv")),
            (2, "2026-12-31"): load_csv(os.path.join(hindcast_dir, "samara-town-2026-12-31-hourly.csv")),
        }
        self.tide_track = [(e["t"], e["ft"]) for e in self.tides]
        self._swell_nodes()
        self._day_weather()
        self._pin_events()

    # --- swell envelope (relative size, noon nodes) -------------------------
    def _swell_nodes(self):
        rng = self.rng
        hist = []
        level = 0.7
        big = {date(2026, 12, 11): 0.98, date(2026, 12, 12): 1.0, date(2026, 12, 19): 1.0,
               date(2026, 12, 20): 0.92, date(2026, 12, 21): 0.85}
        small = {date(2026, 12, 8): 0.32, date(2026, 12, 9): 0.3, date(2026, 12, 26): 0.34,
                 date(2026, 12, 27): 0.38}
        for d in HISTORY_DAYS:
            level = min(0.92, max(0.4, level + rng.uniform(-0.12, 0.12)))
            hist.append(big.get(d, small.get(d, level)))
        # Anchor the two hindcast days so synthetic pins sit near the CSV pins.
        hist[HISTORY_DAYS.index(date(2026, 12, 31))] = 1.0
        hist[HISTORY_DAYS.index(date(2027, 1, 1))] = 1.0
        nodes = [(hours_since_epoch(local(date(2026, 12, 2), 12)), 0.7)]
        for d, v in zip(HISTORY_DAYS, hist):
            nodes.append((hours_since_epoch(local(d, 12)), v))
        for d, v in zip(FORECAST_DAYS, FORECAST_SWELL):
            nodes.append((hours_since_epoch(local(d, 12)), v))
        nodes.append((hours_since_epoch(local(date(2027, 1, 9), 12)), 0.95))
        nodes.append((hours_since_epoch(local(date(2027, 1, 10), 12)), 0.95))
        self.swell = nodes

    # --- per pin target at each tide extreme --------------------------------
    def _pin_events(self):
        rng = random.Random(SEED + 1)
        t_lo = hours_since_epoch(local(date(2026, 12, 3)))
        t_hi = hours_since_epoch(local(date(2027, 1, 10)))
        events = [e for e in self.tides if t_lo <= e["t"] <= t_hi]
        fc_start = hours_since_epoch(local(FORECAST_DAYS[0]))
        self.kj_events, self.p50_events = {}, {}
        for pin in PINS:
            pid, shape = pin["id"], PIN_SHAPE[pin["id"]]
            kj_ev, p50_ev = [], []
            for e in events:
                swell = cosine_track(self.swell, e["t"])
                kj = shape["scale"] * swell * (1 + shape["k"] * e["ft"]) * rng.uniform(0.96, 1.04)
                p50 = shape["b0"] + shape["b1"] * e["ft"] + rng.uniform(-3, 3)
                near_csv = e["t"] >= fc_start - 48  # keep Dec 31 / Jan 1 close to the CSVs
                if e["t"] < fc_start and not near_csv and e["type"] == "L" and pid in (4, 5, 6):
                    # History variety: some lows break close (a few dump hours on past days).
                    p50 += rng.uniform(-22 if pid == 6 else -10, 6)
                if e["t"] >= fc_start and pid == 6:
                    p50 = shape["b0"] + shape["b1"] * e["ft"]
                key = (pid, e["key"])
                kj = KJ_FIXED.get(key, kj)
                p50 = P50_FIXED.get(key, p50)
                kj_ev.append([e["t"], min(kj, 7.9)])
                p50_ev.append([e["t"], p50])
            self._anchor_csv(pid, kj_ev, p50_ev)
            self.kj_events[pid], self.p50_events[pid] = kj_ev, p50_ev
        for (pid, key), n in DUMP_TARGETS.items():
            self._tune_dumps(pid, key, n)

    def _anchor_csv(self, pid, kj_ev, p50_ev):
        """Events inside a hindcast window take the CSV value at that moment."""
        for (cpid, day), rows in self.csv.items():
            if cpid != pid:
                continue
            d = date.fromisoformat(day)
            for ev_kj, ev_p in zip(kj_ev, p50_ev):
                h = ev_kj[0] - hours_since_epoch(local(d))
                lo, hi = min(rows), max(rows)
                if lo <= h <= hi:
                    i = min(int(h), hi - 1)
                    f = h - i
                    ev_kj[1] = rows[i]["kj"] * (1 - f) + rows[i + 1]["kj"] * f
                    ev_p[1] = rows[i]["p50"] * (1 - f) + rows[i + 1]["p50"] * f

    def _tune_dumps(self, pid, key, target):
        ev = next(e for e in self.p50_events[pid]
                  if abs(e[0] - hours_since_epoch(datetime.strptime(key, "%Y-%m-%d %H:%M").replace(tzinfo=TZ))) < 1e-6)
        d = date.fromisoformat(key[:10])

        def count(v):
            ev[1] = v
            return sum(1 for h in range(24) if self.p50_at(pid, d, h) < DUMP_FT)

        best = None
        for step in range(0, 400):
            v = 49.5 - step * 0.1
            if count(v) == target:
                best = v
                break
        if best is None:
            raise SystemExit("cannot reach %d dump hours for pin %d at %s" % (target, pid, key))
        # Move slightly inside the band so rounding cannot change the count.
        for v in (best - 1.0, best - 0.5, best):
            if count(v) == target:
                best = v
                break
        ev[1] = best

    def p50_at(self, pid, d, h):
        return cosine_track(self.p50_events[pid], hours_since_epoch(local(d, h)))

    def kj_at(self, pid, d, h):
        return cosine_track(self.kj_events[pid], hours_since_epoch(local(d, h)))

    # --- bay weather params per day -----------------------------------------
    def _day_weather(self):
        rng = random.Random(SEED + 2)
        self.weather = {}
        for i, d in enumerate(FORECAST_DAYS):
            self.weather[d] = dict(
                wb_peak=FC_WBGT["peak"][i], wb_sun16=FC_WBGT["sun16"][i],
                wb_shade16=FC_WBGT["shade16"][i], wb_morning=FC_WBGT["morning"][i],
                wb_night=FC_WBGT["night"][i], cloud_peak=FC_CLOUD["peak"][i],
                rain_peak=FC_CLOUD["rain"][i], cloud_at=FC_CLOUD["at"][i], uv=FC_UV[i],
                w_base=FC_WIND["base"][i], w_amp=FC_WIND["amp"][i], w_dir=FC_WIND["dir0"][i])
        wet = {date(2026, 12, 6): (78, 45), date(2026, 12, 7): (64, 30), date(2026, 12, 14): (58, 24)}
        for d in HISTORY_DAYS:
            cloud, rain = wet.get(d, (rng.randint(14, 50), rng.choice([0, 0, 0, 5, 8, 12])))
            peak = round(rng.uniform(30.0, 32.3) - (1.2 if cloud > 55 else 0), 1)
            windy = d in (date(2026, 12, 31), date(2027, 1, 1))
            self.weather[d] = dict(
                wb_peak=peak, wb_sun16=round(peak - rng.uniform(2.6, 3.4), 1),
                wb_shade16=round(rng.uniform(25.4, 26.0), 1), wb_morning=rng.uniform(8.2, 9.1),
                wb_night=round(rng.uniform(24.2, 24.9), 1), cloud_peak=cloud, rain_peak=rain,
                cloud_at=rng.uniform(14.0, 16.5), uv=round(rng.uniform(8.6, 11.3) - (1.5 if cloud > 55 else 0), 1),
                w_base=rng.uniform(8.0, 13.0) + (6 if windy else 0),
                w_amp=rng.uniform(4.0, 12.0) + (6 if windy else 0), w_dir=rng.uniform(32, 62))

    def bay_hour(self, d, h, sunrise_h, sunset_h):
        w = self.weather[d]
        t = hours_since_epoch(local(d, h))
        tide = cosine_track(self.tide_track, t)
        # WBGT: asymmetric bell fitted to peak, the morning 27.9 crossing and the 4 PM value.
        c = 11.73
        night, peak = w["wb_night"], w["wb_peak"]
        fx = (27.9 - night) / (peak - night)
        w_left = (c - w["wb_morning"]) / math.sqrt(-2 * math.log(fx))
        f16 = (w["wb_sun16"] - night) / (peak - night)
        w_right = (16 - c) / math.sqrt(-2 * math.log(f16))
        width = w_left if h < c else w_right
        bell = math.exp(-((h - c) / width) ** 2 / 2)
        sun = night + (peak - night) * bell
        shade_night = night - 0.3
        shade = shade_night + (w["wb_shade16"] - shade_night) / f16 * bell
        # UV: sine-power over daylight, zero at night.
        if sunrise_h < h < sunset_h:
            x = (h - sunrise_h) / (sunset_h - sunrise_h)
            uv = w["uv"] * math.sin(math.pi * x) ** 1.415
        else:
            uv = 0.0
        # Clouds / rain: dry-season afternoon build-up.
        g = math.exp(-((h - w["cloud_at"]) / 3.0) ** 2 / 2)
        cloud = 11 + (w["cloud_peak"] - 11) * g if w["cloud_peak"] > 11 else w["cloud_peak"]
        rain_p = w["rain_peak"] * math.exp(-((h - w["cloud_at"]) / 2.2) ** 2 / 2)
        rain_mm = 0.0
        if w["rain_peak"] >= 12 and rain_p >= 0.8 * w["rain_peak"]:
            rain_mm = 0.1 if w["rain_peak"] < 30 else 0.6
        # Wind: NE "Papagayo", strongest in the morning, easing in the afternoon.
        speed = w["w_base"] + w["w_amp"] * math.exp(-((h - 10) / 4.0) ** 2 / 2)
        gust = speed * (1.71 + 0.03 * math.sin(2 * math.pi * h / 11))
        wdir = w["w_dir"] + 7 * math.cos(2 * math.pi * (h - 9) / 24)
        # Made-up model-input columns (not drawn by the app); no random draws here, so the
        # seeded story above is unchanged.
        temp = shade + 3.2
        rh = 80 - 20 * bell
        swell = cosine_track(self.swell, t)
        return dict(tide=tide, wind=speed, gust=gust, dir=wdir, uv=uv, cloud=cloud,
                    rain_p=rain_p, rain_mm=rain_mm, sun=sun, shade=shade,
                    temp=temp, rh=rh, swell=swell)

    # --- one contract Day (BeachesFile.Day) --------------------------------
    def day(self, d, whole_feet):
        """One Day object of the Build 5 contract. Past days get whole-foot breaks."""
        sunrise, sunset = sun_times(d)
        sr = sunrise.hour + sunrise.minute / 60
        ss = sunset.hour + sunset.minute / 60
        bay = [self.bay_hour(d, h, sr, ss) for h in range(24)]
        pins = {p["id"]: [self.pin_hour(p["id"], d, h) for h in range(24)] for p in PINS}
        for (pid, day_id), rows in self.csv.items():
            if day_id == d.isoformat():
                self._splice(pins[pid], bay, rows)
        self._edge_cases(pins, d.isoformat())

        def col(fn):
            return [fn(b) for b in bay]

        tide = col(lambda b: round(b["tide"], 1))
        out_bay = {
            "tide_ft": tide,
            "tide_real_ft": col(lambda b: round(b["tide"] * TIDE_REAL_SCALE, 1)),
            "uv_index": col(lambda b: round(b["uv"], 1)),
            "wind_kmh": col(lambda b: round(b["wind"], 1)),
            "wind_gust_kmh": col(lambda b: round(b["gust"], 1)),
            "wind_from_deg": col(lambda b: int(round(b["dir"])) % 360),
            "cloud_pct": col(lambda b: int(round(b["cloud"]))),
            "rain_prob_pct": col(lambda b: int(round(b["rain_p"]))),
            "rain_mm": col(lambda b: round(b["rain_mm"], 1)),
            "temp_c": col(lambda b: round(b["temp"], 1)),
            "rh_pct": col(lambda b: int(round(b["rh"]))),
            "wbgt_sun_c": col(lambda b: round(b["sun"], 1)),
            "wbgt_shade_c": col(lambda b: round(b["shade"], 1)),
            "swell_m": col(lambda b: round(0.4 + 0.9 * b["swell"], 2)),
            "swell_period_s": col(lambda b: round(11.0 + 4.0 * b["swell"], 2)),
            "swell_from_deg": col(lambda b: 205),
            "swell2_m": col(lambda b: 0.35),
            "swell2_period_s": col(lambda b: 9.0),
            "swell2_from_deg": col(lambda b: 185),
            "windsea_m": col(lambda b: round(0.1 + b["wind"] / 80.0, 2)),
            "windsea_period_s": col(lambda b: round(3.0 + b["wind"] / 15.0, 2)),
            "windsea_from_deg": col(lambda b: int(round(b["dir"])) % 360),
        }
        out_bay["kj_offshore"] = [
            round(MODEL["energy_constant"] * sum(
                out_bay[h + "_m"][i] ** 2 * out_bay[h + "_period_s"][i] ** 2
                for h in ("swell", "swell2", "windsea")), 2)
            for i in range(24)
        ]
        wind = out_bay["wind_kmh"]
        cloud = out_bay["cloud_pct"]
        bay_summary = {
            "uv_max": max(out_bay["uv_index"]),
            "wind_kmh_min": min(wind), "wind_kmh_max": max(wind),
            "gust_kmh_max": max(out_bay["wind_gust_kmh"]),
            "cloud_pct_mean": int(round(sum(cloud) / 24.0)),
            "rain_prob_pct_max": max(out_bay["rain_prob_pct"]),
            "rain_mm_total": round(sum(out_bay["rain_mm"]), 1),
            "wbgt_sun_max_c": max(out_bay["wbgt_sun_c"]),
        }
        times = [iso(local(d, h)) for h in range(24)]

        out_pins = {}
        ft = (lambda v: float(int(round(v)))) if whole_feet else (lambda v: round(v, 1))
        for p in PINS:
            kj, breaker_ft, brk, p10, p90, xi, types = [], [], [], [], [], [], []
            for r in pins[p["id"]]:
                kind = r["breaker"] or classify(round(r["p50"], 1))
                kj.append(round(r["kj"], 2))
                types.append(kind)
                if kind == "flat":  # contract: no break distance when flat
                    breaker_ft.append(None)
                    brk.append(None)
                    p10.append(None)
                    p90.append(None)
                    xi.append(None)
                    continue
                breaker_ft.append(round(1.0 + 0.9 * math.sqrt(r["kj"]), 1))
                brk.append(ft(r["p50"]))
                p10.append(ft(r["p10"]))
                p90.append(ft(r["p90"]))
                xi.append({"spilling": 0.32, "plunging": 0.9, "shore_dump": 1.15,
                           "surging": 2.2}[kind])
            peak_i = max(range(24), key=lambda h: kj[h])
            day_kj = [kj[h] for h in DAYLIGHT_HOURS]
            ref = sorted(kj[6:22])
            out_pins[PIN_STATIC[p["id"]]["key"]] = {
                "kj": kj, "breaker_ft": breaker_ft, "break_ft": brk,
                "break_ft_p10": p10, "break_ft_p90": p90, "iribarren": xi,
                "breaker_type": types,
                "summary": {
                    "peak_kj": kj[peak_i], "peak_time": times[peak_i],
                    "min_kj": min(day_kj), "max_kj": max(day_kj),
                    "ref_kj": round((ref[7] + ref[8]) / 2.0, 2),
                    "dump_hours": sum(1 for t in types if t == "shore_dump"),
                    "dump_hours_daylight": sum(1 for h in DAYLIGHT_HOURS if types[h] == "shore_dump"),
                },
            }
        return {
            "date": d.isoformat(),
            "weekday": d.strftime("%a"),
            "data_kind": "forecast" if d >= FORECAST_DAYS[0] else "hindcast",
            "complete": True,
            "sunrise": iso(sunrise),
            "sunset": iso(sunset),
            "tide_extrema": self.tide_extrema(d),
            "times": times,
            "bay": out_bay,
            "bay_summary": bay_summary,
            "pins": out_pins,
        }

    def _edge_cases(self, pins, day_id):
        for (pid, did), hours in KJ_SPIKES.items():
            if did == day_id:
                for h, kj in hours.items():
                    pins[pid][h]["kj"] = kj
        pid, did, peak = HISTORY_CAP_DAY
        if did == day_id:
            row = pins[pid]
            hm = max(DAYLIGHT_HOURS, key=lambda h: row[h]["kj"])
            boost = peak / row[hm]["kj"] - 1
            for h in range(24):
                row[h]["kj"] *= 1 + boost * math.exp(-((h - hm) / 2.5) ** 2 / 2)
        for (pid, did), hours in FLAT_HOURS.items():
            if did == day_id:
                for h in hours:
                    pins[pid][h] = {"kj": 0.2, "p10": 0.0, "p50": 0.0, "p90": 0.0, "breaker": "flat"}
        for (pid, did), hours in SURGING_HOURS.items():
            if did == day_id:
                for h in hours:
                    pins[pid][h]["breaker"] = "surging"

    def pin_hour(self, pid, d, h):
        t = hours_since_epoch(local(d, h))
        p50 = self.p50_at(pid, d, h)
        r10 = 0.69 + 0.02 * math.sin(2 * math.pi * t / 17.0 + pid)
        r90 = 1.375 + 0.03 * math.cos(2 * math.pi * t / 13.0 + pid)
        return {"kj": self.kj_at(pid, d, h), "p50": p50, "p10": p50 * r10,
                "p90": min(150.0, p50 * r90), "breaker": None}

    def _splice(self, prow, bay, rows):
        """Put the CSV hours in and fade neighbouring synthetic hours onto the CSV edges."""
        lo, hi = min(rows), max(rows)
        for key in ("kj", "p10", "p50", "p90"):
            d_lo = rows[lo][key] - prow[lo][key]
            d_hi = rows[hi][key] - prow[hi][key]
            for h in range(24):
                if h < lo:
                    prow[h][key] += d_lo * max(0.0, 1 - (lo - h) / 4.0)
                elif h > hi:
                    prow[h][key] += d_hi * max(0.0, 1 - (h - hi) / 4.0)
        for key, bkey in (("wind", "wind"), ("gust", "gust"), ("tide", "tide")):
            d_lo = rows[lo][key] - bay[lo][bkey]
            d_hi = rows[hi][key] - bay[hi][bkey]
            for h in range(24):
                if h < lo:
                    bay[h][bkey] += d_lo * max(0.0, 1 - (lo - h) / 4.0)
                elif h > hi:
                    bay[h][bkey] += d_hi * max(0.0, 1 - (h - hi) / 4.0)
        d_lo = ((rows[lo]["dir"] - bay[lo]["dir"] + 180) % 360) - 180
        d_hi = ((rows[hi]["dir"] - bay[hi]["dir"] + 180) % 360) - 180
        for h in range(24):
            if h < lo:
                bay[h]["dir"] += d_lo * max(0.0, 1 - (lo - h) / 4.0)
            elif h > hi:
                bay[h]["dir"] += d_hi * max(0.0, 1 - (h - hi) / 4.0)
        for h, r in rows.items():
            prow[h] = {"kj": r["kj"], "p10": r["p10"], "p50": r["p50"], "p90": r["p90"],
                       "breaker": r["breaker"]}
            bay[h]["tide"], bay[h]["wind"], bay[h]["gust"], bay[h]["dir"] = (
                r["tide"], r["wind"], r["gust"], r["dir"])

    def tide_extrema(self, d):
        """Every high and low on the date plus the last one before and the first one after."""
        on = [i for i, e in enumerate(self.tides) if e["dt"].date() == d]
        lo, hi = max(0, on[0] - 1), min(len(self.tides) - 1, on[-1] + 1)
        return [{"time": iso(e["dt"]), "kind": e["type"], "table_ft": round(e["ft"], 1),
                 "real_ft": round(e["ft"] * TIDE_REAL_SCALE, 1)}
                for e in self.tides[lo:hi + 1]]


def pins_static():
    out = []
    for p in PINS:
        st = PIN_STATIC[p["id"]]
        out.append({"id": "P%d" % p["id"], "key": st["key"], "name": p["name"],
                    "short_name": p["short_name"], "beach": st["beach"], "lat": p["lat"],
                    "lon": p["lon"], "shore_normal_deg": st["shore_normal_deg"],
                    "open_window_deg": st["open_window_deg"],
                    "clear_window_deg": st["clear_window_deg"],
                    "local_factor": st["local_factor"], "reference_kj": st["reference_kj"]})
    return out


def sources(weather_provider):
    return {
        "marine": {"provider": "Open-Meteo Marine (fixture: example data)", "model": "meteofrance_wave",
                   "requested_lat": 9.875, "requested_lon": -85.54166,
                   "grid_lat": 9.833336, "grid_lon": -85.5,
                   "expected_grid_lat": 9.8333, "expected_grid_lon": -85.5,
                   "grid_changed": False, "as_of": GENERATED_AT, "ok": True},
        "weather": {"provider": weather_provider + " (fixture: example data)",
                    "requested_lat": 9.876977, "requested_lon": -85.51575,
                    "grid_lat": 9.876977, "grid_lon": -85.51575, "as_of": GENERATED_AT, "ok": True},
        "tides": {"provider": "NOAA CO-OPS predictions, Puntarenas (bundled table)",
                  "station": "9684403", "datum": "MLLW", "ok": True},
    }


def week_block(days):
    out = {}
    for st in (PIN_STATIC[p["id"]] for p in PINS):
        best = None
        dumps = 0
        for d in days:
            pin = d["pins"][st["key"]]
            dumps += pin["summary"]["dump_hours"]
            for h, v in enumerate(pin["kj"]):
                if v is not None and (best is None or v > best[0]):
                    best = (v, d["times"][h])
        out[st["key"]] = {"peak_kj": best[0], "peak_time": best[1], "dump_hours": dumps}
    return {"pins": out}


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--hindcast-dir", default=DEFAULT_HINDCAST)
    ap.add_argument("--out-dir", default=RES)
    args = ap.parse_args()
    fx = Fixture(args.hindcast_dir)

    forecast_days = [fx.day(d, whole_feet=False) for d in FORECAST_DAYS]
    forecast = {
        "schema_version": 2,
        "kind": "forecast",
        "generated_at": GENERATED_AT,
        "timezone": "America/Costa_Rica",
        "model": MODEL,
        "sources": sources("Open-Meteo Forecast"),
        "pins": pins_static(),
        "days": forecast_days,
        "week": week_block(forecast_days),
    }
    history = {
        "schema_version": 2,
        "kind": "history",
        "generated_at": GENERATED_AT,
        "timezone": "America/Costa_Rica",
        "model": MODEL,
        "sources": sources("Open-Meteo Historical Forecast"),
        "pins": pins_static(),
        # The run date comes out exactly as in the forecast file (data_kind "forecast").
        "days": [fx.day(d, whole_feet=d < FORECAST_DAYS[0]) for d in HISTORY_FILE_DAYS],
    }
    paths = {
        "beaches-v2.fixture.json": (forecast, 1),
        "beaches-history.fixture.json": (history, None),
    }
    for name, (obj, indent) in paths.items():
        path = os.path.join(args.out_dir, name)
        with open(path, "w", encoding="utf-8") as fh:
            if indent is None:
                json.dump(obj, fh, ensure_ascii=False, separators=(",", ":"))
            else:
                json.dump(obj, fh, ensure_ascii=False, indent=indent)
            fh.write("\n")
        print("wrote %s (%d bytes)" % (path, os.path.getsize(path)))


if __name__ == "__main__":
    main()
