extends "res://scripts/vr/auditorium.gd"

const PANEL := Color("29334a")
const WALL := Color("141925")
const FLOOR := Color("211e29")
const ROW_DEPTH := 1.65
const ROW_RISE := 0.385

func _furnish(g: RoomMesh) -> void:
	screen_size = Vector2(20.7, 9.0)
	screen_position = Vector3(0, 0.9, -17.5)
	_stadium(g)
	_ceiling(g)
	_side_walls(g)
	_back_wall(g)
	for side: int in [-1, 1]:
		for i in 7:
			var z := -11.2 - i * 0.86
			var x := side * (9.5 + i * 0.32)
			g.box(Vector3(x, -3.49, z), Vector3(0.44, 0.89, 0.92), WALL)
			g.box(Vector3(x - side * 0.24, -3.52, z), Vector3(0.04, 0.075, 0.16), LIGHT)
			g.glow(Vector3(x - side * 0.29, -3.52, z), Vector3.BACK * 1.35, Vector3.UP * 0.8, Color("f4883c"))
			g.box(Vector3(x - side * 1.28, -3.87, z), Vector3(2.15, 0.02, 0.05), Color("86664f"))
	g.box(Vector3(0, 1, -18.1), Vector3(26, 13, 0.32), Color("08090d"))
	g.box(Vector3(0, -3.98, -2.5), Vector3(26, 0.2, 31), FLOOR, Finish.FABRIC)
	g.box(Vector3(0, 7.28, -2.5), Vector3(26, 0.2, 31), WALL)
	g.box(Vector3(0, 1, 13), Vector3(26, 13, 0.2), WALL)

func _ceiling(g: RoomMesh) -> void:
	for i in 10:
		var z := -16.3 + i * 3.0
		g.box(Vector3(0, 6.85, z), Vector3(23.4, 0.38, 2.64), PANEL)
		g.box(Vector3(0, 6.96, z + 1.34), Vector3(22.8, 0.07, 0.045), Color("5784b7"))
		g.glow(Vector3(0, 6.64, z + 1.28), Vector3.RIGHT * 39, Vector3.BACK * 1.64, Color("4377a3"))

func _side_walls(g: RoomMesh) -> void:
	for side: int in [-1, 1]:
		for i in 10:
			var z := -16.35 + i * 3.04
			g.box(Vector3(side * 12.55, 1, z), Vector3(0.44, 11.9, 2.91), PANEL, Finish.FABRIC)
			g.box(Vector3(side * 12.24, 1, z - 1.4), Vector3(0.15, 11.9, 0.16), WALL)
			g.box(Vector3(side * 12.16, 1.6, z - 1.29), Vector3(0.06, 9.7, 0.045), Color("ebb073"))
			g.glow(Vector3(side * 12.13, 1.6, z - 1.29), Vector3.BACK * 2.38, Vector3.UP * 21, Color("d77532"))
			var y := 0.3 + i * 0.33
			g.box(Vector3(side * 12.04, y, z + 0.26), Vector3(0.38, 5.2, 2.03), Color("35435b"), Finish.FABRIC)
			if i % 2 == 0: _speaker(g, Vector3(side * 11.58, y + 0.32, z + 0.26), -side * 1.32)
		g.box(Vector3(side * 12.9, 1, -2.5), Vector3(0.2, 13, 31), WALL)

func _back_wall(g: RoomMesh) -> void:
	for i in range(-5, 6):
		g.box(Vector3(i * 2.1, 4.65, 12.72), Vector3(1.96, 4.4, 0.24), PANEL, Finish.FABRIC)
	for side in [-1, 1]:
		_speaker(g, Vector3(side * 5.1, 4.1, 12.25), PI)
	g.box(Vector3(0, 4.18, 12.48), Vector3(2.4, 0.92, 0.3), Color("070910"))
	g.cylinder(Vector3(0, 4.18, 12.28), 0.2, 0.2, 0.15, Color("8aacbe"), Basis(Vector3.RIGHT, PI / 2))
	g.glow(Vector3(0, 4.18, 12.12), Vector3.RIGHT * 2, Vector3.UP * 2, Color("769fc7"))

func _stadium(g: RoomMesh) -> void:
	var seats: Array[Transform3D] = []
	for row in range(-6, 8):
		var z := row * ROW_DEPTH
		var floor_y := -1.30 + row * ROW_RISE
		g.box(Vector3(0, floor_y - 0.42, z), Vector3(14.4, 0.84, ROW_DEPTH), FLOOR, Finish.FABRIC)
		for col in range(-6, 7):
			var x := col * 1.06
			var angle := x * 0.017
			seats.append(Transform3D(Basis(Vector3.UP, angle), Vector3(x, floor_y, z - x * x * 0.003)))
		for side: int in [-1, 1]:
			for step in 3:
				var p := Vector3(side * 8.44, floor_y + (step - 1) * ROW_RISE / 3.0, z + (step - 1) * ROW_DEPTH / 3.0)
				g.box(p + Vector3.DOWN * 0.22, Vector3(2.48, 0.44, ROW_DEPTH / 3.0), Color("383442"), Finish.FABRIC)
				g.box(p + Vector3(0, 0.002, 0.25), Vector3(2.25, 0.01, 0.03), Color("94704e"))
				if step == 1: _step_light(g, p + Vector3(side * 0.91, -0.065, 0.3))
			g.box(Vector3(side * 11.2, floor_y - 0.18, z), Vector3(3.04, 0.95, ROW_DEPTH), WALL)
			g.glow(Vector3(side * 9.66, floor_y + 0.12, z), Vector3.BACK, Vector3.UP * 0.56, Color("db7037"))
			g.box(Vector3(side * 9.64, floor_y + 0.12, z), Vector3(0.06, 0.065, 0.14), LIGHT)
	_seats(seats, Color("711329"))
