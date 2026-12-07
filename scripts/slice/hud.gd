class_name SliceHUD
extends CanvasLayer
## On-screen info for the slice: cash, clock, carried items, interaction prompt, toasts.

const TOAST_SECONDS := 3.0

var _cash: Label
var _clock: Label
var _items: Label
var _prompt: Label
var _toasts: VBoxContainer


func _ready() -> void:
	add_to_group("hud")
	_build()
	Economy.cash_changed.connect(func(_a: int, _d: int, _r: String) -> void: _refresh_cash())
	Inventory.inventory_changed.connect(_refresh_items)
	GameClock.minute_passed.connect(func(_d: int, _h: int, _m: int) -> void: _refresh_clock())
	var player := get_tree().get_first_node_in_group("player")
	if player:
		player.prompt_changed.connect(_on_prompt_changed)
	_refresh_cash()
	_refresh_items()
	_refresh_clock()


func show_toast(text: String) -> void:
	var l := _make_label(22)
	l.text = text
	_toasts.add_child(l)
	var t := l.create_tween()
	t.tween_interval(TOAST_SECONDS)
	t.tween_property(l, "modulate:a", 0.0, 0.5)
	t.tween_callback(l.queue_free)


func _on_prompt_changed(text: String) -> void:
	_prompt.text = text
	_prompt.visible = text != ""


func _refresh_cash() -> void:
	_cash.text = "Cash  %s" % SliceUtil.money(Economy.cash)


func _refresh_clock() -> void:
	_clock.text = "Day %d  %s" % [GameClock.day, GameClock.get_time_string()]


func _refresh_items() -> void:
	var lines: PackedStringArray = ["Pockets"]
	var totals := {}
	for slot in Inventory.get_slots():
		var id := _slot_id(slot)
		if id == &"":
			continue
		totals[id] = totals.get(id, 0) + _slot_qty(slot)
	if totals.is_empty():
		lines.append("  (empty)")
	for id: StringName in totals:
		lines.append("  %dx %s" % [totals[id], SliceUtil.item_name(id)])
	_items.text = "\n".join(lines)


# Slots may be dictionaries or objects depending on the Inventory implementation.
func _slot_id(slot: Variant) -> StringName:
	if slot == null:
		return &""
	if slot is Dictionary:
		return StringName(slot.get("id", ""))
	return StringName(slot.get("id")) if slot.get("id") != null else &""


func _slot_qty(slot: Variant) -> int:
	if slot is Dictionary:
		return int(slot.get("qty", slot.get("quantity", 0)))
	var q: Variant = slot.get("qty")
	if q == null:
		q = slot.get("quantity")
	return int(q) if q != null else 0


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_cash = _make_label(30)
	_cash.position = Vector2(24, 18)
	root.add_child(_cash)

	_items = _make_label(22)
	_items.position = Vector2(24, 64)
	root.add_child(_items)

	_clock = _make_label(30)
	_clock.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.offset_left = -360
	_clock.offset_right = -24
	_clock.offset_top = 18
	root.add_child(_clock)

	var crosshair := ColorRect.new()
	crosshair.color = Color(1, 1, 1, 0.8)
	crosshair.size = Vector2(6, 6)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)

	_prompt = _make_label(26)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.offset_left = -600
	_prompt.offset_right = 600
	_prompt.offset_top = -220
	_prompt.offset_bottom = -180
	_prompt.visible = false
	root.add_child(_prompt)

	_toasts = VBoxContainer.new()
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toasts.offset_left = -600
	_toasts.offset_right = 600
	_toasts.offset_top = -170
	_toasts.offset_bottom = -40
	_toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)


func _make_label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
