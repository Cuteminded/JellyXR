extends "res://scripts/ui/settings_controls.gd"

signal desktop_preview_changed
signal preferences_reset

const ChoicePopup = preload("res://scripts/ui/choice_popup.gd")

var desktop_preview_available := OS.has_feature("pc")
var theme_button: Button
var theme_value: Label
var theme_popup := ChoicePopup.new(JellyXRSettings.UI_THEMES)
var restart_hint: Label
var reset_button: Button
var confirmation: VBoxContainer
var cancel_button: Button
var confirm_button: Button

func _ready() -> void:
	add_theme_constant_override("separation", Widgets.style.section_gap)
	var card := _card(self)
	_build_theme(card)
	var sounds := _switch(card, "Menu sounds", settings.menu_sounds)
	sounds.toggled.connect(func(enabled: bool):
		settings.menu_sounds = enabled
		_save())
	_build_preview(card)
	_build_reset()
	visibility_changed.connect(_close_if_hidden)

func _build_preview(card: VBoxContainer) -> void:
	var toggle := _switch(card, "Desktop window preview", desktop_preview_available and settings.desktop_preview)
	if not desktop_preview_available:
		toggle.disabled = true
		_hint("Desktop preview is only available when you run jellyXR on a PC.", card)
		return
	toggle.toggled.connect(func(enabled: bool):
		settings.desktop_preview = enabled
		desktop_preview_changed.emit()
		_save())

func _build_theme(card: VBoxContainer) -> void:
	theme_button = Widgets.button("Themes", _open_theme, card)
	theme_button.theme_type_variation = &"SettingsButton"
	theme_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	theme_button.icon = preload("res://assets/icons/material/chevron_right.svg")
	theme_button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	theme_button.add_theme_constant_override("icon_max_width", Widgets.style.navigation_icon_size)
	theme_value = Widgets.label("", theme_button)
	theme_value.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme_value.offset_right = -(Widgets.style.settings_padding + Widgets.style.navigation_icon_size + Widgets.style.compact_gap)
	theme_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	theme_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	theme_value.add_theme_color_override("font_color", Widgets.style.secondary)
	restart_hint = _hint("Restart the app to apply the selected theme.", card)
	theme_popup.selected.connect(_select_theme)
	theme_popup.closed.connect(_close_theme)
	card.add_child(theme_popup)
	_refresh_theme()

func _refresh_theme() -> void:
	theme_value.text = theme_popup.choices[settings.ui_theme]
	theme_button.accessibility_name = theme_button.text + ", " + theme_value.text
	restart_hint.visible = Widgets.style.resource_path != Widgets.preset_path(settings.ui_theme)

func _open_theme() -> void:
	theme_popup.show_choices(theme_button.text, settings.ui_theme, not theme_button.has_focus(true))

func _select_theme(id: String) -> void:
	_close_theme()
	if id == settings.ui_theme: return
	var previous := settings.ui_theme
	settings.ui_theme = id
	if _save() != OK: settings.ui_theme = previous
	_refresh_theme()

func _close_theme() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	var show_focus := focused != null and focused.has_focus(true)
	theme_popup.hide()
	if is_visible_in_tree(): theme_button.grab_focus(not show_focus)

func _close_if_hidden() -> void:
	if is_visible_in_tree(): return
	theme_popup.hide()
	_cancel_reset()

func _build_reset() -> void:
	var card := _card(self)
	reset_button = Widgets.button("Reset app settings", _confirm_reset, card)
	reset_button.theme_type_variation = &"SettingsButton"
	confirmation = VBoxContainer.new()
	confirmation.add_theme_constant_override("separation", Widgets.style.row_gap)
	card.add_child(confirmation)
	var prompt := Widgets.label("Reset all preferences, including controls, libraries and playback?", confirmation, Widgets.style.compact_size)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", Widgets.style.row_gap)
	confirmation.add_child(actions)
	cancel_button = Widgets.button("Cancel", _cancel_reset, actions)
	confirm_button = Widgets.button("Reset all", _reset, actions)
	confirm_button.theme_type_variation = &"DangerButton"
	cancel_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirmation.hide()

func _confirm_reset() -> void:
	var show_focus := reset_button.has_focus(true)
	reset_button.hide()
	confirmation.show()
	cancel_button.grab_focus(not show_focus)

func _cancel_reset() -> void:
	var show_focus := cancel_button.has_focus(true) or confirm_button.has_focus(true)
	confirmation.hide()
	reset_button.show()
	if is_visible_in_tree(): reset_button.grab_focus(not show_focus)

func _reset() -> void:
	if not confirmation.is_visible_in_tree(): return
	if settings.reset_preferences() != OK:
		status.emit("Could not reset settings. Check available storage and try again.")
		return
	_cancel_reset()
	status.emit("")
	preferences_reset.emit()
