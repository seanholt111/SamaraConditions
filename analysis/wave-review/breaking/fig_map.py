"""Figure 1: map of the six pins with their open swell windows, one panel per bay.

  .venv/bin/python -I breaking/fig_map.py pins/coast_for_plot.json breaking/pins_input.json <out.png>
"""
import json
import math
import sys

from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import figstyle as fs  # noqa: E402

plt = fs.apply()
from matplotlib.patches import Polygon, Wedge  # noqa: E402

coast = json.load(open(sys.argv[1]))
pins = json.load(open(sys.argv[2]))["pins"]
LAT0, LON0 = 9.87, -85.52
MX = 111320.0 * math.cos(math.radians(LAT0))
MY = 110574.0
FT = 0.3048


def xy(line):
    a = np.asarray(line, float)
    return np.c_[(a[:, 1] - LON0) * MX, (a[:, 0] - LAT0) * MY]


def compass(deg):
    names = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
    return names[int((deg % 360) / 22.5 + 0.5) % 16]


def chain(lines):
    """Join coastline pieces end to end where their ends touch (within 30 m)."""
    segs = [xy(l["line"]) for l in lines]
    out = segs.pop(0)
    changed = True
    while segs and changed:
        changed = False
        for i, s in enumerate(segs):
            for cand, where in ((s, "tail"), (s[::-1], "tail"), (s, "head"), (s[::-1], "head")):
                if where == "tail" and np.hypot(*(out[-1] - cand[0])) < 30:
                    out = np.vstack([out, cand]); segs.pop(i); changed = True; break
                if where == "head" and np.hypot(*(out[0] - cand[-1])) < 30:
                    out = np.vstack([cand, out]); segs.pop(i); changed = True; break
            if changed:
                break
    return out, segs


COL = [fs.BLUE, fs.ORANGE, fs.AQUA]
LABEL_AT = {  # label anchor offsets (m) and alignment, chosen by looking at the render
    "samara_north": (-140, 130, "right"), "samara_town": (60, 170, "left"), "samara_south": (640, 330, "right"),
    "carrillo_west": (-120, 150, "right"), "carrillo_middle": (0, 190, "center"), "carrillo_east": (380, 260, "right"),
}
fig, axes = plt.subplots(1, 2, figsize=(15, 6.3), gridspec_kw={"width_ratios": [1.44, 1.51]})
for ax, bay, title in zip(axes, ["samara", "carrillo"], ["Playa Sámara", "Playa Carrillo"]):
    c = coast[bay]
    box = coast["boxes"][bay]
    x0, x1 = (box["lon"][0] - LON0) * MX, (box["lon"][1] - LON0) * MX
    y0, y1 = (box["lat"][0] - LAT0) * MY, (box["lat"][1] - LAT0) * MY
    ax.set_facecolor("#eef4fb")
    main, rest = chain(c["coastline"])
    # land lies north of the coast in both boxes: close the polygon along the top edge
    west_first = main if main[0, 0] < main[-1, 0] else main[::-1]
    poly = np.vstack([[west_first[0, 0] - 5000, y1 + 5000], west_first, [west_first[-1, 0] + 5000, y1 + 5000]])
    ax.add_patch(Polygon(poly, closed=True, fc="#e4e1d8", ec="none", zorder=1))
    ax.plot(main[:, 0], main[:, 1], color=fs.INK2, lw=0.9, zorder=3)
    for s in rest:
        ax.plot(s[:, 0], s[:, 1], color=fs.INK2, lw=0.9, zorder=3)
    for isl in c["islands"]:
        p = xy(isl["line"])
        ax.add_patch(Polygon(p, closed=True, fc="#e4e1d8", ec=fs.INK2, lw=0.9, zorder=3))
    for b in c["beaches"]:
        p = xy(b["line"])
        ax.add_patch(Polygon(p, closed=True, fc=fs.SAND, ec="none", zorder=2))
    for s in c["streams"]:
        p = xy(s["line"])
        ax.plot(p[:, 0], p[:, 1], color="#84b9f3", lw=0.8, zorder=2)
    reef_label_done = False
    reefs = [xy(r["line"]) for r in c["reef_estimated"]] + [xy(r) for r in c.get("reef_loop_469791216", [])]
    for p in reefs:
        ax.plot(p[:, 0], p[:, 1], color="#8a6d3b", lw=3.2, alpha=0.75, solid_capstyle="round", zorder=4,
                label=None if reef_label_done else "reef / rock line (estimated from one image)")
        reef_label_done = True
    bay_pins = [p for p in pins if p["beach"] == bay]
    for p, col in zip(bay_pins, COL):
        px = (p["lon"] - LON0) * MX
        py = (p["lat"] - LAT0) * MY
        R = 1150 if bay == "samara" else 900
        for lo, hi in p["sectors_land"]:
            if hi - lo < 3:
                continue
            # matplotlib wedge angles: counter-clockwise from +x; compass bearing b -> 90 - b
            ax.add_patch(Wedge((px, py), R, 90 - (hi + 0.5), 90 - (lo - 0.5), fc=col, alpha=0.20, ec="none", zorder=5))
        for lo, hi in p["sectors_clear"]:
            if hi - lo < 3:
                continue
            ax.add_patch(Wedge((px, py), R, 90 - (hi + 0.5), 90 - (lo - 0.5), width=R * 0.07, fc=col, alpha=0.95,
                               ec="none", zorder=6))
        n = math.radians(p["shore_normal_deg"])
        ax.annotate("", xy=(px + 330 * math.sin(n), py + 330 * math.cos(n)), xytext=(px, py),
                    arrowprops=dict(arrowstyle="-|>", color=fs.INK, lw=1.6, shrinkA=0, shrinkB=0), zorder=8)
        ax.plot([px], [py], "o", ms=9, color=col, mec=fs.SURFACE, mew=2, zorder=9)
        dx, dy, ha = LABEL_AT[p["key"]]
        land = ", ".join(f"{a}–{b}°" for a, b in p["sectors_land"] if b - a >= 3)
        txt = (f"{p['name']}\nfaces {p['shore_normal_deg']:.0f}° ({compass(p['shore_normal_deg'])})\n"
               f"open to swell from {land}")
        txt = txt.replace("(the owner's pin)", "– the owner's pin")
        ax.annotate(txt, xy=(px, py), xytext=(px + dx, py + dy), ha=ha, va="bottom", fontsize=8.6, color=fs.INK,
                    zorder=10, bbox=dict(boxstyle="round,pad=0.3", fc=fs.SURFACE, ec="none", alpha=0.88),
                    arrowprops=dict(arrowstyle="-", color=fs.INK2, lw=0.6, shrinkA=0, shrinkB=5))
    # scale bar: 1,000 ft
    sx, sy = x0 + 0.05 * (x1 - x0), y0 + 0.06 * (y1 - y0)
    ax.plot([sx, sx + 1000 * FT], [sy, sy], color=fs.INK, lw=2.5, solid_capstyle="butt", zorder=10)
    ax.text(sx + 500 * FT, sy + 45, "1,000 ft (305 m)", ha="center", va="bottom", fontsize=8.5, color=fs.INK)
    # north arrow
    nx, ny = sx + 1000 * FT + 0.05 * (x1 - x0), sy - 20
    ax.annotate("N", xy=(nx, ny + 330), xytext=(nx, ny), ha="center", va="center", fontsize=9, color=fs.INK,
                arrowprops=dict(arrowstyle="-|>", color=fs.INK, lw=1.2), zorder=10)
    ax.set_xlim(x0, x1)
    ax.set_ylim(y0, y1)
    ax.set_aspect("equal")
    ax.set_xticks([]); ax.set_yticks([])
    ax.grid(False)
    for sp in ax.spines.values():
        sp.set_visible(True); sp.set_color(fs.AXIS)
    ax.set_title(title)
    if bay == "samara":
        ax.legend(loc="lower left", bbox_to_anchor=(0.0, 0.16), fontsize=8.5, frameon=True, facecolor=fs.SURFACE,
                  edgecolor="none", framealpha=0.9)
fig.suptitle("Six beach pins and the directions each one is open to ocean swell", x=0.012, ha="left",
             fontsize=14, fontweight="bold", color=fs.INK)
fig.text(0.012, 0.915, "Black arrow = the way the beach faces.  Pale wedge = bearings with no land in the way "
         "(straight lines, 20 km).  Solid rim = the part of the wedge that also misses the reef/rock lines.  The two maps are at different scales.",
         fontsize=9.5, color=fs.INK2)
fig.text(0.012, 0.012, "Coastline, beaches, streams: © OpenStreetMap contributors (ODbL). The OSM coastline lies close to the low-tide "
         "line (15–95 m seaward of the waterline in the one undated image). Reef lines drawn by eye.",
         fontsize=8, color=fs.INK2)
fig.subplots_adjust(left=0.012, right=0.988, top=0.85, bottom=0.05, wspace=0.03)
fig.savefig(sys.argv[3], dpi=170)
print("wrote", sys.argv[3])
