extends SceneTree

class FixtureSettings extends JellyXRSettings:
	var saves := 0
	var save_error := OK
	func save(_path: String = PATH) -> Error:
		saves += 1
		return save_error

class FixtureApi extends JellyfinClient:
	var requests: Array[String] = []
	func _request_bytes(path: String, _method: HTTPClient.Method, _body: Dictionary) -> Dictionary:
		requests.append(path)
		var values := {}
		for pair in path.split("?")[1].split("&"):
			var parts := pair.split("=")
			values[parts[0]] = parts[1].uri_decode()
		var items := []
		if values.has("Ids"):
			for id in str(values.Ids).split(","):
				items.push_front({"Id": id, "Name": "Movie " + id})
		elif values.get("SortBy") == "Random":
			for index in range(52): items.append({"Id": str(51 - index)})
		return {"ok": true, "data": JSON.stringify({"Items": items, "TotalRecordCount": 52}).to_utf8_buffer()}

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	root.size = ViewingWorld.MENU_SIZE
	var settings := JellyXRSettings.new()
	check(is_equal_approx(settings.height, 0.0) and is_equal_approx(settings.screen_height_offset(), -0.2), "Zero screen height uses the lowered reference position")
	var legacy := ConfigFile.new()
	legacy.set_value("screen", "height", -0.2)
	legacy.set_value("connection", "device_id", "legacy-test-device")
	var legacy_path := "user://settings-height-reference-test.cfg"
	check(legacy.save(legacy_path) == OK, "Legacy screen height fixture can be saved")
	var migrated := JellyXRSettings.new()
	migrated.load_settings(legacy_path)
	check(migrated.desktop_preview, "Existing settings keep the desktop preview enabled.")
	check(migrated.menu_sounds, "Existing settings keep menu clicks enabled.")
	check(migrated.ui_theme == "default", "Existing settings use the default theme.")
	check(migrated.fixed_screen_mode == "fit", "Existing settings keep the whole picture on fixed screens.")
	check(migrated.room_lighting == 100.0, "Existing settings preserve full room lighting.")
	check(migrated.screen_lighting == 0.0, "Screen lighting defaults to off when no value was saved.")
	check(is_equal_approx(migrated.height, 0.0) and is_equal_approx(migrated.screen_height_offset(), -0.2), "Existing lowered screen positions become zero without moving the screen")
	migrated.save(legacy_path)
	var reloaded := JellyXRSettings.new()
	reloaded.load_settings(legacy_path)
	check(is_equal_approx(reloaded.height, 0.0), "Reloading migrated settings does not apply the reference shift twice")
	settings.device_id = "test-device"
	settings.library_sort_by = "PremiereDate"
	settings.library_sort_order = "Descending"
	settings.set_library_preferences("library-id", {"stereo": Stereo.Mode.FULL_SBS, "projection": VideoProjection.Mode.EQUIRECTANGULAR_180, "hidden": true})
	settings.environment = "Passthrough"
	settings.fixed_screen_mode = "zoom"
	settings.room_lighting = 0.0
	settings.screen_lighting = 35.0
	check(not settings.follow_screen, "Screen following is off by default.")
	settings.follow_screen = true
	settings.desktop_preview = false
	settings.menu_sounds = false
	settings.ui_theme = "twilight"
	settings.playback_mode = "original"
	settings.transcode_resolution = 1440
	settings.transcode_max_fps = 60
	var path := "user://settings-test.cfg"
	check(settings.save(path) == OK, "Settings can be saved.")
	var restored := JellyXRSettings.new()
	restored.load_settings(path)
	check(restored.library_sort_by == "PremiereDate" and restored.library_sort_order == "Descending", "Sorting survives a restart.")
	check(restored.library_preferences("library-id") == settings.library_preferences("library-id"), "Library preferences survive a restart by ID.")
	check(restored.library_preferences("other-id") == JellyXRSettings.LIBRARY_DEFAULTS, "Each library has independent defaults.")
	check(restored.environment == "Passthrough", "Passthrough preference survives a restart.")
	check(restored.fixed_screen_mode == "zoom", "Fixed screen scaling survives a restart even in Passthrough.")
	check(restored.room_lighting == 0.0, "Room lights stay at minimum across restarts.")
	check(restored.screen_lighting == 35.0, "Screen lighting is saved independently.")
	check(restored.follow_screen, "Screen following survives a restart.")
	check(not restored.desktop_preview, "Turning off the desktop preview survives a restart.")
	check(not restored.menu_sounds, "Muting menu sounds survives a restart.")
	check(restored.ui_theme == "twilight", "The chosen theme survives a restart.")
	check(restored.playback_mode == "original", "Playback preference survives a restart.")
	check(restored.transcode_resolution == 1440, "The 2K transcoding preference survives a restart.")
	check(restored.transcode_max_fps == 60, "The transcoding frame rate limit survives a restart.")
	var config := ConfigFile.new()
	config.load(path)
	check(config.get_value("app", "theme") == "twilight", "The theme is stored with app preferences.")
	config.set_value("app", "theme", "unavailable")
	config.set_value("library", "sort_by", "Invalid")
	config.set_value("library", "sort_order", "Invalid")
	config.set_value("screen", "environment", "Invalid")
	config.set_value("screen", "fixed_screen_mode", "Invalid")
	config.set_value("screen", "room_lighting", 150)
	config.set_value("screen", "screen_lighting", -10)
	config.set_value("playback", "mode", "Invalid")
	config.set_value("playback", "transcode_resolution", 999)
	config.set_value("playback", "transcode_max_fps", 999)
	config.save(path)
	restored.load_settings(path)
	check(restored.library_sort_by == "SortName" and restored.library_sort_order == "Ascending", "Invalid sorting preferences use safe defaults.")
	check(restored.environment == "Void", "Invalid environments fall back to Void.")
	check(restored.ui_theme == "default", "An unavailable theme falls back to Default.")
	check(restored.fixed_screen_mode == "fit", "Invalid fixed screen modes fall back to Fit.")
	check(restored.room_lighting == 100.0, "Room lighting cannot exceed full brightness.")
	check(restored.screen_lighting == 0.0, "Screen lighting cannot be negative.")
	check(restored.playback_mode == "auto", "Invalid playback preferences fall back to Automatic.")
	check(restored.transcode_resolution == 1080, "Invalid conversion resolutions fall back to 1080p.")
	check(restored.transcode_max_fps == 30, "Invalid frame rate limits fall back to 30 fps.")
	config.erase_section_key("playback", "transcode_resolution")
	config.erase_section_key("playback", "transcode_max_fps")
	config.erase_section_key("screen", "follow_screen")
	config.save(path)
	restored.load_settings(path)
	check(restored.transcode_resolution == 1080, "Existing settings without a resolution keep the previous 1080p quality.")
	check(restored.transcode_max_fps == 30, "Existing settings without a frame rate limit keep the 30 fps default.")
	check(not restored.follow_screen, "Existing settings without screen following keep a stationary screen.")
	config.set_value("screen", "environment_version", 1)
	for names in [["Theatre", "Theatre"], ["Cinema", "Cinema"], ["Living Room", "Living Room"], ["Theatre LowRes", "Void"], [123, "Void"]]:
		config.set_value("screen", "environment", names[0])
		check(config.save(path) == OK, "Environment fixture can be saved.")
		restored.load_settings(path)
		check(restored.environment == names[1], "Saved environments use their exact name or fall back to Void.")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var api := FixtureApi.new()
	root.add_child(api)
	api.library_sort_by = "PremiereDate"
	api.library_sort_order = "Descending"
	await api.library("", 0, "movies")
	check("SortBy=PremiereDate" in api.requests.back() and "SortOrder=Descending" in api.requests.back(), "Libraries send the saved sort field and order.")
	await api.library()
	check("SortBy=DateCreated" in api.requests.back() and "SortOrder=Descending" in api.requests.back(), "Home stays sorted by newest additions.")
	api.library_sort_by = "Random"
	var first := await api.library("", 0, "movies")
	var second := await api.library("", 25, "movies")
	var last := await api.library("", 50, "movies")
	var ids := []
	for result in [first, second, last]:
		for item in result.data.Items: ids.append(item.Id)
	var expected := []
	for index in range(52): expected.append(str(51 - index))
	check(ids == expected, "Random pages preserve the original shuffled sequence without repeats or omissions.")
	check(api.requests.size() == 6, "Random scrolling reuses one catalog snapshot.")
	api.queue_free()
	var shell := UiShell.new()
	root.add_child(shell)
	shell.set_signed_in(true)
	shell.heading.text = "Settings"
	var view := SettingsView.new()
	shell.set_settings_mode(true)
	view.navigation_host = shell.settings_navigation
	var fixture := FixtureSettings.new()
	view.settings = fixture
	var subtitle_track := SubtitleTrack.new()
	root.add_child(subtitle_track)
	view.subtitles = subtitle_track
	view.subtitle_timing_enabled = true
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.status.connect(shell.set_status)
	shell.page.add_child(view)
	await process_frame
	check(view.navigation.get_parent() == shell.settings_navigation and not shell.libraries.visible, "Settings categories stay in the main sidebar.")
	for button in view.find_children("*", "Button", true, false):
		check(button.text != "Back", "Settings pages do not show a Back button.")
	var release_date: CheckBox = view.sort_choices.get_child(8)
	release_date.button_pressed = true
	release_date.pressed.emit()
	check(fixture.library_sort_by == "PremiereDate" and fixture.saves == 1, "Selecting a sort field updates and saves the preference.")
	check(not shell.status.visible, "Saving a setting leaves the footer hidden.")
	var descending: CheckBox = view.sort_order_choices.get_child(1)
	descending.button_pressed = true
	descending.pressed.emit()
	check(fixture.library_sort_order == "Descending" and fixture.saves == 2, "Selecting sort order updates and saves the preference.")
	check(view.section_heading.text == "Library" and view.sections[0].visible and not view.sections[1].visible, "Library is the default section.")
	if "--capture" in OS.get_cmdline_user_args():
		await capture("settings-library")
	var screen_tab: Button = view.navigation_buttons[1]
	screen_tab.button_pressed = true
	screen_tab.pressed.emit()
	check(not view.sections[0].visible and view.sections[1].visible, "Screen settings are reachable through the section selector.")
	if "--capture-fixed-screen" in OS.get_cmdline_user_args():
		await capture("fixed-screen-settings")
	var changes := []
	view.screen_shape_changed.connect(func(): changes.append("shape"))
	view.screen_offset_changed.connect(func(_offset: Vector3): changes.append("offset"))
	view.screen_reset.connect(func(): changes.append("reset"))
	var width_slider: HSlider = view.screen_dimensions.get_child(0).get_child(1)
	width_slider.value = 4.0
	check(is_equal_approx(fixture.width, 4.0) and changes == ["shape"] and fixture.saves == 3, "Screen adjustments apply and save from keyboard or pointer input.")
	fixture.distance = 6.0
	fixture.height = 1.0
	fixture.curvature = 0.8
	fixture.environment = "Theatre"
	fixture.server = "https://example.com"
	var reset: Button = view.reset_screen_button
	reset.pressed.emit()
	check(is_equal_approx(fixture.width, 3.6) and is_equal_approx(fixture.distance, 3.0) and is_equal_approx(fixture.height, 0.0) and fixture.curvature == 0.0 and fixture.environment == "Theatre", "Reset restores screen defaults while preserving the separate environment selection.")
	check(fixture.library_sort_by == "PremiereDate" and fixture.library_sort_order == "Descending" and fixture.server == "https://example.com", "Screen reset preserves library and connection preferences.")
	check(fixture.saves == 4 and changes == ["shape", "reset"], "Reset applies immediately and saves once.")
	var restored_slider: HSlider = view.screen_dimensions.get_child(0).get_child(1)
	check(is_equal_approx(restored_slider.value, 3.6), "Reset updates displayed screen position values.")
	if "--capture" in OS.get_cmdline_user_args():
		await capture("settings-screen")
	var fit: CheckBox = view.fixed_screen_choices.get_child(0)
	var zoom: CheckBox = view.fixed_screen_choices.get_child(1)
	check(fit.button_pressed and fit.text == "Fit", "Fit is selected by default.")
	zoom.button_pressed = true
	zoom.pressed.emit()
	check(fixture.fixed_screen_mode == "zoom" and not fit.button_pressed, "Zoom replaces Fit.")
	check(fixture.saves == 5 and changes.back() == "shape", "Scaling applies immediately and saves once.")
	var environment_tab: Button = view.navigation_buttons[2]
	environment_tab.button_pressed = true
	environment_tab.pressed.emit()
	check(view.sections[2].visible and not view.sections[1].visible, "Environment has its own settings page.")
	check(view.environment_buttons.keys() == ["Void", "Passthrough", "Theatre", "Cinema", "Living Room"], "All five supported environments are listed.")
	await process_frame
	await process_frame
	var adjustable := view.environment_choices.get_child(0) as Control
	var fixed := view.environment_choices.get_child(1) as Control
	check(fixed.position.y >= adjustable.get_rect().end.y and fixed.position.x == adjustable.position.x, "Fixed rooms appear below adjustable environments.")
	var theatre_choice: CheckBox = view.environment_buttons["Theatre"]
	theatre_choice.button_pressed = true
	theatre_choice.pressed.emit()
	check(fixture.environment == "Theatre" and fixture.has_fixed_screen(), "Selecting Theatre enables fixed screen mode.")
	check(view.fixed_screen_choices.get_child(1).button_pressed, "Rebuilding Screen preserves the selected scaling mode.")
	check(not (view.screen_dimensions.get_child(0).get_child(1) as HSlider).editable, "Theatre has a fixed screen.")
	check(view.environment_choices.find_children("*", "HSlider", true, false).is_empty(), "Lighting sliders only appear in the player.")
	var saved := JellyXRSettings.new()
	saved.device_id = "test-device"
	saved.environment = "Theatre"
	var theatre_path := "user://settings-theatre-test.cfg"
	check(saved.save(theatre_path) == OK, "Theatre selection can be saved.")
	var restored_theatre := JellyXRSettings.new()
	restored_theatre.load_settings(theatre_path)
	check(restored_theatre.environment == "Theatre", "Theatre selection survives restarting the app.")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(theatre_path))
	var passthrough_choice: CheckBox = view.environment_buttons["Passthrough"]
	check(passthrough_choice.disabled, "Unsupported devices cannot select Passthrough.")
	passthrough_choice.disabled = false
	passthrough_choice.button_pressed = true
	passthrough_choice.pressed.emit()
	check(fixture.environment == "Passthrough", "Passthrough selection updates the saved environment.")
	var passthrough_slider: HSlider = view.screen_dimensions.get_child(0).get_child(1)
	check(passthrough_slider.editable, "Passthrough uses adjustable screen controls.")
	if "--capture" in OS.get_cmdline_user_args():
		view._show_section(1)
		await process_frame
		view.scroll.scroll_vertical = 10000
		await capture("settings-screen-position")
		view._show_section(2)
	theatre_choice.button_pressed = true
	theatre_choice.pressed.emit()
	passthrough_choice.disabled = true
	if "--capture" in OS.get_cmdline_user_args():
		await capture("settings-environment")
	var playback_tab: Button = view.navigation_buttons[3]
	playback_tab.button_pressed = true
	playback_tab.pressed.emit()
	check(view.sections[3].visible and not view.sections[2].visible, "Playback has its own settings page.")
	var automatic_choice: CheckBox = view.playback_choices.get_child(0).get_child(0)
	var original_choice: CheckBox = view.playback_choices.get_child(1).get_child(0)
	var transcoded_choice: CheckBox = view.playback_choices.get_child(2).get_child(0)
	var saves_before := fixture.saves
	original_choice.button_pressed = true
	original_choice.pressed.emit()
	check(fixture.playback_mode == "original" and fixture.saves == saves_before + 1, "Original playback selection saves once.")
	check(view.transcode_choices.is_visible_in_tree(), "Original playback keeps the independent resolution setting visible.")
	automatic_choice.button_pressed = true
	automatic_choice.pressed.emit()
	check(fixture.playback_mode == "auto" and not original_choice.button_pressed, "Playback options are mutually exclusive.")
	check(view.transcode_choices.is_visible_in_tree() and view.transcode_choices.get_child_count() == 4, "Automatic playback shows all four resolution choices.")
	check((view.transcode_choices.get_child(1) as CheckBox).button_pressed, "1080p is the default conversion resolution.")
	for sample in [[0, 720], [1, 1080], [2, 1440], [3, 2160]]:
		var quality: CheckBox = view.transcode_choices.get_child(sample[0])
		saves_before = fixture.saves
		quality.button_pressed = true
		quality.pressed.emit()
		check(fixture.transcode_resolution == sample[1] and fixture.saves == saves_before + 1 and fixture.playback_mode == "auto", "Choosing a resolution saves it without changing Automatic mode.")
	check(view.transcode_fps_choices.is_visible_in_tree(), "Automatic playback shows the frame rate options.")
	check((view.transcode_fps_choices.get_child(2) as CheckBox).button_pressed, "30 fps is selected by default.")
	for index in JellyXRSettings.TRANSCODE_MAX_FPS_OPTIONS.size():
		var fps_choice: CheckBox = view.transcode_fps_choices.get_child(index)
		saves_before = fixture.saves
		fps_choice.button_pressed = true
		fps_choice.pressed.emit()
		check(fixture.transcode_max_fps == JellyXRSettings.TRANSCODE_MAX_FPS_OPTIONS[index] and fixture.saves == saves_before + 1, "Choosing a frame rate saves it once.")
	check(fixture.playback_mode == "auto" and fixture.transcode_resolution == 2160, "Changing the frame rate preserves the playback mode and resolution.")
	transcoded_choice.button_pressed = true
	transcoded_choice.pressed.emit()
	check(view.transcode_choices.is_visible_in_tree() and (view.transcode_choices.get_child(3) as CheckBox).button_pressed, "Switching to Transcoded keeps the chosen 4K resolution.")
	check(view.transcode_fps_choices.is_visible_in_tree() and (view.transcode_fps_choices.get_child(4) as CheckBox).button_pressed, "Switching to Transcoded keeps the chosen 60 fps limit.")
	view._reset_screen()
	check(fixture.playback_mode == "transcoded" and fixture.transcode_resolution == 2160, "Screen reset preserves playback mode and conversion resolution.")
	if "--capture" in OS.get_cmdline_user_args():
		await capture("settings-playback")
		view.scroll.scroll_vertical = 10000
		await capture("settings-playback-resolution")
	var follow_updates := []
	view.screen_follow_changed.connect(func(): follow_updates.append(true))
	var follow_saves := fixture.saves
	view.follow_switch.button_pressed = true
	check(fixture.follow_screen and fixture.saves == follow_saves + 1 and follow_updates.size() == 1, "Enabling screen following applies and saves once.")
	check(not view.follow_switch.disabled, "The shared follow switch remains available for Void when passthrough is unsupported.")
	view.follow_switch.button_pressed = false
	check(not fixture.follow_screen, "Disabling the shared switch stops screen following.")
	view._show_section(4)
	check(view.sections[4].visible and view.section_heading.text == "Subtitles", "Subtitle appearance and timing have their own main settings section")
	var size_before := fixture.subtitle_size
	var subtitle_saves := fixture.saves
	changes.clear()
	view.subtitle_appearance_changed.connect(func(): changes.append("subtitles"))
	for control in view.subtitle_controls.find_children("*", "Button", true, false):
		if control.accessibility_name == "Increase text size": control.pressed.emit()
		if control.accessibility_name == "Increase delay": control.pressed.emit()
	check(fixture.subtitle_size == size_before + 4 and fixture.saves == subtitle_saves + 1, "Subtitle size saves immediately")
	check(changes == ["subtitles"], "Changing text size updates only subtitles and adjusting delay emits no appearance change")
	check(subtitle_track.delay_ms == 100 and fixture.saves == subtitle_saves + 1, "Subtitle delay adjusts the active video without saving a global delay")
	var yellow: Button = view.subtitle_controls.color_buttons["Yellow"]
	yellow.button_pressed = true
	yellow.pressed.emit()
	check(fixture.subtitle_color == "Yellow" and changes == ["subtitles", "subtitles"], "Changing subtitle color updates only subtitles")
	var reset_timing: Button = view.subtitle_controls.get_child(view.subtitle_controls.get_child_count() - 1)
	reset_timing.pressed.emit()
	check(subtitle_track.delay_ms == 0, "Reset timing clears the active subtitle delay")
	var info_saves := fixture.saves
	var trackers: Array[XRControllerTracker] = []
	for hand in ["left_hand", "right_hand"]:
		var tracker := XRControllerTracker.new()
		tracker.name = hand
		tracker.profile = "/interaction_profiles/oculus/touch_controller"
		XRServer.add_tracker(tracker)
		trackers.append(tracker)
	view.navigation_buttons[5].pressed.emit()
	check(view.sections[5].visible and not view.sections[4].visible and view.section_heading.text == "Controls", "Controls follows Subtitles")
	var controls := view.controller_controls
	check(not controls.binding_buttons.has("right_hand/menu_button") and not controls.binding_buttons.has("left_hand/menu_button"), "Menu buttons have no remapping controls")
	var binding_key := "left_hand/by_button"
	await process_frame
	await process_frame
	var controls_height := controls.size.y
	controls.binding_buttons[binding_key].pressed.emit()
	check(controls.editor.visible and controls.selected_key == binding_key, "Selecting a controller button opens its action choices")
	await process_frame
	check(is_equal_approx(controls.size.y, controls_height), "The popup does not expand the Controls page")
	check(controls.editor.get_viewport() == controls.get_viewport(), "The popup stays inside the viewport used for VR pointer input")
	controls.action_buttons["pause"].pressed.emit()
	check(not controls.editor.visible, "Choosing an action dismisses the popup")
	check(fixture.controller_bindings.action_for(binding_key) == "settings" and fixture.saves == info_saves, "Draft shortcuts do not affect active input or save before Apply")
	check(controls.draft.action_for(binding_key) == "pause" and not controls.apply_button.disabled, "Changing a shortcut enables Apply")
	check(controls.hand_views["left_hand"].action_labels[binding_key].text == "Play / pause", "The shortcut row shows the draft action")
	controls.hand_views["right_hand"].hotspots["right_hand/by_button"].pressed.emit()
	check(controls.selected_key == "right_hand/by_button", "The generic controller hotspot opens its own action editor")
	controls.editor.backdrop.pressed.emit()
	check(not controls.editor.visible and controls.draft.action_for(binding_key) == "pause", "Clicking outside dismisses the popup without losing pending choices")
	controls.binding_buttons[binding_key].pressed.emit()
	var cancel_popup := InputEventKey.new()
	cancel_popup.keycode = KEY_ESCAPE
	cancel_popup.pressed = true
	root.push_input(cancel_popup)
	check(not controls.editor.visible, "Escape dismisses the action popup")
	controls.apply_button.pressed.emit()
	check(fixture.controller_bindings.action_for(binding_key) == "pause" and fixture.saves == info_saves + 1, "Apply activates and saves shortcuts once")
	check(controls.apply_button.disabled and not controls.editor.visible, "Applying closes the editor and clears the pending state")
	controls.reset_button.pressed.emit()
	check(fixture.controller_bindings.action_for(binding_key) == "pause" and controls.draft.action_for(binding_key) == "settings", "Reset previews defaults until Apply")
	fixture.save_error = ERR_CANT_CREATE
	controls.apply_button.pressed.emit()
	check(controls.save_failed and not controls.apply_button.disabled, "A failed save keeps Apply available for retry")
	check(shell.status.visible and shell.status.text.begins_with("Could not save settings."), "A failed save shows the error.")
	fixture.save_error = OK
	controls.apply_button.pressed.emit()
	check(not shell.status.visible, "A successful retry clears the error without showing a confirmation.")
	check(fixture.controller_bindings.action_for(binding_key) == "settings" and not controls.save_failed and controls.apply_button.disabled, "Retry saves the restored defaults")
	if "--capture-controls" in OS.get_cmdline_user_args():
		await capture("settings-controls-vr")
	if "--capture" in OS.get_cmdline_user_args():
		await capture("settings-controls")
		controls.binding_buttons[binding_key].pressed.emit()
		await capture("settings-controls-choices")
		check(root.get_visible_rect().encloses(controls.editor.panel.get_global_rect()), "The popup fits inside the VR viewport")
	for tracker in trackers: XRServer.remove_tracker(tracker)
	await check_app_settings(view, fixture)
	info_saves = fixture.saves
	view.navigation_buttons[SettingsView.INFO_SECTION].pressed.emit()
	check(not controls.editor.visible, "Leaving Controls dismisses its popup")
	var info := view.sections[SettingsView.INFO_SECTION]
	check(info.visible and not view.sections[SettingsView.GENERAL_SECTION].visible and view.section_heading.text == "Info", "Info is reachable from the settings sidebar")
	var info_text: Array[String] = []
	for label in info.find_children("*", "Label", true, false):
		info_text.append(label.text)
	check(str(ProjectSettings.get_setting("application/config/version")) in info_text, "Info shows the configured app version")
	check(OS.get_name() in info_text and Engine.get_architecture_name() in info_text, "Info shows the running platform and architecture")
	check("Hardware video decoding" in info_text and "Startup check" in info_text and "Current playback" in info_text,
		"Info shows separate startup and playback decoder statuses")
	view._refresh_decoder_summary("d3d11va reports support at 1920 x 1080 for H.264 High, HEVC Main 10.")
	check(view.hardware_labels["Startup check"].text == "Direct3D 11"
		and view.decoder_codecs.get_child_count() == 2, "Decoder results show a backend and a badge for each codec")
	view._refresh_decoder_summary("Hardware decoder information is unavailable.")
	check(not view.decoder_codecs.visible, "Unavailable decoder results clear the codec badges")
	view._refresh_decoder_summary("V4L2 reported hardware decoders for H.264, HEVC, VP9.")
	check(view.hardware_labels["Startup check"].text == "V4L2"
		and view.decoder_codecs.get_child_count() == 3, "Info displays V4L2 codecs as badges")
	check(("Debug" if OS.is_debug_build() else "Release") in info_text, "Info identifies the running build type")
	check(fixture.saves == info_saves, "Opening Info does not save settings")
	check(view.hardware_labels["Headset"].text == "N/A" and view.hardware_labels["Left controller"].text == "N/A" and view.hardware_labels["Right controller"].text == "N/A", "Undetected VR hardware shows N/A")
	var controller := XRControllerTracker.new()
	controller.name = "left_hand"
	controller.profile = "/interaction_profiles/oculus/touch_controller"
	XRServer.add_tracker(controller)
	view._refresh_hardware_info()
	check(view.hardware_labels["Left controller"].text == "Oculus Touch Controller" and view.hardware_labels["Right controller"].text == "N/A", "Controller profiles appear independently for each hand")
	controller.profile = "/interaction_profiles/none"
	view._refresh_hardware_info()
	check(view.hardware_labels["Left controller"].text == "N/A", "An inactive controller profile shows N/A")
	XRServer.remove_tracker(controller)
	view._refresh_hardware_info()
	check(view.hardware_labels["Left controller"].text == "N/A", "A removed controller shows N/A")
	if "--capture" in OS.get_cmdline_user_args():
		await capture("settings-info")
		view.scroll.scroll_vertical = 10000
		await capture("settings-info-hardware")
	await check_library_preferences(shell, view, fixture)
	print("Settings failures: ", failures)
	quit(1 if failures else 0)

func check_theme_popup(view: SettingsView, fixture: FixtureSettings) -> void:
	var before := fixture.saves
	var theme_button := view.app_controls.theme_button
	var popup := view.app_controls.theme_popup
	check(theme_button.text == "Themes" and theme_button.get_index() == 0, "Themes is the first row in General.")
	check(theme_button.accessibility_name == "Themes, Default", "The theme button announces its title and current choice.")
	theme_button.grab_focus()
	theme_button.pressed.emit()
	check(popup.visible and popup.heading.text == "Themes" and popup.buttons.keys() == JellyXRSettings.UI_THEMES.keys(), "Themes lists all available presets.")
	check(popup.buttons.default.text == "Default" and popup.buttons.twilight.text == "Twilight", "The theme menu offers Default and Twilight.")
	check(popup.buttons.default.button_pressed and popup.buttons.default.has_focus(true), "Keyboard focus starts on the selected theme.")
	var cancel := InputEventKey.new()
	cancel.keycode = KEY_ESCAPE
	cancel.pressed = true
	root.push_input(cancel)
	check(not popup.visible and theme_button.has_focus(true), "Escape returns keyboard focus to the theme button.")
	theme_button.pressed.emit()
	view._show_section(SettingsView.INFO_SECTION)
	check(not popup.visible and fixture.saves == before, "Leaving General dismisses the theme popup without saving.")
	view._show_section(SettingsView.GENERAL_SECTION)

func check_app_settings(view: SettingsView, fixture: FixtureSettings) -> void:
	var before := fixture.saves
	var button := view.navigation_buttons[SettingsView.GENERAL_SECTION]
	check(button.visible and button.text == "General", "All platforms show General in the sidebar")
	check(button.get_index() == view.navigation_buttons[5].get_index() + 1, "General follows Controls")
	check(button.get_index() + 1 == view.navigation_buttons[SettingsView.INFO_SECTION].get_index(), "Info follows General")
	button.button_pressed = true
	button.pressed.emit()
	var app := view.sections[SettingsView.GENERAL_SECTION]
	check(app.visible and not view.sections[5].visible and view.section_heading.text == "General", "General opens from the sidebar")
	check(fixture.saves == before, "Opening General does not save settings")
	check_theme_popup(view, fixture)
	var capture_app := "--capture-app" in OS.get_cmdline_user_args()
	if capture_app or "--capture" in OS.get_cmdline_user_args(): await capture("settings-app")
	var sounds := app.find_children("*", "CheckButton", true, false)[0] as CheckButton
	check(sounds.text == "Menu sounds" and sounds.button_pressed, "Menu sounds start enabled")
	sounds.button_pressed = false
	check(not fixture.menu_sounds and fixture.saves == before + 1, "General saves changes to menu sounds")
	before = fixture.saves
	if not OS.has_feature("pc"):
		check_standalone_preview(app)
		return
	var standalone := preload("res://scripts/ui/app_settings.gd").new()
	standalone.settings = fixture
	standalone.desktop_preview_available = false
	view.app_controls.hide()
	app.add_child(standalone)
	check_standalone_preview(standalone)
	check(fixture.desktop_preview and fixture.saves == before, "Showing the disabled switch preserves the saved preference")
	if capture_app:
		await capture("settings-app-standalone")
		standalone.reset_button.pressed.emit()
		await capture("settings-app-reset")
		var motion := InputEventMouseMotion.new()
		motion.position = standalone.confirm_button.get_global_rect().get_center()
		motion.global_position = motion.position
		root.push_input(motion, true)
		await capture("settings-app-reset-hover")
		check(standalone.confirm_button.is_hovered(), "The pointer hovers over Reset all")
	standalone.free()
	view.app_controls.show()
	var toggle := desktop_preview_switch(app)
	check(toggle != null and not toggle.disabled and toggle.button_pressed, "Desktop preview is enabled by default on PC")
	if toggle == null: return
	var world := ViewingWorld.new()
	world.settings = fixture
	root.add_child(world)
	view.app_controls.desktop_preview_changed.connect(world.apply_desktop_preview)
	toggle.button_pressed = false
	check(not fixture.desktop_preview and fixture.saves == before + 1, "Disabling the preview saves the choice")
	check(world.desktop_blank == null, "Browsing without a headset keeps the desktop window usable")
	root.use_xr = true
	world.apply_desktop_preview()
	check(root.use_xr and world.desktop_blank != null, "Starting XR with preview off blanks only the desktop")
	if capture_app:
		await RenderingServer.frame_post_draw
		var marker := ColorRect.new()
		marker.size = world.desktop_blank.size
		world.desktop_blank.add_child(marker)
		await RenderingServer.frame_post_draw
		var blank := world.desktop_blank.get_texture().get_image()
		check(blank.get_pixel(0, 0).is_equal_approx(Color.BLACK), "The desktop clears to black and skips subsequent updates")
	toggle.button_pressed = true
	check(root.use_xr and world.desktop_blank == null and fixture.desktop_preview, "The switch restores the desktop preview during XR")
	root.use_xr = false
	world.free()

func desktop_preview_switch(app: VBoxContainer) -> CheckButton:
	for control in app.find_children("*", "CheckButton", true, false):
		if control.text == "Desktop window preview": return control
	return null

func check_standalone_preview(app: VBoxContainer) -> void:
	var toggle := desktop_preview_switch(app)
	check(toggle != null and toggle.disabled and not toggle.button_pressed, "Standalone headsets show the preview switch disabled and off")
	if toggle == null: return
	var hint := toggle.get_parent().get_child(toggle.get_index() + 1) as Label
	check(hint != null and "PC" in hint.text, "The hint below the switch explains that desktop preview requires a PC")

func check_library_preferences(shell: UiShell, view: SettingsView, fixture: FixtureSettings) -> void:
	var libraries := [
		{"Id": "vr", "Name": "Movies", "CollectionType": "movies"},
		{"Id": "flat", "Name": "Movies", "CollectionType": "movies"},
		{"Id": "music", "Name": "Music", "CollectionType": "music"}
	]
	shell.set_libraries(libraries, fixture)
	view.library_changed.connect(shell.refresh_library_visibility.bind(fixture))
	fixture.set_library_preferences("music", {"hidden": true})
	view.set_library_results({"ok": true, "data": {"Items": [libraries.back()]}})
	check(view.library_list.get_child_count() == 1 and view.library_list.get_child(0) is HBoxContainer, "A single unsupported library still has a row without a divider.")
	view.set_library_results({"ok": true, "data": {"Items": libraries}})
	view.navigation_buttons[0].pressed.emit()
	var rows := view.library_list.find_children("*", "HBoxContainer", false, false)
	check(rows.size() == 3, "Library settings list all server libraries.")
	check(view.library_list.get_child_count() == 5 and view.library_list.get_child(1) is HSeparator
		and view.library_list.get_child(3) is HSeparator, "Dividers appear only between library rows.")
	var music_row := rows[2]
	var music_status: Label = music_row.get_child(0).get_child(1)
	var music_edit: Button = music_row.get_child(1)
	check(music_status.visible and music_status.text == "JellyXR doesn't support this library type yet.", "Unsupported status takes precedence over a saved hidden preference.")
	check(music_edit.disabled, "Unsupported libraries have a disabled Edit button.")
	music_edit.pressed.emit()
	check(not view.library_popup.visible, "Unsupported libraries cannot open the editor.")
	if "--capture-library-popup" in OS.get_cmdline_user_args():
		await capture("settings-library-list")
	var edit: Button = rows[0].get_child(1)
	edit.pressed.emit()
	await process_frame
	var popup := view.library_popup
	check(popup.visible and popup.library_id == "vr", "Edit opens the selected library's popup.")
	check(popup.get_viewport() == view.get_viewport(), "The popup stays in the viewport used for VR input.")
	popup.screen_mode.projection_buttons[VideoProjection.Mode.EQUIRECTANGULAR_180].pressed.emit()
	popup.screen_mode.stereo_buttons[Stereo.Mode.FULL_SBS].pressed.emit()
	popup.hide_switch.button_pressed = true
	check(fixture.library_preferences("vr") == {"stereo": Stereo.Mode.FULL_SBS, "projection": VideoProjection.Mode.EQUIRECTANGULAR_180, "hidden": true},
		"The popup saves all three controls to the selected library.")
	check(not shell.buttons["vr"].visible and shell.buttons["flat"].visible, "Hiding one library leaves the identically named library visible.")
	check(view.library_hidden_labels["vr"].visible, "A hidden library remains editable in Settings.")
	if "--capture-library-popup" in OS.get_cmdline_user_args():
		await capture("settings-library-popup")
		check(root.get_visible_rect().encloses(popup.panel.get_global_rect()), "The library popup fits inside the VR viewport.")
	fixture.save_error = ERR_CANT_CREATE
	popup.reset.pressed.emit()
	check(popup.save_error.visible and popup.hide_switch.button_pressed and not shell.buttons["vr"].visible, "A failed reset preserves the saved preferences.")
	fixture.save_error = OK
	popup.reset.pressed.emit()
	check(fixture.library_preferences("vr") == JellyXRSettings.LIBRARY_DEFAULTS and shell.buttons["vr"].visible, "Reset clears all preferences for this library and restores its sidebar button.")
	check(popup.reset.disabled and not popup.save_error.visible, "The popup shows defaults after a successful reset.")
	var cancel := InputEventKey.new()
	cancel.keycode = KEY_ESCAPE
	cancel.pressed = true
	root.push_input(cancel)
	check(not popup.visible and edit.has_focus(), "Escape closes the popup and restores focus to Edit.")
	var collections := [{"Id": "sets", "Name": "Collections", "CollectionType": "boxsets"}]
	shell.set_libraries(collections, fixture)
	view.set_library_results({"ok": true, "data": {"Items": collections}})
	view.library_list.get_child(0).get_child(1).pressed.emit()
	check(popup.visible and not popup.fallback.visible and popup.hide_switch.has_focus(), "Collection settings open with sidebar controls focused.")
	popup.hide_switch.button_pressed = true
	check(not shell.buttons["sets"].visible, "The Collections library can be hidden from the sidebar.")
	popup.dismiss()

func capture(filename: String) -> void:
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://dist/" + filename + ".png")
