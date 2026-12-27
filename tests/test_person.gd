extends SceneTree

const PersonView = preload("res://scripts/ui/person_view.gd")
const Profile = preload("res://scripts/ui/person_profile.gd")

class FixtureApi extends JellyfinClient:
	signal release_profile
	var requests: Array[String] = []
	var fail_profile := false
	var titles := []
	var overview := "A biography from Jellyfin."

	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, _body: Dictionary = {}) -> Dictionary:
		requests.append(path)
		if path.begins_with("/Items?"): return {"ok": true, "data": {"Items": titles, "TotalRecordCount": titles.size()}}
		if fail_profile: return {"ok": false, "error": "Offline"}
		await release_profile
		return {"ok": true, "data": {
			"Id": "actor", "Name": "Example performer", "Type": "Person",
			"Overview": overview,
			"PremiereDate": "2004-02-19T00:00:00.0000000Z", "ProductionLocations": ["Marbella", "Spain"],
		}}

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func settle() -> void:
	for frame in range(8): await process_frame

func run_checks() -> void:
	var dates := {"PremiereDate": "2004-02-19T00:00:00Z"}
	check(Profile.life_dates(dates, "2026-02-18").Born == "19 February 2004 (age 21)", "Age before the birthday.")
	check(Profile.life_dates(dates, "2026-02-19").Born == "19 February 2004 (age 22)", "Age on the birthday.")
	dates.EndDate = "2024-01-01"
	check(Profile.life_dates(dates, "2026-02-19").Died == "1 January 2024 (age 19)", "Age stops at the date of death.")
	check(Profile.life_dates({"PremiereDate": null, "EndDate": null}, "2026-02-19").is_empty(), "Missing dates stay hidden.")
	root.size = ViewingWorld.MENU_SIZE
	var shell := UiShell.new()
	root.add_child(shell)
	shell.set_signed_in(true)
	shell.select("tv", "Shows")
	var api := FixtureApi.new()
	api.user_id = "viewer"
	root.add_child(api)
	var view := PersonView.new()
	view.api = api
	view.person = {"Id": "actor", "Name": "Example performer", "Role": "Detective"}
	view.excluded_title_id = "show"
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.page.add_child(view)
	await settle()
	check(view.grid.ids.is_empty() and "/Users/viewer/Items/actor" in api.requests, "The profile loads independently of the credits.")
	var message: Label = view.get_child(-1)
	check(view.content.get_child_count() == 2 and not view.grid.visible and not message.visible, "Empty credits show only the profile.")
	view.refresh("Another")
	await settle()
	check(message.visible and message.text == "No matching titles.", "An empty search still gives feedback.")
	check("ExcludeItemIds=show" in api.requests.back() and "SearchTerm=Another" in api.requests.back(), "Search keeps the original title excluded.")
	var initial_height := view.profile.size.y
	api.overview = "A biography from Jellyfin. ".repeat(24)
	api.release_profile.emit()
	await settle()
	check(view.profile.biography.text.begins_with("A biography") and view.profile.facts.get_child(-1).get_child(1).text == "Marbella, Spain", "The biography and birthplace appear even without other titles.")
	await check_biography(view.profile, initial_height)
	api.titles = [{"Id": "movie", "Name": "Another movie", "Type": "Movie"}]
	view.refresh()
	await settle()
	check(view.grid.visible and view.content.get_child(1).text == "Credits" and not message.visible, "Other titles appear under Credits.")
	check(api.requests.count("/Users/viewer/Items/actor") == 1 and view.content.get_child(0) == view.profile, "Searching preserves the loaded profile.")
	await check_retry(api)
	print("Person checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_biography(profile: Profile, initial_height: float) -> void:
	check(profile.read_more.visible and profile.size.y == initial_height, "The preview keeps the profile height stable when a long biography loads.")
	profile.read_more.pressed.emit()
	await settle()
	check(profile.biography.get_visible_line_count() == profile.biography.get_line_count(), "Read more reveals the full biography.")
	profile.read_more.pressed.emit()
	await settle()
	check(profile.size.y == initial_height, "Show less restores the original profile height.")

func check_retry(api: FixtureApi) -> void:
	api.overview = "A biography from Jellyfin."
	api.fail_profile = true
	var view := PersonView.new()
	view.api = api
	view.person = {"Id": "actor", "Name": "Example performer"}
	root.add_child(view)
	await settle()
	var retry := view.profile.summary.get_child(-1)
	check(retry.text == "Retry" and view.grid != null, "A failed profile request leaves credits available.")
	api.fail_profile = false
	retry.pressed.emit()
	api.release_profile.emit()
	await settle()
	check(view.profile.biography.text == api.overview and not view.profile.read_more.visible, "Retry shows the short biography without a Read more button.")
