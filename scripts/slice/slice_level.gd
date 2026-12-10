extends Node3D
## Root of the playable slice: buy ingredients at the store, bag them at the
## packing table, and sell to customers who show up on the corner.
## Starting a new game or loading a save is up to the menu that opens this scene.
## F5 saves to the current save slot. New games run the first-time Tutorial.


func _ready() -> void:
	if PlayerProfile.is_tutorial_active():
		add_child(Tutorial.new())
	else:
		SliceUtil.toast.call_deferred(get_tree(), "Buy herb and baggies at the store, bag them in the hideout, sell on the corner.")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("quicksave") and not event.is_echo() and _can_quicksave():
		var ok := SaveManager.save_game()
		SliceUtil.toast(get_tree(), "Game saved." if ok else "Save failed.")


## Not from inside a menu, a shop or a fade (the player is locked then), nor mid-load.
func _can_quicksave() -> bool:
	var player := get_tree().get_first_node_in_group("player")
	return not SceneRouter.is_busy() and (player == null or not player.get("input_locked"))
