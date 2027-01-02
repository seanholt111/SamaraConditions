"""Depth along the six pin transects (sat/transects.csv origin on the OSM coastline, computed shore normal),
0-800 m seaward every 25 m, from every source that returned values; plus per-source counts in the 0-500 m band.
Run from depth/ (after csb_analyse.py, icesat2_bathy.py, icesat2_grade.py, gebco_sample.py, glo30_fetch.py):
  ../.venv/bin/python -I profiles.py  -> out/profiles_from_grids.csv, out/band_counts.csv, out/csb_vs_icesat2.csv
Values are elevations in each source's own vertical datum (negative = below):
  GMRT (max res, topo) / GMRT topo-mask: GMRT 'sea level' (MSL-type, not tidal); GLO-30: EGM2008 geoid;
  ETOPO 2022 15s surface: EGM2008; GEBCO 2026: MSL nominal; SRTM15+ (geo/data): MSL nominal;
  CSB: z_mllw_local_m (logged depth, no draft, tide 0.76 x Puntarenas); ICESat-2: z_mllw_local_m (grades A/B only).
Point sources are attached to a profile sample if a point lies within 60 m of it (median of those points)."""
import os, re, sys, csv
import numpy as np, pandas as pd, rasterio
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D


def raster_sampler(path):
    r = rasterio.open(path); a = r.read(1).astype(float)
    if r.nodata is not None: a[a == r.nodata] = np.nan
    def f(lat, lon):
        rows, cols = rasterio.transform.rowcol(r.transform, lon, lat)
        rows = np.asarray(rows); cols = np.asarray(cols); out = np.full(len(rows), np.nan)
        ok = (rows >= 0) & (rows < a.shape[0]) & (cols >= 0) & (cols < a.shape[1]); out[ok] = a[rows[ok], cols[ok]]
        return out
    return f


def etopo_sampler():
    t = open(os.path.join(D.DATA, 'etopo', 'surface_box.ascii')).read()
    body = t.split('z.z[19][31]')[1]
    rows = [[float(v) for v in ln.split(',')[1:]] for ln in body.strip().splitlines() if ln.startswith('[')][:19]
    a = np.array(rows)
    lat = 9.822916666666666 + np.arange(19) / 240.0; lon = -85.57916666666667 + np.arange(31) / 240.0
    # lon index 1061 of the N15W090 tile: -90 + (1061 + 0.5)/240
    lon = -90 + (1061 + 0.5 + np.arange(31)) / 240.0
    def f(la, lo):
        i = np.rint((np.asarray(la) - lat[0]) * 240).astype(int); j = np.rint((np.asarray(lo) - lon[0]) * 240).astype(int)
        ok = (i >= 0) & (i < 19) & (j >= 0) & (j < 31); out = np.full(len(i), np.nan); out[ok] = a[i[ok], j[ok]]; return out
    return f, a, lat, lon


def cell_sampler(df, col, step=1 / 240.0):
    key = {(round(a, 5), round(o, 5)): v for a, o, v in zip(df.lat, df.lon, df[col])}
    def f(la, lo):
        out = []
        for a, o in zip(la, lo):
            ca = (np.floor(a / step) + 0.5) * step; co = (np.floor(o / step) + 0.5) * step
            out.append(key.get((round(ca, 5), round(co, 5)), np.nan))
        return np.array(out, float)
    return f


srtm = pd.read_csv(os.path.join(D.WR, 'geo', 'data', 'srtm15plus.csv'), skiprows=[1])
def srtm_f(la, lo):
    X = srtm.latitude.values; Y = srtm.longitude.values; Z = srtm.z.values; out = []
    for a, o in zip(la, lo):
        k = int(np.argmin((X - a) ** 2 + (Y - o) ** 2)); out.append(Z[k] if abs(X[k] - a) < 0.0025 and abs(Y[k] - o) < 0.0025 else np.nan)
    return np.array(out)

gebco = pd.read_csv(os.path.join(D.OUT, 'gebco2026_cells.csv'))
et_f, et_a, et_lat, et_lon = etopo_sampler()
GRIDS = {
    'gmrt_max_m': raster_sampler(os.path.join(D.DATA, 'gmrt', 'gmrt_topo_max.tif')),
    'gmrt_mask_m': raster_sampler(os.path.join(D.DATA, 'gmrt', 'gmrt_topomask_max.tif')),
    'glo30_m': raster_sampler(os.path.join(D.DATA, 'glo30', 'glo30_box.tif')),
    'etopo2022_m': et_f,
    'gebco2026_m': cell_sampler(gebco, 'elev_m'),
    'gebco2026_tid': cell_sampler(gebco, 'tid'),
    'srtm15p_m': srtm_f,
}
csb = pd.read_csv(os.path.join(D.OUT, 'csb_points.csv')); csb = csb[csb.qc == 'ok']
is2 = pd.read_csv(os.path.join(D.OUT, 'icesat2_points.csv')); is2 = is2[is2.grade.isin(['A', 'B'])]


def near_points(df, col, la, lo, r=60.0):
    x, y = D.G.xy(df.lat.values, df.lon.values); out = []; n = []
    for a, o in zip(la, lo):
        px, py = D.G.xy(a, o); m = np.hypot(x - px, y - py) <= r
        out.append(float(np.median(df[col].values[m])) if m.any() else np.nan); n.append(int(m.sum()))
    return np.array(out), np.array(n)


rows = []
for pid, p in D.pins().items():
    d, la, lo = D.profile_points(p, step=25, maxd=800)
    wet = D.is_water(la, lo)
    vals = {k: f(la, lo) for k, f in GRIDS.items()}
    cz, cn = near_points(csb, 'z_mllw_local_m', la, lo); iz, inn = near_points(is2, 'z_mllw_local_m', la, lo)
    for i in range(len(d)):
        r = dict(pin=pid, beach=p['beach'], normal_deg=p['normal'], brief_normal_deg=D.BRIEF_NORMALS[pid], dist_m=int(d[i]),
                 lat=round(float(la[i]), 6), lon=round(float(lo[i]), 6), osm_water=bool(wet[i]))
        for k, v in vals.items(): r[k] = None if np.isnan(v[i]) else round(float(v[i]), 2)
        r.update(csb_z_mllw_local_m=None if np.isnan(cz[i]) else round(cz[i], 2), csb_n=int(cn[i]),
                 icesat2_z_mllw_local_m=None if np.isnan(iz[i]) else round(iz[i], 2), icesat2_n=int(inn[i]))
        rows.append(r)
pd.DataFrame(rows).to_csv(os.path.join(D.OUT, 'profiles_from_grids.csv'), index=False)
PR = pd.DataFrame(rows)
pd.set_option('display.width', 250)
print(PR[PR.dist_m % 100 == 0][['pin', 'dist_m', 'osm_water', 'gmrt_max_m', 'gmrt_mask_m', 'glo30_m', 'etopo2022_m', 'gebco2026_m', 'gebco2026_tid',
                                  'srtm15p_m', 'csb_z_mllw_local_m', 'icesat2_z_mllw_local_m']].to_string())

# band counts: grid cells / points that are OSM water and 0-500 m seaward of the OSM coastline, per bay
band = []
def add(src, lat, lon, val, native):
    lat = np.asarray(lat, float); lon = np.asarray(lon, float); val = np.asarray(val, float)
    bay = D.bay_of(lat, lon); m0 = bay != ''
    if not m0.any():
        for b in ('samara', 'carrillo'): band.append(dict(source=src, bay=b, n_in_band=0, n_below_0=0, native=native)); return
    dc = np.full(len(lat), np.nan); dc[m0] = D.signed_coast_dist(lat[m0], lon[m0])
    for b in ('samara', 'carrillo'):
        m = (bay == b) & (dc >= 0) & (dc <= 500) & np.isfinite(val)
        band.append(dict(source=src, bay=b, n_in_band=int(m.sum()), n_below_0=int((val[m] < 0).sum()), native=native,
                         min=float(np.nanmin(val[m])) if m.any() else None, max=float(np.nanmax(val[m])) if m.any() else None))

for name, path in [('GMRT max-res topo', 'gmrt/gmrt_topo_max.tif'), ('GMRT topo-mask (real data only)', 'gmrt/gmrt_topomask_max.tif'),
                   ('Copernicus GLO-30', 'glo30/glo30_box.tif')]:
    r = rasterio.open(os.path.join(D.DATA, path)); a = r.read(1).astype(float)
    if r.nodata is not None: a[a == r.nodata] = np.nan
    if 'mask' in path: a[a == 0] = np.nan
    rr, cc = np.mgrid[0:a.shape[0], 0:a.shape[1]]; xs, ys = rasterio.transform.xy(r.transform, rr.ravel(), cc.ravel())
    add(name, ys, xs, a.ravel(), f'{r.res[0]*3600:.2f} arcsec')
LA, LO = np.meshgrid(et_lat, et_lon, indexing='ij'); add('ETOPO 2022 15s surface', LA.ravel(), LO.ravel(), et_a.ravel(), '15 arcsec')
g = gebco.copy(); g['e'] = g.elev_m.where(g.tid != 0); add('GEBCO 2026 (TID != 0)', g.lat, g.lon, g.e, '15 arcsec')
add('GEBCO 2026 (all, incl. TID 0 land)', g.lat, g.lon, g.elev_m, '15 arcsec')
add('SRTM15+ (geo/data)', srtm.latitude, srtm.longitude, srtm.z, '15 arcsec')
c2 = csb.copy(); add('CSB crowdsourced (QC ok)', c2.lat, c2.lon, c2.z_mllw_local_m, 'points')
i2 = is2.copy(); add('ICESat-2 ATL03 bottom windows (A/B)', i2.lat, i2.lon, i2.z_mllw_local_m, '80 m windows')
BC = pd.DataFrame(band); BC.to_csv(os.path.join(D.OUT, 'band_counts.csv'), index=False)
print('\n0-500 m seaward of OSM coastline (either coast, inside the bay box):'); print(BC.to_string())

# cross-check CSB vs ICESat-2 (A/B) where within 60 m
cz, cn = near_points(csb, 'z_mllw_local_m', is2.lat.values, is2.lon.values)
X = is2.assign(csb_z_mllw_local_m=cz, csb_n=cn)[lambda t: t.csb_n > 0]
X[['date', 'beam', 'grade', 'lat', 'lon', 'dist_beach_m', 'z_mllw_local_m', 'csb_z_mllw_local_m', 'csb_n']].to_csv(os.path.join(D.OUT, 'csb_vs_icesat2.csv'), index=False)
print('\nCSB vs ICESat-2 co-located (<=60 m):'); print(X[['date', 'beam', 'grade', 'lat', 'lon', 'dist_beach_m', 'z_mllw_local_m', 'csb_z_mllw_local_m', 'csb_n']].to_string())
