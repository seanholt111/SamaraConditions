"""Acceptance tests of the Build 5 per-beach wave model (samara.beach.model).

Reference data:
  - tests/fixtures/hindcast/: the Jan 2 2027 hindcast of Sámara town
    (2026-12-31) and Carrillo east (2027-01-01) made with the review model
    (old 16 pi app constant, so its kJ are twice the textbook kJ), and the
    Open-Meteo marine payload it used;
  - ios/.../beach-parity.json: review-model outputs exported for the ports;
  - tests/fixtures/hindcast/marine_2026-12-22_25.json: Open-Meteo Marine
    archive rows for 2026-12-22..25 (west swell days).
"""

from __future__ import annotations

import csv
import json
import subprocess
import time
from datetime import datetime
from pathlib import Path

import numpy as np
import pytest

from samara.beach import model as m
from samara.beach import wavephys as wp
from samara.energy import energy_kj as old_app_energy_kj
from samara.tides import Extremum, height_at

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
FIX = HERE / "fixtures" / "hindcast"
PARITY = ROOT / "ios" / "SamaraCore" / "Tests" / "SamaraCoreTests" / "Resources" / "beach-parity.json"
TIDES = ROOT / "data" / "tides-puntarenas-2026-2027.json"
PREFIX = (("swell", "swell_wave"), ("swell2", "secondary_swell_wave"), ("windsea", "wind_wave"))
KEYS = ["samara_north", "samara_town", "samara_south", "carrillo_west", "carrillo_middle", "carrillo_east"]


def _arr(values):
    return np.array([np.nan if v is None else v for v in values], float)


@pytest.fixture(scope="module")
def pins():
    return {p["key"]: p for p in m.load_pins()}


@pytest.fixture(scope="module")
def extrema():
    rows = json.loads(TIDES.read_text())["hilo"]
    return [Extremum(datetime.strptime(r["t"], "%Y-%m-%d %H:%M"), float(r["ft"]), r["type"]) for r in rows]


def _day(hourly, date):
    idx = [i for i, t in enumerate(hourly["time"]) if t.startswith(date)]
    assert len(idx) == 24
    trains = {name: tuple(_arr([hourly[f"{pre}_{f}"][i] for i in idx]) for f in ("height", "period", "direction"))
              for name, pre in PREFIX}
    times = [datetime.strptime(hourly["time"][i], "%Y-%m-%dT%H:%M") for i in idx]
    return idx, trains, times


def _csv(slug):
    with open(FIX / f"{slug}-hourly-full.csv", newline="") as fh:
        return list(csv.DictReader(fh))


def _col(rows, name):
    return np.array([float(r[name]) if r[name] != "" else np.nan for r in rows])


# ---------------------------------------------------------------- data files
def test_pins_and_draws_sanity():
    pins = m.load_pins()
    assert [p["id"] for p in pins] == ["P1", "P2", "P3", "P4", "P5", "P6"]
    assert [p["key"] for p in pins] == KEYS
    for p in pins:
        assert p["sectors_land"] and p["sectors_clear"]
        assert p["k_local"]["lo"] <= p["k_local"]["mid"] <= p["k_local"]["hi"]
        assert p["reef_crest_m"]["lo"] <= p["reef_crest_m"]["mid"] <= p["reef_crest_m"]["hi"]
        rk = p["reference_kj"]
        assert 0 < rk["q1"] <= rk["median"] <= rk["q3"] <= rk["p90"]
    d = m.load_draws()
    assert d["n"] == 400
    for k, v in d["common"].items():
        assert len(v) == 400 and all(x is not None for x in v), k
    assert "sub_factor" not in d["common"]
    assert list(d["pins"]) == KEYS
    for key, v in d["pins"].items():
        assert set(v) == {"k_local", "sub_factor", "reef_crest_m", "normal_noise_deg"}
        assert all(len(a) == 400 for a in v.values()), key
    # the draws stay inside the ranges they were drawn from
    c = {k: np.array(v) for k, v in d["common"].items()}
    assert c["tide_scale"].min() >= 0.72 and c["tide_scale"].max() <= 0.84
    assert c["reef_gamma"].min() >= 0.40 and c["reef_gamma"].max() <= 0.70
    assert c["cell_depth_m"].min() >= 14 and c["cell_depth_m"].max() <= 34


def test_constants():
    assert m.ENERGY_K == pytest.approx(1025 * 9.81 ** 2 / (32 * np.pi) / 1000, rel=1e-15)
    assert m.ENERGY_K == pytest.approx(0.98121, abs=1e-5)
    # half the shipped app's (schema 1) constant
    assert m.ENERGY_K * 1.12 ** 2 * 11.8 ** 2 == pytest.approx(old_app_energy_kj(1.12, 11.8) / 2, rel=1e-12)
    assert m.TIDE_SCALE == (0.72, 0.78, 0.84)
    assert m.REEF_GAMMA == (0.40, 0.55, 0.70)
    assert m.DAYLIGHT_HOURS == (6, 18) and m.REFERENCE_HOURS == (6, 21)
    assert m.REFERENCE_TIDE_TABLE_M == 1.4 and m.SHORE_DUMP_FT == 50 and m.FT == 0.3048
    mc = m.model_constants()
    assert mc["name"] == "per-beach-breaking" and mc["version"] == "5.0.0"
    assert mc["energy_formula"] == "rho*g^2*Hs^2*T^2/(32*pi)/1000"
    assert mc["energy_constant"] == m.ENERGY_K
    assert mc["tide_scale"] == {"lo": 0.72, "mid": 0.78, "hi": 0.84}
    assert mc["reef_gamma"] == {"lo": 0.40, "mid": 0.55, "hi": 0.70}
    assert mc["daily_reference_hours"] == [6, 21] and mc["daylight_hours"] == [6, 18]
    assert mc["uncertainty_draws"] == 400 and mc["range_percentiles"] == [10, 90]
    assert mc["iribarren_spilling_below"] == 0.4 and mc["iribarren_plunging_to"] == 2.0
    assert mc["shore_dump_within_ft"] == 50 and mc["breaker_types_assume_calm_air"] is True
    json.dumps(mc)


# ---------------------------------------------------------------- parity
def test_parity_with_review_model(pins):
    """All 12 exported cases (6 pins x 2 days, 24 h) to 1e-6 relative
    (measured: about 4e-9, the 9-decimal rounding of the exported draws)."""
    cases = json.loads(PARITY.read_text())["cases"]
    assert len(cases) == 12
    worst = 0.0
    for c in cases:
        trains = {k: (_arr(v["h"]), _arr(v["t"]), _arr(v["dir"])) for k, v in c["trains"].items()}
        r = m.run_pin(pins[c["pin"]], trains, _arr(c["tide_table_ft"]))
        e = c["expect"]
        for k in ("kj", "kj_offshore", "breaker_m", "break_m", "break_m_p10", "break_m_p90", "iribarren"):
            want = _arr(e[k])
            assert np.array_equal(np.isfinite(r[k]), np.isfinite(want)), (c["pin"], c["date"], k)
            f = np.isfinite(want)
            np.testing.assert_allclose(r[k][f], want[f], rtol=1e-6, atol=1e-9, err_msg=f"{c['pin']} {c['date']} {k}")
            if f.any():
                worst = max(worst, float(np.max(np.abs(r[k][f] - want[f]) / np.maximum(np.abs(want[f]), 1e-9))))
        assert r["breaker_type"] == e["breaker_type"], (c["pin"], c["date"])
        ref = m.daily_reference(m.reference_kj(pins[c["pin"]], trains))
        assert ref == pytest.approx(e["kj_ref_daily"], rel=1e-6)
    print(f"parity: worst relative difference {worst:.1e}")


# ---------------------------------------------------------------- hindcast match
HINDCAST = [
    # key, date, csv slug, daily textbook kJ, daylight type, break distance range (ft)
    ("samara_town", "2026-12-31", "samara-town-2026-12-31", 3.27, "spilling", (81, 127)),
    ("carrillo_east", "2027-01-01", "carrillo-east-2027-01-01", 5.13, "plunging", (55, 73)),
]


@pytest.mark.parametrize("key,date,slug,daily,dtype,drange", HINDCAST)
def test_hindcast_match(pins, extrema, key, date, slug, daily, dtype, drange):
    hourly = json.loads((FIX / "marine_fresh.json").read_text())["hourly"]
    _, trains, times = _day(hourly, date)
    tide = np.array([height_at(t, extrema) for t in times], float)
    rows = _csv(slug)
    assert [r["time_cr"] for r in rows] == [t.strftime("%Y-%m-%d %H:%M") for t in times]
    # the same tide as the hindcast (CSV written with 5 decimals)
    np.testing.assert_allclose(tide, _col(rows, "tide_table_ft"), atol=1e-5)

    r = m.run_pin(pins[key], trains, tide)
    ref_daily = m.daily_reference(m.reference_kj(pins[key], trains))
    assert ref_daily == pytest.approx(daily, rel=0.05)
    # the hindcast's own daily value on the old constant, halved
    summary = json.loads((FIX / "summary.json").read_text())[key]
    assert ref_daily == pytest.approx(summary["daily_kj"] / 2, rel=1e-4)

    day = slice(m.DAYLIGHT_HOURS[0], m.DAYLIGHT_HOURS[1] + 1)
    assert all(t == dtype for t in r["breaker_type"][day]), r["breaker_type"][day]
    dist_ft = r["break_m"][day] / m.FT
    assert round(dist_ft.min()) == drange[0] and round(dist_ft.max()) == drange[1]

    # every hour against the full hindcast CSV.  Required: +-5 ft; measured:
    # < 1e-5 ft for central, p10 and p90 (the CSV's 5-decimal rounding), so
    # 0.001 ft is asserted for all three.
    np.testing.assert_allclose(r["kj"], _col(rows, "kj_beach") / 2, rtol=1e-4, atol=1e-5)
    np.testing.assert_allclose(r["kj_offshore"], _col(rows, "kj_offshore") / 2, rtol=1e-4, atol=1e-5)
    np.testing.assert_allclose(r["breaker_m"] / m.FT, _col(rows, "breaker_ft"), atol=1e-3)
    np.testing.assert_allclose(r["iribarren"], _col(rows, "iribarren"), atol=1e-4)
    diffs = {}
    for ours, theirs in (("break_m", "break_dist_ft"), ("break_m_p10", "break_dist_ft_p10"),
                         ("break_m_p90", "break_dist_ft_p90")):
        d = np.abs(r[ours] / m.FT - _col(rows, theirs))
        diffs[theirs] = float(d.max())
        assert d.max() <= 5.0
        assert d.max() <= 1e-3, (theirs, d.max())
    # breaker type: the CSV's breaker_type column has no shore-dump class (it
    # is the plain Battjes class); its model_type column marks shore dumps
    plain = ["plunging" if t == "shore_dump" else t for t in r["breaker_type"]]
    assert plain == [row["breaker_type"] for row in rows]
    assert [t == "shore_dump" for t in r["breaker_type"]] == [row["model_type"] == "shore dump" for row in rows]
    print(f"{key} {date}: daily {ref_daily:.3f} kJ, daylight {dist_ft.min():.1f}..{dist_ft.max():.1f} ft, "
          f"max |diff| ft {diffs}")


# ---------------------------------------------------------------- direction
def _one(pin, dirs, h=1.0, t=12.0, tide_ft=6.0):
    dirs = np.atleast_1d(np.asarray(dirs, float))
    n = len(dirs)
    return m.run_pin(pin, {"swell": (np.full(n, h), np.full(n, t), dirs)}, np.full(n, tide_ft), uncertainty=False)


def test_west_swell_contributes_little_at_samara_town(pins):
    town = pins["samara_town"]
    south = _one(town, 190)["kj"][0]
    ratios = {d: _one(town, d)["kj"][0] / south for d in (262, 267, 272)}
    ref = (m.reference_kj(town, {"swell": ([1.0], [12.0], [267.0])})[0]
           / m.reference_kj(town, {"swell": ([1.0], [12.0], [190.0])})[0])
    print(f"Sámara town, 1 m 12 s, kJ ratio vs 190 deg: {ratios}, at reference tide 267/190 = {ref:.4f}")
    # measured: 262 -> 0.0051, 267 -> 0.0019, 272 -> 0.0006
    assert ratios[267] < 0.01
    assert max(ratios.values()) < 0.02
    assert ref < 0.01


def test_dec_22_25_far_below_old_app_reading(pins):
    """West swell days: the old app's single-train offshore number (16 pi
    constant on swell_wave_height/period, daily median of hours 06..21) vs the
    model's Sámara-town daily reference value."""
    hourly = json.loads((FIX / "marine_2026-12-22_25.json").read_text())["hourly"]
    town = pins["samara_town"]
    ratios = {}
    for date in ("2026-12-22", "2026-12-23", "2026-12-24", "2026-12-25"):
        idx, trains, _ = _day(hourly, date)
        new = m.daily_reference(m.reference_kj(town, trains))
        hrs = idx[m.REFERENCE_HOURS[0]:m.REFERENCE_HOURS[1] + 1]
        old = float(np.median([old_app_energy_kj(hourly["swell_wave_height"][i], hourly["swell_wave_period"][i])
                               for i in hrs]))
        ratios[date] = (round(new, 2), round(old, 1), round(new / old, 4))
        assert new < 0.15 * old, (date, new, old)
    print("Dec 22-25 (new kJ, old app kJ, ratio):", ratios)
    # measured ratios 0.014-0.025


def test_direction_weighting_is_smooth(pins):
    """Sweeping the swell direction across the window edges in 1-degree steps
    changes the share by a small amount per step, no jump (spread 15 deg: the
    steepest possible change is 1/(15 sqrt(2 pi)) = 0.027 per degree)."""
    for key in ("samara_town", "carrillo_east"):
        pin = pins[key]
        kw = m.central_kwargs(pin)
        for step in (1.0, 0.1):
            dirs = np.arange(100.0, 320.0 + step / 2, step)
            n = len(dirs)
            r = m.one_run(pin, {"swell": (np.ones(n), np.full(n, 12.0), dirs)}, np.full(n, 3.0 * m.FT), **kw)
            share = r["kj_window"] / r["kj_cell"]
            assert share.max() > 0.5 and share.min() < 0.01        # the sweep does cross the edges
            assert np.abs(np.diff(share)).max() <= 0.0275 * step, (key, step)
            sl, _ = wp.Window(pin["sectors_land"]).share_and_direction(dirs, 15.0)
            np.testing.assert_allclose(share, sl, atol=1e-12)


# ---------------------------------------------------------------- reef cap
def test_reef_cap_at_samara_town(pins):
    town = pins["samara_town"]
    low = _one(town, 190, tide_ft=1.0)["kj"][0]
    high = _one(town, 190, tide_ft=8.0)["kj"][0]
    print(f"Sámara town 1 m 12 s from 190 deg: kJ at table 1 ft {low:.2f}, at 8 ft {high:.2f}, ratio {low / high:.3f}")
    # measured 0.455
    assert low / high < 0.6

    # the wave over the reef never exceeds reef_gamma x depth: checked through
    # one_run's reef-crossing share for a grid of heights, periods and tides
    kw = m.central_kwargs(town)
    h, t, tide = np.meshgrid([0.3, 0.6, 1.0, 1.5, 2.5], [8.0, 12.0, 16.0], np.linspace(-1.0, 9.0, 21))
    h, t, tide = h.ravel(), t.ravel(), tide.ravel()
    r = m.one_run(town, {"swell": (h, t, np.full(len(h), 190.0))}, tide * m.FT, **kw)
    det = r["detail"][0]
    tb = t * kw["period_factor"]
    h_edge = h / wp.shoal_coeff(tb, kw["cell_depth"]) * wp.shoal_coeff(tb, m.REEF_EDGE_DEPTH_M)
    depth = np.maximum(tide * m.FT * m.TIDE_SCALE[1] - town["reef_crest_m"]["mid"], 0.0)
    np.testing.assert_allclose(r["d_reef_m"], depth, atol=1e-12)
    h_over_reef = h_edge * np.sqrt(det["tau"])       # height of the energy that crosses the reef
    assert np.all(h_over_reef <= m.REEF_GAMMA[1] * depth + 1e-9)
    capped = det["tau"] < 1
    assert capped.any() and (~capped).any()
    np.testing.assert_allclose(h_over_reef[capped], m.REEF_GAMMA[1] * depth[capped], rtol=1e-9, atol=1e-12)
    # the capped share only removes energy crossing the reef, never the clear part
    reef_part = det["share_land"] - det["share_clear"]
    assert reef_part.max() > 0
    np.testing.assert_allclose(det["share"], det["share_clear"] + reef_part * det["tau"], rtol=1e-12)
    # kJ rises with the tide (deeper water over the reef)
    kj = r["kj_beach"].reshape(3, 5, 21)
    assert np.all(np.diff(kj, axis=2) >= -1e-12)


# ---------------------------------------------------------------- inputs / edge cases
def test_missing_inputs_and_types(pins):
    pin = pins["samara_town"]
    n = 6
    trains = {"swell": (np.array([1.0, 1.0, np.nan, 1.0, 0.0, 1.0]), np.full(n, 12.0), np.full(n, 190.0)),
              "windsea": (np.array([0.1, 0.1, np.nan, 0.1, 0.0, 0.1]), np.full(n, 3.0), np.full(n, 40.0))}
    tide = np.array([5.0, np.nan, 5.0, 5.0, 5.0, 5.0])
    r = m.run_pin(pin, trains, tide)
    assert set(r) == {"kj", "kj_offshore", "breaker_m", "break_m", "break_m_p10", "break_m_p90",
                      "iribarren", "breaker_type"}
    for k in ("kj", "breaker_m", "break_m", "break_m_p10", "break_m_p90", "iribarren"):
        assert r[k].shape == (n,)
        assert np.isnan(r[k][1]) and np.isnan(r[k][2]), k           # no tide / no waves
    assert r["breaker_type"][1] is None and r["breaker_type"][2] is None
    assert np.isnan(r["kj_offshore"][2]) and np.isfinite(r["kj_offshore"][1])
    # zero heights: a reported calm hour -> flat, zero energy
    assert r["breaker_type"][4] == "flat" and r["kj"][4] == 0.0 and np.isnan(r["break_m"][4])
    assert r["breaker_type"][0] in {"spilling", "plunging", "shore_dump", "surging"}
    assert np.isfinite(r["break_m_p10"][0]) and r["break_m_p10"][0] <= r["break_m"][0] <= r["break_m_p90"][0]
    # kj_offshore = the trains' textbook kJ at the model cell
    assert r["kj_offshore"][0] == pytest.approx(m.ENERGY_K * (1.0 * 144 + 0.01 * 9), rel=1e-12)
    # types from the Iribarren number and the distance
    assert m.breaker_types([0.3, 0.5, 0.5, 2.5, np.nan], [30.0, 30.0, 10.0, 30.0, np.nan]) == \
        ["spilling", "plunging", "shore_dump", "surging", "flat"]
    assert m.daily_reference(np.full(24, np.nan)) is None


def test_speed_week_all_pins(pins):
    rng = np.random.default_rng(5)
    nh = 168
    trains = {"swell": (rng.uniform(0.3, 2, nh), rng.uniform(8, 16, nh), rng.uniform(170, 280, nh)),
              "swell2": (rng.uniform(0.3, 1, nh), rng.uniform(8, 16, nh), rng.uniform(170, 280, nh)),
              "windsea": (rng.uniform(0, 0.5, nh), rng.uniform(1, 4, nh), rng.uniform(0, 360, nh))}
    tide = rng.uniform(-0.5, 9, nh)
    t0 = time.perf_counter()
    for p in pins.values():
        m.run_pin(p, trains, tide)
        m.reference_kj(p, trains)
    dt = time.perf_counter() - t0
    print(f"168 h x 6 pins x 400 draws: {dt:.2f} s")
    assert dt < 20


# ---------------------------------------------------------------- review model selftest
def test_review_model_selftest():
    """analysis/wave-review/breaking/selftest.py (needs the review venv with pandas)."""
    py = ROOT / "analysis" / "wave-review" / ".venv" / "bin" / "python"
    if not py.exists():
        pytest.skip("review venv not present")
    out = subprocess.run([str(py), "-I", str(ROOT / "analysis" / "wave-review" / "breaking" / "selftest.py"),
                          str(ROOT)], capture_output=True, text=True, timeout=120)
    assert out.returncode == 0, out.stdout + out.stderr
    assert "all checks passed" in out.stdout
