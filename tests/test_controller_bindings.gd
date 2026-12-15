extends SceneTree

class FixtureVideo extends VideoBackend:
	var position := 45000
	var seek_targets: Array[int] = []

	func toggle_pause() -> void: paused = not paused
	func position_ms() -> int: return position
	func duration_ms() -> int: return 120000
	func seek(milliseconds: int) -> void:
		seek_targets.append(milliseconds)
		position = milliseconds

class FixtureSession extends PlaybackSession:
	func report(_event: String, _paused: bool = false) -> void: pass

var received: Array[String] = []
var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String = "Controller binding check failed") -> void:
	if condition: return
	failures += 1
	push_error(message)

func run_checks() -> void:
	check_bumper_bindings()
	var settings := JellyXRSettings.new()
	var bindings := settings.controller_bindings
	check(bindings.action_for("left_hand/by_button") == "settings")
	check(bindings.action_for("right_hand/by_button") == "library")
	check(bindings.action_for("left_hand/ax_button") == "menu")
	check(bindings.action_for("right_hand/menu_button") == "menu")
	check(bindings.action_for("left_hand/menu_button") == "none")
	bindings.assign("right_hand/menu_button", "pause")
	check(bindings.action_for("right_hand/menu_button") == "menu", "The right Menu button keeps its fixed action")
	check(not ControllerBindings.BUTTONS.has("right_hand/menu_button") and not ControllerBindings.BUTTONS.has("left_hand/menu_button"), "Menu buttons are excluded from remapping")
	bindings.assign("left_hand/by_button", "pause")
	bindings.assign("right_hand/by_button", "none")
	bindings.assign("right_hand/grip_click", "recenter")
	bindings.assign("left_hand/grip_click", "move_screen")
	bindings.assign("left_hand/ax_button", "back")
	settings.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].assign("right_hand/grip_click", "pause")
	settings.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].assign("left_hand/dpad_up", "library")
	settings.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].assign("left_hand/dpad_right", "forward")
	var frame_bindings := settings.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE]
	frame_bindings.assign("left_hand/bumper_click", "back")
	frame_bindings.assign("right_hand/bumper_click", "forward")
	var path := "user://controller-bindings-test.cfg"
	settings.device_id = "controller-test-device"
	check(settings.save(path) == OK)
	var restored := JellyXRSettings.new()
	restored.load_settings(path)
	check(restored.controller_bindings.action_for("left_hand/by_button") == "pause", "Remapping survives a restart")
	check(restored.controller_bindings.action_for("right_hand/by_button") == "none", "Disabled shortcuts survive a restart")
	check(restored.controller_bindings.action_for("right_hand/grip_click") == "recenter")
	check(restored.controller_bindings.action_for("left_hand/grip_click") == "move_screen", "The hold action survives a restart")
	check(restored.controller_bindings.action_for("left_hand/ax_button") == "back", "The back shortcut survives a restart")
	check(restored.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].action_for("right_hand/grip_click") == "pause", "Steam Frame shortcuts are saved separately")
	check(restored.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].action_for("left_hand/dpad_up") == "library")
	check(restored.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].action_for("left_hand/dpad_right") == "forward", "The Steam Frame forward shortcut survives a restart")
	var restored_frame := restored.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE]
	check(restored_frame.action_for("left_hand/bumper_click") == "back")
	check(restored_frame.action_for("right_hand/bumper_click") == "forward")
	check(JellyXRSettings.new().controller_bindings.action_for("left_hand/by_button") == "settings", "Settings instances do not share overrides")
	var config := ConfigFile.new()
	check(config.load(path) == OK)
	config.set_value("controls", "left_hand/by_button", "invalid")
	config.set_value("controls", "right_hand/by_button", ["library"])
	config.set_value("controls", "left_hand/menu_button", "pause")
	config.set_value("controls", "right_hand/menu_button", "pause")
	check(config.save(path) == OK)
	restored.load_settings(path)
	check(restored.controller_bindings.action_for("left_hand/by_button") == "settings", "Invalid actions fall back to defaults")
	check(restored.controller_bindings.action_for("right_hand/by_button") == "library", "Invalid value types fall back to defaults")
	check(restored.controller_bindings.action_for("left_hand/menu_button") == "none", "Reserved inputs cannot be remapped through config")
	check(restored.controller_bindings.action_for("right_hand/menu_button") == "menu", "Old Menu button overrides are ignored")
	var world := ViewingWorld.new()
	world.settings = settings
	world.menu_requested.connect(func(): received.append("menu"))
	world.settings_requested.connect(func(): received.append("settings"))
	world.library_requested.connect(func(): received.append("library"))
	world.playback_action_requested.connect(func(action: String): received.append(action))
	world.recenter_requested.connect(func(): received.append("recenter"))
	for action in ControllerBindings.ACTIONS:
		received.clear()
		bindings.assign("left_hand/primary_click", action)
		world._controller_button_pressed("primary_click", &"left_hand")
		check(received == ([] if action in ["none", "move_screen"] else [action]), "Shortcuts dispatch once and moving needs a tracked controller")
	received.clear()
	world._controller_button_pressed("by_button", &"right_hand")
	world._controller_button_pressed("menu_button", &"left_hand")
	world._controller_button_pressed("trigger_click", &"left_hand")
	world._controller_button_pressed("ax_touch", &"left_hand")
	check(received.is_empty(), "Disabled, reserved, select and touch inputs do not run shortcuts")
	world._controller_button_pressed("menu_button", &"right_hand")
	check(received == ["menu"], "The right Menu button keeps opening playback controls")
	var frame_tracker := controller_tracker(&"left_hand", ControllerBindings.STEAM_FRAME_PROFILE)
	received.clear()
	world._controller_button_pressed("dpad_up", &"left_hand")
	world._controller_button_pressed("dpad_down", &"left_hand")
	world._controller_button_pressed("dpad_right", &"left_hand")
	world._controller_button_pressed("by_button", &"left_hand")
	check(received == ["library", "menu", "forward"], "The native profile dispatches independent D-pad shortcuts")
	var right_frame_tracker := controller_tracker(&"right_hand", ControllerBindings.STEAM_FRAME_PROFILE)
	received.clear()
	world._controller_button_pressed("bumper_click", &"left_hand")
	world._controller_button_pressed("bumper_click", &"right_hand")
	check(received == ["back", "forward"], "Each Steam Frame bumper runs its own shortcut")
	XRServer.remove_tracker(right_frame_tracker)
	XRServer.remove_tracker(frame_tracker)
	bindings.overrides.clear()
	check(settings.save(path) == OK)
	restored.load_settings(path)
	check(restored.controller_bindings.overrides.is_empty(), "Reset removes saved overrides")
	check(restored.controller_bindings.action_for("right_hand/by_button") == "library")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	world.free()
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	app.playback.video.queue_free()
	app.playback.video = FixtureVideo.new()
	app.add_child(app.playback.video)
	app.playback.session.queue_free()
	app.playback.session = FixtureSession.new()
	app.add_child(app.playback.session)
	app.settings.controller_bindings.assign("right_hand/grip_click", "pause")
	app.world._controller_button_pressed("grip_click", &"right_hand")
	check(not app.playback.video.paused, "Play/pause does nothing without active playback")
	app.playback.state = app.playback.PlaybackState.PLAYING
	app.world._controller_button_pressed("grip_click", &"right_hand")
	check(app.playback.video.paused, "Remapped play/pause reaches the player")
	app.world._controller_button_pressed("grip_click", &"right_hand")
	check(not app.playback.video.paused, "The shortcut resumes playback")
	app.playback.state = app.playback.PlaybackState.SEEKING
	app.world._controller_button_pressed("grip_click", &"right_hand")
	check(not app.playback.video.paused, "Seeking blocks the shortcut")
	app.playback.state = app.playback.PlaybackState.PLAYING
	app.photos.active = true
	app.world._controller_button_pressed("grip_click", &"right_hand")
	check(not app.playback.video.paused, "Viewing a photo blocks the shortcut")
	app.photos.active = false
	app.settings.controller_bindings.assign("right_hand/grip_click", "recenter")
	app.world.camera.position.x += 1.0
	var previous_position: Vector3 = app.panel.global_position
	app.world._controller_button_pressed("grip_click", &"right_hand")
	check(not app.panel.global_position.is_equal_approx(previous_position), "Remapped recenter moves the menu with the viewer")
	check_seek_shortcuts(app)
	app.viewport.get_parent().stretch = false
	app.viewport.size = Vector2i(1536, 960)
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	app.navigation.show_settings()
	var settings_view: SettingsView
	for child in app.page.get_children():
		if child is SettingsView: settings_view = child
	var touch := controller_tracker(&"left_hand")
	settings_view._show_section(5)
	for frame in range(4): await process_frame
	var controls := settings_view.controller_controls
	controls.binding_buttons["left_hand/by_button"].pressed.emit()
	for frame in range(2): await process_frame
	var popup_rect := controls.editor.panel.get_rect()
	check(Rect2(Vector2.ZERO, Vector2(1536, 960)).encloses(popup_rect), "The first popup opening fits inside the VR viewport")
	check(is_equal_approx(popup_rect.size.y, controls.editor.panel.get_combined_minimum_size().y), "The first popup opening fits its contents without excess height")
	check(controls.action_buttons["back"].text == "Back 10 seconds")
	check(controls.action_buttons["forward"].text == "Forward 10 seconds")
	XRServer.remove_tracker(touch)
	var left := controller_tracker(&"left_hand", ControllerBindings.STEAM_FRAME_PROFILE)
	var right := controller_tracker(&"right_hand", ControllerBindings.STEAM_FRAME_PROFILE)
	for frame in range(5): await process_frame
	check(controls.hand_views.size() == 2 and not controls.hint.visible)
	check(not settings_view.scroll.get_v_scroll_bar().visible, "Both Steam Frame controllers and Apply changes fit without scrolling")
	XRServer.remove_tracker(left)
	XRServer.remove_tracker(right)
	app.queue_free()
	await process_frame
	await check_diagram_models()
	await check_steam_frame_models()
	print("Controller binding checks: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

func check_bumper_bindings() -> void:
	var action_map := load("res://openxr_action_map.tres") as OpenXRActionMap
	var profile := action_map.find_interaction_profile(ControllerBindings.STEAM_FRAME_PROFILE)
	var actions := action_map.find_action_set("godot").get_actions()
	var paths: Array[String] = []
	for binding in profile.get_bindings():
		if binding.action.resource_name != "bumper_click": continue
		check(binding.action in actions and binding.action.action_type == OpenXRAction.OPENXR_ACTION_BOOL)
		paths.append(binding.binding_path)
	for side in ["left", "right"]:
		check("/user/hand/%s/input/bumper/click" % side in paths, "Missing OpenXR bumper binding for " + side)
		check(not ControllerBindings.BUTTONS.has(side + "_hand/bumper_click"))

func check_seek_shortcuts(app: Node) -> void:
	var video: FixtureVideo = app.playback.video
	app.settings.controller_bindings.assign("left_hand/grip_click", "back")
	app.settings.controller_bindings.assign("right_hand/grip_click", "forward")
	app.player_overlay.hide()
	app.world._controller_button_pressed("grip_click", &"left_hand")
	app.world._controller_button_pressed("grip_click", &"right_hand")
	check(video.seek_targets == [35000, 45000], "Controller shortcuts seek back and forward by 10 seconds")
	check(not app.player_overlay.visible, "Seeking with a controller keeps the playback controls hidden")
	app.playback.state = app.playback.PlaybackState.SEEKING
	app.world._controller_button_pressed("grip_click", &"right_hand")
	app.playback.state = app.playback.PlaybackState.PLAYING
	app.photos.active = true
	app.world._controller_button_pressed("grip_click", &"left_hand")
	app.photos.active = false
	app.playback.state = app.playback.PlaybackState.IDLE
	app.world._controller_button_pressed("grip_click", &"right_hand")
	app.playback.state = app.playback.PlaybackState.PLAYING
	check(video.seek_targets == [35000, 45000], "Controller shortcuts ignore pending seeks, photos, and inactive playback")
	app.player_overlay.show()
	var forward_button: Button = app.player_overlay.controls_row.get_child(3)
	forward_button.pressed.emit()
	check(video.seek_targets == [35000, 45000, 55000], "The playback bar also seeks forward by 10 seconds")

class FixtureModels extends RefCounted:
	signal render_model_added(id: RID)
	signal render_model_removed(id: RID)
	signal render_model_top_level_path_changed(id: RID)

	var mesh := BoxMesh.new()
	var path := "/user/hand/right"
	var available := false
	var body_only := false
	var instances := 0

	func is_active() -> bool: return true
	func render_model_get_all() -> Array: return [mesh.get_rid()] if available else []
	func render_model_get_top_level_path(_id: RID) -> String: return path
	func render_model_get_animatable_node_count(_id: RID) -> int: return 1
	func render_model_get_animatable_node_name(_id: RID, _index: int) -> String: return "button_b"
	func render_model_is_animatable_node_visible(_id: RID, _index: int) -> bool: return true
	func render_model_get_animatable_node_transform(_id: RID, _index: int) -> Transform3D:
		return Transform3D(Basis.IDENTITY, Vector3(0.015, 0.025, -0.035))

	func render_model_new_scene_instance(_id: RID) -> Node3D:
		instances += 1
		var scene := Node3D.new()
		_add_part(scene, "Body", Vector3.ZERO, Vector3(0.06, 0.04, 0.12))
		if body_only: return scene
		if path == "/user/hand/right":
			var button := Node3D.new()
			button.name = "button_b"
			scene.add_child(button)
			_add_part(button, "Cap", Vector3(0.002, 0, 0))
			_add_part(scene, "frame_controller_right_a_button", Vector3(0.01, 0.025, -0.015))
			_add_part(scene, "frame_controller_right_bumper", Vector3(0, 0, -0.06))
		else:
			_add_part(scene, "dpad", Vector3(-0.01, 0.025, -0.03), Vector3(0.025, 0.005, 0.025))
		_add_part(scene, "thumbstick", Vector3(-0.02, 0.03, 0.01))
		_add_part(scene, "button_grip", Vector3(-0.03, 0, 0.04))
		return scene

	func _add_part(parent: Node3D, title: String, center: Vector3, dimensions := Vector3.ONE * 0.01) -> void:
		var part := MeshInstance3D.new()
		part.name = title
		part.position = center
		var box := BoxMesh.new()
		box.size = dimensions
		part.mesh = box
		parent.add_child(part)

func check_diagram_models() -> void:
	var models := FixtureModels.new()
	var controls := ControllerSettings.new()
	controls.bindings = ControllerBindings.new()
	controls.render_models = models
	controls.size = Vector2(1000, 900)
	root.add_child(controls)
	check(controls.hand_views.is_empty() and not controls.footer.visible and controls.hint.text == "No controllers detected")
	var tracker := controller_tracker(&"right_hand")
	await process_frame
	await process_frame
	check(controls.hand_views.keys() == ["right_hand"] and controls.binding_buttons.size() == 4, "A single tracker shows only its own bindings")
	check_generic(controls.hand_views["right_hand"], 4)
	var logo := controls.hand_views["right_hand"].model.find_child("JXR", true, false) as MeshInstance3D
	check(logo.get_active_material(0).albedo_texture == preload("res://assets/logo/jellyxr-logo-transparent-crop.png"), "Generic controllers use the transparent JXR logo")
	models.available = true
	models.render_model_added.emit(models.mesh.get_rid())
	for frame in range(4): await process_frame
	var right := controls.hand_views["right_hand"]
	check(right.hotspots.size() == 4 and right.model != null, "Late render models add the diagram and all recognized buttons")
	check(models.instances == 1, "The same model is reused across frames")
	var hotspot: Button = right.hotspots["right_hand/by_button"]
	var cap := right.model.find_child("Cap", true, false) as MeshInstance3D
	check(cap.get_parent().position.is_equal_approx(Vector3(0.015, 0.025, -0.035)), "The snapshot uses the runtime component pose")
	var projected := right.model.get_camera_3d().unproject_position(cap.global_position)
	var expected := right.diagram_rect.position + projected * right.diagram_rect.size / Vector2(right.model.size)
	check(hotspot.get_rect().get_center().is_equal_approx(expected), "Nested mesh transforms place the B target at its projected center")
	check(hotspot.accessibility_name.contains("B button"), "The profile supplies accessible button names")
	check_hotspots(right)
	controls.size.x = 370
	await process_frame
	await process_frame
	check_hotspots(right)
	var resized := right.diagram_rect.position + projected * right.diagram_rect.size / Vector2(right.model.size)
	check(not expected.is_equal_approx(resized) and hotspot.get_rect().get_center().is_equal_approx(resized), "Resizing keeps the target on its button")
	hotspot.pressed.emit()
	check(controls.selected_key == "right_hand/by_button", "A lone right controller opens its mapping editor")
	controls.action_buttons["recenter"].pressed.emit()
	check(controls.bindings.action_for("right_hand/by_button") == "library", "Changing a hotspot edits the draft")
	models.available = false
	models.render_model_removed.emit(models.mesh.get_rid())
	await process_frame
	await process_frame
	check_generic(controls.hand_views["right_hand"], 4)
	models.available = true
	models.body_only = true
	models.render_model_added.emit(models.mesh.get_rid())
	await process_frame
	await process_frame
	check_generic(controls.hand_views["right_hand"], 4)
	controls.apply_button.pressed.emit()
	check(controls.bindings.action_for("right_hand/by_button") == "recenter", "Model changes preserve pending assignments")
	controls.binding_buttons["right_hand/by_button"].pressed.emit()
	tracker.profile = "/interaction_profiles/none"
	await process_frame
	await process_frame
	check(controls.hand_views.is_empty() and not controls.editor.visible, "An inactive profile dismisses its editor and removes its column")
	XRServer.remove_tracker(tracker)
	controls.queue_free()
	await process_frame

func check_generic(view: ControllerMappingHand, count: int) -> void:
	check(view.model.find_child("GenericController", true, false) != null, "The preview uses the shared generic controller")
	check(view.hotspots.size() == count and view.binding_buttons.size() == count, "Each generic button has an interactive target")
	check_hotspots(view)

func check_hotspots(view: ControllerMappingHand) -> void:
	for key in view.hotspots:
		var target: Button = view.hotspots[key]
		check(target.size.x > 0 and Rect2(Vector2.ZERO, view.size).encloses(target.get_rect()), "Targets fit the hand view")
		for other_key in view.hotspots:
			if key == other_key: continue
			check(not target.get_rect().intersects(view.hotspots[other_key].get_rect()), "Targets do not overlap")

func controller_tracker(hand: StringName, profile := "/interaction_profiles/oculus/touch_controller") -> XRPositionalTracker:
	var tracker := XRPositionalTracker.new()
	tracker.name = hand
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.profile = profile
	XRServer.add_tracker(tracker)
	return tracker

func check_steam_frame_models() -> void:
	var settings := JellyXRSettings.new()
	var controls := ControllerSettings.new()
	var models := FixtureModels.new()
	models.available = true
	controls.render_models = models
	controls.bindings = settings.controller_bindings
	controls.controller_profiles = settings.controller_profiles
	controls.size = Vector2(1000, 900)
	root.add_child(controls)
	var left := controller_tracker(&"left_hand", ControllerBindings.STEAM_FRAME_PROFILE)
	var right := controller_tracker(&"right_hand", ControllerBindings.STEAM_FRAME_PROFILE)
	await process_frame
	await process_frame
	check(controls.binding_buttons.size() == ControllerBindings.STEAM_FRAME_BUTTONS.size())
	check_generic(controls.hand_views["left_hand"], 8)
	check(controls.hand_views["right_hand"].hotspots.size() == 5, "Missing meshes do not remove remappable actions")
	controls.hand_views["right_hand"].hotspots["right_hand/bumper_click"].pressed.emit()
	check(controls.selected_key == "right_hand/bumper_click")
	controls.action_buttons["pause"].pressed.emit()
	models.path = "/user/hand/left"
	models.render_model_top_level_path_changed.emit(models.mesh.get_rid())
	for frame in range(3): await process_frame
	var view := controls.hand_views["left_hand"]
	check_generic(controls.hand_views["right_hand"], 7)
	check(view.hotspots.size() == 6, "A reassigned render model moves to the correct hand")
	check(view._point("left_hand/dpad_up").y < view._point("left_hand/dpad_down").y, "The D-pad has separate vertical targets")
	check(view._point("left_hand/dpad_left").x < view._point("left_hand/dpad_right").x, "The D-pad has separate horizontal targets")
	check_hotspots(view)
	controls.binding_buttons["right_hand/x_button"].pressed.emit()
	XRServer.remove_tracker(left)
	await process_frame
	await process_frame
	check(controls.hand_views.keys() == ["right_hand"] and controls.editor.visible, "Removing the opposite hand keeps the active editor open")
	controls.action_buttons["forward"].pressed.emit()
	controls.apply_button.pressed.emit()
	check(settings.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].action_for("right_hand/x_button") == "forward")
	check(settings.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].action_for("right_hand/bumper_click") == "pause")
	check(settings.controller_bindings.overrides.is_empty())
	XRServer.remove_tracker(right)
	await process_frame
	await process_frame
	check(controls.binding_buttons.is_empty() and controls.hand_views.is_empty(), "Disconnected controllers leave no generic buttons behind")
	controls.queue_free()
	await process_frame
