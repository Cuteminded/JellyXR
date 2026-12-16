extends Node

signal shown
signal failed(message: String)

const ScreenController = preload("res://scripts/vr/screen_controller.gd")

var display: ScreenController
var active := false
var loading := false
var item: Dictionary = {}
var sequence := PhotoSequence.new()
var photo_loader: PhotoView

func capture(page: Control, selected: Dictionary) -> void:
	sequence = PhotoSequence.new()
	for child in page.get_children():
		if child is LibraryView: sequence.capture(child, selected)

func open(selected: Dictionary, api: JellyfinClient, session: PlaybackSession) -> void:
	active = true
	item = selected
	display.material = ShaderMaterial.new()
	display.material.shader = preload("res://shaders/pc_video.gdshader")
	display.world.screen.material_override = display.material
	display.world.panorama.material_override = display.material
	display.stereo_overridden = false
	display.projection_overridden = false
	var loader := PhotoView.new()
	photo_loader = loader
	loader.api = api
	loader.item = item
	loader.photo_ready.connect(show_texture)
	loader.failed.connect(fail)
	add_child(loader)
	loading = true
	display.world.player_loading.show_photo_loading()
	var stereo := PhotoView.detected_stereo_mode(item)
	var projection := VideoProjection.detect({"Path": item.get("Path", item.get("Name", ""))})
	if stereo < 0 and projection == VideoProjection.Mode.SCREEN:
		var library_id := sequence.library_id
		if library_id.is_empty() and display.world.settings.has_library_playback_defaults():
			library_id = await session.resolve_library(str(item.Id), ["", "mixed", "homevideos", "photos", "musicvideos"])
			if not active or photo_loader != loader: return
		var preferences := display.world.settings.library_preferences(library_id)
		stereo = preferences.stereo
		projection = preferences.projection
	display.mode = stereo as Stereo.Mode if stereo >= 0 else Stereo.Mode.MONO
	display.projection_mode = projection
	display.world.screen.show()
	display.resize()
	loader._load()

func step(direction: int, api: JellyfinClient, same_page: Callable) -> Dictionary:
	if not active or sequence.busy: return {}
	var current := photo_loader
	display.world.player_overlay.set_photo_navigation(false, false)
	loading = true
	display.world.player_loading.show_photo_loading()
	var result := await sequence.step(direction, api, func(): return active and current == photo_loader and same_page.call())
	if not active or current != photo_loader: return {}
	loading = false
	display.world.player_loading.hide()
	update_navigation()
	if result.has("error"): display.world.player_overlay.tooltip.text = result.error
	return result.get("item", {})

func update_navigation() -> void:
	display.world.player_overlay.set_photo_navigation(sequence.index > 0, sequence.can_next())

func show_texture(texture: Texture2D) -> void:
	if not active: return
	loading = false
	display.world.player_loading.hide()
	display.material.set_shader_parameter("video_texture", texture)
	display.video_size = Vector2i(texture.get_size())
	display.world.screen.show()
	display.world.set_panoramic(display.projection_mode != VideoProjection.Mode.SCREEN, VideoProjection.horizontal_angle(display.projection_mode))
	display.resize()
	shown.emit()

func fail(message: String) -> void:
	close()
	failed.emit(message + " Select the photo to try again.")

func close() -> void:
	if not active: return
	active = false
	loading = false
	display.world.player_loading.hide()
	display.world.screen.hide()
	item = {}
	if is_instance_valid(photo_loader):
		photo_loader.photo_ready.disconnect(show_texture)
		photo_loader.failed.disconnect(fail)
		remove_child(photo_loader)
		photo_loader.queue_free()
		photo_loader = null
	display.material = display.world.material
	display.world.screen.material_override = display.material
	display.world.panorama.material_override = display.material
	display.world.set_panoramic(false)
	display.world.player_overlay.set_photo_mode(false)
