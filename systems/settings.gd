extends Node
## Autoload "Settings". Player options, saved to user://settings.cfg and
## applied at startup. Values are read with get_value(section, key) and
## changed with set_value(), which applies them right away. Call save() when
## the settings screen closes.

signal changed(section: String, key: String, value: Variant)

## Where settings are saved. Test runs use their own file (see RunMode).
var PATH := RunMode.user_path("user://settings.cfg")
## Nodes with set_view_distance(facade_radius) that follow the view distance.
const VIEW_DISTANCE_GROUP := &"view_distance"

enum WindowMode { WINDOWED, BORDERLESS, FULLSCREEN }
enum VsyncMode { OFF, ON, ADAPTIVE, MAILBOX }
enum Preset { LOW, MEDIUM, HIGH, ULTRA, CUSTOM }
enum Upscaler { OFF, FSR1, FSR2 }
enum ScreenAA { OFF, FXAA, SMAA }

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1080), Vector2i(2560, 1440), Vector2i(3440, 1440), Vector2i(3840, 2160),
]
## 0 = unlimited, -1 = match the monitor's refresh rate.
const FPS_LIMITS: Array[int] = [30, 60, 75, 90, 120, 144, 165, 240, -1, 0]
const MSAA_LEVELS: Array[int] = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]
const ANISO_LEVELS: Array[int] = [
	Viewport.ANISOTROPY_DISABLED, Viewport.ANISOTROPY_2X, Viewport.ANISOTROPY_4X,
	Viewport.ANISOTROPY_8X, Viewport.ANISOTROPY_16X]
## Mesh LOD threshold per detail level (lower keeps full detail further away).
const LOD_THRESHOLDS: Array[float] = [4.0, 2.0, 1.0, 0.5]

## Per shadow level (0 = off): atlas size, soft filter, sun shadow distance (m).
const SHADOW_LEVELS := [
	{"atlas": 1024, "filter": RenderingServer.SHADOW_QUALITY_HARD, "distance": 0.0},
	{"atlas": 1024, "filter": RenderingServer.SHADOW_QUALITY_HARD, "distance": 90.0},
	{"atlas": 2048, "filter": RenderingServer.SHADOW_QUALITY_SOFT_LOW, "distance": 160.0},
	{"atlas": 4096, "filter": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, "distance": 250.0},
	{"atlas": 8192, "filter": RenderingServer.SHADOW_QUALITY_SOFT_HIGH, "distance": 400.0},
]
## Per view distance level: camera far plane and the radius that gets
## detailed building facades (FacadeStreamer). Past that, plain massings.
const VIEW_DISTANCES := [
	{"far": 700.0, "facades": 110.0},
	{"far": 1200.0, "facades": 140.0},
	{"far": 2000.0, "facades": 170.0},
	{"far": 3500.0, "facades": 240.0},
]

## Global illumination (SDFGI) per level: rays per probe, frames to settle,
## frames to relight after the sun moves, half resolution.
## Texture quality: the sharpest mip level streamed textures may load (0 is
## full size, 1 half, 2 quarter) and the VRAM they may use together.
const TEXTURE_LEVELS := [
	{"min_lod": 2, "budget_mb": 1024},
	{"min_lod": 1, "budget_mb": 2048},
	{"min_lod": 0, "budget_mb": 4096},
	{"min_lod": 0, "budget_mb": 8192},
]
const GI_LEVELS := [
	{},
	{"rays": RenderingServer.ENV_SDFGI_RAY_COUNT_32, "converge": RenderingServer.ENV_SDFGI_CONVERGE_IN_15_FRAMES,
		"light": RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_8_FRAMES, "half": true},
	{"rays": RenderingServer.ENV_SDFGI_RAY_COUNT_64, "converge": RenderingServer.ENV_SDFGI_CONVERGE_IN_25_FRAMES,
		"light": RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_4_FRAMES, "half": false},
]
## Nodes with refresh_settings() that own the scene's look (SceneLook).
const LOOK_GROUP := &"scene_look"

## The graphics keys a preset sets. Brightness, upscaling, eye adaptation and
## camera effects stay the player's own choice whatever the preset.
const PRESETS := {
	Preset.LOW: {
		"msaa": 0, "screen_aa": ScreenAA.FXAA, "taa": false, "shadows": 1, "ssao": 0,
		"ssil": false, "ssr": false, "glow": false, "fog": true, "volumetric_fog": false,
		"view_distance": 0, "detail": 0, "anisotropic": 1, "weather": 0, "gi": 0,
		"contact_shadows": false, "texture_quality": 0,
	},
	Preset.MEDIUM: {
		"msaa": 0, "screen_aa": ScreenAA.SMAA, "taa": false, "shadows": 2, "ssao": 1,
		"ssil": false, "ssr": false, "glow": true, "fog": true, "volumetric_fog": false,
		"view_distance": 1, "detail": 1, "anisotropic": 2, "weather": 1, "gi": 0,
		"contact_shadows": false, "texture_quality": 1,
	},
	Preset.HIGH: {
		"msaa": 2, "screen_aa": ScreenAA.SMAA, "taa": false, "shadows": 3, "ssao": 3,
		"ssil": true, "ssr": true, "glow": true, "fog": true, "volumetric_fog": false,
		"view_distance": 2, "detail": 2, "anisotropic": 4, "weather": 2, "gi": 1,
		"contact_shadows": true, "texture_quality": 2,
	},
	Preset.ULTRA: {
		"msaa": 2, "screen_aa": ScreenAA.SMAA, "taa": false, "shadows": 4, "ssao": 4,
		"ssil": true, "ssr": true, "glow": true, "fog": true, "volumetric_fog": true,
		"view_distance": 3, "detail": 3, "anisotropic": 4, "weather": 3, "gi": 2,
		"contact_shadows": true, "texture_quality": 3,
	},
}

## Actions the player can rebind, in display order, with their labels.
const REBINDABLE := {
	&"move_forward": "Move forward",
	&"move_back": "Move back",
	&"move_left": "Move left",
	&"move_right": "Move right",
	&"sprint": "Sprint",
	&"walk": "Walk (hold)",
	&"jump": "Jump",
	&"interact": "Interact",
	&"use_item": "Eat / drink held item",
	&"inventory": "Inventory",
	&"phone": "Phone",
	&"map": "Map",
	&"toggle_view": "First / third person",
	&"quicksave": "Quick save",
}

enum CameraView { FIRST_PERSON, THIRD_PERSON }

const DEFAULTS := {
	"display": {
		"window_mode": WindowMode.BORDERLESS,
		"monitor": 0,
		"resolution": Vector2i(1920, 1080),
		"vsync_mode": VsyncMode.ON,
		"max_fps": 0,
		"show_fps": false,
	},
	"graphics": {
		"preset": Preset.HIGH,
		"upscaler": Upscaler.OFF,
		"render_scale": 1.0,
		"sharpening": 0.9,
		"msaa": 2,
		"screen_aa": ScreenAA.SMAA,
		"taa": false,
		"shadows": 3,
		"ssao": 3,
		"ssil": true,
		"ssr": true,
		"glow": true,
		"fog": true,
		"volumetric_fog": false,
		"view_distance": 2,
		"detail": 2,
		"anisotropic": 4,
		"weather": 2,
		"gi": 1,
		"contact_shadows": true,
		"texture_quality": 2,
		"eye_adaptation": true,
		"camera_fx": true,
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
		"camera_view": CameraView.FIRST_PERSON,
		"show_body": true,
		"shoulder": 1,
		"camera_distance": 2.8,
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
	set_process(false)
	load_settings()
	apply_all(OS.has_feature("editor"))


func get_value(section: String, key: String) -> Variant:
	return _values.get(section, {}).get(key, DEFAULTS.get(section, {}).get(key))


func set_value(section: String, key: String, value: Variant) -> void:
	if not _values.has(section):
		_values[section] = {}
	_values[section][key] = value
	if section == "graphics" and key == "preset":
		if int(value) != Preset.CUSTOM:
			apply_preset(int(value))
		changed.emit(section, key, value)
		return
	_apply(section, key)
	changed.emit(section, key, value)
	if section == "graphics" and PRESETS[Preset.LOW].has(key):
		var match_preset := matching_preset()
		if match_preset != int(get_value("graphics", "preset")):
			_values.graphics.preset = match_preset
			changed.emit("graphics", "preset", match_preset)


## Sets every graphics option the preset covers in one go.
func apply_preset(preset: int) -> void:
	if not PRESETS.has(preset):
		return
	_values.graphics.preset = preset
	for key in PRESETS[preset]:
		_values.graphics[key] = PRESETS[preset][key]
	_apply_graphics()
	for key in PRESETS[preset]:
		changed.emit("graphics", key, PRESETS[preset][key])


## The preset whose values the current options match, or Preset.CUSTOM.
func matching_preset() -> int:
	for preset in PRESETS:
		var same := true
		for key in PRESETS[preset]:
			if get_value("graphics", key) != PRESETS[preset][key]:
				same = false
				break
		if same:
			return preset
	return Preset.CUSTOM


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
			if skip_window and section == "display" and key in ["window_mode", "resolution", "monitor"]:
				continue
			if section == "graphics" and key != "brightness":
				continue
			_apply(section, key)
	_apply_graphics()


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


## The key or button bound to an action, as the player sees it ("Tab", "Mouse 4").
func action_label(action: StringName) -> String:
	return event_label(get_binding(action))


## Fills {action} tokens with the bound keys: "Press {phone} for your phone" reads
## "Press Tab for your phone", and follows any rebind.
func keys(text: String) -> String:
	var out := text
	var start := out.find("{")
	while start >= 0:
		var end := out.find("}", start)
		if end < 0:
			break
		var action := out.substr(start + 1, end - start - 1)
		if InputMap.has_action(action):
			var label := action_label(StringName(action))
			out = out.substr(0, start) + label + out.substr(end + 1)
			start = out.find("{", start + label.length())
		else:
			start = out.find("{", end)
	return out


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
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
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
	# Settings files from before the V-Sync modes stored a plain on/off.
	if not cfg.has_section_key("display", "vsync_mode") and cfg.has_section_key("display", "vsync"):
		_values.display.vsync_mode = VsyncMode.ON if cfg.get_value("display", "vsync") else VsyncMode.OFF
	# ...and a single quality level instead of per-option graphics.
	if not cfg.has_section_key("graphics", "preset") and cfg.has_section_key("graphics", "quality"):
		var q := int(cfg.get_value("graphics", "quality"))
		_values.graphics.preset = clampi(q, Preset.LOW, Preset.HIGH)
		for key in PRESETS[_values.graphics.preset]:
			_values.graphics[key] = PRESETS[_values.graphics.preset][key]
		if float(_values.graphics.render_scale) < 0.99:
			_values.graphics.upscaler = Upscaler.FSR2
	# ...and from before global illumination: give them the new version of their preset.
	if not cfg.has_section_key("graphics", "gi") and PRESETS.has(int(_values.graphics.preset)):
		for key in PRESETS[int(_values.graphics.preset)]:
			_values.graphics[key] = PRESETS[int(_values.graphics.preset)][key]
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
		["display", "window_mode"], ["display", "resolution"], ["display", "monitor"]:
			_apply_window()
		["display", "vsync_mode"]:
			if _has_window():
				DisplayServer.window_set_vsync_mode([DisplayServer.VSYNC_DISABLED, DisplayServer.VSYNC_ENABLED,
					DisplayServer.VSYNC_ADAPTIVE, DisplayServer.VSYNC_MAILBOX][clampi(int(v), 0, 3)])
		["display", "max_fps"]:
			Engine.max_fps = fps_cap()
		["display", "show_fps"]:
			_set_fps_counter(bool(v))
		["graphics", "brightness"]:
			_apply_brightness()
		["graphics", "preset"]:
			pass
		["graphics", _]:
			_apply_graphics()
		["audio", _]:
			_set_bus_volume({"master": "Master", "music": "Music", "sfx": "SFX"}.get(key, ""), float(v))


## The frame cap in effect: the setting, with "match monitor" resolved.
func fps_cap() -> int:
	var v := int(get_value("display", "max_fps"))
	if v == -1:
		return monitor_refresh_rate()
	return maxi(v, 0)


func monitor_refresh_rate() -> int:
	if not _has_window():
		return 60
	var hz := DisplayServer.screen_get_refresh_rate(DisplayServer.window_get_current_screen())
	return roundi(hz) if hz > 0.0 else 60


func _has_window() -> bool:
	return DisplayServer.get_name() != "headless"


func _apply_window() -> void:
	if not _has_window():
		return
	var screen_idx := clampi(int(get_value("display", "monitor")), 0, DisplayServer.get_screen_count() - 1)
	var mode := int(get_value("display", "window_mode"))
	# Leave fullscreen first: Windows won't move a fullscreen window between monitors.
	if DisplayServer.window_get_current_screen() != screen_idx:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_current_screen(screen_idx)
	match mode:
		WindowMode.FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		WindowMode.BORDERLESS:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var res: Vector2i = get_value("display", "resolution")
			var screen := DisplayServer.screen_get_usable_rect(screen_idx)
			res = res.min(screen.size)
			DisplayServer.window_set_size(res)
			DisplayServer.window_set_position(screen.position + (screen.size - res) / 2)
	if int(get_value("display", "max_fps")) == -1:
		Engine.max_fps = fps_cap()


## Applies every graphics option to the root viewport, the renderer and
## whatever WorldEnvironment, lights, camera and facade streamer the current
## scene has.
func _apply_graphics() -> void:
	var vp := get_viewport()
	var g: Dictionary = _values.get("graphics", {})
	var gv := func(k): return g.get(k, DEFAULTS.graphics[k])

	# Upscaling. With upscaling off the scene renders at full resolution.
	var upscaler := int(gv.call("upscaler"))
	var scale := clampf(float(gv.call("render_scale")), 0.5, 1.0)
	vp.scaling_3d_mode = [Viewport.SCALING_3D_MODE_BILINEAR, Viewport.SCALING_3D_MODE_FSR,
		Viewport.SCALING_3D_MODE_FSR2][clampi(upscaler, 0, 2)]
	vp.scaling_3d_scale = 1.0 if upscaler == Upscaler.OFF else scale
	# Godot: 0 is sharpest, 2 is softest. The menu shows it the other way round.
	vp.fsr_sharpness = (1.0 - clampf(float(gv.call("sharpening")), 0.0, 1.0)) * 2.0

	# Anti-aliasing. FSR 2 does its own temporal AA, so TAA is skipped then.
	vp.msaa_3d = MSAA_LEVELS[clampi(int(gv.call("msaa")), 0, 3)] as Viewport.MSAA
	vp.screen_space_aa = [Viewport.SCREEN_SPACE_AA_DISABLED, Viewport.SCREEN_SPACE_AA_FXAA,
		Viewport.SCREEN_SPACE_AA_SMAA][clampi(int(gv.call("screen_aa")), 0, 2)]
	vp.use_taa = bool(gv.call("taa")) and upscaler != Upscaler.FSR2
	vp.anisotropic_filtering_level = ANISO_LEVELS[clampi(int(gv.call("anisotropic")), 0, 4)] as Viewport.AnisotropicFiltering
	vp.mesh_lod_threshold = LOD_THRESHOLDS[clampi(int(gv.call("detail")), 0, 3)]

	# Shadows.
	var shadows := clampi(int(gv.call("shadows")), 0, 4)
	var sl: Dictionary = SHADOW_LEVELS[shadows]
	vp.positional_shadow_atlas_size = 0 if shadows == 0 else int(sl.atlas)
	RenderingServer.directional_shadow_atlas_set_size(int(sl.atlas), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(sl.filter)
	RenderingServer.positional_soft_shadow_filter_set_quality(sl.filter)

	# Screen-space effects. Quality is global; on/off lives on the Environment.
	var ssao := clampi(int(gv.call("ssao")), 0, 4)
	var fx_q := maxi(ssao, 2)  # SSIL alone uses medium quality
	var half := fx_q <= 2
	RenderingServer.environment_set_ssao_quality(
		[RenderingServer.ENV_SSAO_QUALITY_LOW, RenderingServer.ENV_SSAO_QUALITY_LOW,
		RenderingServer.ENV_SSAO_QUALITY_MEDIUM, RenderingServer.ENV_SSAO_QUALITY_HIGH,
		RenderingServer.ENV_SSAO_QUALITY_ULTRA][ssao], ssao <= 2, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(
		[RenderingServer.ENV_SSIL_QUALITY_LOW, RenderingServer.ENV_SSIL_QUALITY_LOW,
		RenderingServer.ENV_SSIL_QUALITY_MEDIUM, RenderingServer.ENV_SSIL_QUALITY_HIGH,
		RenderingServer.ENV_SSIL_QUALITY_ULTRA][fx_q], half, 0.5, 4, 50.0, 300.0)
	RenderingServer.environment_set_volumetric_fog_volume_size(64 if shadows < 4 else 128, 64)
	RenderingServer.environment_set_volumetric_fog_filter_active(true)
	var gi := clampi(int(gv.call("gi")), 0, GI_LEVELS.size() - 1)
	if gi > 0:
		var gl: Dictionary = GI_LEVELS[gi]
		RenderingServer.environment_set_sdfgi_ray_count(gl.rays)
		RenderingServer.environment_set_sdfgi_frames_to_converge(gl.converge)
		RenderingServer.environment_set_sdfgi_frames_to_update_light(gl.light)
		RenderingServer.gi_set_use_half_resolution(gl.half)

	var env := _scene_environment()
	if env:
		env.ssao_enabled = ssao > 0
		env.ssil_enabled = bool(gv.call("ssil"))
		env.ssr_enabled = bool(gv.call("ssr"))
		env.ssr_max_steps = 64
		env.glow_enabled = bool(gv.call("glow"))
		env.fog_enabled = bool(gv.call("fog"))
		env.volumetric_fog_enabled = bool(gv.call("volumetric_fog"))
		if env.volumetric_fog_enabled:
			env.volumetric_fog_density = 0.006
			env.volumetric_fog_length = 96.0
			env.volumetric_fog_albedo = Color(0.85, 0.86, 0.88)
			env.volumetric_fog_anisotropy = 0.4
			env.volumetric_fog_sky_affect = 0.0

	# Texture streaming (Godot 4.8): only the mip levels the camera needs are in VRAM.
	var tl: Dictionary = TEXTURE_LEVELS[clampi(int(gv.call("texture_quality")), 0, TEXTURE_LEVELS.size() - 1)]
	if Engine.has_singleton(&"TextureStreaming"):
		var ts := Engine.get_singleton(&"TextureStreaming")
		ts.set(&"min_lod_override", int(tl.min_lod))
		ts.set(&"memory_budget_mb_override", int(tl.budget_mb))

	var contact := bool(gv.call("contact_shadows")) and shadows > 0
	var scene := _current_scene()
	if scene:
		for light: DirectionalLight3D in scene.find_children("*", "DirectionalLight3D", true, false):
			light.directional_shadow_max_distance = maxf(float(sl.distance), 1.0)
			light.shadow_contact_shadows_allow = contact
			# Remember whether the scene gave this light shadows, so turning shadows back
			# on restores them (a DayNightCycle also re-picks sun or moon every frame).
			if not light.has_meta(&"scene_shadow"):
				light.set_meta(&"scene_shadow", light.shadow_enabled)
			if shadows == 0:
				light.shadow_enabled = false
			elif light.get_meta(&"scene_shadow"):
				light.shadow_enabled = true
	# GI level, eye adaptation, camera effects and soft sun edges live on the scene's SceneLook.
	for n in get_tree().get_nodes_in_group(LOOK_GROUP):
		if n.has_method("refresh_settings"):
			n.refresh_settings()
	var view: Dictionary = VIEW_DISTANCES[clampi(int(gv.call("view_distance")), 0, 3)]
	var cam := vp.get_camera_3d()
	if cam:
		cam.far = float(view.far)
	for n in get_tree().get_nodes_in_group(VIEW_DISTANCE_GROUP):
		if n.has_method("set_view_distance"):
			n.set_view_distance(float(view.facades))


## True when the player has shadows on. Lights that switch their own shadows
## (day/night sun and moon) check this first.
func shadows_enabled() -> bool:
	return int(get_value("graphics", "shadows")) > 0


## Radius around the camera that gets detailed facades.
func facade_radius() -> float:
	return float(VIEW_DISTANCES[clampi(int(get_value("graphics", "view_distance")), 0, 3)].facades)


func _apply_brightness() -> void:
	var env := _scene_environment()
	if env:
		env.adjustment_enabled = true
		env.adjustment_brightness = float(get_value("graphics", "brightness"))


## Gameplay scenes call this after they load so their environment, lights
## and camera pick up the graphics settings.
func apply_to_scene() -> void:
	_apply_graphics()
	_apply_brightness()


func _current_scene() -> Node:
	return get_tree().current_scene if is_inside_tree() else null


# --- FPS counter ----------------------------------------------------------

var _fps_layer: CanvasLayer
var _fps_label: Label


func _set_fps_counter(on: bool) -> void:
	if on and _fps_layer == null:
		_fps_layer = CanvasLayer.new()
		_fps_layer.layer = 120
		_fps_label = Label.new()
		_fps_label.name = "FpsCounter"
		# Bottom right: clear of the cash, clock, minimap, needs and hotbar.
		_fps_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		_fps_label.offset_left = -220
		_fps_label.offset_top = -34
		_fps_label.offset_right = -12
		_fps_label.offset_bottom = -8
		_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_fps_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_fps_label.add_theme_font_size_override("font_size", 18)
		_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_fps_label.add_theme_constant_override("outline_size", 6)
		_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fps_layer.add_child(_fps_label)
		add_child(_fps_layer)
	if _fps_layer:
		_fps_layer.visible = on
	set_process(on)


func _process(_delta: float) -> void:
	if _fps_label and _fps_layer.visible:
		var fps := Engine.get_frames_per_second()
		_fps_label.text = "%d FPS  %.1f ms" % [fps, 1000.0 / maxf(fps, 1.0)]


func _scene_environment() -> Environment:
	var scene := _current_scene()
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
