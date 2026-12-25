extends SceneTree

class FixtureApi extends JellyfinClient:
	func extras(_id: String) -> Dictionary:
		return {"ok": true, "data": {"Items": []}}

class PausedArtwork extends ArtworkLoader:
	func _drain() -> void:
		pass

class FixtureArtwork extends ArtworkLoader:
	var fetched: Array = []
	func fetch(target: TextureRect, item: Dictionary, _backdrop: bool = false) -> void:
		if not item.get("ImageTags", {}).has("Primary"): return
		fetched.append(item)
		var texture := GradientTexture2D.new()
		var gradient := Gradient.new()
		gradient.colors = PackedColorArray([Color("574c78"), Color("25334a")])
		texture.gradient = gradient
		target.texture = texture

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func settle() -> void:
	for frame in range(8): await process_frame

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	root.size = Vector2i(1536, 960)
	var shell := UiShell.new()
	root.add_child(shell)
	shell.set_signed_in(true)
	shell.select("movies", "Movies")
	var artwork := FixtureArtwork.new()
	root.add_child(artwork)
	var people: Array = []
	for index in range(12):
		people.append({"Id": str(index), "Name": "Cast member %d" % index, "Role": "Character %d" % index, "PrimaryImageTag": "portrait-tag" if index == 0 else ""})
	people[1].Name = "A performer with a very long full name"
	people[1].Role = "A character with a long name that must remain fully readable"
	people.append({"Id": "unnamed"})
	var view := DetailsView.new()
	view.api = FixtureApi.new()
	view.add_child(view.api)
	view.artwork = artwork
	view.item = {"Id": "movie", "Type": "Movie", "Name": "Movie details", "People": people}
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.page.add_child(view)
	await settle()
	var cast := view.cast_carousel
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 400
	view.body.add_child(spacer)
	await settle()
	check(cast.people.size() == 12, "Only named people count towards the scroll range.")
	check(cast.cards.get_child_count() == ceili(cast.scroll.size.x / CastCarousel.STRIDE), "Only visible people have cards.")
	check(artwork.fetched.size() == 1 and artwork.fetched[0].ImageTags.Primary == "portrait-tag", "Jellyfin person image tags must load portraits by person ID.")
	check(cast.cards.get_child(0).frame.get_child(1).texture != null, "Available portraits must appear in their cards.")
	var chosen: Array = []
	view.person_requested.connect(func(person: Dictionary): chosen.append(person))
	check(cast.previous_button.disabled and not cast.next_button.disabled, "Only forward navigation should be available at the start.")
	check(not cast.scroll.get_h_scroll_bar().visible, "The cast scrollbar must stay hidden.")
	var outer_position := view.scroll.scroll_vertical
	var row_height := cast.scroll.size.y
	cast.next_button.pressed.emit()
	await settle()
	check(cast.scroll.scroll_horizontal > 0 and not cast.previous_button.disabled, "Next must scroll the row horizontally.")
	check(view.scroll.scroll_vertical == outer_position, "Carousel navigation must preserve the main page's scroll position.")
	check(cast.scroll.size.y == row_height, "Recycling the tallest caption must not shift the rest of the page.")
	cast.scroll.scroll_horizontal = 0
	view.scroll.ensure_control_visible(cast)
	await settle()
	for direction in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
		var position := view.scroll.scroll_vertical
		var wheel := InputEventMouseButton.new()
		wheel.button_index = direction
		wheel.pressed = true
		wheel.position = cast.scroll.get_global_rect().position + Vector2(90, 90)
		wheel.global_position = wheel.position
		root.push_input(wheel, true)
		await settle()
		check(cast.scroll.scroll_horizontal == 0, "Vertical wheel input over a portrait must not move the cast row.")
		check(view.scroll.scroll_vertical > position if direction == MOUSE_BUTTON_WHEEL_DOWN else view.scroll.scroll_vertical < position, "Vertical wheel input over the cast must scroll the main page in the requested direction.")
	for direction in [MOUSE_BUTTON_WHEEL_RIGHT, MOUSE_BUTTON_WHEEL_LEFT]:
		var horizontal_position := cast.scroll.scroll_horizontal
		var vertical_position := view.scroll.scroll_vertical
		var wheel := InputEventMouseButton.new()
		wheel.button_index = direction
		wheel.pressed = true
		wheel.factor = 0.2
		wheel.position = cast.scroll.get_global_rect().position + Vector2(90, 90)
		wheel.global_position = wheel.position
		root.push_input(wheel, true)
		await settle()
		check(cast.scroll.scroll_horizontal > horizontal_position if direction == MOUSE_BUTTON_WHEEL_RIGHT else cast.scroll.scroll_horizontal < horizontal_position, "Horizontal wheel input must move the cast row in the requested direction.")
		check(view.scroll.scroll_vertical == vertical_position, "Horizontal input must not move the details page vertically.")
	cast.scroll.scroll_horizontal = 0
	await settle()
	check(cast.cards.get_child(1).get_combined_minimum_size().y <= cast.scroll.size.y, "Long names and roles must not be clipped vertically.")
	view.scroll.ensure_control_visible(cast)
	await settle()
	var person_button: Button = cast.cards.get_child(0).button
	var point := person_button.get_global_rect().position + Vector2(90, 90)
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = point
		click.global_position = point
		root.push_input(click, true)
	check(chosen == [people[0]], "Clicking a cast card opens the credited person by ID.")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://dist/cast-preview.png")
	cast.scroll.scroll_horizontal = 100000
	await settle()
	check(cast.next_button.disabled and not cast.previous_button.disabled, "Next must be disabled at the end.")
	check(cast.cards.get_child(-1).person == people[11], "The last named person is reachable.")
	for width in [1280, 960]:
		root.size.x = width
		await settle()
		check(cast.size.x <= view.scroll.size.x, "The carousel must fit narrower panels.")
		check(cast.cards.get_child(0).size.x == 180, "Portrait cards must retain their width while scrolling.")
	shell.queue_free()
	await settle()
	await check_large_cast()
	print("Cast checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)

func check_large_cast() -> void:
	var artwork := PausedArtwork.new()
	artwork.api = FixtureApi.new()
	artwork.add_child(artwork.api)
	root.add_child(artwork)
	var page := ScrollContainer.new()
	page.size = Vector2(4 * CastCarousel.STRIDE - CastCarousel.CARD_SPACING, 480)
	page.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	root.add_child(page)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 600
	body.add_child(spacer)
	var cast := CastCarousel.new()
	cast.artwork = artwork
	cast.page_scroll = page
	for index in range(100):
		cast.people.append({"Id": str(index), "Name": "Person %d" % index, "Role": "Actor", "PrimaryImageTag": "tag"})
	body.add_child(cast)
	await settle()
	check(cast.cards.get_child_count() == 0 and artwork.queue.is_empty(), "An offscreen row creates no cards or portrait requests.")
	page.scroll_vertical = 600
	await settle()
	check(cast.cards.get_child_count() == 4 and artwork.queue.size() == 8, "Four visible cards preload just four more portraits.")
	var initial_cards := cast.cards.get_children()
	var portrait: TextureRect = initial_cards[0].frame.get_child(1)
	portrait.texture = GradientTexture2D.new()
	var old_texture: WeakRef = weakref(portrait.texture)
	var first_url := artwork.queue[0]
	var buffered_url := artwork.queue[4]
	cast.scroll.scroll_horizontal = int(4 * CastCarousel.STRIDE)
	await settle()
	check(cast.cards.get_child_count() == 4 and artwork.queue.size() == 8, "The portrait queue stays bounded after a page change.")
	check(first_url not in artwork.queue and buffered_url in artwork.queue, "Scrolling drops obsolete requests and keeps preloaded portraits.")
	check(old_texture.get_ref() == null, "Discarded portraits release their textures.")
	for card in cast.cards.get_children():
		check(card in initial_cards, "A page change reuses the visible cards.")
	var chosen := []
	cast.person_selected.connect(func(person: Dictionary): chosen.append(person))
	var first := cast.cards.get_child(0)
	first.button.pressed.emit()
	check(chosen == [cast.people[4]] and first.button.accessibility_name == "Open Person 4", "A recycled card opens and describes its current person.")
	cast.scroll.scroll_horizontal += 90
	await settle()
	check(cast.cards.get_child_count() == 5 and cast.cards.get_child(0) == first, "Partial cards at both edges remain visible.")
	cast.scroll.scroll_horizontal = int(5 * CastCarousel.STRIDE)
	await settle()
	cast.scroll.scroll_horizontal += CastCarousel.CARD_SPACING + 1
	await settle()
	check(cast.cards.get_child(-1) == first and first.person == cast.people[9], "Slow scrolling reuses the card that just left the row.")
	for offset in [20, 72, 46, 96]:
		cast.scroll.scroll_horizontal = int(offset * CastCarousel.STRIDE)
		await settle()
		check(cast.cards.get_child(0).person == cast.people[offset] and artwork.queue.size() == 8, "Large jumps keep the right people and a bounded queue.")
	check(cast.cards.get_child(-1).person == cast.people.back(), "The last person appears at the end of the row.")
	page.scroll_vertical = 0
	await settle()
	check(cast.cards.get_child_count() == 0 and artwork.queue.is_empty(), "Leaving the row releases its cards and queued portraits.")
