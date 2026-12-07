class_name InventoryConfig
extends Resource
## Tunables for the player Inventory. Edit res://data/config/inventory_config.tres.

@export_range(1, 100) var slot_count: int = 9
## Items given on a new game, as { item_id: quantity }.
@export var starting_items: Dictionary = {}
