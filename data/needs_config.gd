class_name NeedsConfig
extends Resource
## Tuning for the player's needs: health, food, water and sleep. All values are
## on a 0 to 100 scale and all rates are per in-game hour. Edit
## res://data/config/needs_config.tres to tune without touching code.

@export_group("Starting values")
@export_range(0, 100) var start_health := 100.0
@export_range(0, 100) var start_food := 80.0
@export_range(0, 100) var start_water := 80.0
@export_range(0, 100) var start_sleep := 100.0

@export_group("Drain while awake")
## Hours for a full food bar to run out.
@export var food_hours_to_empty := 30.0
## Hours for a full water bar to run out.
@export var water_hours_to_empty := 20.0
## Waking hours before a fully rested player runs out of sleep.
@export var sleep_hours_to_empty := 20.0
## Food and water drain this much faster while sprinting.
@export var sprint_drain_multiplier := 1.5

@export_group("Sleeping")
## Hours of sleep that take the sleep bar from empty to full.
@export var hours_to_full_rest := 8.0
## Food and water drain at this fraction of the awake rate while asleep.
@export var asleep_drain_multiplier := 0.5
## You can only go to bed once sleep is below this.
@export_range(0, 100) var tired_enough_to_sleep := 80.0
## From this hour on (and before the wake hour) bed means sleeping until morning.
## Earlier in the day it's a nap that ends once you're rested.
@export_range(0, 23) var bedtime_hour := 18
## Shortest nap, in game minutes.
@export var min_nap_minutes := 60

@export_group("Health")
## Health lost per hour while food is at 0.
@export var starving_damage := 8.0
## Health lost per hour while water is at 0.
@export var dehydrated_damage := 12.0
## Health gained per hour while food and water are both at or above regen_threshold.
@export var regen_per_hour := 4.0
@export var regen_threshold := 40.0
## Healing is this many times faster while asleep.
@export var asleep_regen_multiplier := 2.0

@export_group("Effects")
## Below this a bar is low: a warning and a slower walk (sleep and health).
@export_range(0, 100) var low := 25.0
## Below this a bar is critical: no sprinting (food, water, sleep), stronger effects.
@export_range(0, 100) var critical := 10.0
## Walk and sprint speed while tired or hurt.
@export_range(0.1, 1.0) var low_speed_multiplier := 0.85

@export_group("Passing out")
## Health after blacking out (health hit 0).
@export_range(1, 100) var blackout_health := 35.0
## Share of carried cash lost when you black out from injury.
@export_range(0, 1) var blackout_cash_loss := 0.2
## Game hours you're out after blacking out from injury.
@export var blackout_hours := 8
## Share of carried cash lost when you collapse from exhaustion (sleep hit 0).
@export_range(0, 1) var collapse_cash_loss := 0.1
