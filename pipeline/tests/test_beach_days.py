"""samara.beach.days on the frozen hindcast payloads (no network)."""

from __future__ import annotations

import copy
import json
import math
import re
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

import numpy as np
import pytest

from samara.beach import days as beach_days
from samara.beach.days import assemble_days, build_document, load_extrema, tide_table_ft
from samara.tides import height_at

CR = ZoneInfo("America/Costa_Rica")
HINDCAST = Path(__file__).resolve().parent / "fixtures" / "hindcast"
SCHEMA = Path(__file__).resolve().parents[1] / "schema" / "beaches.schema.json"
DATES = ["2026-12-31", "2027-01-01"]
PIN_KEYS = ["samara_north", "samara_town", "samara_south", "carrillo_west", "carrillo_middle", "carrillo_east"]
PIN_ARRAYS = ["kj", "breaker_ft", "break_ft", "break_ft_p10", "break_ft_p90", "iribarren", "breaker_type"]
BAY_ARRAYS = [
    "tide_ft", "tide_real_ft", "uv_index", "wind_kmh", "wind_gust_kmh", "wind_from_deg", "cloud_pct",
    "rain_prob_pct", "rain_mm", "temp_c", "rh_pct", "wbgt_sun_c", "wbgt_shade_c", "swell_m",
    "swell_period_s", "swell_from_deg", "swell2_m", "swell2_period_s", "swell2_from_deg", "windsea_m",
    "windsea_period_s", "windsea_from_deg", "kj_offshore",
]
BREAKER_TYPES = {"spilling", "plunging", "shore_dump", "surging", "flat", None}
GENERATED = datetime(2027, 1, 2, 5, 0, tzinfo=CR)


def _load(name: str) -> dict:
    return json.loads((HINDCAST / name).read_text())


def _full_weather(wind: dict) -> dict:
    """wind_fresh.json plus synthetic temperature, humidity, sun, pressure, cloud, rain and UV."""
    weather = copy.deepcopy(wind)
    hourly = weather["hourly"]
    n = len(hourly["time"])
    hours = [int(t[11:13]) for t in hourly["time"]]
    sun = [max(0.0, math.sin(math.pi * (h - 6) / 12)) for h in hours]
    hourly["temperature_2m"] = [25.0 + 6.0 * s for s in sun]
    hourly["relative_humidity_2m"] = [85.0 - 20.0 * s for s in sun]
    hourly["shortwave_radiation"] = [round(950.0 * s, 1) for s in sun]
    hourly["surface_pressure"] = [1009.5] * n
    hourly["cloud_cover"] = [20.0 + (h % 5) * 10 for h in hours]
    hourly["precipitation"] = [0.4 if h in (15, 16) else 0.0 for h in hours]
    hourly["precipitation_probability"] = [35 if 14 <= h <= 17 else 5 for h in hours]
    hourly["uv_index"] = [round(11.0 * s, 2) for s in sun]
    return weather


@pytest.fixture(scope="module")
def marine() -> dict:
    return _load("marine_fresh.json")


@pytest.fixture(scope="module")
def wind() -> dict:
    return _load("wind_fresh.json")


@pytest.fixture(scope="module")
def extrema():
    return load_extrema()


@pytest.fixture(scope="module")
def days_wind_only(marine, wind, extrema):
    return assemble_days(DATES, marine, wind, extrema, "hindcast")


@pytest.fixture(scope="module")
def weather_full(wind) -> dict:
    return _full_weather(wind)


@pytest.fixture(scope="module")
def days_full(marine, weather_full, extrema):
    return assemble_days(DATES, marine, weather_full, extrema, "hindcast")


@pytest.fixture(scope="module")
def document(days_full, marine, weather_full):
    return build_document("forecast", days_full, marine, weather_full, GENERATED)


def _walk(node, path=""):
    if isinstance(node, dict):
        for k, v in node.items():
            yield "key", k, f"{path}/{k}"
            yield from _walk(v, f"{path}/{k}")
    elif isinstance(node, list):
        for i, v in enumerate(node):
            yield from _walk(v, f"{path}/{i}")
    else:
        yield "value", node, path


# --- tide ----------------------------------------------------------------------------------

def test_vectorised_tide_matches_height_at(extrema):
    times = [datetime(2026, 12, 31, h, m, tzinfo=CR) for h in range(24) for m in (0, 17, 41)]
    times.append(extrema[5].time)
    got = tide_table_ft(times, extrema)
    for when, value in zip(times, got):
        assert value == pytest.approx(height_at(when, extrema), abs=1e-9)
    # outside the table: NaN
    early = tide_table_ft([datetime(2020, 1, 1, tzinfo=CR)], extrema)
    assert math.isnan(early[0])


def test_tide_matches_review_model(days_wind_only):
    # analysis CSV: 2026-12-31 00:00 tide_table_ft 3.38053, tide_real_ft 2.63681
    bay = days_wind_only[0]["bay"]
    assert bay["tide_ft"][0] == 3.4
    assert bay["tide_real_ft"][0] == 2.6


# --- day shape -----------------------------------------------------------------------------

def test_day_shape(days_wind_only):
    assert [d["date"] for d in days_wind_only] == DATES
    assert [d["weekday"] for d in days_wind_only] == ["Thu", "Fri"]
    for day in days_wind_only:
        assert day["data_kind"] == "hindcast"
        assert day["times"][0] == f"{day['date']}T00:00:00-06:00"
        assert day["times"][23] == f"{day['date']}T23:00:00-06:00"
        assert len(day["times"]) == 24
        assert set(day["bay"]) == set(BAY_ARRAYS)
        for key in BAY_ARRAYS:
            assert len(day["bay"][key]) == 24, key
        assert list(day["pins"]) == PIN_KEYS
        for key in PIN_KEYS:
            pin = day["pins"][key]
            for arr in PIN_ARRAYS:
                assert len(pin[arr]) == 24, (key, arr)
            assert set(pin["breaker_type"]) <= BREAKER_TYPES
            assert all(v is not None for v in pin["kj"]), key
    assert days_wind_only[0]["sunrise"] == "2026-12-31T05:58:00-06:00"
    assert days_wind_only[1]["sunset"] == "2027-01-01T17:32:00-06:00"


def test_wind_only_payload_leaves_other_weather_null(days_wind_only):
    for day in days_wind_only:
        bay = day["bay"]
        assert all(v is not None for v in bay["wind_kmh"])
        assert all(v is not None for v in bay["wind_gust_kmh"])
        assert all(v is not None for v in bay["wind_from_deg"])
        for key in ("uv_index", "cloud_pct", "rain_prob_pct", "rain_mm", "temp_c", "rh_pct",
                    "wbgt_sun_c", "wbgt_shade_c"):
            assert bay[key] == [None] * 24, key
        s = day["bay_summary"]
        assert s["wind_kmh_max"] is not None and s["gust_kmh_max"] is not None
        for key in ("uv_max", "cloud_pct_mean", "rain_prob_pct_max", "rain_mm_total", "wbgt_sun_max_c"):
            assert s[key] is None, key
        # waves and tide are there but the weather basics are not
        assert day["complete"] is False
        assert all(v is not None for v in bay["swell_m"])
        assert all(v is not None for v in bay["tide_ft"])


def test_wind_is_km_per_hour(days_wind_only, wind):
    assert days_wind_only[0]["bay"]["wind_kmh"][6] == round(wind["hourly"]["wind_speed_10m"][6], 1)
    assert days_wind_only[0]["bay"]["wind_kmh"][6] == 18.1


def test_tide_extrema_bracket_the_day(days_wind_only, extrema):
    by_time = {e.time.isoformat(timespec="seconds"): e for e in extrema}
    for day in days_wind_only:
        ext = day["tide_extrema"]
        dates = [e["time"][:10] for e in ext]
        assert [e["time"] for e in ext] == sorted(e["time"] for e in ext)
        assert dates[0] < day["date"] and dates[-1] > day["date"]
        assert all(d == day["date"] for d in dates[1:-1])
        own = [e for e in extrema if e.time.date().isoformat() == day["date"]]
        assert len(ext) == len(own) + 2
        for e in ext:
            src = by_time[e["time"]]
            assert e["kind"] == src.kind in ("H", "L")
            assert e["table_ft"] == round(src.feet, 1)
            assert e["real_ft"] == round(src.feet * 0.78, 1)


def test_full_weather_fills_bay(days_full):
    day = days_full[0]
    bay = day["bay"]
    for key in BAY_ARRAYS:
        assert all(v is not None for v in bay[key]), key
    assert day["complete"] is True
    # WBGT: sun above shade at noon, equal-ish at night, in a plausible range
    assert bay["wbgt_sun_c"][12] > bay["wbgt_shade_c"][12]
    assert all(15 <= v <= 40 for v in bay["wbgt_sun_c"] + bay["wbgt_shade_c"])
    s = day["bay_summary"]
    assert s["uv_max"] == max(bay["uv_index"]) == 11.0
    assert s["wind_kmh_min"] == min(bay["wind_kmh"])
    assert s["wind_kmh_max"] == max(bay["wind_kmh"])
    assert s["gust_kmh_max"] == max(bay["wind_gust_kmh"])
    assert s["rain_prob_pct_max"] == 35
    assert s["rain_mm_total"] == 0.8
    assert s["cloud_pct_mean"] == round(np.mean(bay["cloud_pct"]))
    assert s["wbgt_sun_max_c"] == max(bay["wbgt_sun_c"])


def test_kj_offshore_is_sum_of_trains(days_full):
    from samara.beach import model

    bay = days_full[0]["bay"]
    raw = _load("marine_fresh.json")["hourly"]
    for h in (0, 9, 15):
        expect = sum(
            model.ENERGY_K * raw[f"{p}_height"][h] ** 2 * raw[f"{p}_period"][h] ** 2
            for p in ("swell_wave", "secondary_swell_wave", "wind_wave")
        )
        assert bay["kj_offshore"][h] == pytest.approx(expect, abs=0.011)


# --- summaries -----------------------------------------------------------------------------

def test_summaries_consistent_with_hourly(days_full):
    for day in days_full:
        for key in PIN_KEYS:
            pin = day["pins"][key]
            s = pin["summary"]
            kj = pin["kj"]
            assert s["peak_kj"] == max(kj)
            assert s["peak_time"] == day["times"][kj.index(max(kj))]
            assert s["min_kj"] == min(kj[6:19])
            assert s["max_kj"] == max(kj[6:19])
            assert s["min_kj"] <= s["max_kj"] <= s["peak_kj"]
            assert s["dump_hours"] == pin["breaker_type"].count("shore_dump")
            assert s["dump_hours_daylight"] == pin["breaker_type"][6:19].count("shore_dump")
            assert s["ref_kj"] is not None and s["ref_kj"] >= 0


def test_samara_town_reference_kj(days_full):
    # review model: 2026-12-31 Sámara town daily kJ 6.54 on the old constant = 3.27 textbook
    assert days_full[0]["pins"]["samara_town"]["summary"]["ref_kj"] == pytest.approx(3.27, abs=0.05)


def test_rounding(days_full):
    def decimals(x):
        text = repr(float(x))
        return 0 if "." not in text else len(text.split(".")[1].rstrip("0"))

    places = {
        "tide_ft": 1, "tide_real_ft": 1, "uv_index": 1, "wind_kmh": 1, "wind_gust_kmh": 1, "wind_from_deg": 0,
        "cloud_pct": 0, "rain_prob_pct": 0, "temp_c": 1, "rh_pct": 0, "wbgt_sun_c": 1, "wbgt_shade_c": 1,
        "swell_m": 2, "swell_period_s": 2, "swell_from_deg": 0, "kj_offshore": 2,
    }
    for day in days_full:
        for key, nd in places.items():
            for v in day["bay"][key]:
                if v is not None:
                    assert decimals(v) <= nd, (key, v)
                    if nd == 0:
                        assert isinstance(v, int), (key, v)
        for key in PIN_KEYS:
            pin = day["pins"][key]
            for arr, nd in (("kj", 2), ("breaker_ft", 1), ("break_ft", 1), ("break_ft_p10", 1),
                            ("break_ft_p90", 1), ("iribarren", 2)):
                for v in pin[arr]:
                    if v is not None:
                        assert decimals(v) <= nd, (key, arr, v)
        for e in day["tide_extrema"]:
            assert decimals(e["table_ft"]) <= 1 and decimals(e["real_ft"]) <= 1


def test_break_range_brackets_central(days_full):
    for day in days_full:
        for key in PIN_KEYS:
            pin = day["pins"][key]
            for t, lo, mid, hi in zip(pin["breaker_type"], pin["break_ft_p10"], pin["break_ft"], pin["break_ft_p90"]):
                if t == "flat":
                    assert mid is None
                if lo is not None and hi is not None:
                    assert lo <= hi


# --- missing data --------------------------------------------------------------------------

def test_missing_hours_become_null(marine, weather_full, extrema):
    holey = copy.deepcopy(marine)
    hourly = holey["hourly"]
    # drop 2026-12-31 10:00 entirely and null the primary swell period at 14:00
    i = hourly["time"].index("2026-12-31T10:00")
    for k in hourly:
        del hourly[k][i]
    j = hourly["time"].index("2026-12-31T14:00")
    hourly["swell_wave_period"][j] = None
    del holey["hourly"]["secondary_swell_wave_direction"]
    days = assemble_days(["2026-12-31"], holey, weather_full, extrema, lambda d: "hindcast")
    day = days[0]
    assert day["complete"] is False
    assert day["bay"]["swell_m"][10] is None
    assert day["bay"]["swell_period_s"][14] is None
    assert day["bay"]["swell2_from_deg"] == [None] * 24
    for key in PIN_KEYS:
        assert day["pins"][key]["kj"][10] is None
        assert day["pins"][key]["breaker_type"][10] is None
        assert day["pins"][key]["kj"][14] is None
        # secondary swell direction missing: the day is not complete, but the pins still run
        assert day["pins"][key]["kj"][9] is not None
    json.dumps(day, allow_nan=False)


def test_no_payloads_at_all(extrema):
    days = assemble_days(["2027-01-01"], None, None, extrema, "forecast")
    day = days[0]
    assert day["complete"] is False
    assert day["sunrise"] is None and day["sunset"] is None
    assert day["pins"]["samara_town"]["kj"] == [None] * 24
    assert day["pins"]["samara_town"]["summary"]["peak_kj"] is None
    assert all(v is not None for v in day["bay"]["tide_ft"])
    doc = build_document("history", days, None, None, GENERATED)
    assert doc["sources"]["marine"]["ok"] is False
    json.dumps(doc, allow_nan=False)


def test_data_kind_callable(marine, wind, extrema):
    days = assemble_days(DATES, marine, wind, extrema, lambda d: "hindcast" if d < "2027-01-01" else "forecast")
    assert [d["data_kind"] for d in days] == ["hindcast", "forecast"]


# --- document ------------------------------------------------------------------------------

def test_document_top_level(document, marine):
    assert document["schema_version"] == 2
    assert document["kind"] == "forecast"
    assert document["generated_at"] == "2027-01-02T05:00:00-06:00"
    assert document["timezone"] == "America/Costa_Rica"
    assert document["model"]["name"] == "per-beach-breaking"
    src = document["sources"]
    assert src["marine"]["grid_lat"] == marine["latitude"]
    assert src["marine"]["expected_grid_lat"] == 9.8333
    assert src["marine"]["expected_grid_lon"] == -85.5
    assert src["marine"]["grid_changed"] is False
    assert src["marine"]["requested_lat"] is not None
    assert src["weather"]["grid_lat"] == pytest.approx(9.876977)
    assert src["tides"]["station"] == "9684403"
    assert [p["id"] for p in document["pins"]] == ["P1", "P2", "P3", "P4", "P5", "P6"]
    assert [p["key"] for p in document["pins"]] == PIN_KEYS
    for p in document["pins"]:
        assert set(p["reference_kj"]) == {"q1", "median", "q3", "p90"}
        assert set(p["local_factor"]) == {"lo", "mid", "hi"}
        assert p["open_window_deg"] and p["clear_window_deg"]


def test_grid_changed(days_full, marine, weather_full):
    moved = dict(marine, latitude=9.875)
    doc = build_document("forecast", days_full, moved, weather_full, GENERATED)
    assert doc["sources"]["marine"]["grid_changed"] is True


def test_week(document):
    week = document["week"]["pins"]
    assert list(week) == PIN_KEYS
    for key in PIN_KEYS:
        peaks = [d["pins"][key]["summary"] for d in document["days"]]
        best = max(peaks, key=lambda s: s["peak_kj"])
        assert week[key]["peak_kj"] == best["peak_kj"]
        assert week[key]["peak_time"] == best["peak_time"]
        assert week[key]["dump_hours"] == sum(s["dump_hours"] for s in peaks)


def test_history_has_no_week(days_full, marine, weather_full):
    doc = build_document("history", days_full, marine, weather_full, GENERATED)
    assert "week" not in doc


def test_strict_json(document, days_wind_only, marine, wind):
    json.dumps(document, allow_nan=False)
    json.dumps(build_document("history", days_wind_only, marine, wind, GENERATED), allow_nan=False)


def test_no_words_labels_or_ratings(document):
    banned = re.compile(r"^(calm|normal|big)$", re.IGNORECASE)
    for what, item, path in _walk(document):
        if what == "key":
            low = item.lower()
            assert "label" not in low and "rating" not in low and "suitab" not in low, path
        elif isinstance(item, str):
            assert not banned.match(item.strip()), path


def test_schema_if_present(days_full, marine, weather_full):
    if not SCHEMA.exists():
        pytest.skip("beaches.schema.json not written yet")
    from jsonschema import Draft202012Validator

    validator = Draft202012Validator(json.loads(SCHEMA.read_text()))
    doc = build_document("history", days_full, marine, weather_full, GENERATED)
    errors = [f"{list(e.path)}: {e.message}" for e in validator.iter_errors(doc)]
    assert errors == []
    # a forecast document of two days breaks only the 7-day rule
    fc = build_document("forecast", days_full, marine, weather_full, GENERATED)
    errors = [e for e in validator.iter_errors(fc) if not (list(e.path) == ["days"])]
    assert errors == []
