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
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := VBoxContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_constant_override("separation", 8)
	add_child(card)
	frame.custom_minimum_size = PORTRAIT_SIZE
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", Widgets.surface(Color("25334a"), 12))
	card.add_child(frame)
	fallback = Widgets.label("", frame, 48)
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback.add_theme_color_override("font_color", Color("b0bbce"))
	title = _caption(card, 24)
	role = _caption(card, 20)
	role.add_theme_color_override("font_color", Color("b0bbce"))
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
	var outline := Widgets.surface(Color.TRANSPARENT, 12)
	outline.draw_center = false
	outline.set_border_width_all(3)
	outline.border_color = Color("6de3cf")
	button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	for state in ["hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, outline)

func _caption(parent: Node, font_size: int) -> Label:
	var label := Widgets.label("", parent, font_size)
	label.size.x = PORTRAIT_SIZE.x
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_constant_override("line_spacing", 3)
	return label
