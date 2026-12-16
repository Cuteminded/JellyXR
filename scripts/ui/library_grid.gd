extends Control

signal chosen(item: Dictionary)

const GAP := 18
const COLUMN_WIDTH := MediaCard.CARD_WIDTH + GAP
const ROW_HEIGHT := MediaCard.CARD_HEIGHT + GAP
const BUFFER_ROWS := 1

var scroll: ScrollContainer
var artwork: ArtworkLoader
var items: Array = []
var _columns := 0
var _rows := 0
var _first := -1
var _cards: Dictionary[int, MediaCard] = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	item_rect_changed.connect(_layout)
	scroll.resized.connect(_update_window)
	scroll.get_v_scroll_bar().value_changed.connect(_update_window.unbind(1))

func append_items(page: Array) -> void:
	items.append_array(page)
	_layout()

func _layout() -> void:
	if not is_inside_tree(): return
	var columns := maxi(1, floori((size.x + GAP) / COLUMN_WIDTH))
	if columns != _columns: _first = -1
	_columns = columns
	_rows = ceili(float(items.size()) / columns)
	custom_minimum_size.y = maxi(0, _rows * ROW_HEIGHT - GAP)
	_update_window()

func _update_window() -> void:
	if not is_inside_tree() or _rows == 0: return
	# Include the partial row at the bottom when the top row is clipped.
	var window_rows := ceili(scroll.size.y / ROW_HEIGHT) + 1 + BUFFER_ROWS * 2
	var top_row := floori((scroll.scroll_vertical - position.y) / ROW_HEIGHT)
	var first_row := clampi(top_row - BUFFER_ROWS, 0, maxi(0, _rows - window_rows))
	var first := first_row * _columns
	var end := mini(items.size(), first + window_rows * _columns)
	if first == _first and end - first == _cards.size(): return
	_first = first
	_show_cards(first, end)

func _show_cards(first: int, end: int) -> void:
	var spare: Array[MediaCard] = []
	for index in _cards.keys():
		if index < first or index >= end:
			spare.append(_cards[index])
			_cards.erase(index)
	for index in range(first, end):
		if not _cards.has(index):
			if spare.is_empty():
				_cards[index] = _create_card(items[index])
			else:
				var recycled: MediaCard = spare.pop_back()
				recycled.set_item(items[index])
				_cards[index] = recycled
		var card := _cards[index]
		card.position = Vector2(index % _columns * COLUMN_WIDTH, floori(float(index) / _columns) * ROW_HEIGHT)
		if card.get_index() != index - first: move_child(card, index - first)
	for card in spare:
		artwork.clear(card.poster)
		remove_child(card)
		card.queue_free()

func _create_card(item: Dictionary) -> MediaCard:
	var card := MediaCard.new()
	card.item = item
	card.artwork = artwork
	card.chosen.connect(chosen.emit)
	add_child(card)
	return card
