extends SceneTree
## Headless test for the playable slice: buy at the store, bag at the packing
## table, sell to a customer on the corner.
## Run: godot --headless --path . -s res://tests/test_slice.gd

var _failures := 0

# Enum values from CraftingStation.State and Customer.State. Kept as ints so this
# script compiles before the autoloads the slice classes depend on exist.
const IDLE := 0
const WORKING := 1
const READY := 2
const WAITING := 1
const LEAVING := 2


func _initialize() -> void:
	await process_frame
	var saves = root.get_node("SaveManager")
	var econ = root.get_node("Economy")
	var inv = root.get_node("Inventory")
	saves.autosave_slot = -1
	saves.new_game(3)

	var level: Node = load("res://scenes/slice/slice.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	await process_frame
	await process_frame

	var shop = level.get_node("Store/Shop")
	var station = level.get_node("Hideout/PackingTable")
	var spawner = level.get_node("Customers")
	var player = level.get_node("Player")
	check(level.get_node("HUD") != null, "HUD present")

	# Buy
	var cash0: int = econ.cash
	shop.buy(&"dried_herb", 2)
	shop.buy(&"packaging_bag", 2)
	check(inv.count(&"dried_herb") == 2 and inv.count(&"packaging_bag") == 2, "bought 2 herb and 2 bags")
	check(econ.cash == cash0 - 2 * 15 - 2 * 1, "paid store prices")
	var poor_cash: int = econ.cash
	econ.spend_cash(poor_cash)
	shop.buy(&"dried_herb", 1)
	check(inv.count(&"dried_herb") == 2, "can't buy without cash")
	econ.add_cash(poor_cash)

	# Craft
	check(station.recipe.can_craft(), "recipe craftable")
	station.interact(player)
	check(station.state == WORKING, "station working")
	check(inv.count(&"dried_herb") == 1 and inv.count(&"packaging_bag") == 1, "inputs consumed")
	station.interact(player)  # interacting while working does nothing
	check(inv.count(&"dried_herb") == 1, "no double consume while working")
	station._process(station.recipe.craft_seconds + 0.1)
	check(station.state == READY, "station ready")
	check(station.ready_qty == station.recipe.output_qty, "batch waits on the station")
	station.interact(player)
	check(inv.count(&"packaged_herb") == 1 and station.state == IDLE, "collected product")

	# Sell
	spawner._timer.stop()
	spawner.spawn_customer()
	var c = spawner.current
	check(c != null, "customer spawned")
	c._tween.kill()
	c.global_position = spawner.meet_point.global_position
	c._arrived(WAITING)
	c.wanted_qty = 2
	var before: int = econ.cash
	c.interact(player)
	check(econ.cash == before and inv.count(&"packaged_herb") == 1, "no sale without enough product")
	c.wanted_qty = 1
	c.interact(player)
	check(econ.cash == before + c.offer and c.offer > 0, "paid offer")
	check(inv.count(&"packaged_herb") == 0, "product handed over")
	check(c.state == LEAVING, "customer leaves")

	# Prompt from look ray
	check(InteractionTarget.resolve(shop.get_node("Counter")) == shop, "counter resolves to shop")

	level.queue_free()
	await process_frame
	print("slice tests: %s" % ("PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(1 if _failures > 0 else 0)


func check(cond: bool, label: String) -> void:
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)
	else:
		print("ok: ", label)
