class_name MetroMesh
extends RefCounted
## Mesh helpers for the metro: oriented boxes with flat normals, vertex colors and
## UVs in meters (each face is mapped along the box's own axes, so textures run
## along the track), plus Parts, which keeps one SurfaceTool per material.


## Box of `size` centered on xf.origin, rotated by xf.basis.
static func box(st: SurfaceTool, xf: Transform3D, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for k in 8:
		c.append(xf * Vector3(h.x * (1 if k & 1 else -1), h.y * (1 if k & 2 else -1), h.z * (1 if k & 4 else -1)))
	var bx := xf.basis.x.normalized()
	var by := xf.basis.y.normalized()
	var bz := xf.basis.z.normalized()
	_face(st, [c[1], c[3], c[7], c[5]], bx, -bz, by, col)
	_face(st, [c[0], c[4], c[6], c[2]], -bx, bz, by, col)
	_face(st, [c[2], c[6], c[7], c[3]], by, bx, bz, col)
	_face(st, [c[0], c[1], c[5], c[4]], -by, bx, bz, col)
	_face(st, [c[4], c[5], c[7], c[6]], bz, bx, by, col)
	_face(st, [c[0], c[2], c[3], c[1]], -bz, -bx, by, col)


## Quad with UVs from projecting its corners on two axes (meters).
static func _face(st: SurfaceTool, v: Array, n: Vector3, ua: Vector3, va: Vector3, col: Color) -> void:
	var idx := [0, 1, 2, 0, 2, 3]
	if (v[1] - v[0]).cross(v[2] - v[0]).dot(n) > 0.0:
		idx = [0, 2, 1, 0, 3, 2]
	for i in idx:
		var p: Vector3 = v[i]
		st.set_color(col)
		st.set_normal(n)
		st.set_uv(Vector2(p.dot(ua), -p.dot(va)))
		st.add_vertex(p)


## Axis-aligned box in local space.
static func abox(st: SurfaceTool, center: Vector3, size: Vector3, col: Color) -> void:
	box(st, Transform3D(Basis.IDENTITY, center), size, col)


## Frame for a point on a line: x along the track, y up, z across (lateral).
static func frame(at: Vector3, tangent: Vector2) -> Transform3D:
	var x := Vector3(tangent.x, 0, tangent.y).normalized()
	var z := x.cross(Vector3.UP).normalized()
	return Transform3D(Basis(x, Vector3.UP, z), at)


static func vertex_material(roughness := 0.8, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = roughness
	m.metallic = metallic
	return m


static func glow_material(col: Color, energy := 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


## One SurfaceTool per material key (see MetroMaterials); commit() makes one
## mesh with a surface per key that got geometry.
class Parts:
	var tools := {}
	## key -> Material to use instead of MetroMaterials.get_material(key).
	var overrides := {}

	func st(key: String) -> SurfaceTool:
		if not tools.has(key):
			var s := SurfaceTool.new()
			s.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[key] = s
		return tools[key]

	func add(key: String, xf: Transform3D, size: Vector3, col := Color.WHITE) -> void:
		MetroMesh.box(st(key), xf, size, col)

	func abox(key: String, center: Vector3, size: Vector3, col := Color.WHITE) -> void:
		MetroMesh.box(st(key), Transform3D(Basis.IDENTITY, center), size, col)

	func commit() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for key in tools:
			var s: SurfaceTool = tools[key]
			if MetroMaterials.TEXTURES.has(key):
				s.generate_tangents()
			var before := mesh.get_surface_count()
			s.commit(mesh)
			if mesh.get_surface_count() > before:
				mesh.surface_set_material(before, overrides.get(key, MetroMaterials.get_material(key)))
		return mesh
