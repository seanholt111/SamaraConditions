"""History store: docs/history/beaches-history.json (kind "history").

Every date from 2026-12-05 through the run date (Costa Rica calendar), 24 hours x 6 pins per day,
computed with the same per-beach model as the forecast file from archived Open-Meteo values:
marine from the marine endpoint with past start/end dates (``models=meteofrance_wave``, the grid
point recorded), weather from the Historical Forecast API, tides from the bundled Puntarenas table
``data/tides-puntarenas-2026-2027.json``.

data_kind: a date before the run date is ``"hindcast"`` (all its hours are in the past and its
inputs are archived model values). The run date itself is ``"forecast"`` while any of its hours is
still ahead (the run happens before 23:00 CR), otherwise ``"hindcast"``; a date after the run date
(only if ``end`` is set later) is ``"forecast"``. The run date is refreshed on the next run, so it
turns into ``"hindcast"`` within a day.

Update path (what a scheduled run does):

1. Read the existing history file if there is one (``previous``).
2. Keep every stored day dated more than 3 days before the run date exactly as stored; archived
   model values for those days are stable, so they are not fetched again.
3. Fetch and compute only the dates that are missing from the file plus the recent ones (the run
   date and the 3 days before it), in as few requests as possible (contiguous runs, at most 31 days
   per request), and replace those days. A recomputed day that is incomplete never replaces a stored
   day that was complete.
4. Never drop a day that is already stored, even outside start..end; the date range of the result
   is continuous from its first stored/requested date through the last.
5. If any fetch fails or the result does not validate against pipeline/schema/beaches.schema.json,
   the previous file is kept unchanged.
``--rebuild`` ignores the stored days and recomputes every date from start through end.

Raw Open-Meteo downloads are cached under pipeline/.cache/beach-history/ (git-ignored), keyed by URL
and fetch date, so a rerun on the same day makes no new requests.
"""

from __future__ import annotations

import json
import os
import sys
import tempfile
import time
from datetime import date, datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

from samara.beach import fetch as beach_fetch

CR = ZoneInfo("America/Costa_Rica")
PIPELINE = Path(__file__).resolve().parents[3]
ROOT = PIPELINE.parent
CACHE_DIR = PIPELINE / ".cache" / "beach-history"
TIDES_PATH = ROOT / "data" / "tides-puntarenas-2026-2027.json"
SCHEMA_DIR = PIPELINE / "schema"
DEFAULT_OUT = ROOT / "docs" / "history" / "beaches-history.json"
HISTORY_START = "2026-12-05"
REFRESH_DAYS = 3
PIN_KEYS = ["samara_north", "samara_town", "samara_south", "carrillo_west", "carrillo_middle", "carrillo_east"]
WAVE_FIELDS = ["swell_m", "swell_period_s", "swell_from_deg", "swell2_m", "swell2_period_s", "swell2_from_deg",
               "windsea_m", "windsea_period_s", "windsea_from_deg"]


def date_range(start: str, end: str) -> list[str]:
    first, last = date.fromisoformat(start), date.fromisoformat(end)
    return [(first + timedelta(days=i)).isoformat() for i in range((last - first).days + 1)]


def contiguous_runs(dates: list[str]) -> list[tuple[str, str]]:
    runs: list[tuple[str, str]] = []
    for d in sorted(set(dates)):
        if runs and date.fromisoformat(d) == date.fromisoformat(runs[-1][1]) + timedelta(days=1):
            runs[-1] = (runs[-1][0], d)
        else:
            runs.append((d, d))
    return runs


def data_kind_for(now: datetime):
    run_date = now.astimezone(CR).date()
    run_date_future = now.astimezone(CR).hour < 23  # hour 23 has not started yet

    def kind(day: str) -> str:
        d = date.fromisoformat(day)
        if d < run_date:
            return "hindcast"
        if d == run_date:
            return "forecast" if run_date_future else "hindcast"
        return "forecast"

    return kind


def plan_dates(start: str, end: str, previous: dict | None, run_date: date, rebuild: bool = False) -> tuple[dict, list[str], list[str]]:
    """Return (kept days by date, dates to fetch, full continuous date list)."""
    stored = {} if (rebuild or not previous) else {d["date"]: d for d in previous.get("days", [])}
    first = min([start] + list(stored))
    last = max([end] + list(stored))
    dates = date_range(first, last)
    cutoff = run_date - timedelta(days=REFRESH_DAYS)
    kept = {d: day for d, day in stored.items() if date.fromisoformat(d) < cutoff}
    to_fetch = [d for d in dates if d not in kept]
    return kept, to_fetch, dates


def _fetch_runs(runs, cache_dir, now):
    marine_parts, weather_parts = [], []
    for a, b in runs:
        marine_parts.append(beach_fetch.fetch_marine(a, b, cache_dir=cache_dir, now=now))
        weather_parts.append(beach_fetch.fetch_weather(a, b, archive=True, cache_dir=cache_dir, now=now))
    return beach_fetch.merge_payloads(marine_parts), beach_fetch.merge_payloads(weather_parts)


def load_extrema():
    from samara.build import load_bundled_tides

    return load_bundled_tides(TIDES_PATH)


def build_history(
    start: str = HISTORY_START,
    end: str | None = None,
    previous: dict | None = None,
    rebuild: bool = False,
    cache_dir: Path | None = CACHE_DIR,
    now: datetime | None = None,
) -> dict:
    from samara.beach.days import assemble_days, build_document

    now = (now or datetime.now(CR)).astimezone(CR)
    run_date = now.date()
    end = end or run_date.isoformat()
    kept, to_fetch, dates = plan_dates(start, end, previous, run_date, rebuild)
    # Something has to be fetched so the sources block describes a real response; in the normal
    # case the run date and the 3 days before it are always in to_fetch.
    runs = contiguous_runs(to_fetch) if to_fetch else [(dates[-1], dates[-1])]
    marine, weather = _fetch_runs(runs, cache_dir, now)
    fresh = assemble_days(to_fetch, marine, weather, load_extrema(), data_kind_for(now)) if to_fetch else []
    stored = {} if (rebuild or not previous) else {d["date"]: d for d in previous.get("days", [])}
    by_date = dict(kept)
    for day in fresh:
        old = stored.get(day["date"])
        if old is not None and old.get("complete") and not day.get("complete"):
            by_date[day["date"]] = old
        else:
            by_date[day["date"]] = day
    days = [by_date[d] for d in dates if d in by_date]
    return build_document("history", days, marine, weather, now)


def coverage(document: dict, start: str = HISTORY_START, end: str | None = None) -> dict:
    """Coverage of a history document: dates, gaps, array lengths, incomplete days and null counts."""
    days = document.get("days", [])
    got = [d["date"] for d in days]
    last = end or (got[-1] if got else start)
    expected = date_range(start, last) if got else []
    nulls: dict[str, int] = {}
    bad_lengths: list[str] = []
    null_wave_hours: list[str] = []
    for day in days:
        for field, values in day.get("bay", {}).items():
            if len(values) != 24:
                bad_lengths.append(f"{day['date']} bay.{field}")
            nulls[f"bay.{field}"] = nulls.get(f"bay.{field}", 0) + sum(v is None for v in values)
        for hour in range(24):
            if any(day.get("bay", {}).get(f, [None] * 24)[hour] is None for f in WAVE_FIELDS):
                null_wave_hours.append(f"{day['date']}T{hour:02d}")
        pins = day.get("pins", {})
        for key in PIN_KEYS:
            if key not in pins:
                bad_lengths.append(f"{day['date']} pins.{key} missing")
                continue
            for field, values in pins[key].items():
                if field == "summary":
                    continue
                if len(values) != 24:
                    bad_lengths.append(f"{day['date']} {key}.{field}")
                nulls[f"pins.{field}"] = nulls.get(f"pins.{field}", 0) + sum(v is None for v in values)
        if len(day.get("times", [])) != 24:
            bad_lengths.append(f"{day['date']} times")
    return {
        "first": got[0] if got else None,
        "last": got[-1] if got else None,
        "days": len(got),
        "missing_dates": sorted(set(expected) - set(got)),
        "duplicate_dates": sorted({d for d in got if got.count(d) > 1}),
        "out_of_order": got != sorted(got),
        "bad_lengths": bad_lengths,
        "incomplete_days": [d["date"] for d in days if not d.get("complete")],
        "null_wave_hours": null_wave_hours,
        "nulls": {k: v for k, v in sorted(nulls.items()) if v},
    }


def summary_line(cov: dict) -> str:
    nulls = ", ".join(f"{k}={v}" for k, v in cov["nulls"].items()) or "none"
    return (
        f"history {cov['first']}..{cov['last']}: {cov['days']} days, "
        f"missing {len(cov['missing_dates'])}, incomplete {len(cov['incomplete_days'])}"
        f"{' ' + ','.join(cov['incomplete_days']) if cov['incomplete_days'] else ''}, "
        f"null wave hours {len(cov['null_wave_hours'])}, nulls: {nulls}"
    )


def validate(document: dict) -> list[str]:
    """Validate against the beaches schema that accepts kind "history" (skipped if none exists)."""
    import jsonschema

    errors: list[str] = []
    for path in sorted(SCHEMA_DIR.glob("beaches*.schema.json")):
        schema = json.loads(path.read_text())
        kinds = json.dumps(schema.get("properties", {}).get("kind", {}))
        if "history" not in kinds:
            continue
        validator = jsonschema.Draft202012Validator(schema)
        errors += [f"{path.name}: {'/'.join(map(str, e.absolute_path))}: {e.message}" for e in validator.iter_errors(document)]
    return errors


def write_compact(path: Path, document: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(document, handle, separators=(",", ":"), ensure_ascii=False)
            handle.write("\n")
        os.chmod(tmp, 0o644)  # mkstemp creates 0600; this is a published file
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def main_cli(args) -> int:
    out = Path(getattr(args, "out", None) or DEFAULT_OUT)
    start = getattr(args, "start", None) or HISTORY_START
    end = getattr(args, "end", None)
    rebuild = bool(getattr(args, "rebuild", False))
    previous = None
    if out.exists():
        try:
            previous = json.loads(out.read_text())
        except Exception as exc:
            print(f"cannot read previous history ({exc}); rebuilding", file=sys.stderr)
    t0 = time.monotonic()
    try:
        document = build_history(start, end, previous, rebuild)
    except Exception as exc:
        print(f"history build failed: {exc!r}", file=sys.stderr)
        if previous is not None:
            print("keeping the previous file")
            return 0
        return 1
    errors = validate(document)
    if errors:
        print("\n".join(errors[:20]), file=sys.stderr)
        print("history does not validate; " + ("keeping the previous file" if previous else "nothing written"), file=sys.stderr)
        return 1
    write_compact(out, document)
    print(summary_line(coverage(document, start)) + f"; {out.stat().st_size} bytes, {time.monotonic() - t0:.1f}s")
    print(f"wrote {out}")
    return 0
