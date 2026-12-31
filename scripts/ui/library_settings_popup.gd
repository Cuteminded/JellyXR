extends CanvasLayer

signal saved(library_id: String)

var settings: JellyXRSettings
var library_id := ""
var opener: Button
var panel: PanelContainer
var scroll: ScrollContainer
var body: VBoxContainer
var heading: Label
var fallback: VBoxContainer
var screen_mode: PlayerScreenMode
var hide_switch: CheckButton
var reset: Button
var done: Button
var save_error: Label

func _ready() -> void:
	layer = 20
	var overlay := Control.new()
	overlay.theme = Widgets.theme()
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Widgets.style.popup_backdrop
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	panel.theme_type_variation = &"LibraryPopup"
	center.add_child(panel)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	panel.add_child(scroll)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", Widgets.style.content_gap)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	heading = Widgets.label("", body, Widgets.style.section_size)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(HSeparator.new())
	_build_fallback(body)
	_build_sidebar_visibility(body)
	_build_actions(body)
	get_viewport().size_changed.connect(_fit)
	body.minimum_size_changed.connect(_fit)
	_fit()
	hide()

func _build_fallback(body: VBoxContainer) -> void:
	fallback = VBoxContainer.new()
	fallback.add_theme_constant_override("separation", Widgets.style.list_gap)
	body.add_child(fallback)
	Widgets.label("3D fallback", fallback)
	var hint := Widgets.label("JellyXR uses these defaults for videos and photos without 3D metadata or filename tags.", fallback, Widgets.style.hint_size)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Widgets.style.hint)
	screen_mode = PlayerScreenMode.new()
	screen_mode.show_swap_eyes = false
	screen_mode.state_provider = func(): return settings.library_preferences(library_id)
	screen_mode.projection_selected.connect(_change.bind("projection"))
	screen_mode.stereo_selected.connect(_change.bind("stereo"))
	fallback.add_child(screen_mode)

func _build_sidebar_visibility(body: VBoxContainer) -> void:
	var controls := VBoxContainer.new()
	controls.add_theme_constant_override("separation", Widgets.style.compact_gap)
	body.add_child(controls)
	Widgets.label("Sidebar visibility", controls)
	hide_switch = CheckButton.new()
	hide_switch.text = "Hide from sidebar"
	hide_switch.accessibility_name = hide_switch.text
	hide_switch.custom_minimum_size.y = 56
	hide_switch.theme_type_variation = &"MenuSwitch"
	hide_switch.toggled.connect(_change.bind("hidden"))
	controls.add_child(hide_switch)

func _build_actions(body: VBoxContainer) -> void:
	save_error = Widgets.label("Could not save library settings. Check available storage and try again.", body, Widgets.style.hint_size)
	save_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	save_error.hide()
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", Widgets.style.control_gap)
	body.add_child(actions)
	reset = Widgets.button("Reset to defaults", _reset, actions)
	done = Widgets.button("Done", dismiss, actions)
	done.theme_type_variation = &"MenuAction"

func edit(id: String, title: String, button: Button, sidebar_only: bool) -> void:
	library_id = id
	opener = button
	heading.text = title
	save_error.hide()
	fallback.visible = not sidebar_only
	show()
	_refresh()
	scroll.scroll_vertical = 0
	if sidebar_only: hide_switch.grab_focus()
	else: screen_mode.projection_buttons[settings.library_preferences(id).projection].grab_focus()

func dismiss() -> void:
	if not visible: return
	hide()
	if is_instance_valid(opener) and opener.is_visible_in_tree(): opener.grab_focus()
	opener = null

func _fit() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	panel.custom_minimum_size.x = minf(560, maxf(0, viewport_size.x - 48))
	scroll.custom_minimum_size.y = minf(body.get_combined_minimum_size().y, maxf(0, viewport_size.y - 96))

func _change(value: Variant, key: String) -> void:
	var preferences := settings.library_preferences(library_id)
	preferences[key] = value
	_save(preferences)

func _reset() -> void:
	_save(JellyXRSettings.LIBRARY_DEFAULTS)
	if reset.disabled: done.grab_focus()

func _save(preferences: Dictionary) -> void:
	var previous := settings.library_preferences(library_id)
	if preferences == previous: return
	settings.set_library_preferences(library_id, preferences)
	var result := settings.save()
	if result != OK:
		settings.set_library_preferences(library_id, previous)
	else:
		saved.emit(library_id)
	save_error.visible = result != OK
	_refresh()

func _refresh() -> void:
	var preferences := settings.library_preferences(library_id)
	screen_mode.refresh()
	hide_switch.set_pressed_no_signal(preferences.hidden)
	reset.disabled = preferences == JellyXRSettings.LIBRARY_DEFAULTS
	var buttons := panel.find_children("*", "BaseButton", true, false).filter(func(button: BaseButton): return not button.disabled and button.is_visible_in_tree())
	for index in range(buttons.size()):
		var button: BaseButton = buttons[index]
		button.focus_previous = button.get_path_to(buttons[posmod(index - 1, buttons.size())])
		button.focus_next = button.get_path_to(buttons[(index + 1) % buttons.size()])
		button.focus_neighbor_top = button.focus_previous
		button.focus_neighbor_bottom = button.focus_next
		button.focus_neighbor_left = button.focus_previous
		button.focus_neighbor_right = button.focus_next

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		dismiss()
		get_viewport().set_input_as_handled()
