class_name EpisodeCard
extends PanelContainer

signal chosen(item: Dictionary)
signal version_requested(item: Dictionary)

var item: Dictionary
var artwork: ArtworkLoader
var api: JellyfinClient
var watched_control: VBoxContainer
var watched_badge: Control
var facts_label: Label
var play_button: Button
var version_button: Button
var thumbnail: TextureRect
var title_label: Label
var overview_label: Label
var media_label := "episode"
var category := ""

func _ready() -> void:
	theme_type_variation = &"EpisodePanel"
	var row := BoxContainer.new()
	row.add_theme_constant_override("separation", Widgets.style.episode_column_gap)
	add_child(row)
	row.vertical = size.x < 740
	resized.connect(func(): row.vertical = size.x < 740)
	var image_column := VBoxContainer.new()
	image_column.add_theme_constant_override("separation", Widgets.style.control_gap)
	image_column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	image_column.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(image_column)
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(240, 135)
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.theme_type_variation = &"EpisodeFrame"
	image_column.add_child(frame)
	var fallback := Widgets.label("No preview available", frame, Widgets.style.metadata_size)
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	thumbnail = TextureRect.new()
	thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumbnail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(thumbnail)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", Widgets.style.control_gap)
	row.add_child(text)
	title_label = _label("", text, Widgets.style.section_size)
	watched_badge = Widgets.watched_badge(frame)
	facts_label = _label("", text, Widgets.style.metadata_size)
	facts_label.add_theme_color_override("font_color", Widgets.style.secondary)
	overview_label = _label("", text, Widgets.style.body_size)
	play_button = Widgets.button("", func(): chosen.emit(item), image_column)
	play_button.custom_minimum_size = Vector2(190, 56)
	watched_control = preload("res://scripts/ui/watched_control.gd").new()
	watched_control.api = api
	watched_control.item = item
	watched_control.changed.connect(_refresh_user_data)
	image_column.add_child(watched_control)
	watched_control.button.size_flags_horizontal = Control.SIZE_FILL
	set_item(item)

func set_item(value: Dictionary) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus and is_ancestor_of(focus): focus.release_focus()
	item = value
	artwork.clear(thumbnail)
	artwork.fetch(thumbnail, item)
	title_label.text = DetailsMetadata.title(item, media_label.capitalize())
	overview_label.text = str(item.get("Overview") if item.get("Overview") else "No description available.")
	watched_control.item = item
	watched_control.status.hide()
	watched_control._refresh()
	_refresh_user_data()
	var sources: Array = item.get("MediaSources", []) if item.get("MediaSources") else []
	if sources.size() > 1 and version_button == null:
		version_button = Widgets.button("Choose version", func(): version_requested.emit(item), play_button.get_parent())
	if version_button:
		version_button.visible = sources.size() > 1
		version_button.accessibility_name = "Choose version of " + title_label.text

func _refresh_user_data() -> void:
	var user: Dictionary = item.get("UserData", {}) if item.get("UserData") else {}
	var position := int(user.get("PlaybackPositionTicks", 0))
	var facts := DetailsMetadata.facts(item)
	if not category.is_empty(): facts.push_front(category)
	if position > 0: facts.append("Continue from " + DetailsMetadata.duration(position))
	facts_label.text = "  /  ".join(facts)
	watched_badge.visible = user.get("Played", false)
	play_button.text = ("Resume " if position > 0 else "Play ") + media_label
	play_button.accessibility_name = play_button.text + " " + title_label.text + (", watched" if user.get("Played", false) else "")

func _label(value: String, parent: Node, font_size: int) -> Label:
	var label := Widgets.label(value, parent, font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_constant_override("line_spacing", Widgets.style.episode_line_spacing)
	return label
