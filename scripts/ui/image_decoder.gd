extends RefCounted

var _image: Image

static func decode(tree: SceneTree, data: PackedByteArray, completed: Callable) -> void:
	var job := new()
	var task := WorkerThreadPool.add_task(job._decode.bind(data))
	await tree.process_frame
	while not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	if completed.is_valid(): completed.call(job._image)

func _decode(data: PackedByteArray) -> void:
	if data.size() < 12: return
	var image := Image.new()
	var error := ERR_FILE_UNRECOGNIZED
	if data[0] == 0xff and data[1] == 0xd8:
		error = image.load_jpg_from_buffer(data)
	elif data.slice(0, 8) == PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]):
		error = image.load_png_from_buffer(data)
	elif data.slice(8, 12).get_string_from_ascii() == "WEBP":
		error = image.load_webp_from_buffer(data)
	if error == OK: _image = image
