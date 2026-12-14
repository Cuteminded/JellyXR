extends RefCounted

signal countdown_started
signal library_requested(message: String)

var world: ViewingWorld
var pending := false
var generation := 0

func is_episode(item: Dictionary) -> bool:
	return item.get("Type") == "Episode" and not item.has("ExtraReturnItem") and not item.has("MoviePartItems")

func next_episode(previous: Dictionary, api: JellyfinClient) -> Dictionary:
	var current := generation
	_show()
	world.player_loading.show_loading()
	var result := await api.next_episode(previous)
	if current != generation: return {}
	if not result.ok:
		library_requested.emit("Could not load the next episode. " + result.error)
		return {}
	if result.data.is_empty():
		library_requested.emit("")
		return {}
	return await _countdown(result.data)

func _countdown(next: Dictionary) -> Dictionary:
	countdown_started.emit()
	_show()
	var current := generation
	var title := DetailsMetadata.title(next, "Next episode")
	for seconds in range(5, 0, -1):
		world.player_loading.show_countdown(title, seconds)
		await world.get_tree().create_timer(1).timeout
		if current != generation: return {}
	return next

func _show() -> void:
	pending = true
	world.panel.hide()
	world.screen.show()

func cancel() -> void:
	generation += 1
	if not pending: return
	pending = false
	world.player_loading.hide()
	world.screen.hide()
