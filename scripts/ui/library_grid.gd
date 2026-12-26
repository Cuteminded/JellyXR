extends Control

signal chosen(item: Dictionary)

const GAP := 18
const COLUMN_WIDTH := MediaCard.CARD_WIDTH + GAP
const ROW_HEIGHT := MediaCard.CARD_HEIGHT + GAP
const BUFFER_ROWS := 1
const RELOAD_SIZE := 25

var api: JellyfinClient
var scroll: ScrollContainer
var artwork: ArtworkLoader
var cache := preload("res://scripts/ui/item_page_cache.gd").new()
var ids := PackedStringArray()
var photo_indices := PackedInt32Array()
var reload_status := VBoxContainer.new()
var _message: Label
var _retry: Button
var _loading := false
var _failed := -1
var _missing := -1
var _columns := 0
var _rows := 0
var _first := -1
var _end := 0
var _cards: Dictionary[int, MediaCard] = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(reload_status, false, Node.INTERNAL_MODE_BACK)
	_message = Widgets.label("", reload_status, 22)
	_retry = Widgets.button("Retry", _retry_reload, reload_status)
	reload_status.hide()
	item_rect_changed.connect(_layout)
	scroll.resized.connect(_update_window)
	scroll.get_v_scroll_bar().value_changed.connect(_update_window.unbind(1))

func append_items(page: Array) -> void:
	for item in page:
		if item.get("Type") == "Photo": photo_indices.append(ids.size())
		ids.append(str(item.Id))
	for start in range(0, page.size(), RELOAD_SIZE):
		cache.store(cache.size(), page.slice(start, start + RELOAD_SIZE), _first, _end)
	_layout()

func update_title(id: String, user_data: Dictionary) -> void:
	for index in cache.items:
		var item := cache.items[index]
		if item.get("Id") != id: continue
		item["UserData"] = user_data
		if _cards.has(index): _cards[index].refresh_progress()

func _layout() -> void:
	if not is_inside_tree(): return
	var columns := maxi(1, floori((size.x + GAP) / COLUMN_WIDTH))
	if columns != _columns: _first = -1
	_columns = columns
	_rows = ceili(float(cache.size()) / columns)
	custom_minimum_size.y = maxi(0, _rows * ROW_HEIGHT - GAP)
	_update_window()

func _update_window() -> void:
	if not is_inside_tree() or _rows == 0: return
	# Include the partial row at the bottom when the top row is clipped.
	var window_rows := ceili(scroll.size.y / ROW_HEIGHT) + 1 + BUFFER_ROWS * 2
	var top_row := floori((scroll.scroll_vertical - position.y) / ROW_HEIGHT)
	var first_row := clampi(top_row - BUFFER_ROWS, 0, maxi(0, _rows - window_rows))
	var first := first_row * _columns
	var end := mini(cache.size(), first + window_rows * _columns)
	if first == _first and end == _end:
		if _missing >= 0: _update_reload()
		return
	_first = first
	_end = end
	_show_cards(first, end)

func _show_cards(first: int, end: int) -> void:
	var spare: Array[MediaCard] = []
	for index in _cards.keys():
		if index < first or index >= end:
			spare.append(_cards[index])
			_cards.erase(index)
	var order := 0
	for index in range(first, end):
		var recycled := false
		if not _cards.has(index) and not spare.is_empty():
			_cards[index] = spare.pop_back()
			recycled = true
		if not cache.items.has(index) or cache.items[index].is_empty():
			if _cards.has(index): _hide_card(_cards[index])
			continue
		if not _cards.has(index):
			_cards[index] = _create_card(cache.items[index])
		elif recycled or not _cards[index].visible:
			_cards[index].set_item(cache.items[index])
		var card := _cards[index]
		card.show()
		card.position = Vector2(index % _columns * COLUMN_WIDTH, floori(float(index) / _columns) * ROW_HEIGHT)
		if card.get_index() != order: move_child(card, order)
		order += 1
	for card in spare:
		artwork.clear(card.poster)
		remove_child(card)
		card.queue_free()
	_update_reload()

func _hide_card(card: MediaCard) -> void:
	artwork.clear(card.poster)
	card.item = {}
	card.hide()

func _update_reload() -> void:
	_missing = -1
	var center := scroll.scroll_vertical - position.y + scroll.size.y * 0.5
	var middle := floori(center / ROW_HEIGHT) * _columns
	for index in range(_first, _end):
		if cache.items.has(index): continue
		if _missing < 0 or absi(index - middle) < absi(_missing - middle): _missing = index
	reload_status.visible = _missing >= 0
	if _missing < 0: return
	var offset := cache.page_start(_missing)
	_retry.visible = offset == _failed
	_message.text = "Could not load items." if _retry.visible else "Loading items..."
	reload_status.reset_size()
	var row_y := floori(float(_missing) / _columns) * ROW_HEIGHT
	reload_status.position = Vector2(_missing % _columns * COLUMN_WIDTH, row_y + (MediaCard.CARD_HEIGHT - reload_status.size.y) * 0.5)
	if not _loading and not _retry.visible:
		_loading = true
		_reload.call_deferred()

func _retry_reload() -> void:
	_failed = -1
	_update_reload()

func _reload() -> void:
	if not is_inside_tree() or _missing < 0 or _retry.visible:
		_loading = false
		return
	var offset := cache.page_start(_missing)
	var count := cache.page_size(offset)
	var result := await api.library_items_by_id(Array(ids.slice(offset, offset + count)))
	if not is_inside_tree(): return
	_loading = false
	var page: Array = result.data.get("Items", []) if result.ok else []
	if page.size() == count:
		_failed = -1
		# Empty entries keep the original grid positions without retrying deleted titles.
		for index in page.size():
			if page[index].is_empty(): photo_indices.erase(offset + index)
		cache.store(offset, page, _first, _end)
	else:
		_failed = offset
	_show_cards(_first, _end)

func _create_card(item: Dictionary) -> MediaCard:
	var card := MediaCard.new()
	card.item = item
	card.artwork = artwork
	card.chosen.connect(chosen.emit)
	add_child(card)
	return card
