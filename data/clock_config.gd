class_name ClockConfig
extends Resource
## Tunables for GameClock. Edit res://data/config/clock_config.tres.

## Real seconds for one in-game minute at time_scale 1.0.
@export var real_seconds_per_game_minute: float = 1.0
## Hour the very first day starts at, and the hour you wake after sleeping.
@export_range(0, 23) var wake_hour: int = 7
## Hour the day rolls over (day_ended, then day_started; autosave runs on day_started). 4 means 4 AM.
@export_range(0, 23) var day_rollover_hour: int = 4
## Night window used by is_night().
@export_range(0, 23) var night_start_hour: int = 21
@export_range(0, 23) var night_end_hour: int = 6
