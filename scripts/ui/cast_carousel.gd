class_name CastCarousel
extends VBoxContainer

signal person_selected(person: Dictionary)

const CastCard = preload("res://scripts/ui/cast_card.gd")
const CARD_SPACING := 18
const STRIDE := CastCard.PORTRAIT_SIZE.x + CARD_SPACING

var page_scroll: ScrollContainer
var people: Array = []
var artwork: ArtworkLoader
var scroll: ScrollContainer
var cards: HBoxContainer
var previous_button: Button
var next_button: Button

var _content := MarginContainer.new()
var _buffer := Control.new()
var _portraits: Dictionary[int, TextureRect] = {}
var _visible_cards: Dictionary[int, CastCard] = {}
var _spare_card: CastCard
var _window := Vector3i(-1, -1, -1)
var _queued := false

func _ready() -> void:
	people = people.filter(func(person: Dictionary): return person.get("Name") not in [null, ""])
	_build_heading()
	_build_scroll()
	visibility_changed.connect(_queue_layout)
	item_rect_changed.connect(_queue_layout)
	if page_scroll:
		page_scroll.get_v_scroll_bar().value_changed.connect(_queue_layout.unbind(1))
		page_scroll.resized.connect(_queue_layout)
	_queue_layout()

func _build_heading() -> void:
	add_theme_constant_override("separation", Widgets.style.group_gap)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", Widgets.style.control_gap)
	add_child(heading)
	var title := Widgets.label("Cast & crew", heading, Widgets.style.section_size)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	previous_button = Widgets.button("<", _move.bind(-1), heading)
	next_button = Widgets.button(">", _move.bind(1), heading)
	for button in [previous_button, next_button]:
		button.custom_minimum_size = Vector2(64, 56)
	previous_button.accessibility_name = "Previous cast members"
	previous_button.tooltip_text = "Previous cast members"
	next_button.accessibility_name = "Next cast members"
	next_button.tooltip_text = "Next cast members"

func _build_scroll() -> void:
	scroll = ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.follow_focus = true
	scroll.custom_minimum_size.y = 360
	scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scroll)
	_content.custom_minimum_size.x = maxf(0, people.size() * STRIDE - CARD_SPACING)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(_content)
	cards = HBoxContainer.new()
	cards.add_theme_constant_override("separation", CARD_SPACING)
	cards.resized.connect(_keep_row_height)
	_content.add_child(cards)
	_buffer.hide()
	add_child(_buffer)
	var bar := scroll.get_h_scroll_bar()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.value_changed.connect(_queue_layout.unbind(1))
	bar.changed.connect(_queue_layout)
	scroll.resized.connect(_queue_layout)

func _keep_row_height() -> void:
	scroll.custom_minimum_size.y = maxf(scroll.custom_minimum_size.y, cards.size.y)

func _queue_layout() -> void:
	if _queued: return
	_queued = true
	_layout.call_deferred()

func _layout() -> void:
	_queued = false
	if not is_inside_tree(): return
	_update_navigation()
	var first := 0
	var end := 0
	var group := 0
	if _row_visible():
		first = floori((scroll.scroll_horizontal + CARD_SPACING) / STRIDE)
		end = mini(people.size(), ceili((scroll.scroll_horizontal + scroll.size.x) / STRIDE))
		group = ceili(scroll.size.x / STRIDE)
	var window := Vector3i(first, end, group)
	if _window == window: return
	_window = window
	_content.add_theme_constant_override("margin_left", int(first * STRIDE))
	_update_portraits(first, end, group)
	_show_cards(first, end)

func _row_visible() -> bool:
	if not is_visible_in_tree() or scroll.size.x <= 0: return false
	return not page_scroll or page_scroll.get_global_rect().intersects(scroll.get_global_rect())

func _update_portraits(first: int, end: int, group: int) -> void:
	# Share one extra screen of portraits between both ends of the visible row.
	var count := end - first + group
	var start := clampi(first - floori(group * 0.5), 0, maxi(0, people.size() - count))
	var limit := mini(people.size(), start + count)
	for index in _portraits.keys():
		var portrait := _portraits[index]
		if index < start or index >= limit:
			artwork.clear(portrait)
			portrait.get_parent().remove_child(portrait)
			portrait.queue_free()
			_portraits.erase(index)
		elif _visible_cards.has(index) and (index < first or index >= end):
			portrait.reparent(_buffer, false)
	for index in range(first, end): _load_portrait(index)
	for index in range(end, limit): _load_portrait(index)
	for index in range(first - 1, start - 1, -1): _load_portrait(index)

func _load_portrait(index: int) -> void:
	if _portraits.has(index): return
	var portrait := TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.accessibility_name = "Portrait of " + str(people[index].Name)
	_buffer.add_child(portrait)
	_portraits[index] = portrait
	artwork.fetch_person(portrait, people[index])

func _show_cards(first: int, end: int) -> void:
	var spare: Array[CastCard] = []
	if _spare_card:
		spare.append(_spare_card)
		_spare_card = null
	for index in _visible_cards.keys():
		if index < first or index >= end:
			spare.append(_visible_cards[index])
			_visible_cards.erase(index)
	for index in range(first, end):
		if not _visible_cards.has(index):
			var card: CastCard = _create_card() if spare.is_empty() else spare.pop_back()
			if card.get_parent() != cards: card.reparent(cards, false)
			card.set_person(people[index], _portraits[index])
			_visible_cards[index] = card
		var tile := _visible_cards[index]
		if tile.get_index() != index - first: cards.move_child(tile, index - first)
	# A card can scroll out a few pixels before its replacement scrolls in.
	if first < end and not spare.is_empty():
		_spare_card = spare.pop_back()
		if _spare_card.get_parent() != _buffer: _spare_card.reparent(_buffer, false)
	for card in spare:
		card.get_parent().remove_child(card)
		card.queue_free()

func _create_card() -> CastCard:
	var card := CastCard.new()
	card.selected.connect(person_selected.emit)
	cards.add_child(card)
	return card

func _move(direction: int) -> void:
	scroll.scroll_horizontal += int(direction * maxf(STRIDE, scroll.size.x - STRIDE))

func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed: return
	if event.button_index not in [MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]: return
	var direction := 1 if event.button_index == MOUSE_BUTTON_WHEEL_RIGHT else -1
	scroll.scroll_horizontal += int(direction * maxf(1.0, event.factor * 80))
	accept_event()

func _update_navigation() -> void:
	var bar := scroll.get_h_scroll_bar()
	previous_button.disabled = bar.value <= bar.min_value
	next_button.disabled = bar.value >= bar.max_value - bar.page
