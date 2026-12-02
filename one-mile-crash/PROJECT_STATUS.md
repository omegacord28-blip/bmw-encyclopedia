# ONE MILE CRASH — Project Status

Last updated: 2026-12-02

## Current state
**No game code exists yet.** Only planning documents have been written.
Stage 1 has **not** started and will start only on explicit instruction.

## Repository findings (2026-12-02)
- Repository `bmw-encyclopedia` contains a native Kotlin/Jetpack Compose Android app (BMW encyclopedia),
  Gradle build, `tools/*.py` data validators, and a GitHub Actions workflow `.github/workflows/build-apk.yml`
  for that app.
- **No Godot project exists** (no `project.godot` anywhere on the development branch).
- Decision: the game lives in its own directory `one-mile-crash/` so it does not interfere with the existing app
  or its CI workflow. It can be moved to a dedicated repository later without code changes.
- No Godot editor or Android export templates are installed in the build environment; they will be set up in Stage 1.

## Stage progress
| Stage | Title | Status |
|---|---|---|
| 0 | Specification & plan | ✅ Done (documents only) |
| 1 | Project foundation & Android pipeline | ⏳ Waiting for authorization |
| 2–20 | see DEVELOPMENT_PLAN.md | Planned |

## Implemented features
None.

## Placeholders / prototypes in the codebase
None.

## Tests
None yet. Test harness is planned for Stage 1.

## Assets
None imported. `ASSET_LICENSES.md` will be created in Stage 1/5.

## Blockers / open decisions for the owner
1. **Vehicle and driver art sourcing** (Risk R6): I can create procedural/Blender-scripted models and use CC0
   assets where the network allows; photoreal-level vehicles may need purchased or commissioned assets.
   Decision needed by Stage 5.
2. **Purchase verification backend** (Risk R7): needed by Stage 20.
3. **Device testing**: real-hardware FPS and touch feel must be checked by the owner with each APK.
4. **Google Play Console account** for billing tests and release (Stage 20).

## Next step
Await "Stage 1" authorization.
