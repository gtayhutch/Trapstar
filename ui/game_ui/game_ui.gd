extends CanvasLayer
## Autoload "GameUI". The in-game screens that work in any gameplay scene:
## the hotbar, the minimap, the pockets screen (I), the phone (Tab), the full
## map (M) and message banners.
## Hidden on the splash, menus and character creation.
##
## While the pockets or phone are open the player can't move or look and the
## mouse is free. Game time keeps running, so deals can tick down.

const BANNER_SECONDS := 4.0

var hotbar: Hotbar
var needs: NeedsHud
var inventory: InventoryScreen
var phone: PhoneUI
var minimap: Minimap
var map_screen: MapScreen
## Which screen is up: "", "inventory", "phone" or "map".
var open_screen := ""

var _root: Control
var _phone_holder: Control
var _phone_tween: Tween
var _banners: VBoxContainer
var _locked_player: Node


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	needs = NeedsHud.new()
	_root.add_child(needs)

	hotbar = Hotbar.new()
	_root.add_child(hotbar)

	minimap = Minimap.new()
	minimap.position = Vector2(24, 64)
	_root.add_child(minimap)

	map_screen = MapScreen.new()
	map_screen.hide()
	_root.add_child(map_screen)

	inventory = InventoryScreen.new()
	inventory.hide()
	_root.add_child(inventory)

	_phone_holder = Control.new()
	_phone_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_phone_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_phone_holder.hide()
	_root.add_child(_phone_holder)
	phone = PhoneUI.new()
	_phone_holder.add_child(phone)
	_phone_holder.resized.connect(_place_phone)

	_banners = UiKit.vbox(8)
	_banners.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banners.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_banners.offset_left = -440
	_banners.offset_right = -24
	_banners.offset_top = 80
	_banners.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_banners)

	Phone.message_received.connect(_on_message)
	SceneRouter.scene_changing.connect(func(_p: String, _t: float) -> void: close())
	_sync_visibility()


func _process(_delta: float) -> void:
	_sync_visibility()


func is_gameplay() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene is Node3D and not scene.scene_file_path in [
		SceneRouter.SPLASH_SCENE, SceneRouter.MENU_SCENE, SceneRouter.CHARACTER_SCENE]


func _sync_visibility() -> void:
	var on := is_gameplay()
	if _root.visible != on:
		_root.visible = on
		if not on:
			close()


func _input(event: InputEvent) -> void:
	if not _root.visible or get_tree().paused or SceneRouter.is_busy() or needs.is_busy():
		return
	if event.is_action_pressed("phone"):
		get_viewport().set_input_as_handled()
		toggle("phone")
	elif event.is_action_pressed("inventory"):
		get_viewport().set_input_as_handled()
		toggle("inventory")
	elif event.is_action_pressed("map"):
		get_viewport().set_input_as_handled()
		toggle("map")
	elif open_screen != "" and event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()
	elif open_screen == "" and event.is_action_pressed("use_item") and _player_free() \
			and (not event is InputEventMouseButton or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		if use_held_item():
			get_viewport().set_input_as_handled()
	elif open_screen == "" and event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode
		if k >= KEY_1 and k <= KEY_9 and _player_free():
			Inventory.selected = k - KEY_1
	elif open_screen == "" and event is InputEventMouseButton and event.pressed \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and _player_free():
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			Inventory.selected += 1
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			Inventory.selected -= 1


## Eats or drinks the item in hand. Returns false when it isn't a consumable.
func use_held_item() -> bool:
	var slot := Inventory.selected_slot()
	if slot.is_empty() or not Needs.is_consumable(slot.id) or needs.is_busy():
		return false
	use_item(slot.id)
	return true


func use_item(id: StringName) -> void:
	var blocker := Needs.use_blocker(id)
	if blocker != "":
		Sfx.play_ui(self, Sfx.ERROR, -12.0)
		SliceUtil.toast(get_tree(), blocker)
		return
	SliceUtil.toast(get_tree(), Needs.use_item(id))
	Sfx.play_ui(self, Sfx.DONE, -10.0)


func toggle(screen: String) -> void:
	if open_screen == screen:
		close()
	else:
		open(screen)


func open(screen: String) -> void:
	if open_screen == screen:
		return
	if open_screen == "" and not _player_free():
		return  # Another menu (a shop, say) has the player.
	_close_current(false)
	open_screen = screen
	_lock_player()
	if screen == "inventory":
		inventory.show()
		inventory.open()
	elif screen == "map":
		map_screen.show()
		map_screen.open()
		minimap.hide()
		_clear_banners()
	elif screen == "phone":
		_phone_holder.show()
		_place_phone()
		if _phone_tween:
			_phone_tween.kill()
		var rest := phone.position.y
		phone.position.y = _phone_holder.size.y + 20
		_phone_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_phone_tween.tween_property(phone, "position:y", rest, 0.22)
		_clear_banners()
	Sfx.play_ui(self, Sfx.CLICK, -12.0)


func close() -> void:
	if open_screen == "":
		return
	_close_current(true)
	open_screen = ""
	_unlock_player()


func _close_current(animate: bool) -> void:
	if open_screen == "inventory":
		inventory.hide()
	elif open_screen == "map":
		map_screen.hide()
		minimap.show()
	elif open_screen == "phone":
		if _phone_tween:
			_phone_tween.kill()
		if animate and is_inside_tree():
			_phone_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
			_phone_tween.tween_property(phone, "position:y", _phone_holder.size.y + 20, 0.16)
			_phone_tween.tween_callback(_phone_holder.hide)
		else:
			_phone_holder.hide()


func _place_phone() -> void:
	var s := _phone_holder.size
	phone.position = Vector2(s.x - PhoneUI.PHONE_SIZE.x - 90, s.y - PhoneUI.PHONE_SIZE.y - 30)


func _player_free() -> bool:
	var p := get_tree().get_first_node_in_group("player")
	return p == null or not p.get("input_locked")


func _lock_player() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p and p.has_method("set_input_locked") and not p.input_locked:
		p.set_input_locked(true)
		_locked_player = p
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unlock_player() -> void:
	if is_instance_valid(_locked_player):
		_locked_player.set_input_locked(false)
	_locked_player = null


# --- Banners ---

func _on_message(contact_id: String, text: String) -> void:
	if not _root.visible or not Phone.banners:
		return
	if open_screen == "phone" and phone.current_app == "messages" and phone._app and phone._app.arg == contact_id:
		return
	Sfx.play_ui(self, Sfx.CLICK, -8.0)
	if open_screen == "phone":
		return  # The badge on the home screen is enough.
	var p := UiKit.panel(Color(0.08, 0.08, 0.09, 0.95), 14, 12)
	var row := UiKit.hbox(12)
	p.add_child(row)
	row.add_child(PhoneAvatar.new(contact_id, 44))
	var col := UiKit.vbox(0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var top := UiKit.hbox(6)
	var n := UiKit.label(Phone.contact_name(contact_id), 19, Color.WHITE, true)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(n)
	top.add_child(UiKit.label(Settings.action_label(&"phone"), 15, UiKit.AMBER, true))
	col.add_child(top)
	var body := UiKit.label(text, 17, UiKit.TEXT)
	body.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.custom_minimum_size.x = 320
	col.add_child(body)
	p.modulate.a = 0.0
	_place_banners()
	_banners.add_child(p)
	while _banners.get_child_count() > 3:
		_banners.get_child(0).free()
	var t := p.create_tween()
	t.tween_property(p, "modulate:a", 1.0, 0.15)
	t.tween_interval(BANNER_SECONDS)
	t.tween_property(p, "modulate:a", 0.0, 0.4)
	t.tween_callback(p.queue_free)


## Banners start under the minimap row, or under the tutorial's objective panel
## while it's showing, so they never cover it.
func _place_banners() -> void:
	var top := 80.0
	for n in get_tree().get_nodes_in_group(&"hud_top_right"):
		var c := n as Control
		if c and c.is_visible_in_tree() and c.modulate.a > 0.05:
			top = maxf(top, c.get_global_rect().end.y + 12.0)
	_banners.offset_top = top


func _clear_banners() -> void:
	UiKit.clear(_banners)
