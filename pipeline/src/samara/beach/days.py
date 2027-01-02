"""Per-day assembly of the Build 5 beach files (docs/DATA-CONTRACT-build5.md).

Pure: no network and no clock. Every function here takes the Open-Meteo payload
dicts it needs and tolerates missing variables or hours (they come out null).
"""

from __future__ import annotations

import math
from datetime import date as Date
from datetime import datetime, timedelta
from pathlib import Path
from typing import Callable
from urllib.parse import parse_qs, urlparse
from zoneinfo import ZoneInfo

import numpy as np

from samara.tides import Extremum
from samara.wbgt import sun_and_shade

CR = ZoneInfo("America/Costa_Rica")
ROOT = Path(__file__).resolve().parents[4]
TIDES_PATH = ROOT / "data" / "tides-puntarenas-2026-2027.json"
WEEKDAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

FT = 0.3048
TIDE_REAL_FACTOR = 0.78
EXPECTED_GRID_LAT = 9.8333
EXPECTED_GRID_LON = -85.5
GRID_TOLERANCE_DEG = 0.01
DAYLIGHT_HOURS = (6, 18)
REFERENCE_HOURS = (6, 21)

TRAINS = {
    "swell": ("swell_wave_height", "swell_wave_period", "swell_wave_direction"),
    "swell2": ("secondary_swell_wave_height", "secondary_swell_wave_period", "secondary_swell_wave_direction"),
    "windsea": ("wind_wave_height", "wind_wave_period", "wind_wave_direction"),
}
# A train whose height is at or below this needs no period or direction (validly absent).
ABSENT_TRAIN_M = 0.01

# Weather variables that make a day `complete`. precipitation_probability and uv_index are
# left out on purpose: the Open-Meteo archive used for past days does not have them.
WEATHER_BASICS = (
    "temperature_2m", "relative_humidity_2m", "wind_speed_10m", "wind_direction_10m",
    "shortwave_radiation", "surface_pressure", "cloud_cover", "precipitation",
)


# --- small helpers -------------------------------------------------------------------------

def stamp(dt: datetime) -> str:
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=CR)
    return dt.astimezone(CR).isoformat(timespec="seconds")


def _local(text: str) -> datetime:
    """Open-Meteo local time 'YYYY-MM-DDTHH:MM' (or a full ISO stamp) -> aware CR datetime."""
    dt = datetime.fromisoformat(text)
    return dt.replace(tzinfo=CR) if dt.tzinfo is None else dt.astimezone(CR)


def _num(value, nd: int):
    """Round a number for JSON. NaN / None / inf -> None. nd == 0 gives an int."""
    if value is None:
        return None
    x = float(value)
    if not math.isfinite(x):
        return None
    if nd == 0:
        return int(round(x))
    return round(x, nd)


def _nums(values, nd: int) -> list:
    return [_num(v, nd) for v in values]


def _hour_keys(dates: list[str]) -> list[str]:
    return [f"{d}T{h:02d}:00" for d in dates for h in range(24)]


def _series(payload: dict | None, var: str, keys: list[str]) -> np.ndarray:
    """Hourly variable aligned to `keys`; missing variable, hour or value -> NaN."""
    out = np.full(len(keys), np.nan)
    if not payload:
        return out
    hourly = payload.get("hourly") or {}
    times = hourly.get("time") or []
    values = hourly.get(var)
    if values is None:
        return out
    index = {t[:16]: i for i, t in enumerate(times)}
    for j, key in enumerate(keys):
        i = index.get(key)
        if i is None or i >= len(values):
            continue
        v = values[i]
        if v is None:
            continue
        try:
            out[j] = float(v)
        except (TypeError, ValueError):
            continue
    return out


def _daily(payload: dict | None, var: str) -> dict[str, str]:
    daily = (payload or {}).get("daily") or {}
    times = daily.get("time") or []
    values = daily.get(var) or []
    return {t: v for t, v in zip(times, values) if v is not None}


def tide_table_ft(times: list[datetime], extrema: list[Extremum]) -> np.ndarray:
    """Vectorised samara.tides.height_at: cosine between the surrounding extrema, NaN outside."""
    out = np.full(len(times), np.nan)
    if len(extrema) < 2 or not times:
        return out
    ordered = sorted(extrema, key=lambda e: e.time)
    t = np.array([e.time.timestamp() for e in ordered])
    ft = np.array([e.feet for e in ordered], dtype=float)
    w = np.array([x.timestamp() for x in times])
    i = np.clip(np.searchsorted(t, w, side="right") - 1, 0, len(t) - 2)
    span = t[i + 1] - t[i]
    p = np.where(span > 0, (w - t[i]) / np.where(span > 0, span, 1.0), 0.0)
    h = ft[i] + (ft[i + 1] - ft[i]) * (1 - np.cos(np.pi * p)) / 2
    ok = (w >= t[0]) & (w <= t[-1])
    out[ok] = h[ok]
    return out


def load_extrema(path: Path | None = None) -> list[Extremum]:
    """The bundled Puntarenas hi/lo table as Extremum objects."""
    from samara.build import load_bundled_tides

    return load_bundled_tides(path or TIDES_PATH)


def _train_ok(h: np.ndarray, t: np.ndarray, d: np.ndarray) -> np.ndarray:
    full = np.isfinite(h) & np.isfinite(t) & np.isfinite(d)
    absent = np.isfinite(h) & (h <= ABSENT_TRAIN_M)
    return full | absent


def _wbgt(times: list[datetime], solar, pres, temp, rh, wind_kmh) -> tuple[np.ndarray, np.ndarray]:
    sun = np.full(len(times), np.nan)
    shade = np.full(len(times), np.nan)
    for j, when in enumerate(times):
        inputs = (solar[j], pres[j], temp[j], rh[j], wind_kmh[j])
        if not all(np.isfinite(inputs)):
            continue
        try:
            s, sh, _ = sun_and_shade(
                when.year, when.month, when.day, when.hour,
                float(solar[j]), float(pres[j]), float(temp[j]), float(rh[j]), float(wind_kmh[j]) / 3.6,
            )
        except RuntimeError:
            continue
        sun[j], shade[j] = s, sh
    return sun, shade


def _peak(values: np.ndarray, times: list[str]):
    if not np.isfinite(values).any():
        return None, None
    i = int(np.nanargmax(values))
    return values[i], times[i]


def _nanstat(fn, values: np.ndarray):
    v = values[np.isfinite(values)]
    return fn(v) if v.size else None


# --- days ----------------------------------------------------------------------------------

def assemble_days(
    dates: list[str],
    marine: dict | None,
    weather: dict | None,
    extrema: list[Extremum],
    data_kind: str | Callable[[str], str],
    hold_reassignments: bool = True,
) -> list[dict]:
    """Day objects per the Build 5 contract. The model runs once per pin over all hours.

    With ``hold_reassignments`` (the default, used by both published files) the marine payload
    first goes through ``samara.beach.clean.hold_reassigned_partitions``: hours that Open-Meteo
    interpolated across a swell-partition re-assignment take the nearer 3-hourly model step.
    The published ``bay`` swell arrays are the values the model used."""
    from samara.beach import model
    from samara.beach.clean import hold_reassigned_partitions

    if hold_reassignments:
        marine = hold_reassigned_partitions(marine)

    dates = [d if isinstance(d, str) else d.isoformat() for d in dates]
    keys = _hour_keys(dates)
    when = [_local(k) for k in keys]
    iso = [stamp(w) for w in when]
    n = len(keys)

    # wave inputs at the offshore cell
    trains: dict[str, tuple[np.ndarray, np.ndarray, np.ndarray]] = {}
    waves_ok = np.ones(n, dtype=bool)   # all three trains present or validly absent -> `complete`
    for name, (hv, tv, dv) in TRAINS.items():
        h, t, d = _series(marine, hv, keys), _series(marine, tv, keys), _series(marine, dv, keys)
        trains[name] = (h, t, d)
        waves_ok &= _train_ok(h, t, d)
    # The pin outputs need at least the primary swell (the model also runs on a partial set of
    # trains; without the primary swell that would be a misleadingly small number).
    swell_ok = _train_ok(*trains["swell"]) & np.isfinite(trains["swell"][0])

    tide = tide_table_ft(when, extrema)
    tide_ok = np.isfinite(tide)

    # weather
    w = {v: _series(weather, v, keys) for v in (
        "temperature_2m", "relative_humidity_2m", "wind_speed_10m", "wind_gusts_10m",
        "wind_direction_10m", "shortwave_radiation", "surface_pressure", "cloud_cover",
        "precipitation", "precipitation_probability", "uv_index",
    )}
    weather_ok = np.ones(n, dtype=bool)
    for v in WEATHER_BASICS:
        weather_ok &= np.isfinite(w[v])
    wbgt_sun, wbgt_shade = _wbgt(
        when, w["shortwave_radiation"], w["surface_pressure"], w["temperature_2m"],
        w["relative_humidity_2m"], w["wind_speed_10m"],
    )

    # the model, once per pin over every hour; hours without the primary swell or tide come out null
    valid = swell_ok & tide_ok
    pins = model.load_pins()
    per_pin: dict[str, dict] = {}
    kj_offshore = None
    for pin in pins:
        out = model.run_pin(pin, trains, tide)
        ref = np.asarray(model.reference_kj(pin, trains), dtype=float)
        ref = np.where(swell_ok, ref, np.nan)
        arrays = {}
        for key in ("kj", "breaker_m", "break_m", "break_m_p10", "break_m_p90", "iribarren"):
            arrays[key] = np.where(valid, np.asarray(out[key], dtype=float), np.nan)
        types = list(out["breaker_type"])
        arrays["breaker_type"] = [types[j] if valid[j] else None for j in range(n)]
        arrays["ref"] = ref
        per_pin[pin["key"]] = arrays
        if kj_offshore is None:
            kj_offshore = np.where(swell_ok, np.asarray(out["kj_offshore"], dtype=float), np.nan)
    if kj_offshore is None:
        kj_offshore = np.full(n, np.nan)

    sunrise = _daily(weather, "sunrise")
    sunset = _daily(weather, "sunset")
    ordered = sorted(extrema, key=lambda e: e.time)

    days = []
    for k, d in enumerate(dates):
        sl = slice(24 * k, 24 * k + 24)
        day_times = iso[sl]
        day0 = _local(f"{d}T00:00")
        day1 = day0 + timedelta(days=1)
        kind = data_kind(d) if callable(data_kind) else data_kind

        own = [i for i, e in enumerate(ordered) if day0 <= e.time < day1]
        before = [i for i, e in enumerate(ordered) if e.time < day0]
        after = [i for i, e in enumerate(ordered) if e.time >= day1]
        picked = ([before[-1]] if before else []) + own + ([after[0]] if after else [])
        tide_extrema = [
            {
                "time": stamp(ordered[i].time),
                "kind": ordered[i].kind,
                "table_ft": _num(ordered[i].feet, 1),
                "real_ft": _num(ordered[i].feet * TIDE_REAL_FACTOR, 1),
            }
            for i in picked
        ]

        def cut(a):
            return a[sl]

        wind = cut(w["wind_speed_10m"])
        bay = {
            "tide_ft": _nums(cut(tide), 1),
            "tide_real_ft": _nums(cut(tide) * TIDE_REAL_FACTOR, 1),
            "uv_index": _nums(cut(w["uv_index"]), 1),
            "wind_kmh": _nums(wind, 1),
            "wind_gust_kmh": _nums(cut(w["wind_gusts_10m"]), 1),
            "wind_from_deg": _nums(cut(w["wind_direction_10m"]), 0),
            "cloud_pct": _nums(cut(w["cloud_cover"]), 0),
            "rain_prob_pct": _nums(cut(w["precipitation_probability"]), 0),
            "rain_mm": _nums(cut(w["precipitation"]), 1),
            "temp_c": _nums(cut(w["temperature_2m"]), 1),
            "rh_pct": _nums(cut(w["relative_humidity_2m"]), 0),
            "wbgt_sun_c": _nums(cut(wbgt_sun), 1),
            "wbgt_shade_c": _nums(cut(wbgt_shade), 1),
        }
        for name, prefix in (("swell", "swell"), ("swell2", "swell2"), ("windsea", "windsea")):
            h, t, dd = trains[name]
            bay[f"{prefix}_m"] = _nums(cut(h), 2)
            bay[f"{prefix}_period_s"] = _nums(cut(t), 2)
            bay[f"{prefix}_from_deg"] = _nums(cut(dd), 0)
        bay["kj_offshore"] = _nums(cut(kj_offshore), 2)

        bay_summary = {
            "uv_max": _num(_nanstat(np.max, cut(w["uv_index"])), 1),
            "wind_kmh_min": _num(_nanstat(np.min, wind), 1),
            "wind_kmh_max": _num(_nanstat(np.max, wind), 1),
            "gust_kmh_max": _num(_nanstat(np.max, cut(w["wind_gusts_10m"])), 1),
            "cloud_pct_mean": _num(_nanstat(np.mean, cut(w["cloud_cover"])), 0),
            "rain_prob_pct_max": _num(_nanstat(np.max, cut(w["precipitation_probability"])), 0),
            "rain_mm_total": _num(_nanstat(np.sum, cut(w["precipitation"])), 1),
            "wbgt_sun_max_c": _num(_nanstat(np.max, cut(wbgt_sun)), 1),
        }

        pins_out = {}
        lo, hi = DAYLIGHT_HOURS
        r0, r1 = REFERENCE_HOURS
        for pin in pins:
            a = per_pin[pin["key"]]
            kj = np.array([np.nan if v is None else v for v in _nums(cut(a["kj"]), 2)], dtype=float)
            types = a["breaker_type"][sl]
            peak, peak_time = _peak(kj, day_times)
            daylight = kj[lo:hi + 1]
            ref = cut(a["ref"])[r0:r1 + 1]
            pins_out[pin["key"]] = {
                "kj": _nums(kj, 2),
                "breaker_ft": _nums(cut(a["breaker_m"]) / FT, 1),
                "break_ft": _nums(cut(a["break_m"]) / FT, 1),
                "break_ft_p10": _nums(cut(a["break_m_p10"]) / FT, 1),
                "break_ft_p90": _nums(cut(a["break_m_p90"]) / FT, 1),
                "iribarren": _nums(cut(a["iribarren"]), 2),
                "breaker_type": types,
                "summary": {
                    "peak_kj": _num(peak, 2),
                    "peak_time": peak_time,
                    "min_kj": _num(_nanstat(np.min, daylight), 2),
                    "max_kj": _num(_nanstat(np.max, daylight), 2),
                    "ref_kj": _num(_nanstat(np.median, ref), 2),
                    "dump_hours": sum(1 for x in types if x == "shore_dump"),
                    "dump_hours_daylight": sum(1 for x in types[lo:hi + 1] if x == "shore_dump"),
                },
            }

        complete = bool(waves_ok[sl].all() and tide_ok[sl].all() and weather_ok[sl].all())
        days.append({
            "date": d,
            "weekday": WEEKDAYS[Date.fromisoformat(d).weekday()],
            "data_kind": kind,
            "complete": complete,
            "sunrise": stamp(_local(sunrise[d])) if d in sunrise else None,
            "sunset": stamp(_local(sunset[d])) if d in sunset else None,
            "tide_extrema": tide_extrema,
            "times": day_times,
            "bay": bay,
            "bay_summary": bay_summary,
            "pins": pins_out,
        })
    return days


# --- document ------------------------------------------------------------------------------

def _requested(payload: dict | None, axis: str):
    payload = payload or {}
    value = payload.get(f"_requested_{axis}")
    if value is None and payload.get("_url"):
        query = parse_qs(urlparse(payload["_url"]).query)
        raw = query.get("latitude" if axis == "lat" else "longitude")
        if raw:
            try:
                value = float(raw[0].split(",")[0])
            except ValueError:
                value = None
    return None if value is None else float(value)


def _grid(payload: dict | None, key: str):
    value = (payload or {}).get(key)
    return None if value is None else float(value)


def _as_of(payload: dict | None, generated: str) -> str:
    payload = payload or {}
    value = payload.get("_fetched_at") or payload.get("_fetched_cr")
    if value is None:
        return generated
    if isinstance(value, datetime):
        return stamp(value)
    try:
        return stamp(datetime.fromisoformat(str(value)))
    except ValueError:
        return generated


def _has_hours(payload: dict | None) -> bool:
    return bool(payload and (payload.get("hourly") or {}).get("time"))


def _pin_static(pin: dict, reference: dict) -> dict:
    def local(k):
        return {"lo": k["lo"], "mid": k["mid"], "hi": k["hi"]}

    return {
        "id": pin["id"],
        "key": pin["key"],
        "name": pin["name"],
        "short_name": pin["short_name"],
        "beach": pin["beach"],
        "lat": pin["lat"],
        "lon": pin["lon"],
        "shore_normal_deg": pin["shore_normal_deg"],
        "open_window_deg": [list(s) for s in pin["sectors_land"]],
        "clear_window_deg": [list(s) for s in pin["sectors_clear"]],
        "local_factor": local(pin["k_local"]),
        "reference_kj": {k: reference[k] for k in ("q1", "median", "q3", "p90")},
    }


def build_week(days: list[dict], pin_keys: list[str]) -> dict:
    week = {}
    for key in pin_keys:
        peak, peak_time, dumps = None, None, 0
        for day in days:
            s = day["pins"][key]["summary"]
            dumps += s["dump_hours"]
            if s["peak_kj"] is not None and (peak is None or s["peak_kj"] > peak):
                peak, peak_time = s["peak_kj"], s["peak_time"]
        week[key] = {"peak_kj": peak, "peak_time": peak_time, "dump_hours": dumps}
    return {"pins": week}


def build_document(
    kind: str,
    days: list[dict],
    marine: dict | None,
    weather: dict | None,
    generated_at: datetime | str,
) -> dict:
    """The top-level Build 5 file (`forecast` or `history`)."""
    from samara.beach import model

    generated = generated_at if isinstance(generated_at, str) else stamp(generated_at)
    grid_lat, grid_lon = _grid(marine, "latitude"), _grid(marine, "longitude")
    grid_changed = (
        grid_lat is not None and grid_lon is not None
        and (abs(grid_lat - EXPECTED_GRID_LAT) > GRID_TOLERANCE_DEG or abs(grid_lon - EXPECTED_GRID_LON) > GRID_TOLERANCE_DEG)
    )
    weather_url = (weather or {}).get("_url") or ""
    sources = {
        "marine": {
            "provider": "Open-Meteo Marine",
            "model": (marine or {}).get("_model") or "meteofrance_wave",
            "requested_lat": _requested(marine, "lat"),
            "requested_lon": _requested(marine, "lon"),
            "grid_lat": grid_lat,
            "grid_lon": grid_lon,
            "expected_grid_lat": EXPECTED_GRID_LAT,
            "expected_grid_lon": EXPECTED_GRID_LON,
            "grid_changed": bool(grid_changed),
            "as_of": _as_of(marine, generated),
            "ok": _has_hours(marine),
        },
        "weather": {
            "provider": (
                "Open-Meteo Historical Forecast" if "historical-forecast" in weather_url
                else "Open-Meteo Archive" if "archive" in weather_url
                else "Open-Meteo Forecast"
            ),
            "requested_lat": _requested(weather, "lat"),
            "requested_lon": _requested(weather, "lon"),
            "grid_lat": _grid(weather, "latitude"),
            "grid_lon": _grid(weather, "longitude"),
            "as_of": _as_of(weather, generated),
            "ok": _has_hours(weather),
        },
        "tides": {
            "provider": "NOAA CO-OPS predictions, Puntarenas (bundled table)",
            "station": "9684403",
            "datum": "MLLW",
            "ok": bool(days) and all(any(v is not None for v in d["bay"]["tide_ft"]) for d in days),
        },
    }
    pins = model.load_pins()
    document = {
        "schema_version": 2,
        "kind": kind,
        "generated_at": generated,
        "timezone": "America/Costa_Rica",
        "model": model.model_constants(),
        "sources": sources,
        "pins": [_pin_static(p, p["reference_kj"]) for p in pins],
        "days": days,
    }
    if kind == "forecast":
        document["week"] = build_week(days, [p["key"] for p in pins])
    return document
