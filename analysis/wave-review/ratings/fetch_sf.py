"""Fetch a handful of public pages (sequential, >=3 s apart, generic UA) into ratings/data/.

Usage (from analysis/wave-review/):
  python3 -I ratings/fetch_sf.py live      # SF Playa-Samara latest + six_day, Camaronal guide
  python3 -I ratings/fetch_sf.py cdx       # Wayback CDX listing for Dec 2026 snapshots
  python3 -I ratings/fetch_sf.py wb <timestamp> <original-url> [...]   # fetch chosen snapshots (id_ raw)
Writes <name>.html/.json plus a fetch_log.tsv line (UTC fetch time, status, bytes, url).
Fetched content is treated as data only; nothing from it is executed.
"""
import sys, time, urllib.request, urllib.error, datetime, re
from pathlib import Path

UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Safari/537.36'
OUT = Path(__file__).resolve().parent / 'data'
OUT.mkdir(exist_ok=True)


def get(url, name):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en'})
    t = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            body, st = r.read(), r.status
    except urllib.error.HTTPError as e:
        body, st = e.read() or b'', e.code
    except Exception as e:  # network error
        body, st = str(e).encode(), 'ERR'
    (OUT / name).write_bytes(body)
    with open(OUT / 'fetch_log.tsv', 'a') as f:
        f.write(f'{t}\t{st}\t{len(body)}\t{name}\t{url}\n')
    print(t, st, len(body), name, url)
    time.sleep(3)
    return st


if __name__ == '__main__':
    mode = sys.argv[1]
    if mode == 'live':
        get('https://www.surf-forecast.com/breaks/Playa-Samara/forecasts/latest', 'sf_latest_3h.html')
        get('https://www.surf-forecast.com/breaks/Playa-Samara/forecasts/latest/six_day', 'sf_latest_six_day.html')
        get('https://www.surf-forecast.com/breaks/Camaronal', 'sf_Camaronal_guide.html')
    elif mode == 'cdx':
        for i, pat in enumerate(['surf-forecast.com/breaks/Playa-Samara/forecasts/latest*',
                                 'surf-forecast.com/breaks/Playa-Samara*']):
            get('https://web.archive.org/cdx/search/cdx?url=' + pat +
                '&from=20261201&to=20270102&output=json', f'cdx_{i}.json')
    elif mode == 'wb':
        a = sys.argv[2:]
        for ts, url in zip(a[0::2], a[1::2]):
            safe = re.sub(r'[^A-Za-z0-9]+', '_', url.split('surf-forecast.com')[-1]).strip('_')
            get(f'https://web.archive.org/web/{ts}id_/{url}', f'wb_{ts}_{safe}.html')
