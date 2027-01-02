"""Download IHO DCDB crowdsourced-bathymetry (CSB) point files from the NOAA open-data bucket
for every CSB line in the NCEI index that passes within 2 km of either bay box.
Key pattern (verified by bucket listing): csb/csv/YYYY/MM/DD/<NAME minus .tar.gz>_pointData.csv
Run from depth/: ../.venv/bin/python -I csb_fetch.py   (needs out/ncei_features.csv from ncei_near.py)"""
import csv, os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
from fetch import get
S3 = 'https://noaa-dcdb-bathymetry-pds.s3.amazonaws.com/csb/csv/{y}/{m}/{d}/{stem}_pointData.csv'
for r in csv.DictReader(open(os.path.join(HERE, 'out', 'ncei_features.csv'))):
    if r['kind'] != 'CSB line': continue
    if min(float(r['samara_min_dist_m']), float(r['carrillo_min_dist_m'])) > 2000: continue
    stem = r['id'].replace('.tar.gz', ''); y, m, d = stem[:4], stem[4:6], stem[6:8]
    p, s = get(f'csb/{stem}_pointData.csv', S3.format(y=y, m=m, d=d, stem=stem))
    print(r['platform'], stem[:22], s, os.path.getsize(p))
