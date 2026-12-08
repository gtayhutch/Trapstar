extends SceneTree
## Headless test for the pockets screen, hotbar, phone apps and texted deals.
## Run: godot --headless --path . -s res://tests/test_game_ui.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var saves = root.get_node("SaveManager")
	var inv = root.get_node("Inventory")
	var phone = root.get_node("Phone")
	var econ = root.get_node("Economy")
	var profile = root.get_node("PlayerProfile")
	var ui = root.get_node("GameUI")
	saves.autosave_slot = -1
	saves.new_game(3)
	profile.tutorial_done = true

	# --- Inventory helpers ---
	inv.clear()
	inv.add_item(&"dried_herb", 5)
	inv.add_item(&"packaging_bag", 3)
	check(inv.slots[0].id == &"dried_herb" and inv.slots[1].id == &"packaging_bag", "items fill first slots")
	inv.move_slot(0, 4)
	check(inv.slots[0].is_empty() and inv.slots[4].id == &"dried_herb", "move to empty slot")
	inv.move_slot(1, 4)
	check(inv.slots[4].id == &"packaging_bag" and inv.slots[1].id == &"dried_herb", "move onto other item swaps")
	var new_i: int = inv.split_slot(1)
	check(new_i == 0 and inv.slots[0].qty == 2 and inv.slots[1].qty == 3, "split puts half in first empty slot")
	inv.move_slot(0, 1)
	check(inv.slots[1].qty == 5 and inv.slots[0].is_empty(), "same item merges")
	check(inv.total_value() == 5 * 15 + 3 * 1, "street value")
	inv.selected = 4
	check(inv.selected_slot().id == &"packaging_bag", "selected slot")
	inv.selected = 9
	check(inv.selected == 0, "selection wraps")

	# --- Phone data ---
	check(phone.contacts.has("unc") and phone.total_unread() >= 1, "starts with Unc's welcome text")
	var id: int = phone.request_deal("dre", &"packaged_herb", 2, 90)
	check(id > 0 and phone.get_deal(id).status == "offered", "deal offered")
	check(phone.unread.get("dre", 0) == 1, "request is unread")
	check(phone.offered_count() == 1, "offered count")
	check(phone.accept_deal(id, "the corner"), "accept deal")
	check(phone.next_pickup().id == id, "accepted deal waits for pickup")

	# A declined deal and an expired one.
	var id2: int = phone.request_deal("keisha", &"packaged_herb", 1, 45)
	phone.decline_deal(id2)
	check(phone.get_deal(id2).status == "declined", "decline")
	var id3: int = phone.request_deal("manny", &"packaged_herb", 1, 45)
	var rel_before: int = phone.contacts.manny.relationship
	root.get_node("GameClock").advance_minutes(phone.OFFER_MINUTES + 1)
	check(phone.get_deal(id3).status == "expired", "unanswered offer expires")
	check(phone.contacts.manny.relationship < rel_before, "expiry hurts relationship")

	# --- Deal in the world: spawner sends Dre, selling completes it ---
	var level: Node = load("res://scenes/slice/slice.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	await process_frame
	await process_frame
	var spawner = level.get_node("Customers")
	if spawner.current:
		spawner.current.queue_free()
		spawner.current = null
	spawner.spawn_customer()
	var c = spawner.current
	check(c != null and c.deal_id == id and c.contact_name == "Dre", "spawner sends the deal customer")
	check(c.wanted_qty == 2 and c.offer == 90, "customer wants what was texted")
	check(phone.get_deal(id).get("sent", false), "deal marked as sent")
	c.state = 1  # WAITING
	inv.add_item(&"packaged_herb", 2)
	var cash0: int = econ.cash
	var rel0: int = phone.contacts.dre.relationship
	c.interact(level.get_node("Player"))
	check(econ.cash == cash0 + 90, "paid for the deal")
	check(phone.get_deal(id).status == "done", "deal done")
	check(phone.contacts.dre.relationship > rel0 and phone.contacts.dre.deals_done == 1, "relationship and count go up")

	# --- Save and load ---
	saves.save_game(3)
	phone.reset_to_defaults()
	check(phone.get_deal(id).is_empty(), "reset clears deals")
	saves.load_game(3)
	check(phone.get_deal(id).status == "done" and phone.contacts.dre.deals_done == 1, "deals and contacts load")
	check(phone.threads.dre.size() >= 3, "threads load")

	# --- Screens ---
	await process_frame
	check(ui.is_gameplay(), "GameUI on in a gameplay scene")
	var player = level.get_node("Player")
	ui.open("inventory")
	check(ui.inventory.visible and player.input_locked, "pockets open and lock the player")
	ui.toggle("phone")
	check(ui.open_screen == "phone" and not ui.inventory.visible, "phone replaces pockets")
	for app in ["messages", "contacts", "deals", "bank", "map", "settings"]:
		ui.phone.open_app(app)
		await process_frame
		check(ui.phone.current_app == app, "opens %s" % app)
	ui.phone.open_app("messages", "dre")
	await process_frame
	check(phone.unread.get("dre", 0) == 0, "reading a thread clears unread")
	ui.phone.back()
	check(ui.phone.current_app == "settings", "back goes to the previous app")
	ui.phone.go_home()
	check(ui.phone.current_app == "", "home")
	ui.close()
	await process_frame
	check(ui.open_screen == "" and not player.input_locked, "closing frees the player")

	# Bank buttons.
	var bank0: int = econ.bank
	econ.deposit(20)
	check(econ.bank == bank0 + 20 and phone.money_log[0].reason == "deposit", "deposit logged")

	level.queue_free()
	await process_frame
	print("game ui tests: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures else 0)


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   " + what)
	else:
		_failures += 1
		print("  FAIL " + what)
