"""Wave-breaking physics for the per-beach model (numpy only).

Port of analysis/wave-review/breaking/wavephys.py.  The formulas are the same
line for line; the differences are
  - the energy constant is the textbook one, E = rho g^2 Hs^2 T^2 / (32 pi),
    reported in kJ per metre of crest per wave (ENERGY_K).  The shipped app's
    samara/energy.py keeps 16 pi for conditions.json schema 1;
  - Window and Profile also accept per-draw parameters (arrays of shape
    (n_draws, 1)) so the 400 uncertainty runs are evaluated in one pass.

Chain, per swell train and per beach pin: model cell height H, period T and
direction -> share pointing into the pin's open window (directional spreading)
-> Snell refraction -> local height factor -> breaker height (Komar & Gaughan
1972) -> breaking depth (Weggel 1972 breaker index) -> distance from the
waterline on the beach profile at the hour's tide -> Iribarren number ->
breaker type (Battjes 1974).
"""
from __future__ import annotations

import math

import numpy as np

G = 9.81
RHO = 1025.0
FT = 0.3048
# Textbook wave energy per metre of crest over one wavelength:
#   E = (1/8) rho g H^2 x L0,  L0 = g T^2 / (2 pi)  ->  rho g^2 H^2 T^2 / (16 pi) / 1000 kJ
# with H the r.m.s. height; for the significant height Hs = sqrt(2) Hrms that is
#   rho g^2 Hs^2 T^2 / (32 pi) / 1000 kJ   (half the old app constant).
ENERGY_K = RHO * G * G / (32 * math.pi) / 1000.0
ENERGY_FORMULA = "rho*g^2*Hs^2*T^2/(32*pi)/1000"


def energy_kj(h_m, t_s):
    """kJ per metre of crest per wave, textbook constant (ENERGY_K)."""
    return ENERGY_K * np.asarray(h_m, float) ** 2 * np.asarray(t_s, float) ** 2


def wavenumber(t_s, depth_m):
    """Linear dispersion  w^2 = g k tanh(k d), Newton iteration (vectorised).

    Up to 8 steps as the review model; stops early once the largest relative
    step is below 1e-13 (converged to rounding: from the Eckart start that
    takes 4 steps, and further steps change k by less than 1e-15)."""
    t = np.asarray(t_s, float)
    d = np.asarray(depth_m, float)
    w2 = (2 * np.pi / t) ** 2
    k = w2 / G / np.sqrt(np.tanh(w2 * d / G))  # Eckart start
    for _ in range(8):
        th = np.tanh(k * d)
        f = G * k * th - w2
        df = G * th + G * k * d * (1 - th * th)
        step = f / df
        k = k - step
        if np.max(np.abs(step) / k, initial=0.0) < 1e-13:
            break
    return k


def celerity(t_s, depth_m):
    return 2 * np.pi / np.asarray(t_s, float) / wavenumber(t_s, depth_m)


def group_speed(t_s, depth_m, k=None):
    k = wavenumber(t_s, depth_m) if k is None else k
    kd = k * np.asarray(depth_m, float)
    n = 0.5 * (1 + 2 * kd / np.sinh(2 * kd))
    return n * (2 * np.pi / np.asarray(t_s, float) / k)


def shoal_coeff(t_s, depth_m, k=None):
    """Linear shoaling coefficient Ks = H(depth)/H(deep) = sqrt(Cg0 / Cg).
    k: the wavenumber at (t_s, depth_m) if already known."""
    cg0 = G * np.asarray(t_s, float) / (4 * np.pi)
    return np.sqrt(cg0 / group_speed(t_s, depth_m, k))


def deep_wavelength(t_s):
    return G * np.asarray(t_s, float) ** 2 / (2 * np.pi)


def komar_gaughan(h0p_m, t_s):
    """Breaker height, Komar & Gaughan (1972):  Hb = 0.39 g^(1/5) (T H0'^2)^(2/5)."""
    h = np.asarray(h0p_m, float)
    return 0.39 * G ** 0.2 * (np.asarray(t_s, float) * h * h) ** 0.4


def weggel_gamma(slope, hb_m, t_s):
    """Slope-dependent breaker index Hb/db, Weggel (1972):  gamma = b - a Hb/(g T^2),
    a = 43.75 (1 - e^(-19 m)),  b = 1.56 / (1 + e^(-19.5 m)).  Clamped to 0.6-1.3."""
    m = np.asarray(slope, float)
    a = 43.75 * (1 - np.exp(-19 * m))
    b = 1.56 / (1 + np.exp(-19.5 * m))
    gam = b - a * np.asarray(hb_m, float) / (G * np.asarray(t_s, float) ** 2)
    return np.clip(gam, 0.6, 1.3)


def snell_refraction(alpha_deg, t_s, depth_from_m, depth_to_m, c_from=None):
    """Straight, parallel depth contours.  Returns (alpha_to_deg, Kr) with
    sin(a)/C constant and Kr = sqrt(cos a_from / cos a_to).  c_from: the
    celerity at depth_from if already known (same value, saves the iteration)."""
    a = np.radians(np.clip(np.abs(np.asarray(alpha_deg, float)), 0, 85.0))
    c1 = celerity(t_s, depth_from_m) if c_from is None else c_from
    c2 = celerity(t_s, depth_to_m)
    s2 = np.clip(np.sin(a) * c2 / c1, -1, 1)
    a2 = np.arcsin(s2)
    return np.degrees(a2), np.sqrt(np.cos(a) / np.cos(a2))


def iribarren(slope, hb_m, t_s):
    """Surf-similarity number at the break point: xi_b = tan(beta)/sqrt(Hb/L0)."""
    return np.asarray(slope, float) / np.sqrt(np.asarray(hb_m, float) / deep_wavelength(t_s))


def breaker_type(xi_b):
    """Battjes (1974) classes on xi_b: spilling < 0.4, plunging 0.4-2.0, surging > 2.0."""
    x = np.asarray(xi_b, float)
    return np.where(x < 0.4, "spilling", np.where(x <= 2.0, "plunging", "surging"))


def angdiff(a, b):
    """Signed smallest difference a-b in degrees, in (-180, 180]."""
    return (np.asarray(a, float) - np.asarray(b, float) + 180.0) % 360.0 - 180.0


def spread_key(sigma_deg):
    """Spread rounded to 0.5 deg, as the review model's table cache."""
    return np.round(np.asarray(sigma_deg, float) * 2) / 2


_WEIGHTS: dict = {}


def _spread_weights(key):
    """360 x 360 normal-curve weights (row = train direction, column = bearing),
    rows summing to 1, for a spread of `key` degrees; shared by all windows."""
    if key not in _WEIGHTS:
        b = np.arange(360.0)
        diff = angdiff(b[None, :], b[:, None])
        w = np.exp(-0.5 * (diff / key) ** 2)
        w /= w.sum(axis=1, keepdims=True)
        _WEIGHTS[key] = w
    return _WEIGHTS[key]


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

    def _table(self, key):
        """share and admitted-mean direction for every whole-degree bearing,
        for a spread already rounded to 0.5 deg (cached)."""
        key = float(key)
        if key not in self._cache:
            w = _spread_weights(key)
            rad = np.radians(self.bearings)
            share = w @ self.mask
            sx = w @ (self.mask * np.sin(rad))
            cx = w @ (self.mask * np.cos(rad))
            mean = (np.degrees(np.arctan2(sx, cx)) + 360.0) % 360.0
            mean = np.where(share > 0, mean, np.nan)
            self._cache[key] = (share, mean)
        return self._cache[key]

    def tables(self, sigma_deg):
        """(share, mean) tables of shape (len(sigma), 360) for a 1-D array of spreads."""
        keys = spread_key(np.atleast_1d(sigma_deg))
        uniq, inv = np.unique(keys, return_inverse=True)
        tabs = [self._table(k) for k in uniq]
        share = np.stack([t[0] for t in tabs])[inv.ravel()]
        mean = np.stack([t[1] for t in tabs])[inv.ravel()]
        return share, mean

    def share_and_direction(self, dir_deg, sigma_deg):
        """Energy share of a spread train (normal curve, std dev sigma, about the
        model's mean direction) that lies in the window, and the mean direction
        of the admitted part.  Interpolated between whole degrees; NaN -> share 0.

        sigma scalar -> outputs shaped like dir_deg (1-D at least);
        sigma 1-D of n draws -> outputs (n, len(dir_deg))."""
        scalar = np.ndim(sigma_deg) == 0
        share_t, mean_t = self.tables(sigma_deg)
        d = np.atleast_1d(np.asarray(dir_deg, float))
        bad = ~np.isfinite(d)
        dd = np.where(bad, 0.0, d) % 360.0
        i0 = np.floor(dd).astype(int) % 360
        i1 = (i0 + 1) % 360
        f = dd - np.floor(dd)
        share = share_t[:, i0] * (1 - f) + share_t[:, i1] * f
        m0, m1 = mean_t[:, i0], mean_t[:, i1]
        with np.errstate(invalid="ignore"):
            mean = np.where(np.isfinite(m0) & np.isfinite(m1), (m0 + angdiff(m1, m0) * f) % 360.0,
                            np.where(np.isfinite(m0), m0, m1))
        share = np.where(bad, 0.0, share)
        mean = np.where(bad | (share <= 0), np.nan, mean)
        if scalar:
            return share[0], mean[0]
        return share, mean


class Profile:
    """Cross-shore beach profile as elevation (m, real, above the local
    equivalent of the tide table's zero) against distance seaward, stored as
    the inverse X(z), piecewise linear from slope segments.

    segments: list of (z_top, z_bottom, slope) from high to low elevation; the
    last slope continues downward without limit.  Each value may be a scalar or
    an array broadcastable against the elevations (one row per draw)."""

    def __init__(self, segments, measured_floor=None):
        self.segments = [tuple(np.asarray(v, float) for v in seg) for seg in segments]
        self.z_top = self.segments[0][0]
        self.measured_floor = measured_floor

    def x_of_z(self, z):
        z = np.asarray(z, float)
        x = np.zeros(np.broadcast_shapes(z.shape, *(np.shape(v) for s in self.segments for v in s)))
        for zt, zb, s in self.segments[:-1]:
            x = x + (np.clip(z, zb, zt) - zt) / -s
        zt, zb, s = self.segments[-1]
        x = x + (np.minimum(z, zt) - zt) / -s
        # above the top: continue the first slope upward
        zt0, _, s0 = self.segments[0]
        x = x + np.where(z > zt0, (z - zt0) / -s0, 0.0)
        return x


def break_point(profile: Profile, tide_m, hb_m, t_s, gamma=None, iters=4):
    """Where a wave of breaker height hb breaks on `profile` at water level
    tide_m.  gamma None -> Weggel's slope-dependent index using the mean slope
    of the surf zone (waterline to break point), iterated.  Returns dict of
    arrays: depth_m, dist_m (from the still waterline), gamma, surf_slope, xi_b."""
    tide = np.asarray(tide_m, float)
    hb = np.asarray(hb_m, float)
    t = np.asarray(t_s, float)
    shape = np.broadcast(tide, hb).shape
    gam = np.full(shape, 0.78) if gamma is None else np.broadcast_to(np.asarray(gamma, float), shape).copy()
    xw = profile.x_of_z(tide)
    # with a fixed gamma every iteration gives the same answer: do one
    for _ in range(iters if gamma is None else 1):
        db = hb / gam
        xb = profile.x_of_z(tide - db)
        dist = np.maximum(xb - xw, 1e-6)
        surf_slope = db / dist
        if gamma is None:
            gam = weggel_gamma(surf_slope, hb, t)
    xi = iribarren(surf_slope, np.maximum(hb, 1e-6), t)
    return {"depth_m": db, "dist_m": dist, "gamma": gam, "surf_slope": surf_slope, "xi_b": xi}
