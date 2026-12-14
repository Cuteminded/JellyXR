extends SceneTree

class FixtureApi extends JellyfinClient:
	var reports: Array[Dictionary] = []
	var progress_during_stop: Callable
	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
		reports.append({"path": path, "body": body.duplicate(true)})
		if path == "/Sessions/Playing/Stopped":
			progress_during_stop.call()
			await get_tree().process_frame
		return {"ok": true, "data": {"PlaySessionId": "recovered", "MediaSources": [{"Id": "source", "TranscodingUrl": "/video/master.m3u8"}]}}

class FixtureVideo extends VideoBackend:
	var position := 0
	var opened_at := -1
	var decode_rejected := false
	func available() -> bool: return true
	func position_ms() -> int: return position
	func active_decode_support() -> DecodeSupport:
		return DecodeSupport.UNSUPPORTED if decode_rejected else DecodeSupport.UNKNOWN
	func stop() -> void:
		position = 0
		decode_rejected = false
	func open(_url: String, _authorization: String, start_ms: int) -> void:
		opened_at = start_ms
		position = 0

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
	api.server = "https://fixture.invalid"
	api.progress_during_stop = func(): app._process(10.0)
	app.api = api
	app.playback.video = video
	app.playback.session.api = api
	for sample in [[true, 123456, 300000000, 1234560000], [false, 0, 900000000, 900000000]]:
		api.reports.clear()
		app.playback.session.item = {"Id": "movie", "UserData": {"PlaybackPositionTicks": 300000000}}
		app.playback.session.source = {"Id": "source"}
		app.playback.session.media_source_id = "source"
		app.playback.session.session_id = "original"
		app.playback.session.method = "DirectPlay"
		app.playback.session.active_playback_mode = "auto"
		app.playback.session.started = sample[0]
		app.playback.session.fallback_attempted = false
		app.playback.session.position_ticks = sample[2]
		app.playback.reporting.stream_opened(app.playback.session)
		app.playback.state = app.playback.PlaybackState.PLAYING if sample[0] else app.playback.PlaybackState.PREPARING
		video.position = sample[1]
		if sample[0]:
			await app.playback.video_failed("Fixture decoder failure")
		else:
			video.decode_rejected = true
			app._process(0.25)
		var request: Dictionary = api.reports.back()
		check(app.playback.state == app.playback.PlaybackState.RECOVERING, "Fallback stays in recovery until the decoder is ready")
		check(request.path.ends_with("/PlaybackInfo") and request.body.StartTimeTicks == sample[3], "Fallback requests the current position, including when progress runs during the stopped report")
		check(video.opened_at == int(sample[3] / 10000), "The replacement HLS decoder resumes at the saved position")
		app._process(10.0)
		check(app.playback.session.position_ticks == sample[3], "Loading the replacement stream does not overwrite its resume position")
		if sample[0]:
			check(api.reports[0].body.PositionTicks == sample[3], "The stopped report records the position before the decoder resets")
	app.playback.state = app.playback.PlaybackState.IDLE
	app.queue_free()
	await process_frame
	print("Transcode recovery checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)
