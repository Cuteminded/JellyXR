extends SceneTree

class FixtureApi extends JellyfinClient:
	const MOVIE := {"Id": "movie", "Name": "First adventure", "Type": "Movie"}
	const PHOTO := {"Id": "photo", "Name": "Behind the scenes", "Type": "Photo"}
	var calls: Array = []

	func views() -> Dictionary:
		return {"ok": true, "data": {"Items": [{"Id": "collections", "Name": "Collections", "CollectionType": "boxsets"}]}}

	func collection_items(search: String, offset: int, parent_id: String, inside_collection: bool, _restore_order: bool = false) -> Dictionary:
		calls.append([search, offset, parent_id, inside_collection])
		var items: Array = []
		var total := 0
		match parent_id:
			"collections":
				items = [{"Id": "adventure", "Name": "Adventure films", "Type": "BoxSet"}]
				total = 1
			"adventure":
				items = [MOVIE, {"Id": "sequel", "Name": "Sequels", "Type": "BoxSet"}] if offset == 0 else [PHOTO]
				total = 3
		return {"ok": true, "data": {"Items": items, "TotalRecordCount": total}}

	func details(id: String) -> Dictionary:
		return {"ok": id == MOVIE.Id, "data": MOVIE}

	func extras(_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

class FixtureSessionStore extends SessionStore:
	func load_session() -> Dictionary:
		return {}

class FixtureMemberRequests extends JellyfinClient:
	var paths: Array[String] = []

	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, _body: Dictionary = {}) -> Dictionary:
		paths.append(path)
		var items := [{"Id": "album", "Type": "MusicAlbum", "Name": "Adventure soundtrack"}, {"Id": "other", "Type": "Movie", "Name": "Other film"}]
		if "StartIndex=2" in path: items = [FixtureApi.MOVIE]
		return {"ok": true, "data": {"Items": items, "TotalRecordCount": 3}}

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	root.size = ViewingWorld.MENU_SIZE
	var requests := FixtureMemberRequests.new()
	var matches := await requests.collection_items("ADVENTURE", 0, "box set", true)
	assert(matches.data.Items == [FixtureApi.MOVIE] and matches.data.NextStartIndex == 3, "Searching skips pages without supported matches and advances by the raw member count")
	assert(requests.paths.size() == 2 and "ParentId=box%20set" in requests.paths.back() and "StartIndex=2" in requests.paths.back())
	requests.free()
	var app: Node = load("res://scenes/main.tscn").instantiate()
	var api := FixtureApi.new()
	app.api.free()
	app.api = api
	app.auth.session_store = FixtureSessionStore.new()
	root.add_child(app)
	app.set_process(false)
	await app.navigation.load_libraries()
	app.shell.buttons["collections"].pressed.emit()
	var library: LibraryView = app.page.get_child(0)
	assert(library.collection_mode and library.parent_id() == "collections")
	assert(library.grid.get_child(0).accessibility_name == "Adventure films, collection")
	library.refresh("adventure")
	assert(api.calls.back() == ["adventure", 0, "collections", false])
	library.grid.get_child(0).pressed.emit()
	assert(api.calls.back() == ["", 0, "adventure", true])
	assert(library.path_label.text == "Collections / Adventure films")
	library.refresh("first")
	library.grid.get_child(0).pressed.emit()
	var details: DetailsView = app.page.get_child(0)
	assert(details.item.Id == "movie" and details.play_button.text == "Play movie")
	details.back_button.pressed.emit()
	library = app.page.get_child(0)
	assert(library.parent_id() == "adventure" and library.field.text == "first", "Back from a title restores the collection and search")
	var photos := PhotoSequence.new()
	photos.capture(library, FixtureApi.PHOTO)
	photos.items = [{"Id": "previous", "Type": "Photo"}]
	photos.offset = 2
	photos.has_more = true
	assert((await photos.step(1, api)).item.Id == "photo" and api.calls.back() == ["first", 2, "adventure", true], "Photo pagination stays inside the collection")
	library.grid.get_child(1).pressed.emit()
	assert(library.path_label.text == "Collections / Adventure films / Sequels")
	assert(app.status.text == "No supported items in this collection.")
	library.go_up()
	assert(library.parent_id() == "adventure" and library.field.text == "first")
	library.go_up()
	assert(library.parent_id() == "collections" and library.field.text == "adventure")
	await create_timer(0.6).timeout
	app.free()
	await process_frame
	print("Collection browsing checks: PASS")
	quit()
