extends Node3D

signal model_added(model: Node3D)

const GenericController := preload("res://scripts/vr/generic_controller.gd")

var hand: StringName
var native_models: Array[Node3D] = []
var fallback: Node3D
var fallback_profile := ""

func _init(tracker_name: StringName) -> void:
	hand = tracker_name

func _ready() -> void:
	if not Engine.has_singleton("OpenXRRenderModelExtension"): return
	if not Engine.get_singleton("OpenXRRenderModelExtension").is_active(): return
	var manager := OpenXRRenderModelManager.new()
	manager.tracker = OpenXRRenderModelManager.RENDER_MODEL_TRACKER_LEFT_HAND if hand == &"left_hand" else OpenXRRenderModelManager.RENDER_MODEL_TRACKER_RIGHT_HAND
	manager.render_model_added.connect(_native_added)
	manager.render_model_removed.connect(_native_removed)
	add_child(manager)

func _native_added(model: Node3D) -> void:
	if model.find_children("*", "MeshInstance3D", true, false).all(func(part): return part.mesh == null): return
	native_models.append(model)
	model_added.emit(model)
	if fallback != null: fallback.hide()

func _native_removed(model: Node3D) -> void:
	native_models.erase(model)

func _process(_delta: float) -> void:
	if not is_visible_in_tree() or not native_models.is_empty(): return
	var tracker := XRServer.get_tracker(hand) as XRPositionalTracker
	var profile := tracker.get_tracker_profile() if tracker != null else ""
	if not ControllerBindings.is_controller_profile(profile):
		if fallback != null: fallback.hide()
		return
	var pose := tracker.get_pose(&"grip")
	var use_aim := pose == null or not pose.has_tracking_data
	if use_aim: pose = tracker.get_pose(&"aim")
	if pose == null or not pose.has_tracking_data:
		if fallback != null: fallback.hide()
		return
	if fallback == null or fallback_profile != profile:
		if fallback != null:
			fallback.hide()
			fallback.queue_free()
		fallback_profile = profile
		fallback = GenericController.new(hand, profile)
		add_child(fallback)
		model_added.emit(fallback)
	fallback.show()
	var offset := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(38 if use_aim else -20)), Vector3.ZERO)
	if use_aim: offset.origin = offset.basis * Vector3(0, 0.03, 0.09)
	fallback.transform = pose.get_adjusted_transform() * offset
