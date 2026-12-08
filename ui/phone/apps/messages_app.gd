extends PhoneApp
## Messages. With no arg: the list of conversations. With a contact id: that
## conversation, including Accept / Decline cards for order requests.


func _init() -> void:
	super()
	title = "Messages"


func refresh() -> void:
	UiKit.clear(self)
	if arg is String and arg != "":
		_build_thread(arg)
	else:
		title = "Messages"
		_build_list()


func _build_list() -> void:
	var ids := Phone.thread_order()
	var any := false
	for id in ids:
		var last := Phone.last_message(id)
		if last.is_empty():
			continue
		any = true
		var row := UiKit.hbox(12)
		row.add_child(PhoneAvatar.new(id, 52))
		var col := UiKit.vbox(0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		var unread := int(Phone.unread.get(id, 0))
		var top := UiKit.hbox(6)
		var name := UiKit.label(Phone.contact_name(id), 21, Color.WHITE, true)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(name)
		top.add_child(UiKit.label(Phone.stamp(int(last.at)), 15, UiKit.DIM))
		col.add_child(top)
		var preview := UiKit.label(("You: " if last.me else "") + String(last.text), 17, Color.WHITE if unread else UiKit.DIM)
		preview.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		preview.custom_minimum_size.x = 220
		preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(preview)
		row.add_child(col)
		if unread:
			var dot := ColorRect.new()
			dot.color = Color(0.3, 0.6, 1.0)
			dot.custom_minimum_size = Vector2(10, 10)
			dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(dot)
		add_child(list_row(row, phone.open_app.bind("messages", id)))
	if not any:
		empty_note("No messages yet.")


func _build_thread(id: String) -> void:
	title = Phone.contact_name(id)
	Phone.mark_read(id)
	var t: Array = Phone.threads.get(id, [])
	if t.is_empty():
		empty_note("No messages with %s yet." % Phone.contact_name(id))
	var last_day := -1
	for m in t:
		var day := int(m.at) / GameClock.MINUTES_PER_DAY + 1
		if day != last_day:
			last_day = day
			var d := UiKit.label("Day %d" % day, 14, UiKit.DIM, true)
			d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			add_child(d)
		add_child(_bubble(m))
		if int(m.deal) > 0 and not m.me:
			var card := _deal_card(Phone.get_deal(int(m.deal)))
			if card:
				add_child(card)
	phone.scroll_to_bottom()


func _bubble(m: Dictionary) -> Control:
	var row := UiKit.hbox(0)
	var me: bool = m.me
	var p := UiKit.panel(UiKit.AMBER.darkened(0.1) if me else Color(0.22, 0.22, 0.24), 16, 10)
	p.size_flags_horizontal = Control.SIZE_SHRINK_END if me else Control.SIZE_SHRINK_BEGIN
	var text := String(m.text)
	var width := clampf(UiKit.FONT_BOLD.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x + 4, 40, 250)
	var l := UiKit.wrapped(text, 19, Color(0.08, 0.06, 0.03) if me else Color.WHITE, width)
	l.add_theme_font_override("font", UiKit.FONT_BOLD)
	p.add_child(l)
	if me:
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spacer)
	row.add_child(p)
	return row


## Shows what was asked for and, while the offer is open, Accept / Decline.
static func deal_summary(d: Dictionary) -> String:
	return "%dx %s  for  %s" % [int(d.qty), SliceUtil.item_name(StringName(d.item)), UiKit.money(int(d.price))]


func _deal_card(d: Dictionary) -> Control:
	if d.is_empty():
		return null
	var p := UiKit.panel(Color(0, 0, 0, 0.35), 12, 12)
	var col := UiKit.vbox(6)
	p.add_child(col)
	col.add_child(UiKit.label(deal_summary(d), 19, Color.WHITE, true))
	var have := Inventory.count(StringName(d.item))
	match String(d.status):
		"offered":
			col.add_child(UiKit.label("Answer within %s   (you have %d)" % [Phone.duration(int(d.expires) - Phone.now()), have], 16, UiKit.DIM))
			var row := UiKit.hbox(8)
			var yes := UiKit.flat_button("Accept", Color(0.25, 0.6, 0.3))
			yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			yes.pressed.connect(func() -> void:
				Phone.accept_deal(int(d.id))
				Sfx.play_ui(self, Sfx.BUY, -10.0))
			var no := UiKit.flat_button("Decline", Color(0.35, 0.35, 0.37))
			no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			no.pressed.connect(func() -> void: Phone.decline_deal(int(d.id)))
			row.add_child(yes)
			row.add_child(no)
			col.add_child(row)
		"accepted":
			var left := "on the way" if d.get("sent", false) else "%s left" % Phone.duration(int(d.expires) - Phone.now())
			col.add_child(UiKit.label("Accepted - meet at %s, %s" % [d.place, left], 16, UiKit.GOOD))
		"done":
			col.add_child(UiKit.label("Done", 16, UiKit.GOOD))
		"declined":
			col.add_child(UiKit.label("Declined", 16, UiKit.DIM))
		"expired":
			col.add_child(UiKit.label("Missed", 16, UiKit.BAD))
	return p
