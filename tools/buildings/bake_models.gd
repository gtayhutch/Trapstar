extends SceneTree
## Bakes the Sketchfab building models (and the weathered stop sign) in Trapstar/models/ into
## game meshes. Each entry below becomes one mesh: its parts are merged (one surface per
## material), scaled to real size, turned so its street front faces +Z, centred on x/z with
## its base at y = 0, and given LODs. Textures are pulled out of the .glb files and saved
## downsized (albedo 1024 webp, normal and metal/roughness 512 png).
##
## Two passes, because the materials need the textures imported first:
##   godot --headless -s res://tools/buildings/bake_models.gd -- <Trapstar/models dir> --textures
##   godot --headless --import
##   godot --headless -s res://tools/buildings/bake_models.gd -- <Trapstar/models dir> --meshes
## Writes res://assets/buildings/<set>/textures/*, <set>/materials/*.tres and <name>_mesh.res
## (stop sign: res://assets/street/stop_sign_model/).
## Add --force to rebuild materials that already exist (otherwise a re-bake keeps the old
## .tres). Exits with code 1 if a source or a save failed.

const OUT := "res://assets/buildings/"
const ALBEDO_SIZE := 1024
const DETAIL_SIZE := 512

## source key -> [glb path under models/, out dir]
const SOURCES := {
	"fivestory": ["buildings/5_story_buildings.glb", OUT + "fivestory/"],
	"apartment07": ["buildings/apartment_building_07.glb", OUT + "apartment07/"],
	"brownstone": ["buildings/brownstone_building_set_-_low_poly_model.glb", OUT + "brownstone/"],
	"chicago": ["buildings/chicago_building.glb", OUT + "chicago/"],
	"cityapt": ["buildings/city_apartment_building.glb", OUT + "cityapt/"],
	"midwestern": ["buildings/midwestern_apartment_1.glb", OUT + "midwestern/"],
	"realistic": ["buildings/realistic_chicago_buildings.glb", OUT + "realistic/"],
	"stopsign": ["street_objects/stop_sign/stop_sign_weathered.glb", "res://assets/street/stop_sign_model/"],
}
## Sources whose emission map is dropped (the stop sign's lit the whole sign white) and whose
## blended alpha becomes alpha scissor (cheaper, no sorting).
const NO_EMISSION := ["stopsign"]
const SCISSOR := ["stopsign"]

## mesh name -> {src, parts (node names to keep; empty = all), drop (node names to leave out),
## scale (source units to meters) or height (meters, scale picked to fit), yaw (degrees)}
## The brownstone set is split into one mesh per building by BROWNSTONES below.
const MODELS := {
	"fivestory_a": {"src": "fivestory", "parts": ["Building 2_2"], "scale": 0.2, "yaw": 0.0},
	"fivestory_b": {"src": "fivestory", "parts": ["Building 1_3"], "scale": 0.2, "yaw": 0.0},
	"apartment07": {"src": "apartment07", "scale": 1.0, "yaw": 0.0},
	"chicago": {"src": "chicago", "height": 20.0, "yaw": 90.0}, # storefront was on -X
	"cityapt": {"src": "cityapt", "drop": ["asphalt_3_3", "concrete_7_7"], "height": 14.0, "yaw": 0.0},
	"midwestern": {"src": "midwestern", "height": 10.5, "yaw": 0.0},
	"realistic_a": {"src": "realistic", "parts": ["Building black_3", "Bricks_4", "Bulbs_5"], "scale": 0.24, "yaw": 0.0},
	"realistic_b": {"src": "realistic", "parts": ["Building_6"], "scale": 0.24, "yaw": 0.0},
	"stopsign": {"src": "stopsign", "height": 2.6, "yaw": 0.0},
}
const BROWNSTONES := {
	"Brownstone_Classic_1": 0.0, "Brownstone_Commercial_1_C": 0.0, "Brownstone_FlatFacade_1": 0.0,
	"Brownstone_FlatFacade_2": 0.0, "Brownstone_FlatFacade_3": 0.0, "Brownstone_FlatFacade_4": 0.0,
	"Brownstone_FlatFacade_5": 0.0, "Brownstone_FlatFacade_6": 0.0, "Brownstone_FlatFacade_6_B": 0.0,
	"Brownstone_FlatFacade_7": 0.0, "Brownstone_FlatFacade_7_B": 0.0, "Brownstone_FlatFacade_8": 0.0,
	"Brownstone_FlatFacade_9": 0.0, "Brownstone_FlatFacade_9_B": 0.0, "Brownstone_FlatFacade_9_C": 0.0,
	"Brownstone_FlatFacade_12": 0.0, "Brownstone_FlatFacade_12_B": 0.0, "Brownstone_FlatFacade_12_C": 0.0,
	"Brownstone_FlatFacadeComplex_1": 0.0, "Brownstone_FlatFacadeComplex_2": 0.0,
	"Brownstone_Harlem_1": 0.0, "Brownstone_Harlem_1_B": 0.0, "Brownstone_Lowrise_1": 0.0,
	"Brownstone_Lowrise_1_B": 0.0, "Brownstone_Lowrise_1_C": 0.0, "Brownstone_ClassicComplex_1": 0.0,
	"Brownstone_ClassicComplex_2": 0.0, "Brownstone_Commercial_1": 0.0,
}

var _src_dir := ""
var _only := ""
## --force: rebuild materials even when their .tres already exists.
var _force := false
var _failed := false
## Parsed source files, by key: the brownstone pack holds 28 buildings in one GLB.
var _loaded := {}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	_src_dir = args[0]
	_force = args.has("--force")
	var i := args.find("--only")
	if i >= 0:
		_only = args[i + 1]
	if args.has("--textures"):
		for key: String in SOURCES:
			_textures(key)
	if args.has("--meshes"):
		for name: String in _all_models():
			if _only == "" or name.begins_with(_only):
				_mesh(name, _all_models()[name])
	for got: Array in _loaded.values():
		(got[1] as Node).free()
	quit(1 if _failed else 0)


func _all_models() -> Dictionary:
	var all := MODELS.duplicate(true)
	for node: String in BROWNSTONES:
		all[node.to_lower()] = {"src": "brownstone", "parts": [node], "scale": 1.0, "yaw": BROWNSTONES[node]}
	return all


## [GLTFState, scene root] for a source, loaded once and kept until the end.
func _load(key: String) -> Array:
	if _loaded.has(key):
		return _loaded[key]
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(_src_dir.path_join(SOURCES[key][0]), st) != OK:
		push_error("can't read " + SOURCES[key][0])
		_failed = true
		return []
	_loaded[key] = [st, doc.generate_scene(st)]
	return _loaded[key]


func _save(res: Resource, path: String, flags := 0) -> void:
	var err := ResourceSaver.save(res, path, flags)
	if err != OK:
		push_error("can't save %s (error %d)" % [path, err])
		_failed = true


static func _safe(s: String) -> String:
	var out := ""
	for ch in s:
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") else "_"
	return out


## Material file stem for a source material (by its index in the glb, so names never clash).
static func _mat_stem(st: GLTFState, mi: int) -> String:
	var m: Material = st.get_materials()[mi]
	return "m%02d_%s" % [mi, _safe(m.resource_name).left(32)]


func _textures(key: String) -> void:
	var got := _load(key)
	if got.is_empty():
		return
	var st: GLTFState = got[0]
	var dir: String = SOURCES[key][1] + "textures/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var mats := st.get_materials()
	for mi in mats.size():
		var m := mats[mi] as BaseMaterial3D
		if m == null:
			continue
		var stem := _mat_stem(st, mi)
		_save_tex(m.albedo_texture, dir + stem + "_Albedo.webp", ALBEDO_SIZE, true)
		if m.normal_enabled:
			_save_tex(m.normal_texture, dir + stem + "_Normal.png", DETAIL_SIZE, false)
		if m.roughness_texture:
			_save_tex(m.roughness_texture, dir + stem + "_MR.png", DETAIL_SIZE, false)
		if m.emission_enabled and m.emission_texture and not key in NO_EMISSION:
			_save_tex(m.emission_texture, dir + stem + "_Emission.webp", DETAIL_SIZE, true)
	print(key, ": ", mats.size(), " materials")


func _save_tex(t: Texture2D, path: String, size: int, webp: bool) -> void:
	if t == null:
		return
	var img := t.get_image()
	if img == null:
		return
	if img.is_compressed():
		img.decompress()
	if img.get_width() > size or img.get_height() > size:
		var k := float(size) / maxi(img.get_width(), img.get_height())
		img.resize(maxi(4, int(img.get_width() * k)), maxi(4, int(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	if webp:
		img.save_webp(path, true, 0.85)
	else:
		img.save_png(path)


## Game material for source material `mi`, saved once per source.
func _material(key: String, st: GLTFState, mi: int) -> Material:
	var dir: String = SOURCES[key][1]
	var stem := _mat_stem(st, mi)
	var path := dir + "materials/" + stem + ".tres"
	if ResourceLoader.exists(path) and not _force:
		return load(path)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir + "materials/"))
	var src := st.get_materials()[mi] as BaseMaterial3D
	if src == null:
		# Not a standard material (or missing): start from a plain one.
		src = StandardMaterial3D.new()
	var m := StandardMaterial3D.new()
	m.resource_name = stem
	var tex := dir + "textures/" + stem
	m.albedo_color = src.albedo_color
	if ResourceLoader.exists(tex + "_Albedo.webp"):
		m.albedo_texture = load(tex + "_Albedo.webp")
	m.transparency = src.transparency
	m.alpha_scissor_threshold = src.alpha_scissor_threshold
	if m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
		if key in SCISSOR:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5
		else:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	m.cull_mode = src.cull_mode
	m.metallic = src.metallic
	m.roughness = src.roughness
	if ResourceLoader.exists(tex + "_MR.png"):
		var mr: Texture2D = load(tex + "_MR.png")
		m.roughness_texture = mr
		m.roughness_texture_channel = src.roughness_texture_channel
		m.metallic_texture = mr
		m.metallic_texture_channel = src.metallic_texture_channel
	if ResourceLoader.exists(tex + "_Normal.png"):
		m.normal_enabled = true
		m.normal_texture = load(tex + "_Normal.png")
		m.normal_scale = src.normal_scale
	if src.emission_enabled and not key in NO_EMISSION:
		m.emission_enabled = true
		m.emission = src.emission
		m.emission_energy_multiplier = src.emission_energy_multiplier
		if ResourceLoader.exists(tex + "_Emission.webp"):
			m.emission_texture = load(tex + "_Emission.webp")
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_save(m, path)
	return load(path)


static func _xf(n: Node) -> Transform3D:
	var t := Transform3D()
	var c := n
	while c:
		if c is Node3D:
			t = (c as Node3D).transform * t
		c = c.get_parent()
	return t


func _mesh(name: String, cfg: Dictionary) -> void:
	var key: String = cfg.src
	var got := _load(key)
	if got.is_empty():
		return
	var st: GLTFState = got[0]
	var root: Node = got[1]
	var mats := st.get_materials()
	var parts: Array = cfg.get("parts", [])
	var drop: Array = cfg.get("drop", [])
	var meshes: Array[MeshInstance3D] = []
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var keep := parts.is_empty()
		var n: Node = mi
		while n:
			if n.name in parts:
				keep = true
			if n.name in drop:
				keep = false
				break
			n = n.get_parent()
		if keep:
			meshes.append(mi)
	# bounds in source units, to pick the scale
	var ab := AABB()
	var first := true
	for mi in meshes:
		var xf := _xf(mi)
		for s in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var w := xf * v
				ab = AABB(w, Vector3.ZERO) if first else ab.expand(w)
				first = false
	if meshes.is_empty() or ab.size.y <= 0.0:
		push_error("%s: no meshes matched parts %s" % [name, parts])
		_failed = true
		return
	var sc: float = cfg.get("scale", 1.0)
	if cfg.has("height"):
		sc = float(cfg.height) / ab.size.y
	var yaw := Basis(Vector3.UP, deg_to_rad(float(cfg.get("yaw", 0.0))))
	var c := ab.get_center()
	var place := Transform3D(yaw * Basis.from_scale(Vector3.ONE * sc), Vector3.ZERO) * \
			Transform3D(Basis(), Vector3(-c.x, -ab.position.y, -c.z))
	# one SurfaceTool per material
	var tools := {}
	for mi in meshes:
		var xf := place * _xf(mi)
		for s in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(s)
			var idx := mats.find(mat)
			if not tools.has(idx):
				var t := SurfaceTool.new()
				t.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[idx] = t
			(tools[idx] as SurfaceTool).append_from(mi.mesh, s, xf)
	var im := ImporterMesh.new()
	var tris := 0
	for idx: int in tools:
		var t: SurfaceTool = tools[idx]
		if (t.commit_to_arrays()[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		t.generate_tangents()
		var arrays := t.commit_to_arrays()
		# keep only plain static-mesh data (some parts carry custom or bone channels)
		for a in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3,
				Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
			arrays[a] = null
		tris += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 if arrays[Mesh.ARRAY_INDEX] else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _material(key, st, idx) if idx >= 0 else null)
	im.generate_lods(60.0, 25.0, [])
	var mesh := im.get_mesh()
	mesh.resource_name = name
	var out: String = SOURCES[key][1] if key == "stopsign" else OUT
	var path := out + name + "_mesh.res"
	_save(mesh, path, ResourceSaver.FLAG_COMPRESS)
	print("%s: %d tris, %d surfaces, size %s, scale %.4f" % [name, tris, mesh.get_surface_count(), mesh.get_aabb().size.snapped(Vector3.ONE * 0.01), sc])
