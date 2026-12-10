class_name CustomerSpawner
extends Node3D
## Sends customers, one at a time, from `spawn_point` to `meet_point` and out via `exit_point`.

@export var spawn_point: Marker3D
@export var meet_point: Marker3D
@export var exit_point: Marker3D
## Item ids customers may ask for.
@export var wanted_items: Array[StringName] = []
@export var min_qty := 1
@export var max_qty := 2
## Offer = base_price * qty * a random multiplier in this range.
@export var min_price_multiplier := 0.9
@export var max_price_multiplier := 1.3
@export var min_delay := 3.0
@export var max_delay := 8.0
@export var first_delay := 2.0
## What the phone calls the meet spot in texts ("meet me at ...").
@export var meet_place := "the corner"
## Seconds a customer who texted ahead waits at the meet spot.
@export var deal_patience := 150.0
## When false, only customers with a phone deal show up.
@export var walk_ups := true

const BODY_COLORS: Array[Color] = [
	Color(0.75, 0.25, 0.25), Color(0.25, 0.45, 0.75), Color(0.3, 0.6, 0.35),
	Color(0.85, 0.65, 0.2), Color(0.55, 0.35, 0.7), Color(0.35, 0.35, 0.35),
]

var current: Customer
## When false no new customers come (the tutorial holds them back until it
## reaches the selling step). Turning it back on starts the first_delay timer.
var active := true:
	set(value):
		active = value
		if active and current == null and _timer and _timer.is_stopped():
			_timer.start(first_delay)
var _timer: Timer


const GROUP := &"customer_spawner"


func _ready() -> void:
	add_to_group(GROUP)
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(spawn_customer)
	add_child(_timer)
	_timer.start(first_delay)
	Phone.deals_changed.connect(_on_deals_changed)


func spawn_customer() -> void:
	if not active or current != null:
		return
	var deal := Phone.next_pickup()
	if deal.is_empty() and (not walk_ups or wanted_items.is_empty()):
		return
	var item_id: StringName
	var qty: int
	var price: int
	if deal.is_empty():
		item_id = wanted_items.pick_random()
		qty = randi_range(min_qty, max_qty)
		var base := 10
		if ItemDB.has_item(item_id):
			base = ItemDB.get_item(item_id).base_price
		price = roundi(base * qty * randf_range(min_price_multiplier, max_price_multiplier))
	else:
		item_id = StringName(deal.item)
		qty = int(deal.qty)
		price = int(deal.price)

	var c := Customer.new()
	c.name = "Customer"
	add_child(c)
	c.global_position = spawn_point.global_position
	c.setup(item_id, qty, price, BODY_COLORS.pick_random())
	if not deal.is_empty():
		c.deal_id = int(deal.id)
		c.contact_name = Phone.contact_name(deal.contact)
		c.patience = deal_patience
		Phone.mark_sent(c.deal_id)
	c.finished.connect(_on_customer_finished)
	c.walk_to(meet_point.global_position, Customer.State.WAITING)
	current = c


func _on_customer_finished(_c: Customer) -> void:
	current = null
	_timer.start(randf_range(min_delay, max_delay))


## A deal was just accepted: send that customer soon if the corner is free.
func _on_deals_changed() -> void:
	if active and current == null and not Phone.next_pickup().is_empty():
		if _timer.is_stopped() or _timer.time_left > first_delay:
			_timer.start(first_delay)
