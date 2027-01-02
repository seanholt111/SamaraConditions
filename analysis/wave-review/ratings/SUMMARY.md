# Surf-Forecast ratings vs the app's formula — summary

Written by the review lead from the helper's report; every number is in `tables.md`, `stats.json` and the CSVs here,
produced by `analyze.py` from the saved October files in `/workspace/family-wx/samara/` (read-only) and from two
Surf-Forecast pages fetched 2027-01-02T02:34Z (= 1 Jan 20:34 Costa Rica), logged in `data/fetch_log.tsv`.

Re-run (from `analysis/wave-review/`):

    python3 -I ratings/fetch_sf.py live
    python3 -I ratings/fetch_sf.py cdx
    python3 -I ratings/analyze.py /workspace/family-wx/samara /workspace/code/SamaraConditions/docs/conditions.json ratings/data

- October 11-17 2026 (53 three-hour slots): app kJ vs Surf-Forecast kJ Pearson 0.84; app kJ vs Surf-Forecast rating 0.30.
  App kJ is a median 0.605x Surf-Forecast's kJ. Day-level labels mostly agree with the ratings.
- 1-7 January 2027 (20 AM/PM/Night blocks, 5 pm 1 Jan issue): Surf-Forecast rates every slot 0-2 out of 10.
  The app calls Tue 5 Jan "big" (129.8 kJ); Surf-Forecast gives that day 1 / 0 / 1 and 62 / 47 / 100 kJ.
  App kJ vs Surf-Forecast kJ over the week: Pearson -0.84 (they rank the week in opposite order).
- December 2026: the Internet Archive holds no captures of the Playa Samara forecast pages, so there are no December ratings.
- Both sides are model output. Nobody measured the surf on any of these days.

Raw downloaded pages and copies of the input files are git-ignored (`data/`); only the fetch log is kept.
