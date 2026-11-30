# TA-1 Woodhaven Road / Thornton Road, Somerton (ZIP 19116) - what is real, what is reconstructed

Area: 500 x 500 m, chunks [[8, 13], [9, 13], [8, 14], [9, 14]], local x 2000..2500, z 3250..3750.

Why this area: a motorway overpass (cars drive over and under), a stream, woods, rows of houses, apartments with a parking lot - about 260 buildings in 500 x 500 m.

## Numbers (from the converted chunks)

- buildings: 262
- height mapped pct: 82.1
- height from lidar pct: 0.0
- height from city footprints pct: 0.0
- height from levels pct: 1.9
- height guessed pct: 16.0
- roof inferred pct: 33.6
- houses dressed by rule pct: 68.3
- trees: 658
- trees mapped pct: 0.0
- trees from lidar pct: 0.0
- trees in mapped woods pct: 81.5
- trees decoration pct: 18.5
- road pieces: 59
- road width class default pct: 79.7
- road width from lanes pct: 20.3
- mapped barriers: 0
- mapped objects: 4

## Layer by layer

| layer | real | reconstructed (approximate) | would be replaced by |
|---|---|---|---|
| Building footprints | OSM footprints | - | phl_footprints (cross-check) |
| Building heights | OSM `height` tag (the City's import) | levels x 3.2 m, or a 7 m default | usgs_3dep_lpc |
| Roof shapes | OSM `roof:shape` where mapped | rule: flat for big / row buildings, gable for houses | usgs_3dep_lpc / phl_3d |
| Doors, garages, porches, lawns, driveways, yard props | - | rule-based, deterministic per building id | phl_imagery |
| Trees | OSM tree nodes | scattered in mapped woods / parks / lawns; yard and street trees by rule | usgs_3dep_lpc |
| Road widths | OSM `width` | lanes x 3.5 m, or a default for the road class | phl_imagery / usgs_3dep_lpc |
| Fences, walls, hedges, lamps, signs, hydrants, benches, bumps, stairs | OSM (every one drawn is mapped) | street lamps along streets and utility poles are rule-based | - |
| Terrain | USGS 3DEP 1 m DEM, resampled to 3.9 m | ground under bridges rebuilt from the roads below | usgs_3dep_dem (1 m lattice) |

## Sources

| source | status | licence | commercial use |
|---|---|---|---|
| OpenStreetMap extract (Northeast Philadelphia) | in use | ODbL 1.0 (c) OpenStreetMap contributors | yes |
| USGS 3DEP 1 m DEM (bare earth) | in use (3.9 m lattice) | US federal government work, public domain (USGS asks for credit) | yes |
| USGS 3DEP LiDAR point cloud (LAZ), project PA_17County_D24 | missing: no files in source/twin/usgs_3dep_lpc/ (blocked: host not reachable from the build machine) | US federal government work, public domain (USGS asks for credit) | yes |
| City of Philadelphia building footprints (L&I) | missing: no files in source/twin/phl_footprints/ (blocked: hosts not reachable) | City of Philadelphia License ('Public Use; Free' on OpenDataPhilly); terms at https://metadata.phila.gov/#home/faq/ | verify |
| Philadelphia Building 3D Models (PASDA: 2008, 2010, 2015) | missing: no files in source/twin/phl_3d/ (blocked: hosts not reachable; format unknown) | not read (PASDA data summary page) | verify |
| Philadelphia aerial photography 2022 / 2023 (TIFF tiles) | missing: no files in source/twin/phl_imagery/ (blocked: hosts not reachable) | City of Philadelphia License (terms not read) | verify |
| Philadelphia Land Cover Raster 2018 (7 classes) | missing: no files in source/twin/phl_landcover/ (blocked: hosts not reachable) | City of Philadelphia License ('Public Use; Free'); terms not read | verify |
| USDA NAIP aerial imagery (licence-safe alternative to the City's photos) | missing: no files in source/twin/naip/ (blocked: host not reachable) | US federal government work, public domain | yes |
