class_name GroundJob
extends RefCounted
## Per-thread state: the terrain triangle being cut and this job's output buffers. (GroundMesher)

var cells: Array[Vector2i] = []
var plane: Array ## [poly, origin, slope x, slope z]
var bufs := {} ## material key -> GroundBuf
var chunk := Vector2i.ZERO
var walls := 0
