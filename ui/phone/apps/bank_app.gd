extends PhoneApp
## Bank: cash and account balance, moving money between them, and recent activity.

const AMOUNTS := [20, 100, 500]


func _init() -> void:
	super()
	title = "Bank"
	bar_color = Color(0.1, 0.24, 0.18)


func refresh() -> void:
	UiKit.clear(self)
	var card := UiKit.panel(Color(0.12, 0.32, 0.24), 16, 18)
	add_child(card)
	var c := UiKit.vbox(2)
	card.add_child(c)
	c.add_child(UiKit.label("ACCOUNT BALANCE", 15, Color(1, 1, 1, 0.6), true))
	c.add_child(UiKit.header(UiKit.money(Economy.bank), 44, Color.WHITE))
	var cash_row := UiKit.hbox(6)
	cash_row.add_child(UiKit.label("Cash on you", 18, Color(1, 1, 1, 0.7)))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cash_row.add_child(sp)
	cash_row.add_child(UiKit.label(UiKit.money(Economy.cash), 20, Color.WHITE, true))
	c.add_child(cash_row)

	var today := UiKit.hbox(10)
	add_child(today)
	today.add_child(_stat("Earned today", UiKit.money(Economy.earned_today), UiKit.GOOD))
	today.add_child(_stat("Spent today", UiKit.money(Economy.spent_today), UiKit.BAD))

	section("Deposit cash")
	add_child(_amount_row(true))
	section("Withdraw")
	add_child(_amount_row(false))

	section("Activity")
	if Phone.money_log.is_empty():
		empty_note("No activity yet.")
	for e in Phone.money_log.slice(0, 12):
		var row := UiKit.hbox(8)
		var col := UiKit.vbox(0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UiKit.label(Phone.reason_text(String(e.reason)), 18, Color.WHITE))
		col.add_child(UiKit.label("%s  -  %s" % [Phone.stamp(int(e.at)), "Bank" if e.account == "bank" else "Cash"], 14, UiKit.DIM))
		row.add_child(col)
		var delta := int(e.delta)
		var amt := UiKit.label(("+" if delta > 0 else "") + UiKit.money(delta), 18, UiKit.GOOD if delta > 0 else UiKit.TEXT, true)
		amt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(amt)
		add_child(row)


func _stat(label: String, value: String, color: Color) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.05), 12, 10)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UiKit.vbox(0)
	p.add_child(v)
	v.add_child(UiKit.label(label, 15, UiKit.DIM))
	v.add_child(UiKit.label(value, 22, color, true))
	return p


func _amount_row(deposit: bool) -> Control:
	var row := UiKit.hbox(6)
	var source := Economy.cash if deposit else Economy.bank
	for a in AMOUNTS:
		row.add_child(_money_button(UiKit.money(a), a, deposit, a <= source))
	row.add_child(_money_button("All", source, deposit, source > 0))
	return row


func _money_button(text: String, amount: int, deposit: bool, enabled: bool) -> Button:
	var b := UiKit.flat_button(text, Color(0.18, 0.42, 0.32) if deposit else Color(0.3, 0.3, 0.33), 17)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.disabled = not enabled
	b.pressed.connect(func() -> void:
		var ok := Economy.deposit(amount) if deposit else Economy.withdraw(amount)
		Sfx.play_ui(self, Sfx.BUY if ok else Sfx.ERROR, -10.0)
		refresh())
	return b
