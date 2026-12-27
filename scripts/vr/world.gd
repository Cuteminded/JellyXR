class_name ViewingWorld
extends Node3D

signal menu_requested
signal settings_requested
signal library_requested
signal playback_action_requested(action: String)
signal recenter_requested
signal screen_move_started

const ScreenLighting := preload("res://scripts/vr/screen_lighting.gd")
const ControllerVisual := preload("res://scripts/vr/controller_visual.gd")
const MENU_SIZE := Vector2i(1536, 960)

var settings: JellyXRSettings
var camera: Camera3D
var viewport: SubViewport
var desktop_blank: SubViewport
var panel: MeshInstance3D
var screen: MeshInstance3D
var panorama: MeshInstance3D
var panoramic := false
var panorama_angle := TAU
var material: ShaderMaterial
var rooms: Dictionary[String, ViewingRoom] = {}
var active_room: ViewingRoom
var screen_lighting: ScreenLighting
var room_transform := Transform3D.IDENTITY
var passthrough := PassthroughEnvironment.new()
var player_overlay: PlayerOverlay
var panoramic_controls: Node3D
var player_loading: PlayerLoading
var player_skip_popup: PlayerSkipPopup
var skip_screen_size := Vector3(4.0, 16.0 / 9.0, 0.0)
var pointers: Array[LaserPointer] = []
var controller_models: Node3D
var moving_controller: XRController3D
var move_button := ""
var screen_controller_offset := Transform3D.IDENTITY

func setup() -> void:
	var xr := XRServer.find_interface("OpenXR")
	var immersive := xr != null and xr.is_initialized()
	var world_environment := WorldEnvironment.new()
	world_environment.environment = Environment.new()
	world_environment.environment.background_mode = Environment.BG_COLOR
	world_environment.environment.background_color = ProjectSettings.get_setting("rendering/environment/defaults/default_clear_color")
	add_child(world_environment)
	passthrough.setup(get_viewport(), world_environment.environment, xr)
	if settings.environment == "Passthrough" and not passthrough.is_supported():
		settings.environment = "Void"
	var origin := XROrigin3D.new()
	add_child(origin)
	if immersive:
		get_viewport().use_xr = true
		apply_desktop_preview()
		var foveation_level: int = ProjectSettings.get_setting_with_override("xr/openxr/foveation_level")
		if foveation_level > 0 and RenderingServer.get_rendering_device() != null:
			get_viewport().vrs_mode = Viewport.VRS_XR
			xr.vrs_min_radius = 30.0
			xr.vrs_strength = 0.5
		camera = XRCamera3D.new()
		origin.add_child(camera)
	else:
		camera = Camera3D.new()
		camera.position.y = 1.6
		origin.add_child(camera)
	viewport = SubViewport.new()
	viewport.size = MENU_SIZE
	viewport.transparent_bg = true
	viewport.gui_disable_input = false
	add_child(viewport)
	panel = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(4.4, 2.75)
	panel.mesh = quad
	var ui_material := StandardMaterial3D.new()
	ui_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ui_material.albedo_texture = viewport.get_texture()
	ui_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ui_material.render_priority = 100
	VrOverlayMaterial.apply_depth(ui_material)
	panel.material_override = ui_material
	add_child(panel)
	screen = MeshInstance3D.new()
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/video.gdshader" if OS.get_name() == "Android" else "res://shaders/pc_video.gdshader")
	screen.material_override = material
	screen.visible = false
	add_child(screen)
	panorama = MeshInstance3D.new()
	panorama.material_override = material
	panorama.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	panorama.hide()
	add_child(panorama)
	player_overlay = PlayerOverlay.new()
	screen.add_child(player_overlay)
	player_overlay.quick_access.configure_lighting(settings, apply_room_lighting)
	panoramic_controls = Node3D.new()
	add_child(panoramic_controls)
	player_loading = PlayerLoading.new()
	screen.add_child(player_loading)
	player_skip_popup = PlayerSkipPopup.new()
	screen.add_child(player_skip_popup)
	apply_environment()
	if immersive:
		_bind_menu_viewport()
		controller_models = Node3D.new()
		origin.add_child(controller_models)
		for hand in ["left_hand", "right_hand"]:
			var visual := ControllerVisual.new(hand)
			visual.model_added.connect(_prepare_controller_model)
			controller_models.add_child(visual)
			var pointer := LaserPointer.new()
			pointer.tracker = hand
			pointer.pose = "aim"
			pointer.panel = panel
			pointer.viewport = viewport
			pointer.button_pressed.connect(_controller_button_pressed.bind(pointer.tracker))
			pointer.button_released.connect(_controller_button_released.bind(pointer.tracker))
			origin.add_child(pointer)
			pointers.append(pointer)
	else:
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		panel.hide()
		var overlay := CanvasLayer.new()
		add_child(overlay)
		var container := SubViewportContainer.new()
		container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		container.stretch = true
		overlay.add_child(container)
		viewport.reparent(container)

func apply_desktop_preview() -> void:
	var window := get_window()
	if not OS.has_feature("pc") or not window.use_xr: return
	var rect := Rect2(Vector2.ZERO, window.size)
	if settings.desktop_preview:
		if desktop_blank == null: return
		desktop_blank.queue_free()
		desktop_blank = null
		RenderingServer.viewport_attach_to_screen(window.get_viewport_rid(), rect, window.get_window_id())
	elif desktop_blank == null:
		RenderingServer.viewport_attach_to_screen(window.get_viewport_rid(), Rect2(), DisplayServer.INVALID_WINDOW_ID)
		# Clear the last mirrored frame once without interrupting headset rendering.
		desktop_blank = SubViewport.new()
		desktop_blank.size = Vector2i(2, 2)
		desktop_blank.disable_3d = true
		desktop_blank.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(desktop_blank)
		RenderingServer.viewport_attach_to_screen(desktop_blank.get_viewport_rid(), rect, window.get_window_id())

func _bind_menu_viewport() -> void:
	panel.visibility_changed.connect(_update_menu_viewport)
	_update_menu_viewport()

func _update_menu_viewport() -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if panel.is_visible_in_tree() else SubViewport.UPDATE_DISABLED

func _controller_button_pressed(action: String, hand: StringName) -> void:
	var profile := ControllerBindings.active_profile(hand)
	var bindings: ControllerBindings = settings.controller_profiles.get(profile, settings.controller_bindings)
	var shortcut := bindings.action_for(str(hand) + "/" + action)
	match shortcut:
		"menu": menu_requested.emit()
		"settings": settings_requested.emit()
		"library": library_requested.emit()
		"pause", "back", "forward": playback_action_requested.emit(shortcut)
		"recenter": recenter_requested.emit()
		"move_screen": _start_screen_move(action, hand)

func _controller_button_released(action: String, hand: StringName) -> void:
	if is_instance_valid(moving_controller) and moving_controller.tracker == hand and move_button == action:
		stop_screen_move()

func _can_move_screen() -> bool:
	return screen != null and screen.is_visible_in_tree() and not panoramic and settings.environment in ["Void", "Passthrough"]

func _controller_has_pose(controller: XRController3D) -> bool:
	var tracker := XRServer.get_tracker(controller.tracker) as XRPositionalTracker
	if tracker == null: return false
	var pose := tracker.get_pose(controller.pose)
	return pose != null and pose.has_tracking_data

func _start_screen_move(action: String, hand: StringName) -> void:
	if not _can_move_screen() or is_instance_valid(moving_controller): return
	for pointer in pointers:
		if pointer.tracker != hand or not pointer.get_is_active() or not _controller_has_pose(pointer): continue
		moving_controller = pointer
		move_button = action
		screen_controller_offset = pointer.global_transform.affine_inverse() * screen.global_transform
		screen_move_started.emit()
		return

func stop_screen_move() -> void:
	moving_controller = null
	move_button = ""

func _update_screen_move() -> void:
	if not is_instance_valid(moving_controller): return
	if not _can_move_screen() or not moving_controller.get_is_active() or not _controller_has_pose(moving_controller) or not moving_controller.is_button_pressed(move_button):
		stop_screen_move()
		return
	screen.global_transform = moving_controller.global_transform * screen_controller_offset

func _process(_delta: float) -> void:
	_update_screen_move()
	if not player_overlay: return
	panoramic_controls.visible = panoramic and screen.is_visible_in_tree()
	var show_panorama := panoramic and screen.visible
	if panorama.visible != show_panorama:
		panorama.visible = show_panorama
		apply_environment()
	if show_panorama: panorama.global_position = camera.global_position
	var loading_menu_visible := player_loading.is_visible_in_tree() and player_loading.cancel_button.visible
	_update_skip_popup()
	var menu_visible := panel.is_visible_in_tree() or player_overlay.is_visible_in_tree() or loading_menu_visible or player_skip_popup.is_visible_in_tree()
	var controllers_visible := not screen.visible or menu_visible
	if controller_models != null:
		controller_models.visible = controllers_visible
	for pointer in pointers:
		pointer.visible = controllers_visible
		if player_loading.is_visible_in_tree() and player_loading.cancel_button.visible:
			pointer.set_target(player_loading, player_loading.viewport, player_loading.panel_size)
		elif player_skip_popup.is_visible_in_tree() and (not player_overlay.is_visible_in_tree() or pointer.points_at(player_skip_popup, player_skip_popup.panel_size)):
			pointer.set_target(player_skip_popup, player_skip_popup.viewport, player_skip_popup.panel_size)
		elif player_overlay.is_visible_in_tree():
			pointer.set_target(player_overlay, player_overlay.viewport, player_overlay.panel_size)
		else:
			pointer.set_target(panel, viewport, Vector2(4.4, 2.75))

func _update_skip_popup() -> void:
	player_skip_popup.visible = player_skip_popup.available and not panel.is_visible_in_tree() and not player_loading.is_visible_in_tree()
	if not player_skip_popup.is_visible_in_tree(): return
	var controls_height := player_overlay.bar_height() if player_overlay.is_visible_in_tree() else 0.0
	player_skip_popup.fit_screen(skip_screen_size.x, skip_screen_size.y, skip_screen_size.z, controls_height)

func _prepare_controller_model(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		for surface in range(node.mesh.get_surface_count()):
			var source := node.get_active_material(surface) as BaseMaterial3D
			if source == null: continue
			var unshaded := source.duplicate() as BaseMaterial3D
			unshaded.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			VrOverlayMaterial.apply_depth(unshaded)
			node.set_surface_override_material(surface, unshaded)
	for child in node.get_children():
		_prepare_controller_model(child)

func recenter_room(viewer: Transform3D) -> void:
	room_transform = ViewingRoom.recentered_transform(viewer, room_transform)
	if active_room != null: active_room.global_transform = room_transform

func apply_environment() -> void:
	var immersive_video := panoramic and screen.visible
	passthrough.apply(settings.environment == "Passthrough" and not immersive_video)
	var selected := settings.environment if settings.has_fixed_screen() and not immersive_video else ""
	player_overlay.set_lighting_available(not selected.is_empty())
	if active_room != null:
		if rooms.get(selected) == active_room: return
		if screen_lighting != null: screen_lighting.stop()
		active_room.hide()
		active_room = null
	if selected.is_empty():
		_disable_screen_lighting()
		return
	if not rooms.has(selected):
		var room := ViewingRoom.create(selected)
		add_child(room)
		room.build()
		rooms[selected] = room
	active_room = rooms[selected]
	active_room.global_transform = room_transform
	apply_room_lighting()
	active_room.show()

func apply_room_lighting() -> void:
	if active_room == null: return
	active_room.set_lighting(remap(settings.room_lighting, 0.0, 100.0, 0.05, 1.0))
	if settings.screen_lighting == 0.0:
		_disable_screen_lighting()
		return
	if not get_tree().process_frame.is_connected(_update_screen_lighting):
		get_tree().process_frame.connect(_update_screen_lighting)
	if screen_lighting != null: screen_lighting.set_strength(settings.screen_lighting / 100.0)

func _disable_screen_lighting() -> void:
	if get_tree().process_frame.is_connected(_update_screen_lighting):
		get_tree().process_frame.disconnect(_update_screen_lighting)
	if screen_lighting == null: return
	screen_lighting.stop()
	screen_lighting.queue_free()
	screen_lighting = null

func _update_screen_lighting() -> void:
	var source := screen.material_override as ShaderMaterial
	if not _has_screen_frame(source):
		if screen_lighting != null: screen_lighting.stop()
		return
	if screen_lighting == null:
		screen_lighting = ScreenLighting.new()
		add_child(screen_lighting)
	if screen_lighting.room != active_room or screen_lighting.picture.material_override != source:
		var size := screen.mesh.get_aabb().size
		screen_lighting.start(active_room, source, Vector2(size.x, size.y), settings.screen_lighting / 100.0)
	screen_lighting.update_colours(get_process_delta_time())

func _has_screen_frame(source: ShaderMaterial) -> bool:
	if not screen.is_visible_in_tree() or screen.mesh == null or source == null: return false
	if source == material and OS.has_feature("android"): return source.get_shader_parameter("video_ready") == true
	return source.get_shader_parameter("video_texture") != null

func set_panoramic(enabled: bool, horizontal_angle: float = TAU) -> void:
	panoramic = enabled
	panoramic_controls.visible = enabled and screen.is_visible_in_tree()
	var controls_parent: Node3D = panoramic_controls if enabled else screen
	if player_overlay.get_parent() != controls_parent:
		player_overlay.reparent(controls_parent, false)
	if enabled: position_playback_controls()
	if enabled and (panorama.mesh == null or not is_equal_approx(panorama_angle, horizontal_angle)):
		panorama.mesh = VideoProjection.sphere(50.0, horizontal_angle)
		panorama_angle = horizontal_angle
	panorama.visible = enabled and screen.visible
	if enabled:
		panorama.global_position = camera.global_position
	apply_environment()

func position_playback_controls() -> void:
	if not panoramic: return
	panoramic_controls.visible = screen.is_visible_in_tree()
	var backward := camera.global_basis.z.normalized()
	var right := Vector3.UP.cross(backward)
	if right.length_squared() < 0.00000001:
		right = camera.global_basis.x
		right.y = 0.0
	right = right.normalized()
	var up := backward.cross(right).normalized()
	var orientation := Basis(right, up, backward).orthonormalized()
	panoramic_controls.global_transform = Transform3D(orientation, camera.global_position - backward * 3.0)

func _exit_tree() -> void:
	if passthrough.viewport != null: passthrough.apply(false)


