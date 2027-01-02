"""Checks of the physics helpers against textbook values and against the
app's own tide code.  Run:  .venv/bin/python -I breaking/selftest.py <repo root>"""
import sys
from datetime import datetime
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import wavephys as wp  # noqa: E402
from tide import TideTable  # noqa: E402

root = Path(sys.argv[1]).resolve()
fails = 0


def check(name, got, want, tol):
    global fails
    ok = abs(got - want) <= tol
    fails += not ok
    print(f"{'ok  ' if ok else 'FAIL'} {name}: got {got:.4f}, want {want:.4f} +-{tol}")


# dispersion: deep water L0 = 1.56 T^2 ; shallow C = sqrt(g d)
check("deep wavelength T=10", 2 * np.pi / wp.wavenumber(10, 5000), 156.13, 0.1)
check("shallow celerity d=1 T=12", float(wp.celerity(12, 1.0)), np.sqrt(9.81 * 1.0), 0.03)
# shoaling coefficient minimum is 0.913 near d/L0 = 0.157 (Dean & Dalrymple)
d = np.linspace(5, 200, 4000)
ks = wp.shoal_coeff(10, d)
check("min shoaling coefficient", float(ks.min()), 0.913, 0.002)
check("d/L0 at the minimum", float(d[ks.argmin()] / 156.13), 0.157, 0.01)
# Komar-Gaughan: H0'=1 m, T=10 s -> 0.39 * 9.81^0.2 * 10^0.4 = 1.547 m
check("Komar-Gaughan 1 m 10 s", float(wp.komar_gaughan(1, 10)), 1.547, 0.002)
# Weggel: flat slope -> 0.78 ; slope 0.1, Hb/gT^2 = 0.005 -> b=1.366, a=37.21 -> 1.180
check("Weggel flat", float(wp.weggel_gamma(1e-9, 1, 10)), 0.78, 0.001)
hb = 0.005 * 9.81 * 100
check("Weggel m=0.1", float(wp.weggel_gamma(0.1, hb, 10)), 1.366 - 37.21 * 0.005, 0.005)
# Snell: 45 deg in deep water to d=2 m at T=12 s
a2, kr = wp.snell_refraction(45, 12, 5000, 2.0)
c_ratio = float(wp.celerity(12, 2.0) / wp.celerity(12, 5000))
check("Snell angle", float(a2), float(np.degrees(np.arcsin(np.sin(np.radians(45)) * c_ratio))), 1e-6)
check("Snell Kr", float(kr), float(np.sqrt(np.cos(np.radians(45)) / np.cos(np.radians(a2)))), 1e-9)
# Iribarren: slope 0.05, Hb 1 m, T 10 s -> 0.05/sqrt(1/156.13) = 0.625 (plunging)
check("Iribarren", float(wp.iribarren(0.05, 1, 10)), 0.625, 0.001)
assert str(wp.breaker_type(0.3)) == "spilling" and str(wp.breaker_type(0.625)) == "plunging" \
    and str(wp.breaker_type(2.5)) == "surging"
# window share: fully open window admits everything; half-plane admits half
w = wp.Window([(0, 359)])
check("open window share", float(w.share_and_direction(200, 15)[0][0]), 1.0, 1e-9)
w = wp.Window([(110, 200)])
check("edge-on share", float(w.share_and_direction(200.5, 15)[0][0]), 0.5, 0.02)
s, m = wp.Window([(150, 230)]).share_and_direction(265, 15)
check("35 deg outside share", float(s[0]), 0.0105, 0.004)
# profile: two slopes
p = wp.Profile([(3.0, 1.5, 0.10), (1.5, -5.0, 0.02)])
check("profile x at z=1.5", float(p.x_of_z(1.5)), 15.0, 1e-9)
check("profile x at z=0.5", float(p.x_of_z(0.5)), 65.0, 1e-9)
bp = wp.break_point(p, tide_m=1.0, hb_m=0.78, t_s=12, gamma=0.78)
check("break dist on terrace", float(bp["dist_m"]), 50.0, 1e-6)
bp = wp.break_point(p, tide_m=2.8, hb_m=0.78, t_s=12, gamma=0.78)
check("break dist on beach face", float(bp["dist_m"]), 10.0, 1e-6)
# energy constant.  Build 5 moved this model to the textbook constant
# rho g^2 Hs^2 T^2 / (32 pi) / 1000, half the shipped app's 16 pi constant in
# pipeline/src/samara/energy.py (which stays on 16 pi for conditions.json
# schema 1).  So the Oct 11 anchor, 343 kJ on the app's constant for
# 1.12 m / 11.8 s, is 171.4 kJ here, and the constant must equal the one the
# Build 5 pipeline ships (samara.beach.wavephys.ENERGY_K), no longer the app's.
sys.path.insert(0, str(root / "pipeline" / "src"))
from samara import tides as app_tides  # noqa: E402
from samara.beach import wavephys as beach_wp  # noqa: E402
got = float(wp.energy_kj(1.12, 11.8))
check("energy constant vs Oct 11 anchor (171.4 kJ textbook = 343 / 2)", got, 171.4, 0.5)
check("energy constant equals samara.beach ENERGY_K", wp.K_APP, beach_wp.ENERGY_K, 1e-12)
# tide: vectorised cosine rule equals the pipeline's height_at
tt = TideTable(root / "data" / "tides-puntarenas-2026-2027.json")
ext = [app_tides.Extremum(datetime.strptime(str(t).replace("T", " ")[:16], "%Y-%m-%d %H:%M"), f, k)
       for t, f, k in zip(tt.t, tt.ft, tt.kind)]
worst = 0.0
for when in ["2026-12-05 07:00", "2026-12-24 12:30", "2027-01-01 18:15", "2027-04-15 03:45"]:
    a = app_tides.height_at(datetime.strptime(when, "%Y-%m-%d %H:%M"), ext)
    b = float(tt.height_ft([when])[0])
    worst = max(worst, abs(a - b))
check("tide vs pipeline height_at (ft)", worst, 0.0, 1e-6)
print("FAILED" if fails else "all checks passed")
sys.exit(1 if fails else 0)
