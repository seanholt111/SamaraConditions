"""Cached, sequential HTTP fetcher for the depth-source survey.
Usage: python -I fetch.py <name> <url> [--post-json FILE]
Saves body to depth/data/<name>, and appends a line to depth/data/fetch_log.tsv
(UTC time, name, HTTP status, bytes, url). Re-running with an existing file is a no-op (cache)."""
import sys, os, time, datetime, requests

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, 'data')
UA = {'User-Agent': 'wave-review/1.0'}


def get(name, url, force=False, timeout=90, **kw):
    path = os.path.join(DATA, name)
    if os.path.exists(path) and not force:
        return path, 'cached'
    os.makedirs(os.path.dirname(path), exist_ok=True)
    for attempt in range(3):  # retry only transient failures (5xx / network)
        try:
            r = requests.get(url, headers=UA, timeout=timeout, allow_redirects=True, **kw)
            status, body = r.status_code, r.content
        except Exception as e:  # network failure is a result, record it
            status, body = 'ERR ' + type(e).__name__, str(e).encode()
        with open(os.path.join(DATA, 'fetch_log.tsv'), 'a') as f:
            f.write(f"{datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None).isoformat(timespec='seconds')}Z\t{name}\t{status}\t{len(body)}\t{url}\n")
        if not (isinstance(status, str) or status >= 500): break
        time.sleep(5 * (attempt + 1))
    if status != 200:  # keep failures out of the cache path so a re-run retries them
        path = path + '.err'
    with open(path, 'wb') as f:
        f.write(body)
    time.sleep(0.5)
    return path, status


if __name__ == '__main__':
    p, s = get(sys.argv[1], sys.argv[2], force='--force' in sys.argv)
    print(s, p, os.path.getsize(p))
