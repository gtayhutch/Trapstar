extends Node3D
## Root of the playable slice: buy ingredients at the store, bag them at the
## packing table, and sell to customers who show up on the corner.
## Continues from save slot 0 if one exists. F5 saves.


func _ready() -> void:
	var msg := "Buy herb and baggies at the store, bag them in the hideout, sell on the corner."
	if SaveManager.has_save(0) and SaveManager.load_game(0):
		msg = "Save loaded. " + msg
	SliceUtil.toast.call_deferred(get_tree(), msg)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F5:
		var ok := SaveManager.save_game(0)
		SliceUtil.toast(get_tree(), "Game saved." if ok else "Save failed.")
