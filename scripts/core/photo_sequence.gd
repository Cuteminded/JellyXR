class_name PhotoSequence
extends RefCounted

const ItemPageCache = preload("res://scripts/ui/item_page_cache.gd")

var items: Array = []
var index := -1
var offset := 0
var has_more := false
var search := ""
var library_id := ""
var parent_id := ""
var folder_mode := false
var collection_mode := false
var busy := false
var _trimmed := 0

func capture(library: LibraryView, selected: Dictionary) -> void:
	items.clear()
	_trimmed = 0
	index = -1
	if library.grid:
		var grid := library.grid
		for position in grid.photo_indices:
			var id := grid.ids[position]
			if id == selected.Id: index = items.size()
			items.append(grid.cache.items.get(position, id))
	if index < 0:
		items = [selected]
		index = 0
	offset = library.offset
	has_more = library.has_more
	search = library.search
	library_id = library.library_id if not library.collection_mode else ""
	parent_id = library.parent_id()
	folder_mode = library.folder_mode
	collection_mode = library.collection_mode

func can_next() -> bool:
	return index + 1 < items.size() or has_more

func step(direction: int, api: JellyfinClient, is_current: Callable = Callable()) -> Dictionary:
	if busy or index + direction < 0: return {}
	busy = true
	var result := await _step(direction, api, is_current)
	busy = false
	return result

func _step(direction: int, api: JellyfinClient, is_current: Callable) -> Dictionary:
	while direction > 0 and index + 1 >= items.size() and has_more:
		var result := await _fetch_page(api)
		if not is_current.is_null() and not is_current.call(): return {}
		if not result.ok: return {"error": result.error}
		var page: Array = result.data.get("Items", [])
		offset = int(result.data.get("NextStartIndex", offset + page.size()))
		has_more = not page.is_empty() and offset < int(result.data.get("TotalRecordCount", offset))
		_append_photos(page)
	var target := index + direction
	if target >= items.size(): return {}
	var photo: Variant = items[target]
	if photo is String:
		var result := await api.details(photo)
		if not is_current.is_null() and not is_current.call(): return {}
		if not result.ok: return {"error": result.error}
		photo = result.data
	index = target
	return {"item": photo}

func _append_photos(page: Array) -> void:
	for item in page:
		if item.get("Type") == "Photo": items.append(item)
	while _trimmed < items.size() - ItemPageCache.LIMIT:
		if items[_trimmed] is Dictionary: items[_trimmed] = str(items[_trimmed].Id)
		_trimmed += 1

func _fetch_page(api: JellyfinClient) -> Dictionary:
	if collection_mode: return await api.collection_items(search, offset, parent_id, true)
	if folder_mode: return await api.folder_items(search, offset, parent_id)
	return await api.library(search, offset, parent_id)
