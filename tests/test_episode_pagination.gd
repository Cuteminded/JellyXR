extends SceneTree

class PausedArtwork extends ArtworkLoader:
	func _drain() -> void:
		pass

class FixtureApi extends JellyfinClient:
	signal release_page
	signal release_watched

	var offsets: Array[int] = []
	var hold_page := false
	var fail_page := false
	var watched_id := ""
	var watched_states := {}

	func extras(_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

	func next_up(_series_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

	func seasons(_series_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

	func set_watched(id: String, watched: bool) -> Dictionary:
		watched_id = id
		await release_watched
		watched_states[id] = watched
		return {"ok": true, "data": {"Played": watched, "PlaybackPositionTicks": 0}}

	func episodes(_series_id: String, season_id: String, offset: int = 0) -> Dictionary:
		offsets.append(offset)
		if hold_page: await release_page
		await get_tree().process_frame
		if fail_page: return {"ok": false, "error": "Offline"}
		var items := []
		for index in range(offset, mini(500, offset + 100)):
			var id := season_id + str(index)
			items.append({
				"Id": id, "IndexNumber": index + 1, "Name": "Episode " + id,
				"Overview": "A long description with enough text to wrap across several lines. ".repeat(24 if index % 5 == 1 else 1),
				"ImageTags": {"Primary": id},
				"MediaSources": [{}, {}] if index % 10 == 0 else [{}],
				"UserData": {"Played": watched_states.get(id, index != 207), "PlaybackPositionTicks": 3000000000 if index % 10 == 0 else 0}
			})
		return {"ok": true, "data": {"Items": items, "TotalRecordCount": 500}}

var failures := 0
var api := FixtureApi.new()
var view := DetailsView.new()
var selected: Array[String] = []

func _initialize() -> void:
	run_checks.call_deferred()

func settle() -> void:
	for frame in range(12): await process_frame

func check(condition: bool, message: String) -> void:
	if condition: return
	failures += 1
	push_error(message)

func check_window() -> void:
	var cards := view.series_browser.episode_list.get_children()
	check(view.series_browser.episode_list.cache.items.size() <= 200, "The metadata cache holds at most 200 episodes.")
	check(cards.size() <= 7, "Card count stays bounded by the viewport.")
	check(view.artwork.queue.size() == cards.size(), "Only mounted cards have queued artwork.")
	var visible := false
	var previous: EpisodeCard
	for card: EpisodeCard in cards:
		visible = visible or card.get_global_rect().intersects(view.scroll.get_global_rect())
		check(view.api.image_url(card.item) in view.artwork.queue, "Thumbnails follow the current episode.")
		check(card.size.y == card.get_combined_minimum_size().y, "Cards fit wrapped descriptions.")
		if previous:
			check(card.position.y == previous.position.y + previous.size.y + 16, "Variable-height rows have a consistent gap.")
			check(card.item.IndexNumber == previous.item.IndexNumber + 1, "Cards stay in episode order.")
		previous = card
	check(visible, "The scroll viewport contains an episode.")

func first_visible() -> String:
	for card in view.series_browser.episode_list.get_children():
		if card.get_global_rect().intersects(view.scroll.get_global_rect()): return card.item.Id
	return ""

func run_checks() -> void:
	check_uneven_pages()
	root.size = Vector2i(1280, 900)
	root.add_child(api)
	view.api = api
	view.artwork = PausedArtwork.new()
	view.artwork.api = api
	view.add_child(view.artwork)
	view.item = {"Id": "show", "Name": "Show", "Type": "Series"}
	view.initial_season = {"Id": "a", "IndexNumber": 1, "UserData": {"Played": false, "UnplayedItemCount": 1}}
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.play_requested.connect(func(item: Dictionary): selected.append(item.Id))
	view.version_requested.connect(func(item: Dictionary): selected.append(item.Id))
	root.add_child(view)
	await settle()
	await check_recycling()
	await check_page_retry()
	await check_remaining_pages()
	await check_backscroll()
	await check_return_to_seasons()
	print("Episode pagination checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_uneven_pages() -> void:
	var cache := preload("res://scripts/ui/episode_cache.gd").new()
	var page := []
	for index in 100: page.append({"Id": str(index)})
	cache.store(0, page, 0, 0)
	cache.store(100, [{"Id": "short"}], 96, 100)
	cache.store(101, page, 98, 101)
	check(cache.size() == 201 and cache.items.size() <= 200, "Short pages preserve logical offsets within the metadata budget.")
	check(cache.page_start(150) == 101 and cache.page_size(100) == 1, "Reload offsets follow the actual page boundaries.")
	cache.store(0, page, 98, 103)
	for index in range(98, 103): check(cache.items.has(index), "Eviction preserves visible rows across three uneven pages.")
	check(cache.items.size() <= 200, "Restoring an uneven page stays within the metadata budget.")

func check_recycling() -> void:
	var browser := view.series_browser
	var list := browser.episode_list
	check(api.offsets == [0] and list.cache.items.size() == 100, "Opening 500 episodes requests just the first page.")
	check(browser.watched_control.button.text == "Mark as watched", "A watched first page does not mark the entire season watched.")
	check_window()
	var original := list.get_children()
	check(original[1].size.y > original[0].size.y, "Long descriptions expand their card.")
	var first_height: float = original[1].size.y
	view.scroll.scroll_vertical += 15000
	await settle()
	check_window()
	check(list.get_children().any(func(card): return card in original), "A scroll jump reuses existing cards.")
	for card: EpisodeCard in list.get_children():
		var multiple: bool = card.item.MediaSources.size() > 1
		check((card.version_button != null and card.version_button.visible) == multiple, "Version actions match the new episode.")
		check(card.play_button.text == ("Resume episode" if multiple else "Play episode"), "Playback labels match the new episode.")
		card.play_button.pressed.emit()
		check(selected.pop_back() == card.item.Id and selected.is_empty(), "Reused buttons play their new episode exactly once.")
	var anchor := first_visible()
	root.size.x = 640
	await settle()
	check_window()
	check(first_visible() == anchor, "Wrapping rows above the viewport keeps the same episode in view.")
	root.size.x = 1280
	await settle()
	check(first_visible() == anchor, "Widening the viewport keeps the same episode in view.")
	view.scroll.scroll_vertical = int(browser.position.y)
	await settle()
	check_window()
	check(list.get_child(1).size.y == first_height, "Returning to the original width restores wrapped heights.")
	list.get_child(0).version_button.pressed.emit()
	check(selected == ["a0"], "Recycled version buttons still target the correct episode.")

func check_page_retry() -> void:
	var browser := view.series_browser
	var list := browser.episode_list
	var bar := view.scroll.get_v_scroll_bar()
	api.hold_page = true
	bar.value = bar.max_value - bar.page
	await settle()
	check(api.offsets == [0, 100] and list.cache.items.size() == 100, "A pending page keeps existing episodes and prevents duplicate requests.")
	check_window()
	check(first_visible() == "a97", "A long description above the last three episodes does not displace them.")
	api.fail_page = true
	api.hold_page = false
	api.release_page.emit()
	await settle()
	check(api.offsets == [0, 100] and browser.episode_status.visible, "A failed page waits for a retry.")
	api.fail_page = false
	browser.episode_status.get_child(1).pressed.emit()
	await settle()
	check(api.offsets == [0, 100, 100] and list.cache.items.size() == 200, "Retry appends the failed page once.")
	check(first_visible() == "a97", "Appending a page preserves the current scroll position.")

func check_remaining_pages() -> void:
	var list := view.series_browser.episode_list
	var bar := view.scroll.get_v_scroll_bar()
	var card: EpisodeCard = list.get_child(0)
	var index := int(card.item.IndexNumber) - 1
	card.watched_control.button.pressed.emit()
	bar.value = bar.max_value - bar.page
	await settle()
	api.release_watched.emit()
	await settle()
	check(not list.cache.items.has(index) and not list.cache.played[index] and api.watched_id == "a" + str(index), "A late watched response updates its original episode after eviction.")
	check_window()
	for page in range(3):
		bar.value = bar.max_value - bar.page
		await settle()
		check_window()
	check(api.offsets == [0, 100, 100, 200, 300, 400], "Each additional page loads once and pagination stops at the season total.")
	check(list.get_child(-1).item.Id == "a499", "The last episode is reachable.")
	check(list.cache.items.size() == 200 and list.cache.items.has(300) and list.cache.items.has(499), "Only the last two full pages remain cached.")
	check(view.series_browser.watched_control.button.text == "Mark as watched", "Unwatched episodes on evicted pages still count.")

func check_backscroll() -> void:
	var list := view.series_browser.episode_list
	var bar := view.scroll.get_v_scroll_bar()
	var requests := api.offsets.size()
	bar.value -= 45000
	await settle()
	check_window()
	check(api.offsets.size() == requests, "Scrolling within the cache does not fetch another page.")
	var height := bar.max_value
	api.fail_page = true
	bar.value = view.series_browser.position.y
	await settle()
	check(api.offsets.size() == requests + 1 and api.offsets[-1] == 0, "An evicted first page is requested once.")
	check(list.reload_status.visible and list.reload_status.get_global_rect().intersects(view.scroll.get_global_rect()), "Reload errors are shown in the missing rows.")
	api.fail_page = false
	list.reload_status.get_child(1).pressed.emit()
	await settle()
	check_window()
	check(first_visible() == "a0" and not list.reload_status.visible, "Retry restores the missing episodes in place.")
	check(bar.max_value == height and list.cache.size() == 500, "Revisiting a page preserves the original scroll range.")
	check(not list.cache.items[96].UserData.Played, "Revisiting a page shows the confirmed watched status.")
	check(list.get_child(0).item.SeriesId == "show" and list.get_child(0).item.SeasonId == "a", "Reloaded episodes retain playback context.")
	bar.value = bar.max_value - bar.page
	await settle()
	check_window()
	check(api.offsets[-1] == 400 and list.get_child(-1).item.Id == "a499", "Jumping back to the last page reloads only that page.")

func check_return_to_seasons() -> void:
	var browser := view.series_browser
	var list := browser.episode_list
	var bar := view.scroll.get_v_scroll_bar()
	api.hold_page = true
	bar.value = browser.position.y
	await settle()
	check(api.offsets[-1] == 0 and list.reload_status.visible, "A jump to an evicted page shows loading feedback.")
	api.hold_page = false
	browser.open_season({"Id": "b", "IndexNumber": 2, "UserData": {"Played": true}})
	await settle()
	api.release_page.emit()
	await settle()
	check(list.cache.items[0].Id == "b0" and not list.reload_status.visible, "A late reload cannot overwrite a new season.")
	check(api.offsets[-1] == 0 and list.cache.items.size() == 100, "Switching from the bottom starts the new season at its first page.")
	check(browser.watched_control.button.text == "Mark as unwatched", "A watched season stays watched with only one page loaded.")
	var first: EpisodeCard = list.get_child(0)
	first.watched_control.button.pressed.emit()
	api.release_watched.emit()
	await settle()
	check(browser.watched_control.button.text == "Mark as watched", "Marking an episode unwatched updates a partially loaded season.")
	first.watched_control.button.pressed.emit()
	api.release_watched.emit()
	await settle()
	check(browser.watched_control.button.text == "Mark as unwatched", "Watching the last unplayed episode restores the season action.")
	api.hold_page = true
	bar.value = bar.max_value - bar.page
	await settle()
	check(api.offsets[-1] == 100, "The next season starts its own pagination.")
	browser.all_seasons_button.pressed.emit()
	check(list.cache.items.is_empty() and list.cache.played.is_empty() and list.get_child_count() == 0 and view.artwork.queue.is_empty(), "Returning to seasons releases cards, metadata and queued artwork immediately.")
	api.release_page.emit()
	await settle()
	check(list.cache.items.is_empty() and list.get_child_count() == 0, "A late episode page cannot repopulate the overview.")
