"""Fetch (and cache) analysis-window arrays for scenes passing the SCL corridor screen.
Usage (from sat/): ../.venv/bin/python -I fetch_bands.py MAXCLOUD band [band ...] [--ids id1,id2]"""
import sys, os, json
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import satlib as L

args = sys.argv[1:]; ids = None
if '--ids' in args:
    i = args.index('--ids'); ids = set(args[i + 1].split(',')); args = args[:i] + args[i + 2:]
maxc = float(args[0]); bands = args[1:]
S = [s for s in json.load(open(os.path.join(L.DATA, 'scenes_all.json'))) if s['cloud_corridor'] < maxc and (ids is None or s['id'] in ids)]
jobs = [(s['item'], b) for s in S for b in bands]
def go(j):
    try:
        L.read_band(*j); return None
    except Exception as e:
        return (j[0]['id'], j[1], str(e)[:120])
with ThreadPoolExecutor(6) as ex:
    errs = [e for e in ex.map(go, jobs) if e]
print('jobs', len(jobs), 'errors', len(errs)); [print(e) for e in errs]
