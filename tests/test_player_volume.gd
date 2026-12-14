extends SceneTree

class VolumeBridge extends RefCounted:
	var level := 1.0
	var opened_levels: Array[float] = []
	func set_volume(value: float) -> void: level = value
	func open_video(_url: String, _authorization: String, _start_ms: int, _bitrate: int) -> String:
		opened_levels.append(level)
		return ""

class JavaVolumeBridge extends VolumeBridge:
	var java_methods_checked: Array[StringName] = []
	func has_java_method(method: StringName) -> bool:
		java_methods_checked.append(method)
		return method == &"set_volume"

class AvailablePcVideo extends PcVideo:
	func available() -> bool: return true

class SystemVolumeBridge extends JavaVolumeBridge:
	var system_level := 0.4
	var writes := 0
	func has_java_method(method: StringName) -> bool:
		return method in [&"get_system_volume", &"set_system_volume", &"set_volume"]
	func get_system_volume() -> float: return system_level
	func set_system_volume(value: float) -> float:
		writes += 1
		system_level = roundf(clampf(value, 0.0, 1.0) * 15.0) / 15.0
		return system_level

var failures := 0

func _initialize() -> void:
	call_deferred("run_checks")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run_checks() -> void:
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	for child in app.get_children():
		if child is MenuFeedback: child.queue_free()
	await process_frame
	var bridge := VolumeBridge.new()
	app.playback.video.bridge = bridge
	var controls: PlayerVolumeControl = app.player_overlay.volume_control
	controls.slider.value = 37
	check(is_equal_approx(app.playback.video.volume, 0.37) and is_equal_approx(bridge.level, 0.37), "The player slider changes the video backend's actual audio level")
	controls.mute_button.pressed.emit()
	check(app.playback.video.muted and bridge.level == 0.0 and controls.mute_button.button_pressed, "Mute silences playback without changing the slider level")
	check(controls.slider.value == 37 and controls.mute_button.accessibility_name == "Unmute", "Muted controls retain the volume and expose the unmute action")
	controls.mute_button.pressed.emit()
	check(not app.playback.video.muted and is_equal_approx(bridge.level, 0.37), "Unmute restores the chosen volume")
	controls.mute_button.pressed.emit()
	controls.slider.value = 60
	check(not app.playback.video.muted and is_equal_approx(bridge.level, 0.6), "Moving the slider above zero unmutes playback")
	app.playback.video.set_volume(2.0)
	check(app.playback.video.volume == 1.0 and controls.slider.value == 100, "Volume cannot exceed 100 percent")
	app.playback.video.set_volume(-1.0)
	check(app.playback.video.volume == 0.0 and controls.slider.value == 0, "Volume cannot go below zero")
	for sample in [[0, "volume_off.svg"], [20, "volume_low.svg"], [50, "volume_medium.svg"], [100, "volume_up.svg"]]:
		app.playback.video.set_volume(float(sample[0]) / 100.0)
		check(controls.mute_button.icon.resource_path.ends_with(sample[1]), "The mute button icon reflects the playback volume")
	app.playback.video.toggle_mute()
	check(controls.mute_button.icon.resource_path.ends_with("volume_off.svg"), "Muting overrides the volume icon with the muted symbol")
	app.playback.video.toggle_mute()
	app.player_overlay.show()
	app.player_overlay.submenu_buttons["audio"].pressed.emit()
	await process_frame
	await process_frame
	check(controls.visible and app.player_overlay.active_menu == "audio", "The audio button opens volume and audio tracks together")
	check(app.player_overlay.quick_access.tracks_menu.visible and app.player_overlay.quick_access.tracks_menu.kind == "Audio", "The combined menu shows audio track selection with volume")
	check(not app.player_overlay.submenu_buttons.has("volume"), "One player button opens the combined audio controls")
	check(controls.get_global_rect().end.y < app.player_overlay.quick_access.tracks_menu.get_global_rect().position.y, "Volume controls sit above the audio tracks")
	check(controls.mute_button.get_global_rect().end.x < controls.slider.get_global_rect().position.x, "The separate mute button sits to the left of the slider")
	check(is_equal_approx(controls.slider.get_global_rect().get_center().y, controls.mute_button.get_global_rect().get_center().y), "The slider and mute button share the same vertical center")
	check(app.player_overlay.controls_row.get_global_rect().end.x <= app.player_overlay.viewport.size.x, "The volume controls fit beside the player buttons")
	var pointer := PointerInput.new()
	pointer.viewport = app.player_overlay.viewport
	var slider_rect := controls.slider.get_global_rect()
	var drag_start := slider_rect.get_center()
	pointer.sample_trigger(0.0)
	pointer.aim(drag_start, true)
	await process_frame
	pointer.sample_trigger(0.8)
	pointer.aim(drag_start, true)
	var beyond_right := Vector2(app.player_overlay.viewport.size.x + 100, drag_start.y)
	pointer.sample_trigger(0.8)
	pointer.aim(beyond_right, false)
	pointer.sample_trigger(0.0)
	pointer.aim(beyond_right, false)
	check(is_equal_approx(app.playback.video.volume, 1.0) and not app.playback.video.muted and is_equal_approx(bridge.level, 1.0), "Dragging quickly beyond the right edge clamps volume to 100 percent without muting")
	pointer.sample_trigger(0.0)
	pointer.aim(drag_start, true)
	await process_frame
	pointer.sample_trigger(0.8)
	pointer.aim(drag_start, true)
	var volume_before_cancel: float = app.playback.video.volume
	pointer.cancel()
	check(is_equal_approx(app.playback.video.volume, volume_before_cancel), "Cancelling a volume drag preserves the last level instead of moving the slider to zero")
	app.player_overlay.set_photo_mode(true)
	check(not controls.visible, "Photo viewing hides video audio controls")
	app.player_overlay.set_photo_mode(false)
	var video := AvailablePcVideo.new()
	root.add_child(video)
	video.bridge = bridge
	video.set_volume(0.42)
	video.toggle_mute()
	video.open("first", "", 0)
	video.open("second", "", 10000)
	check(bridge.opened_levels == [0.0, 0.0] and is_equal_approx(video.volume, 0.42), "Playback restarts begin muted and preserve the selected level")
	video.toggle_mute()
	check(is_equal_approx(bridge.level, 0.42), "Unmuting after a restart restores the selected level")
	var android := AndroidVideo.new()
	var java_bridge := JavaVolumeBridge.new()
	android.bridge = java_bridge
	root.add_child(android)
	android.set_volume(0.25)
	check(java_bridge.java_methods_checked.has(&"set_volume") and is_equal_approx(java_bridge.level, 0.25), "Android volume uses the Java plugin method registry")
	android.toggle_mute()
	check(java_bridge.level == 0.0, "Android mute reaches the Java playback bridge")
	android.toggle_mute()
	check(is_equal_approx(java_bridge.level, 0.25), "Android unmute restores volume through the Java playback bridge")
	var system_bridge := SystemVolumeBridge.new()
	android.bridge = system_bridge
	android.volume_changed.connect(controls.update_volume)
	android._apply_volume()
	check(is_equal_approx(android.volume, 0.4) and controls.slider.value == 40 and system_bridge.writes == 0, "Android reads the existing system volume without changing it on startup or playback restart")
	android.set_volume(0.5)
	check(is_equal_approx(android.volume, 8.0 / 15.0) and is_equal_approx(android.volume, system_bridge.system_level), "Android slider reads back the system's discrete volume step")
	controls.slider.set_value_no_signal(54)
	android.set_volume(0.54)
	check(is_equal_approx(controls.slider.value, roundf(android.volume * 100.0)), "Slider movement within one system volume step still snaps back to the actual level")
	check(system_bridge.level == 1.0, "System volume does not also attenuate the player's audio")
	system_bridge.system_level = 0.2
	android._process(0.25)
	check(is_equal_approx(android.volume, 0.2) and controls.slider.value == 20, "Hardware volume changes update the slider even without an active video material")
	android.toggle_mute()
	check(android.muted and system_bridge.system_level == 0.0 and controls.slider.value == 0, "Android mute silences system media volume and updates the slider")
	android.toggle_mute()
	check(not android.muted and is_equal_approx(system_bridge.system_level, 0.2), "Android unmute restores the previous system volume")
	android.toggle_mute()
	system_bridge.system_level = 0.6
	android._process(0.25)
	check(not android.muted and controls.slider.value == 60, "Raising hardware volume clears the muted state")
	system_bridge.system_level = 0.0
	android._process(0.25)
	check(android.muted and controls.mute_button.accessibility_name == "Unmute", "Hardware volume at zero exposes the unmute action")
	android.toggle_mute()
	check(is_equal_approx(system_bridge.system_level, 0.6), "Unmute remembers the latest hardware volume")
	android.set_volume(2.0)
	check(android.volume == 1.0, "Android system volume clamps above one")
	android.set_volume(-1.0)
	check(android.volume == 0.0 and android.muted, "Android system volume clamps below zero")
	android.queue_free()
	video.queue_free()
	app.queue_free()
	await process_frame
	print("Player volume checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(1 if failures else 0)
