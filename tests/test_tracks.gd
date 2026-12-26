extends SceneTree

class FixtureApi extends JellyfinClient:
	var bodies: Array[Dictionary] = []
	var paths: Array[String] = []
	var wait_for_frame := false
	var stream_path := "/video/master.m3u8?VideoCodec=copy&AudioCodec=copy"
	var extra_audio := false
	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
		bodies.append(body)
		paths.append(path)
		if wait_for_frame: await get_tree().process_frame
		var media_streams: Array = [{"Type": "Video", "Codec": "hevc"}, {"Type": "Audio", "Index": 2, "Codec": "aac", "IsDefault": true}, {"Type": "Subtitle", "Index": 5, "Codec": "pgssub"}]
		if extra_audio: media_streams.append({"Type": "Audio", "Index": 7, "Codec": "aac"})
		return {"ok": true, "data": {"PlaySessionId": "test-session", "MediaSources": [{"Id": "source", "SupportsDirectPlay": true, "DefaultAudioStreamIndex": 7 if extra_audio else 2, "TranscodingSubProtocol": "hls", "TranscodingUrl": stream_path, "MediaStreams": media_streams}]}}

class FixtureVideo extends VideoBackend:
	var position := 42000
	func position_ms() -> int: return position
	func stop() -> void: paused = false
	func toggle_pause() -> void: paused = not paused
	func open(_url: String, _authorization: String, start_ms: int) -> void:
		position = start_ms
		prepared.emit()

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	var track := SubtitleTrack.new()
	root.add_child(track)
	track.cues = SubtitleTrack.parse("WEBVTT\n\nfirst\n00:01.000 --> 00:04.000 align:start\n<i>Hello</i> &amp; welcome\n\n00:02.000 --> 00:03.000\nSecond\n\nNOTE ignored\n00:00.000 --> 00:10.000\nHidden\n\n00:bad --> 00:07.000\nInvalid\n\n00:05.000 --> 00:06.000\nLast")
	check(track.cues.size() == 3, "The parser accepts cue IDs and settings but skips notes and malformed cues")
	check(track.text_at(999) == "" and track.text_at(1000) == "Hello & welcome", "Cue start boundaries and markup are handled")
	check(track.text_at(2500) == "Hello & welcome\nSecond", "Overlapping cues remain visible together")
	check(track.text_at(3000) == "Hello & welcome" and track.text_at(4000) == "", "Cue end boundaries are exclusive")
	check(track.text_at(5500) == "Last" and track.text_at(1500) == "Hello & welcome", "Forward and backward seeking finds the right cues")
	track.delay_ms = 500
	check(track.text_at(1000) == "" and track.text_at(1500) == "Hello & welcome", "Positive delay moves subtitles later")
	track.delay_ms = -500
	check(track.text_at(500) == "Hello & welcome", "Negative delay moves subtitles earlier")
	check(SubtitleTrack.supported({"Codec": "ass"}) and not SubtitleTrack.supported({"Codec": "pgssub"}), "Text conversion and picture burn-in use separate paths")
	track.clear()
	check(track.text_at(1500).is_empty() and track.index == -1, "Disabling subtitles clears the displayed cues")
	var api := FixtureApi.new()
	api.server = "https://fixture.invalid"
	root.add_child(api)
	var session := PlaybackSession.new()
	session.api = api
	session.settings = JellyXRSettings.new()
	root.add_child(session)
	var streams: Array = []
	session.stream_ready.connect(func(url: String, _source: Dictionary, start: int): streams.append([url, start]))
	await session.open({"Id": "item"})
	check(api.bodies.back().EnableDirectStream, "Automatic playback enables remuxing")
	session.position_ticks = 420000000
	session.audio_index = 2
	await session.open(session.item, false, true)
	check(api.bodies.back().AudioStreamIndex == 2 and not api.bodies.back().EnableDirectPlay, "Audio selection requests a server stream with the chosen index")
	check(session.method == "DirectStream" and session.is_hls() and streams.back()[1] == 42000, "Remuxed HLS retains the absolute resume position")
	var remux_profile: Dictionary = api.bodies.back().DeviceProfile
	check(remux_profile.TranscodingProfiles[0].VideoCodec == "hevc" and remux_profile.TranscodingProfiles[0].Container == "mp4", "Audio changes advertise the source video codec with fragmented MP4 HLS")
	check(not remux_profile.TranscodingProfiles[0].has("Conditions") and remux_profile.CodecProfiles.is_empty(), "Audio changes do not apply video conversion limits or SDR requirements")
	var errors: Array[String] = []
	session.failed.connect(func(message: String): errors.append(message))
	var opened := streams.size()
	api.stream_path = "/video/master.m3u8?VideoCodec=h264&AudioCodec=aac&AllowVideoStreamCopy=false"
	await session.open(session.item, false, true)
	check(streams.size() == opened and errors.size() == 1, "Audio changes respect a server requirement to convert video")
	api.stream_path = "/video/master.m3u8?VideoCodec=hevc&AudioCodec=aac&AudioStreamIndex=2&PlaySessionId=test-session"
	await session.open(session.item, false, true)
	check(streams.size() == opened + 1 and "VideoCodec=copy" in streams.back()[0] and "VideoCodec=hevc" not in streams.back()[0] and "AudioCodec=aac" in streams.back()[0], "Automatic playback explicitly copies video and permits audio-only conversion")
	check("AudioStreamIndex=2" in streams.back()[0] and "PlaySessionId=test-session" in streams.back()[0], "Stream copying preserves track selection and server session parameters")
	session.active_playback_mode = "original"
	opened = streams.size()
	api.stream_path += "&AllowAudioStreamCopy=false"
	await session.open(session.item, false, true)
	check(streams.size() == opened and errors.size() == 2, "Original playback respects a server requirement to convert audio")
	api.stream_path = "/video/master.m3u8?VideoCodec=hevc&AudioCodec=aac"
	await session.open(session.item, false, true)
	check(session.method == "DirectStream" and streams.size() == opened + 1, "Original playback allows audio switching with both streams copied")
	check("VideoCodec=copy" in streams.back()[0] and "AudioCodec=copy" in streams.back()[0] and "AudioCodec=aac" not in streams.back()[0], "Original playback explicitly copies both codecs in the stream URL")
	check(api.bodies.back().DeviceProfile.TranscodingProfiles[0].AudioCodec == "aac", "Original playback negotiates the selected audio codec")
	session.active_playback_mode = "auto"
	await session.report("Playing")
	await session.report("Stopped")
	check(api.paths.back().begins_with("/Videos/ActiveEncodings"), "Stopping a remux closes its server encoding session")
	session.subtitle_index = 5
	session.burn_subtitles = true
	await session.open(session.item, false, true)
	var body: Dictionary = api.bodies.back()
	check(body.SubtitleStreamIndex == 5 and body.AlwaysBurnInSubtitleWhenTranscoding and not body.AllowVideoStreamCopy, "Picture subtitles request burn-in with video conversion")
	check(session.method == "Transcode" and body.AudioStreamIndex == 2, "Burn-in keeps the selected audio")
	await session.open({"Id": "next"})
	check(session.audio_index == -1 and session.subtitle_index == -1 and not session.burn_subtitles, "New titles reset per-item stream indices")
	api.wait_for_frame = true
	var count := streams.size()
	session.open({"Id": "cancelled"})
	session.cancel_pending()
	await process_frame
	await process_frame
	check(streams.size() == count, "A cancelled request cannot restart playback")
	var view := PlayerTracksMenu.new()
	view.state_provider = func(): return {"session": session, "subtitles": track, "busy": false}
	root.add_child(view)
	session.source = {"DefaultAudioStreamIndex": 2, "MediaStreams": [{"Type": "Audio", "Index": 2, "DisplayTitle": "English AAC"}, {"Type": "Subtitle", "Index": 5, "Codec": "pgssub"}]}
	view.kind = "Audio"
	view.refresh()
	check(view.buttons[2].button_pressed, "The audio submenu selects the server's default track")
	session.active_playback_mode = "original"
	view.refresh()
	check(not view.buttons[2].disabled and view.automatic_button == null, "Original playback allows audio selection without switching to Automatic")
	view.kind = "Subtitle"
	view.refresh()
	check(view.buttons[-1].button_pressed and view.buttons.has(5), "The subtitle submenu includes Off and picture subtitles")
	session.active_playback_mode = "original"
	view.refresh()
	check(view.buttons[5].disabled and not view.buttons[-1].disabled, "Original playback keeps Off available and disables picture burn-in")
	view.automatic_button.pressed.emit()
	check(session.active_playback_mode == "auto" and not view.buttons[5].disabled, "Automatic playback enables picture subtitle selection")
	session.active_playback_mode = "original"
	session.source = {"MediaStreams": [{"Type": "Subtitle", "Index": 3, "Codec": "srt"}]}
	view.refresh()
	check(view.automatic_button == null and not view.buttons[3].disabled, "Text-only subtitles need no prompt to switch playback mode")
	view.queue_free()
	session.queue_free()
	api.queue_free()
	track.queue_free()
	await process_frame
	await check_initial_audio()
	await check_app_switching()
	print("Track checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_initial_audio() -> void:
	var api := FixtureApi.new()
	api.server = "https://fixture.invalid"
	api.extra_audio = true
	root.add_child(api)
	var session := PlaybackSession.new()
	session.api = api
	session.settings = JellyXRSettings.new()
	root.add_child(session)
	var streams: Array[String] = []
	session.stream_ready.connect(func(url: String, _source: Dictionary, _start: int): streams.append(url))
	for mode in ["auto", "original"]:
		session.settings.playback_mode = mode
		var count := api.bodies.size()
		await session.open({"Id": "initial-audio"})
		check(api.bodies.size() == count + 2 and api.bodies.back().AudioStreamIndex == 7, "Initial playback explicitly requests Jellyfin's preferred audio in " + mode)
		check(session.audio_index == 7 and session.selected_audio_index() == 7 and session.method == "DirectStream", "The selected track matches the initial server stream in " + mode)
		check("VideoCodec=copy" in streams.back(), "Initial audio selection preserves the original video in " + mode)
	var track := SubtitleTrack.new()
	root.add_child(track)
	var view := PlayerTracksMenu.new()
	view.state_provider = func(): return {"session": session, "subtitles": track, "busy": false}
	root.add_child(view)
	view.kind = "Audio"
	view.refresh()
	check(view.buttons[7].button_pressed and not view.buttons[2].button_pressed, "The initial menu selects Jellyfin's preferred track instead of the file's default track")
	session.audio_index = 2
	await session.open(session.item, false, true)
	view.refresh()
	check(view.buttons[2].button_pressed and not view.buttons[7].button_pressed, "An explicit audio choice takes precedence over the server default")
	session.audio_index = -1
	session.source = {"MediaStreams": [{"Type": "Audio", "Index": 4}]}
	view.refresh()
	check(view.buttons[4].button_pressed, "A single audio track is selected even without a server default")
	session.source = {"DefaultAudioStreamIndex": null, "MediaStreams": [{"Type": "Audio", "Index": 4}, {"Type": "Audio", "Index": 9, "IsDefault": true}]}
	check(session.selected_audio_index() == 9, "Missing server preferences fall back to the file default")
	view.queue_free()
	track.queue_free()
	session.queue_free()
	api.queue_free()
	await process_frame

func check_app_switching() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	for child in app.get_children():
		if child is MenuFeedback: child.queue_free()
	app.playback.video.queue_free()
	var video := FixtureVideo.new()
	app.add_child(video)
	app.playback.video = video
	video.prepared.connect(app.playback.video_prepared)
	app.api.queue_free()
	var api := FixtureApi.new()
	api.server = "https://fixture.invalid"
	app.add_child(api)
	app.api = api
	app.playback.session.api = api
	app.playback.state = app.playback.PlaybackState.PLAYING
	app.playback.session.item = {"Id": "item"}
	app.playback.session.source = {"Id": "source"}
	app.playback.session.media_source_id = "source"
	video.paused = true
	app._show_tracks("Audio")
	await app.playback.select_audio(2)
	check(video.paused and video.position == 42000, "Changing audio preserves pause state and the current position")
	check(app.player_overlay.quick_access.tracks_menu.visible and not app.panel.visible, "Audio switching keeps Quick Access open without rebuilding the library")
	check(app.playback.session.audio_index == 2 and not app.playback.seeking, "A prepared replacement stream completes the track change")
	var request_count := api.paths.size()
	await app.playback.select_audio(2)
	check(api.paths.size() == request_count and video.paused, "Selecting the active audio track keeps the current stream")
	api.extra_audio = true
	app.playback.session.active_playback_mode = "original"
	await app.playback.select_audio(7)
	check(api.bodies.back().AudioStreamIndex == 7 and app.playback.session.method == "DirectStream" and video.paused, "Original audio switching preserves the playback mode and pause state")
	app.playback.session.active_playback_mode = "auto"
	app.player_overlay.show_menu("subtitles")
	var choices: PlayerTracksMenu = app.player_overlay.quick_access.tracks_menu
	await app.playback.select_subtitle(5)
	check(app.playback.session.burn_subtitles and app.playback.subtitles.index == 5 and video.paused, "Picture subtitle selection restarts playback and preserves pause")
	check(choices.status_row.visible and choices.subtitle_status.text.begins_with("Picture subtitles") and not choices.retry_button.visible, "Picture subtitles explain burn-in without offering a download retry")
	await app.playback.select_subtitle(-1)
	check(not app.playback.session.burn_subtitles and app.playback.subtitles.index == -1 and video.paused, "Turning off burned-in subtitles reopens a stream without them")
	check(app.playback.session.method == "DirectStream", "Removing burn-in restores video copying when the decoder accepted the original video")
	app.player_overlay.show_menu("audio")
	check(not choices.buttons[2].disabled, "Track choices become available again when replacement playback is prepared")
	api.wait_for_frame = true
	app.playback.select_audio(2)
	check(app.playback.seeking, "Selecting another track starts an asynchronous restart")
	app.player_overlay.close_menu()
	for frame in range(6): await process_frame
	check(not app.player_overlay.quick_access.visible and not app.playback.seeking, "An asynchronous track change does not reopen a dismissed Quick Access panel")
	await check_short_track_lists(app, choices)
	var many_streams: Array = []
	for index in range(24): many_streams.append({"Type": "Audio", "Index": index, "DisplayTitle": "Audio track %d with a longer display title" % index})
	app.playback.session.source["MediaStreams"] = many_streams
	app._show_tracks("Audio")
	await process_frame
	await process_frame
	choices.buttons[23].grab_focus()
	for frame in range(4): await process_frame
	check(choices.scroll.scroll_vertical > 0 and choices.buttons[23].get_global_rect().end.y <= choices.scroll.get_global_rect().end.y, "Long track lists scroll to the keyboard-focused choice")
	check(app.player_overlay.quick_access.get_global_rect().end.y < app.player_overlay.submenu_buttons["audio"].get_global_rect().position.y, "Long track lists keep the player buttons accessible")
	check(app.player_overlay.quick_access.get_global_rect().position.y >= 0, "The combined audio menu fits inside the player viewport with long track lists")
	check(app.player_overlay.volume_control.is_visible_in_tree(), "Volume stays accessible while the audio track list scrolls")
	await check_subtitle_status(app, choices)
	app.playback.session.started = false
	await app._stop(false)
	check(app.playback.subtitles.index == -1 and app.subtitle_overlay.text.is_empty(), "Stopping clears subtitle display and selection")
	app.queue_free()
	await process_frame

func check_short_track_lists(app: Node, choices: PlayerTracksMenu) -> void:
	var session: PlaybackSession = app.playback.session
	session.source["MediaStreams"] = [
		{"Type": "Audio", "Index": 2, "DisplayTitle": "English - Dolby Digital Plus - Surround 5.1 - Default"},
		{"Type": "Audio", "Index": 3, "DisplayTitle": "Dutch - Commentary with the director and cast - Stereo"}
	]
	app._show_tracks("Audio")
	for frame in range(4): await process_frame
	for index in [2, 3]:
		var button: Button = choices.buttons[index]
		check(button.size.y > button.custom_minimum_size.y, "The audio title wraps onto a second line")
		check(choices.scroll.get_global_rect().encloses(button.get_global_rect()), "The full audio track button fits in the list")
	check(not choices.scroll.get_v_scroll_bar().visible, "Two wrapped audio tracks fit without scrolling")
	for mode in ["original", "auto"]:
		session.active_playback_mode = mode
		app.player_overlay.show_menu("subtitles")
		app.playback.subtitles.clear()
		for frame in range(4): await process_frame
		check(choices.body.get_child_count() == 1 and choices.body.get_child(0) is Label and not choices.status_row.visible, "Without subtitles only one message is shown in " + mode)
		check(choices.scroll.get_global_rect().encloses(choices.body.get_child(0).get_global_rect()), "The empty subtitle message fits without scrolling")

func check_subtitle_status(app: Node, choices: PlayerTracksMenu) -> void:
	var server := TCPServer.new()
	if server.listen(0, "127.0.0.1") != OK:
		check(false, "Start a local server for delayed subtitles")
		return
	app.api.server = "http://127.0.0.1:%d" % server.get_local_port()
	var track: SubtitleTrack = app.playback.subtitles
	var streams := []
	for index in range(24): streams.append({"Type": "Subtitle", "Index": index, "Codec": "srt"})
	app.playback.session.source["MediaStreams"] = streams
	app._show_tracks("Subtitle")
	choices.buttons[3].pressed.emit()
	for frame in range(4): await process_frame
	check(choices.status_row.visible and choices.subtitle_status.text == "Loading subtitles..." and not choices.retry_button.visible, "Pending subtitles show loading feedback without a retry action")
	track.request.request_completed.emit(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray())
	for frame in range(4): await process_frame
	check(choices.buttons[3].button_pressed and choices.subtitle_status.text == "Could not load subtitles." and choices.retry_button.is_visible_in_tree(), "A timeout shows a retry action for the selected track")
	check(choices.subtitle_status.get_global_rect().position.y >= choices.scroll.get_global_rect().end.y and choices.size.y <= choices.maximum_height, "Subtitle feedback stays below long lists inside the menu height limit")
	choices.retry_button.pressed.emit()
	check(track.index == 3 and track.request != null and not choices.retry_button.visible, "Retry reloads the same subtitle track and hides the action")
	app.player_overlay.show_menu("audio")
	track.request.request_completed.emit(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), "WEBVTT\n".to_utf8_buffer())
	await track.changed
	check(not choices.subtitle_status.is_visible_in_tree(), "Subtitle failures stay out of the audio menu")
	app.player_overlay.show_menu("subtitles")
	check(choices.subtitle_status.text == "No readable subtitle cues were returned." and choices.retry_button.visible, "Reopening the menu shows a retry action for unreadable cues")
	choices.retry_button.pressed.emit()
	var previous := track.request
	choices.buttons[7].pressed.emit()
	previous.request_completed.emit(HTTPRequest.RESULT_SUCCESS, 500, PackedStringArray(), PackedByteArray())
	check(choices.buttons[7].button_pressed and choices.subtitle_status.text == "Loading subtitles...", "A cancelled request cannot overwrite the next track's status")
	var old_cues := "00:01.000 --> 00:04.000\nOld\n\n".repeat(2000)
	track.request.request_completed.emit(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), old_cues.to_utf8_buffer())
	choices.buttons[8].pressed.emit()
	check(track.index == 8 and track.cues.is_empty(), "A new track can be selected while a large subtitle file is parsing")
	track.request.request_completed.emit(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), "WEBVTT\n\n00:01.000 --> 00:04.000\nHello".to_utf8_buffer())
	await track.changed
	await process_frame
	await process_frame
	check(choices.buttons[8].button_pressed and not choices.status_row.visible, "Loaded subtitles show only the selected track")
	check(track.text_at(1200) == "Hello" and track.text_at(1300) == "Hello", "The current cue is reused between boundaries")
	check(choices.scroll.size.y == choices.maximum_height, "The track list reclaims the status row after loading")
	choices.buttons[-1].pressed.emit()
	check(choices.buttons[-1].button_pressed and not choices.status_row.visible, "Selecting Off leaves no extra subtitle message")
	server.stop()
