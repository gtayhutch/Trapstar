class_name GroundBuf
extends RefCounted
## Indexed triangle buffers for one material in one chunk. (GroundMesher)

var v := PackedVector3Array()
var n := PackedVector3Array()
var t := PackedFloat32Array()
var c := PackedColorArray()
var uv := PackedVector2Array()
var uv2 := PackedVector2Array()
var i := PackedInt32Array()
var kit := false

func arrays() -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TANGENT] = t
	a[Mesh.ARRAY_COLOR] = c
	a[Mesh.ARRAY_TEX_UV] = uv
	if kit:
		a[Mesh.ARRAY_TEX_UV2] = uv2
	a[Mesh.ARRAY_INDEX] = i
	return a
