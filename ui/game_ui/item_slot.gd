class_name ItemSlot
extends PanelContainer
## One inventory slot: icon, stack count and an optional key number.
## Supports drag and drop between slots (Inventory.move_slot).

signal hovered(index: int)
signal clicked(index: int, button: MouseButton)

const SLOT_COLOR := Color(0.1, 0.1, 0.11, 0.85)
const SLOT_BORDER := Color(1, 1, 1, 0.08)

var index := 0
var selected := false:
	set(value):
		selected = value
		_restyle()
var highlighted := false:
	set(value):
		highlighted = value
		_restyle()
## Hotbar slots show the number key and don't take drops.
var draggable := true

var _icon: ItemIcon
var _qty: Label
var _key: Label


func _init(slot_index := 0, slot_size := 88.0) -> void:
	index = slot_index
	custom_minimum_size = Vector2(slot_size, slot_size)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	_icon = ItemIcon.new()
	_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_icon.offset_left = 12
	_icon.offset_top = 12
	_icon.offset_right = -12
	_icon.offset_bottom = -12
	holder.add_child(_icon)
	_key = UiKit.label(str(slot_index + 1), 15, UiKit.DIM)
	_key.position = Vector2(9, 3)
	holder.add_child(_key)
	_qty = UiKit.label("", 20, Color.WHITE, true)
	_qty.add_theme_color_override("font_outline_color", Color.BLACK)
	_qty.add_theme_constant_override("outline_size", 6)
	_qty.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_qty.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_qty.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_qty.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_qty.offset_right = -8
	_qty.offset_bottom = -2
	holder.add_child(_qty)
	_restyle()
	mouse_entered.connect(func() -> void: hovered.emit(index))


func show_key(on: bool) -> void:
	_key.visible = on


func refresh() -> void:
	var slots := Inventory.get_slots()
	var slot: Dictionary = slots[index] if index < slots.size() else {}
	_icon.item_id = slot.get("id", &"")
	var q: int = slot.get("qty", 0)
	_qty.text = str(q) if q > 1 else ""
	tooltip_text = ""


func item_id() -> StringName:
	return _icon.item_id


func _restyle() -> void:
	var art := "inventory/slot_selected" if selected else ("inventory/slot_hover" if highlighted else "inventory/slot")
	var sb := UiIcons.stretched(art)
	if sb == null:
		var border := UiKit.AMBER if selected else (Color(1, 1, 1, 0.35) if highlighted else SLOT_BORDER)
		sb = UiKit.box(SLOT_COLOR, 6, 3 if selected else 2, border)
	add_theme_stylebox_override("panel", sb)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		clicked.emit(index, event.button_index)


func _get_drag_data(_at: Vector2) -> Variant:
	if not draggable or item_id() == &"":
		return null
	var preview := ItemIcon.new()
	preview.item_id = item_id()
	preview.size = custom_minimum_size * 0.8
	preview.position = -preview.size * 0.5
	var c := Control.new()
	c.add_child(preview)
	set_drag_preview(c)
	return {"slot": index}


func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return draggable and data is Dictionary and data.has("slot")


func _drop_data(_at: Vector2, data: Variant) -> void:
	Inventory.move_slot(int(data.slot), index)
	clicked.emit(index, MOUSE_BUTTON_LEFT)
