extends SceneTree
## Builds game meshes from Garrison's prop and vehicle models (outside the repo, in
## Trapstar/models/). Each model is loaded from its FBX, turned and scaled to real size
## (vehicles face +Z with the origin on the ground under their middle), given LODs and a
## material that uses the downsized textures from prep_textures.py, then saved as a mesh.
##
## Run from the repo: godot --headless -s res://tools/props/build_props.gd -- <Trapstar/models dir>
## Writes res://assets/vehicles/<name>/<name>_mesh.res and
## res://assets/street/chicago_lantern/chicago_lantern_mesh.res (+ _mat.tres materials).
## The lantern's light position (middle of the glowing glass, found from the emissive map)
## is printed; StreetDresser.LANTERN_HEAD uses it.

## name -> [source fbx glob dir, out dir, yaw degrees to face +Z, target size (x, y, z) in meters]
## Tripo squashes proportions a little, so each axis is fit on its own.
const VEHICLES := {
	"police_suv": ["city_of_chicago/chicago_pd_suv", "res://assets/vehicles/police_suv/", 90.0, Vector3(2.0, 1.85, 5.05)],
	"garbage_truck": ["city_of_chicago/chicago_garbage_truck", "res://assets/vehicles/garbage_truck/", 0.0, Vector3(2.55, 3.55, 9.0)],
	"ambulance": ["city_of_chicago/chicago_ambulance", "res://assets/vehicles/ambulance/", 0.0, Vector3(2.4, 2.95, 7.0)],
	"bus": ["city_of_chicago/chicago_bus", "res://assets/vehicles/bus/", 0.0, Vector3(2.6, 3.2, 11.0)],
	"fire_truck": ["city_of_chicago/chicago_fire_truck", "res://assets/vehicles/fire_truck/", 0.0, Vector3(2.55, 3.45, 9.8)],
	# street props: same treatment, front (door / lid opening) toward +Z
	"dumpster": ["street_objects/chicago_dumpster", "res://assets/street/dumpster/", 0.0, Vector3(1.85, 1.3, 1.45)],
	"mailbox": ["street_objects/postoffice_box", "res://assets/street/mailbox/", 0.0, Vector3(0.53, 1.25, 0.6)],
}
const LANTERN_SRC := "street_objects/chicago_street_lantern/Chicago_Street_Lantern.fbx"
const LANTERN_OUT := "res://assets/street/chicago_lantern/"


func _init() -> void:
	var src: String = OS.get_cmdline_user_args()[0]
	for name: String in VEHICLES:
		var v: Array = VEHICLES[name]
		var dir: String = src.path_join(v[0])
		var fbx := ""
		for f in DirAccess.get_files_at(dir):
			if f.get_extension().to_lower() == "fbx":
				fbx = dir.path_join(f)
		if fbx == "":
			print("skip ", name)
			continue
		_vehicle(name, fbx, v[1], v[2], v[3])
	if FileAccess.file_exists(src.path_join(LANTERN_SRC)):
		_lantern(src.path_join(LANTERN_SRC))
	quit()


## The FBX's mesh with its node transform baked in, as surface arrays.
func _load(fbx: String) -> Array:
	var doc := FBXDocument.new()
	var st := FBXState.new()
	if doc.append_from_file(fbx, st) != OK:
		push_error("can't read " + fbx)
		return []
	var root: Node = doc.generate_scene(st)
	var mi: MeshInstance3D = root.find_children("*", "MeshInstance3D", true, false)[0]
	var xf := Transform3D.IDENTITY
	var n: Node = mi
	while n is Node3D:
		xf = (n as Node3D).transform * xf
		n = n.get_parent()
	var arrays := mi.mesh.surface_get_arrays(0)
	root.free()
	return [arrays, xf]


## Applies `xf` to positions, normals and tangents.
func _transform(arrays: Array, xf: Transform3D) -> void:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var nb := xf.basis.inverse().transposed()
	for i in v.size():
		v[i] = xf * v[i]
	arrays[Mesh.ARRAY_VERTEX] = v
	if arrays[Mesh.ARRAY_NORMAL] != null:
		var nn: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in nn.size():
			nn[i] = (nb * nn[i]).normalized()
		arrays[Mesh.ARRAY_NORMAL] = nn
	if arrays[Mesh.ARRAY_TANGENT] != null:
		var t: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		for i in t.size() / 4:
			var tv := (xf.basis * Vector3(t[i * 4], t[i * 4 + 1], t[i * 4 + 2])).normalized()
			t[i * 4] = tv.x
			t[i * 4 + 1] = tv.y
			t[i * 4 + 2] = tv.z
		arrays[Mesh.ARRAY_TANGENT] = t


func _aabb(v: PackedVector3Array) -> AABB:
	var ab := AABB(v[0], Vector3.ZERO)
	for p in v:
		ab = ab.expand(p)
	return ab


func _save_mesh(arrays: Array, mat: Material, path: String) -> ArrayMesh:
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, mat)
	im.generate_lods(60.0, 25.0, [])
	var mesh := im.get_mesh()
	mesh.resource_name = path.get_file().get_basename()
	ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)
	var lods := mesh.surface_get_arrays(0)
	print("  saved ", path, " tris ", (lods[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3,
			" aabb ", mesh.get_aabb())
	return mesh


func _material(dir: String, name: String, emissive := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(dir + name + "_Albedo.png")
	m.normal_enabled = ResourceLoader.exists(dir + name + "_Normal.png")
	if m.normal_enabled:
		m.normal_texture = load(dir + name + "_Normal.png")
	m.orm_texture = null
	var orm: Texture2D = load(dir + name + "_ORM.png")
	m.ao_enabled = emissive # the lantern has a real AO map; Tripo's ORM has a blank AO
	m.ao_texture = orm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness_texture = orm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic = 1.0
	m.metallic_texture = orm
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if emissive:
		m.emission_enabled = true
		m.emission = Color.WHITE
		m.emission_texture = load(dir + name + "_Emissive.png")
		m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY # glow only where the map is lit
		m.emission_energy_multiplier = 0.0
	ResourceSaver.save(m, dir + name + "_mat.tres")
	return load(dir + name + "_mat.tres")


func _vehicle(name: String, fbx: String, out: String, yaw: float, size: Vector3) -> void:
	print(name)
	var got := _load(fbx)
	if got.is_empty():
		return
	var arrays: Array = got[0]
	_transform(arrays, Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), Vector3.ZERO) * (got[1] as Transform3D))
	var ab := _aabb(arrays[Mesh.ARRAY_VERTEX])
	var s := size / ab.size
	var c := ab.get_center()
	# centre on x/z, wheels on y = 0, then scale each axis to the real size
	_transform(arrays, Transform3D(Basis.from_scale(s), Vector3.ZERO) *
			Transform3D(Basis(), Vector3(-c.x, -ab.position.y, -c.z)))
	print("  scale ", s)
	_save_mesh(arrays, _material(out, name), out + name + "_mesh.res")


func _lantern(fbx: String) -> void:
	print("chicago_lantern")
	var got := _load(fbx)
	if got.is_empty():
		return
	var arrays: Array = got[0]
	_transform(arrays, got[1])
	var ab := _aabb(arrays[Mesh.ARRAY_VERTEX])
	var c := ab.get_center()
	_transform(arrays, Transform3D(Basis(), Vector3(-c.x, -ab.position.y, -c.z)))
	# light position: average of vertices whose UV lands on a bright part of the emissive map
	var em_path := LANTERN_OUT + "chicago_lantern_Emissive.png"
	if not ResourceLoader.exists(em_path):
		push_error("%s isn't imported yet: run godot --headless --import first" % em_path)
		return
	var em := (load(em_path) as Texture2D).get_image()
	if em.is_compressed():
		em.decompress()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var sum := Vector3.ZERO
	var lit := AABB()
	var n := 0
	for i in v.size():
		var px := Vector2i(clampi(int((uv[i].x - floorf(uv[i].x)) * em.get_width()), 0, em.get_width() - 1),
				clampi(int((uv[i].y - floorf(uv[i].y)) * em.get_height()), 0, em.get_height() - 1))
		if em.get_pixelv(px).get_luminance() > 0.5:
			lit = AABB(v[i], Vector3.ZERO) if n == 0 else lit.expand(v[i])
			sum += v[i]
			n += 1
	print("  size ", _aabb(v).size, " lit verts ", n, " light at ", sum / maxi(n, 1), " lit box ", lit)
	_save_mesh(arrays, _material(LANTERN_OUT, "chicago_lantern", true), LANTERN_OUT + "chicago_lantern_mesh.res")
