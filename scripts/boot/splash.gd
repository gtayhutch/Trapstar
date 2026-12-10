extends Control
## Boot sequence: studio card, then the content advisory, then the main menu.
## Any key, click or pad button skips the current card. Esc skips them all.
## The studio card shows assets/ui/splash/studio_logo.* when it exists and
## falls back to the studio name in text.

@export var studio_name: String = "GRITTY STUDIOS"
@export var tagline: String = "presents"
@export var fade_in: float = 0.8
@export var studio_hold: float = 1.8
@export var advisory_hold: float = 3.2
@export var fade_out: float = 0.6

@onready var _studio_card: Control = %StudioCard
@onready var _studio_logo: TextureRect = %StudioLogo
@onready var _studio_label: Label = %StudioLabel
@onready var _tagline_label: Label = %TaglineLabel
@onready var _advisory_card: Control = %AdvisoryCard
@onready var _skip_hint: Label = %SkipHint

var _cards: Array[Control] = []
var _holds: Array[float] = []
var _index := -1
var _tween: Tween
var _done := false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var logo := UiArt.texture(UiArt.STUDIO_LOGO)
	_studio_logo.texture = logo
	_studio_logo.visible = logo != null
	_studio_label.visible = logo == null
	_studio_label.text = studio_name
	_tagline_label.text = tagline
	_cards = [_studio_card, _advisory_card]
	_holds = [studio_hold, advisory_hold]
	for c in _cards:
		c.modulate.a = 0.0
	_skip_hint.modulate.a = 0.0
	create_tween().tween_property(_skip_hint, "modulate:a", 1.0, 0.6).set_delay(1.0)
	_next_card()


var _skipping := false


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if not (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("ui_cancel"):
		_finish()
	else:
		skip_card()


## Fades the current card out quickly and moves on.
func skip_card() -> void:
	if _done or _index < 0 or _index >= _cards.size():
		return
	if _tween:
		_tween.kill()
	var card := _cards[_index]
	if _skipping:
		# Already fading out: a second press moves on at once.
		card.modulate.a = 0.0
		_next_card()
		return
	_skipping = true
	_tween = create_tween()
	_tween.tween_property(card, "modulate:a", 0.0, 0.2)
	_tween.finished.connect(_next_card)


func current_card() -> int:
	return _index


func _next_card() -> void:
	_skipping = false
	_index += 1
	if _index >= _cards.size():
		_finish()
		return
	var card := _cards[_index]
	_tween = create_tween()
	_tween.tween_property(card, "modulate:a", 1.0, fade_in)
	_tween.tween_interval(_holds[_index])
	_tween.tween_property(card, "modulate:a", 0.0, fade_out)
	_tween.finished.connect(_next_card)


func _finish() -> void:
	if _done:
		return
	_done = true
	if _tween:
		_tween.kill()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SceneRouter.go_to_menu()
