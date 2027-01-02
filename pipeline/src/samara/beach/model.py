"""Per-beach wave model: hour-by-hour beach energy, breaker height, break
distance and breaker type at each of the six pins (numpy only).

Port of the review model in analysis/wave-review/breaking/model.py, same
physics and same central values.  Differences:
  - energy on the textbook constant (wavephys.ENERGY_K, 32 pi), half the old
    app constant;
  - the 400 uncertainty runs read their parameter values from
    data/draws.json (exported from the review model's random generator, same
    order) instead of drawing them, and are evaluated in one vectorised pass;
  - inputs are plain numpy arrays (see run_pin), tide given in feet on the
    Puntarenas table;
  - hours with a missing tide, or with no wave train at all, give NaN / None.

Chain per train: share of the train's spread energy inside the pin's
land-free window; the part arriving over a mapped reef / rock line is capped
at reef_gamma x (water depth over the reef); Snell refraction; local height
factor; Komar-Gaughan breaker height.  Trains are combined as sqrt(sum Hb^2)
with an energy-weighted period, and the combined breaker is put on the pin's
beach profile at the hour's real tide (0.78 x table) to find the break depth
(Weggel index), the distance from the waterline and the Iribarren number.
"""
from __future__ import annotations

import json
import warnings
from functools import lru_cache
from pathlib import Path

import numpy as np

from . import wavephys as wp
from .wavephys import ENERGY_K, FT, Profile, Window, break_point  # noqa: F401  (re-exported)

DATA = Path(__file__).resolve().parent / "data"
N_DRAWS = 400
MODEL_NAME = "per-beach-breaking"
MODEL_VERSION = "5.0.0"

# name: (low, central, high, how the review model draws it)
PARAMS = {
    "cell_depth_m": (14.0, 20.0, 34.0, "tri"),
    "spread_swell_deg": (10.0, 15.0, 25.0, "tri"),
    "spread_windsea_deg": (20.0, 30.0, 40.0, "tri"),
    "period_factor": (1.0, 1.1, 1.2, "tri"),
    "height_factor": (0.75, 1.0, 1.30, "lognorm"),
    "gamma_factor": (0.80, 1.0, 1.25, "lognorm"),
    "tide_offset_m": (-0.20, 0.0, 0.20, "norm"),
    "normal_offset_deg": (-10.0, 0.0, 10.0, "norm"),
    "tide_scale": (0.72, 0.78, 0.84, "tri"),
    "sub_factor": (0.6, 1.0, 1.5, "lognorm"),
    "upper_factor": (1.0, 1.5, 3.0, "lognorm"),
    "slope_factor": (0.8, 1.0, 1.25, "lognorm"),
    "reef_gamma": (0.40, 0.55, 0.70, "tri"),
}
TIDE_SCALE = PARAMS["tide_scale"][:3]          # real local tide / Puntarenas table
REEF_GAMMA = PARAMS["reef_gamma"][:3]          # wave height over a reef / water depth
REEF_EDGE_DEPTH_M = 4.0
H10_OVER_HS = 1.27
DAYLIGHT_HOURS = (6, 18)
REFERENCE_HOURS = (6, 21)
REFERENCE_TIDE_TABLE_M = 1.4
SHORE_DUMP_FT = 50
SPILLING_BELOW = 0.4
PLUNGING_TO = 2.0
RANGE_PERCENTILES = (10, 90)
TRAINS = (("swell", False), ("swell2", False), ("windsea", True))
# hours per vectorised block of the uncertainty runs (bounds memory at 400 x CHUNK)
CHUNK = 168


# ---------------------------------------------------------------- data files
@lru_cache(maxsize=None)
def _load_json(name):
    return json.loads((DATA / name).read_text(encoding="utf-8"))


def load_pins() -> list[dict]:
    """The six pins, order P1..P6 (data/pins.json).  Returns fresh copies."""
    return json.loads(json.dumps(_load_json("pins.json")["pins"]))


def load_draws() -> dict:
    """The review model's 400 uncertainty draws (data/draws.json)."""
    return _load_json("draws.json")


def model_constants() -> dict:
    """The `model` object of the schema 2 files."""
    return {
        "name": MODEL_NAME,
        "version": MODEL_VERSION,
        "energy_formula": wp.ENERGY_FORMULA,
        "energy_constant": ENERGY_K,
        "tide_scale": dict(zip(("lo", "mid", "hi"), TIDE_SCALE)),
        "reef_gamma": dict(zip(("lo", "mid", "hi"), REEF_GAMMA)),
        "reference_tide_table_m": REFERENCE_TIDE_TABLE_M,
        "daily_reference_hours": list(REFERENCE_HOURS),
        "daylight_hours": list(DAYLIGHT_HOURS),
        "iribarren_spilling_below": SPILLING_BELOW,
        "iribarren_plunging_to": PLUNGING_TO,
        "shore_dump_within_ft": SHORE_DUMP_FT,
        "uncertainty_draws": int(load_draws()["n"]),
        "range_percentiles": list(RANGE_PERCENTILES),
        "breaker_types_assume_calm_air": True,
    }


# ---------------------------------------------------------------- model pieces
def profile_from(pin_profile, tide_scale, slope_factor=1.0, upper_factor=None, sub_factor=None):
    """Beach profile in real metres above the local equivalent of the tide
    table's zero (real height = tide_scale x table height).  Three stretches:
    upper beach (steeper by upper_factor), the measured intertidal stretch (one
    or two slopes), and below the lowest waterline seen (slope x sub_factor).
    Factors may be arrays of shape (n_draws, 1)."""
    p = pin_profile
    uf = PARAMS["upper_factor"][1] if upper_factor is None else upper_factor
    sf = p.get("sub_factor", {}).get("mid", PARAMS["sub_factor"][1]) if sub_factor is None else sub_factor
    meas = p.get("segments_table") or [[p["z_max_table_m"], p["z_min_table_m"], p["tanb_table_frame"]]]
    segs = [(zt * tide_scale, zb * tide_scale, s * slope_factor * tide_scale) for zt, zb, s in meas]
    top, bottom = segs[0], segs[-1]
    prof = Profile([(top[0] + 3.0, top[0], top[2] * uf)] + segs + [(bottom[1], -50.0, bottom[2] * sf)],
                   measured_floor=bottom[1])
    prof.measured_top = top[0]
    return prof


_WINDOWS: dict = {}


def _windows(pin):
    """(land window, clear window) per pin, cached with their spread tables."""
    key = (json.dumps(pin["sectors_land"]), json.dumps(pin["sectors_clear"]))
    if key not in _WINDOWS:
        _WINDOWS[key] = (Window(pin["sectors_land"]), Window(pin["sectors_clear"]))
    return _WINDOWS[key]


def _train_list(trains, n=None):
    """trains dict {"swell": (h, t, dir), "swell2": ..., "windsea": ...} (missing
    key = absent) or the review model's list of (name, h, t, dir, is_windsea)
    -> list of (h, t, dir, is_windsea) float arrays."""
    if isinstance(trains, dict):
        if n is None:
            n = max(len(np.atleast_1d(v[0])) for v in trains.values())
        out = []
        for name, windsea in TRAINS:
            if trains.get(name) is None:
                nan = np.full(n, np.nan)
                out.append((nan, nan, nan, windsea))
            else:
                h, t, d = (np.asarray(x, float).reshape(-1) for x in trains[name])
                out.append((h, t, d, windsea))
        return out
    return [tuple(np.asarray(x, float) for x in tr[-4:-1]) + (bool(tr[-1]),) for tr in trains]


def _share(window, d, sig):
    if np.ndim(sig) == 0:
        return window.share_and_direction(d, sig)
    return window.share_and_direction(d, np.asarray(sig).ravel())


def one_run(pin, trains, tide_m, *, cell_depth, spread_swell, spread_wind, period_factor,
            height_factor, gamma_factor, tide_offset, normal_offset, k_local, profile, reef_crest_m,
            reef_gamma, tide_scale, set_factor=1.0):
    """One deterministic pass for all hours (review model one_run, same maths).

    tide_m: tide-table metres per hour.  Parameters are scalars (output arrays
    per hour) or arrays of shape (n_draws, 1) (outputs (n_draws, hours)).
    Energies are textbook kJ.  A reef top under d metres of water lets through
    waves no higher than reef_gamma x d, so the share arriving over a reef line
    that gets through is min(1, (reef_gamma d / H)^2), d = tide - reef crest."""
    tl = _train_list(trains, len(np.atleast_1d(tide_m)))
    window, window_clear = _windows(pin)
    normal = pin["shore_normal_deg"] + np.asarray(normal_offset, float)
    tide_m = np.asarray(tide_m, float) * tide_scale       # real local metres from here on
    d_reef = np.maximum(tide_m + tide_offset - reef_crest_m, 0.0)
    shape = np.broadcast_shapes(np.shape(d_reef), np.shape(normal), np.shape(k_local))
    zero = np.zeros(shape)
    kj_window, e_b, e_bt, kj_cell, kj_pin = zero.copy(), zero.copy(), zero.copy(), zero.copy(), zero.copy()
    depth0 = np.asarray(cell_depth, float)
    detail = []
    for h, t, d, windsea in tl:
        ok = np.isfinite(h) & np.isfinite(t) & np.isfinite(d) & (h > 0.01) & (t > 1.0)
        hh = np.where(ok, h, 0.0)
        tt = np.where(ok, t, 8.0)
        sig = spread_wind if windsea else spread_swell
        dd = np.where(ok, d, np.nan)
        share_land, dmean = _share(window, dd, sig)
        share_clear, _ = _share(window_clear, dd, sig)
        share_land = np.where(ok, share_land, 0.0)
        share_clear = np.minimum(np.where(ok, share_clear, 0.0), share_land)
        alpha = np.where(np.isfinite(dmean), wp.angdiff(dmean, normal), 0.0)
        arriving = np.abs(alpha) < 90.0          # waves along or away from the beach do not arrive
        share_land = np.where(arriving, share_land, 0.0)
        share_clear = np.where(arriving, share_clear, 0.0)
        tb = tt * period_factor
        k_cell = wp.wavenumber(tb, depth0)
        h0 = hh / wp.shoal_coeff(tb, depth0, k_cell)      # back to deep-water height
        h_edge = np.maximum(h0 * wp.shoal_coeff(tb, REEF_EDGE_DEPTH_M), 1e-3)
        tau = np.minimum(1.0, (reef_gamma * d_reef / h_edge) ** 2)
        share = share_clear + (share_land - share_clear) * tau
        e_train = wp.energy_kj(hh, tt)
        kj_window = kj_window + e_train * share_land
        c_cell = 2 * np.pi / tb / k_cell           # celerity at the model cell
        depth_b = np.full(shape, 1.0)
        hb = zero
        for _ in range(3):
            _, kr = wp.snell_refraction(alpha, tb, depth0, np.maximum(depth_b, 0.2), c_from=c_cell)
            h0p = h0 * np.sqrt(share) * kr * k_local
            hb = wp.komar_gaughan(h0p, tb) * height_factor
            depth_b = np.maximum(hb / 0.78, 0.2)
        e_b = e_b + hb ** 2
        e_bt = e_bt + hb ** 2 * tb
        kj_cell = kj_cell + e_train
        kj_pin = kj_pin + e_train * share
        detail.append({"share": share, "share_land": share_land, "share_clear": share_clear,
                       "tau": tau, "alpha": alpha, "hb": hb})
    hb_s = np.sqrt(e_b)
    t_b = np.where(e_b > 0, e_bt / np.maximum(e_b, 1e-12), np.nan)
    live = hb_s > 0.05
    hb_use = np.where(live, hb_s, 0.05) * set_factor
    t_use = np.where(np.isfinite(t_b), t_b, 8.0)
    tide = tide_m + tide_offset
    bp = break_point(profile, tide, hb_use, t_use, gamma=None)
    gam = np.clip(bp["gamma"] * gamma_factor, 0.5, 1.4)
    bp = break_point(profile, tide, hb_use, t_use, gamma=gam)
    return {
        "hb_m": np.where(live, hb_use, 0.0),
        "t_b_s": t_b,
        "depth_b_m": np.where(live, bp["depth_m"], np.nan),
        "dist_m": np.where(live, bp["dist_m"], np.nan),
        "surf_slope": np.where(live, bp["surf_slope"], np.nan),
        "xi_b": np.where(live, bp["xi_b"], np.nan),
        "gamma": np.where(live, bp["gamma"], np.nan),
        "kj_cell": kj_cell,
        "kj_window": kj_window,
        "kj_pin": kj_pin,                        # direction-weighted, reef-capped at this tide
        "kj_beach": kj_pin * np.asarray(k_local, float) ** 2,  # after the local height factor
        "d_reef_m": d_reef,
        "detail": detail,
    }


def central_kwargs(pin):
    """Central values of every model input for this pin."""
    return dict(
        reef_crest_m=pin["reef_crest_m"]["mid"], reef_gamma=PARAMS["reef_gamma"][1],
        tide_scale=PARAMS["tide_scale"][1],
        cell_depth=PARAMS["cell_depth_m"][1],
        spread_swell=PARAMS["spread_swell_deg"][1],
        spread_wind=PARAMS["spread_windsea_deg"][1],
        period_factor=PARAMS["period_factor"][1],
        height_factor=1.0, gamma_factor=1.0, tide_offset=0.0, normal_offset=0.0,
        k_local=pin["k_local"]["mid"],
        profile=profile_from(pin["profile"], PARAMS["tide_scale"][1]),
    )


_DRAW_KW: dict = {}


def draw_kwargs(pin, draws=None):
    """one_run keyword arguments for the uncertainty runs, each an array of
    shape (n_draws, 1), from draws.json (cached per pin)."""
    draws = load_draws() if draws is None else draws
    key = (id(draws), pin["key"], json.dumps(pin["profile"], sort_keys=True))
    if key not in _DRAW_KW:
        c = {k: np.asarray(v, float)[:, None] for k, v in draws["common"].items()}
        pp = {k: np.asarray(v, float)[:, None] for k, v in draws["pins"][pin["key"]].items()}
        _DRAW_KW[key] = dict(
            reef_crest_m=pp["reef_crest_m"], reef_gamma=c["reef_gamma"],
            cell_depth=c["cell_depth_m"], spread_swell=c["spread_swell_deg"],
            spread_wind=c["spread_windsea_deg"], period_factor=c["period_factor"],
            height_factor=c["height_factor"], gamma_factor=c["gamma_factor"],
            tide_offset=c["tide_offset_m"],
            normal_offset=c["normal_offset_deg"] + pp["normal_noise_deg"],
            tide_scale=c["tide_scale"], k_local=pp["k_local"],
            profile=profile_from(pin["profile"], c["tide_scale"], c["slope_factor"], c["upper_factor"],
                                 pp["sub_factor"]),
        )
    return _DRAW_KW[key]


def breaker_types(xi_b, dist_m, valid=None):
    """Breaker words per hour: spilling (xi < 0.4), plunging (0.4-2.0),
    shore_dump (plunging within 50 ft of the waterline), surging (> 2.0),
    flat (no breaking wave: distance NaN); None where valid is False."""
    out = []
    for i, (xi, d) in enumerate(zip(np.asarray(xi_b, float), np.asarray(dist_m, float))):
        if valid is not None and not valid[i]:
            out.append(None)
        elif not (np.isfinite(xi) and np.isfinite(d)):
            out.append("flat")
        elif xi < SPILLING_BELOW:
            out.append("spilling")
        elif xi <= PLUNGING_TO:
            out.append("shore_dump" if d < SHORE_DUMP_FT * FT else "plunging")
        else:
            out.append("surging")
    return out


def _has_waves(tl):
    """Hours with at least one wave train reported (finite height)."""
    return np.any([np.isfinite(h) for h, _, _, _ in tl], axis=0)


def run_pin(pin, trains, tide_table_ft, draws=None, uncertainty=True):
    """Central run + the uncertainty runs for one pin.

    trains: {"swell": (h_m, period_s, from_deg), "swell2": (...), "windsea": (...)},
            each an hourly array (NaN = missing; a missing key = train absent).
    tide_table_ft: Puntarenas table height per hour, ft (NaN allowed).
    draws: draws.json dict (default: the packaged one).  uncertainty=False skips
           the 400 runs (p10/p90 then NaN).
    Returns dict of hourly arrays: kj, kj_offshore, breaker_m, break_m,
    break_m_p10, break_m_p90, iribarren, breaker_type (list of str or None).
    Hours with a NaN tide or no wave train at all: NaN and None.  kj_offshore
    does not depend on the tide and is kept for NaN-tide hours."""
    tide_ft = np.asarray(tide_table_ft, float).reshape(-1)
    n = len(tide_ft)
    tl = _train_list(trains, n)
    waves = _has_waves(tl)
    valid = waves & np.isfinite(tide_ft)
    tide_m = np.where(valid, tide_ft, 0.0) * FT
    with np.errstate(invalid="ignore", divide="ignore"):
        cen = one_run(pin, tl, tide_m, **central_kwargs(pin))
    nan = np.full(n, np.nan)
    p10, p90 = nan.copy(), nan.copy()
    if uncertainty and valid.any():
        kw = draw_kwargs(pin, draws)
        idx = np.flatnonzero(valid)
        for s in range(0, len(idx), CHUNK):
            j = idx[s:s + CHUNK]
            sub = [(h[j], t[j], d[j], w) for h, t, d, w in tl]
            with np.errstate(invalid="ignore", divide="ignore"):
                r = one_run(pin, sub, tide_m[j], **kw)
            with warnings.catch_warnings():
                warnings.simplefilter("ignore", RuntimeWarning)   # all-NaN hours (flat in every run)
                p10[j] = np.nanpercentile(r["dist_m"], RANGE_PERCENTILES[0], axis=0)
                p90[j] = np.nanpercentile(r["dist_m"], RANGE_PERCENTILES[1], axis=0)

    def v(a):
        return np.where(valid, a, np.nan)

    return {
        "kj": v(cen["kj_beach"]),
        "kj_offshore": np.where(waves, cen["kj_cell"], np.nan),
        "breaker_m": v(cen["hb_m"]),
        "break_m": v(cen["dist_m"]),
        "break_m_p10": p10,
        "break_m_p90": p90,
        "iribarren": v(cen["xi_b"]),
        "breaker_type": breaker_types(cen["xi_b"], cen["dist_m"], valid),
    }


def reference_kj(pin, trains):
    """Hourly beach kJ (central run) with the tide held at the reference
    mid-tide, 1.4 m on the Puntarenas table.  NaN where no wave train."""
    tl = _train_list(trains)
    n = len(tl[0][0])
    with np.errstate(invalid="ignore", divide="ignore"):
        cen = one_run(pin, tl, np.full(n, REFERENCE_TIDE_TABLE_M), **central_kwargs(pin))
    return np.where(_has_waves(tl), cen["kj_beach"], np.nan)


def daily_reference(hourly_ref_kj):
    """The day's reference value: median of hours 06..21 of a 24-hour array of
    reference_kj (NaN hours skipped; None if none is left)."""
    a = np.asarray(hourly_ref_kj, float)[REFERENCE_HOURS[0]:REFERENCE_HOURS[1] + 1]
    a = a[np.isfinite(a)]
    return float(np.median(a)) if len(a) else None
