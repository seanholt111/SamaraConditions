"""Wave-breaking physics for the break-distance estimate (review/analysis only).

Nothing here is used by the app.  Every formula is a published, standard one;
the source is named next to it.  Units are SI (metres, seconds, degrees) unless
a name ends in _ft.

Chain, per swell train ("partition") and per beach pin:

  model cell height H, period T, direction  ->  share that points into the
  pin's open window (directional spreading)  ->  turning towards the beach
  (Snell refraction)  ->  local factor (reef / bay losses the first two steps
  cannot see)  ->  breaker height (Komar & Gaughan 1972)  ->  depth where that
  wave breaks (breaker index)  ->  distance from the waterline on the beach
  profile at the hour's tide  ->  Iribarren number -> breaker type.
"""
from __future__ import annotations

import math

import numpy as np

G = 9.81
RHO = 1025.0
FT = 0.3048
# Energy constant, kJ per m^2 s^2.  Build 5: the TEXTBOOK constant
#   E = rho g^2 Hs^2 T^2 / (32 pi) / 1000 kJ per metre of crest per wave
# ((1/8) rho g Hrms^2 x L0 with Hs = sqrt(2) Hrms), the same as
# pipeline/src/samara/beach/wavephys.py ENERGY_K.  Until Build 5 this was the
# app's constant rho g^2 / (16 pi) / 1000 (twice as large), which the shipped
# app's pipeline/src/samara/energy.py keeps for conditions.json schema 1.
# Outputs written before this change (out/kj_scale.json, out/*.csv, the
# report's kJ figures) are on the old constant: halve them to compare.
K_APP = RHO * G * G / (32 * math.pi) / 1000.0


def energy_kj(h_m, t_s):
    """Wave energy, kJ per metre of crest per wave, textbook constant (K_APP)."""
    return K_APP * np.asarray(h_m, float) ** 2 * np.asarray(t_s, float) ** 2


def wavenumber(t_s, depth_m):
    """Linear dispersion  w^2 = g k tanh(k d), Newton iteration (vectorised)."""
    t = np.asarray(t_s, float)
    d = np.asarray(depth_m, float)
    w2 = (2 * np.pi / t) ** 2
    k = w2 / G / np.sqrt(np.tanh(w2 * d / G))  # Eckart start
    for _ in range(8):
        th = np.tanh(k * d)
        f = G * k * th - w2
        df = G * th + G * k * d * (1 - th * th)
        k = k - f / df
    return k


def celerity(t_s, depth_m):
    return 2 * np.pi / np.asarray(t_s, float) / wavenumber(t_s, depth_m)


def group_speed(t_s, depth_m):
    k = wavenumber(t_s, depth_m)
    kd = k * np.asarray(depth_m, float)
    n = 0.5 * (1 + 2 * kd / np.sinh(2 * kd))
    return n * celerity(t_s, depth_m)


def shoal_coeff(t_s, depth_m):
    """Linear shoaling coefficient Ks = H(depth)/H(deep) = sqrt(Cg0 / Cg)."""
    cg0 = G * np.asarray(t_s, float) / (4 * np.pi)
    return np.sqrt(cg0 / group_speed(t_s, depth_m))


def deep_wavelength(t_s):
    return G * np.asarray(t_s, float) ** 2 / (2 * np.pi)


def komar_gaughan(h0p_m, t_s):
    """Breaker height, Komar & Gaughan (1972):  Hb = 0.39 g^(1/5) (T H0'^2)^(2/5).

    H0' is the deep-water height after refraction ("unrefracted equivalent").
    Fitted to laboratory and field breakers (their scatter is about +-15-20%).
    """
    h = np.asarray(h0p_m, float)
    return 0.39 * G ** 0.2 * (np.asarray(t_s, float) * h * h) ** 0.4


def weggel_gamma(slope, hb_m, t_s):
    """Slope-dependent breaker index Hb/db, Weggel (1972), as in the Shore
    Protection Manual:  gamma = b - a Hb/(g T^2),
    a = 43.75 (1 - e^(-19 m)),  b = 1.56 / (1 + e^(-19.5 m)).
    m -> 0 gives 0.78 (McCowan).  Clamped to 0.6-1.3."""
    m = np.asarray(slope, float)
    a = 43.75 * (1 - np.exp(-19 * m))
    b = 1.56 / (1 + np.exp(-19.5 * m))
    gam = b - a * np.asarray(hb_m, float) / (G * np.asarray(t_s, float) ** 2)
    return np.clip(gam, 0.6, 1.3)


def snell_refraction(alpha_deg, t_s, depth_from_m, depth_to_m):
    """Straight, parallel depth contours.  alpha = angle between the wave
    direction and the shore-normal at depth_from.  Returns (alpha_to_deg, Kr)
    with sin(a)/C constant and Kr = sqrt(cos a_from / cos a_to)."""
    a = np.radians(np.clip(np.abs(np.asarray(alpha_deg, float)), 0, 85.0))
    c1 = celerity(t_s, depth_from_m)
    c2 = celerity(t_s, depth_to_m)
    s2 = np.clip(np.sin(a) * c2 / c1, -1, 1)
    a2 = np.arcsin(s2)
    return np.degrees(a2), np.sqrt(np.cos(a) / np.cos(a2))


def iribarren(slope, hb_m, t_s):
    """Surf-similarity number at the break point: xi_b = tan(beta)/sqrt(Hb/L0)."""
    return np.asarray(slope, float) / np.sqrt(np.asarray(hb_m, float) / deep_wavelength(t_s))


def breaker_type(xi_b):
    """Battjes (1974) classes on xi_b: spilling < 0.4, plunging 0.4-2.0,
    surging/collapsing > 2.0."""
    x = np.asarray(xi_b, float)
    out = np.where(x < 0.4, "spilling", np.where(x <= 2.0, "plunging", "surging"))
    return out


def angdiff(a, b):
    """Signed smallest difference a-b in degrees, in (-180, 180]."""
    return (np.asarray(a, float) - np.asarray(b, float) + 180.0) % 360.0 - 180.0


class Window:
    """Open-ocean bearings seen from a pin, as a 360-element 0/1 mask
    (index = compass bearing the swell comes FROM, whole degrees)."""

    def __init__(self, sectors):
        m = np.zeros(360)
        for lo, hi in sectors:
            lo, hi = int(round(lo)), int(round(hi))
            b = lo
            while True:
                m[b % 360] = 1.0
                if b % 360 == hi % 360:
                    break
                b += 1
        self.mask = m
        self.bearings = np.arange(360.0)
        self._cache = {}

    def _table(self, sigma_deg):
        """share and admitted-mean direction for every whole-degree bearing,
        cached per spread (rounded to 0.5 deg)."""
        key = round(float(sigma_deg) * 2) / 2
        if key not in self._cache:
            diff = angdiff(self.bearings[None, :], self.bearings[:, None])
            w = np.exp(-0.5 * (diff / key) ** 2)
            w /= w.sum(axis=1, keepdims=True)
            adm = w * self.mask[None, :]
            share = adm.sum(axis=1)
            rad = np.radians(self.bearings)[None, :]
            sx = (adm * np.sin(rad)).sum(axis=1)
            cx = (adm * np.cos(rad)).sum(axis=1)
            mean = (np.degrees(np.arctan2(sx, cx)) + 360.0) % 360.0
            mean = np.where(share > 0, mean, np.nan)
            self._cache[key] = (share, mean)
        return self._cache[key]

    def share_and_direction(self, dir_deg, sigma_deg):
        """A swell train is not a single ray: its energy is spread over
        directions.  Model that spread as a normal curve of standard deviation
        sigma around the model's mean direction.  Returns
          share  = fraction of the train's energy whose direction lies in the
                   open window (0-1), and
          mean direction of that admitted part (degrees).
        dir_deg may be an array (interpolated between whole degrees); NaN -> share 0."""
        share_t, mean_t = self._table(sigma_deg)
        d = np.atleast_1d(np.asarray(dir_deg, float))
        bad = ~np.isfinite(d)
        dd = np.where(bad, 0.0, d) % 360.0
        i0 = np.floor(dd).astype(int) % 360
        i1 = (i0 + 1) % 360
        f = dd - np.floor(dd)
        share = share_t[i0] * (1 - f) + share_t[i1] * f
        m0, m1 = mean_t[i0], mean_t[i1]
        mean = np.where(np.isfinite(m0) & np.isfinite(m1), (m0 + angdiff(m1, m0) * f) % 360.0,
                        np.where(np.isfinite(m0), m0, m1))
        share = np.where(bad, 0.0, share)
        mean = np.where(bad | (share <= 0), np.nan, mean)
        return share, mean


class Profile:
    """Cross-shore beach profile as elevation (m above the tide table's zero,
    MLLW at Puntarenas) against distance seaward.  Stored as the inverse,
    X(z): piecewise-linear, built from slope segments.

    segments: list of (z_top, z_bottom, slope) from high to low elevation;
    the last segment's slope is continued downward without limit (that part
    is an extrapolation and is flagged by `measured_floor`)."""

    def __init__(self, segments, measured_floor=None):
        self.segments = [(float(a), float(b), float(s)) for a, b, s in segments]
        self.z_top = self.segments[0][0]
        self.measured_floor = measured_floor

    def x_of_z(self, z):
        z = np.asarray(z, float)
        x = np.zeros_like(z)
        for zt, zb, s in self.segments[:-1]:
            x = x + (np.clip(z, zb, zt) - zt) / -s
        zt, zb, s = self.segments[-1]
        x = x + (np.minimum(z, zt) - zt) / -s
        # above the top: continue the first slope upward
        zt0, _, s0 = self.segments[0]
        x = x + np.where(z > zt0, (z - zt0) / -s0, 0.0)
        return x

    def slope_at_z(self, z):
        z = np.asarray(z, float)
        out = np.full(z.shape, self.segments[-1][2])
        for zt, zb, s in self.segments[::-1]:
            out = np.where(z >= zb, s, out)
        out = np.where(z < self.segments[-1][1], self.segments[-1][2], out)
        return out


def break_point(profile: Profile, tide_m, hb_m, t_s, gamma=None, iters=4):
    """Where a wave of breaker height hb breaks on `profile` at water level
    tide_m.  gamma None -> Weggel's slope-dependent index using the mean
    slope of the surf zone (waterline to break point), iterated.
    Returns dict of arrays: depth_m, dist_m (from the still waterline),
    gamma, surf_slope (mean slope waterline->break point), xi_b."""
    tide = np.asarray(tide_m, float)
    hb = np.asarray(hb_m, float)
    t = np.asarray(t_s, float)
    gam = np.full(np.broadcast(tide, hb).shape, 0.78) if gamma is None else np.broadcast_to(
        np.asarray(gamma, float), np.broadcast(tide, hb).shape).copy()
    xw = profile.x_of_z(tide)
    for _ in range(iters):
        db = hb / gam
        xb = profile.x_of_z(tide - db)
        dist = np.maximum(xb - xw, 1e-6)
        surf_slope = db / dist
        if gamma is None:
            gam = weggel_gamma(surf_slope, hb, t)
    xi = iribarren(surf_slope, np.maximum(hb, 1e-6), t)
    return {"depth_m": db, "dist_m": dist, "gamma": gam, "surf_slope": surf_slope, "xi_b": xi}
