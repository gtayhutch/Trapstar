extends SceneTree
## Headless smoke test for the core autoloads.
## Run: godot --headless --path . -s res://tests/test_core_systems.gd

var _failures := 0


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

	print("\n%s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   ", label)
	else:
		_failures += 1
		printerr("  FAIL ", label)
