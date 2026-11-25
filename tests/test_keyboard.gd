extends SceneTree

var viewport := SubViewport.new()
var keyboard := VRKeyboard.new()
var failures := 0
var submitted := ""

func _initialize() -> void:
	run_checks.call_deferred()

func run_checks() -> void:
	viewport.size = Vector2i(1536, 960)
	root.add_child(viewport)
	var address := Widgets.input("https://jellyfin.example.com", viewport)
	var username := Widgets.input("Username", viewport)
	var password := Widgets.input("Password", viewport, true)
	var search := Widgets.input("Search Movies", viewport)
	search.text_submitted.connect(func(value: String): submitted = value)
	viewport.add_child(keyboard)

	keyboard.edit(address, VRKeyboard.FieldType.SERVER_ADDRESS)
	await process_frame
	check(keyboard.url_shortcuts.is_visible_in_tree(), "URL shortcuts appear for the server address")
	check(find_key("Enter") != null, "The server address uses Enter")
	var number_row := keyboard.character_keys["1"].get_parent() as HBoxContainer
	check(keyboard.url_shortcuts.position.y + keyboard.url_shortcuts.size.y < number_row.position.y,
		"URL shortcuts sit above the number row")
	var address_height := keyboard.size.y
	click(keyboard.url_shortcuts.get_child(1))
	click(keyboard.character_keys["j"])
	click(keyboard.character_keys["."])
	click(keyboard.character_keys["1"])
	check(address.text == "https://j.1", "URL shortcut, letters, punctuation and numbers update the address")

	for field in [username, password]:
		keyboard.edit(field)
		await process_frame
		check(not keyboard.url_shortcuts.is_visible_in_tree(), "URL shortcuts stay hidden for " + field.placeholder_text)
		check(keyboard.editor.secret == field.secret, "The preview respects password masking")
	keyboard.edit(search, VRKeyboard.FieldType.SEARCH)
	await process_frame
	check(not keyboard.url_shortcuts.is_visible_in_tree(), "URL shortcuts stay hidden for search")
	check(find_key("Search") != null and find_key("Enter") == null, "Search fields use the Search key")
	check(keyboard.size.y < address_height, "The keyboard collapses the hidden shortcuts row")

	click(keyboard.shifts[1])
	check(keyboard.shifts[0].button_pressed and keyboard.character_keys["1"].text == "!",
		"Both Shift keys show the shifted layout")
	click(keyboard.character_keys["1"])
	click(keyboard.caps_lock)
	click(keyboard.character_keys["a"])
	click(keyboard.character_keys["b"])
	click(find_key("Space"))
	click(keyboard.character_keys["c"])
	click(find_key("Backspace"))
	check(search.text == "!AB ", "Shift applies once, Caps Lock persists, and Space and Backspace edit text")
	check(keyboard.editor.has_focus(), "Controller clicks keep the text editor focused")

	keyboard.editor.select(0, 2)
	click(keyboard.character_keys["d"])
	check(search.text == "DB ", "Typing replaces the selected text")
	click(find_key("Search"))
	check(submitted == "DB " and not keyboard.visible, "Search submits the query and closes the keyboard")

	viewport.size = Vector2i(800, 450)
	keyboard.edit(username)
	await process_frame
	check(find_key("Enter") != null and find_key("Search") == null, "The keyboard restores Enter after search")
	var drawn_size := keyboard.size * keyboard.scale
	check(drawn_size.x < viewport.size.x and drawn_size.y < viewport.size.y,
		"The keyboard fits a smaller desktop viewport")
	click(find_key("Close"))
	check(not keyboard.visible and submitted == "DB ", "Close dismisses the keyboard without submitting")
	await check_backspace_repeat(username, password)
	await check_password_visibility(username, password)
	quit(1 if failures else 0)

func check_password_visibility(username: LineEdit, password: LineEdit) -> void:
	password.text = "example-pass"
	keyboard.edit(password)
	await process_frame
	var toggle := keyboard.password_toggle
	var show_icon := toggle.icon
	check(toggle.is_visible_in_tree() and keyboard.editor.secret and toggle.accessibility_name == "Show password",
		"Password entry starts masked with a Show password button")
	keyboard.editor.caret_column = 3
	click(toggle)
	check(not keyboard.editor.secret and toggle.icon != show_icon and toggle.accessibility_name == "Hide password",
		"The eye reveals the preview and switches to Hide password")
	check(keyboard.editor.has_focus() and keyboard.editor.caret_column == 3 and password.secret
		and password.text == "example-pass", "Toggling preserves the caret, password and original field masking")
	click(toggle)
	check(keyboard.editor.secret and toggle.icon == show_icon, "Clicking the eye again masks the preview")

	click(toggle)
	click(find_key("Close"))
	check(keyboard.editor.secret, "Closing the keyboard masks the preview again")
	keyboard.edit(password)
	await process_frame
	check(keyboard.editor.secret and not toggle.button_pressed, "Reopening the password field starts masked")
	keyboard.edit(username)
	await process_frame
	check(not toggle.is_visible_in_tree() and not keyboard.editor.secret, "The eye is hidden for ordinary text fields")

func check_backspace_repeat(username: LineEdit, password: LineEdit) -> void:
	username.text = "abcdefghijklmnopqrstuvwxyz"
	keyboard.edit(username)
	await process_frame
	var key := find_key("Backspace")
	var center := key.get_global_transform_with_canvas() * (key.size / 2.0)
	var pointer := PointerInput.new()
	pointer.viewport = viewport
	pointer.sample_trigger(0.65)
	pointer.aim(center, true)
	check(username.text == "abcdefghijklmnopqrstuvwxy", "Backspace deletes once as soon as the trigger is pressed")

	await create_timer(0.55).timeout
	check(username.text.length() < 25, "Holding Backspace repeats deletion")
	pointer.aim(Vector2.ZERO, false)
	pointer.sample_trigger(0.0)
	pointer.aim(Vector2.ZERO, false)
	var remaining := username.text
	await create_timer(0.16).timeout
	check(username.text == remaining, "Release stops Backspace even when the pointer leaves the keyboard")

	pointer.sample_trigger(0.65)
	pointer.aim(center, true)
	keyboard.hide()
	password.text = "secret"
	keyboard.edit(password)
	await create_timer(0.5).timeout
	check(password.text == "secret", "A held Backspace cannot carry over to another field")
	pointer.cancel()

func find_key(label: String) -> Button:
	for key in keyboard.find_children("*", "Button", true, false):
		if key.text == label: return key
	return null

func click(key: Button) -> void:
	var center := key.get_global_transform_with_canvas() * (key.size / 2.0)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = center
		event.pressed = pressed
		viewport.push_input(event, true)

func check(result: bool, message: String) -> void:
	if result:
		print("PASS: " + message)
	else:
		failures += 1
		push_error(message)
