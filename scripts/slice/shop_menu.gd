class_name ShopMenu
extends CanvasLayer
## Simple buy menu built in code. One row per stocked item with Buy 1 / Buy 5 buttons.

signal closed

var _shop: Shop
var _panel: PanelContainer
var _rows: VBoxContainer
var _title: Label
var _status: Label


func _init() -> void:
	layer = 25  # above GameUI (20), below the sleep fade (40) and pause menu (100)
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(520, 0)
	add_child(_panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 28)
	box.add_child(_title)

	_rows = VBoxContainer.new()
	box.add_child(_rows)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_status)

	var close := Button.new()
	close.text = "Close (Esc)"
	close.pressed.connect(close_menu)
	box.add_child(close)


func open(shop: Shop) -> void:
	_shop = shop
	_title.text = shop.shop_name
	_status.text = "Cash: %s" % SliceUtil.money(Economy.cash)
	_build_rows()
	visible = true
	# Re-center after content size is known.
	_panel.reset_size()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)


func _ready() -> void:
	add_to_group(&"shop_menu")
	Needs.passed_out.connect(_on_passed_out)


func _on_passed_out(_reason: StringName) -> void:
	close_menu()


func close_menu() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		close_menu()


func _build_rows() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)  # now, so reset_size() doesn't count the old rows
		child.queue_free()
	for item_id: StringName in _shop.stock:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var label := Label.new()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text = "%s  %s" % [SliceUtil.item_name(item_id), SliceUtil.money(_shop.price_of(item_id))]
		row.add_child(label)
		for qty in [1, 5]:
			var b := Button.new()
			b.text = "Buy %d" % qty
			b.pressed.connect(_on_buy.bind(item_id, qty))
			row.add_child(b)
		_rows.add_child(row)


func _on_buy(item_id: StringName, qty: int) -> void:
	var msg := _shop.buy(item_id, qty)
	_status.text = "%s\nCash: %s" % [msg, SliceUtil.money(Economy.cash)]
