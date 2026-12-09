class_name PropColliders
extends RefCounted
## Cheap collision for solid street props (fences, posts, poles, bins) whose visuals are
## batched MultiMeshes or merged meshes and so carry no collision of their own.
##
## Shapes are simple boxes and cylinders, gathered per CHUNK and committed as one
## StaticBody3D per chunk, so Jolt keeps each chunk as one compound body. The bodies join the
## "camera_ignore" group: the third-person camera passes through poles and fences instead of
## snapping in every time one comes between it and the player.

const CHUNK := 200.0
## Shared shapes, so thousands of identical posts don't each get their own resource.
static var _shape_cache := {}

var _chunks := {} ## Vector2i -> Array of [Shape3D, Transform3D]
var count := 0


## Upright cylinder (a pole or post) standing on `base`.
func post(base: Vector3, radius: float, height: float) -> void:
	var key := "c%.2f_%.2f" % [radius, height]
	if not _shape_cache.has(key):
		var cyl := CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = height
		_shape_cache[key] = cyl
	_add(_shape_cache[key], Transform3D(Basis.IDENTITY, base + Vector3.UP * height * 0.5))


## Box of `size` whose bottom face sits at `xf`'s origin (xf's basis orients it).
func box(xf: Transform3D, size: Vector3) -> void:
	var key := "b%.2f_%.2f_%.2f" % [size.x, size.y, size.z]
	if not _shape_cache.has(key):
		var b := BoxShape3D.new()
		b.size = size
		_shape_cache[key] = b
	_add(_shape_cache[key], xf.translated_local(Vector3(0, size.y * 0.5, 0)))


## Thin wall (a fence span) from ground point `a` to ground point `b`, `height` tall above the
## higher end, reaching down to the lower end so slopes leave no gap underneath.
func wall(a: Vector3, b: Vector3, height: float, thickness := 0.12) -> void:
	var d := Vector3(b.x - a.x, 0, b.z - a.z)
	var length := d.length()
	if length < 0.05:
		return
	var x3 := d / length
	var lo := minf(a.y, b.y)
	var h := maxf(a.y, b.y) - lo + height
	var mid := (a + b) * 0.5
	var shape := BoxShape3D.new()
	shape.size = Vector3(length, h, thickness)
	var basis := Basis(x3, Vector3.UP, x3.cross(Vector3.UP))
	_add(shape, Transform3D(basis, Vector3(mid.x, lo + h * 0.5, mid.z)))


## Walkable ramp `width` wide: its top edge is `rise` above ground point `top` and it runs
## `run` metres along horizontal `fwd` down to the ground (steps, stoops).
func ramp(top: Vector3, fwd: Vector3, run: float, rise: float, width: float, thickness := 0.3) -> void:
	var f := Vector3(fwd.x, 0, fwd.z).normalized()
	var side := f.cross(Vector3.UP)
	var along := (f * run + Vector3.DOWN * rise).normalized()
	var normal := along.cross(side)
	if normal.y < 0.0:
		normal = -normal
	var length := Vector2(run, rise).length() + thickness # sinks a little past the bottom edge
	var key := "r%.2f_%.2f_%.2f" % [width, thickness, length]
	if not _shape_cache.has(key):
		var b := BoxShape3D.new()
		b.size = Vector3(width, thickness, length)
		_shape_cache[key] = b
	var surface_mid := top + Vector3.UP * rise + along * (length * 0.5)
	var basis := Basis(side, normal, side.cross(normal))
	_add(_shape_cache[key], Transform3D(basis, surface_mid - normal * thickness * 0.5))


func _add(shape: Shape3D, xf: Transform3D) -> void:
	var ck := Vector2i(floori(xf.origin.x / CHUNK), floori(xf.origin.z / CHUNK))
	if not _chunks.has(ck):
		_chunks[ck] = []
	_chunks[ck].append([shape, xf])
	count += 1


## Builds the bodies under `parent` (shapes in `parent`'s space) and clears the list.
## Returns the number of bodies made.
func commit(parent: Node3D, prefix: String) -> int:
	var bodies := 0
	for ck: Vector2i in _chunks:
		var body := StaticBody3D.new()
		body.name = "%s_%d_%d" % [prefix, ck.x, ck.y]
		body.add_to_group(&"camera_ignore")
		for item: Array in _chunks[ck]:
			var cs := CollisionShape3D.new()
			cs.shape = item[0]
			cs.transform = item[1]
			body.add_child(cs)
		parent.add_child(body)
		bodies += 1
	_chunks.clear()
	return bodies
