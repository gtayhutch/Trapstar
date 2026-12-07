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


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(spawn_customer)
	add_child(_timer)
	_timer.start(first_delay)


func spawn_customer() -> void:
	if not active or current != null or wanted_items.is_empty():
		return
	var item_id: StringName = wanted_items.pick_random()
	var qty := randi_range(min_qty, max_qty)
	var base := 10
	if ItemDB.has_item(item_id):
		base = ItemDB.get_item(item_id).base_price
	var price := roundi(base * qty * randf_range(min_price_multiplier, max_price_multiplier))

	var c := Customer.new()
	c.name = "Customer"
	add_child(c)
	c.global_position = spawn_point.global_position
	c.setup(item_id, qty, price, BODY_COLORS.pick_random())
	c.finished.connect(_on_customer_finished)
	c.walk_to(meet_point.global_position, Customer.State.WAITING)
	current = c


func _on_customer_finished(_c: Customer) -> void:
	current = null
	_timer.start(randf_range(min_delay, max_delay))
