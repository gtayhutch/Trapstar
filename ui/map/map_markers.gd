class_name MapMarkers
extends RefCounted
## Gathers what the map shows on top of the streets: the player, landmarks
## (MapSite nodes with a map_id) and active objectives (the tutorial's current
## step and accepted phone deals waiting at a meet spot). Map positions are
## world x/z as a Vector2.

const OBJECTIVE_COLOR := Color(0.96, 0.66, 0.22)
const DEAL_COLOR := Color(0.25, 0.8, 0.72)

var has_player := false
var player_pos := Vector2.ZERO
## Facing as an angle on the map (0 = east, PI/2 = south).
var player_heading := -PI / 2.0
## [{id, label, pos}]
var landmarks: Array[Dictionary] = []
## [{kind: "tutorial" or "deal", label, sub, pos, color, route: PackedVector2Array}]
var objectives: Array[Dictionary] = []


## A short summary of what's shown, to tell when a redraw is needed.
func signature() -> String:
	return "%s|%.2f|%d|%d|%d" % [player_pos.snappedf(0.05), player_heading, int(has_player),
		landmarks.size(), objectives.size()]


static func flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


static func collect(tree: SceneTree) -> MapMarkers:
	var m := MapMarkers.new()
	if tree == null:
		return m
	var player := tree.get_first_node_in_group("player") as Node3D
	if player:
		m.has_player = true
		m.player_pos = flat(player.global_position)
		var cam := player.get_node_or_null("Head/Camera3D") as Node3D
		var basis := cam.global_basis if cam else player.global_basis
		var fwd := Vector2(-basis.z.x, -basis.z.z)
		if fwd.length_squared() > 0.0001:
			m.player_heading = fwd.angle()
	for site in tree.get_nodes_in_group(&"map_landmark"):
		if site is MapSite and site.is_inside_tree():
			m.landmarks.append({"id": site.map_id, "label": site.map_label(), "pos": flat(site.map_position())})
	m._collect_metro(tree)
	m._collect_tutorial(tree)
	m._collect_deals(tree)
	return m


## Metro station entrances, when the line is in the scene.
func _collect_metro(tree: SceneTree) -> void:
	if tree.get_first_node_in_group(&"metro_line") == null:
		return
	for st in MetroData.shared().stations:
		landmarks.append({"id": "metro", "label": st.map_label(), "pos": st.entrance})


func _collect_tutorial(tree: SceneTree) -> void:
	var tut := tree.get_first_node_in_group("tutorial")
	if tut == null or not tut.has_method("goal_node"):
		return
	var goal: Node3D = tut.goal_node()
	if goal == null:
		return
	var route := PackedVector2Array()
	for p in tut.route_ahead():
		route.append(flat(p))
	objectives.append({"kind": "tutorial", "label": tut.objective_title(), "sub": "Tutorial",
		"pos": flat(goal.global_position), "color": OBJECTIVE_COLOR, "route": route})


func _collect_deals(tree: SceneTree) -> void:
	var phone := tree.root.get_node_or_null("Phone")
	if phone == null:
		return
	var accepted: Array = phone.open_deals().filter(func(d: Dictionary) -> bool: return d.status == "accepted")
	if accepted.is_empty():
		return  # runs every frame for the minimap: skip the lookups when there's nothing to show
	var spots := {}
	var first: Node3D = null
	for s in tree.get_nodes_in_group(CustomerSpawner.GROUP):
		if s.meet_point:
			spots[s.meet_place] = s.meet_point
			if first == null:
				first = s.meet_point
	for d in accepted:
		var spot: Node3D = spots.get(d.place, first)
		if spot == null:
			continue
		var item := ItemDB.get_item(StringName(d.item))
		var what := "%d %s" % [int(d.qty), item.display_name if item else String(d.item)]
		var when := "on the way" if d.get("sent", false) else "%s left" % phone.duration(int(d.expires) - phone.now())
		objectives.append({"kind": "deal", "label": "Meet %s" % phone.contact_name(d.contact),
			"sub": "%s for $%d, %s" % [what, int(d.price), when], "pos": flat(spot.global_position),
			"color": DEAL_COLOR, "route": PackedVector2Array()})
