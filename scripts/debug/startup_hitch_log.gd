class_name StartupHitchLog
extends Node
## Debug builds only. Watches the first seconds of play after a game loads and
## prints every slow frame to the Output panel, with what else happened on that
## frame: new GPU pipelines (shader compiles), facade cells still queued, crowd
## size. Ends with a one-line summary. Used to tell shader compiles apart from
## streaming or script work when the start of a game stutters.

const WATCH_SEC := 20.0
## Frames slower than this get a line (33 ms = under 30 fps).
const SLOW_MS := 33.0

var _t0 := 0
var _last := 0
var _last_pipes := 0
var _frames := 0
var _slow := 0
var _worst := 0.0
var _slow_pipes := 0
var _play_pipes := 0


static func attach(tree: SceneTree) -> void:
	var scene := tree.current_scene
	if scene == null:
		return
	var node := StartupHitchLog.new()
	node.name = "StartupHitchLog"
	scene.add_child(node)


func _ready() -> void:
	process_priority = -1000
	_t0 = Time.get_ticks_usec()
	_last = _t0
	_last_pipes = SceneRouter.pipeline_compilations()
	var w: Dictionary = SceneRouter.last_warmup
	print("[startup] warm-up behind loading screen: %.1f s, %d pipelines%s" % [w.sec, w.pipelines,
		", hit the time cap" if w.timed_out else ""])


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - _last) / 1000.0
	_last = now
	_frames += 1
	var pipes := SceneRouter.pipeline_compilations()
	var new_pipes := pipes - _last_pipes
	_last_pipes = pipes
	_play_pipes += new_pipes
	_worst = maxf(_worst, ms)
	if ms > SLOW_MS:
		_slow += 1
		if new_pipes > 0:
			_slow_pipes += 1
		print("[startup] t=%.1fs frame %.0f ms | new pipelines %d | %s" % [(now - _t0) / 1e6, ms, new_pipes, _extra()])
	if now - _t0 > WATCH_SEC * 1e6:
		var secs := (now - _t0) / 1e6
		print("[startup] first %.0f s: %d frames, avg %.0f fps, worst %.0f ms, %d slow frames (%d with shader compiles), %d pipelines compiled during play" % [
			secs, _frames, _frames / secs, _worst, _slow, _slow_pipes, _play_pipes])
		queue_free()


func _extra() -> String:
	var parts: PackedStringArray = []
	var map := get_tree().get_first_node_in_group(&"map_builder")
	if map:
		if map.facade_streamer:
			parts.append("facade cells queued %d" % map.facade_streamer.queued())
		if map.pedestrian_system:
			parts.append("crowd %d" % map.pedestrian_system.stats.get("active", 0))
	parts.append("draw calls %d" % RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	return ", ".join(parts)
