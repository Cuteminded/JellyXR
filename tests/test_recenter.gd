extends SceneTree

class FixtureApi extends JellyfinClient:
	func request(_path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, _body: Dictionary = {}) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

class FixtureVideo extends VideoBackend:
	func available() -> bool: return true
	func open(_url: String, _authorization: String, _start_ms: int) -> void: pass
	func stop() -> void: pass

class FixtureSession extends PlaybackSession:
	func open(selected: Dictionary, _transcode: bool = false, _continuing: bool = false) -> void: item = selected
	func report(_event: String, _paused: bool = false) -> void: pass

var calls := 0

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	var startup := StartupRecenter.new()
	root.add_child(startup)
	startup.ready_to_center.connect(func(): calls += 1)
	startup.update_tracking(false, 10.0)
	assert(calls == 0, "Do not center before headset tracking starts")
	startup.update_tracking(true, 0.2)
	startup.update_tracking(false, 0.1)
	startup.update_tracking(true, 0.2)
	assert(calls == 0, "Tracking loss resets the settling period")
	startup.update_tracking(true, 0.2)
	assert(calls == 1, "Stable tracking centers once")
	startup.update_tracking(true, 10.0)
	assert(calls == 1, "Normal head movement does not keep recentering")
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	var added_interface := xr == null
	if added_interface:
		xr = OpenXRInterface.new()
		XRServer.add_interface(xr)
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	var menu_transform: Transform3D = app.panel.global_transform
	var movie_transform: Transform3D = app.screen.global_transform
	app.world.camera.position += Vector3(0.4, 0.2, 0.0)
	app.world.camera.rotate_y(0.5)
	root.use_xr = true
	app.panel.show()
	app._toggle_menu()
	assert(not app.panel.visible, "The controller hides the menu")
	app._toggle_menu()
	assert(app.panel.visible, "The controller shows the menu again")
	assert(app.panel.global_transform == menu_transform, "Menu toggling preserves its world position and orientation")
	assert(app.screen.global_transform == movie_transform, "Menu toggling does not reposition the movie")
	app.display.recenter()
	assert(app.panel.global_transform != menu_transform, "Explicit recenter still follows the current viewing position")
	app.playback.state = app.playback.PlaybackState.PREPARING
	app.screen.show()
	var screen_transform: Transform3D = app.screen.global_transform
	app._toggle_menu()
	assert(app.player_overlay.is_visible_in_tree() and not app.panel.visible, "Playback toggles the screen overlay instead of the main menu")
	assert(app.player_overlay.get_parent() == app.screen, "The overlay follows the movie screen")
	app._toggle_menu()
	assert(not app.player_overlay.visible and app.screen.global_transform == screen_transform, "Hiding the overlay does not move the movie")
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	app.navigation.show_settings()
	assert(app.panel.visible and not app.player_overlay.visible, "Settings open in the main window")
	var menu_material: StandardMaterial3D = app.panel.material_override
	assert(not menu_material.no_depth_test, "Main-window pages respect controller depth")
	app._show_playback()
	assert(not app.panel.visible and app.player_overlay.visible, "Returning from settings restores the overlay")
	var before_reset: Transform3D = app.screen.global_transform
	app.world.camera.position += Vector3(0.5, 0.1, 0.2)
	app.world.camera.rotate_y(0.4)
	xr.pose_recentered.emit()
	await process_frame
	await process_frame
	assert(app.screen.global_transform != before_reset, "Headset recenter moves the movie to the new viewing position")
	assert(app.screen.global_basis.is_equal_approx(app.world.camera.global_basis), "Headset recenter uses the current viewing direction")
	assert(app.panel.global_position.is_equal_approx(app.world.camera.global_position - app.world.camera.global_basis.z * 2.7), "Headset recenter also moves the library menu")
	assert(not app.panel.visible and app.player_overlay.visible, "Headset recenter preserves menu visibility")
	check_menu_placement(app)
	await check_playback_placement(app)
	check_projection_placement(app)
	check_screen_follow(app)
	app.playback.state = app.playback.PlaybackState.IDLE
	root.use_xr = false
	if added_interface: XRServer.remove_interface(xr)
	print("Startup recenter checks: PASS")
	quit()

func check_projection_placement(app: Node) -> void:
	for environment in ["Void", "Passthrough", "Cinema", "Theatre"]:
		app.settings.environment = environment
		app.display.change_environment()
		app.display.recenter()
		var screen_transform: Transform3D = app.screen.global_transform
		var cinema_transform: Transform3D = app.world.cinema.global_transform
		var panorama_basis: Basis = app.world.panorama.global_basis
		var menu_transform: Transform3D = app.panel.global_transform
		for projection in [VideoProjection.Mode.EQUIRECTANGULAR_180, VideoProjection.Mode.EQUIRECTANGULAR, VideoProjection.Mode.SCREEN]:
			app.world.camera.position += Vector3(0.4, 0.2, 0.3)
			app.world.camera.rotate_y(0.5)
			app.display.select_projection(projection)
			assert(app.screen.global_transform.is_equal_approx(screen_transform), "Changing projection preserves screen placement")
			assert(app.world.cinema.global_transform.is_equal_approx(cinema_transform), "Changing projection preserves cinema placement")
			assert(app.world.panorama.global_basis.is_equal_approx(panorama_basis), "Changing projection preserves panorama direction")
			assert(app.panel.global_transform.is_equal_approx(menu_transform), "Changing projection preserves menu placement")
			assert(app.world.panoramic == (projection != VideoProjection.Mode.SCREEN), "Changing projection still updates the projection mode")

func check_screen_follow(app: Node) -> void:
	app.settings.follow_screen = true
	app.settings.distance = 4.0
	app.settings.height = 0.4
	app.display.projection_mode = VideoProjection.Mode.SCREEN
	var menu_transform: Transform3D = app.panel.global_transform
	for environment in ["Void", "Passthrough"]:
		app.settings.environment = environment
		app.world.camera.position += Vector3(0.5, 0.2, -0.3)
		app.world.camera.rotation = Vector3(0.3, 0.7, 0.2)
		app.display.update_follow()
		assert(app.screen.global_basis.is_equal_approx(app.world.camera.global_basis), "Following tracks head rotation in adjustable environments")
		var expected: Vector3 = app.world.camera.global_position - app.world.camera.global_basis.z * 4.0 + app.world.camera.global_basis.y * 0.2
		assert(app.screen.global_position.is_equal_approx(expected), "Following tracks translation and preserves distance and height")
		assert(app.panel.global_transform.is_equal_approx(menu_transform), "Following the movie does not move the settings window")
	app.settings.follow_screen = false
	var stationary: Transform3D = app.screen.global_transform
	app.world.camera.position += Vector3.ONE
	app.world.camera.rotate_y(0.4)
	app.display.update_follow()
	assert(app.screen.global_transform.is_equal_approx(stationary), "Disabling following leaves the screen at its last position")
	app.settings.follow_screen = true
	for environment in ["Cinema", "Theatre"]:
		app.settings.environment = environment
		app.display.change_environment()
		var fixed_screen: Transform3D = app.screen.global_transform
		app.world.camera.position += Vector3.ONE
		app.world.camera.rotate_y(0.4)
		app.display.update_follow()
		assert(app.screen.global_transform.is_equal_approx(fixed_screen), "Cinema and Theatre screens never follow head movement")
	app.settings.environment = "Void"
	for projection in [VideoProjection.Mode.EQUIRECTANGULAR_180, VideoProjection.Mode.EQUIRECTANGULAR]:
		app.display.projection_mode = projection
		var before: Transform3D = app.screen.global_transform
		var panorama: Basis = app.world.panorama.global_basis
		app.world.camera.rotate_y(0.4)
		app.display.update_follow()
		assert(app.screen.global_transform.is_equal_approx(before) and app.world.panorama.global_basis.is_equal_approx(panorama), "Following does not rotate immersive video with the head")
	app.settings.follow_screen = false
	app.display.projection_mode = VideoProjection.Mode.SCREEN

func check_playback_placement(app: Node) -> void:
	app.api.queue_free()
	app.api = FixtureApi.new()
	app.add_child(app.api)
	app.playback.video.queue_free()
	app.playback.session.queue_free()
	app.playback.video = FixtureVideo.new()
	app.playback.session = FixtureSession.new()
	app.add_child(app.playback.video)
	app.add_child(app.playback.session)
	for environment in ["Void", "Cinema", "Theatre"]:
		app.settings.environment = environment
		app.display.change_environment()
		app.display.recenter()
		var screen_transform: Transform3D = app.screen.global_transform
		var cinema_transform: Transform3D = app.world.cinema.global_transform
		var panorama_basis: Basis = app.world.panorama.global_basis
		app.world.camera.position += Vector3(0.4, 0.2, 0.3)
		app.world.camera.rotate_y(0.5)
		await app._start({"Id": environment})
		assert(app.screen.global_transform.is_equal_approx(screen_transform), "Starting an item preserves screen placement")
		for path in ["Normal.mp4", "Beach.VR180.mp4", "Beach.360.mp4", "Normal.mp4"]:
			await app._play_stream("", {"Path": path}, 0)
			assert(app.screen.global_transform.is_equal_approx(screen_transform), "Starting a stream preserves screen placement")
			assert(app.world.cinema.global_transform.is_equal_approx(cinema_transform), "Starting a stream preserves cinema placement")
			assert(app.world.panorama.global_basis.is_equal_approx(panorama_basis), "Starting a stream preserves panorama direction")
			app.world.camera.rotate_y(0.2)

func check_menu_placement(app: Node) -> void:
	for environment in ["Theatre", "Cinema", "Void"]:
		app.settings.environment = environment
		app.display.change_environment()
		for pitch in [-70.0, -30.0, 0.0]:
			app.world.camera.rotation = Vector3(deg_to_rad(pitch), 0.4, 0.3)
			app.display.recenter()
			assert(app.panel.global_basis.is_equal_approx(app.world.camera.global_basis), "Menu recenter preserves the viewing direction")
			assert(app.panel.global_position.is_equal_approx(app.world.camera.global_position - app.world.camera.global_basis.z * 2.7), "Room geometry does not shift the menu position")
