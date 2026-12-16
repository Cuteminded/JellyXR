extends SceneTree

class FixtureApi extends JellyfinClient:
	signal resume_catalog
	var pause_next := false
	var catalogs := 0
	var missing := []
	var pages := []

	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, _body: Dictionary = {}) -> Dictionary:
		var items := []
		if "SortBy=Random" in path:
			catalogs += 1
			for index in range(52): items.append({"Id": str(index)})
			if pause_next:
				pause_next = false
				items.reverse()
				await resume_catalog
		else:
			var ids := path.get_slice("Ids=", 1).get_slice("&", 0).uri_decode().split(",")
			pages.append(ids[0])
			for id in ids:
				if int(id) not in missing: items.push_front({"Id": id})
		return {"ok": true, "data": {"Items": items, "TotalRecordCount": items.size()}}

func _initialize() -> void:
	run_checks.call_deferred()

func run_checks() -> void:
	var api := FixtureApi.new()
	api.library_sort_by = "Random"
	await check_missing_items(api)
	await check_cache(api)
	api.free()
	print("Random library checks: PASS")
	quit()

func check_missing_items(api: FixtureApi) -> void:
	api.missing = [2, 8] + range(25, 50)
	var first := await api.library("", 0, "movies")
	assert(first.data.Items.size() == 23 and first.data.Items.back().Id == "24")
	assert(first.data.NextStartIndex == 25 and first.data.TotalRecordCount == 52)
	var last := await api.library("", first.data.NextStartIndex, "movies")
	assert(last.data.Items == [{"Id": "50"}, {"Id": "51"}], "An empty batch must not hide later titles")
	assert(last.data.NextStartIndex == 52 and api.pages == ["0", "25", "50"])
	var end := await api.library("", last.data.NextStartIndex, "movies")
	assert(end.data.Items.is_empty() and end.data.NextStartIndex == 52 and api.pages.size() == 3)
	api.missing = range(52)
	var empty := await api.library("deleted")
	assert(empty.data.Items.is_empty() and empty.data.NextStartIndex == 52)
	api.missing.clear()

func check_cache(api: FixtureApi) -> void:
	api.pause_next = true
	api.library("current")
	await api.library("current")
	for index in range(api.MAX_RANDOM_SNAPSHOTS - 1): await api.library(str(index))
	var before := api.catalogs
	await api.library("current", 25)
	await api.library("new")
	api.resume_catalog.emit()
	var last := await api.library("current", 50)
	assert(api.random_library_ids.size() == api.MAX_RANDOM_SNAPSHOTS)
	assert(api.catalogs == before + 1, "Reading a snapshot keeps it in the cache")
	assert(last.data.Items.front().Id == "50", "A late response cannot replace a newer shuffle")
	await api.library("0", 25)
	assert(api.catalogs == before + 2, "The least recently used snapshot was evicted")
