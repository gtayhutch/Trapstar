# Core systems

Autoloads registered in `project.godot`, in load order:

| Autoload | Script | What it does |
|---|---|---|
| `SaveManager` | `save_manager.gd` | JSON save slots in `user://saves/`, autosave when a day ends |
| `ItemDB` | `item_db.gd` | Loads every `ItemData` `.tres` in `res://data/items/` |
| `GameClock` | `game_clock.gd` | In-game time, day cycle, sleep |
| `Economy` | `economy.gd` | Cash and bank, in whole dollars |
| `Inventory` | `inventory.gd` | Player inventory, slot based with stack limits |
| `Weather` | `weather.gd` | Forecast, rain/snow intensity, wetness, puddles and snow cover (see `docs/weather.md`) |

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
godot --headless --path . -s res://tests/test_core_systems.gd
```
