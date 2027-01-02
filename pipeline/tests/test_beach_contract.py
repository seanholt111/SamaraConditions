"""The Build 5 per-beach data contract (docs/DATA-CONTRACT-build5.md).

Checks the JSON Schema itself, the published files when they exist, documents that must be rejected,
the rule that no week-relative label or rating appears anywhere, history coverage, the Swift resource
copies of the model data, and that the shipped app's docs/conditions.json still validates.
"""

from __future__ import annotations

import copy
import json
import re
from datetime import date, timedelta
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator

from samara.build import validate as validate_conditions

PIPELINE = Path(__file__).resolve().parents[1]
REPO = PIPELINE.parent
SCHEMA_PATH = PIPELINE / "schema" / "beaches.schema.json"
DATA = PIPELINE / "src" / "samara" / "beach" / "data"
FORECAST = REPO / "docs" / "beaches.json"
HISTORY = REPO / "docs" / "history" / "beaches-history.json"
FIXTURE = REPO / "ios" / "SamaraCore" / "Tests" / "SamaraCoreTests" / "Resources" / "beaches.fixture.json"
SWIFT_RESOURCES = REPO / "ios" / "SamaraCore" / "Sources" / "SamaraCore" / "Resources"

PIN_KEYS = ["samara_north", "samara_town", "samara_south", "carrillo_west", "carrillo_middle", "carrillo_east"]
HISTORY_START = date(2026, 12, 5)
WEEKDAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
DAYLIGHT = range(6, 19)  # 06:00-18:00 inclusive, model.daylight_hours [6, 18]

FORBIDDEN_KEY = re.compile(r"label|rating|suitab|word|quartile_class", re.IGNORECASE)
FORBIDDEN_VALUES = {"calm", "normal", "big"}

# Decimal places fixed by the contract ("Numbers are rounded: ...").
BAY_DECIMALS = {
    "tide_ft": 1, "tide_real_ft": 1, "uv_index": 1, "wind_kmh": 1, "wind_gust_kmh": 1, "wind_from_deg": 0,
    "cloud_pct": 0, "rain_prob_pct": 0, "rain_mm": 1, "temp_c": 1, "rh_pct": 0, "wbgt_sun_c": 1, "wbgt_shade_c": 1,
    "swell_m": 2, "swell_period_s": 2, "swell_from_deg": 0, "swell2_m": 2, "swell2_period_s": 2,
    "swell2_from_deg": 0, "windsea_m": 2, "windsea_period_s": 2, "windsea_from_deg": 0, "kj_offshore": 2,
}
PIN_DECIMALS = {"kj": 2, "breaker_ft": 1, "break_ft": 1, "break_ft_p10": 1, "break_ft_p90": 1, "iribarren": 2}
SUMMARY_DECIMALS = {"peak_kj": 2, "min_kj": 2, "max_kj": 2, "ref_kj": 2}
BAY_SUMMARY_DECIMALS = {"uv_max": 1, "wind_kmh_min": 1, "wind_kmh_max": 1, "gust_kmh_max": 1,
                        "cloud_pct_mean": 0, "rain_prob_pct_max": 0, "rain_mm_total": 1,
                        "wbgt_sun_max_c": 1}


def _validator() -> Draft202012Validator:
    return Draft202012Validator(json.loads(SCHEMA_PATH.read_text()))


def _errors(document: dict) -> list[str]:
    return [f"{'/'.join(map(str, e.absolute_path))}: {e.message}" for e in _validator().iter_errors(document)]


def _load(path: Path) -> dict:
    if not path.exists():
        pytest.skip(f"{path.relative_to(REPO)} not generated yet (the lead creates it at integration)")
    return json.loads(path.read_text())


REAL_FILES = [FORECAST, HISTORY, FIXTURE]
REAL_IDS = ["docs/beaches.json", "docs/history/beaches-history.json", "beaches.fixture.json"]


# ---------------------------------------------------------------- a small valid document, built here


def _pins_static() -> list[dict]:
    pins = json.loads((DATA / "pins.json").read_text())["pins"]
    return [
        {
            "id": p["id"], "key": p["key"], "name": p["name"], "short_name": p["short_name"], "beach": p["beach"],
            "lat": p["lat"], "lon": p["lon"], "shore_normal_deg": p["shore_normal_deg"],
            "open_window_deg": p.get("sectors_land", []), "clear_window_deg": p.get("sectors_clear", []),
            "local_factor": p["k_local"], "reference_kj": p["reference_kj"],
        }
        for p in pins
    ]


def _day(day: date, data_kind: str) -> dict:
    d = day.isoformat()
    times = [f"{d}T{h:02d}:00:00-06:00" for h in range(24)]
    kj = [round(4.0 + 0.1 * h, 2) for h in range(24)]
    types = ["spilling"] * 24
    types[15] = "shore_dump"
    types[2] = "flat"
    brk = [60.0] * 24
    brk[2] = None
    pin = {
        "kj": kj, "breaker_ft": [1.5] * 24, "break_ft": brk,
        "break_ft_p10": [None if b is None else 40.0 for b in brk],
        "break_ft_p90": [None if b is None else 90.0 for b in brk],
        "iribarren": [0.35] * 24, "breaker_type": types,
        "summary": {"peak_kj": max(kj), "peak_time": times[23], "min_kj": kj[6], "max_kj": kj[18],
                    "ref_kj": 5.1, "dump_hours": 1, "dump_hours_daylight": 1},
    }
    bay = {k: [1.0] * 24 for k in BAY_DECIMALS}
    return {
        "date": d, "weekday": WEEKDAYS[day.weekday()], "data_kind": data_kind, "complete": True,
        "sunrise": f"{d}T05:48:00-06:00", "sunset": f"{d}T17:32:00-06:00",
        "tide_extrema": [{"time": f"{d}T09:29:00-06:00", "kind": "H", "table_ft": 7.5, "real_ft": 5.9},
                         {"time": f"{d}T15:27:00-06:00", "kind": "L", "table_ft": 1.5, "real_ft": 1.2}],
        "times": times, "bay": bay,
        "bay_summary": {"uv_max": 10.0, "wind_kmh_min": 8.0, "wind_kmh_max": 22.0, "gust_kmh_max": 38.0,
                        "cloud_pct_mean": 38.0, "rain_prob_pct_max": 8.0, "rain_mm_total": 0.0,
                        "wbgt_sun_max_c": 31.6},
        "pins": {k: copy.deepcopy(pin) for k in PIN_KEYS},
    }


def _sample(kind: str = "forecast") -> dict:
    start = date(2027, 1, 2) if kind == "forecast" else HISTORY_START
    n = 7 if kind == "forecast" else 3
    doc = {
        "schema_version": 2, "kind": kind, "generated_at": "2027-01-02T06:05:00-06:00",
        "timezone": "America/Costa_Rica",
        "model": {
            "name": "per-beach-breaking", "version": "5.0.0", "energy_formula": "rho*g^2*Hs^2*T^2/(32*pi)/1000",
            "energy_constant": 0.98121, "tide_scale": {"lo": 0.72, "mid": 0.78, "hi": 0.84},
            "reef_gamma": {"lo": 0.40, "mid": 0.55, "hi": 0.70}, "reference_tide_table_m": 1.4,
            "daily_reference_hours": [6, 21], "daylight_hours": [6, 18], "iribarren_spilling_below": 0.4,
            "iribarren_plunging_to": 2.0, "shore_dump_within_ft": 50, "uncertainty_draws": 400,
            "range_percentiles": [10, 90], "breaker_types_assume_calm_air": True,
        },
        "sources": {
            "marine": {"provider": "open-meteo", "model": "meteofrance_wave", "requested_lat": 9.87,
                       "requested_lon": -85.52, "grid_lat": 9.8333, "grid_lon": -85.5, "expected_grid_lat": 9.8333,
                       "expected_grid_lon": -85.5, "grid_changed": False, "as_of": "2027-01-02T06:00:00-06:00",
                       "ok": True},
            "weather": {"provider": "open-meteo", "requested_lat": 9.88, "requested_lon": -85.53, "grid_lat": 9.875,
                        "grid_lon": -85.5, "as_of": "2027-01-02T06:00:00-06:00", "ok": True},
            "tides": {"provider": "NOAA CO-OPS", "station": "9684403", "datum": "MLLW", "ok": True},
        },
        "pins": _pins_static(),
        "days": [_day(start + timedelta(days=i), "forecast" if kind == "forecast" else "hindcast") for i in range(n)],
    }
    if kind == "forecast":
        doc["week"] = {"pins": {k: {"peak_kj": 6.3, "peak_time": "2027-01-02T23:00:00-06:00", "dump_hours": 7}
                                for k in PIN_KEYS}}
    return doc


# ---------------------------------------------------------------- (a) the schema itself


def test_schema_is_valid_draft_2020_12():
    schema = json.loads(SCHEMA_PATH.read_text())
    assert schema["$schema"] == "https://json-schema.org/draft/2020-12/schema"
    Draft202012Validator.check_schema(schema)


@pytest.mark.parametrize("kind", ["forecast", "history"])
def test_built_in_sample_is_valid(kind):
    assert _errors(_sample(kind)) == []


# ---------------------------------------------------------------- (b) the real files


@pytest.mark.parametrize("path", REAL_FILES, ids=REAL_IDS)
def test_real_file_validates(path):
    document = _load(path)
    errors = _errors(document)
    assert errors == [], "\n".join(errors[:20])


def test_forecast_file_kind_and_dates():
    document = _load(FORECAST)
    assert document["kind"] == "forecast"
    run_date = date.fromisoformat(document["generated_at"][:10])
    dates = [date.fromisoformat(d["date"]) for d in document["days"]]
    assert dates == [run_date + timedelta(days=i) for i in range(7)]


def test_fixture_is_a_short_forecast_excerpt():
    document = _load(FIXTURE)
    assert len(document["days"]) >= 1
    dates = [date.fromisoformat(d["date"]) for d in document["days"]]
    assert dates == [dates[0] + timedelta(days=i) for i in range(len(dates))]


@pytest.mark.parametrize("path", REAL_FILES, ids=REAL_IDS)
def test_real_file_internal_consistency(path):
    document = _load(path)
    assert [p["key"] for p in document["pins"]] == PIN_KEYS
    for day in document["days"]:
        d = date.fromisoformat(day["date"])
        assert day["weekday"] == WEEKDAYS[d.weekday()], day["date"]
        assert day["times"] == [f"{day['date']}T{h:02d}:00:00-06:00" for h in range(24)], day["date"]
        assert list(day["pins"]) == PIN_KEYS, day["date"]
        for key, pin in day["pins"].items():
            where = f"{day['date']} {key}"
            types = pin["breaker_type"]
            for h in range(24):
                if types[h] == "flat":
                    assert pin["break_ft"][h] is None, f"{where} {h}:00 flat with a break distance"
                if types[h] is None:
                    assert pin["break_ft"][h] is None, f"{where} {h}:00 no breaker type but a break distance"
                lo, mid, hi = pin["break_ft_p10"][h], pin["break_ft"][h], pin["break_ft_p90"][h]
                if lo is not None and hi is not None:
                    assert lo <= hi, f"{where} {h}:00 p10 above p90"
            summary = pin["summary"]
            assert summary["dump_hours"] == types.count("shore_dump"), where
            assert summary["dump_hours_daylight"] == sum(types[h] == "shore_dump" for h in DAYLIGHT), where
            kj = [v for v in pin["kj"] if v is not None]
            if kj:
                assert summary["peak_kj"] == pytest.approx(max(kj), abs=0.011), where
                assert summary["peak_time"] == day["times"][pin["kj"].index(max(kj))], where
            daylight = [pin["kj"][h] for h in DAYLIGHT if pin["kj"][h] is not None]
            if daylight:
                assert summary["min_kj"] == pytest.approx(min(daylight), abs=0.011), where
                assert summary["max_kj"] == pytest.approx(max(daylight), abs=0.011), where
        for ext in day["tide_extrema"]:
            assert ext["real_ft"] == pytest.approx(0.78 * ext["table_ft"], abs=0.1), day["date"]


def _check_decimals(values, places, where, bad):
    for i, v in enumerate(values):
        if v is not None and round(v, places) != v:
            bad.append(f"{where}[{i}]={v} (want {places} decimals)")


@pytest.mark.parametrize("path", REAL_FILES, ids=REAL_IDS)
def test_real_file_rounding(path):
    document = _load(path)
    bad: list[str] = []
    for day in document["days"]:
        for field, places in BAY_DECIMALS.items():
            _check_decimals(day["bay"][field], places, f"{day['date']} bay.{field}", bad)
        for field, places in BAY_SUMMARY_DECIMALS.items():
            _check_decimals([day["bay_summary"][field]], places, f"{day['date']} bay_summary.{field}", bad)
        for ext in day["tide_extrema"]:
            _check_decimals([ext["table_ft"], ext["real_ft"]], 1, f"{day['date']} tide_extrema", bad)
        for key, pin in day["pins"].items():
            for field, places in PIN_DECIMALS.items():
                _check_decimals(pin[field], places, f"{day['date']} {key}.{field}", bad)
            for field, places in SUMMARY_DECIMALS.items():
                _check_decimals([pin["summary"][field]], places, f"{day['date']} {key}.summary.{field}", bad)
    assert bad == [], "\n".join(bad[:20])


# ---------------------------------------------------------------- (c) documents that must fail


def _mutations():
    def add_day_label(doc):
        doc["days"][0]["label"] = "big"

    def add_wave_word(doc):
        doc["days"][0]["pins"]["samara_town"]["summary"]["wave_word"] = "calm"

    def add_pin_rating(doc):
        doc["pins"][0]["rating"] = 3

    def add_week_label(doc):
        doc["week"]["pins"]["carrillo_east"]["label"] = "normal"

    def calm_breaker(doc):
        doc["days"][0]["pins"]["samara_town"]["breaker_type"][5] = "calm"

    def short_array(doc):
        doc["days"][1]["pins"]["carrillo_east"]["kj"].pop()

    def short_bay_array(doc):
        doc["days"][0]["bay"]["uv_index"] = doc["days"][0]["bay"]["uv_index"][:23]

    def short_times(doc):
        doc["days"][0]["times"].pop()

    def five_pins(doc):
        doc["pins"].pop()

    def day_missing_pin(doc):
        del doc["days"][0]["pins"]["carrillo_middle"]

    def pins_out_of_order(doc):
        doc["pins"][0], doc["pins"][1] = doc["pins"][1], doc["pins"][0]

    def negative_kj(doc):
        doc["days"][0]["pins"]["samara_north"]["kj"][3] = -0.1

    def negative_break(doc):
        doc["days"][0]["pins"]["samara_north"]["break_ft_p90"][3] = -1.0

    def bad_data_kind(doc):
        doc["days"][0]["data_kind"] = "observed"

    def bad_tide_kind(doc):
        doc["days"][0]["tide_extrema"][0]["kind"] = "high"

    def bad_time(doc):
        doc["days"][0]["sunrise"] = "2027-01-02 05:48"

    def utc_time(doc):
        doc["days"][0]["times"][0] = doc["days"][0]["times"][0].replace("-06:00", "Z")

    def string_number(doc):
        doc["days"][0]["bay"]["wind_kmh"][0] = "14"

    def app_constant(doc):
        doc["model"]["energy_constant"] = 1.96242

    def six_days(doc):
        doc["days"].pop()

    def no_week(doc):
        del doc["week"]

    def bad_kind(doc):
        doc["kind"] = "nowcast"

    return {
        "day label": add_day_label, "summary wave_word": add_wave_word, "pin rating": add_pin_rating,
        "week label": add_week_label, "calm breaker_type": calm_breaker, "23-entry kj": short_array,
        "23-entry bay array": short_bay_array, "23 times": short_times, "5 pins": five_pins,
        "day missing a pin": day_missing_pin, "pins out of order": pins_out_of_order,
        "negative kJ": negative_kj, "negative break distance": negative_break, "bad data_kind": bad_data_kind,
        "bad tide kind": bad_tide_kind, "bad time format": bad_time, "UTC time": utc_time,
        "string number": string_number, "app energy constant": app_constant,
        "forecast with 6 days": six_days, "forecast without week": no_week, "bad kind": bad_kind,
    }


@pytest.mark.parametrize("name", list(_mutations()))
def test_invalid_document_is_rejected(name):
    doc = _sample("forecast")
    _mutations()[name](doc)
    assert _errors(doc), f"schema accepted a document with {name}"


def test_history_rejects_week_and_empty_days():
    doc = _sample("history")
    doc["week"] = _sample("forecast")["week"]
    assert _errors(doc)
    doc = _sample("history")
    doc["days"] = []
    assert _errors(doc)


def test_history_accepts_any_number_of_days():
    doc = _sample("history")
    doc["days"] = doc["days"][:1]
    assert _errors(doc) == []


# ---------------------------------------------------------------- (d) no week-relative label anywhere


def _walk(node, path, found):
    if isinstance(node, dict):
        for key, value in node.items():
            if FORBIDDEN_KEY.search(key):
                found.append(f"key {path}/{key}")
            _walk(value, f"{path}/{key}", found)
    elif isinstance(node, list):
        for i, value in enumerate(node):
            _walk(value, f"{path}[{i}]", found)
    elif isinstance(node, str) and node.strip().lower() in FORBIDDEN_VALUES:
        found.append(f"value {path}={node!r}")


def test_walker_catches_labels():
    found: list[str] = []
    _walk({"a": [{"wave_word": "x"}, "Calm"], "b": {"suitability": 1, "c": "BIG"}}, "", found)
    assert len(found) == 4


@pytest.mark.parametrize("path", REAL_FILES, ids=REAL_IDS)
def test_no_week_relative_label_anywhere(path):
    document = _load(path)
    found: list[str] = []
    _walk(document, "", found)
    assert found == [], "\n".join(found[:20])


# ---------------------------------------------------------------- (e) history coverage


def test_history_coverage():
    document = _load(HISTORY)
    assert document["kind"] == "history"
    dates = [date.fromisoformat(d["date"]) for d in document["days"]]
    assert dates[0] == HISTORY_START
    expected = [HISTORY_START + timedelta(days=i) for i in range((dates[-1] - HISTORY_START).days + 1)]
    assert dates == expected, "history dates have a gap, a duplicate or are out of order"
    run_date = date.fromisoformat(document["generated_at"][:10])
    assert dates[-1] <= run_date
    for day in document["days"]:
        assert len(day["times"]) == 24
        assert list(day["pins"]) == PIN_KEYS
        for key, pin in day["pins"].items():
            for field in ("kj", "breaker_ft", "break_ft", "break_ft_p10", "break_ft_p90", "iribarren", "breaker_type"):
                assert len(pin[field]) == 24, f"{day['date']} {key}.{field}"


# ---------------------------------------------------------------- (f) Swift resource copies


@pytest.mark.parametrize("name,copy_name", [("pins.json", "beach-pins.json"), ("draws.json", "beach-draws.json")])
def test_swift_resource_copy_is_byte_identical(name, copy_name):
    original = DATA / name
    swift_copy = SWIFT_RESOURCES / copy_name
    if not swift_copy.exists():
        pytest.skip(f"{swift_copy.relative_to(REPO)} not copied yet")
    assert original.read_bytes() == swift_copy.read_bytes(), f"{copy_name} differs from {name}"


# ---------------------------------------------------------------- (g) the shipped app's file is untouched


def test_old_conditions_file_still_validates():
    document = json.loads((REPO / "docs" / "conditions.json").read_text())
    assert document["schema_version"] == 1
    assert validate_conditions(document) == []
