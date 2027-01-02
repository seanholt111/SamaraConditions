"""Hand audit of the app's energy formula and reef ("shore") model.

Review-only script: imports the pipeline modules read-only and prints tables.
Run from the repo root:
    PYTHONPATH=pipeline/src .venv/bin/python analysis/wave-review/audit/formula_audit.py
Every number printed is COMPUTED from the formulas named next to it.
"""
from __future__ import annotations

import math

from samara.energy import energy_kj, RHO, G
from samara.shore import DEFAULT, FT, shore_fraction, transmission


def spectral_energy_per_wavelength_kj(hs: float, t: float) -> float:
    """Textbook: E = rho g Hs^2 / 16 (J/m^2, Hs = significant height) times deep-water
    wavelength L = g T^2 / (2 pi). kJ per metre of crest."""
    return RHO * G * hs * hs / 16 * (G * t * t / (2 * math.pi)) / 1000


def power_kw_per_m(hs: float, te: float) -> float:
    """Deep-water wave energy flux P = rho g^2 Hs^2 Te / (64 pi), kW per metre of crest."""
    return RHO * G * G * hs * hs * te / (64 * math.pi) / 1000


def komar_gaughan_hb(h0: float, t: float) -> float:
    """Breaker height on an open, unsheltered beach: Hb = 0.39 g^0.2 (T H0^2)^0.4."""
    return 0.39 * G ** 0.2 * (t * h0 * h0) ** 0.4


def main() -> None:
    print("== 1. Constant check (computed) ==")
    print("app: E = rho g^2 H^2 T^2 / (16 pi) = [rho g H^2 / 8] x [g T^2 / (2 pi)]")
    print("rho g H^2/8 is the energy density of ONE regular wave of height H.")
    print("Open-Meteo gives a SIGNIFICANT height; for a real sea E = rho g Hs^2/16.")
    for hs, t in [(0.5, 10), (0.8, 10.4), (1.0, 12), (1.12, 11.8), (1.6, 18)]:
        a = energy_kj(hs, t)
        b = spectral_energy_per_wavelength_kj(hs, t)
        print(f"  Hs {hs:4.2f} m, T {t:5.1f} s: app {a:7.1f} kJ | Hs^2/16 form {b:7.1f} kJ | ratio {a/b:.2f} | power {power_kw_per_m(hs,t):5.2f} kW/m")

    print("\n== 2. How the number scales (computed) ==")
    print("app kJ ~ H^2 T^2 ; wave power ~ H^2 T ; open-beach breaker height ~ (H^2 T)^0.4")
    base = (0.6, 10.0)
    for hs, t in [(0.6, 10), (0.6, 14), (0.6, 18), (0.85, 10), (1.2, 10), (0.42, 14.3)]:
        print(
            f"  {hs:4.2f} m @ {t:4.1f} s: app kJ x{energy_kj(hs,t)/energy_kj(*base):4.2f}"
            f" | power x{power_kw_per_m(hs,t)/power_kw_per_m(*base):4.2f}"
            f" | breaker height {komar_gaughan_hb(hs,t):4.2f} m (x{komar_gaughan_hb(hs,t)/komar_gaughan_hb(*base):4.2f})"
        )
    print("  -> doubling the app's kJ at fixed period is a sqrt(2)=1.41x taller offshore wave and a")
    print(f"     2^0.4 = {2**0.4:.2f}x taller open-beach breaker. Kids feel height, the app shows ~height^2.5.")

    print("\n== 3. Shore fraction E_shore/E_off = min(1, Kt^2 + Kd^2) (computed, shore.py defaults) ==")
    print(f"reef guesses: crest {DEFAULT.z_crest_ft} ft, width {DEFAULT.b_m} m, cot a {DEFAULT.cot_a}, Kd {DEFAULT.kd}")
    tides = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
    print("  Hs(m) T(s) | " + " ".join(f"{t:>5d}ft" for t in tides))
    for hs, t in [(0.4, 10), (0.6, 10), (0.6, 14), (0.8, 10.4), (1.0, 12), (1.5, 14), (2.0, 15)]:
        row = []
        for tide in tides:
            _, frac = shore_fraction(hs, t, (DEFAULT.z_crest_ft - tide) * FT)
            row.append(f"{frac:7.2f}")
        print(f"  {hs:4.1f} {t:5.1f} | " + "".join(row))
    print("  Kt at high tide (9 ft) and the clamp that sets it:")
    for hs in [0.3, 0.4, 0.6, 0.8, 1.0, 1.5, 2.0]:
        r = DEFAULT.b_m / hs
        kt = transmission(hs, 11, (DEFAULT.z_crest_ft - 9) * FT)
        cap = 0.80 if r <= 8 else 0.93 - 0.006 * r
        depth = (9 - DEFAULT.z_crest_ft) * FT
        print(f"    Hs {hs:3.1f} m: B/Hs {r:5.1f}  Kt {kt:.3f}  formula cap {cap:.3f}  water over crest {depth:.2f} m  Hs/depth {hs/depth:.2f}")
    print("  -> for waves up to ~1 m, Kt at high tide is just the published upper limit 0.93-0.006*B/Hs: SMALLER waves get a LOWER")
    print("     ceiling (0.4 m: 0.48, 1.5 m: 0.81). Physically a 0.4 m wave over 2.4 m of water is untouched;")
    print("     the curve is an artefact of applying a rubble-mound-breakwater fit outside its range.")

    print("\n== 4. Depth-limited cap the model does not have (computed, gamma = 0.55 and 0.78) ==")
    print("  max wave height that can cross the crest unbroken = gamma x (tide - crest)")
    for tide in [1, 2, 3, 4, 5, 6, 7, 8, 9]:
        d = max(0.0, (tide - DEFAULT.z_crest_ft) * FT)
        print(f"    tide {tide} ft: depth over crest {d:.2f} m -> cap {0.55*d:.2f} to {0.78*d:.2f} m")


if __name__ == "__main__":
    main()
