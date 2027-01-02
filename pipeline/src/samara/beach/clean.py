"""Input cleaning for the Open-Meteo swell partitions (spike check, analysis/spike-check/).

What this fixes. MeteoFrance MFWAM (``models=meteofrance_wave``) is stored every 3 hours (UTC
00, 03, ..., 21; Costa Rica 00, 03, ..., 21 since CR is UTC-6 all year). Open-Meteo fills the two
hours in between by straight-line interpolation of height and direction (directions along the
shorter arc); checked on 2027-01-02 for 2026-12-05..2027-01-08: every one of the in-between hours of
every height and direction variable is exactly that line. Between two 3-hourly steps the model can
hand a partition slot (primary or secondary swell) to a different swell system, for example
189 deg -> 246 deg. The interpolated hours then carry bearings that no reported train has (208,
227 deg), often straight through a pin's open window, while the total sea (``wave_height``,
``wave_direction``) does not move.

What is done. A re-assignment is a pair of consecutive 3-hourly steps where a swell slot
(primary or secondary; not the wind sea, whose direction follows the wind) is present at both ends
(height above 0.01 m), its direction changes by at least ``JUMP_DEG`` along the shorter arc, and
both in-between hours are exactly the straight-line interpolation (so they are not model output).
Across a re-assignment both swell slots (height, period, direction) of the first in-between hour
take the earlier step's values and those of the second take the later step's, so each in-between
hour is one reported pair of swell trains; the wind sea stays as interpolated. Exception: a lone excursion, a single step whose slot jumps away and
straight back (re-assignments on both sides in opposite senses, e.g. 273 -> 189 -> 272 deg), is not
widened; the in-between hours on its sides take the other end's values, so it still lasts one hour.
The 3-hourly steps themselves are never changed. Everything else passes
through unchanged, so a payload with real hourly output, or without re-assignments, is returned
value for value.

Pure and deterministic; numpy-free so it can run on the raw payload before ``assemble_days``.
"""

from __future__ import annotations

import copy
from datetime import datetime, timedelta

NATIVE_STEP_H = 3
JUMP_DEG = 20.0          # direction change between two 3-hourly steps that counts as a re-assignment
ABSENT_M = 0.01          # same as days.ABSENT_TRAIN_M
DIR_TOL_DEG = 1.0        # Open-Meteo rounds directions to whole degrees
HEIGHT_TOL_M = 0.011     # and heights to 0.02 m
DEFAULT_UTC_OFFSET_S = -6 * 3600

SLOTS = {
    "swell": ("swell_wave_height", "swell_wave_period", "swell_wave_direction"),
    "swell2": ("secondary_swell_wave_height", "secondary_swell_wave_period", "secondary_swell_wave_direction"),
}


def angdiff(a: float, b: float) -> float:
    """Signed b - a along the shorter arc, in (-180, 180]."""
    d = (b - a) % 360.0
    return d - 360.0 if d > 180.0 else d


def _num(v):
    if v is None:
        return None
    try:
        x = float(v)
    except (TypeError, ValueError):
        return None
    return x if x == x else None


def _is_step(text: str, offset_s: int) -> bool:
    local = datetime.fromisoformat(text[:16])
    utc = local - timedelta(seconds=offset_s)
    return utc.minute == 0 and utc.hour % NATIVE_STEP_H == 0


def _consecutive(a: str, b: str, hours: int) -> bool:
    return datetime.fromisoformat(b[:16]) - datetime.fromisoformat(a[:16]) == timedelta(hours=hours)


def _straight(hs: list, ds: list, i: int) -> bool:
    """True if the in-between hours after step i are the straight line to step i + 3 (or the slot is absent)."""
    j = i + NATIVE_STEP_H
    if j >= len(hs) or j >= len(ds):
        return False
    h0, h1, d0, d1 = _num(hs[i]), _num(hs[j]), _num(ds[i]), _num(ds[j])
    if None in (h0, h1):
        return False
    if h0 <= ABSENT_M and h1 <= ABSENT_M:
        return True
    if None in (d0, d1):
        return False
    delta = angdiff(d0, d1)
    for k in range(1, NATIVE_STEP_H):
        hk, dk = _num(hs[i + k]), _num(ds[i + k])
        f = k / NATIVE_STEP_H
        if hk is None or dk is None:
            return False
        if abs(hk - (h0 + (h1 - h0) * f)) > HEIGHT_TOL_M or abs(angdiff(d0 + delta * f, dk)) > DIR_TOL_DEG:
            return False
    return True


def find_reassignments(payload: dict | None, jump_deg: float = JUMP_DEG) -> list[dict]:
    """Every in-between pair of hours that is interpolated across a partition re-assignment.

    Returns dicts: slot, start index i (a 3-hourly step), the two step times, directions and heights.
    """
    hourly = (payload or {}).get("hourly") or {}
    times = hourly.get("time") or []
    offset = (payload or {}).get("utc_offset_seconds")
    offset = DEFAULT_UTC_OFFSET_S if offset is None else int(offset)
    found = []
    for slot, (hv, tv, dv) in SLOTS.items():
        hs, ds = hourly.get(hv), hourly.get(dv)
        if not isinstance(hs, list) or not isinstance(ds, list):
            continue
        for i in range(len(times) - NATIVE_STEP_H):
            if not _is_step(times[i], offset) or not _consecutive(times[i], times[i + NATIVE_STEP_H], NATIVE_STEP_H):
                continue
            j = i + NATIVE_STEP_H
            h0, h1, d0, d1 = _num(hs[i]), _num(hs[j]), _num(ds[i]), _num(ds[j])
            if None in (h0, h1, d0, d1) or h0 <= ABSENT_M or h1 <= ABSENT_M:
                continue
            delta = angdiff(d0, d1)
            if abs(delta) < jump_deg:
                continue
            # every swell slot must be interpolated there, or the hour is (partly) real model output
            if all(_straight(hourly.get(sv[0]) or [], hourly.get(sv[2]) or [], i) for sv in SLOTS.values()):
                found.append({"slot": slot, "i": i, "from": times[i], "to": times[j],
                              "dir": (d0, d1), "delta": delta, "height": (h0, h1)})
    return found


def hold_reassigned_partitions(payload: dict | None, jump_deg: float = JUMP_DEG) -> dict | None:
    """Copy of the marine payload with the interpolated hours across re-assignments held to the
    nearer 3-hourly step (see the module docstring). Records what it did in ``_held``."""
    if not payload:
        return payload
    events = find_reassignments(payload, jump_deg)
    delta = {(ev["slot"], ev["i"]): ev["delta"] for ev in events}

    def lone(step: int) -> bool:
        # a single 3-hourly step where a slot jumps away and straight back (opposite senses on its two sides)
        for slot in SLOTS:
            before, after = delta.get((slot, step - NATIVE_STEP_H)), delta.get((slot, step))
            if before is not None and after is not None and (before > 0) != (after > 0):
                return True
        return False

    out = copy.copy(payload)
    hourly = dict(payload.get("hourly") or {})
    times = hourly.get("time") or []
    held = []
    for i in sorted({ev["i"] for ev in events}):
        j = i + NATIVE_STEP_H
        lone_i, lone_j = lone(i), lone(j)
        sources = [j if lone_i and not lone_j else i,   # hour +1: the earlier step ...
                   i if lone_j and not lone_i else j]   # hour +2: the later step ...
        # both swell slots move together, so an in-between hour is one reported step's pair of trains
        for var in SLOTS["swell"] + SLOTS["swell2"]:
            if not isinstance(hourly.get(var), list):
                continue
            values = list(hourly[var])
            for k, src in enumerate(sources, start=1):
                values[i + k] = values[src]
            hourly[var] = values
        held.append({"from": times[i], "to": times[j],
                     "slots": [ev["slot"] for ev in events if ev["i"] == i],
                     "hours": [times[i + 1], times[i + 2]], "source": [times[sources[0]], times[sources[1]]]})
    out["hourly"] = hourly
    out["_held"] = held
    return out
