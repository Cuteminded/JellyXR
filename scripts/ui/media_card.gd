class_name MediaCard
extends Button

signal chosen(item: Dictionary)

const POSTER_SIZE := Vector2(194, 291)
const CARD_HEIGHT := 389
const CARD_PADDING := 8
const CARD_RADIUS := 14
const CARD_WIDTH := POSTER_SIZE.x + CARD_PADDING * 2

var item: Dictionary
var artwork: ArtworkLoader
var title: Label
var subtitle: Label
var progress: ProgressBar
var poster: TextureRect
var fallback: Label
var folder_icon: CenterContainer
var watched_badge: Control

func _ready() -> void:
	custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	pressed.connect(func(): chosen.emit(item))
	add_theme_stylebox_override("normal", Widgets.surface(Color("151e2e"), CARD_RADIUS))
	var body := VBoxContainer.new()
	body.position = Vector2(CARD_PADDING, CARD_PADDING)
	body.size = custom_minimum_size - body.position * 2
	body.add_theme_constant_override("separation", 8)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(body)
	var image_frame := PanelContainer.new()
	image_frame.custom_minimum_size = POSTER_SIZE
	image_frame.add_theme_stylebox_override("panel", Widgets.surface(Color("25334a"), CARD_RADIUS - CARD_PADDING))
	image_frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	image_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(image_frame)
	_add_artwork(image_frame)
	title = Widgets.label("", body, 22)
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle = Widgets.label("", body, 16)
	subtitle.add_theme_color_override("font_color", Color("b0bbce"))
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress = ProgressBar.new()
	progress.show_percentage = false
	progress.custom_minimum_size.y = 4
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress.add_theme_stylebox_override("background", Widgets.surface(Color("29374b"), 2))
	progress.add_theme_stylebox_override("fill", Widgets.surface(Color("6de3cf"), 2))
	body.add_child(progress)
	set_item(item)

func _add_artwork(image_frame: PanelContainer) -> void:
	folder_icon = CenterContainer.new()
	folder_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image_frame.add_child(folder_icon)
	var icon := TextureRect.new()
	icon.texture = preload("res://assets/icons/folder.svg")
	icon.custom_minimum_size = Vector2(96, 96)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.modulate = Color("8095b3")
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	folder_icon.add_child(icon)
	fallback = Label.new()
	fallback.text = "J"
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback.add_theme_font_size_override("font_size", 64)
	fallback.add_theme_color_override("font_color", Color("8095b3"))
	fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image_frame.add_child(fallback)
	poster = TextureRect.new()
	poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image_frame.add_child(poster)
	watched_badge = Widgets.watched_badge(image_frame)

func set_item(value: Dictionary) -> void:
	if has_focus(): release_focus()
	item = value
	title.text = item.get("Name", "Untitled")
	tooltip_text = title.text
	accessibility_name = title.text
	var folder := LibraryView.is_folder(item)
	var collection: bool = item.get("Type") == "BoxSet"
	var photo: bool = item.get("Type") == "Photo"
	folder_icon.visible = folder
	fallback.visible = not folder
	poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if photo else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	artwork.clear(poster)
	if not folder: artwork.fetch(poster, item)
	var show_details := not folder and not collection
	subtitle.visible = show_details
	subtitle.text = "" if photo else DetailsMetadata.year(item)
	if item.get("Type") == "Series": subtitle.text = (subtitle.text + "  /  Series").trim_prefix("  /  ")
	if folder: accessibility_name += ", folder"
	elif collection: accessibility_name += ", collection"
	refresh_progress()

func refresh_progress() -> void:
	var user_data: Dictionary = item.get("UserData", {}) if item.get("UserData") else {}
	watched_badge.visible = subtitle.visible and user_data.get("Played", false)
	progress.value = float(user_data.get("PlayedPercentage", 0))
	progress.visible = subtitle.visible and progress.value > 0 and progress.value < 100
	if subtitle.visible: accessibility_name = title.text + (", watched" if watched_badge.visible else "")
