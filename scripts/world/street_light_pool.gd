class_name StreetLightPool
extends Node3D
## Lights for the map's street lamps. The map has hundreds of lamps, far more than
## real lights the renderer can afford, so a small pool of spot lights is moved
## to the lamps nearest the camera a few times a second. Every lamp's bulb glows
## through one shared emissive material, so distant streets still read as lit.
## Joins the "night_lights" group; DayNightCycle calls set_night_amount().

const CELL := 32.0
## Metres over which a pooled light dims before it moves to a nearer lamp.
const HANDOVER_FADE := 8.0
## Warm white of the lantern glass (older sodium cobra heads use StreetLampLight.SODIUM).
const LANTERN_GLOW := Color(1.0, 0.82, 0.6)

## Spot lights in the pool. Lamps past `light_distance` only show their bulb glow.
@export var pool_size := 20
@export var light_distance := 55.0
@export var light_energy := 7.0
@export var light_color := Color(1.0, 0.76, 0.5)
@export var bulb_energy := 6.0
@export var refresh_interval := 0.25

## Shared by every bulb mesh; its glow follows the night amount.
var bulb_material: StandardMaterial3D
## Chicago lantern posts: a copy of the lantern material whose glass (emission map) glows at night.
var lantern_material: StandardMaterial3D
@export var lantern_glow_energy := 5.0
var heads := PackedVector3Array()

var _grid := {}
var _lights: Array[SpotLight3D] = []
var _night := 0.0
var _timer := 0.0


func _init() -> void:
	bulb_material = StandardMaterial3D.new()
	bulb_material.albedo_color = Color(0.25, 0.22, 0.18)
	bulb_material.emission_enabled = true
	bulb_material.emission = light_color
	bulb_material.emission_energy_multiplier = 0.0
	lantern_material = (load(StreetDresser.LANTERN_MESH) as Mesh).surface_get_material(0).duplicate()
	lantern_material.emission_enabled = true
	lantern_material.emission = LANTERN_GLOW
	lantern_material.emission_energy_multiplier = 0.0


## Lamp head positions (world space, just under the bulb).
func setup(p_heads: PackedVector3Array) -> void:
	heads = p_heads
	_grid.clear()
	for i in heads.size():
		var c := Vector2i(floori(heads[i].x / CELL), floori(heads[i].z / CELL))
		var cell: PackedInt32Array = _grid.get(c, PackedInt32Array())
		cell.append(i) # packed arrays are copied, so write it back
		_grid[c] = cell


func _ready() -> void:
	add_to_group(DayNightCycle.NIGHT_GROUP)
	for i in pool_size:
		var l := SpotLight3D.new()
		l.light_color = light_color
		l.light_energy = light_energy
		l.spot_range = 15.0
		l.spot_angle = 72.0
		l.spot_attenuation = 0.8
		l.spot_angle_attenuation = 1.6
		l.shadow_enabled = false
		l.light_cull_mask = 0xFFFFF & ~StreetDresser.LANTERN_LAYER
		l.distance_fade_enabled = true
		l.distance_fade_begin = light_distance - 15.0
		l.distance_fade_length = 15.0
		l.visible = false
		add_child(l)
		l.global_basis = Basis.looking_at(Vector3.DOWN, Vector3.FORWARD)
		_lights.append(l)


func set_night_amount(amount: float) -> void:
	_night = amount
	bulb_material.emission_energy_multiplier = bulb_energy * smoothstep(0.3, 0.7, amount)
	lantern_material.emission_energy_multiplier = lantern_glow_energy * smoothstep(0.3, 0.7, amount)
	_timer = 0.0


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = refresh_interval
	# Lights fade in with the dusk instead of all snapping on at once.
	var level := smoothstep(0.3, 0.7, _night)
	var cam := get_viewport().get_camera_3d()
	if level <= 0.001 or cam == null or heads.is_empty():
		for l in _lights:
			l.visible = false
		return
	var p := cam.global_position
	# One extra lamp: the nearest one left out. Lamps close to its distance dim, so
	# a lamp handing its light over to another doesn't pop.
	var near := nearest(p, _lights.size() + 1)
	var cut := INF
	if near.size() > _lights.size():
		cut = sqrt(heads[near[_lights.size()]].distance_squared_to(p))
	for i in _lights.size():
		var l := _lights[i]
		if i < mini(near.size(), _lights.size()):
			l.global_position = heads[near[i]]
			var d := sqrt(heads[near[i]].distance_squared_to(p))
			l.light_energy = light_energy * level * clampf((cut - d) / HANDOVER_FADE, 0.0, 1.0)
			l.visible = l.light_energy > 0.01
		else:
			l.visible = false


## Indices of up to `count` lamp heads closest to `p`, within light_distance.
func nearest(p: Vector3, count: int) -> PackedInt32Array:
	var found: Array = []
	var r := ceili(light_distance / CELL)
	var c0 := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	var max_d2 := light_distance * light_distance
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			var c := c0 + Vector2i(dx, dz)
			if not _grid.has(c):
				continue
			for i in _grid[c] as PackedInt32Array:
				var d2 := heads[i].distance_squared_to(p)
				if d2 < max_d2:
					found.append(Vector2(d2, i))
	found.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var out := PackedInt32Array()
	for k in mini(count, found.size()):
		out.append(int(found[k].y))
	return out
