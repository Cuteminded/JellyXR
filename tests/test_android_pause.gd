extends SceneTree

class FixtureApi extends JellyfinClient:
	var reports: Array[Dictionary] = []

	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
		reports.append({"path": path, "body": body})
		return {"ok": true, "data": {}}

class FixtureBridge extends RefCounted:
	var paused := false
	var version := 0
	var version_reads := 0
	var matrix_reads := 0

	func texture_transform_version() -> int:
		version_reads += 1
		return version

	func texture_transform() -> PackedFloat32Array:
		matrix_reads += 1
		return PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])

	func set_paused(value: bool) -> void: paused = value
	func position_ms() -> int: return 42000
	func duration_ms() -> int: return 120000
	func buffered_position_ms() -> int: return -1
	func is_buffering() -> bool: return false
	func stop_video() -> void: pass

func _initialize() -> void:
	call_deferred("run_checks")

func check_transform(video: AndroidVideo, bridge: FixtureBridge) -> void:
	video._process(0.01)
	assert(bridge.version_reads == 0, "Closed streams skip texture polling")
	video.stream_open = true
	video._process(0.01)
	assert(bridge.matrix_reads == 0 and not video.frame_visible, "No transform is read before the first frame")
	bridge.version = 1
	for frame in range(5): video._process(0.01)
	assert(video.frame_visible and bridge.matrix_reads == 1, "Identical frames reuse the shader transform")
	bridge.version = 2
	video._process(0.01)
	assert(bridge.matrix_reads == 2, "A new transform is applied once")
	video.stop()
	video.stream_open = true
	video._process(0.01)
	assert(bridge.matrix_reads == 3 and video.frame_visible, "A new stream always applies its first transform")
	video.stop()

func run_checks() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	var video := AndroidVideo.new()
	var bridge := FixtureBridge.new()
	var api := FixtureApi.new()
	app.api.free()
	app.api = api
	app.playback.video.free()
	app.playback.video = video
	root.add_child(app)
	video.bridge = bridge
	video.set_process(false)
	check_transform(video, bridge)
	var session: PlaybackSession = app.playback.session
	session.item = {"Id": "movie"}
	session.source = {"Id": "source"}
	session.session_id = "session"
	app.playback.stream_opened()
	video.prepared.emit()
	api.reports.clear()
	bridge.paused = true
	video.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	video.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert(video.paused and app.playback.state == app.playback.PlaybackState.PAUSED, "The Android lifecycle pause reaches the player")
	assert(app.player_overlay.pause_button.accessibility_name == "Play")
	assert(api.reports.size() == 1 and api.reports[0].path == "/Sessions/Playing/Progress")
	assert(api.reports[0].body.IsPaused and api.reports[0].body.PositionTicks == 420000000)
	app._player_action("pause")
	assert(not bridge.paused and not video.paused and app.playback.state == app.playback.PlaybackState.PLAYING)
	assert(not api.reports.back().body.IsPaused and app.player_overlay.pause_button.accessibility_name == "Pause")
	for state in [app.playback.PlaybackState.PREPARING, app.playback.PlaybackState.RESTARTING, app.playback.PlaybackState.RECOVERING]:
		await app._stop(false)
		api.reports.clear()
		app.playback.state = state
		video.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		assert(api.reports.is_empty(), "No premature progress while loading")
		app.playback.stream_opened()
		video.paused = false
		bridge.paused = false
		video.prepared.emit()
		assert(video.paused and bridge.paused and api.reports.back().body.IsPaused, "A pending decoder starts paused after backgrounding")
	await app._stop(false)
	video.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert(app.playback.state == app.playback.PlaybackState.IDLE)
	app.queue_free()
	await process_frame
	print("Android lifecycle pause checks: PASS")
	quit()
