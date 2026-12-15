extends Node3D

const Shell := preload("res://scripts/vr/controller_shell.gd")
const FACE := Color("0a0b0e")
const RUBBER := Color("1b1c20")
const SIDES := 28

var material := StandardMaterial3D.new()

func _init(hand: StringName, profile: String) -> void:
	name = "GenericController"
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var left := hand == &"left_hand"
	var side := 1 if left else -1
	var frame := profile == ControllerBindings.STEAM_FRAME_PROFILE
	_build_body(side)
	if frame:
		_build_frame_buttons(left)
	else:
		_stick(Vector3(8 * side, 20, -54))
		_button("Y" if left else "B", Vector3(23 * side, 20, -39))
		_button("X" if left else "A", Vector3(8 * side, 20, -31))
		_logo_button(side)

func _build_body(side: int) -> void:
	_part("Shell", Vector3.ZERO, Shell.build(side, material))
	var grip := _disc("button_grip", Vector3(6 * side, 1, 5), 7.5, 11, Color("38393e"), 2)
	grip.rotation_degrees = Vector3(0, -17 * side, -87 * side)
	grip.scale.z = 1.2

func _logo_button(side: int) -> void:
	var center := Vector3(-6 * side, 20.25, -35)
	_disc("System", center, 6, 1.4, FACE)
	var logo := QuadMesh.new()
	logo.size = Vector2.ONE * 0.0105
	var ink := StandardMaterial3D.new()
	ink.albedo_texture = preload("res://assets/logo/jellyxr-logo-transparent-crop.png")
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	logo.material = ink
	_part("JXR", center + Vector3.UP * 0.85, logo).rotation_degrees.x = -90

func _build_frame_buttons(left: bool) -> void:
	var bumper := _disc("button_bumper", Vector3(14 if left else -14, 11, -76), 6, 6, Color("38393e"), 2)
	bumper.rotation_degrees.x = -60
	bumper.scale.x = 2.4
	_stick(Vector3(29 if left else -29, 20, -36))
	if left:
		_button("View", Vector3(23, 20, -55))
		for direction in ControllerBindings.DPAD_DIRECTIONS:
			var axis: Vector2 = ControllerBindings.DPAD_DIRECTIONS[direction]
			var center := Vector3(4 + axis.x * 8, 20, -42 + axis.y * 8)
			_disc(direction, center, 5.3, 5, RUBBER, 1)
	else:
		_button("Y", Vector3(-5, 20, -55))
		_button("X", Vector3(-16, 20, -44))
		_button("B", Vector3(6, 20, -44))
		_button("A", Vector3(-5, 20, -33))

func _stick(center: Vector3) -> void:
	_disc("Socket", center, 8.2, 3, FACE, 1.5)
	_disc("Stem", center + Vector3.UP * 5, 5, 10, RUBBER)
	_disc("thumbstick", center + Vector3.UP * 10, 7.5, 5, FACE, 1.5)
	_disc("ThumbRest", center + Vector3.UP * 12.5, 6.2, 0.5, RUBBER)

func _button(title: String, center: Vector3) -> void:
	var radius := 5.8
	var height := 3.2
	_disc("Socket" + title, center - Vector3.UP, radius + 0.5, 2.8, FACE)
	_disc("button_" + title.to_lower(), center + Vector3.UP * (height - 2), radius, 4, RUBBER, 1.9)
	var label := TextMesh.new()
	label.text = "=" if title == "View" else title
	label.font_size = 32
	label.pixel_size = 0.00023
	label.depth = 0.0002
	label.material = StandardMaterial3D.new()
	label.material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var letter := _part("Letter" + title, center + Vector3.UP * (height + 0.2), label)
	letter.rotation_degrees.x = -90

# Dimensions are in millimeters. The rounded rim keeps the silhouette smooth in the flat preview.
func _disc(title: String, center: Vector3, radius: float, height: float, color: Color, bevel := 0.5) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	bevel = minf(bevel, height * 0.5)
	for ring in 10:
		var top := ring >= 5
		var angle := (ring % 5) * PI / 8.0 - (0.0 if top else PI / 2)
		var y := (height * 0.5 - bevel) * (1 if top else -1) + bevel * sin(angle)
		var extent := radius - bevel + bevel * cos(angle)
		for index in SIDES:
			var radial := Vector3(cos(TAU * index / SIDES), 0, sin(TAU * index / SIDES))
			var normal := radial * cos(angle) + Vector3.UP * sin(angle)
			surface.set_color(color.darkened(0.24 - 0.22 * normal.dot(Vector3(-0.4, 0.8, -0.4))))
			surface.add_vertex((radial * extent + Vector3.UP * y) * 0.001)
			if ring == 0: continue
			var a := (ring - 1) * SIDES + index
			var b := (ring - 1) * SIDES + (index + 1) % SIDES
			for vertex in [a, b, a + SIDES, b, b + SIDES, a + SIDES]: surface.add_index(vertex)
	for index in range(1, SIDES - 1):
		var last := 9 * SIDES
		for vertex in [0, index + 1, index, last, last + index, last + index + 1]: surface.add_index(vertex)
	surface.set_material(material)
	return _part(title, center, surface.commit())

func _part(title: String, center: Vector3, mesh: Mesh) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = title
	part.position = center * 0.001
	part.mesh = mesh
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part
