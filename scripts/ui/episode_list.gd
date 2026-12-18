extends Control

signal chosen(item: Dictionary)
signal version_requested(item: Dictionary)
signal watched_changed(item: Dictionary)
signal near_end
signal reload_requested(offset: int)

const GAP := 16
const ESTIMATED_HEIGHT := 310

var scroll: ScrollContainer
var artwork: ArtworkLoader
var api: JellyfinClient
var cache := preload("res://scripts/ui/episode_cache.gd").new()
var reload_status := VBoxContainer.new()
var _reload_label: Label
var _retry: Button
var _loading := -1
var _reload_changed := false
var _failed := -1
var _first := 0
var _end := 0
var _cards: Dictionary[int, EpisodeCard] = {}
var _heights: Array[float] = []
var _offsets: Array[float] = [0.0]
var _width := 0.0
var _queued := false
var _pending_scroll := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(reload_status, false, Node.INTERNAL_MODE_BACK)
	_reload_label = Widgets.label("", reload_status, 22)
	_retry = Widgets.button("Retry episodes", _retry_reload, reload_status)
	reload_status.hide()
	item_rect_changed.connect(_queue_layout)
	visibility_changed.connect(_queue_layout)
	if scroll:
		scroll.get_v_scroll_bar().value_changed.connect(_queue_layout.unbind(1))
		scroll.get_v_scroll_bar().changed.connect(_queue_layout)

func clear() -> void:
	for card in _cards.values(): _discard(card)
	_cards.clear()
	cache.clear()
	_loading = -1
	_reload_changed = false
	_failed = -1
	_first = 0
	_end = 0
	reload_status.hide()
	_heights.clear()
	_offsets = [0.0]
	_pending_scroll = 0
	custom_minimum_size.y = 0

func append_items(page: Array) -> void:
	cache.store(_heights.size(), page, _first, _end)
	for index in page.size():
		_heights.append(ESTIMATED_HEIGHT)
		_offsets.append(_offsets[-1] + ESTIMATED_HEIGHT + GAP)
	custom_minimum_size.y = _offsets[-1] - GAP
	_queue_layout()

func finish_reload(offset: int, page: Array) -> void:
	_loading = -1
	if page.size() < cache.page_size(offset):
		_failed = offset
	elif not _reload_changed:
		cache.store(offset, page, _first, _end)
	_reload_changed = false
	_queue_layout()

func _retry_reload() -> void:
	_failed = -1
	_queue_layout()

func _show_reload(index: int, top: float) -> void:
	var offset := cache.page_start(index)
	_retry.visible = _failed == offset
	_reload_label.text = "Could not load episodes." if _retry.visible else "Loading episodes..."
	reload_status.show()
	reload_status.reset_size()
	var last := offset + cache.page_size(offset)
	reload_status.position.y = clampf(top + GAP, _offsets[index], _offsets[last] - reload_status.size.y - GAP)
	if _loading == -1 and not _retry.visible:
		_loading = offset
		reload_requested.emit(offset)

func _queue_layout() -> void:
	if _queued or _heights.is_empty() or not is_visible_in_tree(): return
	_queued = true
	_layout.call_deferred()

func _layout() -> void:
	_queued = false
	if _heights.is_empty() or not is_visible_in_tree() or size.x <= 0: return
	var top := scroll.global_position.y - global_position.y + _pending_scroll if scroll else 0.0
	var bottom := top + (scroll.size.y if scroll else get_viewport_rect().size.y)
	var anchor := clampi(_offsets.bsearch(top, false) - 1, 0, _heights.size() - 1)
	var old_offset := _offsets[anchor]
	_first = maxi(0, anchor - 1)
	_end = mini(_heights.size(), _offsets.bsearch(bottom) + 1)
	_show_cards(_first, _end)
	_measure_cards(_first, _end)
	var missing := -1 if cache.items.has(anchor) else anchor
	for index in range(_first, _end):
		if _cards.has(index): _cards[index].position.y = _offsets[index]
		elif missing == -1: missing = index
	# Keep the anchor through text reflow, even before the scrollbar grows to fit it.
	if scroll and (_pending_scroll or old_offset != _offsets[anchor]):
		var target := scroll.scroll_vertical + _pending_scroll + roundi(_offsets[anchor] - old_offset)
		scroll.scroll_vertical = target
		_pending_scroll = maxi(0, target - scroll.scroll_vertical)
	if missing >= 0:
		_show_reload(missing, top)
	else:
		reload_status.hide()
		if _end == _heights.size(): near_end.emit()

func _measure_cards(first: int, end: int) -> void:
	var dirty := _heights.size()
	if size.x != _width:
		_width = size.x
		_heights.fill(ESTIMATED_HEIGHT)
		dirty = 0
	for index in range(first, end):
		if not _cards.has(index): continue
		var card := _cards[index]
		card.size = Vector2(size.x, card.get_combined_minimum_size().y)
		if _heights[index] != card.size.y:
			_heights[index] = card.size.y
			dirty = mini(dirty, index)
	for index in range(dirty, _heights.size()):
		_offsets[index + 1] = _offsets[index] + _heights[index] + GAP
	custom_minimum_size.y = _offsets[-1] - GAP

func _show_cards(first: int, end: int) -> void:
	var spare: Array[EpisodeCard] = []
	for index in _cards.keys():
		if index >= first and index < end and cache.items.has(index): continue
		var card := _cards[index]
		if card.watched_control.busy:
			card.hide()
			continue
		spare.append(card)
		_cards.erase(index)
	var order := 0
	for index in range(first, end):
		if not cache.items.has(index): continue
		if not _cards.has(index):
			if spare.is_empty():
				_cards[index] = _create_card(cache.items[index])
			else:
				var recycled: EpisodeCard = spare.pop_back()
				recycled.set_item(cache.items[index])
				_cards[index] = recycled
		var card := _cards[index]
		card.show()
		if card.get_index() != order: move_child(card, order)
		order += 1
	for card in spare: _discard(card)

func _create_card(item: Dictionary) -> EpisodeCard:
	var card := EpisodeCard.new()
	card.item = item
	card.api = api
	card.artwork = artwork
	card.chosen.connect(chosen.emit)
	card.version_requested.connect(version_requested.emit)
	add_child(card)
	card.minimum_size_changed.connect(_queue_layout)
	card.watched_control.changed.connect(_watched_changed.bind(card))
	return card

func _watched_changed(card: EpisodeCard) -> void:
	var index: int = _cards.find_key(card)
	# A reload started before this save may still contain the old watched status.
	if _loading == cache.page_start(index): _reload_changed = true
	cache.played[index] = int(card.item.UserData.Played)
	if cache.items.has(index): cache.items[index] = card.item
	watched_changed.emit(card.item)
	_queue_layout()

func _discard(card: EpisodeCard) -> void:
	artwork.clear(card.thumbnail)
	remove_child(card)
	card.queue_free()
