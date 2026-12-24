class_name ArtworkLoader
extends Node

const ImageDecoder = preload("res://scripts/ui/image_decoder.gd")

var api: JellyfinClient
var queue: Array[String] = []
var _urls: Dictionary[int, String] = {}
var _targets: Dictionary[String, Dictionary] = {}
var active := 0
var cache: Dictionary = {}
var order: Array[String] = []

func clear(target: TextureRect) -> void:
	var id := target.get_instance_id()
	if _urls.has(id):
		var url := _urls[id]
		_urls.erase(id)
		_targets[url].erase(id)
		if _targets[url].is_empty() and url in queue:
			queue.erase(url)
			_targets.erase(url)
	target.texture = null

func fetch(target: TextureRect, item: Dictionary, backdrop: bool = false) -> void:
	var tags: Dictionary = item.get("ImageTags", {}) if item.get("ImageTags") else {}
	if not backdrop and not tags.has("Primary"): return
	if backdrop and not item.get("BackdropImageTags"): return
	_fetch_url(target, api.image_url(item, backdrop))

func fetch_profile(target: TextureRect) -> void:
	var url := api.profile_image_url()
	if not url.is_empty(): _fetch_url(target, url)

func fetch_public_user(target: TextureRect, user: Dictionary) -> void:
	if not user.get("Id") is String or not user.get("PrimaryImageTag") is String or user.PrimaryImageTag.is_empty(): return
	var url := api.user_image_url(user.Id, user.PrimaryImageTag)
	if not url.is_empty(): _fetch_url(target, url)

func fetch_person(target: TextureRect, person: Dictionary) -> void:
	if not person.get("Id"): return
	var image_item := person.duplicate()
	if person.get("PrimaryImageTag"):
		image_item["ImageTags"] = {"Primary": person.PrimaryImageTag}
	fetch(target, image_item)

func _fetch_url(target: TextureRect, url: String) -> void:
	var id := target.get_instance_id()
	if _urls.get(id) == url: return
	if _urls.has(id): clear(target)
	if cache.has(url):
		target.texture = cache[url]
		return
	_urls[id] = url
	if not _targets.has(url):
		_targets[url] = {}
		queue.append(url)
	_targets[url][id] = weakref(target)
	_drain()

func _drain() -> void:
	while active < 4 and not queue.is_empty():
		var url: String = queue.pop_front()
		if not _has_live_targets(url):
			_targets.erase(url)
			continue
		active += 1
		_load(url)

func _has_live_targets(url: String) -> bool:
	var targets := _targets[url]
	for id in targets.keys():
		var target: TextureRect = targets[id].get_ref()
		if target == null or target.is_queued_for_deletion():
			targets.erase(id)
			_urls.erase(id)
	return not targets.is_empty()

func _load(url: String) -> void:
	var request := HTTPRequest.new()
	request.timeout = 12
	add_child(request)
	var response: Array = []
	if request.request(url, ["Authorization: " + api.authorization()]) == OK:
		response = await request.request_completed
	request.queue_free()
	if response.is_empty() or response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200 or not _has_live_targets(url):
		_finish(null, url)
		return
	ImageDecoder.decode(get_tree(), response[3], _finish.bind(url))

func _finish(image: Image, url: String) -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	var texture: ImageTexture
	var targets := _targets[url]
	for id in targets.keys():
		if _urls.get(id) != url: continue
		_urls.erase(id)
		var target: TextureRect = targets[id].get_ref()
		if image == null or target == null or target.is_queued_for_deletion(): continue
		if texture == null: texture = _cache_texture(url, image)
		target.texture = texture
	_targets.erase(url)
	active -= 1
	_drain()

func _cache_texture(url: String, image: Image) -> ImageTexture:
	var texture := ImageTexture.create_from_image(image)
	cache[url] = texture
	order.append(url)
	if order.size() > 48: cache.erase(order.pop_front())
	return texture
