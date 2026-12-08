class_name MetroTimetable
extends RefCounted
## When and where a line's trains are. One cycle runs a train from the first stop
## to the last and back, stopping at every station; trains on different tracks
## run the same cycle shifted in time. Everything follows from the service time
## (real seconds since the line opened), so the phone can show arrivals without
## asking the trains.

## Top speed in m/s (about 65 km/h) and acceleration/braking in m/s².
const VMAX := 18.0
const ACCEL := 1.1
## Seconds stopped at a middle station and at the ends of the line.
const DWELL := 16.0
const DWELL_END := 26.0
## Seconds the doors take to open or close.
const DOOR_TIME := 1.2

var line_id := ""
## [{t0, t1, kind ("dwell"/"move"), s0, s1, stop}] covering one cycle.
var segments: Array[Dictionary] = []
var cycle := 0.0
## Stop ids and their distances along the line, in path order.
var stop_ids: Array[String] = []
var stop_s: Array[float] = []


static func travel_time(d: float) -> float:
	d = absf(d)
	if d >= VMAX * VMAX / ACCEL:
		return d / VMAX + VMAX / ACCEL
	return 2.0 * sqrt(d / ACCEL)


## Distance covered after time t of a trip of length d that starts and ends at rest.
static func travelled(d: float, t: float) -> float:
	d = absf(d)
	var total := travel_time(d)
	t = clampf(t, 0.0, total)
	var vpeak := minf(VMAX, sqrt(d * ACCEL))
	var ta := vpeak / ACCEL
	var cruise := total - 2.0 * ta
	if t <= ta:
		return 0.5 * ACCEL * t * t
	if t <= ta + cruise:
		return 0.5 * ACCEL * ta * ta + vpeak * (t - ta)
	var tr := total - t
	return d - 0.5 * ACCEL * tr * tr


func _init(line: MetroData.Line, data: MetroData) -> void:
	line_id = line.id
	for id in line.stops:
		stop_ids.append(id)
		stop_s.append(data.station(id).s_center)
	var order: Array[int] = []
	for i in stop_ids.size():
		order.append(i)
	for i in range(stop_ids.size() - 2, 0, -1):
		order.append(i)
	var t := 0.0
	for k in order.size():
		var i := order[k]
		var j := order[(k + 1) % order.size()]
		var end := i == 0 or i == stop_ids.size() - 1
		var dwell := DWELL_END if end else DWELL
		segments.append({"t0": t, "t1": t + dwell, "kind": "dwell", "s0": stop_s[i], "s1": stop_s[i], "stop": stop_ids[i]})
		t += dwell
		if i == j:
			continue
		var tt := travel_time(stop_s[j] - stop_s[i])
		segments.append({"t0": t, "t1": t + tt, "kind": "move", "s0": stop_s[i], "s1": stop_s[j], "stop": stop_ids[j]})
		t += tt
	cycle = t


## Time offset of a train. With one train per track on a line that runs out and
## back, half a cycle apart would bring both to the middle stop together, so
## trains are a quarter cycle apart instead: trains come through evenly.
func offset_for(train_index: int, train_count: int) -> float:
	return cycle * float(train_index) / maxf(1.0, float(train_count) * 2.0)


func _segment_index(t: float) -> int:
	t = fposmod(t, cycle)
	for i in segments.size():
		if t < segments[i].t1:
			return i
	return segments.size() - 1


## Where a train is at service time t: {s, moving, stop, doors (0 closed to 1 open),
## heading (+1/-1 along the line), toward (id of the stop at the end it heads to)}.
func state_at(t: float) -> Dictionary:
	var tc := fposmod(t, cycle)
	var i := _segment_index(tc)
	var seg: Dictionary = segments[i]
	var local := tc - float(seg.t0)
	var out := {"stop": seg.stop, "moving": seg.kind == "move", "doors": 0.0, "seg_t": local, "seg_left": float(seg.t1) - tc}
	if seg.kind == "move":
		var d: float = seg.s1 - seg.s0
		out.s = float(seg.s0) + signf(d) * travelled(d, local)
		out.heading = int(signf(d))
	else:
		out.s = float(seg.s0)
		var length: float = seg.t1 - seg.t0
		var open_t := clampf((local - 0.6) / DOOR_TIME, 0.0, 1.0)
		var close_t := clampf((length - 1.0 - local) / DOOR_TIME, 0.0, 1.0)
		out.doors = minf(open_t, close_t)
		var nxt: Dictionary = segments[(i + 1) % segments.size()]
		out.heading = int(signf(float(nxt.s1) - float(nxt.s0)))
	out.toward = stop_ids[stop_ids.size() - 1] if int(out.heading) > 0 else stop_ids[0]
	return out


## Upcoming departures from a stop after service time t for a train with the given
## offset: [{in (seconds until the train is at the platform, 0 when it's there now),
## leaves (seconds until it pulls out), toward (end stop id)}], within `horizon` seconds.
func departures(stop: String, t: float, offset: float, horizon: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var local := t - offset
	var base := floorf(local / cycle) * cycle
	for rep in range(0, int(ceilf(horizon / cycle)) + 2):
		for i in segments.size():
			var seg: Dictionary = segments[i]
			if seg.kind != "dwell" or seg.stop != stop:
				continue
			var arrive: float = base + rep * cycle + float(seg.t0) - local
			var leave: float = base + rep * cycle + float(seg.t1) - local
			if leave <= 0.5 or arrive > horizon:
				continue
			var nxt: Dictionary = segments[(i + 1) % segments.size()]
			var heading := signf(float(nxt.s1) - float(nxt.s0))
			out.append({"in": maxf(arrive, 0.0), "leaves": leave,
				"toward": stop_ids[stop_ids.size() - 1] if heading > 0 else stop_ids[0]})
	return out
