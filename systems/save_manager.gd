extends Node
## Autoload "SaveManager". Saves and loads every registered system to JSON.
##
## Any node can take part: call SaveManager.register("key", self) in _ready()
## and implement:
##   func get_save_data() -> Dictionary
##   func load_save_data(data: Dictionary) -> void
##   func reset_to_defaults() -> void   # optional, used by new_game()
## Values must be JSON friendly (numbers, strings, bools, arrays, dictionaries).
## JSON turns every number into a float, so cast with int() when loading.
##
## Nodes in the game scene (the level, work stations) register after a load has
## already run, because the save is read before the scene opens. Their part of
## the save is held and handed to them as soon as they register.

signal game_saved(slot: int)
signal game_loaded(slot: int)
signal new_game_started

const SAVE_VERSION := 1
const SLOT_COUNT := 3

## Folder the slots live in. Test runs get their own (see RunMode), so running
## the tests never touches the player's saves.
var SAVE_DIR := RunMode.user_path("user://saves")

## Autosave the current slot when a new day starts (4 AM) during play.
var autosave := true
## Old switch kept for scripts and tests: -1 turns autosave off. Autosave always
## writes the slot being played.
var autosave_slot: int = 0:
	set(value):
		autosave_slot = value
		autosave = value >= 0
var current_slot: int = 0

var _participants: Dictionary = {}  # key -> Node
## Saved data for keys whose node hasn't registered yet (scene nodes after a load).
var _pending: Dictionary = {}
var _autosave_after_sleep := false


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)


func register(key: String, node: Node) -> void:
	assert(node.has_method("get_save_data") and node.has_method("load_save_data"),
		"%s must implement get_save_data() and load_save_data()" % key)
	if _participants.has(key) and is_instance_valid(_participants[key]) and _participants[key] != node:
		push_warning("SaveManager: key '%s' re-registered by another node" % key)
	_participants[key] = node
	if _pending.has(key):
		var data: Variant = _pending[key]
		_pending.erase(key)
		node.load_save_data(data)


func unregister(key: String) -> void:
	_participants.erase(key)


func slot_path(slot: int) -> String:
	return "%s/slot_%d.json" % [SAVE_DIR, slot]


func has_save(slot: int = current_slot) -> bool:
	return FileAccess.file_exists(slot_path(slot))


## Resets every system to its defaults. Does not touch save files.
func new_game(slot: int = 0) -> void:
	current_slot = slot
	_pending.clear()
	for node in _live_participants().values():
		if node.has_method("reset_to_defaults"):
			node.reset_to_defaults()
	new_game_started.emit()


func save_game(slot: int = current_slot) -> bool:
	# Parts whose node isn't in the scene right now keep what was loaded.
	var data := _pending.duplicate(true)
	for key in _live_participants():
		data[key] = _participants[key].get_save_data()
	var payload := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"meta": _build_meta(),
		"data": data,
	}
	# Write to a temp file first so a crash mid-write can't corrupt the slot.
	var path := slot_path(slot)
	var tmp_path := path + ".tmp"
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: can't write %s (%s)" % [tmp_path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	var err := DirAccess.rename_absolute(tmp_path, path)
	if err != OK:
		push_error("SaveManager: can't replace %s (%s)" % [path, error_string(err)])
		return false
	current_slot = slot
	game_saved.emit(slot)
	return true


func load_game(slot: int = current_slot) -> bool:
	var payload := _read_slot(slot)
	if payload.is_empty():
		return false
	payload = _migrate(payload)
	var data: Dictionary = payload.get("data", {})
	_pending.clear()
	for key in data:
		if not _live_participants().has(key):
			_pending[key] = data[key]
	for key in _live_participants():
		var node: Node = _participants[key]
		if data.has(key):
			node.load_save_data(data[key])
		elif node.has_method("reset_to_defaults"):
			# System added after this save was made: start it fresh.
			node.reset_to_defaults()
	current_slot = slot
	game_loaded.emit(slot)
	return true


func delete_save(slot: int) -> void:
	if has_save(slot):
		DirAccess.remove_absolute(slot_path(slot))


## Summary for a load menu: { slot, saved_at, day, time, cash, name } or {} if empty.
func get_slot_info(slot: int) -> Dictionary:
	var payload := _read_slot(slot)
	if payload.is_empty():
		return {}
	var info: Dictionary = payload.get("meta", {}).duplicate()
	info["slot"] = slot
	info["saved_at"] = payload.get("saved_at", "")
	return info


func _read_slot(slot: int) -> Dictionary:
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("SaveManager: %s is not a valid save" % path)
		return {}
	return parsed


## Upgrade older save layouts here when SAVE_VERSION goes up.
func _migrate(payload: Dictionary) -> Dictionary:
	var version := int(payload.get("version", 0))
	if version > SAVE_VERSION:
		push_warning("SaveManager: save is from a newer version (%d)" % version)
	return payload


func _build_meta() -> Dictionary:
	var meta := {}
	var clock := get_node_or_null("/root/GameClock")
	if clock:
		meta["day"] = clock.day
		meta["time"] = clock.get_time_string()
	var economy := get_node_or_null("/root/Economy")
	if economy:
		meta["cash"] = economy.cash
	var profile := get_node_or_null("/root/PlayerProfile")
	if profile:
		meta["name"] = profile.display_name
	return meta


func _live_participants() -> Dictionary:
	for key in _participants.keys():
		if not is_instance_valid(_participants[key]):
			_participants.erase(key)
	return _participants


## Hooked to GameClock.day_started, so the save holds the new day (and its
## fresh daily totals), not 4:00 AM of the day that just ended.
func _on_day_started(_day: int) -> void:
	if not autosave or not _in_gameplay():
		return
	var needs := get_node_or_null("/root/Needs")
	if needs and needs.sleeping:
		# Sleeping skips the night in one go: save once the player is awake.
		if not _autosave_after_sleep:
			_autosave_after_sleep = true
			needs.sleep_finished.connect(_on_sleep_finished, CONNECT_ONE_SHOT)
		return
	save_game(current_slot)


func _on_sleep_finished(_minutes: int) -> void:
	_autosave_after_sleep = false
	# Wait for the end of the frame: after a blackout the player is sent home right
	# after waking, and the save should hold the home position, not where they fell.
	_save_after_wake.call_deferred()


func _save_after_wake() -> void:
	if autosave and _in_gameplay():
		save_game(current_slot)


## Autosave only while a game is being played (not on menus or in tests' bare trees).
func _in_gameplay() -> bool:
	return is_inside_tree() and get_tree().get_first_node_in_group(&"game_level") != null
