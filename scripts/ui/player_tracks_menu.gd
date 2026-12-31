class_name PlayerTracksMenu
extends VBoxContainer

signal audio_selected(index: int)
signal subtitle_selected(index: int)

var state_provider: Callable
var kind := "Subtitle"
var scroll := ScrollContainer.new()
var body: VBoxContainer
var buttons: Dictionary = {}
var automatic_button: Button
var status_row := HBoxContainer.new()
var subtitle_status: Label
var retry_button: Button
var maximum_height := 420.0

func _ready() -> void:
	add_theme_constant_override("separation", Widgets.style.list_gap)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", Widgets.style.list_gap)
	scroll.add_child(body)
	body.minimum_size_changed.connect(_fit_list)
	status_row.custom_minimum_size.y = 60
	status_row.add_theme_constant_override("separation", Widgets.style.control_gap)
	add_child(status_row)
	subtitle_status = Widgets.label("", status_row, Widgets.style.small_size)
	subtitle_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	subtitle_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	retry_button = Widgets.button("Retry", _retry_subtitle, status_row)
	retry_button.accessibility_name = "Retry loading subtitles"
	retry_button.theme_type_variation = &"MenuAction"
	status_row.hide()

func refresh() -> void:
	var scroll_position := scroll.scroll_vertical
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	buttons.clear()
	automatic_button = null
	status_row.hide()
	if not state_provider.is_valid(): return
	var state: Dictionary = state_provider.call()
	var session: PlaybackSession = state.session
	var subtitles: SubtitleTrack = state.subtitles
	var busy: bool = state.get("busy", false)
	var streams: Array = session.source.get("MediaStreams", []).filter(func(stream): return stream.get("Type", "") == kind)
	if streams.is_empty():
		_hint("No subtitles available." if kind == "Subtitle" else "No audio tracks.")
	else:
		_build_buttons(streams, session, subtitles, busy)
		if kind == "Subtitle": _show_subtitle_status(subtitles, busy)
	_fit_list()
	scroll.set_deferred("scroll_vertical", scroll_position)

func _build_buttons(streams: Array, session: PlaybackSession, subtitles: SubtitleTrack, busy: bool) -> void:
	var original := session.active_playback_mode == "original"
	var group := ButtonGroup.new()
	var selected := subtitles.index if kind == "Subtitle" else session.selected_audio_index()
	if original and kind == "Subtitle" and streams.any(func(stream): return not SubtitleTrack.supported(stream)):
		_hint("Select Automatic to use picture subtitles.")
		automatic_button = _button("Use Automatic for this video", func():
			session.active_playback_mode = "auto"
			refresh())
		automatic_button.disabled = busy
	if kind == "Subtitle": _track_button("Off", -1, selected, group, busy)
	for stream in streams:
		var index := int(stream.get("Index", -1))
		var label := str(stream.get("DisplayTitle", stream.get("Language", "Track %d" % index)))
		var supported := kind == "Audio" or SubtitleTrack.supported(stream)
		if not supported: label += "\nJellyfin converts the video."
		_track_button(label, index, selected, group, busy or (original and not supported))

func _fit_list() -> void:
	var list_height := maximum_height
	if status_row.visible:
		list_height -= status_row.custom_minimum_size.y + get_theme_constant("separation")
	scroll.custom_minimum_size.y = minf(list_height, body.get_combined_minimum_size().y)

func _track_button(label: String, index: int, selected: int, group: ButtonGroup, disabled: bool) -> void:
	var button := _button(label, func():
		if kind == "Audio": audio_selected.emit(index)
		else: subtitle_selected.emit(index))
	button.toggle_mode = true
	button.button_group = group
	button.set_pressed_no_signal(index == selected or (index == -1 and selected < 0))
	button.disabled = disabled
	button.theme_type_variation = &"MenuChoice"
	buttons[index] = button

func _button(label: String, callback: Callable) -> Button:
	var button := Widgets.button(label, callback, body)
	button.custom_minimum_size = Vector2(0, 60)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.accessibility_name = label
	button.add_theme_font_size_override("font_size", Widgets.style.metadata_size)
	button.theme_type_variation = &"MenuAction"
	return button

func _hint(text: String) -> Label:
	var label := Widgets.label(text, body, Widgets.style.small_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Widgets.style.hint)
	return label

func update_subtitle_status() -> void:
	if not is_visible_in_tree() or kind != "Subtitle" or not state_provider.is_valid(): return
	var state: Dictionary = state_provider.call()
	var subtitles: SubtitleTrack = state.subtitles
	for index in buttons: buttons[index].set_pressed_no_signal(index == subtitles.index)
	_show_subtitle_status(subtitles, state.get("busy", false))
	_fit_list()

func _show_subtitle_status(subtitles: SubtitleTrack, busy: bool) -> void:
	status_row.visible = not buttons.is_empty() and not subtitles.message.is_empty()
	subtitle_status.text = subtitles.message
	subtitle_status.add_theme_color_override("font_color", Widgets.style.playback_error if subtitles.load_failed else Widgets.style.hint)
	retry_button.visible = subtitles.load_failed
	retry_button.disabled = busy

func _retry_subtitle() -> void:
	var state: Dictionary = state_provider.call()
	var subtitles: SubtitleTrack = state.subtitles
	if subtitles.load_failed and not state.get("busy", false):
		subtitle_selected.emit(subtitles.index)
