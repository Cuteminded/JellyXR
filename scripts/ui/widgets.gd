class_name Widgets
extends RefCounted

const Appearance = preload("res://scripts/ui/theme/appearance.gd")
const UiTheme = preload("res://scripts/ui/theme/ui_theme.gd")

static var _theme: Theme
static var style: Appearance = load(preset_path(JellyXRSettings.DEFAULT_THEME)):
	set(value):
		if style == value: return
		style = value
		_theme = null

static func preset_path(id: String) -> String:
	return "res://scripts/ui/theme/%s.tres" % id

static func load_preset(id: String) -> void:
	var preset := load(preset_path(id)) as Appearance
	if preset != null: style = preset

static func theme() -> Theme:
	if _theme == null: _theme = UiTheme.new(style)
	return _theme

static func button(text: String, action: Callable, parent: Node) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = Vector2(140, 56)
	result.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	result.pressed.connect(action)
	parent.add_child(result)
	return result

static func label(text: String, parent: Node, size: int = style.body_size) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", size)
	parent.add_child(result)
	return result

static func input(placeholder: String, parent: Node, secret: bool = false) -> LineEdit:
	var result := LineEdit.new()
	result.placeholder_text = placeholder
	result.secret = secret
	result.virtual_keyboard_enabled = false
	result.custom_minimum_size.y = 60
	parent.add_child(result)
	return result

static func watched_badge(image_frame: PanelContainer) -> Control:
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image_frame.add_child(overlay)
	var badge := TextureRect.new()
	badge.texture = style.watched_badge
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(badge)
	badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	var inset := style.watched_badge_inset
	badge.offset_left = -inset - style.watched_badge_size
	badge.offset_top = inset
	badge.offset_right = -inset
	badge.offset_bottom = inset + style.watched_badge_size
	return overlay
