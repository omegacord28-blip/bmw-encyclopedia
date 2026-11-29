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
| 11 | Car damage / fire / explosions, player health and death, repair shops (respray), pharmacies, hospitals | **done (this commit)** |

## Data pipeline (Python 3, stdlib only)

```bash
cd philly-game
python tools/fetch_osm.py --bbox 40.040,-75.070,40.060,-75.040 --out raw/osm.json   # south,west,north,east
python tools/convert.py raw/osm.json --out data/world
python tools/test_convert.py                                                         # unit tests
```

`data/world/` currently holds a **synthetic** sample city (`tools/make_sample.py`),
because the Overpass API could not be reached from the sandbox that generated it.
The game shows "SYNTHETIC SAMPLE DATA" while `meta.synthetic` is true.
Running the two commands above with real data overwrites it.

Output format (JSON text, `.osmc`): see the docstring in `tools/convert.py`.
Local metres, x = east, z = south, origin = bbox centre; chunks are 250×250 m
(`c_<cx>_<cz>.osmc`, `cx = floor(x/250)`). Per chunk: buildings (`h` wall height,
`rh`/`r` roof), roads (`w` width, `l` lanes, `o` oneway, `sw` sidewalk, `j` junction
vertices, `k` OSM node ids for the road graph), areas, rails, signals (with `g`
intersection group for synced cycles), stop signs, crossings, POIs.
Building height = `height` → `building:levels × 3.2 m` → 7 m. Road width = `width`
→ `lanes × 3.5 m` (min 5–6 m).

## Running

1. Install Godot 4.3+. Open `philly-game/project.godot`, let it import, press F5.
2. Desktop: WASD walk / drive (W gas, S brake+reverse, A/D steer), F enter/exit car,
   C change camera (near / far / first-person-hood), hold right mouse to orbit.
   Touch: left stick moves (steers in the car), right stick orbits the camera on foot,
   GAS / BRAKE buttons in the car, Enter/Exit button appears next to the car, Cam button.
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

## Physics notes

- Collision per chunk: one flat slab at road height (y=0.16) + one trimesh of building walls.
- `VehicleBody3D` drives toward +Z for positive `engine_force`; `Car` negates it so the nose is -Z.
- Camera has a ray against layer 1 so buildings don't block the view.

## Performance design

- Chunk streaming (radius 3 chunks, unload at 4.5), one chunk built per frame.
- Per chunk only 3–4 meshes / draw calls: ground+roads+markings, buildings (hi + lo LOD, switched
  by `visibility_range` at 320 m), props.
- Mobile renderer, per-vertex shading, no shadows, distance fog hides pop-in.

## Known limitations / TODO (stage 1)

- Rendering is not tested headlessly: look/feel and FPS on a real phone are unverified.
- Driving values (power, grip, steering) are first guesses; tune in `scripts/actors/car.gd`.
- No car-vs-pedestrian interaction; NPC cars have no right-of-way logic at unsignalised junctions.
- Night is dark except headlights and signals (no street lamps or lit windows yet).
- Chunk building is on the main thread (hiccups possible on weak phones) → worker thread.
- Occlusion culling is enabled in project settings but no occluders are baked yet.
- Multipolygon buildings: only self-closed outer rings, holes ignored.
- Sidewalks are flat strips under the road layer (no curbs/collision yet).
- Cull mode is disabled on the city material (see `ChunkBuilder.material`).
