extends VBoxContainer

signal status(message: String)

var settings: JellyXRSettings

func _card(parent: VBoxContainer, title: String = "") -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"SettingsPanel"
	parent.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", Widgets.style.control_gap)
	panel.add_child(body)
	if not title.is_empty(): Widgets.label(title, body, Widgets.style.panel_title_size)
	return body

func _hint(message: String, parent: Node) -> Label:
	var label := Widgets.label(message, parent, Widgets.style.hint_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Widgets.style.hint)
	return label

func _choice_row(parent: VBoxContainer) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", Widgets.style.control_gap)
	row.add_theme_constant_override("v_separation", Widgets.style.control_gap)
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
	choice.theme_type_variation = &"SettingsChoice"
	choice.pressed.connect(action)
	parent.add_child(choice)
	return choice

func _switch(parent: VBoxContainer, title: String, enabled: bool) -> CheckButton:
	var toggle := CheckButton.new()
	toggle.text = title
	toggle.accessibility_name = toggle.text
	toggle.button_pressed = enabled
	toggle.custom_minimum_size.y = 56
	toggle.theme_type_variation = &"SettingsSwitch"
	parent.add_child(toggle)
	return toggle

func _save() -> Error:
	var result := settings.save()
	status.emit("" if result == OK else "Could not save settings. Check available storage and try again.")
	return result
