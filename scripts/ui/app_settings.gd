extends "res://scripts/ui/settings_controls.gd"

signal desktop_preview_changed
signal preferences_reset

var desktop_preview_available := OS.has_feature("pc")
var reset_button: Button
var confirmation: VBoxContainer
var cancel_button: Button
var confirm_button: Button

func _ready() -> void:
	add_theme_constant_override("separation", 24)
	var card := _card(self)
	var sounds := _switch(card, "Menu sounds", settings.menu_sounds)
	sounds.toggled.connect(func(enabled: bool):
		settings.menu_sounds = enabled
		_save())
	_build_preview(card)
	_build_reset()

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

func _build_reset() -> void:
	var card := _card(self)
	reset_button = Widgets.button("Reset app settings", _confirm_reset, card)
	_style_control(reset_button)
	confirmation = VBoxContainer.new()
	confirmation.add_theme_constant_override("separation", 16)
	card.add_child(confirmation)
	var prompt := Widgets.label("Reset all preferences, including controls, libraries and playback?", confirmation, 19)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 16)
	confirmation.add_child(actions)
	cancel_button = Widgets.button("Cancel", _cancel_reset, actions)
	confirm_button = Widgets.button("Reset all", _reset, actions)
	var hover := confirm_button.get_theme_stylebox("hover").duplicate() as StyleBoxFlat
	hover.bg_color = Color("ac3039")
	hover.border_color = Color("ff7979")
	confirm_button.add_theme_stylebox_override("hover", hover)
	cancel_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirmation.hide()
	visibility_changed.connect(func():
		if not is_visible_in_tree(): _cancel_reset())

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
