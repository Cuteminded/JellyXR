extends VBoxContainer

signal retry_requested
signal sign_in_requested

const DownloadsView = preload("res://scripts/ui/downloads_view.gd")

var connection_status: Label
var retry_button: Button
var sign_in_button: Button

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", Widgets.style.page_gap)
	_build_connection_row()
	add_child(HSeparator.new())
	Widgets.label(UiShell.DOWNLOADS_TITLE, self, Widgets.style.downloads_title_size)
	add_child(DownloadsView.new())

func _build_connection_row() -> void:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", Widgets.style.control_gap)
	row.add_theme_constant_override("v_separation", Widgets.style.control_gap)
	add_child(row)
	connection_status = Widgets.label("Can't reach your Jellyfin server.", row)
	connection_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	connection_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	connection_status.add_theme_color_override("font_color", Widgets.style.hint)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", Widgets.style.control_gap)
	row.add_child(actions)
	retry_button = Widgets.button("Retry connection", func(): retry_requested.emit(), actions)
	retry_button.theme_type_variation = &"AccentButton"
	sign_in_button = Widgets.button("Back to sign in", func(): sign_in_requested.emit(), actions)

func set_reconnecting(value: bool) -> void:
	connection_status.text = "Connecting to Jellyfin..." if value else "Can't reach your Jellyfin server."
	retry_button.disabled = value
	sign_in_button.disabled = value
