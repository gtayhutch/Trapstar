class_name DayNightCycle
extends Node
## Drives the sky, sun, moon, ambient light, fog and night lights from GameClock.
##
## Drop one into a gameplay scene and point it at the scene's WorldEnvironment and
## sun. It swaps in the physically based sky shader (assets/sky/trapstar_sky.gdshader:
## atmosphere scattering, volumetric clouds, sun, moon, stars, city glow) and adds a
## moon light. Clouds follow the Weather autoload; cloud quality follows the
## "Weather quality" setting. The editor keeps showing the scene's own sky; run the scene
## to see the cycle (or turn off `use_clock` and set `preview_hour`).
##
## Night lights: anything in the "night_lights" group is told when it gets dark.
## Nodes with set_night_amount(amount: float) get the 0..1 amount; plain Light3D
## nodes are shown when the amount passes 0.5. Lit apartment windows on the
## Quaternius facades glow through their shared material.
##
## Debug builds only: F7 skips one hour, F8 cycles clock speed (x1, x20, x120).

signal night_amount_changed(amount: float)

const CONFIG_PATH := "res://data/config/day_night.tres"
const SKY_SHADER := preload("res://assets/sky/trapstar_sky.gdshader")
## 128^3 tileable cloud noise stored as a 16x8 atlas of slices (imported as an Image).
const CLOUD_NOISE_ATLAS := "res://assets/sky/cloud_noise_3d.png"
## Optional art. Drop these in and the sky uses them instead of the procedural versions.
const MOON_ALBEDO := "res://assets/sky/moon_albedo.png"
const STAR_MAP := "res://assets/sky/star_map.png"
## Cloud raymarch steps per Weather quality level (Low, Medium, High, Ultra).
const CLOUD_STEPS: Array[int] = [24, 36, 48, 64]
const CLOUD_LIGHT_STEPS: Array[int] = [3, 4, 5, 6]
const WINDOW_MATERIAL := "res://assets/quaternius/downtown/materials/MI_FakeInterior.tres"
const NIGHT_GROUP := "night_lights"
## Sun height (sine of elevation) at the ends of the config gradients.
const SUN_T_MIN := -0.342 # 20 degrees below the horizon
const SUN_T_MAX := 0.643 # 40 degrees up
## How often the sky, fog and ambient are refreshed, in real seconds. Lights move every frame.
const SKY_REFRESH := 0.2
const DEBUG_SPEEDS: Array[float] = [1.0, 20.0, 120.0]

@export var world_environment: WorldEnvironment
@export var sun: DirectionalLight3D
@export var config: DayNightConfig
## Hour shown when `use_clock` is off.
@export_range(0.0, 24.0, 0.05) var preview_hour: float = 12.0
@export var use_clock := true

var moon: DirectionalLight3D
## 0 in daylight, 1 at full night. Read this to decide if lamps are on.
var night_amount := 0.0
var sun_height := 0.0

var _sky_mat: ShaderMaterial
var _window_mat: ShaderMaterial
var _window_lit_day := 0.42
var _sky_timer := 0.0
var _cloud_offset := Vector2.ZERO
var _flash := 0.0
var _last_night := -1.0
var _night_nodes_dirty := true
var _debug_speed := 0


func _ready() -> void:
	if config == null:
		config = load(CONFIG_PATH) as DayNightConfig
	if config == null:
		push_warning("DayNightCycle: %s missing, using defaults" % CONFIG_PATH)
		config = DayNightConfig.new()
	_setup_sky()
	_setup_moon()
	var mat := load(WINDOW_MATERIAL)
	if mat is ShaderMaterial:
		_window_mat = mat
		_window_lit_day = float(_window_mat.get_shader_parameter("percentage_lit"))
	get_tree().node_added.connect(_on_node_added)
	var settings := get_node_or_null("/root/Settings")
	if settings and settings.has_signal("changed"):
		settings.changed.connect(_on_setting_changed)
	_apply_sky_quality()
	_refresh(true)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	var settings := get_node_or_null("/root/Settings")
	if settings and settings.changed.is_connected(_on_setting_changed):
		settings.changed.disconnect(_on_setting_changed)
	# The window material is shared by every facade; leave it as we found it.
	if _window_mat:
		_window_mat.set_shader_parameter("night_glow", 0.0)
		_window_mat.set_shader_parameter("percentage_lit", _window_lit_day)


func _process(delta: float) -> void:
	var weather := get_node_or_null("/root/Weather")
	var storm: float = weather.storm if weather else 0.0
	_cloud_offset += config.cloud_drift * delta * (1.0 + 2.5 * storm)
	_sky_timer -= delta
	_refresh(_sky_timer <= 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F7:
				GameClock.advance_minutes(60)
				print("DayNight: skipped to ", GameClock.get_time_string())
			KEY_F8:
				_debug_speed = (_debug_speed + 1) % DEBUG_SPEEDS.size()
				GameClock.time_scale = DEBUG_SPEEDS[_debug_speed]
				print("DayNight: clock speed x", DEBUG_SPEEDS[_debug_speed])


## Hour of the day (0..24) the cycle is showing right now.
func current_hour() -> float:
	if use_clock:
		return GameClock.get_day_fraction() * 24.0
	return preview_hour


## Unit vector toward the sun for a clock hour. +X east, -Z north, so the noon sun sits south.
func sun_direction(hour: float) -> Vector3:
	return _arc_direction(_sun_angle(hour))


## Lightning inside the clouds (WeatherFX calls this while a flash is on). `amount` 0..1.
func set_lightning(amount: float) -> void:
	if absf(amount - _flash) < 0.01 and (amount > 0.0 or _flash == 0.0):
		return
	_flash = amount
	if _sky_mat:
		_sky_mat.set_shader_parameter("lightning_flash", amount)


## 0 new moon, 0.5 full moon.
func moon_phase() -> float:
	return fposmod(config.moon_phase_day_1 + float(GameClock.day - 1) / config.moon_cycle_days, 1.0)


func _sun_angle(hour: float) -> float:
	var rise := config.sunrise_hour
	var sets := config.sunset_hour
	var day_len := sets - rise
	if hour >= rise and hour <= sets:
		return (hour - rise) / day_len * PI
	var since_set := fposmod(hour - sets, 24.0)
	return PI + since_set / (24.0 - day_len) * PI


func _arc_direction(angle: float) -> Vector3:
	var e := deg_to_rad(config.noon_elevation_deg)
	return Vector3(cos(angle), sin(angle) * sin(e), sin(angle) * cos(e)).normalized()


func _refresh(full: bool) -> void:
	if config == null:
		return
	var hour := current_hour()
	var angle := _sun_angle(hour)
	var sun_dir := _arc_direction(angle)
	# The moon trails the sun by its phase: full moon rises as the sun sets.
	var phase := moon_phase()
	var moon_dir := _arc_direction(angle - phase * TAU)
	var moon_lit := 0.5 * (1.0 - cos(phase * TAU))
	sun_height = sun_dir.y
	var t := clampf(inverse_lerp(SUN_T_MIN, SUN_T_MAX, sun_height), 0.0, 1.0)
	# Weather (the Weather autoload): clouds dim the sun and moon and grey the sky.
	var weather := get_node_or_null("/root/Weather")
	var oc: float = weather.overcast if weather else 0.0
	var falling: float = maxf(weather.rain, weather.snowfall) if weather else 0.0

	# Rain clouds are thick: in a downpour the sun is gone, with no hard shadows and no
	# glare off the wet street.
	var sun_e := config.sun_energy_max * smoothstep(-0.03, 0.22, sun_height) \
		* maxf(0.0, 1.0 - 0.82 * oc - 0.16 * falling)
	if sun:
		_aim(sun, sun_dir)
		sun.light_color = _sample(config.sun_light, t, Color(1, 0.95, 0.88))
		sun.light_energy = sun_e
		sun.visible = sun_e > 0.001
	var moon_e := config.moon_energy_max * moon_lit * smoothstep(-0.02, 0.2, moon_dir.y) * (1.0 - smoothstep(-0.1, 0.05, sun_height)) * (1.0 - 0.9 * oc)
	if moon:
		_aim(moon, moon_dir)
		moon.light_energy = moon_e
		moon.visible = moon_e > 0.002
	# One shadowed directional light at a time keeps the shadow cost flat.
	# Shadows stay off when the player turned them off in Settings.
	if sun and moon:
		var settings := get_node_or_null("/root/Settings")
		var allowed: bool = settings == null or settings.shadows_enabled()
		var sun_casts := sun_e >= moon_e
		sun.shadow_enabled = sun_casts and allowed
		moon.shadow_enabled = not sun_casts and allowed
		moon.directional_shadow_max_distance = sun.directional_shadow_max_distance
		moon.shadow_contact_shadows_allow = sun.shadow_contact_shadows_allow

	var night := 1.0 - smoothstep(config.lights_on_height - 0.06, config.lights_on_height + 0.04, sun_height)
	night_amount = night
	if absf(night - _last_night) > 0.01 or _night_nodes_dirty:
		_last_night = night
		_night_nodes_dirty = false
		_apply_night(night)

	if not full:
		return
	_sky_timer = SKY_REFRESH
	var env := world_environment.environment if world_environment else null
	if env:
		var amb_e := lerpf(config.ambient_energy_night, config.ambient_energy_day, t)
		# Overcast daylight is flat and grey: a little more ambient makes up for the sun.
		amb_e *= 1.0 + 0.35 * oc * t
		var amb := _sample(config.ambient, t, Color(0.6, 0.62, 0.66))
		env.ambient_light_color = amb.lerp(_grey(amb, 1.0), oc * 0.6)
		env.ambient_light_energy = amb_e
		var fog := _sample(config.fog, t, Color(0.62, 0.64, 0.66))
		env.fog_light_color = fog.lerp(_grey(fog, 0.9), oc * 0.7)
		var snowing: float = weather.snowfall if weather else 0.0
		# The sky has its own haze; only a touch of fog on it so the horizon matches the
		# fogged buildings (less under cloud, where it would flatten the deck).
		env.fog_sky_affect = 0.06 * (1.0 - 0.7 * oc)
		env.fog_density = lerpf(config.fog_density_night, config.fog_density_day, t) \
			+ oc * 0.0008 + falling * 0.0022 + snowing * 0.0035
	if _sky_mat:
		var storm: float = weather.storm if weather else 0.0
		_sky_mat.set_shader_parameter("sun_dir", sun_dir)
		_sky_mat.set_shader_parameter("moon_dir", moon_dir)
		_sky_mat.set_shader_parameter("moon_phase_lit", moon_lit)
		_sky_mat.set_shader_parameter("exposure", config.sky_exposure)
		_sky_mat.set_shader_parameter("sun_intensity", config.sky_sun_intensity)
		_sky_mat.set_shader_parameter("haze", config.sky_haze + oc * 0.8 + falling * 2.0)
		_sky_mat.set_shader_parameter("city_glow", config.city_glow * (1.0 - smoothstep(-0.25, -0.06, sun_height)) * (1.0 + 0.3 * oc))
		var stars := config.star_intensity_max * (1.0 - smoothstep(-0.2, -0.04, sun_height))
		_sky_mat.set_shader_parameter("star_intensity", stars * (1.0 - smoothstep(0.3, 0.8, oc)))
		_sky_mat.set_shader_parameter("star_rotation", hour / 24.0 * TAU)
		# Fair weather: broken cumulus 1.5-3.4 km. Overcast: a low, flat deck. Storm: tall,
		# dark cumulonimbus. All smooth, because Weather blends its values over time.
		_sky_mat.set_shader_parameter("cloud_coverage", lerpf(config.cloud_coverage, 0.9, smoothstep(0.0, 0.85, oc)) + 0.05 * storm)
		var base := lerpf(config.cloud_base_km, 0.75, oc) - 0.15 * storm
		_sky_mat.set_shader_parameter("cloud_base_km", base)
		_sky_mat.set_shader_parameter("cloud_top_km", base + lerpf(config.cloud_thickness_km, 1.6, oc) + 3.2 * storm)
		_sky_mat.set_shader_parameter("cloud_stratus", smoothstep(0.45, 0.95, oc) * (1.0 - 0.7 * storm))
		_sky_mat.set_shader_parameter("cloud_darkness", clampf(maxf(falling * 0.6, storm), 0.0, 1.0))
		_sky_mat.set_shader_parameter("cloud_density", 1.0 + 0.5 * oc + 0.8 * storm)
		_sky_mat.set_shader_parameter("sky_shade", 1.0 - 0.7 * smoothstep(0.3, 1.0, oc) - 0.2 * storm)
		_sky_mat.set_shader_parameter("cirrus_coverage", config.cirrus_coverage * (1.0 - oc))
		_sky_mat.set_shader_parameter("cloud_offset", _cloud_offset)
		_sky_mat.set_shader_parameter("zenith_color", _zenith_color())

const SkyZenith := preload("res://scripts/world/sky_zenith.gd")


## The sky's clear colour straight up, from the values just handed to the sky shader.
func _zenith_color() -> Color:
	return SkyZenith.color(SkyZenith.params_of(_sky_mat))


func _apply_night(night: float) -> void:
	if _window_mat:
		_window_mat.set_shader_parameter("night_glow", config.window_glow_night * night)
		_window_mat.set_shader_parameter("percentage_lit", lerpf(_window_lit_day, config.windows_lit_night, night))
	for n in get_tree().get_nodes_in_group(NIGHT_GROUP):
		if n.has_method("set_night_amount"):
			n.set_night_amount(night)
		elif n is Light3D:
			(n as Light3D).visible = night > 0.5
	night_amount_changed.emit(night)


func _on_node_added(n: Node) -> void:
	if n.is_in_group(NIGHT_GROUP):
		_night_nodes_dirty = true


func _setup_sky() -> void:
	if world_environment == null:
		return
	var env := world_environment.environment
	if env == null:
		env = Environment.new()
		world_environment.environment = env
	else:
		env = env.duplicate()
		world_environment.environment = env
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = SKY_SHADER
	_sky_mat.set_shader_parameter("cloud_map", _make_cloud_noise())
	_sky_mat.set_shader_parameter("cloud_noise_3d", _load_cloud_noise_3d())
	if ResourceLoader.exists(MOON_ALBEDO):
		_sky_mat.set_shader_parameter("moon_albedo", load(MOON_ALBEDO))
		_sky_mat.set_shader_parameter("has_moon_albedo", true)
	if ResourceLoader.exists(STAR_MAP):
		_sky_mat.set_shader_parameter("star_map", load(STAR_MAP))
		_sky_mat.set_shader_parameter("has_star_map", true)
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_enabled = true
	# The sky has its own haze now; only a touch of fog on it keeps the horizon
	# matching the fogged buildings.
	env.fog_sky_affect = 0.06


## Builds the 3D cloud noise from its atlas (128 slices of 128x128, 16 per row).
## Made by tools: gen_cloud_noise.py (Perlin-Worley in R, Worley fBm in G, B, A).
static var _cloud_noise: ImageTexture3D


## The 3D cloud noise, built once from its atlas and kept for later loads.
static func _load_cloud_noise_3d() -> ImageTexture3D:
	if _cloud_noise == null:
		_cloud_noise = _build_cloud_noise_3d()
	return _cloud_noise


static func _build_cloud_noise_3d() -> ImageTexture3D:
	var atlas: Image = null
	if ResourceLoader.exists(CLOUD_NOISE_ATLAS):
		atlas = load(CLOUD_NOISE_ATLAS) as Image
	if atlas == null:
		push_warning("DayNightCycle: %s missing, clouds disabled" % CLOUD_NOISE_ATLAS)
		atlas = Image.create(16 * 4, 8 * 4, false, Image.FORMAT_RGBA8)
	if atlas.is_compressed():
		atlas.decompress()
	atlas.convert(Image.FORMAT_RGBA8)
	var n := atlas.get_width() / 16
	var slices: Array[Image] = []
	for z in n:
		slices.append(atlas.get_region(Rect2i((z % 16) * n, (z / 16) * n, n, n)))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGBA8, n, n, n, false, slices)
	return tex


func _on_setting_changed(section: String, key: String, _value: Variant) -> void:
	if section == "graphics" and (key == "weather" or key == "preset"):
		_apply_sky_quality()


func _apply_sky_quality() -> void:
	if _sky_mat == null:
		return
	var q := 2
	var settings := get_node_or_null("/root/Settings")
	if settings:
		q = clampi(int(settings.get_value("graphics", "weather")), 0, 3)
	_sky_mat.set_shader_parameter("cloud_steps", CLOUD_STEPS[q])
	_sky_mat.set_shader_parameter("cloud_light_steps", CLOUD_LIGHT_STEPS[q])


func _make_cloud_noise() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 5
	noise.seed = 1906
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.normalize = true
	tex.noise = noise
	return tex


func _setup_moon() -> void:
	moon = get_node_or_null("Moon") as DirectionalLight3D
	if moon == null:
		moon = DirectionalLight3D.new()
		moon.name = "Moon"
		add_child(moon)  # a plain child, so Settings' light pass reaches it too
	moon.light_color = config.moon_light_color
	moon.shadow_enabled = false
	moon.light_angular_distance = 0.5
	if sun:
		moon.directional_shadow_max_distance = sun.directional_shadow_max_distance
		moon.shadow_contact_shadows_allow = sun.shadow_contact_shadows_allow
		moon.directional_shadow_mode = sun.directional_shadow_mode
	moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	if sun:
		sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY


## Points a directional light so it shines away from `toward` (the light comes from there).
static func _aim(light: DirectionalLight3D, toward: Vector3) -> void:
	var fwd := -toward
	var up := Vector3.UP if absf(fwd.y) < 0.99 else Vector3.FORWARD
	light.global_basis = Basis.looking_at(fwd, up)


## The colour's brightness as a neutral, slightly cool grey, scaled by `k`.
static func _grey(c: Color, k: float) -> Color:
	var l := c.get_luminance() * k
	return Color(l * 0.97, l * 0.99, l * 1.03, c.a)


static func _sample(g: Gradient, t: float, fallback: Color) -> Color:
	return g.sample(t) if g else fallback
