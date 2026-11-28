# Philly Sandbox — open-world city sandbox (Godot 4, Android)

3D city + cars + on foot, set in **Northeast Philadelphia, PA**.
Map data comes **only from OpenStreetMap** (© OpenStreetMap contributors, ODbL).
No third-party game names, logos or assets.

## Roadmap

| Stage | Content | Status |
|---|---|---|
| 1 | OSM → chunks pipeline, static city, fly camera, streaming + LOD | **done (this commit)** |
| 2 | Character, `VehicleBody3D` car, enter/exit, chase camera, touch controls | |
| 3 | Traffic lights (synced per intersection), NPC traffic on the OSM road graph | |
| 4 | Pedestrians, minimap with street names, day/night | |
| 5 | Missions: delivery, timed races | |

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
2. Desktop controls: WASD, Q/E down/up, Shift fast, hold right mouse to look.
   Touch: left stick moves, right stick looks, ▲/▼ change altitude.
3. Android: install the Android export template + SDK, set the keystore in
   *Project → Export → Android*, export. `.osmc` files are included by
   `include_filter` (they use a custom extension on purpose: Godot would import
   `.json` and not ship the raw file).

## Performance design

- Chunk streaming (radius 3 chunks, unload at 4.5), one chunk built per frame.
- Per chunk only 3–4 meshes / draw calls: ground+roads+markings, buildings (hi + lo LOD, switched
  by `visibility_range` at 320 m), props.
- Mobile renderer, per-vertex shading, no shadows, distance fog hides pop-in.

## Known limitations / TODO (stage 1)

- **Not yet run in Godot**: the GDScript was syntax-checked (`gdparse`) but not executed.
  Expect to fix small runtime issues on first launch.
- Chunk building is on the main thread (hiccups possible on weak phones) → worker thread.
- Occlusion culling is enabled in project settings but no occluders are baked yet.
- Multipolygon buildings: only self-closed outer rings, holes ignored.
- Sidewalks are flat strips under the road layer (no curbs/collision yet).
- Cull mode is disabled on the city material (see `ChunkBuilder.material`).
