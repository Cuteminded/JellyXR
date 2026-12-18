extends SceneTree

class FixtureSettings extends JellyXRSettings:
	func load_settings(_path: String = PATH) -> void:
		pass
	func save(_path: String = PATH) -> Error:
		return OK

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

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
	check(app.world.moving_controller == pointer, "The assigned hand starts moving the screen")
	check(app.screen.global_transform.is_equal_approx(initial), "Grabbing does not snap the screen")
	check(not app.settings.follow_screen, "Grabbing disables head following")
	var motion := Transform3D(Basis.from_euler(Vector3(0.6, 0.3, -0.2)), Vector3(0.5, 0.2, -0.1))
	pointer.transform = motion
	app.world._update_screen_move()
	check(app.screen.global_transform.is_equal_approx(motion * initial), "The screen follows controller translation and rotation")
	var moved: Transform3D = app.screen.global_transform
	app.world._controller_button_released("grip_click", &"right_hand")
	check(app.world.moving_controller == pointer, "The other hand cannot release the screen")
	app.world._controller_button_released("ax_button", &"left_hand")
	check(app.world.moving_controller == pointer, "Other buttons cannot release the screen")
	tracker.set_input(&"grip_click", false)
	pointer.position += Vector3.ONE
	app.world._update_screen_move()
	check(app.world.moving_controller == null and app.screen.global_transform.is_equal_approx(moved), "Releasing leaves the screen in place")
	check_settings(app, tracker, moved)
	tracker.set_input(&"grip_click", true)
	check(app.world.moving_controller == pointer, "Passthrough allows screen movement")
	tracker.invalidate_pose(&"aim")
	await process_frame
	app.world._update_screen_move()
	check(app.world.moving_controller == null, "Losing tracking releases the screen")
	tracker.set_input(&"grip_click", false)
	tracker.set_pose(&"aim", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	await process_frame
	tracker.set_input(&"grip_click", true)
	app.display.recenter_video()
	check(app.world.moving_controller == null, "Recentering releases the screen")
	tracker.set_input(&"grip_click", false)
	app.screen.hide()
	tracker.set_input(&"grip_click", true)
	check(app.world.moving_controller == null, "A hidden screen cannot be grabbed")
	XRServer.remove_tracker(tracker)
	app.queue_free()
	await process_frame
	print("Screen move failures: ", failures)
	quit(1 if failures else 0)

func check_settings(app: Node, tracker: XRControllerTracker, moved: Transform3D) -> void:
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	app.navigation.show_settings()
	var view := app.page.get_child(0) as SettingsView
	app.world.camera.position += Vector3(0.3, -0.1, 0.4)
	app.world.camera.rotate_y(0.5)
	check_subtitle_appearance(app, view, moved)
	check_screen_shape(app, view, moved)
	var adjusted := check_screen_offsets(app, view, moved)
	check_room_changes(app, view, tracker, adjusted)

func check_grab_disabled(app: Node, tracker: XRControllerTracker, message: String) -> void:
	tracker.set_input(&"grip_click", true)
	check(app.world.moving_controller == null, message)
	tracker.set_input(&"grip_click", false)

func check_subtitle_appearance(app: Node, view: SettingsView, moved: Transform3D) -> void:
	var mesh: Mesh = app.screen.mesh
	var overlay: SubtitleOverlay = app.subtitle_overlay
	var size_before := overlay.font_size
	var height_before := overlay.position.y
	view.subtitle_controls.color_buttons["Yellow"].pressed.emit()
	check(overlay.modulate == Color.YELLOW, "Subtitle color updates immediately")
	for control in view.subtitle_controls.find_children("*", "Button", true, false):
		if control.accessibility_name in ["Increase text size", "Increase vertical position"]: control.pressed.emit()
	check(overlay.font_size > size_before and overlay.position.y > height_before, "Subtitle size and position update immediately")
	check(app.screen.global_transform.is_equal_approx(moved), "Subtitle changes preserve the controller's screen placement")
	check(app.screen.mesh == mesh, "Subtitle changes leave the screen mesh intact")

func check_screen_shape(app: Node, view: SettingsView, moved: Transform3D) -> void:
	var width: HSlider = view.screen_dimensions.get_child(0).get_child(1)
	var curvature: HSlider = view.screen_dimensions.get_child(3).get_child(1)
	width.value = 4.5
	check(is_equal_approx(app.screen.mesh.get_aabb().size.x, 4.5), "Width resizes the screen")
	check(app.screen.global_transform.is_equal_approx(moved), "Width preserves the controller placement")
	curvature.value = 0.8
	check(app.screen.mesh.get_aabb().size.z > 0.0, "Curvature bends the screen")
	check(app.screen.global_transform.is_equal_approx(moved), "Curvature preserves the controller placement")

func check_screen_offsets(app: Node, view: SettingsView, moved: Transform3D) -> Transform3D:
	var distance: HSlider = view.screen_dimensions.get_child(1).get_child(1)
	var height: HSlider = view.screen_dimensions.get_child(2).get_child(1)
	distance.value += 0.5
	var farther := moved.translated_local(Vector3.FORWARD * 0.5)
	check(app.screen.global_transform.is_equal_approx(farther), "Distance moves only along the tilted screen normal")
	height.value -= 0.25
	height.value += 0.1
	var adjusted := farther.translated_local(Vector3.DOWN * 0.15)
	check(app.screen.global_transform.is_equal_approx(adjusted), "Height applies only the latest change along the tilted screen's vertical axis")
	return adjusted

func check_room_changes(app: Node, view: SettingsView, tracker: XRControllerTracker, adjusted: Transform3D) -> void:
	for room in JellyXRSettings.ROOMS:
		view.environment_buttons[room].pressed.emit()
		check_grab_disabled(app, tracker, "Room screens stay fixed in " + room)
		check(app.screen.global_transform.is_equal_approx(app.world.active_room.projection_transform()), "The screen mounts in " + room)
		app.world.camera.position += Vector3.ONE
		app.world.camera.rotate_y(0.2)
	view.environment_buttons["Void"].pressed.emit()
	check(app.screen.global_transform.is_equal_approx(adjusted), "Returning from multiple rooms restores the adjusted position and rotation")
	view.environment_buttons["Cinema"].pressed.emit()
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR_180)
	view.environment_buttons["Passthrough"].pressed.emit()
	check_grab_disabled(app, tracker, "Panoramic video cannot be grabbed")
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	check(app.screen.global_transform.is_equal_approx(adjusted), "Leaving a room during panoramic playback preserves the floating placement")
	view.environment_buttons["Theatre"].pressed.emit()
	app.display.recenter_video()
	var centered: Transform3D = app.world.camera.global_transform
	app.world.camera.position += Vector3.ONE
	view.environment_buttons["Passthrough"].pressed.emit()
	var offset := Vector3(0.0, app.settings.screen_height_offset(), -app.settings.distance)
	check(app.screen.global_transform.is_equal_approx(centered.translated_local(offset)), "An explicit recenter in a room replaces the saved manual placement")
