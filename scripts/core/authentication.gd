extends RefCounted

signal authenticated

const OfflineView = preload("res://scripts/ui/offline_view.gd")
const Navigation = preload("res://scripts/core/navigation.gd")
const LoginView = preload("res://scripts/ui/login/login_view.gd")

var navigation: Navigation
var android_bridge: Object
var session_store := SessionStore.new()
var login: LoginView
var server_name := ""
var api: JellyfinClient:
	get: return navigation.api
var settings: JellyXRSettings:
	get: return navigation.settings

func setup(pages: Navigation, video: VideoBackend) -> void:
	navigation = pages
	if video.has_android_services(): android_bridge = video.bridge

func show_login() -> void:
	navigation.reset_history()
	navigation.shell.set_signed_in(false)
	_show_server(settings.server)

func _new_page() -> void:
	navigation.clear_page()
	login = LoginView.new()
	login.setup(navigation.shell, navigation.keyboard)

func _show_server(address: String) -> void:
	_new_page()
	login.show_server(address)
	login.server_selected.connect(_connect_server)

func _connect_server(address: String) -> void:
	if login.busy: return
	navigation.keyboard.hide()
	if not api.configure(address):
		login.set_message("Enter a server address beginning with https:// or http://.", true)
		return
	api.token = ""
	api.user_id = ""
	api.user_name = ""
	var generation := navigation.page_generation
	login.set_busy("Connecting to Jellyfin...")
	var result := await api.public_server_info()
	if generation != navigation.page_generation: return
	if not result.ok:
		_login_error(result.error)
		return
	server_name = result.data.ServerName
	_show_accounts()

func _show_accounts() -> void:
	_new_page()
	login.show_accounts(server_name, api.server)
	login.change_server.connect(_show_server.bind(api.server))
	login.sign_in_requested.connect(_sign_in)
	login.quick_connect_requested.connect(_quick_connect)
	var generation := navigation.page_generation
	var users := await api.public_users()
	if generation == navigation.page_generation: login.show_users(api, users)

func _sign_in(username: String, password: String) -> void:
	if login.busy: return
	login.set_busy("Signing in...")
	var generation := navigation.page_generation
	var result := await api.login(username, password)
	if generation != navigation.page_generation: return
	if result.ok: signed_in()
	else: _login_error(result.error)

func _login_error(message: String) -> void:
	login.set_busy("")
	login.set_message(message, true)

func _load_saved_session() -> bool:
	var data: Variant
	if android_bridge != null:
		var saved: String = android_bridge.load_session()
		data = JSON.parse_string(saved) if not saved.is_empty() else null
	else:
		data = session_store.load_session()
	if not data is Dictionary or data.get("server", "") != settings.server: return false
	for key in ["token", "user_id"]:
		if not data.get(key) is String or data[key].is_empty(): return false
	if not api.configure(settings.server): return false
	api.token = data.token
	api.user_id = data.user_id
	return true

func restore_session(offline: OfflineView = null) -> void:
	if not _load_saved_session():
		show_login()
		return
	if offline:
		offline.set_reconnecting(true)
	else:
		if navigation.page.get_child_count() > 0: navigation.clear_page()
		navigation.shell.set_content_loading(true)
	var generation := navigation.page_generation
	var check := await api.request("/Users/Me")
	if generation != navigation.page_generation: return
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
	show_login()
	if response_status in [401, 403]:
		_clear_saved_session()
		login.set_message("Your saved session has expired. Sign in again.", true)
	else:
		login.set_message("Could not restore your saved session. Check your connection or sign in again.", true)

func _show_offline() -> void:
	navigation.clear_page()
	navigation.shell.heading.text = "Offline mode"
	navigation.shell.set_status("")
	var offline := OfflineView.new()
	offline.retry_requested.connect(restore_session.bind(offline))
	offline.sign_in_requested.connect(show_login)
	navigation.page.add_child(offline)

func _clear_saved_session() -> void:
	if android_bridge != null: android_bridge.save_session("")
	elif session_store.clear_session() != OK:
		push_warning("Could not remove the saved sign-in session.")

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
	if login.busy: return
	var generation := navigation.page_generation
	login.set_busy("Requesting a Quick Connect code...")
	var result := await api.request("/QuickConnect/Initiate", HTTPClient.METHOD_POST)
	if generation != navigation.page_generation: return
	if not result.ok:
		_login_error("Quick Connect is disabled on this server." if result.get("status") == 401 else result.error)
		return
	if not result.data is Dictionary or not result.data.get("Code") or not result.data.get("Secret"):
		_login_error("Jellyfin did not return a Quick Connect code. Try again.")
		return
	_new_page()
	login.show_code(str(result.data.Code))
	login.cancelled.connect(_show_accounts)
	_wait_for_approval(result.data.Secret)

func _wait_for_approval(secret: String) -> void:
	var generation := navigation.page_generation
	for attempt in range(60):
		await navigation.shell.get_tree().create_timer(3).timeout
		if generation != navigation.page_generation: return
		var state := await api.request("/QuickConnect/Connect" + api.query({"secret": secret}))
		if generation != navigation.page_generation: return
		if not state.ok:
			login.set_message(state.error, true)
			return
		if state.data is Dictionary and state.data.get("Authenticated", false):
			var auth := await api.request("/Users/AuthenticateWithQuickConnect", HTTPClient.METHOD_POST, {"Secret": secret})
			if generation != navigation.page_generation: return
			auth = api.accept_login(auth)
			if auth.ok: signed_in()
			else: login.set_message(auth.error, true)
			return
	login.set_message("The code expired. Cancel and request a new code.", true)

func sign_out() -> void:
	if not api.token.is_empty(): await api.request("/Sessions/Logout", HTTPClient.METHOD_POST)
	api.token = ""
	api.user_id = ""
	api.user_name = ""
	api.random_library_ids.clear()
	_clear_saved_session()
	show_login()
