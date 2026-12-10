class_name InventoryScreen
extends Control
## Full pockets view (I key): every slot, drag to rearrange, right-click to
## split a stack, and details for the hovered or picked item.

const SLOT_SIZE := 100.0

var _grid: GridContainer
var _slots: Array[ItemSlot] = []
var _focus := -1
var _money: Label
var _summary: Label
var _icon: ItemIcon
var _name: Label
var _category: Label
var _desc: Label
var _stats: Label
var _use: Button
var _split: Button
var _hold: Button
var _drop: Button
## Slot the player clicked. While set, hovering other slots doesn't change which
## item the buttons act on (moving the mouse to a button crosses other slots).
var _picked := -1
var _drop_armed := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"AccentPanel"
	# Denim panel art: stretched whole; content sits between its side straps.
	var fabric := UiIcons.stretched("inventory/pockets_panel")
	if fabric:
		fabric.content_margin_left = 136
		fabric.content_margin_right = 136
		fabric.content_margin_top = 30
		fabric.content_margin_bottom = 34
		panel.add_theme_stylebox_override("panel", fabric)
	center.add_child(panel)
	var m := UiKit.margin(16 if fabric else 28)
	panel.add_child(m)
	var col := UiKit.vbox(18)
	m.add_child(col)

	var top := UiKit.hbox(16)
	col.add_child(top)
	var title := UiKit.header("POCKETS", 40)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_money = UiKit.label("", 24, UiKit.TEXT, true)
	_money.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_money)

	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	col.add_child(_grid)

	var details := UiKit.panel(Color(0, 0, 0, 0.35), 6, 16)
	details.custom_minimum_size = Vector2(0, 200)
	col.add_child(details)
	var drow := UiKit.hbox(20)
	details.add_child(drow)
	var icon_box := UiKit.panel(Color(1, 1, 1, 0.04), 6, 8)
	icon_box.custom_minimum_size = Vector2(150, 150)
	icon_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	drow.add_child(icon_box)
	_icon = ItemIcon.new()
	icon_box.add_child(_icon)
	var info := UiKit.vbox(4)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drow.add_child(info)
	_name = UiKit.header("", 32)
	info.add_child(_name)
	_category = UiKit.label("", 18, UiKit.AMBER, true)
	info.add_child(_category)
	_desc = UiKit.wrapped("", 20, UiKit.TEXT, 420)
	info.add_child(_desc)
	_stats = UiKit.label("", 19, UiKit.DIM)
	info.add_child(_stats)
	var actions := UiKit.vbox(8)
	actions.size_flags_vertical = Control.SIZE_SHRINK_END
	drow.add_child(actions)
	_use = UiKit.flat_button("Use", UiKit.AMBER.darkened(0.35))
	_use.pressed.connect(_do_use)
	actions.add_child(_use)
	_hold = UiKit.flat_button("Hold", Color(0.25, 0.25, 0.27))
	_hold.pressed.connect(_do_hold)
	actions.add_child(_hold)
	_split = UiKit.flat_button("Split stack", Color(0.25, 0.25, 0.27))
	_split.pressed.connect(func() -> void:
		_drop_armed = false
		_do_split(_focus))
	actions.add_child(_split)
	_drop = UiKit.flat_button("Drop", Color(0.4, 0.16, 0.14))
	_drop.pressed.connect(_do_drop)
	# As wide as its armed text, so arming it doesn't move the buttons under the cursor.
	_drop.text = "Click again to drop"
	_drop.custom_minimum_size.x = _drop.get_combined_minimum_size().x
	_drop.text = "Drop"
	actions.add_child(_drop)

	var bottom := UiKit.hbox(16)
	col.add_child(bottom)
	_summary = UiKit.label("", 18, UiKit.DIM)
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_summary)
	bottom.add_child(UiKit.label(Settings.keys("Drag to move   Right-click to split   1-9 to hold   {inventory} / Esc to close"), 18, UiKit.DIM))
	var close_button := UiKit.flat_button("Close", Color(0.25, 0.25, 0.27), 18)
	close_button.pressed.connect(func() -> void: GameUI.close())
	bottom.add_child(close_button)

	Inventory.inventory_changed.connect(refresh)
	Inventory.selected_changed.connect(func(_i: int) -> void: refresh())
	Economy.cash_changed.connect(func(_a: int, _d: int, _r: String) -> void: _refresh_money())
	Economy.bank_changed.connect(func(_a: int, _d: int, _r: String) -> void: _refresh_money())
	refresh()


func open() -> void:
	_focus = Inventory.selected
	_picked = -1
	_drop_armed = false
	refresh()


## Keys 1-9 pick (and hold) a slot while the pockets are open, as they do in play.
func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode
		if k >= KEY_1 and k <= KEY_9 and k - KEY_1 < Inventory.get_slots().size():
			get_viewport().set_input_as_handled()
			Inventory.selected = k - KEY_1
			_focus = Inventory.selected
			_picked = _focus
			_drop_armed = false
			refresh()


func refresh() -> void:
	var n := Inventory.get_slots().size()
	if _slots.size() != n:
		UiKit.clear(_grid)
		_slots.clear()
		_grid.columns = mini(n, 9)
		for i in n:
			var s := ItemSlot.new(i, SLOT_SIZE)
			s.hovered.connect(_on_hover)
			s.clicked.connect(_on_click)
			_grid.add_child(s)
			_slots.append(s)
	for s in _slots:
		s.refresh()
		s.selected = s.index == Inventory.selected
		s.highlighted = s.index == _focus
	_refresh_details()
	_refresh_money()
	var used := 0
	for slot in Inventory.get_slots():
		if not slot.is_empty():
			used += 1
	_summary.text = "%d / %d slots used     Street value %s" % [used, n, UiKit.money(Inventory.total_value())]


func _refresh_money() -> void:
	_money.text = "Cash %s     Bank %s" % [UiKit.money(Economy.cash), UiKit.money(Economy.bank)]


func _refresh_details() -> void:
	var slots := Inventory.get_slots()
	var slot: Dictionary = slots[_focus] if _focus >= 0 and _focus < slots.size() else {}
	var item := ItemDB.get_item(slot.id) if not slot.is_empty() else null
	_icon.item_id = item.id if item else &""
	_hold.disabled = _focus < 0 or _focus == Inventory.selected
	_split.disabled = slot.is_empty() or int(slot.qty) < 2
	_drop.disabled = slot.is_empty()
	_drop.text = "Click again to drop" if _drop_armed else "Drop"
	_use.visible = item != null and item.is_consumable()
	if item == null:
		_name.text = "Empty slot" if _focus >= 0 else "Nothing picked"
		_category.text = ""
		_desc.text = "Hover or click a slot to see what's in it."
		_stats.text = ""
		return
	_name.text = item.display_name
	_category.text = String(ItemData.Category.keys()[item.category]).capitalize().to_upper()
	_desc.text = item.description
	_stats.text = "Carrying %d of %d per stack     Worth about %s each, %s total" % [
		slot.qty, item.max_stack, UiKit.money(item.base_price), UiKit.money(item.base_price * int(slot.qty))]
	if item.is_consumable():
		_use.text = item.use_verb
		var parts: PackedStringArray = []
		for stat in Needs.STATS:
			var n := item.restore_amount(stat)
			if n != 0:
				parts.append("%s%d %s" % ["+" if n > 0 else "", n, NeedsHud.NAMES[stat]])
		_stats.text += "\n" + "   ".join(parts)


func _on_hover(index: int) -> void:
	if _picked >= 0:
		return  # a picked slot stays in the details until another is clicked
	if index != _focus:
		_drop_armed = false  # an armed Drop belongs to the slot it was armed on
	_focus = index
	for s in _slots:
		s.highlighted = s.index == _focus
	_refresh_details()


func _on_click(index: int, button: MouseButton) -> void:
	_focus = index
	_picked = index
	_drop_armed = false
	if button == MOUSE_BUTTON_RIGHT:
		_do_split(index)
	elif button == MOUSE_BUTTON_LEFT:
		Sfx.play_ui(self, Sfx.CLICK, -14.0)
	refresh()


func _do_hold() -> void:
	_drop_armed = false
	if _focus >= 0:
		Inventory.selected = _focus


func _do_use() -> void:
	_drop_armed = false
	var slots := Inventory.get_slots()
	if _focus < 0 or _focus >= slots.size() or slots[_focus].is_empty():
		return
	GameUI.use_item(slots[_focus].id)
	refresh()


## Drops the whole stack in the picked slot. Asks for a second click first.
func _do_drop() -> void:
	var slots := Inventory.get_slots()
	if _focus < 0 or _focus >= slots.size() or slots[_focus].is_empty():
		return
	if not _drop_armed:
		_drop_armed = true
		_refresh_details()
		return
	_drop_armed = false
	var id: StringName = slots[_focus].id
	var n := Inventory.drop_slot(_focus)
	Sfx.play_ui(self, Sfx.CLICK, -12.0)
	SliceUtil.toast(get_tree(), "Dropped %dx %s." % [n, SliceUtil.item_name(id)])
	refresh()


func _do_split(index: int) -> void:
	if Inventory.split_slot(index) >= 0:
		Sfx.play_ui(self, Sfx.CLICK, -12.0)
	else:
		Sfx.play_ui(self, Sfx.ERROR, -12.0)
