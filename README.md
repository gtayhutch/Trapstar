# Trapstar

A single player, low poly business sim with a grindy loop: produce, sell, earn, reinvest, expand.

## Requirements

- [Godot 4.7](https://godotengine.org/download) (standard build, GDScript)
- Windows export templates for 4.7 (Editor > Manage Export Templates)

## Getting started

1. Clone the repo.
2. Open Godot, choose **Import**, and select `project.godot`.
3. Press **F5** to run the main scene.

## Project layout

| Folder | Contents |
| --- | --- |
| `scenes/` | Scenes (`.tscn`), grouped by feature. Entry scene: `scenes/main/main.tscn` |
| `scripts/` | GDScript files, grouped by feature |
| `data/` | Resources for items, recipes, prices and config (`.tres`) |
| `ui/` | Menus, HUD and other UI scenes and themes |
| `assets/` | Models, textures, audio and fonts |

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
