class_name SliceHUD
extends CanvasLayer
## On-screen info for the slice: cash, clock, interaction prompt, toasts.
## Carried items show on the GameUI hotbar.

const TOAST_SECONDS := 3.0
const CROSSHAIR := preload("res://assets/kenney/ui/crosshair_dot.png")
const KEY_ICON := preload("res://assets/kenney/ui/key_e.png")
const ICON_SIZE := 34.0
const KEY_TAG := "[E] "
## Toasts on screen at once; the oldest goes when another arrives.
const MAX_TOASTS := 2

var _cash: Label
var _clock: Label
var _prompt: Label
var _prompt_row: HBoxContainer
var _prompt_icon: TextureRect
var _prompt_key: Label
var _toasts: VBoxContainer


func _ready() -> void:
	add_to_group("hud")
	_build()
	Economy.cash_changed.connect(func(_a: int, _d: int, _r: String) -> void: _refresh_cash())
	GameClock.minute_passed.connect(func(_d: int, _h: int, _m: int) -> void: _refresh_clock())
	var player := get_tree().get_first_node_in_group("player")
	if player:
		player.prompt_changed.connect(_on_prompt_changed)
	_refresh_cash()
	_refresh_clock()


func show_toast(text: String) -> void:
	var l := _make_label(22)
	l.text = text
	var holder: Control = l
	var frame := UiIcons.frame("hud/toast_panel", 16, 0)
	if frame:
		frame.content_margin_left = 22
		frame.content_margin_right = 22
		frame.content_margin_top = 6
		frame.content_margin_bottom = 8
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", frame)
		p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(l)
		holder = p
	_toasts.add_child(holder)
	while _toasts.get_child_count() > MAX_TOASTS:
		_toasts.get_child(0).free()
	var t := holder.create_tween()
	t.tween_interval(TOAST_SECONDS)
	t.tween_property(holder, "modulate:a", 0.0, 0.5)
	t.tween_callback(holder.queue_free)


func _on_prompt_changed(text: String) -> void:
	var has_key := text.begins_with(KEY_TAG)
	_prompt_icon.visible = has_key
	if _prompt_key:
		_set_key_text(_action_key("interact"))
	_prompt.text = text.substr(KEY_TAG.length()) if has_key else text
	_prompt_row.visible = text != ""


func _refresh_cash() -> void:
	_cash.text = SliceUtil.money(Economy.cash)


func _refresh_clock() -> void:
	_clock.text = "Day %d  %s" % [GameClock.day, GameClock.get_time_string()]


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(root)

	var cash_row := _icon_row("hud/cash", false)
	cash_row.position = Vector2(24, 18)
	root.add_child(cash_row)
	_cash = _make_label(30)
	cash_row.add_child(_cash)

	var clock_row := _icon_row("hud/clock", true)
	clock_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	clock_row.alignment = BoxContainer.ALIGNMENT_END
	clock_row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	clock_row.offset_left = -400
	clock_row.offset_right = -24
	clock_row.offset_top = 18
	root.add_child(clock_row)
	_clock = _make_label(30)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	clock_row.add_child(_clock)

	var crosshair := TextureRect.new()
	var cross_art := UiIcons.tex("hud/crosshair")
	crosshair.texture = cross_art if cross_art else CROSSHAIR
	crosshair.modulate = Color(1, 1, 1, 0.9)
	crosshair.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crosshair.size = Vector2(22, 22) if cross_art else Vector2(32, 32)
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
	var keycap := UiIcons.tex("hud/keycap")
	_prompt_icon.texture = keycap if keycap else KEY_ICON
	_prompt_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_prompt_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_prompt_icon.custom_minimum_size = Vector2(46, 46)
	_prompt_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_row.add_child(_prompt_icon)
	if keycap:
		# Blank keycap art: print the bound interact key on it.
		_prompt_key = UiKit.header(_action_key("interact"), 24, Color.WHITE)
		_prompt_key.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_prompt_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_prompt_key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_prompt_key.offset_top = -3
		_prompt_icon.add_child(_prompt_key)

	_prompt = _make_label(26)
	_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_row.add_child(_prompt)

	_toasts = VBoxContainer.new()
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toasts.offset_left = -600
	_toasts.offset_right = 600
	_toasts.offset_top = -170
	_toasts.offset_bottom = -110
	# Newest at the bottom; more toasts push the stack up, never down onto the hotbar.
	_toasts.alignment = BoxContainer.ALIGNMENT_END
	_toasts.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)


func _make_label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## An HBox with a small HUD icon first (white icons get a soft amber tint).
func _icon_row(art: String, tint: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := UiIcons.tex(art)
	if t:
		var icon := TextureRect.new()
		icon.texture = t
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if tint:
			icon.modulate = UiKit.AMBER
		row.add_child(icon)
	return row


## Long names like "Right Mouse" get a smaller font so they stay on the keycap.
func _set_key_text(key: String) -> void:
	_prompt_key.text = key
	_prompt_key.add_theme_font_size_override("font_size", 24 if key.length() <= 3 else (15 if key.length() <= 6 else 10))


## The key or button bound to an action, as Settings shows it (mouse rebinds too).
static func _action_key(action: String) -> String:
	return Settings.event_label(Settings.get_binding(StringName(action)))
