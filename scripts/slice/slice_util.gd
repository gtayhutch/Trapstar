class_name SliceUtil
extends RefCounted
## Small shared helpers for the playable slice.


static func item_name(item_id: StringName) -> String:
	if ItemDB.has_item(item_id):
		return ItemDB.get_item(item_id).display_name
	return String(item_id)


static func money(amount: int) -> String:
	return UiKit.money(amount)


## Shows a short message on the HUD, if one is present.
static func toast(tree: SceneTree, text: String) -> void:
	tree.call_group("hud", "show_toast", text)
