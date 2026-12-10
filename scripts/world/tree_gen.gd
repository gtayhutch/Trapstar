class_name TreeGen
extends RefCounted
## Procedural Chicago trees: a bark-textured trunk and branch skeleton grown from species
## settings, with leaf-cluster cards (alpha cut-out) at the branch tips.
##
## Every mesh is one surface with one shared material, so a MultiMesh batch is one draw call.
## Vertex COLOR.a marks leaves (1) and bark (0). Leaves: r = crown occlusion, g = flutter
## weight, b = per-card random. Bark: rgb = species bark tint. UV2.x = bark layer,
## UV2.y = card kind (0 crown leaves, 1 fallen leaves on the ground, 2 weeds at the base).
## Meshes are built at REF_H metres tall; TreePlanter scales them to the lidar height.

const REF_H := 12.0
const LEAF_ATLAS := "res://assets/textures/trees/leaf_atlas.webp"
const BARK_ALBEDO := "res://assets/textures/trees/bark_albedo.webp"
const BARK_NORMAL := "res://assets/textures/trees/bark_normal.webp"
## Leaf atlas cells (4 x 4, Garrison's art, packed by tools/trees/process_tree_art.py).
enum Cell { LOCUST, LOCUST_B, SILVER, SILVER_B, NORWAY, NORWAY_B, ELM, ELM_B, LINDEN, PEAR, ASH,
	HEAVEN, COTTONWOOD, FALLEN, WEEDS, PRIVET }
## Bark texture array layers.
enum Bark { FURROWED, SHAGGY, SMOOTH, DEEP, GRIME }

## Chicago street, yard and lot trees, roughly as common as in the city's tree inventory.
## trunk: share of the height before the first fork. spread: main branch angle from vertical
## (degrees). mains: branches at the fork. leader: the trunk keeps going up as a central stem.
## droop: how much branch tips sag. width: crown width / height. card: leaf card size (m) at
## REF_H. density: leaf cards per metre of twig. fall: autumn colour, 0 yellow .. 1 red.
## heights: [min, max] lidar height it suits. leaves: atlas cells, mixed card by card.
## bark_layer: bark texture. weeds: weed cards around the base (lots and alleys).
const SPECIES := {
	"honey_locust": {"fall": 0.0, "weight": 16, "leaves": [Cell.LOCUST, Cell.LOCUST_B], "bark_layer": Bark.FURROWED, "tint": Color(0.95, 0.95, 0.9),
		"bark": Color(1, 1, 1), "trunk": 0.32, "spread": 42, "mains": 4, "leader": false,
		"droop": 0.25, "width": 0.95, "card": 1.5, "density": 1.4, "heights": [4, 20]},
	"silver_maple": {"fall": 0.25, "weight": 14, "leaves": [Cell.SILVER, Cell.SILVER_B], "bark_layer": Bark.SHAGGY, "tint": Color(1, 1, 1),
		"bark": Color(1, 1, 1), "trunk": 0.22, "spread": 28, "mains": 3, "leader": false,
		"droop": 0.35, "width": 0.85, "card": 1.6, "density": 1.9, "heights": [6, 30]},
	"norway_maple": {"fall": 0.1, "weight": 12, "leaves": [Cell.NORWAY, Cell.NORWAY_B], "bark_layer": Bark.FURROWED, "tint": Color(0.92, 0.95, 0.95),
		"bark": Color(0.85, 0.85, 0.85), "trunk": 0.3, "spread": 52, "mains": 5, "leader": false,
		"droop": 0.15, "width": 1.0, "card": 1.5, "density": 2.6, "heights": [4, 18]},
	"elm": {"fall": 0.15, "weight": 12, "leaves": [Cell.ELM, Cell.ELM_B], "bark_layer": Bark.GRIME, "tint": Color(0.95, 0.97, 0.95),
		"bark": Color(1, 1, 1), "trunk": 0.38, "spread": 30, "mains": 4, "leader": false,
		"droop": 0.55, "width": 0.9, "card": 1.5, "density": 2.0, "heights": [6, 30]},
	"linden": {"fall": 0.05, "weight": 10, "leaves": [Cell.LINDEN], "bark_layer": Bark.GRIME, "tint": Color(0.95, 1, 0.95),
		"bark": Color(1.05, 1.05, 1.05), "trunk": 0.18, "spread": 62, "mains": 7, "leader": true,
		"droop": 0.2, "width": 0.65, "card": 1.4, "density": 2.6, "heights": [4, 20]},
	"callery_pear": {"fall": 0.9, "weight": 9, "leaves": [Cell.PEAR], "bark_layer": Bark.SMOOTH, "tint": Color(1, 1, 1),
		"bark": Color(0.62, 0.62, 0.62), "trunk": 0.2, "spread": 22, "mains": 6, "leader": true,
		"droop": 0.05, "width": 0.6, "card": 1.3, "density": 2.8, "heights": [3, 12]},
	"ash": {"fall": 0.6, "weight": 7, "leaves": [Cell.ASH], "bark_layer": Bark.FURROWED, "tint": Color(0.95, 0.97, 0.95),
		"bark": Color(1.1, 1.1, 1.1), "trunk": 0.3, "spread": 38, "mains": 4, "leader": true,
		"droop": 0.2, "width": 0.75, "card": 1.6, "density": 1.8, "heights": [5, 22]},
	"tree_of_heaven": {"fall": 0.05, "weight": 8, "leaves": [Cell.HEAVEN], "bark_layer": Bark.SMOOTH, "tint": Color(0.95, 0.95, 0.92),
		"bark": Color(0.75, 0.74, 0.72), "trunk": 0.45, "spread": 45, "mains": 3, "leader": false,
		"droop": 0.1, "width": 0.8, "card": 2.0, "density": 1.0, "weeds": true, "heights": [3, 16]},
	"cottonwood": {"fall": 0.0, "weight": 6, "leaves": [Cell.COTTONWOOD], "bark_layer": Bark.DEEP, "tint": Color(0.95, 0.97, 0.95),
		"bark": Color(1, 1, 1), "trunk": 0.35, "spread": 32, "mains": 4, "leader": true,
		"droop": 0.3, "width": 0.75, "card": 1.8, "density": 1.7, "weeds": true, "heights": [12, 30]},
}

static var _mat: ShaderMaterial


## A tree mesh. lod 0 = full detail (~2-3k triangles), lod 1 = far (trunk, main limbs, a few
## big cards; a few hundred triangles).
static func build(species: String, seed_v: int, lod: int) -> ArrayMesh:
	var sp: Dictionary = SPECIES[species]
	var g := _Grower.new()
	g.sp = sp
	g.lod = lod
	g.rng.seed = hash(species) ^ (seed_v * 7919)
	g.grow()
	var mesh := g.commit()
	mesh.surface_set_material(0, material())
	return mesh


## Largest horizontal reach of a mesh, so the planter can match lidar crown widths.
static func crown_radius(mesh: Mesh) -> float:
	var a := mesh.get_aabb()
	return maxf(maxf(-a.position.x, a.end.x), maxf(-a.position.z, a.end.z))


static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://assets/shaders/tree.gdshader")
		_mat.set_shader_parameter("leaf_atlas", load(LEAF_ATLAS))
		_mat.set_shader_parameter("bark_albedo", load(BARK_ALBEDO))
		_mat.set_shader_parameter("bark_normal", load(BARK_NORMAL))
		_mat.set_shader_parameter("ref_height", REF_H)
	return _mat


class _Grower:
	var sp: Dictionary
	var lod := 0
	var rng := RandomNumberGenerator.new()
	var st := SurfaceTool.new()
	var cards: Array = [] ## [attach point, branch direction]
	var bark_col := Color(1, 1, 1, 0)
	var bark_layer := 0.0

	func grow() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		bark_col = sp.bark
		bark_col.a = 0.0
		bark_layer = float(sp.bark_layer)
		var h := REF_H
		var trunk_len: float = h * sp.trunk * rng.randf_range(0.9, 1.1)
		var r0 := h * 0.021
		var lean := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * 0.04
		var dir := (Vector3.UP + lean).normalized()
		var top := _branch(Vector3.ZERO, dir, trunk_len, r0, r0 * 0.78, 0, 0.0)
		# main limbs from the fork, evenly around with jitter
		var mains: int = sp.mains
		var spread := deg_to_rad(float(sp.spread))
		var phase := rng.randf() * TAU
		var crown_h := h - trunk_len
		for k in mains:
			var ang: float = phase + TAU * (k + rng.randf_range(-0.25, 0.25)) / mains
			var tilt := spread * rng.randf_range(0.75, 1.15)
			var d := Vector3(sin(tilt) * cos(ang), cos(tilt), sin(tilt) * sin(ang))
			var length := crown_h * rng.randf_range(0.6, 0.78) / maxf(cos(tilt) * 0.6 + 0.4, 0.5)
			var at: Vector3 = top - dir * rng.randf_range(0.0, trunk_len * 0.15) if k > 0 else top
			_limb(at, d, length, r0 * 0.62, 1)
		if sp.leader:
			_limb(top, dir, crown_h * 0.88, r0 * 0.7, 1)
		_emit_cards()
		_emit_ground()

	## A main limb or sub-branch: a tube, then side branches along it (depth 1..3).
	func _limb(at: Vector3, d: Vector3, length: float, r: float, depth: int) -> void:
		var max_depth := 3 if lod == 0 else 2
		var end := _branch(at, d, length, r, r * (0.45 if depth < 3 else 0.25), depth, sp.droop)
		if depth >= max_depth:
			_leaves_along(at, end, d)
			return
		var kids := (4 if depth == 1 else 3) if lod == 0 else 3
		for k in kids:
			var t: float = rng.randf_range(0.35, 1.0) if k > 0 else 1.0
			var p := at.lerp(end, t)
			var side := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 0.6), rng.randf_range(-1, 1))
			var out := Vector3(d.x, 0, d.z).normalized() * 0.6
			var nd := (d * 0.8 + side.normalized() * 0.8 + out).normalized()
			_limb(p, nd, length * rng.randf_range(0.45, 0.62), r * (0.5 if depth == 1 else 0.38), depth + 1)
		if lod == 1 or depth >= 1:
			_leaves_along(at.lerp(end, 0.45), end, d)

	## Leaf card attach points along the outer part of a twig.
	func _leaves_along(a: Vector3, b: Vector3, d: Vector3) -> void:
		var length := a.distance_to(b)
		var n := maxi(1, roundi(length * float(sp.density) * 2.6 * (0.35 if lod == 1 else 1.0)))
		for k in n:
			var t := rng.randf_range(0.3, 1.08)
			cards.append([a.lerp(b, t), d])

	## A tapered tube along a gently curving path. Returns the tip.
	func _branch(a: Vector3, d: Vector3, length: float, r_a: float, r_b: float, depth: int, droop: float) -> Vector3:
		var segs: int = ([5, 4, 3, 2] as Array)[depth] if lod == 0 else 2
		var sides: int = ([8, 6, 4, 3] as Array)[depth] if lod == 0 else ([6, 4, 3, 3] as Array)[depth]
		var pts: Array[Vector3] = [a]
		var p := a
		var dir := d
		for s in segs:
			var t := float(s + 1) / segs
			dir = (dir + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * 0.12
					+ Vector3.DOWN * droop * t * 0.35 + Vector3.UP * 0.04).normalized()
			p += dir * length / segs
			pts.append(p)
		# rings
		var rings: Array = []
		var v_len := 0.0
		var reps := maxf(1.0, roundf(TAU * r_a / 0.9))
		var u := Vector3.ZERO
		for i in pts.size():
			var t := float(i) / (pts.size() - 1)
			var fwd := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
			# Carry the ring's frame along the branch (parallel transport) so the
			# rings never twist when the branch bends past a fixed reference axis.
			var carried := u - fwd * u.dot(fwd)
			if i == 0 or carried.length_squared() < 1e-6:
				var ref := Vector3.RIGHT if absf(fwd.x) < 0.9 else Vector3.FORWARD
				u = fwd.cross(ref).normalized()
			else:
				u = carried.normalized()
			var w := fwd.cross(u)
			var r := lerpf(r_a, r_b, t)
			if depth == 0 and i == 0:
				r *= 1.25 # root flare
			if i > 0:
				v_len += pts[i].distance_to(pts[i - 1])
			var ring := []
			for k in sides + 1:
				var ang := TAU * k / sides
				var nrm := (u * cos(ang) + w * sin(ang))
				ring.append([pts[i] + nrm * r, nrm, Vector2(reps * k / sides, -v_len / 1.1)])
			rings.append(ring)
		for i in rings.size() - 1:
			for k in sides:
				var a0: Array = rings[i][k]
				var a1: Array = rings[i][k + 1]
				var b0: Array = rings[i + 1][k]
				var b1: Array = rings[i + 1][k + 1]
				_v(a0); _v(b0); _v(a1)
				_v(a1); _v(b0); _v(b1)
		return p

	func _v(v: Array) -> void:
		st.set_color(bark_col)
		st.set_uv2(Vector2(bark_layer, 0.0))
		st.set_normal(v[1])
		st.set_uv(v[2])
		st.add_vertex(v[0])

	func _emit_cards() -> void:
		if cards.is_empty():
			return
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for c in cards:
			lo = lo.min(c[0])
			hi = hi.max(c[0])
		var center := (lo + hi) * 0.5
		var ext := ((hi - lo) * 0.5).max(Vector3.ONE * 0.5)
		# squash the crown to the species' width/height ratio around its centre
		var want_r := REF_H * float(sp.width) * 0.5
		var cur_r := maxf(ext.x, ext.z)
		var cells: Array = sp.leaves
		var size: float = sp.card * (2.2 if lod == 1 else 1.35)
		for c in cards:
			var p: Vector3 = c[0]
			var off := p - center
			off.x *= clampf(want_r / cur_r, 0.75, 1.4)
			off.z *= clampf(want_r / cur_r, 0.75, 1.4)
			p = center + off
			var outward := (off / ext).normalized()
			# card grows outward and up from the twig, random roll around that axis
			var up := ((c[1] as Vector3) * 0.5 + outward + Vector3.UP * 0.35
					+ Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 1), rng.randf_range(-1, 1)) * 0.5).normalized()
			var ref := Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT
			var side := up.cross(ref).normalized().rotated(up, rng.randf_range(-PI, PI))
			var s := size * rng.randf_range(0.8, 1.2)
			var a := p - side * s * 0.5
			var b := p + side * s * 0.5
			var a2 := a + up * s
			var b2 := b + up * s
			# soft "crown" normals: out from the crown centre, tipped up
			var n := (outward + Vector3.UP * 0.45).normalized()
			var depth := clampf(((p - center) / ext).length(), 0.0, 1.0)
			var ao := lerpf(0.62, 1.05, depth)
			_card(a, b, a2, b2, n, ao, cells[rng.randi() % cells.size()], 0.0)

	## A leaf card: a, b along the stem end, a2, b2 at the free end.
	func _card(a: Vector3, b: Vector3, a2: Vector3, b2: Vector3, n: Vector3, ao: float, cell: int, kind: float) -> void:
		var cu := float(cell % 4) * 0.25
		var cv := float(cell / 4) * 0.25
		var rnd := rng.randf()
		var flip := rng.randf() < 0.5
		var u0 := cu + (0.25 if flip else 0.0)
		var u1 := cu + (0.0 if flip else 0.25)
		var quad := [[a, Vector2(u0, cv + 0.25), 0.0], [b, Vector2(u1, cv + 0.25), 0.0],
				[a2, Vector2(u0, cv), 1.0], [b2, Vector2(u1, cv), 1.0]]
		for idx in [0, 2, 1, 1, 2, 3]:
			var q: Array = quad[idx]
			st.set_color(Color(ao, q[2] * (1.0 if kind == 0.0 else 0.2), rnd, 1.0))
			st.set_normal(n)
			st.set_uv(q[1])
			st.set_uv2(Vector2(0.0, kind))
			st.add_vertex(q[0])

	## Fallen leaves on the ground under the crown (shown in fall and winter), and weed clumps
	## around the trunk for lot species.
	func _emit_ground() -> void:
		var want_r := REF_H * float(sp.width) * 0.45
		var n_fallen := 7 if lod == 0 else 3
		for k in n_fallen:
			var ang := rng.randf() * TAU
			var dist := sqrt(rng.randf()) * want_r * 0.8
			var c := Vector3(cos(ang) * dist, 0.07 + k * 0.004, sin(ang) * dist)
			var s := rng.randf_range(2.2, 3.4) * (1.4 if lod == 1 else 1.0)
			var rot := rng.randf() * TAU
			var x := Vector3(cos(rot), 0, sin(rot)) * s * 0.5
			var z := Vector3(-sin(rot), 0, cos(rot)) * s * 0.5
			_card(c - x + z, c + x + z, c - x - z, c + x - z, Vector3.UP, 1.0, Cell.FALLEN, 1.0)
		if sp.get("weeds", false) and lod == 0:
			for k in 4:
				var ang := rng.randf() * TAU
				var c := Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(0.4, 1.4)
				var s := rng.randf_range(0.9, 1.4)
				var side := Vector3(-sin(ang), 0, cos(ang)) * s * 0.5
				var nrm := (Vector3(cos(ang), 0, sin(ang)) + Vector3.UP).normalized()
				_card(c - side, c + side, c - side + Vector3.UP * s, c + side + Vector3.UP * s, nrm, 0.9, Cell.WEEDS, 2.0)

	func commit() -> ArrayMesh:
		st.generate_tangents()
		return st.commit()
