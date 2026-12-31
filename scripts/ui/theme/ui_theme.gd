extends Theme

const Appearance = preload("res://scripts/ui/theme/appearance.gd")
const ButtonStyles = preload("res://scripts/ui/theme/button_styles.gd")

var style: Appearance

func _init(appearance: Appearance) -> void:
	style = appearance
	default_font = style.font
	default_font_size = style.body_size
	set_color("font_color", "Label", style.text)
	set_color("font_color", "LineEdit", style.text)
	set_color("font_placeholder_color", "LineEdit", style.hint)
	set_color("caret_color", "LineEdit", style.text_hover)
	set_color("selection_color", "LineEdit", style.text_selection)
	set_color("font_selected_color", "LineEdit", style.text_pressed)
	set_stylebox("normal", "LineEdit", style.surface(style.input, style.control_radius, style.control_padding, style.border_width, style.border))
	set_stylebox("focus", "LineEdit", style.surface(style.panel, style.control_radius, style.control_padding, style.outline_width, style.accent))
	ButtonStyles.new().apply(self, style)
	_panels()
	_player()
	_artwork()
	_sliders()

func _panel(type: StringName, box: StyleBox) -> void:
	set_type_variation(type, "PanelContainer")
	set_stylebox("panel", type, box)

func _panels() -> void:
	_panel("SidebarPanel", style.surface(style.sidebar, style.window_radius, style.menu_padding))
	_panel("MainPanel", style.surface(style.background, style.window_radius, style.window_padding))
	_panel("LoginPanel", style.surface(style.login, style.window_radius, style.form_padding, style.border_width, style.login_border))
	_panel("KeyboardPanel", style.raised(style.surface(style.keyboard, style.window_radius, style.panel_padding, style.outline_width, style.keyboard_border)))
	_panel("SettingsPanel", style.surface(style.panel, style.panel_radius, style.panel_padding))
	_panel("LibraryPopup", style.surface(style.panel, style.panel_radius, style.popup_padding))
	_panel("ChoicePanel", style.surface(style.panel, style.panel_radius, style.popup_padding, style.border_width, style.border))
	_panel("DownloadsPanel", style.surface(style.downloads, style.panel_radius, style.form_padding, style.border_width, style.downloads_border))
	_panel("DownloadsTile", style.surface(style.downloads_tile, style.panel_radius, style.tile_padding))
	_panel("ProfilePanel", style.surface(style.profile, style.hero_radius, style.profile_padding, style.border_width, style.profile_border))
	_panel("EpisodePanel", style.surface(style.panel, style.card_radius, style.tile_padding))
	_panel("CastPanel", StyleBoxEmpty.new())
	var badge := style.surface(style.badge, style.badge_radius, style.badge_padding.x)
	badge.content_margin_top = style.badge_padding.y
	badge.content_margin_bottom = style.badge_padding.y
	_panel("CodecBadge", badge)
	_separator("LibraryDivider", style.divider)
	_separator("StatisticsDivider", style.border)

func _separator(type: StringName, color: Color) -> void:
	var line := StyleBoxLine.new()
	line.color = color
	line.thickness = style.border_width
	set_type_variation(type, "HSeparator")
	set_stylebox("separator", type, line)

func _player() -> void:
	_panel("PlayerBar", style.surface(style.player_background(), style.player_radius, style.player_padding))
	_panel("LoadingPanel", style.surface(Color(style.background, style.loading_opacity), style.player_radius, style.tile_padding))
	_panel("VolumePanel", style.surface(style.button, style.control_radius, style.settings_padding))
	var menu := style.surface(style.player_background(), style.player_radius, style.menu_panel_padding, style.border_width, style.border)
	menu.shadow_color = style.menu_shadow
	menu.shadow_size = style.menu_shadow_size
	_panel("PlayerMenu", menu)
	set_type_variation("PlayerTooltip", "Label")
	set_color("font_color", "PlayerTooltip", style.tooltip_text)
	set_stylebox("normal", "PlayerTooltip", style.surface(style.background, style.badge_radius, style.tooltip_padding))

func _artwork() -> void:
	_panel("HeroPanel", style.surface(style.hero, style.hero_radius))
	_panel("DetailsPanel", style.surface(style.details, style.hero_radius))
	_panel("PosterFrame", style.raised(style.surface(style.artwork, style.control_radius, 0, style.border_width, style.poster_border)))
	_panel("PortraitFrame", style.surface(style.portrait, style.control_radius))
	_panel("CastFrame", style.surface(style.artwork, style.control_radius))
	_panel("EpisodeFrame", style.surface(style.artwork, style.thumbnail_radius))
	_panel("CardFrame", style.surface(style.artwork, maxi(0, style.card_radius - Appearance.CARD_PADDING)))
	var colors := PackedColorArray([Color(style.hero_fade, style.hero_start_opacity), Color(style.hero_fade, style.hero_end_opacity)])
	set_icon("shade", "HeroPanel", _gradient(colors, Vector2.RIGHT))
	set_icon("horizontal", "DetailsPanel", _fade(style.horizontal_fade, Vector2.RIGHT))
	set_icon("vertical", "DetailsPanel", _fade(style.vertical_fade, Vector2.DOWN))

func _fade(opacity: Vector3, direction: Vector2) -> GradientTexture2D:
	var colors := PackedColorArray([Color(style.background, opacity.x), Color(style.background, opacity.y), Color(style.background, opacity.z)])
	var texture := _gradient(colors, direction)
	texture.gradient.offsets = PackedFloat32Array([0.0, style.fade_midpoint, 1.0])
	return texture

func _gradient(colors: PackedColorArray, direction: Vector2) -> GradientTexture2D:
	var texture := GradientTexture2D.new()
	texture.gradient = Gradient.new()
	texture.gradient.colors = colors
	texture.fill_to = direction
	return texture

func _sliders() -> void:
	_progress("CardProgress", style.card_progress, style.accent, style.progress_radius)
	_progress("ResumeProgress", style.resume_progress, style.accent, style.resume_radius)
	_progress("BufferProgress", style.slider_track, style.buffered, style.timeline_radius)
	_slider("TimelineSlider", Color.TRANSPARENT, style.timeline_radius, style.timeline_height)
	_slider("VolumeSlider", style.slider_track, style.timeline_radius, style.timeline_height)
	_slider("SettingsSlider", style.slider_track, style.slider_radius, style.slider_height)
	for type in ["TimelineSlider", "VolumeSlider"]:
		for state in ["grabber", "grabber_highlight", "grabber_disabled"]:
			set_icon(state, type, style.playback_grabber)
	set_icon("grabber", "SettingsSlider", _grabber(style.accent))
	set_icon("grabber_highlight", "SettingsSlider", _grabber(style.slider_highlight))
	set_icon("grabber_disabled", "SettingsSlider", _grabber(style.disabled))

func _progress(type: StringName, background: Color, fill: Color, radius: int) -> void:
	set_type_variation(type, "ProgressBar")
	set_stylebox("background", type, style.surface(background, radius))
	set_stylebox("fill", type, style.surface(fill, radius))

func _slider(type: StringName, background: Color, radius: int, height: int) -> void:
	set_type_variation(type, "HSlider")
	var track := style.surface(background, radius)
	track.content_margin_top = height / 2.0
	track.content_margin_bottom = height / 2.0
	set_stylebox("slider", type, track)
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = style.accent
	set_stylebox("grabber_area", type, fill)
	set_stylebox("grabber_area_highlight", type, fill)

func _grabber(color: Color) -> GradientTexture2D:
	var texture := _gradient(PackedColorArray([color, color, Color(color, 0)]), Vector2(1.0, 0.5))
	texture.gradient.offsets = PackedFloat32Array([0.0, 0.85, 1.0])
	texture.width = style.slider_grabber_size
	texture.height = style.slider_grabber_size
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	return texture
