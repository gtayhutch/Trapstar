class_name MetroLine
extends Node3D
## The elevated metro: steel structure over the 49th St freight corridor and up
## Rosine, stations with a ramp and fare gate at street level, and trains that run
## on a fixed timetable (MetroTimetable). Built from data/metro/metro.json after
## the MapBuilder sibling, so columns stand on the ground and skip the streets.
##
## Riding: the cars are StaticBody3D moved every physics step, before the player
## moves, and anyone standing inside a car is moved along with it.

const FARE := 2
## Seconds a paid fare keeps opening gates (free transfers).
const TRANSFER_WINDOW := 240.0
const COLUMN_STEP := 15.0
const CHUNK := 150.0
const RAMP_WIDTH := 2.6

const RUST := Color(0.4, 0.2, 0.13)
const RUST_DARK := Color(0.28, 0.15, 0.11)
const STEEL_DARK := Color(0.2, 0.2, 0.21)
const RAIL := Color(0.42, 0.4, 0.38)
const TIE := Color(0.22, 0.18, 0.15)
const CONCRETE := Color(0.56, 0.55, 0.52)
const EDGE := Color(0.86, 0.72, 0.2)
const CANOPY := Color(0.27, 0.28, 0.3)
const BRICK := Color(0.45, 0.23, 0.16)

signal fare_paid

@export var build_trains := true
@export var build_collision := true

var data: MetroData
## Real seconds the line has been running; drives every train.
var service_time := 0.0
## line id -> MetroTimetable
var timetables := {}
## [{line, track, offset, cars: Array[MetroCar], last_stop}]
var trains: Array[Dictionary] = []
var gates: Array[Dictionary] = []
var _fare_until := -1.0
var _map: MapBuilder
var _mat: StandardMaterial3D
var _glow: StandardMaterial3D
var _lights: Array[OmniLight3D] = []
var _crossings := {}
var _rider_car: MetroCar
var _ride_player: AudioStreamPlayer
var _ride_level := 0.0


func _ready() -> void:
	SaveManager.register("metro:%s" % name, self)
	add_to_group(&"metro_line")
	add_to_group(&"night_lights")
	process_physics_priority = -20
	data = MetroData.shared()
	_map = MapSite.find_map(get_tree()) if is_inside_tree() else null
	_mat = MetroMesh.vertex_material(0.85, 0.15)
	_glow = MetroMesh.glow_material(Color(1.0, 0.92, 0.75), 0.0)
	for l in data.lines.values():
		timetables[l.id] = MetroTimetable.new(l, data)
		_find_crossings(l)
		_build_structure(l)
	_road_cells.clear()  # only needed while placing columns
	for st in data.stations:
		_build_station(st)
	if build_trains:
		for l in data.lines.values():
			_build_trains(l)
	_update_trains(0.0)


func ground(x: float, z: float) -> float:
	return _map.ground_height(x, z) if _map else 0.0


static func find(tree: SceneTree) -> MetroLine:
	return tree.get_first_node_in_group(&"metro_line") as MetroLine if tree else null


# ---------------------------------------------------------------- fares

func fare_valid() -> bool:
	return service_time < _fare_until


func fare_seconds_left() -> float:
	return maxf(0.0, _fare_until - service_time)


func pay_fare() -> bool:
	if fare_valid():
		return true
	if not Economy.spend_cash(FARE, "fare"):
		return false
	_fare_until = service_time + TRANSFER_WINDOW
	fare_paid.emit()
	return true


# ---------------------------------------------------------------- save

func get_save_data() -> Dictionary:
	return {"service_time": service_time, "fare_left": fare_seconds_left()}


func load_save_data(data: Dictionary) -> void:
	service_time = maxf(float(data.get("service_time", service_time)), 0.0)
	var left := float(data.get("fare_left", 0.0))
	_fare_until = service_time + left if left > 0.0 else -1.0


func reset_to_defaults() -> void:
	service_time = 0.0
	_fare_until = -1.0


# ---------------------------------------------------------------- per frame

func _physics_process(delta: float) -> void:
	var router := get_node_or_null("/root/SceneRouter")
	if router and router.is_busy():
		return  # trains wait behind the loading screen, so the first one isn't already gone
	service_time += delta
	_update_trains(delta)
	_update_gates()
	_check_track_trap(delta)


# ---------------------------------------------------------------- track rescue

## Seconds the player may stand on the track deck before being helped back up.
const TRACK_RESCUE_SECONDS := 4.0
var _on_track_time := 0.0
var _track_check := 0.0


## The track deck sits 1.25 m below the platforms, more than the player can jump,
## and railings fence it in. Someone who drops onto it is put back on the nearest
## platform after a few seconds instead of being stuck for good.
func _check_track_trap(delta: float) -> void:
	_track_check -= delta
	if _track_check > 0.0:
		return
	_track_check = 0.5
	var player := get_tree().get_first_node_in_group("player") as Node3D if is_inside_tree() else null
	var l := _line_under(player)
	if l == null:
		_on_track_time = 0.0
		return
	_on_track_time += 0.5
	if _on_track_time < TRACK_RESCUE_SECONDS:
		return
	_on_track_time = 0.0
	var local := to_local(player.global_position)
	var s := l.project(Vector2(local.x, local.z))
	var best: MetroData.Station = null
	for st in data.stations_on(l.id):
		if best == null or absf(st.s_center - s) < absf(best.s_center - s):
			best = st
	if best == null:
		return
	var p := l.offset_point(best.s_center, (best.lateral.x + best.lateral.y) * 0.5)
	var to := to_global(Vector3(p.x, data.platform_y() + 0.1, p.y))
	if player.has_method("teleport"):
		player.teleport(to)
	else:
		player.global_position = to
	SliceUtil.toast(get_tree(), "You climbed back up onto the %s platform." % best.name)


## The line whose track deck the player is standing on (not riding, not on a platform), or null.
func _line_under(player: Node3D) -> MetroData.Line:
	if player == null or player_riding():
		return null
	if player is CharacterBody3D and not (player as CharacterBody3D).is_on_floor():
		return null
	var local := to_local(player.global_position)
	var deck_top := data.rail_y - 0.25
	if local.y < deck_top - 0.4 or local.y > data.platform_y() - 0.5:
		return null
	var p2 := Vector2(local.x, local.z)
	for l: MetroData.Line in data.lines.values():
		var s := l.project(p2)
		if s <= 0.5 or s >= l.length - 0.5:
			continue
		var lat := (p2 - l.point_at(s)).dot(l.normal_at(s))
		if lat < l.deck.x or lat > l.deck.y:
			continue
		var st := _platform_at(l, s)
		if st and lat >= st.lateral.x and lat <= st.lateral.y:
			continue  # on (or under) a platform, not on the tracks
		var ramp := _ramp_hole(l, s)
		if ramp and lat >= ramp.lateral.x and lat <= ramp.lateral.y:
			continue  # on an island platform's ramp, which dips toward deck height
		return l
	return null


func _update_trains(_delta: float) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D if is_inside_tree() else null
	var rider: MetroCar = null
	for tr in trains:
		var l: MetroData.Line = data.line(tr.line)
		var tt: MetroTimetable = timetables[tr.line]
		var state := tt.state_at(service_time + float(tr.offset))
		var cars: Array = tr.cars
		var n := cars.size()
		var track: float = l.tracks[tr.track]
		var dest := data.station(String(state.toward)).name.to_upper()
		for k in n:
			var car: MetroCar = cars[k]
			var s: float = float(state.s) + (k - (n - 1) * 0.5) * (data.car_length + data.car_gap)
			var p := l.offset_point(s, track)
			var xf := MetroMesh.frame(Vector3(p.x, data.platform_y(), p.y), l.tangent_at(s))
			if player and car.has_meta("placed") and car.contains(player.global_position):
				rider = car
				var local := car.global_transform.affine_inverse() * player.global_position
				var turn := angle_difference(car.global_basis.get_euler().y, xf.basis.get_euler().y)
				if absf(turn) >= 0.5:
					turn = 0.0
				if player.has_method("carry"):
					player.carry(xf * local, turn)
				else:
					player.global_position = xf * local
					player.rotate_y(turn)
			car.global_transform = xf
			car.set_meta("placed", true)
			car.doors = float(state.doors)
			car.set_destination("%s  %s" % [l.name.to_upper(), dest])
		_train_sounds(tr, state, _delta)
		var stop := String(state.stop) if not state.moving and float(state.doors) > 0.0 else ""
		if stop != tr.last_stop:
			tr.last_stop = stop
			if stop != "" and rider and rider in cars:
				_announce(l, stop, tt)
	_rider_car = rider
	_update_ride_loop(rider)


func _cue(tr: Dictionary, cue: String) -> void:
	if tr.cue == cue:
		return
	tr.cue = cue
	var parts := cue.split(":")
	var p: AudioStreamPlayer3D = tr.fx.get(parts[0])
	if p and p.stream and p.is_inside_tree():
		p.play()


## Picks the one-shot for where the train is in its timetable segment. Each cue
## names its segment so it plays once per stop.
func _train_sounds(tr: Dictionary, state: Dictionary, delta: float) -> void:
	var s := float(state.s)
	if not is_nan(float(tr.last_s)) and delta > 0.0:
		tr.speed = lerpf(float(tr.speed), absf(s - float(tr.last_s)) / delta, 0.2)
	tr.last_s = s
	var rumble: AudioStreamPlayer3D = tr.rumble
	if rumble.stream:
		var k := clampf(float(tr.speed) / 18.0, 0.0, 1.0)
		rumble.volume_db = linear_to_db(maxf(k, 0.0001)) - 2.0
		rumble.pitch_scale = 0.8 + 0.25 * k
		if k > 0.02 and not rumble.playing and rumble.is_inside_tree():
			rumble.play()
		elif k <= 0.02 and rumble.playing:
			rumble.stop()
	var stop := String(state.stop)
	var left := float(state.seg_left)
	if state.moving:
		if float(state.seg_t) < 0.5:
			_cue(tr, "train_depart:" + stop)
		elif left < 9.0:
			_cue(tr, "train_arrive:" + stop)
	else:
		if float(state.doors) > 0.0 and float(state.seg_t) < 2.5:
			_cue(tr, "doors_open:" + stop)
		elif left < 1.0 + 1.2 + 0.3 and left > 1.5:
			_cue(tr, "doors_close:" + stop)
		elif left < 1.0 + 1.2 + 1.6 and left > 2.5:
			_cue(tr, "doors_chime:" + stop)


## The inside-the-car loop plays while the player rides, louder with speed.
func _update_ride_loop(rider: MetroCar) -> void:
	if _ride_player == null:
		_ride_player = AudioStreamPlayer.new()
		_ride_player.name = "RideLoop"
		_ride_player.stream = MetroMaterials.sound("train_ride_loop", true)
		_ride_player.bus = "SFX"
		add_child(_ride_player)
	if _ride_player.stream == null:
		return
	var speed := 0.0
	if rider:
		for tr in trains:
			if rider in tr.cars:
				speed = float(tr.speed)
	var target := clampf(0.25 + speed / 18.0, 0.0, 1.0) if rider else 0.0
	_ride_level = move_toward(_ride_level, target, get_physics_process_delta_time() * 1.5)
	if _ride_level > 0.01:
		_ride_player.volume_db = linear_to_db(_ride_level) - 4.0
		_ride_player.pitch_scale = 0.85 + 0.2 * clampf(speed / 18.0, 0.0, 1.0)
		if not _ride_player.playing:
			_ride_player.play()
	elif _ride_player.playing:
		_ride_player.stop()


func _announce(l: MetroData.Line, stop: String, tt: MetroTimetable) -> void:
	var st := data.station(stop)
	var text := "%s." % st.name
	# During the dwell the train already shows its next direction, so check the
	# ends of the line rather than where it's heading.
	if stop == tt.stop_ids[0] or stop == tt.stop_ids[tt.stop_ids.size() - 1]:
		text += " End of the line."
	if stop == "rosine":
		text += " Transfer here for the Packers Shuttle."
	elif stop == "rosine_spur":
		text += " Transfer here for the %s." % data.line("rust").name
	SliceUtil.toast(get_tree(), text)


## True while the player is riding a car.
func player_riding() -> bool:
	return _rider_car != null


func _update_gates() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var p := player.global_position
	var paid := fare_valid()
	for g in gates:
		var gate: FareGate = g.gate
		var local: Vector3 = gate.global_transform.affine_inverse() * p
		var near := absf(local.x) < 4.0 and absf(local.z) < 2.6 and local.y > -1.5 and local.y < 3.5
		# Leaving without a fare opens from the platform side; it stays open until the
		# player is clear, so it doesn't shut on them halfway through.
		if not near:
			g["exiting"] = false
		elif local.x > 0.15:
			g["exiting"] = true
		gate.open = near and (paid or g.get("exiting", false))


# ---------------------------------------------------------------- trains

func _build_trains(l: MetroData.Line) -> void:
	var tt: MetroTimetable = timetables[l.id]
	var count := l.tracks.size()
	for ti in count:
		var holder := Node3D.new()
		holder.name = "Train_%s_%d" % [l.id, ti]
		add_child(holder)
		var cars: Array[MetroCar] = []
		for k in l.cars:
			var car := MetroCar.new()
			car.name = "Car%d" % k
			holder.add_child(car)
			car.setup(data.car_length, data.car_width, l.door_side[ti], l.color, k == l.cars - 1, k == 0)
			cars.append(car)
		var tr := {"line": l.id, "track": ti, "offset": tt.offset_for(ti, count), "cars": cars, "last_stop": "", "last_s": NAN, "speed": 0.0, "cue": ""}
		_add_train_audio(tr, cars[cars.size() / 2])
		trains.append(tr)


## Sounds ride on the middle car: a rumble loop that follows speed, and one-shot
## players for arrive, depart and the doors.
func _add_train_audio(tr: Dictionary, car: MetroCar) -> void:
	var rumble := AudioStreamPlayer3D.new()
	rumble.name = "Rumble"
	rumble.stream = MetroMaterials.sound("train_pass_overhead", true)
	rumble.bus = "SFX"
	rumble.unit_size = 14.0
	rumble.max_distance = 220.0
	rumble.volume_db = -80.0
	car.add_child(rumble)
	tr.rumble = rumble
	var fx := {}
	for n in ["train_arrive", "train_depart", "doors_open", "doors_close", "doors_chime"]:
		var p := AudioStreamPlayer3D.new()
		p.name = n
		p.stream = MetroMaterials.sound(n)
		p.bus = "SFX"
		p.unit_size = 10.0 if n.begins_with("train") else 5.0
		p.max_distance = 160.0 if n.begins_with("train") else 50.0
		p.position = Vector3(0, 1.2, 0)
		car.add_child(p)
		fx[n] = p
	tr.fx = fx


## Next departures from a station: [{in, leaves, toward (station name), line (name)}], soonest first.
func departures(station_id: String, horizon := 900.0) -> Array[Dictionary]:
	var st := data.station(station_id)
	var out: Array[Dictionary] = []
	if st == null:
		return out
	var l := data.line(st.line_id)
	var tt: MetroTimetable = timetables[st.line_id]
	for tr in trains:
		if tr.line != st.line_id:
			continue
		for d in tt.departures(station_id, service_time, float(tr.offset) * -1.0, horizon):
			if String(d.toward) == station_id:
				continue
			d.toward = data.station(String(d.toward)).name
			d.line = l.name
			out.append(d)
	if trains.is_empty():
		# No trains built (editor, tests): read the timetable for the usual offsets.
		for ti in l.tracks.size():
			for d in tt.departures(station_id, service_time, -tt.offset_for(ti, l.tracks.size()), horizon):
				if String(d.toward) == station_id:
					continue
				d.toward = data.station(String(d.toward)).name
				d.line = l.name
				out.append(d)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.in) < float(b.in))
	return out


# ---------------------------------------------------------------- structure

## Where streets and alleys cross a line: [[s, half_width], ...], to keep columns off them.
func _find_crossings(l: MetroData.Line) -> void:
	var out: Array = []
	if _map and not _map.data.is_empty():
		for r in _map.data.roads:
			var pts: PackedVector2Array = MapBuilder._pts(r.pts)
			for i in pts.size() - 1:
				var a := pts[i]
				var b := pts[i + 1]
				if a.distance_to(b) < 0.5:
					continue
				for j in l.path.size() - 1:
					var hit: Variant = Geometry2D.segment_intersects_segment(a, b, l.path[j], l.path[j + 1])
					if hit == null:
						continue
					var along := (l.path[j + 1] - l.path[j]).normalized()
					var cross_angle := absf(along.dot((b - a).normalized()))
					if cross_angle > 0.8:
						continue  # running alongside, not across
					var half := float(r.w) * 0.5 + (1.0 if r.c == "alley" else MapBuilder.SIDEWALK + 1.0)
					out.append([l.project(hit), half / maxf(0.3, sqrt(1.0 - cross_angle * cross_angle))])
	_crossings[l.id] = out


## Road segments by 32 m cell, for keeping columns out of the roadway: [a, b, half width].
var _road_cells := {}
## Where every column stands (x, ground y, z), for tests and the map.
var columns: Array[Vector3] = []


func _in_roadway(p: Vector2) -> bool:
	if _road_cells.is_empty() and _map and not _map.data.is_empty():
		for r in _map.data.roads:
			if r.c == "pedestrian":
				continue
			var pts: PackedVector2Array = MapBuilder._pts(r.pts)
			var half := float(r.w) * 0.5
			for i in pts.size() - 1:
				var lo := pts[i].min(pts[i + 1]) - Vector2.ONE * half
				var hi := pts[i].max(pts[i + 1]) + Vector2.ONE * half
				for gz in range(floori(lo.y / 32.0), floori(hi.y / 32.0) + 1):
					for gx in range(floori(lo.x / 32.0), floori(hi.x / 32.0) + 1):
						var key := Vector2i(gx, gz)
						if not _road_cells.has(key):
							_road_cells[key] = []
						_road_cells[key].append([pts[i], pts[i + 1], half])
	for seg: Array in _road_cells.get(Vector2i(floori(p.x / 32.0), floori(p.y / 32.0)), []):
		if Geometry2D.get_closest_point_to_segment(p, seg[0], seg[1]).distance_to(p) < float(seg[2]):
			return true
	return false


## Lateral offset for a column at s: `lateral` unless that stands in a roadway (a line that
## runs up a street), in which case it moves out past the curb, like the L over a street.
## NAN if there's no curb within 12 m.
func _column_lateral(l: MetroData.Line, s: float, lateral: float, outward: float) -> float:
	var lat := lateral
	for i in 24:
		if not _in_roadway(l.offset_point(s, lat)):
			return lat if i == 0 else lat + outward * 0.4  # a little clear of the curb
		lat += outward * 0.5
	return NAN  # roadway all the way out (a crossing street): no column here


func _on_street(l: MetroData.Line, s: float, margin := 0.0) -> bool:
	for c in _crossings.get(l.id, []):
		if absf(s - float(c[0])) < float(c[1]) + margin:
			return true
	return false


## Stations on this line whose ramp passes through the deck at s.
func _ramp_hole(l: MetroData.Line, s: float) -> MetroData.Station:
	for st in data.stations_on(l.id):
		if st.kind != "island":
			continue
		var a := minf(st.s_entrance, st.s_platform_start) - 1.0
		var b := maxf(st.s_entrance, st.s_platform_start) + 0.5
		if s > a and s < b:
			return st
	return null


func _platform_at(l: MetroData.Line, s: float) -> MetroData.Station:
	for st in data.stations_on(l.id):
		var a := minf(st.s_platform_start, st.s_platform_start + st.platform_len * st.dir)
		var b := maxf(st.s_platform_start, st.s_platform_start + st.platform_len * st.dir)
		if s >= a and s <= b:
			return st
	return null


## Parts of [a, b] along deck edge `e` that get a railing: everything except
## where a side platform meets that edge.
func _railing_pieces(l: MetroData.Line, e: float, a: float, b: float) -> Array[Vector2]:
	var pieces: Array[Vector2] = [Vector2(a, b)]
	for st in data.stations_on(l.id):
		if st.kind != "side" or signf(e - l.tracks[0]) != signf(st.lateral.x - l.tracks[0]) or absf(e - l.tracks[0]) >= 2.0:
			continue
		var p0 := minf(st.s_platform_start, st.s_platform_start + st.platform_len * st.dir)
		var p1 := maxf(st.s_platform_start, st.s_platform_start + st.platform_len * st.dir)
		var next: Array[Vector2] = []
		for pc in pieces:
			if p1 <= pc.x or p0 >= pc.y:
				next.append(pc)
				continue
			if p0 - pc.x > 0.05:
				next.append(Vector2(pc.x, p0))
			if pc.y - p1 > 0.05:
				next.append(Vector2(p1, pc.y))
		pieces = next
	return pieces


class Chunk:
	var vis := MetroMesh.Parts.new()
	var col := SurfaceTool.new()
	var has_col := false

	func _init() -> void:
		col.begin(Mesh.PRIMITIVE_TRIANGLES)

	func add(key: String, xf: Transform3D, size: Vector3, solid := false, tint := Color.WHITE) -> void:
		vis.add(key, xf, size, tint)
		if solid:
			MetroMesh.box(col, xf, size, Color.WHITE)
			has_col = true

	func solid_only(xf: Transform3D, size: Vector3) -> void:
		MetroMesh.box(col, xf, size, Color.WHITE)
		has_col = true


func _commit(name_: String, ch: Chunk) -> MeshInstance3D:
	var mesh := ch.vis.commit()
	if mesh.get_surface_count() == 0:
		return null
	var mi := MeshInstance3D.new()
	mi.name = name_
	mi.mesh = mesh
	add_child(mi)
	if ch.has_col and build_collision:
		var body := StaticBody3D.new()
		body.name = "Body"
		var cs := CollisionShape3D.new()
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(ch.col.commit().get_faces())
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)
	return mi


func _frame(l: MetroData.Line, s: float, lateral: float, y: float) -> Transform3D:
	var p := l.offset_point(s, lateral)
	return MetroMesh.frame(Vector3(p.x, y, p.y), l.tangent_at(s))


func _build_structure(l: MetroData.Line) -> void:
	var ry := data.rail_y
	var deck_top := ry - 0.25
	var deck_w := l.deck.y - l.deck.x
	var deck_mid := (l.deck.x + l.deck.y) * 0.5
	var chunks := {}
	var step := 6.0
	var s := 0.0
	while s < l.length - 0.01:
		var seg := minf(step, l.length - s)
		var sm := s + seg * 0.5
		var key := int(sm / CHUNK)
		if not chunks.has(key):
			chunks[key] = Chunk.new()
		var ch: Chunk = chunks[key]
		var hole := _ramp_hole(l, sm)
		# Deck slab (split around a station's ramp opening) and its edge girders.
		if hole:
			var hw := RAMP_WIDTH * 0.5 + 0.1
			ch.add("deck", _frame(l, sm, (l.deck.x - hw) * 0.5, deck_top - 0.15), Vector3(seg + 0.02, 0.3, -hw - l.deck.x), true)
			ch.add("deck", _frame(l, sm, (hw + l.deck.y) * 0.5, deck_top - 0.15), Vector3(seg + 0.02, 0.3, l.deck.y - hw), true)
		else:
			ch.add("deck", _frame(l, sm, deck_mid, deck_top - 0.15), Vector3(seg + 0.02, 0.3, deck_w), true)
		for e in [l.deck.x, l.deck.y]:
			ch.add("girder", _frame(l, sm, e, deck_top - 0.6), Vector3(seg + 0.02, 1.2, 0.25))
		for t in l.tracks:
			for g in [-1.0, 1.0]:
				ch.add("girder", _frame(l, sm, t + g * 0.9, deck_top - 0.85), Vector3(seg + 0.02, 0.9, 0.2), false, Color(0.7, 0.7, 0.7))
			ch.add("track_bed", _frame(l, sm, t, deck_top + 0.04), Vector3(seg + 0.02, 0.08, 2.7))
			for r in [-0.72, 0.72]:
				ch.add("rail", _frame(l, sm, t + r, ry - 0.08), Vector3(seg + 0.02, 0.14, 0.09))
		# Edge railings, cut open exactly along a side platform.
		for e in [l.deck.x, l.deck.y]:
			var inward := 0.15 if e < deck_mid else -0.15
			for piece in _railing_pieces(l, e, s, s + seg):
				var a: float = piece.x
				var b: float = piece.y
				var pm := (a + b) * 0.5
				var pl := b - a + 0.02
				ch.add("steel_dark", _frame(l, pm, e + inward, deck_top + 1.05), Vector3(pl, 0.07, 0.07))
				ch.add("steel_dark", _frame(l, pm, e + inward, deck_top + 0.45), Vector3(pl, 0.05, 0.05))
				ch.solid_only(_frame(l, pm, e + inward, deck_top + 0.6), Vector3(pl, 1.2, 0.1))
				ch.add("steel_dark", _frame(l, a, e + inward, deck_top + 0.55), Vector3(0.07, 1.1, 0.07))
		s += seg
	# End barriers where the structure runs off the map.
	for se in [0.5, l.length - 0.5]:
		var ch: Chunk = chunks.get(int(se / CHUNK), chunks.values()[0])
		ch.add("plain", _frame(l, se, deck_mid, deck_top + 0.75), Vector3(0.4, 1.5, deck_w), true, Color(0.75, 0.6, 0.2))
		var end_dir := 1.0 if se < 1.0 else -1.0
		_decal("sign_no_trespassing", _face_xf(l, se + end_dir * 0.25, deck_mid, deck_top + 0.9, 0.0, end_dir), 0.8)
	# Columns and cross beams.
	var cs := COLUMN_STEP * 0.5
	var n_col := 0
	while cs < l.length:
		if not _on_street(l, cs, 0.8):
			n_col += 1
			var ch: Chunk = chunks.get(int(cs / CHUNK), chunks.values()[0])
			var in_hole := _ramp_hole(l, cs) != null
			for e0 in [l.deck.x + 0.35, l.deck.y - 0.35]:
				var e := _column_lateral(l, cs, e0, signf(e0 - deck_mid))
				if is_nan(e):
					continue
				if not is_equal_approx(e, e0):
					# a beam out from the deck to a column standing past the curb
					ch.add("girder", _frame(l, cs, (e + e0) * 0.5, deck_top - 1.5), Vector3(0.5, 0.6, absf(e - e0) + 0.6), true)
				var p := l.offset_point(cs, e)
				var gy := ground(p.x, p.y) - 0.3
				columns.append(Vector3(p.x, gy + 0.3, p.y))
				var top := deck_top - 1.2
				var h := maxf(0.5, top - gy)
				ch.add("girder", _frame(l, cs, e, gy + h * 0.5), Vector3(0.55, h, 0.55), true)
				ch.add("column_base", _frame(l, cs, e, gy + 0.35), Vector3(0.9, 0.7, 0.9), true)
				_column_decals(l, cs, e, gy + 0.3, h, n_col, e > deck_mid)
			if not in_hole:
				ch.add("girder", _frame(l, cs, deck_mid, deck_top - 1.5), Vector3(0.5, 0.6, deck_w + 0.5))
				var mp := l.offset_point(cs, deck_mid)
				var bh := deck_top - 1.8 - ground(mp.x, mp.y)
				if bh > 3.0 and deck_w > 5.0:
					var ang := atan2(bh - 1.0, deck_w - 0.7)
					for sgn in [-1.0, 1.0]:
						var xf := _frame(l, cs, deck_mid, deck_top - 1.8 - bh * 0.5 + 0.5)
						xf.basis = xf.basis * Basis(Vector3.RIGHT, sgn * ang)
						ch.add("girder", xf, Vector3(0.12, 0.12, sqrt(pow(deck_w - 0.7, 2) + pow(bh - 1.0, 2))), false, Color(0.7, 0.7, 0.7))
		cs += COLUMN_STEP
	for key in chunks:
		_commit("Structure_%s_%d" % [l.id, key], chunks[key])


## Every so often a column gets a tag, a rust drip or a no-trespassing sign.
func _column_decals(l: MetroData.Line, s: float, lateral: float, base_y: float, h: float, n: int, outer_pos: bool) -> void:
	var out := 1.0 if outer_pos else -1.0
	var face := _face_xf(l, s, lateral + out * 0.29, 0.0, out)
	match n % 9:
		2:
			face.origin.y = base_y + 1.6
			_decal("graffiti_tag_%d" % (1 + (n / 9) % 3), face, 0.54)
		5:
			face.origin.y = base_y + 1.7
			_decal("sign_no_trespassing", face, 0.45)
		7:
			face.origin.y = base_y + h - 1.0
			_decal("grime_drip", face, 0.5)


## Transform that faces a decal across the line (side = +1/-1 lateral), or along it
## when along_dir is set (+1/-1 along s).
func _face_xf(l: MetroData.Line, s: float, lateral: float, y: float, side: float, along_dir := 0.0) -> Transform3D:
	var p := l.offset_point(s, lateral)
	var t := l.tangent_at(s)
	var out: Vector3
	if along_dir != 0.0:
		out = Vector3(t.x, 0, t.y) * along_dir
	else:
		out = Vector3(-t.y, 0, t.x) * side
	if along_dir == 0.0 and side == 0.0:
		out = Vector3(t.x, 0, t.y)
	return Transform3D(Basis.looking_at(-out, Vector3.UP), Vector3(p.x, y, p.y) + out * 0.02)


## A flat picture (decal texture) facing +Z of xf, `width` meters wide.
func _decal(name_: String, xf: Transform3D, width: float, parent: Node = null) -> Sprite3D:
	var tex := MetroMaterials.decal(name_)
	if tex == null:
		return null
	var sp := Sprite3D.new()
	sp.texture = tex
	sp.pixel_size = width / float(tex.get_width())
	sp.shaded = true
	sp.double_sided = false
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else self).add_child(sp)
	if parent:
		sp.transform = xf
	else:
		sp.global_transform = xf
	return sp


func _model(name_: String, xf: Transform3D, parent: Node = null) -> Node3D:
	var ps := MetroMaterials.model(name_)
	if ps == null:
		return null
	var n: Node3D = ps.instantiate()
	(parent if parent else self).add_child(n)
	if parent:
		n.transform = xf
	else:
		n.global_transform = xf
	return n


# ---------------------------------------------------------------- stations

func _build_station(st: MetroData.Station) -> void:
	var l := data.line(st.line_id)
	var ch := Chunk.new()
	var py := data.platform_y()
	var deck_top := data.rail_y - 0.25
	var s0 := minf(st.s_platform_start, st.s_platform_start + st.platform_len * st.dir)
	var s1 := maxf(st.s_platform_start, st.s_platform_start + st.platform_len * st.dir)
	var smid := (s0 + s1) * 0.5
	var lat_mid := (st.lateral.x + st.lateral.y) * 0.5
	var lat_w := st.lateral.y - st.lateral.x
	var plen := s1 - s0
	var line_logo := "logo_rust_line" if l.id == "rust" else "logo_packers_shuttle"
	# Platform slab, tactile edges, far-end railing.
	var base := deck_top - 0.3 if st.kind == "island" else py - 0.5
	ch.add("platform", _frame(l, smid, lat_mid, (base + py) * 0.5), Vector3(plen, py - base, lat_w), true)
	var track_edges: Array[float] = []
	if st.kind == "island":
		track_edges = [st.lateral.x + 0.3, st.lateral.y - 0.3]
	else:
		track_edges = [st.lateral.y - 0.3 if l.door_side[0] < 0 else st.lateral.x + 0.3]
	for e in track_edges:
		ch.add("edge", _frame(l, smid, e, py + 0.006), Vector3(plen, 0.012, 0.6))
	var far := st.s_platform_start + st.platform_len * st.dir
	ch.add("steel_dark", _frame(l, far - st.dir * 0.1, lat_mid, py + 0.55), Vector3(0.1, 1.1, lat_w), true)
	_decal("route_map_strip", _face_xf(l, far - st.dir * 0.17, lat_mid, py + 1.6, 0.0, -st.dir), minf(lat_w - 0.4, 2.6))
	if st.kind == "side":
		var outer := st.lateral.x if l.door_side[0] < 0 else st.lateral.y
		var inward := 0.08 if outer < lat_mid else -0.08
		ch.add("steel_dark", _frame(l, smid, outer + inward, py + 1.05), Vector3(plen, 0.07, 0.07))
		ch.solid_only(_frame(l, smid, outer + inward, py + 0.6), Vector3(plen, 1.2, 0.1))
		var k := s0
		while k <= s1:
			ch.add("steel_dark", _frame(l, k, outer + inward, py + 0.55), Vector3(0.07, 1.1, 0.07))
			k += 3.0
		k = s0 + 3.0
		while k < s1:
			var p := l.offset_point(k, lat_mid)
			var gy := ground(p.x, p.y)
			ch.add("girder", _frame(l, k, lat_mid, (gy + py - 0.5) * 0.5), Vector3(0.4, py - 0.5 - gy, 0.4), true)
			k += 12.0
	# Canopy over the middle of the platform, with hanging lamps.
	var can_len := minf(plen - 8.0, 40.0)
	var can_y := py + 3.1
	ch.add("canopy", _frame(l, smid, lat_mid, can_y), Vector3(can_len, 0.18, lat_w + 0.6))
	ch.add("steel_dark", _frame(l, smid, lat_mid, can_y + 0.2), Vector3(can_len - 0.4, 0.2, lat_w - 0.2))
	for side in [-1.0, 1.0]:
		ch.add("plain", _frame(l, smid, lat_mid + side * (lat_w * 0.5 + 0.3), can_y - 0.25), Vector3(can_len, 0.45, 0.06), false, l.color)
	var post := smid - can_len * 0.5 + 2.0
	while post <= smid + can_len * 0.5 - 1.9:
		ch.add("steel_dark", _frame(l, post, lat_mid, py + 1.55), Vector3(0.22, 3.1, 0.22), true)
		_model("platform_light", _frame(l, post + 4.0, lat_mid, can_y - 0.85))
		post += 8.0
	# Benches and trash cans.
	for bs in [smid + 4.0, smid - 12.0]:
		var bx := _frame(l, bs, lat_mid, py)
		_model("platform_bench", bx)
		ch.solid_only(_frame(l, bs, lat_mid, py + 0.45), Vector3(2.4, 0.9, 0.6))
		_model("trash_can", _frame(l, bs + 2.0, lat_mid, py))
		ch.solid_only(_frame(l, bs + 2.0, lat_mid, py + 0.45), Vector3(0.6, 0.9, 0.6))
	# Posters on the canopy posts facing each other along the platform.
	var ad := 0
	for ps in [smid - 6.0, smid + 10.0]:
		for side in [-1.0, 1.0]:
			_decal("poster_ad_%d" % (1 + (ad + st.id.length()) % 4), _face_xf(l, ps, lat_mid + side * 0.12, py + 1.5, side), 0.8)
			ad += 1
	# Glowing strips under the canopy.
	var glow := SurfaceTool.new()
	glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-0.3, 0.3]:
		MetroMesh.box(glow, _frame(l, smid, lat_mid + side * lat_w, can_y - 0.12), Vector3(can_len - 2.0, 0.05, 0.2), Color.WHITE)
	# Ramp from the street up to the platform's near end.
	var lat_r := 0.0 if st.kind == "island" else lat_mid
	var e2 := l.offset_point(st.s_entrance, lat_r)
	var gy := ground(e2.x, e2.y)
	var a := Vector3(e2.x, gy, e2.y)
	var t2 := l.offset_point(st.s_platform_start, lat_r)
	var b := Vector3(t2.x, py, t2.y)
	var run := a.distance_to(b)
	var along := (b - a).normalized()
	var flat := Vector3(along.x, 0, along.z).normalized()
	var lat_v := flat.cross(Vector3.UP).normalized()
	var ramp_basis := Basis(along, lat_v.cross(along).normalized(), lat_v)
	var mid := (a + b) * 0.5 - ramp_basis.y * 0.15
	ch.add("platform", Transform3D(ramp_basis, mid), Vector3(run + 0.6, 0.3, RAMP_WIDTH), true)
	var steps := int(ceilf((py - gy) / 0.19))
	var flat_run := Vector2(b.x - a.x, b.z - a.z).length()
	var step_basis := Basis(lat_v, Vector3.UP, -flat)
	for k in steps:
		var f := (k + 0.5) / float(steps)
		var y := gy + (py - gy) * (k + 1) / float(steps)
		var at := a.lerp(b, f)
		ch.add("stairs", Transform3D(step_basis, Vector3(at.x, y - 0.1, at.z)), Vector3(RAMP_WIDTH - 0.1, 0.2, flat_run / steps + 0.02))
	for side in [-1.0, 1.0]:
		var off: Vector3 = lat_v * side * (RAMP_WIDTH * 0.5 + 0.08)
		ch.add("brick", Transform3D(ramp_basis, mid + off + ramp_basis.y * 0.85), Vector3(run + 0.6, 1.7, 0.16), true)
		ch.add("steel_dark", Transform3D(ramp_basis, mid + off + ramp_basis.y * 1.72), Vector3(run + 0.6, 0.08, 0.26))
		# a poster on each ramp wall, facing the stairs
		# The wall is 0.16 thick around `off`: the poster sits just off its inner face.
		var inward: Vector3 = -lat_v * side
		var pa := a.lerp(b, 0.55) + off + inward * (0.08 + 0.02) + Vector3.UP * 1.4
		_decal("poster_ad_%d" % (1 + (st.id.length() + (2 if side > 0 else 0)) % 4), Transform3D(Basis.looking_at(-inward, Vector3.UP), pa), 0.7)
	# +Z faces back up the ramp, toward riders coming off the platform.
	_decal("sign_exit", Transform3D(Basis.looking_at(-flat, Vector3.UP), b - flat * 0.4 + Vector3.UP * 2.6), 1.6)
	# Street-level entrance house: brick, a name board, logos, fare machine and gates.
	var dir_v := flat * -1.0  # toward the street
	var front := a + dir_v * 2.2
	var hb := Basis(flat, Vector3.UP, lat_v)
	var house_len := 6.5
	var hc := a + flat * (house_len * 0.5 - 2.2)
	for side in [-1.0, 1.0]:
		ch.add("brick", Transform3D(hb, hc + lat_v * side * 2.15 + Vector3.UP * 2.1), Vector3(house_len, 4.2, 0.3), true)
		var outside: Vector3 = lat_v * side
		_decal("logo_metro_rail", Transform3D(Basis.looking_at(-outside, Vector3.UP), hc + outside * 2.32 + Vector3.UP * 2.6 - flat * 1.2), 1.3)
		_decal("graffiti_tag_%d" % (1 + (st.id.length() + int(side + 1.0)) % 3), Transform3D(Basis.looking_at(-outside, Vector3.UP), hc + outside * 2.32 + Vector3.UP * 0.9 + flat * 1.4), 1.6)
	ch.add("steel_dark", Transform3D(hb, hc + Vector3.UP * 4.35), Vector3(house_len + 0.4, 0.3, 4.9), true)
	ch.add("plain", Transform3D(hb, front + Vector3.UP * 3.75), Vector3(0.3, 0.9, 4.6), true, Color(0.12, 0.12, 0.13))
	ch.add("floor", Transform3D(hb, a + flat * 0.2 + Vector3.UP * 0.02), Vector3(5.0, 0.04, 4.0))
	var face := Basis.looking_at(-dir_v, Vector3.UP)
	_decal("sign_station_blank", Transform3D(face, front + Vector3.UP * 3.75 + dir_v * 0.16), 4.5)
	_decal(line_logo, Transform3D(face, front + Vector3.UP * 3.8 + dir_v * 0.17 - lat_v * 1.75), 0.62)
	_decal("sign_to_trains", Transform3D(face, a + flat * 1.0 + Vector3.UP * 3.0), 2.0)
	var inner_wall: Vector3 = -lat_v
	_decal("sign_fare", Transform3D(Basis.looking_at(-inner_wall, Vector3.UP), a + lat_v * 1.99 - flat * 1.1 + Vector3.UP * 1.9), 1.5)
	_model("fare_machine", Transform3D(Basis.looking_at(lat_v, Vector3.UP), a - lat_v * 1.65 - flat * 1.2))
	ch.solid_only(Transform3D(hb, a - lat_v * 1.65 - flat * 1.2 + Vector3.UP * 0.86), Vector3(0.6, 1.72, 0.6))
	for side in [-1.0, 1.0]:
		MetroMesh.box(glow, Transform3D(hb, front + lat_v * side * 1.6 + Vector3.UP * 3.2 + flat * 0.3), Vector3(0.1, 0.1, 0.6), Color.WHITE)
	_commit("Station_%s" % st.id, ch)
	var gm := glow.commit()
	if gm.get_surface_count() > 0:
		gm.surface_set_material(0, _glow)
		var gmi := MeshInstance3D.new()
		gmi.name = "Station_%s_Lights" % st.id
		gmi.mesh = gm
		gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(gmi)
	# Station name over the entrance and on the canopy.
	_sign(st.name.to_upper(), Transform3D(face, front + Vector3.UP * 3.82 + dir_v * 0.19), 64, Color.WHITE)
	_sign(l.name, Transform3D(face, front + Vector3.UP * 3.5 + dir_v * 0.19), 30, Color(1, 0.9, 0.8))
	for side in [-1.0, 1.0]:
		var sp := l.offset_point(smid, lat_mid + side * (lat_w * 0.5 + 0.34))
		var tn := l.tangent_at(smid)
		var out: Vector3 = Vector3(-tn.y, 0, tn.x) * side
		for flip in [1.0, -1.0]:
			var o: Vector3 = out * flip
			var bxf := Transform3D(Basis.looking_at(-o, Vector3.UP), Vector3(sp.x, can_y - 0.25, sp.y) + o * 0.03)
			_decal("sign_station_blank", bxf, 2.6)
			_sign(st.name.to_upper(), Transform3D(bxf.basis, bxf.origin + o * 0.01), 56, Color.WHITE)
	# Fare gate just inside the entrance.
	var gate := FareGate.new()
	gate.name = "Gate_%s" % st.id
	gate.line = self
	gate.station_name = st.name
	add_child(gate)
	gate.global_transform = Transform3D(hb, a + flat * 0.6)
	gate.setup(4.0, l.color)
	gates.append({"gate": gate, "station": st.id})
	# Lights for the night.
	for f in [-0.35, 0.0, 0.35]:
		var lp := l.offset_point(smid + f * can_len, lat_mid)
		_light(Vector3(lp.x, can_y - 0.4, lp.y), 13.0)
	_light(front + Vector3.UP * 3.0 + dir_v * 0.8, 9.0)


func _sign(text: String, xf: Transform3D, size: int, col: Color) -> void:
	var lb := Label3D.new()
	lb.text = text
	lb.font_size = size
	lb.pixel_size = 0.006
	lb.outline_size = 6
	lb.outline_modulate = Color(0, 0, 0, 0.6)
	lb.modulate = col
	lb.double_sided = false
	lb.transform = xf
	add_child(lb)


func _light(at: Vector3, rng: float) -> void:
	var o := OmniLight3D.new()
	o.light_color = Color(1.0, 0.88, 0.7)
	o.light_energy = 1.6
	o.omni_range = rng
	o.shadow_enabled = false
	o.distance_fade_enabled = true
	o.distance_fade_begin = 120.0
	o.distance_fade_length = 30.0
	o.visible = false
	add_child(o)
	o.global_position = at
	_lights.append(o)


func set_night_amount(amount: float) -> void:
	var on := amount > 0.45
	for o in _lights:
		o.visible = on
	_glow.emission_energy_multiplier = 2.2 * smoothstep(0.2, 0.6, amount) + 0.15
