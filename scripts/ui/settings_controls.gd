extends VBoxContainer

signal status(message: String)

var settings: JellyXRSettings

func _card(parent: VBoxContainer, title: String = "") -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Widgets.surface(Color("162133"), 20, 20))
	parent.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	panel.add_child(body)
	if not title.is_empty(): Widgets.label(title, body, 26)
	return body

func _style_control(control: Button) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var color := Color("202a3d")
		if state in ["hover", "disabled"]: color = Color("34435b")
		if state in ["pressed", "hover_pressed"]: color = Widgets.SELECTED_BUTTON_COLOR
		if state == "focus": color = Color(0, 0, 0, 0)
		var style := Widgets.surface(color, 12, 12)
		if state in ["hover", "hover_pressed", "focus"]:
			style.set_border_width_all(3)
			style.border_color = Color("6de3cf")
		control.add_theme_stylebox_override(state, style)
	control.add_theme_color_override("font_disabled_color", Color("8793a8"))

func _hint(message: String, parent: Node) -> void:
	var label := Widgets.label(message, parent, 18)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("a4aec0"))

func _choice_row(parent: VBoxContainer) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 12)
	row.add_theme_constant_override("v_separation", 12)
	parent.add_child(row)
	return row

func _choice(title: String, selected: bool, group: ButtonGroup, parent: Node, action: Callable) -> CheckBox:
	var choice := CheckBox.new()
	choice.text = title
	choice.accessibility_name = title
	choice.button_group = group
	choice.button_pressed = selected
	choice.custom_minimum_size = Vector2(0, 56)
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_control(choice)
	choice.pressed.connect(action)
	parent.add_child(choice)
	return choice

func _switch(parent: VBoxContainer, title: String, enabled: bool) -> CheckButton:
	var toggle := CheckButton.new()
	toggle.text = title
	toggle.accessibility_name = toggle.text
	toggle.button_pressed = enabled
	toggle.custom_minimum_size.y = 56
	_style_control(toggle)
	parent.add_child(toggle)
	return toggle

func _save() -> Error:
	var result := settings.save()
	status.emit("" if result == OK else "Could not save settings. Check available storage and try again.")
	return result
