extends RefCounted

# Longitudinal position, lateral center, half width and half depth in millimeters.
const SECTIONS := [
	Vector4(-78, 14, 0, 0), Vector4(-76, 14, 12, 9), Vector4(-72, 14, 20, 14),
	Vector4(-66, 14, 27, 17), Vector4(-58, 14, 33, 19), Vector4(-48, 14, 36, 20),
	Vector4(-38, 13.5, 36.5, 20), Vector4(-28, 11, 36, 20), Vector4(-19, 7, 34, 20),
	Vector4(-13, 2, 30, 19.5), Vector4(-9, -3, 26, 19), Vector4(-5, -8, 22, 18.5),
	Vector4(1, -11.5, 19.5, 18), Vector4(8, -13.5, 18.5, 18), Vector4(22, -16.5, 18, 18),
	Vector4(42, -21, 17, 17.5), Vector4(55, -23.5, 16.5, 16.5), Vector4(61, -24, 15.5, 15),
	Vector4(67, -24, 12, 12), Vector4(71, -23.5, 7, 8), Vector4(73, -23.5, 0, 0)
]
const SIDES := 64
const STEPS := 4
const FACE_CENTER := Vector2(14, -41)
const LIGHT := Vector3(-0.45, 0.74, -0.5)

static var meshes: Dictionary[int, ArrayMesh] = {}

static func build(side: int, material: Material) -> ArrayMesh:
	if meshes.has(side): return meshes[side]
	var vertices := PackedVector3Array()
	var rows := (SECTIONS.size() - 1) * STEPS + 1
	for row in rows:
		var section := _section(row)
		for index in SIDES:
			vertices.append(_point(section, TAU * index / SIDES, side))
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in rows:
		for index in SIDES:
			var a := row * SIDES + index
			var b := row * SIDES + (index + 1) % SIDES
			var previous := row * SIDES + (index + SIDES - 1) % SIDES
			var across := vertices[b] - vertices[previous]
			var along := vertices[mini(a + SIDES, vertices.size() - 1)] - vertices[maxi(a - SIDES, 0)]
			var normal := across.cross(along).normalized() * side
			if row == 0: normal = Vector3.FORWARD
			if row == rows - 1: normal = Vector3.BACK
			surface.set_color(_shade(vertices[a], normal, side))
			surface.add_vertex(vertices[a] * 0.001)
			if row == 0: continue
			if side < 0:
				var swap := a
				a = b
				b = swap
			for vertex in [a, b, a - SIDES, b, b - SIDES, a - SIDES]: surface.add_index(vertex)
	surface.set_material(material)
	meshes[side] = surface.commit()
	return meshes[side]

static func _section(row: int) -> Vector4:
	var index := floori(float(row) / STEPS)
	var last := SECTIONS.size() - 1
	var start: Vector4 = SECTIONS[index]
	var end: Vector4 = SECTIONS[mini(index + 1, last)]
	return start.cubic_interpolate(end, SECTIONS[maxi(index - 1, 0)], SECTIONS[mini(index + 2, last)], float(row % STEPS) / STEPS)

static func _point(section: Vector4, angle: float, side: int) -> Vector3:
	var z := section.x
	var x := section.y + section.z * cos(angle)
	var radius := Vector2(x, z).distance_to(FACE_CENTER)
	var y := sin(angle) * section.w - 8.0 * smoothstep(-21, 60, z)
	var lip := smoothstep(-10, 34, x) * (1.0 - smoothstep(-12, 0, z))
	y = lerpf(y, 8.0 + y * 0.6, lip)
	if y > 0.0:
		var face := (1.0 - smoothstep(26.0, 37.0, radius)) * smoothstep(5.0, 12.0, y)
		y = lerpf(y, 20 + smoothstep(24.0, 30.0, radius) * 1.5, face)
	return Vector3(x * side, y, z)

static func _shade(vertex: Vector3, normal: Vector3, side: int) -> Color:
	var light := normal.dot(LIGHT)
	var rim := pow(absf(normal.dot(Vector3(-0.82, 0.48, -0.29))), 12)
	var edge := pow(1.0 - absf(normal.y), 4)
	var brightness := 0.66 + 0.29 * light + 0.82 * rim + 0.62 * edge
	var neck := Vector2(vertex.x * side, vertex.z).distance_to(Vector2(15, 0))
	brightness -= 0.17 * (1.0 - smoothstep(0, 21, neck))
	return Color("2c2d31") * Color(brightness, brightness, brightness)
