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
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F5:
		var ok := SaveManager.save_game()
		SliceUtil.toast(get_tree(), "Game saved." if ok else "Save failed.")
