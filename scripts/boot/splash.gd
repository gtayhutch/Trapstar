extends Control
## Company splash. Fades the logo in and out, then opens the main menu.
## Any key, click or button press skips it.

@export var studio_name: String = "GRITTY STUDIOS"
@export var tagline: String = "presents"
@export var fade_in: float = 0.8
@export var hold: float = 1.6
@export var fade_out: float = 0.8

@onready var _content: Control = %Content
@onready var _studio_label: Label = %StudioLabel
@onready var _tagline_label: Label = %TaglineLabel

var _done := false


func _ready() -> void:
	_studio_label.text = studio_name
	_tagline_label.text = tagline
	_content.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(_content, "modulate:a", 1.0, fade_in)
	tween.tween_interval(hold)
	tween.tween_property(_content, "modulate:a", 0.0, fade_out)
	tween.finished.connect(_finish)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_pressed() and not event.is_echo() and (
			event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		get_viewport().set_input_as_handled()
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	SceneRouter.go_to_menu()
