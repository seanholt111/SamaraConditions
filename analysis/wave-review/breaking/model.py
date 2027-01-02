"""Hour-by-hour break distance and breaker type at a beach pin.

Review/analysis only; not used by the app.

Inputs
  - hourly wave-model rows (Open-Meteo Marine archive columns): up to three
    trains per hour - primary swell, secondary swell, wind sea - each with a
    height (m), mean period (s) and direction it comes from (deg);
  - the tide height for the hour (m above the tide table's zero);
  - a pin: shore-normal bearing, open-window sectors, local factor, and a
    beach profile in slope segments.

Every quantity that is not measured has a stated range (PARAMS below).  The
model is run once with the central values and N_DRAWS more times with values
drawn from those ranges; the 10th-90th percentile of the draws is the
"plausible range" printed beside each central number.
"""
from __future__ import annotations

import json

import numpy as np

import wavephys as wp

FT = 0.3048
N_DRAWS = 400

# name: (low, central, high, how it is drawn).  All [E] estimates unless noted.
PARAMS = {
    # Depth at the wave-model cell 9.8333,-85.5: GEBCO -14 m, SRTM15+ -17 m,
    # GMRT -34 m [M, three grids that disagree].
    "cell_depth_m": (14.0, 20.0, 34.0, "tri"),
    # Directional spread of a swell train about its mean direction (std dev).
    "spread_swell_deg": (10.0, 15.0, 25.0, "tri"),
    "spread_windsea_deg": (20.0, 30.0, 40.0, "tri"),
    # Open-Meteo gives the MEAN period of each train; breaker formulas were
    # fitted with the dominant period, about 1.0-1.2 x the mean.
    "period_factor": (1.0, 1.1, 1.2, "tri"),
    # Wave-model height error x Komar-Gaughan scatter (multiplies Hb).
    "height_factor": (0.75, 1.0, 1.30, "lognorm"),
    # Multiplies the Weggel breaker index (scatter of Hb/db in field data).
    "gamma_factor": (0.80, 1.0, 1.25, "lognorm"),
    # Still-water level error: Puntarenas table vs the open coast, weather
    # surge, wave set-up (m).
    "tide_offset_m": (-0.20, 0.0, 0.20, "norm"),
    # Shore-normal error (deg), added to the pin's own spread.
    "normal_offset_deg": (-10.0, 0.0, 10.0, "norm"),
    # Real tide range at this coast as a fraction of the Puntarenas table:
    # ICESat-2 sea-surface heights on 19 passes give 0.76 (68% range 0.73-0.79)
    # [M/C]; Open-Meteo's modelled sea level gives 0.82 [C].
    "tide_scale": (0.72, 0.78, 0.84, "tri"),
    # Beach slope below the lowest satellite waterline, as a multiple of the
    # measured intertidal slope (ICESat-2 depths 170-500 m out are consistent
    # with about the same mean slope) [E].
    "sub_factor": (0.6, 1.0, 1.5, "lognorm"),
    # Beach slope above the highest satellite waterline (upper beach / berm
    # face), as a multiple of the measured slope [E].
    "upper_factor": (1.0, 1.5, 3.0, "lognorm"),
    # Error of the measured intertidal slope beyond its statistical scatter
    # (wave set-up, swash, 10 m pixels, season) [E].
    "slope_factor": (0.8, 1.0, 1.25, "lognorm"),
    # Largest wave height a reef top lets through, as a fraction of the water
    # depth over it (reef-flat values in the literature are about 0.4-0.6).
    "reef_gamma": (0.40, 0.55, 0.70, "tri"),
}
# Depth in which the incoming height at the reef edge is evaluated (m) [E].
REEF_EDGE_DEPTH_M = 4.0
# significant -> mean of the highest tenth (Rayleigh): the "set waves".
H10_OVER_HS = 1.27


def draw(name_or_range, n, rng):
    lo, mid, hi, kind = PARAMS[name_or_range] if isinstance(name_or_range, str) else name_or_range
    if kind == "tri":
        return rng.triangular(lo, mid, hi, n)
    if kind == "norm":  # lo/hi taken as the 10th/90th percentile
        return rng.normal(mid, (hi - lo) / 2 / 1.2816, n)
    if kind == "lognorm":  # lo/hi as 10th/90th percentile, median = mid
        s = (np.log(hi) - np.log(lo)) / 2 / 1.2816
        return mid * np.exp(rng.normal(0, s, n))
    raise ValueError(kind)


def trains_from_frame(df):
    """-> list of (name, H, T, dir, is_windsea) arrays from Open-Meteo columns."""
    z = np.zeros(len(df))

    def col(c):
        return df[c].to_numpy(float) if c in df else z * np.nan

    return [
        ("primary swell", col("swell_wave_height"), col("swell_wave_period"), col("swell_wave_direction"), False),
        ("secondary swell", col("secondary_swell_wave_height"), col("secondary_swell_wave_period"),
         col("secondary_swell_wave_direction"), False),
        ("wind sea", col("wind_wave_height"), col("wind_wave_period"), col("wind_wave_direction"), True),
    ]


def profile_from(pin_profile, tide_scale, slope_factor=1.0, upper_factor=None, sub_factor=None):
    """Beach profile in real metres above the local equivalent of the tide
    table's zero.

    The satellite method gives where the waterline sits (x) for each tide-table
    height (z_table).  Real height = tide_scale x z_table, so real slope =
    tide_scale x table-frame slope.  Three stretches: above the highest
    waterline seen (upper beach, steeper by upper_factor), the measured
    intertidal stretch, and below the lowest waterline seen (extrapolated,
    slope x sub_factor)."""
    p = pin_profile
    uf = PARAMS["upper_factor"][1] if upper_factor is None else upper_factor
    sf = p.get("sub_factor", {}).get("mid", PARAMS["sub_factor"][1]) if sub_factor is None else sub_factor
    # measured stretch: one slope, or two where the waterline data support a bend
    meas = p.get("segments_table") or [[p["z_max_table_m"], p["z_min_table_m"], p["tanb_table_frame"]]]
    segs = [(zt * tide_scale, zb * tide_scale, s * slope_factor * tide_scale) for zt, zb, s in meas]
    top, bottom = segs[0], segs[-1]
    prof = wp.Profile([(top[0] + 3.0, top[0], top[2] * uf)] + segs + [(bottom[1], -50.0, bottom[2] * sf)],
                      measured_floor=bottom[1])
    prof.measured_top = top[0]
    return prof


_WINDOWS = {}


def _windows(pin):
    """Window objects (with their cached spread tables) per pin."""
    key = (json.dumps(pin["sectors_land"]), json.dumps(pin["sectors_clear"]))
    if key not in _WINDOWS:
        _WINDOWS[key] = (wp.Window(pin["sectors_land"]), wp.Window(pin["sectors_clear"]))
    return _WINDOWS[key]


def one_run(pin, trains, tide_m, *, cell_depth, spread_swell, spread_wind, period_factor,
            height_factor, gamma_factor, tide_offset, normal_offset, k_local, profile, reef_crest_m,
            reef_gamma, tide_scale, set_factor=1.0):
    """One deterministic pass for all hours.  Returns dict of arrays.

    Two windows per pin: `sectors_land` (bearings with no land in the way) and
    `sectors_clear` (the part of those that also misses the reef / rock lines).
    Energy arriving through the clear part passes untouched.  Energy arriving
    over a reef line is capped: a reef top under d metres of water lets through
    waves no higher than reef_gamma x d, so the share that gets through is
    min(1, (reef_gamma d / H)^2), d = tide - reef crest level."""
    window, window_clear = _windows(pin)
    normal = pin["shore_normal_deg"] + normal_offset
    n = len(tide_m)
    # tide_m comes in as tide-table metres; from here on it is real local metres
    tide_m = np.asarray(tide_m, float) * tide_scale
    d_reef = np.maximum(tide_m + tide_offset - reef_crest_m, 0.0)
    kj_window = np.zeros(n)  # direction-weighted, land-only window, no reef (tide-independent)
    e_b = np.zeros(n)      # sum Hb_i^2
    e_bt = np.zeros(n)     # sum Hb_i^2 T_i
    kj_cell = np.zeros(n)  # sum of the app-style kJ of every train at the model cell
    kj_pin = np.zeros(n)   # the same, counting only the share pointing into the window
    detail = []
    for name, h, t, d, windsea in trains:
        ok = np.isfinite(h) & np.isfinite(t) & np.isfinite(d) & (h > 0.01) & (t > 1.0)
        hh = np.where(ok, h, 0.0)
        tt = np.where(ok, t, 8.0)
        sig = spread_wind if windsea else spread_swell
        share_land, dmean = window.share_and_direction(np.where(ok, d, np.nan), sig)
        share_clear, _ = window_clear.share_and_direction(np.where(ok, d, np.nan), sig)
        share_land = np.where(ok, share_land, 0.0)
        share_clear = np.minimum(np.where(ok, share_clear, 0.0), share_land)
        alpha = np.where(np.isfinite(dmean), wp.angdiff(dmean, normal), 0.0)
        # waves travelling along or away from the beach do not arrive
        arriving = np.abs(alpha) < 90.0
        share_land = np.where(arriving, share_land, 0.0)
        share_clear = np.where(arriving, share_clear, 0.0)
        tb = tt * period_factor
        h0 = hh / wp.shoal_coeff(tb, cell_depth)          # back to deep-water height
        h_edge = np.maximum(h0 * wp.shoal_coeff(tb, REEF_EDGE_DEPTH_M), 1e-3)
        tau = np.minimum(1.0, (reef_gamma * d_reef / h_edge) ** 2)
        share = share_clear + (share_land - share_clear) * tau
        kj_window += wp.energy_kj(hh, tt) * share_land
        depth_b = np.full(n, 1.0)
        hb = np.zeros(n)
        for _ in range(3):
            _, kr = wp.snell_refraction(alpha, tb, cell_depth, np.maximum(depth_b, 0.2))
            h0p = h0 * np.sqrt(share) * kr * k_local
            hb = wp.komar_gaughan(h0p, tb) * height_factor
            depth_b = np.maximum(hb / 0.78, 0.2)
        e_b += hb ** 2
        e_bt += hb ** 2 * tb
        kj_cell += wp.energy_kj(hh, tt)
        kj_pin += wp.energy_kj(hh, tt) * share
        detail.append({"name": name, "share": share, "alpha": alpha, "hb": hb})
    hb_s = np.sqrt(e_b)
    t_b = np.where(e_b > 0, e_bt / np.maximum(e_b, 1e-12), np.nan)
    live = hb_s > 0.05
    hb_use = np.where(live, hb_s, 0.05) * set_factor
    t_use = np.where(np.isfinite(t_b), t_b, 8.0)
    tide = tide_m + tide_offset
    bp = wp.break_point(profile, tide, hb_use, t_use, gamma=None)
    gam = np.clip(bp["gamma"] * gamma_factor, 0.5, 1.4)
    bp = wp.break_point(profile, tide, hb_use, t_use, gamma=gam)
    out = {
        "hb_m": np.where(live, hb_use, 0.0),
        "t_b_s": t_b,
        "depth_b_m": np.where(live, bp["depth_m"], np.nan),
        "dist_m": np.where(live, bp["dist_m"], np.nan),
        "surf_slope": np.where(live, bp["surf_slope"], np.nan),
        "xi_b": np.where(live, bp["xi_b"], np.nan),
        "gamma": np.where(live, bp["gamma"], np.nan),
        "kj_cell": kj_cell,
        "kj_window": kj_window,
        "kj_pin": kj_pin,                       # direction-weighted, reef-capped at this tide
        "kj_beach": kj_pin * k_local ** 2,      # the same after the calibrated local height factor
        "detail": detail,
    }
    return out


def central_kwargs(pin):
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


def run_pin(pin, df, tide_m, n_draws=N_DRAWS, seed=20270101):
    """Central run + uncertainty draws.  df: hourly Open-Meteo rows.
    Returns dict: central (typical 'significant' wave), set (highest-tenth
    waves, the outer edge of the break zone), and p10/p90 of the draws."""
    trains = trains_from_frame(df)
    tide_m = np.asarray(tide_m, float)
    kw = central_kwargs(pin)
    cen = one_run(pin, trains, tide_m, **kw)
    outer = one_run(pin, trains, tide_m, **kw, set_factor=H10_OVER_HS)
    rng = np.random.default_rng(seed)
    p = pin["profile"]
    kl = pin["k_local"]
    dr = {k: draw(k, n_draws, rng) for k in PARAMS}
    kloc = rng.triangular(kl["lo"], kl["mid"], kl["hi"], n_draws)
    sfp = p.get("sub_factor")
    subf = draw((sfp["lo"], sfp["mid"], sfp["hi"], "lognorm"), n_draws, rng) if sfp else dr["sub_factor"]
    rc = pin["reef_crest_m"]
    crest = rng.triangular(rc["lo"], rc["mid"], rc["hi"], n_draws)
    nsd = pin.get("shore_normal_pm_deg", 0.0)
    keys = ["dist_m", "hb_m", "depth_b_m", "xi_b", "kj_pin", "kj_beach"]  # kj_window has no range: it is tide-free geometry
    stack = {k: np.empty((n_draws, len(tide_m))) for k in keys}
    for i in range(n_draws):
        r = one_run(
            pin, trains, tide_m, reef_crest_m=crest[i], reef_gamma=dr["reef_gamma"][i],
            cell_depth=dr["cell_depth_m"][i], spread_swell=dr["spread_swell_deg"][i],
            spread_wind=dr["spread_windsea_deg"][i], period_factor=dr["period_factor"][i],
            height_factor=dr["height_factor"][i], gamma_factor=dr["gamma_factor"][i],
            tide_offset=dr["tide_offset_m"][i],
            normal_offset=dr["normal_offset_deg"][i] + rng.normal(0, nsd),
            tide_scale=dr["tide_scale"][i],
            k_local=kloc[i], profile=profile_from(p, dr["tide_scale"][i], dr["slope_factor"][i],
                                                  dr["upper_factor"][i], subf[i]),
        )
        for k in keys:
            stack[k][i] = r[k]
    pct = {}
    for k in keys:
        with np.errstate(all="ignore"):
            pct[k + "_p10"] = np.nanpercentile(stack[k], 10, axis=0)
            pct[k + "_p90"] = np.nanpercentile(stack[k], 90, axis=0)
    xi = stack["xi_b"]
    with np.errstate(all="ignore"):
        pct["share_spilling"] = np.nanmean(xi < 0.4, axis=0)
        pct["share_plunging"] = np.nanmean((xi >= 0.4) & (xi <= 2.0), axis=0)
        pct["share_surging"] = np.nanmean(xi > 2.0, axis=0)
    return {"central": cen, "outer": outer, "pct": pct}


def plain_type(xi_b, dist_m, hb_m):
    """Plain-English breaker word for the report.

    spilling  (xi < 0.4)      -> 'rolls in'  : foam slides down the face, long gentle ride
    plunging  (0.4 - 2.0)     -> 'pitches'   : the lip throws; if it does so within
                                               about 50 ft of the waterline it lands on
                                               wet sand: 'shore dump'
    surging   (> 2.0)         -> 'surges'    : hardly breaks, rushes up the beach face
    Waves under 0.3 m (1 ft) at the break point are called 'ripples' whatever the type."""
    xi = np.asarray(xi_b, float)
    d = np.asarray(dist_m, float)
    h = np.asarray(hb_m, float)
    out = np.where(xi < 0.4, "rolls in", np.where(xi <= 2.0, "pitches", "surges"))
    out = np.where((xi >= 0.4) & (xi <= 2.0) & (d < 50 * FT), "shore dump", out)
    out = np.where(h < 0.3, "ripples", out)
    out = np.where(~np.isfinite(xi), "flat", out)
    return out
