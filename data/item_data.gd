class_name ItemData
extends Resource
## Definition of one item type. Create one .tres per item in res://data/items/.

enum Category { INGREDIENT, PRODUCT, TOOL, MISC }

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var category: Category = Category.MISC
@export var icon: Texture2D
@export_range(1, 999) var max_stack: int = 20
## Default buy/sell reference price in whole dollars.
@export var base_price: int = 0
