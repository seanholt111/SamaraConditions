"""Overview map of all real depth points + ETOPO clip to CSV + sources_tried.csv.
Run from depth/ last: ../.venv/bin/python -I summary.py
-> out/depth_points_map.png, out/etopo2022_cells.csv, sources_tried.csv"""
import os, sys, csv
import numpy as np, pandas as pd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import depth_lib as D
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

# ETOPO clip -> CSV with source id
def grid(name):
    t = open(os.path.join(D.DATA, 'etopo', name)).read().split('z.z[19][31]')[1]
    return np.array([[float(v) for v in ln.split(',')[1:]] for ln in t.strip().splitlines() if ln.startswith('[')][:19])
z = grid('surface_box.ascii'); sid = grid('sid_box2.ascii')
lat = 9.822916666666666 + np.arange(19) / 240.0; lon = -90 + (1061 + 0.5 + np.arange(31)) / 240.0
LA, LO = np.meshgrid(lat, lon, indexing='ij')
E = pd.DataFrame(dict(lat=LA.ravel().round(6), lon=LO.ravel().round(6), elev_egm2008_m=z.ravel(), sid=sid.ravel().astype(int)))
E['osm_water'] = D.is_water(E.lat.values, E.lon.values); E['bay'] = D.bay_of(E.lat.values, E.lon.values)
E.to_csv(os.path.join(D.OUT, 'etopo2022_cells.csv'), index=False)
print('ETOPO SID vs value type:', E.groupby('sid').elev_egm2008_m.apply(lambda s: f"n={len(s)} integer-valued={np.mean(s == np.round(s)):.2f} min={s.min()} max={s.max()}").to_dict())

# map
csb = pd.read_csv(os.path.join(D.OUT, 'csb_points.csv')); csb = csb[csb.qc == 'ok']
is2 = pd.read_csv(os.path.join(D.OUT, 'icesat2_points.csv'))
fig, ax = plt.subplots(figsize=(11, 6))
for a, b in zip(D.A, D.B):
    la1, lo1 = D.G.ll(a[0], a[1]); la2, lo2 = D.G.ll(b[0], b[1]); ax.plot([lo1, lo2], [la1, la2], color='0.35', lw=0.8)
for k, P in D.BEACH_POLY.items():
    la, lo = D.G.ll(P[:, 0], P[:, 1]); ax.plot(lo, la, color='goldenrod', lw=2.5)
sc = ax.scatter(csb.lon, csb.lat, c=-csb.z_mllw_local_m, s=3, cmap='viridis_r', vmin=0, vmax=25, marker='.', label='CSB soundings (QC ok)')
for gr, mk in [('A', 'D'), ('B', 'o'), ('C', 'x')]:
    g = is2[is2.grade == gr]
    if len(g): ax.scatter(g.lon, g.lat, c=-g.z_mllw_local_m if gr != 'C' else 'red', s=28 if gr != 'C' else 14, marker=mk, cmap='viridis_r',
                          vmin=0, vmax=25, edgecolors='k' if gr != 'C' else None, linewidths=0.5, label=f'ICESat-2 bottom, grade {gr}')
for k, p in D.pins().items():
    ax.plot(p['lon'], p['lat'], 'r^', ms=7); ax.annotate(k, (p['lon'], p['lat']), fontsize=7, xytext=(3, 4), textcoords='offset points')
ax.set_xlim(-85.55, -85.475); ax.set_ylim(9.853, 9.886); ax.set_aspect(1 / np.cos(np.radians(9.87)))
plt.colorbar(sc, label='depth below local MLLW, m (approx.)', shrink=0.8); ax.legend(fontsize=7, loc='lower left')
ax.set_title('Real depth data in hand: crowdsourced soundings (NOAA/IHO DCDB) and ICESat-2 ATL03 bottoms; beaches gold, coastline grey', fontsize=9)
fig.tight_layout(); fig.savefig(os.path.join(D.OUT, 'depth_points_map.png'), dpi=130)

BC = pd.read_csv(os.path.join(D.OUT, 'band_counts.csv')).set_index(['source', 'bay'])
def n(src):
    try: return f"S {int(BC.loc[(src, 'samara'), 'n_in_band'])} ({int(BC.loc[(src, 'samara'), 'n_below_0'])} <0) / C {int(BC.loc[(src, 'carrillo'), 'n_in_band'])} ({int(BC.loc[(src, 'carrillo'), 'n_below_0'])} <0)"
    except KeyError: return ''
F = '2027-01-02 (UTC)'
S = [
 ('ICESat-2 ATL03 photons via OpenAltimetry', 'https://openaltimetry.earthdatacloud.nasa.gov/data/api/icesat2/atl03?date=..&trackId=..&minx=-85.56&miny=9.845&maxx=-85.47&maxy=9.895', F,
  '60 passes requested (CMR list); 37 returned photons; all beams & confidence classes', 'along-track photons ~0.7 m; analysed in 80 m windows', 'WGS84 ellipsoid (ATL03 h_ph); converted to local MLLW via fitted sea-surface/tide relation (MLLW = 9.60 m ellipsoidal)',
  'not retrieved (NASA data; no login required by this endpoint)', 'yes', n('ICESat-2 ATL03 bottom windows (A/B)') + ' bottom windows grade A/B', 'partial (real seafloor on 3-6 beams; none shallower than ~1.9 m)'),
 ('ICESat-2 ATL24 bathymetry (NSIDC)', 'https://cmr.earthdata.nasa.gov/search/granules.json?short_name=ATL24&bounding_box=-85.58,9.82,-85.45,9.90', F,
  'CMR granule search + 1 ranged GET of a granule', 'along-track photons', 'ATL24: orthometric & ellipsoidal heights (per product)', 'not retrieved',
  'metadata only: 101 granules (collection V002/V003) for 57 passes; download -> HTTP 401 at urs.earthdata.nasa.gov', '', 'needs login (NASA Earthdata)'),
 ('ICESat-2 ATL03 / ATL13 granule metadata (CMR)', 'https://cmr.earthdata.nasa.gov/search/granules.json?short_name=ATL03|ATL13&bounding_box=...', F,
  'granule search', '-', '-', 'not retrieved', 'yes (60 ATL03, 60 ATL13 granules listed; ATL13 is inland water, not ocean)', '', 'metadata; ATL03 download needs login, used OpenAltimetry instead'),
 ('SlideRule Earth (ATL03 / ATL24 subsetting)', 'https://sliderule.slideruleearth.io (python client sliderule 5.10.0)', F,
  'init(), init(allow_anonymous=True), /source/version', '-', '-', 'not retrieved', 'no: "Invalid or missing authorization"; client starts GitHub device login', '', 'needs login (GitHub or Earthdata token)'),
 ('NOAA/IHO DCDB crowdsourced bathymetry (CSB)', 'https://gis.ngdc.noaa.gov/arcgis/rest/services/csb/MapServer/1/query + https://noaa-dcdb-bathymetry-pds.s3.amazonaws.com/csb/csv/...', F,
  'index query (box +5 km): 29 lines; 19 point files within 2 km of the bays downloaded', 'ping ~1-2 s (points every few m); 3 vessels: Wicked 2026-03, Prime Time 2025-01, anonymous FarSounder 2026-01',
  'depth below transducer as logged (no tide, no draft); converted with 0.76 x Puntarenas tide', 'not retrieved (NOAA open data bucket)', 'yes', n('CSB crowdsourced (QC ok)') + ' soundings (mostly anchored boats)', 'partial (real soundings 300-600 m off Samara SE and Carrillo W; 13-19 m off Carrillo E)'),
 ('NOAA NCEI multibeam (datasets, footprints, mosaic)', 'https://gis.ngdc.noaa.gov/arcgis/rest/services/multibeam_datasets|multibeam_footprints/MapServer/.../query', F,
  'envelope query box +5 km', 'swath', '-', 'not retrieved', 'one survey (NEMO04MV, Melville 2000) whose swath comes no closer than 8.3 km to the Samara box', 'S 0 / C 0', 'not found'),
 ('NOAA NCEI trackline geophysics (single-beam)', 'https://gis.ngdc.noaa.gov/arcgis/rest/services/web_mercator/trackline_combined_dynamic/MapServer/0|1/query', F,
  'envelope query', 'ship tracks', '-', 'not retrieved', '3 surveys (YAQ7309 1974, IG2406 1977, NEMO04MV 2000), nearest 6.7 km from the boxes', 'S 0 / C 0', 'not found'),
 ('GMRT GridServer max resolution (topo)', 'https://www.gmrt.org/services/GridServer?north=9.90&south=9.82&west=-85.58&east=-85.45&layer=topo&format=geotiff&resolution=max', F,
  'GeoTIFF', '0.00055 deg grid (~60 m); source far coarser', 'GMRT sea-level (nominal MSL)', 'not retrieved', 'yes', n('GMRT max-res topo') + ' cells', 'not usable (bay shown as +1..+30 m)'),
 ('GMRT GridServer topo-mask (real high-res data only)', 'same, layer=topo-mask', F, 'GeoTIFF', 'as above', '-', 'not retrieved', 'yes: valid cells are land only (min +2.3 m)', n('GMRT topo-mask (real data only)') + ' cells', 'not found (no multibeam in box)'),
 ('GEBCO_2026 grid + TID via WMS GetFeatureInfo', 'https://wms.gebco.net/mapserv?request=GetFeatureInfo&layers=GEBCO_LATEST_2,GEBCO_LATEST_TID', F,
  '126 cell centres (all 15" cells in both boxes)', '15 arcsec (~460 m)', 'nominal MSL', 'WMS: "not to be used for navigation or any purpose relating to safety at sea"',
  'yes: TID 0 (land) for 115 of 126 cells, TID 40 (gravity-predicted) for 11; no measured cell', n('GEBCO 2026 (TID != 0)') + ' non-land cells', 'not usable'),
 ('ETOPO 2022 15s surface + source-ID (NOAA NCEI THREDDS OPeNDAP)', 'https://www.ngdc.noaa.gov/thredds/dodsC/global/ETOPO2022/15s/15s_surface_elev_netcdf/ETOPO_2022_v1_15s_N15W090_surface.nc (+ 15s_surface_sid_netcdf)', F,
  'ascii subset 19 x 31 cells', '15 arcsec', 'EGM2008 (per file metadata)', 'not retrieved', 'yes (same -300..-390 m hole as SRTM15+/GEBCO 2020 1.5-2 km offshore)', n('ETOPO 2022 15s surface') + ' cells', 'not usable'),
 ('SRTM15+ (already in geo/data)', 'geo/data/srtm15plus.csv', 'earlier', 'quick confirmation only', '15 arcsec', 'nominal MSL', '-', 'yes', n('SRTM15+ (geo/data)') + ' cells', 'not usable (spurious hole)'),
 ('Copernicus GLO-30 DEM (AWS open data)', 'https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N09_00_W086_00_DEM/...tif', F,
  'windowed COG read, wide box', '1 arcsec (~30 m)', 'EGM2008', 'not retrieved', 'yes: water and the beach itself flattened to 0.00 m up to 75-150 m inland of the OSM coastline', n('Copernicus GLO-30') + ' cells', 'not usable (no sea floor; no berm)'),
 ('Allen Coral Atlas geomorphic + benthic (public GeoServer WMS/WFS)', 'https://allencoralatlas.org/geoserver/ows (coral-atlas:geomorphic_data_verbose, benthic_data_verbose)', F,
  'WFS GetFeature, Samara+Carrillo bbox', 'polygons from ~10 m imagery', 'none (classes, not depths)', 'WMS AccessConstraints: "CC BY 4.0"',
  'yes: 470 geomorphic polygons (reef flat, reef crest, lagoon, reef slope) and >=500 benthic (sand, rubble, rock, coral/algae, seagrass) in the bays', 'n/a (no depth values)', 'partial (qualitative habitat/morphology only)'),
 ('Allen Coral Atlas bathymetry layer', 'https://allencoralatlas.org (download tool)', F, 'looked for a public WMS/WFS layer', '10 m (per atlas)', '-', '-', 'no public bathymetry layer in GetCapabilities (only benthic + geomorphic)', '', 'needs login (account download)'),
 ('OpenSeaMap crowd-sourced depth (WMS)', 'https://depth.openseamap.org/geoserver/openseamap/wms (tracks_10m, tracks_100m, trackpoints_raw_merge_10)', F,
  'GetMap PNG of the extended box; control request over Kiel Bay', '-', '-', 'WMS AccessConstraints: "NONE"', 'no tracks in box (0 pixels; control 37 791 pixels)', 'S 0 / C 0', 'not found'),
 ('SNIT / IGN Costa Rica geoportal (WMS/WFS)', 'https://www.snitcr.go.cr/ ; https://geos.snitcr.go.cr/be/IGN_5/wms ; geos1pne.snitcr.go.cr', F,
  'GetCapabilities over https and http, plus WebFetch', '-', '-', '-', 'no: TLS "unexpected eof", HTTP "empty reply", WebFetch "socket hang up" (3 hosts)', '', 'not reachable from this machine'),
 ('NOAA CO-OPS tide predictions 9684403 (Puntarenas)', 'https://api.tidesandcurrents.noaa.gov/api/prod/datagetter?product=predictions&station=9684403&datum=MLLW&interval=6...', F,
  '6-min predictions for every pass / CSB day', '-', 'MLLW (Puntarenas); MSL = MLLW + 1.393 m', 'not retrieved (app NOTICE says public domain)', 'yes (one transient 504, retried)', '', 'used for datum chain'),
]
hdr = ['source', 'endpoint', 'fetched', 'requested', 'native_resolution', 'vertical_datum', 'license_or_terms_as_stated', 'returned_data', 'valid_points_0_500m_seaward (Samara / Carrillo)', 'verdict']
with open(os.path.join(HERE, 'sources_tried.csv'), 'w', newline='') as f:
    w = csv.writer(f); w.writerow(hdr); w.writerows(S)
print('wrote sources_tried.csv', len(S), 'rows')
