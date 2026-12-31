extends SceneTree

class FixtureSettings extends JellyXRSettings:
	var saved := ConfigFile.new()
	var save_error := OK

	func save(_path: String = PATH) -> Error:
		if save_error == OK: saved = _config()
		return save_error

var failures := 0

func _initialize() -> void:
	run_checks.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	var original := Widgets.style
	var default_theme := Widgets.theme()
	check(default_theme.get_stylebox("panel", "PlayerBar").bg_color == Color("101624db"), "The default playbar keeps its transparency.")
	check(default_theme.get_stylebox("panel", "LoadingPanel").bg_color == Color("101624ed"), "The loading panel stays more opaque.")
	_check_restart_preference(default_theme)

	var custom := original.duplicate() as Widgets.Appearance
	custom.accent = Color("fe8650")
	custom.selected = Color("412b26")
	custom.background = Color("21162a")
	custom.player_opacity = 0.6
	custom.key = Color("281528")
	custom.control_radius = 4
	custom.page_title_size = 30
	custom.popup_backdrop = Color(0.1, 0.2, 0.3, 0.4)
	custom.horizontal_fade = Vector3(0.8, 0.5, 0.2)
	Widgets.style = custom
	var theme := Widgets.theme()
	check(theme != default_theme and theme == Widgets.theme(), "A preset gets one shared Godot theme.")
	_check_menu(theme)
	_check_player(theme)
	check(default_theme.get_stylebox("normal", "AccentButton").bg_color == original.accent, "The original theme remains unchanged.")
	Widgets.load_preset(JellyXRSettings.DEFAULT_THEME)
	check(Widgets.theme().get_stylebox("normal", "AccentButton").bg_color == original.accent, "Rebuilding with the original preset restores its accent.")
	print("UI theme failures: ", failures)
	quit(1 if failures else 0)

func _check_restart_preference(active: Theme) -> void:
	var settings := FixtureSettings.new()
	var general := preload("res://scripts/ui/app_settings.gd").new()
	general.settings = settings
	general.theme = active
	var popup := general.theme_popup
	root.add_child(general)
	general.theme_button.pressed.emit()
	popup.buttons.twilight.pressed.emit()
	check(settings.saved.get_value("app", "theme") == "twilight", "Choosing another theme saves its ID.")
	check(general.theme_value.text == "Twilight" and general.restart_hint.visible, "A pending choice shows the restart notice.")
	check(Widgets.theme() == active and general.theme == active, "Saving a theme leaves the running UI unchanged.")
	general.theme_button.pressed.emit()
	check(popup.buttons.twilight.button_pressed, "The popup selects the saved theme when reopened.")
	settings.save_error = ERR_CANT_CREATE
	popup.buttons.default.pressed.emit()
	check(settings.ui_theme == "twilight" and general.theme_value.text == "Twilight", "A failed save preserves the pending theme.")
	settings.save_error = OK
	general.theme_button.pressed.emit()
	popup.buttons.default.pressed.emit()
	check(not general.restart_hint.visible and settings.ui_theme == "default", "Reselecting the active theme cancels the pending change.")
	general.free()

func _check_menu(theme: Theme) -> void:
	var shell := UiShell.new()
	root.add_child(shell)
	shell.select("", "Home")
	check(shell.theme == theme and shell.home.get_theme_stylebox("normal").bg_color == Widgets.style.selected, "Navigation uses the selected preset.")
	check(shell.heading.get_theme_font_size("font_size") == 30, "Page headings use preset typography.")
	var keyboard := VRKeyboard.new()
	root.add_child(keyboard)
	check(keyboard.theme == theme and keyboard.character_keys["a"].get_theme_stylebox("normal").bg_color == Widgets.style.key, "The keyboard shares the preset.")
	var submit := keyboard.submit_key.get_theme_stylebox("normal") as StyleBoxFlat
	check(submit.bg_color == Widgets.style.accent and submit.corner_radius_top_left == 4, "Keyboard submit inherits the accent and control shape.")
	var popup := preload("res://scripts/ui/choice_popup.gd").new(ControllerBindings.ACTIONS)
	root.add_child(popup)
	check(popup.backdrop.get_theme_stylebox("hover").bg_color == Widgets.style.popup_backdrop, "The modal keeps its backdrop opacity when hovered.")
	var fade := theme.get_icon("horizontal", "DetailsPanel") as GradientTexture2D
	check(fade.gradient.colors[1] == Color(Widgets.style.background, 0.5), "Details use the selected background and gradient stops.")

func _check_player(theme: Theme) -> void:
	var overlay := PlayerOverlay.new()
	root.add_child(overlay)
	var background := Color(Widgets.style.background, 0.6)
	check(overlay.bar.theme == theme and overlay.quick_access.theme == theme, "The player and its menus share the same theme.")
	check(overlay.bar.get_theme_stylebox("panel").bg_color == background, "The player inherits the preset opacity.")
	check(overlay.quick_access.get_theme_stylebox("panel").bg_color == background, "The quick menu matches the player.")
	check(overlay.timeline.slider.get_theme_stylebox("grabber_area").bg_color == Widgets.style.accent, "The timeline follows the accent.")
	check(overlay.volume_control.slider.get_theme_stylebox("grabber_area").bg_color == Widgets.style.accent, "The volume slider follows the accent.")
	var skip := PlayerSkipPopup.new()
	root.add_child(skip)
	check(skip.button.get_theme_stylebox("normal").bg_color == background, "The skip popup matches the player.")
