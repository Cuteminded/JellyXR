extends SceneTree

const OfflineView = preload("res://scripts/ui/offline_view.gd")

class FixtureSettings extends JellyXRSettings:
	func load_settings(_path: String = PATH) -> void: pass
	func save(_path: String = PATH) -> Error: return OK

class FixtureApi extends JellyfinClient:
	signal release_validation
	signal release_authentication
	var hold_validation := false
	var response := {"ok": true, "data": {"Id": "test-user", "Name": "Saved Viewer"}}
	var server_info := {"ok": true, "data": {"ServerName": "Cinema", "Id": "server-1", "Version": "10.11.0"}}
	var users := {"ok": true, "data": []}
	var credentials := {}
	var requests: Array[String] = []
	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
		requests.append(path)
		if path == "/Users/Me" and hold_validation: await release_validation
		if path == "/Users/AuthenticateByName": credentials = body
		await get_tree().process_frame
		if path == "/System/Info/Public": return server_info
		if path == "/Users/Public": return users
		if path == "/QuickConnect/Initiate": return {"ok": true, "data": {"Code": "123456", "Secret": "fixture"}}
		if path.begins_with("/QuickConnect/Connect?"): return {"ok": true, "data": {"Authenticated": true}}
		if path == "/Users/AuthenticateWithQuickConnect": await release_authentication
		return response

class FixtureApp extends "res://scripts/main.gd":
	var library_shown := false
	func _ready() -> void:
		viewport = SubViewport.new()
		viewport.size = ViewingWorld.MENU_SIZE
		add_child(viewport)
		_setup_ui()
		add_child(photos)
		auth.authenticated.connect(_show_library)
		player_overlay = PlayerOverlay.new()
		add_child(player_overlay)
	func _show_library() -> void:
		navigation.clear_page()
		library_shown = true
	func _stop(_show_menu: bool = true) -> void: pass
	func button(label: String) -> Button:
		for control in page.find_children("*", "Button", true, false):
			if control.text == label or control.accessibility_name == label: return control
		return null
	func field(placeholder: String) -> LineEdit:
		for control in page.find_children("*", "LineEdit", true, false):
			if control.placeholder_text == placeholder: return control
		return null
	func has_label(value: String) -> bool:
		return page.find_children("*", "Label", true, false).any(func(label: Label): return label.is_visible_in_tree() and label.text == value)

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
	await check_saved_startup(restored, data.server)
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
	app.navigation.clear_page()
	api.requests.clear()
	await app.auth.restore_session()
	check(api.requests.is_empty() and app.button("Connect") != null and not app.shell.content_loading.visible, "Missing credentials lead straight to server selection.")
	app.navigation.clear_page()
	app.settings.server = "https://other.example.com"
	store.save_session(data)
	await app.auth.restore_session()
	check(api.requests.is_empty() and api.token.is_empty(), "Tokens are not restored for a different server.")
	check(app.button("Connect") != null and not app.shell.content_loading.visible, "A mismatched session opens server selection immediately.")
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
	await check_server_selection(app, api)
	await check_public_users(app, api)
	await check_quick_connect_cancel(app, api)
	await check_password_login(app, api)
	check(store.clear_session() == OK, "Clearing an absent session succeeds.")
	app.queue_free()
	await process_frame
	print("Session failures: ", failures)
	quit(1 if failures else 0)

func check_saved_startup(store: SessionStore, server: String) -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	app.settings = FixtureSettings.new()
	app.settings.server = server
	app.auth.session_store = store
	app.api.free()
	var api := FixtureApi.new()
	api.hold_validation = true
	app.api = api
	root.add_child(app)
	check(app.auth.login == null and app.page.get_child_count() == 0, "Startup creates neither the login page nor its discovery timer.")
	await create_timer(0.25).timeout
	check(app.shell.content_loading.is_visible_in_tree() and not app.shell.main_content.visible and not app.shell.rail.visible, "Only the loading spinner appears during session validation.")
	check(api.requests == ["/Users/Me"] and app.auth.login == null, "Waiting for Jellyfin keeps login and discovery inactive.")
	api.release_validation.emit()
	await process_frame
	check(app.shell.signed_in and app.page.get_child(0) is LibraryView, "A valid session opens the library directly.")
	await process_frame
	await process_frame
	app.queue_free()
	await process_frame

func check_server_selection(app: FixtureApp, api: FixtureApi) -> void:
	app.library_shown = false
	api.requests.clear()
	var address: LineEdit = app.page.find_children("*", "LineEdit", true, false).front()
	var connect_button := app.button("Connect")
	check(address.text == app.settings.server and app.button("Sign in") == null, "The first step shows the saved server without sign-in controls.")
	address.text = "invalid"
	connect_button.pressed.emit()
	check(api.requests.is_empty() and app.has_label("Enter a server address beginning with https:// or http://."), "An invalid address is rejected locally.")
	address.text = "https://cinema.example.com/jellyfin"
	var valid_server := api.server_info
	api.server_info = {"ok": false, "error": "Server unreachable"}
	connect_button.pressed.emit()
	check(connect_button.disabled and not address.editable and address.focus_mode == Control.FOCUS_NONE, "The server cannot be edited while connecting.")
	await process_frame
	check(address.editable and not connect_button.disabled and app.has_label("Server unreachable"), "A failed server check allows retry.")
	api.server_info = valid_server
	api.requests.clear()
	api.users = {"ok": true, "data": [{"Id": "late", "Name": "Previous user"}]}
	app.auth.login.set_discovered_servers([{"Name": "Nearby", "Address": "http://192.168.1.20:8096"}])
	app.button("Nearby").pressed.emit()
	await process_frame
	check(api.server == "http://192.168.1.20:8096" and api.requests == ["/System/Info/Public", "/Users/Public"], "Discovered addresses use the same server check before loading users.")
	app.button("Change server").pressed.emit()
	await process_frame
	address = app.page.find_children("*", "LineEdit", true, false).front()
	check(address.text == api.server and app.button("Previous user") == null, "Changing server keeps the address and discards late profiles.")
	for response in [{"ok": true, "data": []}, {"ok": false, "error": "Unavailable"}]:
		api.users = response
		app.button("Connect").pressed.emit()
		await process_frame
		check(not app.auth.login.profiles.visible, "The grid takes no space while public users load.")
		await process_frame
		var form := app.field("Username").get_global_rect()
		await process_frame
		check(is_equal_approx(form.get_center().x, app.viewport.size.x / 2.0) and form == app.field("Username").get_global_rect(), "Empty or unavailable profiles keep the form centered without moving.")
		check(not app.button("Sign in").disabled and not app.button("Quick Connect").disabled, "Empty or unavailable profiles leave both sign-in methods available.")
		app.button("Change server").pressed.emit()

func check_public_users(app: FixtureApp, api: FixtureApi) -> void:
	var users := [{"Id": "viewer", "Name": "Viewer", "HasPassword": true}, {"Id": "guest", "Name": "Guest", "HasPassword": false}]
	for index in range(10): users.append({"Name": "Long public username number %d" % index})
	api.users = {"ok": true, "data": users}
	app.button("Connect").pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	check(app.has_label("Cinema") and app.page.find_children("*", "LineEdit", true, false).size() == 2, "The second step identifies the server and only asks for credentials.")
	for profile in ["Viewer", "Guest"]:
		check(profile_has_caption(app.button(profile), profile), "The %s profile shows its name below its avatar." % profile)
	var profiles := app.auth.login.profiles
	check(profiles.visible and app.field("Username").get_global_rect().get_center().x > app.viewport.size.x / 2.0, "Only public users move the form to the right.")
	check(profiles.grid.columns == 3 and profiles.scroll.get_v_scroll_bar().visible, "Large public lists scroll in three columns at the default resolution.")
	var last := app.button("Long public username number 9")
	profiles.scroll.ensure_control_visible(last)
	await process_frame
	check(profiles.scroll.get_global_rect().encloses(last.get_global_rect()), "Long names do not push the last user out of reach.")
	profiles.scroll.scroll_vertical = 0
	await process_frame
	var password := app.field("Password")
	password.text = "previous password"
	var pointer := PointerInput.new()
	pointer.viewport = app.viewport
	var point := app.button("Viewer").get_global_rect().get_center()
	for trigger in [1.0, 0.0]:
		pointer.sample_trigger(trigger)
		pointer.aim(point, true)
	await process_frame
	check(app.field("Username").text == "Viewer" and password.text.is_empty() and api.credentials.is_empty(), "Selecting a protected user clears the old password and waits for input.")
	check(app.keyboard.visible and app.keyboard.target == password and app.keyboard.editor.secret, "The protected profile opens the masked VR keyboard.")
	app.keyboard.hide()
	password.text = "other password"
	api.response = {"ok": false, "error": "Login failed"}
	app.button("Guest").pressed.emit()
	await process_frame
	check(api.credentials == {"Username": "Guest", "Pw": ""}, "A passwordless profile signs in without reusing a previous password.")

func profile_has_caption(button: Button, profile: String) -> bool:
	var avatars := button.find_children("*", "TextureRect", true, false)
	if avatars.is_empty(): return false
	var avatar: TextureRect = avatars.front()
	for label in button.find_children("*", "Label", true, false):
		if label.text == profile and label.is_visible_in_tree() and label.global_position.y >= avatar.get_global_rect().end.y: return true
	return false

func check_quick_connect_cancel(app: FixtureApp, api: FixtureApi) -> void:
	api.response = {"ok": true, "data": {"AccessToken": "late-token", "User": {"Id": "test-user"}}}
	app.button("Quick Connect").pressed.emit()
	await process_frame
	check(app.has_label("123456"), "Quick Connect displays the approval code.")
	await create_timer(3.2).timeout
	check(api.requests.back() == "/Users/AuthenticateWithQuickConnect", "Approval starts authentication.")
	app.button("Cancel").pressed.emit()
	api.release_authentication.emit()
	await process_frame
	check(app.has_label("Cinema") and app.button("Sign in") != null, "Cancel returns to sign-in for the same server.")
	check(not app.library_shown and api.token.is_empty() and app.auth.session_store.load_session().is_empty(), "Cancelled authentication cannot restore a session.")

func check_password_login(app: FixtureApp, api: FixtureApi) -> void:
	api.response = {"ok": false, "error": "Login failed"}
	var username := app.field("Username")
	var password := app.field("Password")
	username.text = "viewer"
	password.text = "fixture"
	var sign_in := app.button("Sign in")
	sign_in.pressed.emit()
	check(sign_in.disabled and not username.editable, "Pending sign-in blocks duplicate submissions.")
	await process_frame
	check(not sign_in.disabled and password.text.is_empty() and app.has_label("Login failed"), "Failed sign-in clears the password and allows retry.")
	api.response = {"ok": true, "data": {"AccessToken": "password-token", "User": {"Id": "test-user"}}}
	username.grab_focus()
	await process_frame
	app.keyboard._submit()
	await process_frame
	check(app.keyboard.target == password and app.keyboard.editor.secret, "Submitting a username opens the password keyboard.")
	app.keyboard._insert("fixture")
	app.keyboard._submit()
	await process_frame
	check(api.credentials == {"Username": "viewer", "Pw": "fixture"} and app.keyboard.editor.text.is_empty(), "Submitting the keyboard sends the password and clears the editor.")
	check(app.library_shown and api.token == "password-token" and app.auth.session_store.load_session().token == api.token, "Sign-in opens the library and saves the session.")

func check_offline(app: FixtureApp, api: FixtureApi, data: Dictionary) -> void:
	app.library_shown = false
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
