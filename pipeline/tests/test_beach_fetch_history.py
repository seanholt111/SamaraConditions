"""Offline tests for samara.beach.fetch (URLs, payload hygiene) and samara.beach.history (merge, coverage)."""

from __future__ import annotations

import json
import sys
import types
import urllib.parse
from datetime import date, datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

import pytest

from samara.beach import fetch as bf
from samara.beach import history as bh

CR = ZoneInfo("America/Costa_Rica")
FIXTURES = Path(__file__).resolve().parent / "fixtures" / "hindcast"
HISTORY_FILE = Path(__file__).resolve().parents[2] / "docs" / "history" / "beaches-history.json"


def _query(url: str) -> dict:
    return dict(urllib.parse.parse_qsl(urllib.parse.urlparse(url).query))


# ---------------------------------------------------------------- URL building


def test_marine_url_names_model_sea_cell_and_nine_train_variables():
    url = bf.marine_url("2026-12-05", "2027-01-02")
    q = _query(url)
    assert url.startswith("https://marine-api.open-meteo.com/v1/marine?")
    assert q["models"] == "meteofrance_wave"
    assert q["cell_selection"] == "sea"
    assert q["timezone"] == "America/Costa_Rica"
    assert (float(q["latitude"]), float(q["longitude"])) == (9.875, -85.54166)
    assert (q["start_date"], q["end_date"]) == ("2026-12-05", "2027-01-02")
    hourly = q["hourly"].split(",")
    for train in ("swell_wave", "secondary_swell_wave", "wind_wave"):
        for part in ("height", "period", "direction"):
            assert f"{train}_{part}" in hourly
    assert len(bf.TRAIN_VARIABLES) == 9


def test_marine_url_default_model_has_no_models_param():
    assert "models" not in _query(bf.marine_url("2026-12-31", "2027-01-01", model=None))


@pytest.mark.parametrize("archive,host", [(False, "api.open-meteo.com"), (True, "historical-forecast-api.open-meteo.com")])
def test_weather_url(archive, host):
    url = bf.weather_url("2026-12-05", "2027-01-01", archive=archive)
    q = _query(url)
    assert urllib.parse.urlparse(url).netloc == host
    assert q["wind_speed_unit"] == "kmh"
    assert q["timezone"] == "America/Costa_Rica"
    assert (float(q["latitude"]), float(q["longitude"])) == (9.876977, -85.51575)
    hourly = q["hourly"].split(",")
    for name in ("uv_index", "wind_gusts_10m", "wind_direction_10m", "wind_speed_10m", "precipitation_probability",
                 "temperature_2m", "relative_humidity_2m", "shortwave_radiation", "surface_pressure", "cloud_cover",
                 "precipitation"):
        assert name in hourly
    assert q["daily"].split(",") == ["sunrise", "sunset"]


def test_date_chunks_cover_range_without_overlap():
    chunks = bf.date_chunks("2026-12-05", "2027-03-01", days=31)
    assert chunks[0][0] == "2026-12-05" and chunks[-1][1] == "2027-03-01"
    for (_, b), (c, _) in zip(chunks, chunks[1:]):
        assert date.fromisoformat(c) == date.fromisoformat(b) + timedelta(days=1)
    assert all((date.fromisoformat(b) - date.fromisoformat(a)).days < 31 for a, b in chunks)


# ---------------------------------------------------------------- payload normalisation


def test_normalise_strips_model_suffix_and_fills_missing():
    raw = {
        "latitude": 9.833336,
        "longitude": -85.5,
        "hourly": {
            "time": ["2026-12-31T00:00", "2026-12-31T01:00"],
            "swell_wave_height_meteofrance_wave": [0.5, 0.6],
            "swell_wave_period": [12.0, 12.1],
        },
        "hourly_units": {"swell_wave_height_meteofrance_wave": "m"},
    }
    out = bf.normalise_hourly(raw, bf.MARINE_VARIABLES, model="meteofrance_wave")
    assert out["hourly"]["swell_wave_height"] == [0.5, 0.6]
    assert "swell_wave_height_meteofrance_wave" not in out["hourly"]
    assert out["hourly"]["swell_wave_period"] == [12.0, 12.1]
    assert out["hourly"]["secondary_swell_wave_height"] == [None, None]
    assert out["hourly"]["wind_wave_direction"] == [None, None]
    assert out["hourly_units"]["swell_wave_height"] == "m"
    assert raw["hourly"].get("swell_wave_height_meteofrance_wave") == [0.5, 0.6]  # input untouched


def test_normalise_weather_missing_uv_and_daily():
    raw = {"hourly": {"time": ["a", "b", "c"], "temperature_2m": [27, 27, 28], "uv_index": [1, 2]}, "daily": {"time": ["d"]}}
    out = bf.normalise_hourly(raw, bf.WEATHER_HOURLY, bf.WEATHER_DAILY)
    assert out["hourly"]["uv_index"] == [None, None, None]  # wrong length counts as missing
    assert out["hourly"]["precipitation_probability"] == [None] * 3
    assert out["daily"]["sunrise"] == [None]


def test_fetch_marine_records_grid_model_and_url(monkeypatch):
    hindcast = json.loads((FIXTURES / "marine_fresh.json").read_text())
    seen = []

    def fake_get(url, timeout=45):
        seen.append(url)
        return json.dumps({k: v for k, v in hindcast.items() if not k.startswith("_")}).encode()

    monkeypatch.setattr(bf, "_get", fake_get)
    now = datetime(2027, 1, 2, 5, 0, tzinfo=CR)
    payload = bf.fetch_marine("2026-12-31", "2027-01-02", now=now)
    assert len(seen) == 1 and "models=meteofrance_wave" in seen[0]
    assert payload["_url"] == seen[0]
    assert payload["_model"] == "meteofrance_wave"
    assert (payload["latitude"], payload["longitude"]) == (9.833336, -85.5)
    assert (payload["_requested_lat"], payload["_requested_lon"]) == (9.875, -85.54166)
    assert payload["_fetched_at"] == "2027-01-02T05:00:00-06:00"
    assert not bf.grid_changed(payload)
    assert bf.grid_changed({"latitude": 9.875, "longitude": -85.54166})
    for name in bf.TRAIN_VARIABLES:
        assert len(payload["hourly"][name]) == 72 and None not in payload["hourly"][name]


def test_fetch_weather_cache_reuses_same_day(monkeypatch, tmp_path):
    calls = []
    body = {"latitude": 9.876977, "longitude": -85.51575, "hourly": {"time": ["2026-12-31T00:00"], "uv_index": [0]},
            "daily": {"time": ["2026-12-31"], "sunrise": ["2026-12-31T05:50"], "sunset": ["2026-12-31T17:30"]}}

    def fake_get(url, timeout=45):
        calls.append(url)
        return json.dumps(body).encode()

    monkeypatch.setattr(bf, "_get", fake_get)
    now = datetime(2027, 1, 2, 5, 0, tzinfo=CR)
    a = bf.fetch_weather("2026-12-31", "2026-12-31", archive=True, cache_dir=tmp_path, now=now)
    b = bf.fetch_weather("2026-12-31", "2026-12-31", archive=True, cache_dir=tmp_path, now=now)
    assert len(calls) == 1 and a["hourly"] == b["hourly"]
    assert a["_source"] == "historical-forecast" and "historical-forecast-api" in a["_url"]
    assert a["hourly"]["wind_gusts_10m"] == [None]
    bf.fetch_weather("2026-12-31", "2026-12-31", archive=True, cache_dir=tmp_path, now=now + timedelta(days=1))
    assert len(calls) == 2  # a new day fetches again


def test_merge_payloads_concatenates_chunks():
    p1 = {"latitude": 1, "longitude": 2, "_url": "u1", "hourly": {"time": ["a"], "x": [1]}, "daily": {"time": ["d1"]}}
    p2 = {"latitude": 1, "longitude": 2, "_url": "u2", "hourly": {"time": ["b"], "x": [2]}, "daily": {"time": ["d2"]}}
    out = bf.merge_payloads([p1, p2])
    assert out["hourly"] == {"time": ["a", "b"], "x": [1, 2]}
    assert out["daily"]["time"] == ["d1", "d2"]
    assert out["_urls"] == ["u1", "u2"] and "_grids" not in out


# ---------------------------------------------------------------- history merge logic


def _fake_day(d, tag, complete=True):
    return {"date": d, "tag": tag, "complete": complete}


@pytest.fixture
def fake_pipeline(monkeypatch):
    """Fake fetchers and a fake samara.beach.days so the merge logic is tested on its own."""
    requests = []

    def fake_marine(a, b, cache_dir=None, now=None):
        requests.append(("marine", a, b))
        return {"_url": f"m{a}", "hourly": {"time": [], "range": [(a, b)]}}

    def fake_weather(a, b, archive=False, cache_dir=None, now=None):
        assert archive
        requests.append(("weather", a, b))
        return {"_url": f"w{a}", "hourly": {"time": []}}

    fake_days = types.ModuleType("samara.beach.days")
    fake_days.incomplete = set()

    def assemble_days(dates, marine, weather, extrema, data_kind):
        return [_fake_day(d, f"new-{data_kind(d)}", d not in fake_days.incomplete) for d in dates]

    def build_document(kind, days, marine, weather, generated_at):
        return {"kind": kind, "days": days}

    fake_days.assemble_days, fake_days.build_document = assemble_days, build_document
    monkeypatch.setitem(sys.modules, "samara.beach.days", fake_days)
    monkeypatch.setattr(bh.beach_fetch, "fetch_marine", fake_marine)
    monkeypatch.setattr(bh.beach_fetch, "fetch_weather", fake_weather)
    monkeypatch.setattr(bh, "load_extrema", lambda: [])
    return types.SimpleNamespace(requests=requests, days=fake_days)


NOW = datetime(2027, 1, 2, 5, 0, tzinfo=CR)


def test_backfill_from_scratch_is_continuous(fake_pipeline):
    doc = bh.build_history("2026-12-05", None, None, now=NOW, cache_dir=None)
    dates = [d["date"] for d in doc["days"]]
    assert dates == bh.date_range("2026-12-05", "2027-01-02") and len(dates) == 29
    assert doc["days"][-1]["tag"] == "new-forecast"  # run date with hours still ahead
    assert all(d["tag"] == "new-hindcast" for d in doc["days"][:-1])
    assert ("marine", "2026-12-05", "2027-01-02") in fake_pipeline.requests


def test_update_keeps_old_refreshes_recent_adds_missing(fake_pipeline):
    previous = {"days": [_fake_day(d, "old") for d in bh.date_range("2026-12-05", "2026-12-31")]}
    del previous["days"][10]  # a hole: 2026-12-15 is missing
    doc = bh.build_history("2026-12-05", None, previous, now=NOW, cache_dir=None)
    by = {d["date"]: d["tag"] for d in doc["days"]}
    assert list(by) == bh.date_range("2026-12-05", "2027-01-02")
    assert by["2026-12-29"] == "old"  # 4 days before the run date: stable, kept
    assert by["2026-12-15"] == "new-hindcast"  # missing: filled
    for d in ("2026-12-30", "2026-12-31", "2027-01-01"):
        assert by[d] == "new-hindcast"  # recent: refreshed
    assert by["2027-01-02"] == "new-forecast"
    fetched = sorted({(a, b) for kind, a, b in fake_pipeline.requests if kind == "marine"})
    assert fetched == [("2026-12-15", "2026-12-15"), ("2026-12-30", "2027-01-02")]


def test_update_never_drops_stored_days(fake_pipeline):
    previous = {"days": [_fake_day(d, "old") for d in bh.date_range("2026-12-01", "2026-12-10")]}
    doc = bh.build_history("2026-12-05", None, previous, now=NOW, cache_dir=None)
    dates = [d["date"] for d in doc["days"]]
    assert dates[0] == "2026-12-01" and dates == bh.date_range("2026-12-01", "2027-01-02")


def test_incomplete_refresh_does_not_replace_complete_day(fake_pipeline):
    previous = {"days": [_fake_day(d, "old") for d in bh.date_range("2026-12-05", "2027-01-01")]}
    fake_pipeline.days.incomplete = {"2026-12-31"}
    doc = bh.build_history("2026-12-05", None, previous, now=NOW, cache_dir=None)
    by = {d["date"]: d["tag"] for d in doc["days"]}
    assert by["2026-12-31"] == "old" and by["2027-01-01"] == "new-hindcast"


def test_rebuild_ignores_stored_days(fake_pipeline):
    previous = {"days": [_fake_day(d, "old") for d in bh.date_range("2026-12-05", "2027-01-01")]}
    doc = bh.build_history("2026-12-05", None, previous, rebuild=True, now=NOW, cache_dir=None)
    assert all(d["tag"].startswith("new") for d in doc["days"])


def test_fetch_failure_keeps_previous_file(fake_pipeline, monkeypatch, tmp_path):
    out = tmp_path / "beaches-history.json"
    out.write_text('{"kind":"history","days":[]}')

    def boom(*a, **k):
        raise OSError("network down")

    monkeypatch.setattr(bh.beach_fetch, "fetch_marine", boom)
    args = types.SimpleNamespace(out=out, start="2026-12-05", end=None, rebuild=False)
    assert bh.main_cli(args) == 0
    assert out.read_text() == '{"kind":"history","days":[]}'


def test_data_kind_run_date():
    assert bh.data_kind_for(NOW)("2027-01-01") == "hindcast"
    assert bh.data_kind_for(NOW)("2027-01-02") == "forecast"
    assert bh.data_kind_for(NOW.replace(hour=23, minute=30))("2027-01-02") == "hindcast"


def test_contiguous_runs():
    assert bh.contiguous_runs(["2026-12-07", "2026-12-05", "2026-12-06", "2026-12-09"]) == [
        ("2026-12-05", "2026-12-07"), ("2026-12-09", "2026-12-09")]


# ---------------------------------------------------------------- coverage


def _synthetic_day(d, null_hour=None):
    bay = {f: [1.0] * 24 for f in bh.WAVE_FIELDS}
    if null_hour is not None:
        bay["swell_m"][null_hour] = None
    return {"date": d, "complete": null_hour is None, "times": [f"{d}T{h:02d}:00:00-06:00" for h in range(24)], "bay": bay,
            "pins": {k: {"kj": [1.0] * 24, "summary": {}} for k in bh.PIN_KEYS}}


def test_coverage_helper_reports_gaps_and_nulls():
    days = [_synthetic_day(d) for d in bh.date_range("2026-12-05", "2026-12-10")]
    days[2] = _synthetic_day(days[2]["date"], null_hour=7)
    del days[4]
    cov = bh.coverage({"days": days})
    assert cov["first"] == "2026-12-05" and cov["last"] == "2026-12-10"
    assert cov["missing_dates"] == ["2026-12-09"]
    assert cov["null_wave_hours"] == ["2026-12-07T07"]
    assert cov["incomplete_days"] == ["2026-12-07"]
    assert cov["nulls"] == {"bay.swell_m": 1}
    assert not cov["bad_lengths"]


# ---------------------------------------------------------------- integration with the real day builder


def test_build_history_with_real_days_module(monkeypatch):
    """Hindcast inputs through the real assemble_days/build_document, offline."""
    marine = json.loads((FIXTURES / "marine_fresh.json").read_text())
    marine = bf.normalise_hourly(marine, bf.MARINE_VARIABLES, model=bf.MARINE_MODEL)
    marine.update(_model=bf.MARINE_MODEL, _requested_lat=9.875, _requested_lon=-85.54166, _fetched_at="2027-01-02T02:48:11-06:00")
    wind = json.loads((FIXTURES / "wind_fresh.json").read_text())
    weather = bf.normalise_hourly(wind, bf.WEATHER_HOURLY, bf.WEATHER_DAILY)
    weather.update(_requested_lat=9.876977, _requested_lon=-85.51575, _fetched_at="2027-01-02T02:48:11-06:00")

    def slice_payload(p, a, b):
        out = dict(p)
        for block in ("hourly", "daily"):
            if block in p:
                keep = [i for i, t in enumerate(p[block]["time"]) if a <= t[:10] <= b]
                out[block] = {k: [v[i] for i in keep] for k, v in p[block].items()}
        return out

    monkeypatch.setattr(bh.beach_fetch, "fetch_marine", lambda a, b, **k: slice_payload(marine, a, b))
    monkeypatch.setattr(bh.beach_fetch, "fetch_weather", lambda a, b, archive=False, **k: slice_payload(weather, a, b))
    doc = bh.build_history("2026-12-31", "2027-01-01", None, now=NOW, cache_dir=None)
    assert doc["kind"] == "history"
    assert not bh.validate(doc)
    cov = bh.coverage(doc, "2026-12-31", "2027-01-01")
    assert cov["days"] == 2 and not cov["missing_dates"] and not cov["bad_lengths"]
    assert not cov["null_wave_hours"]
    assert [d["data_kind"] for d in doc["days"]] == ["hindcast", "hindcast"]


# ---------------------------------------------------------------- the published history file


@pytest.mark.skipif(not HISTORY_FILE.exists(), reason="docs/history/beaches-history.json not built yet")
def test_published_history_coverage(capsys):
    doc = json.loads(HISTORY_FILE.read_text())
    assert doc["kind"] == "history"
    cov = bh.coverage(doc)
    with capsys.disabled():
        print("\n" + bh.summary_line(cov))
        if cov["null_wave_hours"]:
            print(f"null wave hours ({len(cov['null_wave_hours'])}): {cov['null_wave_hours'][:48]}")
    assert cov["first"] == "2026-12-05"
    assert not cov["missing_dates"] and not cov["duplicate_dates"] and not cov["out_of_order"]
    assert not cov["bad_lengths"]
    for day in doc["days"]:
        assert sorted(day["pins"]) == sorted(bh.PIN_KEYS)
        for key in bh.PIN_KEYS:
            assert len(day["pins"][key]["kj"]) == 24
    assert not bh.validate(doc)
