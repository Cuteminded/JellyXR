class_name UiShell
extends HBoxContainer

signal navigate(id: String, title: String)
signal screen_settings
signal exit_requested
signal return_from_settings

const FAVOURITES_ID := "favourites"
const FAVOURITES_TITLE := "Favourites"
const DOWNLOADS_ID := "downloads"
const DOWNLOADS_TITLE := "Downloads"

var page: VBoxContainer
var status: Label
var libraries: VBoxContainer
var settings_navigation: VBoxContainer
var navigation_heading: Label
var downloads_button: Button
var home: Button
var favourites: Button
var settings_button: Button
var exit_button: Button
var heading: Label
var rail: PanelContainer
var selected_id := ""
var signed_in := false
var settings_mode := false
var buttons: Dictionary = {}
var library_types: Dictionary = {}
var library_empty_message: Label
var rail_background: StyleBoxFlat
var main_background: StyleBoxFlat
var main_content: VBoxContainer
var content_loading: CenterContainer
var content_reveal_delay := 0.40
var loading_generation := 0

func _ready() -> void:
	theme = Widgets.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = 24
	offset_right = -24
	offset_top = 24
	offset_bottom = -24
	add_theme_constant_override("separation", 24)
	rail = PanelContainer.new()
	rail.custom_minimum_size.x = 250
	rail_background = Widgets.surface(Color("111827"), 24, 14)
	rail.add_theme_stylebox_override("panel", rail_background)
	add_child(rail)
	var navigation := VBoxContainer.new()
	navigation.add_theme_constant_override("separation", 12)
	rail.add_child(navigation)
	_add_logo_button(navigation)
	home = Widgets.button("Home", _home_pressed, navigation)
	_style_navigation_button(home, preload("res://assets/icons/material/home.svg"))
	favourites = Widgets.button(FAVOURITES_TITLE, func(): navigate.emit(FAVOURITES_ID, FAVOURITES_TITLE), navigation)
	_style_navigation_button(favourites, preload("res://assets/icons/favourite.svg"))
	navigation_heading = Widgets.label("LIBRARIES", navigation, 14)
	navigation_heading.add_theme_color_override("font_color", Color("a4aec0"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	navigation.add_child(scroll)
	var lists := VBoxContainer.new()
	lists.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(lists)
	libraries = VBoxContainer.new()
	libraries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	libraries.add_theme_constant_override("separation", 10)
	lists.add_child(libraries)
	settings_navigation = VBoxContainer.new()
	settings_navigation.hide()
	lists.add_child(settings_navigation)
	settings_button = Widgets.button("Settings", func(): screen_settings.emit(), navigation)
	_style_navigation_button(settings_button, preload("res://assets/icons/material/settings.svg"))
	exit_button = Widgets.button("Exit", func(): exit_requested.emit(), navigation)
	_style_navigation_button(exit_button, preload("res://assets/icons/material/logout.svg"))
	var main := PanelContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_background = Widgets.surface(Color("101624"), 24, 28)
	main.add_theme_stylebox_override("panel", main_background)
	add_child(main)
	var body := VBoxContainer.new()
	main_content = body
	body.add_theme_constant_override("separation", 18)
	main.add_child(body)
	heading = Widgets.label("", body, 34)
	page = VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(page)
	status = Widgets.label("", body, 18)
	status.hide()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color("a4aec0"))
	content_loading = CenterContainer.new()
	main.add_child(content_loading)
	var spinner := PlayerLoading.Spinner.new()
	spinner.custom_minimum_size = Vector2(64, 64)
	spinner.accessibility_name = "Loading content"
	content_loading.add_child(spinner)
	content_loading.hide()
	set_signed_in(false)

func _add_logo_button(navigation: VBoxContainer) -> void:
	downloads_button = Widgets.button("", func(): navigate.emit(DOWNLOADS_ID, DOWNLOADS_TITLE), navigation)
	downloads_button.custom_minimum_size = Vector2(180, 72)
	downloads_button.accessibility_name = "JellyXR Downloads"
	var logo_background := StyleBoxEmpty.new()
	downloads_button.add_theme_stylebox_override("normal", logo_background)
	downloads_button.add_theme_stylebox_override("hover", logo_background)
	var logo := TextureRect.new()
	logo.texture = preload("res://assets/logo/jellyxr-wordmark.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	downloads_button.add_child(logo)
	logo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func set_status(message: String) -> void:
	status.text = message
	status.visible = not message.is_empty()

func set_content_loading(loading: bool) -> void:
	loading_generation += 1
	main_content.visible = not loading
	content_loading.visible = loading

func finish_content_loading() -> void:
	if not content_loading.visible: return
	var current := loading_generation
	await get_tree().create_timer(content_reveal_delay).timeout
	if current == loading_generation: set_content_loading(false)

func set_signed_in(value: bool) -> void:
	set_settings_mode(false)
	signed_in = value
	rail.visible = value
	downloads_button.disabled = not value
	home.disabled = not value
	favourites.disabled = not value
	settings_button.disabled = not value
	exit_button.visible = value
	if not value:
		heading.text = ""
		clear_libraries()
		Widgets.label("Sign in to browse", libraries, 17)

func set_settings_mode(enabled: bool) -> void:
	settings_mode = enabled
	home.text = "Back to library" if enabled else "Home"
	home.icon = preload("res://assets/icons/material/video_library.svg") if enabled else preload("res://assets/icons/material/home.svg")
	libraries.visible = not enabled
	favourites.visible = not enabled
	settings_navigation.visible = enabled
	navigation_heading.text = "SETTINGS" if enabled else "LIBRARIES"
	settings_button.visible = not enabled
	exit_button.visible = signed_in and not enabled
	if not enabled:
		for child in settings_navigation.get_children():
			settings_navigation.remove_child(child)
			child.queue_free()

func _home_pressed() -> void:
	if settings_mode:
		return_from_settings.emit()
	else:
		navigate.emit("", "Home")

func clear_libraries() -> void:
	buttons.clear()
	library_types.clear()
	library_empty_message = null
	for child in libraries.get_children():
		libraries.remove_child(child)
		child.queue_free()

func set_libraries(items: Array, settings: JellyXRSettings = null) -> void:
	clear_libraries()
	for item in items:
		var library_type := collection_type(item)
		if not supports_library_type(library_type): continue
		var id := str(item.get("Id", ""))
		if id.is_empty(): continue
		var title := str(item.get("Name", "Library"))
		var button := Widgets.button(title, func(): navigate.emit(id, title), libraries)
		button.custom_minimum_size.x = 0
		button.clip_text = true
		button.tooltip_text = title
		_style_navigation_button(button, _library_icon(library_type))
		buttons[id] = button
		library_types[id] = library_type
	library_empty_message = Widgets.label("", libraries, 17)
	library_empty_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	refresh_library_visibility(settings)
	select(selected_id, heading.text)

static func collection_type(item: Dictionary) -> String:
	var value: Variant = item.get("CollectionType")
	return str(value).to_lower() if value != null else ""

static func supports_library_type(library_type: String) -> bool:
	return library_type in ["", "mixed", "movies", "tvshows", "homevideos", "photos", "musicvideos", "boxsets"]

func refresh_library_visibility(settings: JellyXRSettings) -> void:
	if library_empty_message == null: return
	var any_visible := false
	for id in buttons:
		var button: Button = buttons[id]
		button.visible = settings == null or not settings.library_preferences(id).hidden
		any_visible = any_visible or button.visible
	library_empty_message.text = "No supported libraries" if buttons.is_empty() else "All libraries are hidden"
	library_empty_message.visible = not any_visible

func _style_navigation_button(button: Button, icon: Texture2D) -> void:
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.icon = icon
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 24)
	button.add_theme_constant_override("h_separation", 10)
	button.add_theme_font_size_override("font_size", 18)

func _library_icon(library_type: String) -> Texture2D:
	match library_type:
		"movies": return preload("res://assets/icons/material/movie.svg")
		"tvshows": return preload("res://assets/icons/material/tv.svg")
		"homevideos": return preload("res://assets/icons/material/videocam.svg")
		"boxsets": return preload("res://assets/icons/material/stacks.svg")
	return preload("res://assets/icons/material/video_library.svg")

func select(id: String, title: String) -> void:
	selected_id = id
	heading.text = title
	var all := buttons.duplicate()
	all[""] = home
	all[FAVOURITES_ID] = favourites
	for key in all:
		var button: Button = all[key]
		button.add_theme_stylebox_override("normal", Widgets.surface(Color("2b4b50") if key == id else Color("182234"), 12, 16))

