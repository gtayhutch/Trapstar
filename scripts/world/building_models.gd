class_name BuildingModels
extends RefCounted
## Garrison's whole-building models (Sketchfab, CC-BY 4.0, credits in
## assets/buildings/CREDITS.md), baked by tools/buildings/bake_models.gd: street front toward
## +Z, centred on x/z, base at y = 0, real size.
##
## FacadeStreamer asks fit() for each building it dresses. A building whose footprint is
## close to a rectangle of about the same size as one of the models (and about as tall) gets
## that model, stretched to the footprint, instead of the modular facade and roof. MapBuilder
## leaves out that building's visible massing and keeps only its collider.

const DIR := "res://assets/buildings/"
## Models with a finished side wall as well as the front (corner buildings). They are
## preferred on corner lots, and the others are kept off them where something else fits.
const CORNER := ["brownstone_commercial_1", "brownstone_commercial_1_c", "brownstone_flatfacade_12",
		"brownstone_flatfacade_12_b", "brownstone_flatfacade_12_c", "realistic_a", "chicago", "midwestern"]
## How far a footprint may differ from a model: width (along the street), depth, height.
const TOL_W := 0.25
const TOL_D := 0.35
const TOL_H := 0.4
## Footprint area / its bounding rectangle area at least this (so L shapes keep facades).
const MIN_RECT := 0.85

static var _models: Array = [] ## [name, size]


static func models() -> Array:
	if _models.is_empty():
		for f in DirAccess.get_files_at(DIR):
			if f.ends_with("_mesh.res"):
				var name := f.trim_suffix("_mesh.res")
				var mesh: Mesh = load(DIR + f)
				_models.append([name, mesh.get_aabb().size])
	return _models


static func mesh(name: String) -> Mesh:
	return load(DIR + name + "_mesh.res")


## The model for a footprint, or {} if none fits. `front` is the index of the edge facing the
## street, `corner` whether a second side faces a street too, `height` the lidar height.
## Returns {"name", "xf"}: xf maps the model onto the footprint (base at y0), stretched to the
## footprint's width and depth.
static func fit(poly: PackedVector2Array, front: int, ccw: bool, y0: float, height: float, corner: bool,
		seed_i: int) -> Dictionary:
	var n := poly.size()
	var a := poly[front]
	var e := poly[(front + 1) % n] - a
	if e.length() < 3.0:
		return {}
	var ed := e.normalized()
	var uz := Vector2(ed.y, -ed.x) if ccw else Vector2(-ed.y, ed.x) # out of the front
	var ux := Vector2(uz.y, -uz.x) # along the front, so that x, up, z is right-handed
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in poly:
		var q := Vector2(p.dot(ux), p.dot(uz))
		lo = lo.min(q)
		hi = hi.max(q)
	var w := hi.x - lo.x
	var d := hi.y - lo.y
	if absf(MapBuilder._signed_area(poly)) / maxf(w * d, 0.01) < MIN_RECT:
		return {}
	var picks := []
	var corner_picks := []
	for m: Array in models():
		var s: Vector3 = m[1]
		if absf(w / s.x - 1.0) < TOL_W and absf(d / s.z - 1.0) < TOL_D and absf(height / s.y - 1.0) < TOL_H:
			picks.append(m)
			if m[0] in CORNER:
				corner_picks.append(m)
	if corner and not corner_picks.is_empty():
		picks = corner_picks
	elif not corner:
		var inner := picks.filter(func(m: Array) -> bool: return not m[0] in CORNER)
		if not inner.is_empty():
			picks = inner
	if picks.is_empty():
		return {}
	var m: Array = picks[(seed_i / 3) % picks.size()]
	var size: Vector3 = m[1]
	var c := ux * (lo.x + hi.x) * 0.5 + uz * (lo.y + hi.y) * 0.5
	var x3 := Vector3(ux.x, 0, ux.y) * (w / size.x)
	var z3 := Vector3(uz.x, 0, uz.y) * (d / size.z)
	# The front keeps its proportions (height scaled like the width) so floors don't squash;
	# the lidar height only has to be close (TOL_H), as no massing is drawn under a model.
	var y3 := Vector3.UP * (w / size.x)
	return {"name": m[0], "xf": Transform3D(Basis(x3, y3, z3), Vector3(c.x, y0, c.y))}
