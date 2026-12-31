class_name SeriesBrowser
extends VBoxContainer

signal play_requested(item: Dictionary)
signal version_requested(item: Dictionary)
signal section_changed

const EpisodeList = preload("res://scripts/ui/episode_list.gd")

var api: JellyfinClient
var artwork: ArtworkLoader
var scroll: ScrollContainer
var series_id := ""
var series_item: Dictionary = {}
var season_grid: HFlowContainer
var season_section: VBoxContainer
var episode_section: VBoxContainer
var episode_list: EpisodeList
var episode_status: VBoxContainer
var episode_heading: Label
var season_description: Label
var all_seasons_button: Button
var generation := 0
var selected_season: Dictionary = {}
var navigation_host: HBoxContainer
var navigation: HBoxContainer
var watched_host: VBoxContainer
var watched_control: VBoxContainer
var next_up_section: VBoxContainer
var next_up_list: VBoxContainer
var extras_view: VBoxContainer
var _can_load_more := false
var _episode_total := 0
var _unplayed := -1

func _ready() -> void:
	add_theme_constant_override("separation", Widgets.style.page_gap)
	next_up_section = VBoxContainer.new()
	next_up_section.add_theme_constant_override("separation", Widgets.style.group_gap)
	add_child(next_up_section)
	Widgets.label("Next Up", next_up_section, Widgets.style.section_size)
	next_up_list = VBoxContainer.new()
	next_up_section.add_child(next_up_list)
	next_up_section.hide()
	season_section = VBoxContainer.new()
	season_section.add_theme_constant_override("separation", Widgets.style.group_gap)
	add_child(season_section)
	Widgets.label("Seasons", season_section, Widgets.style.section_size)
	season_grid = HFlowContainer.new()
	season_grid.add_theme_constant_override("h_separation", Widgets.style.group_gap)
	season_grid.add_theme_constant_override("v_separation", Widgets.style.group_gap)
	season_section.add_child(season_grid)
	episode_section = VBoxContainer.new()
	episode_section.add_theme_constant_override("separation", Widgets.style.group_gap)
	add_child(episode_section)
	navigation = HBoxContainer.new()
	navigation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	navigation.add_theme_constant_override("separation", Widgets.style.control_gap)
	(navigation_host if navigation_host != null else self).add_child(navigation)
	all_seasons_button = Widgets.button("All seasons", _show_seasons, navigation)
	all_seasons_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	navigation.add_child(spacer)
	watched_host = VBoxContainer.new()
	navigation.add_child(watched_host)
	navigation.hide()
	episode_heading = _label("", episode_section, Widgets.style.section_size)
	season_description = _label("", episode_section)
	_build_episode_list()
	episode_section.hide()
	if selected_season.is_empty(): load_seasons()
	else: open_season(selected_season)

func _build_episode_list() -> void:
	episode_list = EpisodeList.new()
	episode_list.api = api
	episode_list.artwork = artwork
	episode_list.scroll = scroll
	episode_list.chosen.connect(play_requested.emit)
	episode_list.version_requested.connect(version_requested.emit)
	episode_list.watched_changed.connect(_episode_watched_changed)
	episode_list.near_end.connect(_load_more)
	episode_list.reload_requested.connect(_reload_episodes)
	episode_section.add_child(episode_list)
	episode_status = VBoxContainer.new()
	episode_section.add_child(episode_status)

func load_seasons() -> void:
	generation += 1
	var current := generation
	_load_next_up(current)
	if series_item.is_empty(): series_item = {"Id": series_id, "Type": "Series"}
	all_seasons_button.hide()
	_set_watched_control(series_item, _series_watched_changed.bind(current), "Applies to every episode in every season of this series.")
	_clear(season_grid)
	_label("Loading seasons...", season_grid)
	var result := await api.seasons(series_id)
	if not _current(current): return
	_clear(season_grid)
	if not result.ok:
		_label("Could not load seasons.", season_grid)
		Widgets.button("Retry seasons", load_seasons, season_grid)
		return
	var seasons: Array = result.data.get("Items", [])
	var all_watched := not seasons.is_empty()
	for season in seasons:
		var user: Dictionary = season.get("UserData", {}) if season.get("UserData") else {}
		all_watched = all_watched and bool(user.get("Played", false))
	var series_user: Dictionary = series_item.get("UserData", {}) if series_item.get("UserData") else {}
	series_user["Played"] = all_watched
	series_item["UserData"] = series_user
	watched_control._refresh()
	watched_control.button.disabled = seasons.is_empty()
	if seasons.is_empty():
		_label("No seasons available.", season_grid)
	for season in seasons:
		var card := MediaCard.new()
		card.item = season
		card.artwork = artwork
		card.chosen.connect(open_season)
		season_grid.add_child(card)

func _load_next_up(current: int) -> void:
	next_up_section.hide()
	_clear(next_up_list)
	var result := await api.next_up(series_id)
	if not _current(current): return
	if not result.ok:
		next_up_section.show()
		_label("Could not load the next episode.", next_up_list)
		Widgets.button("Retry Next Up", _load_next_up.bind(current), next_up_list)
		return
	var items: Array = result.data.get("Items", [])
	if items.is_empty(): return
	var card := EpisodeCard.new()
	card.item = items[0].duplicate(true)
	card.item["Type"] = "Episode"
	card.item["SeriesId"] = series_id
	card.artwork = artwork
	card.api = api
	card.chosen.connect(func(chosen: Dictionary): play_requested.emit(chosen))
	card.version_requested.connect(func(chosen: Dictionary): version_requested.emit(chosen))
	next_up_list.add_child(card)
	card.watched_control.changed.connect(load_seasons)
	next_up_section.show()

func open_season(season: Dictionary) -> void:
	selected_season = season.duplicate(true)
	generation += 1
	var current := generation
	next_up_section.hide()
	season_section.hide()
	episode_section.show()
	all_seasons_button.show()
	_set_watched_control(selected_season, _season_watched_changed.bind(current), "Applies to every episode in this season.")
	all_seasons_button.grab_focus()
	episode_heading.text = str(season.get("Name", "Season")) + " episodes"
	season_description.text = str(season.get("Overview") if season.get("Overview") else "")
	season_description.visible = not season_description.text.is_empty()
	_clear_episodes()
	var user: Dictionary = season.get("UserData") if season.get("UserData") else {}
	_unplayed = int(user.UnplayedItemCount) if user.get("UnplayedItemCount") != null else -1
	if user.get("Played", false): _unplayed = 0
	_load_season_extras()
	section_changed.emit()
	await _load_episodes(current)

func _load_more() -> void:
	if _can_load_more: _load_episodes(generation)

func _reload_episodes(offset: int) -> void:
	var current := generation
	var result := await api.episodes(series_id, str(selected_season.Id), offset)
	if not _current(current): return
	episode_list.finish_reload(offset, _episode_page(result) if result.ok else [])
	_refresh_season_watched()

func _load_episodes(current: int) -> void:
	if not _current(current): return
	_can_load_more = false
	var offset := episode_list.cache.size()
	var season_id := str(selected_season.Id)
	_clear(episode_status)
	episode_status.show()
	_label("Loading episodes...", episode_status)
	var result := await api.episodes(series_id, season_id, offset)
	if not _current(current): return
	_clear(episode_status)
	if not result.ok:
		_label("Could not load episodes.", episode_status)
		Widgets.button("Retry episodes", _load_episodes.bind(current), episode_status)
		return
	var page := _episode_page(result)
	if not page.is_empty():
		episode_list.append_items(page)
		episode_list.show()
	var count := offset + page.size()
	_episode_total = int(result.data.get("TotalRecordCount", count))
	_can_load_more = not page.is_empty() and count < _episode_total
	episode_status.visible = count == 0
	if episode_status.visible: _label("No episodes available in this season.", episode_status)
	_refresh_season_watched()
	if offset == 0: section_changed.emit()

func _episode_page(result: Dictionary) -> Array:
	var page: Array = result.data.get("Items", [])
	for episode in page:
		episode["Type"] = "Episode"
		episode["SeriesId"] = series_id
		episode["SeasonId"] = str(selected_season.Id)
		if episode.get("ParentIndexNumber") == null:
			episode["ParentIndexNumber"] = selected_season.get("IndexNumber")
	return page

func _clear_episodes() -> void:
	_can_load_more = false
	episode_list.clear()
	episode_list.hide()
	_clear(episode_status)
	if is_instance_valid(extras_view):
		episode_section.remove_child(extras_view)
		extras_view.queue_free()
		extras_view = null

func _load_season_extras() -> void:
	extras_view = preload("res://scripts/ui/extras_view.gd").new()
	extras_view.api = api
	extras_view.artwork = artwork
	extras_view.item_id = str(selected_season.Id)
	extras_view.return_item = series_item if not series_item.is_empty() else {"Id": series_id}
	extras_view.return_season = selected_season
	extras_view.play_requested.connect(func(extra: Dictionary): play_requested.emit(extra))
	extras_view.version_requested.connect(func(extra: Dictionary): version_requested.emit(extra))
	episode_section.add_child(extras_view)

func _episode_watched_changed(episode: Dictionary) -> void:
	if _unplayed >= 0:
		_unplayed = maxi(0, _unplayed + (-1 if episode.UserData.Played else 1))
	_refresh_season_watched()

func _refresh_season_watched() -> void:
	if watched_control.busy: return
	var played := episode_list.cache.played
	var complete := played.size() >= _episode_total
	if not selected_season.get("UserData"): selected_season["UserData"] = {}
	selected_season.UserData["Played"] = not played.is_empty() and (complete or _unplayed == 0) and not played.has(0)
	watched_control._refresh()
	watched_control.button.disabled = played.is_empty()

func _set_watched_control(item: Dictionary, action: Callable, tooltip: String) -> void:
	navigation.show()
	_clear(watched_host)
	watched_control = preload("res://scripts/ui/watched_control.gd").new()
	watched_control.api = api
	watched_control.item = item
	watched_control.changed.connect(action)
	watched_host.add_child(watched_control)
	watched_control.button.disabled = true
	watched_control.button.tooltip_text = tooltip

func _series_watched_changed(current: int) -> void:
	if not _current(current): return
	await load_seasons()
	if _current(current + 1): watched_control.button.grab_focus()

func _season_watched_changed(current: int) -> void:
	if not _current(current): return
	await open_season(selected_season)
	if _current(current + 1) and not selected_season.is_empty():
		watched_control.button.grab_focus()

func _show_seasons() -> void:
	selected_season = {}
	generation += 1
	episode_section.hide()
	_clear_episodes()
	navigation.hide()
	season_section.show()
	section_changed.emit()
	load_seasons()
	if season_grid.get_child_count() > 0:
		var first := season_grid.get_child(0) as Control
		if first and first.focus_mode != Control.FOCUS_NONE: first.grab_focus()

func _current(current: int) -> bool:
	return current == generation and is_inside_tree()

func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _label(value: String, parent: Node, font_size: int = Widgets.style.body_size) -> Label:
	var label := Widgets.label(value, parent, font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label
