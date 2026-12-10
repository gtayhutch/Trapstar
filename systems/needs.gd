extends Node
## Autoload "Needs". The player's health, food, water and sleep, each 0 to 100.
##
## Food, water and sleep drain as game time passes (GameClock.minute_passed), so
## sleeping or skipping time drains them too. Eating and drinking restore them
## (consumable items, see ItemData.restores_*), sleeping at home restores sleep.
## Health drops while starving or dehydrated and slowly heals while fed and
## watered. At 0 health you black out, at 0 sleep you collapse: both emit
## passed_out, and the game scene takes you home.
## Tuning lives in res://data/config/needs_config.tres (NeedsConfig).

signal changed
## level is 1 when a bar drops below config.low, 2 below config.critical.
signal warning(stat: StringName, level: int)
## reason is &"health" (blacked out) or &"sleep" (collapsed).
signal passed_out(reason: StringName)
signal sleep_started(minutes: int)
signal sleep_finished(minutes: int)
signal item_used(id: StringName)

const CONFIG_PATH := "res://data/config/needs_config.tres"
const STATS: Array[StringName] = [&"health", &"food", &"water", &"sleep"]
const MAX := 100.0

var config: NeedsConfig
var health := MAX
var food := MAX
var water := MAX
var sleep := MAX
## True while time is being skipped in bed.
var sleeping := false
## Set by the player each frame while sprinting, so food and water drain faster.
var exerting := false
## Turn off to freeze every bar (cutscenes, debugging).
var enabled := true

var _levels := {}  # stat -> last warning level, so each warning fires once
var _out := false


func _ready() -> void:
	config = load(CONFIG_PATH) as NeedsConfig
	if config == null:
		push_warning("Needs: %s missing, using defaults" % CONFIG_PATH)
		config = NeedsConfig.new()
	reset_to_defaults()
	SaveManager.register("needs", self)
	GameClock.minute_passed.connect(_on_minute)


func get_value(stat: StringName) -> float:
	return float(get(stat))


func set_value(stat: StringName, value: float) -> void:
	set(stat, clampf(value, 0.0, MAX))
	_check_levels()
	changed.emit()
	_check_pass_out()


## Adds (or with a negative amount, removes) points from a bar.
func change(stat: StringName, amount: float) -> void:
	set_value(stat, get_value(stat) + amount)


func is_low(stat: StringName) -> bool:
	return get_value(stat) < config.low


func is_critical(stat: StringName) -> bool:
	return get_value(stat) < config.critical


# --- Effects the player reads ---

## Multiplier on walk and sprint speed.
func speed_multiplier() -> float:
	return config.low_speed_multiplier if (is_low(&"sleep") or is_low(&"health")) else 1.0


func can_sprint() -> bool:
	return not (is_critical(&"food") or is_critical(&"water") or is_critical(&"sleep"))


## 0 to 1, how strongly the screen should darken from tiredness.
func tiredness() -> float:
	return clampf(1.0 - sleep / config.low, 0.0, 1.0)


## 0 to 1, how strongly the screen should flash red from injury.
func injury() -> float:
	return clampf(1.0 - health / 30.0, 0.0, 1.0)


# --- Time passing ---

func _on_minute(_d: int, _h: int, _m: int) -> void:
	if enabled:
		tick(1.0)


## Runs `minutes` of needs drain and healing. Called once a game minute.
func tick(minutes: float) -> void:
	var hours := minutes / 60.0
	var drain := config.asleep_drain_multiplier if sleeping else (config.sprint_drain_multiplier if exerting else 1.0)
	food = maxf(food - MAX / config.food_hours_to_empty * hours * drain, 0.0)
	water = maxf(water - MAX / config.water_hours_to_empty * hours * drain, 0.0)
	if sleeping:
		sleep = minf(sleep + MAX / config.hours_to_full_rest * hours, MAX)
	else:
		sleep = maxf(sleep - MAX / config.sleep_hours_to_empty * hours, 0.0)
	var dmg := 0.0
	if food <= 0.0:
		dmg += config.starving_damage
	if water <= 0.0:
		dmg += config.dehydrated_damage
	if dmg > 0.0:
		health = maxf(health - dmg * hours, 0.0)
	elif food >= config.regen_threshold and water >= config.regen_threshold:
		var regen := config.regen_per_hour * (config.asleep_regen_multiplier if sleeping else 1.0)
		health = minf(health + regen * hours, MAX)
	_check_levels()
	changed.emit()
	_check_pass_out()


func _check_pass_out() -> void:
	if not sleeping and not _out:
		if health <= 0.0:
			_pass_out(&"health")
		elif sleep <= 0.0:
			_pass_out(&"sleep")


func _check_levels() -> void:
	for stat in STATS:
		var v := get_value(stat)
		var level := 2 if v < config.critical else (1 if v < config.low else 0)
		var old: int = _levels.get(stat, 0)
		_levels[stat] = level
		if level > old:
			warning.emit(stat, level)


## Deferred, so passing out never skips time from inside a clock tick.
func _pass_out(reason: StringName) -> void:
	_out = true
	_emit_pass_out.call_deferred(reason)


func _emit_pass_out(reason: StringName) -> void:
	if not _out:
		return  # A new game or a load happened in between.
	if passed_out.get_connections().is_empty():
		recover_from(reason)  # Nobody to show it (tests): recover on the spot.
	else:
		passed_out.emit(reason)  # The listener calls recover_from when ready.


func is_passed_out() -> bool:
	return _out


# --- Eating and drinking ---

func is_consumable(id: StringName) -> bool:
	var item := ItemDB.get_item(id)
	return item != null and item.is_consumable()


## Why an item can't be used right now, or "" when it can.
func use_blocker(id: StringName) -> String:
	var item := ItemDB.get_item(id)
	if item == null or not item.is_consumable():
		return "You can't use that."
	if not Inventory.has(id):
		return "You don't have any %s." % item.display_name
	var helps := false
	for stat in STATS:
		if item.restore_amount(stat) > 0 and get_value(stat) < MAX - 1.0:
			helps = true
	if not helps:
		return "You don't need %s right now." % item.display_name
	return ""


## Eats or drinks one of an item from the pockets. Returns a message to show.
func use_item(id: StringName) -> String:
	var why := use_blocker(id)
	if why != "":
		return why
	var item := ItemDB.get_item(id)
	Inventory.remove_item(id, 1)
	for stat in STATS:
		var amount := item.restore_amount(stat)
		if amount != 0:
			set(stat, clampf(get_value(stat) + amount, 0.0, MAX))
	_check_levels()
	changed.emit()
	item_used.emit(id)
	_check_pass_out()  # an energy drink at 3 HP knocks you out now, not next minute
	return "%s the %s." % [item.past_tense(), item.display_name.to_lower()]


# --- Sleeping ---

func can_sleep() -> bool:
	return sleep < config.tired_enough_to_sleep


## Minutes a sleep started now would last: until the wake hour in the evening
## and at night, otherwise a nap that ends once rested.
func planned_sleep_minutes() -> int:
	var wake := GameClock.config.wake_hour
	var h := GameClock.hour
	if h >= config.bedtime_hour or h < wake:
		var target := wake * 60
		var skip := posmod(target - GameClock.minute_of_day, GameClock.MINUTES_PER_DAY)
		return skip if skip > 0 else GameClock.MINUTES_PER_DAY
	var per_minute := MAX / config.hours_to_full_rest / 60.0
	var need := ceili((MAX - sleep) / per_minute)
	return clampi(need, config.min_nap_minutes, roundi(config.hours_to_full_rest * 60.0))


func is_bedtime() -> bool:
	var h := GameClock.hour
	return h >= config.bedtime_hour or h < GameClock.config.wake_hour


## Sleeps: skips game time while sleep refills. Returns the minutes slept.
## announce false holds back sleep_finished (recover_from sends it once the
## blackout penalties and top-ups are applied, so an autosave sees the final state).
func sleep_now(minutes: int = -1, announce := true) -> int:
	if minutes < 0:
		minutes = planned_sleep_minutes()
	sleeping = true
	sleep_started.emit(minutes)
	GameClock.advance_minutes(minutes)
	sleeping = false
	_check_levels()
	changed.emit()
	if announce:
		sleep_finished.emit(minutes)
	return minutes


## After passing out: applies the penalty, skips time, returns a message.
func recover_from(reason: StringName) -> String:
	if reason == &"health":
		var lost := floori(Economy.cash * config.blackout_cash_loss)
		if lost > 0:
			Economy.spend_cash(lost, "blackout")
		var slept := sleep_now(config.blackout_hours * 60, false)
		health = maxf(health, config.blackout_health)
		food = maxf(food, config.low)
		water = maxf(water, config.low)
		_out = false
		_check_levels()
		changed.emit()
		sleep_finished.emit(slept)
		return "You blacked out. You woke up at home, %s lighter." % "$%d" % lost if lost > 0 \
			else "You blacked out and woke up at home."
	var lost2 := floori(Economy.cash * config.collapse_cash_loss)
	if lost2 > 0:
		Economy.spend_cash(lost2, "collapse")
	var slept2 := sleep_now(planned_sleep_minutes(), false)
	# Somebody got you home and fed: wake with enough to get going, so you don't
	# keel over again a minute later.
	health = maxf(health, config.blackout_health)
	food = maxf(food, config.low)
	water = maxf(water, config.low)
	_out = false
	_check_levels()
	changed.emit()
	sleep_finished.emit(slept2)
	return "You collapsed from exhaustion. Somebody got you home, and %s went missing." % "$%d" % lost2 if lost2 > 0 \
		else "You collapsed from exhaustion and woke up at home."


# --- Save ---

func reset_to_defaults() -> void:
	health = config.start_health
	food = config.start_food
	water = config.start_water
	sleep = config.start_sleep
	sleeping = false
	exerting = false
	_out = false
	_levels.clear()
	_check_levels()
	changed.emit()


func get_save_data() -> Dictionary:
	return {"health": health, "food": food, "water": water, "sleep": sleep}


func load_save_data(data: Dictionary) -> void:
	var start := {&"health": config.start_health, &"food": config.start_food,
		&"water": config.start_water, &"sleep": config.start_sleep}
	for stat in STATS:
		set(stat, clampf(float(data.get(stat, start[stat])), 0.0, MAX))
	sleeping = false
	exerting = false
	_out = false
	_levels.clear()
	_check_levels()
	changed.emit()
