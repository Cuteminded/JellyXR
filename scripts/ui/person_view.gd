extends LibraryView

signal back_requested

var person: Dictionary
var excluded_title_id := ""
var profile := preload("res://scripts/ui/person_profile.gd").new()
var back_button: Button

func _ready() -> void:
	library_id = str(person.Id)
	library_name = "Credits"
	show_hero = false
	hide_empty_section = true
	search_row = HBoxContainer.new()
	search_row.add_theme_constant_override("separation", Widgets.style.control_gap)
	add_child(search_row)
	back_button = Widgets.button("Back to title", back_requested.emit, search_row)
	content_header = profile
	var message := Label.new()
	message.add_theme_font_size_override("font_size", Widgets.style.hint_size)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.connect(func(value: String):
		message.text = value
		message.visible = not value.is_empty())
	loading_changed.connect(func(loading: bool):
		if loading:
			message.text = "Loading titles..."
			message.show())
	super._ready()
	add_child(message)
	field.placeholder_text = "Search credits"
	profile.load_person(person, artwork)

func _fetch_page() -> Dictionary:
	return await api.person_titles(str(person.Id), excluded_title_id, search, offset)
