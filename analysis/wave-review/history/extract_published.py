#!/usr/bin/env python3
"""Extract what the published conditions.json told the family, from git history.

Read-only git: only `git log`, `git show <sha>:<path>`, `git cat-file -e`.
Run from anywhere:
    python3 analysis/wave-review/history/extract_published.py
Outputs (next to this script): snapshots.csv, snapshot_days.csv,
published_hours.csv, as_seen.csv,
hours_identical_runs.csv, hours_dup_within_snapshot.csv
"""
from __future__ import annotations

import hashlib
import json
import subprocess
from datetime import date, datetime
from pathlib import Path

import numpy as np
import pandas as pd

OUT = Path(__file__).resolve().parent
REPO = OUT.parents[2]
PATHS = ["docs/conditions.json", "site/conditions.json"]


def git(*args: str) -> str:
    return subprocess.run(["git", "-C", str(REPO), *args], check=True,
                          capture_output=True, text=True).stdout


def commits():
    out = git("log", "--reverse", "--format=%H %aI", "--", *PATHS)
    for line in out.splitlines():
        sha, t = line.split()
        yield sha, t


def changed_paths(sha: str) -> list[str]:
    out = git("show", "--format=", "--name-only", sha, "--", *PATHS)
    return [p for p in out.split() if p]


def hour_of(t: str) -> int:
    return datetime.fromisoformat(t).hour


def stats(vals):
    a = np.asarray([v for v in vals if v is not None], dtype=float)
    if a.size == 0:
        return dict(mean=np.nan, median=np.nan, min=np.nan, max=np.nan)
    return dict(mean=a.mean(), median=np.median(a), min=a.min(), max=a.max())


def calm_minutes(wins) -> float:
    tot = 0.0
    for w in wins or []:
        tot += (datetime.fromisoformat(w["end"]) - datetime.fromisoformat(w["start"])).total_seconds() / 60
    return tot


def main():
    snaps, days, hours_rows = [], [], []
    for sha, ctime in commits():
        for path in changed_paths(sha):
            try:
                git("cat-file", "-e", f"{sha}:{path}")
            except subprocess.CalledProcessError:
                snaps.append(dict(sha=sha, path=path, commit_time=ctime, status="deleted"))
                continue
            raw = git("show", f"{sha}:{path}")
            try:
                d = json.loads(raw)
            except Exception as e:  # noqa: BLE001
                snaps.append(dict(sha=sha, path=path, commit_time=ctime, status=f"parse_error:{e}"))
                continue
            kinds = sorted({str(x.get("data_kind")) for x in d.get("days", [])} | ({str(d["data_kind"])} if d.get("data_kind") else set()))
            live = kinds == ["forecast"]
            wk, fm = d.get("week", {}), d.get("feeds", {}).get("marine", {})
            gen = d.get("generated_at")
            gdate = datetime.fromisoformat(gen).date() if gen else None
            snaps.append(dict(
                sha=sha, path=path, commit_time=ctime, status="live" if live else "fixture",
                data_kinds="|".join(kinds), schema_version=d.get("schema_version"),
                generated_at=gen, gen_local_date=gdate, n_days=len(d.get("days", [])),
                week_start=wk.get("start"), week_end=wk.get("end"),
                q1=wk.get("energy_q1_kj"), median=wk.get("energy_median_kj"), q3=wk.get("energy_q3_kj"),
                energy_n=wk.get("energy_n"), calm_threshold_kj=wk.get("calm_threshold_kj"),
                hs_median_m=wk.get("hs_median_m"), period_median_s=wk.get("period_median_s"),
                kt_at_3ft=wk.get("kt_at_3ft"), marine_ok=fm.get("ok"), marine_as_of=fm.get("as_of"),
                feeds_not_ok="|".join(k for k, v in d.get("feeds", {}).items() if not v.get("ok")),
                imn_as_of=d.get("feeds", {}).get("imn", {}).get("as_of"),
                commit_local=pd.Timestamp(ctime).tz_convert("America/Costa_Rica").isoformat(),
                top_keys="|".join(d.keys()),
            ))
            if not live:
                continue
            for day in d["days"]:
                H = day.get("hours", [])
                h617 = [h for h in H if 6 <= hour_of(h["time"]) <= 17]
                dd = date.fromisoformat(day["date"])
                row = dict(sha=sha, generated_at=gen, gen_local_date=gdate, date=day["date"],
                           lead_days=(dd - gdate).days, wave_word=day.get("wave_word"),
                           energy_median_kj=day.get("energy_median_kj"), n_hours=len(H),
                           n_sea=len(day.get("sea", [])))
                for key, short in [("swell_m", "swell"), ("swell_period_s", "period"),
                                   ("energy_offshore_kj", "eoff")]:
                    for k, v in stats([h.get(key) for h in h617]).items():
                        row[f"{short}_{k}_0617"] = v
                sh = stats([h.get("energy_shore_kj") for h in h617])
                row["eshore_max_0617"], row["eshore_median_0617"] = sh["max"], sh["median"]
                row["shore_off_ratio_0617"] = (sh["median"] / row["eoff_median_0617"]
                                               if row["eoff_median_0617"] else np.nan)
                row["calm_minutes"] = calm_minutes(day.get("calm_windows"))
                row["n_calm_windows"] = len(day.get("calm_windows") or [])
                row["hours_hash"] = hashlib.sha1(json.dumps(
                    [(h.get("swell_m"), h.get("swell_period_s"), h.get("energy_offshore_kj"),
                      h.get("energy_shore_kj")) for h in H]).encode()).hexdigest()[:12]
                days.append(row)
                for h in H:
                    hours_rows.append(dict(sha=sha, generated_at=gen, date=day["date"],
                                           hour=hour_of(h["time"]), swell_m=h.get("swell_m"),
                                           swell_period_s=h.get("swell_period_s"),
                                           energy_offshore_kj=h.get("energy_offshore_kj"),
                                           energy_shore_kj=h.get("energy_shore_kj")))

    S = pd.DataFrame(snaps)
    S.to_csv(OUT / "snapshots.csv", index=False)
    D = pd.DataFrame(days)
    D.to_csv(OUT / "snapshot_days.csv", index=False)
    Hall = pd.DataFrame(hours_rows)

    live = S[S.status == "live"].copy()
    live["gen_dt"] = pd.to_datetime(live.generated_at.map(lambda s: datetime.fromisoformat(s).replace(tzinfo=None)))
    live = live.sort_values("gen_dt")
    first, last = live.gen_local_date.min(), live.gen_local_date.max()

    # morning-of snapshot per date
    morning = {}
    for dte in pd.date_range(first, last, freq="D").date:
        same = live[live.gen_local_date == dte]
        if len(same):
            morning[dte] = (same.iloc[0].sha, same.iloc[0].generated_at, False)
        else:
            prev = live[live.gen_local_date < dte]
            morning[dte] = (prev.iloc[-1].sha, prev.iloc[-1].generated_at, True)

    ph = []
    for dte, (sha, gen, stale) in morning.items():
        sub = Hall[(Hall.sha == sha) & (Hall.date == dte.isoformat())]
        for _, r in sub.iterrows():
            ph.append(dict(date=r.date, hour=r.hour, swell_m=r.swell_m, swell_period_s=r.swell_period_s,
                           energy_offshore_kj=r.energy_offshore_kj, energy_shore_kj=r.energy_shore_kj,
                           source_sha=sha, generated_at=gen, stale_no_same_day_snapshot=stale,
                           lead_days_of_source=(dte - datetime.fromisoformat(gen).date()).days))
    pd.DataFrame(ph).to_csv(OUT / "published_hours.csv", index=False)

    # what was actually live (by commit time) at 07:00 local on each date
    live["commit_dt"] = pd.to_datetime(live.commit_local.str[:19])
    at7 = {}
    for dte in morning:
        cut = pd.Timestamp(dte) + pd.Timedelta(hours=7)
        prev = live[live.commit_dt <= cut].sort_values("commit_dt")
        if len(prev):
            at7[dte] = (prev.iloc[-1].sha, prev.iloc[-1].generated_at)

    # as_seen: per date
    wk = live.set_index("sha")
    rows = []
    for dte, (sha, gen, stale) in morning.items():
        ds = dte.isoformat()
        r0 = D[(D.sha == sha) & (D.date == ds)]
        rec = dict(date=ds, source_sha=sha, generated_at=gen, stale=stale)
        if len(r0):
            r0 = r0.iloc[0]
            rec.update(wave_word=r0.wave_word, energy_median_kj=r0.energy_median_kj,
                       q1=wk.loc[sha, "q1"], week_median=wk.loc[sha, "median"], q3=wk.loc[sha, "q3"],
                       calm_threshold_kj=wk.loc[sha, "calm_threshold_kj"],
                       swell_median_0617=r0.swell_median_0617, period_median_0617=r0.period_median_0617,
                       eoff_median_0617=r0.eoff_median_0617, eshore_median_0617=r0.eshore_median_0617,
                       shore_off_ratio_0617=r0.shore_off_ratio_0617, calm_minutes=r0.calm_minutes)
        if dte in at7:
            s7, g7 = at7[dte]
            x = D[(D.sha == s7) & (D.date == ds)]
            rec.update(sha_live_0700=s7, gen_live_0700=g7,
                       word_live_0700=x.iloc[0].wave_word if len(x) else None,
                       energy_live_0700=x.iloc[0].energy_median_kj if len(x) else None)
        # label as seen k days ahead: morning-of snapshot of date-k
        for k in range(1, 7):
            prev = pd.Timestamp(dte).date() - pd.Timedelta(days=k)
            lab = None
            if prev in morning:
                ps = morning[prev][0]
                x = D[(D.sha == ps) & (D.date == ds)]
                if len(x):
                    lab = x.iloc[0].wave_word
                    rec[f"energy_lead{k}"] = x.iloc[0].energy_median_kj
            rec[f"word_lead{k}"] = lab
        allw = D[D.date == ds].wave_word
        rec["n_snapshots_incl"] = len(allw)
        rec["n_distinct_words"] = allw.nunique()
        rec["words_seen"] = "|".join(f"{w}:{c}" for w, c in allw.value_counts().items())
        rows.append(rec)
    pd.DataFrame(rows).to_csv(OUT / "as_seen.csv", index=False)

    # copied-hours checks
    # (a) runs of identical hours[] values for the same date across snapshots with distinct generated_at
    D2 = D.drop_duplicates(["generated_at", "date"]).sort_values(["date", "generated_at"]).copy()
    D2["gen_dt"] = pd.to_datetime(D2.generated_at.str[:19])
    D2["run"] = (D2.hours_hash != D2.groupby("date").hours_hash.shift()).cumsum()
    runs = D2.groupby(["date", "run"]).agg(hours_hash=("hours_hash", "first"), n=("sha", "size"),
                                            first_gen=("generated_at", "first"), last_gen=("generated_at", "last"),
                                            span_h=("gen_dt", lambda x: (x.max() - x.min()).total_seconds() / 3600),
                                            min_lead=("lead_days", "min"), max_lead=("lead_days", "max")).reset_index()
    runs.drop(columns="run").to_csv(OUT / "hours_identical_runs.csv", index=False)
    # (b) two different dates with identical hours[] inside the same snapshot
    dup = D[D.duplicated(["sha", "hours_hash"], keep=False)]
    dup[["sha", "generated_at", "date", "hours_hash"]].to_csv(OUT / "hours_dup_within_snapshot.csv", index=False)
    cp = runs
    print(f"snapshots={len(S)} live={len(live)} days_rows={len(D)} published_hours={len(ph)} "
          f"as_seen={len(rows)} identical_runs={len(cp)} max_run_span_h={cp.span_h.max():.1f} dup_within_snapshot={len(dup)}")


if __name__ == "__main__":
    main()
