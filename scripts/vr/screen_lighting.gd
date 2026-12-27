extends SubViewport

const SAMPLE_INTERVAL := 1.0 / 15.0
const ZONES := Vector2i(3, 2)

var samples := SubViewport.new()
var picture := MeshInstance3D.new()
var average := TextureRect.new()
var elapsed := 0.0
var room: ViewingRoom
var lit_shader: Shader = load("res://shaders/room_screen_lighting.gdshader")

func _init() -> void:
	size = ZONES
	disable_3d = true
	render_target_update_mode = UPDATE_DISABLED
	render_target_clear_mode = CLEAR_MODE_NEVER
	_build_sampler()
	average.texture = samples.get_texture()
	average.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	average.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	average.size = Vector2(ZONES)
	var shader := ShaderMaterial.new()
	shader.shader = load("res://shaders/screen_lighting.gdshader")
	average.material = shader
	add_child(average)

func _build_sampler() -> void:
	# Reuse the screen shader's colour conversion and stereo layout in an isolated view.
	samples.size = ZONES * 8
	samples.own_world_3d = true
	samples.render_target_update_mode = UPDATE_DISABLED
	add_child(samples)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	camera.position.z = 1.0
	samples.add_child(camera)
	var quad := QuadMesh.new()
	quad.size = Vector2(ZONES)
	picture.mesh = quad
	picture.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	samples.add_child(picture)

func start(target: ViewingRoom, source: ShaderMaterial, dimensions: Vector2, strength: float) -> void:
	picture.material_override = source
	room = target
	room.room_material.shader = lit_shader
	room.room_material.set_shader_parameter("screen_colours", get_texture())
	set_light_source(dimensions)
	set_strength(strength)
	render_target_update_mode = UPDATE_ALWAYS
	elapsed = SAMPLE_INTERVAL

func set_light_source(dimensions: Vector2) -> void:
	if room == null: return
	room.room_material.set_shader_parameter("world_to_screen", room.projection_transform().affine_inverse())
	room.room_material.set_shader_parameter("picture_size", dimensions)

func update_colours(delta: float) -> void:
	# Blend into the previous six colours between video samples.
	average.modulate.a = 1.0 if elapsed >= SAMPLE_INTERVAL else 1.0 - exp(-delta * 10.0)
	elapsed += delta
	if elapsed >= SAMPLE_INTERVAL:
		elapsed = fmod(elapsed, SAMPLE_INTERVAL)
		samples.render_target_update_mode = UPDATE_ONCE

func set_strength(strength: float) -> void:
	if room != null: room.room_material.set_shader_parameter("screen_strength", strength)

func stop() -> void:
	if room == null: return
	picture.material_override = null
	room.room_material.set_shader_parameter("screen_colours", null)
	room.room_material.shader = preload("res://shaders/room.gdshader")
	room = null
	render_target_update_mode = UPDATE_DISABLED
	samples.render_target_update_mode = UPDATE_DISABLED
