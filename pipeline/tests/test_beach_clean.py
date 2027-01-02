"""samara.beach.clean: hours interpolated across a swell-partition re-assignment (spike check).

Fixture tests/fixtures/spike/marine_2027-01-01_03.json is the raw Open-Meteo marine payload
(models=meteofrance_wave) for 2027-01-01T18..2027-01-03T08, the inputs of the committed beach
files. See analysis/spike-check/ for the evidence.
"""

import copy
import json
from pathlib import Path

import numpy as np
import pytest

from samara.beach import clean
from samara.beach.days import assemble_days, load_extrema

FIX = Path(__file__).resolve().parent / "fixtures"
SWELL_VARS = clean.SLOTS["swell"] + clean.SLOTS["swell2"]
OTHER_VARS = ("wind_wave_height", "wind_wave_period", "wind_wave_direction", "wave_height", "wave_period", "wave_direction")


@pytest.fixture(scope="module")
def raw() -> dict:
    return json.loads((FIX / "spike" / "marine_2027-01-01_03.json").read_text())


@pytest.fixture(scope="module")
def held(raw) -> dict:
    return clean.hold_reassigned_partitions(raw)


@pytest.fixture(scope="module")
def extrema():
    return load_extrema()


def _at(payload, var, when):
    h = payload["hourly"]
    return h[var][h["time"].index(when)]


def _state(payload, when):
    return tuple(_at(payload, v, when) for v in SWELL_VARS)


def test_fixture_in_between_hours_are_straight_lines(raw):
    # the reason for the fix: heights and directions between the 3-hourly steps are interpolated
    h = raw["hourly"]
    for var in ("swell_wave_height", "swell_wave_direction", "secondary_swell_wave_height",
                "secondary_swell_wave_direction", "wave_direction"):
        v = h[var]
        for i, t in enumerate(h["time"][:-3]):
            if int(t[11:13]) % 3:
                continue
            for k in (1, 2):
                lin = v[i] + (clean.angdiff(v[i], v[i + 3]) if "direction" in var else v[i + 3] - v[i]) * k / 3
                assert abs(lin - v[i + k]) <= 1.0, (var, h["time"][i + k])


def test_finds_the_four_reassignments(raw):
    found = {(e["slot"], e["from"]) for e in clean.find_reassignments(raw)}
    assert found == {
        ("swell2", "2027-01-01T21:00"), ("swell2", "2027-01-02T00:00"),
        ("swell", "2027-01-02T18:00"), ("swell2", "2027-01-02T18:00"),
        ("swell", "2027-01-03T03:00"), ("swell2", "2027-01-03T03:00"),
    }
    # a higher threshold drops the 25-26 degree change at 2027-01-03T03
    assert {e["from"] for e in clean.find_reassignments(raw, jump_deg=30)} == {
        "2027-01-01T21:00", "2027-01-02T00:00", "2027-01-02T18:00"}


def test_evening_event_held_to_the_nearer_step(raw, held):
    assert _state(raw, "2027-01-02T19:00")[2::3] == (208, 253)      # interpolated bearings
    assert _state(raw, "2027-01-02T20:00")[2::3] == (227, 233)
    assert _state(held, "2027-01-02T19:00") == _state(raw, "2027-01-02T18:00")
    assert _state(held, "2027-01-02T20:00") == _state(raw, "2027-01-02T21:00")
    assert _state(held, "2027-01-03T04:00") == _state(raw, "2027-01-03T03:00")
    assert _state(held, "2027-01-03T05:00") == _state(raw, "2027-01-03T06:00")


def test_lone_excursion_not_widened(raw, held):
    # secondary swell 273 -> 189 -> 272 deg at the single step 2027-01-02T00
    assert _state(held, "2027-01-02T00:00") == _state(raw, "2027-01-02T00:00")
    for t in ("2027-01-01T22:00", "2027-01-01T23:00"):
        assert _state(held, t) == _state(raw, "2027-01-01T21:00")
    for t in ("2027-01-02T01:00", "2027-01-02T02:00"):
        assert _state(held, t) == _state(raw, "2027-01-02T03:00")


def test_steps_wind_sea_and_totals_unchanged(raw, held):
    h0, h1 = raw["hourly"], held["hourly"]
    for i, t in enumerate(h0["time"]):
        if int(t[11:13]) % 3 == 0:
            assert all(h0[v][i] == h1[v][i] for v in SWELL_VARS), t
    for v in OTHER_VARS:
        assert h0[v] == h1[v]
    changed = {t for i, t in enumerate(h0["time"]) if any(h0[v][i] != h1[v][i] for v in SWELL_VARS)}
    assert changed == {f"{d}:00" for d in ("2027-01-01T22", "2027-01-01T23", "2027-01-02T01", "2027-01-02T02",
                                           "2027-01-02T19", "2027-01-02T20", "2027-01-03T04", "2027-01-03T05")}
    assert [e["from"] for e in held["_held"]] == ["2027-01-01T21:00", "2027-01-02T00:00",
                                                  "2027-01-02T18:00", "2027-01-03T03:00"]


def test_input_not_mutated_and_deterministic(raw):
    before = copy.deepcopy(raw)
    a = clean.hold_reassigned_partitions(raw)
    b = clean.hold_reassigned_partitions(raw)
    assert raw == before
    assert a == b
    # holding twice changes nothing more (the held hours are no longer straight lines)
    again = clean.hold_reassigned_partitions({k: v for k, v in a.items() if k != "_held"})
    assert again["hourly"] == a["hourly"] and again["_held"] == []


def test_real_hourly_values_are_left_alone(raw):
    # an in-between hour that is not on the straight line is model output, not interpolation
    p = copy.deepcopy(raw)
    i = p["hourly"]["time"].index("2027-01-02T19:00")
    p["hourly"]["swell_wave_direction"][i] += 5
    out = clean.hold_reassigned_partitions(p)
    assert "2027-01-02T18:00" not in {e["from"] for e in out["_held"]}
    assert out["hourly"]["swell_wave_direction"][i] == p["hourly"]["swell_wave_direction"][i]


def test_wraparound_uses_shorter_arc():
    times = [f"2027-01-05T{h:02d}:00" for h in range(4)]
    hourly = {"time": times}
    for v in SWELL_VARS:
        hourly[v] = [0.5, 0.5, 0.5, 0.5] if "height" in v else [10.0] * 4
    hourly["swell_wave_direction"] = [350, 7, 23, 40]      # 350 -> 40 through north, 50 degrees
    hourly["secondary_swell_wave_direction"] = [200, 200, 200, 200]
    p = {"utc_offset_seconds": -21600, "hourly": hourly}
    out = clean.hold_reassigned_partitions(p)
    assert out["hourly"]["swell_wave_direction"] == [350, 350, 40, 40]


def test_empty_and_missing():
    assert clean.hold_reassigned_partitions(None) is None
    assert clean.hold_reassigned_partitions({}) == {}
    out = clean.hold_reassigned_partitions({"hourly": {"time": ["2027-01-05T00:00"]}})
    assert out["_held"] == []


def test_carrillo_east_jan2_evening_kj(raw, extrema):
    off = assemble_days(["2027-01-02"], raw, None, extrema, "forecast", hold_reassignments=False)[0]
    on = assemble_days(["2027-01-02"], raw, None, extrema, "forecast")[0]
    kj_off, kj_on = off["pins"]["carrillo_east"]["kj"], on["pins"]["carrillo_east"]["kj"]
    # without the hold: the committed docs/beaches.json values
    assert kj_off[18:24] == [3.1, 15.04, 30.98, 28.19, 28.3, 28.85]
    assert kj_off[0:4] == [6.59, 17.93, 9.4, 3.04]
    # with it: the steps are unchanged, the in-between hours follow the nearer step
    for h in (0, 3, 18, 21):
        assert kj_on[h] == kj_off[h]
    assert kj_on[19] < 5 and kj_on[20] < kj_on[21]
    assert kj_on[1] < 5 and kj_on[2] < 5
    assert on["pins"]["carrillo_east"]["summary"]["peak_kj"] == max(kj_off[21:24])
    # the settled state after 21:00 is what the source model reports; it is not changed
    assert kj_on[21:24] == kj_off[21:24]
    # published swell arrays are the values the model used
    assert on["bay"]["swell_from_deg"][19:21] == [189, 246]
    assert on["bay"]["swell2_from_deg"][19:21] == [272, 214]


def test_hindcast_days_dec31_unchanged(extrema):
    marine = json.loads((FIX / "hindcast" / "marine_fresh.json").read_text())
    held = clean.hold_reassigned_partitions(marine)
    h0, h1 = marine["hourly"], held["hourly"]
    for i, t in enumerate(h0["time"]):
        if t < "2027-01-01T22:00":
            assert all(h0[v][i] == h1[v][i] for v in SWELL_VARS), t
    off = assemble_days(["2026-12-31", "2027-01-01"], marine, None, extrema, "hindcast", hold_reassignments=False)
    on = assemble_days(["2026-12-31", "2027-01-01"], marine, None, extrema, "hindcast")
    assert on[0] == off[0]
    for key in on[1]["pins"]:
        a, b = off[1]["pins"][key], on[1]["pins"][key]
        assert a["summary"]["ref_kj"] == b["summary"]["ref_kj"]
        for field in ("kj", "break_ft", "breaker_type"):
            assert a[field][:22] == b[field][:22]
    assert np.isclose(on[1]["pins"]["carrillo_east"]["summary"]["ref_kj"], 5.13, atol=0.01)
