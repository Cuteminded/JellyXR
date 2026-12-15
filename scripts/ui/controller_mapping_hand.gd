class_name ControllerMappingHand
extends Control

signal button_selected(key: String)

const GenericController := preload("res://scripts/vr/generic_controller.gd")

var model: ControllerDiagramModel
var model_scene: Node3D
var hand := "left_hand"
var bindings: ControllerBindings
var selected_key := ""
var binding_buttons: Dictionary = {}
var hotspots: Dictionary[String, Button] = {}
var action_labels: Dictionary = {}
var diagram_rect: Rect2

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	custom_minimum_size = Vector2(350, 360)
	var buttons := bindings.buttons()
	if model_scene != null: _build_diagram(model_scene)
	if model == null or model.button_positions.is_empty():
		if model != null: model.queue_free()
		_build_diagram(GenericController.new(hand, bindings.profile))
	for key: String in buttons:
		if not key.begins_with(hand + "/"): continue
		_build_button(key, buttons[key])
		if model != null and model.button_positions.has(key): _build_hotspot(key)
	custom_minimum_size.y = maxf(custom_minimum_size.y, binding_buttons.size() * 70.0)
	resized.connect(_layout)
	_layout()
	refresh()

func _build_diagram(scene: Node3D) -> void:
	model = ControllerDiagramModel.new()
	add_child(model)
	model.setup(scene, hand, bindings.buttons())

func _build_button(key: String, title: String) -> void:
	var button := Widgets.button("", func(): button_selected.emit(key), self)
	button.toggle_mode = true
	PlayerQuickAccess.style_button(button)
	button.custom_minimum_size = Vector2.ZERO
	binding_buttons[key] = button
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "right"]: margin.add_theme_constant_override("margin_" + edge, 12)
	for edge in ["top", "bottom"]: margin.add_theme_constant_override("margin_" + edge, 6)
	button.add_child(margin)
	var labels := VBoxContainer.new()
	labels.add_theme_constant_override("separation", 3)
	margin.add_child(labels)
	var label := Widgets.label(title, labels, 15)
	label.add_theme_color_override("font_color", Color("a4b2c6"))
	var value := Widgets.label("", labels, 18)
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	action_labels[key] = value
	for node in [margin, labels, label, value]: node.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _build_hotspot(key: String) -> void:
	var hotspot := Widgets.button("", func(): button_selected.emit(key), self)
	hotspot.custom_minimum_size = Vector2.ZERO
	for state in ["normal", "pressed", "disabled"]:
		hotspot.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for state in ["hover", "focus"]:
		var style := Widgets.surface(Color(0.43, 0.89, 0.81, 0.12), 22)
		style.set_border_width_all(2)
		style.border_color = Color("6de3cf")
		hotspot.add_theme_stylebox_override(state, style)
	hotspots[key] = hotspot
	for target in [hotspot, binding_buttons[key]]:
		target.mouse_entered.connect(queue_redraw)
		target.mouse_exited.connect(queue_redraw)

func _layout() -> void:
	var diagram_width := clampf(size.x * 0.44, 150.0, 240.0) if model != null else 0.0
	var right_hand := hand == "right_hand"
	var diagram_x := 0.0 if right_hand else size.x - diagram_width
	var diagram_height := diagram_width * model.size.y / model.size.x if model != null else 0.0
	diagram_rect = Rect2(diagram_x, (size.y - diagram_height) * 0.8, diagram_width, diagram_height)
	var label_width := size.x - diagram_width - 24 if model != null else size.x
	var label_x := size.x - label_width if right_hand else 0.0
	var rows := _row_order()
	for index in rows.size():
		var button: Button = binding_buttons[rows[index]]
		button.position = Vector2(label_x, index * 70)
		button.size = Vector2(label_width, 64)
	_layout_hotspots()
	queue_redraw()

func _row_order() -> Array:
	var rows := []
	var remaining := hotspots.keys()
	var elbow_x := diagram_rect.end.x + 12 if hand == "right_hand" else diagram_rect.position.x - 12
	# Pick the uppermost ray from each row so later lines cannot cross it.
	while not remaining.is_empty():
		var elbow := Vector2(elbow_x, rows.size() * 70 + 32)
		var first: String = remaining.front()
		var slope := INF
		for key in remaining:
			var delta := _point(key) - elbow
			var candidate := delta.y / absf(delta.x)
			if candidate < slope:
				first = key
				slope = candidate
		rows.append(first)
		remaining.erase(first)
	for key in binding_buttons:
		if not hotspots.has(key): rows.append(key)
	return rows

func _layout_hotspots() -> void:
	for key in hotspots:
		var hotspot: Button = hotspots[key]
		var diameter := 32.0
		for other in hotspots:
			if other == key: continue
			var distance := (_point(key) - _point(other)).abs()
			diameter = minf(diameter, maxf(distance.x, distance.y) - 1.0)
		hotspot.size = Vector2.ONE * maxf(0, diameter)
		hotspot.position = _point(key) - hotspot.size / 2

func _point(key: String) -> Vector2:
	return diagram_rect.position + model.button_positions[key] * diagram_rect.size

func _draw() -> void:
	if model == null: return
	draw_texture_rect(model.get_texture(), diagram_rect, false)
	for key in hotspots:
		var button: Button = binding_buttons[key]
		var start := button.position + Vector2(0 if hand == "right_hand" else button.size.x, button.size.y / 2)
		var elbow := start + Vector2(-12 if hand == "right_hand" else 12, 0)
		var highlighted := key == selected_key or button.is_hovered() or hotspots[key].is_hovered()
		var color := Color("6de3cf") if highlighted else Color("7992ad")
		var point := _point(key)
		var labelled := model.generic and key.get_slice("/", 1) in ["ax_button", "by_button", "x_button", "y_button"]
		var endpoint := point.move_toward(elbow, minf(10.0, hotspots[key].size.x / 2)) if labelled else point
		draw_polyline(PackedVector2Array([start, elbow, endpoint]), color, 2.0 if highlighted else 1.0, true)
		draw_circle(endpoint, 2.5, color, true, -1.0, true)
	if hotspots.has(selected_key):
		draw_arc(_point(selected_key), hotspots[selected_key].size.x / 2 + 3, 0, TAU, 48, Color("6de3cf"), 2.5, true)

func refresh() -> void:
	for key in binding_buttons:
		var action := bindings.action_for(key)
		action_labels[key].text = ControllerBindings.ACTIONS[action]
		var title: String = bindings.buttons()[key]
		var accessible := "%s controller, %s, %s" % ["Right" if hand == "right_hand" else "Left", title, ControllerBindings.ACTIONS[action]]
		binding_buttons[key].accessibility_name = accessible
		if hotspots.has(key): hotspots[key].accessibility_name = accessible
		binding_buttons[key].button_pressed = key == selected_key
	queue_redraw()
