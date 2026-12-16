class_name ArtworkLoader
extends Node

var api: JellyfinClient
var queue: Array[int] = []
var _requests: Dictionary[int, Dictionary] = {}
var active := 0
var cache: Dictionary = {}
var order: Array[String] = []

func clear(target: TextureRect) -> void:
	target.texture = null
	var id := target.get_instance_id()
	if _requests.erase(id): queue.erase(id)

func fetch(target: TextureRect, item: Dictionary, backdrop: bool = false) -> void:
	var tags: Dictionary = item.get("ImageTags", {}) if item.get("ImageTags") else {}
	if not backdrop and not tags.has("Primary"): return
	if backdrop and not item.get("BackdropImageTags"): return
	_fetch_url(target, api.image_url(item, backdrop))

func fetch_profile(target: TextureRect) -> void:
	var url := api.profile_image_url()
	if not url.is_empty(): _fetch_url(target, url)

func fetch_person(target: TextureRect, person: Dictionary) -> void:
	if not person.get("Id"): return
	var image_item := person.duplicate()
	if person.get("PrimaryImageTag"):
		image_item["ImageTags"] = {"Primary": person.PrimaryImageTag}
	fetch(target, image_item)

func _fetch_url(target: TextureRect, url: String) -> void:
	var id := target.get_instance_id()
	if _requests.has(id): clear(target)
	if cache.has(url):
		target.texture = cache[url]
		return
	_requests[id] = {"target": weakref(target), "url": url}
	queue.append(id)
	_drain()

func _drain() -> void:
	while active < 4 and not queue.is_empty():
		var id: int = queue.pop_front()
		var job := _requests[id]
		if not is_instance_valid(job.target.get_ref()):
			_requests.erase(id)
			continue
		active += 1
		_load(id, job)

func _load(id: int, job: Dictionary) -> void:
	var request := HTTPRequest.new()
	request.timeout = 12
	add_child(request)
	var response: Array = []
	if request.request(job.url, ["Authorization: " + api.authorization()]) == OK:
		response = await request.request_completed
	request.queue_free()
	if is_same(_requests.get(id), job):
		_requests.erase(id)
		_apply(job, response)
	active -= 1
	_drain()

func _apply(job: Dictionary, response: Array) -> void:
	var target: TextureRect = job.target.get_ref()
	if not is_instance_valid(target) or response.is_empty(): return
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200: return
	var data: PackedByteArray = response[3]
	if data.size() < 12: return
	var image := Image.new()
	var error := ERR_FILE_UNRECOGNIZED
	if data[0] == 0xff and data[1] == 0xd8: error = image.load_jpg_from_buffer(data)
	elif data.slice(0, 8) == PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]): error = image.load_png_from_buffer(data)
	elif data.slice(8, 12).get_string_from_ascii() == "WEBP": error = image.load_webp_from_buffer(data)
	if error != OK: return
	var texture := ImageTexture.create_from_image(image)
	cache[job.url] = texture
	order.append(job.url)
	if order.size() > 48: cache.erase(order.pop_front())
	target.texture = texture
