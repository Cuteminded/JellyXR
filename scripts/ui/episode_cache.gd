extends "res://scripts/ui/item_page_cache.gd"

var played := PackedByteArray()

func clear() -> void:
	super.clear()
	played.clear()

func _store_item(index: int, item: Dictionary) -> void:
	super._store_item(index, item)
	if index == played.size(): played.append(0)
	played[index] = int(item.get("UserData") and item.UserData.get("Played", false))
