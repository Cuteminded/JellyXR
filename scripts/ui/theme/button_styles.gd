extends RefCounted

const Appearance = preload("res://scripts/ui/theme/appearance.gd")

var theme: Theme
var style: Appearance

func apply(target: Theme, appearance: Appearance) -> void:
	theme = target
	style = appearance
	_buttons()
	_keyboard()
	_settings()
	_menus()
	_skip()
	_library()
	_overlays()

func _boxes(type: StringName, states: Array, box: StyleBox) -> void:
	for state in states: theme.set_stylebox(state, type, box)

func _icons(type: StringName, tint: Color) -> void:
	for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		theme.set_color(state, type, tint)

func _control(fill: Color, width := 0, edge := Color.TRANSPARENT) -> StyleBoxFlat:
	return style.surface(fill, style.control_radius, style.control_padding, width, edge)

func _buttons() -> void:
	theme.set_color("font_color", "Button", style.text)
	theme.set_color("font_disabled_color", "Button", style.disabled)
	theme.set_color("font_hover_color", "Button", style.text_hover)
	theme.set_color("font_focus_color", "Button", style.text_hover)
	theme.set_color("font_pressed_color", "Button", style.text_pressed)
	theme.set_color("font_hover_pressed_color", "Button", style.text_pressed)
	theme.set_color("icon_disabled_color", "Button", style.disabled_icon_tint)
	theme.set_color("icon_hover_pressed_color", "Button", style.icon_tint)
	theme.set_color("button_checked_color", "CheckButton", style.icon_tint)
	theme.set_color("button_unchecked_color", "CheckButton", style.icon_tint)
	theme.set_color("checkbox_checked_color", "CheckBox", style.icon_tint)
	theme.set_color("checkbox_unchecked_color", "CheckBox", style.icon_tint)
	_icons("Button", style.icon_tint)
	theme.set_stylebox("normal", "Button", _control(style.button))
	_boxes("Button", ["pressed", "disabled"], _control(style.button_active))
	_boxes("Button", ["hover", "focus"], _control(style.button_active, style.focus_width, style.accent))
	theme.set_type_variation("DangerButton", "Button")
	theme.set_stylebox("hover", "DangerButton", _control(style.danger_hover, style.focus_width, style.danger_border))
	theme.set_type_variation("AccentButton", "Button")
	theme.set_stylebox("normal", "AccentButton", _control(style.accent))
	theme.set_stylebox("hover", "AccentButton", _control(style.accent_hover))
	theme.set_stylebox("pressed", "AccentButton", _control(style.accent_pressed))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		theme.set_color(state, "AccentButton", style.on_accent)
	theme.set_type_variation("PlayButton", "AccentButton")
	theme.set_stylebox("focus", "PlayButton", _control(style.accent, style.focus_width, style.on_accent))
	_icons("PlayButton", style.on_accent)

func _keyboard() -> void:
	theme.set_type_variation("KeyboardKey", "Button")
	theme.set_type_variation("KeyboardModifier", "Button")
	theme.set_type_variation("KeyboardToggle", "KeyboardModifier")
	theme.set_type_variation("KeyboardSubmit", "AccentButton")
	theme.set_font_size("font_size", "KeyboardKey", style.key_size)
	theme.set_font_size("font_size", "KeyboardModifier", style.compact_size)
	theme.set_font_size("font_size", "KeyboardSubmit", style.compact_size)
	theme.set_stylebox("normal", "KeyboardKey", _keycap(style.key, style.key_border, style.key_depth))
	theme.set_stylebox("normal", "KeyboardModifier", _keycap(style.modifier, style.key_border, style.key_depth))
	for type in ["KeyboardKey", "KeyboardModifier"]:
		theme.set_stylebox("hover", type, _keycap(style.key_hover, style.accent, style.key_depth))
		theme.set_stylebox("pressed", type, _keycap(style.key_pressed, style.accent, style.pressed_key_depth))
		theme.set_stylebox("hover_pressed", type, _keycap(style.key_hover_pressed, style.accent_hover, style.pressed_key_depth))
	theme.set_stylebox("hover_pressed", "KeyboardSubmit", theme.get_stylebox("hover_pressed", "KeyboardModifier"))
	theme.set_stylebox("pressed", "KeyboardToggle", _keycap(style.selected, style.accent, style.pressed_key_depth))
	theme.set_stylebox("hover_pressed", "KeyboardToggle", _keycap(style.selected, style.accent_hover, style.pressed_key_depth))

func _keycap(fill: Color, edge: Color, bottom: int) -> StyleBoxFlat:
	var cap := style.surface(fill, style.key_radius, style.key_padding, style.border_width, edge)
	cap.border_width_bottom = bottom
	return cap

func _settings() -> void:
	theme.set_type_variation("SettingsButton", "Button")
	theme.set_type_variation("SettingsChoice", "CheckBox")
	theme.set_type_variation("SettingsSwitch", "CheckButton")
	for type in ["SettingsButton", "SettingsChoice", "SettingsSwitch"]:
		theme.set_stylebox("normal", type, style.surface(style.button, style.control_radius, style.settings_padding))
		theme.set_stylebox("disabled", type, style.surface(style.button_active, style.control_radius, style.settings_padding))
		theme.set_stylebox("pressed", type, style.surface(style.selected, style.control_radius, style.settings_padding))
		for state in ["hover", "hover_pressed", "focus"]:
			var fill := style.button_active if state == "hover" else style.selected
			if state == "focus": fill = Color(0, 0, 0, 0)
			theme.set_stylebox(state, type, style.surface(fill, style.control_radius, style.settings_padding, style.focus_width, style.accent))

func _menus() -> void:
	theme.set_type_variation("MenuAction", "Button")
	theme.set_type_variation("MenuChoice", "MenuAction")
	theme.set_type_variation("MenuSwitch", "CheckButton")
	theme.set_type_variation("PlayerButton", "MenuAction")
	theme.set_type_variation("PlayerToggle", "MenuAction")
	for type in ["MenuAction", "MenuSwitch"]:
		_boxes(type, ["normal", "disabled"], style.surface(style.button, style.control_radius, style.menu_padding))
		_boxes(type, ["hover", "pressed"], style.surface(style.button_active, style.control_radius, style.menu_padding))
		theme.set_stylebox("focus", type, style.surface(Color.TRANSPARENT, style.control_radius, 0, style.focus_width, style.accent))
	for type in ["MenuChoice", "MenuSwitch"]:
		_boxes(type, ["pressed", "hover_pressed"], style.surface(style.selected, style.control_radius, style.menu_padding, style.outline_width, style.accent))
	theme.set_stylebox("focus", "PlayerButton", style.surface(style.button_active, style.control_radius))
	_boxes("PlayerToggle", ["pressed", "hover_pressed"], style.surface(style.selected, style.control_radius, style.menu_padding))

func _skip() -> void:
	theme.set_type_variation("SkipButton", "Button")
	theme.set_font_size("font_size", "SkipButton", style.large_size)
	var fill := style.player_background()
	_boxes("SkipButton", ["normal", "disabled"], style.surface(fill, style.player_radius, style.control_padding))
	theme.set_stylebox("hover", "SkipButton", style.surface(fill, style.player_radius, style.control_padding, style.focus_width, style.accent))
	theme.set_stylebox("pressed", "SkipButton", style.surface(fill, style.player_radius, style.control_padding, style.focus_width, style.accent_pressed))
	theme.set_stylebox("focus", "SkipButton", style.surface(Color.TRANSPARENT, style.player_radius, style.control_padding, style.focus_width, style.accent))

func _library() -> void:
	theme.set_type_variation("LogoButton", "Button")
	_boxes("LogoButton", ["normal", "hover"], StyleBoxEmpty.new())
	theme.set_type_variation("NavigationButton", "Button")
	theme.set_type_variation("SelectedNavigationButton", "Button")
	theme.set_stylebox("normal", "NavigationButton", _control(style.navigation))
	theme.set_stylebox("normal", "SelectedNavigationButton", _control(style.selected))
	theme.set_type_variation("UserTile", "Button")
	theme.set_stylebox("normal", "UserTile", style.surface(style.user_tile, style.tile_radius))
	theme.set_type_variation("MediaTile", "Button")
	theme.set_stylebox("normal", "MediaTile", style.surface(style.card, style.card_radius))
	theme.set_type_variation("FavouriteButton", "Button")
	theme.set_type_variation("SavedFavouriteButton", "Button")
	_icons("FavouriteButton", style.metadata)
	_icons("SavedFavouriteButton", style.accent)
	theme.set_type_variation("ProfileLink", "Button")
	theme.set_color("font_color", "ProfileLink", style.profile_accent)
	theme.set_stylebox("normal", "ProfileLink", style.surface(Color.TRANSPARENT, style.control_radius, style.link_padding))
	for state in ["hover", "pressed", "focus"]:
		var box: StyleBox = theme.get_stylebox(state, "Button").duplicate()
		box.set_content_margin_all(style.link_padding)
		theme.set_stylebox(state, "ProfileLink", box)

func _overlays() -> void:
	theme.set_type_variation("PopupBackdrop", "Button")
	_boxes("PopupBackdrop", ["normal", "hover", "pressed", "focus"], style.surface(style.popup_backdrop, 0))
	theme.set_type_variation("CastButton", "Button")
	theme.set_stylebox("normal", "CastButton", StyleBoxEmpty.new())
	var outline := style.surface(Color.TRANSPARENT, style.control_radius, 0, style.focus_width, style.accent)
	outline.draw_center = false
	_boxes("CastButton", ["hover", "pressed", "focus"], outline)
	theme.set_type_variation("ControllerHotspot", "Button")
	_boxes("ControllerHotspot", ["normal", "pressed", "disabled"], StyleBoxEmpty.new())
	var fill := Color(style.accent, style.hotspot_opacity)
	_boxes("ControllerHotspot", ["hover", "focus"], style.surface(fill, style.hotspot_radius, 0, style.outline_width, style.accent))
