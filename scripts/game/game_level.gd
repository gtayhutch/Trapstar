extends Node3D
## Root of the game in Back of the Yards: the city map plus the places the core
## loop runs through. Buy herb from Dre in the alley off Pauline, baggies at the
## food mart on 47th, bag it up in your garage off Justina, and sell on the
## corner of Laughlin and 50th. New games run the first-time Tutorial.
## F5 saves to the current save slot. Saves keep where the player stood.

@onready var _spawn: Node3D = $Sites/Home/PlayerSpawn


func _ready() -> void:
	add_to_group(&"game_level")
	_place_player()
	# After placing at home: a loaded save then moves the player to where they saved.
	SaveManager.register("level", self)
	if PlayerProfile.is_tutorial_active():
		add_child(Tutorial.new())
	else:
		SliceUtil.toast.call_deferred(get_tree(), MapNames.fill_streets("Dre's in the alley off {pauline}, baggies at the food mart on {s47}, bag up in your garage, sell at {laughlin} and {s50}.",
				{"pauline": "S Pauline St", "s47": "W 47th St", "laughlin": "S Laughlin St", "s50": "W 50th St"}))


## Puts the player at home, on the ground.
func _place_player() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null or _spawn == null:
		return
	var map := MapSite.find_map(get_tree())
	var p := _spawn.global_position
	var y := map.ground_height(p.x, p.z) if map else p.y
	_move_player(player, Vector3(p.x, y + 1.0, p.z), _spawn.global_rotation.y)


## After passing out (see Needs), the player wakes up at home.
func send_player_home() -> void:
	_place_player()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("quicksave") and not event.is_echo() and _can_quicksave():
		var ok := SaveManager.save_game()
		SliceUtil.toast(get_tree(), "Game saved." if ok else "Save failed.")


# --- Save ---

func get_save_data() -> Dictionary:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return {}
	var p := player.global_position
	return {"pos": [p.x, p.y, p.z], "yaw": player.rotation.y}


func load_save_data(data: Dictionary) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var pos: Array = data.get("pos", [])
	if player == null or pos.size() != 3:
		return
	var p := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	if not p.is_finite() or p.y < -50.0:
		return  # a bad save: leave the player at home
	_move_player(player, p + Vector3.UP * 0.05, float(data.get("yaw", player.rotation.y)))


func reset_to_defaults() -> void:
	_place_player()


func _move_player(player: Node3D, pos: Vector3, yaw: float) -> void:
	if player.has_method("teleport"):
		player.teleport(pos, yaw)
	else:
		player.global_position = pos
		player.rotation.y = yaw


## Not from inside a menu, a shop or a fade (the player is locked then), nor mid-load.
func _can_quicksave() -> bool:
	var player := get_tree().get_first_node_in_group("player")
	return not SceneRouter.is_busy() and (player == null or not player.get("input_locked"))
