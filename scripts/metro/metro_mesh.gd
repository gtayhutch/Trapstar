class_name MetroMesh
extends RefCounted
## Small mesh helpers for the metro: oriented boxes and wedges into a SurfaceTool,
## with flat normals and vertex colors (same style as the MapBuilder massings).


## Box of `size` centered on xf.origin, rotated by xf.basis.
static func box(st: SurfaceTool, xf: Transform3D, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for k in 8:
		c.append(xf * Vector3(h.x * (1 if k & 1 else -1), h.y * (1 if k & 2 else -1), h.z * (1 if k & 4 else -1)))
	var bx := xf.basis.x.normalized()
	var by := xf.basis.y.normalized()
	var bz := xf.basis.z.normalized()
	MapBuilder._quad(st, c[1], c[3], c[7], c[5], bx, col)
	MapBuilder._quad(st, c[0], c[4], c[6], c[2], -bx, col)
	MapBuilder._quad(st, c[2], c[6], c[7], c[3], by, col)
	MapBuilder._quad(st, c[0], c[1], c[5], c[4], -by, col)
	MapBuilder._quad(st, c[4], c[5], c[7], c[6], bz, col)
	MapBuilder._quad(st, c[0], c[2], c[3], c[1], -bz, col)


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
