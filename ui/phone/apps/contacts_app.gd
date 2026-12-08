extends PhoneApp
## Contacts: everyone the player knows, how they feel about you, and what they buy.

const MOODS := [[80, "Loyal", Color(0.45, 0.8, 0.45)], [60, "Friendly", Color(0.6, 0.8, 0.4)],
	[40, "Neutral", Color(0.85, 0.75, 0.4)], [20, "Wary", Color(0.9, 0.55, 0.3)], [0, "Cold", Color(0.9, 0.38, 0.32)]]


func _init() -> void:
	super()
	title = "Contacts"


static func mood(relationship: int) -> Array:
	for m in MOODS:
		if relationship >= m[0]:
			return m
	return MOODS[-1]


func refresh() -> void:
	UiKit.clear(self)
	var ids := Phone.contacts.keys()
	ids.sort_custom(func(a, b) -> bool: return Phone.contact_name(a) < Phone.contact_name(b))
	for kind in ["supplier", "customer"]:
		section("Suppliers" if kind == "supplier" else "Customers")
		for id in ids:
			var c: Dictionary = Phone.contacts[id]
			if c.kind != kind:
				continue
			var row := UiKit.hbox(12)
			row.add_child(PhoneAvatar.new(id, 52))
			var col := UiKit.vbox(2)
			col.alignment = BoxContainer.ALIGNMENT_CENTER
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var top := UiKit.hbox(6)
			var n := UiKit.label(Phone.contact_name(id), 21, Color.WHITE, true)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			top.add_child(n)
			var m := mood(int(c.relationship))
			top.add_child(UiKit.label(m[1], 16, m[2], true))
			col.add_child(top)
			var bar := ProgressBar.new()
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(0, 6)
			bar.value = int(c.relationship)
			bar.add_theme_stylebox_override("background", UiKit.box(Color(1, 1, 1, 0.1), 3))
			bar.add_theme_stylebox_override("fill", UiKit.box(m[2], 3))
			col.add_child(bar)
			var info := "%d deals" % int(c.deals_done)
			if String(c.get("prefers", "")) != "":
				info += "   Buys %s" % SliceUtil.item_name(StringName(c.prefers))
			if kind == "supplier":
				info = "Supplier"
			col.add_child(UiKit.label(info, 15, UiKit.DIM))
			row.add_child(col)
			add_child(list_row(row, phone.open_app.bind("messages", id), 84))
