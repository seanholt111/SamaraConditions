"""Open-Meteo fetches for the per-beach model (Build 5), with fetch hygiene.

Fetch hygiene (wave review, finding 4 "fix"):

* The marine model is named in the request: ``models=meteofrance_wave``. Checked for real on
  2027-01-02 against the hindcast input ``tests/fixtures/hindcast/marine_fresh.json`` (fetched with no
  ``models`` parameter): for 2026-12-31..2027-01-01 all 48 hours x 12 variables (the nine train
  variables plus wave_height/period/direction) were identical with and without the named model, and
  over 2026-12-05..2027-01-02 (696 hours x 12 variables, 8352 values) named vs default differed in
  0 values, with no nulls in either. With a single model Open-Meteo does not suffix the variable
  names; ``normalise_hourly`` still strips a ``_<model>`` suffix in case the layout changes.
  Naming the model therefore changes nothing today and stops a silent provider switch later.
* Every payload records where the numbers came from: ``latitude``/``longitude`` as returned (the
  resolved grid cell, expected 9.8333, -85.5 for the marine request), ``_requested_lat``,
  ``_requested_lon``, ``_url``, ``_fetched_at`` (ISO, Costa Rica offset) and, for marine, ``_model``.
* Hourly keys are always the plain Open-Meteo names; a variable the API does not return becomes an
  array of None of the right length, so downstream code can rely on the keys.
* Raw downloads can be cached (``cache_dir``); a cache file is keyed by the URL and the Costa Rica
  date of the fetch, so reruns on the same day reuse it and the next day fetches fresh values.

Weather sources: ``archive=False`` is the normal forecast API. ``archive=True`` is the Historical
Forecast API (historical-forecast-api.open-meteo.com), which archives the same forecast model runs.
Checked on 2027-01-02 for 2026-12-05..2027-01-02: it returned all eleven hourly variables
(including uv_index and precipitation_probability) and daily sunrise/sunset with no nulls, and every
value was identical to the normal forecast API asked for the same past dates. The normal API only
serves roughly the last three months of past dates, so the archive API is the one source used for
history. Marine history is the normal marine endpoint with past start/end dates (what the hindcast
did); 2026-12-05..2027-01-02 returned all nine train variables with no nulls.
"""

from __future__ import annotations

import hashlib
import json
import urllib.parse
from datetime import date, datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

from samara.fetch import FORECAST_LAT, FORECAST_LON, MARINE_LAT, MARINE_LON, _get

CR = ZoneInfo("America/Costa_Rica")
TIMEZONE = "America/Costa_Rica"

MARINE_ENDPOINT = "https://marine-api.open-meteo.com/v1/marine"
FORECAST_ENDPOINT = "https://api.open-meteo.com/v1/forecast"
ARCHIVE_ENDPOINT = "https://historical-forecast-api.open-meteo.com/v1/forecast"

MARINE_MODEL = "meteofrance_wave"
DEFAULT_MODEL_LABEL = "default (best match)"
EXPECTED_GRID = (9.8333, -85.5)

TRAIN_VARIABLES = [
    "swell_wave_height",
    "swell_wave_period",
    "swell_wave_direction",
    "secondary_swell_wave_height",
    "secondary_swell_wave_period",
    "secondary_swell_wave_direction",
    "wind_wave_height",
    "wind_wave_period",
    "wind_wave_direction",
]
MARINE_VARIABLES = TRAIN_VARIABLES + ["wave_height", "wave_period", "wave_direction"]

WEATHER_HOURLY = [
    "temperature_2m",
    "relative_humidity_2m",
    "wind_speed_10m",
    "wind_gusts_10m",
    "wind_direction_10m",
    "shortwave_radiation",
    "surface_pressure",
    "cloud_cover",
    "precipitation",
    "precipitation_probability",
    "uv_index",
]
WEATHER_DAILY = ["sunrise", "sunset"]

CHUNK_DAYS = 31  # one request per month of dates at most; Open-Meteo is free, keep it light


def _query(params: dict) -> str:
    return urllib.parse.urlencode(params, safe=",")


def marine_url(start: str, end: str, model: str | None = MARINE_MODEL) -> str:
    params = {
        "latitude": MARINE_LAT,
        "longitude": MARINE_LON,
        "hourly": ",".join(MARINE_VARIABLES),
        "timezone": TIMEZONE,
        "start_date": start,
        "end_date": end,
        "cell_selection": "sea",
    }
    if model:
        params["models"] = model
    return f"{MARINE_ENDPOINT}?{_query(params)}"


def weather_url(start: str, end: str, archive: bool = False) -> str:
    params = {
        "latitude": FORECAST_LAT,
        "longitude": FORECAST_LON,
        "hourly": ",".join(WEATHER_HOURLY),
        "daily": ",".join(WEATHER_DAILY),
        "wind_speed_unit": "kmh",
        "timezone": TIMEZONE,
        "start_date": start,
        "end_date": end,
    }
    return f"{ARCHIVE_ENDPOINT if archive else FORECAST_ENDPOINT}?{_query(params)}"


def _plain_block(block: dict | None, variables: list[str], model: str | None) -> dict:
    """Strip a ``_<model>`` suffix from keys and fill missing variables with None arrays."""
    block = dict(block or {})
    if model:
        suffix = f"_{model}"
        for key in list(block):
            if key.endswith(suffix):
                plain = key[: -len(suffix)]
                value = block.pop(key)
                block.setdefault(plain, value)
    n = len(block.get("time") or [])
    for name in variables:
        values = block.get(name)
        if not isinstance(values, list) or len(values) != n:
            block[name] = [None] * n
    return block


def normalise_hourly(payload: dict, hourly: list[str], daily: list[str] | None = None, model: str | None = None) -> dict:
    """Return a copy of an Open-Meteo payload with plain hourly/daily keys and None-filled gaps."""
    out = dict(payload)
    out["hourly"] = _plain_block(payload.get("hourly"), hourly, model)
    units = dict(payload.get("hourly_units") or {})
    if model:
        suffix = f"_{model}"
        for key in list(units):
            if key.endswith(suffix):
                units.setdefault(key[: -len(suffix)], units.pop(key))
    out["hourly_units"] = units
    if daily is not None:
        out["daily"] = _plain_block(payload.get("daily"), daily, model)
    return out


def annotate(payload: dict, url: str, requested_lat: float, requested_lon: float, fetched_at: datetime, **extra) -> dict:
    payload["_url"] = url
    payload["_requested_lat"] = requested_lat
    payload["_requested_lon"] = requested_lon
    payload["_fetched_at"] = fetched_at.astimezone(CR).isoformat(timespec="seconds")
    payload.update(extra)
    return payload


def grid_changed(payload: dict, expected: tuple[float, float] = EXPECTED_GRID, tolerance: float = 0.01) -> bool:
    lat, lon = payload.get("latitude"), payload.get("longitude")
    if lat is None or lon is None:
        return True
    return abs(lat - expected[0]) > tolerance or abs(lon - expected[1]) > tolerance


def _download(url: str, cache_dir: Path | None, now: datetime) -> dict:
    """GET JSON; with cache_dir, keep the raw bytes keyed by URL and the CR date of the fetch."""
    path = None
    if cache_dir is not None:
        key = hashlib.sha256(url.encode()).hexdigest()[:16]
        path = Path(cache_dir) / f"{now.astimezone(CR):%Y-%m-%d}-{key}.json"
        if path.exists():
            return json.loads(path.read_bytes())
    raw = _get(url, timeout=60)
    payload = json.loads(raw)
    if payload.get("error"):
        raise RuntimeError(f"Open-Meteo error: {payload.get('reason', payload)}")
    if path is not None:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_bytes(raw)
        tmp.replace(path)
    return payload


def date_chunks(start: str, end: str, days: int = CHUNK_DAYS) -> list[tuple[str, str]]:
    first, last = date.fromisoformat(start), date.fromisoformat(end)
    if last < first:
        raise ValueError(f"end {end} before start {start}")
    out = []
    while first <= last:
        stop = min(first + timedelta(days=days - 1), last)
        out.append((first.isoformat(), stop.isoformat()))
        first = stop + timedelta(days=1)
    return out


def merge_payloads(parts: list[dict]) -> dict:
    """Concatenate chunked payloads (same variables) into one; header fields from the first part."""
    if not parts:
        raise ValueError("nothing to merge")
    if len(parts) == 1:
        return parts[0]
    out = dict(parts[0])
    for block in ("hourly", "daily"):
        if block not in parts[0]:
            continue
        merged: dict[str, list] = {}
        for part in parts:
            for key, values in part[block].items():
                merged.setdefault(key, []).extend(values)
        out[block] = merged
    out["_urls"] = [p.get("_url") for p in parts]
    grids = {(p.get("latitude"), p.get("longitude")) for p in parts}
    if len(grids) > 1:
        out["_grids"] = sorted(grids, key=str)
    return out


def fetch_marine(start: str, end: str, *, cache_dir: Path | None = None, now: datetime | None = None) -> dict:
    now = now or datetime.now(CR)
    parts = []
    for a, b in date_chunks(start, end):
        url = marine_url(a, b)
        payload = normalise_hourly(_download(url, cache_dir, now), MARINE_VARIABLES, model=MARINE_MODEL)
        parts.append(annotate(payload, url, MARINE_LAT, MARINE_LON, now, _model=MARINE_MODEL))
    return merge_payloads(parts)


def fetch_weather(start: str, end: str, archive: bool = False, *, cache_dir: Path | None = None, now: datetime | None = None) -> dict:
    now = now or datetime.now(CR)
    parts = []
    for a, b in date_chunks(start, end):
        url = weather_url(a, b, archive)
        payload = normalise_hourly(_download(url, cache_dir, now), WEATHER_HOURLY, WEATHER_DAILY)
        parts.append(
            annotate(payload, url, FORECAST_LAT, FORECAST_LON, now, _source="historical-forecast" if archive else "forecast")
        )
    return merge_payloads(parts)
