# Files to download by hand for TA-1 Woodhaven Road / Thornton Road, Somerton (ZIP 19116)

The build machine could not reach these hosts (the network policy of the environment refuses them), so the files have to be fetched elsewhere and put into `source/twin/<source id>/` (the folder is not part of the game).

## The area

- local frame (m, x east, z south, origin 40.1315 N, -75.012 E): x 2000..2500, z 3250..3750
- WGS84 (south, west, north, east): 40.097813, -74.988501, 40.102305, -74.982627
- UTM 18N (EPSG:26918) E0 N0 E1 N1: 500980.1, 4438613.7, 501480.9, 4439112.3
- Pennsylvania South, US feet (EPSG:2272) x0 y0 x1 y1: 2740871.0, 290567.0, 2742564.8, 292253.9

| corner | lat | lon | UTM E | UTM N | SPCS x (ft) | SPCS y (ft) |
|---|---|---|---|---|---|---|
| NW | 40.1023048 | -74.9885013 | 500980.06 | 4439112.21 | 2740871.0 | 292202.4 |
| NE | 40.1023048 | -74.9826267 | 501480.77 | 4439112.29 | 2742513.5 | 292253.9 |
| SE | 40.0978132 | -74.9826267 | 501480.86 | 4438613.76 | 2742564.8 | 290618.5 |
| SW | 40.0978132 | -74.9885013 | 500980.12 | 4438613.68 | 2740922.1 | 290567.0 |

## USGS LiDAR point cloud (public domain)

- `USGS_LPC_PA_17County_D24_18TWK500438.laz` -> `source/twin/usgs_3dep_lpc/`  https://rockyweb.usgs.gov/vdelivery/Datasets/Staged/Elevation/LPC/Projects/PA_17County_D24/PA_17Co_5_D24/LAZ/USGS_LPC_PA_17County_D24_18TWK500438.laz
- `USGS_LPC_PA_17County_D24_18TWK500439.laz` -> `source/twin/usgs_3dep_lpc/`  https://rockyweb.usgs.gov/vdelivery/Datasets/Staged/Elevation/LPC/Projects/PA_17County_D24/PA_17Co_5_D24/LAZ/USGS_LPC_PA_17County_D24_18TWK500439.laz
- `USGS_LPC_PA_17County_D24_18TWK501438.laz` -> `source/twin/usgs_3dep_lpc/`  https://rockyweb.usgs.gov/vdelivery/Datasets/Staged/Elevation/LPC/Projects/PA_17County_D24/PA_17Co_5_D24/LAZ/USGS_LPC_PA_17County_D24_18TWK501438.laz
- `USGS_LPC_PA_17County_D24_18TWK501439.laz` -> `source/twin/usgs_3dep_lpc/`  https://rockyweb.usgs.gov/vdelivery/Datasets/Staged/Elevation/LPC/Projects/PA_17County_D24/PA_17Co_5_D24/LAZ/USGS_LPC_PA_17County_D24_18TWK501439.laz

(reading them: `pip install laspy lazrs numpy`)

## City of Philadelphia data (licence to be read before shipping)

- **City of Philadelphia building footprints (L&I)**: https://opendataphilly.org/datasets/building-footprints/
  - https://services.arcgis.com/fLeGjb7u4uXqeF9q/arcgis/rest/services/LI_BUILDING_FOOTPRINTS/FeatureServer/0/query?where=1%3D1&outFields=*&f=geojson&outSR=4326&geometry=<bbox>&geometryType=esriGeometryEnvelope&inSR=4326
  - note: Field names of the layer could not be read from here: footprints.py maps them through a configurable table (see FIELD_CANDIDATES).
- **Philadelphia Building 3D Models (PASDA: 2008, 2010, 2015)**: https://www.pasda.psu.edu/uci/DataSummary.aspx?dataset=7144
  - https://www.pasda.psu.edu/download/philacity/data/
  - note: Listed in the BTAA geoportal as 'Philadelphia Building 3D Models 2008' (also 2010, 2015). File format (multipatch / CityGML / SketchUp) and coverage of the Northeast could not be established from here: look at the 3D_Models folder first. These are old (2008-2015) models; the LiDAR and OSM layers are newer.
- **Philadelphia aerial photography 2022 / 2023 (TIFF tiles)**: https://opendataphilly.org/datasets/aerial-photography/
  - https://www.pasda.psu.edu/download/philacity/data/Imagery2023/
  - https://services.pasda.psu.edu/server/rest/services/pasda/PhiladelphiaImagery2022/MapServer
  - note: Pixels are only colour: classifying lawn / asphalt / tree from RGB needs a classifier. raster.py reads the GeoTIFFs and applies the land-cover legend; the imagery itself is only used to check results by eye.
- **Philadelphia Land Cover Raster 2018 (7 classes)**: https://opendataphilly.org/datasets/philadelphia-land-cover-raster/
  - https://imagery.pasda.psu.edu/arcgis/rest/services/pasda/PhillyLULC/MapServer/2
  - https://www.pasda.psu.edu/download/philacity/data/
  - note: Classes: tree canopy, grass/shrub, bare earth, water, buildings, roads, other paved. Built mainly from the 2018 LiDAR and 2017 NAIP imagery.

For the imagery and the land cover use the EPSG:2272 box above to pick the tile(s) from the tile index (the 2022 and 2023 tile indexes are on PASDA next to the TIFFs).
