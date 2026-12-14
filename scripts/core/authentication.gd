extends RefCounted

signal authenticated

const OfflineView = preload("res://scripts/ui/offline_view.gd")
const Navigation = preload("res://scripts/core/navigation.gd")

var navigation: Navigation
var android_bridge: Object
var session_store := SessionStore.new()
var quick_generation := 0
var api: JellyfinClient:
	get: return navigation.api
var settings: JellyXRSettings:
	get: return navigation.settings

func setup(pages: Navigation, video: VideoBackend) -> void:
	navigation = pages
	if video.has_android_services(): android_bridge = video.bridge

func _field(placeholder: String, secret: bool = false, keyboard_type := VRKeyboard.FieldType.TEXT) -> LineEdit:
	var field := Widgets.input(placeholder, navigation.page, secret)
	field.focus_entered.connect(func(): navigation.keyboard.edit.call_deferred(field, keyboard_type))
	return field

func show_login() -> void:
	quick_generation += 1
	navigation.reset_history()
	navigation.shell.set_signed_in(false)
	navigation.clear_page()
	navigation.shell.heading.hide()
	Widgets.label("Connect to your Jellyfin server", navigation.page)
	var address := _field("https://jellyfin.example.com", false, VRKeyboard.FieldType.SERVER_ADDRESS)
	address.text = settings.server
	var username := _field("Username")
	var password := _field("Password", true)
	var row := HBoxContainer.new()
	navigation.page.add_child(row)
	var login := Widgets.button("Sign in", func(): pass, row)
	Widgets.accent(login)
	login.pressed.connect(func():
		if not _configure(address.text): return
		_set_login_enabled(false)
		navigation.status.text = "Signing in..."
		navigation.keyboard.hide()
		var result := await api.login(username.text, password.text)
		if not is_instance_valid(login): return
		_set_login_enabled(true)
		password.clear()
		if result.ok: signed_in()
		else: navigation.status.text = result.error)
	Widgets.button("Quick Connect", func():
		if _configure(address.text): _quick_connect(), row)
	Widgets.label("HTTP sends credentials without encryption. Use HTTPS outside your home network.", navigation.page, 18)
	navigation.status.text = "Sign in to start watching."

func restore_session(offline: OfflineView = null) -> void:
	var data: Variant = session_store.load_session()
	if android_bridge != null:
		var saved: String = android_bridge.load_session()
		data = JSON.parse_string(saved) if not saved.is_empty() else null
	if not data is Dictionary or data.get("server", "") != settings.server: return
	for key in ["token", "user_id"]:
		if not data.get(key) is String or data[key].is_empty(): return
	if not api.configure(settings.server): return
	api.token = data.token
	api.user_id = data.user_id
	var generation := navigation.page_generation
	if offline:
		offline.set_reconnecting(true)
	else:
		navigation.status.text = "Restoring your saved session..."
		_set_login_enabled(false)
	var check := await api.request("/Users/Me")
	if generation != navigation.page_generation: return
	if not offline: _set_login_enabled(true)
	api.user_name = ""
	if check.ok:
		if check.data is Dictionary:
			var name: Variant = check.data.get("Name")
			if name is String: api.user_name = name
		authenticated.emit()
		return
	api.token = ""
	api.user_id = ""
	var response_status := int(check.get("status", 0))
	if check.get("server_unavailable", false) or response_status in [502, 503, 504]:
		if offline: offline.set_reconnecting(false)
		else: _show_offline()
		return
	if offline: show_login()
	if response_status in [401, 403]:
		_clear_saved_session()
		navigation.status.text = "Your saved session has expired. Sign in again."
	else:
		navigation.status.text = "Could not restore your saved session. Check your connection or sign in again."

func _show_offline() -> void:
	navigation.clear_page()
	navigation.shell.heading.text = "Offline mode"
	navigation.status.text = ""
	var offline := OfflineView.new()
	offline.retry_requested.connect(restore_session.bind(offline))
	offline.sign_in_requested.connect(show_login)
	navigation.page.add_child(offline)

func _set_login_enabled(enabled: bool) -> void:
	for button in navigation.page.find_children("*", "BaseButton", true, false):
		button.disabled = not enabled
	for field in navigation.page.find_children("*", "LineEdit", true, false):
		field.editable = enabled

func _clear_saved_session() -> void:
	if android_bridge != null: android_bridge.save_session("")
	elif session_store.clear_session() != OK:
		push_warning("Could not remove the saved sign-in session.")

func _configure(address: String) -> bool:
	if not api.configure(address):
		navigation.status.text = "Enter a server address beginning with https:// or http://."
		return false
	return true

func signed_in() -> void:
	settings.server = api.server
	settings.save()
	if android_bridge != null:
		android_bridge.save_session(JSON.stringify({"server": api.server, "token": api.token, "user_id": api.user_id}))
	else:
		var error := session_store.save_session({"server": api.server, "token": api.token, "user_id": api.user_id})
		if error != OK:
			push_warning("Could not save the sign-in session. Check available storage and permissions.")
	authenticated.emit()

func _quick_connect() -> void:
	quick_generation += 1
	var generation := quick_generation
	_set_login_enabled(false)
	var result := await api.request("/QuickConnect/Initiate", HTTPClient.METHOD_POST)
	if generation != quick_generation: return
	_set_login_enabled(true)
	if not result.ok:
		navigation.status.text = result.error
		return
	navigation.clear_page()
	Widgets.label("Approve this code in Jellyfin", navigation.page, 36)
	Widgets.label(str(result.data.get("Code", "")), navigation.page, 60)
	Widgets.button("Cancel", show_login, navigation.page)
	var secret: String = result.data.get("Secret", "")
	for attempt in range(60):
		await navigation.shell.get_tree().create_timer(3).timeout
		if generation != quick_generation: return
		var state := await api.request("/QuickConnect/Connect" + api.query({"secret": secret}))
		if generation != quick_generation: return
		if not state.ok:
			navigation.status.text = state.error
			return
		if state.data.get("Authenticated", false):
			var auth := await api.request("/Users/AuthenticateWithQuickConnect", HTTPClient.METHOD_POST, {"Secret": secret})
			if generation != quick_generation: return
			auth = api.accept_login(auth)
			if auth.ok: signed_in()
			else: navigation.status.text = auth.error
			return
	navigation.status.text = "The code expired. Cancel and request a new code."

func sign_out() -> void:
	if not api.token.is_empty(): await api.request("/Sessions/Logout", HTTPClient.METHOD_POST)
	api.token = ""
	api.user_id = ""
	api.user_name = ""
	api.random_library_ids.clear()
	api.random_library_generation.clear()
	_clear_saved_session()
	show_login()
