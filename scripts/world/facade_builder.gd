class_name FacadeBuilder
extends RefCounted
## Dresses building footprints with modular wall pieces from the Quaternius Downtown City
## MegaKit (Source version).
##
## Each footprint edge is split into wall modules (one per floor), stretched slightly so a
## whole number of modules fits the edge. Pieces are batched into one MultiMeshInstance3D per
## piece, so a streamed cell of a few dozen buildings costs a few dozen draw calls.
## Materials come from the kit's Godot project (grime shader, fake window interiors) and are
## matched to the glTF material names at load.

const MESH_DIR := "res://assets/quaternius/downtown/meshes/"
const MAT_DIR := "res://assets/quaternius/downtown/materials/"
const FLOOR_H := 3.0

## Width in meters of pieces that are not 2 m wide.
const PIECE_W := {
	"WornBrick_WindowLarge": 4.0, "WornBrick_WindowTriple": 4.0, "WornBrick_Inset_Plain": 4.0,
	"WornBrick_Bottom": 4.0, "DoorFrame_WornBrick": 4.0, "WhiteBrick_Window": 4.0,
	"Brick_BayWindow": 4.0, "Trim_BayWindow": 4.0,
}

## Where door leaves sit in each door frame. Door_N meshes are one 1 m x 2.2 m leaf hinged at
## its origin and spanning x -1..0, centred on z = 0, so they need moving into the frame's
## opening: `leaves` are hinge x positions (a negative one is a leaf turned 180 degrees, for the
## left half of a double door), `z` puts the leaf in the middle of the frame's jamb.
## Openings measured from the meshes: the single frames have a 1 m opening centred on x = 0,
## DoorFrame_WornBrick a 2 m one; all are 2.2 m tall.
const DOOR_FRAMES := {
	"DoorFrame_Metal_Single": {"leaves": [0.5], "z": -0.1},
	"DoorFrame_Wooden": {"leaves": [0.5], "z": -0.1},
	"DoorFrame_Trim": {"leaves": [0.5], "z": -0.13},
	"DoorFrame_WornBrick": {"leaves": [1.0, -1.0], "z": -0.15},
}

## Piece sets. `w` is the module width; pieces narrower than it are repeated to fill it.
## `bay` (optional) replaces upper-floor windows on the street side of some buildings.
const STYLES := {
	"worn": {
		"w": 4.0,
		"plain": ["WornBrick_Inset_Plain"],
		"window": ["WornBrick_WindowLarge", "WornBrick_WindowTriple", "WornBrick_WindowLarge"],
		"ground": ["WornBrick_Bottom"],
		"door": ["DoorFrame_WornBrick", "Door_1"],
		"narrow": "WornBrick_Plain_3",
		"top": "Cornice_WornBrick_Center",
		"base": "WornBrick_Plain_1",
	},
	"brick": {
		"w": 2.0,
		"plain": ["Brick_Plain_3", "Brick_Plain_3_noWear"],
		"window": ["Brick_Window_Square_Single", "Brick_Window_Trim_Single", "Brick_Window_Trim"],
		"ground": ["Brick_BottomTrim", "Brick_Window_Square_Single"],
		"door": ["DoorFrame_Wooden", "Door_1"],
		"narrow": "Brick_Plain_3",
		"top": "Cornice_Brick_Center",
		"base": "Brick_Plain_1",
		"bay": "Brick_BayWindow",
	},
	"cream": {
		"w": 4.0,
		"plain": ["WhiteBrick_Plain_3"],
		"window": ["WhiteBrick_Window"],
		"ground": ["WhiteBrick_Plain_3", "WhiteBrick_Window"],
		"door": ["DoorFrame_Metal_Single", "Door_4"],
		"door_fill": "WhiteBrick_Plain_3", # the rest of the 4 m module beside the 2 m door frame
		"narrow": "WhiteBrick_Plain_3",
		"top": "Cornice_WhiteBrick_Center",
		"base": "WhiteBrick_Plain_1",
	},
	"greystone": {
		"w": 2.0,
		"plain": ["Trim_Plain_3"],
		"window": ["Trim_Window"],
		"ground": ["Trim_FirstFloor_Wall", "Trim_Window"],
		"door": ["DoorFrame_Trim", "Door_3"],
		"narrow": "Trim_Plain_3",
		"top": "Cornice_Trim_Center",
		"base": "Concrete_Plain_1",
		"bay": "Trim_BayWindow",
	},
	"store": {
		"w": 2.0,
		"plain": ["Brick_Plain_3"],
		"window": ["Brick_Window_Square_Single", "Brick_Window_Trim_Single"],
		"ground": ["Metal_FirstFloor_Window", "Metal_FirstFloor_Window", "Metal_FirstFloor_Wall"],
		"door": ["DoorFrame_Metal_Single", "Door_2"],
		"narrow": "Brick_Plain_3",
		"top": "Cornice_Metal_Center",
		"base": "Metal_Plain_1",
		"awning": ["Prop_Awning", "Prop_Awning", "Prop_Awning_Pub", "Prop_Awning_Bakery"],
	},
	# detached alley garages: one floor, plain walls, a man door (garage door decal if drawn)
	"garage": {
		"w": 2.0,
		"plain": ["Brick_Plain_3", "Brick_Plain_3_noWear"],
		"window": ["Brick_Plain_3"],
		"ground": ["Brick_Plain_3"],
		"door": ["DoorFrame_Metal_Single", "Door_2"],
		"narrow": "Brick_Plain_3",
		"top": "Cornice_Small_Metal_Center",
		"base": "Brick_Plain_1",
	},
	"garage_block": {
		"w": 2.0,
		"plain": ["Concrete_Plain_3"],
		"window": ["Concrete_Plain_3"],
		"ground": ["Concrete_Plain_3"],
		"door": ["DoorFrame_Metal_Single", "Door_2"],
		"narrow": "Concrete_Plain_3",
		"top": "Cornice_Small_Metal_Center",
		"base": "Concrete_Plain_1",
	},
	"industrial": {
		"w": 2.0,
		"plain": ["Concrete_Plain_3", "Metal_Plain_3", "Concrete_Plain_3"],
		"window": ["Metal_Window_Half"],
		"window_every": 2, # only every other column of a factory wall gets windows
		"ground": ["Concrete_Plain_3"],
		"door": ["DoorFrame_Metal_Single", "Door_2"],
		"narrow": "Concrete_Plain_3",
		"top": "Cornice_Small_Metal_Center",
		"base": "Concrete_Plain_1",
	},
}

## Flat decals (Chicago signs, graffiti, posters) built as quads. Height in meters; width
## follows the image. Names are placed like any other piece, prefixed with "Chicago_".
const DECAL_DIR := "res://assets/textures/chicago/decals/"
const DECAL_H := {
	"SignTaqueria": 0.95, "SignLiquors": 0.95, "SignCarniceria": 0.95, "SignCurrencyExchange": 0.95,
	"GraffitiTag": 1.6, "GraffitiThrowUp": 1.3, "PosterBackOfTheYards": 0.9, "FlyerLostCat": 0.4,
	"SignWeBuyHouses": 0.6, "GhostSign": 2.0, "BoardedWindow": 1.7, "GarageDoor": 2.3,
	"GarageDoorDouble": 2.3, "RollingShutter": 2.5, "MuralFolk": 2.9, "WindowBarsScroll": 1.4,
}
## Window openings that take security bars: piece -> [bottom, height] of the opening in meters.
const BAR_WINDOWS := {"Brick_Window_Trim": [0.31, 2.0], "Trim_Window": [1.12, 1.1]}

## Garrison's props (assets/models/neighborhood/*.glb, baked to one vertex-coloured mesh each),
## placed like pieces with a "Model_" prefix. They are recentred at load: x/z centred on the
## origin, bottom at y = 0. `wall` is how far the wall side sits behind the centre, so a prop
## placed at a wall point backs onto the wall.
const MODEL_DIR := "res://assets/models/neighborhood/"
const MODEL_WALL := {"Stoop": 0.77, "BackPorch": 2.5}
const STORE_SIGNS := ["SignTaqueria", "SignLiquors", "SignCarniceria", "SignCurrencyExchange"]
## Shop signs per business type (map data "biz", from city business licenses and Overture
## places). Signs that haven't been drawn yet are skipped, so dropping a new decal with one of
## these names into assets/textures/chicago/decals/ makes it show up on those shops.
const BIZ_SIGNS := {
	"taqueria": ["SignTaqueria"], "bakery": ["SignPanaderia"], "bar": ["SignTavern", "SignLiquors"],
	"liquor": ["SignLiquors"], "grocery": ["SignSupermercado", "SignCarniceria"],
	"carniceria": ["SignCarniceria"], "currency": ["SignCurrencyExchange"],
	"pawn": ["SignPawnShop", "SignCurrencyExchange"], "phones": ["SignCelulares"],
	"barber": ["SignBarber"], "salon": ["SignBeautySalon"], "laundromat": ["SignLaundromat"],
	"clothing": ["SignRopa"], "hardware": ["SignFerreteria"], "pharmacy": ["SignFarmacia"],
	"clinic": ["SignClinica"], "dollar": ["SignDollarStore"], "tires": ["SignLlantas"],
	"auto": ["SignAutoRepair"], "gas": ["SignGasStation"], "office": ["SignTaxService"],
	"church": ["SignIglesia"], "school": ["SignSchool"], "community": ["SignCommunityCenter"],
}
static var _decal_ok := {}


## The drawn signs for a business type (empty if none are drawn yet).
static func signs_for(biz: String) -> Array:
	var out := []
	for nm in BIZ_SIGNS.get(biz, []):
		if decal_exists(nm):
			out.append(nm)
	return out


static func decal_exists(decal: String) -> bool:
	if not _decal_ok.has(decal):
		_decal_ok[decal] = ResourceLoader.exists(DECAL_DIR + decal + ".webp")
	return _decal_ok[decal]
const WALL_DECALS := ["GraffitiTag", "GraffitiThrowUp", "PosterBackOfTheYards", "SignWeBuyHouses",
		"FlyerLostCat", "GraffitiTag", "GraffitiThrowUp"]

## Pieces that cast their own shadows. Plain walls don't need to: the massing behind them
## already casts the building's shadow, which saves most of the shadow-pass cost.
const SHADOW_PIECES := ["Prop_FireEscape_Bottom", "Prop_FireEscape_Center", "Prop_FireEscape_Top",
		"Brick_BayWindow", "Trim_BayWindow", "Prop_Awning", "Prop_Awning_Pub", "Prop_Awning_Bakery"]

static var _pieces := {} ## name -> Array of [Mesh, Transform3D], shared by all builders

var _batches := {} ## "piece|i" -> Array[Transform3D]
var _batch_mesh := {}
var instance_count := 0
## Where solid extras (stoops) put their colliders; none are made when unset.
var colliders: PropColliders


static func piece_width(piece_name: String) -> float:
	return PIECE_W.get(piece_name, 2.0)


static func _piece(piece_name: String) -> Array:
	if _pieces.has(piece_name):
		return _pieces[piece_name]
	var out := []
	if piece_name == "Proc_GarageDoor":
		out.append([_garage_door_mesh(), Transform3D.IDENTITY])
		_pieces[piece_name] = out
		return out
	if piece_name.begins_with("Model_"):
		var mm := model_mesh(piece_name.trim_prefix("Model_"))
		if mm:
			out.append([mm, Transform3D.IDENTITY])
		_pieces[piece_name] = out
		return out
	if piece_name.begins_with("Chicago_"):
		out.append([_decal_mesh(piece_name.trim_prefix("Chicago_")), Transform3D.IDENTITY])
		_pieces[piece_name] = out
		return out
	var ps: PackedScene = load(MESH_DIR + piece_name + ".gltf")
	if ps == null:
		push_warning("FacadeBuilder: missing piece %s" % piece_name)
	else:
		var root := ps.instantiate()
		_collect(root, Transform3D.IDENTITY, out)
		root.free()
	_pieces[piece_name] = out
	return out


## Plain sectional garage door, 2.6 m x 2.2 m, origin at the bottom centre, used until a
## GarageDoor decal is drawn. Instances are tinted per garage through the colour.
static func _garage_door_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 1.3
	for i in 4:
		# four panels with a slight step between them so the sections read
		var y0 := 0.02 + i * 0.55
		var y1 := y0 + 0.53
		var z := 0.04 + 0.012 * (i % 2)
		var col := Color(0.86, 0.85, 0.82) if i % 2 == 0 else Color(0.8, 0.79, 0.76)
		for v in [Vector3(-w, y0, z), Vector3(w, y1, z), Vector3(w, y0, z), Vector3(-w, y0, z), Vector3(-w, y1, z), Vector3(w, y1, z)]:  # clockwise = front
			st.set_color(col)
			st.set_normal(Vector3.BACK)
			st.add_vertex(v)
	# dark frame around the opening
	var fr := Color(0.18, 0.17, 0.16)
	for r in [[-w - 0.12, -w, 0.0, 2.3], [w, w + 0.12, 0.0, 2.3], [-w - 0.12, w + 0.12, 2.2, 2.32]]:
		for v in [Vector3(r[0], r[2], 0.05), Vector3(r[1], r[3], 0.05), Vector3(r[1], r[2], 0.05),
				Vector3(r[0], r[2], 0.05), Vector3(r[0], r[3], 0.05), Vector3(r[1], r[3], 0.05)]:
			st.set_color(fr)
			st.set_normal(Vector3.BACK)
			st.add_vertex(v)
	var mesh := st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.55
	m.metallic = 0.2
	mesh.surface_set_material(0, m)
	return mesh


static var _models := {}


## One of Garrison's baked props as a recentred mesh with a vertex-colour material (the
## storage tank also gets the weathered steel texture), or null if the file is missing.
static func model_mesh(model: String) -> Mesh:
	if _models.has(model):
		return _models[model]
	var path := MODEL_DIR + model + ".glb"
	var out: ArrayMesh = null
	if ResourceLoader.exists(path):
		var root: Node = (load(path) as PackedScene).instantiate()
		var parts := []
		_collect(root, Transform3D.IDENTITY, parts)
		root.free()
		if not parts.is_empty():
			var src: Mesh = parts[0][0]
			var xf: Transform3D = parts[0][1]
			var aabb := xf * src.get_aabb()
			var c := aabb.get_center()
			xf = Transform3D(Basis.IDENTITY, Vector3(-c.x, -aabb.position.y, -c.z)) * xf
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for s in src.get_surface_count():
				st.append_from(src, s, xf)
			out = st.commit()
			out.surface_set_material(0, model_material(model))
	_models[model] = out
	return out


static func model_material(model: String) -> Material:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.85
	if model == "StorageTank":
		var tex := "TankSteel"
		m.albedo_texture = load("res://assets/textures/chicago/surfaces/%s_BaseColor.webp" % tex)
		m.normal_enabled = true
		m.normal_texture = load("res://assets/textures/chicago/surfaces/%s_Normal.webp" % tex)
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.2
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.roughness = 0.6
	return m


static func _decal_mesh(decal: String) -> Mesh:
	var tex: Texture2D = load(DECAL_DIR + decal + ".webp")
	var h: float = DECAL_H.get(decal, 0.95 if decal.begins_with("Sign") else 1.0)
	var q := QuadMesh.new()
	q.size = Vector2(h * tex.get_width() / tex.get_height(), h)
	q.center_offset = Vector3(0, h * 0.5, 0) # origin at the bottom edge
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.roughness = 0.85
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	q.material = m
	return q


static func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mesh: Mesh = (n as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if m and ResourceLoader.exists(MAT_DIR + m.resource_name + ".tres"):
				mesh.surface_set_material(s, load(MAT_DIR + m.resource_name + ".tres"))
		out.append([mesh, t])
	for c in n.get_children():
		_collect(c, t, out)


## Queues one piece. `xf` maps the piece's local space (along +X, up +Y, outside +Z).
func place(piece_name: String, xf: Transform3D) -> void:
	if piece_name.is_empty():
		return
	var parts := _piece(piece_name)
	for i in parts.size():
		var key := "%s|%d" % [piece_name, i]
		if not _batches.has(key):
			_batches[key] = []
			_batch_mesh[key] = parts[i][0]
		_batches[key].append(xf * (parts[i][1] as Transform3D))
	instance_count += 1


## Places `pieces` across one module `mw` wide centered at `pos`. Narrower pieces repeat;
## extra pieces (a door in its frame) go into the first repeat only, and `fill` (if given)
## takes the other repeats instead of the first piece.
func _fill(pieces: Array, mw: float, x3: Vector3, z3: Vector3, sx: float, sy: float, pos: Vector3,
		fill := "") -> void:
	var frame: String = pieces[0]
	var pw := piece_width(frame)
	var reps := maxi(1, roundi(mw / pw))
	var stretch := sx * mw / (reps * pw)
	for r in reps:
		var off := ((r + 0.5) * pw * stretch) - mw * sx * 0.5
		var xf := Transform3D(Basis(x3 * stretch, Vector3.UP * sy, z3), pos + x3 * off)
		if r > 0 and not fill.is_empty():
			# a filler can be narrower than the frame: centre it in this repeat's slot
			place(fill, Transform3D(Basis(x3 * stretch * pw / piece_width(fill), Vector3.UP * sy, z3), pos + x3 * off))
			continue
		place(frame, xf)
		if r == 0:
			for k in range(1, pieces.size()):
				var extra: String = pieces[k]
				if extra.begins_with("Door_") and DOOR_FRAMES.has(frame):
					var df: Dictionary = DOOR_FRAMES[frame]
					for hx: float in df.leaves:
						var leaf := Transform3D(Basis.IDENTITY.rotated(Vector3.UP, PI) if hx < 0.0 else Basis.IDENTITY,
								Vector3(hx, 0.0, df.z))
						place(extra, xf * leaf)
				else:
					place(extra, xf)


## Walls for one building. `fronts[k]` marks edges that face a street (door, storefront, bay).
## `signs` are the shop signs to use on the front (falls back to STORE_SIGNS on storefronts);
## `boarded` covers some windows with plywood (vacant buildings), if that decal is drawn.
## `opts` turns on extras: stoop (at the front door), porch (wooden back porch on the rear
## wall), bars (security bars on some ground-floor windows), mural (one painted side wall),
## shutters (some storefront bays behind pulled-down rolling shutters).
func dress(poly: PackedVector2Array, ccw: bool, y0: float, wall_h: float, style_name: String,
		fronts: Array, storefront: bool, seed_i: int, fire_escape: bool, signs: Array = [],
		boarded := false, opts := {}) -> void:
	var st: Dictionary = STYLES[style_name]
	var shutters: bool = storefront and (boarded or opts.get("shutters", false)) and decal_exists("RollingShutter")
	var bars: bool = opts.get("bars", false) and decal_exists("WindowBarsScroll")
	var mural_left: bool = opts.get("mural", false) and decal_exists("MuralFolk")
	var garage := style_name.begins_with("garage")
	var board_ok := boarded and decal_exists("BoardedWindow")
	if signs.is_empty() and storefront:
		var drawn := STORE_SIGNS.filter(decal_exists)
		if not drawn.is_empty():
			signs = [drawn[seed_i % drawn.size()]]
	var floors := maxi(1, roundi(wall_h / FLOOR_H))
	var sy := wall_h / (floors * FLOOR_H)
	var n := poly.size()
	var door_done := false
	var escape_done := not fire_escape or floors < 3
	var use_bay: bool = st.has("bay") and floors >= 2 and seed_i % 2 == 0
	# the back porch goes on the wall facing most directly away from the first street front
	var porch_k := -1
	if opts.get("porch", false) and floors >= 3:
		var fk := fronts.find(true)
		if fk >= 0:
			var fd := poly[(fk + 1) % n] - poly[fk]
			var best := -0.5
			for k in n:
				var ed := poly[(k + 1) % n] - poly[k]
				if fronts[k] or ed.length() < 6.0:
					continue
				var dt := ed.normalized().dot(fd.normalized())
				if dt < best:
					best = dt
					porch_k = k
	if porch_k >= 0:
		escape_done = true
	for k in n:
		var a := poly[k]
		var c := poly[(k + 1) % n]
		var d := c - a
		var length := d.length()
		if length < 0.6:
			continue
		var out2 := (Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)).normalized()
		var x3 := Vector3(d.x, 0, d.y) / length
		var z3 := Vector3(out2.x, 0, out2.y)
		var start := a
		if x3.cross(Vector3.UP).dot(z3) < 0.0:
			x3 = -x3
			start = c
		var mw: float = st.w
		if length < mw * 0.75:
			mw = 2.0
		var count := maxi(1, roundi(length / mw))
		var sx := length / (count * mw)
		var is_front: bool = fronts[k]
		var sign_done := false
		var door_at := count / 2 if is_front and not door_done else -1
		if garage and is_front:
			door_at = -1 # the garage door takes the front instead of a man door
			door_done = true
		if door_at >= 0:
			door_done = true
		var bay_at := -1
		if use_bay and is_front and count >= 2 and mw == 2.0:
			bay_at = 0 if door_at != 0 else count - 1
			if count >= 3 and bay_at == count - 1:
				bay_at = count - 2 # a 4 m bay needs two 2 m modules; keep it inside the edge
			use_bay = false
		var porch_at := count / 2 if k == porch_k else -1
		var mural_at := -1
		if mural_left and not is_front and length >= 7.5 and not garage:
			mural_at = count / 2
			mural_left = false
		var escape_at := -1
		if not escape_done and not is_front and count >= 3 and length > 9.0:
			escape_at = count / 2
			escape_done = true
		var m := 0
		while m < count:
			var span := 1
			if m == bay_at and m + 1 < count:
				span = 2 # bay covers two 2 m modules
			var along := (m + span * 0.5) * mw * sx
			var mid := Vector3(start.x, 0, start.y) + x3 * along
			var h_seed := seed_i + k * 31 + m * 7
			for f in floors:
				var pos := Vector3(mid.x, y0 + f * FLOOR_H * sy, mid.z)
				var pieces: Array
				if mw < st.w:
					pieces = [st.narrow]
				elif f == 0:
					if m == door_at:
						pieces = st.door
					elif is_front and storefront:
						pieces = [st.ground[h_seed % st.ground.size()]]
					elif is_front or h_seed % 3 != 0:
						pieces = [st.window[h_seed % st.window.size()]]
					else:
						pieces = [st.ground[h_seed % st.ground.size()]]
				elif m == bay_at and span == 2:
					pieces = [st.bay]
				else:
					# windows line up in columns, as on a real building
					var windowed := (is_front or h_seed % 3 != 0) if not st.has("window_every") \
							else (m % int(st.window_every) == 0)
					var list: Array = st.window if windowed else st.plain
					pieces = [list[h_seed % list.size()]]
				if f == 0 and span == 2:
					# ground floor under a bay: two ordinary modules
					for s in 2:
						var p2 := pos + x3 * (s - 0.5) * mw * sx
						_fill(pieces, mw, x3, z3, sx, sy, p2)
				else:
					_fill(pieces, mw * span, x3, z3, sx, sy, pos,
							st.get("door_fill", "") if m == door_at and f == 0 else "")
				if f == 0 and bars and span == 1 and BAR_WINDOWS.has(pieces[0]) and h_seed % 2 == 0:
					var ob: Array = BAR_WINDOWS[pieces[0]]
					place("Chicago_WindowBarsScroll", Transform3D(Basis(x3 * sx, Vector3.UP * sy * ob[1] / 1.4, z3),
							pos + Vector3.UP * ob[0] * sy + z3 * 0.07))
			if m == bay_at and span == 2:
				# scaled along the wall like the bay above it (sx), so it lines up with it
				var bb := Basis(x3 * sx, Vector3.UP, z3)
				place("Floor_BayWindow", Transform3D(bb, Vector3(mid.x, y0 + FLOOR_H * sy, mid.z)))
				place("Floor_BayWindow", Transform3D(bb, Vector3(mid.x, y0 + wall_h + 0.1, mid.z)))
			if is_front and storefront and m != door_at and st.has("awning") and h_seed % 2 == 0:
				var aw: Array = st.awning
				place(aw[h_seed % aw.size()], Transform3D(Basis(x3 * sx * 0.7, Vector3.UP * sy, z3),
						Vector3(mid.x, y0 - 0.2 * sy, mid.z)))
			var bb2 := Basis(x3, Vector3.UP, z3)
			var shut := shutters and is_front and m != door_at and (boarded or h_seed % 5 == 0)
			if shut:
				# pulled-down rolling shutter over the storefront glass
				place("Chicago_RollingShutter", Transform3D(Basis(x3 * mw * sx * 0.92 / 5.04, Vector3.UP * sy * 0.92, z3),
						Vector3(mid.x, y0 + 0.1 * sy, mid.z) + z3 * 0.1))
			if m == door_at and opts.get("stoop", false) and not storefront and mw == st.w:
				# the door sits in the first repeat of its module (see _fill)
				var dpw := piece_width(st.door[0])
				var reps := maxi(1, roundi(mw / dpw))
				var doff := 0.5 * dpw * sx * mw / (reps * dpw) - mw * sx * 0.5
				var dp := mid + x3 * doff
				place("Model_Stoop", Transform3D(Basis(x3, Vector3.UP * 0.5, z3 * 0.8),
						Vector3(dp.x, y0 - 0.02, dp.z) + z3 * (0.77 * 0.8 + 0.03)))
				if colliders:
					# the steps as a ramp from the door (model 1.92 m tall x0.5) down to the walk
					colliders.ramp(Vector3(dp.x, y0 - 0.02, dp.z) + z3 * 0.05, z3, 1.22, 0.96, 1.6)
			if m == porch_at:
				place("Model_BackPorch", Transform3D(Basis(x3, Vector3.UP * sy, z3), Vector3(mid.x, y0, mid.z) + z3 * 2.52))
			if m == mural_at:
				place("Chicago_MuralFolk", Transform3D(bb2, Vector3(mid.x, y0 + 0.25, mid.z) + z3 * 0.05))
			if is_front and not signs.is_empty() and not sign_done and (m != door_at or count == 1) \
					and (h_seed % 2 == 1 or m == count - 1 or not storefront):
				# a shop sign over the storefront glass (or beside the door), one per street front
				var sign_name: String = signs[(seed_i + k) % signs.size()]
				place("Chicago_" + sign_name, Transform3D(bb2, Vector3(mid.x, y0 + 2.3 * sy, mid.z) + z3 * 0.12))
				sign_done = true
			elif garage and is_front and m == 0:
				# garage doors facing the alley: a double door on two-car fronts, else one per ~3.2 m
				var nd := clampi(int(length / 3.2), 1, 3)
				var dname := "Chicago_GarageDoor" if decal_exists("GarageDoor") else "Proc_GarageDoor"
				if length > 5.6 and length < 8.5 and seed_i % 3 != 0 and decal_exists("GarageDoorDouble"):
					var gw := minf(1.0, (length - 0.6) / 5.41)
					var gc := Vector3(start.x, 0, start.y) + x3 * length * 0.5
					place("Chicago_GarageDoorDouble", Transform3D(Basis(x3 * gw, Vector3.UP, z3), Vector3(gc.x, y0, gc.z) + z3 * 0.02))
					nd = 0
				for di in nd:
					var gpos := Vector3(start.x, 0, start.y) + x3 * length * (di + 0.5) / nd
					place(dname, Transform3D(Basis(x3, Vector3.UP, z3), Vector3(gpos.x, y0, gpos.z) + z3 * 0.02))
			elif not is_front and style_name != "industrial" and m != escape_at and m != mural_at \
					and m != porch_at and h_seed % 9 == 4 \
					and decal_exists(WALL_DECALS[(h_seed / 9) % WALL_DECALS.size()]):
				# graffiti and posters on side and back walls, at street level (if that art is in)
				var dn: String = WALL_DECALS[(h_seed / 9) % WALL_DECALS.size()]
				var lift := 0.3 if dn.begins_with("Graffiti") else 1.3
				place("Chicago_" + dn, Transform3D(bb2, Vector3(mid.x, y0 + lift, mid.z) + z3 * (0.04 + 0.002 * (h_seed % 5))))
			if board_ok and m != door_at and m != porch_at and (is_front or h_seed % 2 == 0):
				for f in floors:
					if (f == 0 and not shut) or (f > 0 and (h_seed + f) % 3 != 0):
						place("Chicago_BoardedWindow", Transform3D(bb2, Vector3(mid.x, y0 + (f * FLOOR_H + 0.75) * sy, mid.z) + z3 * 0.08))
			if m == escape_at:
				_fire_escape(mid, x3, z3, y0, floors, sy)
			m += span
		# foundation strip and cornice run in 2 m steps whatever the module width
		var c2 := maxi(1, roundi(length / 2.0))
		var s2 := length / (c2 * 2.0)
		for i in c2:
			var mid2 := Vector3(start.x, 0, start.y) + x3 * (i + 0.5) * 2.0 * s2
			place(st.base, Transform3D(Basis(x3 * s2, Vector3.UP * 0.8, z3), Vector3(mid2.x, y0 - 0.8, mid2.z)))
			place(st.top, Transform3D(Basis(x3 * s2, Vector3.UP * 0.6, z3), Vector3(mid2.x, y0 + wall_h, mid2.z)))


func _fire_escape(mid: Vector3, x3: Vector3, z3: Vector3, y0: float, floors: int, sy: float) -> void:
	var b := Basis(x3, Vector3.UP, z3)
	place("Prop_FireEscape_Bottom", Transform3D(b, Vector3(mid.x, y0 + FLOOR_H * sy, mid.z)))
	for f in range(2, floors):
		var nm := "Prop_FireEscape_Top" if f == floors - 1 else "Prop_FireEscape_Center"
		place(nm, Transform3D(b, Vector3(mid.x, y0 + f * FLOOR_H * sy, mid.z)))


## Adds the batched pieces under `parent` as MultiMeshInstance3D nodes and clears the queue.
func commit(parent: Node3D) -> int:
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
		mmi.multimesh = mm
		if not (key as String).get_slice("|", 0) in SHADOW_PIECES:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mmi)
		nodes += 1
	_batches.clear()
	_batch_mesh.clear()
	return nodes
