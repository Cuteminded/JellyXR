extends PanelContainer

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = 270
	var frame := Widgets.surface(Color("151e2f"), 20, 32)
	frame.set_border_width_all(1)
	frame.border_color = Color("2b384e")
	add_theme_stylebox_override("panel", frame)
	var content := VBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	content.add_theme_constant_override("separation", 12)
	add_child(content)

	var tile := PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tile.custom_minimum_size = Vector2(76, 76)
	tile.add_theme_stylebox_override("panel", Widgets.surface(Color("243b46"), 20, 18))
	content.add_child(tile)
	var icon := TextureRect.new()
	icon.texture = preload("res://assets/icons/material/video_library.svg")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.modulate = Color("6de3cf")
	tile.add_child(icon)

	var title := Widgets.label("No downloads yet", content, 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var description := Widgets.label("Offline downloads are coming soon.\nDownloaded movies and episodes will appear here.", content, 21)
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_color_override("font_color", Color("a4aec0"))
