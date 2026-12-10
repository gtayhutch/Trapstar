class_name Shop
extends Node3D
## A shop counter. Interacting opens a menu where the player buys items with cash.

@export var shop_name := "Corner Store"
## Prompt verb: "Shop at" for a store, "Buy from" for a person.
@export var verb := "Shop at"
## Item ids this shop sells.
@export var stock: Array[StringName] = []
## Multiplier on each item's base_price.
@export var price_multiplier := 1.0

var _menu: ShopMenu
var _customer: Node  # who is at the counter while the menu is open


func get_prompt(_player: Node) -> String:
	return "[E] %s %s" % [verb, shop_name]


func interact(player: Node) -> void:
	if _menu == null:
		_menu = ShopMenu.new()
		_menu.closed.connect(_on_menu_closed)
		add_child(_menu)  # a CanvasLayer draws on screen wherever it sits; it goes when the shop goes
	_customer = player
	_menu.open(self)
	if player.has_method("set_input_locked"):
		player.set_input_locked(true)


func price_of(item_id: StringName) -> int:
	if not ItemDB.has_item(item_id):
		return 0
	return maxi(1, roundi(ItemDB.get_item(item_id).base_price * price_multiplier))


## Attempts to buy `qty` of an item. Returns a message describing the result.
func buy(item_id: StringName, qty := 1) -> String:
	# Only charge for (and check cash against) what fits in the pockets.
	qty = mini(qty, Inventory.space_for(item_id))
	if qty <= 0:
		Sfx.play_ui(self, Sfx.ERROR)
		return "Your pockets are full."
	var total := price_of(item_id) * qty
	if not Economy.can_afford(total):
		Sfx.play_ui(self, Sfx.ERROR)
		return "Not enough cash for %s." % SliceUtil.item_name(item_id)
	var leftover := Inventory.add_item(item_id, qty)
	var added := qty - leftover
	if added <= 0:
		Sfx.play_ui(self, Sfx.ERROR)
		return "Your pockets are full."
	Economy.spend_cash(price_of(item_id) * added, "shop:%s" % item_id)
	Sfx.play_ui(self, Sfx.BUY)
	return "Bought %dx %s for %s." % [added, SliceUtil.item_name(item_id), SliceUtil.money(price_of(item_id) * added)]


func _on_menu_closed() -> void:
	var player := _customer
	_customer = null
	if is_instance_valid(player) and player.has_method("set_input_locked"):
		player.set_input_locked(false)
