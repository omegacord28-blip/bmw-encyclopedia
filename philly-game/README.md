# Philly Sandbox — open-world city sandbox (Godot 4, Android)

3D city + cars + on foot, set in **Northeast Philadelphia, PA**.
Map data comes **only from OpenStreetMap** (© OpenStreetMap contributors, ODbL).
No third-party game names, logos or assets.

## Roadmap

| Stage | Content | Status |
|---|---|---|
| 1 | OSM → chunks pipeline, static city, streaming + LOD | done |
| 2 | Character, `VehicleBody3D` car, enter/exit, third-person camera, touch controls | done |
| 3 | Traffic lights (synced per intersection), NPC traffic on the OSM road graph | done |
| 4 | Pedestrians, minimap with street names, day/night | done |
| 5 | Missions: delivery, timed races | done |
| 6 | Navigation: turn-by-turn routing with Dijkstra, minimap click to set destination | done |
| 7 | Sound: engine (pitch-modulated), music, ambient hum (all synth) | done |
| 8 | Extended missions: taxi service, multi-point delivery | done |
| 9 | Police chase mission | done |
| 10 | Carjacking, wanted level with AI police, animated pedestrians, car types, Ukrainian UI | done |
| 11 | Car damage / fire / explosions, player health and death, repair shops (respray), pharmacies, hospitals | done |
| 12 | **Real map**: the OSM extract of Northeast Philadelphia (ZIP 19115 / 19116 / Southampton), textured 3D world, curbs, trees, water, night lighting, threaded streaming, quality presets | done |
| 13 | City life: full-screen map + GPS (route line, turn instructions, rerouting), real named places (tags, missions), parked cars in lots | done |
| 14 | **Real terrain**: USGS 3DEP 1 m elevation (hills, valleys, slopes), everything draped on it, bridges / tunnels / lake beds, terrain chunks with LOD and heightmap collision | done |
| 15 | **Parked cars you can take** (15 000 in lots) and **weather**: clear / cloudy / rain / fog, wet roads, rain sound, grip and traffic react | done |
| 16 | **Wanted level 2.0**: police helicopter with a searchlight (4+ stars, blocked by tunnels / bridges / buildings), roadblocks ahead of a fleeing driver (3+ stars) | done |
| 17 | **Settings and controls**: settings screen (graphics, weather, time, sound), four steering modes (joystick / arrows / wheel / tilt), left-handed layout, button size and opacity, clearly visible buttons | done |
| 18 | **Your game, your car**: the game continues where you left off (position, car, damage, time), tuning shop at the repair shops (engine / tyres / brakes / body, 3 levels), new game | done |
| 19 | **The look of the city**: ground levelled under every road (no earth sticking out of the asphalt), American houses (siding / brick, gable roofs, chimneys, doors, garages, drives, mown front lawns), 2 m concrete-slab sidewalks, real car shapes | done |
| 20 | **Living streets**: people with real shapes (shoulders, head with hair and eyes, hands, shoes), four tree species, mailboxes / hydrants / bins / picket fences / family cars on driveways / utility poles with wires, brake lights | done |
| 21 | **Pedestrians keep off the road**: they follow the pavement lines round corners, turn round on the same pavement, run away along the pavement; a carjacked driver runs for the nearest pavement | done |
| 22 | **Radio and city sounds**: a car radio with three synthesised stations (rock, jazz, hip-hop; button / R, saved), footsteps, birds by day, crickets at night | done |
| 23 | **Digital twin, foundation**: import system `tools/twin` (sources + licences, coordinate systems, LiDAR / City footprints / land cover readers), the OSM street objects (fences, walls, hedges, guard rails, lamps, signs, hydrants, benches, bumps, stairs, flags), cars drive under bridges (the DEM fill under decks is cut), test area TA-1 (500 x 500 m) with a map pack, occluders, a provenance count of what is real and what is reconstructed | **done (this commit)** |

## Data pipeline (Python 3, stdlib only)

```bash
cd philly-game
python tools/convert.py source/northeast-philadelphia.osm.pbf --out data/world     # the real map, ~20 s
python tools/make_textures.py                                                      # assets/textures/*.png
python tools/test_convert.py                                                       # unit tests
```

Real elevation (offline tools; `dem_build.py` needs numpy + Pillow, everything else is stdlib):

```bash
python tools/dem_fetch.py --out /tmp/dem                       # USGS 3DEP 1 m GeoTIFFs, 6 tiles, ~2.3 GB
python tools/dem_build.py --dem /tmp/dem --preview relief.png  # -> source/terrain_raw/ (2 240 tiles, 19 MB)
python tools/convert.py source/northeast-philadelphia.osm.pbf --out data/world   # also writes data/world/terrain/
python tools/dem_check.py                                      # OSM streams must lie in the lowest ground
```

`source/northeast-philadelphia.osm.pbf` is the OpenStreetMap extract the game is built from
(bbox 40.054..40.209 N, -75.058..-74.966 W, about 17 x 8 km: ZIP 19115, 19116, Southampton).
`tools/pbf.py` reads the PBF container itself (no dependencies); `tools/merge_osm.py` filters the feature
classes the game uses, joins multipolygon rings and also accepts Overpass XML / JSON tiles;
`convert.py` turns that into game chunks. To use another area, put its `.osm.pbf` (e.g. from
extract.bbbike.org or Geofabrik) into `source/` and run `convert.py` on it.
`tools/make_sample.py` (a synthetic grid city) is only the fixture of the converter's unit tests;
the game itself ships the real data and never the sample.

Output format (JSON text, `.osmc`): see the docstring in `tools/convert.py`.
Local metres, x = east, z = south, origin = bbox centre; chunks are 250×250 m
(`c_<cx>_<cz>.osmc`, `cx = floor(x/250)`). Per chunk: buildings (`h` wall height, `k` wall kind,
`rh`/`r` roof), roads (`w` width, `l` lanes, `o` oneway, `s` surface, `sd` sidewalk sides, `sp`/`sn`
sidewalk spans, `j` junction vertices, `k` OSM node ids), areas (stored in every chunk they touch),
streams, trees, rails, signals (with `g` intersection group for synced cycles), stop signs,
crossings, POIs. Building height = `height` → `building:levels × 3.2 m` → 7 m. Road width = `width`
→ `lanes × 3.5 m` (min 5–6 m).

## Running

1. Install Godot 4.3+. Open `philly-game/project.godot`, let it import, press F5.
2. Desktop: WASD walk / drive (W gas, S brake+reverse, A/D steer), F enter/exit car,
   C change camera (near / far / first-person-hood), hold right mouse to orbit.
   Touch: left stick moves (steers in the car, depending on the steering mode), right stick orbits the camera
   on foot, GAS / BRAKE buttons in the car, Enter/Exit button appears next to the car, *Камера*, *Карта* (or M,
   or a tap on the minimap) opens the map, *Меню* (or Esc, or the Android back button) opens the settings.
   You start next to a car on a main road; walk up to it (< 4.5 m) and press Enter.
3. Android: install the Android export template + SDK, set the keystore in
   *Project → Export → Android*, export. `.osmc` files are included by
   `include_filter` (they use a custom extension on purpose: Godot would import
   `.json` and not ship the raw file).

## Tests (headless, real physics)

```bash
godot --headless --import
godot --headless -s tests/smoke_stage2.gd     # walk, enter, drive, steer, brake, exit, building collision
godot --headless -s tests/smoke_stage3.gd     # 3 min of simulated traffic: light cycle, NPC flow, no red-light running
godot --headless -s tests/smoke_stage4.gd     # pedestrians on sidewalks, minimap labels, day/night
godot --headless -s tests/smoke_stage5.gd     # delivery, race, timeouts, persistence
godot --headless -s tests/smoke_game.gd      # whole game: every script compiles, Main boots, spawn, HUD layout, walk, drive, sound, route, missions
python3 tools/test_twin.py                   # coordinate systems, tile names, LiDAR (synthetic LAS), footprints, GeoTIFF, provenance
godot --headless -s tests/smoke_stage23.gd   # OSM street objects, barriers block, bumps, stairs, TA-1: a car on the deck and one under it, occluders, LOD, map packs
godot --headless -s tests/smoke_stage22.gd   # station files, Radio (loop, cycle, volume, off), footsteps, birds by day, crickets at night, the button / R / saved station
godot --headless -s tests/smoke_stage21.gd   # 57 000 pedestrian samples off the asphalt, dead end, corners (both hands), running away, a carjacked driver
godot --headless -s tests/smoke_stage20.gd   # person meshes, tree species, yard and street props, driveway cars, brake lights, pedestrians + player
godot --headless -s tests/smoke_stage19.gd   # roads level across, house / lawn geometry, slab + lawn textures, car shapes, parked mesh, wheels
godot --headless -s tests/smoke_stage18.gd   # tuning numbers and physics, shop prices, saved game: autosave, restore (in a car and on foot), damaged saves, new game
godot --headless -s tests/smoke_stage17.gd   # settings screen + saved profile, four steering modes, left-handed layout, no overlapping buttons, graphics / weather / time / volume from the menu
godot --headless -s tests/smoke_stage16.gd   # helicopter (flies in, circles, sight blocked in the tunnel, leaves), roadblocks (ahead, solid, removed)
godot --headless -s tests/smoke_stage15.gd   # take a parked car (box off, stays gone after reload, crime only near police), weather states, wet grip / braking
godot --headless -s tests/smoke_terrain.gd   # real elevation: DEM values, collision == surface, bridges, tunnel, lake bed, graph heights, car on a 14 % hill
```
(Prints a harmless `mesh_get_surface_count` error from the dummy renderer.)

## Traffic (stage 3)

- `convert.py` also writes `graph.osmc`: nodes (junctions/ends, with signal group and stop-sign flag) and
  edges (polylines between junctions, width, oneway, road class). Driveways (`service`) are excluded.
- `TrafficLights`: every `highway=traffic_signals` node within 35 m of another forms one *group* (one
  intersection). Approaches are split into 2 axes by direction; cycle = 12 s green, 3 s yellow, 2 s all-red
  per axis (34 s period), so crossing axes are never open together. Heads: 1 static mesh + 3 MultiMeshes.
- `TrafficManager` keeps 14 `NpcCar`s alive in a 110–260 m ring around the player (despawn at 340 m or when stuck).
  NPCs are kinematic (`AnimatableBody3D`, solid for the player), drive on the right, choose random exits at
  junctions, stop at the stop line for red (and yellow if they can stop), stop 1.5 s at stop signs, and keep distance
  to cars/the player ahead.
- Not done: right-of-way at unsignalised junctions and left turns (cars can overlap there), NPC lane changes,
  pedestrian crossings reacting to lights (stage 4).

## Pedestrians, minimap, day/night (stage 4)

- `PedestrianManager`: up to 40 pedestrians, 2 draw calls (MultiMesh). They walk the sidewalk strip of graph
  edges (`sw=1`), always taking the corner on their own side, so they circle blocks; they never enter the roadway.
  They are ghosts (no collision) and do not use crossings yet.
- `Minimap` (top-left): heading-up, drawn from `streets.osmc`, line width by road class, up to 7
  non-overlapping real street names, arrow for the player. Radius grows with car speed.
- `DayNight`: 10 real minutes per 24 h; sun, sky, fog and ambient colours follow the sun height, warm light at
  dusk/dawn, player-car headlights switch on at night. Key `T` / the `+3h` button skip 3 hours.

## Missions (stage 5)

Two offers are always on the map near you (3D light columns + minimap dots, both regenerated after each mission):

- **Yellow – Delivery**: drive/walk into the marker to pick up the package, bring it to the green marker.
  Time limit = shortest driving route (Dijkstra, respects one-way roads) / 9 m/s + 25 s. Pay $150 + $2 per second left.
- **Blue – Race** (car required): 5 checkpoints chained along drivable routes of 130–320 m each, white marker = next one.
  Time limit = route / 10.5 m/s + 12 s. Pay $300 + $5 per second left; best time is tracked. Getting out of the car ends the race.
- Money and best race time persist in `user://save.json`. HUD: objective + timer under the clock, balance under the minimap.

## Navigation (stage 6)

- `Navigator`: Dijkstra route planner on the road graph. `plan_to(start, dest)` finds the shortest driving path and stores
  it as an edge/direction sequence. `guidance()` returns the current street name and next turn direction + distance (computed
  via tangent angles at junction, threshold ±0.3 rad for straight; < 0 = left, > 0 = right).
- `advance(meters)` updates progress along the route; returns true when destination is reached.
- **UI**: tap the minimap to set a destination while in the car. Navigation text appears in blue below the mission status,
  showing the next turn and distance. "Destination reached" toast plays when you arrive. Single-tap only; double-tap and
  hold are ignored.
- Not done: route visualization on the minimap (needs graph reference in Minimap), re-route on missed turns, voice/haptic.

## Sound (stage 7)

- `AudioGenerator`: Procedurally generate all audio on-the-fly using `AudioStreamWAV`. No external sound files needed.
  - `synth_engine_loop(duration)`: low frequency (80 Hz base + harmonics + noise) for engine rumble. Loops on demand.
  - `synth_music_loop(duration)`: simple melodic loop (C major scale: C E G A G E).
  - `synth_ambient_hum(duration)`: 3-tone ambient hum (55/110/220 Hz) for city background.
- `SoundManager`: manages 3 `AudioStreamPlayer`s (engine, music, ambient).
  - Engine pitch scaled by car speed: `0.6 + speed / 60` (idle to 1.4 at 60 km/h).
  - Engine volume -80 dB (silent) → -16 + clamp(speed / 40, 0, 14) dB (loud at high speed).
  - Music and ambient loop independently; all 3 layers mix into Master bus.
- Not done: UI sounds (button clicks, mission alerts), dynamic ambient mixing (less traffic at night), music variation.

## Extended missions (stage 8)

Four mission types available on the minimap. Each pays on completion (tracked in `user://save.json`).

- **Yellow – Delivery** (stage 5): Walk or drive. Pick up at marker A, deliver to marker B. Time = route / 9 m/s + 25 s. Pay $150 + $2/s left.
- **Blue – Race** (stage 5): Car only. 5 checkpoints. Time = route / 10.5 m/s + 12 s. Pay $300 + $5/s left; best time tracked.
- **Orange – Taxi** (stage 8): Car only. Pick up passenger at A, drive to B. Time = route / 8.5 m/s + 30 s. Pay $200 + $2/s left. Passenger stays in car.
- **Brown – Multi-delivery** (stage 8): Car only. Pick up at start, deliver to 3–5 stops in any order (no order penalty). Time = total_route / 8 m/s + 20 s. Pay $250 + $2/s left.

Minimap: each mission type shows its color. When active, markers update to show current objective (yellow) and future stops (grey).

- Not done: passenger dialogues, re-routing on missed turns, interior vehicle views.

## Carjacking, police, pedestrians (stage 10)

- **Any car**: walk up to a car in traffic moving under 7 m/s and press *Викрасти*: the driver is pulled out
  and runs away, you drive off in that car (same model and colour). Up to 4 cars you used stay parked where
  you left them and can be re-entered.
- **Car types** (`CarModel`): sedan, hatchback, SUV, pickup, van, taxi, police; each with its own size, mass and
  collision box. Engine force and brakes scale with mass.
- **Wanted level** (`PoliceManager`, 0-5 stars): carjacking +1 (+2 for a police car), running over a pedestrian +1
  (past 2 stars only if police are near), ramming a police car +1. Cruisers: 2/3/4/5/6 for 1-5 stars. Patrol cars
  in normal traffic (8 %) join the chase; the rest are dispatched 90-190 m away on loaded ground.
- **Police AI** (`PoliceCar`, a physics car): follows a distance field on the road graph (one-way streets ignored),
  drives straight at you within 38 m, stops beside you to box you in, overtakes traffic on the left, reverses
  when stuck. Light bar + siren (synthesised wail). Traffic pulls over to the right for sirens.
- **Busted**: a stopped cruiser within 9 m (8 m on foot) while you are on foot or below 2 m/s, for 2.5 s.
  Fine $100 + $150 per star, respawn.
- **Escape**: leave the search area (120 m + 40 m per star around where you were last seen) and stay unseen
  (no cruiser within 110 m) for 8 + 4 s per star. Stars blink while this is running.
- **Red mission (escape)**: gives 3 stars; lose them within 3 min. Pay $500 + $3/s left.
- **Pedestrians**: torso, head, swinging arms and legs (4 MultiMeshes), varied skin tones and clothes. They jump
  away from speeding cars in their path, flee from carjackings and crashes, and fall when hit.

## Health, damage, services (stage 11)

- **Car damage** (`Car`): every hard knock (velocity change > 2.5 m/s in one physics step) costs
  `(dv - 2.5)^1.4 × 14` health (of 1000, scaled by mass). Below 45 % the engine weakens and smokes, below 15 %
  it also shows flames; at 0 the car burns for 4 s and explodes (flash, sound, blast pushes and damages cars
  within 9 m, hurts people within 8 m, knocks pedestrians down). Wrecks stay as charred shells and cannot be
  entered. A burning car can be left at any speed.
- **Player health** (100): hard crashes hurt the driver (`(dv - 9) × 4`), being hit by a moving car on foot
  (`speed × 3.5` + knock-back), explosions. Red screen flash on every hit. At 0: *ВИ ЗАГИНУЛИ*, $100 hospital
  bill, stars and the running mission are lost, you wake up at the nearest hospital.
- **Places** (`ServiceManager`, from `services.osmc` = OSM `shop=car_repair`, `amenity=pharmacy|hospital|clinic`,
  snapped to the nearest road; where none exists within 650 / 550 / 1400 m, one is added at a junction):
  - *СТО* (cyan, drive in): repair $20-$250 by damage; with 1-2 stars and no cruiser seeing you for 1 s it also
    resprays the car (+$100) and clears the stars. Not with 3+ stars.
  - *Аптека* (green, walk in): +50 health for $20. *Лікарня* (red): full health for $50.
- **Police AI**: drives straight at you only with a clear line of sight (rays see buildings on physics layer 1,
  vehicles are on layer 2, the player on layer 3), otherwise follows the roads; brakes ahead of junctions for
  the turn it will take; stops behind whatever already boxes you in. Being boxed in no longer counts as
  ramming the police.

## Real map and 3D world (stage 12)

What comes from the OSM file (nothing is invented for geography): roads and their classes, widths, lanes,
one-way flags, surfaces and sidewalk tags; 42 000 buildings with real footprints, heights (`height`,
`building:levels`), roof shapes; traffic signals (363), stop signs, 1 850 crossings; parks, woods,
grass, scrub, sand, pitches, 370 parking lots, 1 260 swimming pools, lakes and ponds, 300 streams and
rivers, rails; fuel stations, pharmacies, clinics, hospitals, police, car repair shops (they become the
usable places of stage 11, extra ones are added only where a kind is missing within 0.5-1.4 km).

What the game adds by rule: facade / road / sidewalk textures, trees (mapped trees and tree rows,
woods, parks, cemeteries, golf, open grass, plus decorative street and yard trees: `--no-decor-trees` turns
those off), street lamps every ~40 m on sidewalks, window lights at night.

- **Roads**: textured asphalt (tyre-wear tracks, cracks, patches), concrete / dirt surfaces from the tags, lane
  markings from lanes and class (double yellow centre line on 4+ lanes, white lane and edge lines, zebra
  crossings), roads of higher class sit a few mm higher so crossings never flicker.
- **Sidewalks and curbs**: 2 m concrete slabs 12 cm above the road behind a 38 degree sloped curb (walkable
  and drivable), solid collision; the converter cuts them where a side street or driveway crosses.
- **Buildings**: three facade textures (brick with windows, glass curtain wall, corrugated metal) chosen from
  `building=*` and height; hi-LOD (pitched roofs) below 320 m, flat lo-LOD beyond; windows glow at night.
- **Land**: ground / grass / wood / park / sand / pitch tints, parking lots with painted bays, water with a
  glossy surface; wading slows you, 6 s in a lake drowns you, a car driven in stalls and is written off.
- **Trees**: two low-poly species in MultiMeshes (60 triangles each), trunks next to roads are solid.
- **Streaming**: JSON parsing and mesh building run on `WorkerThreadPool` threads; the main thread only
  assembles nodes (4 ms budget per frame). 250 m chunks, radius 3 (High) loaded, 4.5 unloaded.
  `ChunkLoader.load_around_now()` builds the first 3x3 chunks before the first frame.
- **Quality** (`Quality`, button *Графіка*, saved in `user://save.json`): Low = 75 % render scale, per-vertex
  lighting, 2-chunk view; Medium = full resolution, per-pixel lighting; High = + 2x MSAA, sun shadows,
  denser traffic. If the frame rate stays under 27 for 5 s the game steps down by itself (never up).
- **Attribution**: "© учасники OpenStreetMap · ліцензія ODbL" is on screen all the time; *Автори* shows the
  full ODbL notice and what was changed. The app has no INTERNET permission and needs no network.
- Measured on the real map in a software renderer: ~150 000 triangles and ~240 draw calls in the densest
  neighbourhood, ~170 000 / ~180 in the thickest forest. Phone frame rates are not measured.

Not done: terrain elevation (the extract has none, everything is flat), bridges and overpasses at a different
height (they cross flat), building courtyards (holes), interiors, photo textures (all textures are generated).

## Map, GPS, real places, parked cars (stage 13)

- **Map screen** (`MapScreen`, button *Карта* / key M / tap the minimap): the game pauses; one finger pans, two
  fingers zoom (also +/- and the wheel), north is up, all 3 200 named streets, mission and service markers, your
  arrow. A tap puts a waypoint; tapping near a named place snaps to it and names it. Filters: Усе / Їжа / Магазини /
  Авто / Медицина / Інше. Place names appear when zoomed in.
- **GPS** (`Navigator`): A* over the road graph (`RoadGraph.route`, one-way streets respected) from where you
  stand, on foot or by car. The route is a polyline: progress follows your real position (snapped to the line),
  turn instructions in Ukrainian ("праворуч на Philmont Avenue, 62 м · до цілі 1,4 км"), a glowing ribbon painted on
  the road (`RouteLine`), the route on the minimap, automatic reroute after 2.5 s off the line, arrival message.
- **Real places**: `places.osmc` (498 named OSM places: restaurants, fast food, cafes, shops, banks, schools,
  churches, fuel, clinics...). `PlacesManager` floats the name and type over the 7 nearest ones within 60 m.
- **Missions** use them: deliveries start at a real restaurant / shop / pharmacy and end at a real shop, bank,
  school, church...; taxi and multi-stop jobs too (the markers and the status line carry the names; the toast reads
  "Посилку взято з «Wawa»! Доставте до «Empire Hair Studio»"). Where no place is near, a random junction is used.
- **Parked cars**: every mapped parking lot (up to 25 000 m2) gets double rows of painted stalls, ~55 % filled
  with cars (max 160 per chunk): one MultiMesh of a generic car, paint colour per instance, trim from a palette
  texture, oriented-box collision. 15 000 cars city-wide. They are scenery (cannot be driven).
- **Police** now also drive across open ground when you stand more than 15 m from a street (parking lots, parks)
  and officers "run the last metres" if a cruiser cannot get closer than 45 m for 5 s.
- Fixed on the way: node ids above 2^31 overflowed `Vector3i` (A* uses plain arrays), and the old tree-transform
  test passed vacuously under the dummy renderer (now reads the MultiMesh buffer).

Not done: turn-by-turn voice, public transport, stealing parked cars (they are scenery), parking-lot traffic.

## Real terrain (stage 14)

**Data.** USGS 3DEP 1 m DEM, project `PA_17County_D24` (lidar, NAD83 / UTM 18N, NAVD88 m): six 10 x 10 km GeoTIFFs
cover the PBF bbox (`tools/dem_fetch.py` lists the public bucket `prd-tnm.s3.amazonaws.com` directly because the
National Map search API host may be blocked). `tools/dem_build.py` converts every lattice point of the game's
projection exactly to UTM (grid convergence included) and averages the 4 x 4 one-metre pixels around it. Result: one
65 x 65 lattice per 250 m chunk (cell 3.90625 m, int16 centimetres, edge samples shared, 8.4 KB each),
`t_<cx>_<cz>.ter`. Range -1.5 .. 115 m; median grade 4 %, 99th percentile 36 %. `tools/dem_check.py` proves the
alignment independently: OSM streams lie deepest (2.7 m below their banks) at exactly zero shift.

**Runtime** (`Terrain`, `TerrainMesh`): `Terrain.height(x, z)` is thread safe (tile cache, lazy load) and follows the
very triangles of the mesh and of Godot's `HeightMapShape3D` (anti-diagonal split; the test fires 300 rays and
agrees to 0.1 mm). World y = real elevation, so nothing stands at y = 0 any more.

- **Terrain chunks + LOD**: per chunk a fine mesh (64 x 64 cells, 8 192 triangles, within 320 m) and a coarse one
  (16 x 16, 640 triangles, 0.35 m lower with skirts so LOD borders never crack), swapped by `visibility_range`.
  Slopes turn from grass to bare earth. Large forests / parks / land-use zones are painted into the vertex colours
  (cheap), small patches are draped overlays cut into triangles until they follow the ground within 4 cm.
- **Collision**: a `HeightMapShape3D` per chunk, `Y_ROAD` (16 cm) above the drawn ground, plus the old trimesh
  (buildings, curbs, bridges, tunnels). Cars never fall through; a parked car whose chunk is unloaded is frozen.
- **Draped**: roads and paths (resampled every 5 m and finer on curved ground; the edges follow the ground across
  the road but never differ more than 35 cm from the centre line), markings, sidewalks and curbs (heights follow
  the ground within limits), lamps, light pools, zebras, buildings (floor = mean ground, every wall corner reaches
  the ground, window rows start at the floor), trees, stop signs, parking bays and parked cars, streams, rails.
- **Systems**: traffic cars drive on the road profile and tilt with the slope (`RoadGraph.Edge.y_at`), pedestrians
  stand on the pavement height, police spawn on the ground, markers / name tags / traffic lights / the GPS ribbon
  follow the terrain; the player snaps to the ground downhill (`floor_snap_length`) and climbs up to 52 degrees.
- **Bridges** (`tools/convert.py structure_heights`): a deck is the straight line between its abutments; bridges
  made of several OSM ways, or with ramps, are solved together so the deck is continuous. The game builds slab,
  sides, underside, 95 cm parapets with collision and piers every ~22 m where the deck is > 1.8 m above the ground
  (118 bridge ways, 4.1 km; the biggest, Bustleton Ave over the Pennypack, stands 10.8 m above the valley). Railway
  bridges get a slab too. Structures have no sidewalks, so no pedestrians walk on them.
- **Tunnels**: the three OSM road tunnels (Bristol Rd, Buck Rd, a 134 m service way) are real passages now:
  road floor = straight line between the portals (lowest ground just outside them), the corridor is cut flat
  into the terrain tiles (`bake_terrain`, so every system sees it), and a concrete roof slab with walls carries
  the embankment / rails above (5.4 m clearance).
- **Lakes and rivers**: 31 of 37 water polygons get a measured surface level (lowest shore point; polygons whose
  shore varies by > 2 m, long creeks, stay draped) and a bed cut 1.4 m below it; the surface is a flat sheet.
- Honest limits: flat shading of overlays vs smooth terrain normals, 3.9 m resolution (curbs and the like are
  modelled, not measured), railways cross roads without bridges, no landslides... see below.

## Parked cars and weather (stage 15)

- **Take a parked car**: walk up to any car in a parking lot (< 4.5 m): the Enter button offers *Сісти*. The
  MultiMesh instance turns into a real `Car` (sedan, same colour, same spot) and the instance is hidden
  (`ChunkLoader.take_parked`). Parked-car collision is no longer part of the chunk trimesh: `ParkedBoxes` is a
  `StaticBody3D` with one `BoxShape3D` child per car (instance order), so a taken car's box is simply disabled.
  A taken car stays gone while its chunk is unloaded and rebuilt. Nobody is in it, so it is no crime unless a
  police car is within 70 m (then +1 star).
- **Weather** (`Weather`): clear / cloudy / rain / fog; changes ease in over 8-14 s and happen by themselves every
  100-220 s (never the same twice in a row), the settings (stage 17) pick one by hand or leave it on *Авто*. Per state: sky
  and sun (`DayNight.overcast`: flat grey sky, sun dimmed up to 72 %), fog density, rain (CPU particles that follow
  the camera, 700 at High / 420 / 245 by quality preset, plus a synthesised rain loop), wet look (asphalt, pavement,
  ground and roofs darken and turn glossy via `WorldMaterials.set_wet`; it dries slowly, ~2 min), driving
  (`Car.grip_scale`: tyre slip 0.72 on a soaked road and the brakes bite 40 % less; `NpcCar.weather_speed`: traffic
  x0.82 in rain, x0.7 in fog), headlights on in rain and fog. Headless runs never change weather on their own.
- Not done: steal parked cars from the street (only lots have them), car alarms, lightning / thunder, snow.

## Wanted level 2.0 (stage 16)

- **Helicopter** (`PoliceHeli`, 4+ stars): spawns 450 m away, flies in at up to 38 m/s and circles the target at 30 m
  radius, 36 m above the ground near it (hill-aware). It has a searchlight (spot light + a faint visible cone,
  only while it sees you), strobes and nav lights, and a synthesised rotor loop (14 thumps/s). `sees` is a ray
  from the helicopter to you against the world layer every 0.2 s (range 340 m): buildings, hills, bridge decks
  and tunnel slabs hide you, cars and people do not. While it sees you `PoliceManager` treats you as seen (the
  stars cannot fade); to lose it, get under cover and leave the search area. It is on the minimap (white /
  blue). At 3 stars or fewer it climbs away and frees itself after 9 s.
- **Roadblocks** (`Roadblock`, 3+ stars, only against a driver moving > 6 m/s): one at 3 stars, up to two at 4-5,
  placed 150-280 m ahead along your direction of travel on a road on your level (never on a bridge or in a tunnel,
  >= 90 m apart, re-placed every 6 s). Two cruisers in a V with flashing light bars, a striped barrier and a red /
  blue glow on the road; solid static bodies (you crash into them). Removed once you are 50 m past, > 520 m away,
  on foot, or when the chase ends. They show on the minimap.
- Not done: spike strips, SWAT / army, officers on foot at roadblocks, shooting.

## Settings and controls (stage 17)

- **Settings screen** (`SettingsScreen`, the *Меню* button, Esc or the Android back button; the game is paused
  while it is open; *Закрити* resumes). Four pages: *Керування* (steering mode, right / left hand, steering
  sensitivity 50-160 %, button size 80-140 %, button visibility 40-100 %, tilt tools), *Графіка* (Низька /
  Середня / Висока + "lower automatically when the frame rate is low"), *Погода і час* (Авто / Ясно / Хмарно /
  Дощ / Туман; Ранок / День / Вечір / Ніч; "sleep 3 hours"), *Звук і інше* (volume, credits, reset the controls).
  Big touch targets (62 px buttons, 54 px sliders with a round handle). Every change is applied at once and stored
  in the profile (`SaveData.set_setting`, `user://save.json`); the graphics, weather and time buttons are no
  longer on the main screen.
- **Steering modes** (a car only shows the control of the chosen mode, plus GAS / BRAKE): *Джойстик* (the left
  stick, x axis), *Стрілки* (two big arrows; holding one ramps the steering up in 0.3 s, letting go centres it
  in 0.12 s), *Кермо* (a wheel you grab and rotate round its centre, +-100 degrees = full lock, springs back),
  *Нахил* (tilt the phone like a wheel: accelerometer x, 4.5 m/s2 = full lock, dead zone, low-pass filter;
  *Відкалібрувати* stores the current pose as neutral, *Інвертувати* flips it, a live bar shows the value).
  On foot the left stick always walks. The keyboard (A / D) works in every mode.
- **Layout**: bottom-left steering / stick, bottom-right pedals (GAS is the biggest), the action button above
  them (above the look stick on foot), *Камера / Карта / Меню* in a row top right; *Лівші* mirrors all of it.
  Buttons are a dark disc with a bright coloured ring and an outlined label so they show on any background
  (sky, grass, night); pressed = filled. The test checks 480 layouts (5 screen sizes x 3 button sizes x hand x
  mode x context): nothing overlaps and everything is on screen.
- Not done / unverified: the tilt direction has been checked only against the documented accelerometer sign
  (Android reports minus gravity) - there is no phone here, so use *Інвертувати* if it feels backwards;
  the sensitivity slider scales the touch controls only (the keyboard always gives full lock); no key rebinding.

## Your game, your car (stage 18)

- **The game continues where you left off** (`SaveData.save_game` / `Main._autosave` / `Main._restore_game`): the profile
  (`user://save.json`, key `game`) keeps your position and heading, whether you were in the car, the time of day and
  the car you drive: type, colour, damage and tuning, and where it stands (it can be parked away from you).
  It is written every 10 s, when you open the menu, when you get in or out of a car, and when the app goes to the
  background or closes (`NOTIFICATION_APPLICATION_PAUSED`, `..._FOCUS_OUT`, `WM_CLOSE_REQUEST`). Nothing is written
  while you are dead, drowning, in a wreck / burning car or with no ground under you. At the start the saved car replaces the
  spawn car and you stand where you were ("Гру продовжено"). A damaged record (missing parts, text for numbers,
  infinite values, a place outside the map or with no ground) is ignored and you start at the usual spot. Wanted level,
  missions and other cars are not saved. Headless runs do not save unless a test turns `SaveData.game_enabled` on.
- **Нова гра** (menu -> *Звук і інше*, two taps): money, race record, mission, saved game, car (a plain sedan again) and
  tuning start from zero; settings stay.
- **Tuning** (`Car.tune`, bought at any repair shop: stop inside its ring in a car and press *Тюнінг*, or U): four upgrades with
  3 levels each, price of level 1 / 2 / 3 = $250 / $500 / $900 (all four fully = $6 600; a mission pays $150-800).
  Engine: +15 % power and +6 % top speed per level. Tyres: +12 % grip per level (also on wet roads). Brakes: +20 %
  braking per level. Body: -15 % damage per level. Tuning belongs to the car: take another car and it is plain, the tuned one
  stays where you left it. The shop (`ShopScreen`) pauses the game; Esc / back closes it.
- Not done: other paint colours or looks in the shop, buying cars, a garage that keeps several cars, nitro.

## The look of the city (stage 19)

- **Level ground under roads** (`tools/terrain_field.py Lattice.carve_roads`, called by `convert.py bake_terrain`): the
  DEM has the real hill sides right up to the asphalt, and the road ribbon (which only follows the ground within
  35 cm across its width) left the earth sticking out of the road on every hillside. Now every road that lies on the
  ground (15 676 of them; not bridges, tunnels or footpaths) gets its cross-section levelled: the lattice points within
  half the width + pavement + a margin take the height of the road's centre line (the DEM along it, lightly smoothed),
  and over the next 5 m the ground eases back into the hill (smoothstep). A point belongs to the road whose carriageway
  it is closest to, so an overpass or a ramp at another level never drags the road beside it to its height. Result over
  232 000 road stations: the ground differs from the centre line by more than 0.35 m at 0.3 % of them (was 1.7 %),
  by more than 0.12 m at 2.1 % (was 15.9 %); the rest are crossings at different levels. Footpaths and tracks are drawn
  below the road surface (`Y_FOOT` 0.12 < `Y_ROAD` 0.16) so a path crossing a road no longer shows on the asphalt.
- **American houses** (`tools/houses.py` + `ChunkBuilder._dress_house`): the converter marks every house-like building
  (OSM house / detached / residential / terrace tags, or `building=yes` without shop / amenity / office tags; 45-450 m2,
  <= 10.5 m, no roof tags) as `t` 1 (detached) or 2 (attached: it shares a wall, a row house), finds its front edge `f`
  (the free edge that faces the nearest street) and the front-lawn quad `lw` (down to the outer edge of the pavement). In
  the game: detached houses get lap siding (pastel colours, white-framed windows with shutters, `w3`) or brick, a gable
  roof over the footprint's smallest rectangle (ridge along the long side, eaves and rakes, shingles, gable ends in the
  wall colour) or a hip roof where the footprint is not a rectangle, a chimney on 55 %; the front wall has a white-framed
  door in one of six colours with a stoop, a garage door (if the front is >= 8.5 m) and a concrete drive; a concrete walk
  leads to the door. Row houses are brick with flat roofs. 13 363 detached and 18 892 attached houses, 28 753 lawns.
- **Lawns and ground**: a mown lawn (stripes of light and dark grass, `lawn.png`) between every house and its
  sidewalk, draped on the terrain 10 cm above it; untagged ground and residential land use are grass green now.
- **Sidewalks**: concrete slabs, 2 x 2 m squares with dark joints (`sidewalk.png`: 4 m tile), counted from the kerb
  edge so exactly one slab spans the 2 m pavement.
- **Cars** (`CarShape`): a faceted lofted body (tapered nose and tail, hood, fenders, trunk), a greenhouse with glass set
  into paint pillars, wheel arches, bumpers, grille, head and tail lights, plates, door seams and handles, mirrors,
  pickup bed, van box, taxi sign, police black-and-white with the light bar; 230-260 triangles each. Wheels are a
  tyre + alloy rim + hub and sit inside the body (`CarShape.wheel_x`). Parked cars use the same shape (304 triangles,
  one shared mesh, paint tinted per instance). Respray changes the paint material only.
- Not done: interiors, steering wheels turning, brake lights, door animation, rotating front wheels; trees are still
  simple blobs; rowhouse stoops / awnings; fences, mailboxes, garden objects.

## Living streets (stage 20)

- **People** (`PersonShape`): smooth lofted meshes instead of boxes and capsules: torso with shoulders and a collar,
  head with chin, neck, eyes and a nose, a cap of hair, sleeves, hands, trousers and shoes (852 triangles per person,
  1.74 m, feet at y = 0). Pedestrians are 6 shared MultiMeshes (torso, head, hair, arms, hands, legs) with a colour per
  instance: shirt, skin tone (5), hair colour (7), trousers; the head turns a little while walking. The player uses
  the same meshes on swinging pivots. Vertex colours: white takes the instance colour, dark = eyes and shoes.
- **Trees** (`TreeMeshes`, 34-122 triangles): oak (four overlapping lumpy blobs of foliage, a branch stub), spruce
  (four tiers), maple (tall oval, lighter) and birch (white trunk with dark bands, airy crown). A broadleaf tree from the
  map data becomes an oak (50 %), maple (32 %) or birch (18 %) by a hash of its position, so a rebuilt chunk looks the
  same; 4 MultiMeshes per chunk.
- **Yards** (`ChunkBuilder._yard_props`, from the lawn quad of each house): a mailbox on a post at the pavement (blue /
  black / white, red flag), a fire hydrant at 7 % of the houses, wheelie bins next to the garage drive (45 %), a white
  picket fence along one side of the lawn (16 %: a picket every 20 cm with a pointed top, two rails, up to 7 m) and the
  family car on the drive of 42 % of the houses with a garage (an ordinary parked-car instance with its own collision
  box: it can be taken like any parked car).
- **Streets**: wooden utility poles (8.4 m, cross arm with insulators, brace) every ~46 m on the right-hand side of
  residential / tertiary / secondary / primary streets, joined by two sagging wires (ribbons tilted 45 degrees so they
  show from any side). They are not solid.
- **Brake lights**: every car has its own tail-light material that glows (emission 0.5 -> 3.2) while its brake is
  pressed; traffic cars light theirs when they slow down.
- Not done: people with different clothes shapes (skirts, hats, bags), faces that change, ragdoll, seasons (autumn leaves),
  leaning poles, solid poles / mailboxes, hedges, garden furniture, house numbers, reverse and turn-signal lights.

## Pedestrians keep off the road (stage 21)

Before: a pedestrian's position was `point on the street + normal * lateral offset` with the normal and the offset
each eased towards the new street on their own, so at every corner it cut diagonally across the junction, a turn
at a dead end swung it over the carriageway and back, and a scared one ran in a straight line wherever it pointed
(measured over 85 000 samples: 0.85 % on the asphalt of its own street, 6.0 % on a crossing street).
Now (`PedestrianManager._plan / _switch / _walk`):
- **Corners**: when a pedestrian enters a street it plans the next one (right-handers take the rightmost exit,
  left-handers the leftmost) and computes where the two pavement lines meet. It changes street exactly there
  (before the node on an inner corner, past it on an outer corner) and walks on from the right point of the new street,
  so it follows the pavements round the corner. A small leftover offset (odd geometry) fades out in ~0.5 s.
- **Dead end**: it turns round at the same spot on the same pavement (the physical offset never changes).
- **Straight on** across the mouth of a side street (the only asphalt left): 1.5 x faster there.
- **Running away** (a car coming, an explosion, a carjacking nearby): it turns away from the danger and runs along
  the pavement at 3.2 x the walking speed for a few seconds, then walks on; corners work the same way.
- **A carjacked driver** stands on the road, runs for the nearest pavement (4.5 m/s), then becomes an ordinary pedestrian.
- Knocked-down pedestrians lie where they were hit (they do move with the car).
Measured now (57 000 samples, 5 places, 120 s each): 0.01 % on the asphalt of its own street, 1.5 % on a street it
crosses; every dead-end turn and corner of both hands tested stays at least 0.3 m off the carriageway.

## Radio and city sounds (stage 22)

- **Radio** (`Radio`, `tools/make_radio.py`): three stations, rendered offline by a small standard-library synthesiser
  into `assets/audio/radio_*.wav` (16 kHz mono 16-bit, seamless 60-64 s loops, ~2 MB each): *Philly Rock 101.1*
  (128 bpm, A minor: pumping bass, drums, guitar stabs, arpeggio lead), *Jazz Avenue 89.5* (96 bpm swing: walking bass,
  electric piano, ride cymbal, a wandering line) and *Beat Block 95.3* (90 bpm boom-bap: 808 bass, snare, swung hats,
  bells). The *Радіо* button (top right, only in a car) or R tunes to the next station and then off, with a burst of
  tuning static; the toast shows the name. It plays only while you sit in a car and the game is not paused, and starts
  at a random point of the loop. The station and the radio volume (settings, *Звук і інше*) are saved.
- **Footsteps**: `Player.footstep` fires every time a foot comes down; `SoundManager.play_step` plays one of three
  generated thuds (louder when running, pitch varies).
- **Birds and crickets** (`SoundManager._ambience`): by day (night factor < 0.35) a chirp every 2.5-8 s, at night a
  looping cricket chorus fading in; nothing in the rain.
- The mission hint line at the top shrinks to fit between the clock and the new button.
- Not done: radio news / talk, DJ voices, ads, radio in other people's cars, positional sound for parked radios,
  separate footstep sounds for grass / water, doors.

## Digital twin: import system and test area TA-1 (stage 23)

The goal is the most exact copy of the real Northeast Philadelphia that licensed, available data allows, and an honest
account of what is **not** real. Nothing is invented without a mark: `tools/convert.py` counts, per chunk (`pv`) and map
wide (`prov_*` in `meta.osmc`), what comes from a mapped value and what from a rule.

**What the data really says (whole map, 41 950 buildings):** 79 % of the buildings have a mapped height (OSM `height`,
which came from the City's footprints), 0.5 % a height from `building:levels`, **20.6 % a guessed 7 m**; the roof shape is
mapped for only 5 % (the game picks one by the kind of building), 77 % of all buildings are dressed as houses (doors,
garages, porches, lawns) by rule; of 128 000 trees **218 are mapped** (the rest are scattered in mapped woods and parks, or decoration);
**82 % of the road pieces have a class-default width** (OSM has `width` on 56 ways, `lanes` on 1 155).

### Sources (`tools/twin/sources.json`, licences, hosts)

| source | use | licence | commercial | reachable from the build machine |
|---|---|---|---|---|
| OpenStreetMap PBF | roads, buildings, barriers, objects, trees | ODbL (attribution; **share-alike for the derived database**) | yes, with obligations | local file |
| USGS 3DEP 1 m DEM | terrain | public domain | yes | yes (`prd-tnm.s3.amazonaws.com`) |
| USGS 3DEP LiDAR LAZ (PA_17County_D24) | heights, roofs, trees, bridge decks | public domain | yes | **no** (`rockyweb.usgs.gov` is blocked; the S3 bucket holds only the index) |
| City footprints (OpenDataPhilly / ArcGIS) | height attributes | City of Philadelphia License, "Public Use; Free" | **verify the terms** | no |
| Philadelphia Building 3D Models (PASDA 2008/2010/2015) | building models | not read | **verify** | no (format unknown) |
| Aerial photography 2022 / 2023, Land Cover 2018 (PASDA) | lawns, parking, trees | City of Philadelphia License | **verify** | no |

Hosts the environment does not allow were not reachable, so **no City / LiDAR file has been downloaded or used**: those
readers (`lidar.py`, `footprints.py`, `raster.py`) are tested on synthetic files only (`tools/test_twin.py`) and have never
seen a real file. `python3 tools/twin.py check` shows the hosts, `plan` writes `docs/twin/ta1/manual_downloads.md` with
the exact file names and the area in every coordinate system, `fetch` downloads the LiDAR tiles when `rockyweb.usgs.gov`
is reachable, `build` derives the layers (`tools/twin/derive.py`) and builds the pack source, `pack` makes the `.pck`.
`convert.py --twin source/twin/derived` then replaces the rule-based heights / roofs / trees by the measured ones
(marked `hs` 3 = LiDAR, 4 = City footprint; trees source 3).

### One coordinate system

Everything meets in the game's local frame (x east, z south, equirectangular around 40.1315 N, -75.012 E - the frame
`convert.py` and `dem_build.py` already use). `tools/twin/crs.py` converts WGS84, UTM 18N (EPSG:26918, USGS) and the City's
Pennsylvania South State Plane in US feet (EPSG:2272) to lat/lon first and then to the local frame (never by adding an
offset), and gives the USGS tile names. Tested against `dem_fetch.utm18` to 1 mm, round trips to 1 mm, and against the real
tile names of the USGS listing. The map bounds are read from the PBF header (40.054..40.209 N, -75.058..-74.966 W; the
nodes stretch a little beyond, 40.031..40.215 N, -75.118..-74.888 W).

### The street objects of OSM (`StreetObjects`, converter lists `fe` / `ob`)

Fences (chain-link with posts, rails and wires), walls, hedges, retaining walls, guard rails, jersey barriers and
handrails block (collision) and are drawn by kind; street lamps, bollards, gates, benches, post boxes, bins, bike racks,
fire hydrants, yield signs, traffic signs, bus stops, flag poles with a flag, picnic tables; **speed bumps / humps / tables /
cushions** (raised, with collision); **stairs** (`highway=steps`: treads and risers following the ground). The mapped data
is small (74 fence pieces, 91 hydrants, 41 benches, 38 bumps, 145 gates, 6 lamps ...): the street lamps along streets and the
utility poles stay rule-based.

### Bridges: over and under

A bridge deck was always a separate solid with piers; what was missing was the road *under* it: the 1 m DEM is bare earth
and is interpolated across a bridge, so a road under an overpass ran up a 5 m embankment to the deck (Woodhaven Road /
Thornton Road: ground 28.5 m, deck 34 m, DEM 34 m under the deck). `convert.underpass_cuts` finds every ground road or
path that passes under a deck with less than 4.6 m of clearance and cuts the ground in a corridor along it down to the
road's own level (a line between the lowest ground 18 m outside the filled stretch on either side). 24 underpasses map
wide; 23 places had no room (a low culvert, an approach road) and were left alone. Test: a car on the deck and one on the
street drive through the same spot at the same time.

### TA-1, the test area (500 x 500 m)

Chunks (8,13) (9,13) (8,14) (9,14): local x 2000..2500, z 3250..3750, **Woodhaven Road / Thornton Road, Somerton, ZIP
19116** (40.0978..40.1023 N, -74.9885..-74.9826 W; UTM 18N E 500 980..501 481, N 4 438 614..4 439 112; State Plane ft
x 2 740 871..2 742 565, y 290 567..292 254). A motorway overpass, a stream, woods, rows of houses and apartments with a
parking lot, 262 buildings. `docs/twin/ta1/report.md` lists what is real and what is reconstructed in it (82 % of the
heights mapped, 16 % guessed, 0 trees mapped, 80 % of the road widths a class default).

### Map packs (`MapPacks`, `tools/make_pack.gd`)

The detail of an area lives in its own `.pck` (`packs/twin_ta1.pck`, 98 KB today): `manifest.osmc` (area, sources,
licences, provenance) and the area's chunks, which replace those of the base map in `WorldData.load_chunk`. Packs are read
from `user://packs/` (on Android `.../Android/data/com.example.phillysandbox/files/packs/`, so a bigger one can be put there
by hand) and from the APK (`res://packs/`, copied to `user://packs/` first). **Rebuild the pack after every `convert.py`**
(`twin.py build && twin.py pack`): the test fails when the shipped pack is out of date.

### Streaming, LOD, instancing, occlusion

Already in the game and now checked by tests: chunks are prepared on worker threads (3 jobs) and installed on the main
thread within 4 ms per frame; terrain and buildings have two LODs switched at 320 m; trees and parked cars are
`MultiMesh`es; at most 6 mesh draws per chunk. New: `OccluderInstance3D` per chunk with boxes for big, nearly rectangular
buildings (inside the walls, below the roof; off on the low graphics preset).

### Not done / honest limits

- No LiDAR, City footprint, 3D model, aerial photo or land-cover file was available, so tree positions, building roofs,
  road widths, lawns and parking are still rule-based reconstructions (see the numbers above), and the City's 3D models
  were not examined at all (their format is unknown). The importers exist and are tested on synthetic data only.
- Roads, sidewalks and curbs keep their generated widths (2 m sidewalk, 12 cm curb); the OSM `footway=sidewalk` ways
  (1 244) are not used yet.
- Terrain stays at 3.9 m cells; a 1 m lattice for TA-1 (the DEM has it) is the next step for the pack.
- Power lines (573 pylons mapped) are not drawn.

## Physics notes

- Collision per chunk: a `HeightMapShape3D` over the terrain lattice (surface 16 cm above the drawn ground, see
  stage 14) + one trimesh of building walls, curbs, bridge decks and tunnels.
- `VehicleBody3D` drives toward +Z for positive `engine_force`; `Car` negates it so the nose is -Z.
- Camera has a ray against layer 1 so buildings don't block the view.

## Performance design

- Chunk streaming (radius 3 chunks, unload at 4.5), one chunk built per frame; terrain tiles are read lazily
  (700-tile cache) and the whole terrain is 8.4 KB per chunk (APK +~11 MB).
- Chunk build time on a worker thread: mean 36 ms, worst 125 ms (desktop); the ground costs 6 % of the frame's
  triangles.
- Per chunk only 3–4 meshes / draw calls: ground+roads+markings, buildings (hi + lo LOD, switched
  by `visibility_range` at 320 m), props.
- Mobile renderer, per-vertex shading, no shadows, distance fog hides pop-in.

## Known limitations / TODO

- Rendering is not tested headlessly: look/feel and FPS on a real phone are unverified.
- Driving values (power, grip, steering) are first guesses; tune in `scripts/actors/car.gd`.
- No car-vs-pedestrian interaction; NPC cars have no right-of-way logic at unsignalised junctions.
- Night: lit windows and lamps are fake (texture / emissive), only the player's headlights cast light.
- Occlusion culling uses boxes for big rectangular buildings only (stage 23); its effect on a phone is unmeasured.
- Multipolygons: outer rings are joined end to end, holes (courtyards, islands) are ignored.
- Cull mode is disabled on the city materials (OSM footprints have no guaranteed winding).
