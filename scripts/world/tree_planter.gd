class_name TreePlanter
extends RefCounted
## Plants the street and yard trees found in the lidar canopy (data.trees in the map JSON).
##
## Each tree is one instance of a few low poly variants (a tapered trunk and a cluster of
## faceted crown blobs), scaled to its real height and crown width. Instances are batched
## per 200 m chunk and variant into MultiMeshInstance3D nodes with a visibility range, and
## every trunk gets a cylinder collider so the player can't walk through it.

const VARIANTS := 4
const MODEL_TREES := ["TreeMaple", "TreeElm"]
## Variant per seed: 3 in 8 maples, 3 in 8 elms, 1 in 8 of each procedural shape.
const VARIANT_PICK := [0, 0, 0, 1, 1, 1, 2, 3]
const CHUNK := 200.0
const VISIBLE_RANGE := 420.0
const LEAF_COLORS := [Color(0.2, 0.28, 0.13), Color(0.24, 0.31, 0.14), Color(0.17, 0.25, 0.13),
		Color(0.27, 0.3, 0.15), Color(0.22, 0.26, 0.12)]

static var _meshes: Array[Mesh] = []


## `trees` is the flat array data.trees.v: x, z, ground, height, crown radius per tree.
static func plant(parent: Node3D, trees: Array, collide: bool) -> int:
	if _meshes.is_empty():
		# Garrison's maple and elm first (most trees), then two procedural shapes for variety.
		for nm in MODEL_TREES:
			var mm := _model_tree(nm)
			_meshes.append(mm if mm else _make_mesh(_meshes.size()))
		for v in VARIANTS - MODEL_TREES.size():
			_meshes.append(_make_mesh(v))
	var batches := {} ## Vector3i(chunk x, chunk z, variant) -> Array of [Transform3D, Color]
	var bodies := {} ## Vector2i -> StaticBody3D
	var count := 0
	for i in range(0, trees.size(), 5):
		var x: float = trees[i]
		var z: float = trees[i + 1]
		var g: float = trees[i + 2]
		var h: float = trees[i + 3]
		var r: float = trees[i + 4]
		var seed_i := absi(hash(Vector2i(roundi(x * 10.0), roundi(z * 10.0))))
		var v: int = VARIANT_PICK[seed_i % VARIANT_PICK.size()]
		# unit mesh is 1 m tall with a crown 1 m in radius
		# lidar crowns read narrow (only the canopy above half height counts); street trees here
		# are wide maples, elms and locusts, so keep the crown at least ~a third of the height
		var cr := clampf(maxf(r * 1.15, h * 0.34), 2.0, 8.0)
		var basis := Basis(Vector3.UP, float(seed_i % 628) * 0.01).scaled(Vector3(cr, h, cr))
		var xf := Transform3D(basis, Vector3(x, g - 0.1, z))
		var col: Color = LEAF_COLORS[(seed_i / 7) % LEAF_COLORS.size()]
		col = col.lightened(float((seed_i / 13) % 10) * 0.012)
		var key := Vector3i(floori(x / CHUNK), floori(z / CHUNK), v)
		if not batches.has(key):
			batches[key] = []
		batches[key].append([xf, col])
		if collide:
			var ck := Vector2i(key.x, key.z)
			if not bodies.has(ck):
				var body := StaticBody3D.new()
				body.name = "TreeTrunks_%d_%d" % [ck.x, ck.y]
				parent.add_child(body)
				bodies[ck] = body
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = clampf(h * 0.018, 0.15, 0.45)
			cyl.height = 3.0
			cs.shape = cyl
			cs.position = Vector3(x, g + 1.5, z)
			bodies[ck].add_child(cs)
		count += 1
	for key in batches:
		var list: Array = batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _meshes[key.z]
		mm.instance_count = list.size()
		var center := Vector3((key.x + 0.5) * CHUNK, 0, (key.y + 0.5) * CHUNK)
		for k in list.size():
			var xf: Transform3D = list[k][0]
			xf.origin -= center
			mm.set_instance_transform(k, xf)
			mm.set_instance_custom_data(k, list[k][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Trees_%d_%d_%d" % [key.x, key.y, key.z]
		mmi.multimesh = mm
		mmi.position = center # visibility range measures from the node origin
		mmi.visibility_range_end = VISIBLE_RANGE
		mmi.visibility_range_end_margin = 40.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		# Layer 2 only: leafy crowns let rain and snow through, so they stay out of
		# the weather cover map (WeatherFX skips layer 2).
		mmi.layers = 2
		parent.add_child(mmi)
	return count


static var _mat: ShaderMaterial


## Vertex alpha 1 = leaves, tinted by the instance colour; 0 = bark, left as is.
static func _material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = """shader_type spatial;
#include "res://assets/shaders/weather.gdshaderinc"
varying vec3 tint;
void vertex() {
	tint = COLOR.a > 0.5 ? COLOR.rgb * (INSTANCE_CUSTOM.rgb / vec3(0.27, 0.35, 0.16)) : COLOR.rgb;
}
void fragment() {
	ALBEDO = pow(tint, vec3(2.2));
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
	WEATHER_FRAGMENT_NO_NORMAL(0.7, 0.0, 1.0)
}
"""
		_mat = ShaderMaterial.new()
		_mat.shader = sh
	return _mat


## One of Garrison's baked tree models squeezed to the unit tree size (1 m tall, crown radius
## 1 m), keeping vertex alpha so the shader still tints only the leaves.
static func _model_tree(model: String) -> Mesh:
	var src := FacadeBuilder.model_mesh(model)
	if src == null:
		return null
	var aabb := src.get_aabb()
	var half := maxf(aabb.size.x, aabb.size.z) * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(src, 0, Transform3D(Basis.from_scale(Vector3(1.0 / half, 1.0 / aabb.size.y, 1.0 / half)), Vector3.ZERO))
	var mesh := st.commit()
	mesh.surface_set_material(0, _material())
	return mesh


## A unit tree: trunk 0..~0.4 of the height, crown blobs filling ~0.3..1.0, radius ~1.
static func _make_mesh(variant: int) -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * (variant + 1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# trunk: 6-sided tapered prism, bark colour (not tinted by the instance colour, see shader)
	var bark := Color(0.23, 0.18, 0.14, 0.0)
	var tr0 := 0.065
	var tr1 := 0.035
	var top := 0.38 + 0.05 * variant
	for k in 6:
		var a0 := TAU * k / 6.0
		var a1 := TAU * (k + 1) / 6.0
		var p0 := Vector3(cos(a0) * tr0, 0, sin(a0) * tr0)
		var p1 := Vector3(cos(a1) * tr0, 0, sin(a1) * tr0)
		var q0 := Vector3(cos(a0) * tr1, top, sin(a0) * tr1)
		var q1 := Vector3(cos(a1) * tr1, top, sin(a1) * tr1)
		var n := Vector3(cos((a0 + a1) * 0.5), 0.0, sin((a0 + a1) * 0.5))
		_tri(st, p0, q0, p1, n, bark)
		_tri(st, p1, q0, q1, n, bark)
	# crown: a big blob plus a few smaller ones around it
	var blobs := [[Vector3(0, 0.68, 0), 0.6]]
	var extra := 3 + variant % 2
	for k in extra:
		var ang := TAU * k / extra + rng.randf_range(-0.4, 0.4)
		var rad := rng.randf_range(0.42, 0.55)
		blobs.append([Vector3(cos(ang) * 0.55, rng.randf_range(0.55, 0.72), sin(ang) * 0.55), rad])
	blobs.append([Vector3(rng.randf_range(-0.1, 0.1), 0.86, rng.randf_range(-0.1, 0.1)), 0.4])
	for bl in blobs:
		_blob(st, bl[0], bl[1], rng)
	var mesh := st.commit()
	mesh.surface_set_material(0, _material())
	return mesh


## A faceted (low poly) blob: an icosahedron, flattened a little and with jittered vertices.
static func _blob(st: SurfaceTool, c: Vector3, r: float, rng: RandomNumberGenerator) -> void:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v := [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var f := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4],
		[11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var pts := []
	for p in v:
		var q: Vector3 = p.normalized() * r * rng.randf_range(0.85, 1.12)
		q.y *= 0.55
		pts.append(c + q)
	for tri in f:
		var a: Vector3 = pts[tri[0]]
		var b: Vector3 = pts[tri[1]]
		var d: Vector3 = pts[tri[2]]
		var n := (b - a).cross(d - a).normalized()
		if n.dot((a + b + d) / 3.0 - c) < 0.0:
			n = -n
		# lighter on top, darker underneath, so the faceting reads in flat light
		var shade := 0.82 + 0.3 * clampf(n.y * 0.5 + 0.5, 0.0, 1.0)
		var col := Color(0.27 * shade, 0.35 * shade, 0.16 * shade, 1.0)
		_tri(st, a, b, d, n, col)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, col: Color) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	for p in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)
