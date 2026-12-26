extends RefCounted

const Worker = preload("res://scripts/core/worker.gd")

static func decode(tree: SceneTree, data: PackedByteArray, completed: Callable) -> void:
	var image: Image = await Worker.run(tree, _decode.bind(data))
	if completed.is_valid(): completed.call(image)

static func _decode(data: PackedByteArray) -> Image:
	if data.size() < 12: return null
	var image := Image.new()
	var error := ERR_FILE_UNRECOGNIZED
	if data[0] == 0xff and data[1] == 0xd8:
		error = image.load_jpg_from_buffer(data)
	elif data.slice(0, 8) == PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]):
		error = image.load_png_from_buffer(data)
	elif data.slice(8, 12).get_string_from_ascii() == "WEBP":
		error = image.load_webp_from_buffer(data)
	return image if error == OK else null
