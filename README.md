# Trapstar

A single player, low poly business sim with a grindy loop: produce, sell, earn, reinvest, expand.

## Requirements

- [Godot 4.8](https://godotengine.org/download) (standard build, GDScript; 4.8 RC 3 until 4.8 stable ships)
- Windows export templates for 4.8 (Editor > Manage Export Templates)

## Getting started

1. Clone the repo.
2. Open Godot, choose **Import**, and select `project.godot`.
3. Press **F5** to run the main scene.

## Tests

Run every headless test with `python tools/run_tests.py` (set `GODOT` to your Godot binary if it
isn't on PATH), or name some: `python tools/run_tests.py settings metro`. Tests run at a fixed
60 fps and keep their saves and settings under `user://test/`, so they never touch your own saves.
A test fails on any failed check, a script error, a timeout, or if it never finishes. Logs go to
`.godot/test_logs/`. New tests extend `tests/_base.gd` for `check()`, `finish()` and the scene waits.

## Playable slice

`scenes/slice/slice.tscn` is a small block with three spots:

1. **Corner Store** (west): press E at the counter to buy Dried Herb ($15) and Baggies ($1).
2. **Hideout** (east): press E at the packing table to bag 1 herb into 1 Bagged Herb (3 seconds), then E again to collect.
3. **The Corner** (by the lamp post): customers walk up wanting 1 to 2 bags and offer 90 to 130% of the $40 base price. Press E to sell. They leave if you take too long.

F5 saves to the current save slot. Loading a save is left to the main menu. Run the slice test with
`godot --headless --path . -s res://tests/test_slice.gd`.

## Back of the Yards map

`scenes/world/back_of_the_yards.tscn` is a low poly blockout of the neighborhood built from
USGS lidar and OpenStreetMap data: terrain, streets, alleys, sidewalks and about 5,600
buildings with real heights. Open the scene and press F6 to walk it. Sources, licenses,
required credits and how to rebuild the data are in [docs/map_data.md](docs/map_data.md).
Run the map test with `godot --headless --path . -s res://tests/test_map.gd`.

People walk the sidewalks around the camera (`scripts/world/pedestrian_system.gd`), turning
at corners and crossing at junctions, fewer at night. They are Garrison's own NPC
models (`assets/npcs/`, see its README), as are the corner customers and the store clerks.
Toggle with the Map node's `pedestrians` setting. Test:
`godot --headless --path . -s res://tests/test_pedestrians.gd`.

Where a real footprint matches one of the whole-building models in `assets/buildings/`
(`scripts/world/building_models.gd`), that model replaces the modular facade. These and the
weathered stop sign are Sketchfab models under CC-BY 4.0: the authors that the game credits
must name are listed in [assets/buildings/CREDITS.md](assets/buildings/CREDITS.md). Alleys get
dumpsters and main-street corners get mailboxes (Garrison's models, `assets/street/`).

Chicago police SUVs patrol the streets and pull over now and then with the light bar
flashing; a Chicago garbage truck works the alleys from 6 AM to 3 PM, stopping every few
houses. They drive the road network (`scripts/world/traffic_system.gd`, `vehicle.gd`), keep
right, turn at crossings, put on headlights at night and stop for the player and people in
front of them. Toggle with the Map node's `traffic` setting. Streets are lit by Garrison's
Chicago twin-lantern posts; alleys keep cobra-head lamps. Models: `assets/vehicles/` and
`assets/street/chicago_lantern/` (see `assets/vehicles/README.md`). Test:
`godot --headless --path . -s res://tests/test_traffic.gd`.

### Map and minimap

Press M for the full map of the neighborhood (drag or W A S D to pan, wheel to zoom,
Space to find yourself). A round minimap sits in the top left and turns with the player.
Both are drawn from the same map data and show the player, landmarks (Home, Dre, the food
mart, the garage, the corner) and active objectives: the tutorial step with its route,
and accepted phone deals at their meet spot. Code is in `ui/map/`.

Street, landmark and neighborhood names come from `data/map/map_labels.json`. The left
side is the street id in the map data, the right side is the name players see on the map,
minimap and street signs, so renaming a street is a one-line edit there. Map art from the UI art
list in `assets/ui/map/` (white silhouettes: `lm_home`, `lm_plug`, `lm_store`, `lm_hideout`,
`lm_corner`, `objective`, `customer`, `player_arrow`, `north`, `minimap_ring`) and replaces
the drawn glyphs; until then they're drawn in code. Test: `godot --headless --path . -s res://tests/test_city_map.gd`.

## Menus and settings

Boot goes splash (studio card, then the content advisory) to the main menu. Any key skips a card, Esc skips both.
The Settings screen (main menu and pause menu) covers window mode, monitor, window size, V-Sync (off, on, adaptive,
mailbox), frame cap, an FPS counter, graphics presets (Low, Medium, High, Ultra, Custom), AMD FSR 1.0/2.2 upscaling with
render scale and sharpening, MSAA, FXAA/SMAA, TAA, texture filtering, shadows, SSAO, SSIL, SSR, bloom, fog,
volumetric fog, view distance, level of detail, brightness, volume (Master, Music, SFX buses), mouse sensitivity,
invert Y, FOV and key rebinding. Nodes that should follow the view distance join the `view_distance` group and
implement `set_view_distance(facade_radius)`.
It saves to `user://settings.cfg`. The shared look lives in `ui/theme/trapstar_theme.tres` (Oswald and Barlow, both SIL OFL).

Menu art is picked up by file name, no code changes needed (see `ui/common/ui_art.gd`). Until a file exists the
screens use text and a shader-drawn placeholder skyline.

| File (`.webp`, `.png` or `.jpg`) | Size | Notes |
| --- | --- | --- |
| `assets/ui/splash/studio_logo` | 1920 x 960 | Transparent background, light artwork. Shown on black. |
| `assets/ui/menu/title_logo` | 2160 x 720 | Transparent background. Replaces the TRAPSTAR text. |
| `assets/ui/menu/menu_background` | 3840 x 2160 | Keep the left third dark and quiet; the buttons sit there. |
| `assets/audio/music/menu_theme` (`.ogg`) | | Loops on the main menu, Music bus. |

Run the settings test with `godot --headless --path . -s res://tests/test_settings.gd`.

## Project layout

| Folder | Contents |
| --- | --- |
| `scenes/` | Scenes (`.tscn`), grouped by feature. Entry scene: `scenes/boot/splash.tscn`. `scenes/slice/slice.tscn` is a small test level used by the tests |
| `scripts/` | GDScript files, grouped by feature |
| `data/` | Resources for items, recipes, prices and config (`.tres`) |
| `ui/` | Menus, HUD and other UI scenes and themes |
| `assets/` | Models, textures, audio and fonts |
| `tools/` | Offline scripts (map data pipeline), ignored by Godot |
| `docs/` | Notes such as map data sources and licenses |

## Input

| Action | Default |
| --- | --- |
| `move_forward` / `move_back` / `move_left` / `move_right` | W / S / A / D |
| `jump` | Space |
| `sprint` | Shift |
| `interact` | E |
| `pause` | Esc |
| `inventory` | I |
| `phone` | Tab |
| `map` | M |
| `walk` | Left Alt (hold) |
| `toggle_view` | V |

## Player and camera

The player is the character picked on Character Select, in its outfit
(`scripts/slice/player.gd`, `scripts/character/player_model.gd`). V switches between first and
third person; the choice is saved as the Camera view setting (Settings > Controls > Camera).

- **Third person**: over-the-shoulder follow camera. The mouse orbits it, the body turns
  toward the way it moves, and the camera sweeps a sphere back from the head so walls pull it
  in instead of clipping through (people don't block it). Shoulder side and distance are
  settings. Interaction still aims with the crosshair but only reaches things within arm's
  length of the player.
- **First person**: the camera sits in the head. With Show body in first person on, a
  headless copy of the body is drawn under the camera (legs angle into strafes and backpedal
  backwards) while the full body casts the shadow.
- **Animation**: an AnimationTree blends idle, walk (hold Alt) and run (default and sprint) by
  gait, scales playback to the real ground speed, and fades in the stairs clip when climbing.

Test: `godot --headless --path . -s res://tests/test_player_view.gd`.

## Exporting for Windows

Use **Project > Export > Windows Desktop**. Builds go to `build/windows/Trapstar.exe` (ignored by git).

## Settings

- Renderer: Forward+
- Physics: Jolt
- Base resolution 1920x1080, window opens at 1280x720
