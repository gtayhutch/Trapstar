extends Node
## Autoload "ItemDB". Loads every ItemData resource in ITEMS_DIR at startup.
## To add an item, create a new ItemData .tres in that folder. No code needed.

const ITEMS_DIR := "res://data/items"

var _items: Dictionary = {}  # StringName -> ItemData


func _ready() -> void:
	reload()


func reload() -> void:
	_items.clear()
	# ResourceLoader.list_directory also works in exported builds, where
	# .tres files are remapped.
	for file_name in ResourceLoader.list_directory(ITEMS_DIR):
		if not (file_name.ends_with(".tres") or file_name.ends_with(".res")):
			continue
		var item := load(ITEMS_DIR.path_join(file_name)) as ItemData
		if item == null:
			push_warning("ItemDB: %s is not an ItemData" % file_name)
			continue
		if item.id == &"":
			item.id = StringName(file_name.get_basename())
		if _items.has(item.id):
			push_warning("ItemDB: duplicate item id '%s'" % item.id)
		_items[item.id] = item


func get_item(id: StringName) -> ItemData:
	return _items.get(id)


func has_item(id: StringName) -> bool:
	return _items.has(id)


func all_items() -> Array[ItemData]:
	var out: Array[ItemData] = []
	out.assign(_items.values())
	return out
