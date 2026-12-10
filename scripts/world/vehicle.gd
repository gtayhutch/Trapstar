class_name Vehicle
extends AnimatableBody3D
## A city vehicle that drives the street network (TrafficSystem moves it along road center
## lines; this node keeps to the right lane, smooths turns, sits on the asphalt and brakes
## for whatever is in front). Kinds:
## - "police": Chicago police SUV. Patrols streets, now and then pulls over to the curb with
##   the light bar flashing for a while, then drives on. Headlights at night.
## - "garbage": Chicago garbage truck. Works the alleys by day, stopping every few houses to
##   pick up the carts.
## - "bus": city bus on the main streets, pulling in to the curb at stops every couple of
##   hundred meters.
## - "ambulance", "fire": emergency vehicles on the main streets. Some of the time they are
##   on a call: faster, with the light bar flashing.
## The models face +Z with the origin on the ground under their middle (tools/props/build_props.gd).

signal stopped_for_pickup(pos: Vector3)

const KINDS := {
	"police": {
		"mesh": "res://assets/vehicles/police_suv/police_suv_mesh.res",
		"size": Vector3(2.0, 1.85, 5.05), "speed": 10.0, "accel": 3.0, "brake": 7.0,
		"roads": ["secondary", "tertiary", "residential", "unclassified", "unknown"],
		"head_y": 0.85,
		# light bar on the roof (from the model: bar centre ~0.35 m behind the middle)
		"bar": [Vector3(0.0, 1.88, -0.35), 0.45, [Color(1.0, 0.08, 0.05), Color(0.1, 0.25, 1.0)]],
	},
	"garbage": {
		"mesh": "res://assets/vehicles/garbage_truck/garbage_truck_mesh.res",
		"size": Vector3(2.55, 3.55, 9.0), "speed": 4.5, "accel": 1.2, "brake": 4.0,
		"roads": ["alley", "residential", "unclassified", "unknown"],
		"head_y": 1.1,
	},
	"bus": {
		"mesh": "res://assets/vehicles/bus/bus_mesh.res",
		"size": Vector3(2.6, 3.2, 11.0), "speed": 8.0, "accel": 1.1, "brake": 3.5,
		"roads": ["secondary", "tertiary"],
		"head_y": 0.8,
	},
	"ambulance": {
		"mesh": "res://assets/vehicles/ambulance/ambulance_mesh.res",
		"size": Vector3(2.4, 2.95, 7.0), "speed": 11.0, "accel": 3.0, "brake": 7.0,
		"roads": ["secondary", "tertiary", "residential", "unclassified", "unknown"],
		"head_y": 0.95,
		# lights along the top front edge of the box body
		"bar": [Vector3(0.0, 2.95, 0.9), 0.95, [Color(1.0, 0.08, 0.05), Color(1.0, 0.95, 0.85)]],
	},
	"fire": {
		"mesh": "res://assets/vehicles/fire_truck/fire_truck_mesh.res",
		"size": Vector3(2.55, 3.45, 9.8), "speed": 9.5, "accel": 2.0, "brake": 6.0,
		"roads": ["secondary", "tertiary", "residential"],
		"head_y": 1.05,
		# lights on the cab roof
		"bar": [Vector3(0.0, 3.0, 3.3), 0.8, [Color(1.0, 0.08, 0.05), Color(1.0, 0.25, 0.05)]],
	},
}
## Bus: meters between stops on the main streets, and seconds at each.
const BUS_STOP_EVERY := Vector2(170.0, 260.0)
const BUS_DWELL := Vector2(7.0, 14.0)
## Ambulance and fire truck: chance, each time they spawn, to be on a call (lights, faster).
const CALL_CHANCE := 0.5
const CALL_SPEED := 1.3
const FLASH_HZ := 2.2

@export var kind := "police"

var cfg: Dictionary
var system: TrafficSystem
## Where on the network: road index, meters along its center line, travel direction (+1/-1).
var road := -1
var dist := 0.0
var dirn := 1.0
var speed := 0.0
var cruise := 10.0
## Police: seconds left parked at the curb with lights on. Garbage: seconds left at a pickup.
## Bus: seconds left at a stop.
var stop_timer := 0.0
var lights_on := false
## Ambulance and fire truck: on a call (lights flashing, driving faster).
var responding := false
## Meters driven since spawning.
var odometer := 0.0
var _to_next_stop := 20.0
var _lane := 0.0 ## current lane offset (smoothed), meters right of the center line
var _yaw := 0.0
var _placed := false
var _flash := 0.0
var _night := 0.0
var _mesh: MeshInstance3D
var _bar: Array[OmniLight3D] = []
var _heads: Array[SpotLight3D] = []
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	add_to_group(DayNightCycle.NIGHT_GROUP) # before entering the tree, so DayNightCycle sees it


func _ready() -> void:
	cfg = KINDS[kind]
	cruise = cfg.speed
	_rng.randomize()
	sync_to_physics = false
	collision_layer = PhysicsLayers.VEHICLES
	collision_mask = 0
	_mesh = MeshInstance3D.new()
	_mesh.mesh = load(cfg.mesh)
	# Traffic keeps moving, so it stays out of the weather cover map (no dry ghosts).
	_mesh.layers = WeatherFX.NO_COVER_LAYER
	add_child(_mesh)
	var size: Vector3 = cfg.size
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size * Vector3(0.95, 0.9, 0.97)
	shape.shape = box
	shape.position.y = size.y * 0.5
	add_child(shape)
	for side: float in [-1.0, 1.0]:
		var h := SpotLight3D.new()
		h.position = Vector3(side * size.x * 0.33, float(cfg.head_y), size.z * 0.5 + 0.05)
		h.rotation = Vector3(deg_to_rad(-6.0), PI, 0.0) # spot lights shine down -Z; the front is +Z
		h.light_color = Color(1.0, 0.95, 0.85)
		h.light_energy = 6.0
		h.spot_range = 26.0
		h.spot_angle = 28.0
		h.spot_attenuation = 0.7
		h.distance_fade_enabled = true
		h.distance_fade_begin = 90.0
		h.distance_fade_length = 20.0
		h.visible = false
		add_child(h)
		_heads.append(h)
	if cfg.has("bar"):
		var bar: Array = cfg.bar
		var colors: Array = bar[2]
		for i in colors.size():
			var c: Color = colors[i]
			var o := OmniLight3D.new()
			o.light_color = c
			o.omni_range = 11.0
			o.omni_attenuation = 1.4
			# first colour on the driver's (left, -X) side, second on the right
			o.position = (bar[0] as Vector3) + Vector3(float(bar[1]) * (1.0 if i == 1 else -1.0), 0.15, 0.0)
			o.distance_fade_enabled = true
			o.distance_fade_begin = 120.0
			o.distance_fade_length = 20.0
			o.visible = false
			add_child(o)
			_bar.append(o)
			# glowing lens over that half of the bar, shown with its light
			var lens := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.5, 0.1, 0.22)
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = c.lightened(0.3)
			bm.material = m
			lens.mesh = bm
			lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			o.add_child(lens)
			lens.position = Vector3(0.0, -0.15, 0.0)


## Puts the vehicle on `p_road` at `p_dist`, heading `p_dirn`; snaps without smoothing.
func place(p_road: int, p_dist: float, p_dirn: float) -> void:
	road = p_road
	dist = p_dist
	dirn = p_dirn
	responding = (kind == "ambulance" or kind == "fire") and _rng.randf() < CALL_CHANCE
	cruise = float(cfg.speed) * (CALL_SPEED if responding else 1.0)
	speed = cruise * 0.6
	stop_timer = 0.0
	lights_on = responding
	_placed = false
	odometer = 0.0
	_to_next_stop = _rng.randf_range(BUS_STOP_EVERY.x, BUS_STOP_EVERY.y) if kind == "bus" else _rng.randf_range(15.0, 35.0)
	if system and is_inside_tree():
		_pose(0.0)  # stand at the new spot before showing, not one frame at the old one


func set_night_amount(amount: float) -> void:
	_night = amount
	for h in _heads:
		h.visible = amount > 0.4


func _physics_process(delta: float) -> void:
	if road < 0 or system == null:
		return
	_drive(delta)
	_update_lights(delta)


func _drive(delta: float) -> void:
	var want := cruise
	if stop_timer > 0.0:
		stop_timer -= delta
		want = 0.0
		if stop_timer <= 0.0:
			lights_on = responding
			match kind:
				"garbage":
					_to_next_stop = _rng.randf_range(18.0, 35.0)
				"bus":
					_to_next_stop = _rng.randf_range(BUS_STOP_EVERY.x, BUS_STOP_EVERY.y)
				_:
					_to_next_stop = 0.0
	else:
		# the speed it can still stop from in the free road ahead: v = sqrt(2 a d)
		want = minf(want, sqrt(2.0 * float(cfg.brake) * system.clear_ahead(self)))
	var rate: float = cfg.accel if want > speed else cfg.brake
	speed = move_toward(speed, want, rate * delta)
	var moved := speed * delta
	if moved > 0.0:
		odometer += moved
		system.advance(self, moved)
		if kind == "garbage" and system.road_class(road) == "alley":
			_to_next_stop -= moved
			if _to_next_stop <= 0.0:
				stop_timer = _rng.randf_range(4.0, 8.0)
				_to_next_stop = 999.0
				stopped_for_pickup.emit(global_position)
		elif kind == "bus" and system.road_class(road) != "alley":
			_to_next_stop -= moved
			if _to_next_stop <= 0.0:
				stop_timer = _rng.randf_range(BUS_DWELL.x, BUS_DWELL.y)
				_to_next_stop = 999.0
	_pose(delta)


## Lane, height and heading from where the vehicle is on its road.
func _pose(delta: float) -> void:
	var at := system.point_on(road, dist)
	var p: Vector2 = at[0]
	var d: Vector2 = at[1] * dirn
	var half := system.road_half(road)
	var want_lane := 0.0
	if system.road_class(road) != "alley":
		want_lane = half * 0.5 if half < 6.5 else half * 0.6
		if (kind == "police" or kind == "bus") and stop_timer > 0.0:
			want_lane = half - (cfg.size as Vector3).x * 0.5 - 0.3 # pulled over at the curb
	var k := 1.0 - exp(-delta * 2.5)
	_lane = want_lane if not _placed else lerpf(_lane, want_lane, k)
	var right := Vector2(-d.y, d.x)
	var c := p + right * _lane
	var target_yaw := atan2(d.x, d.y)
	if not _placed:
		_yaw = target_yaw
	else:
		_yaw = lerp_angle(_yaw, target_yaw, 1.0 - exp(-delta * maxf(speed, 1.5) * 0.6))
	var fwd := Vector3(sin(_yaw), 0.0, cos(_yaw))
	var half_len: float = (cfg.size as Vector3).z * 0.4
	var y_off := system.surface_offset(road)
	var front := c + Vector2(fwd.x, fwd.z) * half_len
	var back := c - Vector2(fwd.x, fwd.z) * half_len
	var hf := system.map.ground_height(front.x, front.y) + y_off
	var hb := system.map.ground_height(back.x, back.y) + y_off
	var pos := Vector3(c.x, (hf + hb) * 0.5, c.y)
	var slope := Vector3(fwd.x * half_len * 2.0, hf - hb, fwd.z * half_len * 2.0).normalized()
	var side := Vector3.UP.cross(slope).normalized()
	var up := slope.cross(side).normalized()
	var xf := Transform3D(Basis(side, up, slope), pos)
	if _placed:
		# turns: ease the corner instead of jumping to the new lane
		xf.origin = global_position.lerp(pos, 1.0 - exp(-delta * 8.0))
	global_transform = xf
	_placed = true


func _update_lights(delta: float) -> void:
	if _bar.is_empty():
		return
	if not lights_on:
		for o in _bar:
			o.visible = false
		return
	_flash += delta * FLASH_HZ
	var phase := fmod(_flash, 1.0)
	var red_on := phase < 0.5 and fmod(phase * 6.0, 1.0) < 0.6
	var blue_on := phase >= 0.5 and fmod(phase * 6.0, 1.0) < 0.6
	var e := 3.0 if _night > 0.4 else 6.0
	_bar[0].visible = red_on
	_bar[1].visible = blue_on
	_bar[0].light_energy = e
	_bar[1].light_energy = e


## Police: pull over and sit with the light bar on.
func pull_over(seconds: float) -> void:
	stop_timer = seconds
	lights_on = true
