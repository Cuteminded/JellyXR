extends SceneTree

class FixtureApi extends JellyfinClient:
	signal release_stop
	var reports: Array[Dictionary] = []
	var hold_stop := false

	func request(path: String, method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
		reports.append({"path": path, "method": method, "body": body.duplicate(true)})
		if hold_stop and path == "/Sessions/Playing/Stopped": await release_stop
		await get_tree().process_frame
		if path.ends_with("/PlaybackInfo"):
			return {"ok": true, "data": {"PlaySessionId": "replacement", "MediaSources": [{"Id": "new-source", "SupportsDirectPlay": true}]}}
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
	await check_progress(app, api, video)
	await check_overlapping_stop(app, api)
	await check_error_cleanup(app, api, video)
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
	check(api.reports.size() == 1 and not app.playback.session.started, "Pending stop prevents duplicate stops and progress")
	await app._start({"Id": "latest"})
	api.release_stop.emit()
	api.hold_stop = false
	for frame in range(6): await process_frame
	check(app.playback.session.item.Id == "latest" and app.playback.session.started and app.playback.ready, "A delayed stop cannot replace or close a newer stream")
	var cleanup := api.reports.filter(func(request: Dictionary): return request.method == HTTPClient.METHOD_DELETE)
	check(cleanup.size() == 1 and "PlaySessionId=session" in cleanup[0].path, "Cleanup targets the old transcode even after direct playback starts")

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
