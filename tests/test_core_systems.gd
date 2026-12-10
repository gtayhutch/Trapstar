extends "res://tests/_base.gd"
## Headless smoke test for the core autoloads.
## Run: godot --headless --path . -s res://tests/test_core_systems.gd


func _initialize() -> void:
	# Autoloads are ready on the first frame.
	await process_frame
	var r := root
	var clock = r.get_node("GameClock")
	var econ = r.get_node("Economy")
	var inv = r.get_node("Inventory")
	var items = r.get_node("ItemDB")
	var saves = r.get_node("SaveManager")
	saves.autosave_slot = -1
	saves.new_game(2)

	# ItemDB
	check(items.has_item(&"herb_seed"), "ItemDB loads herb_seed")
	check(items.all_items().size() >= 4, "ItemDB loads all items")

	# Clock
	check(clock.day == 1 and clock.hour == 7 and clock.minute == 0, "clock starts day 1 7:00")
	check(clock.get_time_string() == "7:00 AM", "time string")
	var hours := [0]
	clock.hour_passed.connect(func(_d, _h): hours[0] += 1)
	clock.advance_minutes(90)
	check(clock.get_time_string() == "8:30 AM", "advance 90 min -> 8:30 AM")
	check(hours[0] == 1, "one hour_passed signal")
	var days := []
	clock.day_ended.connect(func(d): days.append(d))
	clock.sleep_until()  # to 7 AM next day, crosses 4 AM rollover
	check(clock.day == 2 and clock.hour == 7, "sleep rolls to day 2 7:00")
	check(days == [1], "day_ended fired once for day 1")
	clock.advance_minutes(14 * 60)
	check(clock.is_night(), "9 PM is night")

	# Economy
	check(econ.cash == 500, "starting cash 500")
	check(econ.spend_cash(200, "test"), "spend 200")
	check(not econ.spend_cash(1000), "can't overspend")
	check(econ.add_cash(50) == 50 and econ.cash == 350, "add 50 -> 350")
	check(econ.deposit(100) and econ.cash == 250 and econ.bank == 100, "deposit")
	check(not econ.withdraw(500), "can't overdraw bank")

	# Inventory (9 slots, herb_seed max_stack 20)
	check(inv.add_item(&"herb_seed", 45) == 0, "add 45 seeds fits")
	check(inv.count(&"herb_seed") == 45, "count 45")
	check(inv.get_slots()[2].qty == 5, "third stack has 5")
	check(inv.remove_item(&"herb_seed", 10), "remove 10")
	check(inv.count(&"herb_seed") == 35, "count 35")
	check(not inv.remove_item(&"herb_seed", 99), "can't remove more than held")
	check(inv.add_item(&"packaging_bag", 50 * 9) > 0, "overflow returns leftover")
	check(inv.add_item(&"nope", 1) == 1, "unknown item rejected")

	# Save / load round trip
	var snap_cash: int = econ.cash
	var snap_day: int = clock.day
	var snap_min: int = clock.minute_of_day
	var snap_bags: int = inv.count(&"packaging_bag")
	check(saves.save_game(2), "save slot 2")
	check(saves.get_slot_info(2).get("day") == snap_day, "slot info has day")
	saves.new_game(2)
	check(econ.cash == 500 and clock.day == 1 and inv.count(&"herb_seed") == 0, "new_game resets")
	check(saves.load_game(2), "load slot 2")
	check(econ.cash == snap_cash, "cash restored")
	check(clock.day == snap_day and clock.minute_of_day == snap_min, "time restored")
	check(inv.count(&"herb_seed") == 35 and inv.count(&"packaging_bag") == snap_bags, "inventory restored")
	check(typeof(econ.cash) == TYPE_INT, "cash is still int after JSON")
	saves.delete_save(2)
	check(not saves.has_save(2), "delete save")
	check(not saves.load_game(2), "load missing slot fails cleanly")

	# Tests never touch the player's real saves or settings.
	check(saves.SAVE_DIR.begins_with("user://test/"), "test runs save under user://test/")
	check(r.get_node("Settings").PATH.begins_with("user://test/"), "test runs keep settings under user://test/")

	# Scene nodes that register after a load still get their saved part.
	var late := LateNode.new()
	late.value = 7
	saves.register("late", late)
	check(saves.save_game(1), "save with a late node")
	saves.unregister("late")
	late.free()
	check(saves.load_game(1), "load without the node")
	var again := LateNode.new()
	saves.register("late", again)
	check(again.value == 7, "a node registering after the load gets its data")
	saves.unregister("late")
	again.free()

	# Autosave: only in a game, to the slot being played, holding the new day.
	saves.autosave_slot = 0
	saves.new_game(1)
	var level := Node.new()
	level.add_to_group(&"game_level")
	r.add_child(level)
	var before: int = clock.day
	clock.advance_minutes(posmod(clock.config.day_rollover_hour * 60 - clock.minute_of_day, 1440))
	var info: Dictionary = saves.get_slot_info(1)
	check(saves.current_slot == 1, "autosave keeps the slot being played")
	check(int(info.get("day", 0)) == before + 1, "autosave holds the new day (%s)" % info.get("day"))
	check(not saves.has_save(0), "autosave didn't touch slot 0")
	level.free()
	saves.autosave_slot = -1
	saves.delete_save(1)

	# Phone time only goes forward, also across midnight.
	var phone = r.get_node("Phone")
	clock.advance_minutes(posmod(23 * 60 + 50 - clock.minute_of_day, 1440))
	var t0: int = phone.now()
	clock.advance_minutes(20)  # 12:10 AM, same game day until 4 AM
	var t1: int = phone.now()
	clock.advance_minutes(5 * 60)  # 5:10 AM, next game day
	var t2: int = phone.now()
	check(t1 == t0 + 20 and t2 == t1 + 300, "phone time is steady across midnight and 4 AM (%d %d %d)" % [t0, t1, t2])
	check(phone.stamp(t2).ends_with("5:10 AM"), "stamp shows the clock time (%s)" % phone.stamp(t2))
	# Every minute tick sees phone time move forward, including the 4 AM one.
	var stamps: Array = []
	var on_min := func(_d: int, _h: int, _m: int) -> void: stamps.append(phone.now())
	clock.advance_minutes(posmod(clock.config.day_rollover_hour * 60 - 2 - clock.minute_of_day, 1440))
	clock.minute_passed.connect(on_min)
	clock.advance_minutes(4)
	clock.minute_passed.disconnect(on_min)
	var steady := stamps.size() == 4
	for i in range(1, stamps.size()):
		steady = steady and stamps[i] == stamps[i - 1] + 1
	check(steady, "phone time steps by one minute through the 4 AM rollover %s" % [stamps])

	# Bad save data is cleaned up instead of crashing or making ghost slots.
	inv.load_save_data({"slots": ["junk", ["packaged_herb", 0], ["packaged_herb", -3], ["packaged_herb", 99999], {"a": 1}]})
	check(inv.slots[0].is_empty() and inv.slots[1].is_empty() and inv.slots[2].is_empty() and inv.slots[4].is_empty(), "bad slots dropped")
	check(not inv.slots[3].is_empty() and inv.slots[3].qty < 99999 and inv.slots[3].qty >= 1, "oversized stack clamped")
	inv.load_save_data({"slots": "nope"})
	check(inv.slots[0].is_empty(), "non-array slots load as empty")
	econ.load_save_data({"cash": -50, "bank": -1})
	check(econ.cash == 0 and econ.bank == 0, "money can't load negative")
	check(not econ.can_afford(-5), "negative amounts aren't affordable")

	finish()


class LateNode:
	extends Node
	var value := 0
	func get_save_data() -> Dictionary:
		return {"value": value}
	func load_save_data(data: Dictionary) -> void:
		value = int(data.get("value", 0))
