extends RefCounted

const BODY := [
	[Vector3(8, 24, -32), Vector3(31, 0, 31)],
	[Vector3(8, 24, -32), Vector3(33, 0, 33)],
	[Vector3(8, 23, -32), Vector3(34, 0, 34)],
	[Vector3(8, 20, -32), Vector3(34.5, 0, 34.5)],
	[Vector3(7, 15, -30.5), Vector3(34, 2, 34.5)],
	[Vector3(5, 12, -28), Vector3(32, 3.5, 34)],
	[Vector3(2, 9, -24), Vector3(29, 5.5, 32)],
	[Vector3(-2, 6.5, -18), Vector3(25, 7, 29)],
	[Vector3(-5.5, 4, -11), Vector3(21, 8, 26)],
	[Vector3(-8.5, 0, -3), Vector3(18, 10, 22)],
	[Vector3(-10, -5, 5), Vector3(17, 12, 18)],
	[Vector3(-11, -11, 14), Vector3(17, 14, 14)],
	[Vector3(-13, -20, 26), Vector3(17.5, 15.5, 12)],
	[Vector3(-15, -30, 39), Vector3(16, 14, 11)],
	[Vector3(-15.5, -35, 44), Vector3(13.5, 12, 9.5)],
	[Vector3(-16, -38, 48), Vector3(9, 8, 6)],
	[Vector3(-16, -39.5, 50), Vector3(4, 3.5, 2.5)],
	[Vector3(-16, -40, 50.5), Vector3.ZERO]
]
const TRIGGER := [
	[Vector3(4, 14, -52), Vector3(9, 0, 10)],
	[Vector3(4, 7, -50), Vector3(10, 0, 10)],
	[Vector3(4, -1, -46), Vector3(10, 0, 9)],
	[Vector3(4, -8, -44), Vector3(9, 0, 8)],
	[Vector3(4, -14, -46), Vector3(8, 0, 7.5)],
	[Vector3(4, -16, -47), Vector3(7, 0, 6)],
	[Vector3(4, -17, -48), Vector3(5, 0, 4)],
	[Vector3(4, -17.5, -48), Vector3.ZERO]
]
const STEPS := 3
const LIGHT := Vector3(-0.45, 0.74, -0.5)

static var meshes: Dictionary[int, ArrayMesh] = {}

static func build(side: int, material: Material) -> ArrayMesh:
	if meshes.has(side): return meshes[side]
	meshes[side] = _loft(BODY, 56, side, Color("373940"), material)
	return meshes[side]

static func trigger(side: int, material: Material) -> ArrayMesh:
	return _loft(TRIGGER, 28, side, Color("474950"), material)

static func _loft(rings: Array, sides: int, side: int, color: Color, material: Material) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	var rows := (rings.size() - 1) * STEPS + 1
	var vertices := _vertices(rings, rows, sides, side)
	var tip_normal := (rings[-2][0] as Vector3).direction_to(rings.back()[0])
	tip_normal.x *= side
	for row in rows:
		for index in sides:
			var a := row * sides + index
			var b := row * sides + (index + 1) % sides
			var previous := row * sides + (index + sides - 1) % sides
			var across := vertices[b] - vertices[previous]
			var along := vertices[mini(row + 1, rows - 1) * sides + index] - vertices[maxi(row - 1, 0) * sides + index]
			var normal := across.cross(along).normalized() * side
			if row == rows - 1: normal = tip_normal
			surface.set_color(_shade(color, normal))
			surface.add_vertex(vertices[a] * 0.001)
			if row == 0: continue
			if side < 0:
				var swap := a
				a = b
				b = swap
			for vertex in [a, b, a - sides, b, b - sides, a - sides]: surface.add_index(vertex)
	return surface.commit()

static func _vertices(rings: Array, rows: int, sides: int, side: int) -> PackedVector3Array:
	var vertices := PackedVector3Array()
	for row in rows:
		var center := _sample(rings, row, 0)
		var extent := _sample(rings, row, 1)
		for index in sides:
			var angle := TAU * index / sides
			var point := center + extent * Vector3(cos(angle), sin(angle), sin(angle))
			vertices.append(Vector3(point.x * side, point.y, point.z))
	return vertices

static func _sample(rings: Array, row: int, field: int) -> Vector3:
	var index := floori(float(row) / STEPS)
	var last := rings.size() - 1
	var start: Vector3 = rings[index][field]
	var end: Vector3 = rings[mini(index + 1, last)][field]
	return start.cubic_interpolate(end, rings[maxi(index - 1, 0)][field], rings[mini(index + 2, last)][field], float(row % STEPS) / STEPS)

static func _shade(color: Color, normal: Vector3) -> Color:
	var light := normal.dot(LIGHT)
	var shine := pow(maxf(0, normal.dot(Vector3(-0.74, 0.63, -0.23))), 16)
	var edge := pow(1.0 - absf(normal.y), 4)
	return color.darkened(0.27 - 0.32 * light - 0.62 * shine - 0.33 * edge)
