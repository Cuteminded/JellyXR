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
	root.size = ViewingWorld.MENU_SIZE
	check_face_winding()
	for environment in JellyXRSettings.ROOMS:
		var room := ViewingRoom.create(environment)
		root.add_child(room)
		room.build()
		check_geometry(room, environment)
		if "--capture" in OS.get_cmdline_user_args(): await capture(room, environment)
		room.free()
	await check_environment_switching()
	await check_fixed_screen_modes()
	await check_first_use_after_panorama()
	await check_saved_rooms()
	print("Viewing room failures: ", failures)
	quit(1 if failures else 0)

func check_face_winding() -> void:
	var solids := RoomMesh.new()
	solids.box(Vector3.ZERO, Vector3.ONE, Color.WHITE)
	solids.cushion(Vector3.ZERO, Vector3.ONE, 0.1, Color.WHITE)
	solids.cylinder(Vector3.ZERO, 0.5, 0.25, 1.0, Color.WHITE)
	var arrays := solids.surface.commit_to_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		check((c - a).cross(b - a).dot(a) > 0, "Solid triangle %d faces outward." % (i / 3))
	var sheet := RoomMesh.new()
	sheet.quad(Vector3.ZERO, Vector3.RIGHT, Vector3.RIGHT + Vector3.UP, Vector3.UP, Color.WHITE)
	var faces := sheet.surface.commit().get_faces()
	check(faces.size() == 12, "Thin room surfaces keep both sides.")
	for i in [0, 3]:
		var front := Plane(faces[i], faces[i + 1], faces[i + 2])
		var back := Plane(faces[i + 6], faces[i + 7], faces[i + 8])
		check(front.normal == -back.normal, "Thin surfaces have opposite winding on each side.")

func check_geometry(room: ViewingRoom, environment: String) -> void:
	var seats := 0
	for child in room.get_children():
		if child is MultiMeshInstance3D: seats += child.multimesh.instance_count
	if environment != "Living Room": check(seats > 60, "%s uses instanced seating." % environment)
	check(room.get_child_count() <= 4, "%s batches the scenery." % environment)
	var viewer := Transform3D(Basis.from_euler(Vector3(0.2, 0.6, 0.1)), Vector3(0.5, 1.6, 0.3))
	room.global_transform = ViewingRoom.recentered_transform(viewer)
	check(room.global_position.is_equal_approx(viewer.origin), "Recenter anchors the room at the viewer.")
	check(room.global_basis.y.is_equal_approx(Vector3.UP), "The room stays upright when the viewer tilts their head.")
	for aspect_ratio in [16.0 / 9.0, 2.39, 4.0 / 3.0]:
		var dimensions := room.video_size(aspect_ratio)
		check(dimensions.x <= room.screen_size.x and dimensions.y <= room.screen_size.y + 0.0001, "Every video format must fit inside the physical screen.")
		check(is_equal_approx(dimensions.aspect(), aspect_ratio), "Video proportions must be preserved.")
		check(room.screen_frame.mesh.get_aabb().size.y > dimensions.y, "The frame surrounds the movie screen.")
		check(room.screen_frame.global_basis.is_equal_approx(room.projection_transform().basis), "The screen frame follows the screen orientation.")
	check(room.screen_frame.visible, "The physical screen remains visible between videos.")

func check_environment_switching() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	app.settings = FixtureSettings.new()
	root.add_child(app)
	check(app.world.rooms.is_empty(), "Void starts without creating Theatre.")
	app.settings.environment = "Passthrough"
	app.display.change_environment()
	app.world.camera.position += Vector3(0.3, 0.1, 0.2)
	app.world.camera.rotation = Vector3(0.25, 0.4, 0.0)
	app.display.recenter()
	var expected_room := Transform3D(Basis(Vector3.UP, 0.4), app.world.camera.global_position)
	app.world.camera.position += Vector3.ONE
	app.world.camera.rotate_y(0.5)
	check(app.world.rooms.is_empty(), "Switching to Passthrough and recentering leave Theatre unloaded.")
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	app.navigation.show_settings()
	var view: SettingsView = app.page.get_child(0)
	var overlay: PlayerOverlay = app.player_overlay
	check(not overlay.submenu_buttons["lighting"].visible, "Passthrough hides the lighting controls.")
	app.settings.room_lighting = 50
	var theatre_choice: CheckBox = view.environment_buttons["Theatre"]
	theatre_choice.button_pressed = true
	theatre_choice.pressed.emit()
	check(app.world.rooms.size() == 1, "Selecting Theatre builds only that room.")
	check(app.world.active_room.visible and app.settings.environment == "Theatre", "Selecting Theatre shows the room immediately.")
	var room: ViewingRoom = app.world.active_room
	var frame := room.screen_frame
	check_lighting(room, 0.525)
	var projection: Transform3D = app.screen.global_transform
	var mesh: Mesh = app.screen.mesh
	app.screen.show()
	overlay.show()
	overlay.submenu_buttons["lighting"].pressed.emit()
	var lighting := overlay.quick_access.room_lighting_slider
	check(lighting.is_visible_in_tree() and lighting.value == 50, "Lighting opens with the saved brightness.")
	lighting.value = 100
	check_lighting(room, 1.0)
	lighting.value = 0
	check_lighting(room, 0.05)
	check(app.screen.mesh == mesh and app.screen.global_transform == projection, "Dimming room lights preserves the video screen.")
	check(frame != null and room.global_transform.is_equal_approx(expected_room), "First use builds Theatre at the last recenter, ignoring subsequent head movement.")
	check_mounted_screen(app, view)
	check_cached_theatre(app, view, room, frame)
	check_room_switches(app, view)
	app.queue_free()
	await process_frame

func check_lighting(room: ViewingRoom, level: float) -> void:
	for material in [room.room_material, room.glow_material]:
		check(is_equal_approx(material.get_shader_parameter("light_level"), level), "Room surfaces and light effects use the selected brightness.")

func check_mounted_screen(app: Node, view: SettingsView) -> void:
	var projection: Transform3D = app.world.active_room.projection_transform()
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
	check(app.screen.global_transform.is_equal_approx(app.world.active_room.projection_transform()) and app.screen.global_basis.y.is_equal_approx(Vector3.UP), "Recenter keeps the movie attached to an upright screen.")
	var slider: HSlider = view.screen_dimensions.get_child(0).get_child(1)
	check(not slider.editable, "Void position controls are disabled in Theatre.")
	var reset: Button = view.reset_screen_button
	reset.pressed.emit()
	check(app.world.active_room.visible and app.settings.environment == "Theatre", "Screen reset preserves the separate environment choice.")

func check_cached_theatre(app: Node, view: SettingsView, room: ViewingRoom, frame: MeshInstance3D) -> void:
	var cached_transform := room.global_transform
	var last_view: Transform3D = app.world.camera.global_transform
	app.world.camera.position += Vector3(0.4, 0.1, 0.2)
	app.world.camera.rotate_y(0.5)
	var void_choice: CheckBox = view.environment_buttons["Void"]
	app.player_overlay.quick_access.room_lighting_slider.value = 30
	void_choice.button_pressed = true
	void_choice.pressed.emit()
	check(app.world.active_room == null and not room.visible and app.settings.environment == "Void", "The Environment page can return to Void.")
	check(not app.player_overlay.quick_access.visible and not app.player_overlay.submenu_buttons["lighting"].visible, "Leaving the room closes and hides Lighting.")
	var floating_position := last_view.origin - last_view.basis.z * 3.0 - last_view.basis.y * 0.2
	check(app.screen.global_transform.is_equal_approx(Transform3D(last_view.basis, floating_position)), "Returning to Void restores the floating screen relative to the last recenter.")
	var theatre_choice: CheckBox = view.environment_buttons["Theatre"]
	theatre_choice.button_pressed = true
	theatre_choice.pressed.emit()
	check(app.world.active_room == room and room.screen_frame == frame and room.visible, "Returning to Theatre reuses the room and its geometry.")
	check_lighting(room, 0.335)
	check(room.global_transform.is_equal_approx(cached_transform), "Reopening Theatre preserves its placement.")
	check(app.screen.global_transform.is_equal_approx(room.projection_transform()), "The video remounts on the cached screen.")

func check_fixed_screen_modes() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	app.settings = FixtureSettings.new()
	app.settings.environment = "Cinema"
	root.add_child(app)
	app.viewport.get_parent().hide()
	app.screen.show()
	var world: ViewingWorld = app.world
	var size := world.active_room.screen_size
	var mount := world.screen.global_transform
	app.display.video_size = Vector2i(400, 200)
	app.display.select_stereo(Stereo.Mode.FULL_SBS)
	check(picture_size(world).is_equal_approx(Vector2(size.y, size.y)), "Fit preserves the square picture per eye.")
	app.settings.fixed_screen_mode = "zoom"
	app.display.resize()
	check(picture_size(world).is_equal_approx(size), "Zoom fills the fixed screen.")
	check(world.material.get_shader_parameter("visible_fraction").is_equal_approx(Vector2(1, 1 / size.aspect())), "Zoom crops tall pictures vertically per eye.")
	check(world.skip_screen_size.is_equal_approx(Vector3(size.x, size.aspect(), 0)), "Overlays follow the visible picture.")
	if DisplayServer.get_name() != "headless": await check_crop(world, Rect2i(0, 50, 200, 100))
	app.display.select_stereo(Stereo.Mode.TOP_BOTTOM)
	check(world.material.get_shader_parameter("visible_fraction").is_equal_approx(Vector2(size.aspect() / 4, 1)), "Zoom crops wide pictures horizontally per eye.")
	if DisplayServer.get_name() != "headless": await check_crop(world, Rect2i(80, 0, 240, 100))
	app.settings.fixed_screen_mode = "stretch"
	app.display.resize()
	check(picture_size(world).is_equal_approx(size), "Stretch fills the fixed screen.")
	check(world.material.get_shader_parameter("visible_fraction") == Vector2.ONE, "Stretch shows the whole frame.")
	check(world.screen.global_transform.is_equal_approx(mount), "Scaling never moves the screen.")
	app.settings.fixed_screen_mode = "zoom"
	app.display.resize()
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR_180)
	check(world.material.get_shader_parameter("visible_fraction") == Vector2.ONE, "Panoramas clear the crop.")
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	app.settings.environment = "Void"
	app.display.change_environment()
	check(world.material.get_shader_parameter("visible_fraction") == Vector2.ONE, "Floating screens clear the crop.")
	app.queue_free()
	await process_frame

func picture_size(world: ViewingWorld) -> Vector2:
	var bounds := world.screen.mesh.get_aabb().size
	return Vector2(bounds.x, bounds.y)

func check_crop(world: ViewingWorld, centre: Rect2i) -> void:
	var frame := Image.create(400, 200, false, Image.FORMAT_RGB8)
	frame.fill(Color.RED)
	frame.fill_rect(centre, Color.GREEN)
	world.material.set_shader_parameter("video_texture", ImageTexture.create_from_image(frame))
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var offset: Vector2 = corner * world.active_room.screen_size * 0.45
		var pixel := world.camera.unproject_position(world.screen.to_global(Vector3(offset.x, offset.y, 0)))
		check(image.get_pixelv(Vector2i(pixel)).g > 0.9, "Zoom shows only the centred green area of the first eye at %s." % corner)

func check_first_use_after_panorama() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	app.settings = FixtureSettings.new()
	root.add_child(app)
	app.screen.show()
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR)
	app.settings.environment = "Theatre"
	app.display.change_environment()
	check(app.world.rooms.is_empty(), "A panorama keeps Theatre unloaded until the room is visible.")
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	check(app.world.active_room.visible and app.screen.global_transform.is_equal_approx(app.world.active_room.projection_transform()), "Leaving the panorama mounts the screen in the newly built room.")
	var centered: Transform3D = app.display.recentered_view
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR_180)
	app.world.camera.position += Vector3.ONE
	app.settings.environment = "Void"
	app.display.change_environment()
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	var expected := centered.origin - centered.basis.z * 3.0 - centered.basis.y * 0.2
	check(app.screen.global_position.is_equal_approx(expected), "Leaving a room during 180 playback restores the last floating placement.")
	app.queue_free()
	await process_frame

func check_room_switches(app: Node, view: SettingsView) -> void:
	var theatre: ViewingRoom = app.world.active_room
	var initial := theatre.global_transform
	for environment in ["Cinema", "Living Room", "Cinema", "Theatre"]:
		var previous: ViewingRoom = app.world.active_room
		var cached: ViewingRoom = app.world.rooms.get(environment)
		var choice: CheckBox = view.environment_buttons[environment]
		choice.button_pressed = true
		choice.pressed.emit()
		var room: ViewingRoom = app.world.active_room
		check(app.player_overlay.submenu_buttons["lighting"].visible, "%s offers lighting controls." % environment)
		check_lighting(room, 0.335)
		check(not previous.visible and room.visible, "Only the selected room stays visible.")
		check(cached == null or room == cached, "Each room is built once.")
		check(room.global_transform.is_equal_approx(initial), "Switching rooms preserves the last recenter.")
		check(app.screen.global_transform.is_equal_approx(room.projection_transform()), "Changing rooms remounts the video.")
		var size: Vector3 = app.screen.mesh.get_aabb().size
		check(is_equal_approx(size.x, room.video_size(16.0 / 9.0).x), "Video fits the selected room's screen.")
		check(not (view.screen_dimensions.get_child(0).get_child(1) as HSlider).editable, "All rooms disable floating controls.")
	check(app.world.rooms.size() == 3, "All visited rooms are cached.")
	app.settings.environment = "Passthrough"
	app.display.change_environment()
	app.world.camera.position += Vector3.ONE
	app.display.recenter_video()
	var centered: Transform3D = app.world.camera.global_transform
	app.world.camera.position += Vector3.ONE
	app.settings.environment = "Cinema"
	app.display.change_environment()
	check(app.world.active_room.global_position.is_equal_approx(centered.origin), "A cached room uses the latest floating-screen recenter.")

func check_saved_rooms() -> void:
	for environment in JellyXRSettings.ROOMS:
		var app: Node = load("res://scenes/main.tscn").instantiate()
		app.settings = FixtureSettings.new()
		app.settings.environment = environment
		root.add_child(app)
		check(app.world.rooms.keys() == [environment], "Startup only builds the saved room.")
		var room: ViewingRoom = app.world.active_room
		check(room.visible and app.screen.global_transform.is_equal_approx(room.projection_transform()), "A saved room starts with its video correctly mounted.")
		if environment == "Cinema": check(room.screen_size.x > 20.0, "A saved Cinema selection opens the new large auditorium.")
		app.queue_free()
		await process_frame

func capture(room: ViewingRoom, environment: String) -> void:
	var screen := MeshInstance3D.new()
	root.add_child(screen)
	var camera := Camera3D.new()
	camera.fov = 55.0
	root.add_child(camera)
	camera.current = true
	room.global_transform = Transform3D.IDENTITY
	var dimensions := room.video_size(16.0 / 9.0)
	screen.mesh = Stereo.mesh(dimensions.x, 16.0 / 9.0, 0.0)
	screen.global_transform = room.projection_transform()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_texture = load("res://assets/logo/jellyxr-wordmark.png")
	material.albedo_color = Color("d5e1ef")
	screen.material_override = material
	var prefix := environment.to_lower().replace(" ", "-")
	await snapshot(prefix + "-forward")
	camera.rotate_y(-0.9)
	await snapshot(prefix + "-side")
	camera.rotation.y = PI
	camera.rotation.x = -0.2
	await snapshot(prefix + "-seating")
	screen.free()
	camera.free()

func snapshot(filename: String) -> void:
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://dist/" + filename + ".png")
