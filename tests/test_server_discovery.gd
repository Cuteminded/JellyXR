extends SceneTree

const LoginView = preload("res://scripts/ui/login/login_view.gd")

var responder := PacketPeerUDP.new()
var view := LoginView.new()
var selected := ""
var failures := 0

func _initialize() -> void:
	run_checks.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	if responder.bind(0, "127.0.0.1") != OK:
		push_error("Cannot bind the discovery test responder.")
		quit(1)
		return
	root.size = ViewingWorld.MENU_SIZE
	var shell := UiShell.new()
	var keyboard := VRKeyboard.new()
	root.add_child(shell)
	root.add_child(keyboard)
	keyboard.hide()
	view.setup(shell, keyboard)
	view.show_server("https://saved.example.com")
	view.server_selected.connect(func(url: String): selected = url)
	var discovery := view.discovery
	check(discovery.destination == "255.255.255.255" and discovery.port == 7359, "Discovery defaults to the Jellyfin IPv4 broadcast endpoint.")
	discovery.destination = "127.0.0.1"
	discovery.port = responder.get_local_port()
	view.set_busy("Restoring your saved session...")
	check(discovery.is_stopped() and not view.discovered.visible, "Restoring a session suppresses discovery.")
	view.set_busy("")
	await check_replies()
	await check_refresh()
	discovery.start(0.01)
	if not await receive_query(): return
	send_reply('{"Name":"Late","Address":"http://192.168.1.21:8096"}')
	shell.page.remove_child(view)
	check(discovery.is_stopped() and not discovery._peer.is_bound(), "Leaving the server page stops discovery and closes its socket.")
	view.free()
	responder.close()
	print("Server discovery checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_replies() -> void:
	if not await receive_query(): return
	view.address.text = "https://typed.example.com"
	for reply in ['bad json', '[]', '{}', '{"Address":12}', '{"Address":"file:///bad"}', '{"Address":"http://user:pass@server"}']:
		send_reply(reply)
	send_reply('{"Name":"Cinema","Address":"https://cinema.home/jellyfin/","Id":"one","EndpointAddress":null}')
	send_reply('{"Name":"Cinema","Address":"http://192.168.1.11:8096","Id":"one"}')
	send_reply('{"Name":"Copy","Address":"https://cinema.home/jellyfin"}')
	if not await receive_query(): return
	check(view.discovered.visible and buttons().size() == 1, "Invalid replies and repeated IDs or addresses do not create extra rows.")
	send_reply('{"Name":"Studio","Address":"http://192.168.1.20:8096","Id":"two"}')
	await finish_scan()
	check(buttons().size() == 2, "A second server can answer the retry.")
	check(selected.is_empty() and view.address.text == "https://typed.example.com", "Discovery leaves manual input and server selection alone.")
	if not buttons().is_empty():
		var button: Button = buttons().front()
		for pressed in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = button.get_global_rect().get_center()
			click.pressed = pressed
			root.push_input(click, true)
		check(selected == "https://cinema.home/jellyfin", "Selecting a discovered server preserves its base path.")

func check_refresh() -> void:
	view.discovery.start(0.01)
	if not await receive_query(): return
	if not await receive_query(): return
	check(buttons().size() == 2, "Previous results stay visible until the refresh completes.")
	await finish_scan()
	check(not view.discovered.visible and buttons().is_empty(), "An empty refresh removes unavailable servers.")

func receive_query() -> bool:
	var deadline := Time.get_ticks_msec() + 2000
	while responder.get_available_packet_count() == 0:
		if Time.get_ticks_msec() >= deadline:
			push_error("No discovery query received.")
			quit(1)
			return false
		await process_frame
	var packet := responder.get_packet()
	check(packet.get_string_from_utf8() == "Who is JellyfinServer?", "Only the Jellyfin discovery query is sent.")
	responder.set_dest_address(responder.get_packet_ip(), responder.get_packet_port())
	return true

func send_reply(reply: String) -> void:
	check(responder.put_packet(reply.to_utf8_buffer()) == OK, "The fixture can reply to the discovery socket.")

func finish_scan() -> void:
	view.discovery.start(0.05)
	await view.discovery.timeout
	await process_frame
	check(not view.discovery._peer.is_bound(), "The socket closes between scans.")

func buttons() -> Array[Node]:
	return view.discovered.find_children("*", "Button", true, false)
