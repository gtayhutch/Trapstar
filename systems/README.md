# Core systems

Autoloads registered in `project.godot`, in load order:

| Autoload | Script | What it does |
|---|---|---|
| `Settings` | `settings.gd` | Player options (display, graphics, audio, controls, key rebinds) in `user://settings.cfg` |
| `SaveManager` | `save_manager.gd` | JSON save slots in `user://saves/`, autosave when a day ends |
| `ItemDB` | `item_db.gd` | Loads every `ItemData` `.tres` in `res://data/items/` |
| `GameClock` | `game_clock.gd` | In-game time, day cycle, sleep |
| `Economy` | `economy.gd` | Cash and bank, in whole dollars |
| `Inventory` | `inventory.gd` | Player inventory, slot based with stack limits |
| `Needs` | `needs.gd` | Health, food, water and sleep |
| `Weather` | `weather.gd` | Forecast, rain/snow intensity, wetness, puddles and snow cover (see `docs/weather.md`) |
| `PlayerProfile` | `player_profile.gd` | Player name, character, outfit and tutorial progress |
| `SceneRouter` | `scene_router.gd` | Scene changes with a fade, loading warm-up, continue and new game |
| `Phone` | `phone.gd` | Contacts, texts, deals and the money log behind the phone. Dre is the supplier |
| `PauseMenu` | `res://ui/pause_menu/pause_menu.tscn` | Esc menu in gameplay |
| `GameUI` | `res://ui/game_ui/game_ui.gd` | Hotbar, pockets, phone, map and HUD screens |

Tunables live in `res://data/config/*.tres` and can be edited in the inspector.

## Adding an item

Create a new `ItemData` resource in `res://data/items/`. Set `id`, `display_name`,
`max_stack` and `base_price`. ItemDB picks it up on start; no code changes.

## Saving your own system

```gdscript
func _ready() -> void:
	SaveManager.register("my_system", self)

func get_save_data() -> Dictionary:
	return {"level": level}

func load_save_data(data: Dictionary) -> void:
	level = int(data.get("level", 1))  # JSON numbers load as floats

func reset_to_defaults() -> void:  # optional, called by SaveManager.new_game()
	level = 1
```

## Tests

```
python tools/run_tests.py                     # every test
python tools/run_tests.py test_core_systems   # just one
```
