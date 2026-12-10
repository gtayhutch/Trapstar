extends Node
## Autoload "Phone". The data behind the in-game smartphone: contacts, text
## threads, deals (customer orders sent by text) and a short money log.
## The screens live in res://ui/phone/. Saved under the "phone" key.
##
## Deal flow: a contact texts a request (status "offered"). The player accepts
## or declines in Messages. An accepted deal waits for pickup; the
## CustomerSpawner in the current scene sends that contact to the meet spot,
## and selling to them completes it. Unanswered offers and missed pickups expire.

signal message_received(contact_id: String, text: String)
signal thread_changed(contact_id: String)
signal deals_changed
signal contacts_changed
signal money_logged

const OFFER_MINUTES := 60
## Game minutes (1 real second each) to get to the meet: enough to walk there from
## anywhere in the neighborhood; the buyer only heads out once you're close.
const PICKUP_MINUTES := 240
const MAX_OPEN_DEALS := 3
const MAX_THREAD := 60
const MAX_MONEY_LOG := 30
## Requests only come in between these hours (24h clock).
const REQUEST_HOURS := Vector2i(9, 23)
## Average game minutes between requests while there is room for one.
const REQUEST_EVERY_MINUTES := 50.0

const WALLPAPERS: Array[Array] = [
	[Color(0.11, 0.09, 0.07), Color(0.42, 0.25, 0.08)],
	[Color(0.05, 0.07, 0.12), Color(0.12, 0.25, 0.42)],
	[Color(0.06, 0.1, 0.07), Color(0.14, 0.36, 0.2)],
	[Color(0.1, 0.05, 0.1), Color(0.42, 0.12, 0.3)],
]

## Your plug: the contact who sells you product and walks you through the tutorial.
const SUPPLIER_ID := "dre"
## Finished deals kept for history; older ones are dropped.
const MAX_CLOSED_DEALS := 40

## Starting contacts for a new game. "kind" is customer or supplier.
const STARTING_CONTACTS: Array[Dictionary] = [
	{"id": "dre", "name": "Dre", "kind": "supplier", "color": "e0a040"},
	{"id": "tone", "name": "Tone", "kind": "customer", "color": "5a8fd8"},
	{"id": "keisha", "name": "Keisha", "kind": "customer", "color": "d86a8f"},
	{"id": "manny", "name": "Manny", "kind": "customer", "color": "6fbf6a"},
	{"id": "renee", "name": "Renee", "kind": "customer", "color": "b18ae0"},
]

const ASK_LINES: Array[String] = [
	"u around? need %s. got %s",
	"can u do %s? i got %s cash",
	"yo need %s today. %s work?",
	"looking for %s. paying %s",
]
const THANKS_LINES: Array[String] = ["appreciate u", "good looking out", "smooth as always", "bet, thanks"]
const MISSED_LINES: Array[String] = ["waited forever. forget it", "u flaked. not cool", "nvm then"]
const NEVERMIND_LINES: Array[String] = ["nvm found someone else", "forget it", "guess not"]

## id -> { name, kind, color (hex), relationship 0-100, deals_done, prefers }
var contacts: Dictionary = {}
## contact id -> Array of { me: bool, text, at (absolute minute), deal (id or 0) }
var threads: Dictionary = {}
## contact id -> unread count
var unread: Dictionary = {}
## Array of { id, contact, item, qty, price, status, expires, place }
## status: offered, accepted, done, declined, expired
var deals: Array[Dictionary] = []
## Newest first: { at, delta, account ("cash"/"bank"), reason }
var money_log: Array[Dictionary] = []
var wallpaper := 0
var banners := true

var _next_deal_id := 1
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	reset_to_defaults()
	SaveManager.register("phone", self)
	GameClock.minute_passed.connect(_on_minute)
	Economy.cash_changed.connect(_log_money.bind("cash"))
	Economy.bank_changed.connect(_log_money.bind("bank"))
	PlayerProfile.tutorial_changed.connect(_on_tutorial_changed)


# --- Time ---

## Game minutes since day 1 began. Counted from the day rollover (4 AM), not
## midnight, so it only ever goes up: the day number changes at 4 AM, and a
## midnight-based count would jump back 24 hours at 12:00 AM every night.
static func now() -> int:
	return (GameClock.day - 1) * GameClock.MINUTES_PER_DAY + _since_rollover(GameClock.minute_of_day)


static func _rollover_minute() -> int:
	return GameClock.config.day_rollover_hour * 60 if GameClock.config else 0


static func _since_rollover(minute_of_day: int) -> int:
	return posmod(minute_of_day - _rollover_minute(), GameClock.MINUTES_PER_DAY)


## Game day a now() value falls on.
static func day_of(at: int) -> int:
	return at / GameClock.MINUTES_PER_DAY + 1


## "3:05 PM", plus "Yesterday" or "Day 4" when not today.
static func stamp(at: int) -> String:
	var day := day_of(at)
	var m := (at % GameClock.MINUTES_PER_DAY + _rollover_minute()) % GameClock.MINUTES_PER_DAY
	var h := m / 60
	var t := "%d:%02d %s" % [(h + 11) % 12 + 1, m % 60, "AM" if h < 12 else "PM"]
	if day == GameClock.day:
		return t
	if day == GameClock.day - 1:
		return "Yesterday " + t
	return "Day %d %s" % [day, t]


## "45m" or "2h 10m".
static func duration(minutes: int) -> String:
	minutes = maxi(minutes, 0)
	if minutes < 60:
		return "%dm" % minutes
	return "%dh %02dm" % [minutes / 60, minutes % 60]


# --- Contacts and messages ---

func contact_name(id: String) -> String:
	return contacts.get(id, {}).get("name", id.capitalize())


func contact_color(id: String) -> Color:
	return Color.html(contacts.get(id, {}).get("color", "888888"))


func add_contact(id: String, display_name: String, kind := "customer", color := "888888") -> void:
	if contacts.has(id):
		return
	contacts[id] = {"name": display_name, "kind": kind, "color": color,
		"relationship": 50, "deals_done": 0, "prefers": ""}
	threads[id] = []
	contacts_changed.emit()


## Contact ids, most recent conversation first.
func thread_order() -> Array:
	var ids := contacts.keys()
	ids.sort_custom(func(a, b) -> bool: return _last_at(a) > _last_at(b))
	return ids


func last_message(id: String) -> Dictionary:
	var t: Array = threads.get(id, [])
	return t[-1] if not t.is_empty() else {}


func total_unread() -> int:
	var n := 0
	for id in unread:
		n += int(unread[id])
	return n


func mark_read(id: String) -> void:
	if int(unread.get(id, 0)) > 0:
		unread[id] = 0
		thread_changed.emit(id)


## A text from a contact to the player. notify false skips the banner.
func receive(id: String, text: String, deal_id := 0, notify := true) -> void:
	_append(id, false, text, deal_id)
	unread[id] = int(unread.get(id, 0)) + 1
	thread_changed.emit(id)
	if notify:
		message_received.emit(id, text)


## A text the player sends.
func send(id: String, text: String) -> void:
	_append(id, true, text, 0)
	thread_changed.emit(id)


func _append(id: String, me: bool, text: String, deal_id: int) -> void:
	if not threads.has(id):
		threads[id] = []
	var t: Array = threads[id]
	t.append({"me": me, "text": text, "at": now(), "deal": deal_id})
	while t.size() > MAX_THREAD:
		t.pop_front()


func _last_at(id: String) -> int:
	var m := last_message(id)
	return int(m.get("at", -1))


# --- Deals ---

func get_deal(id: int) -> Dictionary:
	for d in deals:
		if int(d.id) == id:
			return d
	return {}


func open_deals() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in deals:
		if d.status in ["offered", "accepted"]:
			out.append(d)
	return out


func offered_count() -> int:
	var n := 0
	for d in deals:
		if d.status == "offered":
			n += 1
	return n


## A contact texts asking for product. Returns the new deal id (0 if none fit).
func request_deal(contact_id := "", item_id := &"", qty := 0, price := 0) -> int:
	var products := _product_ids()
	if products.is_empty():
		return 0
	if contact_id == "":
		var free := []
		for id in contacts:
			if contacts[id].kind == "customer" and not _has_open_deal(id):
				free.append(id)
		if free.is_empty():
			return 0
		contact_id = free[_rng.randi_range(0, free.size() - 1)]
	var c: Dictionary = contacts.get(contact_id, {})
	if item_id == &"":
		var pref := StringName(c.get("prefers", ""))
		item_id = pref if pref in products else products[_rng.randi_range(0, products.size() - 1)]
	if qty <= 0:
		qty = _rng.randi_range(1, 1 + int(c.get("relationship", 50)) / 34)
	if price <= 0:
		var item := ItemDB.get_item(item_id)
		var base := item.base_price if item else 20
		price = maxi(5, roundi(base * qty * _rng.randf_range(0.95, 1.3) / 5.0) * 5)
	var d := {"id": _next_deal_id, "contact": contact_id, "item": String(item_id), "qty": qty,
		"price": price, "status": "offered", "expires": now() + OFFER_MINUTES, "place": ""}
	_next_deal_id += 1
	deals.append(d)
	_prune_deals()
	var what := "%d %s" % [qty, _item_name(item_id, qty)]
	receive(contact_id, ASK_LINES[_rng.randi_range(0, ASK_LINES.size() - 1)] % [what, "$%d" % price], int(d.id))
	deals_changed.emit()
	return int(d.id)


func accept_deal(id: int, place := "") -> bool:
	var d := get_deal(id)
	if d.is_empty() or d.status != "offered":
		return false
	d.status = "accepted"
	d.expires = now() + PICKUP_MINUTES
	d.place = place if place != "" else _meet_place()
	send(d.contact, "bet. meet me at %s" % d.place)
	receive(d.contact, "omw")
	deals_changed.emit()
	return true


func decline_deal(id: int) -> bool:
	var d := get_deal(id)
	if d.is_empty() or d.status != "offered":
		return false
	d.status = "declined"
	send(d.contact, "can't right now")
	_change_relationship(d.contact, -2)
	deals_changed.emit()
	return true


## Accepted deals no customer has been sent for yet, oldest first.
## The next accepted deal still waiting for its customer, at `place` when given.
func next_pickup(place := "") -> Dictionary:
	for d in deals:
		if d.status == "accepted" and not d.get("sent", false) and (place == "" or d.get("place", "") == place):
			return d
	return {}


## The customer for this deal is on the way, so the pickup clock stops.
func mark_sent(id: int) -> void:
	var d := get_deal(id)
	if not d.is_empty():
		d.sent = true


## Called when the player hands over the goods for a deal.
func complete_deal(id: int) -> void:
	var d := get_deal(id)
	if d.is_empty() or d.status != "accepted":
		return
	d.status = "done"
	var c: Dictionary = contacts.get(d.contact, {})
	if not c.is_empty():
		c.deals_done = int(c.deals_done) + 1
		c.prefers = d.item
	_change_relationship(d.contact, 6)
	receive(d.contact, THANKS_LINES[_rng.randi_range(0, THANKS_LINES.size() - 1)])
	deals_changed.emit()


## Called when the customer gave up waiting, or time ran out.
func fail_deal(id: int) -> void:
	var d := get_deal(id)
	if d.is_empty() or not d.status in ["offered", "accepted"]:
		return
	var was_offer: bool = d.status == "offered"
	d.status = "expired"
	_change_relationship(d.contact, -3 if was_offer else -10)
	var lines := NEVERMIND_LINES if was_offer else MISSED_LINES
	receive(d.contact, lines[_rng.randi_range(0, lines.size() - 1)])
	deals_changed.emit()


func _has_open_deal(contact_id: String) -> bool:
	for d in deals:
		if d.contact == contact_id and d.status in ["offered", "accepted"]:
			return true
	return false


func _change_relationship(id: String, delta: int) -> void:
	if contacts.has(id):
		contacts[id].relationship = clampi(int(contacts[id].relationship) + delta, 0, 100)
		contacts_changed.emit()


func _product_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for item in ItemDB.all_items():
		if item.category == ItemData.Category.PRODUCT:
			out.append(item.id)
	out.sort()
	return out


func _item_name(id: StringName, qty := 1) -> String:
	var n := String(id)
	if ItemDB.has_item(id):
		n = ItemDB.get_item(id).display_name
	if qty != 1 and not n.ends_with("s"):
		n += "s"
	return n.to_lower()


func _meet_place() -> String:
	var tree := get_tree()
	if tree and tree.current_scene:
		for n in tree.current_scene.find_children("*", "CustomerSpawner", true, false):
			return n.meet_place
	return "the corner"


# --- Clock ---

func _on_minute(_day: int, hour: int, _minute: int) -> void:
	var t := now()
	for d in deals:
		if not d.status in ["offered", "accepted"] or d.get("sent", false):
			continue
		if Needs.sleeping:
			# Deal clocks stand still while you sleep, so a night's rest doesn't
			# quietly cost every open deal (and the relationship hit that goes with it).
			d.expires = int(d.expires) + 1
		elif t >= int(d.expires):
			fail_deal(int(d.id))  # emits deals_changed
	if not requests_enabled() or Needs.sleeping:
		return  # nobody texts a new order while you're asleep
	if hour < REQUEST_HOURS.x or hour >= REQUEST_HOURS.y:
		return
	if open_deals().size() >= MAX_OPEN_DEALS:
		return
	if _rng.randf() < 1.0 / REQUEST_EVERY_MINUTES:
		request_deal()


## Customers only text once the tutorial is over.
func requests_enabled() -> bool:
	return PlayerProfile.tutorial_done


func _on_tutorial_changed(_step: int, done: bool) -> void:
	if done and not _said_after_tutorial():
		receive(SUPPLIER_ID, "u did good today. i passed ur number around, ppl gonna start texting. answer quick, show up on time.")


func _said_after_tutorial() -> bool:
	for m in threads.get(SUPPLIER_ID, []):
		if not m.me and String(m.text).begins_with("u did good today"):
			return true
	return false


## Drops the oldest finished deals so the list doesn't grow forever.
func _prune_deals() -> void:
	var closed := 0
	for d in deals:
		if not d.status in ["offered", "accepted"]:
			closed += 1
	var i := 0
	while closed > MAX_CLOSED_DEALS and i < deals.size():
		if deals[i].status in ["offered", "accepted"]:
			i += 1
		else:
			deals.remove_at(i)
			closed -= 1


func _log_money(_amount: int, delta: int, reason: String, account: String) -> void:
	if delta == 0:
		return
	money_log.push_front({"at": now(), "delta": delta, "account": account, "reason": reason})
	while money_log.size() > MAX_MONEY_LOG:
		money_log.pop_back()
	money_logged.emit()


## Turns a money log reason like "sale:packaged_herb" into words.
static func reason_text(reason: String) -> String:
	var parts := reason.split(":", true, 1)
	var what := ""
	if parts.size() > 1 and ItemDB.has_item(StringName(parts[1])):
		what = ItemDB.get_item(StringName(parts[1])).display_name
	match parts[0]:
		"sale": return "Sale" + (" - " + what if what else "")
		"buy", "purchase", "shop": return "Purchase" + (" - " + what if what else "")
		"deposit": return "Deposit"
		"withdraw": return "Withdrawal"
		"fare": return "Train fare"
		"": return "Cash"
	return reason.capitalize()


# --- Save ---

func reset_to_defaults() -> void:
	contacts.clear()
	threads.clear()
	unread.clear()
	deals.clear()
	money_log.clear()
	_next_deal_id = 1
	wallpaper = 0
	banners = true
	for c in STARTING_CONTACTS:
		add_contact(c.id, c.name, c.kind, c.color)
	contacts[SUPPLIER_ID].relationship = 70
	# Quiet: a new game or a load shouldn't pop a banner for this.
	receive(SUPPLIER_ID, "this my number. text me if u need anything. keep ur phone on u (%s)" % Settings.action_label(&"phone"), 0, false)
	contacts_changed.emit()
	deals_changed.emit()


func get_save_data() -> Dictionary:
	return {"contacts": contacts, "threads": threads, "unread": unread, "deals": deals,
		"money_log": money_log, "next_deal": _next_deal_id, "wallpaper": wallpaper, "banners": banners}


func load_save_data(data: Dictionary) -> void:
	reset_to_defaults()
	if data.is_empty():
		return
	contacts = data.get("contacts", contacts)
	for id in contacts:
		var c: Dictionary = contacts[id]
		c.relationship = int(c.get("relationship", 50))
		c.deals_done = int(c.get("deals_done", 0))
	threads = data.get("threads", threads)
	for id in threads:
		for m in threads[id]:
			m.at = int(m.get("at", 0))
			m.deal = int(m.get("deal", 0))
	unread = data.get("unread", {})
	deals.clear()
	for d in data.get("deals", []):
		for k in ["id", "qty", "price", "expires"]:
			d[k] = int(d.get(k, 0))
		d.erase("sent")  # Customers in the old scene are gone.
		deals.append(d)
	_migrate_cast()
	_prune_deals()
	money_log.clear()
	for e in data.get("money_log", []):
		e.at = int(e.get("at", 0))
		e.delta = int(e.get("delta", 0))
		money_log.append(e)
	_next_deal_id = int(data.get("next_deal", deals.size() + 1))
	wallpaper = int(data.get("wallpaper", 0))
	banners = bool(data.get("banners", true))
	contacts_changed.emit()
	deals_changed.emit()
	for id in threads:
		thread_changed.emit(id)


## Saves from before Dre became the supplier had "unc" as the plug and Dre as a
## customer: Dre's customer history moves to Tone, and Unc's to Dre.
func _migrate_cast() -> void:
	if not contacts.has("unc"):
		return
	_rename_contact("dre", "tone", "Tone")
	_rename_contact("unc", SUPPLIER_ID, "Dre")


func _rename_contact(from: String, to: String, display_name: String) -> void:
	if not contacts.has(from):
		return
	var c: Dictionary = contacts[from]
	c.name = display_name
	contacts.erase(from)
	contacts[to] = c
	threads[to] = threads.get(from, [])
	threads.erase(from)
	unread[to] = unread.get(from, 0)
	unread.erase(from)
	for d in deals:
		if d.get("contact", "") == from:
			d.contact = to
