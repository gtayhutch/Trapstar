class_name TutorialRoute
extends Node3D
## Turn-by-turn waypoints the tutorial marker follows on one leg of the run, so
## the player is led along streets and alleys instead of straight at a wall.
## Children (Marker3D) are the turns, in order. The leg's goal itself is not a
## child: the tutorial adds it at the end.

## Which leg this is: plug, store, hideout or corner.
@export var leg: StringName


func _ready() -> void:
	add_to_group(&"tutorial_route")
	var map := MapSite.find_map(get_tree())
	if map:
		for p in points_nodes():
			p.global_position.y = map.ground_height(p.global_position.x, p.global_position.z)


func points_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c in get_children():
		if c is Node3D:
			out.append(c)
	return out
