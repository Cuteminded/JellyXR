class_name SettingsView
extends VBoxContainer

signal screen_changed
signal screen_follow_changed
signal environment_changed
signal room_lighting_changed
signal playback_changed
signal library_changed
signal retry_libraries_requested
signal status(message: String)
signal sign_out

var subtitles: SubtitleTrack
var subtitle_timing_enabled := false
var subtitle_controls: SubtitleSettings
var settings: JellyXRSettings
var original_playback_available := true
var api: JellyfinClient
var profile_icon: TextureRect
var profile_artwork: ArtworkLoader
var projection_mode := VideoProjection.Mode.SCREEN
var passthrough_supported := false
var sort_choices: GridContainer
var screen_dimensions: GridContainer
var reset_screen_button: Button
var playback_choices: VBoxContainer
var transcode_choices: HFlowContainer
var transcode_fps_choices: HFlowContainer
var sections: Array[VBoxContainer] = []
var scroll: ScrollContainer
var dragging_slider := false
var navigation_host: Container
var navigation: GridContainer
var navigation_buttons: Array[Button] = []
var section_heading: Label
var sort_order_choices: HBoxContainer
var environment_choices: VBoxContainer
var environment_buttons: Dictionary = {}
var room_lighting_slider: HSlider
var screen_lighting_slider: HSlider
var follow_switch: CheckButton
var hardware_labels: Dictionary = {}
var video_backend: VideoBackend
var decoder_codecs: HFlowContainer
var last_decoder_summary := ""
var controller_controls: ControllerSettings
var library_results: Dictionary = {}
var library_list: VBoxContainer
var library_popup: LibrarySettingsPopup
var library_hidden_labels: Dictionary = {}

const LibrarySettingsPopup = preload("res://scripts/ui/library_settings_popup.gd")
const SECTION_TITLES := ["Library", "Screen", "Environment", "Playback", "Subtitles", "Controls", "Info", "Account"]
const ACCOUNT_SECTION := 7
const SECTION_ICONS := [
	preload("res://assets/icons/material/video_library.svg"),
	preload("res://assets/icons/material/tv.svg"),
	preload("res://assets/icons/material/home.svg"),
	preload("res://assets/icons/material/play_arrow.svg"),
	preload("res://assets/icons/material/subtitles.svg"),
	preload("res://assets/icons/material/controller.svg"),
	preload("res://assets/icons/material/info.svg"),
	preload("res://assets/icons/material/account.svg")
]

func disable_screen_follow() -> void:
	if is_instance_valid(follow_switch): follow_switch.set_pressed_no_signal(false)

func _ready() -> void:
	add_theme_constant_override("separation", 20)
	_build_navigation()
	section_heading = Widgets.label(SECTION_TITLES[0], self, 28)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	for index in range(SECTION_TITLES.size()):
		var section := VBoxContainer.new()
		section.add_theme_constant_override("separation", 24)
		section.visible = index == 0
		body.add_child(section)
		sections.append(section)
	_build_library(sections[0])
	_build_screen(sections[1])
	_build_environment(sections[2])
	_build_playback(sections[3])
	_build_transcode_options(sections[3])
	_build_transcode_fps(sections[3])
	subtitle_controls = SubtitleSettings.new()
	subtitle_controls.settings = settings
	subtitle_controls.subtitles = subtitles
	subtitle_controls.timing_enabled = subtitle_timing_enabled
	subtitle_controls.appearance_changed.connect(func(): screen_changed.emit())
	_card(sections[4], "Subtitle appearance and timing").add_child(subtitle_controls)
	subtitle_controls.refresh()
	_build_controller_rebinding(sections[5])
	_build_info(sections[6])
	_build_account(sections[ACCOUNT_SECTION])
	resized.connect(_adapt_columns)
	scroll.resized.connect(_adapt_columns)
	_adapt_columns()

func _build_navigation() -> void:
	navigation = GridContainer.new()
	navigation.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	navigation.add_theme_constant_override("v_separation", 8)
	navigation.add_theme_constant_override("h_separation", 8)
	navigation_host.add_child(navigation)
	var group := ButtonGroup.new()
	for index in range(SECTION_TITLES.size()):
		var title: String = SECTION_TITLES[index]
		var button := Widgets.button(title, func(): _show_section(index), navigation)
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = index == 0
		button.accessibility_name = title
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.icon = SECTION_ICONS[index]
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 24)
		button.add_theme_constant_override("h_separation", 12)
		button.add_theme_font_size_override("font_size", 19)
		button.custom_minimum_size = Vector2(0, 64)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_control(button)
		navigation_buttons.append(button)
	navigation.move_child(navigation_buttons[ACCOUNT_SECTION], 0)

func _show_section(index: int) -> void:
	for section_index in range(sections.size()):
		sections[section_index].visible = section_index == index
	navigation_buttons[index].button_pressed = true
	section_heading.text = SECTION_TITLES[index]
	scroll.scroll_vertical = 0
	if index == 6: _refresh_hardware_info()
	if index == ACCOUNT_SECTION: _load_account_photo()

func _card(parent: VBoxContainer, title: String = "") -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Widgets.surface(Color("162133"), 20, 20))
	parent.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	panel.add_child(body)
	if not title.is_empty(): Widgets.label(title, body, 26)
	return body

func _style_control(control: Button) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var color := Color("202a3d")
		if state in ["hover", "disabled"]: color = Color("34435b")
		if state in ["pressed", "hover_pressed"]: color = Widgets.SELECTED_BUTTON_COLOR
		if state == "focus": color = Color(0, 0, 0, 0)
		var style := Widgets.surface(color, 12, 12)
		if state in ["hover", "hover_pressed", "focus"]:
			style.set_border_width_all(3)
			style.border_color = Color("6de3cf")
		control.add_theme_stylebox_override(state, style)
	control.add_theme_color_override("font_disabled_color", Color("8793a8"))

func _hint(message: String, parent: Node) -> void:
	var label := Widgets.label(message, parent, 18)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("a4aec0"))

func _build_library(parent: VBoxContainer) -> void:
	var library_card := _card(parent, "Library settings")
	library_list = VBoxContainer.new()
	library_list.add_theme_constant_override("separation", 6)
	library_card.add_child(library_list)
	library_popup = LibrarySettingsPopup.new()
	library_popup.settings = settings
	library_popup.saved.connect(_library_preferences_saved)
	add_child(library_popup)
	parent.visibility_changed.connect(func():
		if not parent.is_visible_in_tree(): library_popup.dismiss())
	set_library_results(library_results)
	_hint("Choose how to sort your libraries. Home shows the newest additions first.", parent)
	var order_card := _card(parent, "Sort order")
	sort_order_choices = HBoxContainer.new()
	sort_order_choices.add_theme_constant_override("separation", 12)
	order_card.add_child(sort_order_choices)
	var order_group := ButtonGroup.new()
	for value in ["Ascending", "Descending"]:
		_choice(value, value == settings.library_sort_order, order_group, sort_order_choices,
			func(): settings.library_sort_order = value; _save())
	_hint("Ascending sorts A to Z, lowest to highest, or oldest to newest. Descending reverses the order. This setting does not affect Random.", order_card)
	var sort_card := _card(parent, "Sort by")
	sort_choices = GridContainer.new()
	sort_choices.add_theme_constant_override("h_separation", 8)
	sort_choices.add_theme_constant_override("v_separation", 8)
	sort_card.add_child(sort_choices)
	var group := ButtonGroup.new()
	for option in JellyXRSettings.LIBRARY_SORT_OPTIONS:
		_choice(option[0], option[1] == settings.library_sort_by, group, sort_choices,
			func(): settings.library_sort_by = option[1]; _save())

func set_library_results(result: Dictionary) -> void:
	library_results = result
	if library_list == null: return
	library_hidden_labels.clear()
	for child in library_list.get_children():
		library_list.remove_child(child)
		child.queue_free()
	if result.is_empty():
		_hint("Loading libraries...", library_list)
		return
	if not result.ok:
		_hint("Could not load libraries.", library_list)
		_style_control(Widgets.button("Retry libraries", func(): retry_libraries_requested.emit(), library_list))
		return
	for item in result.data.get("Items", []):
		var id := str(item.get("Id", ""))
		if id.is_empty(): continue
		_add_library_row(id, str(item.get("Name", "Library")), UiShell.collection_type(item))
	if library_list.get_child_count() == 0: _hint("No libraries available.", library_list)

func _add_library_row(id: String, title: String, library_type: String) -> void:
	var supported := UiShell.supports_library_type(library_type)
	if library_list.get_child_count() > 0:
		var divider := HSeparator.new()
		var line := StyleBoxLine.new()
		line.color = Color("2b384c")
		line.thickness = 1
		divider.add_theme_stylebox_override("separator", line)
		library_list.add_child(divider)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	library_list.add_child(row)
	var labels := VBoxContainer.new()
	labels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	labels.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(labels)
	var label := Widgets.label(title, labels, 20)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var message := "Hidden from sidebar" if supported else "JellyXR doesn't support this library type yet."
	var library_status := Widgets.label(message, labels, 17)
	library_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	library_status.add_theme_color_override("font_color", Color("a4aec0"))
	if supported:
		library_status.visible = settings.library_preferences(id).hidden
		library_hidden_labels[id] = library_status
	var edit := Button.new()
	edit.text = "Edit"
	edit.accessibility_name = "Edit %s" % title
	edit.custom_minimum_size = Vector2(96, 56)
	edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	edit.disabled = not supported
	if supported:
		edit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		edit.pressed.connect(library_popup.edit.bind(id, title, edit, library_type == "boxsets"))
	_style_control(edit)
	row.add_child(edit)

func _library_preferences_saved(id: String) -> void:
	if library_hidden_labels.has(id): library_hidden_labels[id].visible = settings.library_preferences(id).hidden
	library_changed.emit()

func _build_controller_rebinding(parent: VBoxContainer) -> void:
	parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	controller_controls = ControllerSettings.new()
	controller_controls.bindings = settings.controller_bindings
	controller_controls.controller_profiles = settings.controller_profiles
	controller_controls.changed.connect(_save_controller_bindings)
	parent.add_child(controller_controls)

func _save_controller_bindings() -> void:
	var result := settings.save()
	controller_controls.show_save_result(result)
	status.emit("Settings saved." if result == OK else "Could not save settings. Check available storage and try again.")

func _build_account(parent: VBoxContainer) -> void:
	var card := _card(parent, "Jellyfin account")
	var profile_row := HBoxContainer.new()
	profile_row.add_theme_constant_override("separation", 12)
	card.add_child(profile_row)
	profile_icon = TextureRect.new()
	profile_icon.texture = SECTION_ICONS[ACCOUNT_SECTION]
	profile_icon.custom_minimum_size = Vector2(48, 48)
	profile_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	profile_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	profile_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	profile_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_row.add_child(profile_icon)
	var username := api.user_name if api != null and not api.user_name.is_empty() else "Unavailable"
	_info_detail("Username", username, profile_row)
	var button := Widgets.button("Sign out", func(): sign_out.emit(), card)
	_style_control(button)

func _load_account_photo() -> void:
	if api == null or profile_artwork != null: return
	profile_artwork = ArtworkLoader.new()
	profile_artwork.api = api
	add_child(profile_artwork)
	profile_artwork.fetch_profile(profile_icon)

func _build_info(parent: VBoxContainer) -> void:
	var app_card := _card(parent, str(ProjectSettings.get_setting("application/config/name", "jellyXR")))
	_info_detail("App version", str(ProjectSettings.get_setting("application/config/version", "Unknown")), app_card)
	var build_card := _card(parent, "Build information")
	_info_detail("Platform", OS.get_name(), build_card)
	_info_detail("Architecture", Engine.get_architecture_name(), build_card)
	_info_detail("Build type", "Debug" if OS.is_debug_build() else "Release", build_card)
	var hardware_card := _card(parent, "VR hardware")
	for title in ["Headset", "Left controller", "Right controller"]:
		hardware_labels[title] = _info_detail(title, "N/A", hardware_card)
	var decoder_card := _card(parent, "Hardware video decoding")
	hardware_labels["Startup check"] = _info_detail("Startup check", "Checking hardware decoders...", decoder_card)
	decoder_codecs = HFlowContainer.new()
	decoder_codecs.add_theme_constant_override("h_separation", 8)
	decoder_codecs.add_theme_constant_override("v_separation", 8)
	decoder_card.add_child(decoder_codecs)
	decoder_codecs.hide()
	decoder_card.add_child(HSeparator.new())
	hardware_labels["Current playback"] = _info_detail("Current playback", "Waiting for video", decoder_card)
	var refresh := Timer.new()
	refresh.wait_time = 1.0
	refresh.timeout.connect(_refresh_hardware_info)
	add_child(refresh)
	refresh.start()

func _info_detail(title: String, value: String, parent: Container) -> Label:
	var row := VBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	_hint(title, row)
	var label := Widgets.label(value, row, 24)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.accessibility_name = title + ": " + value
	return label

func _refresh_hardware_info() -> void:
	if not sections[6].is_visible_in_tree(): return
	var headset := preload("res://scripts/vr/headset_name.gd").current()
	var values := {
		"Headset": headset,
		"Left controller": _controller_name("left_hand"),
		"Right controller": _controller_name("right_hand"),
		"Current playback": "Waiting for video"
	}
	var summary := "Hardware decoder information is unavailable."
	if video_backend != null:
		summary = video_backend.decoder_summary()
		match video_backend.active_decode_support():
			VideoBackend.DecodeSupport.HARDWARE: values["Current playback"] = "Hardware decoding"
			VideoBackend.DecodeSupport.UNSUPPORTED: values["Current playback"] = "Software decoding"
	for title in values:
		var value: String = values[title]
		if value.is_empty(): value = "N/A"
		var label: Label = hardware_labels[title]
		label.text = value
		label.accessibility_name = title + ": " + value
	_refresh_decoder_summary(summary)

func _refresh_decoder_summary(summary: String) -> void:
	if summary == last_decoder_summary: return
	last_decoder_summary = summary
	for child in decoder_codecs.get_children():
		decoder_codecs.remove_child(child)
		child.queue_free()
	var label: Label = hardware_labels["Startup check"]
	var codecs := ""
	label.text = summary
	var desktop := summary.split(" reports support at ", false, 1)
	if desktop.size() == 2:
		var result := desktop[1].split(" for ", false, 1)
		if result.size() == 2:
			var backend: String = {"d3d11va": "Direct3D 11", "vaapi": "VA-API"}.get(desktop[0], desktop[0])
			label.text = backend
			codecs = result[1]
	elif summary.begins_with("Android reported hardware decoders for "):
		label.text = "Android MediaCodec"
		codecs = summary.trim_prefix("Android reported hardware decoders for ")
	elif summary.begins_with("V4L2 reported hardware decoders for "):
		label.text = "V4L2"
		codecs = summary.trim_prefix("V4L2 reported hardware decoders for ")
	label.accessibility_name = "Startup check: " + label.text
	for codec in codecs.trim_suffix(".").split(", ", false):
		var badge := PanelContainer.new()
		var style := Widgets.surface(Color("24344a"), 8, 10)
		style.content_margin_top = 5
		style.content_margin_bottom = 5
		badge.add_theme_stylebox_override("panel", style)
		decoder_codecs.add_child(badge)
		Widgets.label(codec, badge, 20)
	decoder_codecs.visible = decoder_codecs.get_child_count() > 0

func _controller_name(tracker_name: StringName) -> String:
	var profile := ControllerBindings.active_profile(tracker_name)
	if ControllerBindings.PROFILES.has(profile): return ControllerBindings.PROFILES[profile]["name"]
	if profile.is_empty() or profile in ["none", "/interaction_profiles/none"]: return "N/A"
	return profile.trim_prefix("/interaction_profiles/").replace("/", " ").capitalize()

func _build_playback(parent: VBoxContainer) -> void:
	parent = _card(parent, "Playback quality")
	if not original_playback_available:
		_hint("Turn off picture subtitles to use Original during playback.", parent)
	playback_choices = VBoxContainer.new()
	playback_choices.add_theme_constant_override("separation", 12)
	parent.add_child(playback_choices)
	var group := ButtonGroup.new()
	for option in [
		["Automatic", "auto", "Play the original file when supported. Otherwise, Jellyfin converts it."],
		["Original full resolution", "original", "Play the original file without conversion. Your device must support its format."],
		["Transcoded", "transcoded", "Always ask Jellyfin to convert the video."]
	]:
		var row := VBoxContainer.new()
		playback_choices.add_child(row)
		var choice := _choice(option[0], option[1] == settings.playback_mode, group, row,
			func(): _select_playback_mode(option[1]))
		choice.disabled = option[1] == "original" and not original_playback_available
		_hint(option[2], row)

func _select_playback_mode(value: String) -> void:
	if value == "original" and not original_playback_available: return
	settings.playback_mode = value
	_save_playback()

func _save_playback() -> void:
	_save()
	playback_changed.emit()

func _build_transcode_options(parent: VBoxContainer) -> void:
	parent = _card(parent, "Transcoded resolution")
	transcode_choices = _playback_choice_row(parent)
	var group := ButtonGroup.new()
	for resolution in JellyXRSettings.TRANSCODE_PRESETS:
		var preset: Dictionary = JellyXRSettings.TRANSCODE_PRESETS[resolution]
		_choice(preset.label, settings.transcode_resolution == resolution, group, transcode_choices,
			func(): settings.transcode_resolution = resolution; _save_playback())
	_hint("Sets the maximum resolution when Automatic or Transcoded converts the video. Smaller videos keep their size.", parent)

func _build_transcode_fps(parent: VBoxContainer) -> void:
	parent = _card(parent, "Maximum transcoding frame rate")
	transcode_fps_choices = _playback_choice_row(parent)
	var group := ButtonGroup.new()
	for fps in JellyXRSettings.TRANSCODE_MAX_FPS_OPTIONS:
		_choice("%d fps" % fps, settings.transcode_max_fps == fps, group, transcode_fps_choices,
			func(): settings.transcode_max_fps = fps; _save_playback())
	_hint("Applies when Automatic or Transcoded converts the video.", parent)

func _playback_choice_row(parent: VBoxContainer) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 12)
	row.add_theme_constant_override("v_separation", 12)
	parent.add_child(row)
	return row

func _choice(title: String, selected: bool, group: ButtonGroup, parent: Node, action: Callable) -> CheckBox:
	var choice := CheckBox.new()
	choice.text = title
	choice.accessibility_name = title
	choice.button_group = group
	choice.button_pressed = selected
	choice.custom_minimum_size = Vector2(0, 56)
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_control(choice)
	choice.pressed.connect(action)
	parent.add_child(choice)
	return choice

func _build_screen(parent: VBoxContainer) -> void:
	_build_screen_position(parent)

func _build_screen_position(parent: VBoxContainer) -> void:
	parent = _card(parent)
	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", 18)
	header.add_theme_constant_override("v_separation", 12)
	parent.add_child(header)
	Widgets.label("Screen position", header, 26).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_screen_button = Widgets.button("Reset to defaults", _reset_screen, header)
	reset_screen_button.tooltip_text = "Reset screen size and position. Keep your environment and video format."
	_hint(_screen_position_hint(), parent)
	screen_dimensions = GridContainer.new()
	screen_dimensions.columns = 2
	screen_dimensions.add_theme_constant_override("h_separation", 24)
	screen_dimensions.add_theme_constant_override("v_separation", 18)
	parent.add_child(screen_dimensions)
	for entry in [["Width", "width", 1.5, 7.0, " m"], ["Distance", "distance", 1.5, 8.0, " m"], ["Height", "height", -2.0, 2.0, " m"], ["Curvature", "curvature", 0.0, 1.2, ""]]:
		var slider := _slider(entry, screen_dimensions, screen_changed)
		slider.editable = not settings.has_fixed_screen() and projection_mode == VideoProjection.Mode.SCREEN

func _screen_position_hint() -> String:
	if projection_mode != VideoProjection.Mode.SCREEN:
		return "Screen position does not affect 180° or 360° video. Recenter to change your forward direction."
	if settings.has_fixed_screen():
		return "%s has a fixed screen. Choose Void or Passthrough on the Environment page to adjust it." % settings.environment
	return "Set the screen size, distance, height and curve."

func _build_environment(parent: VBoxContainer) -> void:
	_hint("Choose a background for your screen.", parent)
	environment_choices = VBoxContainer.new()
	environment_choices.add_theme_constant_override("separation", 16)
	parent.add_child(environment_choices)
	var adjustable := _card(environment_choices, "Adjustable screen")
	var fixed := _card(environment_choices, "Fixed screen")
	var group := ButtonGroup.new()
	var descriptions := {
		"Void": "A dark background. Change the screen size and position in Screen settings.",
		"Passthrough": _passthrough_description(),
		"Theatre": "An Art Deco theatre with velvet curtains and a wooden stage.",
		"Cinema": "A wide screen and tiered seats in a modern auditorium.",
		"Living Room": "A sofa facing a large TV with a city view at dusk."
	}
	for value: String in JellyXRSettings.ENVIRONMENTS:
		var card := fixed if value in JellyXRSettings.ROOMS else adjustable
		var choice := _choice(value, value == settings.environment, group, card,
			func(): settings.environment = value; _rebuild_screen(); environment_changed.emit(); _save())
		environment_buttons[value] = choice
		_hint(descriptions[value], card)
		if value == "Passthrough" and not passthrough_supported:
			choice.disabled = true
			choice.tooltip_text = descriptions[value]
	_build_follow_switch(adjustable)
	room_lighting_slider = _slider(["Room lights", "room_lighting", 0, 100, "%"], fixed, room_lighting_changed, 5.0)
	screen_lighting_slider = _slider(["Screen lighting", "screen_lighting", 0, 100, "%"], fixed, room_lighting_changed, 5.0)
	_hint("Let video colours light up the room. Set to 0% to turn this effect off.", fixed)

func _passthrough_description() -> String:
	if passthrough_supported:
		return "See your room around the screen. Change its size and position in Screen settings."
	return "Passthrough is unavailable with your current VR setup."

func _build_follow_switch(parent: VBoxContainer) -> void:
	var toggle := CheckButton.new()
	toggle.text = "Follow your movement"
	toggle.accessibility_name = toggle.text
	toggle.button_pressed = settings.follow_screen
	toggle.custom_minimum_size.y = 56
	_style_control(toggle)
	parent.add_child(toggle)
	follow_switch = toggle
	toggle.toggled.connect(func(enabled: bool):
		settings.follow_screen = enabled
		screen_follow_changed.emit()
		_save())
	_hint("The screen follows you as you move or turn. Applies to both Void and Passthrough. Does not affect 180° or 360° video.", parent)

func _reset_screen() -> void:
	settings.reset_screen()
	_rebuild_screen()
	if reset_screen_button.is_visible_in_tree(): reset_screen_button.grab_focus()
	screen_changed.emit()
	_save()

func _rebuild_screen() -> void:
	dragging_slider = false
	var section := sections[1]
	for child in section.get_children():
		section.remove_child(child)
		child.queue_free()
	_build_screen(section)
	_adapt_columns()

func _slider(entry: Array, parent: Node, changed: Signal, step := 0.05) -> HSlider:
	var row := VBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var labels := HBoxContainer.new()
	row.add_child(labels)
	var name_label := Widgets.label(entry[0], labels, 22)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value_label := Widgets.label(_slider_value(settings.get(entry[1]), entry[4]), labels, 20)
	var slider := preload("res://scripts/ui/screen_position_slider.gd").new()
	slider.accessibility_name = entry[0]
	slider.custom_minimum_size.y = 48
	slider.min_value = entry[2]
	slider.max_value = entry[3]
	slider.step = step
	slider.value = settings.get(entry[1])
	row.add_child(slider)
	slider.value_changed.connect(func(value: float):
		settings.set(entry[1], value)
		value_label.text = _slider_value(value, entry[4])
		changed.emit()
		if not dragging_slider: _save())
	slider.drag_started.connect(func(): dragging_slider = true)
	slider.drag_ended.connect(func(_changed: bool): dragging_slider = false; _save())
	return slider

func _slider_value(value: float, unit: String) -> String:
	if unit == "%": return "%.0f%%" % value
	return "%.2f%s" % [value, unit]

func _save() -> void:
	status.emit("Settings saved." if settings.save() == OK else "Could not save settings. Check available storage and try again.")

func _adapt_columns() -> void:
	var content_width := scroll.size.x - 40
	if sort_choices != null:
		sort_choices.columns = 2 if content_width >= 540 else 1
	if screen_dimensions != null:
		screen_dimensions.columns = 2 if content_width >= 540 else 1
