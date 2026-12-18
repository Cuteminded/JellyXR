extends SceneTree

class FakeVideo extends AndroidVideo:
	var last_seek := -1
	var opened_at := -1
	var position := 30000
	var duration := 120000
	var seekable := false
	func position_ms() -> int: return position
	func duration_ms() -> int: return duration
	func is_seekable() -> bool: return seekable
	func seek(value: int) -> void: last_seek = value
	func open(_url: String, _authorization: String, start_ms: int) -> void: opened_at = start_ms
	func stop() -> void: pass

class FakeSession extends PlaybackSession:
	var opened_at := -1
	var stopped_at := -1
	func report(event: String, _paused: bool = false) -> void:
		if event == "Stopped": stopped_at = position_ticks
	func open(_selected: Dictionary, _transcode: bool = false, _continuing: bool = false) -> void:
		opened_at = position_ticks

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	var video := FakeVideo.new()
	var session := FakeSession.new()
	app.add_child(video)
	app.add_child(session)
	app.playback.video = video
	app.playback.session = session
	app.playback.state = app.playback.PlaybackState.PLAYING
	await check_unknown_duration(app, video, session)
	session.source = {"RunTimeTicks": 72000000000}
	await app.playback.seek_to(80000)
	assert(video.last_seek == 80000, "Direct play seeks the native decoder")
	session.method = "Transcode"
	session.source["TranscodingUrl"] = "/Videos/fixture/master.m3u8?MediaSourceId=fixture"
	await app.playback.seek_to(95000)
	assert(video.last_seek == 95000, "HLS seeks the full movie timeline in the decoder")
	assert(session.opened_at == -1 and session.stopped_at == -1, "HLS seeking keeps the current stream open")
	session.position_ticks = 450000000
	await app._play_stream("https://fixture.invalid/master.m3u8", {}, 45000)
	assert(video.opened_at == 45000, "HLS resume passes the absolute movie position to the decoder")
	assert(app.playback.reporting.offset_ticks == 0, "HLS progress does not add the resume position twice")
	app.playback.state = app.playback.PlaybackState.PLAYING
	video.paused = true
	await app.playback.seek_to(10000)
	assert(video.last_seek == 10000 and video.paused, "HLS can seek backward while preserving pause")
	session.method = "DirectStream"
	await app.playback.seek_to(20000)
	assert(video.last_seek == 20000 and session.opened_at == -1 and session.stopped_at == -1, "DirectStream HLS seeks in the active decoder")
	session.method = "Transcode"
	session.source.erase("TranscodingUrl")
	app.playback.reporting.offset_ticks = 6000000000
	video.paused = true
	await app.playback.seek_to(90000)
	assert(session.stopped_at == 6300000000, "Stop reporting includes the transcode offset")
	assert(session.opened_at == 900000000, "Transcode seeking requests the absolute movie time, including before the old stream start")
	assert(app.playback.pause_on_ready and app.playback.seeking, "Paused state survives the stream restart")
	assert(app.playback.duration_ms() == 7200000, "Total duration comes from the movie rather than a shortened stream")
	app.playback.state = app.playback.PlaybackState.IDLE
	print("Playback seek checks: PASS")
	quit()

func check_unknown_duration(app: Node, video: FakeVideo, session: FakeSession) -> void:
	video.duration = 0
	video.position = 300000
	app._update_timeline()
	var back: Button = app.player_overlay.back_button
	var forward: Button = app.player_overlay.forward_button
	assert(back.disabled and forward.disabled, "Unknown duration needs a seekable decoder for skips")
	app._controller_playback_action("forward")
	assert(video.last_seek == -1, "A shortcut cannot restart an unseekable stream")
	video.seekable = true
	app._update_timeline()
	assert(not back.disabled and not forward.disabled and not app.player_overlay.timeline.slider.editable)
	forward.pressed.emit()
	assert(video.last_seek == 310000, "Forward skips ten seconds without a duration")
	await app.playback.seek_to(0)
	assert(video.last_seek == 310000, "A stale absolute seek is ignored without a duration")
	session.method = "Transcode"
	session.source = {"TranscodingUrl": "/master.m3u8"}
	app._controller_playback_action("back")
	assert(video.last_seek == 290000, "HLS can skip backward without a duration")
	video.position = 5000
	back.pressed.emit()
	assert(video.last_seek == 0, "Backward skips stop at the beginning")
	session.source.clear()
	video.last_seek = -1
	app._update_timeline()
	app._controller_playback_action("forward")
	assert(back.disabled and forward.disabled and video.last_seek == -1)
	assert(session.opened_at == -1 and session.stopped_at == -1, "Unknown duration never restarts a progressive stream")
	session.method = "DirectPlay"
	video.seekable = false
	video.duration = 120000
	video.position = 115000
	app._update_timeline()
	assert(not forward.disabled and not back.disabled and app.player_overlay.timeline.slider.editable)
	forward.pressed.emit()
	assert(video.last_seek == 119000, "Once duration is known, skips keep the end margin")
	video.position = 30000
