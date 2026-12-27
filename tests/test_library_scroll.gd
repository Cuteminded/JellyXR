extends SceneTree

class FixtureApi extends JellyfinClient:
	var calls: Array = []
	var fail_next := false
	var total := 72
	var catalogs := 0
	var resume_calls := 0
	var resume_titles := [{"Id": "1", "Name": "Movie 1", "Type": "Movie"}]
	var saved_titles := [{"Id": "1", "Name": "Movie 1", "Type": "Movie"}]

	func resume_items() -> Dictionary:
		resume_calls += 1
		await get_tree().process_frame
		return {"ok": true, "data": {"Items": resume_titles}}

	func favourites(_search: String, _offset: int, _restore_order: bool = false) -> Dictionary:
		return {"ok": true, "data": {"Items": saved_titles, "TotalRecordCount": saved_titles.size()}}

	func set_watched(_id: String, watched: bool) -> Dictionary:
		resume_titles = []
		return {"ok": true, "data": {"Played": watched}}

	func _request_bytes(path: String, _method: HTTPClient.Method, _body: Dictionary) -> Dictionary:
		var items := []
		if "SortBy=Random" in path:
			catalogs += 1
			for index in range(total): items.append({"Id": str(index)})
			if catalogs % 2 == 0: items.reverse()
		else:
			for id in path.get_slice("Ids=", 1).get_slice("&", 0).uri_decode().split(","):
				items.append({"Id": id, "Name": "Movie " + id, "Type": "Movie"})
		return {"ok": true, "data": JSON.stringify({"Items": items}).to_utf8_buffer()}

	func library(term: String = "", start: int = 0, parent: String = "", restore_order: bool = false) -> Dictionary:
		if library_sort_by == "Random": return await super.library(term, start, parent, restore_order)
		calls.append([term, start, parent])
		await get_tree().process_frame
		if fail_next:
			fail_next = false
			return {"ok": false, "error": "Connection failed"}
		var items: Array = []
		for index in range(start, mini(start + 12, total)):
			items.append({"Id": str(index), "Name": "Movie %d" % index, "Type": "Movie"})
		return {"ok": true, "data": {"Items": items, "TotalRecordCount": total}}

	func folder_items(term: String = "", start: int = 0, parent: String = "", restore_order: bool = false) -> Dictionary:
		return await library(term, start, parent, restore_order)

	func extras(_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

	func details(id: String) -> Dictionary:
		await get_tree().process_frame
		return {"ok": true, "data": {"Id": id, "Name": "Movie", "Type": "Movie", "MediaSources": []}}

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func settle() -> void:
	for frame in range(60): await process_frame

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func load_and_scroll(view: LibraryView, position: int) -> void:
	while view.offset < 36:
		await view._more(view.generation)
	view.scroll.scroll_vertical = position
	await settle()

func check_settings_return(app: Node, api: FixtureApi, view: LibraryView) -> void:
	api.token = "fixture"
	var calls := api.calls.size()
	var grid := view.grid
	app.navigation.show_settings()
	app.navigation.restore_browsing_page()
	await settle()
	check(view.grid == grid and api.calls.size() == calls, "Unchanged sorting keeps the existing page")
	app.navigation.show_settings()
	app.settings.library_sort_by = "PremiereDate"
	app.settings.library_sort_order = "Descending"
	app.navigation.restore_browsing_page()
	await settle()
	check(api.library_sort_by == "PremiereDate" and api.library_sort_order == "Descending", "Returning applies both sorting preferences")
	check(api.calls.size() == calls + 1 and api.calls.back() == ["different", 0, "movies"], "Sorting reloads the active search once from the first page")
	app.navigation.show_settings()
	app.settings.library_sort_order = "Ascending"
	app.navigation.restore_browsing_page()
	await settle()
	check(api.library_sort_order == "Ascending" and api.calls.size() == calls + 2, "Changing only the sort direction also refreshes the library")

func check_random_return(app: Node, api: FixtureApi) -> void:
	app.settings.library_sort_by = "Random"
	app.navigation.open_library("movies", "Movies")
	await settle()
	var view: LibraryView = app.page.get_child(0)
	await load_and_scroll(view, 1500)
	var ids := view.grid.ids
	await app.navigation.details(view.grid.cache.items[28])
	app.page.get_child(0).back_button.pressed.emit()
	await settle()
	view = app.page.get_child(0)
	check(view.scroll.scroll_vertical == 1500 and view.grid.ids == ids, "Back restores the same randomly sorted movies at the saved position")
	check(api.catalogs == 1, "Back reuses the random catalog across pages")
	app.navigation.show_settings()
	app.settings.library_sort_order = "Descending"
	app.navigation.restore_browsing_page()
	await settle()
	check(api.catalogs == 1 and view.grid.ids == ids and view.scroll.scroll_vertical == 1500, "Changing direction does not reshuffle Random")
	view.refresh()
	await settle()
	check(api.catalogs == 2 and view.grid.ids[0] == str(api.total - 1), "Refreshing requests a new shuffle")
	app.navigation.open_library("movies", "Movies")
	await settle()
	check(api.catalogs == 3 and app.page.get_child(0).grid.ids[0] == "0", "Reopening from the sidebar requests a new shuffle")
	app.settings.library_sort_by = "SortName"

func check_home_return(app: Node, api: FixtureApi) -> void:
	app.navigation.open_library("", "Home")
	await settle()
	var library: LibraryView = app.page.get_child(0)
	var grid := library.grid
	var calls := api.calls.size()
	await app.navigation.details(api.resume_titles[0])
	app.page.get_child(0).back_button.pressed.emit()
	check(api.resume_calls == 1, "Opening details alone does not refetch Continue watching")
	await app.navigation.details(api.resume_titles[0])
	app.page.get_child(0).watched_control.button.pressed.emit()
	app.page.get_child(0).back_button.pressed.emit()
	await settle()
	check(library.grid == grid and api.calls.size() == calls, "A watched change keeps Recently Added intact")
	check(api.resume_calls == 2 and library.content.get_child(1).text == "Recently Added", "A watched change refreshes only the resume row and removes it when empty")
	app.navigation.open_library(UiShell.FAVOURITES_ID, UiShell.FAVOURITES_TITLE)
	await settle()
	await app.navigation.details(api.saved_titles[0])
	api.saved_titles = []
	app.page.get_child(0).item.UserData = {"IsFavorite": false}
	app.page.get_child(0).back_button.pressed.emit()
	await settle()
	check(app.page.get_child(0).grid.ids.is_empty(), "A removed favourite disappears when the library returns")

func run_checks() -> void:
	root.size = ViewingWorld.MENU_SIZE
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	app.settings.library_sort_by = "SortName"
	app.shell.content_reveal_delay = 0.0
	app.api.queue_free()
	var api := FixtureApi.new()
	app.add_child(api)
	app.api = api
	app.navigation.libraries_loaded = true
	app.shell.set_libraries([{"Id": "movies", "Name": "Movies", "CollectionType": "movies"}])
	app.navigation.open_library("movies", "Movies")
	await settle()
	var view: LibraryView = app.page.get_child(0)
	view.field.text = "movie"
	view.refresh("movie")
	await settle()
	await load_and_scroll(view, 1500)
	var saved_scroll := view.scroll.scroll_vertical
	var saved_count := view.offset
	var saved_grid := view.grid
	var calls := api.calls.size()
	var card: MediaCard = saved_grid.get_child(0)
	var selected := int(card.item.Id)
	check(saved_scroll == 1500, "The fixture scrolls beyond the first page")
	await app.navigation.details(card.item)
	check(app.page.get_child(0) is DetailsView, "Selecting a movie opens details")
	check(app.page.get_child(0).artwork == view.artwork, "Library and details share the same session artwork loader")
	app.page.get_child(0).item.UserData = {"Played": true, "PlayedPercentage": 35}
	app.shell.content_reveal_delay = 0.4
	app.page.get_child(0).back_button.pressed.emit()
	check(app.page.get_child(0) == view and app.shell.main_content.visible, "Returning to the existing library requires no loading screen")
	await create_timer(0.5).timeout
	await settle()
	app.shell.content_reveal_delay = 0.0
	view = app.page.get_child(0)
	check(view.search == "movie" and view.field.text == "movie", "Returning from details restores the search and its input")
	check(view.grid == saved_grid and api.calls.size() == calls, "Back does not fetch any of the loaded pages again")
	check(view.offset == saved_count and view.scroll.scroll_vertical == saved_scroll, "Back keeps the loaded pages and exact scroll position")
	check(view.grid.cache.items[selected].UserData.Played, "Back updates the cached watched state")
	check(card.watched_badge.visible and card.progress.value == 35, "The existing card reflects the updated watched badge and progress")
	await app.navigation.details({"Id": "20", "Type": "Movie"})
	api.fail_next = true
	app.navigation.open_library("movies", "Movies", [], app.navigation.library_navigation_states)
	await settle()
	view = app.page.get_child(0)
	view.content.get_child(0).pressed.emit()
	await settle()
	check(view.scroll.scroll_vertical == saved_scroll, "A failed return request preserves the saved position through Retry")
	view.refresh("different")
	await settle()
	check(view.scroll.scroll_vertical == 0, "A new search starts at the top")
	await check_settings_return(app, api, view)
	app.navigation.open_library("movies", "Movies")
	await settle()
	view = app.page.get_child(0)
	check(view.search.is_empty() and view.scroll.scroll_vertical == 0, "Sidebar navigation starts a fresh library visit")
	await check_random_return(app, api)
	await check_home_return(app, api)
	app.shell.set_libraries([{"Id": "folders", "Name": "Videos", "CollectionType": "homevideos"}])
	app.navigation.open_library("folders", "Videos")
	await settle()
	view = app.page.get_child(0)
	await load_and_scroll(view, 1300)
	var root_scroll := view.scroll.scroll_vertical
	view._chosen({"Id": "child", "Name": "Child", "Type": "Folder"})
	await settle()
	check(view.scroll.scroll_vertical == 0, "Opening an unvisited folder starts at the top")
	await load_and_scroll(view, 1700)
	var child_scroll := view.scroll.scroll_vertical
	view._chosen({"Id": "nested", "Name": "Nested", "Type": "Folder"})
	await settle()
	view.go_up()
	await settle()
	check(view.scroll.scroll_vertical == child_scroll, "Going up from a nested folder restores its parent's scroll position")
	await app.navigation.details({"Id": "20", "Type": "Movie"})
	app.navigation.show_library()
	await settle()
	view = app.page.get_child(0)
	check(view.parent_id() == "child" and view.scroll.scroll_vertical == child_scroll, "Returning from details inside a folder restores that folder and position")
	view.go_up()
	await settle()
	check(view.parent_id() == "folders" and view.scroll.scroll_vertical == root_scroll, "The library root position survives nested folders and a detail page")
	view._chosen({"Id": "child", "Name": "Child", "Type": "Folder"})
	view.refresh("new search")
	await settle()
	check(view.search == "new search" and view.scroll.scroll_vertical == 0, "A new search cancels pending scroll restoration")
	api.total = 2
	view.go_up()
	await settle()
	check(not view.busy and view.restore_scroll == -1, "A shortened library finishes restoration even when the old position no longer exists")
	app.queue_free()
	await process_frame
	print("Library scroll failures: ", failures)
	quit(1 if failures else 0)
