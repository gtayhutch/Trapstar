extends Node
## Autoload "Inventory". The player's slot-based inventory.
## Item types come from ItemDB. Stacks are capped by ItemData.max_stack.
## Tunables live in res://data/config/inventory_config.tres.

signal inventory_changed
signal item_added(id: StringName, qty: int)
signal item_removed(id: StringName, qty: int)
signal selected_changed(index: int)

const CONFIG_PATH := "res://data/config/inventory_config.tres"

var config: InventoryConfig
## Each slot is {} when empty, or { "id": StringName, "qty": int }.
var slots: Array[Dictionary] = []
## Hotbar slot the player has in hand (keys 1-9 or the mouse wheel).
var selected: int = 0:
	set(value):
		var n := maxi(slots.size(), 1)
		value = posmod(value, n)
		if value != selected:
			selected = value
			selected_changed.emit(selected)


func _ready() -> void:
	config = load(CONFIG_PATH) as InventoryConfig
	if config == null:
		push_warning("Inventory: %s missing, using defaults" % CONFIG_PATH)
		config = InventoryConfig.new()
	reset_to_defaults()
	SaveManager.register("inventory", self)


## Adds up to qty of an item. Fills existing stacks first, then empty slots.
## Returns how many did NOT fit (0 means everything was added).
func add_item(id: StringName, qty: int = 1) -> int:
	var item := ItemDB.get_item(id)
	if item == null:
		push_error("Inventory: unknown item '%s'" % id)
		return qty
	if qty <= 0:
		return 0
	var left := qty
	for slot in slots:
		if left == 0:
			break
		if not slot.is_empty() and slot.id == id and slot.qty < item.max_stack:
			var n := mini(left, item.max_stack - slot.qty)
			slot.qty += n
			left -= n
	for slot in slots:
		if left == 0:
			break
		if slot.is_empty():
			var n := mini(left, item.max_stack)
			slot.id = id
			slot.qty = n
			left -= n
	var added := qty - left
	if added > 0:
		item_added.emit(id, added)
		inventory_changed.emit()
	return left


## How many of an item would fit right now.
func space_for(id: StringName) -> int:
	var item := ItemDB.get_item(id)
	if item == null:
		return 0
	var room := 0
	for slot in slots:
		if slot.is_empty():
			room += item.max_stack
		elif slot.id == id:
			room += item.max_stack - slot.qty
	return room


## Removes qty of an item only if there is enough. Returns false otherwise.
func remove_item(id: StringName, qty: int = 1) -> bool:
	if qty <= 0:
		return true
	if count(id) < qty:
		return false
	var left := qty
	# Take from the last stacks first so the first slots stay full.
	for i in range(slots.size() - 1, -1, -1):
		var slot := slots[i]
		if left == 0:
			break
		if not slot.is_empty() and slot.id == id:
			var n := mini(left, slot.qty)
			slot.qty -= n
			left -= n
			if slot.qty == 0:
				slot.clear()
	item_removed.emit(id, qty)
	inventory_changed.emit()
	return true


func count(id: StringName) -> int:
	var total := 0
	for slot in slots:
		if not slot.is_empty() and slot.id == id:
			total += slot.qty
	return total


func has(id: StringName, qty: int = 1) -> bool:
	return count(id) >= qty


func get_slots() -> Array[Dictionary]:
	return slots


func is_full() -> bool:
	for slot in slots:
		if slot.is_empty():
			return false
	return true


## The stack in the selected hotbar slot, or {} when that slot is empty.
func selected_slot() -> Dictionary:
	if selected < 0 or selected >= slots.size():
		return {}
	return slots[selected]


## Drag and drop: moves the stack in `from` onto `to`. Same item merges up to
## max_stack (any leftover stays in `from`), a different item swaps places.
func move_slot(from: int, to: int) -> void:
	if from == to or from < 0 or to < 0 or from >= slots.size() or to >= slots.size():
		return
	var a := slots[from]
	var b := slots[to]
	if a.is_empty():
		return
	if not b.is_empty() and b.id == a.id:
		var item := ItemDB.get_item(a.id)
		var cap := item.max_stack if item else 999
		var n := mini(a.qty, cap - b.qty)
		if n <= 0:
			slots[from] = b
			slots[to] = a
		else:
			b.qty += n
			a.qty -= n
			if a.qty == 0:
				a.clear()
	else:
		slots[from] = b
		slots[to] = a
	inventory_changed.emit()


## Moves half of a stack (rounded down) into the first empty slot.
## Returns the new slot index, or -1 if the stack can't be split.
func split_slot(index: int) -> int:
	if index < 0 or index >= slots.size():
		return -1
	var s := slots[index]
	if s.is_empty() or s.qty < 2:
		return -1
	for i in slots.size():
		if slots[i].is_empty():
			var half: int = s.qty / 2
			s.qty -= half
			slots[i] = {"id": s.id, "qty": half}
			inventory_changed.emit()
			return i
	return -1


## Throws away a whole stack. Returns how many were dropped.
func drop_slot(index: int) -> int:
	if index < 0 or index >= slots.size() or slots[index].is_empty():
		return 0
	var id: StringName = slots[index].id
	var qty: int = slots[index].qty
	slots[index] = {}
	item_removed.emit(id, qty)
	inventory_changed.emit()
	return qty


## Rough street value of everything carried, from ItemData.base_price.
func total_value() -> int:
	var total := 0
	for slot in slots:
		if not slot.is_empty():
			var item := ItemDB.get_item(slot.id)
			if item:
				total += item.base_price * slot.qty
	return total


func clear() -> void:
	for slot in slots:
		slot.clear()
	inventory_changed.emit()


# --- Save ---

func reset_to_defaults() -> void:
	slots.clear()
	for i in config.slot_count:
		slots.append({})
	for id in config.starting_items:
		add_item(StringName(id), int(config.starting_items[id]))
	selected = 0
	inventory_changed.emit()


func get_save_data() -> Dictionary:
	var out := []
	for slot in slots:
		out.append([] if slot.is_empty() else [String(slot.id), slot.qty])
	return {"slots": out, "selected": selected}


func load_save_data(data: Dictionary) -> void:
	slots.clear()
	for i in config.slot_count:
		slots.append({})
	var saved: Array = data.get("slots") if data.get("slots") is Array else []
	for i in mini(saved.size(), slots.size()):
		if not saved[i] is Array or (saved[i] as Array).size() != 2:
			continue
		var entry: Array = saved[i]
		var id := StringName(str(entry[0]))
		if not ItemDB.has_item(id):
			push_warning("Inventory: dropping unknown item '%s' from save" % id)
			continue
		var qty := int(entry[1]) if (entry[1] is int or entry[1] is float) else 0
		if qty <= 0:
			continue
		slots[i] = {"id": id, "qty": mini(qty, ItemDB.get_item(id).max_stack)}
	selected = int(data.get("selected", 0))
	inventory_changed.emit()
