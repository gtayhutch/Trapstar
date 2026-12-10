extends PhoneApp
## Transit: next trains at every metro station, the fare, and where you are when
## riding. Times count down in real minutes and seconds, like station boards.

const PER_DIRECTION := 2

var _tick := 0.0


func _init() -> void:
	super()
	title = "Transit"
	bar_color = Color(0.36, 0.16, 0.08)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		_tick = 1.0  # refresh on the first frame it's seen again, not up to a tick later
		return  # the phone is closed or on another app
	_tick += delta
	if _tick >= 1.0:
		_tick = 0.0
		live_refresh()


static func countdown(seconds: float) -> String:
	if seconds < 15.0:
		return "Due"
	var s := int(seconds)
	return "%d:%02d" % [s / 60, s % 60]


func refresh() -> void:
	UiKit.clear(self)
	var metro := MetroLine.find(get_tree())
	if metro == null:
		empty_note("No trains around here.")
		return
	var md := metro.data
	var card := UiKit.panel(Color(0.45, 0.2, 0.1), 16, 16)
	add_child(card)
	var c := UiKit.vbox(2)
	card.add_child(c)
	c.add_child(UiKit.label(md.agency.to_upper(), 15, Color(1, 1, 1, 0.6), true))
	if metro.player_riding():
		c.add_child(UiKit.header("On the train", 30, Color.WHITE))
	else:
		c.add_child(UiKit.header("Fare $%d" % MetroLine.FARE, 30, Color.WHITE))
	if metro.fare_valid():
		var left := metro.fare_seconds_left()
		c.add_child(UiKit.label("Fare paid. Free transfers for %s." % countdown(left).replace("Due", "a few seconds"), 17, Color(1, 1, 1, 0.8)))
	else:
		c.add_child(UiKit.label("Pay at the gate in any station entrance.", 17, Color(1, 1, 1, 0.8)))

	for l in md.lines.values():
		section(l.name)
		for id in l.stops:
			var st := md.station(id)
			add_child(_station_card(metro, st, l))


func _station_card(metro: MetroLine, st: MetroData.Station, l: MetroData.Line) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.05), 12, 12)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UiKit.vbox(4)
	p.add_child(v)
	var head := UiKit.hbox(8)
	var dot := ColorRect.new()
	dot.color = l.color
	dot.custom_minimum_size = Vector2(10, 22)
	head.add_child(dot)
	head.add_child(UiKit.label(st.name, 21, Color.WHITE, true))
	v.add_child(head)
	var shown := {}
	for d in metro.departures(st.id):
		var key := String(d.toward)
		var n: int = shown.get(key, 0)
		if n >= PER_DIRECTION:
			continue
		shown[key] = n + 1
		var row := UiKit.hbox(6)
		var to := UiKit.label("To %s" % key, 18, UiKit.TEXT)
		to.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(to)
		var when := "Boarding" if float(d["in"]) <= 0.0 else countdown(float(d["in"]))
		row.add_child(UiKit.label(when, 18, UiKit.AMBER if when in ["Due", "Boarding"] else UiKit.TEXT, true))
		v.add_child(row)
	if shown.is_empty():
		v.add_child(UiKit.label("No trains soon.", 17, UiKit.DIM))
	return p
