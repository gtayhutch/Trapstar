class_name HeadHider
extends SkeletonModifier3D
## Shrinks the head bone to nothing after the animation is applied, so a first-person body
## can be drawn right under the camera without the camera seeing the inside of the head.

@export var bone_name := &"mixamorig_Head"

var _bone := -1


func _skeleton_changed(_old: Skeleton3D, new: Skeleton3D) -> void:
	_bone = new.find_bone(bone_name) if new else -1


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _bone < 0:
		_bone = sk.find_bone(bone_name)
		if _bone < 0:
			return
	sk.set_bone_pose_scale(_bone, Vector3.ONE * 0.001)
