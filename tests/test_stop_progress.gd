extends SceneTree

class FixtureStore extends SessionStore:
	func clear_session() -> Error: return OK

class FixtureApi extends JellyfinClient:
	signal release_stop
	signal release_cleanup
	signal release_logout
	signal release_open
	var hold_cleanup := false
	var hold_open := false
	var reports: Array[Dictionary] = []
	var hold_stop := false

	func request(path: String, method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
		reports.append({"path": path, "method": method, "body": body.duplicate(true)})
		if hold_stop and path == "/Sessions/Playing/Stopped": await release_stop
		if hold_cleanup and method == HTTPClient.METHOD_DELETE: await release_cleanup
		if hold_open and path.ends_with("/PlaybackInfo"): await release_open
		if path == "/Sessions/Logout": await release_logout
		await get_tree().process_frame
		if path.ends_with("/PlaybackInfo"):
			var source := {"Id": body.get("MediaSourceId", "new-source"), "SupportsDirectPlay": true, "TranscodingUrl": "/new.m3u8"}
			return {"ok": true, "data": {"PlaySessionId": "replacement", "MediaSources": [source]}}
		return {"ok": true, "data": {}}

class FixtureVideo extends VideoBackend:
	var position := 0

	func available() -> bool: return true
	func open(_url: String, _authorization: String, _start_ms: int) -> void: prepared.emit()
	func toggle_pause() -> void: paused = not paused
	func position_ms() -> int: return position
	func stop() -> void: position = 0

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	app.api.queue_free()
	app.playback.video.queue_free()
	var api := FixtureApi.new()
	var video := FixtureVideo.new()
	app.add_child(api)
	app.add_child(video)
	app.api = api
	app.playback.video = video
	app.playback.session.api = api
	app.playback.session.video_backend = video
	video.prepared.connect(app.playback.video_prepared)
	await check_stop_positions(app, api, video)
	await check_concurrent_stops(app, api)
	await check_interrupted_restarts(app, api)
	await check_progress(app, api, video)
	await check_overlapping_stop(app, api)
	await check_error_cleanup(app, api, video)
	await check_background_cleanup(api)
	await check_sign_out(app, api)
	app.queue_free()
	await process_frame
	print("Stop progress checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_stop_positions(app: Node, api: FixtureApi, video: FixtureVideo) -> void:
	app.playback.session.item = {"Id": "movie", "RunTimeTicks": 72000000000}
	app.playback.session.source = {"Id": "source"}
	app.playback.session.session_id = "session"
	for mode in ["DirectPlay", "HLS", "Transcode"]:
		api.reports.clear()
		app.playback.session.method = "DirectPlay" if mode == "DirectPlay" else "Transcode"
		app.playback.session.source["TranscodingSubProtocol"] = "hls" if mode == "HLS" else ""
		app.playback.session.started = true
		app.playback.session.position_ticks = 6000000000 if mode == "Transcode" else 100000000
		app.playback.reporting.stream_opened(app.playback.session)
		video.position = 123456
		video.paused = mode == "HLS"
		var expected_ticks: int = (6000000000 if mode == "Transcode" else 0) + video.position * 10000
		app.playback.state = app.playback.PlaybackState.PLAYING
		app.player_overlay.stop_button.pressed.emit()
		check(app.playback.state == app.playback.PlaybackState.STOPPING, "The decoder is inactive during stop reporting")
		for frame in range(6): await process_frame
		check(app.playback.state == app.playback.PlaybackState.IDLE, "Stop returns to idle after reporting")
		check(not app.playback.active and video.position == 0, "Stop closes the decoder")
		check(not app.playback.session.started, "Stop closes the playback session")
		check(not api.reports.is_empty(), "Stop sends a Jellyfin request")
		if api.reports.is_empty(): continue
		var report: Dictionary = api.reports[0]
		check(report.path == "/Sessions/Playing/Stopped" and report.method == HTTPClient.METHOD_POST, "Stop posts to Jellyfin's stopped endpoint")
		check(report.body.PositionTicks == expected_ticks, "%s reports the current position before the decoder resets" % mode)
		check(report.body.ItemId == "movie" and report.body.MediaSourceId == "source" and report.body.PlaySessionId == "session", "Stop identifies the playing item and session")
		check(api.reports.size() == (1 if mode == "DirectPlay" else 2), "Stop reports once and cleans up transcoding when needed")

func record_stop(app: Node, finished: Array) -> void:
	await app._stop(false)
	finished.append(true)

func check_concurrent_stops(app: Node, api: FixtureApi) -> void:
	api.reports.clear()
	api.hold_stop = true
	api.hold_cleanup = true
	app.playback.state = app.playback.PlaybackState.PLAYING
	app.playback.session.started = true
	var finished := []
	record_stop(app, finished)
	record_stop(app, finished)
	check(finished.is_empty() and api.reports.size() == 1, "Both callers wait for a single stop report")
	api.release_stop.emit()
	await process_frame
	check(finished.is_empty() and api.reports.size() == 2, "Both callers also wait for encoding cleanup")
	api.release_cleanup.emit()
	await process_frame
	check(finished.size() == 2 and app.playback.state == app.playback.PlaybackState.IDLE, "Both stops finish after cleanup")
	api.hold_stop = false
	api.hold_cleanup = false

func check_interrupted_restarts(app: Node, api: FixtureApi) -> void:
	api.hold_cleanup = true
	api.hold_open = true
	for recovery in [false, true]:
		api.reports.clear()
		app.playback.state = app.playback.PlaybackState.PLAYING
		app.playback.session.method = "DirectStream"
		app.playback.session.audio_index = 1
		app.playback.session.fallback_attempted = false
		app.playback.session.started = true
		if recovery: app.playback.video_failed("Decoder rejected stream")
		else: app.playback.select_audio(2)
		check(api.reports.size() == 2 and api.reports[0].path.ends_with("/Stopped") and api.reports[1].path.ends_with("/PlaybackInfo"), "Negotiation starts while the old stopped report is pending")
		check(api.reports[0].body.AudioStreamIndex == 1 and api.reports[1].body.AudioStreamIndex == (1 if recovery else 2), "The old stop report keeps the previous audio track")
		await process_frame
		var finished := []
		record_stop(app, finished)
		check(finished.is_empty() and api.reports.size() == 3 and api.reports.back().method == HTTPClient.METHOD_DELETE, "Stop waits for the interrupted stream's encoding cleanup")
		api.release_open.emit()
		await process_frame
		check(not app.playback.active and finished.is_empty(), "A cancelled negotiation cannot reopen the decoder while cleanup is pending")
		api.release_cleanup.emit()
		await process_frame
		check(finished.size() == 1 and api.reports.size() == 3, "The cancelled restart cannot reopen playback after cleanup")
	api.hold_cleanup = false
	api.hold_open = false

func check_progress(app: Node, api: FixtureApi, video: FixtureVideo) -> void:
	api.reports.clear()
	app.playback.session.method = "Transcode"
	app.playback.session.position_ticks = 600000123
	app.playback.reporting.stream_opened(app.playback.session)
	app.playback.state = app.playback.PlaybackState.PREPARING
	app._player_action("pause")
	check(not video.paused, "Pause cannot change a decoder that is still preparing")
	app._process(10.0)
	check(api.reports.is_empty(), "Preparation does not report progress")
	video.prepared.emit()
	app._process(9.0)
	check(api.reports.size() == 1 and api.reports[0].path == "/Sessions/Playing", "The progress interval starts with playback")
	video.position = 10000
	app._process(1.0)
	check(api.reports.size() == 2 and api.reports.back().body.PositionTicks == 700000123, "Periodic progress includes the exact stream offset")
	video.position = 12500
	app._player_action("pause")
	check(app.playback.state == app.playback.PlaybackState.PAUSED, "The pause action updates playback state")
	check(api.reports.back().body.IsPaused and api.reports.back().body.PositionTicks == 725000123, "Pause reports the live decoder position")
	await app._start(app.playback.session.item)
	check(app.playback.state == app.playback.PlaybackState.PLAYING, "Resuming returns to the playing state")
	check(not api.reports.back().body.IsPaused, "Resuming the current item reports playback immediately")
	await process_frame

func check_overlapping_stop(app: Node, api: FixtureApi) -> void:
	api.reports.clear()
	api.hold_stop = true
	app._start({"Id": "superseded"})
	app.playback.session.report("Stopped")
	app.playback.session.report("Progress")
	var events := api.reports.filter(func(request: Dictionary): return request.path.begins_with("/Sessions/Playing"))
	check(events.size() == 1 and events[0].path.ends_with("/Stopped") and not app.playback.session.started, "Pending stop prevents duplicate stops and progress")
	await app._start({"Id": "latest"})
	check(app.playback.ready and app.playback.session.item.Id == "latest", "The replacement decoder starts before the old stop report finishes")
	check(not api.reports.any(func(request: Dictionary): return request.path == "/Sessions/Playing"), "The next Playing report waits for the old Stopped report")
	api.release_stop.emit()
	api.hold_stop = false
	for frame in range(6): await process_frame
	check(app.playback.session.item.Id == "latest" and app.playback.session.started and app.playback.ready, "A delayed stop cannot replace or close a newer stream")
	var cleanup := api.reports.filter(func(request: Dictionary): return request.method == HTTPClient.METHOD_DELETE)
	check(cleanup.size() == 1 and "PlaySessionId=session" in cleanup[0].path, "Cleanup targets the old transcode even after direct playback starts")
	var playing := api.reports.filter(func(request: Dictionary): return request.path == "/Sessions/Playing")
	check(playing.size() == 1 and playing[0].body.ItemId == "latest", "Only the new stream starts reporting after the old stop completes")

func check_error_cleanup(app: Node, api: FixtureApi, video: FixtureVideo) -> void:
	api.reports.clear()
	app.playback.subtitles.delay_ms = 250
	app.playback.quality_pending = true
	video.position = 2345
	app._error("Fixture failure")
	video.prepared.emit()
	await process_frame
	check(app.playback.state == app.playback.PlaybackState.FAILED, "Failure persists until a new playback request")
	check(not app.playback.active and not app.playback.ready and not app.screen.visible, "A late prepared signal cannot revive failed playback")
	check(not app.playback.quality_pending and app.playback.subtitles.delay_ms == 0, "Failure clears queued quality and subtitle timing")
	check(api.reports.size() == 1 and api.reports[0].body.PositionTicks == 23450000, "Failure reports the final position once")

func check_background_cleanup(api: FixtureApi) -> void:
	var session := PlaybackSession.new()
	root.add_child(session)
	session.api = api
	api.hold_stop = true
	for scenario in ["new", "reused", "other account"]:
		api.reports.clear()
		session.item = {"Id": "old"}
		session.source = {"Id": "old-source"}
		session.session_id = "previous"
		session.method = "Transcode"
		session.started = true
		session.finish_reporting()
		session.item = {"Id": "new"}
		session.source = {"Id": "new-source"}
		session.session_id = "previous" if scenario == "reused" else "new"
		session.report("Playing")
		session.report("Progress")
		if scenario == "other account": api.token = "different-account"
		check(api.reports.size() == 1, "Playback announcements cannot overtake the stop report")
		api.release_stop.emit()
		await session.wait_for_cleanup()
		await process_frame
		var removed := api.reports.filter(func(request: Dictionary): return request.method == HTTPClient.METHOD_DELETE)
		check(removed.size() == (1 if scenario == "new" else 0), "Late cleanup respects the active stream and account in scenario " + scenario)
		if scenario == "other account":
			check(api.reports.size() == 1, "A new account never receives queued reports from the old account")
		else:
			check(api.reports[1].body.ItemId == "new" and api.reports[1].body.MediaSourceId == "new-source", "The replacement announces its own identity")
	api.hold_stop = false
	session.queue_free()

func check_sign_out(app: Node, api: FixtureApi) -> void:
	app.auth.session_store = FixtureStore.new()
	api.token = "fixture"
	api.user_id = "viewer"
	app.shell.set_signed_in(true)
	await app._start({"Id": "last"})
	await process_frame
	api.reports.clear()
	api.hold_stop = true
	api.hold_cleanup = true
	app.playback.session.method = "Transcode"
	await app.playback.stop(app.playback.StopReason.REPLACE)
	app._sign_out()
	app._sign_out()
	check(not app.shell.signed_in and not app.shell.rail.visible, "Sign-out immediately disables authenticated controls")
	app.navigation.open_library("movies", "Movies")
	app.navigation.load_libraries()
	app.navigation.details({"Id": "other"})
	app._start({"Id": "other"})
	check(api.reports.size() == 1 and not app.shell.signed_in, "Navigation and playback are blocked while stopping")
	api.release_stop.emit()
	for frame in range(4): await process_frame
	check(api.reports.size() == 2 and api.reports.back().method == HTTPClient.METHOD_DELETE, "Sign-out waits for background encoding cleanup")
	api.release_cleanup.emit()
	for frame in range(4): await process_frame
	check(api.reports.size() == 3 and api.reports.back().path == "/Sessions/Logout", "Only one logout follows encoding cleanup")
	app._start({"Id": "late"})
	app.navigation.show_library()
	check(api.reports.size() == 3 and not app.playback.active, "Logout keeps playback and browsing blocked until completion")
	api.release_logout.emit()
	for frame in range(4): await process_frame
	check(api.token.is_empty() and not app.shell.signed_in and not app.navigation.libraries_loaded, "Logout leaves a clean login page")
