class_name Sfx
extends RefCounted
## One-shot sound helpers. Streams are cached after first load.
## Sounds are Kenney "Impact Sounds" and "Interface Sounds" (CC0).

const DIR := "res://assets/kenney/audio/"
const FOOTSTEPS: Array[String] = [
	"footstep_concrete_000.ogg", "footstep_concrete_001.ogg", "footstep_concrete_002.ogg",
	"footstep_concrete_003.ogg", "footstep_concrete_004.ogg",
]
const BUY := "confirmation_001.ogg"
const SELL := "confirmation_002.ogg"
const ERROR := "error_004.ogg"
const DONE := "drop_002.ogg"
const CLICK := "click_002.ogg"
## Every one-shot plays on this bus, so the Effects volume setting reaches it.
const BUS := &"SFX"

static var _cache := {}


static func stream(file: String) -> AudioStream:
	if not _cache.has(file):
		_cache[file] = load(DIR + file) if ResourceLoader.exists(DIR + file) else null
	return _cache[file]


## Plays a non-positional sound (UI feedback) on behalf of `from`.
## Does nothing if `from` is not in the scene tree (for example in tests).
static func play_ui(from: Node, file: String, volume_db := -6.0) -> void:
	if from == null or not from.is_inside_tree():
		return
	var s := stream(file)
	if s == null:
		return  # a missing file would leave a player that never finishes
	var tree := from.get_tree()
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = BUS
	p.volume_db = volume_db
	p.finished.connect(p.queue_free)
	tree.root.add_child(p)
	p.play()


## Plays a sound in the world at `at`'s position.
static func play_at(at: Node3D, file: String, volume_db := 0.0, pitch_jitter := 0.08) -> void:
	if at == null or not at.is_inside_tree():
		return
	var s := stream(file)
	if s == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.bus = BUS
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	p.finished.connect(p.queue_free)
	var parent: Node = at.get_tree().current_scene
	if parent == null:
		parent = at
	parent.add_child(p)
	p.global_position = at.global_position
	p.play()
