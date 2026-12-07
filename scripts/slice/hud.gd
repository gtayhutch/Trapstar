class_name SliceHUD
extends CanvasLayer
## On-screen info for the slice: cash, clock, carried items, interaction prompt, toasts.

const TOAST_SECONDS := 3.0
const CROSSHAIR := preload("res://assets/kenney/ui/crosshair_dot.png")
const KEY_ICON := preload("res://assets/kenney/ui/key_e.png")
const KEY_TAG := "[E] "

var _cash: Label
var _clock: Label
var _items: Label
var _prompt: Label
var _prompt_row: HBoxContainer
var _prompt_icon: TextureRect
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
	var has_key := text.begins_with(KEY_TAG)
	_prompt_icon.visible = has_key
	_prompt.text = text.substr(KEY_TAG.length()) if has_key else text
	_prompt_row.visible = text != ""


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

	var crosshair := TextureRect.new()
	crosshair.texture = CROSSHAIR
	crosshair.modulate = Color(1, 1, 1, 0.85)
	crosshair.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crosshair.size = Vector2(32, 32)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)

	_prompt_row = HBoxContainer.new()
	_prompt_row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_prompt_row.offset_left = -600
	_prompt_row.offset_right = 600
	_prompt_row.offset_top = -226
	_prompt_row.offset_bottom = -178
	_prompt_row.add_theme_constant_override("separation", 10)
	_prompt_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_row.visible = false
	root.add_child(_prompt_row)

	_prompt_icon = TextureRect.new()
	_prompt_icon.texture = KEY_ICON
	_prompt_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_prompt_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_prompt_icon.custom_minimum_size = Vector2(44, 44)
	_prompt_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_row.add_child(_prompt_icon)

	_prompt = _make_label(26)
	_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_row.add_child(_prompt)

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
