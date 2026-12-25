extends PanelContainer

const PREVIEW_LINES := 3
const ACCENT := Color("78dfd0")
const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

var portrait := TextureRect.new()
var summary := VBoxContainer.new()
var biography: Label
var read_more: Button
var facts: HBoxContainer

func load_person(person: Dictionary, artwork: ArtworkLoader) -> void:
	var panel := Widgets.surface(Color("162336"), 18, 26)
	panel.set_border_width_all(1)
	panel.border_color = Color("283a50")
	add_theme_stylebox_override("panel", panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	add_child(row)
	_add_portrait(row, str(person.Name))
	artwork.fetch_person(portrait, person)
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_theme_constant_override("separation", 9)
	row.add_child(summary)
	_text(str(person.Name), summary, 42)
	var credit: Variant = person.get("Role") if person.get("Role") else person.get("Type")
	if credit and credit != "Person": _text(credit, summary, 22).add_theme_color_override("font_color", ACCENT)
	_load_details(person, artwork)

func _add_portrait(row: HBoxContainer, person_name: String) -> void:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(220, 330)
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	frame.add_theme_stylebox_override("panel", Widgets.surface(Color("233e50"), 12))
	row.add_child(frame)
	var names := person_name.split(" ", false)
	var initials := person_name.left(1)
	if names.size() > 1: initials += names[-1].left(1)
	var initial := Widgets.label(initials.to_upper(), frame, 64)
	initial.add_theme_color_override("font_color", ACCENT)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.accessibility_name = "Portrait of " + person_name
	portrait.draw.connect(func(): initial.visible = portrait.texture == null)
	frame.add_child(portrait)

func _load_details(person: Dictionary, artwork: ArtworkLoader) -> void:
	var result := await artwork.api.details(str(person.Id))
	if not is_inside_tree() or is_queued_for_deletion(): return
	if not result.ok or not result.get("data") is Dictionary:
		var error := _text("Could not load the profile.", summary, 20)
		var retry := Widgets.button("Retry", _load_details.bind(person, artwork), summary)
		retry.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		retry.pressed.connect(error.queue_free)
		retry.pressed.connect(retry.queue_free)
		return
	var details: Dictionary = result.data
	if not person.get("PrimaryImageTag") and details.get("ImageTags"): artwork.fetch(portrait, details)
	if details.get("Overview"): _add_biography(str(details.Overview).strip_edges())
	_add_facts(details)

func _text(value: String, parent: Control, font_size: int) -> Label:
	var label := Widgets.label(value, parent, font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _add_biography(value: String) -> void:
	biography = _text(value, summary, 22)
	biography.add_theme_constant_override("line_spacing", 4)
	biography.add_theme_color_override("font_color", Color("d3dce8"))
	biography.max_lines_visible = PREVIEW_LINES
	read_more = Widgets.button("Read more", _toggle_biography, summary)
	read_more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	read_more.custom_minimum_size.y = 44
	read_more.add_theme_stylebox_override("normal", Widgets.surface(Color.TRANSPARENT, 12, 6))
	for state in ["hover", "pressed", "focus"]:
		var style: StyleBox = read_more.get_theme_stylebox(state).duplicate()
		style.set_content_margin_all(6)
		read_more.add_theme_stylebox_override(state, style)
	read_more.add_theme_color_override("font_color", ACCENT)
	read_more.hide()
	biography.resized.connect(_update_preview)

func _update_preview() -> void:
	read_more.visible = biography.get_line_count() > PREVIEW_LINES

func _toggle_biography() -> void:
	var expand := biography.max_lines_visible == PREVIEW_LINES
	biography.max_lines_visible = -1 if expand else PREVIEW_LINES
	biography.update_minimum_size()
	read_more.text = "Show less" if expand else "Read more"

func _add_facts(details: Dictionary) -> void:
	var values := life_dates(details, Time.get_date_string_from_system())
	if details.get("ProductionLocations"): values["Birthplace"] = ", ".join(details.ProductionLocations)
	if values.is_empty(): return
	facts = HBoxContainer.new()
	facts.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
	facts.add_theme_constant_override("separation", 24)
	summary.add_child(facts)
	for key in values:
		var column := VBoxContainer.new()
		if key == "Birthplace": column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 4)
		facts.add_child(column)
		var heading := Widgets.label(key, column, 18)
		heading.add_theme_color_override("font_color", Color("9eb3ca"))
		var value := Widgets.label(values[key], column, 21)
		if key == "Birthplace": value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

static func life_dates(details: Dictionary, today: String) -> Dictionary:
	var birth := _date(details.get("PremiereDate"))
	var death := _date(details.get("EndDate"))
	var dates := {}
	if not birth.is_empty(): dates["Born"] = _display_date(birth)
	if not death.is_empty(): dates["Died"] = _display_date(death)
	if birth.is_empty() or (details.get("EndDate") and death.is_empty()): return dates
	var end := _date(today) if death.is_empty() else death
	var age := int(end.left(4)) - int(birth.left(4))
	if end.right(5) < birth.right(5): age -= 1
	if age >= 0: dates["Born" if death.is_empty() else "Died"] += " (age %d)" % age
	return dates

static func _date(value: Variant) -> String:
	if not value is String: return ""
	var date: String = value.left(10)
	if not date.match("????-??-??") or not date.replace("-", "").is_valid_int(): return ""
	var month := int(date.substr(5, 2))
	var day := int(date.right(2))
	if int(date.left(4)) <= 1 or month < 1 or month > 12 or day < 1 or day > 31: return ""
	return date

static func _display_date(date: String) -> String:
	return "%d %s %s" % [int(date.right(2)), MONTHS[int(date.substr(5, 2)) - 1], date.left(4)]
