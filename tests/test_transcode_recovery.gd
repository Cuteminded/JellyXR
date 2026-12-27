extends SceneTree

class FixtureApi extends JellyfinClient:
	var reports: Array[Dictionary] = []
	var media_streams: Array = []
	var progress_during_stop: Callable
	func request(path: String, method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
		reports.append({"path": path, "method": method, "body": body.duplicate(true)})
		if path == "/Sessions/Playing/Stopped":
			progress_during_stop.call()
			await get_tree().process_frame
		var source := {"Id": "source", "SupportsDirectStream": true, "TranscodingUrl": "/video/master.m3u8", "MediaStreams": media_streams}
		return {"ok": true, "data": {"PlaySessionId": "recovered", "MediaSources": [source]}}

class FixtureVideo extends VideoBackend:
	var position := 0
	var opened_at := -1
	var decode_rejected := false
	var stops := 0
	func available() -> bool: return true
	func position_ms() -> int: return position
	func active_decode_support() -> DecodeSupport:
		return DecodeSupport.UNSUPPORTED if decode_rejected else DecodeSupport.UNKNOWN
	func stop() -> void:
		stops += 1
		position = 0
		paused = false
		decode_rejected = false
	func toggle_pause() -> void: paused = not paused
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
	app.playback.session.video_backend = video
	video.failed.connect(app.playback.video_failed)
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
		await app.playback.session.wait_for_cleanup()
	await check_terminal_failures(app, api, video)
	await check_rejected_replacement(app, api, video)
	app.playback.state = app.playback.PlaybackState.IDLE
	app.queue_free()
	await process_frame
	print("Transcode recovery checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_terminal_failures(app: Node, api: FixtureApi, video: FixtureVideo) -> void:
	var session: PlaybackSession = app.playback.session
	api.reports.clear()
	video.stops = 0
	video.failed.emit("Fallback failed before the first frame")
	check(app.playback.state == app.playback.PlaybackState.FAILED, "A rejected fallback ends recovery")
	check(api.reports.size() == 1 and is_encoding_cleanup(api.reports[0]), "An unprepared fallback releases its encoding without reporting playback")
	check(video.stops == 1, "A rejected fallback closes the decoder once")
	await session.finish_reporting()
	check(api.reports.size() == 1, "Repeated cleanup cannot release the same encoding twice")
	for original in [true, false]:
		session.active_playback_mode = "original" if original else "auto"
		session.method = "DirectPlay" if original else "Transcode"
		app.playback.state = app.playback.PlaybackState.PREPARING
		app.playback.video_prepared()
		api.reports.clear()
		video.stops = 0
		video.position = 12345
		video.failed.emit("Decoder failed during playback")
		await session.wait_for_cleanup()
		await process_frame
		check(app.playback.state == app.playback.PlaybackState.FAILED and video.stops == 1, "Terminal failure stops the decoder once")
		check(api.reports.size() == (1 if original else 2), "Terminal failure never retries playback")
		if api.reports.is_empty(): continue
		var report: Dictionary = api.reports[0]
		check(report.path == "/Sessions/Playing/Stopped" and report.body.PositionTicks == 123450000, "Terminal failure reports the final position")
		if not original: check(is_encoding_cleanup(api.reports.back()), "Failed transcoding releases the encoding after Stopped")

func is_encoding_cleanup(request: Dictionary) -> bool:
	return request.method == HTTPClient.METHOD_DELETE and request.path.begins_with("/Videos/ActiveEncodings?") and "PlaySessionId=recovered" in request.path

func check_rejected_replacement(app: Node, api: FixtureApi, video: FixtureVideo) -> void:
	api.reports.clear()
	api.media_streams = [{"Type": "Audio", "Index": 2}, {"Type": "Audio", "Index": 3}, {"Type": "Subtitle", "Index": 5, "Codec": "pgssub"}]
	api.progress_during_stop = func():
		video.decode_rejected = true
		app._process(0.25)
		check(app.playback.seeking, "The closed decoder cannot trigger a fallback during cleanup")
		video.decode_rejected = false
	app.playback.session.method = "DirectPlay"
	app.playback.session.fallback_attempted = false
	app.playback.session.started = true
	app.playback.state = app.playback.PlaybackState.PAUSED
	video.paused = true
	video.position = 42000
	await app.playback.select_audio(2)
	check(app.playback.seeking and app.playback.session.method == "DirectStream", "The replacement decoder is waiting for its first frame")
	video.decode_rejected = true
	app._process(0.25)
	app._process(0.25)
	check(app.playback.state == app.playback.PlaybackState.RECOVERING and app.playback.session.method == "Transcode", "Hardware rejection before the first frame triggers recovery")
	check(api.reports.size() == 4 and is_encoding_cleanup(api.reports[2]) and video.opened_at == 42000, "Recovery releases the rejected remux before retrying once at the paused position")
	app.playback.video_prepared()
	check(video.paused and app.playback.state == app.playback.PlaybackState.PAUSED, "Recovery preserves the paused state")
	await check_recovered_tracks(app, api)

func check_recovered_tracks(app: Node, api: FixtureApi) -> void:
	var session: PlaybackSession = app.playback.session
	await app.playback.select_audio(3)
	var request: Dictionary = api.reports.back().body
	check(request.AudioStreamIndex == 3 and not request.AllowVideoStreamCopy and session.method == "Transcode", "Changing audio after recovery keeps the rejected video transcoded")
	app.playback.video_prepared()
	await app.playback.select_quality("auto", 720, 24)
	app.playback.video_prepared()
	await app.playback.select_subtitle(5)
	check(session.burn_subtitles, "Picture subtitles enable burn-in after recovery")
	app.playback.video_prepared()
	await app.playback.select_subtitle(-1)
	request = api.reports.back().body
	check(request.SubtitleStreamIndex == -1 and not request.AllowVideoStreamCopy and session.method == "Transcode", "Removing burn-in after a quality change preserves decoder recovery")
	app.playback.video_prepared()
	await app.playback.select_quality("original", 720, 24)
	check(session.method == "DirectStream" and api.reports.back().body.AllowVideoStreamCopy, "Explicit Original mode overrides decoder recovery")
	app.playback.video_prepared()
	await app.playback.select_quality("auto", 720, 24)
	check(session.method == "Transcode", "Automatic remembers the rejected video for the current item")
	await session.open({"Id": "next-movie"})
	check(api.reports.back().body.AllowVideoStreamCopy, "A new item does not inherit the previous decoder rejection")
