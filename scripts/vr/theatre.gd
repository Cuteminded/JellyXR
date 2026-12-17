extends "res://scripts/vr/auditorium.gd"

const FLOOR := -2.35
const NAVY := Color("1c253a")
const WOOD := Color("54322a")

func _furnish(g: RoomMesh) -> void:
	screen_size = Vector2(11.4, 5.5)
	screen_position = Vector3(0, 1.3, -11.3)
	_rows(g)
	_stage(g)
	_walls(g)
	g.box(Vector3(0, 1.4, -12), Vector3(18, 8, 0.3), Color("08080e"))
	g.box(Vector3(0, 1.4, 10), Vector3(18, 8, 0.3), NAVY)
	g.box(Vector3(0, 5.45, -1), Vector3(18, 0.2, 22), Color("303247"))
	g.box(Vector3(0, FLOOR - 0.1, -1), Vector3(18, 0.2, 22), Color("421729"), Finish.CARPET)

func _stage(g: RoomMesh) -> void:
	for step in 3:
		var y := FLOOR + 0.24 * (step + 1)
		var front := -8.3 - step * 0.43
		for i in range(-24, 24):
			var x := i * 0.36
			var left := Vector3(x, y, front - x * x * 0.012)
			var right := Vector3(x + 0.36, y, front - pow(x + 0.36, 2) * 0.012)
			g.quad(left, right, Vector3(right.x, y, -12), Vector3(x, y, -12), WOOD, Finish.WOOD)
			g.quad(left, right, right + Vector3.DOWN * 0.24, left + Vector3.DOWN * 0.24, WOOD.darkened(0.45), Finish.WOOD, WOOD.darkened(0.7))
			g.quad(left + Vector3.BACK * 0.005, right + Vector3.BACK * 0.005, right + Vector3(0, -0.027, 0.005), left + Vector3(0, -0.027, 0.005), BRASS)
		for x in [-3, 3]: _step_light(g, Vector3(x, y - 0.13, front - x * x * 0.012 + 0.03))
	for side: int in [-1, 1]:
		_curtain(g, side, -11.0, 5.91, 2.12, -1.61, 6.35)
		for i in 3:
			var x: float = side * (8.08 + i * 0.17)
			g.box(Vector3(x, 1.49, -10.97), Vector3(0.045, 6.2 + i * 0.31, 0.05), BRASS)
	for i in range(-60, 60):
		var x := (i + 0.5) * 0.134
		g.box(Vector3(x, 4.62, -10.93 + 0.04 * sin(i * 1.5)), Vector3(0.135, 0.55 + 0.075 * cos(i * 1.5), 0.2), VELVET.darkened(0.38 + 0.3 * sin(i * 1.5)), Finish.FABRIC)
	for i in 3:
		g.box(Vector3(0, 4.94 + i * 0.15, -10.83), Vector3(16.6 + i * 0.3, 0.04, 0.06), BRASS)

func _walls(g: RoomMesh) -> void:
	for side: int in [-1, 1]:
		for i in 7:
			var z := -9.5 + i * 3.0
			for j in range(-2, 3):
				var height := 4.65 - absi(j) * 0.42
				g.box(Vector3(side * 8.62, height * 0.5 - 0.38, z + j * 0.56), Vector3(0.23, height, 0.54), Color("334463"), Finish.FABRIC)
				g.box(Vector3(side * 8.49, height - 0.38, z + j * 0.56), Vector3(0.05, 0.035, 0.54), BRASS)
			g.glow(Vector3(side * 8.47, -0.23, z), Vector3.BACK * 3.8, Vector3.UP * 3, Color("2c93d3"))
			_sconce(g, side, z)
		for y in [-0.45, -0.34, 4.78]:
			g.box(Vector3(side * 8.52, y, -1), Vector3(0.38, 0.045, 22), BRASS)
		for i in 4:
			g.box(Vector3(side * (8.4 - i * 0.24), 4.97 + i * 0.1, -1), Vector3(0.32, 0.21, 22), NAVY)
		g.glow(Vector3(side * 7.47, 5.29, -1), Vector3.RIGHT * 2.1, Vector3.BACK * 40, Color("259ed2"))
		g.box(Vector3(side * 8.9, 1.4, -1), Vector3(0.2, 8, 22), NAVY)
	for col in range(-5, 6):
		g.box(Vector3(col * 1.5, 2, 9.77), Vector3(1.42, 4, 0.12), Color("313956"), Finish.FABRIC)
		g.box(Vector3(col * 1.5, 4, 9.68), Vector3(1.42, 0.03, 0.06), BRASS)
		if col % 3 == 0:
			g.box(Vector3(col * 1.5, 2.25, 9.63), Vector3(0.12, 1.04, 0.06), LIGHT)
			g.glow(Vector3(col * 1.5, 2.25, 9.56), Vector3.RIGHT * 3, Vector3.UP * 4, Color("ae5623"))
	for z in [-9, -4, 1, 6]:
		g.box(Vector3(0, 5.17, z), Vector3(17, 0.28, 0.46), NAVY)
		g.box(Vector3(0, 5.02, z), Vector3(17, 0.025, 0.14), BRASS)

func _sconce(g: RoomMesh, side: int, z: float) -> void:
	var center := Vector3(side * 8.34, 1.5, z)
	g.glow(center, Vector3.BACK * 3.9, Vector3.UP * 5, Color("914221"))
	for j in range(-1, 2):
		var p := center + Vector3(-side * 0.06, 0.36 - abs(j) * 0.14, j * 0.21)
		var rot := Basis(Vector3.RIGHT, j * 0.36)
		g.cylinder(p, 0.065, 0.155, 0.83, Color("ffd792"), rot, 1, 6)
		g.cylinder(p + rot.y * 0.41, 0.16, 0.16, 0.045, BRASS, rot, 1, 6)
	g.cylinder(center, 0.07, 0.18, 0.36, BRASS)
	g.glow(center + Vector3(-side * 0.28, 0.32, 0), Vector3.BACK * 2.2, Vector3.UP * 2.7, Color("994925"))

func _rows(g: RoomMesh) -> void:
	var chairs: Array[Transform3D] = []
	for row in 6:
		var z := row * 1.57
		var y := -1.32 + row * 0.21
		g.box(Vector3(0, y - 0.63, z), Vector3(15, 1.26, 1.57), Color("40182b"), Finish.CARPET)
		for col in range(-6, 7):
			chairs.append(Transform3D(Basis.IDENTITY, Vector3(col * 1.08, y, z)))
	for side: int in [-1, 1]:
		g.box(Vector3(side * 4.26, -2.20, -2.67), Vector3(5.8, 0.32, 1.53), Color("391321"), Finish.CARPET)
		for col in range(2, 7):
			chairs.append(Transform3D(Basis(Vector3.UP, side * 0.14), Vector3(side * col * 1.03, -2.04, -2.67)))
	_seats(chairs, VELVET)
