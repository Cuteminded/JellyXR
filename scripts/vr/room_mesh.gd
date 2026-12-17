class_name RoomMesh
extends RefCounted

enum Finish { MATTE, WOOD, FABRIC, STONE, WINDOWS, CARPET }

var surface := SurfaceTool.new()
var lights := SurfaceTool.new()
var vertex_count := 0
var light_vertices := 0

func _init() -> void:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	lights.begin(Mesh.PRIMITIVE_TRIANGLES)

func commit(parent: ViewingRoom, placements: Array[Transform3D] = []) -> void:
	var mesh := surface.commit()
	mesh.surface_set_material(0, parent.room_material)
	if placements.is_empty():
		_add_mesh(parent, mesh)
	else:
		var copies := MultiMesh.new()
		copies.transform_format = MultiMesh.TRANSFORM_3D
		copies.mesh = mesh
		copies.instance_count = placements.size()
		for i in placements.size(): copies.set_instance_transform(i, placements[i])
		var seats := MultiMeshInstance3D.new()
		seats.multimesh = copies
		seats.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(seats)
	if light_vertices > 0:
		var glow_mesh := lights.commit()
		glow_mesh.surface_set_material(0, parent.glow_material)
		_add_mesh(parent, glow_mesh)

func _add_mesh(parent: Node3D, mesh: Mesh) -> void:
	var instance := MeshInstance3D.new()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.mesh = mesh
	parent.add_child(instance)

func _vertex(point: Vector3, color: Color, uv: Vector2, finish: Finish) -> void:
	surface.set_color(color)
	surface.set_uv(uv)
	surface.set_uv2(Vector2(finish, 0))
	surface.add_vertex(point)
	vertex_count += 1

func _indices(target: SurfaceTool, start: int, stride := 2, flip := false) -> void:
	var order := [0, stride, 1, 1, stride, stride + 1] if flip else [0, 1, stride, 1, stride + 1, stride]
	for offset in order:
		target.add_index(start + offset)

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, finish := Finish.MATTE, end_color := Color.TRANSPARENT) -> void:
	var start := _quad_vertices(a, b, c, d, color, finish, end_color)
	_indices(surface, start)
	_indices(surface, start, 2, true)

func _quad_vertices(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, finish: Finish, end_color := Color.TRANSPARENT) -> int:
	var start := vertex_count
	var width := a.distance_to(b)
	var height := a.distance_to(d)
	if end_color == Color.TRANSPARENT: end_color = color
	_vertex(a, color, Vector2.ZERO, finish)
	_vertex(b, color, Vector2(width, 0), finish)
	_vertex(d, end_color, Vector2(0, height), finish)
	_vertex(c, end_color, Vector2(width, height), finish)
	return start

func glow(center: Vector3, width: Vector3, height: Vector3, color: Color) -> void:
	var start := light_vertices
	light_vertices += 4
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		lights.set_color(color)
		lights.set_uv(corner)
		lights.add_vertex(center + (width * corner.x + height * corner.y) * 0.5)
	_indices(lights, start)

func box(center: Vector3, size: Vector3, color: Color, finish := Finish.MATTE, rotation := Basis.IDENTITY) -> void:
	var half := size * 0.5
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		var right := rotation[u] * half[u]
		var up := rotation[v] * half[v]
		for side: float in [-1, 1]:
			var normal := rotation[axis] * side
			var p := center + normal * half[axis]
			var start := _quad_vertices(p - right - up, p + right - up, p + right + up, p - right + up, _shade(color, normal), finish)
			_indices(surface, start, 2, side > 0)

func _shade(color: Color, normal: Vector3) -> Color:
	var light := 0.72 + normal.y * 0.32 + absf(normal.z) * 0.18
	return Color(color.r * light, color.g * light, color.b * light)

func cushion(center: Vector3, size: Vector3, radius: float, color: Color, rotation := Basis.IDENTITY) -> void:
	var half := size * 0.5
	var inner := half - Vector3.ONE * radius
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		var xs := [-half[u], -inner[u], inner[u], half[u]]
		var ys := [-half[v], -inner[v], inner[v], half[v]]
		for side: float in [-1, 1]:
			var start := vertex_count
			for j in 4:
				for i in 4:
					var point := Vector3.ZERO
					point[axis] = half[axis] * side
					point[u] = xs[i]
					point[v] = ys[j]
					var base := point.clamp(-inner, inner)
					var normal := (point - base).normalized()
					var shade := _shade(color, rotation * normal)
					shade = shade.darkened(0.35 - 0.32 * point.y / half.y)
					_vertex(center + rotation * (base + normal * radius), shade, Vector2(point[u], point[v]), Finish.FABRIC)
					if i < 3 and j < 3: _indices(surface, start + j * 4 + i, 4, side > 0)

func cylinder(center: Vector3, bottom: float, top: float, height: float, color: Color, rotation := Basis.IDENTITY, stretch := 1.0, sides := 20) -> void:
	var up := rotation.y * height * 0.5
	var prev := rotation.x * stretch
	for i in range(1, sides + 1):
		var angle := TAU * i / sides
		var edge := rotation.x * cos(angle) * stretch + rotation.z * sin(angle)
		var a := center - up + prev * bottom
		var b := center - up + edge * bottom
		var c := center + up + edge * top
		var d := center + up + prev * top
		var start := _quad_vertices(a, b, c, d, _shade(color, (edge + prev).normalized()), Finish.MATTE)
		_indices(surface, start)
		_cap(center + up, d, c, color)
		_cap(center - up, b, a, color.darkened(0.55))
		prev = edge

func _cap(center: Vector3, a: Vector3, b: Vector3, color: Color) -> void:
	var start := vertex_count
	_vertex(center, color.lightened(0.04), Vector2.ZERO, Finish.MATTE)
	_vertex(a, color, Vector2.RIGHT, Finish.MATTE)
	_vertex(b, color, Vector2.UP, Finish.MATTE)
	for i in 3: surface.add_index(start + i)
