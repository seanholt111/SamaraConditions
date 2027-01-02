"""python -m samara fixture|live|beaches|history"""

from __future__ import annotations

import argparse
import json
import sys
import os
import tempfile
from datetime import date, datetime, timedelta
from pathlib import Path

from samara.build import CR, ROOT, build_fixture, build_live, publish, validate, write_document


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build conditions.json")
    sub = parser.add_subparsers(dest="cmd", required=True)

    fixture = sub.add_parser("fixture")
    fixture.add_argument("--out", type=Path, default=ROOT / "fixtures" / "conditions.fixture.json")

    live = sub.add_parser("live")
    live.add_argument("--out", type=Path, default=ROOT / "docs" / "conditions.json")
    live.add_argument("--previous", type=Path, default=None)

    # Build 5: per-beach forecast, docs/beaches.json (schema_version 2)
    beaches = sub.add_parser("beaches", help="per-beach forecast file")
    beaches.add_argument("--out", type=Path, default=ROOT / "docs" / "beaches.json")
    beaches.add_argument("--date", default=None, help="first day YYYY-MM-DD (default: today in Costa Rica)")
    beaches.add_argument("--days", type=int, default=7, help="number of days (the published file has 7)")

    # Build 5: history file. Implementation lives in samara.beach.history (main_cli(args)).
    history = sub.add_parser("history", help="per-beach history file")
    history.add_argument("--out", type=Path, default=ROOT / "docs" / "history" / "beaches-history.json")
    history.add_argument("--start", default="2026-12-05")
    history.add_argument("--end", default=None, help="last day YYYY-MM-DD (default: today in Costa Rica)")
    history.add_argument("--rebuild", action="store_true")

    args = parser.parse_args(argv)
    if args.cmd == "beaches":
        return run_beaches(args)
    if args.cmd == "history":
        # --- history hook: owned by samara.beach.history ---
        from samara.beach import history as beach_history

        if args.end is None:
            args.end = datetime.now(CR).date().isoformat()
        return beach_history.main_cli(args)
    if args.cmd == "fixture":
        document = build_fixture()
        errors = validate(document)
        if errors:
            print("\n".join(errors), file=sys.stderr)
            return 1
        write_document(args.out, document)
        print(f"wrote {args.out}")
        return 0

    previous_path = args.previous or args.out
    previous = json.loads(previous_path.read_text()) if previous_path.exists() else None
    try:
        candidate = build_live(datetime.now(CR), previous)
    except Exception as exc:
        print(f"build failed: {exc}", file=sys.stderr)
        if previous is None:
            return 1
        print("keeping the previous file")
        return 0
    try:
        document, replaced = publish(candidate, previous_path if previous_path.exists() else None)
    except Exception as exc:
        print(exc, file=sys.stderr)
        return 1
    if replaced:
        write_document(args.out, document)
        print(f"wrote {args.out}")
    else:
        print("kept the previous file")
    return 0


BEACHES_SCHEMA = Path(__file__).resolve().parents[2] / "schema" / "beaches.schema.json"


def validate_beaches(document: dict, n_days: int) -> list[str]:
    """Schema (if pipeline/schema/beaches.schema.json exists) plus shape checks."""
    errors: list[str] = []
    if BEACHES_SCHEMA.exists():
        from jsonschema import Draft202012Validator

        validator = Draft202012Validator(json.loads(BEACHES_SCHEMA.read_text()))
        for err in sorted(validator.iter_errors(document), key=lambda e: list(map(str, e.path)))[:20]:
            # The schema pins a forecast file to 7 days; a shorter test build (--days N) skips only that.
            if n_days != 7 and list(err.path) == ["days"] and err.validator in ("minItems", "maxItems"):
                continue
            errors.append(f"schema: {'/'.join(map(str, err.path))}: {err.message}")
    if len(document.get("days", [])) != n_days:
        errors.append(f"expected {n_days} days, got {len(document.get('days', []))}")
    if len(document.get("pins", [])) != 6:
        errors.append(f"expected 6 pins, got {len(document.get('pins', []))}")
    for day in document.get("days", []):
        if len(day["times"]) != 24:
            errors.append(f"{day['date']} has {len(day['times'])} hours")
        if not any(v is not None for v in day["bay"]["kj_offshore"]):
            errors.append(f"{day['date']} has no wave data")
    try:
        json.dumps(document, allow_nan=False)
    except ValueError as exc:
        errors.append(f"not strict JSON: {exc}")
    return errors


def write_atomic(path: Path, document: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(document, ensure_ascii=False, separators=(",", ":"), allow_nan=False) + "\n"
    fd, tmp = tempfile.mkstemp(prefix=path.name + ".", suffix=".tmp", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def build_beaches(first: date, n_days: int, now: datetime) -> dict:
    from samara.beach import days as beach_days
    from samara.beach import fetch as beach_fetch

    dates = [(first + timedelta(days=i)).isoformat() for i in range(n_days)]
    # One extra day before the first date: the partition cleaning (samara.beach.clean) needs the
    # 3-hourly step before 00:00 to recognise a single-step jump at the start of the first day,
    # so the forecast file agrees with the history file for those hours. assemble_days only
    # reads the hours of `dates`.
    marine = beach_fetch.fetch_marine((first - timedelta(days=1)).isoformat(), dates[-1])
    weather = beach_fetch.fetch_weather(dates[0], dates[-1])
    extrema = beach_days.load_extrema()
    days = beach_days.assemble_days(dates, marine, weather, extrema, "forecast")
    return beach_days.build_document("forecast", days, marine, weather, now)


def run_beaches(args) -> int:
    now = datetime.now(CR)
    first = date.fromisoformat(args.date) if args.date else now.date()
    keep = args.out.exists()
    try:
        document = build_beaches(first, args.days, now)
        errors = validate_beaches(document, args.days)
        if errors:
            raise RuntimeError("validation failed: " + "; ".join(errors))
    except Exception as exc:
        print(f"beaches build failed: {exc}", file=sys.stderr)
        if not keep:
            return 1
        print(f"keeping the previous {args.out}")
        return 0
    write_atomic(args.out, document)
    print(f"wrote {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
