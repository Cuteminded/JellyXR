class_name ScreenPositionSlider
extends HSlider

var pending_steps := 0.0
var dragging := false

static func add_setting(entry: Array, parent: Node, settings: JellyXRSettings, changed: Callable, save: Callable, increment := 0.05) -> ScreenPositionSlider:
	var row := VBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", Widgets.style.label_gap)
	parent.add_child(row)
	var labels := HBoxContainer.new()
	row.add_child(labels)
	var name_label := Widgets.label(entry[0], labels)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value_label := Widgets.label("", labels, Widgets.style.metadata_size)
	var slider := ScreenPositionSlider.new()
	slider.accessibility_name = entry[0]
	slider.custom_minimum_size.y = 48
	slider.min_value = entry[2]
	slider.max_value = entry[3]
	slider.step = increment
	row.add_child(slider)
	slider._bind_setting(settings, entry[1], entry[4], value_label, changed, save)
	return slider

func _bind_setting(settings: JellyXRSettings, key: String, unit: String, label: Label, changed: Callable, save: Callable) -> void:
	var refresh := func():
		set_value_no_signal(settings.get(key))
		label.text = _slider_value(value, unit)
	refresh.call()
	visibility_changed.connect(func():
		if is_visible_in_tree(): refresh.call())
	value_changed.connect(func(new_value: float):
		var delta: float = new_value - settings.get(key)
		settings.set(key, new_value)
		label.text = _slider_value(new_value, unit)
		changed.call(delta)
		if not dragging: save.call())
	drag_started.connect(func(): dragging = true)
	drag_ended.connect(func(_changed: bool): dragging = false; save.call())

func _slider_value(amount: float, unit: String) -> String:
	if unit == "%": return "%.0f%%" % amount
	return "%.2f%s" % [amount, unit]

func _init() -> void:
	scrollable = false
	tooltip_text = "Point here and move the joystick left or right to adjust."
	theme_type_variation = &"SettingsSlider"
	mouse_exited.connect(func(): pending_steps = 0.0)

func adjust_horizontal(amount: float) -> void:
	if not editable: return
	if signf(amount) != signf(pending_steps): pending_steps = 0.0
	pending_steps += amount
	var steps := int(pending_steps)
	if steps == 0: return
	pending_steps -= steps
	value += steps * step
