extends SceneTree

class FixtureApi extends JellyfinClient:
	func extras(_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

	var detail_calls: Array[String] = []
	var hold_details := false
	var fail_details := false
	var hold_library := false
	var hold_resume := false
	var fail_library := false
	signal release_details
	signal release_library
	signal release_resume
	var seasons_list := [{"Id": "season-one", "Name": "Season 1", "IndexNumber": 1}, {"Id": "season-two", "Name": "Season 2", "IndexNumber": 2}]
	var credits_query := ""
	var people := []

	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, _body: Dictionary = {}) -> Dictionary:
		await get_tree().process_frame
		if "PersonIds=" in path:
			credits_query = path
			if "PersonIds=person1" in path:
				var items := []
				for index in range(25): items.append({"Id": "movie%d" % index, "Name": "Movie %d" % index, "Type": "Movie"})
				return {"ok": true, "data": {"Items": items, "TotalRecordCount": items.size()}}
			return {"ok": true, "data": {"Items": [{"Id": "credited", "Name": "Another movie", "Type": "Movie"}], "TotalRecordCount": 1}}
		return {"ok": true, "data": {"Items": [], "TotalRecordCount": 0}}

	func details(id: String) -> Dictionary:
		detail_calls.append(id)
		if hold_details: await release_details
		await get_tree().process_frame
		if fail_details: return {"ok": false, "error": "Details unavailable."}
		return {"ok": true, "data": {"Id": id, "Name": "Selected series" if id == "show" else "Selected movie", "Type": "Series" if id == "show" else "Movie", "People": people, "MediaSources": [], "UserData": {"PlaybackPositionTicks": 7200000000}}}

	func library(_term: String = "", _offset: int = 0, _parent: String = "", _restore_order: bool = false) -> Dictionary:
		if hold_library: await release_library
		if fail_library: return {"ok": false, "error": "Library unavailable."}
		return await request("/Items")

	func resume_items() -> Dictionary:
		if hold_resume: await release_resume
		return await request("/Resume")

	func seasons(_series_id: String) -> Dictionary:
		await get_tree().process_frame
		return {"ok": true, "data": {"Items": seasons_list}}

	func episodes(_series_id: String, season_id: String, _offset: int = 0) -> Dictionary:
		await get_tree().process_frame
		return {"ok": true, "data": {"Items": [{"Id": season_id + "-episode", "Name": "Selected episode", "IndexNumber": 1}], "TotalRecordCount": 1}}

class FixtureVideo extends VideoBackend:
	var stops := 0
	func available() -> bool: return true
	func stop() -> void: stops += 1
	func toggle_pause() -> void: paused = not paused

class FixtureSession extends PlaybackSession:
	var opens := 0
	var hold_stop := false
	signal release_stop
	func report(event: String, _paused: bool = false) -> void:
		if event == "Stopped" and hold_stop: await release_stop
	func open(selected: Dictionary, _transcode: bool = false, _continuing: bool = false) -> void:
		item = selected
		opens += 1

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func settle() -> void:
	for frame in range(10): await process_frame

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func check_downloads_navigation(app: Node) -> void:
	var previous_size := root.size
	root.size = Vector2i(1440, 900)
	await settle()
	var motion := InputEventMouseMotion.new()
	motion.position = app.shell.downloads_button.get_global_rect().get_center()
	root.push_input(motion, true)
	var click := InputEventMouseButton.new()
	click.position = motion.position
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	root.push_input(click, true)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release, true)
	check(app.shell.heading.text == "Downloads" and app.page.get_child_count() == 1, "Clicking the wordmark opens Downloads")
	var downloads: Node = app.page.get_child(0)
	check(downloads.get_script() == preload("res://scripts/ui/downloads_view.gd") and downloads.find_children("*", "BaseButton", true, false).is_empty(), "Signed-in Downloads shows the shared empty state without connection actions")
	check(app.shell.rail.visible, "The sidebar stays visible on Downloads")
	app.shell.settings_button.pressed.emit()
	app.shell.home.pressed.emit()
	check(app.shell.heading.text == "Downloads", "Returning from settings reopens Downloads")
	app.shell.home.pressed.emit()
	await settle()
	check(app.page.get_child(0) is LibraryView and app.shell.heading.text == "Home", "Home returns to the library from Downloads")
	root.size = previous_size

func run_checks() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	app.shell.content_reveal_delay = 0.0
	app.api.queue_free()
	app.playback.video.queue_free()
	app.playback.session.queue_free()
	var api := FixtureApi.new()
	var video := FixtureVideo.new()
	var session := FixtureSession.new()
	app.add_child(api)
	app.add_child(video)
	app.add_child(session)
	app.api = api
	api.token = "fixture"
	api.user_name = "Jellyfin Viewer"
	app.shell.set_signed_in(true)
	app.playback.video = video
	app.playback.session = session
	app.navigation.libraries_loaded = true
	app.shell.set_libraries([{"Id": "movies", "Name": "Movies", "CollectionType": "movies"}])
	var library_button: Button = app.shell.buttons["movies"]
	await check_downloads_navigation(app)
	api.hold_library = true
	api.hold_resume = true
	app.navigation.open_library("", "Home")
	await settle()
	check(app.shell.content_loading.is_visible_in_tree() and app.shell.status.text.is_empty(), "Home shows the text-free spinner while Continue Watching loads")
	api.release_resume.emit()
	await settle()
	check(app.shell.content_loading.visible, "Home keeps the spinner while the main library request is pending")
	if "--capture-library-loading" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		app.viewport.get_texture().get_image().save_png("res://dist/library-loading-preview.png")
	api.release_library.emit()
	await settle()
	check(not app.shell.content_loading.visible and app.shell.main_content.visible, "Home content replaces the spinner after both requests finish")
	api.hold_resume = false
	for id in ["movies", "shows"]:
		app.navigation.open_library(id, id.capitalize())
		await settle()
		check(app.shell.content_loading.visible, "Opening %s shows the shared spinner" % id)
		api.release_library.emit()
		await settle()
		check(not app.shell.content_loading.visible, "Loading %s hides the spinner" % id)
	api.fail_library = true
	app.navigation.open_library("movies", "Movies")
	api.release_library.emit()
	await settle()
	check(not app.shell.content_loading.visible and app.shell.status.text == "Library unavailable.", "Failed libraries reveal their error and retry control")
	var failed_library: LibraryView = app.page.get_child(0)
	failed_library.content.get_child(0).pressed.emit()
	await settle()
	check(app.shell.content_loading.visible, "Retrying the first library page shows the spinner again")
	api.fail_library = false
	api.release_library.emit()
	await settle()
	check(not app.shell.content_loading.visible, "A successful retry removes the spinner")
	app.navigation.open_library("movies", "Movies")
	await settle()
	app.navigation.show_settings()
	api.release_library.emit()
	await settle()
	check(not app.shell.content_loading.visible and app.shell.heading.text == "Settings", "A late library response cannot change the loading state of another page")
	app.navigation.open_library("movies", "Movies")
	api.hold_details = true
	app.navigation.details({"Id": "movie", "Type": "Movie"})
	await settle()
	check(app.shell.content_loading.is_visible_in_tree() and not app.shell.main_content.visible, "Opening details shows a spinner and hides the previous content")
	api.release_library.emit()
	await settle()
	check(app.shell.content_loading.visible, "A library response cannot hide the spinner of a newer details request")
	api.hold_library = false
	check(app.shell.content_loading.get_child_count() == 1 and not app.shell.status.is_visible_in_tree(), "The loading state contains only a spinner without visible text")
	if "--capture-details-loading" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		app.viewport.get_texture().get_image().save_png("res://dist/details-loading-preview.png")
	api.release_details.emit()
	await settle()
	check(not app.shell.content_loading.visible and app.shell.main_content.visible and app.page.get_child(0) is DetailsView, "Loaded details replace the spinner")
	check(not app.shell.status.visible, "Loaded details have no footer message")
	api.fail_details = true
	app.navigation.details({"Id": "failed", "Type": "Movie"})
	api.release_details.emit()
	await settle()
	check(not app.shell.content_loading.visible and app.shell.status.visible and app.shell.status.text == "Details unavailable.", "Failed details hide the spinner and show the error")
	api.fail_details = false
	app.navigation.details({"Id": "cancelled", "Type": "Movie"})
	await settle()
	app.navigation.show_settings()
	api.release_details.emit()
	await settle()
	check(not app.shell.content_loading.visible and app.shell.heading.text == "Settings", "Navigation cancels loading and ignores late details")
	api.hold_details = false
	api.detail_calls.clear()
	app.navigation.open_library("movies", "Movies")
	await settle()
	var browsing: LibraryView = app.page.get_child(0)
	browsing.field.text = "Selected movie"
	await browsing.refresh(browsing.field.text)
	var scroll_content := Control.new()
	scroll_content.custom_minimum_size.y = 2000
	browsing.content.add_child(scroll_content)
	await settle()
	browsing.scroll.scroll_vertical = 300
	var browsing_scroll := browsing.scroll.scroll_vertical
	check(browsing_scroll > 0, "The return fixture starts partway down a library")
	for attempt in range(2):
		app.navigation.show_settings()
		check(not app.shell.status.visible and app.shell.status.text.is_empty(), "Settings open without a footer message or reserved space")
		check(app.shell.home.text == "Back to library", "Settings distinguish the return button from the Library tab")
		check(app.shell.settings_navigation.visible and not app.shell.libraries.visible, "Settings categories replace the library list")
		check(app.shell.home.visible and not app.shell.settings_button.visible and not app.shell.exit_button.visible, "Library is the only regular navigation action shown in settings")
		check(app.shell.settings_navigation.get_child_count() == 1, "Reopening settings does not duplicate category buttons")
		var view := app.page.get_child(0) as SettingsView
		if attempt == 0:
			view.status.emit("Could not save settings.")
			check(app.shell.status.visible and app.shell.status.text == "Could not save settings.", "Settings can still display save errors")
		var first_category := view.navigation.get_child(0) as Button
		check(first_category.text == "Account", "Account is the first settings category")
		first_category.pressed.emit()
		var account_section := view.sections[SettingsView.ACCOUNT_SECTION]
		check(view.section_heading.text == "Account" and account_section.visible, "Account opens from the settings navigation")
		var account_labels := account_section.find_children("*", "Label", true, false)
		check(account_labels.any(func(label: Label): return label.text == "Jellyfin Viewer"), "Account shows the Jellyfin username")
		app.shell.home.pressed.emit()
		await settle()
		check(app.page.get_child(0) == browsing and app.shell.libraries.visible, "Library returns to the same browsing page and restores the libraries")
		check(app.shell.selected_id == "movies" and app.shell.heading.text == "Movies", "Returning restores the selected library and heading")
		check(browsing.search == "Selected movie" and browsing.field.text == browsing.search and browsing.scroll.scroll_vertical == browsing_scroll, "Returning preserves the search and scroll position")
		check(app.shell.home.text == "Home", "Normal browsing restores the Home button")
		check(app.shell.status.visible and app.shell.status.text == "No matching titles.", "Returning to an empty search restores its message")
		check(app.shell.buttons["movies"] == library_button, "Returning Home preserves the loaded library buttons")
		check(app.shell.settings_navigation.get_child_count() == 0 and app.shell.settings_button.visible and app.shell.exit_button.visible, "Leaving settings clears categories and restores normal navigation")
		check(app.shell.exit_button.text == "Exit", "Normal navigation offers Exit")

	app.playback.state = app.playback.PlaybackState.PREPARING
	app._show_playback()
	app.player_overlay.submenu_buttons["screen_mode"].pressed.emit()
	await settle()
	var screen_modes: PlayerScreenMode = app.player_overlay.quick_access.screen_mode
	check(screen_modes.visible and app.player_overlay.active_menu == "screen_mode", "Screen mode opens inside Quick Access")
	var stereo_button: Button = screen_modes.stereo_buttons[Stereo.Mode.HALF_TOP_BOTTOM]
	stereo_button.button_pressed = true
	stereo_button.pressed.emit()
	check(app.display.mode == Stereo.Mode.HALF_TOP_BOTTOM and app.display.stereo_overridden, "Quick Access applies the selected stereo format to playback")
	screen_modes.swap_button.button_pressed = true
	check(app.display.material.get_shader_parameter("swap_eyes") == true, "Quick Access applies eye swapping to the video shader")
	var projection_button: Button = screen_modes.projection_buttons[VideoProjection.Mode.EQUIRECTANGULAR_180]
	projection_button.button_pressed = true
	projection_button.pressed.emit()
	check(app.display.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR_180 and app.display.projection_overridden, "Quick Access applies panoramic projection")
	app.player_overlay.close_menu()
	app.player_overlay.submenu_buttons["screen_mode"].pressed.emit()
	check(stereo_button.button_pressed and projection_button.button_pressed and screen_modes.swap_button.button_pressed, "Reopening Screen mode reflects the active playback settings")
	var formats := stereo_button.get_parent() as GridContainer
	check(formats.columns == 2 and formats.get_child(2) == stereo_button and formats.get_child(3) == screen_modes.stereo_buttons[Stereo.Mode.TOP_BOTTOM], "Half top-bottom appears before Top-bottom in the two-column format grid")
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	app.display.select_stereo(Stereo.Mode.MONO)
	screen_modes.swap_button.button_pressed = false
	app.player_overlay.close_menu()
	var statistics_generation: int = app.navigation.page_generation
	for attempt in range(3):
		app.player_overlay.submenu_buttons["statistics"].pressed.emit()
		await settle()
		check(app.player_overlay.quick_access.visible, "The Quick Access button opens its player panel")
		check(app.player_overlay.statistics_panel.visible, "Quick Access opens statistics inside the player")
		check(app.page.get_child(0) == browsing and app.navigation.page_generation == statistics_generation, "Statistics never replace or rebuild the library page")
		app._toggle_controller_library()
		await settle()
		check(not app.player_overlay.statistics_panel.visible, "Opening the library closes statistics")
		check(app.page.get_child(0) == browsing and browsing.search == "Selected movie" and browsing.scroll.scroll_vertical == browsing_scroll, "Statistics preserve library search and scroll")
		app._show_playback()
	for attempt in range(3):
		app._show_tracks()
		await settle()
		if attempt == 1: app._show_playback()
		if attempt == 2:
			app.navigation.show_settings()
			app._show_tracks()
		app._toggle_controller_library()
		await settle()
		check(app.page.get_child(0) == browsing, "Returning from tracks preserves the original browsing page")
		check(browsing.search == "Selected movie" and browsing.scroll.scroll_vertical == browsing_scroll, "Tracks preserve library search and scroll, including through settings")
	app.playback.state = app.playback.PlaybackState.IDLE

	await app.navigation.details({"Id": "movie"})
	var movie_view: DetailsView = app.page.get_child(0)
	await app._start(movie_view.item)
	app._show_tracks()
	app._player_action("library")
	await settle()
	check(app.page.get_child(0) == movie_view, "The player's Library button returns to the selected movie details")
	check(api.detail_calls == ["movie"], "Returning preserves the existing details page without another lookup")
	check(not app.player_overlay.visible and app.playback.active, "Opening the details hides the controls and preserves playback")
	app.playback.video_prepared()
	app.playback.toggle_pause()
	movie_view.play_button.pressed.emit()
	await settle()
	check(session.opens == 1 and video.stops == 0 and not video.paused, "Returning to the active movie resumes the current decoder without restarting")
	check(app.player_overlay.visible, "The movie's play button returns to the playback controls")
	movie_view.play_from_start_button.pressed.emit()
	await settle()
	check(session.opens == 2 and video.stops == 1, "Play from start restarts an already playing title")
	check(session.item.UserData.PlaybackPositionTicks == 0, "Restarted playback receives a zero start position")
	check(movie_view.item.UserData.PlaybackPositionTicks == 7200000000, "Restarting does not overwrite the details page's saved progress")
	await app._stop(false)
	movie_view.play_from_start_button.pressed.emit()
	await settle()
	check(session.opens == 3 and session.item.UserData.PlaybackPositionTicks == 0, "Play from start also starts stopped titles at zero")

	await app.navigation.details({"Id": "show"})
	await settle()
	var series_view: DetailsView = app.page.get_child(0)
	series_view.series_browser.open_season(api.seasons_list[1])
	await settle()
	var card: EpisodeCard = series_view.series_browser.episode_list.get_child(0)
	app.navigation.show_settings()
	app.shell.home.pressed.emit()
	await settle()
	check(app.page.get_child(0) == series_view and series_view.series_browser.selected_season.Id == "season-two", "Library returns to the same series and selected season from settings")
	card.play_button.pressed.emit()
	await settle()
	check(session.item.get("SeasonId") == "season-two", "Playback remembers which season the selected episode belongs to")
	app._player_action("library")
	await settle()
	check(app.page.get_child(0) == series_view and series_view.series_browser.episode_section.visible, "Returning to a series keeps its episode list open")
	check(series_view.series_browser.selected_season.Id == "season-two", "The selected season survives the trip to the player")
	var opens := session.opens
	card.play_button.pressed.emit()
	await settle()
	check(session.opens == opens, "Returning to the active episode does not restart its stream")

	app.navigation.show_settings()
	app._player_action("library")
	await settle()
	var restored: DetailsView = app.page.get_child(0)
	check(restored.item.Id == "show" and restored.series_browser.selected_season.Id == "season-two", "Replacing the details page still allows a return to the active series and season")
	check(restored.series_browser.episode_list.get_child_count() == 1, "Restored series details load the remembered season's episodes")
	restored.series_browser.all_seasons_button.pressed.emit()
	await settle()
	check(restored.series_browser.season_grid.get_child_count() == 2, "All seasons remains available after restoring the remembered season")

	session.item = {"Id": "season-one-episode", "Type": "Episode", "SeriesId": "show", "SeasonId": "season-one", "ParentIndexNumber": 1}
	await app._return_to_title()
	await settle()
	check(restored.series_browser.selected_season.Id == "season-one", "Returning after playback changes seasons opens the current episode's season")
	restored.back_button.pressed.emit()
	check(app.page.get_child(0) is LibraryView, "Back to library still opens the library grid")
	await settle()

	api.token = "fixture"
	app.navigation.libraries_loaded = true
	root.use_xr = true
	app.playback.state = app.playback.PlaybackState.PREPARING
	app.screen.show()
	app._show_playback()
	app.player_overlay.hide()
	var stops_before_library := video.stops
	var opens_before_library := session.opens
	var paused_before_library := video.paused
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.page.get_child(0) is LibraryView and app.panel.visible, "B opens the library while video controls are hidden")
	check(app.playback.active and app.screen.visible and not app.player_overlay.visible, "B preserves playback and hides the player controls")
	check(video.stops == stops_before_library and session.opens == opens_before_library and video.paused == paused_before_library, "B does not stop, restart, or pause the video")
	await app._play_stream("", {}, 0)
	check(app.panel.visible and not app.player_overlay.visible, "A stream becoming ready does not replace a library opened with B")
	app.playback.video_prepared()
	check(app.panel.visible, "Video preparation does not hide a library opened with B")
	var controller_library: Node = app.page.get_child(0)
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(not app.panel.visible and not app.player_overlay.visible and app.playback.active, "Pressing B again closes the library and returns to the video")
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.panel.visible and app.page.get_child(0) == controller_library, "B reopens the library without rebuilding the page")
	app.world._controller_button_pressed("ax_button", &"right_hand")
	check(app.player_overlay.visible and not app.panel.visible, "A still opens the playback controls")
	app.world._controller_button_pressed("menu_button", &"left_hand")
	check(app.player_overlay.visible and not app.panel.visible, "Left menu is reserved for the runtime and does not change the UI")
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(app.page.get_child(0) is SettingsView and app.panel.visible, "Y opens settings while playback controls are hidden")
	check(not app.player_overlay.visible, "Opening settings hides playback controls")
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(not app.panel.visible and not app.player_overlay.visible, "Y closes settings without showing playback controls, just like B")
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(app.panel.visible and app.page.get_child(0) is SettingsView, "Y reopens settings during playback")
	check(app.playback.active and video.stops == stops_before_library and session.opens == opens_before_library and video.paused == paused_before_library, "Settings toggling leaves playback uninterrupted")
	app.world._controller_button_pressed("by_button", &"left_hand")
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.panel.visible and app.page.get_child(0) == controller_library, "After Y opens and closes settings, B restores the previous library page")
	check(app.shell.libraries.visible and not app.shell.settings_navigation.visible, "B restores library navigation after hidden settings")
	check(app.playback.active and video.stops == stops_before_library and session.opens == opens_before_library and video.paused == paused_before_library, "Returning from settings with B leaves playback uninterrupted")
	for hide_tracks in [false, true]:
		app._show_tracks()
		check(app.player_overlay.quick_access.tracks_menu.visible and not app.panel.visible, "Subtitles opens inside Quick Access")
		if hide_tracks: app._show_playback()
		app.world._controller_button_pressed("by_button", &"right_hand")
		check(app.panel.visible and app.page.get_child(0) is LibraryView, "B opens the library after either visible or hidden track controls")
		check(app.shell.selected_id == "movies", "Returning from tracks keeps the selected library")
		check(app.page.get_child(0) == controller_library, "Returning from tracks retains the browsing page")
		var tracks_return_library: Node = app.page.get_child(0)
		app.world._controller_button_pressed("by_button", &"right_hand")
		check(not app.panel.visible, "B closes the library after returning from tracks")
		app.world._controller_button_pressed("by_button", &"right_hand")
		check(app.panel.visible and app.page.get_child(0) == tracks_return_library, "B reopens the library instead of the old track page")
	check(app.playback.active and video.stops == stops_before_library and session.opens == opens_before_library and video.paused == paused_before_library, "Returning from tracks with B leaves playback uninterrupted")
	app.panel.hide()
	app.playback.state = app.playback.PlaybackState.IDLE
	app.screen.hide()
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.panel.visible and app.page.get_child(0) is LibraryView, "B also opens the library outside playback")
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(not app.panel.visible, "B also closes the library outside playback")
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(app.panel.visible and app.page.get_child(0) is SettingsView, "Y opens settings from a hidden library")
	var settings_view := app.page.get_child(0) as SettingsView
	settings_view._show_section(3)
	var settings_generation: int = app.navigation.page_generation
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(not app.panel.visible and not app.player_overlay.visible and app.page.get_child(0) == settings_view, "Y hides settings from any section, just like B")
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(app.panel.visible and app.page.get_child(0) == settings_view and settings_view.sections[3].visible, "Y restores the same settings page and selected section")
	check(app.navigation.page_generation == settings_generation, "Toggling settings does not rebuild the page")
	app.navigation.show_settings()
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.panel.visible and app.page.get_child(0) is LibraryView, "B returns to browsing when settings are visible")
	var returned_library: Node = app.page.get_child(0)
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(not app.panel.visible and app.page.get_child(0) == returned_library, "Pressing B again hides the restored library")
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.panel.visible and app.page.get_child(0) == returned_library, "B reopens the restored library without rebuilding it")
	await app.navigation.details({"Id": "movie"})
	app.playback.state = app.playback.PlaybackState.PREPARING
	app.screen.show()
	var controller_details: Node = app.page.get_child(0)
	var details_generation: int = app.navigation.page_generation
	var detail_calls_before_toggle := api.detail_calls.size()
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(not app.panel.visible and app.page.get_child(0) == controller_details, "B hides title details instead of navigating Home")
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.panel.visible and app.page.get_child(0) == controller_details, "B restores the same title details during playback")
	check(app.navigation.page_generation == details_generation and api.detail_calls.size() == detail_calls_before_toggle, "Toggling details does not rebuild or reload the page")
	check(app.playback.active and app.screen.visible and video.stops == stops_before_library and session.opens == opens_before_library, "Toggling details leaves the playing video untouched")
	app.playback.state = app.playback.PlaybackState.IDLE
	app.autoplay.pending = true
	app.panel.hide()
	app.screen.show()
	app.world.player_loading.show_countdown("Next episode", 5)
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.panel.visible and not app.autoplay.pending and not app.screen.visible, "B cancels autoplay when opening the library")
	api.token = ""
	app.auth.show_login()
	var login_generation: int = app.navigation.page_generation
	var login_page: Node = app.page.get_child(0)
	check(app.shell.settings_button.disabled, "Settings navigation is disabled before sign-in")
	app.world._controller_button_pressed("by_button", &"right_hand")
	check(app.navigation.page_generation == login_generation, "B cannot bypass sign-in")
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(app.navigation.page_generation == login_generation and app.page.get_child(0) == login_page, "Y cannot open settings before sign-in")
	app.world._controller_button_pressed("by_button", &"left_hand")
	app.navigation.show_settings()
	app.shell.screen_settings.emit()
	app._player_action("settings")
	check(app.navigation.page_generation == login_generation and app.page.get_child(0) == login_page and app.panel.visible, "Every settings entry point leaves sign-in visible without a session")
	api.token = "fixture"
	app.world._controller_button_pressed("by_button", &"left_hand")
	app.navigation.show_settings()
	check(app.navigation.page_generation == login_generation, "A token awaiting session validation cannot open settings from sign-in")
	app.navigation.show_library()
	check(not app.shell.settings_button.disabled, "Settings navigation is enabled after sign-in")
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(app.panel.visible and app.page.get_child(0) is SettingsView, "Y opens settings again after sign-in")
	api.token = ""
	app.panel.hide()
	var settings_generation_after_logout: int = app.navigation.page_generation
	app.world._controller_button_pressed("by_button", &"left_hand")
	check(not app.panel.visible and app.navigation.page_generation == settings_generation_after_logout, "Y cannot reopen retained settings after a session is cleared")
	root.use_xr = false
	await settle()

	app.playback.state = app.playback.PlaybackState.IDLE
	api.token = "fixture"
	var versions := {"Id": "versions", "Type": "Movie", "Name": "Multiple versions", "UserData": {"PlaybackPositionTicks": 7200000000}, "MediaSources": [{"Id": "one", "Name": "1080p"}, {"Id": "two", "Name": "4K director's cut"}]}
	var opens_before_versions := session.opens
	await app._start(versions, true)
	await settle()
	check(session.opens == opens_before_versions + 1 and not session.item.has("SelectedMediaSourceId"), "Play starts the default version without a picker")
	app.navigation.choose_media_version(versions)
	await settle()
	check(app.panel.visible and session.opens == opens_before_versions + 1, "Choose version opens the picker without starting playback")
	check(not app.shell.status.visible, "The version picker has no duplicate prompt")
	var version_scroll: ScrollContainer = app.page.get_child(3)
	var choices: VBoxContainer = version_scroll.get_child(0)
	check(choices.get_child_count() == 2 and choices.get_child(1).text == "4K director's cut", "The picker shows the server's version names")
	if "--capture-versions" in OS.get_cmdline_user_args():
		root.size = Vector2i(1536, 960)
		app.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		app.shell.show()
		await settle()
		await RenderingServer.frame_post_draw
		app.viewport.get_texture().get_image().save_png("res://dist/media-versions-preview.png")
	choices.get_child(1).pressed.emit()
	await settle()
	check(session.item.get("SelectedMediaSourceId") == "two" and session.item.UserData.PlaybackPositionTicks == 7200000000, "Choosing another version switches playback and preserves saved progress")
	check(versions.UserData.PlaybackPositionTicks == 7200000000 and not versions.has("SelectedMediaSourceId"), "Version selection leaves the original item unchanged")

	await app.navigation.details({"Id": "movie"})
	var details_before_stop: Node = app.page.get_child(0)
	await app._start({"Id": "movie", "Type": "Movie"})
	app.navigation.show_settings()
	app.panel.hide()
	app._player_action("stop")
	await settle()
	check(not app.playback.active and not app.screen.visible and not app.player_overlay.visible, "Stop closes playback and its controls")
	check(app.panel.visible and app.page.get_child(0) is DetailsView and app.page.get_child(0).item.Id == "movie", "Stop returns from settings to the playing movie details")
	check(app.page.get_child(0) != details_before_stop and not app.shell.settings_mode, "Stop refreshes the details after reporting progress")
	await app._start({"Id": "movie", "Type": "Movie"})
	app.navigation.open_library("movies", "Movies")
	app.panel.hide()
	await app._ended()
	check(app.panel.visible and app.page.get_child(0) is DetailsView and app.page.get_child(0).item.Id == "movie", "Natural completion returns from the library to the playing movie details")
	var extra := {"Id": "bonus", "Type": "Episode", "ExtraReturnItem": {"Id": "show"}, "ExtraReturnSeason": {"Id": "season-two", "Name": "Season 2", "IndexNumber": 2}}
	await app._start(extra)
	await app._ended()
	await settle()
	var extra_return: DetailsView = app.page.get_child(0)
	check(extra_return.item.Id == "show" and extra_return.series_browser.selected_season.Id == "season-two", "An extra returns to its parent season without starting the next episode")
	check(not app.autoplay.pending and not app.playback.active, "Finishing an extra never starts episode autoplay")
	await app._start({"Id": "bonus", "Type": "Video", "ExtraReturnItem": {"Id": "movie"}})
	await app._stop()
	check(app.page.get_child(0).item.Id == "movie", "Stopping an extra returns to its parent movie")
	await app._start({"Id": "movie", "Type": "Movie"})
	session.hold_stop = true
	app._player_action("stop")
	app.navigation.open_library("movies", "Movies")
	var library_after_stop: Node = app.page.get_child(0)
	session.release_stop.emit()
	await settle()
	check(app.page.get_child(0) == library_after_stop, "A delayed Stop report cannot replace a page opened by the user")
	await check_credits(app, api)
	await check_credit_history(app, api)
	app.playback.state = app.playback.PlaybackState.IDLE
	app.queue_free()
	await process_frame
	print("Player return checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_credits(app: Node, api: FixtureApi) -> void:
	await app.navigation.details({"Id": "movie"})
	var original: DetailsView = app.page.get_child(0)
	original.person_requested.emit({"Id": "person", "Name": "Example person", "Type": "Director"})
	await settle()
	var credits: LibraryView = app.page.get_child(0)
	check("PersonIds=person" in api.credits_query and "ExcludeItemIds=movie" in api.credits_query, "Credits are scoped to the person and exclude the originating title")
	credits.field.text = "Another movie"
	credits.field.text_submitted.emit(credits.field.text)
	await settle()
	check("SearchTerm=Another%20movie" in api.credits_query, "Credits can be searched without leaving the person page")
	credits.grid.get_child(0).pressed.emit()
	await settle()
	var credited: DetailsView = app.page.get_child(0)
	check(credited.item.Id == "credited" and credited.back_button.text == "Back to person", "A credited title opens its normal details")
	credited.back_button.pressed.emit()
	await settle()
	check(app.page.get_child(0) == credits and credits.field.text == "Another movie", "Back restores the person page and search")
	credits.back_requested.emit()
	await settle()
	check(app.page.get_child(0) == original and app.navigation.credit_history.is_empty(), "Back from the person restores the originating details")

func build_credit_history(app: Node, api: FixtureApi) -> Array:
	var pages := []
	for index in range(12): api.people.append({"Id": "person%d" % index, "Name": "Person %d" % index})
	await app.navigation.details({"Id": "movie"})
	await settle()
	for index in range(3):
		var title: DetailsView = app.page.get_child(0)
		pages.append(title)
		if index == 1:
			title.scroll.scroll_vertical = 240
			title.cast_carousel.scroll.scroll_horizontal = 180
		title.person_requested.emit(api.people[index])
		await settle()
		var person: LibraryView = app.page.get_child(0)
		pages.append(person)
		if index == 1:
			person.field.text = "Movie"
			person.field.text_submitted.emit(person.field.text)
			await settle()
			person.scroll.scroll_vertical = 400
		if index == 0:
			await app.navigation.details({"Id": "show"}, api.seasons_list[1])
		else:
			await app.navigation.details({"Id": "movie%d" % index})
		await settle()
	return pages

func check_credit_history(app: Node, api: FixtureApi) -> void:
	var pages := await build_credit_history(app, api)
	check(app.navigation.credit_history.size() == 6, "A long chain keeps every Back destination")
	for index in range(4): check(not is_instance_valid(pages[index]), "Older credit page %d is freed" % index)
	for index in [5, 4]:
		app.page.get_child(0).back_button.pressed.emit()
		await settle()
		check(app.page.get_child(0) == pages[index], "The two most recent credit pages are reused")
	app.page.get_child(0).back_button.pressed.emit()
	await settle()
	var restored: LibraryView = app.page.get_child(0)
	check("PersonIds=person1" in api.credits_query and "ExcludeItemIds=show" in api.credits_query, "Rebuilt credits keep the person and originating title")
	check(restored.search == "Movie" and restored.field.text == "Movie" and restored.scroll.scroll_vertical == 400, "Rebuilt credits restore the search and scroll position")
	api.fail_details = true
	restored.back_requested.emit()
	await settle()
	check(app.page.get_child(0) == restored and app.navigation.credit_history.size() == 3, "A failed title reload leaves Back available for retry")
	api.fail_details = false
	restored.back_requested.emit()
	await settle()
	var series: DetailsView = app.page.get_child(0)
	check(series.item.Id == "show" and series.series_browser.selected_season.Id == "season-two", "Retry rebuilds the series with its selected season")
	check(series.scroll.scroll_vertical == 240 and series.cast_carousel.scroll.scroll_horizontal == 180, "Rebuilding a series restores both title and cast scroll positions")
	series.back_button.pressed.emit()
	await settle()
	api.hold_details = true
	app.page.get_child(0).back_requested.emit()
	app.navigation.open_library("movies", "Movies")
	api.release_details.emit()
	await settle()
	check(app.navigation.credit_history.is_empty() and app.page.get_child(0).library_id == "movies", "A delayed Back response cannot replace the library")
