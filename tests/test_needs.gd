extends "res://tests/_base.gd"
## Headless test for the Needs autoload: drain, eating, sleeping, passing out, save.
## Run: godot --headless --path . -s res://tests/test_needs.gd


func _initialize() -> void:
	await process_frame
	var r := root
	var needs = r.get_node("Needs")
	var clock = r.get_node("GameClock")
	var inv = r.get_node("Inventory")
	var econ = r.get_node("Economy")
	var saves = r.get_node("SaveManager")
	var items = r.get_node("ItemDB")
	saves.autosave_slot = -1
	saves.new_game(2)
	var cfg = needs.config

	check(needs.health == cfg.start_health and needs.food == cfg.start_food, "starts at config values")
	for id in [&"water_bottle", &"soda_can", &"coffee", &"chips", &"sandwich", &"hot_food", &"energy_drink", &"bandage"]:
		check(items.has_item(id) and items.get_item(id).is_consumable(), "%s is a consumable" % id)
	check(not items.get_item(&"packaging_bag").is_consumable(), "baggies aren't food")

	# Drain: 6 awake hours.
	var f0: float = needs.food
	var w0: float = needs.water
	clock.advance_minutes(360)
	check(is_equal_approx(needs.food, f0 - 100.0 / cfg.food_hours_to_empty * 6.0), "food drains per game hour")
	check(is_equal_approx(needs.water, w0 - 100.0 / cfg.water_hours_to_empty * 6.0), "water drains per game hour")
	check(is_equal_approx(needs.sleep, 100.0 - 100.0 / cfg.sleep_hours_to_empty * 6.0), "sleep drains while awake")

	# Warnings fire once when a bar goes low.
	var warns := []
	needs.warning.connect(func(stat, level): warns.append([stat, level]))
	needs.set_value(&"water", cfg.low - 1)
	needs.set_value(&"water", cfg.low - 2)
	check(warns.size() == 1 and warns[0] == [&"water", 1], "low warning fires once")
	needs.set_value(&"water", cfg.critical - 1)
	check(warns.size() == 2 and warns[1][1] == 2, "critical warning")
	check(not needs.can_sprint(), "can't sprint when parched")

	# Drinking.
	inv.add_item(&"water_bottle", 2)
	var before: float = needs.water
	var msg: String = needs.use_item(&"water_bottle")
	check(needs.water == before + 35 and inv.count(&"water_bottle") == 1, "drinking water restores water (%s)" % msg)
	check(needs.can_sprint(), "can sprint again")
	needs.set_value(&"water", 100)
	check(needs.use_blocker(&"water_bottle") != "", "won't drink when full")
	check(inv.count(&"water_bottle") == 1, "nothing used when refused")

	# Starving hurts, then you black out (no UI here, so it recovers on the spot).
	needs.set_value(&"food", 0)
	var h0: float = needs.health
	clock.advance_minutes(60)
	check(is_equal_approx(needs.health, h0 - cfg.starving_damage), "starving costs health")
	econ.cash = 1000
	needs.set_value(&"health", 0.1)
	needs.set_value(&"sleep", 50)
	# Anything listening for the wake-up (the autosave) must see the recovered state.
	var woke: Array = []
	var on_wake := func(_m: int) -> void: woke.append(needs.health)
	needs.sleep_finished.connect(on_wake)
	clock.advance_minutes(5)
	await process_frame
	needs.sleep_finished.disconnect(on_wake)
	check(woke.size() == 1 and woke[0] >= cfg.blackout_health, "wake-up is announced once, after the blackout top-ups")
	check(needs.health >= cfg.blackout_health, "blackout restores some health")
	check(econ.cash == 1000 - floori(1000 * cfg.blackout_cash_loss), "blackout costs cash")
	check(not needs.is_passed_out(), "back on your feet")

	# Sleeping at night runs to the wake hour and refills sleep.
	needs.set_value(&"food", 80)
	needs.set_value(&"water", 80)
	clock.minute_of_day = 22 * 60
	needs.set_value(&"sleep", 20)
	check(needs.can_sleep() and needs.is_bedtime(), "can go to bed at 10 PM when tired")
	var day0: int = clock.day
	var slept: int = needs.sleep_now()
	check(slept == 9 * 60 and clock.hour == clock.config.wake_hour and clock.day == day0 + 1, "slept until 7 AM next day")
	check(needs.sleep == 100.0, "fully rested")
	check(not needs.can_sleep(), "not tired after sleeping")
	# Daytime nap only lasts until rested.
	clock.minute_of_day = 12 * 60
	needs.set_value(&"sleep", 50)
	check(needs.planned_sleep_minutes() == 240, "midday nap 50 -> 100 takes 4 hours")

	# Exhaustion collapse.
	clock.minute_of_day = 14 * 60
	needs.set_value(&"sleep", 0.01)
	clock.advance_minutes(1)
	await process_frame
	check(needs.sleep > 50 and not needs.is_passed_out(), "collapse sleeps it off")

	# Save and load.
	needs.set_value(&"health", 61)
	needs.set_value(&"food", 42)
	check(saves.save_game(2), "save")
	saves.new_game(2)
	check(needs.food == cfg.start_food, "new game resets needs")
	check(saves.load_game(2), "load")
	check(is_equal_approx(needs.health, 61) and is_equal_approx(needs.food, 42), "needs restored from save")
	saves.delete_save(2)

	finish()
