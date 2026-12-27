extends SceneTree

const LoginView = preload("res://scripts/ui/login/login_view.gd")

var shell := UiShell.new()
var keyboard := VRKeyboard.new()

func _initialize() -> void:
	call_deferred("capture")

func page() -> LoginView:
	for child in shell.page.get_children():
		shell.page.remove_child(child)
		child.queue_free()
	var view := LoginView.new()
	view.setup(shell, keyboard)
	return view

func snapshot(filename: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var error := root.get_texture().get_image().save_png("res://dist/" + filename + "-preview.png")
	assert(error == OK)

func capture() -> void:
	root.size = ViewingWorld.MENU_SIZE
	root.add_child(shell)
	root.add_child(keyboard)
	keyboard.hide()
	var server := page()
	server.show_server("")
	server.discovery.set_active(false)
	await snapshot("login")
	server.set_discovered_servers([{"Name": "Home cinema", "Address": "http://192.168.1.20:8096"}, {"Name": "Living room", "Address": "https://media.home/jellyfin"}])
	await snapshot("login-discovery")
	server.set_discovered_servers([])
	server.address.grab_focus()
	await process_frame
	keyboard.shifts[0].button_pressed = true
	keyboard.url_shortcuts.get_child(0).pressed.emit()
	assert(server.address.text == "http://", "The HTTP shortcut stays lowercase with Shift active")
	keyboard.editor.select_all()
	keyboard._backspace(VRKeyboard.BACKSPACE_REPEAT_DELAY)
	keyboard.url_shortcuts.get_child(1).pressed.emit()
	assert(server.address.text == "https://", "The HTTPS shortcut inserts the complete prefix")
	await snapshot("keyboard")
	keyboard.hide()
	var api := JellyfinClient.new()
	root.add_child(api)
	api.configure("https://jellyfin.example.com")
	var accounts := page()
	accounts.show_accounts("Home cinema", api.server)
	var users := []
	for username in ["Avery", "Noah", "Sofia", "Mika", "Felix"]:
		users.append({"Name": username, "HasPassword": true})
	users.append({"Name": "Guest", "Id": "guest", "PrimaryImageTag": "example", "HasPassword": false})
	accounts.profiles.artwork.cache[api.user_image_url("guest", "example")] = preload("res://assets/icons/material/account.svg")
	accounts.show_users(api, {"ok": true, "data": users})
	await snapshot("login-users")
	accounts.password.grab_focus()
	await process_frame
	keyboard._type("x")
	assert(accounts.password.text == "x", "Keyboard edits must reach the selected field")
	keyboard._backspace(VRKeyboard.BACKSPACE_REPEAT_DELAY)
	assert(accounts.password.text.is_empty(), "Backspace must remove the typed character")
	keyboard.hide()
	var manual := page()
	manual.show_accounts("Home cinema", api.server)
	manual.show_users(api, {"ok": true, "data": []})
	await snapshot("login-manual")
	page().show_code("248631")
	await snapshot("login-quick-connect")
	print("Login previews: PASS")
	quit()
