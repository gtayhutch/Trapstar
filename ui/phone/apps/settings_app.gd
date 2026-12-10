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
		var pic := UiIcons.tex("phone/wallpaper_%d" % (i + 1))
		if pic:
			# Picture thumbnail with a white border on the one in use.
			var thumb := TextureRect.new()
			thumb.texture = pic
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			thumb.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			thumb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(thumb)
			b.clip_contents = true
			sb = UiKit.box(Color.TRANSPARENT, 0)
			if i == Phone.wallpaper:
				var ring := Panel.new()
				ring.add_theme_stylebox_override("panel", UiKit.box(Color.TRANSPARENT, 0, 4, Color.WHITE))
				ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
				b.add_child(ring)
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
	add_child(UiKit.label(Settings.keys("{phone} opens and closes the phone"), 17, UiKit.DIM))
