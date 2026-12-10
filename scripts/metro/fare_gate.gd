class_name FareGate
extends StaticBody3D
## Turnstile at the foot of a station ramp. Pay the fare to open it; a paid fare
## works at every gate for a while (a transfer). Walking out from the platform
## side opens it on its own. MetroLine works out when it is open.

var line: MetroLine
var station_name := ""
var open := false:
	set(value):
		if value != open:
			open = value
			# Open: walk through, but the look-at ray still finds it ("Fare paid").
			set_deferred("collision_layer", PhysicsLayers.INTERACT if value else PhysicsLayers.WORLD)
			if _arms:
				_arms.visible = not value
var _shape: CollisionShape3D
var _arms: Node3D
var _beep: AudioStreamPlayer3D


func setup(width: float, color: Color) -> void:
	_shape = CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.25, 1.5, width)
	_shape.shape = b
	_shape.position = Vector3(0, 0.75, 0)
	add_child(_shape)
	var n := maxi(2, int(width / 0.9))
	var turnstile := MetroMaterials.model("turnstile")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in n + 1:
		var z := -width * 0.5 + width * k / float(n)
		if turnstile:
			# card reader faces the street side (-x)
			var t: Node3D = turnstile.instantiate()
			t.position = Vector3(0, 0, z)
			t.rotation.y = -PI * 0.5
			add_child(t)
		else:
			MetroMesh.abox(st, Vector3(0, 0.5, z), Vector3(0.5, 1.0, 0.18), Color(0.55, 0.56, 0.58))
			MetroMesh.abox(st, Vector3(0, 1.02, z), Vector3(0.52, 0.05, 0.2), color)
	if turnstile == null:
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = MetroMesh.vertex_material(0.5, 0.4)
		add_child(mi)
	_beep = AudioStreamPlayer3D.new()
	_beep.stream = MetroMaterials.sound("gate_beep")
	_beep.bus = "SFX"
	_beep.unit_size = 4.0
	_beep.position = Vector3(0, 1.0, 0)
	add_child(_beep)
	_arms = Node3D.new()
	_arms.position = Vector3(0, 0.85, 0)
	add_child(_arms)
	var arm := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.05, width - 0.2)
	var am := StandardMaterial3D.new()
	am.albedo_color = Color(0.8, 0.8, 0.78)
	am.metallic = 0.6
	bm.material = am
	arm.mesh = bm
	arm.position = Vector3(0, 0.0, 0)
	_arms.add_child(arm)


func get_prompt(_player: Node) -> String:
	if line == null:
		return ""
	if line.fare_valid():
		return "Fare paid. Walk through"
	if not Economy.can_afford(MetroLine.FARE):
		return "Fare $%d. Not enough cash" % MetroLine.FARE
	return "[E] Pay fare ($%d)" % MetroLine.FARE


func interact(_player: Node) -> void:
	if line == null or line.fare_valid():
		return
	if line.pay_fare():
		if _beep and _beep.stream:
			_beep.play()
		else:
			Sfx.play_ui(self, Sfx.BUY, -10.0)
		SliceUtil.toast(get_tree(), "Fare paid. Transfers free for a while.")
	else:
		Sfx.play_ui(self, Sfx.ERROR, -10.0)
