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
## Product still waiting on the station (what didn't fit in the pockets last time).
var ready_qty := 0
var _label_text := ""


func _ready() -> void:
	# Saved per station, so a save made while bagging keeps the batch.
	SaveManager.register("station:%s" % get_path(), self)
	# A batch takes seconds; a night's sleep (game time skipped at once) finishes it.
	Needs.sleep_finished.connect(_on_slept)


func _on_slept(_minutes: int) -> void:
	if state == State.WORKING:
		time_left = 0.0


func _process(delta: float) -> void:
	if state == State.WORKING:
		time_left -= delta
		if time_left <= 0.0:
			time_left = 0.0
			state = State.READY
			ready_qty = recipe.output_qty if recipe else 0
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
			return "[E] Collect %dx %s" % [ready_qty, SliceUtil.item_name(recipe.output_id)]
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
			var leftover := Inventory.add_item(recipe.output_id, ready_qty)
			if leftover >= ready_qty:
				SliceUtil.toast(get_tree(), "Your pockets are full.")
				return
			if leftover > 0:
				# Whatever doesn't fit stays on the table for the next trip.
				ready_qty = leftover
				SliceUtil.toast(get_tree(), "%d didn't fit. They're still on the %s." % [leftover, station_name.to_lower()])
				return
			ready_qty = 0
			state = State.IDLE


func _update_label() -> void:
	if status_label == null:
		return
	var text := station_name
	match state:
		State.WORKING:
			text = "%s\n%ds" % [station_name, ceili(time_left)]
		State.READY:
			text = "%s\nREADY (%d)" % [station_name, ready_qty]
	# Only touch the Label3D when the text changes (once a second at most), not every frame.
	if text != _label_text:
		_label_text = text
		status_label.text = text


# --- Save ---

func get_save_data() -> Dictionary:
	return {"state": int(state), "time_left": time_left, "ready_qty": ready_qty}


func load_save_data(data: Dictionary) -> void:
	state = clampi(int(data.get("state", State.IDLE)), State.IDLE, State.READY) as State
	time_left = maxf(float(data.get("time_left", 0.0)), 0.0)
	ready_qty = int(data.get("ready_qty", recipe.output_qty if recipe and state == State.READY else 0))
	_update_label()


func reset_to_defaults() -> void:
	state = State.IDLE
	time_left = 0.0
	ready_qty = 0
	_update_label()
