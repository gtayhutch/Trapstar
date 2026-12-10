class_name HeadHider
extends SkeletonModifier3D
## Shrinks the head bone to nothing after the animation is applied, so a first-person body
## can be drawn right under the camera without the camera seeing the inside of the head.

## The head bone. If a rig doesn't have it, the first bone named like "head"
## (but not "headtop") is used instead.
@export var bone_name := &"mixamorig_Head"

var _bone := -1


func _skeleton_changed(_old: Skeleton3D, new: Skeleton3D) -> void:
	_bone = -1


func _find_head(sk: Skeleton3D) -> int:
	var b := sk.find_bone(bone_name)
	if b >= 0:
		return b
	for i in sk.get_bone_count():
		var n := sk.get_bone_name(i).to_lower()
		if n.ends_with("head") and not n.contains("top") and not n.contains("end"):
			return i
	return -1


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _bone == -1:
		_bone = _find_head(sk)
		if _bone < 0:
			_bone = -2  # no head on this rig: don't search every frame
	if _bone < 0:
		return
	sk.set_bone_pose_scale(_bone, Vector3.ONE * 0.001)
