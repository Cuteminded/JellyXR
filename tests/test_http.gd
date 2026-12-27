extends SceneTree

var server := TCPServer.new()
var peer: StreamPeerTCP
var incoming := ""
var payload := "{}"
var image_payload := PackedByteArray()
var code := 200
var last_request := ""
var request_count := 0
var stall_stop := false
var queued_payloads: Array[String] = []
var failures := 0

func _initialize() -> void:
	if server.listen(18963, "127.0.0.1") != OK:
		push_error("Test port 18963 is unavailable.")
		quit(1)
		return
	call_deferred("run_checks")

func _process(_delta: float) -> bool:
	if server.is_connection_available():
		peer = server.take_connection()
		incoming = ""
	if peer == null: return false
	peer.poll()
	if peer.get_available_bytes() > 0:
		incoming += peer.get_utf8_string(peer.get_available_bytes())
	var end := incoming.find("\r\n\r\n")
	if end < 0: return false
	var content_length := 0
	for line in incoming.substr(0, end).split("\r\n"):
		if line.to_lower().begins_with("content-length:"):
			content_length = int(line.split(":")[1].strip_edges())
	if incoming.substr(end + 4).to_utf8_buffer().size() < content_length: return false
	last_request = incoming
	request_count += 1
	if stall_stop and incoming.begins_with("POST /jellyfin/Sessions/Playing/Stopped "):
		incoming = ""
		return false
	if not queued_payloads.is_empty(): payload = queued_payloads.pop_front()
	var body := payload.to_utf8_buffer() if image_payload.is_empty() else image_payload
	var content_type := "application/json" if image_payload.is_empty() else "image/png"
	var response := "HTTP/1.1 %d Test\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [code, content_type, body.size()]
	peer.put_data(response.to_utf8_buffer() + body)
	peer.disconnect_from_host()
	peer = null
	return false

func run_checks() -> void:
	var api := JellyfinClient.new()
	root.add_child(api)
	api.configure("http://127.0.0.1:18963/jellyfin")
	api.device_id = "test-device"
	await check_public_login(api)
	payload = JSON.stringify({"AccessToken": "fixture-token", "User": {"Id": "fixture-user"}})
	var result := await api.login("a\"b", "test-only-password")
	check(result.ok and api.user_id == "fixture-user", "Login consumes the user and token")
	check(last_request.begins_with("POST /jellyfin/Users/AuthenticateByName "), "Login preserves the server base path")
	var body: Dictionary = JSON.parse_string(last_request.split("\r\n\r\n", true, 1)[1])
	check(body.Username == 'a"b' and body.Pw == "test-only-password", "Credentials are JSON encoded")
	var artwork := api.artwork_loader()
	var avatar := TextureRect.new()
	root.add_child(avatar)
	var photo := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	photo.fill(Color.CORNFLOWER_BLUE)
	image_payload = photo.save_png_to_buffer()
	artwork.fetch_profile(avatar)
	await wait_for_artwork(artwork)
	check(last_request.begins_with("GET /jellyfin/Users/fixture-user/Images/Primary?"), "The profile photo request targets the signed-in user")
	check('Token="fixture-token"' in last_request, "The profile photo request is authenticated")
	check(avatar.texture != null and avatar.texture.get_width() == 8, "The profile photo loads as a texture")
	await check_shared_artwork(artwork, avatar.texture)
	await check_abandoned_decode(artwork)
	await check_recycled_artwork(artwork)
	await check_artwork_cache(api)
	image_payload.clear()
	avatar.queue_free()
	payload = '{"Items":[],"TotalRecordCount":0}'
	queued_payloads = [payload, '{"Items":[{"Id":"first","SeasonId":"season-one","UserData":{"Played":true}}]}']
	result = await api.series_playback("finished show")
	check(result.ok and result.data.Items[0].Id == "first", "Completed series fall back to their first episode")
	check(last_request.begins_with("GET /jellyfin/Shows/finished%20show/Episodes?") and "Limit=1" in last_request and "SortBy=ParentIndexNumber%2CIndexNumber" in last_request and "SortOrder=Ascending" in last_request and "IsMissing=false" in last_request, "Fallback loads the first available episode in season and episode order")
	payload = '{"Items":[],"TotalRecordCount":0}'
	await api.next_up("finished show")
	check(last_request.begins_with("GET /jellyfin/Shows/NextUp?"), "The Next Up section does not fall back to watched episodes")
	code = 500
	result = await api.series_playback("offline show")
	check(not result.ok and last_request.begins_with("GET /jellyfin/Shows/NextUp?"), "Failed Next Up requests do not restart a series")
	code = 200
	await api.library("hello & world", 24)
	check("SearchTerm=hello%20%26%20world" in last_request, "Search escaping survives HTTP")
	check('Token="fixture-token"' in last_request, "Authenticated calls send the token header")
	check("StartIndex=24" in last_request, "Library pagination is sent")
	check("Limit=25" in last_request, "Library pages request 25 titles")
	check("IncludeItemTypes=Movie%2CSeries%2CVideo%2CMusicVideo%2CPhoto" in last_request, "Browsing and search include photos")
	await api.library("space", 48, "movies-id")
	check("ParentId=movies-id" in last_request and "StartIndex=48" in last_request and "SearchTerm=space" in last_request, "Search and pagination stay inside the selected library")
	await api.folder_items("", 25, "nested folder")
	check("Recursive=false" in last_request and "ParentId=nested%20folder" in last_request and "StartIndex=25" in last_request, "Folder browsing requests direct children at the selected offset")
	check("IncludeItemTypes=Folder%2CPhotoAlbum%2CVideo%2CMusicVideo%2CPhoto" in last_request, "Folder browsing includes folders, albums, videos and photos")
	await api.folder_items("holiday", 0, "nested folder")
	check("Recursive=true" in last_request and "SearchTerm=holiday" in last_request and "ParentId=nested%20folder" in last_request, "Folder search includes descendants of the current folder")
	await api.collection_items("space & time", 25, "collection library", false)
	check("ParentId=collection%20library" in last_request and "Recursive=true" in last_request and "IncludeItemTypes=BoxSet&" in last_request and "StartIndex=25" in last_request and "SearchTerm=space%20%26%20time" in last_request, "The collection library paginates and searches box sets")
	await api.collection_items("sequel", 50, "box set", true)
	check("ParentId=box%20set" in last_request and "Recursive=false" in last_request and "StartIndex=50" in last_request, "Collection members are queried as direct children")
	check("IncludeItemTypes=" not in last_request and "SearchTerm=" not in last_request, "Filtering after fetching direct members avoids incomplete pages on older servers")
	check("CollapseBoxSetItems=false" in last_request and "SortBy=" not in last_request, "Collection members are listed in server order without collapsing titles into other collections")
	await api.views()
	check(last_request.begins_with("GET /jellyfin/UserViews?") and "UserId=fixture-user" in last_request, "Sidebar loads the signed-in user's libraries")
	await api.seasons("show id")
	check(last_request.begins_with("GET /jellyfin/Shows/show%20id/Seasons?"), "Seasons load from the selected series with an escaped ID")
	payload = '{"Items":[{"Id":"part-two","Type":"Movie"}]}'
	result = await api.movie_parts({"Id": "movie id", "Type": "Movie"})
	check(result.ok and result.data.Items.size() == 2 and result.data.Items[1].Id == "part-two", "Multipart responses include the main movie followed by additional parts")
	check(last_request.begins_with("GET /jellyfin/Videos/movie%20id/AdditionalParts?") and "UserId=fixture-user" in last_request, "Multipart requests preserve the server base path and escape the movie ID")
	payload = '{"Items":[{"Id":"next","UserData":{"PlaybackPositionTicks":100}}]}'
	result = await api.next_up("show & id")
	check(result.ok and last_request.begins_with("GET /jellyfin/Shows/NextUp?") and "SeriesId=show%20%26%20id" in last_request and "UserId=fixture-user" in last_request, "Next Up is scoped to the selected series and signed-in user")
	check("DisableFirstEpisode" not in last_request and "EnableResumable=true" in last_request, "A partially watched first episode remains resumable")
	payload = '{"Items":[{"Id":"next","UserData":{"PlaybackPositionTicks":0}}]}'
	result = await api.series_playback("new show")
	check(result.ok and result.data.Items[0].Id == "next" and "SeriesId=new%20show" in last_request and "DisableFirstEpisode" not in last_request, "Series playback allows the first episode for a new show")
	await api.next_up("show id")
	check("DisableFirstEpisode=true" in last_request and "EnableRewatching=false" in last_request, "Unstarted episodes require prior series watch history")
	payload = '{"Items":[],"TotalRecordCount":0}'
	await api.episodes("show id", "season & id", 100)
	check("SeasonId=season%20%26%20id" in last_request and "StartIndex=100" in last_request, "Episode pagination stays inside the selected season")
	check("Fields=Overview%2CUserData%2CMediaSources" in last_request and "IsMissing=false" in last_request, "Episode cards request versions and summaries and exclude missing episodes")
	payload = '{"Played":true,"PlaybackPositionTicks":0}'
	code = 200
	result = await api.set_watched("movie id", true)
	check(result.ok and result.data.Played and last_request.begins_with("POST /jellyfin/Users/fixture-user/PlayedItems/movie%20id "), "Mark watched sends an authenticated POST for the selected item")
	payload = '{"Played":false,"PlaybackPositionTicks":0}'
	result = await api.set_watched("episode id", false)
	check(result.ok and not result.data.Played and last_request.begins_with("DELETE /jellyfin/Users/fixture-user/PlayedItems/episode%20id "), "Mark unwatched sends DELETE and returns updated user data")
	code = 401
	payload = ""
	result = await api.request("/Users/Me")
	check(not result.ok and result.status == 401, "Unauthorised responses are actionable")
	code = 204
	result = await api.request("/Sessions/Playing/Stopped", HTTPClient.METHOD_POST)
	check(result.ok, "Empty success responses are accepted")
	code = 200
	payload = "<html>Wrong proxy route</html>"
	result = await api.request("/Users/Me")
	check(not result.ok, "Non-JSON proxy responses are rejected")
	await check_playback_reports(api)
	await check_cleanup_timeout(api)
	server.stop()
	print("HTTP integration checks: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures else 0)

func check_public_login(api: JellyfinClient) -> void:
	payload = '{"ServerName":"Home cinema","ProductName":"Jellyfin Server"}'
	var result := await api.public_server_info()
	check(result.ok and result.data.ServerName == "Home cinema", "Server verification returns the public Jellyfin name")
	check(last_request.begins_with("GET /jellyfin/System/Info/Public ") and "Token=" not in last_request, "Server verification uses the public endpoint under the base path")
	for invalid in ['{}', '[]', '{"ServerName":null}', '{"ServerName":"NAS","ProductName":"Other"}']:
		payload = invalid
		result = await api.public_server_info()
		check(not result.ok and not result.error.is_empty(), "Invalid server information keeps credentials off the wrong route")
	payload = '{"AccessToken":"incomplete"}'
	result = await api.login("viewer", "")
	check(not result.ok and api.token.is_empty() and api.user_id.is_empty(), "An incomplete sign-in cannot leak a token into public requests")
	payload = '[null,{},{"Name":27},{"Name":"  "},{"Name":"Guest"},{"Name":"Viewer","Id":"user id","PrimaryImageTag":"image & tag"}]'
	result = await api.public_users()
	check(last_request.begins_with("GET /jellyfin/Users/Public ") and "Token=" not in last_request, "The sign-in grid only requests public users")
	check(result.ok and result.data.size() == 2 and result.data[0].Name == "Guest", "Only named accounts are listed, including accounts without images")
	if result.ok and result.data.size() == 2: await check_public_avatar(api, result.data)
	payload = '[]'
	result = await api.public_users()
	check(result.ok and result.data.is_empty(), "A server can hide all accounts")
	payload = '{}'
	result = await api.public_users()
	check(not result.ok, "Invalid public user data is distinct from an empty list")
	code = 503
	result = await api.public_users()
	check(not result.ok and result.status == 503, "Public user failures preserve the HTTP status")
	code = 200

func check_public_avatar(api: JellyfinClient, users: Array) -> void:
	var artwork := ArtworkLoader.new()
	artwork.api = api
	root.add_child(artwork)
	var avatar := TextureRect.new()
	artwork.fetch_public_user(avatar, users[0])
	check(artwork.active == 0 and avatar.texture == null, "Accounts without images make no artwork request")
	image_payload = Image.create_empty(8, 8, false, Image.FORMAT_RGBA8).save_png_to_buffer()
	artwork.fetch_public_user(avatar, users[1])
	await wait_for_artwork(artwork)
	check(last_request.begins_with("GET /jellyfin/Users/user%20id/Images/Primary?") and "tag=image%20%26%20tag" in last_request, "Public avatars escape the user ID and cache tag")
	check(avatar.texture != null and "Token=" not in last_request, "Public avatars load before sign-in")
	image_payload.clear()
	avatar.free()
	artwork.queue_free()

func wait_for_artwork(artwork: ArtworkLoader) -> void:
	var deadline := Time.get_ticks_msec() + 2000
	while artwork.active > 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	check(artwork.active == 0, "Artwork requests finish within the timeout")

func check_shared_artwork(artwork: ArtworkLoader, avatar: Texture2D) -> void:
	var item := {"Id": "shared", "ImageTags": {"Primary": "first"}}
	var first := TextureRect.new()
	var second := TextureRect.new()
	var late := TextureRect.new()
	var recycled := TextureRect.new()
	var before := request_count
	image_payload = Image.create_empty(12, 16, false, Image.FORMAT_RGB8).save_webp_to_buffer()
	artwork.fetch(first, item)
	artwork.fetch(second, item)
	artwork.fetch(recycled, item)
	check(artwork.active == 1 and artwork.queue.is_empty(), "Matching URLs use one download slot")
	var request: HTTPRequest = artwork.get_child(-1)
	await request.request_completed
	check(artwork.active == 1 and first.texture == null, "Artwork stays pending during decoding")
	artwork.fetch_profile(recycled)
	artwork.clear(second)
	artwork.fetch(late, item)
	await wait_for_artwork(artwork)
	check(first.texture != null and first.texture.get_size() == Vector2(12, 16), "WebP artwork decodes to its original size")
	check(late.texture == first.texture and second.texture == null, "Late subscribers share the texture and cleared targets stay empty")
	check(recycled.texture == avatar, "A poster finishing decoding cannot overwrite a cached replacement")
	artwork.fetch(second, item)
	check(second.texture == first.texture and request_count == before + 1 and artwork.active == 0, "The shared texture is cached after one GET")
	artwork.clear(first)
	artwork.clear(second)
	item.ImageTags.Primary = "updated"
	code = 503
	artwork.fetch(first, item)
	artwork.fetch(second, item)
	await wait_for_artwork(artwork)
	check(first.texture == null and second.texture == null, "Failed shared requests leave all targets empty")
	code = 200
	artwork.fetch(first, item)
	artwork.fetch(second, item)
	await wait_for_artwork(artwork)
	check(first.texture != null and first.texture == second.texture and request_count == before + 3, "A failed URL can be retried once for both targets")
	for target in [first, second, late, recycled]: target.free()

func check_artwork_cache(api: JellyfinClient) -> void:
	var artwork := api.artwork_loader()
	artwork.reset()
	var small := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	artwork.cache_limit = 2 * small.get_data_size()
	var first := artwork._cache_texture("first", small)
	artwork._cache_texture("second", small)
	var target := TextureRect.new()
	root.add_child(target)
	api.artwork_loader()._fetch_url(target, "first")
	artwork._cache_texture("third", small)
	check(target.texture == first and artwork.cache.has("first") and not artwork.cache.has("second"), "A cache hit protects the most recently viewed image")
	var large := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	check(artwork._cache_texture("large", large) != null and not artwork.cache.has("large"), "Oversized images display without displacing the cache")
	artwork.clear(target)
	image_payload = small.save_png_to_buffer()
	artwork.fetch_profile(target)
	var request: HTTPRequest = artwork.get_child(-1)
	await request.request_completed
	api.token = "other-token"
	await process_frame
	await process_frame
	check(target.texture == null and artwork.active == 0 and artwork.cache.is_empty(), "A session change discards in-flight decodes and cached images")
	api.token = "fixture-token"
	artwork.cache_limit = artwork.CACHE_BYTES
	target.queue_free()

func check_abandoned_decode(artwork: ArtworkLoader) -> void:
	var item := {"Id": "abandoned", "ImageTags": {"Primary": "old"}}
	var target := TextureRect.new()
	artwork.fetch(target, item)
	var request: HTTPRequest = artwork.get_child(-1)
	await request.request_completed
	target.free()
	await wait_for_artwork(artwork)
	check(not artwork.cache.has(artwork.api.image_url(item)), "A decode with no surviving targets skips texture creation")

func check_recycled_artwork(artwork: ArtworkLoader) -> void:
	var card := MediaCard.new()
	card.artwork = artwork
	card.item = {"Id": "old", "Name": "Old series", "Type": "Series", "ImageTags": {"Primary": "old"}, "UserData": {"Played": true, "PlayedPercentage": 35}}
	root.add_child(card)
	check(artwork.active == 1 and card.watched_badge.visible and card.progress.visible, "The first poster is loading for a watched series")
	card.set_item({"Id": "folder", "Type": "Folder", "Name": "Trips"})
	await wait_for_artwork(artwork)
	check(artwork.active == 0 and "/Items/old/Images/Primary" in last_request, "The original poster response arrived after recycling")
	check(card.poster.texture == null and card.folder_icon.visible, "A late response cannot overwrite a folder icon")
	check(not card.watched_badge.visible and not card.progress.visible and not card.subtitle.visible, "Recycling clears watched and resume indicators")
	card.set_item({"Id": "photo", "Type": "Photo", "Name": "View"})
	check(card.accessibility_name == "View" and not card.folder_icon.visible, "A photo clears the previous folder state")
	check(card.poster.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED, "Recycled photos keep the full image")
	card.free()

func check_playback_reports(api: JellyfinClient) -> void:
	var session := PlaybackSession.new()
	session.api = api
	session.item = {"Id": "fixture-item"}
	session.source = JSON.parse_string('{"Id":"fixture-source","DefaultAudioStreamIndex":1,"MediaStreams":[{"Type":"Audio","Index":1}]}')
	session.session_id = "fixture-session"
	root.add_child(session)
	code = 204
	payload = ""
	for event in ["Playing", "Progress", "Stopped"]:
		await session.report(event)
		var body := last_request.split("\r\n\r\n", true, 1)[1]
		check('"AudioStreamIndex":1,' in body, "%s sends the parsed server audio index as a JSON integer, not 1.0" % event)
	session.source["DefaultAudioStreamIndex"] = null
	session.source["MediaStreams"] = []
	await session.report("Playing")
	check('"AudioStreamIndex"' not in last_request, "Sources without audio tracks omit the optional index")
	session.audio_index = 3
	await session.report("Progress")
	check('"AudioStreamIndex":3,' in last_request, "Explicit audio selection is reported as an integer")
	var errors: Array[String] = []
	session.reporting_failed.connect(func(message: String): errors.append(message))
	code = 400
	await session.report("Progress")
	check(errors.size() == 1 and "HTTP 400" in errors[0], "Rejected playback reports are exposed instead of silently ignored")
	session.queue_free()

func check_cleanup_timeout(api: JellyfinClient) -> void:
	var session := PlaybackSession.new()
	root.add_child(session)
	session.api = api
	session.item = {"Id": "slow"}
	session.source = {"Id": "source"}
	session.session_id = "old-encoding"
	session.method = "Transcode"
	var timeouts := []
	var capture := func(child: Node):
		if child is HTTPRequest: timeouts.append(child.timeout)
	api.child_entered_tree.connect(capture)
	code = 204
	payload = ""
	await session.report("Playing")
	stall_stop = true
	var started := Time.get_ticks_msec()
	await session.finish_reporting()
	var elapsed := Time.get_ticks_msec() - started
	stall_stop = false
	api.child_entered_tree.disconnect(capture)
	check(timeouts == [20.0, 3.0, 3.0], "Only stopped reports and encoding cleanup use the shorter timeout")
	check(elapsed >= 2500 and elapsed < 6000, "A stalled stop report times out before encoding cleanup")
	check(last_request.begins_with("DELETE /jellyfin/Videos/ActiveEncodings?") and "PlaySessionId=old-encoding" in last_request, "A timed-out report still releases its own encoding")
	print("Stalled report and encoding cleanup completed in %d ms" % elapsed)
	session.queue_free()

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
