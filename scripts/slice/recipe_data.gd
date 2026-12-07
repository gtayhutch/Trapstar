class_name RecipeData
extends Resource
## A crafting recipe: consumes `inputs` from the Inventory and produces `output_id`.

@export var id: StringName
@export var display_name := ""
## Item id -> quantity consumed per craft.
@export var inputs: Dictionary[StringName, int] = {}
@export var output_id: StringName
@export var output_qty := 1
## Real-time seconds one craft takes.
@export var craft_seconds := 4.0


func can_craft() -> bool:
	for item_id: StringName in inputs:
		if not Inventory.has(item_id, inputs[item_id]):
			return false
	return true


## Human readable list of inputs, e.g. "2x Raw Leaf, 1x Baggie".
func describe_inputs() -> String:
	var parts: PackedStringArray = []
	for item_id: StringName in inputs:
		parts.append("%dx %s" % [inputs[item_id], SliceUtil.item_name(item_id)])
	return ", ".join(parts)


## Removes the inputs from the Inventory. Returns false (and removes nothing) if any are missing.
func consume_inputs() -> bool:
	if not can_craft():
		return false
	for item_id: StringName in inputs:
		Inventory.remove_item(item_id, inputs[item_id])
	return true
