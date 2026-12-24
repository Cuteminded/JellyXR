extends Timer

signal servers_changed(servers: Array)

const QUERY := "Who is JellyfinServer?"
const REFRESH_SECONDS := 12.0
const MAX_SERVERS := 32

var destination := "255.255.255.255"
var port := 7359
var _peer := PacketPeerUDP.new()
var _retried := false
var _found: Dictionary = {}
var _displayed: Dictionary = {}

func _ready() -> void:
	one_shot = true
	timeout.connect(_poll)
	set_active(true)

func _exit_tree() -> void:
	set_active(false)

func set_active(active: bool) -> void:
	stop()
	_peer.close()
	if active: start(0.15)

func _poll() -> void:
	if not _peer.is_bound():
		_found.clear()
		_retried = false
		if _broadcast(): start(0.35)
		else: _finish_search()
		return

	for index in range(mini(_peer.get_available_packet_count(), 64)):
		_receive(_peer.get_packet())
	if _retried:
		_finish_search()
		return
	_retried = true
	_peer.put_packet(QUERY.to_utf8_buffer())
	start(1.0)
	if _displayed.is_empty(): _publish()

func _finish_search() -> void:
	_peer.close()
	start(REFRESH_SECONDS)
	_publish()

func _publish() -> void:
	if _found != _displayed:
		_displayed = _found.duplicate()
		servers_changed.emit(_displayed.values())

func _broadcast() -> bool:
	if _peer.bind(0, "0.0.0.0") != OK: return false
	_peer.set_broadcast_enabled(true)
	if _peer.set_dest_address(destination, port) != OK: return false
	return _peer.put_packet(QUERY.to_utf8_buffer()) == OK

func _receive(packet: PackedByteArray) -> void:
	if packet.is_empty() or packet.size() > 4096 or _found.size() >= MAX_SERVERS: return
	var json := JSON.new()
	if json.parse(packet.get_string_from_utf8()) != OK or not json.data is Dictionary: return
	var server: Dictionary = json.data
	if not server.get("Address") is String: return
	var address := JellyfinClient.normalize_server_address(server.Address)
	if address.is_empty(): return
	var id: String = server.Id.strip_edges() if server.get("Id") is String else ""
	if id.is_empty(): id = address
	if _found.has(id): return
	for known in _found.values():
		if known.Address == address: return
	var title: String = server.Name.strip_escapes().strip_edges() if server.get("Name") is String else ""
	_found[id] = {"Name": title, "Address": address}
