# ONE MILE CRASH — Development Plan (20 stages)

Every stage follows the same template: **Objectives · Files & systems · Implementation · Integration ·
Testing & validation · Known limitations · Completion criteria.**
Common completion criteria for *every* stage (not repeated below):
- all earlier regression tests pass headless; Android debug APK exports and launches in the build environment;
- `PROJECT_STATUS.md` updated honestly (implemented vs placeholder vs planned);
- debug geometry, if any, lives only in `tests/` or `scenes/dev/` and is labelled as such;
- new assets are listed in `ASSET_LICENSES.md`;
- commit pushed to the development branch.

Performance on real hardware (Galaxy S23 class) can only be measured by the project owner on a device;
each stage from Stage 1 ships an on-screen FPS / frame-time / physics-time overlay to make that easy.

---

## Stage 1 — Project foundation and Android pipeline
- **Objectives:** a clean Godot 4 project that builds an Android APK; module skeleton; test harness.
- **Files & systems:** `project.godot`, `export_presets.cfg`, `src/core/*` (Game, Events, Log, Settings stub),
  `scenes/boot.tscn`, `src/graphics/perf_monitor.gd`, `tests/run_tests.gd`, `tools/build_apk.sh`, `.gitignore`.
- **Implementation:** pin Godot version, Mobile renderer, Jolt physics, 60 Hz physics, input map, layer/mask
  naming (world, vehicle, parts, debris, driver, triggers), folder structure from the spec, boot scene with
  version label and perf overlay.
- **Integration:** autoload order defined; signal bus contract documented.
- **Testing:** headless test runner exits non-zero on failure; APK export script verified.
- **Known limitations:** no gameplay yet.
- **Completion:** APK installs and shows the boot screen + overlay; test runner green.

## Stage 2 — Data model, save system, progression rules
- **Objectives:** data-driven definitions and persistent progress.
- **Files:** `src/core/save_service.gd`, `src/core/progression.gd`, resource scripts `VehicleDefinition`,
  `LevelDefinition`, `PaintPalette`, `SurfaceDefinition`; `data/paints.tres` (10 colours).
- **Implementation:** versioned JSON save, atomic write + backup, migration hook; unlock rules
  (sequential levels, vehicle unlock conditions); settings persistence (seatbelt default, camera, quality).
- **Integration:** all systems read progress only via SaveService/Progression API.
- **Testing:** unit tests for save/load, corruption recovery, migration, unlock logic.
- **Known limitations:** definitions contain placeholder numbers until vehicles/levels exist.
- **Completion:** progress survives app restart (tested headless with simulated restarts).

## Stage 3 — Vehicle physics core
- **Objectives:** a realistic, drivable vehicle simulation.
- **Files:** `src/vehicle/*` (vehicle_body, wheel, tire_model, powertrain, steering, brakes, vehicle_controller),
  `scenes/dev/physics_testbed.tscn` (labelled debug ground and debug-box vehicle body).
- **Implementation:** RigidBody3D chassis, raycast/shapecast suspension, tire slip model with load
  sensitivity, torque curve, automatic gearbox, differentials (FWD/RWD/AWD), ABS-lite, speed-sensitive steering,
  anti-roll bars, aero drag/rolling resistance; keyboard + scripted autopilot input.
- **Integration:** parameters come from `VehicleDefinition`.
- **Testing:** automated: 0–100 km/h time, top speed, 100–0 braking distance, skidpad lateral g, stability at
  200 km/h straight — compared to the definition targets within tolerances.
- **Known limitations:** debug body shape only; no touch input yet.
- **Completion:** the reference SUV definition hits target figures within ±10 %.

## Stage 4 — Touch input, driving cameras, HUD
- **Objectives:** playable on a phone.
- **Files:** `src/input/*`, `src/camera/*`, `src/ui/hud.gd`, `scenes/ui/hud.tscn`.
- **Implementation:** touch layouts (buttons; optional tilt), dead-zones, steering smoothing and assists;
  chase / close / hood / cockpit cameras with collision avoidance; speedometer, progress bar stub, restart.
- **Integration:** Input router feeds Vehicle controller; HUD listens to Events.
- **Testing:** simulated touch events in tests; camera clipping checks; screenshot review at phone resolutions.
- **Known limitations:** touch feel must be verified by the owner on device.
- **Completion:** the testbed is drivable via touch in the APK.

## Stage 5 — Asset pipeline and first production vehicle (large SUV)
- **Objectives:** a reproducible import pipeline and the first real vehicle.
- **Files:** `tools/validate_vehicle_asset.*`, import post-processor script, `ASSET_LICENSES.md`,
  `assets/vehicles/suv_fullsize/*`, `data/vehicles/suv_fullsize.tres`, vehicle template scene.
- **Implementation:** glTF naming conventions, auto-generated collision hulls, PBR material set
  (paint with clearcoat, chrome, rubber, glass, plastics), paint colour parameter, LOD meshes, basic interior,
  driver seat anchor. Licensing record for every file.
- **Integration:** replaces the debug body of Stage 3 for this vehicle; physics unchanged.
- **Testing:** validator test; triangle/material/draw-call budget check; rendering screenshots.
- **Known limitations:** model quality depends on available licensed/created assets — reported honestly.
- **Completion:** the SUV is drivable in the APK with its production model and paint switching.

## Stage 6 — Impact detection and mechanical damage
- **Objectives:** crashes affect how the car drives.
- **Files:** `src/damage/impact_sensor.gd`, `damage_model.gd`, `mechanical_damage.gd`, `scenes/dev/crash_lab.tscn`.
- **Implementation:** contact impulse aggregation, energy → zone damage (front, rear, sides, roof, per-wheel
  corners), wheel misalignment, suspension loss, steering offset/failure, engine and drivetrain damage,
  persistent per run, full reset API.
- **Integration:** feeds Vehicle physics multipliers; emits impact events for audio/VFX/replay.
- **Testing:** barrier tests at 30/60/100/150 km/h with expected damage ranges; drivability after mild crashes.
- **Known limitations:** no visual deformation yet.
- **Completion:** a hit front-left wheel produces measurable pull and handling change, reproducibly.

## Stage 7 — Visual deformation
- **Objectives:** localized crumpling of body panels.
- **Files:** `src/damage/deformation_grid.gd`, `deformation.gdshader`, collider adjustment.
- **Implementation:** displacement lattice, falloff, per-zone stiffness and rigid cabin limits, texture upload,
  vertex shader with approximate normal correction, collider shrink, per-class tuning.
- **Integration:** driven by Damage model; reset on restart.
- **Testing:** deformation depth vs impact energy curves; no vertex explosions; GPU cost measurement in editor.
- **Known limitations:** lattice resolution limits detail (no tearing metal); documented.
- **Completion:** front, side, rear and roof impacts show plausible localized crumple on the SUV.

## Stage 8 — Detachable components and glass
- **Objectives:** parts break off; glass cracks and shatters.
- **Files:** `src/parts/detachable_part.gd`, `glass_panel.gd`, `debris_pool.gd`, glass shader, shard particles.
- **Implementation:** part health, hinge stage for doors/hood, detach to pooled rigid bodies, wheel detachment
  tied to mechanical damage, debris caps and cleanup, crack masks and shatter.
- **Integration:** Damage model → parts; detached wheel removes that wheel from physics.
- **Testing:** detachment thresholds, pool reuse, no leaks over 50 crashes.
- **Completion:** doors, bumpers, hood, wheels and windows behave correctly in crash-lab scenarios.

## Stage 9 — Rollover and crash dynamics tuning, vehicle classes
- **Objectives:** convincing rollovers and class-dependent crashes.
- **Files:** class profiles in data, roof crush zone, crash benchmark suite.
- **Implementation:** CoM/inertia per class, rollover and ramp tests, stuck/upside-down detection
  (no auto-fail; player restarts), class stiffness profiles (sedan, sports, muscle, pickup, SUV, heavy).
- **Testing:** benchmark scenes: barrier, pole, ramp rollover, T-bone; metrics logged and compared.
- **Completion:** SUV rolls more readily than a sports car under identical lateral inputs; benchmarks stable.

## Stage 10 — Driver character and driving animation
- **Objectives:** a seated, animated humanoid driver.
- **Files:** `assets/characters/driver/*`, `src/driver/driver.gd`, `driver_ik.gd`.
- **Implementation:** licensed/created humanoid (CC0 or own), seated pose, hands on wheel via IK, head and body
  reaction to g-forces, seatbelt mesh visible when belted, per-vehicle seat anchors.
- **Testing:** pose correctness in all vehicle seats (screenshots), no clipping in cockpit camera.
- **Completion:** driver visible and animated in the SUV in the APK.

## Stage 11 — Ragdoll, seatbelt restraint, ejection
- **Objectives:** physical driver behaviour in crashes.
- **Files:** `src/driver/ragdoll.gd`, `seatbelt.gd`, `ejection.gd`, interior colliders.
- **Implementation:** PhysicalBoneSimulator3D setup, animation→ragdoll blending, belt constraints,
  windshield interaction (break glass from inside), ejection conditions, ground/obstacle interaction,
  stability safeguards at high speed.
- **Testing:** belted vs unbelted barrier tests; no explosions/tunnelling at 150 km/h; bone count cost.
- **Completion:** unbelted severe frontal crash can eject the driver; belted driver stays in the seat.

## Stage 12 — Slow motion and replay
- **Objectives:** cinematic crash replays.
- **Files:** `src/replay/*`, replay UI.
- **Implementation:** ring-buffer recorder (chassis, wheels, parts, driver bones, events), playback with
  interpolation, scrubbing, speed control, 4+ camera perspectives (chase, orbit, trackside, driver, free),
  automatic slow-mo on severe impact.
- **Testing:** memory budget, record/playback fidelity tests, no state leakage back into gameplay.
- **Completion:** after a crash the player can watch it from multiple angles in slow motion.

## Stage 13 — Level framework and Level 1 (crash-test course)
- **Objectives:** a complete playable mile.
- **Files:** `src/level/*`, `data/levels/level_01.tres`, `scenes/levels/level_01.tscn`, terrain chunk tools,
  obstacle library (barriers, ramps, poles, crash walls, cones).
- **Implementation:** start/finish, progress, final completion rule, unlock on finish, chunked terrain,
  surface types, lighting setup.
- **Testing:** autopilot completes the course; finish detection with damaged/rolling vehicles; course length check.
- **Completion:** Level 1 playable start to finish; completion unlocks Level 2 in the save.

## Stage 14 — Menus and garage
- **Objectives:** full game flow.
- **Files:** `src/garage/*`, `src/ui/menus/*`, scenes for main menu, garage, level select, results, pause.
- **Implementation:** 3D garage preview with orbit, 10 paint colours, locked/unlocked display with unlock
  conditions, seatbelt toggle, level select, quick vehicle switch and restart from run, results screen.
- **Testing:** UI flow tests, state reset (vehicle fully restored) checks.
- **Completion:** boot → menu → garage → level → crash → switch vehicle → retry works in the APK.

## Stage 15 — Vehicle roster (to 12–15 vehicles)
- **Objectives:** the full initial roster.
- **Implementation:** sedans, sports cars, muscle cars, pickups, SUVs, distinctive classes (e.g. van, box
  truck, hot hatch); each with production model, data, class profile, driver seat, LODs, licensing; unlock tree.
- **Testing:** per-vehicle performance targets and crash benchmarks; asset validator for all.
- **Known limitations:** the count actually delivered depends on asset availability — reported per vehicle.
- **Completion:** every roster vehicle passes the validator and benchmarks and is selectable in the garage.

## Stage 16 — Levels 2–5 (desert, mountain, forest, snow & ice)
- **Implementation:** themed terrain, materials, scenery, obstacles (cacti, rocks, dunes, slopes, logs,
  fallen trees, ice patches), surface friction, lighting/sky per theme.
- **Testing:** autopilot completion, length checks, draw-call/triangle budgets per level.
- **Completion:** levels 2–5 playable and unlockable in sequence.

## Stage 17 — Levels 6–10 (industrial, canyon, countryside, abandoned highway, extreme final)
- Same structure as Stage 16; final level combines the hardest obstacle types.
- **Completion:** all 10 levels playable and unlockable in sequence.

## Stage 18 — Audio and visual effects
- **Implementation:** engine audio (RPM/load layers), tires/skid, impacts by energy and material, glass,
  metal scrape, wind; sparks, dust per surface, smoke/steam from damaged engines, debris; all pooled; mix buses
  and volume settings.
- **Testing:** voice/particle caps, no allocation spikes during crashes.
- **Completion:** every crash and surface has appropriate sound and VFX.

## Stage 19 — Graphics settings and Android performance
- **Implementation:** quality presets (Low/Medium/High), resolution scale, shadows, LOD distances, debris and
  ragdoll caps, physics budgets; profiling and optimization of draw calls, materials, physics; thermal
  throttling considerations; optional GDExtension only if justified by profiling.
- **Testing:** automated perf scenes with logged frame times; owner-reported device measurements.
- **Completion:** documented measurements per preset on real hardware (owner-supplied), budgets met or gaps listed.

## Stage 20 — Monetization, release hardening
- **Implementation:** Google Play Billing plugin, non-consumable "unlock all vehicles", acknowledgement,
  restore, purchase verification (see Risk R7), test provider kept out of release builds; release signing, AAB,
  privacy policy needs, credits/licence screen, crash-free regression pass of all stages.
- **Testing:** Play Console license testers / internal testing track (requires owner's Play Console account).
- **Completion:** release AAB builds; purchase flow verified with Google test cards on internal track.

---

## Key technical risks

| # | Risk | Impact | Mitigation |
|---|---|---|---|
| R1 | **Hybrid deformation** looks "rubbery" or shallow compared to soft-body sims; lattice resolution limits detail; normals after displacement are approximate. | Visual quality | Panel-level stiffness, rigid cabin limits, crease normal-map blending, per-class tuning; honest labelling as hybrid. |
| R2 | **Ragdoll inside a fast-moving vehicle**: tunnelling, joint explosions, jitter at 100+ km/h; cost of ~15 bodies. | Stability, FPS | Keep driver kinematic until a crash threshold; Jolt; CCD on key bones; velocity clamps; bone count per quality preset. |
| R3 | **Replay**: physics is not deterministic, so re-simulation would diverge. | Feature design | State-recording playback (designed in), bounded buffer ~20 s, quantised transforms. |
| R4 | **Android performance**: physics of chassis + debris + ragdoll + shadows on mobile GPU; thermal throttling in long sessions. | FPS | Pools and caps, simplified colliders, quality presets, overlay from Stage 1, device measurements by the owner. |
| R5 | **No device access for me**: I can build and test headless and render screenshots, but cannot feel touch controls or measure real FPS. | Validation | Owner tests each APK; perf overlay; optional log export from the app. |
| R6 | **Asset licensing and quality**: photoreal licensed car models without branding are scarce; free models often carry trademarks or "editorial" licences; I cannot model photoreal cars at AAA level procedurally. Network allow-list may block asset sites. | Visual quality, legal | License registry and validator; fictional designs; CC0 sources where reachable; budget for purchased/commissioned vehicles and driver if owner chooses; never pass off placeholders as content. |
| R7 | **Purchase verification**: robust verification needs a server using the Google Play Developer API. | Security | Decide at Stage 20: small verification backend (recommended) vs client-side signature check (weaker). |
| R8 | Godot/Jolt version changes (Jolt integration is recent). | Regressions | Pin version in Stage 1; upgrade only deliberately with full regression run. |
| R9 | Scope: 10–15 vehicles × detailed models + 10 levels is very asset-heavy. | Schedule | Data-driven systems so content scales; roster count reported honestly in Stage 15. |
