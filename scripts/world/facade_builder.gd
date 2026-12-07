class_name FacadeBuilder
extends RefCounted
## Dresses building footprints from the map JSON with modular wall pieces.
##
## Each footprint edge is split into wall modules (one per floor and per module width),
## stretched slightly so a whole number of modules fits the edge. Pieces are batched into one
## MultiMeshInstance3D per piece per chunk, so a block of 100 buildings costs a few dozen draw
## calls instead of thousands. Flat roofs, gable roofs and collision come from the plain
## massing geometry in MapBuilder.

## Piece sets (only the Quaternius Downtown City MegaKit so far). Paths are relative to `dir`. `front` is the local axis the outside of a wall
## piece faces (+1 = +Z, -1 = -Z). `w`/`h` are module size in meters after `scale`.
const KITS := {
	"quaternius": {
		"dir": "res://assets/quaternius/downtown/",
		"scale": 1.0, "w": 2.0, "h": 3.0, "front": 1, "depth": 0.0,
		"styles": {
			"brick": {
				"plain": ["Brick_Plain_3", "Brick_Plain_3_noWear"],
				"window": ["Brick_Window_Square_Single", "Brick_Window_Trim_Single", "Brick_Window_Trim"],
				"ground": ["Brick_BottomTrim"],
				"door": ["DoorFrame_Wooden", "Door_1"],
				"top": "Cornice_Brick_Center",
				"base": "Brick_Plain_1",
			},
			"greystone": {
				"plain": ["Trim_Plain_3"],
				"window": ["Trim_Window"],
				"ground": ["Trim_FirstFloor_Wall"],
				"door": ["DoorFrame_Trim", "Door_3"],
				"top": "Cornice_Trim_Center",
				"base": "Brick_Plain_1",
			},
			"store": {
				"plain": ["Brick_Plain_3"],
				"window": ["Brick_Window_Square_Single", "Brick_Window_Trim_Single"],
				"ground": ["Metal_FirstFloor_Window", "Metal_FirstFloor_Window", "Metal_FirstFloor_Wall"],
				"door": ["DoorFrame_Metal_Single", "Door_2"],
				"top": "Cornice_Metal_Center",
				"base": "Metal_Plain_1",
			},
			"industrial": {
				"plain": ["Metal_Plain_3", "Metal_Plain_3", "Metal_Plain_3"],
				"window": ["Metal_Window_Half"],
				"ground": ["Metal_Plain_3"],
				"door": ["DoorFrame_Metal_Single", "Door_2"],
				"top": "Cornice_Metal_Center",
				"base": "Metal_Plain_1",
			},
		},
	},
}

var kit: Dictionary
var _pieces := {} ## name -> Array of [Mesh, Transform3D]
var _batches := {} ## "chunk|piece|i" -> Array[Transform3D]
var _batch_mesh := {}
var instance_count := 0


func _init(kit_name: String) -> void:
	kit = KITS[kit_name]


func _piece(piece_name: String) -> Array:
	if _pieces.has(piece_name):
		return _pieces[piece_name]
	var out := []
	var path: String = kit.dir + piece_name + kit.get("ext", ".gltf")
	var ps: PackedScene = load(path)
	if ps == null:
		push_warning("FacadeBuilder: missing %s" % path)
	else:
		var root := ps.instantiate()
		_collect(root, Transform3D.IDENTITY, out)
		root.free()
	_pieces[piece_name] = out
	return out


func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		out.append([(n as MeshInstance3D).mesh, t])
	for c in n.get_children():
		_collect(c, t, out)


## Queues one piece. `xf` maps the piece's local space (module along +X, up +Y, out = front).
func place(chunk: Vector2i, piece_name: String, xf: Transform3D) -> void:
	if piece_name.is_empty():
		return
	var parts := _piece(piece_name)
	for i in parts.size():
		var key := "%d_%d|%s|%d" % [chunk.x, chunk.y, piece_name, i]
		if not _batches.has(key):
			_batches[key] = []
			_batch_mesh[key] = parts[i][0]
		_batches[key].append(xf * (parts[i][1] as Transform3D))
	instance_count += 1


## Walls for one building. `fronts` marks edges that face a street (door / storefront side).
func dress(chunk: Vector2i, poly: PackedVector2Array, ccw: bool, y0: float, wall_h: float,
		style_name: String, fronts: Array, storefront: bool, seed_i: int) -> void:
	var st: Dictionary = kit.styles[style_name]
	var s: float = kit.scale
	var mw: float = kit.w
	var mh: float = kit.h
	var floors := maxi(1, roundi(wall_h / mh))
	var sy := wall_h / (floors * mh)
	var n := poly.size()
	var door_done := false
	for k in n:
		var a := poly[k]
		var c := poly[(k + 1) % n]
		var d := c - a
		var length := d.length()
		if length < 0.6:
			continue
		var out2 := Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)
		out2 = out2.normalized()
		# Basis: x along the edge, y up, z = out. x cross y must equal z, else walk the edge backwards.
		var dir := d / length
		var x3 := Vector3(dir.x, 0, dir.y)
		var z3 := Vector3(out2.x, 0, out2.y)
		var start := a
		if x3.cross(Vector3.UP).dot(z3) < 0.0:
			x3 = -x3
			start = c
		var front_face: float = kit.front
		var count := maxi(1, roundi(length / mw))
		var sx := length / (count * mw)
		var is_front: bool = fronts[k]
		var door_at := count / 2 if is_front and not door_done else -1
		if door_at >= 0:
			door_done = true
		# A kit whose walls face -Z is turned half a turn (not mirrored, which would flip culling).
		var bx := x3 * front_face
		var bz := z3 * front_face
		var basis := Basis(bx * s * sx, Vector3.UP * s * sy, bz * s)
		for m in count:
			var mid := Vector2(start.x, start.y) + Vector2(x3.x, x3.z) * (m + 0.5) * mw * sx
			var h_seed := seed_i + k * 31 + m * 7
			for f in floors:
				var pos := Vector3(mid.x, y0 + f * mh * sy, mid.y)
				var xf := Transform3D(basis, pos)
				var pick: String
				if f == 0:
					if m == door_at:
						for p in st.door:
							place(chunk, p, xf)
						continue
					if is_front and storefront:
						pick = st.ground[h_seed % st.ground.size()]
					elif is_front or h_seed % 3 != 0:
						pick = st.window[h_seed % st.window.size()]
					else:
						pick = st.ground[h_seed % st.ground.size()]
				else:
					var windowed := is_front or (h_seed + f) % 3 != 0
					pick = st.window[(h_seed + f) % st.window.size()] if windowed else st.plain[(h_seed + f) % st.plain.size()]
				place(chunk, pick, xf)
			# foundation strip below the first floor so sloped ground never shows a gap
			if not st.base.is_empty():
				var bxf := Transform3D(Basis(bx * s * sx, Vector3.UP * s * 0.8, bz * s),
						Vector3(mid.x, y0 - 0.8, mid.y))
				place(chunk, st.base, bxf)
			if not st.top.is_empty():
				var txf := Transform3D(Basis(bx * s * sx, Vector3.UP * s * 0.6, bz * s),
						Vector3(mid.x, y0 + wall_h, mid.y))
				place(chunk, st.top, txf)


## Adds the batched pieces under `parent` as MultiMeshInstance3D nodes.
func commit(parent: Node3D, visibility_end: float) -> int:
	var nodes := 0
	for key in _batches:
		var xfs: Array = _batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _batch_mesh[key]
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = (key as String).replace("|", "_")
		mmi.multimesh = mm
		if visibility_end > 0.0:
			mmi.visibility_range_end = visibility_end
			mmi.visibility_range_end_margin = 20.0
		parent.add_child(mmi)
		nodes += 1
	_batches.clear()
	return nodes
