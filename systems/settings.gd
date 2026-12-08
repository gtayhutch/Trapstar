extends Node
## Autoload "Settings". Player options, saved to user://settings.cfg and
## applied at startup. Values are read with get_value(section, key) and
## changed with set_value(), which applies them right away. Call save() when
## the settings screen closes.

signal changed(section: String, key: String, value: Variant)

const PATH := "user://settings.cfg"

enum WindowMode { WINDOWED, BORDERLESS, FULLSCREEN }
enum Quality { LOW, MEDIUM, HIGH }

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3840, 2160),
]
const FPS_LIMITS: Array[int] = [30, 60, 120, 144, 165, 240, 0]  # 0 = unlimited

## Actions the player can rebind, in display order, with their labels.
const REBINDABLE := {
	&"move_forward": "Move forward",
	&"move_back": "Move back",
	&"move_left": "Move left",
	&"move_right": "Move right",
	&"sprint": "Sprint",
	&"jump": "Jump",
	&"interact": "Interact",
	&"use_item": "Eat / drink held item",
	&"inventory": "Inventory",
	&"phone": "Phone",
	&"map": "Map",
}

const DEFAULTS := {
	"display": {
		"window_mode": WindowMode.BORDERLESS,
		"resolution": Vector2i(1920, 1080),
		"vsync": true,
		"max_fps": 0,
	},
	"graphics": {
		"quality": Quality.HIGH,
		"render_scale": 1.0,
		"brightness": 1.0,
	},
	"audio": {
		"master": 0.8,
		"music": 0.7,
		"sfx": 0.8,
	},
	"controls": {
		"mouse_sensitivity": 1.0,
		"invert_y": false,
		"fov": 75.0,
	},
}

var _values := {}
## action -> InputEvent (key or mouse button) chosen by the player.
var _bindings := {}
var _default_bindings := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for action in REBINDABLE:
		var events := InputMap.action_get_events(action)
		_default_bindings[action] = events[0] if events.size() > 0 else null
	_values = DEFAULTS.duplicate(true)
	load_settings()
	apply_all(OS.has_feature("editor"))


func get_value(section: String, key: String) -> Variant:
	return _values.get(section, {}).get(key, DEFAULTS.get(section, {}).get(key))


func set_value(section: String, key: String, value: Variant) -> void:
	if not _values.has(section):
		_values[section] = {}
	_values[section][key] = value
	_apply(section, key)
	changed.emit(section, key, value)


func reset_to_defaults() -> void:
	_values = DEFAULTS.duplicate(true)
	_bindings.clear()
	for action in REBINDABLE:
		_set_action_event(action, _default_bindings[action])
	apply_all()
	for section in _values:
		for key in _values[section]:
			changed.emit(section, key, _values[section][key])
	changed.emit("controls", "bindings", null)


## skip_window leaves the window alone, so runs from the editor don't jump
## to fullscreen. Changing the setting in game still applies it.
func apply_all(skip_window := false) -> void:
	for section in _values:
		for key in _values[section]:
			if skip_window and section == "display" and key in ["window_mode", "resolution"]:
				continue
			_apply(section, key)


# --- Key bindings ---------------------------------------------------------

func get_binding(action: StringName) -> InputEvent:
	var events := InputMap.action_get_events(action)
	return events[0] if events.size() > 0 else null


## Binds action to event. If another rebindable action used that input, the
## two swap. Returns the action that was swapped, or &"".
func rebind(action: StringName, event: InputEvent) -> StringName:
	var old := get_binding(action)
	var swapped := &""
	for other in REBINDABLE:
		if other != action and events_match(get_binding(other), event):
			_set_action_event(other, old)
			_bindings[other] = old
			swapped = other
	_set_action_event(action, event)
	_bindings[action] = event
	changed.emit("controls", "bindings", action)
	return swapped


static func events_match(a: InputEvent, b: InputEvent) -> bool:
	if a == null or b == null:
		return false
	if a is InputEventKey and b is InputEventKey:
		return _keycode(a) == _keycode(b)
	if a is InputEventMouseButton and b is InputEventMouseButton:
		return a.button_index == b.button_index
	return false


static func event_label(event: InputEvent) -> String:
	if event == null:
		return "Unbound"
	if event is InputEventKey:
		var code := _keycode(event)
		var shown := code
		if event.physical_keycode != KEY_NONE and DisplayServer.get_name() != "headless":
			shown = DisplayServer.keyboard_get_keycode_from_physical(code)
		return OS.get_keycode_string(shown if shown != KEY_NONE else code)
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT: return "Left Mouse"
			MOUSE_BUTTON_RIGHT: return "Right Mouse"
			MOUSE_BUTTON_MIDDLE: return "Middle Mouse"
			MOUSE_BUTTON_XBUTTON1: return "Mouse 4"
			MOUSE_BUTTON_XBUTTON2: return "Mouse 5"
		return "Mouse %d" % event.button_index
	return event.as_text()


static func _keycode(e: InputEventKey) -> Key:
	return e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode


func _set_action_event(action: StringName, event: InputEvent) -> void:
	InputMap.action_erase_events(action)
	if event != null:
		InputMap.action_add_event(action, event)


# --- Save / load ----------------------------------------------------------

func save() -> bool:
	var cfg := ConfigFile.new()
	for section in _values:
		for key in _values[section]:
			cfg.set_value(section, key, _values[section][key])
	for action in _bindings:
		cfg.set_value("bindings", String(action), _encode_event(_bindings[action]))
	return cfg.save(PATH) == OK


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			if cfg.has_section_key(section, key):
				var v: Variant = cfg.get_value(section, key)
				if typeof(v) == typeof(DEFAULTS[section][key]) or (
						typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(DEFAULTS[section][key]) in [TYPE_INT, TYPE_FLOAT]):
					_values[section][key] = v
	if cfg.has_section("bindings"):
		for name in cfg.get_section_keys("bindings"):
			var action := StringName(name)
			if REBINDABLE.has(action):
				var e := _decode_event(cfg.get_value("bindings", name))
				if e != null:
					_bindings[action] = e
					_set_action_event(action, e)


static func _encode_event(e: InputEvent) -> String:
	if e is InputEventKey:
		return "key:%d" % _keycode(e)
	if e is InputEventMouseButton:
		return "mouse:%d" % e.button_index
	return ""


static func _decode_event(s: Variant) -> InputEvent:
	if typeof(s) != TYPE_STRING:
		return null
	var parts := (s as String).split(":")
	if parts.size() != 2 or not parts[1].is_valid_int():
		return null
	if parts[0] == "key":
		var k := InputEventKey.new()
		k.physical_keycode = int(parts[1]) as Key
		return k
	if parts[0] == "mouse":
		var m := InputEventMouseButton.new()
		m.button_index = int(parts[1]) as MouseButton
		return m
	return null


# --- Applying -------------------------------------------------------------

func _apply(section: String, key: String) -> void:
	var v: Variant = get_value(section, key)
	match [section, key]:
		["display", "window_mode"], ["display", "resolution"]:
			_apply_window()
		["display", "vsync"]:
			if _has_window():
				DisplayServer.window_set_vsync_mode(
					DisplayServer.VSYNC_ENABLED if v else DisplayServer.VSYNC_DISABLED)
		["display", "max_fps"]:
			Engine.max_fps = int(v)
		["graphics", "quality"], ["graphics", "render_scale"]:
			_apply_graphics()
		["graphics", "brightness"]:
			_apply_brightness()
		["audio", _]:
			_set_bus_volume({"master": "Master", "music": "Music", "sfx": "SFX"}.get(key, ""), float(v))


func _has_window() -> bool:
	return DisplayServer.get_name() != "headless"


func _apply_window() -> void:
	if not _has_window():
		return
	match int(get_value("display", "window_mode")):
		WindowMode.FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		WindowMode.BORDERLESS:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var res: Vector2i = get_value("display", "resolution")
			var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
			res = res.min(screen.size)
			DisplayServer.window_set_size(res)
			DisplayServer.window_set_position(screen.position + (screen.size - res) / 2)


## Applies quality and render scale to the root viewport and to whatever
## WorldEnvironment the current scene has.
func _apply_graphics() -> void:
	var vp := get_viewport()
	var q := int(get_value("graphics", "quality"))
	vp.scaling_3d_scale = float(get_value("graphics", "render_scale"))
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if vp.scaling_3d_scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]
	# SMAA rather than FXAA: FXAA smears texture detail along with the edges.
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if q == Quality.LOW else Viewport.SCREEN_SPACE_AA_SMAA
	vp.positional_shadow_atlas_size = [1024, 2048, 4096][q]
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096][q], q == Quality.HIGH)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][q])
	RenderingServer.positional_soft_shadow_filter_set_quality(
		[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][q])
	var env := _scene_environment()
	if env:
		env.ssao_enabled = q >= Quality.MEDIUM
		env.glow_enabled = q >= Quality.MEDIUM
		env.ssil_enabled = q == Quality.HIGH


func _apply_brightness() -> void:
	var env := _scene_environment()
	if env:
		env.adjustment_enabled = true
		env.adjustment_brightness = float(get_value("graphics", "brightness"))


## Gameplay scenes call this after they load so their environment picks up
## the quality and brightness settings.
func apply_to_scene() -> void:
	_apply_graphics()
	_apply_brightness()


func _scene_environment() -> Environment:
	var scene := get_tree().current_scene if is_inside_tree() else null
	if scene == null:
		return null
	var we := scene.find_children("*", "WorldEnvironment", true, false)
	if we.size() > 0 and we[0].environment:
		return we[0].environment
	return null


func _set_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(idx, linear <= 0.001)
