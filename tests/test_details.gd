extends SceneTree

class FixtureApi extends JellyfinClient:
	func extras(_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

	var playback_items: Array = [{"Id": "first", "SeasonId": "season-one", "UserData": {"PlaybackPositionTicks": 0}}]
	var fail_playback := false
	var playback_calls := 0
	var hold_playback := false
	signal release_playback

	func series_playback(_series_id: String) -> Dictionary:
		playback_calls += 1
		var tree := get_tree()
		if hold_playback: await release_playback
		await tree.process_frame
		return {"ok": false} if fail_playback else {"ok": true, "data": {"Items": playback_items}}

	func next_up(_series_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

	func seasons(_series_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

var failures := 0
var selected: Array = []
var restarted: Array = []
var back_count := 0

func _initialize() -> void:
	call_deferred("run_checks")

func settle() -> void:
	for frame in range(8): await process_frame

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func movie() -> Dictionary:
	return {
		"Id": "movie", "Type": "Movie", "Name": "Michael",
		"ProductionYear": 2026, "RunTimeTicks": 77400000000,
		"OfficialRating": "NL-12", "CommunityRating": 8.7,
		"Genres": ["Music", "Drama"], "Taglines": ["Discover the making of a king."],
		"Overview": "A portrait of Michael Jackson's journey from the Jackson Five to a solo career, exploring his music, ambition and life behind the performances.",
		"MediaStreams": [{"Type": "Video", "Height": 1080, "Codec": "hevc", "VideoRange": "SDR"}, {"Type": "Audio", "DisplayTitle": "AAC / 5.1 / English"}],
		"Studios": [{"Name": "Lionsgate"}, {"Name": "GK Films"}],
		"People": [{"Name": "Antoine Fuqua", "Type": "Director"}, {"Name": "John Logan", "Type": "Writer"}],
		"UserData": {"PlaybackPositionTicks": 7200000000}
	}

func show_details(shell: UiShell, item: Dictionary) -> DetailsView:
	for child in shell.page.get_children():
		shell.page.remove_child(child)
		child.queue_free()
	var view := DetailsView.new()
	view.api = FixtureApi.new()
	view.add_child(view.api)
	view.item = item
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.play_requested.connect(func(chosen: Dictionary): selected.append(chosen))
	view.play_from_start_requested.connect(func(chosen: Dictionary): restarted.append(chosen))
	view.back_requested.connect(func(): back_count += 1)
	shell.page.add_child(view)
	return view

func run_checks() -> void:
	check(load("res://scripts/main.gd").can_instantiate(), "The main screen must compile with the new details view.")
	root.size = Vector2i(1536, 960)
	var shell := UiShell.new()
	root.add_child(shell)
	shell.set_signed_in(true)
	shell.select("movies", "Movies")
	shell.set_libraries([{"Id": "movies", "Name": "Movies", "CollectionType": "movies"}, {"Id": "tv", "Name": "TV shows", "CollectionType": "tvshows"}])
	var item := movie()
	var view := show_details(shell, item)
	await settle()
	check(view.play_button.text == "Resume", "Saved playback must offer Resume.")
	check(absf(view.resume_progress.value - 100.0 * 12.0 / 129.0) < 0.05, "The resume bar reflects the saved position relative to the runtime.")
	check(view.version_button == null, "A title without multiple versions does not show Choose version.")
	view.play_button.pressed.emit()
	check(selected == [item], "Resume must pass the original item to playback.")
	check(view.play_from_start_button != null and view.play_from_start_button.text == "Play from start", "Saved playback also offers Play from start.")
	view.play_from_start_button.pressed.emit()
	check(restarted == [item] and selected == [item], "Play from start emits a separate playback request.")
	check(item.UserData.PlaybackPositionTicks == 7200000000, "The details page keeps the original saved progress.")
	view.back_button.pressed.emit()
	check(back_count == 1, "Back must return to the library.")
	check(DetailsMetadata.facts(item).has("2h 09m"), "Runtime must use readable hours and minutes.")
	check(DetailsMetadata.streams(item).Video == "1080p / HEVC / SDR", "Video metadata must describe the actual stream.")
	check(view.overview_label.max_lines_visible == -1, "The full synopsis must remain readable.")
	check(view.play_button.get_global_rect().end.y <= view.scroll.get_global_rect().end.y, "Playback must be visible without scrolling at the Quest panel size.")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://dist/details-preview.png")
	item.Name = "A very long movie title that should wrap clearly without hiding its final words"
	item.Overview = "A long synopsis must remain available while scrolling. ".repeat(30)
	item.MediaSources = [{"Id": "first", "Name": "1080p"}, {"Id": "second", "Name": "4K"}]
	view = show_details(shell, item)
	await settle()
	var version_requests: Array = []
	view.version_requested.connect(func(chosen: Dictionary): version_requests.append(chosen))
	check(view.version_button != null, "Multiple versions offer a separate Choose version button.")
	view.version_button.pressed.emit()
	check(version_requests == [item] and selected.size() == 1, "Choose version requests a picker without triggering Play.")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://dist/details-versions-preview.png")
	for width in [1280, 960]:
		root.size.x = width
		await settle()
		check(view.body.size.x <= view.scroll.size.x, "Details must fit the available width at %d pixels." % width)
		check(view.title_label.get_global_rect().end.x <= view.scroll.get_global_rect().end.x, "Long titles must not escape the details panel.")
		check(view.play_from_start_button.get_global_rect().end.x <= view.scroll.get_global_rect().end.x, "The restart button fits narrow details panels.")
		check(view.version_button.get_global_rect().end.x <= view.scroll.get_global_rect().end.x, "Choose version fits narrow details panels.")
		check(view.favourite_control.button.get_global_rect().end.x <= view.scroll.get_global_rect().end.x, "The favourite action fits narrow details panels.")
	root.size.x = 1536
	view = show_details(shell, {"Id": "plain", "Name": "A movie without artwork", "Type": "Movie", "Overview": null, "UserData": null, "Genres": null, "People": null})
	await settle()
	check(view.play_button.text == "Play movie", "Unstarted movies must offer Play movie.")
	check(view.play_from_start_button == null, "Titles without progress do not need a restart button.")
	check(view.overview_label.text == "No description available.", "Missing metadata must have a readable fallback.")
	view = show_details(shell, {"Id": "series", "Name": "Example series", "Type": "Series"})
	await settle()
	check(view.play_button != null and view.play_button.text == "Play series", "Series headers offer a Play series button.")
	selected.clear()
	view.play_button.pressed.emit()
	await settle()
	check(selected.size() == 1 and selected.back().Id == "first" and selected.back().Type == "Episode" and selected.back().SeriesId == "series", "New series play their first episode rather than the series item.")
	var series_api := view.api as FixtureApi
	series_api.playback_items = [{"Id": "later", "SeasonId": "season-two", "UserData": {"PlaybackPositionTicks": 123456}}]
	view.play_button.pressed.emit()
	await settle()
	check(selected.back().Id == "later" and selected.back().SeasonId == "season-two" and selected.back().UserData.PlaybackPositionTicks == 123456, "Series playback fetches current progress and preserves the episode resume position.")
	series_api.fail_playback = true
	view.play_button.pressed.emit()
	await settle()
	check(selected.size() == 2 and view.series_playback_status.visible and not view.play_button.disabled, "Failed lookups allow retry without starting playback.")
	series_api.fail_playback = false
	series_api.playback_items = []
	view.play_button.pressed.emit()
	await settle()
	check(selected.size() == 2 and view.series_playback_status.text == "No episodes available for this series.", "Empty series show a message without playing the series item.")
	series_api.hold_playback = true
	series_api.playback_items = [{"Id": "late"}]
	view.play_button.pressed.emit()
	view.hide()
	view.show()
	check(not view.play_button.disabled and view.play_button.text == "Play series", "Returning to cached details allows a new request")
	series_api.release_playback.emit()
	await settle()
	check(selected.size() == 2, "A request from before navigation cannot start playback after returning")
	view.play_button.pressed.emit()
	view.play_requested.emit({"Id": "chosen"})
	series_api.release_playback.emit()
	await settle()
	check(selected.size() == 3 and selected.back().Id == "chosen", "A manual episode selection supersedes pending series playback")
	view.play_button.pressed.emit()
	var calls := series_api.playback_calls
	view.play_button.pressed.emit()
	check(series_api.playback_calls == calls and view.play_button.disabled, "Repeated presses cannot queue duplicate playback requests.")
	view.get_parent().remove_child(view)
	series_api.release_playback.emit()
	await settle()
	check(selected.size() == 3, "Leaving the details view prevents late responses from starting playback.")
	view.free()
	view = show_details(shell, {"Id": "series", "Name": "Example series", "Type": "Series"})
	await settle()
	check(view.play_from_start_button == null, "Series headers do not offer title playback actions.")
	check(view.series_browser != null, "Series must show a season browser.")
	check(view.series_browser.season_grid.get_child(0).text == "No seasons available.", "An empty series must have a readable fallback.")
	print("Details checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)
