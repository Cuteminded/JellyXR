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
	var frame_tracker := steam_frame_tracker(&"left_hand")
	received.clear()
	world._controller_button_pressed("dpad_up", &"left_hand")
	world._controller_button_pressed("dpad_down", &"left_hand")
	world._controller_button_pressed("dpad_right", &"left_hand")
	world._controller_button_pressed("by_button", &"left_hand")
	check(received == ["library", "menu", "forward"], "The native profile dispatches independent D-pad shortcuts")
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
	app.queue_free()
	await process_frame
	await check_diagram_models()
	await check_steam_frame_models()
	print("Controller binding checks: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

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

func check_diagram_models() -> void:
	var generic: ControllerDiagramModel = load("res://assets/controllers/generic.tres")
	var alternate := ControllerDiagramModel.new()
	alternate.texture = GradientTexture2D.new()
	alternate.canvas_size = Vector2(240, 400)
	alternate.mirror_right = false
	alternate.button_positions = {"by_button": Vector2(180, 90)}
	alternate.button_labels = {"by_button": "Alternate face button"}
	var controls := ControllerSettings.new()
	controls.bindings = ControllerBindings.new()
	controls.right_model = alternate
	controls.size = Vector2(1000, 900)
	root.add_child(controls)
	await process_frame
	await process_frame
	var left := controls.hand_views[0]
	var right := controls.hand_views[1]
	check(left.model == generic and right.model == alternate, "Each hand loads its own diagram resource")
	check(right.hotspots.size() == 1 and right.hotspots.has("right_hand/by_button"), "The diagram resource supplies its remappable buttons")
	var hotspot: Button = right.hotspots["right_hand/by_button"]
	var expected := right.diagram_rect.position + Vector2(180, 90) * right.diagram_rect.size / alternate.canvas_size
	check((hotspot.position + hotspot.size / 2).is_equal_approx(expected), "Alternate artwork coordinates place the interactive target")
	check(hotspot.accessibility_name.contains("Alternate face button"), "The diagram resource supplies accessible button names")
	hotspot.pressed.emit()
	check(controls.selected_key == "right_hand/by_button", "A replacement diagram opens the same mapping editor")
	controls.action_buttons["recenter"].pressed.emit()
	check(controls.bindings.action_for("right_hand/by_button") == "library", "A replacement diagram keeps pending mappings separate")
	controls.apply_button.pressed.emit()
	check(controls.bindings.action_for("right_hand/by_button") == "recenter", "A replacement diagram uses the existing remapping behavior")
	for key in left.hotspots:
		var target: Button = left.hotspots[key]
		check(Rect2(Vector2.ZERO, left.size).encloses(target.get_rect()), "Generic diagram targets stay within the hand view")
		for other_key in left.hotspots:
			if key == other_key: continue
			check(not target.get_rect().intersects(left.hotspots[other_key].get_rect()), "Generic diagram targets do not overlap")
	controls.queue_free()
	await process_frame

func steam_frame_tracker(hand: StringName) -> XRPositionalTracker:
	var tracker := XRPositionalTracker.new()
	tracker.name = hand
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.profile = ControllerBindings.STEAM_FRAME_PROFILE
	XRServer.add_tracker(tracker)
	return tracker

func check_steam_frame_models() -> void:
	var settings := JellyXRSettings.new()
	var controls := ControllerSettings.new()
	controls.bindings = settings.controller_bindings
	controls.controller_profiles = settings.controller_profiles
	controls.size = Vector2(1000, 900)
	root.add_child(controls)
	var left := steam_frame_tracker(&"left_hand")
	var right := steam_frame_tracker(&"right_hand")
	await process_frame
	await process_frame
	check(controls.hand_views[0].model == preload("res://assets/controllers/steam_frame_left.tres"))
	check(controls.hand_views[1].model == preload("res://assets/controllers/steam_frame_right.tres"))
	check(controls.binding_buttons.size() == ControllerBindings.STEAM_FRAME_BUTTONS.size())
	for view in controls.hand_views:
		for key in view.hotspots:
			var target: Button = view.hotspots[key]
			check(Rect2(Vector2.ZERO, view.size).encloses(target.get_rect()), "Steam Frame hotspots fit their diagram")
			for other_key in view.hotspots:
				if key == other_key: continue
				check(not target.get_rect().intersects(view.hotspots[other_key].get_rect()), "Steam Frame hotspots do not overlap")
	controls.binding_buttons["right_hand/x_button"].pressed.emit()
	controls.action_buttons["forward"].pressed.emit()
	controls.apply_button.pressed.emit()
	check(settings.controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].action_for("right_hand/x_button") == "forward")
	check(settings.controller_bindings.overrides.is_empty())
	XRServer.remove_tracker(left)
	XRServer.remove_tracker(right)
	await process_frame
	await process_frame
	check(controls.binding_buttons.has("left_hand/by_button"), "The generic controls return when the native profile disconnects")
	controls.queue_free()
	await process_frame
