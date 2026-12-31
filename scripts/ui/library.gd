class_name LibraryView
extends VBoxContainer

signal selected(item: Dictionary)
signal folder_changed(path: Array)
signal status(message: String)
signal loading_changed(loading: bool)

const LibraryGrid = preload("res://scripts/ui/library_grid.gd")

var api: JellyfinClient
var library_id := ""
var library_name := "Home"
var favourites_only := false
var show_hero := true
var hide_empty_section := false
var folder_mode := false
var collection_mode := false
var folder_path: Array = []
var folder_navigation: HBoxContainer
var up_button: Button
var path_label: Label
var search_row: HBoxContainer
var field: LineEdit
var content: VBoxContainer
var content_header: Control
var artwork: ArtworkLoader
var offset := 0
var search := ""
var generation := 0
var busy := false
var retry_pending := false
var has_more := false
var scroll: ScrollContainer
var grid: LibraryGrid
var navigation_states: Dictionary = {}
var restore_scroll := -1
var _saved_grid_top := -1
var restore_count := 0
var resume_changed := false
var _resume_request := 0
var _resume_heading: Label
var _resume_row: ScrollContainer
var _favourites_changed := false
static var previous_hero_ids: Dictionary = {}

const LOAD_AHEAD_PIXELS := 400.0

func _ready() -> void:
	add_theme_constant_override("separation", Widgets.style.group_gap)
	if artwork == null: artwork = api.artwork_loader()
	if folder_mode or collection_mode:
		folder_navigation = HBoxContainer.new()
		folder_navigation.add_theme_constant_override("separation", Widgets.style.group_gap)
		add_child(folder_navigation)
		up_button = Widgets.button("Up", go_up, folder_navigation)
		up_button.tooltip_text = "Go to the previous collection list" if collection_mode else "Go to parent folder"
		path_label = Widgets.label("", folder_navigation)
		path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		path_label.clip_text = true
		path_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if search_row == null:
		search_row = HBoxContainer.new()
		add_child(search_row)
	field = Widgets.input("Search " + library_name, search_row)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.text_submitted.connect(refresh)
	Widgets.button("Search", func(): refresh(field.text), search_row)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", Widgets.style.section_gap)
	scroll.add_child(content)
	if content_header: content.add_child(content_header)
	var scrollbar := scroll.get_v_scroll_bar()
	scrollbar.value_changed.connect(func(_value: float): _check_more.call_deferred())
	scrollbar.changed.connect(func(): _check_more.call_deferred())
	_restore_location()

func parent_id() -> String:
	return library_id if folder_path.is_empty() else str(folder_path.back().Id)

func folder_name() -> String:
	return library_name if folder_path.is_empty() else str(folder_path.back().get("Name", "Folder"))

static func is_folder(item: Dictionary) -> bool:
	return item.get("Type", "") in ["Folder", "PhotoAlbum"]

func _chosen(item: Dictionary) -> void:
	if (folder_mode and is_folder(item)) or (collection_mode and item.get("Type") == "BoxSet"):
		save_navigation_state()
		folder_path.append(item)
		folder_changed.emit(folder_path.duplicate(true))
		_restore_location()
	else:
		selected.emit(item)

func go_up() -> void:
	if folder_path.is_empty(): return
	save_navigation_state()
	folder_path.pop_back()
	folder_changed.emit(folder_path.duplicate(true))
	_restore_location()

func save_navigation_state() -> Dictionary:
	navigation_states[parent_id()] = {
		"search": search,
		"scroll": restore_scroll if restore_scroll >= 0 else scroll.scroll_vertical,
		"count": maxi(offset, restore_count),
	}
	if library_id.is_empty() and search.is_empty() and grid and scroll.scroll_vertical >= grid.position.y:
		navigation_states[parent_id()].grid_top = roundi(grid.position.y)
	return navigation_states.duplicate(true)

func _restore_location() -> void:
	var saved: Dictionary = navigation_states.get(parent_id(), {})
	refresh(saved.get("search", ""), saved)

func _update_path() -> void:
	if not folder_mode and not collection_mode: return
	folder_navigation.visible = not folder_path.is_empty()
	up_button.disabled = folder_path.is_empty()
	var names := PackedStringArray([library_name])
	for folder in folder_path: names.append(str(folder.get("Name", "Folder")))
	path_label.text = " / ".join(names)
	path_label.tooltip_text = path_label.text
	field.placeholder_text = "Search " + folder_name()

func update_title(item: Dictionary) -> void:
	if grid == null or not item.get("UserData") is Dictionary: return
	grid.update_title(str(item.Id), item.UserData)
	if favourites_only and item.UserData.get("IsFavorite", true) == false and str(item.Id) in grid.ids:
		_favourites_changed = true

func restore_updates() -> void:
	if _favourites_changed:
		refresh(search)
	elif resume_changed and library_id.is_empty() and search.is_empty():
		resume_changed = false
		_load_resume(generation)

func refresh_sort() -> void:
	for saved in navigation_states.values():
		saved.erase("scroll")
		saved.erase("count")
		saved.erase("grid_top")
	if library_id.is_empty() and search.is_empty(): return
	if collection_mode and not folder_path.is_empty(): return
	refresh(search)

func refresh(term: String = "", saved: Dictionary = {}) -> void:
	_update_path()
	_favourites_changed = false
	resume_changed = false
	_resume_row = null
	_resume_heading = null
	generation += 1
	var current := generation
	busy = true
	has_more = false
	restore_scroll = int(saved.get("scroll", -1))
	_saved_grid_top = int(saved.get("grid_top", -1))
	restore_count = int(saved.get("count", 0))
	scroll.scroll_vertical = 0
	search = term
	if field.text != term: field.text = term
	offset = 0
	grid = null
	for child in content.get_children():
		if child == content_header: continue
		content.remove_child(child)
		child.queue_free()
	status.emit("")
	loading_changed.emit(true)
	if term.is_empty() and library_id.is_empty(): _load_resume(current)
	busy = false
	await _more(current)

func _load_resume(current: int) -> void:
	_resume_request += 1
	var request := _resume_request
	var resume := await api.resume_items()
	if current != generation or request != _resume_request or not resume.ok: return
	var top := grid.position.y if grid and scroll.scroll_vertical >= grid.position.y and scroll.scroll_vertical > 0 else -1.0
	var position_before := scroll.scroll_vertical
	if _resume_row:
		for child in [_resume_heading, _resume_row]:
			content.remove_child(child)
			child.queue_free()
		_resume_row = null
		_resume_heading = null
	if not resume.data.get("Items", []).is_empty(): _show_resume(resume.data.Items)
	if top >= 0:
		await get_tree().process_frame
		await get_tree().process_frame
		if current == generation and request == _resume_request: scroll.scroll_vertical = position_before + roundi(grid.position.y - top)

func _show_resume(items: Array) -> void:
	var index := 1 if content.get_child_count() > 0 and content.get_child(0) is LibraryHero else 0
	_resume_heading = Widgets.label("Continue watching", content, Widgets.style.section_size)
	content.move_child(_resume_heading, index)
	_resume_row = _continue_watching(items)
	content.move_child(_resume_row, index + 1)
	if grid == null and restore_scroll < 0: loading_changed.emit(false)

func _more(current: int) -> void:
	if busy or current != generation: return
	busy = true
	retry_pending = false
	var result := await _fetch_page()
	if current != generation: return
	if not result.ok:
		busy = false
		retry_pending = true
		if offset == 0 or restore_scroll >= 0: loading_changed.emit(false)
		status.emit(result.error)
		var retry := Widgets.button("Retry", func(): pass, content)
		retry.pressed.connect(func():
			retry.queue_free()
			if offset == 0 or restore_scroll >= 0: loading_changed.emit(true)
			_more(current))
		return
	var items: Array = result.data.get("Items", [])
	var first_page := offset == 0
	if first_page: _start_grid(items)
	grid.append_items(items)
	offset = int(result.data.get("NextStartIndex", offset + items.size()))
	has_more = not items.is_empty() and offset < int(result.data.get("TotalRecordCount", offset))
	if first_page and restore_scroll < 0: loading_changed.emit(false)
	var noun := "items" if folder_mode or collection_mode else "titles"
	if collection_mode and folder_path.is_empty(): noun = "collections"
	var empty := "No favourites yet." if favourites_only and search.is_empty() else "No matching %s." % noun
	if collection_mode and search.is_empty():
		empty = "No collections yet." if folder_path.is_empty() else "No supported items in this collection."
	status.emit(empty if grid.visible and grid.cache.size() == 0 else "")
	await get_tree().process_frame
	await get_tree().process_frame
	if current != generation: return
	if restore_scroll >= 0 and (offset >= restore_count or not has_more):
		loading_changed.emit(false)
		while not scroll.is_visible_in_tree():
			await get_tree().process_frame
			if current != generation: return
		await get_tree().process_frame
		await get_tree().process_frame
		if current != generation: return
		if _saved_grid_top >= 0: restore_scroll += roundi(grid.position.y) - _saved_grid_top
		scroll.scroll_vertical = restore_scroll
		restore_scroll = -1
		restore_count = 0
	busy = false
	_check_more.call_deferred()

func _start_grid(items: Array) -> void:
	if show_hero and not favourites_only and not folder_mode and not collection_mode and search.is_empty():
		var candidates := items.filter(func(item: Dictionary): return item.get("Type", "") != "Photo")
		if not candidates.is_empty():
			var hero := LibraryHero.new()
			hero.item = _choose_hero(candidates)
			hero.artwork = artwork
			hero.chosen.connect(_chosen)
			content.add_child(hero)
			content.move_child(hero, 0)
	var title := "Recently Added" if library_id.is_empty() else folder_name()
	if collection_mode: title = ""
	if not search.is_empty(): title = "Search results"
	var show_section := not hide_empty_section or not items.is_empty() or not search.is_empty()
	if show_section and not title.is_empty(): Widgets.label(title, content, Widgets.style.section_size)
	grid = LibraryGrid.new()
	grid.visible = show_section
	grid.api = api
	grid.scroll = scroll
	grid.artwork = artwork
	grid.chosen.connect(_chosen)
	content.add_child(grid)

func _fetch_page() -> Dictionary:
	var restore_order := restore_scroll >= 0
	if favourites_only: return await api.favourites(search, offset, restore_order)
	if collection_mode: return await api.collection_items(search, offset, parent_id(), not folder_path.is_empty(), restore_order)
	if folder_mode: return await api.folder_items(search, offset, parent_id(), restore_order)
	return await api.library(search, offset, library_id, restore_order)

func _choose_hero(items: Array) -> Dictionary:
	var previous_id := str(previous_hero_ids.get(library_id, ""))
	var candidates := items.filter(func(item: Dictionary): return str(item.get("Id", "")) != previous_id)
	var chosen: Dictionary = (items if candidates.is_empty() else candidates).pick_random()
	previous_hero_ids[library_id] = str(chosen.get("Id", ""))
	return chosen

func _check_more() -> void:
	if busy or retry_pending or not has_more or not is_inside_tree(): return
	if restore_scroll >= 0:
		_more(generation)
		return
	var scrollbar := scroll.get_v_scroll_bar()
	var remaining := scrollbar.max_value - scrollbar.page - scrollbar.value
	if remaining <= LOAD_AHEAD_PIXELS:
		_more(generation)

func _continue_watching(items: Array) -> ScrollContainer:
	var row_scroll := ScrollContainer.new()
	row_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row_scroll.custom_minimum_size.y = MediaCard.CARD_HEIGHT
	content.add_child(row_scroll)
	var holder := HBoxContainer.new()
	holder.add_theme_constant_override("separation", Widgets.style.group_gap)
	row_scroll.add_child(holder)
	for item in items:
		var card := MediaCard.new()
		card.item = item
		card.artwork = artwork
		card.chosen.connect(_chosen)
		holder.add_child(card)
	return row_scroll
