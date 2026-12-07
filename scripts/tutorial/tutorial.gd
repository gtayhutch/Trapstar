class_name Tutorial
extends CanvasLayer
## First-time guide for a new game. Walks the player through the core loop one
## objective at a time: buy supplies at the store, bag them at the packing table,
## then sell to a customer on the corner. Shows the objective on screen and a
## floating marker over where to go.
##
## Add it to a gameplay scene while PlayerProfile.is_tutorial_active(). It finds
## the Shop, CraftingStation and CustomerSpawner in the current scene by type,
## so it keeps working when those move to another map. Steps check the game
## state every frame, so doing things early or out of order is fine, and a
## loaded save picks up at the right step.

signal step_changed(index: int, id: StringName)
signal completed

const STEPS: Array[StringName] = [&"move", &"store", &"buy", &"pack", &"collect", &"corner", &"sell", &"done"]
## Metres the player must walk on the first step.
const MOVE_DISTANCE := 3.0
## How close counts as "at" a place.
const ARRIVE_DISTANCE := 3.5
const MARKER_HEIGHT := 2.4
const DONE_HOLD := 8.0
const OBJECTIVE_FONT := preload("res://assets/fonts/Oswald-Variable.ttf")

var step := 0

var _player: Node3D
var _shop: Shop
var _station: CraftingStation
var _spawner: CustomerSpawner
var _start_pos := Vector3.ZERO
var _sold := false
var _done_timer := 0.0
var _spawner_qty := Vector2i(1, 2)

var _panel: PanelContainer
var _counter: Label
var _title: Label
var _body: Label
var _marker: Label3D
var _marker_time := 0.0


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("tutorial")
	_build_panel()
	_build_marker.call_deferred()
	Economy.cash_changed.connect(_on_cash_changed)
	_find_parts.call_deferred()


func _find_parts() -> void:
	var scene := get_tree().current_scene
	_player = get_tree().get_first_node_in_group("player") as Node3D
	_shop = _find(scene, func(n: Node) -> bool: return n is Shop) as Shop
	_station = _find(scene, func(n: Node) -> bool: return n is CraftingStation) as CraftingStation
	_spawner = _find(scene, func(n: Node) -> bool: return n is CustomerSpawner) as CustomerSpawner
	if _player:
		_start_pos = _player.global_position
	if _spawner:
		_spawner_qty = Vector2i(_spawner.min_qty, _spawner.max_qty)
		_spawner.active = false
	var resume := PlayerProfile.tutorial_step
	if resume > 0:
		# Coming back from a save: start from what the player has on them.
		resume = _resume_step()
	else:
		_show_intro()
	_go_to(resume, false)


## Moves to a step by index. Mostly for tests and for resuming.
func go_to_step(index: int) -> void:
	_go_to(index, false)


func current_id() -> StringName:
	return STEPS[step]


func _process(delta: float) -> void:
	_update_marker(delta)
	if STEPS[step] == &"done":
		_done_timer -= delta
		if _done_timer <= 0.0:
			_finish()
		return
	# Walk forward through every step that's already satisfied.
	var guard := 0
	while STEPS[step] != &"done" and _is_step_done(STEPS[step]) and guard < STEPS.size():
		_go_to(step + 1, true)
		guard += 1
	# The customer walked off before the sale: go back to waiting on the corner.
	if STEPS[step] == &"sell" and not _customer_waiting():
		_go_to(STEPS.find(&"corner"), false)
	_refresh_text()


func _is_step_done(id: StringName) -> bool:
	match id:
		&"move":
			return _player != null and _flat_distance(_player.global_position, _start_pos) >= MOVE_DISTANCE
		&"store":
			return _near(_shop) or _has_supplies() or _has_product()
		&"buy":
			return _has_supplies() or _station_busy() or _has_product()
		&"pack":
			return _station_busy() or _has_product()
		&"collect":
			return _has_product() and not _station_busy()
		&"corner":
			return _customer_waiting() and _near(_spawner.current)
		&"sell":
			return _sold
	return false


func _go_to(index: int, celebrate: bool) -> void:
	index = clampi(index, 0, STEPS.size() - 1)
	if celebrate:
		Sfx.play_ui(self, Sfx.DONE, -6.0)
	step = index
	var id := STEPS[step]
	if id in [&"corner", &"sell"] and _spawner:
		# One customer at a time, after one product, with plenty of patience.
		_spawner.min_qty = 1
		_spawner.max_qty = 1
		_spawner.active = true
	if id == &"corner":
		_sold = false
	if id == &"done":
		_done_timer = DONE_HOLD
		_restore_spawner()
		PlayerProfile.finish_tutorial()
		if SaveManager.current_slot >= 0:
			SaveManager.save_game()
	else:
		PlayerProfile.set_tutorial_step(step)
	_refresh_text()
	_pulse_panel()
	step_changed.emit(step, id)


func _finish() -> void:
	set_process(false)
	var t := create_tween()
	t.tween_property(_panel, "modulate:a", 0.0, 0.6)
	t.tween_callback(func() -> void:
		completed.emit()
		queue_free())


func _restore_spawner() -> void:
	if _spawner:
		_spawner.min_qty = _spawner_qty.x
		_spawner.max_qty = _spawner_qty.y
		_spawner.active = true


func _exit_tree() -> void:
	if Economy.cash_changed.is_connected(_on_cash_changed):
		Economy.cash_changed.disconnect(_on_cash_changed)


## Picks a step from the player's pockets when a save is loaded mid-tutorial.
func _resume_step() -> int:
	if _has_product():
		return STEPS.find(&"corner")
	if _has_supplies():
		return STEPS.find(&"pack")
	return STEPS.find(&"store")


func _on_cash_changed(_amount: int, delta: int, reason: String) -> void:
	if delta > 0 and reason.begins_with("sale:"):
		_sold = true


# --- State checks ----------------------------------------------------------

func _has_supplies() -> bool:
	return _station != null and _station.recipe != null and _station.recipe.can_craft()


func _has_product() -> bool:
	return _station != null and _station.recipe != null and Inventory.has(_station.recipe.output_id)


func _station_busy() -> bool:
	return _station != null and _station.state != CraftingStation.State.IDLE


func _customer_waiting() -> bool:
	if _spawner == null or _spawner.current == null or not is_instance_valid(_spawner.current):
		return false
	var c := _spawner.current
	if c.state == Customer.State.WAITING:
		c.patience = maxf(c.patience, 180.0)
		return true
	return false


func _near(node: Node) -> bool:
	if _player == null or not (node is Node3D) or not is_instance_valid(node):
		return false
	return _flat_distance(_player.global_position, (node as Node3D).global_position) <= ARRIVE_DISTANCE


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _find(node: Node, test: Callable) -> Node:
	if node == null:
		return null
	if test.call(node):
		return node
	for child in node.get_children():
		var hit := _find(child, test)
		if hit:
			return hit
	return null


# --- Text ------------------------------------------------------------------

func _objective() -> Array[String]:
	var recipe: RecipeData = _station.recipe if _station else null
	var needs := recipe.describe_inputs() if recipe else "supplies"
	var product := SliceUtil.item_name(recipe.output_id) if recipe else "your product"
	var shop_name := _shop.shop_name if _shop else "the store"
	var table := _station.station_name if _station else "the table"
	match STEPS[step]:
		&"move":
			return ["Get your bearings", "Welcome to the block, %s. Look around with the mouse, move with W A S D and hold Shift to run." % PlayerProfile.display_name]
		&"store":
			return ["Hit the %s" % shop_name, "You start with %s. Head to the %s. Follow the marker." % [SliceUtil.money(Economy.cash), shop_name]]
		&"buy":
			return ["Buy your supplies", "Look at the counter and press E. You need %s." % needs]
		&"pack":
			return ["Bag it up", "Take it to the %s in your hideout. Look at it and press E to start." % table]
		&"collect":
			if _station_busy() and _station.state == CraftingStation.State.WORKING:
				return ["Bag it up", "Packing takes a moment... %ds" % ceili(_station.time_left)]
			return ["Collect it", "Press E at the %s to pocket your %s." % [table, product]]
		&"corner":
			if _customer_waiting():
				return ["Meet your customer", "Someone's waiting on the corner. Walk up to them."]
			return ["Work the corner", "Customers come to the corner by the street. Go there and wait for one."]
		&"sell":
			return ["Make the sale", "Look at the customer and press E to sell your %s." % product]
		&"done":
			return ["That's the hustle", "Buy, bag, sell, repeat. Grow your cash and move up. Press F5 to save, Esc for the menu."]
	return ["", ""]


func _refresh_text() -> void:
	if _title == null:
		return
	var o := _objective()
	_title.text = o[0]
	_body.text = o[1]
	var shown := mini(step + 1, STEPS.size() - 1)
	_counter.text = "TUTORIAL COMPLETE" if STEPS[step] == &"done" else "TUTORIAL  %d / %d" % [shown, STEPS.size() - 1]


# --- Marker ----------------------------------------------------------------

func _marker_target() -> Node3D:
	match STEPS[step]:
		&"store", &"buy":
			return _shop
		&"pack", &"collect":
			return _station
		&"corner", &"sell":
			if _customer_waiting():
				return _spawner.current
			return _spawner.meet_point if _spawner else null
	return null


func _update_marker(delta: float) -> void:
	if _marker == null:
		return
	var target := _marker_target()
	_marker.visible = target != null and is_instance_valid(target)
	if not _marker.visible:
		return
	_marker_time += delta
	var bob := sin(_marker_time * 3.0) * 0.12
	var pos := target.global_position + Vector3(0, MARKER_HEIGHT + bob, 0)
	_marker.global_position = pos
	if _player:
		var d := _flat_distance(_player.global_position, target.global_position)
		_marker.text = "▼" if d < 6.0 else "▼\n%d m" % roundi(d)


func _build_marker() -> void:
	_marker = Label3D.new()
	_marker.name = "TutorialMarker"
	_marker.text = "▼"
	_marker.font = OBJECTIVE_FONT
	_marker.font_size = 44
	_marker.outline_size = 12
	_marker.modulate = Color("f0a030")
	_marker.outline_modulate = Color(0, 0, 0, 0.85)
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.no_depth_test = true
	_marker.fixed_size = true
	_marker.pixel_size = 0.0012
	_marker.visible = false
	var scene := get_tree().current_scene
	(scene if scene else get_parent()).add_child(_marker)
	tree_exiting.connect(func() -> void:
		if is_instance_valid(_marker):
			_marker.queue_free())


# --- Panel -----------------------------------------------------------------

func _build_panel() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	_panel.name = "Objective"
	_panel.theme_type_variation = &"AccentPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.custom_minimum_size = Vector2(480, 0)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE)
	_panel.offset_left = -504
	_panel.offset_right = -24
	_panel.offset_top = 72
	root.add_child(_panel)

	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 20)
	_panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	m.add_child(v)

	_counter = Label.new()
	_counter.theme_type_variation = &"AccentLabel"
	_counter.add_theme_font_size_override("font_size", 18)
	v.add_child(_counter)
	_title = Label.new()
	_title.theme_type_variation = &"HeaderLabel"
	_title.add_theme_font_size_override("font_size", 32)
	v.add_child(_title)
	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Autowrap labels need a width, or layout can stall.
	_body.custom_minimum_size = Vector2(440, 0)
	_body.add_theme_font_size_override("font_size", 22)
	v.add_child(_body)


func _pulse_panel() -> void:
	if _panel == null:
		return
	_panel.pivot_offset = Vector2(_panel.size.x, 0)
	_panel.modulate.a = 0.0
	var t := create_tween().set_parallel()
	t.tween_property(_panel, "modulate:a", 1.0, 0.35)
	_panel.scale = Vector2(1.04, 1.04)
	t.tween_property(_panel, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Title card at the very start of a new game: where and who.
func _show_intro() -> void:
	var card := ColorRect.new()
	card.color = Color(0, 0, 0, 0.92)
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.add_child(v)
	for line in [
		["BACK OF THE YARDS", &"TitleLabel", 96],
		["Day %d,  %s" % [GameClock.day, GameClock.get_time_string()], &"AccentLabel", 30],
		[PlayerProfile.display_name, &"DimLabel", 26],
	]:
		var l := Label.new()
		l.text = line[0]
		l.theme_type_variation = line[1]
		l.add_theme_font_size_override("font_size", line[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
	var t := create_tween()
	t.tween_interval(2.4)
	t.tween_property(card, "modulate:a", 0.0, 1.2)
	t.tween_callback(card.queue_free)
