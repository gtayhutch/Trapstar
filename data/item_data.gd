class_name ItemData
extends Resource
## Definition of one item type. Create one .tres per item in res://data/items/.

enum Category { INGREDIENT, PRODUCT, TOOL, MISC, FOOD }

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var category: Category = Category.MISC
@export var icon: Texture2D
@export_range(1, 999) var max_stack: int = 20
## Default buy/sell reference price in whole dollars.
@export var base_price: int = 0

@export_group("Eat or drink")
## Points each bar gains (or loses, if negative) when the item is used.
## An item with any of these set is a consumable: hold it and click to use it.
@export_range(-100, 100) var restores_health := 0
@export_range(-100, 100) var restores_food := 0
@export_range(-100, 100) var restores_water := 0
@export_range(-100, 100) var restores_sleep := 0
## Verb for the use action, like "Eat" or "Drink".
@export var use_verb := "Use"


func is_consumable() -> bool:
	return restores_health != 0 or restores_food != 0 or restores_water != 0 or restores_sleep != 0


func restore_amount(stat: StringName) -> int:
	match stat:
		&"health": return restores_health
		&"food": return restores_food
		&"water": return restores_water
		&"sleep": return restores_sleep
	return 0


## "Ate", "Drank" or "Used", for messages.
func past_tense() -> String:
	match use_verb.to_lower():
		"eat": return "Ate"
		"drink": return "Drank"
		"take": return "Took"
	return "Used"
