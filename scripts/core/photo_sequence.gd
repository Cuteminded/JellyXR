class_name PhotoSequence
extends RefCounted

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

func capture(library: LibraryView, selected: Dictionary) -> void:
	items.clear()
	if library.grid:
		for card in library.grid.get_children():
			if card.item.get("Type", "") == "Photo": items.append(card.item)
	index = items.find(selected)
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
	while direction > 0 and index + 1 >= items.size() and has_more:
		var result := await _fetch_page(api)
		if not is_current.is_null() and not is_current.call():
			busy = false
			return {}
		if not result.ok:
			busy = false
			return {"error": result.error}
		var page: Array = result.data.get("Items", [])
		offset = int(result.data.get("NextStartIndex", offset + page.size()))
		has_more = not page.is_empty() and offset < int(result.data.get("TotalRecordCount", offset))
		for item in page:
			if item.get("Type", "") == "Photo": items.append(item)
	busy = false
	if index + direction >= items.size(): return {}
	index += direction
	return {"item": items[index]}

func _fetch_page(api: JellyfinClient) -> Dictionary:
	if collection_mode: return await api.collection_items(search, offset, parent_id, true)
	if folder_mode: return await api.folder_items(search, offset, parent_id)
	return await api.library(search, offset, parent_id)
