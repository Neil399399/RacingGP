# RacingGP

A desktop 3D Formula 1-style racing prototype (Godot 4 · GDScript · Forward+).
Goals: high frame rate, low input latency, and no stutter when entering the track.

> Requires **Godot 4.8** (developed and tested on 4.8-stable). Uses Jolt physics, 3D physics interpolation and `CSGShape3D.bake_static_mesh()`.

## Running

1. Open `project.godot` in Godot.
2. Press F5: track select menu → pick a circuit and RWD/AWD → loading screen (background load, environment generation, shader warmup) → press any key to enter the track → five-light start (the lights go out after a random delay; the brakes release when they do).
3. During a session press Esc to pause, then Backspace to return to the menu.
4. You can also open `scenes/race.tscn` and press F6 (uses the test circuit).

## Language

The game is available in **English** and **Traditional Chinese (繁體中文)**.

- Switch at any time with **F2** (also while paused), or with the `EN · 中文` button in the top-right corner of the menu.
- The choice is saved to `user://settings.cfg`. On first launch the game follows the OS language.
- All strings live in `scripts/autoload/i18n.gd`: the English text is the key and `ZH` holds the Chinese translation. Missing keys fall back to English.

## Circuits

The menu has the 24 real circuits of the 2026 calendar plus one test circuit.

- Centrelines come from [bacinger/f1-circuits](https://github.com/bacinger/f1-circuits) (MIT, see `resources/tracks/LICENSE-f1-circuits.md`), converted to metres at real scale. Lengths are within 1% of the official figures.
- To regenerate: `python3 tools/convert_f1_circuits.py f1-circuits.geojson` (style, night race and road width are set at the top of the script).
- The start/finish line is estimated at 60% of the longest straight, so it may not match the real position. Adjust `start_offset` (metres) in the `.tres` file.
- All circuits are flat for now (no elevation); Suzuka's crossover is a flat crossing.
- Surroundings are generated procedurally by style, not copies of real buildings:
  - Permanent circuits: grass, run-off, barriers, trees
  - Street circuits: concrete walls hugging the road and city buildings along the track
  - Desert: sand and palm trees
  - Night races: starry night sky, floodlight-style lighting and trackside lamps
  - All: main grandstand, corner grandstands, pit buildings

## Materials and sky

Track surfaces and the sky use real photo-scanned PBR assets (albedo, normal and roughness maps). All of them are CC0, so they can live in this public repo; see `assets/CREDITS-environment.md`.

| Surface | Asset | Source |
|---|---|---|
| Track asphalt | Asphalt Track | Poly Haven |
| Run-off | Asphalt Pit Lane | Poly Haven |
| Grass (permanent circuits) | Grass 004 | ambientCG |
| Sand (desert) | Aerial Sand | Poly Haven |
| Ground (street circuits) | Concrete Floor 02 | Poly Haven |
| Kerbs, barriers, grandstands, pits (surface detail) | Concrete Floor 02 | Poly Haven |
| Day sky | Kloofendal 48d Partly Cloudy (Pure Sky), 4K HDRI | Poly Haven |
| Night sky | Qwantani Night (Pure Sky), 2K HDRI | Poly Haven |

- `resources/shaders/terrain_pbr.gdshader` maps textures in world XZ (no mesh UVs needed) and breaks up tiling by blending a second rotated, rescaled sample with a low-frequency noise mask, plus large-scale brightness and colour variation.
- `resources/shaders/painted_detail.gdshader` keeps the vertex colours of procedural meshes (red/white kerbs, barrier colours) and adds concrete grain, normals and roughness with a triplanar projection.
- `resources/shaders/hdri_sky.gdshader` draws the equirectangular HDRI. `race.gd` rotates it so the sun in the sky lines up with the `Sun` light and sets the light's elevation to match the HDRI, so shadows agree with the sky. The sun disc is clamped in the sky so ambient light does not count the sun twice.
- To swap a texture, replace the three JPGs in `assets/textures/<name>/` (OpenGL-style normal maps) and adjust `tile_size` (metres per tile) in the matching `resources/materials/*.tres`.

## Controls

| Action | Keyboard | Gamepad / wheel |
| --- | --- | --- |
| Throttle (analog) | W / ↑ | RT |
| Brake (analog) / reverse when stopped | S / ↓ | LT |
| Steer | A D / ← → | Left stick X |
| Shift up / down (switches to manual) | E / Q | RB / LB |
| Automatic / manual gearbox | M | Left stick press |
| RWD / AWD | X | X |
| Chase / T-cam | C | Y |
| Reset onto the track (lap invalidated) | R | Back |
| Electronics tab (TC / BIAS / DZ) | Tab | Right stick press |
| Current tab value −/+ | [ / ] (or - / =) | D-pad ↓ / ↑ |
| Braking line on / off | L | |
| Show / hide HUD | H | |
| Language (English / 中文) | F2 | |
| Pause | Esc / P | Start |
| Back to menu (while paused) | Backspace | B |

All actions are registered in code in `scripts/autoload/input_setup.gd`, so there is no need to set up the InputMap in Project Settings.

## Driving HUD

- Timing card (top left): current lap time, S1/S2/S3 (purple = personal best, green = faster than the previous lap), best and last lap.
- Delta bar (top): time gained or lost against your best lap at the same point on track (±1 s scale).
- Map (top right): coloured by sector, with the car position, current sector and the next corner number (T1, T2…, detected automatically from curvature).
- Dash (bottom): rev lights, TC intervention light, speed, throttle / brake bars, gear, brake bias, auto / manual, delta.
- Electronics panel (bottom right): TC 0–10, brake bias 45–70%, steering deadzone.
- Braking line on the track: green = full throttle, red = braking zone, yellow = mid-corner (toggle with L).
- The visual style is inspired by [LibreCorsa](https://github.com/librecorsa/librecorsa). All code and assets were written from scratch; none of its AGPL code or assets are used.
- Fonts: Saira and JetBrains Mono (SIL OFL, licences in `ui/fonts/`). Chinese text falls back to a system font.

## Project layout

```
scenes/      menu/track_select.tscn (entry), loading.tscn, race.tscn, car/f1_car.tscn, track/track.tscn
scripts/
  autoload/  input_setup.gd   InputMap registration, deadzones, active device detection
             game_state.gd    selected circuit and drivetrain across scenes
             i18n.gd          English / Traditional Chinese strings and language switching
  core/      loading.gd       threaded loading + material / particle warmup
  vehicle/   car_controller.gd (raycast suspension vehicle physics), driver_input.gd, surfaces.gd
  track/     track.gd         Path3D + CSGPolygon3D track, kerbs, start line, progress queries, corner detection
             track_environment.gd  walls, grandstands, pits, trees, buildings and lights by style
  race/      race.gd, lap_timer.gd (lap / best / S1-S3 / delta)
  camera/    race_camera.gd   chase cam (speed-based FOV) / T-cam
  ui/        hud.gd, ui_style.gd (palette / fonts), track_map.gd, hud/ (timing card, delta, map, dash, electronics, start lights)
  resources/ car_setup.gd, input_settings.gd (custom Resource classes)
resources/   tracks/*.tres (circuits), cars/f1_car_setup.tres, input/input_settings.tres, materials/, shaders/
assets/      textures/ (CC0 PBR surface textures), sky/ (CC0 HDRI skies)
tools/       convert_f1_circuits.py (GeoJSON → track resources)
ui/          hud.tscn, fonts/
tests/       smoke_test.tscn (headless autopilot lap)
```

## Design notes

**Input**
- Analog triggers map directly to linear throttle / brake. Throttle then goes through an adjustable pedal curve (`CarSetup.throttle_curve`) for easier throttle control on corner exit.
- Deadzones are set on the InputMap actions (Godot rescales from the deadzone edge to 0–1). Adjust them in `input_settings.tres` or in game with the DZ tab of the electronics panel.
- Steering speed depends on vehicle speed: large, fast steering at low speed; at high speed the maximum angle narrows to about 4.5° and the steering rate slows. For wheels, set `analog_steer_rate_multiplier` to 0 for direct passthrough.

**Vehicle physics** (`car_controller.gd`, a custom RigidBody3D rather than VehicleBody3D)
- Per-wheel raycast suspension → wheel load Fz → grip limit μ·Fz. Longitudinal (drive / brake) and lateral (slip angle curve) forces share a friction circle.
- When driven-wheel demand exceeds grip the wheels spin and lateral grip drops sharply.
  - **RWD**: all drive on the rear wheels with efficient transmission → higher top speed, but easy to spin with full throttle in low gears.
  - **AWD**: drive split 40/60 across all four wheels → stable on exit, grip on grass / run-off ×1.45, but more drivetrain loss and a lower top speed.
- Traction control (0–10) limits driven-wheel demand relative to available grip.
- Surface detection: the collider's `surface` metadata (asphalt / kerb / runoff / grass) sets grip, rolling resistance and a speed cap (about 140 km/h on grass).
- Downforce and drag scale with v²; front / rear downforce split is adjustable.
- All parameters live in `resources/cars/f1_car_setup.tres`.

**Track**: `track.gd` is a `@tool` script, so the track is visible in the editor. The Path3D curve is built from `control_points` with Catmull-Rom (test circuit: about 2.2 km, long straight → hairpin → esses → fast left), and you can drag the curve points in the editor. Kerbs are placed only in corners (detected from curvature) as one mesh and one draw call. At runtime the CSG is baked into a static mesh plus collision.

**Performance / latency**
- 120 Hz physics with physics interpolation. The camera reads the interpolated transform in `_process`, so it stays smooth on high refresh rate displays.
- The chase cam smooths only its direction, with no positional lag, for immediate feedback.
- V-Sync uses Mailbox (falls back to regular V-Sync when unsupported).
- During loading every material in the scene is drawn on a small quad in front of the camera and every particle system is duplicated and emitted, rendering several frames so shaders finish compiling before the race.

## Headless tests

```bash
godot --headless --import
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 400 awd it-1922   # circuit id; exits after one lap
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 30 rwd grass      # top speed on grass
```

On 4.8 the autopilot completes a valid timed lap on all 25 circuits.
