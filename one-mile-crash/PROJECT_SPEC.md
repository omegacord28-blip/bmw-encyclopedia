# ONE MILE CRASH — Project Specification

Status of this document: **permanent specification** (v1.0, 2026-12-02).
Changes to requirements must be recorded in the *Change log* at the bottom.
Everything in this file is a **requirement or design decision**, not a statement that something exists.
What actually exists is tracked only in `PROJECT_STATUS.md`.

---

## 1. Core concept

- 3D action-focused vehicle crash game for Android, built in **Godot 4 / GDScript**
  (GDExtension only if profiling proves GDScript is the bottleneck and the gain is justified).
- Visual inspiration: the crash spectacle of soft-body simulators, **optimized for smartphones**.
  The game uses a **hybrid damage model**, *not* a full soft-body (node-beam) simulation, and must never be
  described as one.
- Each level is a course of ≈ **1 609 m (one mile)**, primarily straight in direction.
- The player drives at high speed through increasingly difficult obstacles. Crashes are a central feature.
- Reaching the finish line unlocks the next level. Damage alone never ends a run.
- Goals: entertaining, visually convincing, replayable, distributable.

## 2. Vehicle physics and damage (hybrid model)

Required:
- Realistic mass, acceleration, braking, steering, suspension (per-vehicle data).
- Collision-based localized body deformation (crumpling hood, fenders, bumpers, panels).
- Detachable doors, bumpers, hood, wheels and other suitable parts.
- Breakable windshield and windows.
- Suspension damage and wheel misalignment (toe/camber offsets).
- Steering failure and drivetrain/engine damage.
- Rollover physics.
- Vehicle stays drivable while its mechanical state allows.
- Different crash behaviour per vehicle class (stiffness, mass distribution, part strength).
- Damage persists for the whole run; reset on restart or garage entry.

Technique: collision impulses → damage energy → (a) visual deformation of meshes, (b) detachable rigid-body
components, (c) mechanical damage state that feeds back into the vehicle controller.

## 3. Driver and ragdoll

- Every vehicle has a seated, skinned 3D humanoid driver (no primitive-shape stand-in in the final game).
- Skeletal animation while driving (steering hands, head motion), switchable to physical ragdoll.
- Seatbelt toggle before each run. Belted: restraint behaviour (pelvis/torso held by the belt).
  Unbelted: possible ejection in severe crashes.
- Physical interaction with windshield, interior, obstacles and ground.
- Slow-motion crash sequences; replay with multiple camera perspectives.

## 4. Vehicles and garage

- Initial roster ≈ 10–15 vehicles: sedans, sports cars, muscle cars, pickups, large SUVs, other distinctive classes.
- Includes a large American full-size SUV whose proportions and driving characteristics are *inspired by* a
  2015 full-size 3.5 L twin-turbo V6 SUV (Ford Expedition 3.5 EcoBoost class): ≈ 2 600 kg, ≈ 365 hp,
  ≈ 420 lb-ft, 4WD, body-on-frame, high CoM. Fictional name and design, no badges.
- **No protected brands, logos, names or copied designs** without authorization. All vehicles are fictional.
- Garage: select unlocked vehicles, detailed 3D preview, 10 predefined paint colours, start selected level,
  quick vehicle switch after a crash.
- Vehicles are always fully restored on restart / garage entry.
- **Out of scope:** repairs, repair costs, mechanical tuning, upgrades.

## 5. Levels and environments

- 10 initial levels, ≈ 1 609 m each, mainly straight direction; architecture must allow adding more later.
- Themes: 1 Crash-test course · 2 Desert · 3 Mountain · 4 Forest · 5 Snow & ice · 6 Industrial · 7 Canyon ·
  8 Countryside · 9 Abandoned highway · 10 Extreme final course.
- Each: terrain, lighting, materials, scenery, obstacles, collision geometry, surface types.
- Sequential unlocking on completion.

## 6. Gameplay

- Touch steering, throttle, brake (responsive, configurable).
- Camera modes (chase, close chase, hood, cockpit; replay cameras).
- HUD: speedometer, progress along the mile, restart button, quick vehicle switch.
- Finish-line detection. **Completion rule (initial definition, refined in Stage 13):** the vehicle chassis
  (main body) crosses the finish plane, moving forward, with the run not already ended by the player.
  Severe damage does not prevent success.
- Crash replay and slow motion.
- Automatic progress saving. Unlockable vehicles and levels via gameplay.

## 7. Monetization

- Every vehicle obtainable through normal gameplay.
- One-time **$4.99** non-consumable IAP "Unlock all vehicles". Not a subscription. Does **not** unlock levels.
- Google Play Billing; purchases must be verified, acknowledged and restorable.
- Development uses a clearly separated **test entitlement provider** (debug builds only, visibly labelled).
  A real payment is never simulated as completed.

## 8. Graphics and asset quality

- Detailed vehicle models with interiors where visible, PBR materials, proper lighting/shadows,
  believable terrain, convincing VFX, consistent quality, optimized geometry and textures.
- Debug geometry only in isolated technical tests, clearly labelled, never shipped as content.
- Missing production assets are **reported**, never silently replaced by cubes/cylinders.
- No claim that a model, animation, texture or system exists unless it was actually created or imported.

## 9. Android

- Primary platform Android; reference device Samsung Galaxy S23 class (Snapdragon 8 Gen 2, Adreno 740).
- Stable gameplay, responsive touch, efficient physics, adjustable graphics quality, low draw calls, LOD,
  simplified collision, minimal runtime allocation.
- Aim 30–60 FPS where feasible; **performance must be measured on real hardware**, never assumed.
- Android export must keep working at every stage.

## 10. Architecture and engineering standards

### 10.1 Engine and platform decisions
| Item | Decision |
|---|---|
| Engine | Godot 4.x stable, GDScript. Target ≥ 4.4 (built-in Jolt); exact patch version pinned in Stage 1 and never changed silently. |
| Renderer | **Mobile** (Vulkan) as default; Compatibility (GLES3) kept loadable as a fallback for weak devices. |
| 3D physics | **Jolt Physics** (better stacking, joints and performance than Godot Physics for many debris bodies and ragdolls). |
| Physics rate | 60 Hz fixed; wheel/suspension sub-steps inside the vehicle script if needed. |
| Android | arm64-v8a, min SDK per Godot template, target SDK per current Play requirements; debug APK per stage, release AAB at Stage 20. |
| Third-party plugins | Only Google Play Billing plugin (official godot-sdk-integrations) at Stage 20. No other plugins without written justification. |

### 10.2 Folder structure (planned)
```
one-mile-crash/
  project.godot
  export_presets.cfg
  PROJECT_SPEC.md  DEVELOPMENT_PLAN.md  PROJECT_STATUS.md  ASSET_LICENSES.md
  addons/                       (none until justified)
  assets/
    vehicles/<id>/              glTF source, textures, license.json
    characters/driver/
    environments/<theme>/
    audio/  vfx/  ui/  fonts/
  data/
    vehicles/<id>.tres          VehicleDefinition
    levels/<id>.tres            LevelDefinition
    paints.tres                 PaintPalette (10 colours)
    surfaces/<id>.tres          SurfaceDefinition (friction, sound, particles)
  src/
    core/        autoloads: Game, SaveService, Settings, Events (signal bus), Log
    vehicle/     vehicle_body.gd, wheel.gd, tire_model.gd, powertrain.gd, steering.gd, vehicle_controller.gd
    damage/      impact_sensor.gd, damage_model.gd, mechanical_damage.gd, deformation_grid.gd, deformation.gdshader
    parts/       detachable_part.gd, glass_panel.gd, debris_pool.gd
    driver/      driver.gd, driver_ik.gd, ragdoll.gd, seatbelt.gd, ejection.gd
    camera/      camera_rig.gd, camera_modes/*.gd
    replay/      replay_recorder.gd, replay_player.gd, replay_cameras.gd, slowmo.gd
    level/       level_manager.gd, course.gd, finish_line.gd, obstacle.gd, terrain_chunk.gd
    garage/      garage.gd, vehicle_preview.gd
    ui/          hud.gd, menus/*.gd
    input/       touch_controls.gd, input_router.gd
    audio/       engine_audio.gd, impact_audio.gd, audio_bus.gd
    vfx/         sparks, dust, smoke, glass shards (pooled)
    monetization/ entitlement_service.gd, providers/test_provider.gd, providers/play_billing_provider.gd
    graphics/    quality_settings.gd, perf_monitor.gd
  scenes/        boot, main_menu, garage, level_<n>, vehicle templates, test scenes (tests/ only)
  tests/         headless test runner + per-stage suites + crash-test benchmark scenes
  tools/         build_apk.sh, asset import/validation scripts
```

### 10.3 System boundaries (each a separate module with a documented API)
| System | Responsibility | Talks to |
|---|---|---|
| Vehicle physics | RigidBody3D chassis + raycast wheels, tire model, suspension, powertrain, brakes | reads `MechanicalDamage` multipliers |
| Vehicle controller | Converts input (touch/keyboard/autopilot) into throttle/brake/steer with assists | Input router, Vehicle physics |
| Damage model | Impact detection, energy → damage distribution per zone | Deformation, Parts, Mechanical damage, Audio/VFX via Events |
| Deformation | Displacement grid per vehicle, vertex shader, collider shrink | Damage model |
| Detachable parts | Part health, joints, detach → pooled rigid body | Damage model, Replay |
| Driver / ragdoll | Animated driver, physical bones, seatbelt, ejection | Vehicle (accelerations), Replay, Camera |
| Garage | Vehicle selection, paint, preview, start level | SaveService, Entitlements, Level manager |
| Level management | Load course, start/finish, progress, completion, unlocks | SaveService, HUD |
| Save/progress | Versioned save file, atomic writes, migration | all (via API only) |
| Camera & replay | Camera modes, recording ring buffer, playback, slow motion | Vehicle, Parts, Driver |
| Input | Touch layouts, keyboard (dev), test autopilot | Vehicle controller |
| Audio & VFX | Engine, tires, impacts, glass, sparks, dust, smoke — pooled | Events |
| Monetization | Entitlement interface + providers | Garage, SaveService |
| Graphics/performance | Quality presets, LOD distances, shadows, resolution scale, FPS monitor | all render nodes |

Rules: systems communicate through typed APIs or the `Events` signal bus, never by reaching into each other's
child nodes. Vehicles and levels are **data-driven** (`Resource` definitions); adding a vehicle or level must
not require code changes.

### 10.4 Key technical designs (planned, to be validated in their stages)
- **Vehicle**: custom raycast-wheel vehicle on `RigidBody3D` (not `VehicleBody3D`) for full control of
  tire forces, misalignment, wheel loss and per-wheel damage. Simplified slip-based tire model with
  load sensitivity and per-surface friction. Engine torque curve + automatic gearbox + differential (FWD/RWD/AWD).
- **Deformation**: per vehicle a coarse 3D displacement lattice (≈ 6×4×12 nodes) in vehicle-local space.
  Impacts push lattice nodes along the impact direction with falloff, clamped by per-zone stiffness and
  rigid limits (cabin cage). Lattice is uploaded to a small texture; a vertex shader on all body panels
  displaces vertices by trilinear sampling (no CPU mesh rebuild, shadows deform too). Collision is a compound
  of convex hulls whose positions/scales are adjusted from the same lattice (cheap approximation).
- **Parts**: attached parts are child meshes with health; on break they are replaced by a pooled
  `RigidBody3D` with inherited linear/angular velocity. Doors/hood may first go through a hinged stage
  (`HingeJoint3D`) before full detachment. Hard caps on simultaneous debris bodies (quality-dependent).
- **Glass**: crack-mask shader driven by impact points; shatter = hide pane + pooled GPU particle shards
  + a few physical shards on high quality.
- **Mechanical damage**: per-wheel toe/camber offset, suspension stiffness/travel loss, wheel bearing drag,
  steering rack offset/failure, engine power multiplier, drivetrain failure (loss of drive to an axle).
- **Driver**: humanoid glTF with standard humanoid bone naming. Driving: animation + IK hands on wheel.
  Crash: `PhysicalBoneSimulator3D` ragdoll (≈ 11–15 bodies). Belted: pelvis and chest constrained to the seat
  with limited-travel spring joints. Unbelted: ejection allowed when deceleration and opening conditions are met
  (windshield broken / door gone). Interior collision uses a few simplified colliders on the vehicle.
- **Replay**: deterministic re-simulation is not reliable with Jolt on mobile, so replay is **recorded state
  playback**: transforms of chassis, wheels, active parts and driver bones at 30 Hz (interpolated) plus
  deformation/glass/detach events, in a ring buffer of the last ≈ 20 s. Physics is paused during playback.
- **Slow motion**: `Engine.time_scale` ramps; physics tick rate unchanged.
- **Save**: JSON in `user://`, schema version field, write to temp + rename (atomic), backup copy.
- **Levels**: course split into ≈ 8 terrain chunks of ≈ 200 m (mesh + `HeightMapShape3D`), obstacles as
  reusable scenes, scenery via `MultiMeshInstance3D` + visibility ranges (HLOD), baked/static lighting where possible.

### 10.5 Asset pipeline and licensing
- Every external asset gets an entry in `ASSET_LICENSES.md` and a `license.json` beside it
  (source URL, author, license, date, modifications). Allowed by default: CC0, CC-BY (with credits screen),
  paid royalty-free licenses that permit game redistribution. Not allowed: unlicensed rips, branded vehicles,
  "editorial use only" models.
- Vehicle glTF naming conventions (enforced by an import validator): `body_*` (deformable panels),
  `det_<part>` (detachable), `glass_<pane>`, `wheel_<fl|fr|rl|rr>`, `col_*` (collision hulls),
  `seat_driver`, `steering_wheel`, `interior_*`, `light_*`.
- Asset generation that I can do inside this environment: procedural/Blender-scripted geometry, procedural
  textures, CC0 downloads where the network allows. Photoreal hero vehicle models may require purchased or
  commissioned assets — this is a recognised project risk (see DEVELOPMENT_PLAN.md, Risks).

### 10.6 Engineering rules
- Each stage preserves all working functionality; regression tests from earlier stages keep passing.
- No rewriting of working systems without a stated reason.
- No stage skipping; no unrelated future work without instruction.
- Placeholders, interfaces and prototypes are reported as such, never as complete features.
- Infeasible requirements are reported with the closest viable alternative, never silently changed.
- Every stage produces: headless tests, a debug APK, an updated `PROJECT_STATUS.md`, a commit.

## 11. Development process
Exactly 20 sequential stages, defined in `DEVELOPMENT_PLAN.md`. Each stage lists objectives, files/systems,
implementation, integration, testing/validation, known limitations, completion criteria.
A stage starts only on explicit instruction from the project owner.

## Change log
- 2026-12-02 — v1.0 initial specification from the master instructions.
