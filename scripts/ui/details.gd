class_name DetailsView
extends VBoxContainer

signal play_requested(item: Dictionary)
signal play_from_start_requested(item: Dictionary)
signal version_requested(item: Dictionary)
signal back_requested
signal person_requested(person: Dictionary)

var item: Dictionary
var api: JellyfinClient
var initial_season: Dictionary = {}
var initial_scroll := Vector2i(-1, -1)
var _initial_series_generation := 0
var artwork: ArtworkLoader
var scroll: ScrollContainer
var body: VBoxContainer
var series_browser: SeriesBrowser
var play_button: Button
var play_from_start_button: Button
var version_button: Button
var watched_control: VBoxContainer
var favourite_control: VBoxContainer
var resume_label: Label
var resume_progress: ProgressBar
var back_button: Button
var title_label: Label
var overview_label: Label
var poster: TextureRect
var backdrop: TextureRect
var cast_carousel: CastCarousel
var series_playback_status: Label
var series_playback_loading := false
var _series_request := 0
var movie_parts_view: MoviePartsView
var extras_view: VBoxContainer

func _ready() -> void:
	add_theme_constant_override("separation", Widgets.style.group_gap)
	if artwork == null: artwork = api.artwork_loader()
	var navigation := HBoxContainer.new()
	navigation.add_theme_constant_override("separation", Widgets.style.control_gap)
	add_child(navigation)
	back_button = Widgets.button("Back to library", func(): back_requested.emit(), navigation)
	back_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", Widgets.style.column_gap)
	scroll.add_child(body)
	_build_header()
	if MovieParts.is_multipart(item):
		movie_parts_view = MoviePartsView.new()
		movie_parts_view.api = api
		movie_parts_view.item = item
		movie_parts_view.play_requested.connect(func(part: Dictionary): play_requested.emit(part))
		body.add_child(movie_parts_view)
	_build_information()
	var item_type := str(item.get("Type", ""))
	if item_type == "Series": _build_people()
	if item_type in ["Movie", "Series", "MusicVideo"]:
		extras_view = preload("res://scripts/ui/extras_view.gd").new()
		extras_view.api = api
		extras_view.artwork = artwork
		extras_view.item_id = str(item.Id)
		extras_view.return_item = item
		extras_view.play_requested.connect(func(extra: Dictionary): play_requested.emit(extra))
		extras_view.version_requested.connect(func(extra: Dictionary): version_requested.emit(extra))
		body.add_child(extras_view)
	if item_type == "Series":
		hidden.connect(_finish_series_request)
		play_requested.connect(_finish_series_request.unbind(1))
		series_browser = SeriesBrowser.new()
		series_browser.scroll = scroll
		series_browser.api = api
		series_browser.artwork = artwork
		series_browser.series_id = str(item.Id)
		series_browser.series_item = item
		series_browser.navigation_host = navigation
		series_browser.selected_season = initial_season
		series_browser.play_requested.connect(func(episode: Dictionary): play_requested.emit(episode))
		series_browser.version_requested.connect(func(episode: Dictionary): version_requested.emit(episode))
		series_browser.section_changed.connect(_position_scroll)
		body.add_child(series_browser)
		_initial_series_generation = series_browser.generation
	else:
		_build_people()
	if initial_scroll.y >= 0: _position_scroll()

func _build_header() -> void:
	var hero := PanelContainer.new()
	hero.theme_type_variation = &"DetailsPanel"
	body.add_child(hero)
	backdrop = _image(hero)
	artwork.fetch(backdrop, item, true)
	for direction in ["horizontal", "vertical"]:
		var shade := _image(hero)
		shade.stretch_mode = TextureRect.STRETCH_SCALE
		shade.texture = hero.get_theme_icon(direction)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, Widgets.style.window_padding)
	hero.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Widgets.style.portrait_gap)
	margin.add_child(row)
	_build_poster(row)
	var summary := VBoxContainer.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	summary.add_theme_constant_override("separation", Widgets.style.control_gap)
	row.add_child(summary)
	title_label = _wrapped(DetailsMetadata.title(item), summary, Widgets.style.details_title_size)
	_build_header_metadata(summary)
	_build_playback(summary)
	_build_title_actions(summary)

func _build_poster(row: HBoxContainer) -> void:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(220, 330)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.theme_type_variation = &"PosterFrame"
	row.add_child(frame)
	frame.visible = size.x >= 760
	resized.connect(func(): frame.visible = size.x >= 760)
	var fallback := Widgets.label("No poster available", frame, Widgets.style.metadata_size)
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	poster = _image(frame)
	poster.accessibility_name = "Poster for " + str(item.get("Name", "Untitled"))
	artwork.fetch(poster, item)

func _build_header_metadata(summary: VBoxContainer) -> void:
	var values := DetailsMetadata.facts(item)
	var facts := HFlowContainer.new()
	facts.add_theme_constant_override("h_separation", Widgets.style.group_gap)
	facts.add_theme_constant_override("v_separation", Widgets.style.label_gap)
	summary.add_child(facts)
	for fact in values:
		var label := Widgets.label(fact, facts, Widgets.style.metadata_size)
		label.add_theme_color_override("font_color", Widgets.style.metadata)
	facts.visible = not values.is_empty()
	var genres: Array = item.get("Genres", []) if item.get("Genres") else []
	if not genres.is_empty(): _muted(", ".join(genres), summary, Widgets.style.metadata_size)
	var taglines: Array = item.get("Taglines", []) if item.get("Taglines") else []
	if not taglines.is_empty(): _wrapped(str(taglines[0]), summary)

func _build_playback(parent: VBoxContainer) -> void:
	var is_series: bool = item.get("Type", "") == "Series"
	var user: Dictionary = item.get("UserData", {}) if item.get("UserData") else {}
	var position := int(user.get("PlaybackPositionTicks", 0))
	var actions := _action_row(parent)
	play_button = Widgets.button("Play series" if is_series else ("Resume" if position > 0 else "Play movie"), _play_item, actions)
	play_button.custom_minimum_size = Vector2(160, 60)
	play_button.icon = preload("res://assets/icons/material/play_arrow.svg")
	play_button.add_theme_constant_override("icon_max_width", Widgets.style.action_icon_size)
	play_button.add_theme_constant_override("h_separation", Widgets.style.control_gap)
	play_button.theme_type_variation = &"PlayButton"
	if is_series:
		play_button.tooltip_text = "Start the first episode or continue where you left off."
		series_playback_status = _muted("", parent, Widgets.style.metadata_size)
		series_playback_status.hide()
		return
	if position > 0:
		play_from_start_button = Widgets.button("Play from start", func(): play_from_start_requested.emit(item), actions)
		play_from_start_button.custom_minimum_size.y = 60
		_build_resume_status(parent, position)

func _build_resume_status(parent: VBoxContainer, position: int) -> void:
	var status := _action_row(parent)
	resume_label = Widgets.label("Continue from " + DetailsMetadata.duration(position), status, Widgets.style.compact_size)
	resume_label.add_theme_color_override("font_color", Widgets.style.metadata)
	var runtime := int(item.get("RunTimeTicks", 0) if item.get("RunTimeTicks") else 0)
	if runtime <= 0: return
	resume_progress = ProgressBar.new()
	resume_progress.show_percentage = false
	resume_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resume_progress.custom_minimum_size = Vector2(128, 5)
	resume_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	resume_progress.theme_type_variation = &"ResumeProgress"
	resume_progress.value = 100.0 * float(position) / runtime
	status.add_child(resume_progress)

func _build_title_actions(parent: VBoxContainer) -> void:
	var actions := _action_row(parent)
	var type := str(item.get("Type", ""))
	if type in ["Movie", "Episode"]:
		watched_control = preload("res://scripts/ui/watched_control.gd").new()
		watched_control.api = api
		watched_control.item = item
		watched_control.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		watched_control.changed.connect(_refresh_playback_state)
		actions.add_child(watched_control)
		watched_control.button.add_theme_font_size_override("font_size", Widgets.style.compact_size)
	if type in ["Movie", "Series", "Video", "MusicVideo"]:
		favourite_control = preload("res://scripts/ui/favourite_control.gd").new()
		favourite_control.api = api
		favourite_control.item = item
		favourite_control.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		actions.add_child(favourite_control)
		favourite_control.button.add_theme_font_size_override("font_size", Widgets.style.compact_size)
	var sources: Array = item.get("MediaSources", []) if item.get("MediaSources") else []
	if type != "Series" and sources.size() > 1:
		version_button = Widgets.button("Choose version", func(): version_requested.emit(item), actions)
		version_button.add_theme_font_size_override("font_size", Widgets.style.compact_size)
		version_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	actions.visible = actions.get_child_count() > 0

func _action_row(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", Widgets.style.control_gap)
	row.add_theme_constant_override("v_separation", Widgets.style.list_gap)
	parent.add_child(row)
	return row

func _finish_series_request() -> void:
	if not series_playback_loading: return
	_series_request += 1
	series_playback_loading = false
	play_button.disabled = false
	play_button.text = "Play series"

func _play_item() -> void:
	if item.get("Type", "") != "Series":
		play_requested.emit(item)
		return
	if series_playback_loading: return
	var current := _series_request
	series_playback_loading = true
	play_button.disabled = true
	play_button.text = "Loading episode..."
	series_playback_status.hide()
	var result := await api.series_playback(str(item.Id))
	if current != _series_request or not is_inside_tree(): return
	_finish_series_request()
	if not result.ok:
		series_playback_status.text = "Could not load an episode. Try again."
		series_playback_status.show()
		return
	var episodes: Array = result.data.get("Items", [])
	if episodes.is_empty():
		series_playback_status.text = "No episodes available for this series."
		series_playback_status.show()
		return
	var episode: Dictionary = episodes[0].duplicate(true)
	episode["Type"] = "Episode"
	episode["SeriesId"] = str(item.Id)
	play_requested.emit(episode)

func _refresh_playback_state() -> void:
	var position := int(item.UserData.get("PlaybackPositionTicks", 0))
	play_button.text = "Resume" if position > 0 else ("Play episode" if item.get("Type") == "Episode" else "Play movie")
	if is_instance_valid(play_from_start_button): play_from_start_button.visible = position > 0
	if is_instance_valid(resume_label):
		resume_label.visible = position > 0
		resume_label.text = "Continue from " + DetailsMetadata.duration(position)
	if is_instance_valid(resume_progress):
		resume_progress.visible = position > 0
		resume_progress.value = 100.0 * float(position) / int(item.RunTimeTicks)

func _build_information() -> void:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", Widgets.style.content_gap)
	body.add_child(section)
	Widgets.label("Overview", section, Widgets.style.section_size)
	overview_label = _wrapped(str(item.get("Overview") if item.get("Overview") else "No description available."), section)
	overview_label.add_theme_constant_override("line_spacing", Widgets.style.overview_line_spacing)
	var media := DetailsMetadata.streams(item)
	var studios: Array = item.get("Studios", []) if item.get("Studios") else []
	var studio_names: Array[String] = []
	for studio in studios:
		if studio.get("Name"): studio_names.append(str(studio.Name))
	if not studio_names.is_empty(): media["Studios"] = ", ".join(studio_names)
	if media.is_empty(): return
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", Widgets.style.control_gap)
	body.add_child(info)
	for key in media:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", Widgets.style.group_gap)
		info.add_child(row)
		var label := _muted(str(key), row, Widgets.style.metadata_size)
		label.custom_minimum_size.x = 90
		label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_wrapped(str(media[key]), row, Widgets.style.metadata_size)

func _build_people() -> void:
	var people: Array = item.get("People", []) if item.get("People") else []
	if people.is_empty(): return
	cast_carousel = CastCarousel.new()
	cast_carousel.people = people
	cast_carousel.page_scroll = scroll
	cast_carousel.artwork = artwork
	cast_carousel.person_selected.connect(person_requested.emit)
	body.add_child(cast_carousel)

func _image(parent: Node) -> TextureRect:
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(image)
	return image

func credit_scroll_position() -> Vector2i:
	return Vector2i(cast_carousel.scroll.scroll_horizontal if cast_carousel else 0, scroll.scroll_vertical)

func _position_scroll() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree(): return
	if initial_scroll.y >= 0 and (not series_browser or series_browser.generation == _initial_series_generation):
		scroll.scroll_vertical = initial_scroll.y
		if cast_carousel: cast_carousel.scroll.scroll_horizontal = initial_scroll.x
	elif series_browser:
		scroll.scroll_vertical = int(series_browser.position.y)

func _wrapped(text: String, parent: Node, font_size: int = Widgets.style.body_size) -> Label:
	var label := Widgets.label(text, parent, font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _muted(text: String, parent: Node, font_size: int = Widgets.style.body_size) -> Label:
	var label := _wrapped(text, parent, font_size)
	label.add_theme_color_override("font_color", Widgets.style.secondary)
	return label
