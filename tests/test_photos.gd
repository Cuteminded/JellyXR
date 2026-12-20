extends SceneTree

class FixtureView extends PhotoView:
	signal decoded

	func _load() -> void:
		pass

	func _decoded(image: Image) -> void:
		assert(OS.get_thread_caller_id() == OS.get_main_thread_id())
		super._decoded(image)
		decoded.emit()

class SequenceApi extends JellyfinClient:
	var calls: Array = []
	func library(term: String = "", start: int = 0, parent: String = "", _restore_order: bool = false) -> Dictionary:
		calls.append([term, start, parent])
		return {"ok": true, "data": {"Items": [{"Id": "video", "Type": "Video"}] if start == 25 else [{"Id": "next", "Type": "Photo"}], "TotalRecordCount": 27}}

class LibraryApi extends JellyfinClient:
	const PHOTO := {"Id": "photo", "Name": "Holiday.jpg", "Type": "Photo"}
	const SECOND := {"Id": "second", "Name": "Mountains.jpg", "Type": "Photo"}
	var ancestry_requests: Array[String] = []
	var wait_for_ancestors := false
	signal release_ancestors
	signal release_page

	func folder_items(_term: String = "", _start: int = 0, _parent: String = "", _restore_order: bool = false) -> Dictionary:
		return {"ok": true, "data": {"Items": [PHOTO, SECOND]}}

	func library(_term: String = "", _start: int = 0, _parent: String = "", _restore_order: bool = false) -> Dictionary:
		if _start == 1:
			await release_page
			return {"ok": true, "data": {"Items": [SECOND], "TotalRecordCount": 2}}
		return {"ok": true, "data": {"Items": [PHOTO, SECOND]}}

	func resume_items() -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

	func ancestors(id: String) -> Dictionary:
		ancestry_requests.append(id)
		if wait_for_ancestors: await release_ancestors
		return {"ok": true, "data": [{"Id": "album", "Type": "PhotoAlbum"}, {
			"Id": "photos" if id == PHOTO.Id else "flat", "Type": "CollectionFolder",
		}]}

func _initialize() -> void:
	call_deferred("run_checks")

func complete_photo(loader: PhotoView, texture: Texture2D) -> void:
	loader.request.cancel_request()
	loader.photo_ready.emit(texture)

func run_checks() -> void:
	var sequence := PhotoSequence.new()
	sequence.items = [{"Id": "first", "Type": "Photo"}]
	sequence.index = 0
	sequence.offset = 25
	sequence.has_more = true
	sequence.search = "holiday"
	sequence.parent_id = "album"
	var sequence_api := SequenceApi.new()
	root.add_child(sequence_api)
	var next := await sequence.step(1, sequence_api)
	assert(next.item.Id == "next" and not sequence.can_next())
	assert(sequence_api.calls == [["holiday", 25, "album"], ["holiday", 26, "album"]])
	var previous := await sequence.step(-1, sequence_api)
	assert(previous.item.Id == "first")
	assert((await sequence.step(-1, sequence_api)).is_empty())
	sequence_api.free()
	var view := FixtureView.new()
	view.item = {"Id": "photo", "Name": "Portrait", "Type": "Photo"}
	root.add_child(view)
	var textures: Array[Texture2D] = []
	var errors: Array[String] = []
	view.photo_ready.connect(func(texture: Texture2D): textures.append(texture))
	view.failed.connect(func(message: String): errors.append(message))
	var image := Image.create(40, 80, false, Image.FORMAT_RGB8)
	image.fill(Color.RED)
	view._loaded(HTTPRequest.RESULT_SUCCESS, 200, [], image.save_jpg_to_buffer())
	assert(textures.is_empty(), "Receiving the response does not synchronously produce a texture")
	await view.decoded
	assert(textures[0].get_size() == Vector2(40, 80))
	assert(errors.is_empty())
	view._loaded(HTTPRequest.RESULT_SUCCESS, 403, [], [])
	assert("403" in errors[0])
	view._loaded(HTTPRequest.RESULT_CANT_CONNECT, 0, [], [])
	assert(errors.size() == 2)
	view._loaded(HTTPRequest.RESULT_SUCCESS, 200, [], "invalid photo".to_utf8_buffer())
	await view.decoded
	assert(errors.size() == 3 and "unreadable" in errors.back())
	view._loaded(HTTPRequest.RESULT_SUCCESS, 200, [], image.save_jpg_to_buffer())
	root.remove_child(view)
	await view.decoded
	assert(textures.size() == 1 and errors.size() == 3, "Closing during decoding discards the result")
	view.queue_free()
	assert(PhotoView.detected_stereo_mode({"Name": "Holiday.SBS.jpg"}) == Stereo.Mode.FULL_SBS)
	assert(PhotoView.detected_stereo_mode({"Name": "Holiday.HSBS.jpg"}) == Stereo.Mode.HALF_SBS)
	assert(PhotoView.detected_stereo_mode({"Name": "Holiday.TB.jpg"}) == Stereo.Mode.TOP_BOTTOM)
	assert(PhotoView.detected_stereo_mode({"Name": "Holiday.jpg"}) == -1)
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	var original: ShaderMaterial = app.display.material
	app.api.server = "http://127.0.0.1:18964"
	var previous_page: Array = app.page.get_children()
	app.panel.show()
	app.keyboard.show()
	await app._show_photo({"Id": "photo", "Name": "Holiday.SBS.jpg", "Type": "Photo"})
	assert(not app.panel.visible and not app.keyboard.visible, "Opening a photo hides the library and keyboard before loading finishes")
	var indicator: PlayerLoading = app.world.player_loading
	assert(indicator.is_visible_in_tree(), "Photo loading is visible while the image request is pending")
	assert(indicator.label.text == "Loading photo...")
	app._process(0.01)
	assert(indicator.is_visible_in_tree(), "Frame updates preserve photo loading feedback")
	assert(app.page.get_children() == previous_page, "Photos preserve the library instead of opening a preview page")
	var texture := ImageTexture.create_from_image(image)
	var screen_transform: Transform3D = app.screen.global_transform
	var room_transform: Transform3D = app.world.room_transform
	app.world.camera.position += Vector3(0.5, 0.2, 0.3)
	app.world.camera.rotation.y += 0.6
	complete_photo(app.photos.photo_loader, texture)
	assert(not indicator.visible, "A ready photo clears loading feedback")
	assert(app.screen.global_transform.is_equal_approx(screen_transform), "Opening a photo preserves screen placement after head movement")
	assert(app.world.room_transform.is_equal_approx(room_transform), "Opening a photo does not recenter the room")
	assert(app.photos.active and not app.playback.active)
	assert(app.screen.visible and app.screen.material_override == app.display.material)
	assert(app.world.panorama.material_override == app.display.material)
	assert(app.display.material.get_shader_parameter("video_texture") == texture)
	assert(app.display.material.get_shader_parameter("stereo") == true)
	assert(app.display.mode == Stereo.Mode.FULL_SBS)
	assert(not app.player_overlay.timeline.visible and not app.player_overlay.pause_button.visible)
	var overlay: PlayerOverlay = app.player_overlay
	assert(overlay.stop_button.get_index() == 0, "Exit is the leftmost button in photo mode")
	var screen_mode: Button = overlay.submenu_buttons["screen_mode"]
	assert(screen_mode.is_visible_in_tree(), "The photo bar includes Screen mode")
	assert(not overlay.submenu_buttons["audio"].visible and not overlay.submenu_buttons["subtitles"].visible, "Photo viewing keeps video-only controls hidden")
	var compact_height := overlay.viewport.size.y
	screen_mode.pressed.emit()
	await process_frame
	await process_frame
	assert(overlay.quick_access.is_visible_in_tree() and overlay.quick_access.screen_mode.visible, "The photo Screen mode button opens its pop-out")
	assert(overlay.viewport.size.x == 820 and overlay.viewport.size.y > compact_height, "The photo viewport expands vertically to fit the menu")
	assert(overlay.quick_access.get_global_rect().position.y >= 0 and overlay.quick_access.get_global_rect().end.x <= overlay.viewport.size.x, "The screen mode menu fits inside the photo viewport")
	overlay.quick_access.screen_mode.stereo_buttons[Stereo.Mode.TOP_BOTTOM].pressed.emit()
	assert(app.display.material.get_shader_parameter("top_bottom") == true)
	overlay.quick_access.screen_mode.projection_buttons[VideoProjection.Mode.EQUIRECTANGULAR].pressed.emit()
	assert(app.world.panoramic)
	screen_mode.pressed.emit()
	assert(not overlay.quick_access.visible and overlay.viewport.size.y == compact_height, "Pressing Screen mode again restores the compact photo bar")
	assert(screen_mode.has_focus(), "Closing the photo menu restores focus to Screen mode")
	await app._stop(false)
	assert(not app.photos.active and not app.screen.visible)
	assert(app.display.material == original and app.screen.material_override == original)
	assert(app.world.panorama.material_override == original and not app.world.panoramic)
	assert(app.player_overlay.timeline.visible and app.player_overlay.pause_button.visible)
	assert(overlay.pause_button.get_index() == 0 and overlay.stop_button.get_index() == 1, "Leaving photo mode restores the video button order")
	await app._show_photo({"Id": "pending", "Name": "Pending", "Type": "Photo"})
	assert(indicator.is_visible_in_tree())
	app.photos.fail("Test failure")
	assert(app.panel.visible, "A failed photo returns to the library")
	assert(not app.screen.visible, "A failed photo hides the screen behind the library")
	assert(not indicator.visible and not app.photos.loading, "Failed photos clear loading feedback")
	await app._show_photo({"Id": "cancelled", "Name": "Cancelled", "Type": "Photo"})
	await app._stop(false)
	assert(not indicator.visible and not app.photos.loading, "Stopping a pending photo clears loading feedback")
	await check_library_defaults(app, texture)
	await check_cancelled_step(app, texture)
	app.free()
	print("Photo viewer checks: PASS")
	quit()

func check_cancelled_step(app: Node, texture: Texture2D) -> void:
	var api: LibraryApi = app.api
	api.wait_for_ancestors = false
	api.token = "fixture"
	app.shell.set_signed_in(true)
	app.navigation.open_library("", "Home")
	app.navigation.details(LibraryApi.PHOTO)
	complete_photo(app.photos.photo_loader, texture)
	var sequence: PhotoSequence = app.photos.sequence
	sequence.items = [LibraryApi.PHOTO]
	sequence.offset = 1
	sequence.has_more = true
	app._step_photo(1)
	assert(sequence.busy and app.photos.loading)
	app.navigation.show_settings()
	api.release_page.emit()
	assert(not sequence.busy and not app.photos.loading and not app.world.player_loading.visible)
	assert(app.photos.item == LibraryApi.PHOTO and sequence.index == 0, "Opening settings during pagination keeps the displayed photo selected")
	app.navigation.restore_browsing_page()
	app._step_photo(1)
	api.release_page.emit()
	assert(app.photos.item == LibraryApi.SECOND and sequence.index == 1, "The next action still opens the very next photo")
	await app._stop(false)

func check_library_defaults(app: Node, texture: Texture2D) -> void:
	var api := LibraryApi.new()
	api.server = app.api.server
	app.add_child(api)
	app.api = api
	app.playback.session.api = api
	app.navigation.libraries_loaded = true
	app.shell.set_libraries([{"Id": "photos", "Name": "Photos", "CollectionType": "photos"}])
	app.settings.set_library_preferences("photos", {
		"stereo": Stereo.Mode.HALF_TOP_BOTTOM, "projection": VideoProjection.Mode.EQUIRECTANGULAR_180,
	})
	app.navigation.open_library("photos", "Photos", [{"Id": "album", "Name": "Album"}])
	app.navigation.details(LibraryApi.PHOTO)
	assert(app.display.mode == Stereo.Mode.HALF_TOP_BOTTOM and app.display.projection_mode == VideoProjection.Mode.EQUIRECTANGULAR_180,
		"An untagged photo in an album uses its library's stereo and projection defaults")
	complete_photo(app.photos.photo_loader, texture)
	assert(app.world.panoramic and app.display.material.get_shader_parameter("top_bottom") == true)
	await app._step_photo(1)
	assert(app.display.mode == Stereo.Mode.HALF_TOP_BOTTOM and api.ancestry_requests.is_empty(),
		"Album navigation keeps the same library defaults without looking up ancestors")
	for tag in [{"Path": "/photos/Holiday.SBS.jpg"}, {"Name": "Holiday.360.jpg"}, {"Video3DFormat": "MVC"}]:
		var tagged := LibraryApi.PHOTO.duplicate()
		tagged.merge(tag, true)
		await app._show_photo(tagged)
		assert(app.display.mode == maxi(PhotoView.detected_stereo_mode(tagged), Stereo.Mode.MONO)
			and app.display.projection_mode == VideoProjection.detect({"Path": tagged.get("Path", tagged.Name)}),
			"Explicit stereo or projection takes priority over both library defaults")
	await app._stop(false)

	app.navigation.open_library("", "Home")
	app.navigation.details(LibraryApi.PHOTO)
	assert(app.display.mode == Stereo.Mode.HALF_TOP_BOTTOM and api.ancestry_requests == ["photo"],
		"Photos opened from Home use the containing library's defaults")
	await app._step_photo(1)
	assert(app.display.mode == Stereo.Mode.MONO and app.display.projection_mode == VideoProjection.Mode.SCREEN
		and api.ancestry_requests == ["photo", "second"], "Photos from another library use its own defaults")

	api.wait_for_ancestors = true
	app.navigation.details(LibraryApi.PHOTO)
	assert(app.photos.active and app.photos.loading)
	await app._stop(false)
	api.release_ancestors.emit()
	assert(not app.photos.active and not app.photos.loading and not app.screen.visible,
		"A library lookup that completes after stopping cannot reopen the photo")
