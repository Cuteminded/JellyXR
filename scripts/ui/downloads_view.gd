extends PanelContainer

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = 270
	theme_type_variation = &"DownloadsPanel"
	var content := VBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	content.add_theme_constant_override("separation", Widgets.style.control_gap)
	add_child(content)

	var tile := PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tile.custom_minimum_size = Vector2(76, 76)
	tile.theme_type_variation = &"DownloadsTile"
	content.add_child(tile)
	var icon := TextureRect.new()
	icon.texture = preload("res://assets/icons/material/video_library.svg")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.modulate = Widgets.style.accent
	tile.add_child(icon)

	var title := Widgets.label("No downloads yet", content, Widgets.style.large_size)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var description := Widgets.label("Offline downloads are coming soon.\nDownloaded movies and episodes will appear here.", content, Widgets.style.description_size)
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_color_override("font_color", Widgets.style.hint)
