"""Q5: idealised linear-wave shoaling / breaking / refraction numbers (COMPUTED, IDEALISED).
Usage: python3 -I shoal.py [cell_depth_m ...]     (default depths 14 17 34 = GEBCO2020 / SRTM15+ / GMRT at 9.8333,-85.5)

Formulas (linear Airy theory, g = 9.81 m/s2):
  L0 = g T^2 / (2 pi)                       deep-water wavelength;  C0 = L0/T;  Cg0 = C0/2
  dispersion  omega^2 = g k tanh(k h)       solved by Newton for k;  L = 2 pi / k;  C = omega/k
  n = 1/2 (1 + 2kh / sinh 2kh);  Cg = n C
  regime: deep if h/L0 > 0.5, shallow if h/L0 < 0.05, else intermediate
  shoaling (energy flux conservation, no loss): H(h) = H_cell * sqrt(Cg_cell / Cg(h))
  breaking: march h downward until H(h) >= 0.78 h  ->  h_b, H_b = 0.78 h_b,  Ks_b = H_b / H_cell
  equivalent deep-water height: H0 = H_cell * sqrt(Cg_cell / Cg0)  (i.e. un-shoal the cell height to deep water)
  Komar & Gaughan (1972): H_b = 0.39 g^0.2 (T H0^2)^0.4
  refraction on straight parallel contours (Snell): sin(theta)/C = sin(theta0)/C0;
        Kr(h) = sqrt(cos theta0 / cos theta(h));   with refraction: H(h) = H0 * sqrt(Cg0/Cg(h)) * Kr(h), break at 0.78 h.
Idealisation: shore-normal (or parallel-contour) approach, no friction, no reef, no diffraction/sheltering, H treated
as a monochromatic height (apply to Hs only as an indicative representative height). Approach angles beyond ~80-90 deg
have no direct path to the shore."""
import sys, math
g = 9.81

def wavenumber(T, h):
    w = 2 * math.pi / T; k = w * w / g
    if h > 0:
        k = max(k, w / math.sqrt(g * h))
        for _ in range(100):
            f = g * k * math.tanh(k * h) - w * w
            df = g * math.tanh(k * h) + g * k * h / math.cosh(k * h) ** 2
            k -= f / df
    return k
def celerities(T, h):
    k = wavenumber(T, h); w = 2 * math.pi / T; C = w / k
    n = 0.5 * (1 + 2 * k * h / math.sinh(2 * k * h)) if k * h < 350 else 0.5
    return C, n * C, 2 * math.pi / k
def breaking(T, H_ref, Cg_ref, theta0=0.0):
    """march depth from 60 m to 0.05 m in 1 cm steps; H_ref defined where group speed = Cg_ref (and deep water for angle)."""
    C0 = g * T / (2 * math.pi); s0 = math.sin(math.radians(theta0))
    h = 60.0
    while h > 0.05:
        C, Cg, L = celerities(T, h)
        st = s0 * C / C0; Kr = math.sqrt(math.cos(math.radians(theta0)) / math.sqrt(1 - st * st))
        H = H_ref * math.sqrt(Cg_ref / Cg) * Kr
        if H >= 0.78 * h: return h, H, Kr
        h -= 0.01
    return float('nan'), float('nan'), float('nan')

depths = [float(a) for a in sys.argv[1:]] or [14.0, 17.0, 34.0]
periods = [8, 10, 12, 14, 16]; heights = [0.5, 0.75, 1.0, 1.5]
print('Deep-water and cell-depth properties (computed):')
print(' T_s  L0_m  Cg0_m/s |' + ' | '.join('h=%gm: h/L0 regime  L_m  Cg_m/s  Ks(cell vs deep)' % h for h in depths))
for T in periods:
    L0 = g * T * T / (2 * math.pi); Cg0 = g * T / (4 * math.pi)
    row = ' %2d  %5.0f  %5.1f   |' % (T, L0, Cg0)
    for h in depths:
        C, Cg, L = celerities(T, h); r = h / L0
        reg = 'deep' if r > 0.5 else ('shallow' if r < 0.05 else 'interm.')
        row += '  %.3f %-7s %4.0f  %5.1f  %.3f |' % (r, reg, L, Cg, math.sqrt(Cg0 / Cg))
    print(row)
for hc in depths:
    print('\nShoal-to-break from cell depth h_cell = %g m, shore-normal, no refraction/sheltering (computed, idealised):' % hc)
    print(' T_s  H_cell  H0_deep  h_b_m  H_b_m(0.78h)  Ks_b=H_b/H_cell  KomarGaughan_H_b_m')
    for T in periods:
        Cc = celerities(T, hc)[1]; Cg0 = g * T / (4 * math.pi)
        for H in heights:
            H0 = H * math.sqrt(Cc / Cg0)
            hb, Hb, _ = breaking(T, H, Cc, 0.0)
            kg = 0.39 * g ** 0.2 * (T * H0 * H0) ** 0.4
            print(' %2d   %4.2f    %4.2f    %5.2f   %5.2f         %4.2f            %5.2f' % (T, H, H0, hb, Hb, Hb / H, kg))
print('\nRefraction-only reduction, straight parallel contours, deep-water angle theta0 to shore-normal (computed, idealised).')
print('Kr evaluated at the breaking depth found with refraction included; H_b ratio = H_b(theta0)/H_b(0) for H0 = 1.0 m deep water.')
print(' T_s  theta0  theta_b  Kr_b   h_b_m  H_b_m  H_b/H_b(0)')
for T in periods:
    Cg0 = g * T / (4 * math.pi); C0 = 2 * Cg0
    hb0, Hb0, _ = breaking(T, 1.0, Cg0, 0.0)
    for th in (0, 20, 40, 60, 80):
        hb, Hb, Kr = breaking(T, 1.0, Cg0, th)
        Cb = celerities(T, hb)[0]; tb = math.degrees(math.asin(math.sin(math.radians(th)) * Cb / C0))
        print(' %2d    %2d     %5.1f   %.3f  %5.2f  %5.2f   %.2f' % (T, th, tb, Kr, hb, Hb, Hb / Hb0))
