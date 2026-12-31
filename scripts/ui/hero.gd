class_name LibraryHero
extends PanelContainer

signal chosen(item: Dictionary)
var item: Dictionary
var artwork: ArtworkLoader

func _ready() -> void:
	custom_minimum_size.y = 240
	clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	theme_type_variation = &"HeroPanel"
	var poster := TextureRect.new()
	poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(poster)
	artwork.fetch(poster, item, true)
	var shade := TextureRect.new()
	shade.texture = get_theme_icon("shade")
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]: margin.add_theme_constant_override("margin_" + side, Widgets.style.window_padding)
	add_child(margin)
	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", Widgets.style.control_gap)
	margin.add_child(text)
	var title := Widgets.label(item.get("Name", "Untitled"), text, Widgets.style.hero_title_size)
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var description := Widgets.label(str(item.get("Overview") if item.get("Overview") else "No description available."), text, Widgets.style.metadata_size)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.max_lines_visible = 2
	description.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	text.add_child(row)
	Widgets.button("View details", func(): chosen.emit(item), row).theme_type_variation = &"AccentButton"
