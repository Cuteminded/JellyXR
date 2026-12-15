extends ViewingRoom

const BRASS := Color("bd8250")
const LIGHT := Color("ffcd85")
const VELVET := Color("68182a")

func _seats(placements: Array[Transform3D], fabric: Color) -> void:
	var chair := RoomMesh.new()
	chair.box(Vector3(0, 0.28, 0), Vector3(0.52, 0.52, 0.46), Color("17151a"))
	chair.cushion(Vector3(0, 0.48, -0.07), Vector3(0.74, 0.21, 0.72), 0.09, fabric)
	var tilt := Basis(Vector3.RIGHT, 0.12)
	chair.cushion(Vector3(0, 0.82, 0.3), Vector3(0.77, 0.79, 0.24), 0.115, fabric, tilt)
	chair.cushion(Vector3(0, 0.84, 0.17), Vector3(0.64, 0.62, 0.1), 0.04, fabric.lightened(0.04), tilt)
	for side in [-1, 1]:
		chair.cushion(Vector3(side * 0.437, 0.43, 0), Vector3(0.115, 0.52, 0.68), 0.045, fabric.darkened(0.45))
		chair.cushion(Vector3(side * 0.437, 0.7, 0), Vector3(0.128, 0.09, 0.76), 0.04, Color("502d24"))
	chair.commit(self, placements)

func _step_light(g: RoomMesh, pos: Vector3) -> void:
	g.box(pos, Vector3(0.18, 0.075, 0.04), LIGHT)
	g.glow(pos + Vector3.BACK * 0.03, Vector3.RIGHT * 0.78, Vector3.UP * 0.33, Color("fa8e37"))
	g.glow(pos + Vector3(0, -0.065, 0.03), Vector3.RIGHT * 1.2, Vector3.BACK * 1.6, Color("ae5623"))

func _speaker(g: RoomMesh, pos: Vector3, direction: float) -> void:
	var rotation := Basis(Vector3.UP, direction)
	g.box(pos, Vector3(0.74, 1.4, 0.4), Color("151923"), Finish.MATTE, rotation)
	for i in 2:
		var center := pos + rotation * Vector3(0, 0.36 if i else -0.21, 0.205)
		var radius := 0.12 if i else 0.29
		var axis := rotation * Basis(Vector3.RIGHT, PI / 2)
		g.cylinder(center, radius, radius, 0.05, Color("08090d"), axis)
		g.cylinder(center + rotation.z * 0.032, radius * 0.85, radius * 0.75, 0.02, Color("222430"), axis)

func _curtain(g: RoomMesh, side: int, z: float, inner: float, width: float, bottom: float, height: float) -> void:
	var previous: Array[Vector3] = []
	for i in 65:
		var u := i / 64.0
		var points: Array[Vector3] = []
		var fold := sin(u * TAU * 8.0)
		var shade := 0.65 + 0.33 * cos((i - 0.5) * PI / 4.0)
		for j in 17:
			var v := j / 16.0
			var pinch := pow(absf(v - 0.375) * 1.6, 1.6)
			var x := inner + u * width + (1.0 - u) * width * (0.54 - 0.54 * pinch)
			var p := Vector3(side * x, bottom + v * height, z + fold * 0.095 + pinch * 0.08)
			points.append(p)
			if i > 0 and j > 0:
				var tint := VELVET.darkened(1.0 - shade * (0.8 + 0.2 * v))
				g.quad(previous[j - 1], points[j - 1], p, previous[j], tint, Finish.FABRIC)
		previous = points
	g.box(Vector3(side * (inner + width * 0.77), bottom + height * 0.375, z + 0.11), Vector3(width * 0.5, 0.17, 0.1), Color("8c3941"))
