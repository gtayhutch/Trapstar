# Trapstar

A single player, low poly business sim with a grindy loop: produce, sell, earn, reinvest, expand.

## Requirements

- [Godot 4.7](https://godotengine.org/download) (standard build, GDScript)
- Windows export templates for 4.7 (Editor > Manage Export Templates)

## Getting started

1. Clone the repo.
2. Open Godot, choose **Import**, and select `project.godot`.
3. Press **F5** to run the main scene.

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

## Project layout

| Folder | Contents |
| --- | --- |
| `scenes/` | Scenes (`.tscn`), grouped by feature. Entry scene: `scenes/main/main.tscn` |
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

## Exporting for Windows

Use **Project > Export > Windows Desktop**. Builds go to `build/windows/Trapstar.exe` (ignored by git).

## Settings

- Renderer: Forward+
- Physics: Jolt
- Base resolution 1920x1080, window opens at 1280x720
