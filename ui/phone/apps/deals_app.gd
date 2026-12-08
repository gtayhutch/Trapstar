extends PhoneApp
## Deals: order requests waiting on an answer, accepted meetups, and history.

const MessagesApp := preload("res://ui/phone/apps/messages_app.gd")


func _init() -> void:
	super()
	title = "Deals"


func refresh() -> void:
	UiKit.clear(self)
	var offered: Array = []
	var accepted: Array = []
	var past: Array = []
	for d in Phone.deals:
		match String(d.status):
			"offered": offered.append(d)
			"accepted": accepted.append(d)
			_: past.append(d)
	section("Waiting on you")
	if offered.is_empty():
		empty_note("No requests right now. Customers text between 9 AM and 11 PM.")
	for d in offered:
		add_child(_card(d))
	section("Meetups")
	if accepted.is_empty():
		empty_note("Nothing lined up.")
	for d in accepted:
		add_child(_card(d))
	if not past.is_empty():
		section("History")
		past.reverse()
		for d in past.slice(0, 8):
			add_child(_card(d))


func _card(d: Dictionary) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.05), 12, 12)
	var row := UiKit.hbox(12)
	p.add_child(row)
	row.add_child(PhoneAvatar.new(d.contact, 44))
	var col := UiKit.vbox(2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var top := UiKit.hbox(6)
	var n := UiKit.label(Phone.contact_name(d.contact), 19, Color.WHITE, true)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(n)
	top.add_child(UiKit.label(UiKit.money(int(d.price)), 19, UiKit.GOOD, true))
	col.add_child(top)
	var have := Inventory.count(StringName(d.item))
	var need := int(d.qty)
	col.add_child(UiKit.label("%dx %s   (have %d)" % [need, SliceUtil.item_name(StringName(d.item)), have],
		16, UiKit.TEXT if have >= need else UiKit.BAD))
	match String(d.status):
		"offered":
			col.add_child(UiKit.label("Expires in %s" % Phone.duration(int(d.expires) - Phone.now()), 15, UiKit.DIM))
			var btns := UiKit.hbox(8)
			var yes := UiKit.flat_button("Accept", Color(0.25, 0.6, 0.3), 17)
			yes.pressed.connect(func() -> void:
				Phone.accept_deal(int(d.id))
				Sfx.play_ui(self, Sfx.BUY, -10.0))
			var no := UiKit.flat_button("Decline", Color(0.35, 0.35, 0.37), 17)
			no.pressed.connect(func() -> void: Phone.decline_deal(int(d.id)))
			var chat := UiKit.flat_button("Chat", Color(0.25, 0.4, 0.65), 17)
			chat.pressed.connect(phone.open_app.bind("messages", d.contact))
			btns.add_child(yes)
			btns.add_child(no)
			btns.add_child(chat)
			col.add_child(btns)
		"accepted":
			var when := "on the way now" if d.get("sent", false) else "within %s" % Phone.duration(int(d.expires) - Phone.now())
			col.add_child(UiKit.label("Meet at %s, %s" % [d.place, when], 15, UiKit.AMBER))
		"done":
			col.add_child(UiKit.label("Done", 15, UiKit.GOOD))
		"declined":
			col.add_child(UiKit.label("Declined", 15, UiKit.DIM))
		_:
			col.add_child(UiKit.label("Missed", 15, UiKit.BAD))
	return p
