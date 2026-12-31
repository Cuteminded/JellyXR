extends PanelContainer

signal selected(person: Dictionary)

const PORTRAIT_SIZE := Vector2(180, 270)

var person: Dictionary
var frame := PanelContainer.new()
var fallback: Label
var title: Label
var role: Label
var button: Button

func _ready() -> void:
	custom_minimum_size.x = PORTRAIT_SIZE.x
	theme_type_variation = &"CastPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := VBoxContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_constant_override("separation", Widgets.style.compact_gap)
	add_child(card)
	frame.custom_minimum_size = PORTRAIT_SIZE
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.theme_type_variation = &"CastFrame"
	card.add_child(frame)
	fallback = Widgets.label("", frame, Widgets.style.cast_initial_size)
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback.add_theme_color_override("font_color", Widgets.style.secondary)
	title = _caption(card, Widgets.style.label_size)
	role = _caption(card, Widgets.style.metadata_size)
	role.add_theme_color_override("font_color", Widgets.style.secondary)
	_add_person_button()

func set_person(value: Dictionary, portrait: TextureRect) -> void:
	if button.has_focus(): button.release_focus()
	person = value
	title.text = str(person.Name)
	fallback.text = title.text.left(1).to_upper()
	role.text = str(person.get("Role") if person.get("Role") else person.get("Type", ""))
	role.visible = not role.text.is_empty()
	button.visible = person.get("Id") not in [null, ""]
	button.accessibility_name = "Open " + title.text
	button.tooltip_text = button.accessibility_name
	portrait.reparent(frame, false)

func _add_person_button() -> void:
	button = Widgets.button("", func(): selected.emit(person), self)
	button.custom_minimum_size = Vector2.ZERO
	button.theme_type_variation = &"CastButton"

func _caption(parent: Node, font_size: int) -> Label:
	var label := Widgets.label("", parent, font_size)
	label.size.x = PORTRAIT_SIZE.x
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_constant_override("line_spacing", Widgets.style.caption_line_spacing)
	return label
