class_name SettingsMenu
extends Control
## Settings screen used by the main menu and the pause menu. Changes apply
## right away and are saved when the screen closes. Rows are built in code
## from the Settings autoload so new options only need a line here.

signal closed

@export var dim_background := true

@onready var _dim: ColorRect = %Dim
@onready var _tabs: TabContainer = %Tabs
@onready var _display_rows: VBoxContainer = %DisplayRows
@onready var _graphics_rows: VBoxContainer = %GraphicsRows
@onready var _audio_rows: VBoxContainer = %AudioRows
@onready var _controls_rows: VBoxContainer = %ControlsRows
@onready var _reset_button: Button = %ResetButton
@onready var _back_button: Button = %BackButton
@onready var _hint_label: Label = %HintLabel

## Action waiting for a new key, or &"".
var listening_action := &""
var _bind_buttons := {}
var _refreshers: Array[Callable] = []


func _ready() -> void:
	hide()
	_dim.visible = dim_background
	_tabs.set_tab_title(0, "Display")
	_tabs.set_tab_title(1, "Graphics")
	_tabs.set_tab_title(2, "Audio")
	_tabs.set_tab_title(3, "Controls")
	_build_rows()
	_reset_button.pressed.connect(_on_reset)
	_back_button.pressed.connect(close)
	Settings.changed.connect(func(_s, _k, _v): _refresh_all())


func open() -> void:
	_refresh_all()
	_hint_label.text = ""
	show()
	_tabs.current_tab = 0
	_tabs.get_tab_bar().grab_focus.call_deferred()


func close() -> void:
	if not visible:
		return
	_stop_listening()
	Settings.save()
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if listening_action == &"" and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		get_viewport().set_input_as_handled()
		close()


func _input(event: InputEvent) -> void:
	if listening_action == &"" or not visible:
		return
	var chosen: InputEvent = null
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_stop_listening()
			return
		var k := InputEventKey.new()
		k.physical_keycode = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		chosen = k
	elif event is InputEventMouseButton and event.pressed and event.button_index not in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_LEFT]:
		var m := InputEventMouseButton.new()
		m.button_index = event.button_index
		chosen = m
	if chosen:
		get_viewport().set_input_as_handled()
		var action := listening_action
		_stop_listening()
		var swapped := Settings.rebind(action, chosen)
		if swapped != &"":
			_hint_label.text = "%s was on that key, so it moved to %s." % [
				Settings.REBINDABLE[swapped], Settings.event_label(Settings.get_binding(swapped))]


## Starts waiting for a key for action. Exposed for tests.
func start_listening(action: StringName) -> void:
	_stop_listening()
	listening_action = action
	var b: Button = _bind_buttons[action]
	b.text = "Press a key..."
	_hint_label.text = "Press a key or mouse button. Esc cancels."


func _stop_listening() -> void:
	if listening_action == &"":
		return
	listening_action = &""
	_hint_label.text = ""
	_refresh_all()


func _on_reset() -> void:
	Settings.reset_to_defaults()
	_hint_label.text = "Settings reset to defaults."


func _refresh_all() -> void:
	for r in _refreshers:
		r.call()


# --- Row builders ---------------------------------------------------------

func _build_rows() -> void:
	var modes := ["Windowed", "Borderless Fullscreen", "Exclusive Fullscreen"]
	_add_option(_display_rows, "Window mode", modes, [0, 1, 2], "display", "window_mode")
	var res_names: Array = []
	for r in Settings.RESOLUTIONS:
		res_names.append("%d x %d" % [r.x, r.y])
	_add_option(_display_rows, "Window size", res_names, Settings.RESOLUTIONS, "display", "resolution",
		func(): return int(Settings.get_value("display", "window_mode")) == Settings.WindowMode.WINDOWED)
	_add_toggle(_display_rows, "V-Sync", "display", "vsync")
	var fps_names: Array = []
	for f in Settings.FPS_LIMITS:
		fps_names.append("Unlimited" if f == 0 else str(f))
	_add_option(_display_rows, "Frame rate limit", fps_names, Settings.FPS_LIMITS, "display", "max_fps")

	_add_option(_graphics_rows, "Quality", ["Low", "Medium", "High"], [0, 1, 2], "graphics", "quality")
	_add_slider(_graphics_rows, "Render scale", 0.5, 1.0, 0.05, "graphics", "render_scale",
		func(v): return "%d%%" % roundi(v * 100))
	_add_slider(_graphics_rows, "Brightness", 0.6, 1.4, 0.05, "graphics", "brightness",
		func(v): return "%d%%" % roundi(v * 100))

	var pct := func(v): return "%d%%" % roundi(v * 100)
	_add_slider(_audio_rows, "Master volume", 0.0, 1.0, 0.05, "audio", "master", pct)
	_add_slider(_audio_rows, "Music volume", 0.0, 1.0, 0.05, "audio", "music", pct)
	_add_slider(_audio_rows, "Effects volume", 0.0, 1.0, 0.05, "audio", "sfx", pct)

	_add_slider(_controls_rows, "Mouse sensitivity", 0.2, 3.0, 0.05, "controls", "mouse_sensitivity",
		func(v): return "%.2fx" % v)
	_add_toggle(_controls_rows, "Invert mouse Y", "controls", "invert_y")
	_add_slider(_controls_rows, "Field of view", 60.0, 100.0, 1.0, "controls", "fov",
		func(v): return "%d" % roundi(v))
	var header := Label.new()
	header.text = "KEY BINDINGS"
	header.theme_type_variation = &"AccentLabel"
	_controls_rows.add_child(header)
	for action in Settings.REBINDABLE:
		_add_binding(_controls_rows, action)


func _row(parent: Control, label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 52)
	row.add_theme_constant_override("separation", 24)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(320, 0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	parent.add_child(row)
	return row


func _add_option(parent: Control, label_text: String, names: Array, values: Array,
		section: String, key: String, enabled_if: Callable = Callable()) -> OptionButton:
	var row := _row(parent, label_text)
	var ob := OptionButton.new()
	ob.name = key.to_pascal_case()
	ob.custom_minimum_size = Vector2(360, 44)
	for n in names:
		ob.add_item(n)
	row.add_child(ob)
	ob.item_selected.connect(func(i): Settings.set_value(section, key, values[i]))
	_refreshers.append(func():
		var idx := values.find(Settings.get_value(section, key))
		ob.select(idx if idx != -1 else 0)
		if enabled_if.is_valid():
			ob.disabled = not enabled_if.call()
			row.modulate.a = 1.0 if not ob.disabled else 0.45)
	return ob


func _add_toggle(parent: Control, label_text: String, section: String, key: String) -> CheckButton:
	var row := _row(parent, label_text)
	var cb := CheckButton.new()
	cb.name = key.to_pascal_case()
	row.add_child(cb)
	cb.toggled.connect(func(on): Settings.set_value(section, key, on))
	_refreshers.append(func(): cb.set_pressed_no_signal(bool(Settings.get_value(section, key))))
	return cb


func _add_slider(parent: Control, label_text: String, lo: float, hi: float, step: float,
		section: String, key: String, fmt: Callable) -> HSlider:
	var row := _row(parent, label_text)
	var slider := HSlider.new()
	slider.name = key.to_pascal_case()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.custom_minimum_size = Vector2(280, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(72, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.theme_type_variation = &"DimLabel"
	row.add_child(slider)
	row.add_child(value_label)
	slider.value_changed.connect(func(v):
		value_label.text = fmt.call(v)
		Settings.set_value(section, key, v))
	_refreshers.append(func():
		var v := float(Settings.get_value(section, key))
		slider.set_value_no_signal(v)
		value_label.text = fmt.call(v))
	return slider


func _add_binding(parent: Control, action: StringName) -> void:
	var row := _row(parent, Settings.REBINDABLE[action])
	var b := Button.new()
	b.name = String(action).to_pascal_case()
	b.custom_minimum_size = Vector2(240, 44)
	row.add_child(b)
	_bind_buttons[action] = b
	b.pressed.connect(start_listening.bind(action))
	_refreshers.append(func():
		if listening_action != action:
			b.text = Settings.event_label(Settings.get_binding(action)))
