extends RefCounted

signal page_cleared
signal browsing_requested
signal libraries_changed(views: Array)
signal photo_requested(item: Dictionary)
signal play_requested(item: Dictionary, from_start: bool)
signal settings_opened(view: SettingsView)

const PersonView = preload("res://scripts/ui/person_view.gd")
const DownloadsView = preload("res://scripts/ui/downloads_view.gd")
const MAX_CACHED_CREDIT_PAGES := 2

var api: JellyfinClient
var settings: JellyXRSettings
var shell: UiShell
var viewport: SubViewport
var panel: MeshInstance3D
var keyboard: VRKeyboard
var page: VBoxContainer
var libraries_loaded := false
var closing := false
var library_generation := 0
var library_results: Dictionary = {}
var library_folder_path: Array = []
var library_navigation_states: Dictionary = {}
var _saved_library: LibraryView
var _library_status := ""
var page_generation := 0
var browsing_return_page: Control
var browsing_return_heading := ""
var browsing_return_status := ""
var credit_history: Array[Dictionary] = []

func setup(ui: UiShell, menu: MeshInstance3D, input: VRKeyboard) -> void:
	shell = ui
	panel = menu
	keyboard = input
	page = ui.page
	viewport = ui.get_viewport()
	shell.navigate.connect(open_library)
	shell.screen_settings.connect(show_settings)
	shell.return_from_settings.connect(restore_browsing_page)

func reset_history() -> void:
	_discard_library()
	clear_credit_history()
	library_navigation_states.clear()
	library_folder_path.clear()

func begin_shutdown() -> bool:
	if closing: return false
	closing = true
	shell.set_signed_in(false)
	clear_page()
	reset_history()
	library_generation += 1
	libraries_loaded = false
	set_library_results({})
	shell.selected_id = ""
	return true

func clear_page(keep_browsing_return: bool = false) -> void:
	shell.set_content_loading(false)
	if not keep_browsing_return and is_instance_valid(browsing_return_page):
		browsing_return_page.queue_free()
		browsing_return_page = null
	shell.set_settings_mode(false)
	page_generation += 1
	page_cleared.emit()
	shell.heading.show()
	browsing_requested.emit()
	keyboard.hide()
	for child in page.get_children():
		if child is DetailsView and is_instance_valid(_saved_library):
			_saved_library.update_title(child.item)
		page.remove_child(child)
		child.queue_free()

func _discard_library() -> void:
	if is_instance_valid(_saved_library): _saved_library.queue_free()
	_saved_library = null
	_library_status = ""

func mark_resume_changed() -> void:
	if is_instance_valid(_saved_library): _saved_library.resume_changed = true

func show_library() -> void:
	if closing: return
	if is_instance_valid(_saved_library):
		_restore_library()
		return
	if browsing_return_page is LibraryView and browsing_return_page is not PersonView:
		restore_browsing_page()
		return
	if page.get_child_count() == 1 and page.get_child(0) is LibraryView and page.get_child(0) is not PersonView:
		page_generation += 1
		shell.set_content_loading(false)
		shell.set_status(_library_status)
		browsing_requested.emit()
		keyboard.hide()
		return
	var title := "Home"
	if shell.selected_id == UiShell.FAVOURITES_ID: title = UiShell.FAVOURITES_TITLE
	if shell.buttons.has(shell.selected_id): title = shell.buttons[shell.selected_id].text
	open_library(shell.selected_id, title, library_folder_path.duplicate(true), library_navigation_states)

func _restore_library() -> void:
	clear_credit_history()
	clear_page()
	var library := _saved_library
	_saved_library = null
	library.reparent(page)
	library.show()
	shell.heading.text = library.library_name
	shell.set_status(_library_status)
	if _sync_library_sort(): library.refresh_sort()
	library.restore_updates()

func open_library(id: String, title: String, folder_path: Array = [], navigation_states: Dictionary = {}) -> void:
	if closing: return
	_discard_library()
	if id == UiShell.DOWNLOADS_ID:
		_show_downloads()
		return
	clear_credit_history()
	library_navigation_states = navigation_states.duplicate(true)
	clear_page()
	var loading_page := {"generation": page_generation}
	shell.set_signed_in(true)
	shell.select(id, title)
	var library := LibraryView.new()
	library.api = api
	library.library_id = id
	library.library_name = title
	library.favourites_only = id == UiShell.FAVOURITES_ID
	var library_type: String = shell.library_types.get(id, "")
	library.collection_mode = library_type == "boxsets"
	library.folder_mode = library_type in ["homevideos", "musicvideos", "photos"]
	library_folder_path = folder_path.duplicate(true)
	library.folder_path = library_folder_path.duplicate(true)
	library.navigation_states = library_navigation_states.duplicate(true)
	library.folder_changed.connect(func(path: Array): library_folder_path = path)
	_sync_library_sort()
	library.size_flags_vertical = Control.SIZE_EXPAND_FILL
	library.status.connect(func(message: String):
		if library.get_parent() != page and library != _saved_library and library != browsing_return_page: return
		_library_status = message
		if library == browsing_return_page:
			browsing_return_status = message
		elif library.get_parent() == page:
			shell.set_status(message))
	library.loading_changed.connect(func(loading: bool):
		if library.get_parent() != page: return
		if loading: loading_page.generation = page_generation
		if loading_page.generation != page_generation: return
		if loading: shell.set_content_loading(true)
		else: shell.finish_content_loading())
	library.selected.connect(details)
	page.add_child(library)
	library.field.focus_entered.connect(func(): keyboard.edit.call_deferred(library.field, VRKeyboard.FieldType.SEARCH))
	if not libraries_loaded: load_libraries()

func _show_downloads() -> void:
	if api.token.is_empty() or not shell.signed_in: return
	clear_credit_history()
	clear_page()
	shell.select(UiShell.DOWNLOADS_ID, UiShell.DOWNLOADS_TITLE)
	shell.set_status("")
	page.add_child(DownloadsView.new())

func load_libraries() -> void:
	if closing: return
	libraries_loaded = true
	library_generation += 1
	var generation := library_generation
	shell.clear_libraries()
	Widgets.label("Loading...", shell.libraries, Widgets.style.small_size)
	set_library_results({})
	var result := await api.views()
	if generation != library_generation: return
	if result.ok:
		shell.set_libraries(result.data.get("Items", []), settings)
	else:
		shell.clear_libraries()
		Widgets.label("Could not load libraries", shell.libraries, Widgets.style.small_size)
		Widgets.button("Retry libraries", load_libraries, shell.libraries).add_theme_font_size_override("font_size", Widgets.style.small_size)
	set_library_results(result)

func set_library_results(result: Dictionary) -> void:
	library_results = result
	libraries_changed.emit(result.get("data", {}).get("Items", []) if result.get("ok", false) else [])
	for child in page.get_children():
		if child is SettingsView: child.set_library_results(result)

func details(item: Dictionary, season: Dictionary = {}) -> void:
	if closing: return
	var person_page: LibraryView
	var library: LibraryView
	for child in page.get_children():
		if child is PersonView:
			person_page = child
		elif child is LibraryView:
			library = child
			library_navigation_states = child.save_navigation_state()
	if item.get("Type", "") == "Photo":
		photo_requested.emit(item)
		return
	var detail := await _load_details(item.Id)
	if detail.is_empty(): return
	if is_instance_valid(person_page): _remember_credit_page(person_page)
	if is_instance_valid(library):
		_saved_library = library
		library.hide()
		library.reparent(viewport)
	clear_page()
	shell.set_content_loading(true)
	_add_details(detail, season)
	shell.set_status("")
	shell.finish_content_loading()

func _load_details(id: String) -> Dictionary:
	page_generation += 1
	var current := page_generation
	shell.set_status("")
	shell.set_content_loading(true)
	var result := await api.details(id)
	if current != page_generation: return {}
	if not result.ok or result.data.is_empty():
		shell.set_content_loading(false)
		shell.set_status(result.get("error", "Could not load details."))
		return {}
	return result.data

func _add_details(detail: Dictionary, season: Dictionary, scroll := Vector2i(-1, -1)) -> void:
	var view := DetailsView.new()
	view.item = detail
	view.api = api
	view.initial_season = season
	view.initial_scroll = scroll
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.play_requested.connect(play_requested.emit.bind(false))
	view.play_from_start_requested.connect(play_requested.emit.bind(true))
	view.version_requested.connect(choose_media_version)
	view.back_requested.connect(_back_from_title)
	view.person_requested.connect(_show_person.bind(view))
	page.add_child(view)
	if view.watched_control: view.watched_control.changed.connect(mark_resume_changed)
	if not credit_history.is_empty(): view.back_button.text = "Back to person"

func _show_person(person: Dictionary, source: DetailsView) -> void:
	if source.get_parent() != page or not person.get("Id"): return
	_remember_credit_page(source)
	clear_page()
	_add_person(person, str(source.item.Id))

func _add_person(person: Dictionary, excluded_title_id: String, navigation_states: Dictionary = {}) -> void:
	var view := PersonView.new()
	view.api = api
	view.person = person
	view.excluded_title_id = excluded_title_id
	view.navigation_states = navigation_states
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.back_requested.connect(_restore_credit_page)
	view.selected.connect(details)
	shell.set_status("")
	page.add_child(view)
	view.field.focus_entered.connect(func(): keyboard.edit.call_deferred(view.field, VRKeyboard.FieldType.SEARCH))
	view.back_button.grab_focus.call_deferred()

func _remember_credit_page(view: Control) -> void:
	var entry := {
		"view": view,
		"focus": viewport.gui_get_focus_owner(),
		"heading": shell.heading.text,
		"status": shell.status.text,
	}
	if view is PersonView:
		entry.person = view.person
		entry.excluded_title_id = view.excluded_title_id
		entry.navigation_states = view.save_navigation_state()
	elif view is DetailsView:
		entry.title_id = view.item.Id
		entry.season = view.series_browser.selected_season if view.series_browser else {}
		entry.scroll = view.credit_scroll_position()
	credit_history.append(entry)
	view.hide()
	view.reparent(viewport)
	if credit_history.size() > MAX_CACHED_CREDIT_PAGES:
		_release_credit_view(credit_history[-MAX_CACHED_CREDIT_PAGES - 1])

func _release_credit_view(entry: Dictionary) -> void:
	if not entry.has("view"): return
	entry.view.queue_free()
	entry.erase("view")
	entry.erase("focus")

func _back_from_title() -> void:
	if credit_history.is_empty():
		show_library()
	else:
		_restore_credit_page()

func _restore_credit_page() -> void:
	if closing or credit_history.is_empty(): return
	var previous: Dictionary = credit_history.back()
	var detail := {}
	if not previous.has("view") and previous.has("title_id"):
		detail = await _load_details(previous.title_id)
		if detail.is_empty(): return
	credit_history.pop_back()
	clear_page()
	if previous.has("view"):
		var view: Control = previous.view
		view.reparent(page)
		view.show()
		var focus: Control = previous.focus
		if is_instance_valid(focus) and view.is_ancestor_of(focus): focus.grab_focus.call_deferred()
	elif previous.has("person"):
		_add_person(previous.person, previous.excluded_title_id, previous.navigation_states)
	else:
		_add_details(detail, previous.season, previous.scroll)
	shell.heading.text = previous.heading
	shell.set_status(previous.status)

func clear_credit_history() -> void:
	for entry in credit_history: _release_credit_view(entry)
	credit_history.clear()

func choose_media_version(item: Dictionary) -> void:
	if closing: return
	var sources: Array = item.get("MediaSources", []) if item.get("MediaSources") else []
	clear_page()
	shell.heading.text = "Playback"
	panel.show()
	Widgets.button("Back to details", details.bind(item.get("ExtraReturnItem", item), item.get("ExtraReturnSeason", {})), page)
	var title := Widgets.label("Choose a version", page, Widgets.style.media_title_size)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var name_label := Widgets.label(DetailsMetadata.title(item), page, Widgets.style.panel_title_size)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	page.add_child(scroll)
	var choices := VBoxContainer.new()
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choices.add_theme_constant_override("separation", Widgets.style.control_gap)
	scroll.add_child(choices)
	for index in range(sources.size()):
		var source: Dictionary = sources[index]
		var selected := item.duplicate(true)
		selected["SelectedMediaSourceId"] = str(source.get("Id", ""))
		var label := str(source.get("Name", "")) if source.get("Name") else "Version %d" % (index + 1)
		var button := Widgets.button(label, play_requested.emit.bind(selected, false), choices)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.disabled = selected.SelectedMediaSourceId.is_empty()
		if index == 0: button.grab_focus.call_deferred()
	shell.set_status("")

func return_to_title(item: Dictionary, refresh: bool = false) -> void:
	if closing: return
	shell.set_content_loading(false)
	if refresh: panel.show()
	if is_instance_valid(browsing_return_page): restore_browsing_page()
	if item.is_empty():
		show_library()
		return
	if item.has("ExtraReturnItem"):
		await details(item.ExtraReturnItem, item.get("ExtraReturnSeason", {}))
		return
	var target_id := str(item.get("SeriesId", "")) if item.get("Type", "") == "Episode" else str(item.Id)
	if item.has("MovieParentId"): target_id = str(item.MovieParentId)
	if target_id.is_empty(): target_id = str(item.Id)
	var season: Dictionary = {}
	if item.get("Type", "") == "Episode" and item.get("SeasonId"):
		season = {"Id": item.SeasonId, "Name": "Season %d" % int(item.get("ParentIndexNumber", 0)), "IndexNumber": item.get("ParentIndexNumber")}
	for child in page.get_children():
		if not refresh and child is DetailsView and str(child.item.Id) == target_id:
			page_generation += 1
			browsing_requested.emit()
			keyboard.hide()
			if child.series_browser and not season.is_empty() and str(child.series_browser.selected_season.get("Id", "")) != str(season.Id):
				child.series_browser.open_season(season)
			return
	await details({"Id": target_id}, season)

func settings_open() -> bool:
	return page.get_children().any(func(child: Node): return child is SettingsView)

func show_settings(section: int = 0) -> void:
	if api.token.is_empty() or not shell.signed_in: return
	_preserve_browsing_page()
	panel.show()
	shell.heading.text = "Settings"
	shell.set_settings_mode(true)
	var view := SettingsView.new()
	view.navigation_host = shell.settings_navigation
	view.settings = settings
	view.library_results = library_results
	view.library_changed.connect(shell.refresh_library_visibility.bind(settings))
	view.retry_libraries_requested.connect(load_libraries)
	view.api = api
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_opened.emit(view)
	shell.set_status("")
	view.status.connect(shell.set_status)
	page.add_child(view)
	if section != 0: view._show_section(section)

func _preserve_browsing_page() -> void:
	for child in page.get_children():
		if child is LibraryView or child is DetailsView:
			browsing_return_page = child
			browsing_return_heading = shell.heading.text
			browsing_return_status = shell.status.text
			child.hide()
			child.reparent(viewport)
	clear_page(true)

func _sync_library_sort() -> bool:
	var changed := api.library_sort_by != settings.library_sort_by or (settings.library_sort_by != "Random" and api.library_sort_order != settings.library_sort_order)
	api.library_sort_by = settings.library_sort_by
	api.library_sort_order = settings.library_sort_order
	return changed

func restore_browsing_page() -> void:
	if not is_instance_valid(browsing_return_page):
		show_library()
		return
	var previous := browsing_return_page
	browsing_return_page = null
	clear_page()
	previous.reparent(page)
	previous.show()
	shell.heading.text = browsing_return_heading
	shell.set_status(browsing_return_status)
	panel.show()
	if previous is LibraryView and previous is not PersonView and _sync_library_sort():
		previous.refresh_sort()
