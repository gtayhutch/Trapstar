class_name MetroCar
extends StaticBody3D
## One rail car. Local frame: x along the track (car is `length` long, centered),
## y up with 0 at the floor, z across with the doors on the `door_side` (+1/-1).
## The car is a StaticBody3D moved by MetroLine each physics step, which also
## carries anyone standing inside along with it.

const HEIGHT := 2.45
const DOOR_X := [-3.6, 3.6]
const DOOR_W := 1.3
const DOOR_H := 2.0
## The cab model (train_cab_front.glb) sits past each driving end of the car.
const CAB_DEPTH := 2.0
## Cab model's wheel bottoms are at its origin; the car's are 1 m under the floor.
const CAB_Y := -1.0

const STEEL := Color(0.62, 0.64, 0.66)
const STEEL_DARK := Color(0.4, 0.41, 0.43)
const GLASS := Color(0.08, 0.1, 0.12)
const UNDER := Color(0.13, 0.13, 0.14)
const FLOOR := Color(0.3, 0.29, 0.28)
const SEAT := Color(0.55, 0.28, 0.17)
const POLE := Color(0.75, 0.75, 0.72)

static var _mesh_cache := {}
static var _light_mat: StandardMaterial3D
static var _glass_mat: StandardMaterial3D
static var _door_mesh: BoxMesh

var length := 14.0
var width := 2.8
var door_side := 1
var stripe := Color(0.7, 0.33, 0.16)
## 0 closed, 1 open.
var doors := 0.0:
	set(value):
		if not is_equal_approx(value, doors) or _door_nodes.is_empty():
			doors = value
			_apply_doors()
var _door_nodes: Array[Node3D] = []
var _door_shapes: Array[CollisionShape3D] = []
var _signs: Array[Label3D] = []


func setup(car_length: float, car_width: float, side: int, line_color: Color, cab_front: bool, cab_back: bool) -> void:
	length = car_length
	width = car_width
	door_side = side
	stripe = line_color
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = _body_mesh(cab_front, cab_back)
	add_child(mi)
	_build_collision()
	_build_doors()
	for e in [1, -1]:
		if cab_front if e > 0 else cab_back:
			_add_cab(e)
			_add_sign(e)
	_add_decals()
	doors = 0.0


## Shows the destination on the end signs.
func set_destination(text: String) -> void:
	for s in _signs:
		s.text = text


## True when a world point (a body's feet) is inside the car's cabin. The top
## stops well under the roof, so someone standing on the roof isn't carried.
func contains(p: Vector3) -> bool:
	var l := global_transform.affine_inverse() * p
	return absf(l.x) < length * 0.5 and absf(l.z) < width * 0.5 and l.y > -0.5 and l.y < HEIGHT - 0.6


func _body_mesh(cab_front: bool, cab_back: bool) -> ArrayMesh:
	var key := "%d_%s_%s_%s_%.1f" % [door_side, cab_front, cab_back, stripe.to_html(), length]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	if _light_mat == null:
		_light_mat = MetroMesh.glow_material(Color(1.0, 0.97, 0.88), 1.6)
		_glass_mat = StandardMaterial3D.new()
		_glass_mat.albedo_color = Color(0.16, 0.2, 0.24, 0.35)
		_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass_mat.roughness = 0.08
		_glass_mat.metallic = 0.2
		_glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var L := length
	var W := width
	var hl := L * 0.5
	var hw := W * 0.5
	var p := MetroMesh.Parts.new()
	p.overrides = {"glass": _glass_mat, "light": _light_mat}
	# Underframe, trucks and floor.
	p.abox("fluted", Vector3(0, -0.15, 0), Vector3(L, 0.3, W), Color(0.62, 0.62, 0.64))
	p.abox("plain", Vector3(0, -0.45, 0), Vector3(L - 1.6, 0.3, W - 0.3), UNDER)
	for x in [-hl + 2.2, hl - 2.2]:
		p.abox("plain", Vector3(x, -0.6, 0), Vector3(2.4, 0.4, W - 0.5), UNDER)
		for z in [-0.72, 0.72]:
			p.abox("plain", Vector3(x - 0.75, -0.66, z), Vector3(0.68, 0.68, 0.12), Color(0.08, 0.08, 0.08))
			p.abox("plain", Vector3(x + 0.75, -0.66, z), Vector3(0.68, 0.68, 0.12), Color(0.08, 0.08, 0.08))
	p.abox("train_floor", Vector3(0, 0.005, 0), Vector3(L - 0.2, 0.01, W - 0.2), Color.WHITE)
	# Roof.
	p.abox("fluted", Vector3(0, HEIGHT + 0.07, 0), Vector3(L, 0.14, W), Color.WHITE)
	p.abox("fluted", Vector3(0, HEIGHT + 0.2, 0), Vector3(L - 0.3, 0.14, W - 0.7), Color.WHITE)
	p.abox("ceiling", Vector3(0, HEIGHT - 0.02, 0), Vector3(L - 0.6, 0.04, W - 0.3), Color.WHITE)
	# Side walls: steel below, a dark window band, steel above, a stripe in the line color.
	for side in [-1, 1]:
		var z: float = side * (hw - 0.04)
		var spans: Array = [[-hl, hl]]
		if side == door_side:
			spans = []
			var x0 := -hl
			for dx in DOOR_X:
				spans.append([x0, dx - DOOR_W * 0.5])
				x0 = dx + DOOR_W * 0.5
			spans.append([x0, hl])
			for dx in DOOR_X:
				p.abox("fluted", Vector3(dx, (DOOR_H + HEIGHT) * 0.5, z), Vector3(DOOR_W, HEIGHT - DOOR_H, 0.08), Color.WHITE)
				p.abox("plain", Vector3(dx, -0.01, z - side * 0.1), Vector3(DOOR_W, 0.02, 0.2), Color(0.85, 0.7, 0.2))
		for sp in spans:
			var a: float = sp[0]
			var b: float = sp[1]
			var cx := (a + b) * 0.5
			var w := b - a
			p.abox("fluted", Vector3(cx, 0.48, z), Vector3(w, 0.96, 0.08), Color.WHITE)
			p.abox("glass", Vector3(cx, 1.4, z), Vector3(w, 0.88, 0.02), GLASS)
			p.abox("fluted", Vector3(cx, 2.15, z), Vector3(w, 0.6, 0.08), Color.WHITE)
			p.abox("plain", Vector3(cx, 0.8, z + side * 0.045), Vector3(w, 0.14, 0.01), stripe)
			# window mullions
			var n := int(w / 2.2)
			for k in range(1, n + 1):
				var mx := a + w * k / float(n + 1)
				p.abox("fluted", Vector3(mx, 1.4, z + side * 0.02), Vector3(0.08, 0.88, 0.04), Color.WHITE)
		# bench seats along the wall, between the doors
		for sp in [[-hl + 0.4, DOOR_X[0] - DOOR_W * 0.5 - 0.3], [DOOR_X[0] + DOOR_W * 0.5 + 0.3, DOOR_X[1] - DOOR_W * 0.5 - 0.3], [DOOR_X[1] + DOOR_W * 0.5 + 0.3, hl - 0.4]]:
			var a2: float = sp[0]
			var b2: float = sp[1]
			p.abox("seat", Vector3((a2 + b2) * 0.5, 0.22, side * (hw - 0.32)), Vector3(b2 - a2, 0.44, 0.5), Color(0.75, 0.75, 0.75))
			p.abox("seat", Vector3((a2 + b2) * 0.5, 0.46, side * (hw - 0.32)), Vector3(b2 - a2, 0.06, 0.5), Color.WHITE)
			p.abox("seat", Vector3((a2 + b2) * 0.5, 0.8, side * (hw - 0.1)), Vector3(b2 - a2, 0.6, 0.06), Color.WHITE)
	# Poles by each door.
	for dx in DOOR_X:
		for off in [-1.0, 1.0]:
			p.abox("plain", Vector3(dx + off, HEIGHT * 0.5, 0), Vector3(0.05, HEIGHT, 0.05), POLE)
	p.abox("plain", Vector3(0, 1.95, -0.35), Vector3(L - 1.0, 0.04, 0.04), POLE)
	p.abox("plain", Vector3(0, 1.95, 0.35), Vector3(L - 1.0, 0.04, 0.04), POLE)
	# End walls, with a windshield, headlights and marker lights on cab ends.
	for e in [-1, 1]:
		var x: float = e * (hl - 0.04)
		var cab: bool = cab_front if e > 0 else cab_back
		p.abox("fluted", Vector3(x, 0.48, 0), Vector3(0.08, 0.96, W), Color.WHITE)
		p.abox("fluted", Vector3(x, 2.15, 0), Vector3(0.08, 0.6, W), Color.WHITE)
		if cab:
			p.abox("glass", Vector3(x, 1.4, 0), Vector3(0.02, 0.88, W), GLASS)
		else:
			p.abox("fluted", Vector3(x, 1.4, -hw + 0.4), Vector3(0.08, 0.88, 0.8), Color.WHITE)
			p.abox("fluted", Vector3(x, 1.4, hw - 0.4), Vector3(0.08, 0.88, 0.8), Color.WHITE)
			p.abox("glass", Vector3(x, 1.4, 0), Vector3(0.02, 0.88, W - 1.6), GLASS)
		if cab:
			p.abox("plain", Vector3(x + e * 0.03, 0.8, 0), Vector3(0.02, 0.14, W - 0.1), stripe)
			p.abox("fluted", Vector3(x - e * 0.6, 1.0, -hw + 0.5), Vector3(0.05, 2.0, 0.05), Color(0.62, 0.62, 0.64))
		else:
			# gangway bellows between cars
			p.abox("plain", Vector3(x + e * 0.3, 1.1, 0), Vector3(0.55, 2.1, 1.2), UNDER)
	# Emissive bits: ceiling light strip, headlights.
	p.abox("light", Vector3(0, HEIGHT - 0.06, 0), Vector3(L - 1.5, 0.03, 0.25))
	var mesh := p.commit()
	_mesh_cache[key] = mesh
	return mesh


func _add_cab(end: int) -> void:
	var cab := MetroMaterials.model("train_cab_front")
	if cab == null:
		return
	var n: Node3D = cab.instantiate()
	n.name = "Cab_%s" % ("front" if end > 0 else "back")
	n.position = Vector3(end * (length * 0.5 + CAB_DEPTH * 0.5), CAB_Y, 0)
	n.rotation.y = PI * 0.5 * end
	add_child(n)
	for mi in n.find_children("Cab shell*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = MetroMaterials.triplanar("fluted")
	_shape(Vector3(end * (length * 0.5 + CAB_DEPTH * 0.5), 1.0, 0), Vector3(CAB_DEPTH, 3.4, width))


## Ads above the windows and a route map over each end door, inside the car.
func _add_decals() -> void:
	var hl := length * 0.5
	var hw := width * 0.5
	var spans := [[-hl + 0.4, DOOR_X[0] - DOOR_W * 0.5 - 0.2], [DOOR_X[0] + DOOR_W * 0.5 + 0.2, DOOR_X[1] - DOOR_W * 0.5 - 0.2], [DOOR_X[1] + DOOR_W * 0.5 + 0.2, hl - 0.4]]
	var k := get_instance_id() % 3
	for side in [-1, 1]:
		for sp in spans:
			var cx: float = (sp[0] + sp[1]) * 0.5
			var w: float = minf(sp[1] - sp[0] - 0.2, 2.8)
			# facing into the car (-side along z)
			var b := Basis(Vector3.UP, 0.0 if side < 0 else PI)
			_decal("car_ad_%d" % (1 + k % 3), Transform3D(b, Vector3(cx, 2.1, side * (hw - 0.09))), w)
			k += 1
	for e in [-1, 1]:
		var b := Basis(Vector3.UP, PI * 0.5 if e < 0 else -PI * 0.5)
		_decal("route_map_strip", Transform3D(b, Vector3(e * (hl - 0.09), 2.15, 0)), 1.9)


func _decal(name_: String, xf: Transform3D, w: float) -> void:
	var tex := MetroMaterials.decal(name_)
	if tex == null:
		return
	var sp := Sprite3D.new()
	sp.texture = tex
	sp.pixel_size = w / float(tex.get_width())
	sp.shaded = true
	sp.double_sided = false
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sp.transform = xf
	add_child(sp)


func _shape(center: Vector3, size: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = center
	add_child(cs)
	return cs


func _build_collision() -> void:
	var hl := length * 0.5
	var hw := width * 0.5
	_shape(Vector3(0, -0.15, 0), Vector3(length, 0.3, width))
	_shape(Vector3(0, HEIGHT + 0.07, 0), Vector3(length, 0.14, width))
	_shape(Vector3(-hl + 0.05, HEIGHT * 0.5, 0), Vector3(0.1, HEIGHT, width))
	_shape(Vector3(hl - 0.05, HEIGHT * 0.5, 0), Vector3(0.1, HEIGHT, width))
	for side in [-1, 1]:
		var z: float = side * (hw - 0.05)
		if side != door_side:
			_shape(Vector3(0, HEIGHT * 0.5, z), Vector3(length, HEIGHT, 0.1))
			continue
		var x0 := -hl
		for dx in DOOR_X:
			var x1: float = dx - DOOR_W * 0.5
			_shape(Vector3((x0 + x1) * 0.5, HEIGHT * 0.5, z), Vector3(x1 - x0, HEIGHT, 0.1))
			x0 = dx + DOOR_W * 0.5
			_door_shapes.append(_shape(Vector3(dx, HEIGHT * 0.5, z), Vector3(DOOR_W, HEIGHT, 0.1)))
		_shape(Vector3((x0 + hl) * 0.5, HEIGHT * 0.5, z), Vector3(hl - x0, HEIGHT, 0.1))


func _build_doors() -> void:
	if _door_mesh == null:
		_door_mesh = BoxMesh.new()
		_door_mesh.size = Vector3(DOOR_W * 0.5, DOOR_H, 0.05)
		var m := StandardMaterial3D.new()
		m.albedo_color = STEEL.lightened(0.05)
		m.metallic = 0.4
		m.roughness = 0.4
		_door_mesh.material = m
	var hw := width * 0.5
	for dx in DOOR_X:
		for leaf in [-1, 1]:
			var d := MeshInstance3D.new()
			d.mesh = _door_mesh
			d.set_meta("closed_x", dx + leaf * DOOR_W * 0.25)
			d.set_meta("leaf", leaf)
			d.position = Vector3(dx + leaf * DOOR_W * 0.25, DOOR_H * 0.5, door_side * (hw - 0.06))
			add_child(d)
			_door_nodes.append(d)
			# small window in each leaf
			var win := MeshInstance3D.new()
			var wm := BoxMesh.new()
			wm.size = Vector3(DOOR_W * 0.5 - 0.2, 0.7, 0.06)
			var gm := StandardMaterial3D.new()
			gm.albedo_color = Color(0.16, 0.2, 0.24, 0.35)
			gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gm.roughness = 0.1
			wm.material = gm
			win.mesh = wm
			win.position = Vector3(0, 0.35, 0)
			d.add_child(win)


func _apply_doors() -> void:
	for d in _door_nodes:
		d.position.x = float(d.get_meta("closed_x")) + int(d.get_meta("leaf")) * DOOR_W * 0.48 * doors
	var closing := not _door_shapes.is_empty() and _door_shapes[0].disabled and doors <= 0.6
	for cs in _door_shapes:
		cs.disabled = doors > 0.6
	if closing and is_inside_tree():
		_clear_doorways()


## Doors are about to go solid: anyone standing in a doorway steps to whichever
## side they're mostly on, instead of getting stuck in the door.
func _clear_doorways() -> void:
	var hw := width * 0.5
	for body in get_tree().get_nodes_in_group("player"):
		var b := body as Node3D
		if b == null:
			continue
		var l := global_transform.affine_inverse() * b.global_position
		if l.y < -0.5 or l.y > DOOR_H:
			continue
		for dx in DOOR_X:
			if absf(l.x - dx) < DOOR_W * 0.5 + 0.3 and absf(absf(l.z) - hw) < 0.45:
				var inside := absf(l.z) < hw
				l.z = signf(l.z) * (hw - 0.5 if inside else hw + 0.5)
				var to := global_transform * l
				if b.has_method("carry"):
					b.carry(to)
				else:
					b.global_position = to


func _add_sign(end: int) -> void:
	var l := Label3D.new()
	l.font_size = 26
	l.pixel_size = 0.006
	l.outline_size = 0
	l.modulate = Color(1.0, 0.72, 0.3)
	l.double_sided = false
	l.position = Vector3(end * (length * 0.5 + CAB_DEPTH + 0.07), 2.34, 0)
	l.rotation.y = PI * 0.5 if end > 0 else -PI * 0.5
	l.text = ""
	add_child(l)
	_signs.append(l)
