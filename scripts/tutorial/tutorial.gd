class_name Tutorial
extends CanvasLayer
## First-time guide for a new game, spread across the neighborhood. The player
## walks the whole loop for real: meet Dre in an alley to buy herb, pick up
## baggies at the food mart on 47th, bag three up in their garage, then walk to
## the corner and sell all three. Each leg is a few hundred meters of streets
## and alleys, led by a waypoint marker that follows the turns (TutorialRoute),
## an arrow at the screen edge when the marker is off screen, written
## directions, and lines from Dre and the people you meet.
##
## Add it to a gameplay scene while PlayerProfile.is_tutorial_active(). It finds
## the parts by what they do: the Shop that stocks the herb (Dre), the Shop that
## stocks baggies (the store), the CraftingStation and the CustomerSpawner. Steps
## check the game state every frame, so doing things early or out of order is
## fine, and a loaded save picks up at the right step.

signal step_changed(index: int, id: StringName)
signal completed
## A line of dialogue was shown (speaker, text).
signal said(speaker: String, text: String)

const STEPS: Array[StringName] = [
	&"move", &"plug", &"buy_herb", &"store", &"buy_bags", &"hideout", &"pack", &"corner", &"sell", &"done",
]
## Steps where the player walks somewhere, and the route leg that leads there.
const LEGS := {&"plug": &"plug", &"store": &"store", &"hideout": &"hideout", &"corner": &"corner"}
## How many to buy, bag and sell. Enough to feel the loop, small enough to afford.
const TARGET := 3
## Street ids (map data) named in the directions; the names shown come from map_labels.json.
const STREETS := {
	"pauline": "S Pauline St", "ashford": "S Ashford Ave", "justina": "S Justina St",
	"laughlin": "S Laughlin St", "s47": "W 47th St", "s49": "W 49th St", "s50": "W 50th St",
}
const HERB := &"dried_herb"
const BAGS := &"packaging_bag"
## Meters the player must walk on the first step.
const MOVE_DISTANCE := 3.0
## How close counts as "at" a place.
const ARRIVE_DISTANCE := 4.0
const CORNER_DISTANCE := 7.0
## A route turn counts as passed this close.
const TURN_DISTANCE := 8.0
const MARKER_HEIGHT := 2.4
const DONE_HOLD := 10.0
const TIP_SECONDS := 14.0
const OBJECTIVE_FONT := preload("res://assets/fonts/Oswald-Variable.ttf")
const ACCENT := Color("f0a030")

const TIPS: Array[String] = [
	"Hold {sprint} to run.",
	"The orange marker shows your next turn. Its number is the distance left.",
	"When the marker is off screen, the arrow at the edge points to it.",
	"{quicksave} saves your game. Esc opens the menu.",
	"Pedestrians won't move for you. Step around them.",
]

var step := 0

var _player: Node3D
var _plug: Shop
var _store: Shop
var _station: CraftingStation
var _spawner: CustomerSpawner
var _routes := {}
var _turn := 0
var _start_pos := Vector3.ZERO
var _sales := 0
var _done_timer := 0.0
var _saved_spawner := {}
var _tip_index := 0
var _tip_time := 0.0

var _panel: PanelContainer
var _counter: Label
var _title: Label
var _body: Label
var _tip: Label
var _marker: Label3D
var _marker_time := 0.0
var _edge: Control
var _edge_arrow: Label
var _edge_dist: Label
var _subtitle: PanelContainer
var _sub_speaker: Label
var _sub_text: Label
var _lines: Array = []
var _line_time := 0.0
var _said_steps := {}
var _bag_help_time := 0.0
var _text_time := 0.0
var _text_step := -1


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("tutorial")
	_build_panel()
	_build_edge_arrow()
	_build_subtitle()
	_build_marker.call_deferred()
	Economy.cash_changed.connect(_on_cash_changed)
	set_process(false)  # nothing to run until the parts are found
	_start.call_deferred()


## Waits for the loading screen to clear first, so the title card and Dre's
## first text aren't played behind it.
func _start() -> void:
	var router := get_node_or_null("/root/SceneRouter")
	if router and router.is_busy():
		await router.scene_changed
	if not is_inside_tree():
		return  # left the game while it was loading
	_find_parts()
	set_process(true)


func _find_parts() -> void:
	var scene := get_tree().current_scene if get_tree().current_scene else get_parent()
	_player = get_tree().get_first_node_in_group("player") as Node3D
	_plug = _find(scene, func(n: Node) -> bool: return n is Shop and HERB in (n as Shop).stock) as Shop
	_store = _find(scene, func(n: Node) -> bool: return n is Shop and BAGS in (n as Shop).stock) as Shop
	_station = _find(scene, func(n: Node) -> bool: return n is CraftingStation) as CraftingStation
	_spawner = _find(scene, func(n: Node) -> bool: return n is CustomerSpawner) as CustomerSpawner
	for r in get_tree().get_nodes_in_group(&"tutorial_route"):
		_routes[r.leg] = r.points_nodes()
	if _player:
		_start_pos = _player.global_position
	if _spawner:
		_saved_spawner = {
			"min_qty": _spawner.min_qty, "max_qty": _spawner.max_qty,
			"min_delay": _spawner.min_delay, "max_delay": _spawner.max_delay,
		}
		_spawner.active = false
	var resume := PlayerProfile.tutorial_step
	_sales = PlayerProfile.tutorial_sales if resume > 0 else 0
	if resume > 0:
		# Coming back from a save: start from what the player has on them.
		resume = _resume_step()
	else:
		_show_intro()
	_go_to(resume, false)


## A line of dialogue with the street names filled in from the map labels.
static func _st(text: String) -> String:
	return MapNames.fill_streets(text, STREETS)


## Moves to a step by index. Mostly for tests and for resuming.
func go_to_step(index: int) -> void:
	_go_to(index, false)


func current_id() -> StringName:
	return STEPS[step]


func sales() -> int:
	return _sales


func _process(delta: float) -> void:
	_update_lines(delta)
	_update_route()
	_update_marker(delta)
	_update_tip(delta)
	if STEPS[step] == &"done":
		_done_timer -= delta
		if _done_timer <= 0.0 and _lines.is_empty():
			_finish()
		return
	# Walk forward through every step that's already satisfied.
	var guard := 0
	while STEPS[step] != &"done" and _is_step_done(STEPS[step]) and guard < STEPS.size():
		_go_to(step + 1, true)
		guard += 1
	_keep_customer_waiting()
	_help_with_bags(delta)
	# The objective text only holds counts and names: a few refreshes a second is plenty.
	_text_time -= delta
	if _text_time <= 0.0 or _text_step != step:
		_text_time = 0.25
		_text_step = step
		_refresh_text()


func _is_step_done(id: StringName) -> bool:
	match id:
		&"move":
			return _player != null and _flat_distance(_player.global_position, _start_pos) >= MOVE_DISTANCE
		&"plug":
			return _near(_plug) or _herb_units() >= TARGET
		&"buy_herb":
			return _herb_units() >= TARGET
		&"store":
			return _near(_store) or _bag_units() >= TARGET
		&"buy_bags":
			return _bag_units() >= TARGET
		&"hideout":
			return _near(_station) or _station_busy() or _packed_units() > 0
		&"pack":
			if _station_busy():
				return false
			return _packed_units() >= TARGET or (_product() > 0 and not _can_pack())
		&"corner":
			return _near(_meet_point(), CORNER_DISTANCE) or (_customer_waiting() and _near(_spawner.current))
		&"sell":
			return _sales >= TARGET or (_sales > 0 and _product() == 0)
	return false


func _go_to(index: int, celebrate: bool) -> void:
	index = clampi(index, 0, STEPS.size() - 1)
	if celebrate:
		Sfx.play_ui(self, Sfx.DONE, -6.0)
	step = index
	_turn = 0
	_tip_time = 0.0
	var id := STEPS[step]
	if id in [&"corner", &"sell"] and _spawner:
		# One product per customer, short gaps between them, and patience.
		_spawner.min_qty = 1
		_spawner.max_qty = 1
		_spawner.min_delay = 1.5
		_spawner.max_delay = 3.0
		_spawner.active = true
	if id == &"done":
		_done_timer = DONE_HOLD
		_restore_spawner()
		PlayerProfile.finish_tutorial()
		if SaveManager.current_slot >= 0:
			SaveManager.save_game()
	else:
		PlayerProfile.set_tutorial_step(step)
	if celebrate:
		_say_for_step(id)
	_refresh_text()
	_pulse_panel()
	step_changed.emit(step, id)


func _finish() -> void:
	set_process(false)
	var t := create_tween()
	t.tween_property(_panel, "modulate:a", 0.0, 0.6)
	t.tween_callback(func() -> void:
		completed.emit()
		queue_free())


func _restore_spawner() -> void:
	if _spawner:
		for key in _saved_spawner:
			_spawner.set(key, _saved_spawner[key])
		_spawner.active = true


func _exit_tree() -> void:
	if Economy.cash_changed.is_connected(_on_cash_changed):
		Economy.cash_changed.disconnect(_on_cash_changed)


## Picks a step from the player's pockets when a save is loaded mid-tutorial.
func _resume_step() -> int:
	if (_product() > 0 or _sales > 0) and _packed_units() < TARGET and _can_pack():
		return STEPS.find(&"hideout")  # saved partway through bagging: finish it first
	if _product() > 0 or _sales > 0:
		return STEPS.find(&"corner")
	if _herb_units() >= TARGET and _bag_units() >= TARGET:
		return STEPS.find(&"hideout")
	if _herb_units() >= TARGET:
		return STEPS.find(&"store")
	return STEPS.find(&"plug")


func _on_cash_changed(_amount: int, delta: int, reason: String) -> void:
	if delta > 0 and reason.begins_with("sale:"):
		_sales += 1
		PlayerProfile.tutorial_sales = _sales


## The tutorial can't go on without herb and baggies, and customers are held back,
## so a player who spent their cash (or filled their pockets) before a purchase step
## would be stuck. Dre and the clerk front what's missing; full pockets get a nudge.
func _help_with_bags(delta: float) -> void:
	_bag_help_time -= delta
	if _bag_help_time > 0.0:
		return
	var shop: Shop
	var item: StringName
	var need := 0
	var who := ""
	var line := ""
	match STEPS[step]:
		&"buy_herb":
			shop = _plug
			item = HERB
			need = TARGET - _herb_units()
			who = "Dre"
			line = "You're short? Take it. You'll pay me back out of what you make."
		&"buy_bags":
			shop = _store
			item = BAGS
			need = TARGET - _bag_units()
			who = "Clerk"
			line = "Short on cash? Take these, first ones are on me."
		_:
			return
	if shop == null or not _near(shop) or need <= 0:
		return
	_bag_help_time = 20.0
	if Inventory.space_for(item) < need:
		say(who, Settings.keys("Your pockets are stuffed. Open them ({inventory}) and drop something you don't need."))
	elif not Economy.can_afford(shop.price_of(item) * need):
		Inventory.add_item(item, need)
		say(who, line)
	else:
		_bag_help_time = 0.0  # they can buy it: check again next frame


# --- State checks ----------------------------------------------------------

func _product() -> int:
	if _station == null or _station.recipe == null:
		return 0
	return Inventory.count(_station.recipe.output_id)


## Everything that started as herb this run: loose, on the table, bagged or sold.
func _herb_units() -> int:
	return Inventory.count(HERB) + _in_progress() + _product() + _sales


func _bag_units() -> int:
	return Inventory.count(BAGS) + _in_progress() + _product() + _sales


func _packed_units() -> int:
	return _product() + _sales


func _in_progress() -> int:
	return 1 if _station_busy() else 0


func _can_pack() -> bool:
	return _station != null and _station.recipe != null and _station.recipe.can_craft()


func _station_busy() -> bool:
	return _station != null and _station.state != CraftingStation.State.IDLE


func _meet_point() -> Node3D:
	return _spawner.meet_point if _spawner else null


func _customer_waiting() -> bool:
	if _spawner == null or _spawner.current == null or not is_instance_valid(_spawner.current):
		return false
	return _spawner.current.state == Customer.State.WAITING


func _keep_customer_waiting() -> void:
	if _customer_waiting():
		_spawner.current.patience = maxf(_spawner.current.patience, 180.0)


func _near(node: Node, distance := ARRIVE_DISTANCE) -> bool:
	if _player == null or not (node is Node3D) or not is_instance_valid(node):
		return false
	return _flat_distance(_player.global_position, (node as Node3D).global_position) <= distance


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _find(node: Node, test: Callable) -> Node:
	if node == null:
		return null
	if test.call(node):
		return node
	for child in node.get_children():
		var hit := _find(child, test)
		if hit:
			return hit
	return null


# --- Text ------------------------------------------------------------------

func _objective() -> Array[String]:
	var recipe: RecipeData = _station.recipe if _station else null
	var product := SliceUtil.item_name(recipe.output_id) if recipe else "product"
	var herb := SliceUtil.item_name(HERB)
	var bags := SliceUtil.item_name(BAGS)
	var plug := _plug.shop_name if _plug else "your plug"
	var store := _store.shop_name if _store else "the store"
	match STEPS[step]:
		&"move":
			return ["Get your bearings", Settings.keys("Welcome to the block, %s. Look around with the mouse, move with {move_forward} {move_left} {move_back} {move_right} and hold {sprint} to run.") % PlayerProfile.display_name]
		&"plug":
			return ["Meet %s" % plug, _st("%s is waiting in the alley off {pauline}, just north of {s47}. Walk up {pauline}, cross {s47}, then cut right into the alley.") % plug]
		&"buy_herb":
			return ["Buy from %s" % plug, Settings.keys("Look at %s and press {interact}. Pick up at least %d %s.   %d / %d") % [plug, TARGET, herb, mini(_herb_units(), TARGET), TARGET]]
		&"store":
			return ["Get baggies", _st("The %s is on {s47}, east of {ashford}, on the south side of the street. Come back out of the alley and head east.") % store]
		&"buy_bags":
			return ["Buy baggies", Settings.keys("Step up to the counter and press {interact}. Buy at least %d %s.   %d / %d") % [TARGET, bags, mini(_bag_units(), TARGET), TARGET]]
		&"hideout":
			return ["Lay low at your garage", _st("Your garage is in the alley between {justina} and {laughlin}. Take the alley just west of the store south, then follow it east and south again.")]
		&"pack":
			var done := "Bagged %d / %d" % [mini(_packed_units(), TARGET), TARGET]
			if _station_busy() and _station.state == CraftingStation.State.WORKING:
				return ["Bag it up", "Bagging... %ds.   %s" % [ceili(_station.time_left), done]]
			if _station_busy():
				return ["Bag it up", Settings.keys("Press {interact} at the table to pocket the %s.   %s") % [product, done]]
			return ["Bag it up", Settings.keys("Look at the packing table and press {interact} to bag one up. One at a time.   %s") % done]
		&"corner":
			return ["Work the corner", _st("Head to {laughlin} and {s50}. Take the alley south to {s49}, go east to {laughlin}, then south one block.")]
		&"sell":
			var sold := "Sold %d / %d" % [mini(_sales, TARGET), TARGET]
			if _customer_waiting():
				return ["Make the sale", Settings.keys("Look at the customer and press {interact} to sell your %s.   %s") % [product, sold]]
			return ["Wait for customers", _st("Hang by the corner. Someone's on the way up {laughlin}.   %s") % sold]
		&"done":
			return ["That's the hustle", "Buy from %s, bag it in the garage, sell on the corner. Repeat, stack cash, move up. %s saves." % [plug, Settings.action_label(&"quicksave")]]
	return ["", ""]


func _refresh_text() -> void:
	if _title == null:
		return
	var o := _objective()
	if _title.text != o[0]:
		_title.text = o[0]
	if _body.text != o[1]:
		_body.text = o[1]
	var shown := mini(step + 1, STEPS.size() - 1)
	var counter := "TUTORIAL COMPLETE" if STEPS[step] == &"done" else "TUTORIAL  %d / %d" % [shown, STEPS.size() - 1]
	if _counter.text != counter:
		_counter.text = counter


func _update_tip(delta: float) -> void:
	if _tip == null:
		return
	var walking := LEGS.has(STEPS[step])
	_tip.visible = walking
	if not walking:
		return
	_tip_time -= delta
	if _tip_time <= 0.0:
		_tip_time = TIP_SECONDS
		_tip.text = "TIP   " + Settings.keys(TIPS[_tip_index % TIPS.size()])
		_tip_index += 1


# --- Dialogue --------------------------------------------------------------

## Queues a line of dialogue at the bottom of the screen.
func say(speaker: String, text: String) -> void:
	_lines.append([speaker, text])
	if _lines.size() == 1:
		_show_line()


## A line the plug sends by text: shown as a subtitle and kept in the phone's
## thread with them (no banner, the subtitle already shows it).
func text(speaker: String, line: String) -> void:
	say(speaker, line)
	Phone.receive(Phone.SUPPLIER_ID, line, 0, false)


func _say_for_step(id: StringName) -> void:
	if _said_steps.has(id):
		return
	_said_steps[id] = true
	var plug := _plug.shop_name.to_upper() if _plug else "DRE"
	var text_from := "%s  (TEXT)" % plug
	match id:
		&"plug":
			text(text_from, _st("You up? Come see me. Alley off {pauline}, north of {s47}. Bring cash."))
		&"buy_herb":
			say(plug, "So you're %s. My cousin says you're good for it. Take three to start." % PlayerProfile.display_name)
		&"store":
			if _store == _plug:
				# Small test levels have one shop that sells both.
				say(plug, "Don't walk around with it loose. I got baggies too.")
			else:
				say(plug, _st("Don't walk around with it loose. Get baggies at the food mart on {s47}, by {ashford}."))
		&"buy_bags":
			say("CLERK", "Help you?")
		&"hideout":
			text(text_from, _st("Bag it up at your garage. Alley between {justina} and {laughlin}. Keep the door down."))
		&"corner":
			text(text_from, _st("{laughlin} and {s50}. I told some people you'd be out there."))
		&"done":
			text(text_from, "Heard you moved it all. Come see me when you're dry. Same alley.")


func _show_line() -> void:
	if _subtitle == null or _lines.is_empty():
		return
	var line: Array = _lines[0]
	_sub_speaker.text = line[0]
	_sub_text.text = line[1]
	_line_time = clampf(2.0 + line[1].length() * 0.055, 4.0, 8.0)
	_subtitle.visible = true
	_subtitle.modulate.a = 0.0
	create_tween().tween_property(_subtitle, "modulate:a", 1.0, 0.25)
	said.emit(line[0], line[1])


func _update_lines(delta: float) -> void:
	if _lines.is_empty():
		return
	_line_time -= delta
	if _line_time <= 0.0:
		_lines.pop_front()
		if _lines.is_empty():
			_subtitle.visible = false
		else:
			_show_line()


# --- Route and marker ------------------------------------------------------

## Where the current step's place is.
func _goal() -> Node3D:
	match STEPS[step]:
		&"plug", &"buy_herb":
			return _plug
		&"store", &"buy_bags":
			return _store
		&"hideout", &"pack":
			return _station
		&"corner", &"sell":
			if _customer_waiting():
				return _spawner.current
			return _meet_point()
	return null


func _route() -> Array:
	var leg: StringName = LEGS.get(STEPS[step], &"")
	return _routes.get(leg, [])


## Skips turns the player has reached, or is already past (closer to the goal
## than the turn is), so starting a leg off the route still leads somewhere sane.
func _update_route() -> void:
	var route := _route()
	var goal := _goal()
	if _player == null or goal == null or not is_instance_valid(goal):
		return
	var pp := _player.global_position
	var gp := goal.global_position
	while _turn < route.size():
		var tp: Vector3 = (route[_turn] as Node3D).global_position
		var nxt: Vector3 = (route[_turn + 1] as Node3D).global_position if _turn + 1 < route.size() else gp
		if _flat_distance(pp, tp) < TURN_DISTANCE or _past_turn(pp, tp, nxt):
			_turn += 1
		else:
			break


## True once the player is out on the leg after turn `tp` (heading for `nxt`):
## past the corner along that street and close to it. Being merely nearer the
## goal isn't enough, or a start just beside a turn would skip it and aim the
## arrow through buildings.
func _past_turn(pp: Vector3, tp: Vector3, nxt: Vector3) -> bool:
	var a := Vector2(tp.x, tp.z)
	var b := Vector2(nxt.x, nxt.z)
	var p := Vector2(pp.x, pp.z)
	var leg := b - a
	if leg.length() < 0.01:
		return true
	var along := (p - a).dot(leg.normalized())
	var side := absf(leg.normalized().cross(p - a))
	return along > TURN_DISTANCE and along < leg.length() + TURN_DISTANCE and side < 9.0


## Where the current step leads (the map shows it as the objective), or null.
func goal_node() -> Node3D:
	var goal := _goal()
	return goal if goal != null and is_instance_valid(goal) else null


## Short title of the current step, for the map's objective list.
func objective_title() -> String:
	return _objective()[0]


## The rest of the route to the goal from the next turn on, for drawing on the map.
func route_ahead() -> PackedVector3Array:
	var out := PackedVector3Array()
	var goal := goal_node()
	if goal == null:
		return out
	var route := _route()
	for i in range(_turn, route.size()):
		out.append((route[i] as Node3D).global_position)
	out.append(goal.global_position)
	return out


## The marker's current spot: the next turn on the route, else the goal itself.
func marker_target() -> Node3D:
	var goal := _goal()
	if goal == null or not is_instance_valid(goal):
		return null
	var route := _route()
	if _turn < route.size():
		return route[_turn]
	return goal


## Meters left along the route (next turn, the turns after it, then the goal).
func distance_left() -> float:
	var target := marker_target()
	if target == null or _player == null:
		return 0.0
	var d := _flat_distance(_player.global_position, target.global_position)
	var route := _route()
	var prev := target.global_position
	for i in range(_turn + 1, route.size()):
		var p: Vector3 = (route[i] as Node3D).global_position
		d += _flat_distance(prev, p)
		prev = p
	if _turn < route.size():
		d += _flat_distance(prev, _goal().global_position)
	return d


func _update_marker(delta: float) -> void:
	if _marker == null:
		return
	var target := marker_target()
	_marker.visible = target != null
	if not _marker.visible:
		_edge.visible = false
		return
	_marker_time += delta
	var bob := sin(_marker_time * 3.0) * 0.12
	_marker.global_position = target.global_position + Vector3(0, MARKER_HEIGHT + bob, 0)
	var dist := distance_left()
	_marker.text = "▼" if dist < 6.0 else "▼\n%d m" % roundi(dist)
	_update_edge_arrow(_marker.global_position, dist)


## Shows an arrow at the screen edge pointing at the marker when it's off screen.
func _update_edge_arrow(world_pos: Vector3, dist: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		_edge.visible = false
		return
	var rect := get_viewport().get_visible_rect()
	var inner := rect.grow(-70.0)
	var center := rect.size * 0.5
	var local := cam.global_transform.affine_inverse() * world_pos
	var dir: Vector2
	if local.z < -0.05:
		var sp := cam.unproject_position(world_pos)
		if inner.has_point(sp):
			_edge.visible = false
			return
		dir = sp - center
	else:
		# Behind the camera: point to the side it's on, or down when straight behind.
		dir = Vector2(local.x, -local.y)
		if absf(dir.x) < 0.001 and absf(dir.y) < 0.001:
			dir = Vector2.DOWN
		elif dir.y < 0.0:
			dir.y = 0.0
	# Push the point out to the edge of the inner rect along dir.
	var half := inner.size * 0.5
	var t := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	_edge.visible = true
	_edge.position = center + dir * t - _edge.size * 0.5
	_edge_arrow.pivot_offset = _edge_arrow.size * 0.5
	_edge_arrow.rotation = dir.angle() + PI * 0.5
	_edge_dist.text = "%d m" % roundi(dist)


func _build_marker() -> void:
	_marker = Label3D.new()
	_marker.name = "TutorialMarker"
	_marker.text = "▼"
	_marker.font = OBJECTIVE_FONT
	_marker.font_size = 44
	_marker.outline_size = 12
	_marker.modulate = ACCENT
	_marker.outline_modulate = Color(0, 0, 0, 0.85)
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.no_depth_test = true
	_marker.fixed_size = true
	_marker.pixel_size = 0.0012
	_marker.visible = false
	var scene := get_tree().current_scene
	(scene if scene else get_parent()).add_child(_marker)
	tree_exiting.connect(func() -> void:
		if is_instance_valid(_marker):
			_marker.queue_free())


# --- Panels ----------------------------------------------------------------

func _build_panel() -> void:
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	_panel.name = "Objective"
	# Phone banners stack below anything in this group.
	_panel.add_to_group(&"hud_top_right")
	_panel.theme_type_variation = &"AccentPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.custom_minimum_size = Vector2(480, 0)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE)
	_panel.offset_left = -504
	_panel.offset_right = -24
	_panel.offset_top = 72
	root.add_child(_panel)

	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 20)
	_panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	m.add_child(v)

	_counter = Label.new()
	_counter.theme_type_variation = &"AccentLabel"
	_counter.add_theme_font_size_override("font_size", 18)
	v.add_child(_counter)
	_title = Label.new()
	_title.theme_type_variation = &"HeaderLabel"
	_title.add_theme_font_size_override("font_size", 32)
	v.add_child(_title)
	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Autowrap labels need a width, or layout can stall.
	_body.custom_minimum_size = Vector2(440, 0)
	_body.add_theme_font_size_override("font_size", 22)
	v.add_child(_body)
	_tip = Label.new()
	_tip.theme_type_variation = &"DimLabel"
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.custom_minimum_size = Vector2(440, 0)
	_tip.add_theme_font_size_override("font_size", 18)
	_tip.visible = false
	v.add_child(_tip)


func _build_edge_arrow() -> void:
	_edge = VBoxContainer.new()
	_edge.name = "EdgeArrow"
	_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge.size = Vector2(90, 90)
	(_edge as VBoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
	_edge.visible = false
	get_node("Root").add_child(_edge)
	_edge_arrow = Label.new()
	_edge_arrow.text = "▲"
	_edge_arrow.add_theme_font_override("font", OBJECTIVE_FONT)
	_edge_arrow.add_theme_font_size_override("font_size", 44)
	_edge_arrow.add_theme_color_override("font_color", ACCENT)
	_edge_arrow.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_edge_arrow.add_theme_constant_override("outline_size", 10)
	_edge_arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_edge.add_child(_edge_arrow)
	_edge_dist = Label.new()
	_edge_dist.add_theme_font_size_override("font_size", 20)
	_edge_dist.add_theme_constant_override("outline_size", 8)
	_edge_dist.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_edge_dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_edge.add_child(_edge_dist)


func _build_subtitle() -> void:
	_subtitle = PanelContainer.new()
	_subtitle.name = "Subtitle"
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE)
	_subtitle.offset_left = -420
	_subtitle.offset_right = 420
	_subtitle.offset_top = -380
	_subtitle.offset_bottom = -260
	_subtitle.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_subtitle.visible = false
	get_node("Root").add_child(_subtitle)
	var m := MarginContainer.new()
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, 22)
	for side in ["top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	_subtitle.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	m.add_child(v)
	_sub_speaker = Label.new()
	_sub_speaker.theme_type_variation = &"AccentLabel"
	_sub_speaker.add_theme_font_size_override("font_size", 18)
	v.add_child(_sub_speaker)
	_sub_text = Label.new()
	_sub_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_text.custom_minimum_size = Vector2(790, 0)
	_sub_text.add_theme_font_size_override("font_size", 24)
	v.add_child(_sub_text)


func _pulse_panel() -> void:
	if _panel == null:
		return
	_panel.pivot_offset = Vector2(_panel.size.x, 0)
	_panel.modulate.a = 0.0
	var t := create_tween().set_parallel()
	t.tween_property(_panel, "modulate:a", 1.0, 0.35)
	_panel.scale = Vector2(1.04, 1.04)
	t.tween_property(_panel, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Title card at the very start of a new game: where and who.
func _show_intro() -> void:
	var card := ColorRect.new()
	card.color = Color(0, 0, 0, 0.92)
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.add_child(v)
	for line in [
		[MapNames.neighborhood().to_upper(), &"TitleLabel", 96],
		["Day %d,  %s" % [GameClock.day, GameClock.get_time_string()], &"AccentLabel", 30],
		[PlayerProfile.display_name, &"DimLabel", 26],
	]:
		var l := Label.new()
		l.text = line[0]
		l.theme_type_variation = line[1]
		l.add_theme_font_size_override("font_size", line[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
	# Hold the player still while the card is up.
	var player := _player if _player and _player.has_method("set_input_locked") and not _player.get("input_locked") else null
	if player:
		player.set_input_locked(true)
	var t := create_tween()
	t.tween_interval(2.4)
	t.tween_callback(func() -> void:
		if is_instance_valid(player):
			player.set_input_locked(false))
	t.tween_property(card, "modulate:a", 0.0, 1.2)
	t.tween_callback(card.queue_free)
	# Dre's first text lands as the card fades.
	t.tween_callback(func() -> void:
		if step <= STEPS.find(&"plug"):
			_say_for_step(&"plug"))
