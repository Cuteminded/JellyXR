extends SceneTree

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	var world: ViewingWorld = app.world
	check_controller_materials(world)
	check_generic_controller(world)
	check_fallback_alignment(world)
	var menu := world.viewport
	var controls := world.player_overlay.viewport
	assert(menu.get_parent() is SubViewportContainer and not world.panel.visible, "Desktop uses a separate menu container")
	assert(menu.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "The desktop menu renders with the 3D panel hidden")
	assert(controls.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Playback controls start with rendering disabled")
	menu.reparent(world)
	world._bind_menu_viewport()
	assert(menu.render_target_update_mode == SubViewport.UPDATE_DISABLED, "A hidden VR menu starts with rendering disabled")
	world.panel.show()
	assert(menu.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Opening the VR menu resumes rendering")
	var origin := world.camera.get_parent()
	var pointer := LaserPointer.new()
	pointer.panel = world.panel
	pointer.viewport = world.viewport
	origin.add_child(pointer)
	world.pointers.append(pointer)
	assert(ProjectSettings.get_setting("xr/openxr/extensions/render_model"), "OpenXR render models are enabled")
	world._process(0.0)
	assert(pointer.visible, "Controllers are visible in the library")
	app.playback.state = app.playback.PlaybackState.PREPARING
	app.screen.show()
	app._show_playback()
	app.playback.video_prepared()
	app._player_action("hide")
	world._process(0.0)
	assert(menu.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Starting playback stops library rendering")
	assert(controls.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Hiding the controls stops rendering")
	assert(not pointer.visible, "Video without menus hides the laser pointer")
	assert(pointer.is_processing(), "Hidden controllers keep processing input")
	app._show_playback()
	world._process(0.0)
	assert(pointer.visible, "Opening playback controls restores controllers")
	assert(controls.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Opening playback controls resumes rendering")
	world.player_overlay.show_menu("audio")
	app.screen.hide()
	assert(controls.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Hiding the screen stops expanded control rendering")
	app.screen.show()
	assert(controls.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Showing the screen restores control rendering")
	app.navigation.show_settings()
	world.panel.show()
	world._process(0.0)
	assert(pointer.visible, "Settings keep controllers visible during playback")
	app._show_playback()
	app._player_action("hide")
	world.player_loading.show_buffering()
	world._process(0.0)
	assert(not pointer.visible, "Buffering without buttons keeps controllers hidden")
	world.player_loading.show_countdown("Next episode", 5)
	world._process(0.0)
	assert(pointer.visible, "Autoplay cancellation keeps controllers visible")
	world.player_loading.hide()
	world.set_panoramic(true)
	world._process(0.0)
	assert(not pointer.visible, "Panoramic playback also hides controllers")
	app._show_playback()
	assert(controls.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Panoramic controls render when opened")
	world.set_panoramic(false)
	assert(controls.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Controls resume rendering when returned to the screen")
	app.playback.state = app.playback.PlaybackState.IDLE
	app.screen.hide()
	world._process(0.0)
	assert(pointer.visible, "Stopping playback restores controllers")
	app.queue_free()
	await process_frame
	print("Controller visibility checks: PASS")
	quit()

func check_generic_controller(world: ViewingWorld) -> void:
	var visual := ViewingWorld.ControllerVisual.new(&"left_hand")
	visual.model_added.connect(world._prepare_controller_model)
	world.camera.get_parent().add_child(visual)
	visual._process(0)
	assert(visual.fallback == null, "A missing hand never creates a generic controller")
	var tracker := XRControllerTracker.new()
	tracker.name = &"left_hand"
	tracker.profile = "/interaction_profiles/khr/generic_controller"
	XRServer.add_tracker(tracker)
	var grip := Transform3D(Basis.IDENTITY, Vector3(0.15, 1, -0.5))
	tracker.set_pose(&"grip", grip, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	visual._process(0)
	var fallback := visual.fallback
	assert(fallback.visible and fallback.position.is_equal_approx(grip * Vector3(0, -0.012, -0.013)), "The generic model follows the grip pivot")
	var part := fallback.find_child("button_x", true, false) as MeshInstance3D
	assert(part.get_active_material(0).use_z_clip_scale, "Generic models share the menu depth range")
	var native := Node3D.new()
	visual._native_added(native)
	assert(fallback.visible, "An empty render model keeps the generic model visible")
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	native.add_child(mesh)
	visual._native_added(native)
	visual._process(0)
	assert(not fallback.visible, "OpenXR geometry takes priority")
	visual._native_removed(native)
	native.free()
	visual._process(0)
	assert(fallback.visible and visual.fallback == fallback, "Removing the native model reuses the generic controller")
	tracker.invalidate_pose(&"grip")
	visual._process(0)
	assert(not fallback.visible, "Lost tracking hides the model")
	tracker.set_pose(&"aim", grip, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	visual._process(0)
	assert(fallback.visible, "Aim-only tracking can still show the controller")
	tracker.profile = "/interaction_profiles/ext/hand_interaction_ext"
	visual._process(0)
	assert(not fallback.visible, "Bare hands do not show controller models")
	XRServer.remove_tracker(tracker)
	visual.free()

func check_fallback_alignment(world: ViewingWorld) -> void:
	var grip := Transform3D(Basis.from_euler(Vector3(0.6, -0.4, 0.3)), Vector3(0.15, 1, -0.5))
	var aim := grip * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(58)), Vector3(0, -0.032, 0.089)).inverse()
	for hand in [&"left_hand", &"right_hand"]:
		var visual := ViewingWorld.ControllerVisual.new(hand)
		world.camera.get_parent().add_child(visual)
		var tracker := XRControllerTracker.new()
		tracker.name = hand
		tracker.profile = "/interaction_profiles/oculus/touch_controller"
		XRServer.add_tracker(tracker)
		tracker.set_pose(&"grip", grip, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		tracker.set_pose(&"aim", aim, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		visual._process(0)
		var model := visual.fallback
		var tracked := model.transform
		var local := grip.inverse() * tracked
		var side := 1 if hand == &"left_hand" else -1
		var plate := local * (model.get_node("Faceplate") as Node3D).position
		var stick := local * (model.get_node("thumbstick") as Node3D).position
		assert(plate.distance_to(Vector3(0.001 * side, -0.024, -0.052)) < 0.002, "Faceplate follows the rotated grip")
		assert(stick.distance_to(Vector3(-0.014 * side, -0.025, -0.061)) < 0.002, "Thumbsticks mirror across the two grips")
		for profile in ["/interaction_profiles/khr/generic_controller", ControllerBindings.STEAM_FRAME_PROFILE]:
			tracker.profile = profile
			visual._process(0)
			assert(visual.fallback.transform.is_equal_approx(tracked), "Changing button layouts preserves the grip alignment")
		tracker.invalidate_pose(&"grip")
		visual._process(0)
		assert(visual.fallback.position.distance_to(tracked.origin) < 0.001, "Aim-only tracking preserves the pivot")
		assert(visual.fallback.basis.is_equal_approx(tracked.basis), "Aim-only tracking preserves the tilt")
		XRServer.remove_tracker(tracker)
		visual.free()

func check_controller_materials(world: ViewingWorld) -> void:
	var model := Node3D.new()
	var component := Node3D.new()
	model.add_child(component)
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	var source := StandardMaterial3D.new()
	source.albedo_color = Color("b7c4d6")
	source.albedo_texture = GradientTexture2D.new()
	source.metallic = 0.5
	mesh.mesh.material = source
	component.add_child(mesh)
	world._prepare_controller_model(model)
	var result := mesh.get_active_material(0) as BaseMaterial3D
	assert(result.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED, "Nested controller meshes do not require scene lighting")
	assert(result.albedo_color == source.albedo_color and result.albedo_texture == source.albedo_texture, "Controller colors and textures are preserved")
	assert(result.metallic == source.metallic, "Other controller material properties are preserved")
	assert(result.use_z_clip_scale and is_equal_approx(result.z_clip_scale, VrOverlayMaterial.DEPTH_SCALE), "Controllers share the menu depth range")
	assert(source.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL, "Shared source materials remain unchanged")
	model.free()
