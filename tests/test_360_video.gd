extends SceneTree

class FixtureVideo extends VideoBackend:
	func open(_url: String, _authorization: String, _start_ms: int) -> void: pass
	func stop() -> void: pass

class LibraryApi extends JellyfinClient:
	var library_id := "vr"
	var format := {}
	var ancestry_requests := 0
	var grouping_requests := 0

	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, _body: Dictionary = {}) -> Dictionary:
		if path.ends_with("/PlaybackInfo"):
			var source := {"Id": "source", "Path": "Video.mp4", "SupportsDirectPlay": true}
			source.merge(format, true)
			return {"ok": true, "data": {"MediaSources": [source]}}
		if "/Ancestors?" in path:
			ancestry_requests += 1
			return {"ok": true, "data": [{"Id": "folder", "Type": "Folder"}, {"Id": library_id, "Type": "CollectionFolder"}]}
		if path.begins_with("/Items?") and "ParentId=group" in path:
			grouping_requests += 1
			var items := [{"Id": "grouped-video"}] if "Ids=grouped-video&" in path else []
			return {"ok": true, "data": {"Items": items}}
		return {"ok": true, "data": {}}

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	for filename in ["Beach.360.mp4", "Beach_VR360_TB.mkv", "Beach-360deg.mp4"]:
		check(VideoProjection.detect({"Path": filename}) == VideoProjection.Mode.EQUIRECTANGULAR, "360 filename marker: " + filename)
	for filename in ["Beach.180.mp4", "Beach_VR180_FSBS.mkv", "Beach-180deg.mp4"]:
		check(VideoProjection.detect({"Path": filename}) == VideoProjection.Mode.EQUIRECTANGULAR_180, "180 filename marker: " + filename)
	for filename in ["/360/Beach.mp4", "/180/Beach.mp4", "Beach.3600.mp4", "Beach.1800.mp4", "Beach.mp4"]:
		check(VideoProjection.detect({"Path": filename}) == VideoProjection.Mode.SCREEN, "Avoid ambiguous projection detection: " + filename)
	check(Stereo.detect({"Path": "Beach.360.TB.mp4"}) == Stereo.Mode.TOP_BOTTOM, "Top-bottom filename detection")
	check(Stereo.detect({"Video3DFormat": "FullTopAndBottom"}) == Stereo.Mode.TOP_BOTTOM, "Top-bottom metadata detection")
	check(is_equal_approx(Stereo.aspect(3840, 3840, Stereo.Mode.TOP_BOTTOM), 2.0), "Top-bottom preserves each eye's proportions")
	var mesh := VideoProjection.sphere()
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for index in range(vertices.size()):
		if not is_equal_approx(vertices[index].length(), 50.0):
			check(false, "Sphere vertices stay at the panorama radius")
			break
		if vertices[index].dot(normals[index]) >= 0.0:
			check(false, "Sphere normals face the viewer inside")
			break
		if uvs[index].is_equal_approx(Vector2(0.5, 0.5)):
			check(vertices[index].is_equal_approx(Vector3(0, 0, -50)), "The image center faces forward")
		if is_zero_approx(uvs[index].y):
			check(is_equal_approx(vertices[index].y, 50.0), "The top of the image is overhead")
		if is_equal_approx(uvs[index].x, 0.0) or is_equal_approx(uvs[index].x, 1.0):
			check(vertices[index].z >= -0.001, "The texture seam is behind the viewer")

	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	app.playback.video.queue_free()
	var video := FixtureVideo.new()
	app.add_child(video)
	app.playback.video = video
	check_projection_window_position(app)
	await check_panoramic_stop(app)
	app.settings.environment = "Theatre"
	app.display.change_environment()
	app.screen.show()
	var screen_transform: Transform3D = app.screen.global_transform
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR)
	check(app.world.panorama.visible and app.screen.mesh == null, "360 uses the sphere instead of the screen")
	check(app.world.active_room == null, "Theatre cannot obscure the panorama")
	check(app.settings.environment == "Theatre", "360 preserves the preferred environment")
	check(app.world.panorama.global_position.is_equal_approx(app.world.camera.global_position), "The viewer starts at the sphere center")
	check(app.screen.global_transform.is_equal_approx(screen_transform), "Entering 360 preserves playback controls placement")
	app.world.camera.position += Vector3(0.3, 0.1, 0.2)
	app.world.camera.rotation = Vector3(0.2, 0.7, 0.1)
	app.display.recenter()
	check(is_zero_approx(app.world.panorama.global_rotation.x) and is_zero_approx(app.world.panorama.global_rotation.z), "Recenter preserves a level panorama horizon")
	check(is_equal_approx(app.world.panorama.global_rotation.y, app.world.camera.global_rotation.y), "Recenter sets the forward direction")
	var panorama_basis: Basis = app.world.panorama.global_basis
	app.world.camera.rotate_y(0.4)
	app.world.camera.position.x += 0.5
	app.world._process(0.0)
	check(app.world.panorama.global_basis.is_equal_approx(panorama_basis), "Looking around does not rotate the panorama")
	check(app.world.panorama.global_position.is_equal_approx(app.world.camera.global_position), "Translation keeps the viewer at the center")
	app.display.select_stereo(Stereo.Mode.TOP_BOTTOM)
	check(app.display.material.get_shader_parameter("stereo") == true and app.display.material.get_shader_parameter("top_bottom") == true, "Top-bottom 360 enables per-eye sampling")
	app.navigation.show_settings()
	var view: SettingsView = app.page.get_child(0)
	check(view.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR, "Settings show the active projection")
	for row in view.screen_dimensions.get_children():
		check(not row.get_child(1).editable, "Screen sliders are disabled for 360")
	app._show_playback()
	check(app.player_overlay.is_visible_in_tree(), "Playback controls remain visible in 360 mode")
	app.playback.state = app.playback.PlaybackState.SEEKING
	await app._play_stream("", {"Path": "Normal.mp4"}, 0)
	check(app.display.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR, "Transcode seeking preserves the projection override")
	app.playback.state = app.playback.PlaybackState.PLAYING
	await app._play_stream("", {"Path": "Normal.mp4"}, 0)
	check(app.world.panoramic and app.display.mode == Stereo.Mode.TOP_BOTTOM, "Decoder fallback preserves manual projection and stereo choices")
	app.screen.hide()
	app.world._process(0.0)
	check(not app.world.panorama.visible and app.world.active_room == app.world.rooms["Theatre"] and app.world.active_room.visible, "Stopping hides the panorama and restores the environment")
	app.screen.show()
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	check(not app.world.panorama.visible and app.screen.mesh != null and app.world.active_room == app.world.rooms["Theatre"] and app.world.active_room.visible, "Screen mode restores Theatre playback")
	app.display.projection_overridden = false
	app.display.stereo_overridden = false
	await app._play_stream("", {"Path": "Beach.360.mp4"}, 0)
	check(app.world.panoramic and app.screen.mesh == null, "Stream opening applies automatic 360 detection")
	await app._play_stream("", {"Path": "Normal.mp4"}, 0)
	check(not app.world.panoramic and app.screen.mesh != null, "An ordinary stream returns to screen mode")
	await app._play_stream("", {"Path": "Movie.3D.HTAB.mkv", "MediaStreams": [{"Type": "Video", "Width": 1920, "Height": 1080}]}, 0)
	check(app.display.mode == Stereo.Mode.HALF_TOP_BOTTOM, "Stream opening detects Jellyfin HTAB")
	check(app.display.material.get_shader_parameter("stereo") == true and app.display.material.get_shader_parameter("top_bottom") == true, "Half top-bottom enables per-eye vertical sampling")
	check(is_equal_approx(app.screen.mesh.get_aabb().size.x / app.screen.mesh.get_aabb().size.y, 16.0 / 9.0), "Half top-bottom keeps the intended screen aspect")
	await check_180_playback(app)
	check_panoramic_controls(app)
	await check_library_playback_defaults(app)
	app.playback.state = app.playback.PlaybackState.IDLE
	app.queue_free()
	await process_frame
	print("180 and 360 video checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_library_playback_defaults(app: Node) -> void:
	var api := LibraryApi.new()
	app.add_child(api)
	app.playback.session.api = api
	app.settings.set_library_preferences("vr", {"stereo": Stereo.Mode.FULL_SBS, "projection": VideoProjection.Mode.EQUIRECTANGULAR_180})
	app.display.stereo_overridden = false
	app.display.projection_overridden = false
	await app.playback.session.open({"Id": "video"})
	check(app.display.mode == Stereo.Mode.FULL_SBS and app.display.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR_180, "Untagged playback uses the containing library's saved defaults.")
	await app.playback.session.open({"Id": "video"}, false, true)
	check(api.ancestry_requests == 1, "Reopening a stream keeps its resolved library.")
	for format in [{"Video3DFormat": "HalfTopAndBottom"}, {"Video3DFormat": "MVC"}, {"Path": "Video.3D.HTAB.mp4"}, {"Path": "Video.360.mp4"}]:
		api.format = format
		await app.playback.session.open({"Id": "video"})
		check(app.display.mode == Stereo.detect(format) and app.display.projection_mode == VideoProjection.detect(format), "Known metadata or a filename flag takes priority over both library defaults.")
	api.format = {"Path": "Beach.VR180.FSBS.mp4", "Video3DFormat": "HalfTopAndBottom"}
	await app.playback.session.open({"Id": "video"})
	check(app.display.mode == Stereo.Mode.HALF_TOP_BOTTOM and app.display.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR_180, "Jellyfin stereo metadata takes priority over VR180 filename detection.")
	api.format = {}
	await app.playback.session.open({"Id": "video", "Name": "Beach (VR180)"})
	check(app.display.mode == Stereo.Mode.FULL_SBS and app.display.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR_180, "A VR180 item title selects 180 Full SBS.")
	api.format = {"Name": "vr180 version"}
	await app.playback.session.open({"Id": "video"})
	check(app.display.mode == Stereo.Mode.FULL_SBS and app.display.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR_180, "A VR180 version name selects 180 Full SBS.")
	check(api.ancestry_requests == 1, "Tagged videos skip the library lookup.")
	api.format = {}
	api.library_id = "flat"
	app.settings.set_library_preferences("group", {"projection": VideoProjection.Mode.EQUIRECTANGULAR})
	app.playback.session.library_views = [
		{"Id": "flat", "Type": "CollectionFolder"},
		{"Id": "group", "Type": "UserView", "CollectionType": "movies"}
	]
	await app.playback.session.open({"Id": "another-video"})
	check(app.display.mode == Stereo.Mode.MONO and app.display.projection_mode == VideoProjection.Mode.SCREEN, "Another library does not inherit the previous video's defaults.")
	check(api.grouping_requests == 0, "A catalog library is resolved without a group lookup.")
	api.library_id = "group-member"
	await app.playback.session.open({"Id": "grouped-video"})
	check(app.playback.session.library_id == "group" and app.display.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR, "An item in a grouped Jellyfin view uses the view's configured fallback.")
	await app.playback.session.open({"Id": "unrelated-video"})
	check(app.display.projection_mode == VideoProjection.Mode.SCREEN, "A view fallback only applies to its members.")

func check_projection_window_position(app: Node) -> void:
	var window_transform: Transform3D = app.panel.global_transform
	var screen_transform: Transform3D = app.screen.global_transform
	var viewer_transform: Transform3D = app.world.camera.global_transform
	app.world.camera.position += Vector3(0.4, 0.2, 0.3)
	app.world.camera.rotate_y(0.5)
	for projection in [VideoProjection.Mode.EQUIRECTANGULAR_180, VideoProjection.Mode.SCREEN, VideoProjection.Mode.EQUIRECTANGULAR, VideoProjection.Mode.EQUIRECTANGULAR_180, VideoProjection.Mode.SCREEN]:
		app.display.select_projection(projection)
		check(app.panel.global_transform.is_equal_approx(window_transform), "Projection switching preserves the settings window position and orientation")
		check(app.screen.global_transform.is_equal_approx(screen_transform), "Projection switching preserves playback placement")
		if projection != VideoProjection.Mode.SCREEN:
			check(app.world.panorama.global_position.is_equal_approx(app.world.camera.global_position), "Projection switching centers the panorama on the viewer")
	app.world.camera.global_transform = viewer_transform
	app.display.recenter()
	app.display.projection_overridden = false

func check_panoramic_stop(app: Node) -> void:
	for environment in ["Void", "Passthrough"]:
		app.settings.environment = environment
		app.display.change_environment()
		for path in ["Beach.VR180.mp4", "Beach.360.mp4"]:
			var placement: Transform3D = app.screen.global_transform
			await app._play_stream("", {"Path": path}, 0)
			check(app.world.panoramic, "Panoramic playback starts in " + environment)
			app.world.camera.rotate_y(0.4)
			await app._stop(false)
			check(not app.world.panoramic and app.screen.mesh != null, "Stopping restores screen mode in " + environment)
			check(app.screen.global_transform.is_equal_approx(placement), "Stopping preserves floating screen placement")
			app.navigation.show_settings()
			var view: SettingsView = app.page.get_child(0)
			for row in view.screen_dimensions.get_children():
				check(row.get_child(1).editable, "Screen sliders are editable in %s after stopping %s" % [environment, path])

func check_panoramic_controls(app: Node) -> void:
	for projection in [VideoProjection.Mode.EQUIRECTANGULAR_180, VideoProjection.Mode.EQUIRECTANGULAR]:
		app.display.select_projection(projection)
		var screen_transform: Transform3D = app.screen.global_transform
		var panorama_basis: Basis = app.world.panorama.global_basis
		for rotation in [Vector3(0.3, PI, 0.4), Vector3(-0.6, -1.8, -0.5), Vector3(PI / 2.0, 0.5, 0.0)]:
			app.player_overlay.hide()
			app.world.camera.position += Vector3(0.2, 0.1, -0.3)
			app.world.camera.rotation = rotation
			app._show_playback()
			var anchor: Transform3D = app.world.panoramic_controls.global_transform
			check(anchor.origin.is_equal_approx(app.world.camera.global_position - app.world.camera.global_basis.z * 3.0), "Panoramic controls reopen in the current viewing direction")
			check(is_zero_approx(app.player_overlay.global_basis.x.y), "The playback bar stays horizontal when the head tilts")
			check(app.player_overlay.global_basis.determinant() > 0.99, "The controls retain a valid orientation when looking vertically")
			check(app.screen.global_transform.is_equal_approx(screen_transform), "Opening panoramic controls preserves the screen placement")
			check(app.world.panorama.global_basis.is_equal_approx(panorama_basis), "Opening controls does not rotate the video")
			app.world.camera.rotate_y(0.2)
			app.world._process(0.0)
			check(app.world.panoramic_controls.global_transform.is_equal_approx(anchor), "Open controls stay still for pointer interaction")
			app.player_overlay.show_menu("audio")
			check(app.world.panoramic_controls.global_transform.is_equal_approx(anchor), "Expanding the playback menu preserves its anchor")
		app.screen.hide()
		app.world._process(0.0)
		check(not app.player_overlay.is_visible_in_tree(), "Hiding the video also hides panoramic controls")
		app.screen.show()
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	check(app.player_overlay.get_parent() == app.screen, "Screen mode restores controls attached to the screen")
	check(app.player_overlay.basis.is_equal_approx(Basis.IDENTITY), "Screen controls retain their local orientation")

func check_180_playback(app: Node) -> void:
	await app._play_stream("", {"Path": "Beach (vr180).mp4"}, 0)
	check(app.world.panoramic and is_equal_approx(app.world.panorama_angle, PI), "180 stream creates a hemisphere")
	check(app.display.mode == Stereo.Mode.FULL_SBS, "A VR180 filename selects Full SBS without a separate stereo tag")
	check(app.screen.mesh == null and app.world.active_room == null, "180 hides the screen and Theatre")
	var arrays: Array = app.world.panorama.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for index in range(vertices.size()):
		if vertices[index].z > 0.001:
			check(false, "180 geometry stays in the forward hemisphere")
			break
		if uvs[index].is_equal_approx(Vector2(0.5, 0.5)):
			check(vertices[index].is_equal_approx(Vector3(0, 0, -50)), "180 image center faces forward")
		if uvs[index].is_equal_approx(Vector2(0, 0.5)):
			check(vertices[index].is_equal_approx(Vector3(-50, 0, 0)), "180 left edge maps to the left side")
		if uvs[index].is_equal_approx(Vector2(1, 0.5)):
			check(vertices[index].is_equal_approx(Vector3(50, 0, 0)), "180 right edge maps to the right side")
	app.navigation.show_settings()
	var view: SettingsView = app.page.get_child(0)
	check(view.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR_180, "Settings show the active 180 projection")
	for row in view.screen_dimensions.get_children():
		check(not row.get_child(1).editable, "Screen sliders are disabled for 180")
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR_180)
	app.display.select_stereo(Stereo.Mode.TOP_BOTTOM)
	app.playback.state = app.playback.PlaybackState.SEEKING
	await app._play_stream("", {"Path": "Normal.mp4"}, 0)
	app.playback.state = app.playback.PlaybackState.PLAYING
	check(is_equal_approx(app.world.panorama_angle, PI) and app.display.mode == Stereo.Mode.TOP_BOTTOM, "Seeking preserves 180 projection and stereo")
	app._show_playback()
	check(app.player_overlay.is_visible_in_tree(), "180 keeps playback controls available")
	app.display.select_projection(VideoProjection.Mode.EQUIRECTANGULAR)
	check(is_equal_approx(app.world.panorama_angle, TAU), "Switching from 180 to 360 restores the full sphere")
	app.display.select_projection(VideoProjection.Mode.SCREEN)
	check(not app.world.panorama.visible and app.screen.mesh != null and app.world.active_room == app.world.rooms["Theatre"] and app.world.active_room.visible, "Switching from panorama to screen restores Theatre")
