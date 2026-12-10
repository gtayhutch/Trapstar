class_name CraftingStation
extends Node3D
## A work station that turns recipe inputs into a product over time.
## Interact once to start (inputs are taken), wait, then interact again to collect.

enum State { IDLE, WORKING, READY }

@export var station_name := "Packing Table"
@export var recipe: RecipeData
## Optional Label3D used to show the station's status in the world.
@export var status_label: Label3D

var state := State.IDLE
var time_left := 0.0


func _ready() -> void:
	# Saved per station, so a save made while bagging keeps the batch.
	SaveManager.register("station:%s" % get_path(), self)


func _process(delta: float) -> void:
	if state == State.WORKING:
		time_left -= delta
		if time_left <= 0.0:
			time_left = 0.0
			state = State.READY
			SliceUtil.toast(get_tree(), "%s is done." % station_name)
			Sfx.play_ui(self, Sfx.DONE)
	_update_label()


func get_prompt(_player: Node) -> String:
	if recipe == null:
		return "%s (no recipe)" % station_name
	match state:
		State.WORKING:
			return "%s: working... %ds" % [station_name, ceili(time_left)]
		State.READY:
			return "[E] Collect %dx %s" % [recipe.output_qty, SliceUtil.item_name(recipe.output_id)]
		_:
			if recipe.can_craft():
				return "[E] %s (uses %s)" % [recipe.display_name, recipe.describe_inputs()]
			return "%s needs %s" % [station_name, recipe.describe_inputs()]


func interact(_player: Node) -> void:
	if recipe == null:
		return
	match state:
		State.IDLE:
			if recipe.consume_inputs():
				state = State.WORKING
				time_left = recipe.craft_seconds
			else:
				SliceUtil.toast(get_tree(), "You need %s." % recipe.describe_inputs())
				Sfx.play_ui(self, Sfx.ERROR)
		State.READY:
			var leftover := Inventory.add_item(recipe.output_id, recipe.output_qty)
			if leftover >= recipe.output_qty:
				SliceUtil.toast(get_tree(), "Your pockets are full.")
				return
			if leftover > 0:
				# Keep it simple for the slice: anything that does not fit is lost, and we say so.
				SliceUtil.toast(get_tree(), "%d didn't fit and were dropped." % leftover)
			state = State.IDLE


func _update_label() -> void:
	if status_label == null:
		return
	match state:
		State.WORKING:
			status_label.text = "%s\n%ds" % [station_name, ceili(time_left)]
		State.READY:
			status_label.text = "%s\nREADY" % station_name
		_:
			status_label.text = station_name


# --- Save ---

func get_save_data() -> Dictionary:
	return {"state": int(state), "time_left": time_left}


func load_save_data(data: Dictionary) -> void:
	state = clampi(int(data.get("state", State.IDLE)), State.IDLE, State.READY) as State
	time_left = maxf(float(data.get("time_left", 0.0)), 0.0)
	_update_label()


func reset_to_defaults() -> void:
	state = State.IDLE
	time_left = 0.0
	_update_label()
