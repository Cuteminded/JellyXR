extends Control

signal server_selected(address: String)
signal change_server
signal sign_in_requested(username: String, password: String)
signal quick_connect_requested
signal cancelled

const PublicUsers = preload("res://scripts/ui/login/public_users.gd")
const ServerDiscovery = preload("res://scripts/jellyfin/server_discovery.gd")
const FORM_WIDTH := 680
const ACCOUNT_WIDTH := 1100

var keyboard: VRKeyboard
var scroll := ScrollContainer.new()
var body := VBoxContainer.new()
var message: Label
var address: LineEdit
var discovered: VBoxContainer
var discovery: ServerDiscovery
var header: BoxContainer
var columns: BoxContainer
var profiles: PublicUsers
var username: LineEdit
var password: LineEdit
var busy := false

func setup(shell: UiShell, input: VRKeyboard) -> void:
	keyboard = input
	shell.heading.hide()
	shell.set_status("")
	shell.page.add_child(self)

func _ready() -> void:
	size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = SIZE_EXPAND_FILL
	center.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.add_child(center)
	body.add_theme_constant_override("separation", Widgets.style.login_gap)
	center.add_child(body)
	resized.connect(_fit)
	_fit()

func _fit() -> void:
	var target_height := 680.0 if discovered and discovered.visible else 620.0
	var fit := clampf(size.y / target_height, 0.72, 1.0)
	scroll.scale = Vector2.ONE * fit
	scroll.size = size / fit
	var wide := profiles != null and profiles.visible
	body.custom_minimum_size.x = minf(ACCOUNT_WIDTH if wide else FORM_WIDTH, maxf(0, scroll.size.x - 24))
	if header: header.vertical = scroll.size.x < 680
	if columns:
		columns.vertical = wide and scroll.size.x < 820
		columns.add_theme_constant_override("separation", Widgets.style.column_gap if columns.vertical else Widgets.style.login_column_gap)

func _logo(parent: Control, width: int) -> void:
	var logo := TextureRect.new()
	logo.texture = preload("res://assets/logo/jellyxr-wordmark.png")
	logo.custom_minimum_size = Vector2(width, width / 3.0)
	logo.size_flags_horizontal = SIZE_SHRINK_CENTER
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parent.add_child(logo)

func _form(parent: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.theme_type_variation = &"LoginPanel"
	parent.add_child(panel)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", Widgets.style.group_gap)
	panel.add_child(form)
	return form

func _field(parent: Control, placeholder: String, secret := false, type := VRKeyboard.FieldType.TEXT) -> LineEdit:
	var field := Widgets.input(placeholder, parent, secret)
	field.accessibility_name = "Server address" if type == VRKeyboard.FieldType.SERVER_ADDRESS else placeholder
	field.focus_entered.connect(_edit.bind(field, type), CONNECT_DEFERRED)
	return field

func _edit(field: LineEdit, type: VRKeyboard.FieldType) -> void:
	if field.editable and field.has_focus() and is_inside_tree(): keyboard.edit(field, type)

func _note(text: String, parent: Control) -> Label:
	var label := Widgets.label(text, parent, Widgets.style.compact_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Widgets.style.secondary)
	return label

func show_server(saved_address: String) -> void:
	_logo(body, 354)
	var form := _form(body)
	Widgets.label("Connect to Jellyfin", form, Widgets.style.page_title_size)
	discovered = VBoxContainer.new()
	discovered.add_theme_constant_override("separation", Widgets.style.compact_gap)
	discovered.hide()
	form.add_child(discovered)
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", Widgets.style.compact_gap)
	form.add_child(entry)
	Widgets.label("Server address", entry, Widgets.style.metadata_size)
	address = _field(entry, "https://jellyfin.example.com", false, VRKeyboard.FieldType.SERVER_ADDRESS)
	address.text = saved_address
	address.text_submitted.connect(server_selected.emit)
	Widgets.button("Connect", func(): server_selected.emit(address.text), form).theme_type_variation = &"AccentButton"
	message = _note("", body)
	discovery = ServerDiscovery.new()
	discovery.servers_changed.connect(set_discovered_servers)
	add_child(discovery)

func set_discovered_servers(servers: Array) -> void:
	for child in discovered.get_children():
		discovered.remove_child(child)
		child.queue_free()
	discovered.visible = not servers.is_empty()
	_fit()
	if servers.is_empty(): return
	Widgets.label("Local servers", discovered, Widgets.style.metadata_size)
	for server in servers: _add_server(server.Name, server.Address)

func _add_server(title: String, url: String) -> void:
	var button := Widgets.button("", _select_server.bind(url), discovered)
	button.accessibility_name = title if not title.is_empty() else url
	button.tooltip_text = url
	button.disabled = busy
	var row := HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", Widgets.style.row_gap)
	button.add_child(row)
	row.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 16)
	if not title.is_empty():
		var server_name := Widgets.label(title, row, Widgets.style.description_size)
		server_name.size_flags_horizontal = SIZE_EXPAND_FILL
		server_name.clip_text = true
		server_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var location := Widgets.label(url, row, Widgets.style.hint_size)
	location.size_flags_horizontal = SIZE_EXPAND_FILL
	location.size_flags_stretch_ratio = 1.5
	location.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if not title.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
	location.clip_text = true
	location.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	location.add_theme_color_override("font_color", Widgets.style.secondary)

func _select_server(url: String) -> void:
	address.text = url
	server_selected.emit(url)

func show_accounts(server_name: String, url: String) -> void:
	_server_header(server_name, url)
	columns = BoxContainer.new()
	body.add_child(columns)
	profiles = PublicUsers.new()
	profiles.hide()
	profiles.size_flags_horizontal = SIZE_EXPAND_FILL
	profiles.size_flags_stretch_ratio = 1.16
	profiles.selected.connect(_select_user)
	columns.add_child(profiles)
	_build_credentials(_form(columns))
	message = _note("", body)
	_fit()

func _server_header(server_name: String, url: String) -> void:
	header = BoxContainer.new()
	header.add_theme_constant_override("separation", Widgets.style.page_gap)
	body.add_child(header)
	_logo(header, 180)
	var server := VBoxContainer.new()
	server.size_flags_horizontal = SIZE_EXPAND_FILL
	server.size_flags_vertical = SIZE_SHRINK_CENTER
	header.add_child(server)
	for value in [server_name, url]:
		var label := Widgets.label(value, server, Widgets.style.server_size if value == server_name else Widgets.style.hint_size)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = true
		label.tooltip_text = value
		label.mouse_filter = MOUSE_FILTER_PASS
		if value == url: label.add_theme_color_override("font_color", Widgets.style.secondary)
	var change := Widgets.button("Change server", change_server.emit, header)
	change.size_flags_vertical = SIZE_SHRINK_CENTER
	change.add_theme_font_size_override("font_size", Widgets.style.compact_size)

func _build_credentials(form: VBoxContainer) -> void:
	Widgets.label("Sign in", form, Widgets.style.form_title_size)
	username = _field(form, "Username")
	password = _field(form, "Password", true)
	username.text_submitted.connect(func(_value: String): password.grab_focus())
	password.text_submitted.connect(func(_value: String): _sign_in())
	var sign_in := Widgets.button("Sign in", _sign_in, form)
	sign_in.theme_type_variation = &"AccentButton"
	sign_in.size_flags_vertical = SIZE_EXPAND_FILL
	Widgets.button("Quick Connect", quick_connect_requested.emit, form).size_flags_vertical = SIZE_EXPAND_FILL

func show_users(api: JellyfinClient, result: Dictionary) -> void:
	profiles.visible = result.ok and not result.data.is_empty()
	if profiles.visible:
		profiles.populate(api, result.data)
		if busy: _set_enabled(false)
	elif not result.ok and not busy and message.text.is_empty():
		set_message("Could not load public users. Enter your username or use Quick Connect.")
	_fit()

func _select_user(user: Dictionary) -> void:
	if busy: return
	set_message("")
	username.text = user.Name
	password.clear()
	if user.get("HasPassword") == false:
		_sign_in()
	else:
		password.grab_focus()

func _sign_in() -> void:
	if busy: return
	if username.text.strip_edges().is_empty():
		set_message("Enter your Jellyfin username.", true)
		return
	sign_in_requested.emit(username.text, password.text)
	password.clear()

func show_code(code: String) -> void:
	_logo(body, 300)
	var form := _form(body)
	Widgets.label("Quick Connect", form, Widgets.style.page_title_size).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note("Open Quick Connect in Jellyfin on your phone or computer and approve this code.", form)
	var digits := Widgets.label(code, form, Widgets.style.code_size)
	digits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	digits.add_theme_color_override("font_color", Widgets.style.accent)
	Widgets.button("Cancel", cancelled.emit, form)
	message = _note("", body)

func set_message(text: String, error := false) -> void:
	message.text = text
	message.add_theme_color_override("font_color", Widgets.style.error if error else Widgets.style.secondary)

func set_busy(text: String) -> void:
	busy = not text.is_empty()
	if discovery: discovery.set_active(not busy)
	if busy:
		keyboard.hide()
		if keyboard.editor.secret: keyboard.editor.clear()
	_set_enabled(not busy)
	set_message(text)

func _set_enabled(enabled: bool) -> void:
	for button in find_children("*", "BaseButton", true, false):
		button.disabled = not enabled
	for field in find_children("*", "LineEdit", true, false):
		field.editable = enabled
		field.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
