extends SceneTree

const Fixtures = preload("res://tests/test_tracks.gd")

class FixtureSettings extends JellyXRSettings:
	func save(_path: String = PATH) -> Error: return OK

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if condition: return
	failures += 1
	push_error(message)

func run_checks() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	app.playback.video.queue_free()
	app.api.queue_free()
	var video := Fixtures.FixtureVideo.new()
	var api := Fixtures.FixtureApi.new()
	app.add_child(video)
	app.add_child(api)
	api.server = "https://fixture.invalid"
	api.stream_path = "/video/master.m3u8"
	app.playback.video = video
	app.api = api
	app.playback.session.api = api
	app.playback.session.video_backend = null
	app.settings = FixtureSettings.new()
	app.playback.session.settings = app.settings
	app.api.token = "fixture"
	app.shell.signed_in = true
	video.prepared.connect(app.playback.video_prepared)
	app.playback.state = app.playback.PlaybackState.PLAYING
	app.playback.session.item = {"Id": "item"}
	app.playback.session.source = {"Id": "source"}
	app.playback.session.media_source_id = "source"
	app.playback.session.audio_index = 2
	app.playback.session.subtitle_index = 5
	app.playback.session.active_playback_mode = "auto"
	app.playback.session.active_transcode_resolution = 1080
	app.playback.session.active_transcode_max_fps = 30
	video.paused = true
	app._show_playback()
	app.navigation.show_settings()
	var view: SettingsView = app.page.get_child(0)
	view._show_section(3)
	var transcoded: CheckBox = view.playback_choices.get_child(2).get_child(0)
	transcoded.pressed.emit()
	check(app.playback.session.method == "Transcode" and video.position == 42000 and video.paused, "Selecting Transcoded preserves playback position and pause state")
	view.transcode_choices.get_child(2).pressed.emit()
	view.transcode_fps_choices.get_child(0).pressed.emit()
	var request := playback_request(api)
	check(request.StartTimeTicks == 420000000 and not request.AllowVideoStreamCopy, "The replacement request transcodes at the current position")
	var limits: Array = request.DeviceProfile.TranscodingProfiles[0].Conditions
	check(limits[1].Value == "1440" and limits[2].Value == "24", "Resolution and frame rate selections reach Jellyfin")
	check(request.MediaSourceId == "source" and request.AudioStreamIndex == 2 and app.playback.session.subtitle_index == 5, "Changing quality preserves the media version and track selections")
	check(app.settings.playback_mode == "transcoded" and app.settings.transcode_resolution == 1440 and app.settings.transcode_max_fps == 24, "Settings selections apply to the active session and future videos")
	check(app.panel.visible and view.is_visible_in_tree(), "Changing quality keeps Settings open")
	check(not app.player_overlay.submenu_buttons.has("quality"), "The playbar has no separate Quality button")
	var count := api.bodies.size()
	await app.playback.select_quality("transcoded", 1440, 24)
	check(api.bodies.size() == count, "Selecting the current quality does not reload playback")
	view._select_playback_mode("original")
	check(app.playback.session.active_playback_mode == "original" and playback_request(api).StartTimeTicks == 420000000, "Original mode can be selected during playback")
	count = api.bodies.size()
	await app.playback.select_quality("original", 1080, 30)
	check(api.bodies.size() == count and video.paused, "Changing conversion limits leaves Original playback untouched")
	view._select_playback_mode("auto")
	check(app.playback.session.active_playback_mode == "auto" and app.playback.session.method != "Transcode", "Automatic renegotiates original playback after leaving Transcoded")
	count = api.bodies.size()
	for method in ["DirectPlay", "DirectStream"]:
		app.playback.session.method = method
		await app.playback.select_quality("auto", 720, 30)
		check(app.playback.session.active_transcode_resolution == 720 and app.playback.session.active_transcode_max_fps == 30, "Automatic retains the new fallback limits")
		await app.playback.select_quality("auto", 1440, 24)
		check(api.bodies.size() == count and video.paused, "Fallback limits do not restart %s" % method)
	app.playback.session.method = "Transcode"
	view.transcode_choices.get_child(0).pressed.emit()
	check(app.playback.session.method == "Transcode" and not playback_request(api).AllowVideoStreamCopy, "Adjusting Automatic fallback limits keeps the stream transcoded")
	app.playback.session.burn_subtitles = true
	app.navigation.show_settings()
	view = app.page.get_child(0)
	check(view.playback_choices.get_child(1).get_child(0).disabled, "Settings disables Original while picture subtitles require conversion")
	count = api.bodies.size()
	await app.playback.select_quality("original", 720, 24)
	check(api.bodies.size() == count, "Picture subtitles cannot bypass the Original mode restriction")
	app.playback.session.burn_subtitles = false
	app.playback.reporting.offset_ticks = 100000000
	video.position = 32000
	api.wait_for_frame = true
	app.playback.select_quality("transcoded", 1080, 30)
	check(app.playback.seeking, "Changing quality loads a replacement stream")
	app.settings.transcode_resolution = 1440
	app.playback.settings_changed()
	app.player_overlay.close_menu()
	for frame in range(16): await process_frame
	check(video.position == 42000 and video.paused, "Restarting an offset stream preserves the absolute playback position")
	check(app.playback.session.active_transcode_resolution == 1440 and not app.playback.seeking, "Settings changed during a reload apply once playback is ready")
	check(not app.player_overlay.quick_access.visible, "Finishing a quality change keeps a dismissed menu closed")
	video.paused = false
	await app.playback.select_quality("transcoded", 2160, 60)
	check(not video.paused and video.position == 42000, "Changing quality while playing resumes without pausing")
	app.playback.select_quality("auto", 720, 30)
	await app._stop(false)
	for frame in range(8): await process_frame
	check(not app.playback.active and not app.playback.seeking, "Stopping during a quality change cancels the replacement stream")
	app.playback.state = app.playback.PlaybackState.IDLE
	app.queue_free()
	await process_frame
	print("Player quality checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func playback_request(api: JellyfinClient) -> Dictionary:
	for index in range(api.paths.size() - 1, -1, -1):
		if api.paths[index].ends_with("/PlaybackInfo"): return api.bodies[index]
	return {}
