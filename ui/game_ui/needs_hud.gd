class_name NeedsHud
extends Control
## The health, food, water and sleep bars in the bottom left during play, the
## screen edge effects when tired or hurt, and the fade to black for sleeping
## and passing out. Part of GameUI. Reads the Needs autoload.

const BAR_COLORS := {
	&"health": Color(0.86, 0.26, 0.26),
	&"food": Color(0.92, 0.6, 0.2),
	&"water": Color(0.3, 0.62, 0.95),
	&"sleep": Color(0.62, 0.48, 0.9),
}
const NAMES := {&"health": "Health", &"food": "Food", &"water": "Water", &"sleep": "Sleep"}
const WARNINGS := {
	&"health": ["You're hurt. Eat, drink and rest to heal, or grab a first aid kit.", "You're badly hurt. Get food, water and rest before you black out."],
	&"food": ["You're getting hungry. The food mart on 47th has snacks.", "You're starving and can't run. Once food hits zero you start losing health."],
	&"water": ["You're thirsty. Grab a drink from the food mart on 47th.", "You're parched and can't run. Once water hits zero you start losing health."],
	&"sleep": ["You're getting tired. Head home and sleep.", "You're exhausted and can't run. Get to bed before you collapse."],
}
const VIGNETTE := preload("res://ui/game_ui/needs_vignette.gdshader")
const FADE_SECONDS := 0.8

var bars: NeedsBars
var _vignette: ColorRect
var _vignette_mat: ShaderMaterial
var _fade: ColorRect
var _fade_label: Label
var _busy := false
var _warn: Label
var _warn_tween: Tween
## The sleep / blackout fade sits on its own layer above every GameUI screen,
## the hotbar and the minimap (GameUI is layer 20; SceneRouter's fade is 128).
var _fade_layer: CanvasLayer
const FADE_LAYER := 40


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_vignette = ColorRect.new()
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = VIGNETTE
	_vignette.material = _vignette_mat
	_vignette.hide()
	add_child(_vignette)

	bars = NeedsBars.new()
	add_child(bars)
	# Position too: the bars move when the window is resized.
	bars.item_rect_changed.connect(_place_warning)

	# Needs warnings sit just above the bars, so they don't pile onto the HUD toasts.
	_warn = UiKit.wrapped("", 19, UiKit.TEXT, 460)
	_warn.add_theme_color_override("font_outline_color", Color.BLACK)
	_warn.add_theme_constant_override("outline_size", 6)
	_warn.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_warn.modulate.a = 0.0
	add_child(_warn)

	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.modulate.a = 0.0
	_fade.hide()
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = FADE_LAYER
	add_child(_fade_layer)
	_fade_layer.add_child(_fade)
	_fade_label = UiKit.header("", 44, UiKit.TEXT)
	_fade_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fade_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fade.add_child(_fade_label)

	Needs.changed.connect(_refresh_effects)
	Needs.warning.connect(_on_warning)
	Needs.passed_out.connect(_on_passed_out)
	var router := get_node_or_null("/root/SceneRouter")
	if router:
		router.scene_changing.connect(_on_scene_changing)
	_refresh_effects()


func is_busy() -> bool:
	return _busy


## Leaving the game (quit to menu, load a save) cuts a sleep or blackout short: the
## coroutine sees the run number change after its next wait and stops there.
var _run := 0


func _on_scene_changing(_path: String, _time: float) -> void:
	_run += 1
	if _busy:
		_busy = false
		_fade.hide()
		_fade.modulate.a = 0.0


func _cut_short(run: int) -> bool:
	return run != _run or not is_inside_tree()


func _refresh_effects() -> void:
	var tired := Needs.tiredness()
	var hurt := Needs.injury()
	_vignette.visible = tired > 0.0 or hurt > 0.0
	_vignette_mat.set_shader_parameter("tired", tired)
	_vignette_mat.set_shader_parameter("hurt", hurt)


func _on_warning(stat: StringName, level: int) -> void:
	if Needs.sleeping or _busy or not is_visible_in_tree():
		return
	show_warning(WARNINGS[stat][clampi(level - 1, 0, 1)], level >= 2)
	if level >= 2:
		Sfx.play_ui(self, Sfx.ERROR, -10.0)
	bars.flash(stat)


## Shows a line above the bars for a few seconds.
## Recent warnings stack, up to three lines.
func show_warning(text: String, urgent := false) -> void:
	var lines: PackedStringArray = _warn.text.split("\n", false) if _warn.modulate.a > 0.3 else PackedStringArray()
	if not text in lines:
		lines.append(text)
	_warn.text = "\n".join(lines.slice(maxi(lines.size() - 3, 0)))
	_warn.add_theme_color_override("font_color", UiKit.BAD.lightened(0.2) if urgent else UiKit.TEXT)
	_place_warning()
	if _warn_tween:
		_warn_tween.kill()
	_warn.modulate.a = 1.0
	_warn_tween = create_tween()
	_warn_tween.tween_interval(6.0)
	_warn_tween.tween_property(_warn, "modulate:a", 0.0, 0.6)


func _place_warning() -> void:
	_warn.size = Vector2(460, 0)
	_warn.reset_size()
	var h := _warn.get_combined_minimum_size().y
	_warn.position = Vector2(bars.position.x + 2, bars.position.y - h - 8)


# --- Sleeping and passing out ---

## Fades out, sleeps, fades back in. Called by the bed at home.
func sleep_at_home() -> void:
	if _busy:
		return
	_busy = true
	var run := _run
	var player := _lock_player()
	var minutes := Needs.planned_sleep_minutes()
	await _fade_to(1.0, "Sleeping...")
	if _cut_short(run):
		return
	Needs.sleep_now(minutes)
	_fade_label.text = "Day %d  %s" % [GameClock.day, GameClock.get_time_string()]
	await get_tree().create_timer(0.9, false).timeout
	if _cut_short(run):
		return
	await _fade_to(0.0)
	if _cut_short(run):
		return
	_unlock_player(player)
	_busy = false
	var h := minutes / 60
	var m := minutes % 60
	SliceUtil.toast(get_tree(), "You slept %s." % ("%dh %02dm" % [h, m] if m else "%d hours" % h))


func _on_passed_out(reason: StringName) -> void:
	if _busy or not is_visible_in_tree():
		# No screen to show it on: recover right away.
		var msg := Needs.recover_from(reason)
		get_tree().call_group(&"game_level", &"send_player_home")
		SliceUtil.toast(get_tree(), msg)
		return
	_busy = true
	var run := _run
	var player := _lock_player()
	Sfx.play_ui(self, Sfx.ERROR, -6.0)
	await _fade_to(1.0, "You blacked out..." if reason == &"health" else "You collapsed...", 1.6)
	if _cut_short(run):
		return
	var msg := Needs.recover_from(reason)
	get_tree().call_group(&"game_level", &"send_player_home")
	await get_tree().create_timer(1.2, false).timeout
	if _cut_short(run):
		return
	await _fade_to(0.0)
	if _cut_short(run):
		return
	_unlock_player(player)
	_busy = false
	SliceUtil.toast(get_tree(), msg)


func _fade_to(alpha: float, text := "", seconds := FADE_SECONDS) -> void:
	if text != "":
		_fade_label.text = text
	_fade.show()
	var t := create_tween()
	t.tween_property(_fade, "modulate:a", alpha, seconds)
	await t.finished
	if alpha <= 0.0:
		_fade.hide()


func _lock_player() -> Node:
	# Close any open screen first: closing it later would hand movement back mid-fade.
	var ui := get_node_or_null("/root/GameUI")
	if ui and ui.has_method("close"):
		ui.close()
	# A shop counter hands movement back when it closes, so close it before locking.
	get_tree().call_group(&"shop_menu", &"close_menu")
	var p := get_tree().get_first_node_in_group("player")
	if p and p.has_method("set_input_locked") and not p.input_locked:
		p.set_input_locked(true)
		return p
	return null


func _unlock_player(p: Node) -> void:
	if is_instance_valid(p):
		p.set_input_locked(false)


## The bars themselves, drawn in one control in the bottom left corner.
class NeedsBars:
	extends Control

	const ROW_H := 32.0
	## Need icons from assets/ui/hud (white silhouettes, tinted here). Missing
	## files fall back to the drawn icons below.
	const ICONS := {
		&"health": UiIcons.NEED_HEALTH,
		&"food": UiIcons.NEED_FOOD,
		&"water": UiIcons.NEED_HYDRATION,
		&"sleep": UiIcons.NEED_SLEEP,
	}
	## The bar frame art is 64 px tall with ~14 px corners; draw it at this scale.
	const FRAME_SCALE := 0.4
	const FRAME_PAD := 4.0
	const BAR_W := 190.0
	const BAR_H := 14.0
	const PAD := 14.0
	const WIDTH := 300.0

	var _flash := {}  # stat -> seconds left
	var _hint := ""
	var _frame: StyleBox

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_frame = UiIcons.frame(UiIcons.BAR_FRAME, 14)
		set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		_layout()
		Needs.changed.connect(queue_redraw)
		Inventory.selected_changed.connect(func(_i: int) -> void: _refresh_hint())
		Inventory.inventory_changed.connect(_refresh_hint)
		Settings.changed.connect(func(section, _k, _v) -> void: if section == "controls": _refresh_hint())
		_refresh_hint()

	func _layout() -> void:
		var h := PAD * 2 + ROW_H * Needs.STATS.size() + (26.0 if _hint != "" else 0.0)
		offset_left = 24
		offset_right = 24 + WIDTH
		offset_bottom = -20
		offset_top = -20 - h

	func flash(stat: StringName) -> void:
		_flash[stat] = 2.4

	func _process(delta: float) -> void:
		if _flash.is_empty() and not _any_critical():
			return
		for k in _flash.keys():
			_flash[k] -= delta
			if _flash[k] <= 0.0:
				_flash.erase(k)
		queue_redraw()

	func _any_critical() -> bool:
		for stat in Needs.STATS:
			if Needs.is_critical(stat):
				return true
		return false

	func _refresh_hint() -> void:
		var slot := Inventory.selected_slot()
		var text := ""
		if not slot.is_empty() and Needs.is_consumable(slot.id):
			var item := ItemDB.get_item(slot.id)
			text = "%s   %s %s" % [Settings.event_label(Settings.get_binding(&"use_item")), item.use_verb, item.display_name]
		if text != _hint:
			_hint = text
			_layout()
		queue_redraw()

	# Made once: _draw() runs every frame while a bar pulses.
	var _bg_box := UiKit.box(Color(0.04, 0.04, 0.05, 0.72), 8)
	var _track_box := UiKit.box(Color(1, 1, 1, 0.1), 4)
	var _fill_box := UiKit.box(Color.WHITE, 4)

	func _draw() -> void:
		var font: Font = UiKit.FONT_BOLD
		draw_style_box(_bg_box, Rect2(Vector2.ZERO, size))
		var t := Time.get_ticks_msec() / 1000.0
		for i in Needs.STATS.size():
			var stat: StringName = Needs.STATS[i]
			var v := Needs.get_value(stat)
			var c: Color = NeedsHud.BAR_COLORS[stat]
			var y := PAD + i * ROW_H
			var icon_c := c
			var pulse := 0.0
			if Needs.is_critical(stat):
				pulse = 0.5 + 0.5 * sin(t * 6.0)
			elif _flash.has(stat):
				pulse = 0.5 + 0.5 * sin(t * 10.0)
			icon_c = icon_c.lerp(Color.WHITE, pulse * 0.6)
			var icon := UiIcons.tex(ICONS[stat])
			if icon:
				draw_texture_rect(icon, Rect2(PAD, y + ROW_H * 0.5 - 12, 24, 24), false, icon_c)
			else:
				_draw_icon(stat, Vector2(PAD + 11, y + ROW_H * 0.5), 11.0, icon_c)
			var bx := PAD + 32
			var by := y + (ROW_H - BAR_H) * 0.5
			draw_style_box(_track_box, Rect2(bx, by, BAR_W, BAR_H))
			if v > 0.0:
				var fill := c if not Needs.is_low(stat) else c.lerp(Color(1, 0.3, 0.25), 0.35 + pulse * 0.4)
				_fill_box.bg_color = fill  # drawn right away, so one box serves every bar
				draw_style_box(_fill_box, Rect2(bx, by, maxf(BAR_W * v / Needs.MAX, 6.0), BAR_H))
			# Low line
			var lx := bx + BAR_W * Needs.config.low / Needs.MAX
			draw_line(Vector2(lx, by), Vector2(lx, by + BAR_H), Color(1, 1, 1, 0.3), 1.5)
			if _frame:
				var r := Rect2(bx, by, BAR_W, BAR_H).grow(FRAME_PAD)
				draw_set_transform(r.position, 0.0, Vector2.ONE * FRAME_SCALE)
				draw_style_box(_frame, Rect2(Vector2.ZERO, r.size / FRAME_SCALE))
				draw_set_transform(Vector2.ZERO)
			var num := str(roundi(v))
			draw_string(font, Vector2(bx + BAR_W + 10, y + ROW_H * 0.5 + 7), num, HORIZONTAL_ALIGNMENT_RIGHT, 44, 19,
				UiKit.TEXT if not Needs.is_low(stat) else UiKit.BAD)
		if _hint != "":
			var hy := PAD + ROW_H * Needs.STATS.size() + 18
			draw_string(font, Vector2(PAD, hy), _hint, HORIZONTAL_ALIGNMENT_LEFT, WIDTH - PAD * 2, 18, UiKit.AMBER)

	## Small drawn icons: a heart, a fork and knife, a drop and a moon.
	func _draw_icon(stat: StringName, c: Vector2, r: float, col: Color) -> void:
		match stat:
			&"health":
				draw_circle(c + Vector2(-r * 0.45, -r * 0.25), r * 0.5, col)
				draw_circle(c + Vector2(r * 0.45, -r * 0.25), r * 0.5, col)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.93, -r * 0.1), c + Vector2(r * 0.93, -r * 0.1), c + Vector2(0, r * 0.95)]), col)
			&"food":
				draw_line(c + Vector2(-r * 0.4, -r), c + Vector2(-r * 0.4, r), col, 2.5)
				for k in 3:
					var x := -r * 0.7 + k * r * 0.3
					draw_line(c + Vector2(x, -r), c + Vector2(x, -r * 0.3), col, 1.5)
				draw_line(c + Vector2(-r * 0.7, -r * 0.3), c + Vector2(-r * 0.1, -r * 0.3), col, 2.0)
				draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.35, -r), c + Vector2(r * 0.75, -r * 0.4), c + Vector2(r * 0.55, 0), c + Vector2(r * 0.35, 0)]), col)
				draw_line(c + Vector2(r * 0.45, 0), c + Vector2(r * 0.45, r), col, 2.5)
			&"water":
				var pts := PackedVector2Array([c + Vector2(0, -r)])
				for k in 13:
					var a := PI * k / 12.0
					pts.append(c + Vector2(cos(a) * r * 0.7, r * 0.3 + sin(a) * r * 0.7))
				pts.reverse()
				draw_colored_polygon(pts, col)
			&"sleep":
				draw_circle(c, r * 0.9, col)
				draw_circle(c + Vector2(r * 0.45, -r * 0.35), r * 0.75, Color(0.04, 0.04, 0.05, 1.0))
