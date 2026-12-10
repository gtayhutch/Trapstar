extends "res://tests/_base.gd"
## Headless test for the pockets screen, hotbar, phone apps and texted deals.
## Run: godot --headless --path . -s res://tests/test_game_ui.gd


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
	check(phone.contacts.has("dre") and phone.contacts.dre.kind == "supplier" and phone.total_unread() >= 1, "starts with Dre's welcome text")
	var id: int = phone.request_deal("tone", &"packaged_herb", 2, 90)
	check(id > 0 and phone.get_deal(id).status == "offered", "deal offered")
	check(phone.unread.get("tone", 0) == 1, "request is unread")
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

	# --- Deal in the world: spawner sends Tone, selling completes it ---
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
	check(c != null and c.deal_id == id and c.contact_name == "Tone", "spawner sends the deal customer")
	check(c.wanted_qty == 2 and c.offer == 90, "customer wants what was texted")
	check(phone.get_deal(id).get("sent", false), "deal marked as sent")
	c.state = 1  # WAITING
	inv.add_item(&"packaged_herb", 2)
	var cash0: int = econ.cash
	var rel0: int = phone.contacts.tone.relationship
	# The look-at ray can see customers (they're on the NPC physics layer).
	var looker = level.get_node("Player")
	check((looker.ray.collision_mask & c.find_children("*", "StaticBody3D", true, false)[0].collision_layer) != 0, "interact ray sees customers")
	c.interact(level.get_node("Player"))
	check(econ.cash == cash0 + 90, "paid for the deal")
	check(phone.get_deal(id).status == "done", "deal done")
	check(phone.contacts.tone.relationship > rel0 and phone.contacts.tone.deals_done == 1, "relationship and count go up")

	# --- Save and load ---
	saves.save_game(3)
	phone.reset_to_defaults()
	check(phone.get_deal(id).is_empty(), "reset clears deals")
	saves.load_game(3)
	check(phone.get_deal(id).status == "done" and phone.contacts.tone.deals_done == 1, "deals and contacts load")
	saves.delete_save(3)
	check(phone.threads.tone.size() >= 3, "threads load")

	# Loading or resetting doesn't pop a banner for the welcome text.
	var banners := [0]
	var on_msg := func(_id: String, _t: String) -> void: banners[0] += 1
	phone.message_received.connect(on_msg)
	phone.reset_to_defaults()
	saves.load_game(3)
	check(banners[0] == 0, "reset and load stay quiet")
	phone.message_received.disconnect(on_msg)

	# Old saves had Unc as the plug and Dre as a customer.
	phone.load_save_data({"contacts": {
			"unc": {"name": "Unc", "kind": "supplier", "color": "e0a040", "relationship": 80, "deals_done": 0},
			"dre": {"name": "Dre", "kind": "customer", "color": "5a8fd8", "relationship": 60, "deals_done": 4}},
		"threads": {"unc": [{"me": false, "text": "hi", "at": 0, "deal": 0}], "dre": []},
		"deals": [{"id": 1, "contact": "dre", "item": "packaged_herb", "qty": 1, "price": 40, "status": "done", "expires": 0}]})
	check(not phone.contacts.has("unc") and phone.contacts.dre.kind == "supplier"
		and phone.contacts.dre.relationship == 80 and phone.contacts.tone.deals_done == 4
		and phone.get_deal(1).contact == "tone" and phone.threads.dre.size() == 1, "old cast moves to Dre and Tone")

	# Finished deals are capped.
	for i in phone.MAX_CLOSED_DEALS + 10:
		var did: int = phone.request_deal("keisha", &"packaged_herb", 1, 45)
		phone.decline_deal(did)
	check(phone.deals.size() <= phone.MAX_CLOSED_DEALS + phone.MAX_OPEN_DEALS, "deal history is capped")
	saves.load_game(3)

	# --- Screens ---
	await process_frame
	check(ui.is_gameplay(), "GameUI on in a gameplay scene")
	var player = level.get_node("Player")
	ui.open("inventory")
	check(ui.inventory.visible and player.input_locked, "pockets open and lock the player")
	ui.toggle("phone")
	check(ui.open_screen == "phone" and not ui.inventory.visible, "phone replaces pockets")
	for app in ["messages", "contacts", "deals", "bank", "map", "transit", "weather", "settings"]:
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

	# Hotbar follows the selected slot and shows the item's name.
	var hotbar = null
	for n in ui.find_children("*", "Control", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("hotbar.gd"):
			hotbar = n
	check(hotbar != null, "hotbar exists")
	if hotbar:
		inv.selected = 4
		await process_frame
		var picked := []
		for sl in hotbar._slots:
			if sl.selected:
				picked.append(sl.index)
		check(picked == [4], "hotbar highlights the slot in hand (%s)" % [picked])
		check(hotbar._name.text != "" and hotbar._name.modulate.a > 0.5, "hotbar shows the item name")

	# Shop menu: opens on interact, locks the player, closes when the player passes out.
	var shop = level.get_node("Store/Shop")
	shop.interact(player)
	await process_frame
	check(shop._menu != null and shop._menu.visible and player.input_locked, "shop menu opens and locks the player")
	root.get_node("Needs").passed_out.emit(&"exhaustion")
	await process_frame
	var needs_hud = root.get_node("GameUI").needs
	check(not shop._menu.visible, "passing out closes the shop menu")
	check(player.input_locked == needs_hud.is_busy(), "the blackout, not the closed shop, holds the controls")
	var t0 := Time.get_ticks_msec()
	while needs_hud.is_busy() and Time.get_ticks_msec() - t0 < 10000:
		await process_frame
	check(not player.input_locked, "controls come back after waking up")
	inv.clear()
	inv.add_item(&"dried_herb", 1)
	while inv.space_for(&"dried_herb") > 0:
		inv.add_item(&"dried_herb", inv.space_for(&"dried_herb"))
	var full_cash: int = econ.cash
	check(shop.buy(&"dried_herb", 3) == "Your pockets are full." and econ.cash == full_cash, "full pockets: no charge")
	inv.clear()

	# Sfx: a missing sound is skipped, not an error.
	var sfx_script: Script = load("res://scripts/audio/sfx.gd")
	sfx_script.play_ui(player, "does_not_exist.ogg")
	sfx_script.play_at(player, "does_not_exist.ogg")
	check(true, "missing sounds don't crash")

	# Bank buttons.
	var bank0: int = econ.bank
	econ.deposit(20)
	check(econ.bank == bank0 + 20 and phone.money_log[0].reason == "deposit", "deposit logged")

	level.queue_free()
	await process_frame
	finish()
