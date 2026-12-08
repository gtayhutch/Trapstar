class_name SaveSlotList
extends VBoxContainer
## Lists every save slot with its day, time, cash and save date, plus Delete.
## Used by the main menu and the pause menu.

signal slot_chosen(slot: int, info: Dictionary)
signal slot_deleted(slot: int)
## Emitted when Delete is pressed. Listener confirms, then calls delete_slot().
signal delete_requested(slot: int)

## When true, empty slots can be chosen (New Game). When false, they're disabled (Load).
@export var allow_empty: bool = false
## Slot to mark as "current" (for example, the slot being played). -1 for none.
@export var current_slot: int = -1


func _ready() -> void:
	add_theme_constant_override("separation", 10)


func refresh() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	for slot in SaveManager.SLOT_COUNT:
		var info := SaveManager.get_slot_info(slot)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var main := Button.new()
		main.custom_minimum_size = Vector2(0, 80)
		main.add_theme_font_size_override("font_size", 22)
		main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		main.alignment = HORIZONTAL_ALIGNMENT_LEFT
		main.text = slot_text(slot, info)
		main.disabled = info.is_empty() and not allow_empty
		main.pressed.connect(func(): slot_chosen.emit(slot, info))
		row.add_child(main)
		if not info.is_empty():
			var del := Button.new()
			del.text = "Delete"
			del.custom_minimum_size = Vector2(110, 80)
			del.add_theme_font_size_override("font_size", 20)
			del.disabled = slot == current_slot
			del.pressed.connect(func(): delete_requested.emit(slot))
			row.add_child(del)
		add_child(row)


func delete_slot(slot: int) -> void:
	SaveManager.delete_save(slot)
	refresh()
	slot_deleted.emit(slot)


func focus_first() -> void:
	for row in get_children():
		var b := row.get_child(0) as Button
		if b and not b.disabled:
			b.grab_focus()
			return


## Button for a slot, or null. Handy for tests.
func get_slot_button(slot: int) -> Button:
	if slot < 0 or slot >= get_child_count():
		return null
	return get_child(slot).get_child(0) as Button


func slot_text(slot: int, info: Dictionary) -> String:
	var tag := "  (current)" if slot == current_slot else ""
	if info.is_empty():
		return "Slot %d    Empty%s" % [slot + 1, tag]
	var who: String = info.get("name", "")
	return "Slot %d    %sDay %d, %s    $%s%s\n%s" % [
		slot + 1,
		(who + "    ") if who != "" else "",
		int(info.get("day", 1)),
		info.get("time", ""),
		format_money(int(info.get("cash", 0))),
		tag,
		format_saved_at(info.get("saved_at", "")),
	]


## Most recently saved slot, or -1 if there are no saves.
static func latest_slot() -> int:
	var best := -1
	var best_time := ""
	for slot in SaveManager.SLOT_COUNT:
		var info := SaveManager.get_slot_info(slot)
		if info.is_empty():
			continue
		var t: String = info.get("saved_at", "")
		if best == -1 or t > best_time:
			best = slot
			best_time = t
	return best


static func format_money(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## "2026-12-07T10:25:00" -> "Saved 2026-12-07 10:25"
static func format_saved_at(stamp: String) -> String:
	if stamp.is_empty():
		return ""
	return "Saved " + stamp.replace("T", " ").left(16)
