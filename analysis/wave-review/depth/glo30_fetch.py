"""Copernicus GLO-30 DEM (AWS open data, no auth) - windowed read of tile N09 W086, clipped to the wide box.
Run from depth/: ../.venv/bin/python -I glo30_fetch.py  -> data/glo30/glo30_box.tif
Heights are EGM2008 geoid heights (Copernicus DEM product spec); sea surface is flattened to ~0 by the water mask editing."""
import os, rasterio
from rasterio.windows import from_bounds
HERE = os.path.dirname(os.path.abspath(__file__))
URL = ('https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N09_00_W086_00_DEM/'
       'Copernicus_DSM_COG_10_N09_00_W086_00_DEM.tif')
out = os.path.join(HERE, 'data', 'glo30', 'glo30_box.tif'); os.makedirs(os.path.dirname(out), exist_ok=True)
with rasterio.Env(GDAL_HTTP_USERAGENT='wave-review/1.0', GDAL_DISABLE_READDIR_ON_OPEN='EMPTY_DIR'):
    with rasterio.open('/vsicurl/' + URL) as src:
        w = from_bounds(-85.58, 9.82, -85.45, 9.90, src.transform).round_offsets().round_lengths()
        a = src.read(1, window=w); prof = src.profile.copy()
        prof.update(width=a.shape[1], height=a.shape[0], transform=src.window_transform(w), driver='GTiff',
                    tiled=False, compress='deflate', blockxsize=None, blockysize=None)
        prof.pop('blockxsize'); prof.pop('blockysize')
        print(src.crs, src.res, 'tags', {k: v for k, v in src.tags().items()})
with rasterio.open(out, 'w', **prof) as dst:
    dst.write(a, 1)
print(out, a.shape, float(a.min()), float(a.max()))
