class_name Hotbar
extends Control
## The row of pocket slots along the bottom of the screen during play.
## Keys 1-9 or the mouse wheel pick which slot is in hand.

const SLOT_SIZE := 72.0
const NAME_SECONDS := 1.6

var _row: HBoxContainer
var _slots: Array[ItemSlot] = []
var _name: Label
var _name_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row = UiKit.hbox(6)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_row)
	_name = UiKit.label("", 24, Color.WHITE, true)
	_name.add_theme_color_override("font_outline_color", Color.BLACK)
	_name.add_theme_constant_override("outline_size", 8)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.modulate.a = 0.0
	add_child(_name)
	Inventory.inventory_changed.connect(_rebuild)
	Inventory.selected_changed.connect(_on_selected)
	resized.connect(_layout)
	_rebuild()


func _rebuild() -> void:
	var n := Inventory.get_slots().size()
	if _slots.size() != n:
		UiKit.clear(_row)
		_slots.clear()
		for i in n:
			var s := ItemSlot.new(i, SLOT_SIZE)
			s.draggable = false
			s.mouse_filter = Control.MOUSE_FILTER_IGNORE
			s.show_key(i < 9)
			_row.add_child(s)
			_slots.append(s)
	for s in _slots:
		s.refresh()
		s.selected = s.index == Inventory.selected
	_layout()


func _layout() -> void:
	var n := _slots.size()
	var w := n * SLOT_SIZE + maxi(n - 1, 0) * 6
	_row.size = Vector2(w, SLOT_SIZE)
	_row.position = Vector2((size.x - w) * 0.5, size.y - SLOT_SIZE - 20)
	_name.size = Vector2(600, 34)
	_name.position = Vector2((size.x - 600) * 0.5, _row.position.y - 36)


func _on_selected(index: int) -> void:
	for s in _slots:
		s.selected = s.index == index
	var slot := Inventory.selected_slot()
	_name.text = SliceUtil.item_name(slot.id) if not slot.is_empty() else ""
	if _name_tween:
		_name_tween.kill()
	_name.modulate.a = 1.0
	_name_tween = create_tween()
	_name_tween.tween_interval(NAME_SECONDS)
	_name_tween.tween_property(_name, "modulate:a", 0.0, 0.4)
