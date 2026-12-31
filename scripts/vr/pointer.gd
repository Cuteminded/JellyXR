class_name LaserPointer
extends XRController3D

var panel: Node3D
var viewport: SubViewport
var panel_size := Vector2(4.4, 2.75)
var beam: MeshInstance3D
var dot: MeshInstance3D
var input := PointerInput.new()
var aim := PointerAim.new()
var aim_viewport_size := Vector2i.ZERO
static var active_pointer: LaserPointer

func _ready() -> void:
	input.viewport = viewport
	if tracker == &"right_hand": active_pointer = self
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Widgets.style.accent
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	VrOverlayMaterial.apply_depth(material)
	material.render_priority = 127
	beam = MeshInstance3D.new()
	var shape := CylinderMesh.new()
	shape.top_radius = 0.002
	shape.bottom_radius = 0.002
	shape.height = 1.0
	beam.mesh = shape
	beam.rotation.x = PI / 2
	beam.material_override = material
	add_child(beam)
	dot = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.009
	sphere.height = 0.018
	dot.mesh = sphere
	dot.material_override = material
	add_child(dot)

func set_target(target: Node3D, target_viewport: SubViewport, target_size: Vector2) -> void:
	if panel != target:
		_cancel()
		panel = target
		viewport = target_viewport
		input.viewport = viewport
	panel_size = target_size

func points_at(target: Node3D, target_size: Vector2) -> bool:
	var inverse := target.global_transform.affine_inverse()
	var origin := inverse * global_position
	var direction := inverse.basis * -global_basis.z
	if absf(direction.z) <= 0.00001: return false
	var distance := -origin.z / direction.z
	var hit := origin + direction * distance
	return distance > 0 and absf(hit.x) < target_size.x / 2 and absf(hit.y) < target_size.y / 2

func _process(delta: float) -> void:
	input.sample_trigger(get_float("trigger"))
	if input.just_pressed and get_is_active():
		if is_instance_valid(active_pointer) and active_pointer != self:
			active_pointer._cancel()
		active_pointer = self
	if not is_visible_in_tree() or (is_instance_valid(active_pointer) and active_pointer != self) or not get_is_active() or not panel.is_visible_in_tree():
		_cancel()
		return
	var inverse := panel.global_transform.affine_inverse()
	var origin := inverse * global_position
	var direction := inverse.basis * -global_basis.z
	var distance := -origin.z / direction.z if absf(direction.z) > 0.00001 else -1.0
	var hit := origin + direction * distance
	var inside := distance > 0 and absf(hit.x) < panel_size.x / 2 and absf(hit.y) < panel_size.y / 2
	var point := Vector2(hit.x / panel_size.x + 0.5, 0.5 - hit.y / panel_size.y) * Vector2(viewport.size)
	_update_aim(point, inside, delta)

func _update_aim(point: Vector2, inside: bool, delta: float) -> void:
	if aim_viewport_size != viewport.size:
		aim.reset()
		aim_viewport_size = viewport.size
	if inside:
		point = aim.update(point, delta, input.just_pressed)
		if panel.has_method("accepts_pointer_at"):
			inside = panel.accepts_pointer_at(point)
	beam.visible = inside
	dot.visible = inside
	if not inside:
		input.aim(point, false)
		aim.reset()
		return
	var uv := point / Vector2(viewport.size)
	var destination := panel.to_global(Vector3((uv.x - 0.5) * panel_size.x, (0.5 - uv.y) * panel_size.y, 0.008))
	dot.global_position = destination
	var direction_to_dot := destination - global_position
	var up := Vector3.FORWARD if absf(direction_to_dot.normalized().dot(Vector3.UP)) > 0.99 else Vector3.UP
	beam.global_transform = Transform3D(Basis.looking_at(direction_to_dot, up) * Basis(Vector3.RIGHT, PI / 2), (global_position + destination) / 2)
	beam.scale.y = direction_to_dot.length()
	input.aim(point, true)
	if not input.trigger_down: _scroll(point, delta)

func _scroll(point: Vector2, delta: float) -> void:
	var stick := get_vector2("primary")
	if absf(stick.x) > absf(stick.y):
		if absf(stick.x) > 0.5: input.scroll(point, stick.x * delta * 12.0, true)
	elif absf(stick.y) > 0.5:
		input.scroll(point, stick.y * delta * 12.0)

func _cancel() -> void:
	beam.hide()
	dot.hide()
	input.cancel()
	aim.reset()
