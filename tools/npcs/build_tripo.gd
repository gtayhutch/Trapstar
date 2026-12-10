extends SceneTree
## Builds game-ready NPC scenes from Garrison's Tripo FBX exports (Mixamo rig, T-pose, no clips).
## For each model: loads the FBX, makes mesh LODs, swaps in a material that uses the downsized
## textures (prep_textures.py) and scales to a real height. Clips: if the export carries Tripo's
## own animations (walk, wait, run, greet_02) they are used, renamed walk / idle / run / greet,
## with the forward root motion taken out of walk and run (the walking speed is stored in the
## scene's "walk_speed" meta). Otherwise the Kenney walk / idle / run clips are retargeted onto
## the Mixamo skeleton. Either way they are saved as an AnimationLibrary inside the scene.
##
## Run from the repo: godot --headless -s res://tools/npcs/build_tripo.gd -- <models/npcs dir>
## Writes res://assets/npcs/<name>/<name>.scn
##
## Playable characters: add `--out res://assets/characters/ --all-clips` to keep every clip in
## the export (names lowercased with spaces as underscores, greet_02 as greet; walk, run and
## run_upstairs walk in place).

const NPC_OUT := "res://assets/npcs/"
## Source clips: Kenney Animated Characters (CC0, T-pose humanoid with real proportions).
const KD := "res://assets/kenney/characters/anims/"
const CLIPS := {"walk": [KD + "walk.glb", "Walk"], "idle": [KD + "idle.glb", "Idle"], "run": [KD + "run.glb", "Run"]}
const FPS := 30.0
const HEIGHT_F := 1.68
const HEIGHT_M := 1.78
## m/s at which the retargeted Kenney walk plays at speed 1 (measured).
const KENNEY_WALK_SPEED := 1.05

## target bone -> [source bone, target child for direction, source child for direction]
## Empty child = keep the delta as is (no rest alignment).
const MAP := {
	"Hips": ["Hips", "Spine", "Spine"],
	"Spine": ["Spine", "Spine1", "Chest"],
	"Spine1": ["Chest", "Spine2", "UpperChest"],
	"Spine2": ["UpperChest", "Neck", "Neck"],
	"Neck": ["Neck", "Head", "Head"],
	"Head": ["Head", "", ""],
	"LeftShoulder": ["LeftShoulder", "LeftArm", "LeftArm"],
	"LeftArm": ["LeftArm", "LeftForeArm", "LeftForeArm"],
	"LeftForeArm": ["LeftForeArm", "LeftHand", "LeftHand"],
	"LeftHand": ["LeftHand", "@LeftForeArm", ""],
	"RightShoulder": ["RightShoulder", "RightArm", "RightArm"],
	"RightArm": ["RightArm", "RightForeArm", "RightForeArm"],
	"RightForeArm": ["RightForeArm", "RightHand", "RightHand"],
	"RightHand": ["RightHand", "@RightForeArm", ""],
	"LeftUpLeg": ["LeftUpLeg", "LeftLeg", "LeftLeg"],
	"LeftLeg": ["LeftLeg", "LeftFoot", "LeftFoot"],
	"LeftFoot": ["LeftFoot", "LeftToeBase", "LeftToes"],
	"LeftToeBase": ["LeftToes", "", ""],
	"RightUpLeg": ["RightUpLeg", "RightLeg", "RightLeg"],
	"RightLeg": ["RightLeg", "RightFoot", "RightFoot"],
	"RightFoot": ["RightFoot", "RightToeBase", "RightToes"],
	"RightToeBase": ["RightToes", "", ""],
}
const PRE := "mixamorig_"
## Tripo clip name -> game clip name, and whether it loops.
const OWN_CLIPS := {"walk": ["walk", true], "wait": ["idle", true], "run": ["run", true], "greet_02": ["greet", false]}
## Measured from the source idle pose, the swing can be scaled: legs/hips by LEG_K, arms by ARM_K.
## ARM_DOWN turns the arms toward the body (degrees), for sources whose arms stick out.
## --all-clips: which clips loop, and which have their forward travel taken out.
const LOOPED := ["idle", "wait", "walk", "run", "run_upstairs", "look_around"]
const IN_PLACE := ["walk", "run", "run_upstairs"]
const LEG_K := 1.0
const ARM_K := 1.0
const ARM_DOWN := 10.0
const LEG_BONES := ["Hips", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot"]
const ARM_BONES := ["LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand", "RightShoulder", "RightArm", "RightForeArm", "RightHand"]

var _idle: Animation
var OUT := NPC_OUT
var _all_clips := false


var _failed := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var src_dir: String = args[0]
	var i := args.find("--out")
	if i >= 0:
		OUT = args[i + 1]
		if not OUT.ends_with("/"):
			OUT += "/"  # paths below are built as OUT + name + "/"
	_all_clips = args.has("--all-clips")
	var qs: Skeleton3D
	var anims := {}
	for clip: String in CLIPS:
		var q: Node = (load(CLIPS[clip][0]) as PackedScene).instantiate()
		if qs == null:
			qs = q.find_children("*", "Skeleton3D", true, false)[0]
		var qa: AnimationPlayer = q.find_child("AnimationPlayer", true, false)
		anims[clip] = qa.get_animation(CLIPS[clip][1])
	_idle = anims["idle"]
	for d in DirAccess.get_directories_at(src_dir):
		var files := DirAccess.get_files_at(src_dir.path_join(d))
		var fbx := ""
		for f in files:
			if f.get_extension().to_lower() == "fbx":
				fbx = src_dir.path_join(d).path_join(f)
		if fbx == "":
			print("skip ", d, " (no fbx)")
			continue
		_build(d, fbx, qs, anims)
	quit(1 if _failed else 0)


func _build(name: String, fbx: String, qs: Skeleton3D, anims: Dictionary) -> void:
	var doc := FBXDocument.new()
	var st := FBXState.new()
	if doc.append_from_file(fbx, st) != OK:
		push_error("can't read " + fbx)
		_failed = true
		return
	# LODs first: the scene caches the mesh it builds
	var im: ImporterMesh = st.get_meshes()[0].mesh
	im.generate_lods(60.0, 25.0, [])
	var src_root: Node = doc.generate_scene(st)
	var sk: Skeleton3D = src_root.find_children("*", "Skeleton3D", true, false)[0]
	var smi: MeshInstance3D = src_root.find_children("*", "MeshInstance3D", true, false)[0]
	var own: AnimationPlayer = null
	var aps := src_root.find_children("*", "AnimationPlayer", true, false)
	if not aps.is_empty() and (aps[0] as AnimationPlayer).has_animation("walk"):
		own = aps[0]
	var borrowed: Node = null
	if own == null and _all_clips:
		# An outfit exported without clips borrows them from another outfit of the same
		# character: same Tripo rig and bone names, so the tracks fit as they are.
		borrowed = _sibling_clips(fbx.get_base_dir().get_base_dir(), name)
		if borrowed:
			own = borrowed.find_children("*", "AnimationPlayer", true, false)[0]
	var mesh: ArrayMesh = smi.mesh
	var tris := 0
	var a := mesh.surface_get_arrays(0)
	tris = (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	var aabb := smi.get_aabb()
	var female := name.contains("female")
	var height := HEIGHT_F if female else HEIGHT_M
	var s := height / aabb.size.y

	var dir := OUT + name + "/"
	var mat := StandardMaterial3D.new()
	mat.resource_name = name
	mat.albedo_texture = load(dir + name + "_Albedo.png")
	mat.normal_enabled = true
	mat.normal_texture = load(dir + name + "_Normal.png")
	if ResourceLoader.exists(dir + name + "_Roughness.png"):
		mat.roughness_texture = load(dir + name + "_Roughness.png")
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		mat.roughness = 1.0
	else:
		mat.roughness = 0.85 # export without a roughness map: matte cloth and skin
	mat.metallic = 0.0
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mesh.surface_set_material(0, mat)
	mesh.resource_name = name

	var skin: Skin = smi.skin
	var root := Node3D.new()
	root.name = name
	var rig := Node3D.new()
	rig.name = "Rig"
	rig.scale = Vector3.ONE * s
	root.add_child(rig)
	sk.owner = null
	sk.get_parent().remove_child(sk)
	for c in sk.get_children():
		sk.remove_child(c)
		c.free()
	sk.name = "Skeleton3D"
	rig.add_child(sk)
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = mesh
	sk.add_child(mi)
	mi.skeleton = NodePath("..")
	mi.skin = skin
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	root.add_child(ap)
	ap.root_node = NodePath("../Rig")
	var lib := AnimationLibrary.new()
	var walk_speed := 0.0
	var source := "kenney retarget"
	var spikes := 0
	if own:
		source = "clips borrowed from a sibling outfit" if borrowed else "own clips"
		var hips := PRE + "Hips"
		if _all_clips:
			for c: String in own.get_animation_list():
				var clip_a: Animation = own.get_animation(c).duplicate(true)
				var game_name := "greet" if c == "greet_02" else c.to_lower().replace(" ", "_")
				clip_a.loop_mode = Animation.LOOP_LINEAR if game_name in LOOPED else Animation.LOOP_NONE
				spikes += _fix_spikes(clip_a)
				var d := _strip_root_motion(clip_a, "Skeleton3D:" + hips) if game_name in IN_PLACE else 0.0
				if game_name == "walk":
					walk_speed = d * s / clip_a.length
				elif game_name == "run":
					root.set_meta(&"run_speed", d * s / clip_a.length)
				lib.add_animation(game_name, clip_a)
		for c: String in ([] if _all_clips else OWN_CLIPS):
			if not own.has_animation(c):
				continue
			var clip_a: Animation = own.get_animation(c).duplicate(true)
			clip_a.loop_mode = Animation.LOOP_LINEAR if OWN_CLIPS[c][1] else Animation.LOOP_NONE
			spikes += _fix_spikes(clip_a)
			var d := _strip_root_motion(clip_a, "Skeleton3D:" + hips) if c in ["walk", "run"] else 0.0
			if c == "walk":
				walk_speed = d * s / clip_a.length
			lib.add_animation(OWN_CLIPS[c][0], clip_a)
	else:
		for clip: String in anims:
			lib.add_animation(clip, _retarget(anims[clip], qs, sk))
		walk_speed = KENNEY_WALK_SPEED
	root.set_meta(&"walk_speed", walk_speed)
	root.set_meta(&"clips", lib.get_animation_list())
	ap.add_animation_library("", lib)
	for n in [rig, sk, mi, ap]:
		n.owner = root
	var ps := PackedScene.new()
	ps.pack(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var err := ResourceSaver.save(ps, dir + name + ".scn", ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("can't save %s.scn (error %d)" % [dir + name, err])
		_failed = true
	print("%s: %d tris, %d LODs, raw height %.3f -> scale %.3f, %s %s, walk %.2f m/s, %d bad keys fixed, save %d" % [name, tris, im.get_surface_lod_count(0), aabb.size.y, s, source, lib.get_animation_list(), walk_speed, spikes, err])
	src_root.free()
	if borrowed:
		borrowed.free()


## Scene of another outfit of the same character (<id>_v<n> folders in src_dir) whose export
## carries Tripo's clips, or null.
func _sibling_clips(src_dir: String, name: String) -> Node:
	var base := name.left(name.rfind("_v"))
	for d in DirAccess.get_directories_at(src_dir):
		if d == name or not d.begins_with(base + "_v"):
			continue
		for f in DirAccess.get_files_at(src_dir.path_join(d)):
			if f.get_extension().to_lower() != "fbx":
				continue
			var doc := FBXDocument.new()
			var st := FBXState.new()
			if doc.append_from_file(src_dir.path_join(d).path_join(f), st) != OK:
				continue
			var r: Node = doc.generate_scene(st)
			var aps := r.find_children("*", "AnimationPlayer", true, false)
			if not aps.is_empty() and (aps[0] as AnimationPlayer).has_animation("walk"):
				print("%s: no clips in its export, using %s's" % [name, d])
				return r
			r.free()
	return null


## Tripo's exports have single rotation keys that flip a bone ~144 degrees for one frame (a leg
## kicks up mid-walk). Each such key is replaced by the halfway point of its neighbours.
func _fix_spikes(a: Animation) -> int:
	var fixed := 0
	for t in a.get_track_count():
		if a.track_get_type(t) != Animation.TYPE_ROTATION_3D:
			continue
		var n := a.track_get_key_count(t)
		for k in range(1, n - 1):
			var q0: Quaternion = a.track_get_key_value(t, k - 1)
			var q: Quaternion = a.track_get_key_value(t, k)
			var q2: Quaternion = a.track_get_key_value(t, k + 1)
			if q0.angle_to(q) > deg_to_rad(60.0) and q0.angle_to(q2) < deg_to_rad(30.0):
				a.track_set_key_value(t, k, q0.slerp(q2, 0.5))
				fixed += 1
	return fixed


## Takes the forward (Z) travel out of the hips track so the clip walks in place, as the
## pedestrian code moves the body itself. Returns the distance travelled over the clip.
func _strip_root_motion(a: Animation, path: String) -> float:
	var tr := a.find_track(NodePath(path), Animation.TYPE_POSITION_3D)
	if tr < 0:
		return 0.0
	var n := a.track_get_key_count(tr)
	if n == 0:
		return 0.0
	var z0: float = a.track_get_key_value(tr, 0).z
	var z1: float = a.track_get_key_value(tr, n - 1).z
	var t1 := a.track_get_key_time(tr, n - 1)
	for k in n:
		var v: Vector3 = a.track_get_key_value(tr, k)
		v.z -= z0 + (z1 - z0) * (a.track_get_key_time(tr, k) / maxf(t1, 0.001))
		a.track_set_key_value(tr, k, v)
	return absf(z1 - z0)


# ---- retargeting -----------------------------------------------------------

## Local poses of the source skeleton at time t, as global transforms (skeleton space).
func _src_globals(anim: Animation, qs: Skeleton3D, t: float) -> Array[Transform3D]:
	var n := qs.get_bone_count()
	var loc: Array[Transform3D] = []
	for b in n:
		loc.append(qs.get_bone_rest(b))
	for tr in anim.get_track_count():
		var path := anim.track_get_path(tr)
		var b := qs.find_bone(path.get_concatenated_subnames())
		if b < 0:
			continue
		match anim.track_get_type(tr):
			Animation.TYPE_POSITION_3D:
				loc[b].origin = anim.position_track_interpolate(tr, t)
			Animation.TYPE_ROTATION_3D:
				var sc := loc[b].basis.get_scale()
				loc[b].basis = Basis(anim.rotation_track_interpolate(tr, t)).scaled(sc)
			Animation.TYPE_SCALE_3D:
				loc[b].basis = Basis(loc[b].basis.get_rotation_quaternion()).scaled(anim.scale_track_interpolate(tr, t))
	var glob: Array[Transform3D] = []
	glob.resize(n)
	for b in n: # Godot keeps parents before children
		var p := qs.get_bone_parent(b)
		glob[b] = loc[b] if p < 0 else glob[p] * loc[b]
	return glob


func _arc(from: Vector3, to: Vector3) -> Quaternion:
	if from.length() < 1e-6 or to.length() < 1e-6:
		return Quaternion.IDENTITY
	return Quaternion(from.normalized(), to.normalized())


func _retarget(src: Animation, qs: Skeleton3D, sk: Skeleton3D) -> Animation:
	var nt := sk.get_bone_count()
	# rest alignment per mapped target bone
	var corr := {}
	var src_of := {}
	for tb: String in MAP:
		var m: Array = MAP[tb]
		var b := sk.find_bone(PRE + tb)
		var sb := qs.find_bone(m[0])
		if b < 0 or sb < 0:
			continue
		src_of[b] = sb
	for tb: String in MAP:
		var m: Array = MAP[tb]
		var b := sk.find_bone(PRE + tb)
		if not src_of.has(b):
			continue
		var c := Quaternion.IDENTITY
		if m[1] != "" and not (m[1] as String).begins_with("@"):
			var tc := sk.find_bone(PRE + m[1])
			var sc := qs.find_bone(m[2])
			var td := sk.get_bone_global_rest(tc).origin - sk.get_bone_global_rest(b).origin
			var sd := qs.get_bone_global_rest(sc).origin - qs.get_bone_global_rest(src_of[b]).origin
			c = _arc(td, sd)
		corr[b] = c
	for tb: String in MAP: # hands borrow the forearm's alignment
		var m: Array = MAP[tb]
		if (m[1] as String).begins_with("@"):
			var b := sk.find_bone(PRE + tb)
			var ref := sk.find_bone(PRE + (m[1] as String).substr(1))
			if corr.has(ref) and b >= 0:
				corr[b] = corr[ref]
	var hips := sk.find_bone(PRE + "Hips")
	var s_hips := qs.find_bone("Hips")
	# hip height ratio from the source idle (its rest pose is mid-stride)
	var idle_g := _src_globals(_idle, qs, 0.0)
	var ratio := sk.get_bone_global_rest(hips).origin.y / idle_g[s_hips].origin.y

	var kk := {}
	var adj := {}
	for b: int in src_of:
		var nm := sk.get_bone_name(b).trim_prefix(PRE)
		kk[b] = LEG_K if nm in LEG_BONES else (ARM_K if nm in ARM_BONES else 1.0)
		if nm in ["LeftArm", "LeftForeArm", "LeftHand"]:
			adj[b] = Quaternion(Vector3.BACK, -deg_to_rad(ARM_DOWN))
		elif nm in ["RightArm", "RightForeArm", "RightHand"]:
			adj[b] = Quaternion(Vector3.BACK, deg_to_rad(ARM_DOWN))
		else:
			adj[b] = Quaternion.IDENTITY
	var idle_hp: Vector3 = idle_g[s_hips].origin

	var out := Animation.new()
	out.length = src.length
	out.loop_mode = Animation.LOOP_LINEAR
	var rot_tr := {}
	for b in nt:
		if src_of.has(b):
			var tr := out.add_track(Animation.TYPE_ROTATION_3D)
			out.track_set_path(tr, NodePath("Skeleton3D:" + sk.get_bone_name(b)))
			rot_tr[b] = tr
	var pos_tr := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(pos_tr, NodePath("Skeleton3D:" + sk.get_bone_name(hips)))
	var frames := int(round(src.length * FPS))
	for f in frames + 1:
		var t := minf(f / FPS, src.length)
		var sg := _src_globals(src, qs, t)
		var tg: Array[Quaternion] = []
		tg.resize(nt)
		for b in nt:
			var p := sk.get_bone_parent(b)
			var pg := Quaternion.IDENTITY if p < 0 else tg[p]
			if src_of.has(b):
				var sb: int = src_of[b]
				var sr_inv := qs.get_bone_global_rest(sb).basis.get_rotation_quaternion().inverse()
				var d := sg[sb].basis.get_rotation_quaternion() * sr_inv
				var d_idle := idle_g[sb].basis.get_rotation_quaternion() * sr_inv
				d = d_idle.slerp(d, kk[b])
				tg[b] = (adj[b] * d * corr[b] * sk.get_bone_global_rest(b).basis.get_rotation_quaternion()).normalized()
				var local := (pg.inverse() * tg[b]).normalized()
				out.rotation_track_insert_key(rot_tr[b], t, local)
			else:
				tg[b] = (pg * sk.get_bone_rest(b).basis.get_rotation_quaternion()).normalized()
		var dh: Vector3 = sg[s_hips].origin - idle_hp
		var hp: Vector3 = (idle_hp + Vector3(dh.x * LEG_K, dh.y * LEG_K * LEG_K, dh.z * LEG_K)) * ratio
		out.position_track_insert_key(pos_tr, t, hp)
	return out
