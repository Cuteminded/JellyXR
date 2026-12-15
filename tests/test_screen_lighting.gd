extends SceneTree

class FixtureSettings extends JellyXRSettings:
	func load_settings(_path: String = PATH) -> void:
		pass
	func save(_path: String = PATH) -> Error:
		return OK

const COLOURS := [Color.BLUE, Color.MAGENTA, Color.RED, Color.CYAN, Color.GREEN, Color.YELLOW]
var failures := 0
var app: Node
var world: ViewingWorld

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	app = load("res://scenes/main.tscn").instantiate()
	app.settings = FixtureSettings.new()
	root.add_child(app)
	app.viewport.get_parent().hide()
	world = app.world
	world.camera.fov = 55.0
	world.screen.show()
	var frame := colour_grid()
	var texture := ImageTexture.create_from_image(frame)
	world.material.set_shader_parameter("video_texture", texture)
	await process_frame
	check(world.screen_lighting == null, "Void creates no lighting viewports.")
	app.settings.room_lighting = 15
	check(app.settings.screen_lighting == 0, "Screen lighting starts at 0%.")
	select_room("Theatre")
	await process_frame
	check_disabled()
	app.settings.screen_lighting = 75
	world.apply_room_lighting()
	await process_frame
	await process_frame
	var sampler := world.screen_lighting
	check(sampler != null and sampler.room == world.active_room, "Only the visible room receives the video colours.")
	if sampler != null:
		if DisplayServer.get_name() != "headless": await check_rendering(texture, frame)
		await check_switches()
	app.queue_free()
	await process_frame
	print("Screen lighting failures: ", failures)
	quit(1 if failures else 0)

func colour_grid() -> Image:
	var frame := Image.create(240, 160, false, Image.FORMAT_RGB8)
	for i in COLOURS.size():
		frame.fill_rect(Rect2((i % 3) * 80, 80 if i >= 3 else 0, 80, 80), COLOURS[i])
	return frame

func select_room(environment: String) -> void:
	app.settings.environment = environment
	app.display.change_environment()

func check_disabled() -> void:
	check(world.screen_lighting == null, "Disabled lighting has no sampling resources.")
	check(not process_frame.is_connected(world._update_screen_lighting), "Disabled lighting has no per-frame callback.")
	for room in world.rooms.values():
		check(room.room_material.shader == preload("res://shaders/room.gdshader"), "Every cached room uses the base shader.")
		check(room.room_material.get_shader_parameter("screen_colours") == null, "Disabled lighting releases the room texture.")

func check_switches() -> void:
	var sampler := world.screen_lighting
	var room := world.active_room
	var position := world.screen.global_transform
	check(room.room_material.shader == preload("res://shaders/room_screen_lighting.gdshader"), "Playing video uses the screen lighting shader.")
	check(is_equal_approx(room.room_material.get_shader_parameter("light_level"), 0.235), "Enabling screen lighting preserves the room lights.")
	app.settings.screen_lighting = 40
	world.apply_room_lighting()
	check(is_equal_approx(room.room_material.get_shader_parameter("screen_strength"), 0.4), "Screen lighting changes live.")
	check(world.screen.global_transform == position, "Lighting preserves the movie position.")
	app.settings.screen_lighting = 0
	world.apply_room_lighting()
	check_disabled()
	check(is_equal_approx(room.room_material.get_shader_parameter("light_level"), 0.235), "Restoring the base shader preserves the room lights.")
	await process_frame
	check(not is_instance_valid(sampler), "Setting the slider to zero frees both viewports.")
	app.settings.screen_lighting = 100
	world.apply_room_lighting()
	await process_frame
	sampler = world.screen_lighting
	check(sampler != null and sampler.room == room, "Re-enabling lighting attaches a new sampler.")
	world.camera.rotation.y = 0.7
	app.display.recenter_video()
	var transform: Transform3D = room.room_material.get_shader_parameter("world_to_screen")
	check(transform.is_equal_approx(world.screen.global_transform.affine_inverse()), "Recentring keeps the light source aligned with the screen.")
	select_room("Cinema")
	await process_frame
	check(sampler.room == world.active_room and sampler.room != room, "Rooms share one sampler.")
	check(room.room_material.shader == preload("res://shaders/room.gdshader"), "The previous room returns to the base shader.")
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR)
	check_disabled()
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	await process_frame
	sampler = world.screen_lighting
	world.screen.hide()
	await process_frame
	check(sampler.room == null, "Hiding the video stops lighting updates.")
	world.screen.show()
	await process_frame
	world.material.set_shader_parameter("video_texture", null)
	await process_frame
	check(sampler.room == null, "Removing the video clears the last frame's colours.")

func check_rendering(texture: ImageTexture, frame: Image) -> void:
	for environment in JellyXRSettings.ROOMS:
		select_room(environment)
		await create_timer(0.3).timeout
		await RenderingServer.frame_post_draw
		var zones := world.screen_lighting.get_texture().get_image()
		for i in COLOURS.size():
			var colour := zones.get_pixel(i % 3, 1 if i >= 3 else 0)
			var diff: Color = colour - COLOURS[i]
			check(Vector3(diff.r, diff.g, diff.b).length() < 0.08, "%s zone %d has the expected colour, got %s." % [environment, i, colour])
		if "--capture" in OS.get_cmdline_user_args():
			root.get_texture().get_image().save_png("res://dist/light-" + environment.to_lower().replace(" ", "-") + ".png")
	app.display.select_stereo(Stereo.Mode.HALF_SBS)
	frame.fill(Color.RED)
	frame.fill_rect(Rect2(120, 0, 120, 160), Color.BLUE)
	texture.update(frame)
	await create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	var right := world.screen_lighting.get_texture().get_image().get_pixel(2, 0)
	check(right.r > 0.94 and right.b < 0.06, "Stereo lighting samples a single eye across the whole screen.")
	frame.fill(Color.BLACK)
	texture.update(frame)
	await create_timer(0.65).timeout
	await RenderingServer.frame_post_draw
	var dark := world.screen_lighting.get_texture().get_image().get_pixel(1, 0)
	check(dark.r < 0.05 and dark.b < 0.05, "A black video frame fades the reflected colours to black.")
