"""Tide height from the app's bundled Puntarenas hi/lo table, with the same
cosine rule the pipeline uses (pipeline/src/samara/tides.py: height_at)."""
from __future__ import annotations

import json

import numpy as np
import pandas as pd

FT = 0.3048


class TideTable:
    def __init__(self, path):
        raw = json.load(open(path))
        self.meta = {k: raw[k] for k in raw if k != "hilo"}
        rows = raw["hilo"]
        self.t = pd.to_datetime([r["t"] for r in rows]).values.astype("datetime64[s]")
        self.ft = np.array([r["ft"] for r in rows], float)
        self.kind = np.array([r["type"] for r in rows])

    def height_ft(self, when):
        """when: array-like of local (America/Costa_Rica) naive datetimes."""
        w = pd.to_datetime(np.atleast_1d(when)).values.astype("datetime64[s]")
        i = np.searchsorted(self.t, w, side="right") - 1
        ok = (i >= 0) & (i < len(self.t) - 1)
        i = np.clip(i, 0, len(self.t) - 2)
        span = (self.t[i + 1] - self.t[i]).astype(float)
        p = (w - self.t[i]).astype(float) / span
        h = self.ft[i] + (self.ft[i + 1] - self.ft[i]) * (1 - np.cos(np.pi * p)) / 2
        return np.where(ok, h, np.nan)

    def height_m(self, when):
        return self.height_ft(when) * FT
