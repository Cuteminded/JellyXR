class_name JellyfinClient
extends Node

const HeadsetName = preload("res://scripts/vr/headset_name.gd")
const Worker = preload("res://scripts/core/worker.gd")
const COLLECTION_MEMBER_TYPES := ["BoxSet", "Movie", "Series", "Episode", "Video", "MusicVideo", "Photo"]
const MAX_RANDOM_SNAPSHOTS := 8
const RANDOM_CACHE_BYTES := 16 * 1024 * 1024
const CLEANUP_TIMEOUT := 3.0
const REQUEST_TIMEOUT := 20.0

var server := "":
	set(value):
		if value != server: _clear_session_cache()
		server = value
var token := "":
	set(value):
		if value != token: _clear_session_cache()
		token = value
var user_id := "":
	set(value):
		if value != user_id: _clear_session_cache()
		user_id = value
var user_name := ""
var session_generation := 0
var device_id := ""
var library_sort_by := "SortName"
var library_sort_order := "Ascending"
var random_library_ids: Dictionary = {}
var random_cache_limit := RANDOM_CACHE_BYTES
var _artwork: ArtworkLoader

func artwork_loader() -> ArtworkLoader:
	if not is_instance_valid(_artwork):
		_artwork = ArtworkLoader.new()
		_artwork.api = self
		add_child(_artwork)
	return _artwork

func _clear_session_cache() -> void:
	session_generation += 1
	random_library_ids.clear()
	if is_instance_valid(_artwork): _artwork.reset()

func authorization() -> String:
	var name := headset_name().replace("\\", "\\\\").replace('"', '\\"').replace("\r", " ").replace("\n", " ")
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	var value := 'MediaBrowser Client="jellyXR", Device="%s", DeviceId="%s", Version="%s"' % [name, device_id, version]
	if not token.is_empty():
		value += ', Token="%s"' % token
	return value

func headset_name() -> String:
	var name := HeadsetName.current()
	return "OpenXR" if name.is_empty() else name

func configure(address: String) -> bool:
	var clean := normalize_server_address(address)
	if clean.is_empty(): return false
	server = clean
	return true

static func normalize_server_address(address: String) -> String:
	var clean := address.strip_edges().trim_suffix("/")
	if not (clean.begins_with("https://") or clean.begins_with("http://")):
		return ""
	if "@" in clean or "?" in clean or "#" in clean or " " in clean or clean != clean.strip_escapes():
		return ""
	var authority := clean.split("://", true, 1)[1].split("/", true, 1)[0]
	return "" if authority.is_empty() or authority.begins_with(":") else clean

func request(path: String, method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
	var response := await _request_bytes(path, method, body)
	if not response.ok: return response
	return _parse_json(response.data)

func _request_bytes(path: String, method: HTTPClient.Method, body: Dictionary) -> Dictionary:
	var http := HTTPRequest.new()
	var stopping := method == HTTPClient.METHOD_POST and path == "/Sessions/Playing/Stopped"
	var closing_encoding := method == HTTPClient.METHOD_DELETE and path.begins_with("/Videos/ActiveEncodings?")
	http.timeout = CLEANUP_TIMEOUT if stopping or closing_encoding else REQUEST_TIMEOUT
	add_child(http)
	var headers := PackedStringArray(["Authorization: " + authorization(), "Content-Type: application/json"])
	var error := http.request(server + path, headers, method, JSON.stringify(body) if method != HTTPClient.METHOD_GET else "")
	if error != OK:
		http.queue_free()
		return {"ok": false, "error": "Could not start the request."}
	var response: Array = await http.request_completed
	http.queue_free()
	var code := int(response[1])
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "Cannot reach the server. Check the address and connection.", "server_unavailable": true}
	if code < 200 or code >= 300:
		var message := "Server returned HTTP %d." % code
		if code == 401: message = "Your session has expired, or your username or password is incorrect."
		if code == 403: message = "This account does not have permission for this action."
		return {"ok": false, "error": message, "status": code}
	return {"ok": true, "data": response[3]}

static func _parse_json(bytes: PackedByteArray) -> Dictionary:
	var raw := bytes.get_string_from_utf8()
	if raw.is_empty(): return {"ok": true, "data": {}}
	var parser := JSON.new()
	if parser.parse(raw) != OK:
		return {"ok": false, "error": "The server returned an unexpected response. Check your Jellyfin server address."}
	var data: Variant = parser.data
	return {"ok": true, "data": data if data != null else {}}

func public_server_info() -> Dictionary:
	var result := await request("/System/Info/Public")
	if not result.ok: return result
	var info: Variant = result.data
	if info is Dictionary and info.get("ServerName") is String and not info.ServerName.strip_edges().is_empty():
		var product: Variant = info.get("ProductName", "Jellyfin")
		if product is String and product.containsn("Jellyfin"): return result
	return {"ok": false, "error": "No Jellyfin server found. Check the server address."}

func public_users() -> Dictionary:
	var result := await request("/Users/Public")
	if not result.ok: return result
	if not result.data is Array:
		return {"ok": false, "error": "The server returned an invalid list of public users."}
	result.data = result.data.filter(func(user: Variant):
		return user is Dictionary and user.get("Name") is String and not user.Name.strip_edges().is_empty())
	return result

func login(username: String, password: String) -> Dictionary:
	var result := await request("/Users/AuthenticateByName", HTTPClient.METHOD_POST, {"Username": username, "Pw": password})
	return accept_login(result)

func accept_login(result: Dictionary) -> Dictionary:
	if not result.ok: return result
	var data: Variant = result.data
	var access_token: Variant = data.get("AccessToken") if data is Dictionary else null
	var user: Variant = data.get("User") if data is Dictionary else null
	var id: Variant = user.get("Id") if user is Dictionary else null
	if not access_token is String or access_token.is_empty() or not id is String or id.is_empty():
		return {"ok": false, "error": "The server returned an incomplete sign-in response."}
	token = access_token
	user_id = id
	user_name = user.Name if user.get("Name") is String else ""
	return result

func query(values: Dictionary) -> String:
	var pairs := PackedStringArray()
	for key in values:
		pairs.append(str(key).uri_encode() + "=" + str(values[key]).uri_encode())
	return "?" + "&".join(pairs)

func library(search: String = "", offset: int = 0, parent_id: String = "", restore_order: bool = false) -> Dictionary:
	return await _browse_titles(search, offset, parent_id, false, restore_order)

func favourites(search: String, offset: int, restore_order: bool = false) -> Dictionary:
	return await _browse_titles(search, offset, "", true, restore_order)

func person_titles(person_id: String, excluded_title_id: String, search: String, offset: int) -> Dictionary:
	var values := {
		"UserId": user_id, "PersonIds": person_id, "Recursive": "true",
		"IncludeItemTypes": "Movie,Series,Video,MusicVideo", "Fields": "Overview,UserData",
		"SortBy": "SortName", "SortOrder": "Ascending", "CollapseBoxSetItems": "false",
		"Limit": 25, "StartIndex": offset,
	}
	if not excluded_title_id.is_empty(): values["ExcludeItemIds"] = excluded_title_id
	if not search.is_empty(): values["SearchTerm"] = search
	return await request("/Items" + query(values))

func _browse_titles(search: String, offset: int, parent_id: String, favourites_only: bool, restore_order: bool) -> Dictionary:
	var values := {"UserId": user_id, "Recursive": "true", "IncludeItemTypes": "Movie,Series,Video,MusicVideo,Photo", "Fields": "Overview,UserData", "Limit": 25, "StartIndex": offset, "SortBy": library_sort_by, "SortOrder": library_sort_order}
	if favourites_only:
		values["IsFavorite"] = "true"
		values["IncludeItemTypes"] = "Movie,Series,Video,MusicVideo"
	elif search.is_empty() and parent_id.is_empty():
		values["SortBy"] = "DateCreated"
		values["SortOrder"] = "Descending"
	if not search.is_empty(): values["SearchTerm"] = search
	if not parent_id.is_empty(): values["ParentId"] = parent_id
	if values["SortBy"] == "Random":
		return await _random_library(values, offset, restore_order)
	return await request("/Items" + query(values))

func folder_items(search: String = "", offset: int = 0, parent_id: String = "", restore_order: bool = false) -> Dictionary:
	var values := {"UserId": user_id, "ParentId": parent_id, "Recursive": "false" if search.is_empty() else "true", "IncludeItemTypes": "Folder,PhotoAlbum,Video,MusicVideo,Photo", "Fields": "Overview,UserData", "Limit": 25, "StartIndex": offset, "SortBy": library_sort_by, "SortOrder": library_sort_order}
	if not search.is_empty(): values["SearchTerm"] = search
	if values["SortBy"] == "Random": return await _random_library(values, offset, restore_order)
	return await request("/Items" + query(values))

func collection_items(search: String, offset: int, parent_id: String, inside_collection: bool, restore_order: bool = false) -> Dictionary:
	if inside_collection: return await _collection_members(search, offset, parent_id)
	var values := {
		"UserId": user_id, "ParentId": parent_id, "Recursive": "true", "IncludeItemTypes": "BoxSet",
		"Fields": "Overview,UserData", "Limit": 25, "StartIndex": offset,
		"SortBy": library_sort_by, "SortOrder": library_sort_order,
	}
	if not search.is_empty(): values["SearchTerm"] = search
	if library_sort_by == "Random": return await _random_library(values, offset, restore_order)
	return await request("/Items" + query(values))

func _collection_members(search: String, offset: int, collection_id: String) -> Dictionary:
	var values := {
		"UserId": user_id, "ParentId": collection_id, "Recursive": "false",
		"Fields": "Overview,UserData", "Limit": 25, "StartIndex": offset, "CollapseBoxSetItems": "false",
	}
	var matches: Array = []
	var total := offset + 1
	# Jellyfin 10.11 pages linked members before applying item type filters.
	while offset < total and matches.is_empty():
		values.StartIndex = offset
		var result := await request("/Items" + query(values))
		if not result.ok: return result
		var members: Array = result.data.get("Items", [])
		offset += members.size()
		total = int(result.data.get("TotalRecordCount", offset))
		if members.is_empty(): break
		matches = members.filter(func(item: Dictionary):
			return item.get("Type") in COLLECTION_MEMBER_TYPES and (search.is_empty() or str(item.get("Name", "")).containsn(search)))
	return {"ok": true, "data": {"Items": matches, "TotalRecordCount": total, "NextStartIndex": offset}}

func _random_library(values: Dictionary, offset: int, restore_order: bool) -> Dictionary:
	var catalog := values.duplicate()
	for field in ["Limit", "StartIndex", "Fields", "SortOrder"]: catalog.erase(field)
	catalog["EnableImages"] = "false"
	catalog["EnableUserData"] = "false"
	catalog["EnableTotalRecordCount"] = "false"
	var key := query(catalog)
	var snapshot: Dictionary = random_library_ids.get(key, {})
	if offset == 0 and not restore_order: snapshot = {}
	random_library_ids.erase(key)
	random_library_ids[key] = snapshot
	if not snapshot.has("ids"):
		_trim_random_cache()
		var response := await _request_bytes("/Items" + key, HTTPClient.METHOD_GET, {})
		if not response.ok: return response
		if not is_same(random_library_ids.get(key), snapshot):
			return {"ok": false, "error": "The library changed while loading."}
		var parsed: Dictionary = await Worker.run(get_tree(), _parse_catalog.bind(response.data))
		if not is_same(random_library_ids.get(key), snapshot):
			return {"ok": false, "error": "The library changed while loading."}
		if not parsed.ok: return parsed
		snapshot.merge(parsed)
		_trim_random_cache()
	return await _random_page(values, snapshot.ids, offset)

static func _parse_catalog(data: PackedByteArray) -> Dictionary:
	var parsed := _parse_json(data)
	if not parsed.ok: return parsed
	if not parsed.data is Dictionary or not parsed.data.get("Items") is Array:
		return {"ok": false, "error": "Could not load the random library order."}
	var ids := PackedStringArray()
	var bytes := 0
	for item in parsed.data.Items:
		if not item is Dictionary or not item.get("Id") is String or item.Id.is_empty(): continue
		ids.append(item.Id)
		bytes += 8 + 4 * item.Id.length()
	return {"ok": true, "ids": ids, "bytes": bytes}

func _trim_random_cache() -> void:
	var bytes := 0
	for snapshot in random_library_ids.values(): bytes += snapshot.get("bytes", 0)
	# Keep the current shuffle even if that library alone exceeds the budget.
	while random_library_ids.size() > 1 and (bytes > random_cache_limit or random_library_ids.size() > MAX_RANDOM_SNAPSHOTS):
		var oldest: String = random_library_ids.keys().front()
		bytes -= random_library_ids[oldest].get("bytes", 0)
		random_library_ids.erase(oldest)

func _random_page(values: Dictionary, ids: PackedStringArray, offset: int) -> Dictionary:
	var page_values := values.duplicate()
	for field in ["SortBy", "SortOrder", "StartIndex"]: page_values.erase(field)
	var items := []
	while offset < ids.size() and items.is_empty():
		var page_ids := ids.slice(offset, offset + int(values.Limit))
		page_values["Ids"] = ",".join(page_ids)
		var result := await request("/Items" + query(page_values))
		if not result.ok: return result
		offset += page_ids.size()
		items = _ordered_items(result.data.get("Items", []), Array(page_ids))
	return {"ok": true, "data": {"Items": items, "TotalRecordCount": ids.size(), "NextStartIndex": offset}}

func library_items_by_id(ids: Array) -> Dictionary:
	var values := {"UserId": user_id, "Ids": ",".join(ids), "Fields": "Overview,UserData", "Recursive": "true", "CollapseBoxSetItems": "false", "Limit": ids.size()}
	var result := await request("/Items" + query(values))
	if not result.ok: return result
	if not result.data is Dictionary or not result.data.get("Items") is Array:
		return {"ok": false, "error": "Could not reload library items."}
	return {"ok": true, "data": {"Items": _ordered_items(result.data.Items, ids, true)}}

func _ordered_items(items: Array, ids: Array, keep_missing: bool = false) -> Array:
	var by_id := {}
	for item in items: by_id[str(item.Id)] = item
	var ordered := []
	for id in ids:
		if keep_missing or by_id.has(id): ordered.append(by_id.get(id, {}))
	return ordered

func views() -> Dictionary:
	return await request("/UserViews" + query({"UserId": user_id, "IncludeHidden": "false"}))

func ancestors(id: String) -> Dictionary:
	return await request("/Items/%s/Ancestors" % id.uri_encode() + query({"UserId": user_id}))

func library_contains(library_id: String, item_id: String) -> bool:
	var result := await request("/Items" + query({
		"UserId": user_id, "ParentId": library_id, "Ids": item_id,
		"Recursive": "true", "Limit": 1, "EnableImages": "false", "EnableUserData": "false"
	}))
	if not result.ok: return false
	return result.data.get("Items", []).any(func(item: Dictionary): return item.get("Id") == item_id)

func resume_items() -> Dictionary:
	return await request("/Users/%s/Items/Resume" % user_id + query({"Limit": 12, "MediaTypes": "Video", "Fields": "Overview,UserData"}))

func details(id: String) -> Dictionary:
	return await request("/Users/%s/Items/%s" % [user_id, id.uri_encode()])

class ExtrasRequests:
	signal completed
	var results := {}

	func fetch(api: JellyfinClient, path: String, endpoint: String) -> void:
		results[endpoint] = await api.request(path + endpoint)
		completed.emit()

func extras(id: String) -> Dictionary:
	var requests := ExtrasRequests.new()
	var path := "/Users/%s/Items/%s/" % [user_id.uri_encode(), id.uri_encode()]
	var endpoints := ["SpecialFeatures", "LocalTrailers"]
	for endpoint in endpoints: requests.fetch(self, path, endpoint)
	while requests.results.size() < endpoints.size(): await requests.completed
	var items: Array = []
	var seen := {}
	var errors: Array[String] = []
	for endpoint in endpoints:
		var result: Dictionary = requests.results[endpoint]
		if not result.ok:
			errors.append(str(result.get("error", "Could not load extras.")))
			continue
		if not result.data is Array:
			errors.append("The server returned an unexpected extras response.")
			continue
		for extra in result.data:
			if not extra is Dictionary: continue
			var extra_id := str(extra.get("Id", ""))
			if extra_id.is_empty() or seen.has(extra_id): continue
			seen[extra_id] = true
			var selected: Dictionary = extra.duplicate(true)
			if endpoint == "LocalTrailers": selected["ExtraType"] = "Trailer"
			items.append(selected)
	return {"ok": errors.is_empty(), "data": {"Items": items}, "error": " ".join(errors)}

func movie_parts(item: Dictionary) -> Dictionary:
	var id := str(item.get("SelectedMediaSourceId", ""))
	var sources: Array = item.get("MediaSources", []) if item.get("MediaSources") else []
	if id.is_empty() and not sources.is_empty(): id = str(sources[0].get("Id", ""))
	if id.is_empty(): id = str(item.Id)
	var result := await request("/Videos/%s/AdditionalParts" % id.uri_encode() + query({"UserId": user_id}))
	if not result.ok: return result
	var parts: Array = [item.duplicate(true)]
	var seen := {str(item.Id): true, id: true}
	for part in result.data.get("Items", []):
		var part_id := str(part.get("Id", ""))
		if part_id.is_empty() or seen.has(part_id): continue
		seen[part_id] = true
		parts.append(part.duplicate(true))
	return {"ok": true, "data": {"Items": parts}}

func set_watched(id: String, watched: bool) -> Dictionary:
	return await request("/Users/%s/PlayedItems/%s" % [user_id.uri_encode(), id.uri_encode()], HTTPClient.METHOD_POST if watched else HTTPClient.METHOD_DELETE)

func seasons(series_id: String) -> Dictionary:
	return await request("/Shows/%s/Seasons" % series_id.uri_encode() + query({"UserId": user_id, "Fields": "Overview,UserData", "EnableUserData": "true"}))

func series_playback(series_id: String) -> Dictionary:
	var result := await request("/Shows/NextUp" + query(_next_up_parameters(series_id)))
	if not result.ok or not result.data.get("Items", []).is_empty(): return result
	return await request("/Shows/%s/Episodes" % series_id.uri_encode() + query({"UserId": user_id, "StartIndex": 0, "Limit": 1, "SortBy": "ParentIndexNumber,IndexNumber", "SortOrder": "Ascending", "Fields": "Overview,UserData,MediaSources", "EnableUserData": "true", "IsMissing": "false"}))

func _next_up_parameters(series_id: String) -> Dictionary:
	return {"UserId": user_id, "SeriesId": series_id, "Limit": 1, "Fields": "Overview,UserData,MediaSources", "EnableUserData": "true", "EnableResumable": "true", "EnableRewatching": "false"}

func next_up(series_id: String) -> Dictionary:
	var parameters := _next_up_parameters(series_id)
	var result := await request("/Shows/NextUp" + query(parameters))
	if not result.ok: return result
	var items: Array = result.data.get("Items", [])
	if items.is_empty(): return result
	var user: Dictionary = items[0].get("UserData", {}) if items[0].get("UserData") else {}
	if int(user.get("PlaybackPositionTicks", 0)) > 0: return result
	parameters["DisableFirstEpisode"] = "true"
	return await request("/Shows/NextUp" + query(parameters))

func episodes(series_id: String, season_id: String, offset: int = 0) -> Dictionary:
	return await request("/Shows/%s/Episodes" % series_id.uri_encode() + query({"UserId": user_id, "SeasonId": season_id, "StartIndex": offset, "Limit": 100, "Fields": "Overview,UserData,MediaSources", "EnableUserData": "true", "IsMissing": "false"}))

func next_episode(item: Dictionary) -> Dictionary:
	var series_id := str(item.get("SeriesId", ""))
	if series_id.is_empty():
		var detail := await details(str(item.Id))
		if not detail.ok: return detail
		series_id = str(detail.data.get("SeriesId", ""))
	if series_id.is_empty():
		return {"ok": false, "error": "This episode has no series information."}
	var result := await request("/Shows/%s/Episodes" % series_id.uri_encode() + query({"UserId": user_id, "StartItemId": item.Id, "Limit": 2, "Fields": "Overview,UserData", "EnableUserData": "true", "IsMissing": "false"}))
	if not result.ok: return result
	var items: Array = result.data.get("Items", [])
	if items.size() < 2 or str(items[0].get("Id", "")) != str(item.Id):
		return {"ok": true, "data": {}}
	var next: Dictionary = items[1].duplicate(true)
	next["Type"] = "Episode"
	next["SeriesId"] = series_id
	return {"ok": true, "data": next}

func image_url(item: Dictionary, backdrop: bool = false) -> String:
	var kind := "Backdrop/0" if backdrop else "Primary"
	var tags: Array = item.get("BackdropImageTags", []) if item.get("BackdropImageTags") else []
	var primary: Dictionary = item.get("ImageTags", {}) if item.get("ImageTags") else {}
	var tag: String = str(tags[0]) if backdrop and not tags.is_empty() else str(primary.get("Primary", ""))
	return server + "/Items/%s/Images/%s" % [str(item.Id).uri_encode(), kind] + query({"maxWidth": 1280 if backdrop else 360, "quality": 85, "tag": tag})

func profile_image_url() -> String:
	if token.is_empty(): return ""
	return user_image_url(user_id)

func user_image_url(id: String, tag: String = "") -> String:
	if server.is_empty() or id.is_empty(): return ""
	var values := {"maxWidth": 192, "maxHeight": 192, "format": "png"}
	if not tag.is_empty(): values["tag"] = tag
	return server + "/Users/%s/Images/Primary" % id.uri_encode() + query(values)

func set_favourite(id: String, favourite: bool) -> Dictionary:
	var path := "/UserFavoriteItems/" + id.uri_encode() + query({"userId": user_id})
	return await request(path, HTTPClient.METHOD_POST if favourite else HTTPClient.METHOD_DELETE)

func stream_url(path: String) -> String:
	if path.is_empty() or path.begins_with("//") or "://" in path or "\\" in path or ".." in path.split("?")[0]:
		return ""
	return server + "/" + path.trim_prefix("/")
