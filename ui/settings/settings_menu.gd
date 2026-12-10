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
	Settings.changed.connect(_on_setting_changed)


## A preset or reset changes many values in a row: rebuild the rows once, at the end of the frame.
var _refresh_queued := false


func _on_setting_changed(_section: String, _key: String, _value: Variant) -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_deferred_refresh.call_deferred()


func _deferred_refresh() -> void:
	_refresh_queued = false
	if is_inside_tree():
		_refresh_all()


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
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Left click on the button being rebound binds the left button (so it can be
		# put back); a left click anywhere else just stops listening and goes through.
		var b: Button = _bind_buttons.get(listening_action)
		if b and event.double_click and _visible_rect(b).has_point(event.position):
			# The second half of the double click that started listening: not a choice.
			get_viewport().set_input_as_handled()
			return
		if b and _visible_rect(b).has_point(event.position):
			var m := InputEventMouseButton.new()
			m.button_index = MOUSE_BUTTON_LEFT
			chosen = m
		else:
			_stop_listening()
			return
	elif event is InputEventMouseButton and event.pressed and event.button_index not in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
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


## The part of a control that is on screen: its rect cut down to any scroll view it sits in.
func _visible_rect(c: Control) -> Rect2:
	var r := c.get_global_rect()
	var n := c.get_parent()
	while n:
		if n is ScrollContainer:
			r = r.intersection((n as ScrollContainer).get_global_rect())
		n = n.get_parent()
	return r


## Starts waiting for a key for action. Exposed for tests.
func start_listening(action: StringName) -> void:
	_stop_listening()
	listening_action = action
	var b: Button = _bind_buttons[action]
	b.text = "Press a key..."
	_hint_label.text = "Press a key or mouse button (click this button again for the left button). Esc cancels."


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
	_build_display_rows()
	_build_graphics_rows()

	var pct := func(v): return "%d%%" % roundi(v * 100)
	_add_slider(_audio_rows, "Master volume", 0.0, 1.0, 0.05, "audio", "master", pct)
	_add_slider(_audio_rows, "Music volume", 0.0, 1.0, 0.05, "audio", "music", pct)
	_add_slider(_audio_rows, "Effects volume", 0.0, 1.0, 0.05, "audio", "sfx", pct)

	_add_slider(_controls_rows, "Mouse sensitivity", 0.2, 3.0, 0.05, "controls", "mouse_sensitivity",
		func(v): return "%.2fx" % v)
	_add_toggle(_controls_rows, "Invert mouse Y", "controls", "invert_y")
	_add_slider(_controls_rows, "Field of view", 60.0, 100.0, 1.0, "controls", "fov",
		func(v): return "%d" % roundi(v))
	_add_header(_controls_rows, "CAMERA")
	_add_option(_controls_rows, "Camera view", ["First person", "Third person"], [0, 1], "controls", "camera_view",
		Callable(), Settings.keys("Switch any time in game with the First / third person key ({toggle_view})."))
	_add_toggle(_controls_rows, "Show body in first person", "controls", "show_body", Callable(),
		"See your character's legs and arms when you look down. Off keeps only the shadow.")
	_add_option(_controls_rows, "Third-person shoulder", ["Left", "Right"], [0, 1], "controls", "shoulder")
	_add_slider(_controls_rows, "Third-person distance", 1.8, 4.5, 0.1, "controls", "camera_distance",
		func(v): return "%.1f m" % v)
	_add_header(_controls_rows, "KEY BINDINGS")
	for action in Settings.REBINDABLE:
		_add_binding(_controls_rows, action)


func _build_display_rows() -> void:
	var windowed := func(): return int(Settings.get_value("display", "window_mode")) == Settings.WindowMode.WINDOWED
	_add_option(_display_rows, "Window mode", ["Windowed", "Borderless Fullscreen", "Exclusive Fullscreen"],
		[0, 1, 2], "display", "window_mode", Callable(),
		"Borderless is easiest to alt-tab out of. Exclusive fullscreen can give lower input lag on Windows.")
	var screens := maxi(DisplayServer.get_screen_count(), 1)
	var monitor_names: Array = []
	var monitor_values: Array = []
	for i in screens:
		var size := DisplayServer.screen_get_size(i)
		monitor_names.append("Monitor %d (%d x %d)" % [i + 1, size.x, size.y] if size.x > 0 else "Monitor %d" % (i + 1))
		monitor_values.append(i)
	_add_option(_display_rows, "Monitor", monitor_names, monitor_values, "display", "monitor",
		func(): return screens > 1, "Which screen the game runs on.")
	var sizes: Array = Settings.RESOLUTIONS.duplicate()
	var native := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	if native.x > 0 and not sizes.has(native):
		sizes.append(native)
		sizes.sort_custom(func(a, b): return a.x * a.y < b.x * b.y)
	var res_names: Array = []
	for r in sizes:
		res_names.append("%d x %d%s" % [r.x, r.y, "  (native)" if r == native else ""])
	var res_ob := _add_option(_display_rows, "Window size", res_names, sizes, "display", "resolution", windowed,
		"Size of the window in Windowed mode. Fullscreen modes always use the monitor's own resolution; lower the 3D cost with Upscaling on the Graphics tab.")
	_add_option(_display_rows, "V-Sync", ["Off", "On", "Adaptive", "Mailbox (Fast)"], [0, 1, 2, 3],
		"display", "vsync_mode", Callable(),
		"On stops screen tearing. Adaptive turns it off when the game drops below the refresh rate. Mailbox is low-latency triple buffering. Off gives the lowest input lag.")
	var fps_names: Array = []
	for f in Settings.FPS_LIMITS:
		match f:
			0: fps_names.append("Unlimited")
			-1: fps_names.append("Match monitor (%d Hz)" % Settings.monitor_refresh_rate())
			_: fps_names.append("%d FPS" % f)
	var fps_ob := _add_option(_display_rows, "Frame rate limit", fps_names, Settings.FPS_LIMITS, "display", "max_fps",
		Callable(), "Caps the frame rate to save power and keep frame times even. With V-Sync on, the monitor's refresh rate is the cap anyway.")
	# The "(native)" size and the monitor's Hz follow the screen the game is on now.
	_refreshers.append(func():
		var now := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
		for i in sizes.size():
			var r: Vector2i = sizes[i]
			res_ob.set_item_text(i, "%d x %d%s" % [r.x, r.y, "  (native)" if r == now else ""])
		var k := Settings.FPS_LIMITS.find(-1)
		if k >= 0:
			fps_ob.set_item_text(k, "Match monitor (%d Hz)" % Settings.monitor_refresh_rate()))
	_add_toggle(_display_rows, "Show FPS counter", "display", "show_fps", Callable(),
		"Shows frames per second and frame time in the corner.")


func _build_graphics_rows() -> void:
	var g := _graphics_rows
	_add_option(g, "Preset", ["Low", "Medium", "High", "Ultra", "Custom"], [0, 1, 2, 3, 4], "graphics", "preset",
		Callable(), "Sets all the options below at once. Changing any of them switches to Custom.")
	_add_slider(g, "Brightness", 0.6, 1.4, 0.05, "graphics", "brightness",
		func(v): return "%d%%" % roundi(v * 100))

	_add_header(g, "RESOLUTION AND ANTI-ALIASING")
	var upscaling := func(): return int(Settings.get_value("graphics", "upscaler")) != Settings.Upscaler.OFF
	_add_option(g, "Upscaling", ["Off (native)", "AMD FSR 1.0", "AMD FSR 2.2"], [0, 1, 2], "graphics", "upscaler",
		Callable(), "Renders the 3D scene at a lower resolution and scales it up, for more FPS. FSR 2.2 looks best and includes its own anti-aliasing. FSR 1.0 is cheaper.")
	_add_slider(g, "Render scale", 0.5, 1.0, 0.05, "graphics", "render_scale",
		func(v): return "%d%%" % roundi(v * 100), upscaling,
		"How much of the screen resolution the 3D scene renders at. 77% is FSR Quality, 67% Balanced, 59% Performance, 50% Ultra Performance.")
	_add_slider(g, "FSR sharpening", 0.0, 1.0, 0.05, "graphics", "sharpening",
		func(v): return "%d%%" % roundi(v * 100), upscaling, "Sharpens the upscaled image.")
	_add_option(g, "MSAA", ["Off", "2x", "4x", "8x"], [0, 1, 2, 3], "graphics", "msaa", Callable(),
		"Smooths the edges of geometry. Very sharp, but costly in a dense city, especially 8x.")
	_add_option(g, "Post-process AA", ["Off", "FXAA", "SMAA"], [0, 1, 2], "graphics", "screen_aa", Callable(),
		"Cheap edge smoothing done on the finished image. SMAA keeps textures sharper than FXAA.")
	_add_toggle(g, "TAA", "graphics", "taa",
		func(): return int(Settings.get_value("graphics", "upscaler")) != Settings.Upscaler.FSR2,
		"Temporal AA: smooths shimmering on fine detail and foliage, but softens the image a little. FSR 2.2 already includes it.")
	_add_option(g, "Texture quality", ["Low", "Medium", "High", "Ultra"], [0, 1, 2, 3], "graphics", "texture_quality",
		Callable(), "How sharp textures can get and how much video memory they may use. Textures stream in at the detail the camera needs, so Ultra only costs memory up close.")
	_add_option(g, "Texture filtering", ["Off", "2x", "4x", "8x", "16x"], [0, 1, 2, 3, 4], "graphics", "anisotropic",
		Callable(), "Anisotropic filtering keeps roads and walls sharp at grazing angles. Cheap on most GPUs.")

	_add_header(g, "LIGHTING AND EFFECTS")
	_add_option(g, "Shadows", ["Off", "Low", "Medium", "High", "Ultra"], [0, 1, 2, 3, 4], "graphics", "shadows",
		Callable(), "Shadow sharpness and how far away shadows are drawn. One of the biggest costs.")
	_add_toggle(g, "Contact shadows", "graphics", "contact_shadows", Callable(),
		"Fine sun shadows where things touch the ground and walls (feet, curbs, bricks) that the normal shadows are too blurry to show.")
	_add_option(g, "Ambient occlusion", ["Off", "Low", "Medium", "High", "Ultra"], [0, 1, 2, 3, 4], "graphics", "ssao",
		Callable(), "SSAO: soft contact shadows in corners and under objects.")
	_add_option(g, "Global illumination", ["Off", "Low", "High"], [0, 1, 2], "graphics", "gi",
		Callable(), "SDFGI: sunlight and sky light bouncing around the whole street, so shade under awnings, alleys and rooms looks real. One of the biggest costs.")
	_add_toggle(g, "Indirect lighting", "graphics", "ssil", Callable(),
		"SSIL: light bouncing off nearby surfaces, so colours bleed onto each other.")
	_add_toggle(g, "Reflections", "graphics", "ssr", Callable(),
		"Screen-space reflections on shiny and wet surfaces.")
	_add_toggle(g, "Bloom", "graphics", "glow", Callable(),
		"Glow around bright lights, signs and the sun.")
	_add_toggle(g, "Fog", "graphics", "fog", Callable(), "Distance haze. Hides where the view distance ends.")
	_add_toggle(g, "Volumetric fog", "graphics", "volumetric_fog", Callable(),
		"Light shafts and glowing haze around street lamps at night. Costly.")
	_add_toggle(g, "Eye adaptation", "graphics", "eye_adaptation", Callable(),
		"Your eyes adjust: stepping out of a dark room into sun is bright at first, and nights open up after a moment.")
	_add_toggle(g, "Camera effects", "graphics", "camera_fx", Callable(),
		"Film grain, darker screen corners and slight colour fringing at the edges. A style choice, almost free.")

	_add_header(g, "WORLD")
	_add_option(g, "View distance", ["Low", "Medium", "High", "Ultra"], [0, 1, 2, 3], "graphics", "view_distance",
		Callable(), "How far the world is drawn and how far out buildings get full detail. A big cost at street level.")
	_add_option(g, "Level of detail", ["Low", "Medium", "High", "Ultra"], [0, 1, 2, 3], "graphics", "detail",
		Callable(), "How soon distant models switch to simpler versions.")
	_add_option(g, "Weather effects", ["Low", "Medium", "High", "Ultra"], [0, 1, 2, 3], "graphics", "weather",
		Callable(), "How much rain and snow falls on screen, rain splashes and puddle ripples, and how sharp the dry patches under roofs and awnings are.")


func _add_header(parent: Control, text: String) -> void:
	var header := Label.new()
	header.text = text
	header.theme_type_variation = &"AccentLabel"
	parent.add_child(header)


func _row(parent: Control, label_text: String, tip := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.tooltip_text = tip
	row.custom_minimum_size = Vector2(0, 52)
	row.add_theme_constant_override("separation", 24)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(320, 0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.tooltip_text = tip
	label.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	parent.add_child(row)
	return row


func _add_option(parent: Control, label_text: String, names: Array, values: Array,
		section: String, key: String, enabled_if: Callable = Callable(), tip := "") -> OptionButton:
	var row := _row(parent, label_text, tip)
	var ob := OptionButton.new()
	ob.tooltip_text = tip
	ob.name = key.to_pascal_case()
	ob.custom_minimum_size = Vector2(360, 44)
	for n in names:
		ob.add_item(n)
	row.add_child(ob)
	ob.item_selected.connect(func(i): Settings.set_value(section, key, values[i]))
	_refreshers.append(func():
		var idx := values.find(Settings.get_value(section, key))
		ob.select(idx if idx != -1 else 0)
		_set_enabled(row, ob, enabled_if))
	return ob


func _set_enabled(row: Control, control: Control, enabled_if: Callable) -> void:
	if not enabled_if.is_valid():
		return
	var on: bool = enabled_if.call()
	if control is BaseButton:
		control.disabled = not on
	elif control is Range:
		control.editable = on
	row.modulate.a = 1.0 if on else 0.45


func _add_toggle(parent: Control, label_text: String, section: String, key: String,
		enabled_if: Callable = Callable(), tip := "") -> CheckButton:
	var row := _row(parent, label_text, tip)
	var cb := CheckButton.new()
	cb.tooltip_text = tip
	cb.name = key.to_pascal_case()
	row.add_child(cb)
	cb.toggled.connect(func(on): Settings.set_value(section, key, on))
	_refreshers.append(func():
		cb.set_pressed_no_signal(bool(Settings.get_value(section, key)))
		_set_enabled(row, cb, enabled_if))
	return cb


func _add_slider(parent: Control, label_text: String, lo: float, hi: float, step: float,
		section: String, key: String, fmt: Callable, enabled_if: Callable = Callable(), tip := "") -> HSlider:
	var row := _row(parent, label_text, tip)
	var slider := HSlider.new()
	slider.tooltip_text = tip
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
	# The mouse wheel scrolls the page, not the slider under the pointer.
	slider.scrollable = false
	# Graphics settings rebuild materials and buffers: apply them when a drag ends,
	# not on every tick of it. Keys and other sections apply at once.
	# Brightness is cheap (one environment value), so it previews live while dragging.
	var dragging := [false]
	slider.drag_started.connect(func(): dragging[0] = section == "graphics" and key != "brightness")
	slider.drag_ended.connect(func(changed: bool):
		if dragging[0]:
			dragging[0] = false
			if changed:
				Settings.set_value(section, key, slider.value))
	# Closed (Esc) mid-drag: no drag_ended comes, so apply what the slider shows now.
	slider.visibility_changed.connect(func():
		if dragging[0] and not slider.is_visible_in_tree():
			dragging[0] = false
			Settings.set_value(section, key, slider.value))
	slider.value_changed.connect(func(v):
		value_label.text = fmt.call(v)
		if not dragging[0]:
			Settings.set_value(section, key, v))
	_refreshers.append(func():
		var v := float(Settings.get_value(section, key))
		slider.set_value_no_signal(v)
		value_label.text = fmt.call(v)
		_set_enabled(row, slider, enabled_if))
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
