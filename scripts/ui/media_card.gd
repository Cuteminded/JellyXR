class_name MediaCard
extends Button

signal chosen(item: Dictionary)

const POSTER_SIZE := Vector2(194, 291)
const CARD_HEIGHT := 389
const CARD_PADDING := 8
const CARD_RADIUS := 14

var item: Dictionary
var artwork: ArtworkLoader

func _ready() -> void:
	custom_minimum_size = Vector2(POSTER_SIZE.x + CARD_PADDING * 2, CARD_HEIGHT)
	tooltip_text = item.get("Name", "Untitled")
	var is_collection: bool = item.get("Type") == "BoxSet"
	if LibraryView.is_folder(item): accessibility_name = tooltip_text + ", folder"
	if is_collection: accessibility_name = tooltip_text + ", collection"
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
	var title := Widgets.label(item.get("Name", "Untitled"), body, 22)
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if LibraryView.is_folder(item) or is_collection: return
	var user_data: Dictionary = item.get("UserData", {}) if item.get("UserData") else {}
	var detail := DetailsMetadata.year(item)
	if item.get("Type", "") == "Photo": detail = ""
	if user_data.get("Played", false):
		Widgets.watched_badge(image_frame)
		accessibility_name = tooltip_text + ", watched"
	if item.get("Type", "") == "Series": detail += "  /  Series"
	var subtitle := Widgets.label(detail.trim_prefix("  /  "), body, 16)
	subtitle.add_theme_color_override("font_color", Color("b0bbce"))
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var progress := float(user_data.get("PlayedPercentage", 0))
	if progress > 0 and progress < 100:
		var bar := ProgressBar.new()
		bar.value = progress
		bar.show_percentage = false
		bar.custom_minimum_size.y = 4
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_theme_stylebox_override("background", Widgets.surface(Color("29374b"), 2))
		bar.add_theme_stylebox_override("fill", Widgets.surface(Color("6de3cf"), 2))
		body.add_child(bar)

func _add_artwork(image_frame: PanelContainer) -> void:
	if LibraryView.is_folder(item):
		var center := CenterContainer.new()
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		image_frame.add_child(center)
		var icon := TextureRect.new()
		icon.texture = preload("res://assets/icons/folder.svg")
		icon.custom_minimum_size = Vector2(96, 96)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.modulate = Color("8095b3")
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		center.add_child(icon)
		return
	var fallback := Label.new()
	fallback.text = "J"
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback.add_theme_font_size_override("font_size", 64)
	fallback.add_theme_color_override("font_color", Color("8095b3"))
	fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image_frame.add_child(fallback)
	var poster := TextureRect.new()
	poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if item.get("Type", "") == "Photo":
		poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image_frame.add_child(poster)
	artwork.fetch(poster, item)
