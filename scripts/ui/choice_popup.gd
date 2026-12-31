extends CanvasLayer

signal selected(id: String)
signal closed

var panel: PanelContainer
var heading: Label
var buttons: Dictionary[String, Button] = {}
var backdrop: Button
var choices: Dictionary

func _init(items: Dictionary) -> void:
	choices = items

func _ready() -> void:
	layer = 20
	var overlay := Control.new()
	overlay.theme = Widgets.theme()
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop = Button.new()
	backdrop.focus_mode = Control.FOCUS_NONE
	backdrop.theme_type_variation = &"PopupBackdrop"
	backdrop.pressed.connect(func(): closed.emit())
	overlay.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.theme_type_variation = &"ChoicePanel"
	overlay.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", Widgets.style.row_gap)
	panel.add_child(body)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", Widgets.style.row_gap)
	body.add_child(header)
	heading = Widgets.label("", header)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var close := Widgets.button("Close", func(): closed.emit(), header)
	close.custom_minimum_size.x = 96
	var options := VBoxContainer.new()
	options.add_theme_constant_override("separation", Widgets.style.compact_gap)
	body.add_child(options)
	var focus_buttons: Array[Button] = [close]
	for id in choices:
		var button := Widgets.button(choices[id], selected.emit.bind(id), options)
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.theme_type_variation = &"MenuChoice"
		buttons[id] = button
		focus_buttons.append(button)
	for index in range(focus_buttons.size()):
		var button := focus_buttons[index]
		button.focus_previous = button.get_path_to(focus_buttons[(index - 1 + focus_buttons.size()) % focus_buttons.size()])
		button.focus_next = button.get_path_to(focus_buttons[(index + 1) % focus_buttons.size()])
		button.focus_neighbor_top = button.focus_previous
		button.focus_neighbor_bottom = button.focus_next
		button.focus_neighbor_left = button.get_path_to(button)
		button.focus_neighbor_right = button.get_path_to(button)
	get_viewport().size_changed.connect(_fit)
	panel.minimum_size_changed.connect(_fit)
	hide()

func show_choices(title: String, selected_id: String, hide_focus := false) -> void:
	heading.text = title
	for id in buttons:
		buttons[id].set_pressed_no_signal(id == selected_id)
	show()
	_fit()
	_fit.call_deferred()
	buttons[selected_id].grab_focus(hide_focus)

func _fit() -> void:
	if not visible: return
	var viewport_size := get_viewport().get_visible_rect().size
	panel.size.x = minf(520, viewport_size.x - 48)
	panel.size.y = panel.get_combined_minimum_size().y
	panel.position = (viewport_size - panel.size) / 2

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		closed.emit()
		get_viewport().set_input_as_handled()
