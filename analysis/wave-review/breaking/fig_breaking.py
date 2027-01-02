"""Figures 2 and 3, one small panel per pin.

  fig 2  cross-shore beach profile with the three tide levels and where the
         example waves break;
  fig 3  break distance against tide height for the two example days, with the
         10-90% range.

  .venv/bin/python -I breaking/fig_breaking.py <repo root> breaking/pins_input.json <out dir>
"""
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent))
import figstyle as fs  # noqa: E402
import model  # noqa: E402
from tide import TideTable  # noqa: E402

plt = fs.apply()
FT = 0.3048
R = model.PARAMS["tide_scale"][1]
root = Path(sys.argv[1]).resolve()
pins = json.load(open(sys.argv[2]))["pins"]
out = Path(sys.argv[3])
out.mkdir(parents=True, exist_ok=True)
ex = json.load(open(Path(sys.argv[2]).resolve().parent / "out" / "examples.json"))
EXAMPLES, TIDES_FT = ex["examples"], ex["tides_ft"]
SERIES = [("december", "Typical December day", fs.BLUE), ("south_swell", "Typical April–June south swell", fs.ORANGE)]


def frame_for(example, n):
    d = {k: [v] * n for k, v in example.items() if k not in ("label", "basis")}
    d.update({"wind_wave_height": [0.0] * n, "wind_wave_period": [0.0] * n, "wind_wave_direction": [0.0] * n})
    return pd.DataFrame(d)


def panel_grid(title, subtitle, sharey=True):
    fig, axes = plt.subplots(2, 3, figsize=(15, 8.6), sharex=True, sharey=sharey)
    fig.suptitle(title, x=0.045, ha="left", fontsize=14, fontweight="bold", color=fs.INK)
    fig.text(0.045, 0.93, subtitle, fontsize=9.5, color=fs.INK2, va="top", linespacing=1.4)
    return fig, axes


# ---------------- figure 3: break distance vs tide
tide_ft = np.linspace(-1.0, 10.0, 56)
fig, axes = panel_grid(
    "How far from the waterline the waves break, against tide height",
    "Line = typical wave of the day (central estimate).  Band = 10–90% range from the stated uncertainties.\n"
    "Tide in feet as the app's tide table shows it (Puntarenas predictions).  "
    "Under about 50 ft a pitching wave lands on or near wet sand: shore dump.")
rows = []
for ax, pin in zip(axes.ravel(), pins):
    ymax = 0
    for key, label, col in SERIES:
        res = model.run_pin(pin, frame_for(EXAMPLES[key], len(tide_ft)), tide_ft * FT)
        d = res["central"]["dist_m"] / FT
        lo = res["pct"]["dist_m_p10"] / FT
        hi = res["pct"]["dist_m_p90"] / FT
        ax.fill_between(tide_ft, lo, hi, color=col, alpha=0.10, lw=0)
        ax.plot(tide_ft, d, color=col, label=label)
        ymax = max(ymax, np.nanmax(hi))
        for t, a, b, c in zip(tide_ft, d, lo, hi):
            rows.append({"pin": pin["key"], "example": key, "tide_ft": round(float(t), 2), "dist_ft": round(float(a), 0),
                         "dist_ft_p10": round(float(b), 0), "dist_ft_p90": round(float(c), 0)})
    ax.axhline(50, color=fs.AXIS, lw=1.0, zorder=1)
    ax.text(-0.9, 52, "50 ft", ha="left", va="bottom", fontsize=8, color=fs.INK2)
    ax.set_title(pin["name"])
    ax.set_xlim(-1, 10)
for ax in axes[1]:
    ax.set_xlabel("Tide height (ft)")
for ax in axes[:, 0]:
    ax.set_ylabel("Break distance from waterline (ft)")
axes[0, 0].set_ylim(0, None)
h, l = axes[0, 0].get_legend_handles_labels()
fig.legend(h, l, loc="upper right", bbox_to_anchor=(0.985, 0.985), ncol=1)
fig.text(0.045, 0.012, "Median low tide %.1f ft, median high tide %.1f ft in the bundled table (Dec 2026–Jun 2027).  "
         "Model estimate, not a measurement; see the report for assumptions." % (TIDES_FT["low"], TIDES_FT["high"]),
         fontsize=8, color=fs.INK2)
fig.subplots_adjust(left=0.045, right=0.985, top=0.82, bottom=0.085, wspace=0.08, hspace=0.22)
fig.savefig(out / "break-distance-vs-tide.png", dpi=170)
pd.DataFrame(rows).to_csv(Path(sys.argv[2]).resolve().parent / "out" / "break_distance_vs_tide.csv", index=False)
plt.close(fig)

# one chart per pin as well (the report wants a chart per pin)
for pin in pins:
    fig, ax = plt.subplots(figsize=(7.2, 4.6))
    ends = []
    for key, label, col in SERIES:
        res = model.run_pin(pin, frame_for(EXAMPLES[key], len(tide_ft)), tide_ft * FT)
        d = res["central"]["dist_m"] / FT
        ax.fill_between(tide_ft, res["pct"]["dist_m_p10"] / FT, res["pct"]["dist_m_p90"] / FT, color=col, alpha=0.10, lw=0)
        ax.plot(tide_ft, d, color=col, label=label)
    ax.axhline(50, color=fs.AXIS, lw=1.0, zorder=1)
    ax.text(9.95, 54, "under 50 ft: shore dump", ha="right", va="bottom", fontsize=8, color=fs.INK2)
    for nm in ("low", "high"):
        ax.axvline(TIDES_FT[nm], color=fs.GRID, lw=1.0, zorder=0)
        ax.text(TIDES_FT[nm], ax.get_ylim()[1], f" median {nm} tide " , ha="left" if nm == "low" else "right",
                va="top", fontsize=8, color=fs.INK2)
    ax.set_xlim(-1, 10)
    ax.set_ylim(0, None)
    ax.set_xlabel("Tide height (ft above the tide table's zero)")
    ax.set_ylabel("Break distance from waterline (ft)")
    ax.set_title(f"{pin['name']}: where the waves break, by tide")
    ax.legend(loc="upper right", bbox_to_anchor=(1.0, 0.93))
    fig.tight_layout()
    fig.savefig(out / f"break-distance-vs-tide-{pin['key'].replace('_', '-')}.png", dpi=170)
    plt.close(fig)

# ---------------- figure 2: cross-shore profile per pin
XMAX = 700
fig, axes = panel_grid(
    "Beach cross-sections at the six pins, with where the example waves break",
    "Sand surface from the high-tide line out to sea.  Solid = stretch measured from satellite waterlines; "
    "dashed = extrapolated above and below it.\n"
    "Dots = where the typical wave breaks at low, mid and high tide.  Heights are real feet (the tide here is about "
    "0.78 of the table reading)\nand are stretched about 15 times relative to distances.")
def draw_profile(ax, pin):
    prof = model.profile_from(pin["profile"], R)
    z = np.linspace(-3.0, 3.2, 500)            # real metres above the local tide zero
    x0 = float(prof.x_of_z(TIDES_FT["high"] * FT * R))
    x = (prof.x_of_z(z) - x0) / FT
    zf = z / FT
    ax.fill_between(x, zf, -12, color=fs.SAND, lw=0, zorder=1)
    meas = (z >= prof.measured_floor) & (z <= prof.measured_top)
    ax.plot(x[meas], zf[meas], color="#8a6d3b", lw=2, zorder=3)
    for part in (z < prof.measured_floor, z > prof.measured_top):
        ax.plot(x[part], zf[part], color="#8a6d3b", lw=1.6, ls=(0, (4, 3)), zorder=3)
    for nm in ("low", "mid", "high"):
        t = TIDES_FT[nm] * R
        xw = (float(prof.x_of_z(t * FT)) - x0) / FT
        ax.plot([xw, XMAX], [t, t], color="#84b9f3", lw=1.0, zorder=2)
        ax.text(0.985, t + 0.12, f"{nm} tide (table {TIDES_FT[nm]:.1f} ft)", transform=ax.get_yaxis_transform(),
                ha="right", va="bottom", fontsize=8, color=fs.INK2)
    for key, label, col in SERIES:
        tl = np.array([TIDES_FT[n] for n in ("low", "mid", "high")])
        res = model.run_pin(pin, frame_for(EXAMPLES[key], 3), tl * FT, n_draws=2)
        c = res["central"]
        xb = (prof.x_of_z(tl * FT * R - c["depth_b_m"]) - x0) / FT
        ok = np.isfinite(xb)
        ax.plot(xb[ok], (tl * R)[ok], "o", ms=8, color=col, mec=fs.SURFACE, mew=1.6, zorder=6, label=label)
        for xx, tt_, dd in zip(xb[ok], (tl * R)[ok], (c["depth_b_m"] / FT)[ok]):
            ax.plot([xx, xx], [tt_, tt_ - dd], color=col, lw=1.2, zorder=5)
    ax.set_title(pin["name"])
    ax.set_ylim(-7, 9)


for ax, pin in zip(axes.ravel(), pins):
    draw_profile(ax, pin)
for ax in axes[1]:
    ax.set_xlabel("Distance seaward of the median high-tide line (ft)")
for ax in axes[:, 0]:
    ax.set_ylabel("Real height (ft above local low-water zero)")
axes[0, 0].set_xlim(-60, XMAX)
h, l = axes[0, 0].get_legend_handles_labels()
fig.legend(h, l, loc="upper right", bbox_to_anchor=(0.985, 0.985), ncol=1, title="Break point of the typical wave",
           title_fontsize=9)
fig.text(0.045, 0.012, "Vertical tick under each dot = water depth where that wave breaks.  Each profile is one straight "
         "slope fitted to waterline positions; real beaches have bars and troughs this cannot show.",
         fontsize=8, color=fs.INK2)
fig.subplots_adjust(left=0.045, right=0.985, top=0.82, bottom=0.085, wspace=0.08, hspace=0.22)
fig.savefig(out / "beach-profiles.png", dpi=170)
plt.close(fig)
for pin in pins:
    fig, ax = plt.subplots(figsize=(7.6, 4.8))
    draw_profile(ax, pin)
    ax.set_xlim(-60, XMAX)
    ax.set_title(f"{pin['name']}: beach cross-section and break points")
    ax.set_xlabel("Distance seaward of the median high-tide line (ft)")
    ax.set_ylabel("Real height (ft above local low-water zero)")
    ax.legend(loc="lower left", title="Where the typical wave breaks", title_fontsize=8.5)
    fig.text(0.012, 0.012, "Solid = measured from satellite waterlines; dashed = extrapolated. Heights stretched ~15x.",
             fontsize=7.5, color=fs.INK2)
    fig.tight_layout(rect=(0, 0.03, 1, 1))
    fig.savefig(out / f"beach-profile-{pin['key'].replace('_', '-')}.png", dpi=170)
    plt.close(fig)
print("wrote figures to", out)
