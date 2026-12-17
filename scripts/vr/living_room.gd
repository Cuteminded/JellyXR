extends ViewingRoom

const OAK := Color("663a24")
const WALNUT := Color("502d21")
const STONE := Color("463739")
const LINEN := Color("aa8776")
const BRONZE := Color("ba8051")
const AMBER := Color("e58338")
const BLACK := Color("101017")

var rng := RandomNumberGenerator.new()

func _furnish(g: RoomMesh) -> void:
	screen_size = Vector2(3.24, 1.8225)
	screen_position = Vector3(0, 0.32, -3.85)
	rng.seed = 734
	_seating(g)
	_table(g)
	_lamp(g)
	_shelves(g)
	_window(g)
	_tree(g, Vector3(2.22, -1.19, -3.39))
	_media_wall(g)
	_interior(g)

func _interior(g: RoomMesh) -> void:
	g.box(Vector3(0, -1.18, -1.29), Vector3(4.5, 0.03, 2.96), Color("907364"), Finish.FABRIC)
	for i in 12:
		g.box(Vector3(4.14, 0.4, -3.9 + i * 0.18), Vector3(0.13, 3.2, 0.12), OAK, Finish.WOOD)
	for i in 3:
		var x := 0.62 + (i - 1) * 1.32
		g.box(Vector3(x, 0.62, 3.06), Vector3(1.09, 1.55, 0.08), BRONZE)
		g.box(Vector3(x, 0.62, 3.01), Vector3(1.04, 1.5, 0.04), Color("312634"))
		for j in 4:
			var size := 0.45 - j * 0.08
			var tint := [Color("ad6740"), Color("d79963"), Color("544358"), Color("1d2232")]
			g.cylinder(Vector3(x, 0.6 - j * 0.095, 2.975 - 0.018 * j), size, size, 0.015, tint[j], Basis(Vector3.RIGHT, PI / 2))
		g.glow(Vector3(x, 1.41, 2.9), Vector3.RIGHT * 1.95, Vector3.UP * 3.5, Color("7a4222"))
	g.box(Vector3(0.6, -0.68, 2.88), Vector3(5, 0.93, 0.44), WALNUT, Finish.WOOD)
	g.box(Vector3(0.6, -0.2, 2.86), Vector3(5.1, 0.06, 0.54), OAK, Finish.WOOD)
	g.box(Vector3(0.7, -1.26, -0.5), Vector3(7.5, 0.12, 7.6), WALNUT, Finish.WOOD)
	g.box(Vector3(0.7, 2.08, -0.5), Vector3(7.5, 0.14, 7.6), Color("99806b"))
	g.box(Vector3(0.88, 0.39, 3.2), Vector3(7.5, 3.3, 0.18), STONE, Finish.STONE)
	g.box(Vector3(4.3, 0.39, -0.5), Vector3(0.2, 3.3, 7.6), Color("77564a"), Finish.WOOD)

func _media_wall(g: RoomMesh) -> void:
	for side in [-1, 1]:
		for i in 7:
			g.box(Vector3(side * (2.03 + i * 0.115), 0.4, -4.076), Vector3(3.2, 0.105, 0.06), OAK, Finish.WOOD, Basis(Vector3.BACK, PI / 2))
		g.glow(Vector3(side * 1.97, 0.55, -3.97), Vector3.RIGHT * 0.77, Vector3.UP * 5, Color("9b5022"))
	g.box(Vector3(0, 1.91, -3.99), Vector3(5.55, 0.12, 0.38), WALNUT, Finish.WOOD)
	g.glow(Vector3(0, 1.87, -3.96), Vector3.RIGHT * 11, Vector3.UP * 1.46, AMBER)
	g.box(Vector3(0, 0.32, -3.932), Vector3(3.33, 1.91, 0.095), BLACK)
	g.box(Vector3(0, -0.926, -3.77), Vector3(4.24, 0.32, 0.43), WALNUT, Finish.WOOD)
	for i in range(-2, 3):
		g.box(Vector3(i * 0.838, -0.925, -3.54), Vector3(0.831, 0.292, 0.035), OAK, Finish.WOOD)
	g.glow(Vector3(0, -1.187, -3.64), Vector3.RIGHT * 6.7, Vector3.BACK * 1.7, Color("a85f2b"))
	g.cushion(Vector3(0, -0.707, -3.7), Vector3(1.26, 0.115, 0.17), 0.024, Color("232026"))
	for side in [-1, 1]:
		g.cushion(Vector3(side * 1.81, -0.58, -3.74), Vector3(0.23, 0.37, 0.22), 0.024, Color("1a191e"))
	g.box(Vector3(0, 0.39, -4.08), Vector3(3.91, 3.22, 0.18), STONE, Finish.STONE)
	g.box(Vector3(0.88, 0.4, -4.25), Vector3(7.4, 3.24, 0.18), OAK, Finish.WOOD)

func _shelves(g: RoomMesh) -> void:
	for x in [2.67, 4.12]:
		g.box(Vector3(x, 0.4, -3.93), Vector3(0.065, 3.2, 0.48), WALNUT, Finish.WOOD)
	for level in 6:
		var y := -1.14 + level * 0.61
		g.box(Vector3(3.4, y, -3.93), Vector3(1.44, 0.055, 0.48), OAK, Finish.WOOD)
		if level == 5: break
		g.glow(Vector3(3.4, y + 0.53, -4.12), Vector3.RIGHT * 2.6, Vector3.UP * 1.3, AMBER)
		if level % 2 == 1:
			_vase(g, Vector3(3.37, y + 0.03, -3.95), 0.135, Color("c49470"))
		else:
			var x := 2.79
			for i in 7:
				var h := rng.randf_range(0.24, 0.42)
				g.box(Vector3(x, y + 0.028 + h * 0.5, -3.9), Vector3(0.061, h, 0.21), LINEN.darkened(rng.randf_range(0.0, 0.55)))
				g.box(Vector3(x, y + 0.102, -3.79), Vector3(0.057, 0.013, 0.005), BRONZE)
				x += 0.068
			for i in 3:
				g.box(Vector3(3.7, y + 0.054 + 0.054 * i, -3.92), Vector3(0.42 - 0.03 * i, 0.05, 0.24), LINEN.darkened(i * 0.15))

func _window(g: RoomMesh) -> void:
	g.quad(Vector3(-33, -36, -62), Vector3(-33, -36, 62), Vector3(-33, 0, 62), Vector3(-33, 0, -62), Color("0d1426"), Finish.MATTE, Color("765474"))
	g.quad(Vector3(-33, 0, -62), Vector3(-33, 0, 62), Vector3(-33, 9, 62), Vector3(-33, 9, -62), Color("765474"), Finish.MATTE, Color("303a68"))
	g.quad(Vector3(-33, 9, -62), Vector3(-33, 9, 62), Vector3(-33, 43, 62), Vector3(-33, 43, -62), Color("303a68"), Finish.MATTE, Color("101d40"))
	for layer in 3:
		var x := -29.0 + layer * 7
		for i in range(-27, 28):
			var z := i * 2.0
			var y := rng.randf_range(-2.2, 4.7) - layer * 2.8
			var tint := Color("243459").darkened(layer * 0.22 + rng.randf_range(0, 0.15))
			g.quad(Vector3(x, -25, z), Vector3(x, -25, z + 1.91), Vector3(x, y, z + 1.91), Vector3(x, y, z), tint, Finish.WINDOWS)
	for i in 6:
		g.box(Vector3(-2.74, 0.4, -4.27 + i * 1.49), Vector3(0.1, 3.26, 0.06), BLACK)
	for end in [-3.92, 2.82]:
		for i in 10:
			g.box(Vector3(-2.57 + 0.05 * sin(i * 2.1), 0.4, end + (i - 4.5) * 0.066), Vector3(0.13, 3.22, 0.073), LINEN.darkened(0.27 + 0.15 * sin(i * 2.1)), Finish.FABRIC)

func _seating(g: RoomMesh) -> void:
	g.cushion(Vector3(0, -0.99, 0), Vector3(3.65, 0.37, 1.06), 0.09, LINEN.darkened(0.23))
	for i in range(-1, 2):
		g.cushion(Vector3(i * 1.08, -0.76, 0), Vector3(1.075, 0.22, 1.0), 0.106, LINEN)
		g.cushion(Vector3(i * 1.08, -0.43, 0.48), Vector3(1.075, 0.76, 0.34), 0.15, LINEN, Basis(Vector3.RIGHT, 0.2))
	for side in [-1, 1]:
		g.cushion(Vector3(side * 1.61, -0.71, -0.6), Vector3(0.37, 0.8, 2.33), 0.13, LINEN)
	var leather := Color("a3542a")
	var facing := Basis(Vector3.UP, -0.84)
	var chair := Vector3(2.64, -0.77, -2.79)
	g.cylinder(chair + Vector3.DOWN * 0.23, 0.36, 0.1, 0.39, BLACK)
	g.cushion(chair, Vector3(0.94, 0.24, 0.87), 0.115, leather, facing)
	g.cushion(chair + facing * Vector3(0, 0.39, -0.36), Vector3(0.95, 0.89, 0.27), 0.13, leather, facing * Basis(Vector3.RIGHT, -0.22))
	for side in [-1, 1]:
		g.cushion(chair + facing * Vector3(side * 0.44, 0.18, 0), Vector3(0.15, 0.43, 0.85), 0.07, leather, facing)
	g.cushion(chair + facing * Vector3(0, 0.29, -0.06), Vector3(0.49, 0.37, 0.19), 0.075, LINEN, facing)

func _table(g: RoomMesh) -> void:
	g.cylinder(Vector3(0, -0.99, -1.94), 0.28, 0.24, 0.37, Color("705448"), Basis.IDENTITY, 1.62)
	g.cylinder(Vector3(0, -0.78, -1.94), 0.395, 0.395, 0.085, Color("c49f82"), Basis.IDENTITY, 1.86, 48)
	for i in 2:
		g.box(Vector3(-0.31, -0.71 + i * 0.052, -1.97), Vector3(0.38, 0.051, 0.26), LINEN.darkened(i * 0.45), Finish.MATTE, Basis(Vector3.UP, 0.09 - 0.16 * i))
	g.cylinder(Vector3(0.24, -0.678, -1.81), 0.09, 0.164, 0.118, Color("6b4834"))
	g.cylinder(Vector3(0.24, -0.617, -1.81), 0.155, 0.155, 0.003, Color("281b19"))

func _lamp(g: RoomMesh) -> void:
	g.cylinder(Vector3(2.97, -1.16, -3.5), 0.27, 0.24, 0.06, BRONZE)
	g.cylinder(Vector3(2.97, -0.38, -3.5), 0.022, 0.022, 1.54, BRONZE)
	g.cylinder(Vector3(2.97, 0.45, -3.5), 0.34, 0.25, 0.46, Color("ffdb9c"))
	g.glow(Vector3(2.97, 0.45, -3.11), Vector3.RIGHT * 1.86, Vector3.UP * 1.86, Color("9f572d"))

func _vase(g: RoomMesh, pos: Vector3, radius: float, color: Color) -> void:
	g.cylinder(pos + Vector3.UP * radius * 0.6, radius * 0.76, radius, radius * 1.2, color)
	g.cylinder(pos + Vector3.UP * radius * 1.48, radius, radius * 0.44, radius * 0.56, color)
	g.cylinder(pos + Vector3.UP * radius * 1.86, radius * 0.44, radius * 0.44, radius * 0.2, color)

func _tree(g: RoomMesh, pos: Vector3) -> void:
	_vase(g, pos, 0.18, BRONZE)
	g.cylinder(pos + Vector3.UP * 0.77, 0.031, 0.018, 1.06, OAK)
	for i in 18:
		var axis := Basis(Vector3.UP, i * 2.4) * Basis(Vector3.BACK, rng.randf_range(0.3, 1.2))
		var root := pos + Vector3.UP * rng.randf_range(0.7, 1.28)
		g.cylinder(root + axis.y * 0.23, 0.013, 0.004, 0.46, OAK, axis, 1, 5)
		for j in 14:
			var p := root + axis.y * rng.randf_range(0.24, 0.42)
			var leaf := axis * Basis(Vector3.UP, j * 2.4) * Basis(Vector3.BACK, 0.95)
			var tint := Color("92904c").darkened(rng.randf_range(0, 0.58))
			g.quad(p, p + leaf.y * 0.061 + leaf.x * 0.017, p + leaf.y * 0.127, p + leaf.y * 0.061 - leaf.x * 0.017, tint)
