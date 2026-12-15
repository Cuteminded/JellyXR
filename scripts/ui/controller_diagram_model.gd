class_name ControllerDiagramModel
extends SubViewport

const GenericController := preload("res://scripts/vr/generic_controller.gd")

const COMPONENTS := {
	"thumbstick": "primary_click", "joystick": "primary_click", "stick": "primary_click",
	"squeeze": "grip_click", "grip": "grip_click", "view": "view_button",
	"bumper": "bumper_click", "shoulder": "bumper_click",
	"dpadup": "dpad_up", "dpaddown": "dpad_down", "dpadleft": "dpad_left", "dpadright": "dpad_right",
	"dpad": "dpad"
}

var button_positions: Dictionary[String, Vector2] = {}
var generic := false

static func snapshot(render_models: Object, id: RID) -> Node3D:
	var scene: Node3D = render_models.render_model_new_scene_instance(id)
	if scene == null: return null
	for index in render_models.render_model_get_animatable_node_count(id):
		var part: String = render_models.render_model_get_animatable_node_name(id, index)
		if part.is_empty(): continue
		var node := scene.find_child(part, true, false) as Node3D
		if node == null: continue
		node.visible = render_models.render_model_is_animatable_node_visible(id, index)
		if node.visible: node.transform = render_models.render_model_get_animatable_node_transform(id, index)
	return scene

func setup(scene: Node3D, hand: String, buttons: Dictionary) -> void:
	size = Vector2i(480, 720)
	transparent_bg = true
	own_world_3d = true
	gui_disable_input = true
	render_target_update_mode = SubViewport.UPDATE_ONCE
	var pivot := Node3D.new()
	var side := 1.0 if hand == "left_hand" else -1.0
	generic = scene is GenericController
	pivot.rotation_degrees = Vector3(63, -8 * side, 0) if generic else Vector3(104, -26 * side, 0)
	add_child(pivot)
	pivot.add_child(scene)
	var bounds := AABB()
	var parts := {}
	for mesh: MeshInstance3D in pivot.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.is_visible_in_tree(): continue
		var box := mesh.global_transform * mesh.get_aabb()
		if not box.has_surface(): continue
		bounds = bounds.merge(box) if bounds.has_surface() else box
		var action := _mesh_action(mesh, pivot, hand)
		if action.is_empty(): continue
		parts[action] = parts[action].merge(box) if parts.has(action) else box
	if parts.is_empty(): return
	_project_buttons(_frame_model(bounds), parts, hand, buttons)

func _project_buttons(camera: Camera3D, parts: Dictionary, hand: String, buttons: Dictionary) -> void:
	for key: String in buttons:
		if not key.begins_with(hand + "/"): continue
		var action := key.get_slice("/", 1)
		if parts.has(action):
			button_positions[key] = camera.unproject_position(parts[action].get_center()) / Vector2(size)
		elif ControllerBindings.DPAD_DIRECTIONS.has(action) and parts.has("dpad"):
			var pad: AABB = parts["dpad"]
			var direction: Vector2 = ControllerBindings.DPAD_DIRECTIONS[action]
			var offset := Vector3(direction.x, -direction.y, 0) * pad.size * 0.22
			button_positions[key] = camera.unproject_position(pad.get_center() + offset) / Vector2(size)

func _frame_model(bounds: AABB) -> Camera3D:
	var camera := Camera3D.new()
	camera.position = bounds.get_center() + Vector3.BACK * (bounds.size.z + 1.0)
	var height := maxf(bounds.size.y, bounds.size.x * size.y / size.x)
	camera.set_orthogonal(height * 1.1, 0.01, bounds.size.z * 2.0 + 2.0)
	add_child(camera)
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.8
	camera.environment = environment
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-25, -25, 0)
	light.light_energy = 1.4
	add_child(light)
	return camera

func _mesh_action(mesh: MeshInstance3D, pivot: Node3D, hand: String) -> String:
	var node: Node = mesh
	while node != pivot:
		var action := _component_action(node.name, hand)
		if not action.is_empty(): return action
		node = node.get_parent()
	return _component_action(mesh.mesh.resource_name, hand)

func _component_action(component: String, hand: String) -> String:
	var side := hand.get_slice("_", 0)
	var part := component.to_snake_case().replace("-", "_").replace(" ", "_")
	part = part.rsplit("controller_" + side + "_", true, 1)[-1]
	part = part.trim_prefix(side + "_").trim_suffix("_mesh").trim_suffix("_" + side)
	part = part.replace("_", "").trim_prefix("button").trim_suffix("click").trim_suffix("button")
	match part:
		"a": return "ax_button" if hand == "right_hand" else ""
		"b": return "by_button" if hand == "right_hand" else ""
		"x": return "ax_button" if hand == "left_hand" else "x_button"
		"y": return "by_button" if hand == "left_hand" else "y_button"
	return COMPONENTS.get(part, "")
