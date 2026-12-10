extends Node
## Autoload "GameClock". In-game time and the day cycle.
## Tunables live in res://data/config/clock_config.tres.

signal minute_passed(day: int, hour: int, minute: int)
signal hour_passed(day: int, hour: int)
signal day_ended(day: int)
signal day_started(day: int)
signal paused_changed(is_paused: bool)

const MINUTES_PER_DAY := 1440
const CONFIG_PATH := "res://data/config/clock_config.tres"

var config: ClockConfig
var day: int = 1
## Minutes since midnight, 0 to 1439.
var minute_of_day: int = 0
## Multiplier on how fast time runs. 0 also stops time.
var time_scale: float = 1.0
var paused: bool = false:
	set(value):
		if value != paused:
			paused = value
			paused_changed.emit(paused)

var hour: int:
	get: return minute_of_day / 60
var minute: int:
	get: return minute_of_day % 60

var _accum: float = 0.0


func _ready() -> void:
	config = load(CONFIG_PATH) as ClockConfig
	if config == null:
		push_warning("GameClock: %s missing, using defaults" % CONFIG_PATH)
		config = ClockConfig.new()
	reset_to_defaults()
	SaveManager.register("clock", self)
	day_started.connect(SaveManager._on_day_started)


func _process(delta: float) -> void:
	if paused or time_scale <= 0.0:
		return
	_accum += delta * time_scale
	var step := maxf(config.real_seconds_per_game_minute, 0.001)
	while _accum >= step:
		_accum -= step
		_tick()


## Moves time forward n minutes, firing every signal on the way.
func advance_minutes(n: int) -> void:
	for i in n:
		_tick()


## Skips to the next time the clock reads target_hour:00 (default: wake hour).
## Use this for sleeping. Returns the number of minutes skipped.
func sleep_until(target_hour: int = -1) -> int:
	if target_hour < 0:
		target_hour = config.wake_hour
	var target := target_hour * 60
	var skip := posmod(target - minute_of_day, MINUTES_PER_DAY)
	if skip == 0:
		skip = MINUTES_PER_DAY
	advance_minutes(skip)
	return skip


func is_night() -> bool:
	var s := config.night_start_hour
	var e := config.night_end_hour
	if s <= e:
		return hour >= s and hour < e
	return hour >= s or hour < e


## "7:05 AM" style string.
func get_time_string() -> String:
	var h12 := hour % 12
	if h12 == 0:
		h12 = 12
	return "%d:%02d %s" % [h12, minute, "AM" if hour < 12 else "PM"]


## Fraction of the day from 0.0 (midnight) to 1.0. Handy for sun rotation.
func get_day_fraction() -> float:
	return (minute_of_day + _accum / maxf(config.real_seconds_per_game_minute, 0.001)) / MINUTES_PER_DAY


func _tick() -> void:
	minute_of_day = (minute_of_day + 1) % MINUTES_PER_DAY
	# Roll the day first, so every listener of this minute (Phone.now(), deal
	# timers, the HUD) sees the new day at the rollover minute, never a moment
	# that reads as 24 hours in the past.
	if minute_of_day == config.day_rollover_hour * 60:
		day_ended.emit(day)
		day += 1
		day_started.emit(day)
	minute_passed.emit(day, hour, minute)
	if minute == 0:
		hour_passed.emit(day, hour)


# --- Save ---

func reset_to_defaults() -> void:
	day = 1
	minute_of_day = config.wake_hour * 60
	time_scale = 1.0
	_accum = 0.0


func get_save_data() -> Dictionary:
	return {"day": day, "minute_of_day": minute_of_day}


func load_save_data(data: Dictionary) -> void:
	day = int(data.get("day", 1))
	minute_of_day = posmod(int(data.get("minute_of_day", config.wake_hour * 60)), MINUTES_PER_DAY)
	_accum = 0.0
