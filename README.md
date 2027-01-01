# RacingGP

A 3D Formula 1-style racing prototype for Windows, macOS and iPad (Godot 4 · GDScript · Forward+ / Mobile).
Goals: high frame rate, low input latency, and no stutter when entering the track.

![Racing at Monza](docs/images/race-monza.jpg)

| | |
| --- | --- |
| ![Track select with the 3D circuit model](docs/images/track-select.jpg) | ![Pre-race setup](docs/images/car-setup.jpg) |
| ![Cockpit view](docs/images/cockpit.jpg) | ![Night race in Singapore](docs/images/race-singapore-night.jpg) |

- **Race up to 19 AI drivers** over a set number of laps, or practise alone
- **Career mode:** a championship of 8 or 22 races against the same rivals, with F1 points
- **Split screen (test version):** 2 to 4 players on one device, one gamepad each
- **Online race (test version):** 2 to 4 players over the internet or the same network, each on their own device
- **Online leaderboard:** compare your fastest lap on every circuit with other players
- **24 real circuits** of the 2026 calendar at real scale, with elevation and banking, plus a test circuit
- **Five 2026 cars** with pace gaps modelled on the real season, and three tyre compounds with temperature and wear, in RWD or AWD
- **Crash damage:** broken wings and suspension make the car handle worse until you reset it
- **Straight mode:** 2026-style active aero opens the wings on the straights, for you and the AI
- **Overtake mode:** extra electric power when you follow within a second
- **Keyboard, gamepad, steering wheel and iPad touch** controls, with remappable gamepad buttons
- **Chase, cockpit and T-cam** views, a live braking line, sector times and saved lap records
- **English and Traditional Chinese**

It is a prototype: online races are a test version, and races have no pit stops or flags yet.

## Download

Ready-to-play builds are on the [latest release](https://github.com/Neil399399/RacingGP/releases/latest). Godot is not needed.

| Platform | File | Install notes |
| --- | --- | --- |
| Windows 10 / 11 (64-bit) | `RacingGP-<version>-Windows.exe` | [docs/WINDOWS.md](docs/WINDOWS.md) |
| macOS 11+ (Apple Silicon and Intel) | `RacingGP-<version>-macOS.dmg` | [docs/APPLE.md](docs/APPLE.md) |
| iPad (iPadOS 16+) | `RacingGP-<version>-iPad-unsigned.ipa` | [docs/APPLE.md](docs/APPLE.md#installing-on-an-ipad) (needs sideloading) |

The builds are not signed by a paid developer account, so Windows and macOS show a warning on first launch; the notes explain how to get past it.

## Running from source

> Requires **Godot 4.8** (developed and tested on 4.8-stable). Uses Jolt physics and 3D physics interpolation.

1. Open `project.godot` in Godot. The first import takes a few minutes (car models and textures).
2. Press F5: home menu → Start race → track select → pick a circuit → pre-race setup (car, tyre compound, RWD/AWD) → race settings (AI drivers, laps…) → loading screen (background load, environment generation, shader warmup) → press any key to enter the track → five-light start (the lights go out after a random delay; the brakes release when they do).
3. During a session press Esc (gamepad Start) for the pause menu: resume, restart, reset car, change car / tyres / race settings, controllers, volume, graphics quality, language or back to the main menu. Use the mouse / touch, or ↑↓ + Enter (D-pad + A on a gamepad).
4. You can also open `scenes/race.tscn` and press F6 (uses the test circuit).

## Home menu and background video

The game opens on a home menu (start race, career, split screen, online race, online leaderboard, controllers, volume, language, quit). Its background is a looping video:
put an **Ogg Theora** file at `assets/video/menu_background.ogv` and it is picked up automatically, no code
changes needed. Until that file exists, the menu crossfades between in-game stills from `assets/menu/`.

Godot only plays Ogg Theora, so convert an MP4 first:

```bash
ffmpeg -i input.mp4 -vf "scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,fps=30" -c:v libtheora -q:v 7 -an assets/video/menu_background.ogv
```

- 10–30 seconds with matching first and last frames loops best. Keep the left third calm: the menu sits there, over a dark gradient.
- The video keeps its proportions, fills the screen and is cropped at the edges on other aspect ratios (iPad, ultrawide).
- It plays muted. For a video with music, keep the audio (`-c:a libvorbis` instead of `-an`) and set `video_volume_db` in `scripts/menu/menu_background.gd` to 0.

## Menu music

One track (`assets/audio/music/menu_theme.mp3`) loops from the home menu through track select, car select, race setup and the
loading screen, and fades out when the start lights sequence begins. It was made with Suno; see [CREDITS.md](CREDITS.md).
Keep the Suno information embedded in the file.

To play your own tracks instead, put MP3 or Ogg Vorbis files whose names start with `menu_music` (`menu_music.mp3`,
`menu_music_2.mp3` …) in the game's user data folder. One track loops, several take turns in order of name:

- Windows: `%APPDATA%\Godot\app_userdata\RacingGP\`
- macOS: `~/Library/Application Support/Godot/app_userdata/RacingGP/`

The same folder is used when running from the editor and from an exported build. The files stay on your
computer: do not commit commercial music to this repository.

## Windows

GitHub Actions builds a single, self-contained Windows `.exe` when a `v*` tag is pushed and
attaches it to the release. Pull requests that change the packaging are built too; merges are not. No installation needed; see [docs/WINDOWS.md](docs/WINDOWS.md).

## macOS and iPad

GitHub Actions builds a macOS installer (`.dmg`) and an iPad app (`.ipa`) when a `v*` tag is
pushed and attaches them to the release. Pull requests that change the packaging are built too; merges
are not. Install steps, iPad sideloading and the iPad
touch controls are in [docs/APPLE.md](docs/APPLE.md).

## Language

The game is available in **English** and **Traditional Chinese (繁體中文)**.

- Switch at any time with **F2** (also while paused), or with the `EN · 中文` button in the top-right corner of the menu.
- The choice is saved to `user://settings.cfg`. On first launch the game follows the OS language.
- All strings live in `scripts/autoload/i18n.gd`: the English text is the key and `ZH` holds the Chinese translation. Missing keys fall back to English. Circuit and place names are translated there too.

## Race settings and AI drivers

After picking a car, the race settings screen decides what kind of session follows. The choices are saved in `user://settings.cfg`.

| Setting | Choices | Default |
| --- | --- | --- |
| Opponents (AI drivers) | 0–19 (up to 9 on iPad); 0 = practice alone | 9 (5 on iPad) |
| Laps | 1, 2, 3, 5, 8, 10, 15, 20, 30, 50 or unlimited | 3 |
| AI level | Rookie, Amateur, Pro, Elite | Amateur |
| Starting position | Pole, midfield, back, random | Midfield |
| Car contact | On, or off to drive through other cars | On |
| Crash damage | On or off. Also used in career races | On |
| Straight mode | Manual (press the button on each straight) or automatic | Manual (automatic on iPad) |

- **Same car, same physics:** AI cars run the same suspension, tyre and aero simulation as yours, with no speed boost and no catch-up. The AI level sets how close to the limit they corner and brake and how much power they use.
- **Driving:** they follow a racing line worked out from each circuit, brake for corners, overtake when there is room, queue up on narrow streets, go around stopped cars and ease off when their tyres overheat or wear. One that stays stuck for 4 seconds is put back on the track.
- **Tyres:** they choose a compound to suit the distance. There are no pit stops, so pick hards for a long race.
- **Finish:** once the leader completes the last lap, everyone else finishes the next time they cross the line. The results show the gap, best lap and tyre of each driver.
- **Track limits:** each time all four wheels leave the track and its kerbs, that lap does not count as a lap record. In a race against other cars with a set number of laps, the third time brings a warning and every time after that adds 5 seconds to your race time. AI drivers follow the same rule. Penalties are added at the finish and can change the finishing order; practice has none.
- **Your name:** type it on the race settings or new season screen (up to 12 characters). It appears in the standings and results; leave it empty for "YOU". It is saved in `user://settings.cfg`.
- Other driver names are fictional. AI cars use lighter versions of the car models (`assets/cars/rivals/`), rebuilt with `godot --headless -s res://tools/bake_rival_cars.gd` after a car model changes.

## Career

Home menu → **Career** runs a drivers' championship. The season is saved in `user://career.cfg` after every race.

- **New season:** choose a short (8 races) or full (22 races) calendar, your car, laps per race, AI level and car contact. These stay fixed until the season ends. The full calendar follows the races actually held in 2026.
- **Rivals:** 19 drivers (9 on iPad) keep their name, car and skill all season, with a little variation in form from race to race.
- **Before each race:** pick tyres and RWD / AWD. There is no qualifying: you start the first race in midfield and later ones in championship order.
- **Points:** 25, 18, 15, 12, 10, 8, 6, 4, 2, 1 for the top ten. Level on points, the driver with more wins is ahead, then more second places, and so on.
- **Saving:** a result counts as soon as you cross the line, and the race cannot be repeated. Restarting or leaving before that does not count.
- `scripts/career/career.gd` holds the season and its rules; points are always worked out from the finishing orders.

## Split screen (test version)

Home menu → **Split screen (test)** puts 2 to 4 players in one race on the same screen. It is a trial to find out how well an iPad runs four views.

- **Joining:** after picking a circuit, each player presses A on their own gamepad, chooses a car (←→) and tyres (↑↓), and presses A again when ready. LB / RB changes the number of laps for everyone. The race starts 3 seconds after everyone is ready.
- **Racing:** there are always four cars, and AI drives any without a player. If a gamepad disconnects, AI takes over until it is back. Straight mode is automatic, and each view shows its own SM and OT lights and overtake charge. Pause stops the race for everyone; reset only affects your own car.
- **Performance:** buttons at the top change the number of views, 3D resolution, anti-aliasing, shadows and view distance during the race, and the frame rate is shown.
- Lap times from split screen are not saved as personal records.

## Online race (test version)

Home menu → **Online race (test)** lets 2 to 4 players race each other over the internet or a local network (Windows, macOS and iPad can mix).

- **Joining:** one player opens a room and becomes the host. For the internet, the others type the five-letter room code on the host's screen; packets go through a small relay server, see [server/README.md](server/README.md). On the same network, they type the IP address instead and no server is involved. Everyone picks a car, tyres and drivetrain; the host also picks the circuit, laps and crash damage, and starts once everybody is ready. The grid order is drawn at random.
- **Racing:** cars drive through each other and there are no AI cars. Opening the menu does not stop the race. A player who leaves or loses the connection is listed last. If the host leaves, the race ends for everyone. Lap times count as your own records.
- **Not there yet:** car contact, AI cars, and a list of open rooms.
- **If joining by IP address fails:** check that both devices are on the same network (not a guest Wi-Fi), that the firewall on the host allows RacingGP (UDP port 24565), and on iPad that Settings → Privacy & Security → Local Network is on for RacingGP. All players need the same version of the game.
- **How it works:** each device simulates only its own car and sends its position 30 times a second (20 through the relay) (`scripts/online/`). The others work out where the car is now from the last packet. Laps, penalties and finishing times come from the device that drives the car, so every screen shows the same result. All network calls are in `scripts/autoload/online.gd`; raise `PROTOCOL` there when a message changes.

## Online leaderboard

Home menu → **Online leaderboard** ranks the fastest lap of every driver on each circuit, and shows your own place.

- **Joining is your choice.** Until you enter a driver name and press **Join the leaderboard**, none of your times are sent. After that your [lap records](#lap-records) are sent by themselves, including earlier ones, and ones set without a connection follow later. The race shows your place after a new record.
- **What others see:** your driver name, lap time, car, tyre and drivetrain. Names are not unique.
- **Leaving** removes your times from the server. The records on your device stay.
- **Fair comparison:** laps from before a change to the cars' performance (`CAR_REVISION`) or to a circuit's start line (`start_revision`) are on a separate board and are not shown. The server only rejects impossible data; it cannot tell whether a time was really driven.
- **How it works:** `scripts/autoload/leaderboard.gd` talks to the same small server as online races, see [server/README.md](server/README.md).

## Cars & tyres

Before every race the pre-race setup screen lets you pick a car and a tyre compound (↑↓ car, ←→ tyres, X drivetrain, Esc / B back).

| Car | Lap time vs W17: real 2026 / in game | Top speed RWD, wings open / shut | Character |
| --- | --- | --- | --- |
| Mercedes W17 | fastest / fastest | 323 / 311 km/h | Strong everywhere, forgiving on the limit |
| McLaren MCL40 | +0.37% / +0.16% | 319 / 307 km/h | Superb in fast corners, but draggy and hard to catch once it slides |
| Ferrari SF-26 | +0.41% / +0.32% | 317 / 306 km/h | Sharp chassis and the best launch, down on power |
| Red Bull RB22 (default) | +0.43% / +0.45% | 325 / 313 km/h | Strongest power unit, gives a little away in fast corners |
| Audi R26 | +1.64% / +1.74% | 319 / 307 km/h | Short on power and downforce |

The order and the gaps follow the real 2026 season: average one-lap pace from [RaceFans](https://www.racefans.net/2026/12/23/the-formula-1-cars-of-2026-ranked-from-slowest-to-fastest/), with the character of each car taken from season reports ([RaceFans](https://www.racefans.net/2026/12/23/the-formula-1-cars-of-2026-ranked-from-slowest-to-fastest/), [Motorsport.com](https://www.motorsport.com/f1/news/were-just-a-step-behind-what-mclaren-is-trying-to-solve-with-its-final-2026-upgrades-10867601/10867601/), [Motor Sport Magazine](https://www.motorsportmagazine.com/archive/article/january-2027/60/mclarens-development-swings-and-ferraris-engine-deficit-shape-the-2026-f1-season/)). Teams do not publish grip, downforce or drag figures, so the `CarSetup` values are not real data: they were tuned until the same AI driver, on medium tyres and eight circuits, came close to those gaps. `tests/car_pace_check.tscn` keeps them in place. Top speeds are measured in game on medium tyres; AWD is about 8 km/h slower. The 3D models are by Dave Love (CC BY 4.0, see [Credits](#credits)); [assets/cars/README.md](assets/cars/README.md) explains how to add another car.

| Tyre | Grip coefficient | Working range | Wear | Character |
| --- | --- | --- | --- | --- |
| Soft (S) | ×1.035 | 80–110 °C | ×1.6 | Sharpest response, lets go suddenly past the limit |
| Medium (M) | ×1.000 | 90–120 °C | ×1.0 | Baseline |
| Hard (H) | ×0.965 | 97–127 °C | ×0.65 | Slow to warm up, slides progressively |

The tyre model follows the behaviour Pirelli describes for its F1 slicks:
- **Grip:** μ = `CarSetup.tyre_grip` × compound `grip_coef` × temperature factor × wear factor × surface grip. Adjacent compounds are a few percent apart (about 0.5–1 s per lap on a real circuit).
- **Slip curve:** each compound scales the peak slip angle and the grip left once sliding, so softs feel sharper and hards are easier to catch.
- **Temperature:** one tread temperature per wheel. Sliding (force × slip speed) and carcass flex heat it, airflow cools it (more at speed). Tyres start at 70 °C (blanket temperature). Inside the ~30 °C working range grip is within 3% of peak; cold tyres lose about 7% per 15 °C below it and overheated tyres about 8% per 15 °C above it. Rear tyres are wider, so they heat and cool more slowly. Night races run cooler, desert tracks hotter.
- **Wear:** proportional to sliding energy, faster when cold or overheated (up to twice as fast at 20 °C above the working range). Grip falls about 4% up to 70% wear, then drops off a cliff (−20% when fully worn). Calibrated so a medium lasts roughly 115 km before the cliff with normal driving (`tests/tyre_wear_check.tscn` keeps it there); wheelspin and slides wear tyres much faster.
- **Look:** the car wears the chosen compound's sidewall (red soft, yellow medium, white hard), both on the setup screen turntable and in the race. Textures are in `assets/tyres`, set per compound with `TyreCompound.sidewall_texture`.
- The HUD's tyre card (bottom left) shows each tyre's temperature (blue cold, white in range, red overheated) and remaining tread.

Cars are `CarDefinition` resources (`resources/cars/*.tres`, each pointing at a `CarSetup`), tyres are `TyreCompound` resources (`resources/tyres/`), and both are listed in `resources/cars/garage_catalog.tres`. The livery colour only tints the built-in box car, which is used when a car has no 3D model.

### Crash damage

- What breaks depends on where you hit and how fast you move straight at the obstacle: sliding along a wall does nothing, a 90 km/h head-on hit breaks the front wing.
- Broken front wing: the car turns in less. Broken rear wing: the rear slides sooner. Bent suspension: less grip on that wheel, and a bent front wheel pulls the car to one side.
- The tyre card shows the wings and wheels: yellow to red as they get worse, an empty red outline when a wing is broken. The car model itself does not change.
- There are no pit stops, so resetting the car (R) repairs everything. AI cars are damaged by the same rules and slow down for it.

### Straight mode (active aero)

The 2026 cars can flatten their front and rear wings on the straights. In the game:

- Each circuit has fixed zones where the wings may open (Monaco has none). Every car can use them on every lap, whatever the gap to the car ahead.
- Press Space / A inside a zone, or up to a second before it. The wings close by themselves when you brake, lift off or leave the zone, or when you press again. They take 0.35 s to move.
- The flaps on the car move with it, for you, the AI and every split-screen view: the front ones drop flat and the rear one lifts to open a gap. On the W17 only the last front flap moves, because the model joins the one before it to the nose.
- Blue **SM** boards on both walls mark where each zone begins, and a light blue line beside the track marks the zones on the map.
- Set it to automatic on the race settings screen or in the pause menu to have the wings open by themselves. AI drivers use the same system.
- Open wings cut drag by 20% and downforce by 35% (`straight_drag_scale` and `straight_downforce_scale` in `CarSetup`). Teams do not publish these figures; they are estimates chosen to give realistic top speeds.
- Electric power fades with speed as in the 2026 rules: 350 kW up to 290 km/h, falling to nothing at 345 km/h.
- Leaving the wings shut costs more than top speed: the tyres also run about 12 °C hotter at Monza, for about 4% of lap time in total.
- The zones are in `ZONES` in `tools/add_straight_zones.py`, which writes them to the track files and lists the sources. They follow the zones announced for the 2026 races, converted to metres on the game's own circuit shape, so the ends are approximate. Sakhir and Jeddah had no 2026 race to copy and two of Barcelona's four are a guess.

### Overtake mode

Follow another car within one second and you get extra electric power for the next lap, as in the 2026 rules.

- The gap is measured at a detection point in the last corner. The car just ahead on the road counts, whatever lap it is on. Nobody gets it on the first lap.
- From the activation point, where the last straight begins, hold F / B to use it. On iPad, tap **OT** to switch it on and off. The half ring around the gear shows how much energy is left.
- **OT** boards mark both points: black for detection, orange for activation. On the map they are short orange lines across the track.
- It keeps full electric power up to about 337 km/h instead of 290. Each grant is 0.5 MJ, about 6 s of flat-out use from 250 km/h. Only the extra power uses energy, so holding the button at lower speeds wastes nothing.
- What you have not used is lost at the next detection point.
- In a Red Bull RB22 with the wings open, one charge is worth 0.15 s over 1 km, or about 8 km/h. It helps you close up, but rarely completes a pass alone: the game has no slipstream.
- AI drivers use it as soon as they get it. Monaco has it too.
- The detection and activation points are worked out from each circuit's shape (`TrackGeometry.overtake_lines`), because the real ones are not published in one place.
- There is no battery management or Boost button.

## Circuits

The menu has the 24 real circuits of the 2026 calendar plus one test circuit. Track select shows each one as a
rotating 3D model with its sectors and height differences, and the loading screen fills the same model as it loads.

- Centrelines come from [bacinger/f1-circuits](https://github.com/bacinger/f1-circuits) (MIT, see `resources/tracks/LICENSE-f1-circuits.md`), converted to metres at real scale. Lengths are within 1% of the official figures.
- To regenerate, run both tools in this order:
  ```sh
  curl -LO https://raw.githubusercontent.com/bacinger/f1-circuits/master/f1-circuits.geojson
  python3 tools/convert_f1_circuits.py f1-circuits.geojson   # centreline, start line, style, night race, road width
  python3 tools/add_track_elevation.py f1-circuits.geojson   # elevation and banking along that centreline (needs Pillow)
  ```
  The first tool keeps every field it does not generate, such as `elevation`, `banking` or a `start_offset` tuned by hand.
  When a centreline has changed, the old heights no longer line up with it, and the tool tells you to run the second one.
- The start line and driving direction match the real races: pole position is where the pole car stood on the 2025 / 2026 grid (car positions from [TracingInsights](https://github.com/TracingInsights), Apache-2.0), good to about 10 m. The positions are in `POLES` in `tools/convert_f1_circuits.py`; after changing one, add 1 to `START_REVISION` and run both tools, because the height profile starts at the line.
  - Some circuits time the lap at a separate finish line 100–300 m before the start line (Monza, Suzuka, Austin). The game uses the start line for both.
- Elevation: every circuit has a height profile sampled every 10 m along the centreline (`elevation` in the `.tres`),
  taken from public DEM data (AWS Terrain Tiles), filtered to remove buildings / tree canopy and limited to a 20% grade.
  For example Spa ≈ 105 m, Austria 63 m, Monaco 48 m, Suzuka 43 m, Interlagos 43 m, Monza 17 m.
  - `tools/add_track_elevation.py` only rewrites the `elevation` and `banking` lines.
  - Suzuka's crossover is a real bridge (the west straight passes over). Singapore's DEM picks up rooftops, so its relief is scaled down.
  - The surrounding terrain is interpolated from the track heights, and grandstands, buildings and trees sit on it.
- Banking: every corner on permanent circuits gets 0–3° of camber into the corner, scaled by curvature (street circuits get none).
  Real banked corners are listed in `BANKED` in `tools/add_track_elevation.py` and stored as `banking` in the `.tres`:
  Zandvoort's Hugenholtzbocht (19°) and Arie Luyendykbocht (18°).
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
| Tree leaves / bark | Leaf Set 009, Bark 012 | ambientCG |
| Day sky | Kloofendal 48d Partly Cloudy (Pure Sky), 4K HDRI | Poly Haven |
| Night sky | Qwantani Night (Pure Sky), 2K HDRI | Poly Haven |

- `resources/shaders/terrain_pbr.gdshader` maps textures in world XZ (no mesh UVs needed) and breaks up tiling by blending a second rotated, rescaled sample with a low-frequency noise mask, plus large-scale brightness and colour variation.
- `resources/shaders/painted_detail.gdshader` keeps the vertex colours of procedural meshes (red/white kerbs, barrier colours) and adds concrete grain, normals and roughness with a triplanar projection.
- `resources/shaders/hdri_sky.gdshader` draws the equirectangular HDRI. `race.gd` rotates it so the sun in the sky lines up with the `Sun` light and sets the light's elevation to match the HDRI, so shadows agree with the sky. The sun disc is clamped in the sky so ambient light does not count the sun twice.
- Trackside scenery (grandstands with spectators, barriers, debris fences, ad boards, trees, pit building, city blocks) is generated in code: `trackside_kit.gd` builds the meshes, `track_environment.gd` places them. Ad boards use fictional brands plus the circuit's place name; after editing `AD_TEXTS`, rerun `tools/make_trackside_textures.py`.
- To swap a texture, replace the three JPGs in `assets/textures/<name>/` (OpenGL-style normal maps) and adjust `tile_size` (metres per tile) in the matching `resources/materials/*.tres`.

## Engine and gearbox sound

`scripts/vehicle/engine_audio.gd` (a child of the car) plays the power unit during a session:

- **Engine:** twelve looped layers (six rpm points, on and off throttle) crossfaded by rpm and load, with the pitch following `CarController.rpm`. The layers hold the same engine cycles in the same phase and run in one `AudioStreamSynchronized`, so they never beat against each other.
- **Upshift:** ignition cut, exhaust crack, and the pitch drops with the gear ratio. **Downshift:** throttle blip and a softer double pop as the revs jump up. Works for both the automatic and the manual gearbox.
- Also: turbo whistle and bypass hiss on lift-off, MGU-K whine under power and braking, overrun crackle, rev-limiter stutter. Turbo and MGU-K are louder in the cockpit and T-cam views.
- **One voice per car:** `CarDefinition.engine_voice` (`resources/cars/*_voice.tres`) holds each car's engine loops, turbo pitch and spool time, gearshift pitch and overrun crackle. AI cars use the voice of their own model.
- All of it goes through an `Engine` audio bus and pauses with the race.

The sounds are synthesised by `python3 tools/make_engine_sounds.py` (needs numpy). It has one profile per car, plus `v6_deep`, `v6`, `v8`, `v10` and `v12`: `tr5=v10` puts one on a car (then set `revs` in its voice file to the value it prints). Only the turbo sizes (small Ferrari, large Mercedes and Audi) and the shared Mercedes / McLaren power unit follow the real 2026 cars; the timbres are an interpretation. There are no recordings or third-party samples.

## Volume

**VOLUME** is on the home menu and in the pause menu: ←→ (D-pad on a gamepad) changes it by 10%, the bar can be clicked or dragged, and Enter / A mutes and unmutes. Each change plays a gearshift so you hear the new level. It is saved in `user://settings.cfg`.

`scripts/autoload/volume.gd` sets the `Master` bus, so any sound added later follows it too.

## Graphics quality

Pause menu → **GRAPHICS** switches between three levels (saved in `user://settings.cfg`). The default is High on a dedicated graphics card and Balanced otherwise. Until you pick a level yourself, the game steps down one level when it averages under 45 fps for 4 seconds.

| | Low | Balanced | High |
|---|---|---|---|
| Anti-aliasing (MSAA) | 2× | 4× | 4× |
| Shadows | 2048, 2 splits | 4096, 4 splits | 8192, 4 splits |
| Contact shadows (SSAO) | – | ✓ | ✓ |
| Indirect light (SSIL) | – | – | ✓ |
| Motion blur | – | 8 samples | 14 samples |
| Night races | flat fill light | one light per lamp post | one light per lamp post |

- iPad uses the Mobile renderer, which always runs at Low (with 4× MSAA) and hides the menu item.
- `scripts/race/motion_blur.gd` + `resources/shaders/motion_blur.glsl` rebuild each pixel's movement from depth. Pixels inside a car's bounding box (yours and up to 5 nearby AI cars) use that car's own movement, so cars stay sharp while the track streaks past.
- `resources/shaders/road_surface.gdshader` paints the edge lines, and rubber along a racing line that `track_geometry.gd` estimates from the track shape (darker in braking zones and corners).
- `tests/visual_shots.tscn` takes comparison screenshots; usage is at the top of the script.

## Controls

| Action | Keyboard | Gamepad | Wheel (e.g. Logitech G923) |
| --- | --- | --- | --- |
| Throttle (analog) | W / ↑ | RT | Throttle pedal |
| Brake (analog) / reverse when stopped | S / ↓ | LT | Brake pedal |
| Steer | A D / ← → | Left stick / D-pad ← → | Wheel |
| Shift up / down (switches to manual) | E / Q | RB / LB | Right / left paddle |
| Automatic / manual gearbox | M | Left stick press | – |
| RWD / AWD | X | X | – |
| Chase / cockpit / T-cam | C | Y | Assignable |
| Reset onto the track (lap invalidated) | R | Back | Assignable |
| Straight mode (open / close the wings) | Space | A | Assignable |
| Overtake mode (hold) | F | B | Assignable |
| Electronics tab (TC / BIAS / DZ) | Tab | Right stick press | – |
| Current tab value −/+ | [ / ] (or - / =) | D-pad ↓ / ↑ | – |
| Braking line on / off | L | Assignable | – |
| Show / hide HUD | H | Assignable | – |
| Controller setup (gamepad buttons, wheel calibration, steering lock, rumble) | F3 | Pause menu | Pause menu |
| Volume | Home menu / pause menu, ← → | Home menu / pause menu, D-pad ← → | – |
| Language (English / 中文) | F2 | Pause menu | Pause menu |
| Pause | Esc / P | Start | Assignable |
| Pause menu: navigate / confirm | ↑↓ / Enter, mouse, touch | D-pad / A | – |
| Close pause menu | Esc | B / Start | – |
| Back to main menu (while paused) | Backspace | Pause menu | Pause menu |
| Restart race | F5 | Pause menu | Pause menu |

The gamepad column shows the defaults; change them in **F3 → Gamepad buttons**. All actions are registered in code in `scripts/autoload/input_setup.gd`, so there is no need to set up the InputMap in Project Settings. Straight mode, overtake mode, camera, reset and pause can be put on wheel buttons during calibration. The iPad touch layout is described in [docs/APPLE.md](docs/APPLE.md#ipad-controls).

### Gamepads and wheels

- **Gamepads** (Xbox, PlayStation, Switch Pro…) work with no setup. They rumble on kerbs, grass / gravel and when the tyres slide or lock (strength in F3, 0 = off, saved in `user://settings.cfg`).
- **Gamepad buttons**: F3 → *Gamepad buttons* lists what every button does. Choose an action, then press the new button, trigger or stick direction. If another action already used it, the two swap. Holding a button lights up its action. *Restore defaults* undoes everything. Menus always use the D-pad / stick, A and B. The same mapping applies to every gamepad and is saved to `user://gamepad_bindings.cfg`. PlayStation pads show their own button names; other pads show Xbox names.
- **Wheels** are detected by name (Logitech G923 / G29 / G920, Thrustmaster, Fanatec, Moza…). If yours is not, open F3 and press *Set as wheel*. Steering works straight away; open **F3 → Calibrate wheel** once so the game learns the pedals and paddles:
  1. turn the wheel about 90° right and hold, then back to centre;
  2. press each pedal (throttle, brake, optional clutch) all the way and hold, then release;
  3. pull the right and left paddles, then optionally pick buttons for straight mode, overtake mode, camera, reset and pause (Enter skips).
  The result is saved to `user://wheel_profile.tres`. A wheel calibrated before straight mode and overtake mode were added has no buttons for them: calibrate again. Straight mode can also be set to automatic.
- **Steering lock**: set *Wheel rotation* to the rotation set in Logitech G HUB (G923 default 900°) and *Steering lock* to how far you want to turn for full lock (an F1 car is about 360°). The wheel is passed straight through, with no smoothing.
- Gamepad bindings are bound per gamepad, so a wheel's pedal axes (which often rest at ±1) never act as triggers or menu navigation.
- Force feedback on wheels is not supported yet: Godot only exposes simple rumble, so true wheel FFB would need a native plug-in (for example the Logitech SDK).

## Lap records

Your fastest valid lap on every circuit is saved between sessions in `user://lap_records.cfg`
(on Windows: `%APPDATA%\Godot\app_userdata\RacingGP\`). There is one record per circuit for each
car + tyre + drivetrain combination, so a soft-tyre lap does not hide your hard-tyre best, and the
fastest of those is the circuit's track record.

- Track select shows the circuit's track record and the setup it was set with, and below it the fastest lap on the [online leaderboard](#online-leaderboard) with the driver's name.
- Pre-race setup shows your best for the chosen car / tyre / drivetrain, and the track record if another setup holds it.
- In the HUD, PB is the saved record for this setup and RECORD the track record. The delta bar races against your saved record lap from the first lap, and purple sectors mean a sector faster than your record.
- Switching RWD / AWD during a race voids the current lap. Later laps count for the new combination, and PB, purple sectors and the delta switch to its record.
- Records from before straight mode are kept. Their sector times and delta are not compared with new laps, because the cars now drive differently.
- Track limits: a lap is invalid as soon as all four wheels are off the road and the kerbs at the same time. Driving on a kerb, or with only some of the wheels off, is fine.
- Invalid laps (track limits, car reset) are never saved. Delete the file to clear all records.

## Play time

The home menu shows your total play time. It counts while the game is open and its window is in front, including menus and pauses, on this device only. It is saved in `user://play_time.cfg` every minute and when you leave the game.

## Driving HUD

- Timing card (top left): current lap time, S1/S2/S3 (purple = personal best, blue = faster than the previous lap), best and last lap, saved PB for this setup and the track record.
- Standings (left, in races): position, driver and the gap to the car ahead. The timing card also shows your position and lap.
- Delta bar (top): time gained or lost against your best lap at the same point on track (±1 s scale).
- Map (top right): coloured by sector, with the straight mode zones, the overtake points (in races), your car, the AI cars, the current sector and the next corner number (T1, T2…, detected automatically from curvature).
- Dash (bottom): rev lights, TC intervention light, speed, throttle / brake bars, gear, overtake charge, auto / manual, delta.
- SM light (on the dash): outlined inside a straight mode zone, filled while the wings are open.
- OT light (under the gear, in races): turns white when you get overtake mode, names the button once you can use it, and is filled while you do. The half ring around the gear and the percentage are the energy left.
- Tyre card (bottom left): compound, temperature and remaining tread of each tyre.
- Electronics panel (bottom right): TC 0–10, brake bias 45–70% (always shown at the bottom), steering deadzone (gamepad stick only). TC and brake bias go back to their defaults when the race restarts; the deadzone is saved in `user://settings.cfg`.
- Cockpit view: gear, speed and rev lights move to the steering wheel's own screen and the bottom dash is hidden.
- Braking line on the track, drawn along the racing line (outside, inside, outside) and coloured live from your current speed: green = you can take that stretch at this speed, yellow = close to the limit, red = too fast, brake before you get there (toggle with L). The limits come from the racing line's radius, crests, the car's grip / downforce / brakes, the tyre compound and its temperature and wear.
- The visual style is inspired by [LibreCorsa](https://github.com/librecorsa/librecorsa). All code and assets were written from scratch; none of its AGPL code or assets are used.
- Fonts: Oxanium for Latin text and digits, Chiron Hei HK for Chinese (SIL OFL, licences in `ui/fonts/`). Both ship with the game, so it looks the same on every system. `tools/make_ui_fonts.py` rebuilds them.

## Project layout

```
scenes/      menu/main_menu.tscn (entry), menu/track_select.tscn, menu/car_select.tscn, menu/race_setup.tscn, menu/career_setup.tscn, menu/career_hub.tscn, menu/leaderboard.tscn, loading.tscn, race.tscn, car/f1_car.tscn, track/track.tscn
scripts/
  autoload/  graphics.gd      graphics quality levels
             input_setup.gd   InputMap registration, deadzones, active device detection
             game_state.gd    selected circuit and drivetrain across scenes
             i18n.gd          English / Traditional Chinese strings and language switching
             volume.gd        game volume (Master bus), saved
             play_time.gd     total time played, saved
             lap_records.gd   saved fastest laps per circuit and car / tyre / drivetrain
             leaderboard.gd   sends your records to the online leaderboard and reads the rankings
             menu_music.gd    music from the home menu until the race starts (built-in or player-supplied)
  career/    career.gd        a championship season: calendar, rivals, results, points, saving
  core/      loading.gd       threaded loading + material / particle warmup
             player_name.gd   the name you typed, shown in standings and results
  driving/   drive_command.gd (steering, throttle, brake, shift: all a car ever receives), driver.gd (whoever produces it)
             player_driver.gd  merges the player's devices into one command
             driving_device.gd and one file per device: keyboard, gamepad, wheel, touch
             gamepad_rumble.gd  rumble from the state of the car
  vehicle/   car_controller.gd (raycast suspension vehicle physics), surfaces.gd
             active_aero.gd    straight mode: when the wings open and close
             wing_flaps.gd     cuts the moving flaps out of a car model and swings them
             overtake_mode.gd  the extra electric energy a car holds in overtake mode
             car_damage.gd     crash damage: what breaks, how handling changes
             car_model.gd      turns a glTF into a car: fits it, splits the wheels out, skins the tyres; shared by the race and the setup turntable
             car_materials.gd  the material names a car model needs
             car_model_loader.gd (puts a car_model on the race car), cockpit_rig.gd (steering wheel, eye point), tyre_skin.gd (compound sidewalls)
             bounds_guard.gd   keeps a car inside the circuit if a wall ever fails to stop it, and its corners out of the wall
             engine_audio.gd   engine, turbo and gearshift sounds
  track/     track_geometry.gd  pure calculation from a TrackDefinition, no scene needed: length, position / direction / banking at any distance, curvature, turns, sectors, racing line, nearest position
             track.gd         generated road / run-off meshes, kerbs, start line, grid
             track_bounds.gd   where the barriers stand and what counts as outside, shared by walls and bounds_guard.gd
             speed_line.gd     racing line drawn on the road, coloured by current speed
             track_environment.gd  walls, grandstands, pits, trees, buildings and lights by style (placement)
             trackside_kit.gd  meshes and materials for the trackside objects
  race/      race.gd, lap_timer.gd (lap / best / S1-S3 / delta), motion_blur.gd
             race_director.gd (grid, AI cars, positions, finish), race_entry.gd (one driver), rival_audio.gd
             overtake_detection.gd (who gets overtake mode)
             race_line.gd (racing line and target speeds), ai_driver.gd (steering, pedals, overtaking)
  camera/    race_camera.gd   chase cam (speed-based FOV) / cockpit / T-cam
  ui/        hud.gd, ui_style.gd (palette / fonts), track_map.gd, track_model_view.gd (3D circuit model for track select and loading), hud/ (timing card, delta, map, dash, tyres, electronics, wheel screen, start lights, standings), race_results.gd
             stepper_row.gd (a setting with ◀ ▶), player_name_row.gd, career_calendar.gd, career_standings.gd
             volume_button.gd (volume bar in the home and pause menus)
             pause_menu.gd, controller_setup.gd (F3), gamepad_bindings_panel.gd, touch_controls.gd (iPad)
  menu/      main_menu.gd, menu_background.gd (video or stills), track_select.gd, car_select.gd, car_preview.gd, race_setup.gd, career_setup.gd (new season), career_hub.gd (next race and standings)
  split/     split_seats.gd (players join and pick cars), split_race.gd (the race and its views), split_seat.gd, pad_driver.gd
  resources/ custom Resource classes: car_definition.gd, car_setup.gd, tyre_compound.gd, race_settings.gd, rival_model.gd, track_definition.gd, input_settings.gd, gamepad_bindings.gd, wheel_profile.gd …
resources/   tracks/*.tres (circuits), cars/ (cars, their setups and the garage catalog), input/input_settings.tres, materials/, shaders/
assets/      textures/ (CC0 PBR surface textures), sky/ (CC0 HDRI skies), menu/ (home menu stills, rendered from the game), video/ (home menu video, optional), audio/engine/ (synthesised engine sounds), audio/music/ (menu music)
tools/       convert_f1_circuits.py (GeoJSON → track resources), make_trackside_textures.py, make_engine_sounds.py, add_straight_zones.py (straight mode zones), bake_rival_cars.gd (lighter car models for AI drivers)
ui/          hud.tscn, fonts/
tests/       headless autopilot laps and checks, see Headless tests
docs/        WINDOWS.md, APPLE.md (builds and install steps), images/ (README screenshots)
```

## Design notes

**Input**
- A car takes a `DriveCommand` and nothing else. It asks its `driver` for one every physics step: `PlayerDriver` for you, `AiDriver` for opponents, `tests/autopilot.gd` for the checks. The car never reads `Input`.
- Each device turns its own raw values into steering, throttle and brake (`DrivingDevice`): ramps, deadzones, calibration and response curves stay there. A new device is a new subclass added to `PlayerDriver.devices`.
- With several devices at once, the deepest pedal wins, and steering belongs to the device that last *steered*. Other keys do not take it over, so a wheel held in a corner stays put when you press C. The device shown in the on-screen hints is separate and has no effect on driving.
- Shift keys go through the command too. Traction control, brake bias and RWD / AWD do not: they are settings of the car.
- Analog triggers map directly to linear throttle / brake. Throttle then goes through an adjustable pedal curve (`CarSetup.throttle_curve`) for easier throttle control on corner exit.
- Deadzones are set on the InputMap actions (Godot rescales from the deadzone edge to 0–1). Adjust them in `input_settings.tres` or in game with the DZ tab of the electronics panel; a value saved from the game wins over the `.tres` default.
- Steering speed depends on vehicle speed: large, fast steering at low speed; at high speed the maximum angle narrows to about 4.5° and the steering rate slows. Wheels skip this and are passed straight through (see Gamepads and wheels).

**Vehicle physics** (`car_controller.gd`, a custom RigidBody3D rather than VehicleBody3D)
- Per-wheel raycast suspension → wheel load Fz → grip limit μ·Fz (μ includes the tyre compound, temperature and wear). Longitudinal (drive / brake) and lateral (slip angle curve) forces share a friction circle.
- When driven-wheel demand exceeds grip the wheels spin and lateral grip drops sharply.
  - **RWD**: all drive on the rear wheels with efficient transmission → higher top speed, but easy to spin with full throttle in low gears.
  - **AWD**: drive split 40/60 across all four wheels → stable on exit, grip on grass / run-off ×1.45, but more drivetrain loss and a lower top speed.
- Traction control (0–10, default 5) limits driven-wheel demand against the tyre's friction circle: the more lateral grip a tyre is already using mid-corner, the less power it gets, so full throttle on exit no longer snaps the rear. Set it to OFF in the electronics panel for raw RWD behaviour.
- Keyboard throttle is digital, so it ramps to full over ~0.3 s (`keyboard_throttle_ramp_time` in `resources/input/input_settings.tres`) and releases in ~0.1 s; triggers and pedals stay linear.
- Hitting walls: the collision shape matches the visible car (about 1.9 × 5.5 m). Tyres only grip surfaces flatter than about 70° and downforce fades when the car tips over, so a car cannot drive up a wall.
- Surface detection: the collider's `surface` metadata (asphalt / kerb / runoff / grass) sets grip, rolling resistance and a speed cap (about 140 km/h on grass).
- Downforce and drag scale with v² and drop while straight mode is open; front / rear downforce split is adjustable.
- `drag_coef`, rolling resistance and the fading electric power are what limit top speed: the car body replaces Godot's default linear damping (0.1) with 0, otherwise it acts as hidden extra drag and costs about 80 km/h.
- All parameters live in `CarSetup` resources: `resources/cars/f1_car_setup.tres` for the Red Bull RB22 and `<car id>_setup.tres` for the others. After changing one, run `tests/car_pace_check.tscn` to see how the gaps between the cars moved.

**Track**: `TrackGeometry` answers every question about a circuit's shape from its `TrackDefinition` alone. The race, the AI, the HUD, the 3D circuit model and the tests all ask it (`track.geometry` in a race), so nothing else should work out curvature, turns or sectors again. To find where a car is, pass its last known distance to `progress_near()`: searching the whole lap can land on another section that runs close by (Baku) or crosses over (Suzuka). The centreline is smoothed with Catmull-Rom (test circuit: about 2.2 km, long straight → hairpin → esses → fast left). `track.gd` turns the geometry into a scene; it is a `@tool` script, so the track is visible in the editor. Kerbs are placed only in corners (detected from curvature) as one mesh and one draw call. The road and run-off are generated meshes with matching collision that follow the elevation and banking. The barriers have no gaps, and their collision is taller than what you see (12 m), because cars take off over crests at full speed. Where Suzuka crosses over itself, the upper road has its own barriers.

**Performance / latency**
- 120 Hz physics with physics interpolation. The camera reads the interpolated transform in `_process`, so it stays smooth on high refresh rate displays.
- The chase cam smooths only its direction, with no positional lag, for immediate feedback.
- The cockpit view sits at the driver's eye point. `cockpit_rig.gd` splits the steering wheel out of each car model, turns it with the front wheels and derives the eye point from its position. Gear, speed and rev lights are drawn on the wheel's own screen (`hud/wheel_screen.gd`), and the bottom dash is hidden in this view.
- V-Sync uses Mailbox (falls back to regular V-Sync when unsupported).
- During loading every material in the scene is drawn on a small quad in front of the camera and every particle system is duplicated and emitted, rendering several frames so shaders finish compiling before the race.

## Headless tests

Run all of them, 4 at a time (about 12 minutes; needs Python 3, and `xvfb-run` on a Linux machine without a display):

```bash
godot --headless --import
python3 tests/run_all.py --godot path/to/godot              # everything
python3 tests/run_all.py --godot path/to/godot pause_menu   # only the runs whose name contains this
```

Every check exits with a code other than 0 when something is wrong. Your settings, wheel calibration and lap records stay untouched, also when you run a single check. GitHub runs the same script on every pull request that changes more than documents, on every merge to `master` and on release tags (`.github/workflows/checks.yml`).

To add one, create `tests/<name>_check.gd` that extends `Check` ([tests/check.gd](tests/check.gd)), put the test in `_run()` with one `expect(condition, "what should be true")` per result, and add a scene with the same name. `run_all.py` picks it up by itself. `Check` takes care of the time limit, the exit code, script errors and the saved files.

One at a time:

```bash
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 400 awd it-1922   # circuit id; exits after one lap
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 60 rwd grass      # top speed on grass
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 200 rwd test_circuit df2 soft   # car id + tyre compound
godot --headless res://tests/tyre_skin_check.tscn   # every car wears the chosen compound's sidewall texture
godot --headless --fixed-fps 120 res://tests/top_speed_check.tscn   # every car flat out, wings shut and open: top speed, 0-200, braking distance
godot --headless --fixed-fps 120 res://tests/car_pace_check.tscn   # the same AI driver laps in every car; the gaps must stay close to the real 2026 season (optional: circuit ids, comma separated)
godot --headless --fixed-fps 120 res://tests/ai_race_test.tscn -- it-1922 9 2 1   # full AI race: circuit, AI drivers, laps, difficulty 0-3 (optional: time limit, seed)
godot --headless res://tests/race_setup_check.tscn   # race settings: every option, saving, menu flow, grid, finish and results
godot --headless --fixed-fps 120 res://tests/career_check.tscn   # career: points, tie-breaks, saving, new season, a race and its result, champion
godot --headless --fixed-fps 120 res://tests/keyboard_drive_test.tscn -- 300 rwd it-1922   # keys only 0/1; prints SPIN events
godot --headless --fixed-fps 120 res://tests/speed_line_check.tscn -- 200 rwd it-1922 gp1 medium 1 1.0   # drives exactly at the braking line's limit; 1.2 = 20% over it, runs off
godot --headless --fixed-fps 120 res://tests/containment_check.tscn -- jp-1962   # fires cars at the barriers at 360 km/h all around the circuit; none may get out (no id = all circuits, guard=off = walls only)
godot --headless res://tests/elevation_check.tscn                                 # per circuit: height data present, relief, grade, terrain poking through the road
godot --headless res://tests/track_geometry_check.tscn   # per circuit: length, turns and their direction, sectors, without building a scene
godot --headless --fixed-fps 120 res://tests/reset_check.tscn -- az-2016   # R puts the car back on the section it left, not on one close by (no id = all circuits)
godot --headless res://tests/wing_flaps_check.tscn    # every car's front and rear flaps are found and swing open, full and light models
godot --headless --fixed-fps 120 res://tests/straight_mode_check.tscn   # straight mode: zones on every circuit, opening and closing, button and automatic
godot --headless --fixed-fps 120 res://tests/car_damage_check.tscn   # crash damage: what breaks, handling, repair, the setting
godot --headless --fixed-fps 120 res://tests/surface_warning_check.tscn   # the off-track warning names the surface under the wheels: run-off, sand or grass
godot --headless --fixed-fps 120 res://tests/overtake_mode_check.tscn   # overtake mode: detection points, the one second rule, energy, speed gained, button and light
godot --headless res://tests/lap_records_check.tscn   # lap record save / load / compare
godot --headless --fixed-fps 120 res://tests/drivetrain_records_check.tscn   # switching RWD / AWD mid-race: voided lap, records and HUD follow the new combination
godot --headless res://tests/player_driver_check.tscn   # every device: raw input to driving command, same as before the refactor, several devices at once, shifting, rumble
godot --headless res://tests/wheel_test.tscn   # simulated wheel: calibration wizard, pedal / steering mapping, bindings
godot --headless --fixed-fps 120 res://tests/engine_audio_check.tscn   # engine sound follows rpm, throttle and gear changes
godot --headless res://tests/main_menu_check.tscn   # home menu navigation, video background
godot --headless res://tests/menu_music_check.tscn   # menu music plays across the menus and stops at the race
godot --headless res://tests/track_select_check.tscn   # track select with a gamepad: D-pad, stick, another device resting on an axis, after F3; Chinese circuit names
godot --headless res://tests/menu_step_check.tscn   # left / right on tyres and race settings: one stick push or D-pad press is one step, holding a key keeps stepping
godot --headless res://tests/track_model_check.tscn   # 3D circuit model: every track builds, signs not hiding the road, framing, loading fill
godot --headless res://tests/touch_controls_check.tscn   # iPad touch layout: multi-touch steer + pedals, pause menu
godot --headless res://tests/pause_menu_check.tscn   # pause menu: keyboard, gamepad, clicks, restart, back to menu
godot --headless res://tests/gamepad_bindings_check.tscn   # remapping: assign, swap, save, triggers as buttons
godot --headless res://tests/input_settings_check.tscn   # rumble strength and steering deadzone: saving, restart, defaults, bad values
godot --headless res://tests/cockpit_view_check.tscn   # steering wheel split out and turning the right way, eye point, camera cycle
godot --headless res://tests/volume_check.tscn   # volume: keys, gamepad, dragging, mute, saving
godot --headless res://tests/play_time_check.tscn   # play time: counting, background, saving, home menu
godot --headless res://tests/graphics_check.tscn   # quality levels: switch, save, automatic step-down
godot --headless res://tests/steer_assembly_check.tscn   # front wheel assemblies steer, wheels roll without wobble
```

This one needs a real renderer, because the headless one does not keep object positions:

```bash
xvfb-run godot --rendering-driver opengl3 --rendering-method gl_compatibility res://tests/trackside_check.tscn   # nothing placed on the road
```

On 4.8 the autopilot completes a valid timed lap on all 25 circuits; `smoke_test` fails when it does not.

## Credits

Full list with links: [CREDITS.md](CREDITS.md) and [assets/CREDITS-environment.md](assets/CREDITS-environment.md).

| What | Source | Licence |
| --- | --- | --- |
| Car models (RB22, SF-26, W17, R26, MCL40) | Dave Love, Sketchfab | CC BY 4.0 |
| Tyre sidewall textures | zordew, Sketchfab | CC BY 4.0 |
| Circuit centrelines | bacinger/f1-circuits | MIT |
| Elevation data | AWS Terrain Tiles | Public DEM data |
| Surface textures and skies | Poly Haven, ambientCG | CC0 |
| Fonts | Oxanium, Chiron Hei HK (interface), Saira (ad boards) | SIL OFL |

This is an unofficial personal prototype, not affiliated with Formula 1 or any team. Team, car and sponsor names and liveries belong to their owners and are not covered by the licences above.
