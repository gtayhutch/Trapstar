extends Node3D
## Lineup render of Garrison's Tripo NPCs. Run: godot --rendering-method forward_plus res://_lineup.tscn
## (scene with this script). Row 1: all models idle/walk from the front. Row 2: one model's walk
## cycle from the side.
const NAMES := CrowdCharacter.MODELS
func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("tripo_lineup renders a picture: run it with a window (no --headless)")
		get_tree().quit(1)
		return
	var mode := OS.get_environment("LINEUP")
	var i := 0
	if mode == "side":
		for k in NAMES.size():
			var n: Node3D = (load("res://assets/npcs/%s/%s.scn" % [NAMES[k], NAMES[k]]) as PackedScene).instantiate()
			add_child(n)
			n.position = Vector3(k * 0.9 - NAMES.size() * 0.45, 0, 0)
			n.rotation.y = PI / 2
			var ap: AnimationPlayer = n.get_node("AnimationPlayer")
			ap.play(&"walk")
			ap.seek(k * 0.19, true)
			ap.pause()
	else:
		for nm in NAMES:
			var n: Node3D = (load("res://assets/npcs/%s/%s.scn" % [nm, nm]) as PackedScene).instantiate()
			add_child(n)
			n.position = Vector3(i * 0.9 - NAMES.size() * 0.45, 0, 0)
			var ap: AnimationPlayer = n.get_node("AnimationPlayer")
			ap.play(&"idle")
			ap.seek(0.4, true)
			ap.pause()
			i += 1
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(40, 40); g.mesh = pm
	add_child(g)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.5, 0.55, 0.6)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.6)
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 20, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.2, 7.5)
	cam.fov = 55
	add_child(cam)
	cam.look_at(Vector3(0, 0.9, 0))
	for k in 20: await get_tree().process_frame
	# user://shots/ works on every OS (on Windows it's under %APPDATA%/Godot/app_userdata/Trapstar).
	DirAccess.make_dir_recursive_absolute("user://shots")
	var shot := "user://shots/tripo_%s.png" % (mode if mode != "" else "front")
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_error("tripo_lineup: the viewport gave no image")
		get_tree().quit(1)
		return
	img.save_png(shot)
	print("saved ", ProjectSettings.globalize_path(shot))
	get_tree().quit()
