extends SceneTree

class FixtureSettings extends JellyXRSettings:
	const TEST_PATH := "user://app-reset-test.cfg"
	var fail_save := false

	func load_settings(_path: String = PATH) -> void:
		server = "https://fixture.invalid"
		device_id = "fixture-device"
		menu_sounds = false
		desktop_preview = false
		ui_theme = "twilight"
		environment = "Theatre"
		width = 5.0
		subtitle_size = 70
		playback_mode = "transcoded"
		library_sort_by = "Random"
		set_library_preferences("movies", {"hidden": true})
		controller_bindings.assign("right_hand/grip_click", "recenter")
		controller_profiles[ControllerBindings.STEAM_FRAME_PROFILE].assign("left_hand/bumper_click", "pause")

	func save(_path: String = PATH) -> Error:
		return ERR_CANT_CREATE if fail_save else super.save(TEST_PATH)

var failures := 0

func _initialize() -> void:
	run_checks.call_deferred()

func check(condition: bool, message: String) -> void:
	if condition: return
	failures += 1
	push_error(message)

func click_with_laser(pointer: PointerInput, button: Button) -> void:
	var point := button.get_global_rect().get_center()
	for value in [0.0, 1.0, 0.0]:
		pointer.sample_trigger(value)
		pointer.aim(point, true)
	pointer.cancel()
	for frame in range(3): await process_frame

func run_checks() -> void:
	root.size = ViewingWorld.MENU_SIZE
	var fixture := FixtureSettings.new()
	var app: Node = load("res://scenes/main.tscn").instantiate()
	app.settings = fixture
	Widgets.style = Widgets.style.duplicate()
	root.add_child(app)
	check(Widgets.style.resource_path == Widgets.preset_path(fixture.ui_theme), "Startup loads the saved theme before building the menu.")
	check(Widgets.style.accent == Color("ffc3ed") and is_equal_approx(Widgets.style.player_opacity, 0.77), "Twilight uses the preview accent and playbar opacity.")
	# VR sends pointer events directly to the menu viewport.
	app.viewport.reparent(app.world)
	app.api.token = "fixture"
	app.shell.set_signed_in(true)
	app.shell.set_libraries([{"Id": "movies", "Name": "Movies", "CollectionType": "movies"}], fixture)
	app.navigation.show_settings(SettingsView.GENERAL_SECTION)
	var view := app.page.get_child(0) as SettingsView
	var controls := view.app_controls
	for frame in range(4): await process_frame
	var reset_card := controls.reset_button.get_parent() as VBoxContainer
	check(controls.get_child_count() == 2 and reset_card.get_parent() == controls.get_child(1), "Reset has its own card below the switches")
	check(controls.reset_button.size.x == reset_card.size.x and reset_card.size.x > 0, "Reset fills the card width")
	check(controls.confirmation.get_parent() == reset_card, "The confirmation replaces the button in the same card")
	var pointer := PointerInput.new()
	pointer.viewport = app.viewport
	var popup := controls.theme_popup
	var sounds := controls.find_children("*", "CheckButton", true, false)[0] as CheckButton
	check(controls.theme_button.size == sounds.size and controls.theme_button.position.y < sounds.position.y, "Themes matches the switch rows and appears above Menu sounds.")
	check(controls.theme_value.text == "Twilight" and not controls.restart_hint.visible, "General shows the active Twilight theme.")
	await click_with_laser(pointer, controls.theme_button)
	check(popup.visible and popup.get_viewport() == app.viewport, "The laser opens Themes inside the VR menu.")
	check(app.viewport.get_visible_rect().encloses(popup.panel.get_global_rect()), "The theme popup fits the menu viewport.")
	await click_with_laser(pointer, popup.buttons.twilight)
	check(not popup.visible and controls.theme_button.has_focus() and not controls.theme_button.has_focus(true), "Selecting Twilight returns laser focus without a ring.")
	check(not controls.restart_hint.visible and fixture.ui_theme == "twilight", "Selecting the current theme does not require a restart.")
	await click_with_laser(pointer, controls.reset_button)
	check(controls.confirmation.visible and not fixture.menu_sounds, "Reset waits for confirmation")
	check(controls.cancel_button.has_focus() and not controls.cancel_button.has_focus(true), "Opening with the laser leaves no border on Cancel")
	pointer.aim(controls.confirm_button.get_global_rect().get_center(), true)
	check(controls.confirm_button.is_hovered(), "The laser highlights Reset all")
	pointer.cancel()
	check(not controls.confirm_button.is_hovered() and not controls.confirm_button.has_focus(true), "Moving away clears the Reset all border")
	await click_with_laser(pointer, controls.cancel_button)
	check(controls.reset_button.visible and fixture.width == 5.0, "Cancel keeps the current preferences")
	check(not controls.reset_button.has_focus(true), "Cancelling with the laser leaves no border on Reset app settings")
	controls.reset_button.grab_focus()
	controls.reset_button.pressed.emit()
	check(controls.cancel_button.has_focus(true), "Keyboard focus stays visible on Cancel")
	view._show_section(SettingsView.INFO_SECTION)
	view._show_section(SettingsView.GENERAL_SECTION)
	check(not controls.confirmation.visible, "Leaving General dismisses the confirmation")
	controls.reset_button.pressed.emit()
	for frame in range(4): await process_frame
	check(not view.scroll.get_v_scroll_bar().visible, "Reset confirmation fits the VR panel")
	var confirm := controls.confirm_button
	var cancel_rect := controls.cancel_button.get_global_rect()
	var confirm_rect := confirm.get_global_rect()
	var prompt := controls.confirmation.get_child(0) as Label
	check(prompt.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and prompt.size.x == reset_card.size.x, "The prompt is centered across both actions")
	check(cancel_rect.position.y >= prompt.get_global_rect().end.y and cancel_rect.position.y == confirm_rect.position.y, "Both actions sit below the reset prompt")
	check(absf(cancel_rect.size.x - confirm_rect.size.x) <= 1 and cancel_rect.end.x < confirm_rect.position.x, "Cancel and Reset all split the row equally")
	check(cancel_rect.position.x == reset_card.get_global_rect().position.x and confirm_rect.end.x == reset_card.get_global_rect().end.x, "The actions span the card")
	fixture.fail_save = true
	await click_with_laser(pointer, confirm)
	check(app.shell.status.visible and controls.confirmation.visible, "A failed reset can be retried")
	check(not confirm.has_focus(true) and not confirm.is_hovered(), "A failed reset leaves no border after the laser moves away")
	check(fixture.library_preferences("movies").hidden and not fixture.menu_sounds and fixture.width == 5.0, "A failed reset keeps existing preferences")
	check(not fixture.controller_bindings.overrides.is_empty() and app.world.active_room != null, "A failed reset preserves input and environment")
	fixture.fail_save = false
	confirm.pressed.emit()
	await process_frame
	var refreshed := app.page.get_child(0) as SettingsView
	check(refreshed.section_heading.text == "General" and not app.shell.status.visible, "Reset returns to General")
	check(refreshed.app_controls.restart_hint.visible and Widgets.style.resource_path == Widgets.preset_path("twilight"), "Reset leaves Twilight active until restart.")
	check(app.shell.signed_in and app.api.token == "fixture", "Reset preserves the signed-in session")
	check(app.shell.buttons.movies.visible and app.world.active_room == null, "Reset immediately restores libraries and the default environment")
	check_defaults(fixture)
	var saved := JellyXRSettings.new()
	saved.load_settings(FixtureSettings.TEST_PATH)
	check_defaults(saved)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FixtureSettings.TEST_PATH))
	app.queue_free()
	await process_frame
	print("App reset failures: ", failures)
	quit(1 if failures else 0)

func check_defaults(settings: JellyXRSettings) -> void:
	check(settings.server == "https://fixture.invalid" and settings.device_id == "fixture-device", "Reset keeps the server and device ID")
	check(settings.menu_sounds and settings.desktop_preview, "Reset restores App defaults")
	check(settings.ui_theme == JellyXRSettings.DEFAULT_THEME, "Reset restores the default theme preference.")
	check(settings.width == 3.6 and settings.environment == "Void" and settings.subtitle_size == 48, "Reset restores screen, room and subtitle settings")
	check(settings.playback_mode == "auto" and settings.library_sort_by == "SortName" and not settings.library_preferences("movies").hidden, "Reset restores playback and library settings")
	check(settings.controller_bindings.overrides.is_empty(), "Reset restores controller bindings")
	for bindings in settings.controller_profiles.values():
		check(bindings.overrides.is_empty(), "Reset restores profile-specific bindings")
