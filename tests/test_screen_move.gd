extends SceneTree

class FixtureSettings extends JellyXRSettings:
	func load_settings(_path: String = PATH) -> void:
		pass
	func save(_path: String = PATH) -> Error:
		return OK

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	app.settings = FixtureSettings.new()
	root.add_child(app)
	app.set_process(false)
	app.world.set_process(false)
	app.settings.environment = "Void"
	app.screen.show()
	var tracker := XRControllerTracker.new()
	tracker.name = &"left_hand"
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.set_pose(&"aim", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	XRServer.add_tracker(tracker)
	var pointer := LaserPointer.new()
	pointer.tracker = &"left_hand"
	pointer.pose = &"aim"
	pointer.panel = app.panel
	pointer.viewport = app.viewport
	app.world.camera.get_parent().add_child(pointer)
	pointer.set_process(false)
	app.world.pointers.append(pointer)
	pointer.button_pressed.connect(app.world._controller_button_pressed.bind(pointer.tracker))
	pointer.button_released.connect(app.world._controller_button_released.bind(pointer.tracker))
	await process_frame
	app.settings.controller_bindings.assign("left_hand/grip_click", "move_screen")
	app.settings.follow_screen = true
	var initial: Transform3D = app.screen.global_transform
	tracker.set_input(&"grip_click", true)
	assert(app.world.moving_controller == pointer, "The assigned hand starts moving the screen")
	assert(app.screen.global_transform.is_equal_approx(initial), "Grabbing does not snap the screen")
	assert(not app.settings.follow_screen, "Grabbing disables head following")
	var motion := Transform3D(Basis(Vector3.UP, 0.3), Vector3(0.5, 0.2, -0.1))
	pointer.transform = motion
	app.world._update_screen_move()
	assert(app.screen.global_transform.is_equal_approx(motion * initial), "The screen follows controller translation and rotation")
	var moved: Transform3D = app.screen.global_transform
	app.world._controller_button_released("grip_click", &"right_hand")
	assert(app.world.moving_controller == pointer, "The other hand cannot release the screen")
	app.world._controller_button_released("ax_button", &"left_hand")
	assert(app.world.moving_controller == pointer, "Other buttons cannot release the screen")
	tracker.set_input(&"grip_click", false)
	pointer.position += Vector3.ONE
	app.world._update_screen_move()
	assert(app.world.moving_controller == null and app.screen.global_transform.is_equal_approx(moved), "Releasing leaves the screen in place")
	check_subtitle_appearance(app, moved)
	for environment in JellyXRSettings.ROOMS:
		app.settings.environment = environment
		tracker.set_input(&"grip_click", true)
		assert(app.world.moving_controller == null, "Room screens stay fixed")
		tracker.set_input(&"grip_click", false)
	app.settings.environment = "Passthrough"
	app.world.panoramic = true
	tracker.set_input(&"grip_click", true)
	assert(app.world.moving_controller == null, "Panoramic video cannot be grabbed")
	tracker.set_input(&"grip_click", false)
	app.world.panoramic = false
	tracker.set_input(&"grip_click", true)
	assert(app.world.moving_controller == pointer, "Passthrough allows screen movement")
	tracker.invalidate_pose(&"aim")
	await process_frame
	app.world._update_screen_move()
	assert(app.world.moving_controller == null, "Losing tracking releases the screen")
	tracker.set_input(&"grip_click", false)
	tracker.set_pose(&"aim", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	await process_frame
	tracker.set_input(&"grip_click", true)
	app.display.recenter_video()
	assert(app.world.moving_controller == null, "Recentering releases the screen")
	tracker.set_input(&"grip_click", false)
	app.screen.hide()
	tracker.set_input(&"grip_click", true)
	assert(app.world.moving_controller == null, "A hidden screen cannot be grabbed")
	XRServer.remove_tracker(tracker)
	app.queue_free()
	await process_frame
	print("Screen move checks: PASS")
	quit()

func check_subtitle_appearance(app: Node, moved: Transform3D) -> void:
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	app.navigation.show_settings()
	var view := app.page.get_child(0) as SettingsView
	var mesh: Mesh = app.screen.mesh
	var overlay: SubtitleOverlay = app.subtitle_overlay
	var size_before := overlay.font_size
	var height_before := overlay.position.y
	view.subtitle_controls.color_buttons["Yellow"].pressed.emit()
	assert(overlay.modulate == Color.YELLOW, "Subtitle color updates immediately")
	for control in view.subtitle_controls.find_children("*", "Button", true, false):
		if control.accessibility_name in ["Increase text size", "Increase vertical position"]: control.pressed.emit()
	assert(overlay.font_size > size_before and overlay.position.y > height_before, "Subtitle size and position update immediately")
	assert(app.screen.global_transform.is_equal_approx(moved), "Subtitle changes preserve the controller's screen placement")
	assert(app.screen.mesh == mesh, "Subtitle changes leave the screen mesh intact")
