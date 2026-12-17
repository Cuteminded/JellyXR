class_name ViewingRoom
extends Node3D

const Finish := RoomMesh.Finish

var screen_size: Vector2
var screen_position: Vector3
var screen_frame: MeshInstance3D
var room_material := ShaderMaterial.new()
var glow_material := ShaderMaterial.new()

static func create(environment: String) -> ViewingRoom:
	match environment:
		"Theatre": return load("res://scripts/vr/theatre.gd").new()
		"Cinema": return load("res://scripts/vr/cinema.gd").new()
		"Living Room": return load("res://scripts/vr/living_room.gd").new()
	push_error("Unknown viewing room: " + environment)
	return null

func build() -> void:
	room_material.shader = preload("res://shaders/room.gdshader")
	glow_material.shader = preload("res://shaders/room_glow.gdshader")
	var geometry := RoomMesh.new()
	# Build foreground objects first so depth testing skips hidden wall and floor pixels.
	_furnish(geometry)
	geometry.commit(self)
	screen_frame = MeshInstance3D.new()
	screen_frame.name = "ScreenFrame"
	var frame := StandardMaterial3D.new()
	frame.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	frame.albedo_color = Color("050509")
	frame.cull_mode = BaseMaterial3D.CULL_DISABLED
	screen_frame.material_override = frame
	screen_frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var size := screen_size * 1.015
	screen_frame.mesh = Stereo.mesh(size.x, size.aspect(), 0.0)
	screen_frame.position = screen_position + Vector3.FORWARD * 0.02
	add_child(screen_frame)

func set_lighting(level: float) -> void:
	room_material.set_shader_parameter("light_level", level)
	glow_material.set_shader_parameter("light_level", level)

func _furnish(_geometry: RoomMesh) -> void:
	pass

static func recentered_transform(viewer: Transform3D, previous := Transform3D.IDENTITY) -> Transform3D:
	var forward := -viewer.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.001: return previous
	return Transform3D(Basis.looking_at(forward.normalized(), Vector3.UP), viewer.origin)

func projection_transform() -> Transform3D:
	return global_transform * Transform3D(Basis.IDENTITY, screen_position)

func video_size(aspect_ratio: float) -> Vector2:
	var width := minf(screen_size.x, screen_size.y * aspect_ratio)
	return Vector2(width, width / aspect_ratio)
