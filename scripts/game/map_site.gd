class_name MapSite
extends Node3D
## A gameplay place set into the city map: the plug's alley, the corner store,
## the hideout garage, the selling corner. Drop one into a scene next to the map.
##
## - With a clear_size, the map drops any real building whose footprint overlaps
##   that rectangle, so the site can stand where it was (see MapBuilder).
## - With snap_to_ground, the site sits on the terrain (highest point under its
##   footprint, so nothing floats).
## - floor_markers are moved onto whatever floor is under them once physics is
##   up (sidewalk slabs, alley paving). Use it for spots NPCs walk to.

## Footprint to clear, in meters along local X and Z, centered on clear_offset.
@export var clear_size := Vector2.ZERO
@export var clear_offset := Vector2.ZERO
@export var snap_to_ground := true
@export var ground_offset := 0.0
@export var floor_markers: Array[Node3D] = []
## Shows this place on the map and minimap. The id picks the label from
## data/map/map_labels.json (landmarks) and the icon (home, plug, store,
## hideout, corner). Leave empty to keep it off the map.
@export var map_id := ""
## Where the pin goes. Defaults to the site's own position.
@export var map_anchor: Node3D


func _enter_tree() -> void:
	if clear_size != Vector2.ZERO:
		add_to_group(&"map_clear_zone")
	if map_id != "":
		add_to_group(&"map_landmark")


## Label for the map pin.
func map_label() -> String:
	return MapNames.landmark(map_id)


## World position of the map pin.
func map_position() -> Vector3:
	return map_anchor.global_position if is_instance_valid(map_anchor) else global_position


## The cleared footprint as a world x/z polygon (empty when nothing is cleared).
func clear_polygon() -> PackedVector2Array:
	var out := PackedVector2Array()
	if clear_size == Vector2.ZERO:
		return out
	var h := clear_size * 0.5
	for c in [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)]:
		var p := global_transform * Vector3(c.x + clear_offset.x, 0, c.y + clear_offset.y)
		out.append(Vector2(p.x, p.z))
	return out


func _ready() -> void:
	var map := MapSite.find_map(get_tree())
	if snap_to_ground and map:
		var y := -INF
		var pts := clear_polygon()
		if pts.is_empty():
			pts = PackedVector2Array([Vector2(global_position.x, global_position.z)])
		for p in pts:
			y = maxf(y, map.ground_height(p.x, p.y))
		global_position.y = y + ground_offset
	if not floor_markers.is_empty():
		_snap_markers.call_deferred()


func _snap_markers() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return  # the level was left before the colliders were ready
	for m in floor_markers:
		if is_instance_valid(m):
			MapSite.drop_to_floor(m)


static func find_map(tree: SceneTree) -> MapBuilder:
	return tree.get_first_node_in_group(&"map_builder") as MapBuilder


## Moves a node down (or up) onto the first static floor under it. Falls back to
## the terrain height when nothing is hit.
static func drop_to_floor(node: Node3D) -> void:
	var space := node.get_world_3d().direct_space_state
	var p := node.global_position
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 20.0, p + Vector3.DOWN * 20.0)
	q.collide_with_areas = false
	q.collision_mask = PhysicsLayers.WORLD  # the ground, not whoever stands on it
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		node.global_position.y = hit.position.y
		return
	var map := find_map(node.get_tree())
	if map:
		node.global_position.y = map.ground_height(p.x, p.z)
