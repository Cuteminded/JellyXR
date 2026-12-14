extends SceneTree

const OfflineView = preload("res://scripts/ui/offline_view.gd")

class FixtureSettings extends JellyXRSettings:
	func save(_path: String = PATH) -> Error: return OK

class FixtureApi extends JellyfinClient:
	signal release_authentication
	var response := {"ok": true, "data": {"Id": "test-user", "Name": "Saved Viewer"}}
	var requests: Array[String] = []
	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, _body: Dictionary = {}) -> Dictionary:
		requests.append(path)
		await get_tree().process_frame
		if path == "/QuickConnect/Initiate": return {"ok": true, "data": {"Code": "123456", "Secret": "fixture"}}
		if path.begins_with("/QuickConnect/Connect?"): return {"ok": true, "data": {"Authenticated": true}}
		if path == "/Users/AuthenticateWithQuickConnect": await release_authentication
		return response

class FixtureApp extends "res://scripts/main.gd":
	var library_shown := false
	func _ready() -> void:
		viewport = SubViewport.new()
		viewport.size = Vector2i(1440, 900)
		add_child(viewport)
		_setup_ui()
		add_child(photos)
		auth.authenticated.connect(_show_library)
		player_overlay = PlayerOverlay.new()
		add_child(player_overlay)
	func _show_library() -> void:
		navigation.clear_page()
		library_shown = true
	func _stop(_show_menu: bool = true, _report: bool = true) -> void: pass

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	var store := SessionStore.new()
	store.path = "user://session-test.cfg"
	store.clear_session()
	check(store.load_session().is_empty(), "Missing sessions load safely.")
	var data := {"server": "https://example.com", "token": "test-token", "user_id": "test-user"}
	check(store.save_session(data) == OK, "Session can be saved.")
	var restored := SessionStore.new()
	restored.path = store.path
	check(restored.load_session() == data, "Session survives a new store instance.")
	var config := ConfigFile.new()
	config.load(store.path)
	check(not config.has_section_key("session", "password"), "No password is stored.")
	config.set_value("session", "token", 42)
	config.save(store.path)
	check(store.load_session().is_empty(), "Malformed session values are rejected.")
	store.save_session(data)
	var app := FixtureApp.new()
	app.settings = FixtureSettings.new()
	app.settings.server = data.server
	app.auth.session_store = restored
	app.api.free()
	var api := FixtureApi.new()
	app.api = api
	app.add_child(api)
	app.add_child(app.playback.video)
	app.add_child(app.playback.session)
	app.add_child(app.playback.subtitles)
	app.add_child(app.subtitle_overlay)
	root.add_child(app)
	app.set_process(false)
	await app.auth.restore_session()
	check(app.library_shown and api.token == data.token and api.requests == ["/Users/Me"], "Startup validates and restores the saved login.")
	check(api.user_name == "Saved Viewer", "Session restore reads the Jellyfin username.")
	await check_offline(app, api, data)
	app.settings.server = "https://other.example.com"
	store.save_session(data)
	api.requests.clear()
	await app.auth.restore_session()
	check(api.requests.is_empty() and api.token.is_empty(), "Tokens are not restored for a different server.")
	app.settings.server = data.server
	api.server = data.server
	api.accept_login({"ok": true, "data": {"AccessToken": data.token, "User": {"Id": data.user_id, "Name": "New Viewer"}}})
	check(api.user_name == "New Viewer", "Sign-in reads the Jellyfin username.")
	store.clear_session()
	app.auth.signed_in()
	check(store.load_session() == data, "Successful sign-in saves the PC session.")
	await app._sign_out()
	check(store.load_session().is_empty() and api.token.is_empty() and not app.shell.signed_in and not app.shell.heading.visible, "Sign-out removes the local session and returns to login.")
	check(api.user_name.is_empty(), "Sign-out clears the Jellyfin username.")
	await check_quick_connect_cancel(app, api)
	await check_password_login(app, api)
	check(store.clear_session() == OK, "Clearing an absent session succeeds.")
	app.queue_free()
	await process_frame
	print("Session failures: ", failures)
	quit(1 if failures else 0)

func check_quick_connect_cancel(app: FixtureApp, api: FixtureApi) -> void:
	app.library_shown = false
	api.response = {"ok": true, "data": {"AccessToken": "late-token", "User": {"Id": "test-user"}}}
	var buttons := app.page.find_children("*", "Button", true, false)
	for button in buttons:
		if button.text == "Quick Connect": button.pressed.emit()
	await process_frame
	check(app.page.get_child(1).text == "123456", "Quick Connect displays the approval code.")
	await create_timer(3.2).timeout
	check(api.requests.back() == "/Users/AuthenticateWithQuickConnect", "Approval starts authentication.")
	for button in app.page.find_children("*", "Button", true, false):
		if button.text == "Cancel": button.pressed.emit()
	api.release_authentication.emit()
	check(not app.library_shown and api.token.is_empty() and app.auth.session_store.load_session().is_empty(), "Cancelled authentication cannot restore a session.")

func check_password_login(app: FixtureApp, api: FixtureApi) -> void:
	api.response = {"ok": false, "error": "Login failed"}
	var fields := app.page.find_children("*", "LineEdit", true, false)
	fields[1].text = "viewer"
	fields[2].text = "fixture"
	var buttons := app.page.find_children("*", "Button", true, false)
	var sign_in: Button = buttons.filter(func(button: Button): return button.text == "Sign in").front()
	sign_in.pressed.emit()
	check(sign_in.disabled and not fields[1].editable, "Pending sign-in blocks duplicate submissions.")
	await process_frame
	check(not sign_in.disabled and fields[2].text.is_empty() and app.status.text == "Login failed", "Failed sign-in clears the password and allows retry.")
	api.response = {"ok": true, "data": {"AccessToken": "password-token", "User": {"Id": "test-user"}}}
	fields[2].text = "fixture"
	sign_in.pressed.emit()
	await process_frame
	check(app.library_shown and api.token == "password-token" and app.auth.session_store.load_session().token == api.token, "Sign-in opens the library and saves the session.")

func check_offline(app: FixtureApp, api: FixtureApi, data: Dictionary) -> void:
	app.library_shown = false
	app.auth.show_login()
	api.response = {"ok": false, "error": "Offline", "server_unavailable": true}
	await app.auth.restore_session()
	var offline := app.page.get_child(0) as OfflineView
	check(offline != null and not app.library_shown, "An unreachable server opens the offline view.")
	check(api.token.is_empty() and app.auth.session_store.load_session() == data, "Connection failures preserve the saved session.")
	if offline == null: return
	offline.retry_button.pressed.emit()
	check(offline.retry_button.disabled and offline.sign_in_button.disabled, "Offline controls are disabled during a retry.")
	await process_frame
	check(offline.get_parent() == app.page and not offline.retry_button.disabled, "A failed retry keeps the offline view available.")
	api.response = {"ok": true, "data": {"Id": "test-user"}}
	offline.retry_button.pressed.emit()
	await process_frame
	check(app.library_shown and offline.get_parent() == null and api.token == data.token, "A successful retry opens the library using the saved login.")
	api.response = {"ok": false, "status": 503, "error": "Unavailable"}
	await app.auth.restore_session()
	offline = app.page.get_child(0) as OfflineView
	check(offline != null, "A temporary server outage reported by a proxy also opens offline mode.")
	if offline == null: return
	offline.sign_in_button.pressed.emit()
	check(offline.get_parent() == null and not app.shell.heading.visible and app.auth.session_store.load_session() == data, "Back to sign in leaves the saved session available.")
	await app.auth.restore_session()
	offline = app.page.get_child(0) as OfflineView
	api.response = {"ok": false, "status": 401, "error": "Expired"}
	await app.auth.restore_session(offline)
	check(not app.shell.heading.visible and app.auth.session_store.load_session().is_empty() and api.token.is_empty(), "An expired session returns to sign in and removes the saved credentials.")
