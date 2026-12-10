class_name WeatherFX
extends Node3D
## Draws the Weather autoload's state in a gameplay scene: falling rain and
## snow around the camera, rain splashes, lightning, rain/wind/thunder sound,
## and the cover map that keeps the ground under roofs, awnings and the
## elevated track dry and free of snow.
##
## Also gives StandardMaterial3D props the shared weather layer as they enter
## the scene (WeatherMaterials). Facades, streets, the map ground and trees
## have it built into their shaders already.
##
## Quality follows Settings "graphics/weather" (Low/Medium/High/Ultra).
## Put one next to DayNightCycle; it finds the camera itself.

const FALL_SHADER := preload("res://assets/shaders/weather/falling_particles.gdshader")
const RAIN_DRAW := preload("res://assets/shaders/weather/rain_drop.gdshader")
const SNOW_DRAW := preload("res://assets/shaders/weather/snow_flake.gdshader")
const SPLASH_SHADER := preload("res://assets/shaders/weather/splash_particles.gdshader")
const SPLASH_DRAW := preload("res://assets/shaders/weather/splash_draw.gdshader")
const COVER_SHADER := preload("res://assets/shaders/weather/cover_depth.gdshader")
const RAIN_LOOP := "res://assets/audio/weather/rain_loop.ogg"
const WIND_LOOP := "res://assets/audio/weather/wind_loop.ogg"
const THUNDER := ["res://assets/audio/weather/thunder_1.ogg", "res://assets/audio/weather/thunder_2.ogg"]
const BUS := &"Weather"
## Rain loop level at full rain. The recording is mastered to about -23 LUFS, so this
## puts heavy rain near -25 LUFS before the Effects slider: a bed under the city, not over it.
const RAIN_MAX_DB := -2.0
## Below 1 so a drizzle is still audible; the loop's length in seconds sets the random start.
const RAIN_CURVE := 0.6
const RAIN_LOOP_LEN := 150.0

## Per quality level (Low, Medium, High, Ultra).
const RAIN_AMOUNT: Array[int] = [2000, 3500, 6000, 9000]
## A dense layer of fine streaks close to the eye, which is where rain reads as rain.
const RAIN_NEAR_AMOUNT: Array[int] = [500, 1100, 1800, 2800]
const SNOW_AMOUNT: Array[int] = [1500, 2800, 5000, 7500]
const SPLASH_AMOUNT: Array[int] = [0, 250, 500, 900]
const COVER_RES: Array[int] = [256, 512, 512, 1024]
const COVER_INTERVAL: Array[float] = [5.0, 3.0, 2.0, 1.0]
## Cover map: metres across, and how far the camera rides above the player.
const COVER_SIZE := 128.0
const COVER_CAM_UP := 150.0
const COVER_HALF_RANGE := 60.0
## Visual layer for things the cover map ignores (people). The cover camera skips it.
const NO_COVER_LAYER := 1 << 1
## The cover quad's own render layer: the cover camera sees it, game cameras don't.
const COVER_QUAD_LAYER := 1 << 19

## Leave the props' materials alone (for comparison shots).
@export var patch_materials := true

var quality := 2

var _rain: GPUParticles3D
var _snow: GPUParticles3D
var _splash: GPUParticles3D
var _rain_mat: ShaderMaterial
var _rain_draw: ShaderMaterial
var _rain_near: GPUParticles3D
var _rain_near_mat: ShaderMaterial
var _rain_near_draw: ShaderMaterial
var _snow_mat: ShaderMaterial
var _cover_vp: SubViewport
var _cover_cam: Camera3D
var _cover_quad: MeshInstance3D
var _cover_quad_mat: ShaderMaterial
var _cover_timer := 0.0
var _cover_center := Vector3(INF, 0, 0)
var _cover_valid := false
var _cover_updating := false
var _rain_audio: AudioStreamPlayer
var _wind_audio: AudioStreamPlayer
var _thunder_audio: AudioStreamPlayer
var _lowpass: AudioEffectLowPassFilter
var _indoor := 0.0
var _indoor_timer := 0.0
var _flash_light: DirectionalLight3D
var _flash := 0.0
var _flash_timer := 0.0
var _thunder_queue: Array = []
var _thunder_streams: Array[AudioStream] = []
var _day_night: Node
var _world_env: WorldEnvironment
var _pending: Array = []


func _ready() -> void:
	_day_night = _find_day_night()
	_world_env = _find_world_env()
	_setup_particles()
	_setup_cover()
	_setup_audio()
	_setup_flash()
	var settings := get_node_or_null("/root/Settings")
	if settings:
		settings.changed.connect(_on_setting_changed)
		quality = clampi(int(settings.get_value("graphics", "weather")), 0, 3)
	_apply_quality()
	if patch_materials:
		get_tree().node_added.connect(_on_node_added)
		_patch_all.call_deferred()


## One pass over the whole level once it's built. Meshes queued by node_added before now
## are covered by it, so the queue is dropped rather than patched a second time.
func _patch_all() -> void:
	_pending.clear()
	WeatherMaterials.patch_tree(get_tree().current_scene if get_tree().current_scene else owner)


func _exit_tree() -> void:
	# Turn the cover map off and drop the reference to this node's viewport texture, so
	# nothing samples a freed texture after the level is gone.
	RenderingServer.global_shader_parameter_set(&"weather_cover_rect", Vector4.ZERO)
	RenderingServer.global_shader_parameter_set(&"weather_cover_map", null)
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	# The converted materials belong to this level's meshes: let them go with it.
	WeatherMaterials.clear_cache()
	var settings := get_node_or_null("/root/Settings")
	if settings and settings.changed.is_connected(_on_setting_changed):
		settings.changed.disconnect(_on_setting_changed)


func _physics_process(delta: float) -> void:
	# Ray queries belong in the physics step.
	var cam := get_viewport().get_camera_3d()
	if cam:
		_update_indoor(delta, cam)


func _process(delta: float) -> void:
	_patch_pending()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var w := get_node_or_null("/root/Weather")
	if w == null:
		return
	var eye := cam.global_position
	global_position = eye
	_update_light()
	_update_particles(w)
	_update_cover(delta, eye, w, cam)
	_update_audio(delta, w)
	_update_lightning(delta, w)


# --- Particles ---

func _setup_particles() -> void:
	_rain_mat = _fall_material(Vector3(1.0, -11.0, 0.4), 0.0, 16.0)
	_rain_draw = ShaderMaterial.new()
	_rain_draw.shader = RAIN_DRAW
	_rain_draw.set_shader_parameter("opacity", 0.32)
	_rain = _make_particles("Rain", _rain_mat, _quad(Vector2(1, 1)), _rain_draw, 1.6)
	_rain_near_mat = _fall_material(Vector3(1.0, -11.0, 0.4), 0.0, 5.0)
	_rain_near_mat.set_shader_parameter("top", 4.0)
	_rain_near_mat.set_shader_parameter("bottom", -2.5)
	_rain_near_draw = ShaderMaterial.new()
	_rain_near_draw.shader = RAIN_DRAW
	_rain_near_draw.set_shader_parameter("width", 0.0045)
	_rain_near_draw.set_shader_parameter("streak", 0.42)
	_rain_near_draw.set_shader_parameter("opacity", 0.2)
	_rain_near_draw.set_shader_parameter("fade_far", 8.0)
	_rain_near = _make_particles("RainNear", _rain_near_mat, _quad(Vector2(1, 1)), _rain_near_draw, 0.6)

	_snow_mat = _fall_material(Vector3(0.4, -1.1, 0.2), 0.45, 14.0)
	var snow_draw := ShaderMaterial.new()
	snow_draw.shader = SNOW_DRAW
	_snow = _make_particles("Snow", _snow_mat, _quad(Vector2(1, 1)), snow_draw, 9.0)

	var splash_mat := ShaderMaterial.new()
	splash_mat.shader = SPLASH_SHADER
	var ring := ShaderMaterial.new()
	ring.shader = SPLASH_DRAW
	ring.set_shader_parameter("mode", 0)
	ring.set_shader_parameter("opacity", 0.32)
	_splash = _make_particles("Splashes", splash_mat, _quad(Vector2(1, 1)), ring, 0.35)
	var spray := ShaderMaterial.new()
	spray.shader = SPLASH_DRAW
	spray.set_shader_parameter("mode", 1)
	spray.set_shader_parameter("opacity", 0.2)
	var spray_mesh := _quad(Vector2(1, 1))
	spray_mesh.material = spray
	_splash.draw_passes = 2
	_splash.draw_pass_2 = spray_mesh


func _fall_material(vel: Vector3, sway: float, half: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FALL_SHADER
	m.set_shader_parameter("fall_velocity", vel)
	m.set_shader_parameter("sway", sway)
	m.set_shader_parameter("half_size", half)
	return m


func _quad(size: Vector2) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = size
	return q


func _make_particles(n: String, process: ShaderMaterial, mesh: Mesh, draw: Material, life: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = n
	p.process_material = process
	(mesh as PrimitiveMesh).material = draw
	p.draw_pass_1 = mesh
	p.lifetime = life
	p.preprocess = life
	p.randomness = 0.5
	p.local_coords = false
	p.fixed_fps = 0
	p.interpolate = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	p.layers = NO_COVER_LAYER
	p.emitting = false
	p.add_to_group(WeatherMaterials.SKIP_GROUP)
	add_child(p)
	return p


func _update_particles(w: Node) -> void:
	var wind: Vector2 = w.wind * (1.0 + w.storm * 2.0)
	var rain_v := Vector3(wind.x, -11.0, wind.y)
	_rain_mat.set_shader_parameter("fall_velocity", rain_v)
	_rain_draw.set_shader_parameter("fall_dir", rain_v.normalized())
	_rain_near_mat.set_shader_parameter("fall_velocity", rain_v)
	_rain_near_draw.set_shader_parameter("fall_dir", rain_v.normalized())
	_snow_mat.set_shader_parameter("fall_velocity", Vector3(wind.x * 0.5, -1.1, wind.y * 0.5))
	_set_fall(_rain, w.rain)
	_set_fall(_rain_near, w.rain)
	_set_fall(_snow, w.snowfall)
	_set_fall(_splash, w.rain if quality > 0 else 0.0)


func _set_fall(p: GPUParticles3D, amount: float) -> void:
	var on := amount > 0.01 and p.amount > 0
	if on != p.emitting:
		p.emitting = on
	p.amount_ratio = clampf(amount, 0.0, 1.0)


# --- Cover map ---

func _setup_cover() -> void:
	_cover_vp = SubViewport.new()
	_cover_vp.name = "CoverMap"
	_cover_vp.use_hdr_2d = true
	_cover_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_cover_vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	_cover_vp.positional_shadow_atlas_size = 0
	_cover_vp.msaa_3d = Viewport.MSAA_DISABLED
	_cover_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_cover_vp.use_taa = false
	_cover_vp.audio_listener_enable_3d = false
	add_child(_cover_vp)
	_cover_cam = Camera3D.new()
	_cover_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cover_cam.size = COVER_SIZE
	_cover_cam.near = 1.0
	_cover_cam.far = COVER_CAM_UP + COVER_HALF_RANGE + 20.0
	_cover_cam.cull_mask = (0xFFFFF & ~NO_COVER_LAYER) | COVER_QUAD_LAYER
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_cover_cam.environment = env
	_cover_vp.add_child(_cover_cam)
	_cover_quad_mat = ShaderMaterial.new()
	_cover_quad_mat.shader = COVER_SHADER
	_cover_quad = MeshInstance3D.new()
	_cover_quad.mesh = _quad(Vector2(1, 1))
	_cover_quad.material_override = _cover_quad_mat
	_cover_quad.extra_cull_margin = 16384.0
	_cover_quad.layers = COVER_QUAD_LAYER
	_cover_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cover_quad.position = Vector3(0, 0, -2)
	_cover_quad.visible = false
	_cover_quad.add_to_group(WeatherMaterials.SKIP_GROUP)
	_cover_cam.add_child(_cover_quad)
	# Looking straight down with north (-Z) at the top of the image, so the map's
	# uv is ((x, z) - min corner) / size.
	_cover_cam.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))


## Renders the cover map around `eye` when the player has moved or it is stale.
func _update_cover(delta: float, eye: Vector3, w: Node, view_cam: Camera3D) -> void:
	var active: bool = w.wetness + w.snow_cover + w.rain + w.snowfall > 0.001
	if not active or _cover_updating:
		return
	_cover_timer -= delta
	var texel := COVER_SIZE / float(_cover_vp.size.x)
	var moved := Vector2(eye.x - _cover_center.x, eye.z - _cover_center.z).length() > COVER_SIZE * 0.15
	if not moved and _cover_timer > 0.0:
		return
	_cover_timer = COVER_INTERVAL[quality]
	var c := Vector3(snappedf(eye.x, texel), eye.y, snappedf(eye.z, texel))
	_cover_center = c
	var cam_y := c.y + COVER_CAM_UP
	var base_y := c.y - COVER_HALF_RANGE
	var range_y := COVER_HALF_RANGE * 2.0
	_cover_cam.global_transform = Transform3D(_cover_cam.basis, Vector3(c.x, cam_y, c.z))
	_cover_quad_mat.set_shader_parameter("cam_y", cam_y)
	_cover_quad_mat.set_shader_parameter("base_y", base_y)
	_cover_quad_mat.set_shader_parameter("range_y", range_y)
	# Keep the full-screen cover quad out of the game camera's pass.
	view_cam.cull_mask &= ~COVER_QUAD_LAYER
	_cover_quad.visible = true
	_cover_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	# The cover viewport draws before the game view in this same frame, so the new map
	# and its new placement go live together (no one-frame wet/dry flash).
	var half := COVER_SIZE * 0.5
	RenderingServer.global_shader_parameter_set(&"weather_cover_map", _cover_vp.get_texture())
	RenderingServer.global_shader_parameter_set(&"weather_cover_rect", Vector4(c.x - half, c.z - half, COVER_SIZE, 1.0))
	RenderingServer.global_shader_parameter_set(&"weather_cover_range", Vector4(base_y, range_y, 0, 0))
	_cover_updating = true
	await RenderingServer.frame_post_draw
	_cover_updating = false
	if not is_instance_valid(_cover_quad):
		return
	_cover_quad.visible = false
	_cover_valid = true


# --- Light for particles ---

## Rain and snow are unshaded, so they get tinted by the scene's light level.
func _update_light() -> void:
	var col := Color(0.55, 0.57, 0.6)
	var env := _world_env.environment if _world_env else null
	if env:
		col = env.ambient_light_color * env.ambient_light_energy * 0.55
	if _day_night and _day_night.get("sun"):
		var sun: DirectionalLight3D = _day_night.sun
		if sun.visible:
			col += sun.light_color * sun.light_energy * 0.3
	col += Color(0.9, 0.92, 1.0) * _flash * 0.8
	col.r = clampf(col.r, 0.06, 1.0)
	col.g = clampf(col.g, 0.06, 1.0)
	col.b = clampf(col.b, 0.07, 1.0)
	col.a = 1.0
	RenderingServer.global_shader_parameter_set(&"weather_light", col)


# --- Audio ---

func _setup_audio() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, BUS)
		AudioServer.set_bus_send(idx, &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master")
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(idx, _lowpass)
	else:
		var idx := AudioServer.get_bus_index(BUS)
		if AudioServer.get_bus_effect_count(idx) > 0:
			_lowpass = AudioServer.get_bus_effect(idx, 0) as AudioEffectLowPassFilter
	_rain_audio = _loop_player("RainAudio", RAIN_LOOP)
	_wind_audio = _loop_player("WindAudio", WIND_LOOP)
	_thunder_audio = AudioStreamPlayer.new()
	_thunder_audio.name = "ThunderAudio"
	_thunder_audio.bus = BUS
	add_child(_thunder_audio)
	# Load the claps up front, not mid-storm on the main thread.
	for path in THUNDER:
		if ResourceLoader.exists(path):
			_thunder_streams.append(load(path))


func _loop_player(n: String, path: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = n
	p.bus = BUS
	if ResourceLoader.exists(path):
		var s: AudioStream = load(path)
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		p.stream = s
	p.volume_db = -80.0
	add_child(p)
	return p


## Indoors (something solid overhead) muffles the weather.
func _update_indoor(delta: float, cam: Camera3D) -> void:
	_indoor_timer -= delta
	if _indoor_timer > 0.0:
		return
	_indoor_timer = 0.25
	var space := cam.get_world_3d().direct_space_state
	var from := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.3, from + Vector3.UP * 40.0)
	q.collision_mask = PhysicsLayers.WORLD
	var player := cam.get_parent()
	while player and not (player is CollisionObject3D):
		player = player.get_parent()
	if player:
		q.exclude = [(player as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	_indoor = 1.0 if not hit.is_empty() and float(hit.position.y - from.y) < 25.0 else 0.0


func _update_audio(delta: float, w: Node) -> void:
	var muffle := _indoor
	if _lowpass:
		var target := lerpf(20000.0, 900.0, muffle)
		_lowpass.cutoff_hz = lerpf(_lowpass.cutoff_hz, target, 1.0 - exp(-delta * 4.0))
	var rain_lin: float = pow(clampf(w.rain, 0.0, 1.0), RAIN_CURVE) * db_to_linear(RAIN_MAX_DB) * lerpf(1.0, 0.55, muffle)
	# A real recording: keep it at its own pitch, it only sounds fake when shifted.
	_set_loop(_rain_audio, rain_lin, 1.0, RAIN_LOOP_LEN)
	var wind_lin: float = clampf(w.storm * 0.7 + w.snowfall * 0.45 + w.overcast * 0.08, 0.0, 1.0) * lerpf(1.0, 0.4, muffle)
	_set_loop(_wind_audio, wind_lin, 1.0)


func _set_loop(p: AudioStreamPlayer, lin: float, pitch: float, start_range: float = 4.0) -> void:
	if p.stream == null:
		return
	if lin > 0.01:
		p.volume_db = linear_to_db(lin)
		p.pitch_scale = pitch
		if not p.playing:
			p.play(randf() * start_range)
	elif p.playing:
		p.stop()


# --- Lightning ---

func _setup_flash() -> void:
	_flash_light = DirectionalLight3D.new()
	_flash_light.name = "Lightning"
	_flash_light.light_color = Color(0.85, 0.88, 1.0)
	_flash_light.shadow_enabled = false
	_flash_light.light_energy = 0.0
	_flash_light.visible = false
	_flash_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(_flash_light)


func _update_lightning(delta: float, w: Node) -> void:
	var clock := get_node_or_null("/root/GameClock")
	var paused: bool = clock != null and (clock.paused or clock.time_scale <= 0.0)
	if w.storm > 0.6 and not paused:
		var cfg: WeatherConfig = w.config
		var rate := cfg.lightning_per_minute if cfg else 0.3
		# One game minute is one real second at time scale 1.
		var minutes: float = delta * (clock.time_scale if clock else 1.0)
		if randf() < rate * minutes:
			strike()
	if _flash_timer > 0.0:
		_flash_timer -= delta
		# Two or three flickers, then a fade.
		var t := _flash_timer
		_flash = (0.6 + 0.4 * sin(t * 70.0)) * clampf(t / 0.35, 0.0, 1.0)
	else:
		_flash = move_toward(_flash, 0.0, delta * 6.0)
	_flash_light.light_energy = _flash * 2.2
	if _day_night and _day_night.has_method("set_lightning"):
		_day_night.set_lightning(_flash if _flash > 0.01 else 0.0)
	_flash_light.visible = _flash > 0.01
	for i in range(_thunder_queue.size() - 1, -1, -1):
		_thunder_queue[i][0] -= delta
		if _thunder_queue[i][0] <= 0.0:
			_play_thunder(_thunder_queue[i][1])
			_thunder_queue.remove_at(i)


## A lightning flash, with thunder a moment later (sooner and louder when close).
func strike() -> void:
	var dist := randf_range(0.2, 1.0)
	_flash_timer = lerpf(0.45, 0.25, dist)
	var a := randf() * TAU
	_flash_light.global_basis = Basis.looking_at(Vector3(cos(a) * 0.4, -1.0, sin(a) * 0.4).normalized())
	_thunder_queue.append([dist * 3.5 + 0.3, 1.0 - dist * 0.6])


func _play_thunder(loudness: float) -> void:
	if _thunder_streams.is_empty():
		return
	_thunder_audio.stream = _thunder_streams[randi() % _thunder_streams.size()]
	_thunder_audio.volume_db = linear_to_db(clampf(loudness, 0.05, 1.0) * lerpf(1.0, 0.6, _indoor))
	_thunder_audio.pitch_scale = randf_range(0.85, 1.1)
	_thunder_audio.play()


# --- Settings ---

func _on_setting_changed(section: String, key: String, _value: Variant) -> void:
	if section == "graphics" and (key == "weather" or key == "preset"):
		var settings := get_node_or_null("/root/Settings")
		quality = clampi(int(settings.get_value("graphics", "weather")), 0, 3)
		_apply_quality()


func _apply_quality() -> void:
	_rain.amount = RAIN_AMOUNT[quality]
	_rain_near.amount = RAIN_NEAR_AMOUNT[quality]
	_snow.amount = SNOW_AMOUNT[quality]
	_splash.amount = maxi(SPLASH_AMOUNT[quality], 1)
	_splash.visible = SPLASH_AMOUNT[quality] > 0
	_cover_vp.size = Vector2i(COVER_RES[quality], COVER_RES[quality])
	_cover_timer = 0.0
	RenderingServer.global_shader_parameter_set(&"weather_detail", 1.0 if quality >= 2 else 0.0)


# --- Material patching ---

func _on_node_added(n: Node) -> void:
	if n is GeometryInstance3D:
		_pending.append(n)


## Patches meshes added since last frame (their materials are set by then).
func _patch_pending() -> void:
	if _pending.is_empty():
		return
	var list := _pending
	_pending = []
	for n in list:
		if is_instance_valid(n) and n.is_inside_tree():
			WeatherMaterials.patch_node(n)


func _find_day_night() -> Node:
	var scene := get_tree().current_scene if get_tree().current_scene else get_parent()
	if scene == null:
		return null
	for n in scene.find_children("*", "Node", true, false):
		if n.has_method("moon_phase"):
			return n
	return null


func _find_world_env() -> WorldEnvironment:
	if _day_night and _day_night.get("world_environment"):
		return _day_night.world_environment
	var scene := get_tree().current_scene if get_tree().current_scene else get_parent()
	var found := scene.find_children("*", "WorldEnvironment", true, false) if scene else []
	return found[0] if found.size() > 0 else null
