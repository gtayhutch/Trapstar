extends PhoneApp
## Phone settings: wallpaper and message banners.


func _init() -> void:
	super()
	title = "Settings"


func refresh() -> void:
	UiKit.clear(self)
	section("Wallpaper")
	var row := UiKit.hbox(10)
	add_child(row)
	for i in Phone.WALLPAPERS.size():
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(76, 120)
		var cols: Array = Phone.WALLPAPERS[i]
		var sb := UiKit.box(cols[1], 12, 4 if i == Phone.wallpaper else 0, Color.WHITE)
		for s in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(s, sb)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.pressed.connect(func() -> void:
			Phone.wallpaper = i
			phone.apply_wallpaper()
			refresh())
		row.add_child(b)
	section("Notifications")
	var t := CheckButton.new()
	t.text = "Show message banners"
	t.focus_mode = Control.FOCUS_NONE
	t.button_pressed = Phone.banners
	t.add_theme_font_size_override("font_size", 19)
	t.toggled.connect(func(on: bool) -> void: Phone.banners = on)
	add_child(t)
	section("About")
	add_child(UiKit.label("Burner phone", 19, Color.WHITE, true))
	add_child(UiKit.label("Owner: %s" % PlayerProfile.display_name, 17, UiKit.DIM))
	add_child(UiKit.label("Tab opens and closes the phone", 17, UiKit.DIM))
