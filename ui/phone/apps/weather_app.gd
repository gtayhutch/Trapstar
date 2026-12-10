extends PhoneApp
## Weather: conditions now and the forecast for today and the next two days,
## in 6-hour blocks. Reads the Weather autoload, whose forecast is fixed per save.

const DAYS_AHEAD := 3
const KIND_COLORS: Array[Color] = [
	Color(0.95, 0.75, 0.25), # clear
	Color(0.62, 0.66, 0.72), # cloudy
	Color(0.35, 0.6, 0.95), # rain
	Color(0.62, 0.45, 0.95), # storm
	Color(0.88, 0.93, 1.0), # snow
]

var _tick := 0.0


func _init() -> void:
	super()
	title = "Weather"
	bar_color = Color(0.13, 0.27, 0.45)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		_tick = 2.0  # refresh on the first frame it's seen again, not up to a tick later
		return  # the phone is closed or on another app
	_tick += delta
	if _tick >= 2.0:
		_tick = 0.0
		live_refresh()


func refresh() -> void:
	UiKit.clear(self)
	var w := get_node_or_null("/root/Weather")
	if w == null:
		empty_note("No signal.")
		return
	var now: int = w.current_kind()
	var card := UiKit.panel(Color(0.14, 0.3, 0.5), 16, 16)
	add_child(card)
	var c := UiKit.vbox(2)
	card.add_child(c)
	c.add_child(UiKit.label("%s · %s" % [MapNames.neighborhood().to_upper(), w.season_name().to_upper()], 15, Color(1, 1, 1, 0.65), true))
	var row := UiKit.hbox(14)
	row.add_child(UiKit.header("%d°" % int(w.temperature_now()), 54, Color.WHITE))
	var desc := UiKit.vbox(0)
	desc.add_child(UiKit.label(w.kind_name(now), 24, Color.WHITE, true))
	var r: Vector2 = w.temperature_range(GameClock.day)
	desc.add_child(UiKit.label("H %d°  L %d°" % [int(r.y), int(r.x)], 18, Color(1, 1, 1, 0.8)))
	row.add_child(desc)
	c.add_child(row)
	c.add_child(UiKit.label(_now_note(w), 17, Color(1, 1, 1, 0.8)))

	for i in DAYS_AHEAD:
		var day: int = GameClock.day + i
		section("Today" if i == 0 else ("Tomorrow" if i == 1 else "Day %d" % day))
		add_child(_day_card(w, day, i == 0))


func _now_note(w: Node) -> String:
	if w.snow_cover > 0.4:
		return "Snow on the ground. Watch your step."
	if w.puddles > 0.3:
		return "Puddles everywhere."
	if w.wetness > 0.4:
		return "Streets are wet."
	return "Streets are dry."


func _day_card(w: Node, day: int, today: bool) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.05), 12, 12)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UiKit.vbox(6)
	p.add_child(v)
	var r: Vector2 = w.temperature_range(day)
	var head := UiKit.hbox(8)
	var season_label := UiKit.label(w.season_name(day), 18, UiKit.DIM)
	season_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(season_label)
	head.add_child(UiKit.label("%d° / %d°" % [int(r.y), int(r.x)], 18, UiKit.TEXT, true))
	v.add_child(head)
	var f: Array = w.forecast(day)
	var current_block: int = GameClock.hour / w.BLOCK_HOURS
	for b in f.size():
		if today and b < current_block:
			continue
		var now := today and b == current_block
		var kind: int = w.current_kind() if now else f[b]  # "Now" shows what's actually falling
		var row := UiKit.hbox(8)
		var dot := ColorRect.new()
		dot.color = KIND_COLORS[clampi(kind, 0, KIND_COLORS.size() - 1)]
		dot.custom_minimum_size = Vector2(10, 22)
		row.add_child(dot)
		var when := UiKit.label(("Now" if now else w.BLOCK_NAMES[b]), 18, UiKit.TEXT)
		when.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(when)
		row.add_child(UiKit.label(_describe(w, day, b, kind), 18, UiKit.TEXT, true))
		v.add_child(row)
	return p


func _describe(w: Node, day: int, block: int, kind: int) -> String:
	if kind == w.Kind.RAIN or kind == w.Kind.SNOW:
		var amount: float = w.intensity(day, block)
		var word := "Light" if amount < 0.55 else ("Heavy" if amount > 0.85 else "")
		return word + " " + w.kind_name(kind).to_lower() if word != "" else w.kind_name(kind)
	return w.kind_name(kind)
