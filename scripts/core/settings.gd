class_name JellyXRSettings
extends RefCounted

const PATH := "user://settings.cfg"
const DEFAULT_THEME := "default"
const UI_THEMES := {DEFAULT_THEME: "Default", "twilight": "Twilight"}
const SCREEN_HEIGHT_ORIGIN := -0.2
const SCREEN_KEYS := ["width", "distance", "height", "curvature"]
const FIXED_SCREEN_MODES := ["fit", "zoom", "stretch"]
const ROOMS := ["Theatre", "Cinema", "Living Room"]
const ENVIRONMENTS := ["Void", "Passthrough"] + ROOMS
const PLAYBACK_MODES := ["auto", "original", "transcoded"]
const DEFAULT_TRANSCODE_MAX_FPS := 30
const TRANSCODE_MAX_FPS_OPTIONS := [24, 25, 30, 50, 60]
const TRANSCODE_PRESETS := {
	720: {"label": "720p", "width": 1280, "height": 720, "bitrate": 6000000},
	1080: {"label": "1080p", "width": 1920, "height": 1080, "bitrate": 12000000},
	1440: {"label": "1440p", "width": 2560, "height": 1440, "bitrate": 20000000},
	2160: {"label": "4K", "width": 3840, "height": 2160, "bitrate": 40000000}
}
const LIBRARY_SORT_OPTIONS := [
	["Name", "SortName"], ["Random", "Random"],
	["Community rating", "CommunityRating"], ["Critics rating", "CriticRating"],
	["Date added", "DateCreated"], ["Date played", "DatePlayed"],
	["Parental rating", "OfficialRating"], ["Play count", "PlayCount"],
	["Release date", "PremiereDate"], ["Runtime", "Runtime"]
]
const LIBRARY_DEFAULTS := {
	"stereo": Stereo.Mode.MONO,
	"projection": VideoProjection.Mode.SCREEN,
	"hidden": false
}
var width := 3.6
var distance := 3.0
var height := 0.0
var curvature := 0.0
var fixed_screen_mode := "fit"
var environment := "Void"
var room_lighting := 100.0
var screen_lighting := 0.0
var follow_screen := false
var desktop_preview := true
var menu_sounds := true
var ui_theme := DEFAULT_THEME
var server := ""
var device_id := ""
var library_sort_by := "SortName"
var library_sort_order := "Ascending"
var _library_preferences: Dictionary = {}
var playback_mode := "auto"
var transcode_resolution := 1080
var transcode_max_fps := DEFAULT_TRANSCODE_MAX_FPS
var subtitle_size := 48
var subtitle_color := "White"
var subtitle_height := 0.18
var controller_bindings := ControllerBindings.new()
var controller_profiles: Dictionary[String, ControllerBindings] = {}

func _init() -> void:
	for profile in ControllerBindings.PROFILES:
		controller_profiles[profile] = ControllerBindings.new(profile)

func load_settings(path: String = PATH) -> void:
	var config := ConfigFile.new()
	config.load(path)
	_apply_config(config)
	if device_id.is_empty():
		device_id = Crypto.new().generate_random_bytes(16).hex_encode()
		save(path)

func _apply_config(config: ConfigFile) -> void:
	controller_bindings.load_config(config)
	for bindings in controller_profiles.values():
		bindings.load_config(config)
	width = clampf(config.get_value("screen", "width", width), 1.5, 7.0)
	distance = clampf(config.get_value("screen", "distance", distance), 1.5, 8.0)
	if config.has_section_key("screen", "height"):
		var saved_height := float(config.get_value("screen", "height"))
		var saved_origin := float(config.get_value("screen", "height_origin", 0.0))
		height = clampf(saved_height + saved_origin - SCREEN_HEIGHT_ORIGIN, -2.0, 2.0)
	curvature = clampf(config.get_value("screen", "curvature", curvature), 0.0, 1.2)
	fixed_screen_mode = str(config.get_value("screen", "fixed_screen_mode", "fit"))
	if fixed_screen_mode not in FIXED_SCREEN_MODES: fixed_screen_mode = "fit"
	follow_screen = config.get_value("screen", "follow_screen", false) == true
	environment = str(config.get_value("screen", "environment", "Void"))
	if environment not in ENVIRONMENTS: environment = "Void"
	room_lighting = clampf(config.get_value("screen", "room_lighting", 100.0), 0.0, 100.0)
	screen_lighting = clampf(config.get_value("screen", "screen_lighting", 0.0), 0.0, 100.0)
	desktop_preview = config.get_value("app", "desktop_preview", true) == true
	menu_sounds = config.get_value("app", "menu_sounds", true) == true
	ui_theme = str(config.get_value("app", "theme", DEFAULT_THEME))
	if not UI_THEMES.has(ui_theme): ui_theme = DEFAULT_THEME
	server = config.get_value("connection", "server", "")
	device_id = config.get_value("connection", "device_id", "")
	library_sort_by = str(config.get_value("library", "sort_by", "SortName"))
	if not LIBRARY_SORT_OPTIONS.any(func(option: Array): return option[1] == library_sort_by):
		library_sort_by = "SortName"
	library_sort_order = str(config.get_value("library", "sort_order", "Ascending"))
	if library_sort_order not in ["Ascending", "Descending"]:
		library_sort_order = "Ascending"
	_library_preferences = {}
	var saved_libraries: Variant = config.get_value("library", "preferences", {})
	if saved_libraries is Dictionary:
		for id in saved_libraries:
			if id is String and saved_libraries[id] is Dictionary:
				set_library_preferences(id, saved_libraries[id])
	playback_mode = str(config.get_value("playback", "mode", "auto"))
	if playback_mode not in PLAYBACK_MODES: playback_mode = "auto"
	transcode_resolution = int(config.get_value("playback", "transcode_resolution", 1080))
	if not TRANSCODE_PRESETS.has(transcode_resolution): transcode_resolution = 1080
	transcode_max_fps = int(config.get_value("playback", "transcode_max_fps", DEFAULT_TRANSCODE_MAX_FPS))
	if transcode_max_fps not in TRANSCODE_MAX_FPS_OPTIONS:
		transcode_max_fps = DEFAULT_TRANSCODE_MAX_FPS
	subtitle_size = clampi(int(config.get_value("subtitles", "size", 48)), 28, 80)
	subtitle_color = str(config.get_value("subtitles", "color", "White"))
	if subtitle_color not in ["White", "Yellow", "Green"]: subtitle_color = "White"
	subtitle_height = clampf(float(config.get_value("subtitles", "height", 0.18)), 0.1, 0.8)

func screen_height_offset() -> float:
	return height + SCREEN_HEIGHT_ORIGIN

func has_fixed_screen() -> bool:
	return environment in ROOMS

func library_preferences(id: String) -> Dictionary:
	return _library_preferences.get(id, LIBRARY_DEFAULTS).duplicate()

func set_library_preferences(id: String, preferences: Dictionary) -> void:
	if id.is_empty(): return
	var values := LIBRARY_DEFAULTS.duplicate()
	var stereo: Variant = preferences.get("stereo")
	var projection: Variant = preferences.get("projection")
	if stereo is int and stereo in Stereo.Mode.values(): values.stereo = stereo
	if projection is int and projection in VideoProjection.Mode.values(): values.projection = projection
	values.hidden = preferences.get("hidden") == true
	if values == LIBRARY_DEFAULTS:
		_library_preferences.erase(id)
	else:
		_library_preferences[id] = values

func has_library_playback_defaults() -> bool:
	for preferences in _library_preferences.values():
		if preferences.stereo != Stereo.Mode.MONO or preferences.projection != VideoProjection.Mode.SCREEN:
			return true
	return false

func reset_screen() -> void:
	var defaults := JellyXRSettings.new()
	for key in SCREEN_KEYS:
		set(key, defaults.get(key))

func reset_preferences(path: String = PATH) -> Error:
	var previous := _config()
	var defaults := JellyXRSettings.new()
	defaults.server = server
	defaults.device_id = device_id
	_apply_config(defaults._config())
	var result := save(path)
	if result != OK: _apply_config(previous)
	return result

func save(path: String = PATH) -> Error:
	return _config().save(path)

func _config() -> ConfigFile:
	var config := ConfigFile.new()
	controller_bindings.save_config(config)
	for bindings in controller_profiles.values():
		bindings.save_config(config)
	for key in SCREEN_KEYS:
		config.set_value("screen", key, get(key))
	config.set_value("screen", "height_origin", SCREEN_HEIGHT_ORIGIN)
	config.set_value("screen", "fixed_screen_mode", fixed_screen_mode)
	config.set_value("screen", "environment", environment)
	config.set_value("screen", "room_lighting", room_lighting)
	config.set_value("screen", "screen_lighting", screen_lighting)
	config.set_value("screen", "follow_screen", follow_screen)
	config.set_value("app", "desktop_preview", desktop_preview)
	config.set_value("app", "menu_sounds", menu_sounds)
	config.set_value("app", "theme", ui_theme)
	config.set_value("connection", "server", server)
	config.set_value("connection", "device_id", device_id)
	config.set_value("library", "sort_by", library_sort_by)
	config.set_value("library", "sort_order", library_sort_order)
	config.set_value("library", "preferences", _library_preferences)
	config.set_value("playback", "mode", playback_mode)
	config.set_value("playback", "transcode_resolution", transcode_resolution)
	config.set_value("playback", "transcode_max_fps", transcode_max_fps)
	config.set_value("subtitles", "size", subtitle_size)
	config.set_value("subtitles", "color", subtitle_color)
	config.set_value("subtitles", "height", subtitle_height)
	return config

