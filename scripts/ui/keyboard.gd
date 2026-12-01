class_name VRKeyboard
extends PanelContainer

enum FieldType { TEXT, SERVER_ADDRESS, SEARCH }

const KEY_WIDTH := 64
const KEY_HEIGHT := 60
const KEY_GAP := 8
const BACKSPACE_REPEAT_DELAY := 0.35
const BACKSPACE_REPEAT_INTERVAL := 0.07
const SHIFTED_SYMBOLS := {
	"`": "~", "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^",
	"7": "&", "8": "*", "9": "(", "0": ")", "-": "_", "=": "+", "[": "{",
	"]": "}", "\\": "|", ";": ":", "'": "\"", ",": "<", ".": ">", "/": "?",
}

var target: LineEdit
var editor: LineEdit
var password_toggle: Button
var heading: Label
var url_shortcuts: HBoxContainer
var submit_key: Button
var caps_lock: Button
var shifts: Array[Button] = []
var character_keys: Dictionary[String, Button] = {}
var symbol_legends: Dictionary[String, Label] = {}
var backspace_repeat := Timer.new()

func _ready() -> void:
	theme = Widgets.theme()
	_style_keys()
	var background := Widgets.surface(Color("131d2b"), 24, 20)
	background.set_border_width_all(2)
	background.border_color = Color("41526a")
	background.shadow_color = Color(0, 0, 0, 0.45)
	background.shadow_size = 12
	background.shadow_offset = Vector2(0, 6)
	add_theme_stylebox_override("panel", background)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	add_child(body)
	_build_header(body)
	_build_editor(body)
	_build_keys(body)
	size = get_combined_minimum_size()
	minimum_size_changed.connect(reset_size)
	resized.connect(_fit_viewport)
	get_viewport().size_changed.connect(_fit_viewport)
	_fit_viewport()

func _build_header(body: VBoxContainer) -> void:
	var header := _row(body)
	heading = Widgets.label("", header, 22)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var close := _key(header, "Close", hide, 1.5, true)
	close.custom_minimum_size.y = 44

func _build_editor(body: VBoxContainer) -> void:
	var row := _row(body)
	editor = Widgets.input("", row)
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor.add_theme_font_size_override("font_size", 25)
	editor.text_changed.connect(func(_value: String): _sync_target())
	editor.text_submitted.connect(func(_value: String): _submit())

	password_toggle = _toggle_key(row, "", func(): _set_password_masked(not editor.secret), 1.0)
	password_toggle.focus_mode = Control.FOCUS_ACCESSIBILITY
	password_toggle.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	password_toggle.add_theme_constant_override("icon_max_width", 28)
	password_toggle.hide()
	hidden.connect(func():
		if password_toggle.visible: _set_password_masked(true))

func _set_password_masked(masked: bool) -> void:
	editor.secret = masked
	password_toggle.set_pressed_no_signal(not masked)
	password_toggle.icon = preload("res://assets/icons/eye.svg") if masked else preload("res://assets/icons/material/visibility_off.svg")
	password_toggle.accessibility_name = "Show password" if masked else "Hide password"
	password_toggle.tooltip_text = password_toggle.accessibility_name

func _build_keys(body: VBoxContainer) -> void:
	var keys := VBoxContainer.new()
	keys.layout_direction = Control.LAYOUT_DIRECTION_LTR
	keys.add_theme_constant_override("separation", KEY_GAP)
	body.add_child(keys)

	url_shortcuts = _row(keys)
	url_shortcuts.hide()
	for prefix in ["http://", "https://"]:
		_key(url_shortcuts, prefix, _insert.bind(prefix), 1.5, true).custom_minimum_size.y = 44

	var numbers := _row(keys)
	_character_keys(numbers, "`1234567890-=")
	_add_backspace(numbers)

	var top := _row(keys, BoxContainer.ALIGNMENT_END)
	_character_keys(top, "qwertyuiop[]")
	_character_key(top, "\\", 1.5)

	var home := _row(keys)
	caps_lock = _toggle_key(home, "Caps Lock", _refresh_keys, 1.75)
	_character_keys(home, "asdfghjkl;'")
	submit_key = _key(home, "Enter", _submit, 2.25, true)
	Widgets.accent(submit_key)

	var bottom := _row(keys)
	_add_shift(bottom, 2.25)
	_character_keys(bottom, "zxcvbnm,./")
	_add_shift(bottom, 2.75)

	var spacebar := _row(keys, BoxContainer.ALIGNMENT_CENTER)
	_key(spacebar, "Space", _insert.bind(" "), 7.0)

func _row(parent: VBoxContainer, alignment := BoxContainer.ALIGNMENT_BEGIN) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = alignment
	row.add_theme_constant_override("separation", KEY_GAP)
	parent.add_child(row)
	return row

func _key(row: HBoxContainer, label: String, action: Callable, units: float, modifier := false) -> Button:
	var key := Widgets.button(label, action, row)
	key.custom_minimum_size = Vector2(units * (KEY_WIDTH + KEY_GAP) - KEY_GAP, KEY_HEIGHT)
	key.focus_mode = Control.FOCUS_NONE
	key.theme_type_variation = &"KeyboardModifier" if modifier else &"KeyboardKey"
	return key

func _toggle_key(row: HBoxContainer, label: String, action: Callable, units: float) -> Button:
	var key := _key(row, label, action, units, true)
	key.toggle_mode = true
	key.theme_type_variation = &"KeyboardToggle"
	return key

func _character_keys(row: HBoxContainer, characters: String) -> void:
	for character in characters:
		_character_key(row, character)

func _character_key(row: HBoxContainer, character: String, units := 1.0) -> void:
	var key := _key(row, character, _type.bind(character), units)
	character_keys[character] = key
	if character in SHIFTED_SYMBOLS:
		var legend := Widgets.label(SHIFTED_SYMBOLS[character], key, 16)
		legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
		legend.position = Vector2(9, 3)
		legend.add_theme_color_override("font_color", Color("b8c5d6"))
		symbol_legends[character] = legend

func _add_shift(row: HBoxContainer, units: float) -> void:
	shifts.append(_toggle_key(row, "Shift", _shift_pressed.bind(shifts.size()), units))

func _add_backspace(row: HBoxContainer) -> void:
	backspace_repeat.one_shot = true
	backspace_repeat.ignore_time_scale = true
	backspace_repeat.timeout.connect(_backspace.bind(BACKSPACE_REPEAT_INTERVAL))
	add_child(backspace_repeat)
	var key := _key(row, "Backspace", _backspace.bind(BACKSPACE_REPEAT_DELAY), 2.0, true)
	key.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	key.button_up.connect(backspace_repeat.stop)
	visibility_changed.connect(backspace_repeat.stop)

func _style_keys() -> void:
	theme.set_type_variation(&"KeyboardKey", &"Button")
	theme.set_type_variation(&"KeyboardModifier", &"Button")
	theme.set_type_variation(&"KeyboardToggle", &"KeyboardModifier")
	theme.set_font_size(&"font_size", &"KeyboardKey", 25)
	theme.set_font_size(&"font_size", &"KeyboardModifier", 19)
	for type in [&"KeyboardKey", &"KeyboardModifier"]:
		var fill := Color("2c3b50") if type == &"KeyboardKey" else Color("202e40")
		theme.set_stylebox(&"normal", type, _keycap(fill, Color("475970"), 4))
		theme.set_stylebox(&"hover", type, _keycap(Color("40546b"), Color("6de3cf"), 4))
		theme.set_stylebox(&"pressed", type, _keycap(Color("254d50"), Color("6de3cf"), 2))
		theme.set_stylebox(&"hover_pressed", type, _keycap(Color("345f62"), Color("a5f2e5"), 2))
	theme.set_stylebox(&"pressed", &"KeyboardToggle", _keycap(Widgets.SELECTED_BUTTON_COLOR, Color("6de3cf"), 2))
	theme.set_stylebox(&"hover_pressed", &"KeyboardToggle", _keycap(Widgets.SELECTED_BUTTON_COLOR, Color("a5f2e5"), 2))

func _keycap(fill: Color, edge: Color, bottom: int) -> StyleBoxFlat:
	var cap := Widgets.surface(fill, 9, 8)
	cap.border_color = edge
	cap.set_border_width_all(1)
	cap.border_width_bottom = bottom
	return cap

func _fit_viewport() -> void:
	var viewport_size := get_viewport_rect().size
	var available := (viewport_size - Vector2(32, 32)).max(Vector2.ONE)
	var fit := minf(1.0, minf(available.x / size.x, available.y / size.y))
	position = (viewport_size - size) / 2.0
	pivot_offset = size / 2.0
	scale = Vector2.ONE * fit

func edit(field: LineEdit, field_type: FieldType = FieldType.TEXT) -> void:
	if not is_instance_valid(field): return
	backspace_repeat.stop()
	target = field
	var is_server_address := field_type == FieldType.SERVER_ADDRESS
	heading.text = "Server address" if is_server_address else field.placeholder_text
	url_shortcuts.visible = is_server_address
	submit_key.text = "Search" if field_type == FieldType.SEARCH else "Enter"
	caps_lock.set_pressed_no_signal(false)
	_set_shift(false)
	password_toggle.visible = field.secret
	if field.secret: _set_password_masked(true)
	else: editor.secret = false
	editor.secret_character = field.secret_character
	editor.max_length = field.max_length
	editor.placeholder_text = field.placeholder_text if is_server_address else ""
	editor.text = field.text
	editor.caret_column = editor.text.length()
	show()
	editor.grab_focus.call_deferred()

func _shift_pressed(index: int) -> void:
	_set_shift(shifts[index].button_pressed)

func _set_shift(enabled: bool) -> void:
	for shift in shifts:
		shift.set_pressed_no_signal(enabled)
	_refresh_keys()

func _refresh_keys() -> void:
	var shifted := shifts[0].button_pressed
	for character in character_keys:
		character_keys[character].text = _key_value(character, shifted)
	for character in symbol_legends:
		symbol_legends[character].text = character if shifted else SHIFTED_SYMBOLS[character]

func _key_value(character: String, shifted: bool) -> String:
	if character in SHIFTED_SYMBOLS:
		return SHIFTED_SYMBOLS[character] if shifted else character
	return character.to_upper() if shifted != caps_lock.button_pressed else character

func _type(character: String) -> void:
	var shifted := shifts[0].button_pressed
	_insert(_key_value(character, shifted))
	if shifted: _set_shift(false)

func _insert(value: String) -> void:
	if not is_instance_valid(target): return
	if editor.has_selection(): _delete_selection()
	editor.insert_text_at_caret(value)
	_sync_target()

func _backspace(next_repeat: float) -> void:
	if not is_instance_valid(target): return
	if editor.has_selection():
		_delete_selection()
	elif editor.caret_column > 0:
		editor.delete_char_at_caret()
	else:
		return
	_sync_target()
	backspace_repeat.start(next_repeat)

func _delete_selection() -> void:
	var start := editor.get_selection_from_column()
	editor.delete_text(start, editor.get_selection_to_column())
	editor.deselect()
	editor.caret_column = start

func _sync_target() -> void:
	if is_instance_valid(target): target.text = editor.text

func _submit() -> void:
	hide()
	if is_instance_valid(target):
		_sync_target()
		target.text_submitted.emit(target.text)

