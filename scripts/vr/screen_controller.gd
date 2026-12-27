extends RefCounted

var world: ViewingWorld
var subtitle_overlay: SubtitleOverlay
var material: ShaderMaterial
var recentered_view := Transform3D.IDENTITY
var mode := Stereo.Mode.MONO
var stereo_overridden := false
var projection_mode := VideoProjection.Mode.SCREEN
var projection_overridden := false
var video_size := Vector2i(1920, 1080)
var screen_mounted := false
var floating_transform := Transform3D.IDENTITY

func setup(viewing_world: ViewingWorld, subtitles: SubtitleOverlay) -> void:
	world = viewing_world
	subtitle_overlay = subtitles
	material = world.material
	var screen_modes := world.player_overlay.quick_access.screen_mode
	screen_modes.state_provider = func(): return {"stereo": mode, "projection": projection_mode, "swap_eyes": material.get_shader_parameter("swap_eyes") == true}
	screen_modes.stereo_selected.connect(select_stereo)
	screen_modes.projection_selected.connect(select_projection)
	screen_modes.eyes_swapped.connect(func(enabled: bool): material.set_shader_parameter("swap_eyes", enabled))
	world.recenter_requested.connect(recenter)
	world.screen_move_started.connect(_screen_move_started)
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr:
		xr.pose_recentered.connect(recenter, CONNECT_DEFERRED)
	recenter()
	var startup := StartupRecenter.new()
	startup.ready_to_center.connect(func(): recenter(); world.panel.show())
	world.add_child(startup)
	if world.get_viewport().use_xr: world.panel.hide()

func configure_settings(view: SettingsView) -> void:
	view.passthrough_supported = world.passthrough.is_supported()
	view.projection_mode = projection_mode
	view.screen_shape_changed.connect(resize)
	view.screen_offset_changed.connect(_adjust_screen_offset)
	view.screen_reset.connect(func(): resize(); position_screen())
	view.screen_follow_changed.connect(update_follow)
	view.app_controls.desktop_preview_changed.connect(world.apply_desktop_preview)
	view.subtitle_appearance_changed.connect(_refresh_subtitles)
	view.environment_changed.connect(change_environment)
	world.screen_move_started.connect(view.disable_screen_follow)

func _screen_move_started() -> void:
	if not world.settings.follow_screen: return
	world.settings.follow_screen = false
	world.settings.save()

func _adjust_screen_offset(offset: Vector3) -> void:
	if screen_mounted or projection_mode != VideoProjection.Mode.SCREEN: return
	world.screen.translate_object_local(offset)

func reset_video() -> void:
	projection_overridden = false
	stereo_overridden = false
	projection_mode = VideoProjection.Mode.SCREEN
	world.set_panoramic(false)
	resize()

func open_stream(source: Dictionary, session: PlaybackSession, seeking: bool) -> void:
	if not seeking: _apply_video_presentation(source, session)
	for stream in source.get("MediaStreams", []):
		if stream.get("Type", "") == "Video":
			video_size = Vector2i(int(stream.get("Width", 1920)), int(stream.get("Height", 1080)))
	if not seeking: resize()

func _apply_video_presentation(source: Dictionary, session: PlaybackSession) -> void:
	var vr180 := VideoProjection.has_vr180_name(source, session.item)
	var stereo := Stereo.detected_mode(source)
	if stereo < 0 and vr180: stereo = Stereo.Mode.FULL_SBS
	var projection := VideoProjection.Mode.EQUIRECTANGULAR_180 if vr180 else VideoProjection.detect(source)
	if stereo < 0 and projection == VideoProjection.Mode.SCREEN:
		var preferences := world.settings.library_preferences(session.library_id)
		stereo = preferences.stereo
		projection = preferences.projection
	if not stereo_overridden: mode = stereo as Stereo.Mode if stereo >= 0 else Stereo.Mode.MONO
	if not projection_overridden:
		projection_mode = projection
		world.set_panoramic(projection_mode != VideoProjection.Mode.SCREEN, VideoProjection.horizontal_angle(projection_mode))

func resize() -> void:
	var panoramic := projection_mode != VideoProjection.Mode.SCREEN
	var aspect_ratio := 16.0 / 9.0 if panoramic else Stereo.aspect(video_size.x, video_size.y, mode)
	var fixed_screen := world.active_room != null and not panoramic
	if not panoramic: _update_screen_mount(fixed_screen)
	var dimensions := Vector2(world.settings.width, world.settings.width / aspect_ratio)
	var visible_fraction := Vector2.ONE
	if panoramic: dimensions = Vector2(3.6, 3.6 / aspect_ratio)
	elif fixed_screen:
		var room := world.active_room
		dimensions = room.video_size(aspect_ratio) if world.settings.fixed_screen_mode == "fit" else room.screen_size
		if world.settings.fixed_screen_mode == "zoom":
			var ratio := room.screen_size.aspect() / aspect_ratio
			visible_fraction = Vector2(minf(1.0, ratio), minf(1.0, 1.0 / ratio))
		aspect_ratio = dimensions.aspect()
		if world.screen_lighting != null: world.screen_lighting.set_light_source(dimensions)
	var curvature := 0.0 if fixed_screen or panoramic else world.settings.curvature
	world.screen.mesh = null if panoramic else Stereo.mesh(dimensions.x, aspect_ratio, curvature)
	material.set_shader_parameter("visible_fraction", visible_fraction)
	material.set_shader_parameter("stereo", mode != Stereo.Mode.MONO)
	material.set_shader_parameter("top_bottom", Stereo.is_top_bottom(mode))
	world.player_overlay.fit_screen(dimensions.x, aspect_ratio, curvature)
	world.player_loading.fit_screen(dimensions.x, curvature)
	world.skip_screen_size = Vector3(dimensions.x, aspect_ratio, curvature)
	_refresh_subtitles()

func _update_screen_mount(fixed_screen: bool) -> void:
	if fixed_screen:
		if not screen_mounted: floating_transform = world.screen.global_transform
		world.screen.global_transform = world.active_room.projection_transform()
	elif screen_mounted:
		world.screen.global_transform = floating_transform
	screen_mounted = fixed_screen

func _refresh_subtitles() -> void:
	subtitle_overlay.fit_screen(world.skip_screen_size, world.settings)

func select_projection(value: int) -> void:
	projection_mode = value
	projection_overridden = true
	world.set_panoramic(value != VideoProjection.Mode.SCREEN, VideoProjection.horizontal_angle(projection_mode))
	resize()

func select_stereo(value: int) -> void:
	mode = value
	stereo_overridden = true
	resize()

func change_environment() -> void:
	world.apply_environment()
	resize()

func recenter() -> void:
	world.panel.global_transform = world.camera.global_transform
	world.panel.position += -world.camera.global_basis.z * 2.7
	recenter_video()

func recenter_video() -> void:
	world.stop_screen_move()
	recentered_view = world.camera.global_transform
	world.screen.global_basis = world.camera.global_basis
	world.recenter_room(recentered_view)
	world.panorama.global_position = world.camera.global_position
	world.panorama.global_rotation = Vector3(0.0, world.camera.global_rotation.y, 0.0)
	resize()
	position_screen()
	world.position_playback_controls()

func position_screen() -> void:
	var offset := Vector3(0.0, world.settings.screen_height_offset(), -world.settings.distance)
	if screen_mounted: floating_transform = recentered_view.translated_local(offset)
	if projection_mode != VideoProjection.Mode.SCREEN:
		world.screen.global_position = world.camera.global_position - world.screen.global_basis.z * 3.0
	elif not screen_mounted:
		world.screen.global_position = world.camera.global_position + world.screen.global_basis * offset

func update_follow() -> void:
	if not world.settings.follow_screen or world.settings.environment not in ["Void", "Passthrough"]: return
	if projection_mode != VideoProjection.Mode.SCREEN: return
	world.screen.global_basis = world.camera.global_basis
	position_screen()
