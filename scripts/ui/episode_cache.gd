extends RefCounted

const LIMIT := 200

var items: Dictionary[int, Dictionary] = {}
var played := PackedByteArray()
var _starts := PackedInt32Array()

func size() -> int:
	return played.size()

func clear() -> void:
	items.clear()
	played.clear()
	_starts.clear()

func page_start(index: int) -> int:
	return _starts[_starts.bsearch(index, false) - 1]

func page_size(offset: int) -> int:
	var next := _starts.bsearch(offset, false)
	return (_starts[next] if next < _starts.size() else played.size()) - offset

func store(offset: int, page: Array, first: int, end: int) -> void:
	if offset == played.size():
		_starts.append(offset)
		played.resize(offset + page.size())
	var count := page_size(offset)
	for index in range(offset, offset + count):
		if items.has(index): continue
		var item: Dictionary = page[index - offset]
		items[index] = item
		played[index] = int(item.get("UserData") and item.UserData.get("Played", false))
	_trim(first, end)

func _trim(first: int, end: int) -> void:
	while items.size() > LIMIT:
		var indices := items.keys()
		var low: int = indices.min()
		var high: int = indices.max()
		if low >= first and high < end: break
		var from_start := first - low > high - end
		var offset := page_start(low if from_start else high)
		var last := offset + page_size(offset)
		if last >= first and offset <= end:
			# Short pages can put three page boundaries in the same viewport.
			var excess := items.size() - LIMIT
			if from_start: last = mini(first, low + excess)
			else: offset = maxi(end, high + 1 - excess)
		for index in range(offset, last): items.erase(index)
