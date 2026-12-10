class_name SceneLook
extends Node
## The "camera and film" layer of a gameplay scene: tone mapping, colour grade,
## bloom, ambient occlusion, haze, soft sun shadows, global illumination (SDFGI),
## eye adaptation and camera effects (vignette, grain, colour fringing).
##
## Put it after the DayNightCycle node (DayNightCycle swaps in its own copy of the
## Environment in _ready, and this node edits that copy). Values come from
## data/config/look.tres. The player's graphics settings decide which of the
## costly parts run: Settings calls refresh_settings() on everything in the
## "scene_look" group whenever a graphics option changes.

const CONFIG_PATH := "res://data/config/look.tres"
const CAMERA_FX_SHADER := preload("res://assets/shaders/camera_fx.gdshader")
const GROUP := &"scene_look"

@export var world_environment: WorldEnvironment
@export var sun: DirectionalLight3D
@export var config: LookConfig

var _fx_layer: CanvasLayer
var _fx_rect: ColorRect
var _camera_attributes: CameraAttributesPractical


func _ready() -> void:
	add_to_group(GROUP)
	if config == null:
		config = load(CONFIG_PATH) as LookConfig
	if config == null:
		push_warning("SceneLook: %s missing, using defaults" % CONFIG_PATH)
		config = LookConfig.new()
	apply_look()
	refresh_settings()


## Writes the config's fixed look into the Environment and sun. Safe to call
## again after editing the config at runtime.
func apply_look() -> void:
	var env := _env()
	if env == null:
		return
	var c := config
	env.tonemap_mode = c.tonemapper as Environment.ToneMapper
	env.tonemap_exposure = c.exposure
	env.tonemap_white = c.white
	env.tonemap_agx_contrast = c.agx_contrast

	env.adjustment_enabled = true
	env.adjustment_contrast = c.contrast
	env.adjustment_saturation = c.saturation
	env.adjustment_color_correction = build_grade_lut(c)

	# Sky-shaded ambient: lit from above, darker from below. DayNightCycle keeps
	# setting the colour and energy; this only blends in the sky.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = c.ambient_sky_contribution

	env.glow_intensity = c.glow_intensity
	env.glow_strength = c.glow_strength
	env.glow_bloom = c.glow_bloom
	env.glow_hdr_threshold = c.glow_hdr_threshold
	env.glow_blend_mode = c.glow_blend_mode as Environment.GlowBlendMode
	env.glow_normalized = true
	for i in mini(c.glow_levels.size(), 7):
		env.set_glow_level(i, c.glow_levels[i])

	env.ssao_radius = c.ssao_radius
	env.ssao_intensity = c.ssao_intensity
	env.ssao_power = c.ssao_power
	env.ssao_detail = c.ssao_detail
	env.ssao_light_affect = c.ssao_light_affect
	env.ssao_ao_channel_affect = c.ssao_channel_affect
	env.ssil_radius = c.ssil_radius
	env.ssil_intensity = c.ssil_intensity

	env.ssr_fade_in = c.ssr_fade_in
	env.ssr_fade_out = c.ssr_fade_out
	env.ssr_depth_tolerance = c.ssr_depth_tolerance

	env.fog_aerial_perspective = c.fog_aerial_perspective
	env.fog_sun_scatter = c.fog_sun_scatter
	env.fog_height = c.fog_height
	env.fog_height_density = c.fog_height_density

	env.sdfgi_min_cell_size = c.sdfgi_min_cell_size
	env.sdfgi_energy = c.sdfgi_energy
	env.sdfgi_bounce_feedback = c.sdfgi_bounce_feedback
	env.sdfgi_use_occlusion = c.sdfgi_use_occlusion
	env.sdfgi_read_sky_light = true

	if sun:
		sun.shadow_blur = c.shadow_blur


## Applies the parts that follow the player's graphics settings: GI level,
## eye adaptation, camera effects and soft sun shadows.
func refresh_settings() -> void:
	var settings := get_node_or_null("/root/Settings")
	var gi := int(settings.get_value("graphics", "gi")) if settings else 0
	var eye := bool(settings.get_value("graphics", "eye_adaptation")) if settings else true
	var fx := bool(settings.get_value("graphics", "camera_fx")) if settings else true
	var shadows := int(settings.get_value("graphics", "shadows")) if settings else 3

	var env := _env()
	if env:
		var cascades := config.sdfgi_cascades[clampi(gi, 0, config.sdfgi_cascades.size() - 1)] if config.sdfgi_cascades.size() > 0 else 0
		env.sdfgi_enabled = gi > 0 and cascades > 0
		if env.sdfgi_enabled:
			env.sdfgi_cascades = clampi(cascades, 1, 8)
	_set_eye_adaptation(eye)
	_set_camera_fx(fx)
	if sun:
		sun.light_angular_distance = config.sun_angular_distance if shadows >= 3 else 0.0


func _set_eye_adaptation(on: bool) -> void:
	if world_environment == null:
		return
	if _camera_attributes == null:
		_camera_attributes = CameraAttributesPractical.new()
	var a := _camera_attributes
	a.auto_exposure_enabled = on
	a.auto_exposure_min_sensitivity = config.auto_exposure_min_sensitivity
	a.auto_exposure_max_sensitivity = config.auto_exposure_max_sensitivity
	a.auto_exposure_scale = config.auto_exposure_scale
	a.auto_exposure_speed = config.auto_exposure_speed
	world_environment.camera_attributes = a


func _set_camera_fx(on: bool) -> void:
	var any := config.vignette > 0.0 or config.grain > 0.0 or config.chromatic_aberration > 0.0
	if not (on and any):
		if _fx_layer:
			_fx_layer.visible = false
		return
	if _fx_layer == null:
		_fx_layer = CanvasLayer.new()
		_fx_layer.name = "CameraFX"
		# Under the HUD (layer 0 and up), over the 3D view.
		_fx_layer.layer = -1
		_fx_rect = ColorRect.new()
		_fx_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mat := ShaderMaterial.new()
		mat.shader = CAMERA_FX_SHADER
		_fx_rect.material = mat
		_fx_layer.add_child(_fx_rect)
		add_child(_fx_layer)
	var m := _fx_rect.material as ShaderMaterial
	m.set_shader_parameter("vignette", config.vignette)
	m.set_shader_parameter("grain", config.grain)
	m.set_shader_parameter("aberration", config.chromatic_aberration)
	_fx_layer.visible = true


func _env() -> Environment:
	return world_environment.environment if world_environment else null


## Bakes the config's colour grade (split toning, green pull, black lift) into
## a 3D lookup table for Environment.adjustment_color_correction. The LUT works
## on tone-mapped colour, so it reads like a photo grade.
static var _lut_cache := {}


## The grade baked into a 3D LUT. Cached by the config's values, so reloading a
## level with the same look doesn't rebuild it.
static func build_grade_lut(c: LookConfig) -> ImageTexture3D:
	var values := []
	for prop in c.get_property_list():
		if prop.usage & PROPERTY_USAGE_STORAGE and prop.name != "resource_path" and prop.name != "resource_name":
			values.append(c.get(prop.name))
	var key := str(values).md5_text()
	if not _lut_cache.has(key):
		if _lut_cache.size() > 8:
			_lut_cache.clear()
		_lut_cache[key] = _make_grade_lut(c)
	return _lut_cache[key]


static func _make_grade_lut(c: LookConfig) -> ImageTexture3D:
	var n := clampi(c.lut_size, 8, 64)
	var images: Array[Image] = []
	var inv := 1.0 / float(n - 1)
	for z in n:
		var img := Image.create_empty(n, n, false, Image.FORMAT_RGB8)
		for y in n:
			for x in n:
				var col := grade_color(c, Vector3(x * inv, y * inv, z * inv))
				img.set_pixel(x, y, Color(col.x, col.y, col.z))
		images.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, n, n, n, false, images)
	return tex


## One colour through the grade (tone-mapped 0..1 RGB in, graded RGB out).
static func grade_color(c: LookConfig, col: Vector3) -> Vector3:
	var lum_w := Vector3(0.2126, 0.7152, 0.0722)
	var lum := col.dot(lum_w)
	# Pull strong greens toward grey.
	var green := clampf((col.y - maxf(col.x, col.z)) * 3.0, 0.0, 1.0)
	col = col.lerp(Vector3(lum, lum, lum), green * c.green_desaturation)
	# Split toning, weighted to the darks and the brights.
	var st := Vector3(c.shadow_tint.r, c.shadow_tint.g, c.shadow_tint.b)
	var ht := Vector3(c.highlight_tint.r, c.highlight_tint.g, c.highlight_tint.b)
	var ws := (1.0 - lum) * (1.0 - lum)
	var wh := lum * lum
	col *= Vector3.ONE.lerp(st, ws) * Vector3.ONE.lerp(ht, wh)
	# Keep the overall brightness where it was.
	var new_lum := col.dot(lum_w)
	if new_lum > 0.0001:
		col *= lum / new_lum
	col = col * (1.0 - c.black_lift) + Vector3.ONE * c.black_lift
	return col.clamp(Vector3.ZERO, Vector3.ONE)
