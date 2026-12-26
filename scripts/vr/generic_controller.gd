extends Node3D

const Shell := preload("res://scripts/vr/controller_shell.gd")
const FACE := Color("0a0b0e")
const RUBBER := Color("30323a")
const DECK := 24.0
const STICK_CAP := [
	Vector3(4, -2.5, -85), Vector3(6, -2.1, -65), Vector3(7.2, -1.5, -43),
	Vector3(7.8, -0.6, -15), Vector3(7.8, 0.6, 12), Vector3(7.4, 1.5, 40),
	Vector3(6.7, 2, 75), Vector3(6, 2.1, 105), Vector3(5.2, 1.8, 145),
	Vector3(4.5, 1.3, 135), Vector3(3.2, 0.9, 115), Vector3(1, 0.7, 90)
]
const PLATE := [
	Vector3(32, -1, 0), Vector3(32, -0.3, 12), Vector3(31.7, 0.15, 50),
	Vector3(31.2, 0.3, 72), Vector3(30.8, 0.3, 88), Vector3(29, 0.3, 78)
]

var material := StandardMaterial3D.new()
var grip_offset: Transform3D
var aim_offset: Transform3D

func _init(hand: StringName, profile: String) -> void:
	name = "GenericController"
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var left := hand == &"left_hand"
	var side := 1 if left else -1
	grip_offset = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-55), deg_to_rad(10 * side), 0)), Vector3(0, -0.012, -0.013))
	var grip_origin := Vector3(0, 0.03, 0.09).rotated(Vector3.RIGHT, deg_to_rad(38))
	aim_offset = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(58)), grip_origin) * grip_offset
	_build_body(side)
	if profile == ControllerBindings.STEAM_FRAME_PROFILE:
		_build_frame_buttons(left)
	else:
		_stick(Vector3(-5 * side, DECK, -39))
		_button("Y" if left else "B", Vector3(15 * side, DECK, -35))
		_button("X" if left else "A", Vector3(5 * side, DECK, -20.5))
		_logo_button(side)
		_accent(side)

func apply_pose(pose: Transform3D, use_aim: bool) -> void:
	transform = pose * (aim_offset if use_aim else grip_offset)

func _build_body(side: int) -> void:
	_part("Shell", Vector3.ZERO, Shell.build(side, material))
	_part("Trigger", Vector3.ZERO, Shell.trigger(side, material))
	var center := Vector3(8 * side, DECK, -32)
	_disc("Trim", center - Vector3.UP, 32.6, 2.2, FACE, 0.6)
	_round_part("Faceplate", center, PLATE, Color("40424a"), 64)
	var grip := _disc("button_grip", Vector3(7 * side, -7, 6), 8, 13, Color("4a4b52"), 2.5)
	grip.rotation_degrees = Vector3(0, -8 * side, -87 * side)
	grip.scale.z = 1.42
	grip.rotate_x(deg_to_rad(32))

func _accent(side: int) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in 17:
		var t := index / 16.0
		var angle := lerpf(-0.4, 0.4, t) + (PI if side < 0 else 0.0)
		surface.set_color(Color("19cafa").lerp(Color("bb60ff"), t if side > 0 else 1.0 - t))
		for radius in [27.0, 28.0]:
			var point: Vector3 = Vector3(cos(angle), 0, sin(angle)) * radius
			surface.add_vertex(point * 0.001)
		if index == 0: continue
		var a := index * 2
		var b := a + 1
		for vertex in [a - 2, b - 2, a, a, b - 2, b]: surface.add_index(vertex)
	surface.set_material(material)
	_part("Accent", Vector3(8 * side, DECK + 0.45, -32), surface.commit())

func _logo_button(side: int) -> void:
	var center := Vector3(-11 * side, DECK + 0.7, -23)
	_disc("System", center, 6.4, 1.8, FACE, 0.8)
	var logo := QuadMesh.new()
	logo.size = Vector2.ONE * 0.0105
	var ink := StandardMaterial3D.new()
	ink.albedo_texture = preload("res://assets/logo/jellyxr-logo-transparent-crop.png")
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	logo.material = ink
	_part("JXR", center + Vector3.UP * 1.05, logo).rotation_degrees.x = -90

func _build_frame_buttons(left: bool) -> void:
	var bumper := _disc("button_bumper", Vector3(8 if left else -8, 18, -66), 6, 8, Color("4a4b52"), 2)
	bumper.rotation_degrees.x = -60
	bumper.scale.x = 2.1
	_stick(Vector3(24 if left else -24, DECK, -26))
	if left:
		_button("View", Vector3(16, DECK, -48))
		for direction in ControllerBindings.DPAD_DIRECTIONS:
			var axis: Vector2 = ControllerBindings.DPAD_DIRECTIONS[direction]
			var center := Vector3(-3 + axis.x * 8, DECK, -33 + axis.y * 8)
			_disc(direction, center, 5.3, 5, RUBBER, 1)
	else:
		_button("Y", Vector3(3, DECK, -47))
		_button("X", Vector3(-8, DECK, -36))
		_button("B", Vector3(14, DECK, -36))
		_button("A", Vector3(3, DECK, -25))

func _stick(center: Vector3) -> void:
	_disc("Socket", center, 9.2, 2, FACE, 0.8)
	_disc("Stem", center + Vector3.UP * 4, 4.2, 8, RUBBER)
	_round_part("thumbstick", center + Vector3.UP * 9, STICK_CAP, Color("3d3f45"), 40)

func _button(title: String, center: Vector3) -> void:
	var radius := 5.8
	var height := 3.2
	_disc("Socket" + title, center, radius + 0.7, 1.5, FACE)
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

func _disc(title: String, center: Vector3, radius: float, height: float, color: Color, bevel := 0.5) -> MeshInstance3D:
	var profile := []
	bevel = minf(bevel, height * 0.5)
	for ring in 10:
		var top := ring >= 5
		var angle := (ring % 5) * PI / 8.0 - (0.0 if top else PI / 2)
		var y := (height * 0.5 - bevel) * (1 if top else -1) + bevel * sin(angle)
		var extent := radius - bevel + bevel * cos(angle)
		profile.append(Vector3(extent, y, rad_to_deg(angle)))
	return _round_part(title, center, profile, color, 64 if radius > 30 else 28)

func _round_part(title: String, center: Vector3, profile: Array, color: Color, sides: int) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in profile.size():
		var section: Vector3 = profile[ring]
		var angle := deg_to_rad(section.z)
		for index in sides:
			var radial := Vector3(cos(TAU * index / sides), 0, sin(TAU * index / sides))
			var normal := radial * cos(angle) + Vector3.UP * sin(angle)
			surface.set_color(color.darkened(0.35 - 0.42 * normal.dot(Vector3(-0.45, 0.78, -0.42))))
			surface.add_vertex((radial * section.x + Vector3.UP * section.y) * 0.001)
			if ring == 0: continue
			var a := (ring - 1) * sides + index
			var b := (ring - 1) * sides + (index + 1) % sides
			for vertex in [a, b, a + sides, b, b + sides, a + sides]: surface.add_index(vertex)
	for index in range(1, sides - 1):
		var last := (profile.size() - 1) * sides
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
