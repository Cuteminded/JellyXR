class_name UiAppearance
extends Resource

const CARD_PADDING := 8

@export_group("Text")
@export var text := Color("f3f5fa")
@export var text_hover := Color(0.95, 0.95, 0.95)
@export var text_pressed := Color.WHITE
@export var tooltip_text := Color.WHITE
@export var text_selection := Color(0.5, 0.5, 0.5)
@export var disabled := Color("8793a8")
@export var secondary := Color("b0bbce")
@export var hint := Color("a4aec0")
@export var metadata := Color("c2cbd9")
@export var error := Color("ffafa8")
@export var playback_error := Color("ff9c9c")

@export_group("Controls")
@export var accent := Color("6de3cf")
@export var accent_hover := Color("a5f2e5")
@export var accent_pressed := Color("47bda9")
@export var on_accent := Color("071c20")
@export var button := Color("202a3d")
@export var button_active := Color("34435b")
@export var selected := Color("2b4b50")
@export var input := Color("1a2435")
@export var border := Color("3d4c63")
@export var danger_hover := Color("ac3039")
@export var danger_border := Color("ff7979")
@export var slider_track := Color("445268")
@export var slider_highlight := Color.WHITE
@export var diagram_label := Color("a4b2c6")
@export var diagram_line := Color("7992ad")
@export var diagram_line_width := 1.0
@export var diagram_highlight_width := 2.0
@export var diagram_marker_size := 2.5
@export_range(0, 1) var hotspot_opacity := 0.12

@export_group("Panels")
@export var background := Color("101624")
@export var sidebar := Color("111827")
@export var navigation := Color("182234")
@export var panel := Color("162133")
@export var divider := Color("2b384c")
@export var badge := Color("24344a")
@export var popup_backdrop := Color(0.02, 0.04, 0.08, 0.72)
@export var shadow := Color(0, 0, 0, 0.45)
@export var downloads := Color("151e2f")
@export var downloads_border := Color("2b384e")
@export var downloads_tile := Color("243b46")

@export_group("Sign in")
@export var login := Color("151f31")
@export var login_border := Color("2c394f")
@export var user_tile := Color("1a263b")
@export var avatars := PackedColorArray([Color("247077"), Color("53569b"), Color("925276"), Color("3362a0"), Color("815936"), Color("426950")])

@export_group("Keyboard")
@export var keyboard := Color("131d2b")
@export var keyboard_border := Color("41526a")
@export var key := Color("2c3b50")
@export var modifier := Color("202e40")
@export var key_border := Color("475970")
@export var key_hover := Color("40546b")
@export var key_pressed := Color("254d50")
@export var key_hover_pressed := Color("345f62")
@export var key_legend := Color("b8c5d6")

@export_group("Library")
@export var card := Color("151e2e")
@export var artwork := Color("25334a")
@export var placeholder := Color("8095b3")
@export var poster_border := Color(1, 1, 1, 0.15)
@export var card_progress := Color("29374b")
@export var resume_progress := Color("425165")
@export var watched_badge: Texture2D = preload("res://assets/icons/watched.svg")
@export var hero := Color("20324a")
@export var hero_fade := Color(0.035, 0.065, 0.11)
@export_range(0, 1) var hero_start_opacity := 0.97
@export_range(0, 1) var hero_end_opacity := 0.35
@export var details := Color("131e2b")
@export var horizontal_fade := Vector3(0.95, 0.85, 0.62)
@export var vertical_fade := Vector3(0.0, 0.12, 0.85)
@export_range(0, 1) var fade_midpoint := 0.62
@export var profile := Color("162336")
@export var profile_border := Color("283a50")
@export var portrait := Color("233e50")
@export var profile_accent := Color("78dfd0")
@export var biography := Color("d3dce8")
@export var fact_heading := Color("9eb3ca")

@export_group("Player")
@export_range(0, 1) var player_opacity := 219.0 / 255.0
@export_range(0, 1) var loading_opacity := 237.0 / 255.0
@export var menu_shadow := Color(0, 0, 0, 0.25)
@export var buffered := Color("8998af")
@export var playback_grabber: Texture2D = preload("res://assets/icons/material/timeline_grabber.svg")

@export_group("Shape and shadows")
@export var window_radius := 24
@export var player_radius := 22
@export var panel_radius := 20
@export var hero_radius := 18
@export var tile_radius := 16
@export var card_radius := 14
@export var control_radius := 12
@export var thumbnail_radius := 10
@export var key_radius := 9
@export var badge_radius := 8
@export var hotspot_radius := 22
@export var slider_radius := 7
@export var timeline_radius := 5
@export var slider_height := 14
@export var timeline_height := 10
@export var resume_radius := 3
@export var progress_radius := 2
@export var border_width := 1
@export var outline_width := 2
@export var focus_width := 3
@export var shadow_size := 12
@export var shadow_offset := Vector2(0, 6)
@export var menu_shadow_size := 16

@export_group("Padding")
@export var control_padding := 16
@export var menu_padding := 14
@export var settings_padding := 12
@export var popup_padding := 24
@export var window_padding := 28
@export var tile_padding := 18
@export var panel_padding := 20
@export var form_padding := 32
@export var menu_panel_padding := 22
@export var player_padding := 30
@export var profile_padding := 26
@export var key_padding := 8
@export var key_depth := 4
@export var pressed_key_depth := 2
@export var link_padding := 6
@export var badge_padding := Vector2i(10, 5)
@export var tooltip_padding := 8
@export var binding_padding := Vector2i(12, 6)

@export_group("Spacing")
@export var label_gap := 4
@export var compact_gap := 8
@export var list_gap := 10
@export var control_gap := 12
@export var content_gap := 14
@export var row_gap := 16
@export var group_gap := 18
@export var page_gap := 20
@export var section_gap := 24
@export var column_gap := 28
@export var portrait_gap := 32
@export var login_gap := 26
@export var login_column_gap := 52
@export var episode_column_gap := 22
@export var profile_gap := 9
@export var key_gap := 8
@export var user_gap := 14
@export var binding_gap := 3
@export var library_row_gap := 6
@export var favourite_icon_gap := 9

@export_group("Icons")
@export var icon_tint := Color.WHITE
@export var disabled_icon_tint := Color(1, 1, 1, 0.4)
@export var navigation_icon_size := 24
@export var action_icon_size := 28
@export var favourite_icon_size := 21
@export var player_icon_size := 34
@export var volume_icon_size := 32
@export var watched_badge_size := 28
@export var watched_badge_inset := 8
@export var slider_grabber_size := 26
@export var spinner_radius := 25.0
@export var spinner_width := 5.0

@export_group("Typography")
@export var font: Font
@export var eyebrow_size := 14
@export var diagram_size := 15
@export var caption_size := 16
@export var small_size := 17
@export var hint_size := 18
@export var compact_size := 19
@export var metadata_size := 20
@export var description_size := 21
@export var body_size := 22
@export var server_size := 23
@export var label_size := 24
@export var key_size := 25
@export var panel_title_size := 26
@export var downloads_title_size := 27
@export var section_size := 28
@export var large_size := 30
@export var form_title_size := 32
@export var page_title_size := 34
@export var media_title_size := 36
@export var hero_title_size := 38
@export var profile_title_size := 42
@export var avatar_size := 44
@export var details_title_size := 46
@export var cast_initial_size := 48
@export var placeholder_size := 64
@export var code_size := 68
@export var caption_line_spacing := 3
@export var biography_line_spacing := 4
@export var episode_line_spacing := 5
@export var overview_line_spacing := 7

func player_background() -> Color:
	return Color(background, player_opacity)

func surface(fill: Color, radius: int, padding := 0, width := 0, edge := Color.TRANSPARENT) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(padding)
	if width > 0:
		box.set_border_width_all(width)
		box.border_color = edge
	return box

func raised(box: StyleBoxFlat) -> StyleBoxFlat:
	box.shadow_color = shadow
	box.shadow_size = shadow_size
	box.shadow_offset = shadow_offset
	return box

func avatar(index: int, diameter: int) -> StyleBoxFlat:
	var fill := avatars[index % avatars.size()] if not avatars.is_empty() else user_tile
	var circle := surface(fill, diameter / 2)
	circle.corner_detail = 16
	return circle
