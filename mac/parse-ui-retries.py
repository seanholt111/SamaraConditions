#!/usr/bin/env python3
"""Parse xcodebuild UI-test logs (and optional xcresult JSON) for tests that
failed and then passed on retry.

Usage:
  parse-ui-retries.py [--sha SHA] [--tier N] [--append PATH] [--json OUT] LOG [LOG...]

A test is a retry-pass when its last recorded outcome is passed and it failed
at least once earlier in the same log (the -retry-tests-on-failure pattern).
Prints one test id per line. Exit 0 always unless the log cannot be read.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import defaultdict
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

# Modern xcodebuild (parallel testing):
#   Test case 'DayUITests.testFoo()' failed on 'Clone 1 of SamaraConditions-iPhone-17-ui ...' (50.8 seconds)
# Older / non-parallel:
#   Test Case '-[SamaraConditionsUITests.DayUITests testFoo]' failed (50.8 seconds).
CASE = re.compile(
    r"Test [Cc]ase '([^']+)' (passed|failed)(?: on '[^']+')? \(([0-9.]+) seconds\)\.?"
)
# Occasional retry annotation Xcode prints after the outcome.
RETRY_NOTE = re.compile(r"(?:Retry|retry|attempt) #?(\d+)", re.I)

PT = ZoneInfo("America/Los_Angeles")


DEFAULT_TARGET = "UITests"


def normalize(raw: str) -> str:
    """Turn a log test name into <UITESTS>/Class/method when possible."""
    s = raw.strip()
    # -[Target.Class testMethod] or -[Class testMethod]
    m = re.match(r"-\[(?:([A-Za-z0-9_]+)\.)?([A-Za-z0-9_]+) (test[A-Za-z0-9_]+)\]$", s)
    if m:
        target, cls, method = m.group(1), m.group(2), m.group(3)
        target = target or DEFAULT_TARGET
        return f"{target}/{cls}/{method}"
    # Class.method() or Target.Class.method()
    s2 = s[:-2] if s.endswith("()") else s
    parts = s2.split(".")
    if len(parts) == 2 and parts[1].startswith("test"):
        return f"{DEFAULT_TARGET}/{parts[0]}/{parts[1]}"
    if len(parts) >= 3 and parts[-1].startswith("test"):
        return f"{parts[0]}/{parts[1]}/{parts[-1]}"
    return s2


def parse_log(text: str) -> dict[str, list[dict]]:
    events: dict[str, list[dict]] = defaultdict(list)
    for line in text.splitlines():
        m = CASE.search(line)
        if not m:
            continue
        ident = normalize(m.group(1))
        events[ident].append(
            {
                "raw": m.group(1),
                "outcome": m.group(2),
                "seconds": float(m.group(3)),
                "line": line.strip(),
            }
        )
    return events


def retry_passes(events: dict[str, list[dict]]) -> list[dict]:
    out = []
    for ident, evs in events.items():
        outcomes = [e["outcome"] for e in evs]
        if "failed" in outcomes and outcomes[-1] == "passed":
            out.append(
                {
                    "id": ident,
                    "attempts": len(evs),
                    "failures": outcomes.count("failed"),
                    "seconds": [e["seconds"] for e in evs],
                }
            )
    out.sort(key=lambda r: r["id"])
    return out


def append_markdown(path: Path, sha: str, tier: str, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        path.write_text(
            "# Flaky UI tests (passed only on retry)\n\n"
            "Tests listed here passed only after `-retry-tests-on-failure`. "
            "Tell the owner in one line, and fix them in the next build. "
            "Do not ignore them.\n",
            encoding="utf-8",
        )
    if not rows:
        return
    now = datetime.now(PT).strftime("%Y-%m-%d %I:%M %p PT").replace(" 0", " ")
    block = [f"\n## {now} · {sha or 'unknown-sha'} · tier {tier or '?'}\n"]
    for r in rows:
        block.append(
            f"- `{r['id']}` — failed {r['failures']} time(s), then passed "
            f"({r['attempts']} attempts; seconds={r['seconds']})\n"
        )
    with path.open("a", encoding="utf-8") as f:
        f.writelines(block)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("logs", nargs="+", type=Path)
    ap.add_argument("--sha", default="")
    ap.add_argument("--tier", default="")
    ap.add_argument("--append", type=Path, default=None)
    ap.add_argument("--json", type=Path, default=None)
    ap.add_argument("--target", default="", help="UI-test target name used when the log omits it")
    args = ap.parse_args(argv)
    global DEFAULT_TARGET
    DEFAULT_TARGET = args.target or "UITests"

    events: dict[str, list[dict]] = defaultdict(list)
    missing = []
    for p in args.logs:
        if not p.is_file():
            missing.append(str(p))
            continue
        chunk = parse_log(p.read_text(errors="replace"))
        for k, v in chunk.items():
            events[k].extend(v)
    if missing and not events:
        print(f"error: no readable logs among: {missing}", file=sys.stderr)
        return 2

    rows = retry_passes(events)
    for r in rows:
        print(r["id"])
    payload = {
        "sha": args.sha,
        "tier": args.tier,
        "retry_passes": rows,
        "tests_seen": len(events),
    }
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(payload, indent=2) + "\n")
    if args.append:
        append_markdown(args.append, args.sha, args.tier, rows)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
