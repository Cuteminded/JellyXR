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
	var theatre := TheatreEnvironment.new()
	root.add_child(theatre)
	theatre.build()
	var part_count := 0
	var batch_count := 0
	for child in theatre.get_children():
		if child is MultiMeshInstance3D:
			part_count += child.multimesh.instance_count
			batch_count += 1
	check(part_count > 400 and batch_count < 40, "Theatre uses instanced geometry for its seats and architecture.")
	var viewer := Transform3D(Basis.from_euler(Vector3(0.2, 0.6, 0.1)), Vector3(0.5, 1.6, 0.3))
	theatre.global_transform = TheatreEnvironment.recentered_transform(viewer)
	check(theatre.global_position.is_equal_approx(viewer.origin), "Recenter anchors the room at the viewer.")
	check(theatre.global_basis.y.is_equal_approx(Vector3.UP), "The room stays upright when the viewer tilts their head.")
	var screen := MeshInstance3D.new()
	root.add_child(screen)
	for aspect_ratio in [16.0 / 9.0, 2.39, 4.0 / 3.0]:
		var dimensions := theatre.video_size(aspect_ratio)
		screen.mesh = Stereo.mesh(dimensions.x, aspect_ratio, 0.0)
		screen.global_transform = theatre.projection_transform()
		check(dimensions.x <= TheatreEnvironment.SCREEN_SIZE.x and dimensions.y <= TheatreEnvironment.SCREEN_SIZE.y, "Every video format must fit inside the physical screen.")
		check(is_equal_approx(dimensions.x / dimensions.y, aspect_ratio), "Video proportions must be preserved.")
		check(theatre.screen_frame.mesh.get_aabb().size.y > screen.mesh.get_aabb().size.y, "The frame surrounds the movie screen.")
		check(theatre.screen_frame.global_basis.is_equal_approx(screen.global_basis), "The screen frame follows the screen orientation.")
		var bounds := screen.mesh.get_aabb()
		for index in range(8):
			var point := theatre.to_local(screen.to_global(bounds.get_endpoint(index)))
			check(TheatreEnvironment.FLOOR < point.y, "The front floor must stay below every screen corner.")
	screen.hide()
	check(theatre.screen_frame.visible, "The physical screen remains visible between videos.")
	await check_environment_switching()
	await check_first_use_after_panorama()
	await check_saved_theatre()
	if "--capture" in OS.get_cmdline_user_args():
		await capture(theatre, screen)
	print("Theatre failures: ", failures, "; batches: ", batch_count, "; instances: ", part_count)
	quit(1 if failures else 0)

func check_environment_switching() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	app.settings = FixtureSettings.new()
	root.add_child(app)
	check(app.world.theatre == null, "Void starts without creating Theatre.")
	app.settings.environment = "Passthrough"
	app.display.change_environment()
	app.world.camera.position += Vector3(0.3, 0.1, 0.2)
	app.world.camera.rotation = Vector3(0.25, 0.4, 0.0)
	app.display.recenter()
	var expected_room := Transform3D(Basis(Vector3.UP, 0.4), app.world.camera.global_position)
	app.world.camera.position += Vector3.ONE
	app.world.camera.rotate_y(0.5)
	check(app.world.theatre == null, "Switching to Passthrough and recentering leave Theatre unloaded.")
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	app.navigation.show_settings()
	var view: SettingsView = app.page.get_child(0)
	var theatre_choice: CheckBox = view.environment_buttons["Theatre"]
	theatre_choice.button_pressed = true
	theatre_choice.pressed.emit()
	check(app.world.theatre.visible and app.settings.environment == "Theatre", "Selecting Theatre shows the room immediately.")
	var room: TheatreEnvironment = app.world.theatre
	var frame := room.screen_frame
	check(frame != null and room.global_transform.is_equal_approx(expected_room), "First use builds Theatre at the last recenter, ignoring subsequent head movement.")
	check_mounted_screen(app, view)
	check_cached_theatre(app, view, room, frame)
	app.queue_free()
	await process_frame

func check_mounted_screen(app: Node, view: SettingsView) -> void:
	var projection: Transform3D = app.world.theatre.projection_transform()
	check(app.screen.global_transform.is_equal_approx(projection), "The video must be mounted on the front screen.")
	check(app.screen.global_basis.y.is_equal_approx(Vector3.UP), "The mounted screen stays upright.")
	var movie_size: Vector3 = app.screen.mesh.get_aabb().size
	app.settings.width = 7.0
	app.settings.distance = 1.5
	app.settings.height = -2.0
	app.settings.curvature = 1.2
	app.display.position_screen()
	app.display.resize()
	check(app.screen.global_transform.is_equal_approx(projection) and app.screen.mesh.get_aabb().size.is_equal_approx(movie_size), "Void screen adjustments must not move or resize the Theatre projection.")
	app.world.camera.position += Vector3(0.3, 0.1, 0.2)
	app.world.camera.rotation = Vector3(0.25, 0.4, 0.1)
	app.display.position_screen()
	check(app.screen.global_transform.is_equal_approx(projection), "Head movement must not move the mounted movie screen.")
	app.display.recenter()
	check(app.screen.global_transform.is_equal_approx(app.world.theatre.projection_transform()) and app.screen.global_basis.y.is_equal_approx(Vector3.UP), "Recenter keeps the movie attached to an upright screen.")
	var slider: HSlider = view.screen_dimensions.get_child(0).get_child(1)
	check(not slider.editable, "Void position controls are disabled in Theatre.")
	var reset: Button = view.reset_screen_button
	reset.pressed.emit()
	check(app.world.theatre.visible and app.settings.environment == "Theatre", "Screen reset preserves the separate environment choice.")

func check_cached_theatre(app: Node, view: SettingsView, room: TheatreEnvironment, frame: MeshInstance3D) -> void:
	var cached_transform := room.global_transform
	var last_view: Transform3D = app.world.camera.global_transform
	app.world.camera.position += Vector3(0.4, 0.1, 0.2)
	app.world.camera.rotate_y(0.5)
	var void_choice: CheckBox = view.environment_buttons["Void"]
	void_choice.button_pressed = true
	void_choice.pressed.emit()
	check(not app.world.theatre.visible and app.settings.environment == "Void", "The Environment page can return to Void.")
	var floating_position := last_view.origin - last_view.basis.z * 3.0 - last_view.basis.y * 0.2
	check(app.screen.global_transform.is_equal_approx(Transform3D(last_view.basis, floating_position)), "Returning to Void restores the floating screen relative to the last recenter.")
	var theatre_choice: CheckBox = view.environment_buttons["Theatre"]
	theatre_choice.button_pressed = true
	theatre_choice.pressed.emit()
	check(app.world.theatre == room and room.screen_frame == frame and room.visible, "Returning to Theatre reuses the room and its geometry.")
	check(room.global_transform.is_equal_approx(cached_transform), "Reopening Theatre preserves its placement.")
	check(app.screen.global_transform.is_equal_approx(room.projection_transform()), "The video remounts on the cached screen.")

func check_first_use_after_panorama() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	app.settings = FixtureSettings.new()
	root.add_child(app)
	app.screen.show()
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR)
	app.settings.environment = "Theatre"
	app.display.change_environment()
	check(app.world.theatre == null, "A panorama keeps Theatre unloaded until the room is visible.")
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	check(app.world.theatre.visible and app.screen.global_transform.is_equal_approx(app.world.theatre.projection_transform()), "Leaving the panorama mounts the screen in the newly built room.")
	app.queue_free()
	await process_frame

func check_saved_theatre() -> void:
	var saved_app: Node = load("res://scenes/main.tscn").instantiate()
	saved_app.settings = FixtureSettings.new()
	saved_app.settings.environment = "Theatre"
	root.add_child(saved_app)
	check(saved_app.world.theatre.visible, "A saved Theatre selection starts with the room visible.")
	check(saved_app.screen.global_transform.is_equal_approx(saved_app.world.theatre.projection_transform()), "A saved Theatre selection starts with the video correctly mounted.")
	saved_app.queue_free()
	await process_frame

func capture(theatre: TheatreEnvironment, screen: MeshInstance3D) -> void:
	root.size = Vector2i(1440, 900)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 1.6, 0)
	root.add_child(camera)
	camera.current = true
	theatre.global_transform = TheatreEnvironment.recentered_transform(camera.global_transform)
	var dimensions := theatre.video_size(16.0 / 9.0)
	screen.mesh = Stereo.mesh(dimensions.x, 16.0 / 9.0, 0.0)
	screen.global_transform = theatre.projection_transform()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_texture = load("res://assets/logo/jellyxr-wordmark.png")
	material.albedo_color = Color("d5e1ef")
	screen.material_override = material
	screen.show()
	await snapshot("theatre-forward")
	camera.rotate_y(-0.9)
	await snapshot("theatre-side")
	camera.rotation.y = PI
	camera.rotation.x = -0.2
	await snapshot("theatre-seating")

func snapshot(filename: String) -> void:
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://dist/" + filename + ".png")
