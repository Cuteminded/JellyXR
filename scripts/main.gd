extends Node3D

const StopReason = preload("res://scripts/player/playback_controller.gd").StopReason

var auth := preload("res://scripts/core/authentication.gd").new()
var navigation := preload("res://scripts/core/navigation.gd").new()
var display := preload("res://scripts/vr/screen_controller.gd").new()
var playback := preload("res://scripts/player/playback_controller.gd").new()
var settings := JellyXRSettings.new():
	set(value):
		settings = value
		navigation.settings = value
var api := JellyfinClient.new():
	set(value):
		api = value
		navigation.api = value
var panel: MeshInstance3D
var screen: MeshInstance3D
var viewport: SubViewport
var shell: UiShell
var page: VBoxContainer
var status: Label
var keyboard: VRKeyboard
var world: ViewingWorld
var player_overlay: PlayerOverlay
var media_generation := 0
var autoplay := preload("res://scripts/player/autoplay.gd").new()
var photos := preload("res://scripts/player/photo_controller.gd").new()
var subtitle_overlay := SubtitleOverlay.new()

func _ready() -> void:
	settings.load_settings()
	Widgets.load_preset(settings.ui_theme)
	api.device_id = settings.device_id
	add_child(api)
	playback.setup(self, api, settings)
	_setup_world()
	var feedback := MenuFeedback.new()
	feedback.settings = settings
	add_child(feedback)
	_setup_ui()
	playback.timeline_changed.connect(_update_timeline)
	playback.starting.connect(_show_starting_item)
	playback.status_changed.connect(shell.set_status)
	playback.failed.connect(_error)
	playback.prepared.connect(_on_prepared)
	playback.session.stream_ready.connect(_play_stream)
	playback.video.ended.connect(_ended)
	playback.video.size_changed.connect(_video_size_changed)
	auth.authenticated.connect(navigation.show_library)
	playback.video.scan_decoders.call_deferred()
	await auth.restore_session()

func _setup_world() -> void:
	world = ViewingWorld.new()
	world.settings = settings
	add_child(world)
	world.setup()
	viewport = world.viewport
	panel = world.panel
	screen = world.screen
	screen.add_child(subtitle_overlay)
	player_overlay = world.player_overlay
	subtitle_overlay.controls = player_overlay
	player_overlay.action.connect(_player_action)
	playback.configure_overlay(player_overlay)
	autoplay.world = world
	autoplay.countdown_started.connect(navigation.clear_page)
	autoplay.library_requested.connect(_autoplay_library)
	world.player_loading.cancelled.connect(navigation.show_library)
	world.player_skip_popup.skip_requested.connect(playback.skip_segment)
	display.setup(world, subtitle_overlay)
	add_child(photos)
	photos.display = display
	photos.shown.connect(func(): shell.set_status(""); _show_playback())
	photos.failed.connect(func(message: String): shell.set_status(message); panel.show())
	playback.video.material = display.material
	world.menu_requested.connect(_toggle_menu)
	world.settings_requested.connect(_toggle_settings)
	world.library_requested.connect(_toggle_controller_library)
	world.playback_action_requested.connect(_controller_playback_action)

func _setup_ui() -> void:
	shell = UiShell.new()
	viewport.add_child(shell)
	page = shell.page
	status = shell.status
	shell.exit_requested.connect(_exit_app)
	keyboard = VRKeyboard.new()
	viewport.add_child(keyboard)
	keyboard.hide()
	navigation.api = api
	navigation.settings = settings
	navigation.setup(shell, panel, keyboard)
	navigation.page_cleared.connect(_page_cleared)
	navigation.browsing_requested.connect(_show_browsing_panel)
	navigation.libraries_changed.connect(func(views: Array): playback.session.library_views = views)
	navigation.photo_requested.connect(func(item: Dictionary): photos.capture(page, item); _show_photo(item))
	navigation.play_requested.connect(_start)
	navigation.settings_opened.connect(_configure_settings)
	auth.setup(navigation, playback.video)

func _page_cleared() -> void:
	media_generation += 1
	autoplay.cancel()

func _show_browsing_panel() -> void:
	player_overlay.hide()
	if get_viewport().use_xr: panel.show()

func _toggle_controller_library() -> void:
	if api.token.is_empty() or not shell.signed_in: return
	if autoplay.pending: navigation.show_library()
	elif navigation.settings_open(): navigation.restore_browsing_page()
	else: _toggle_panel()

func _toggle_panel() -> void:
	panel.visible = not panel.visible
	player_overlay.hide()
	keyboard.hide()

func _show_photo(item: Dictionary) -> void:
	if navigation.closing: return
	navigation.page_generation += 1
	var current := navigation.page_generation
	var generation := await _finish_playback(StopReason.REPLACE)
	if current != navigation.page_generation or generation != media_generation: return
	shell.set_status("Loading photo...")
	keyboard.hide()
	panel.hide()
	await photos.open(item, api, playback.session)

func _step_photo(direction: int) -> void:
	var current := navigation.page_generation
	var next := await photos.step(direction, api, func(): return current == navigation.page_generation)
	if not next.is_empty(): await _show_photo(next)

func _start(item: Dictionary, from_start: bool = false) -> void:
	if navigation.closing: return
	var requested_source := str(item.get("SelectedMediaSourceId", ""))
	if not from_start and playback.matches(item):
		if playback.state == playback.PlaybackState.PAUSED: playback.toggle_pause()
		_show_playback()
		return
	if not playback.video.available():
		shell.set_status(playback.video.unavailable_message())
		return
	var generation := await _finish_playback(StopReason.REPLACE)
	if generation != media_generation: return
	shell.set_status("Preparing playback...")
	var selected := item
	if not item.has("MoviePartItems") and (MovieParts.is_multipart(item) or (item.get("Type", "") in ["Movie", "Video"] and not requested_source.is_empty())):
		var result := await api.movie_parts(item)
		if generation != media_generation: return
		if not result.ok:
			shell.set_status("Could not load movie parts. " + str(result.get("error", "Try again.")))
			panel.show()
			return
		if result.data.Items.size() > 1:
			selected = MovieParts.select(result.data.Items, 0, str(item.Id))
	await playback.start(selected, api, from_start)

func _show_starting_item(item: Dictionary) -> void:
	screen.show()
	_show_playback()
	player_overlay.set_media(item)

func _play_stream(url: String, source: Dictionary, start_ms: int) -> void:
	if navigation.closing: return
	var keep_menu_open := playback.active and panel.visible
	playback.stream_opened()
	display.open_stream(source, playback.session, playback.seeking)
	screen.show()
	if not playback.seeking and not keep_menu_open: _show_playback()
	_update_timeline()
	playback.video.stream_bitrate = playback.session.stream_bitrate(url)
	await playback.video.open(url, api.authorization(), start_ms)

func _video_size_changed(width: int, height: int) -> void:
	playback.decoder_size = Vector2i(width, height)
	display.video_size = playback.decoder_size
	display.resize()

func _on_prepared(restarted: bool) -> void:
	shell.set_status("")
	if get_viewport().use_xr and not restarted and not panel.visible: player_overlay.hide()

func _show_playback() -> void:
	keyboard.hide()
	panel.hide()
	player_overlay.set_photo_mode(photos.active)
	if photos.active: photos.update_navigation()
	player_overlay.set_media(photos.item if photos.active else playback.session.item)
	world.position_playback_controls()
	player_overlay.show()
	_update_timeline()

func _controller_playback_action(action: String) -> void:
	if playback.ready and not photos.active:
		_player_action(action)

func _player_action(action: String) -> void:
	if photos.active and action in ["pause", "back", "forward", "skip_segment"]: return
	match action:
		"previous_photo": _step_photo(-1)
		"next_photo": _step_photo(1)
		"pause": playback.toggle_pause()
		"back": playback.skip(-10000)
		"forward": playback.skip(10000)
		"skip_segment": playback.skip_segment()
		"stop": _stop()
		"subtitles": _show_tracks("Subtitle")
		"audio": _show_tracks("Audio")
		"settings": navigation.show_settings()
		"library": _return_to_title()
		"hide": player_overlay.hide()

func _return_to_title(refresh: bool = false) -> void:
	await navigation.return_to_title({} if photos.active else playback.session.item, refresh)

func _toggle_settings() -> void:
	if api.token.is_empty() or not shell.signed_in: return
	if navigation.settings_open(): _toggle_panel()
	else: navigation.show_settings()

func _configure_settings(view: SettingsView) -> void:
	playback.configure_settings(view)
	display.configure_settings(view)
	view.app_controls.preferences_reset.connect(_apply_default_settings)
	view.sign_out.connect(_sign_out)

func _apply_default_settings() -> void:
	world.apply_desktop_preview()
	display.change_environment()
	display.position_screen()
	shell.refresh_library_visibility(settings)
	navigation.show_settings(SettingsView.GENERAL_SECTION)
	playback.settings_changed()

func _toggle_menu() -> void:
	if not get_viewport().use_xr: return
	if autoplay.pending:
		navigation.show_library()
		return
	if playback.active or photos.active:
		if player_overlay.visible: player_overlay.hide()
		else: _show_playback()
	else: panel.visible = not panel.visible

func _update_timeline() -> void:
	if autoplay.pending or photos.active: return
	var duration_ms := playback.duration_ms()
	var ready := playback.ready
	player_overlay.hardware_decoding_notice.visible = ready \
		and playback.video.active_decode_support() == VideoBackend.DecodeSupport.UNSUPPORTED
	player_overlay.update_time(playback.position_ms(), duration_ms, ready, playback.video.paused)
	player_overlay.set_skip_enabled(playback.can_skip(duration_ms))
	player_overlay.timeline.update_buffer(playback.buffered_position_ms(), duration_ms, ready)
	world.player_skip_popup.update_segment(playback.active_segment())
	_update_loading()

func _update_loading() -> void:
	if autoplay.pending: return
	if photos.active and photos.loading:
		world.player_loading.show_photo_loading()
	elif playback.active and not playback.ready:
		world.player_loading.show_loading()
	elif playback.active and playback.video.is_buffering():
		world.player_loading.show_buffering()
	else:
		world.player_loading.hide()

func _stop(show_details: bool = true) -> void:
	var was_photo := photos.active
	var generation := await _finish_playback(StopReason.STOP)
	if generation != media_generation or not show_details or api.token.is_empty(): return
	if was_photo: navigation.show_library()
	else: await _return_to_title(true)

func _finish_playback(reason: StopReason) -> int:
	if playback.active: navigation.mark_resume_changed()
	media_generation += 1
	var generation := media_generation
	_reset_playback()
	await playback.stop(reason)
	return generation

func _reset_playback() -> void:
	subtitle_overlay.text = ""
	photos.close()
	world.player_skip_popup.update_segment({})
	autoplay.cancel()
	world.player_loading.hide()
	player_overlay.hide()
	screen.hide()
	display.reset_video()

func _ended() -> void:
	if not playback.active: return
	var previous := playback.session.item.duplicate(true)
	var generation := await _finish_playback(StopReason.COMPLETED)
	if generation != media_generation: return
	if autoplay.is_episode(previous):
		var next := await autoplay.next_episode(previous, api)
		if not next.is_empty(): await _start(next)
		return
	var next_part := MovieParts.next(previous)
	if next_part.is_empty(): await _return_to_title(true)
	else: await _start(next_part, true)

func _autoplay_library(message: String) -> void:
	navigation.show_library()
	if not message.is_empty(): shell.set_status(message)

func _error(message: String) -> void:
	_finish_playback(StopReason.FAILURE)
	shell.set_status(message)
	if get_viewport().use_xr: panel.show()

func _exit_app() -> void:
	if not navigation.begin_shutdown(): return
	shell.set_status("Closing...")
	await _stop(false)
	get_tree().quit()

func _sign_out() -> void:
	if not navigation.begin_shutdown(): return
	shell.set_status("Signing out...")
	await _stop(false)
	await auth.sign_out()
	navigation.closing = false

func _process(delta: float) -> void:
	display.update_follow()
	if not playback.active: return
	_update_loading()
	var subtitle := playback.subtitle_text()
	if subtitle_overlay.text != subtitle: subtitle_overlay.text = subtitle
	playback.update(delta)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE: _toggle_menu()

func _show_tracks(kind: String = "Subtitle") -> void:
	if not playback.active or photos.active: return
	_show_playback()
	player_overlay.show_menu("audio" if kind == "Audio" else "subtitles")
