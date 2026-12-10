class_name PhoneUI
extends Control
## The smartphone. Slides up from the bottom right. A home screen of apps, each
## app opens under a title bar with a back arrow. Data comes from the Phone autoload.

const PHONE_SIZE := Vector2(430, 860)
const SCREEN_INSET := 14.0
## Screen inset when the phone body picture is used (its bezel is ~6% of the width).
const BODY_ART_INSET := 22.0
const APPS := [
	# id, label, glyph color, script
	["messages", "Messages", Color(0.27, 0.7, 0.36), preload("res://ui/phone/apps/messages_app.gd")],
	["contacts", "Contacts", Color(0.45, 0.47, 0.52), preload("res://ui/phone/apps/contacts_app.gd")],
	["deals", "Deals", Color(0.9, 0.58, 0.18), preload("res://ui/phone/apps/deals_app.gd")],
	["bank", "Bank", Color(0.16, 0.5, 0.36), preload("res://ui/phone/apps/bank_app.gd")],
	["map", "Map", Color(0.25, 0.5, 0.85), preload("res://ui/phone/apps/map_app.gd")],
	["transit", "Transit", Color(0.71, 0.33, 0.16), preload("res://ui/phone/apps/transit_app.gd")],
	["weather", "Weather", Color(0.2, 0.45, 0.75), preload("res://ui/phone/apps/weather_app.gd")],
	["settings", "Settings", Color(0.36, 0.36, 0.4), preload("res://ui/phone/apps/settings_app.gd")],
]

var current_app := ""
var _frame: Panel
var _screen: Control
var _wallpaper: TextureRect
var _status_time: Label
var _home: Control
var _clock: Label
var _date: Label
var _icons := {}
var _app_view: Control
var _app_bar: PanelContainer
var _app_title: Label
var _scroll: ScrollContainer
var _app: PhoneApp
var _history: Array = []
var _refresh_queued := false
var _scroll_ticket := 0
## True while an app rebuilds: a thread it marks read must not queue a second rebuild.
var _in_refresh := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = PHONE_SIZE
	size = PHONE_SIZE
	_build()
	apply_wallpaper()
	GameClock.minute_passed.connect(func(_d: int, _h: int, _m: int) -> void: _tick())
	Phone.thread_changed.connect(func(_id: String) -> void: _queue_refresh())
	Phone.deals_changed.connect(_queue_refresh)
	Phone.contacts_changed.connect(_queue_refresh)
	Phone.money_logged.connect(_queue_refresh)
	SaveManager.game_loaded.connect(_on_game_loaded)
	SaveManager.new_game_started.connect(_on_game_loaded.bind(0))
	_tick()
	go_home()


## A loaded save brings its own wallpaper, clock and threads: start from home.
func _on_game_loaded(_slot: int) -> void:
	apply_wallpaper()
	_tick()
	go_home()


func go_home() -> void:
	_scroll_ticket += 1
	current_app = ""
	_history.clear()
	if _app:
		_app.queue_free()
		_app = null
	_app_view.hide()
	_home.show()
	_update_badges()


## Opens an app. `arg` is passed to it (a contact id for Messages, for example).
func open_app(id: String, arg: Variant = null) -> void:
	if current_app != "":
		_history.append([current_app, _app.arg if _app else null])
	_show_app(id, arg)


func back() -> void:
	if _history.is_empty():
		go_home()
		return
	var prev: Array = _history.pop_back()
	_show_app(prev[0], prev[1])


## Width an app's content can use: the screen inside the bezel, less the 14 px
## margin each side and room for the scroll bar.
func inner_width() -> float:
	var inset := BODY_ART_INSET if UiIcons.tex("phone/phone_body") else SCREEN_INSET
	return PHONE_SIZE.x - inset * 2.0 - 28.0 - 12.0


func scroll_to_bottom() -> void:
	_scroll_ticket += 1
	var ticket := _scroll_ticket
	await get_tree().process_frame
	await get_tree().process_frame
	if _scroll and ticket == _scroll_ticket:
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func apply_wallpaper() -> void:
	var pic := UiIcons.tex("phone/wallpaper_%d" % (clampi(Phone.wallpaper, 0, Phone.WALLPAPERS.size() - 1) + 1))
	if pic:
		_wallpaper.texture = pic
		return
	var cols: Array = Phone.WALLPAPERS[clampi(Phone.wallpaper, 0, Phone.WALLPAPERS.size() - 1)]
	var g := Gradient.new()
	g.set_color(0, cols[1])
	g.set_color(1, cols[0])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill_from = Vector2(0.2, 0.0)
	tex.fill_to = Vector2(0.8, 1.0)
	tex.width = 64
	tex.height = 128
	_wallpaper.texture = tex


func _show_app(id: String, arg: Variant) -> void:
	var entry: Array = []
	for a in APPS:
		if a[0] == id:
			entry = a
	if entry.is_empty():
		return
	_scroll_ticket += 1  # drop a scroll still pending from the app being left
	if _app:
		_app.queue_free()
	current_app = id
	_app = entry[3].new()
	_app.phone = self
	_app.arg = arg
	_scroll.add_child(_app)
	_refresh_app()
	_app_title.text = _app.title
	_app_bar.add_theme_stylebox_override("panel", _bar_box(_app.bar_color))
	_home.hide()
	_app_view.show()
	_scroll.scroll_vertical = 0  # a thread scrolls itself to the newest message when it builds
	Sfx.play_ui(self, Sfx.CLICK, -16.0)


func _refresh_app() -> void:
	_in_refresh = true
	_app.refresh()
	_in_refresh = false


func _queue_refresh() -> void:
	if _in_refresh:
		_update_badges.call_deferred()
		return
	if _refresh_queued:
		return
	_refresh_queued = true
	_do_refresh.call_deferred()


func _do_refresh() -> void:
	_refresh_queued = false
	_update_badges()
	if _app and is_visible_in_tree() and current_app != "map":
		var keep := _scroll.scroll_vertical
		_refresh_app()
		_app_title.text = _app.title
		if not (current_app == "messages" and _app.arg != null):
			_scroll.set_deferred("scroll_vertical", keep)


func _tick() -> void:
	var t := GameClock.get_time_string()
	_status_time.text = t
	_clock.text = t
	_date.text = "Day %d" % GameClock.day
	# Countdowns in Deals and Messages move with the clock.
	if current_app in ["deals", "messages"] and is_visible_in_tree():
		_queue_refresh()


func _update_badges() -> void:
	if _icons.has("messages"):
		_icons.messages.badge = Phone.total_unread()
		_icons.deals.badge = Phone.offered_count()


func _bar_box(color: Color) -> StyleBoxFlat:
	var sb := UiKit.box(color, 0)
	sb.content_margin_left = 6
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _build() -> void:
	_frame = Panel.new()
	_frame.size = PHONE_SIZE
	var body := UiKit.box(Color(0.05, 0.05, 0.055), 52, 3, Color(0.25, 0.25, 0.27))
	body.shadow_color = Color(0, 0, 0, 0.55)
	body.shadow_size = 30
	_frame.add_theme_stylebox_override("panel", body)
	add_child(_frame)

	# The screen clips its content, so the rounded corners come from a mask:
	# a Panel draws the rounded screen and clip_children cuts everything to it.
	var body_art := UiIcons.tex("phone/phone_body")
	var inset := BODY_ART_INSET if body_art else SCREEN_INSET
	var mask := Panel.new()
	mask.position = Vector2(inset, inset)
	mask.size = PHONE_SIZE - Vector2(inset, inset) * 2.0
	mask.add_theme_stylebox_override("panel", UiKit.box(Color.WHITE, 40))
	mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_frame.add_child(mask)
	_screen = Control.new()
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mask.add_child(_screen)

	_wallpaper = TextureRect.new()
	_wallpaper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_wallpaper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_wallpaper.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_wallpaper.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_wallpaper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(_wallpaper)

	var col := UiKit.vbox(0)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.add_child(col)

	# Status bar: time on the left, signal and battery on the right.
	var status := UiKit.hbox(6)
	status.custom_minimum_size = Vector2(0, 40)
	var sm := UiKit.margin(0)
	sm.add_theme_constant_override("margin_left", 30)
	sm.add_theme_constant_override("margin_right", 30)
	sm.add_theme_constant_override("margin_top", 8)
	sm.add_child(status)
	col.add_child(sm)
	_status_time = UiKit.label("", 17, Color.WHITE, true)
	_status_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.add_child(_status_time)
	status.add_child(UiKit.label("LTE", 15, Color.WHITE, true))
	var bars := Control.new()
	bars.custom_minimum_size = Vector2(46, 20)
	bars.draw.connect(func() -> void:
		for i in 4:
			bars.draw_rect(Rect2(i * 5, 14 - i * 4, 3, 4 + i * 4), Color.WHITE)
		bars.draw_rect(Rect2(22, 3, 20, 12), Color.WHITE, false, 1.5)
		bars.draw_rect(Rect2(24, 5, 13, 8), Color.WHITE)
		bars.draw_rect(Rect2(42, 7, 2, 4), Color.WHITE))
	status.add_child(bars)

	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(stack)

	# Home screen.
	_home = UiKit.vbox(0)
	_home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.add_child(_home)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 40)
	_home.add_child(gap)
	_clock = UiKit.header("", 72, Color.WHITE)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_home.add_child(_clock)
	_date = UiKit.label("", 20, Color(1, 1, 1, 0.75), true)
	_date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_home.add_child(_date)
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 60)
	_home.add_child(gap2)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_home.add_child(grid)
	for a in APPS:
		var icon := PhoneAppIcon.new(a[0], a[1], a[2])
		icon.name = "App_" + a[0]
		icon.pressed.connect(open_app.bind(a[0]))
		grid.add_child(icon)
		_icons[a[0]] = icon

	# App view: title bar plus a scrolling body.
	_app_view = Control.new()
	_app_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_app_view.hide()
	stack.add_child(_app_view)
	var app_bg := ColorRect.new()
	app_bg.color = Color(0.07, 0.07, 0.075)
	app_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_app_view.add_child(app_bg)
	var app_col := UiKit.vbox(0)
	app_col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_app_view.add_child(app_col)
	_app_bar = PanelContainer.new()
	app_col.add_child(_app_bar)
	var bar := UiKit.hbox(6)
	_app_bar.add_child(bar)
	var back_btn := UiKit.flat_button("<", Color(0, 0, 0, 0), 28)
	back_btn.name = "Back"
	back_btn.pressed.connect(back)
	bar.add_child(back_btn)
	_app_title = UiKit.header("", 28, Color.WHITE)
	_app_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_app_title)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sbm := UiKit.margin(14)
	sbm.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sbm.add_child(_scroll)
	app_col.add_child(sbm)

	# Home bar: click it to go to the home screen.
	var home_bar := Button.new()
	home_bar.name = "HomeBar"
	home_bar.focus_mode = Control.FOCUS_NONE
	home_bar.custom_minimum_size = Vector2(0, 30)
	home_bar.flat = true
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		home_bar.add_theme_stylebox_override(s, StyleBoxEmpty.new())
	home_bar.draw.connect(func() -> void:
		var w := 140.0
		home_bar.draw_style_box(UiKit.box(Color(1, 1, 1, 0.85), 3), Rect2((home_bar.size.x - w) * 0.5, 12, w, 6)))
	home_bar.pressed.connect(go_home)
	col.add_child(home_bar)

	# Phone body picture over the screen edges (its screen area is see-through).
	if body_art:
		var bezel := TextureRect.new()
		bezel.texture = body_art
		bezel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bezel.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		bezel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bezel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_frame.add_child(bezel)
