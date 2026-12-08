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

signal game_saved(slot: int)
signal game_loaded(slot: int)
signal new_game_started

const SAVE_DIR := "user://saves"
const SAVE_VERSION := 1
const SLOT_COUNT := 3

## Autosave to this slot when a day ends. Set to -1 to turn off.
var autosave_slot: int = 0
var current_slot: int = 0

var _participants: Dictionary = {}  # key -> Node


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)


func register(key: String, node: Node) -> void:
	assert(node.has_method("get_save_data") and node.has_method("load_save_data"),
		"%s must implement get_save_data() and load_save_data()" % key)
	if _participants.has(key) and _participants[key] != node:
		push_warning("SaveManager: key '%s' re-registered by another node" % key)
	_participants[key] = node


func unregister(key: String) -> void:
	_participants.erase(key)


func slot_path(slot: int) -> String:
	return "%s/slot_%d.json" % [SAVE_DIR, slot]


func has_save(slot: int = current_slot) -> bool:
	return FileAccess.file_exists(slot_path(slot))


## Resets every system to its defaults. Does not touch save files.
func new_game(slot: int = 0) -> void:
	current_slot = slot
	for node in _live_participants().values():
		if node.has_method("reset_to_defaults"):
			node.reset_to_defaults()
	new_game_started.emit()


func save_game(slot: int = current_slot) -> bool:
	var data := {}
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


func _on_day_ended(_day: int) -> void:
	if autosave_slot >= 0:
		save_game(autosave_slot)
