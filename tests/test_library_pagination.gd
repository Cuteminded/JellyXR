extends SceneTree

class PausedArtwork extends ArtworkLoader:
	func _drain() -> void:
		pass

class FixtureApi extends JellyfinClient:
	var calls: Array = []
	var fail_next := false
	var empty_next := false
	var total := 72
	var batch_size := 24
	var favourite_requests: Array[String] = []
	var reloads: Array = []
	var hold_reload := false
	var fail_reload := false
	var missing_ids: Array[String] = []
	var photos_only := false
	signal release_reload
	signal release_resume
	var hold_library := false
	signal release_library

	func resume_items() -> Dictionary:
		await release_resume
		return {"ok": true, "data": {"Items": [{"Id": "resume", "Name": "Resume"}]}}

	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, _body: Dictionary = {}) -> Dictionary:
		if "Ids=" in path:
			var ids := path.get_slice("Ids=", 1).get_slice("&", 0).uri_decode().split(",")
			reloads.append(ids)
			if hold_reload: await release_reload
			await get_tree().process_frame
			if fail_reload: return {"ok": false, "error": "Offline"}
			var restored := []
			for id in ids:
				if id not in missing_ids: restored.push_front(_item(int(id)))
			return {"ok": true, "data": {"Items": restored}}
		favourite_requests.append(path)
		return {"ok": true, "data": {"Items": [{"Id": "saved", "Name": "Saved movie"}], "TotalRecordCount": 1}}

	func library(term: String = "", start: int = 0, _parent: String = "", _restore_order: bool = false) -> Dictionary:
		calls.append([term, start])
		if hold_library: await release_library
		await get_tree().process_frame
		if fail_next:
			fail_next = false
			return {"ok": false, "error": "Connection failed"}
		var items := []
		if not empty_next:
			for index in range(start, mini(start + batch_size, total)):
				items.append(_item(index))
		empty_next = false
		return {"ok": true, "data": {"Items": items, "TotalRecordCount": total}}

	func _item(index: int) -> Dictionary:
		var photo := photos_only or (total == 1000 and index in [0, 500, 999])
		return {"Id": str(index), "Type": "Photo" if photo else "Movie", "Name": "Movie %d" % index, "ImageTags": {"Primary": str(index)} if total == 1000 else {}}

	func details(id: String) -> Dictionary:
		return {"ok": true, "data": _item(int(id))}

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func settle() -> void:
	for frame in range(12):
		await process_frame

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 800)
	root.add_child(viewport)
	var api := FixtureApi.new()
	root.add_child(api)
	var library := LibraryView.new()
	library.api = api
	library.library_id = "movies"
	library.size = Vector2(1200, 600)
	viewport.add_child(library)
	await settle()
	check(api.calls == [["", 0]], "Only the first page should load while far from the bottom.")
	var bar := library.scroll.get_v_scroll_bar()
	bar.value = bar.max_value - bar.page - 200
	for index in range(5): library._check_more()
	await settle()
	check(api.calls == [["", 0], ["", 24]], "Approaching the bottom must request the next page exactly once.")
	check(library.offset == 48, "The next page must append its titles.")
	check(library.grid.cache.size() == 48, "All pages must append to the same poster grid.")
	var previous_card := find_card(library, "23")
	var next_card := find_card(library, "24")
	check(is_equal_approx(previous_card.position.y, next_card.position.y), "The next page must fill the empty slot in the previous page's last row.")
	api.fail_next = true
	bar.value = bar.max_value - bar.page
	await settle()
	check(api.calls.size() == 3 and library.offset == 48, "A failed page must stop automatic retries and preserve titles.")
	check(library.has_more and not library.busy, "A failed request leaves the next page available for retry.")
	var retry: Button = library.content.get_child(library.content.get_child_count() - 1)
	check(retry.text == "Retry", "A failed page must offer Retry.")
	retry.pressed.emit()
	await settle()
	check(library.offset == 72 and not library.has_more, "Retry must append the final page and stop pagination.")
	bar.value = bar.max_value - bar.page
	await settle()
	check(api.calls.size() == 4, "Scrolling past the final page must not request another page.")
	library.refresh("old")
	library.refresh("new")
	await settle()
	check(library.search == "new" and library.offset == 24, "Search must discard stale responses and reset pagination.")
	check(library.grid.cache.size() == 24, "Search must replace the old poster grid.")
	check(bar.value == 0, "Search must reset the scroll position.")
	api.empty_next = true
	bar.value = bar.max_value - bar.page
	await settle()
	check(library.offset == 24 and not library.has_more, "An empty page must stop pagination even if the server reports more titles.")
	api.total = 3
	api.batch_size = 1
	var calls_before := api.calls.size()
	library.refresh("short")
	await settle()
	check(library.offset == 3 and not library.has_more, "Pages that do not fill the viewport must load automatically until the final page.")
	check(api.calls.size() == calls_before + 3, "A short library must request each page once.")
	api.batch_size = 3
	library.refresh()
	await settle()
	var first_hero: LibraryHero = library.content.get_child(0)
	var first_hero_id: String = first_hero.item.Id
	library.refresh()
	await settle()
	var next_hero: LibraryHero = library.content.get_child(0)
	check(next_hero.item.Id != first_hero_id, "Reloading must choose a different hero when other titles are available.")
	check(library.grid.get_child(0).item.Id == "0", "Choosing a hero must preserve the media grid order.")
	api.total = 1
	library.refresh()
	await settle()
	var only_hero: LibraryHero = library.content.get_child(0)
	check(only_hero.item.Id == "0", "A single-title library must still display its hero.")
	library.favourites_only = true
	library.library_id = UiShell.FAVOURITES_ID
	library.library_name = UiShell.FAVOURITES_TITLE
	library.refresh("Saved movie")
	await settle()
	check(api.favourite_requests.size() == 1, "The favourites view fetches a single page for a single result.")
	if not api.favourite_requests.is_empty():
		var path: String = api.favourite_requests.front()
		check(path.begins_with("/Items?") and "IsFavorite=true" in path and "SearchTerm=Saved%20movie" in path, "Favourites search uses Jellyfin's favourite filter and search term.")
		check("ParentId=" not in path, "Favourites span all libraries.")
	check(library.grid.get_child_count() == 1 and library.grid.get_child(0).item.Id == "saved", "Favourites render in the library grid.")
	await check_large_grid(library, api)
	await check_reload(library, api)
	await check_album(library, api)
	await check_home(library, api)
	print("Library pagination failures: ", failures)
	quit(1 if failures else 0)

func find_card(library: LibraryView, id: String) -> MediaCard:
	for card in library.grid.get_children():
		if card.visible and card.item.Id == id: return card
	return null

func check_large_grid(library: LibraryView, api: FixtureApi) -> void:
	library.favourites_only = false
	library.library_id = "movies"
	library.artwork = PausedArtwork.new()
	library.artwork.api = api
	library.add_child(library.artwork)
	api.total = 1000
	api.batch_size = 500
	var messages := []
	library.status.connect(func(message: String): messages.append(message))
	var selected := []
	library.selected.connect(func(item: Dictionary): selected.append(item.Id))
	library.refresh()
	await settle()
	var bar := library.scroll.get_v_scroll_bar()
	var cards := library.grid.get_children()
	check(cards.size() == 25, "A five-column viewport uses five rows including the buffer.")
	check(cards[0].size == Vector2(MediaCard.CARD_WIDTH, MediaCard.CARD_HEIGHT), "Manually placed buttons retain their full hit area.")
	var initial_height := bar.max_value
	await check_fast_scroll(library)
	bar.value = initial_height - bar.page
	await settle()
	check(messages.all(func(message: String): return message.is_empty()), "Loading library pages leaves the footer empty.")
	check(library.grid.cache.size() == 1000 and library.grid.cache.items.size() <= 200, "The grid keeps at most 200 full items after loading 1000 titles.")
	check(bar.max_value > initial_height and find_card(library, "499") != null, "Appending a page extends the scrollbar without moving the visible titles.")
	bar.value = bar.max_value - bar.page
	await settle()
	check(library.grid.get_child_count() == cards.size(), "Loading more pages keeps the same number of cards.")
	check(library.grid.get_children().all(func(card): return card in cards), "A long jump reuses existing buttons.")
	var last := find_card(library, "999")
	check(last != null and last.title.text == "Movie 999", "Scrolling to the bottom binds the last title.")
	check(not library.grid.cache.items.has(0) and library.grid.cache.items.size() <= 200, "Reaching the last title evicts distant metadata.")
	last.pressed.emit()
	check(selected == ["999"], "A recycled card selects its current item exactly once.")
	var saved := library.save_navigation_state()
	bar.value = 0
	await settle()
	check(find_card(library, "0") != null and find_card(library, "999") == null, "Scrolling back restores the first row.")
	library.refresh("", saved.movies)
	await settle()
	check(library.scroll.scroll_vertical == saved.movies.scroll and find_card(library, "999") != null, "Returning restores the last loaded page and its cards.")
	library.size.x = 760
	await settle()
	check(library.grid.get_child_count() <= 15 and bar.max_value > initial_height * 3, "Narrowing the viewport reflows all titles and shrinks the pool.")
	bar.value = bar.max_value - bar.page
	await settle()
	check(find_card(library, "999") != null, "A partial final row stays reachable after resizing.")
	var photos := PhotoSequence.new()
	photos.capture(library, library.grid.cache.items[999])
	check(photos.items.size() == 3 and photos.index == 2, "Photo navigation includes titles scrolled out of the grid.")
	check((await photos.step(-1, api)).item.Id == "500", "Previous photo resolves an evicted item by ID.")
	api.missing_ids.assign(["0"])
	bar.value = 0
	await settle()
	api.missing_ids.clear()
	check(not library.grid.photo_indices.has(0) and library.grid.photo_indices.has(500), "Photo navigation skips a deleted photo without shifting later photos.")

func check_fast_scroll(library: LibraryView) -> void:
	var card := find_card(library, "0")
	card.poster.texture = ImageTexture.create_from_image(Image.create_empty(8, 8, false, Image.FORMAT_RGBA8))
	var old_texture: WeakRef = weakref(card.poster.texture)
	var row_height := int(find_card(library, "5").position.y)
	for row in range(1, 81):
		library.scroll.scroll_vertical = int(library.grid.position.y) + row * row_height
	await settle()
	check(old_texture.get_ref() == null, "Recycling releases the last card reference to an evicted texture.")
	check(library.artwork.queue.size() == library.grid.get_child_count(), "Rapid scrolling keeps just one queued poster per live button.")
	var visible := find_card(library, "400")
	check(visible != null and visible.get_global_rect().intersects(library.scroll.get_global_rect()), "Grid positioning accounts for the hero and heading.")
	var duplicate := TextureRect.new()
	library.artwork.fetch(duplicate, visible.item)
	check(library.artwork.queue.size() == library.grid.get_child_count(), "Matching posters share a queued request.")
	library.artwork.clear(duplicate)
	check(library.api.image_url(visible.item) in library.artwork.queue, "Clearing one copy keeps the visible poster queued.")
	duplicate.free()
	library.scroll.scroll_vertical += row_height
	await settle()
	check(find_card(library, "400") == visible, "The buffer keeps overlapping cards bound to the same item.")

func check_reload(library: LibraryView, api: FixtureApi) -> void:
	api.total = 300
	api.batch_size = 25
	library.size.x = 1200
	library.refresh("movies")
	await settle()
	var bar := library.scroll.get_v_scroll_bar()
	for page in range(11):
		bar.value = bar.max_value - bar.page
		await settle()
		check(library.grid.cache.items.size() <= 200, "The metadata limit applies while paging forward.")
	bar.value = bar.max_value - bar.page
	await settle()
	var height := bar.max_value
	var requests := api.reloads.size()
	var forward := api.calls.size()
	check(library.offset == 300 and find_card(library, "299") != null, "All twelve pages remain reachable.")
	bar.value -= 2400
	await settle()
	check(api.reloads.size() == requests, "Scrolling within the cache does not reload metadata.")
	api.fail_reload = true
	bar.value = library.grid.position.y
	await settle()
	var status := library.grid.reload_status
	check(status.visible and status.get_global_rect().intersects(library.scroll.get_global_rect()), "Failed reloads offer retry in the viewport.")
	check(api.reloads.size() == requests + 1 and api.reloads[-1].size() == 25, "A failed batch does not automatically retry.")
	api.fail_reload = false
	status.get_child(1).pressed.emit()
	await settle()
	check(not status.visible and find_card(library, "0") != null and find_card(library, "24") != null, "Retry restores the original first page.")
	check(library.grid.get_child(0).item.Id == "0" and library.grid.get_child(24).item.Id == "24", "Reloads preserve grid order even when Jellyfin reverses the results.")
	check(library.offset == 300 and bar.max_value == height and api.calls.size() == forward, "Reloading an old page leaves forward pagination and scroll range intact.")
	api.missing_ids.assign(["287"])
	requests = api.reloads.size()
	bar.value = bar.max_value - bar.page
	await settle()
	check(not status.visible and api.reloads.size() == requests + 1, "A removed title does not trigger a retry loop.")
	check(find_card(library, "287") == null and find_card(library, "286") != null and find_card(library, "288") != null, "Only the deleted item is hidden.")
	check(library.grid.cache.items[288].Id == "288" and library.grid.ids[288] == "288" and bar.max_value == height, "A partial reload keeps neighboring metadata aligned.")
	api.missing_ids.clear()
	api.hold_reload = true
	bar.value = library.grid.position.y
	await settle()
	check(status.visible, "A jump to an evicted page starts a reload.")
	library.refresh("new search")
	await settle()
	api.release_reload.emit()
	await settle()
	check(library.grid.cache.size() == 25 and library.grid.cache.items.size() == 25 and not library.grid.reload_status.visible, "A late reload cannot populate a new search.")
	api.hold_reload = false

func check_home(library: LibraryView, api: FixtureApi) -> void:
	library.library_id = ""
	api.photos_only = false
	api.total = 25
	library.refresh()
	await settle()
	check(library.grid != null and not library.busy, "Recently Added loads without waiting for Continue watching.")
	library.scroll.scroll_vertical = 800
	await settle()
	var top := library.grid.global_position.y
	api.release_resume.emit()
	await settle()
	check(library.grid.global_position.y == top, "Late resume items preserve the visible poster row.")
	check(library.content.get_child(0) is LibraryHero and library.content.get_child(1).text == "Continue watching", "Late resume results appear just below the hero.")
	check(library.content.get_child(3).text == "Recently Added", "Recently Added follows the resume row.")
	var saved := library.save_navigation_state()
	library.refresh("", saved[""])
	await settle()
	api.release_resume.emit()
	await settle()
	check(library.grid.global_position.y == top, "Returning to Home restores the same visible row even if resume items arrive last.")
	api.hold_library = true
	library.refresh()
	api.release_resume.emit()
	check(library.grid == null and library.content.get_child(0).text == "Continue watching", "Resume items can arrive before the first page.")
	api.release_library.emit()
	await settle()
	check(library.content.get_child(0) is LibraryHero and library.content.get_child(1).text == "Continue watching", "Home keeps the same order when the library finishes last.")
	api.hold_library = false
	library.refresh()
	library.refresh("search")
	api.release_resume.emit()
	await settle()
	check(library.content.get_child(0).text == "Search results", "A delayed resume response cannot overwrite a search.")

func check_album(library: LibraryView, api: FixtureApi) -> void:
	api.photos_only = true
	library.refresh("album")
	await settle()
	var photos := PhotoSequence.new()
	photos.capture(library, library.grid.cache.items[0])
	for index in range(1, api.total):
		var result := await photos.step(1, api)
		check(result.item.Id == str(index), "Album navigation stays in order while fetching more photos.")
	check(photos.items.filter(func(item): return item is Dictionary).size() == 200, "The viewer keeps at most 200 full photo records.")
	for index in range(298, 99, -1): await photos.step(-1, api)
	var cancelled := await photos.step(-1, api, func(): return false)
	check(cancelled.is_empty() and not photos.busy and photos.index == 100, "Cancelling a reload keeps the current photo selected.")
	check((await photos.step(-1, api)).item.Id == "99", "The viewer can go back across its metadata limit.")
