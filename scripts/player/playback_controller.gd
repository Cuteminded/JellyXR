extends RefCounted

signal tracks_changed
signal timeline_changed
signal starting(item: Dictionary)
signal status_changed(message: String)
signal prepared(restarted: bool)
signal failed(message: String)

enum PlaybackState { IDLE, PREPARING, PLAYING, PAUSED, RESTARTING, SEEKING, RECOVERING, STOPPING, FAILED }
enum StopReason { STOP, REPLACE, COMPLETED, FAILURE }

var session := PlaybackSession.new()
var reporting := preload("res://scripts/player/playback_reporting.gd").new()
var video: VideoBackend = AndroidVideo.new() if OS.get_name() == "Android" else PcVideo.new()
var decoder_size := Vector2i.ZERO
var pause_on_ready := false
var quality_pending := false
var timeline_elapsed := 0.0
var media_segments := MediaSegments.new()
var subtitles := SubtitleTrack.new()
var operation := 0
var state := PlaybackState.IDLE
var active: bool:
	get: return ready or seeking or state in [PlaybackState.PREPARING, PlaybackState.RECOVERING]
var ready: bool:
	get: return state in [PlaybackState.PLAYING, PlaybackState.PAUSED]
var seeking: bool:
	get: return state in [PlaybackState.RESTARTING, PlaybackState.SEEKING]

func setup(parent: Node, api: JellyfinClient, settings: JellyXRSettings) -> void:
	session.api = api
	session.settings = settings
	session.video_backend = video
	parent.add_child(session)
	parent.add_child(video)
	parent.add_child(subtitles)
	session.failed.connect(failed.emit)
	session.retrying_transcode.connect(_begin_recovery)
	session.reporting_failed.connect(status_changed.emit)
	video.failed.connect(video_failed)
	video.prepared.connect(video_prepared)
	video.pause_requested.connect(_request_pause)

func configure_overlay(overlay: PlayerOverlay) -> void:
	tracks_changed.connect(overlay.quick_access.refresh_tracks)
	overlay.volume_control.volume_changed.connect(video.set_volume)
	overlay.volume_control.mute_requested.connect(video.toggle_mute)
	video.volume_changed.connect(overlay.volume_control.update_volume)
	overlay.volume_control.update_volume(video.volume, video.muted)
	var tracks_menu := overlay.quick_access.tracks_menu
	tracks_menu.state_provider = func(): return {"session": session, "subtitles": subtitles, "busy": not ready}
	tracks_menu.audio_selected.connect(select_audio)
	tracks_menu.subtitle_selected.connect(select_subtitle)
	subtitles.changed.connect(tracks_menu.update_subtitle_status)
	overlay.statistics_provider = func(): return preload("res://scripts/ui/playback_statistics.gd").snapshot(session, video, decoder_size if ready else Vector2i.ZERO)
	overlay.seek_requested.connect(seek_to)

func configure_settings(view: SettingsView) -> void:
	view.original_playback_available = not (active and session.burn_subtitles)
	view.playback_changed.connect(settings_changed)
	view.video_backend = video
	view.subtitles = subtitles
	view.subtitle_timing_enabled = active

func matches(item: Dictionary) -> bool:
	var source := str(item.get("SelectedMediaSourceId", ""))
	return active and session.item.get("Id") == item.get("Id") and (source.is_empty() or source == session.media_source_id)

func start(item: Dictionary, api: JellyfinClient, from_start: bool) -> void:
	operation += 1
	state = PlaybackState.PREPARING
	starting.emit(item)
	media_segments.load_item(api, str(item.Id))
	if from_start:
		item = item.duplicate(true)
		if not item.get("UserData") is Dictionary: item.UserData = {}
		item.UserData.PlaybackPositionTicks = 0
	await session.open(item)

func stream_opened() -> void:
	if seeking: state = PlaybackState.SEEKING
	elif state != PlaybackState.RECOVERING: state = PlaybackState.PREPARING
	decoder_size = Vector2i.ZERO
	reporting.stream_opened(session)

func video_prepared() -> void:
	if state not in [PlaybackState.PREPARING, PlaybackState.SEEKING, PlaybackState.RECOVERING]: return
	var restarted := seeking
	if pause_on_ready and not video.paused: video.toggle_pause()
	pause_on_ready = false
	_sync_pause()
	reporting.prepared(session, video)
	prepared.emit(restarted)
	if quality_pending: _apply_playback_settings.call_deferred()
	tracks_changed.emit()
	timeline_changed.emit()

func _request_pause() -> void:
	if state == PlaybackState.PLAYING: toggle_pause()
	elif active and not ready: pause_on_ready = true

func toggle_pause() -> void:
	if not ready: return
	video.toggle_pause()
	_sync_pause()
	reporting.progress(session, video)
	timeline_changed.emit()

func _sync_pause() -> void:
	state = PlaybackState.PAUSED if video.paused else PlaybackState.PLAYING

func stop(reason: StopReason = StopReason.STOP) -> void:
	operation += 1
	var current := operation
	var was_active := active
	var was_ready := ready
	var completed_ms := duration_ms() if reason == StopReason.COMPLETED else 0
	state = PlaybackState.STOPPING
	session.cancel_pending()
	pause_on_ready = false
	quality_pending = false
	timeline_elapsed = 0.0
	subtitles.clear()
	subtitles.delay_ms = 0
	media_segments.clear()
	if was_active: reporting.stop(session, video, was_ready, completed_ms)
	if reason != StopReason.REPLACE: await session.wait_for_cleanup()
	if current == operation: state = PlaybackState.FAILED if reason == StopReason.FAILURE else PlaybackState.IDLE

func video_failed(message: String) -> void:
	if not active or state == PlaybackState.RESTARTING: return
	if not video.available():
		failed.emit(message)
		return
	status_changed.emit(message)
	await session.retry_transcode()

func _begin_recovery() -> void:
	var was_ready := ready
	if was_ready: pause_on_ready = video.paused
	state = PlaybackState.RECOVERING
	timeline_changed.emit()
	reporting.close_decoder(session, video, was_ready)

func update(delta: float) -> void:
	if not active: return
	timeline_elapsed += delta
	if timeline_elapsed >= 0.25:
		timeline_elapsed = 0.0
		if state not in [PlaybackState.RECOVERING, PlaybackState.RESTARTING] and session.active_playback_mode == "auto" and session.method != "Transcode" \
				and video.active_decode_support() == VideoBackend.DecodeSupport.UNSUPPORTED:
			video_failed("Switching to a hardware-decodable stream.")
			return
		timeline_changed.emit()
	if ready: reporting.update(delta, session, video)

func can_skip(duration: int) -> bool:
	return ready and (duration > 0 or (_seeks_in_decoder() and video.is_seekable()))

func _seeks_in_decoder() -> bool:
	return session.method == "DirectPlay" or session.is_hls()

func skip(amount: int) -> void:
	seek_to(amount, true)

func position_ms() -> int:
	return reporting.position_ms(video)

func buffered_position_ms() -> int:
	var buffered := video.buffered_position_ms() if ready else -1
	return buffered + reporting.offset_ms() if buffered >= 0 else -1

func subtitle_text() -> String:
	return subtitles.text_at(position_ms()) if ready and not subtitles.cues.is_empty() else ""

func duration_ms() -> int:
	var ticks := int(session.source.get("RunTimeTicks", 0))
	if ticks <= 0: ticks = int(session.item.get("RunTimeTicks", 0))
	if ticks > 0: return int(ticks / 10000)
	var duration := video.duration_ms()
	return duration + reporting.offset_ms() if duration > 0 else 0

func active_segment() -> Dictionary:
	if not ready: return {}
	return media_segments.active(position_ms(), duration_ms())

func skip_segment() -> void:
	var segment := active_segment()
	if not segment.is_empty(): seek_to(int(segment.target_ms))

func seek_to(milliseconds: int, relative: bool = false) -> void:
	if not ready: return
	var duration := duration_ms()
	if duration <= 0 and (not relative or not can_skip(duration)): return
	var target := maxi(0, position_ms() + milliseconds if relative else milliseconds)
	if duration > 0: target = mini(target, maxi(0, duration - 1000))
	if _seeks_in_decoder():
		video.seek(target)
		return
	_begin_restart()
	await _open_replacement(session.method == "Transcode", target)

func select_subtitle(index: int) -> void:
	if not ready: return
	var burn := false
	for stream in session.source.get("MediaStreams", []):
		if stream.get("Type", "") == "Subtitle" and int(stream.Index) == index:
			burn = not SubtitleTrack.supported(stream)
	if burn and session.active_playback_mode == "original": return
	var restart := burn or session.burn_subtitles
	if restart: _begin_restart()
	session.subtitle_index = index
	session.burn_subtitles = burn
	if burn:
		subtitles.clear()
		subtitles.index = index
		subtitles.message = "Picture subtitles are burned into the video. Text adjustments do not apply."
		subtitles.changed.emit()
	else:
		subtitles.select(session.api, str(session.item.Id), session.media_source_id, index)
	if restart: await _open_replacement()
	elif ready: reporting.progress(session, video)
	tracks_changed.emit()

func select_audio(index: int) -> void:
	if not ready or index == session.selected_audio_index(): return
	_begin_restart()
	session.audio_index = index
	await _open_replacement()

func settings_changed() -> void:
	if not active: return
	quality_pending = true
	_apply_playback_settings()

func _apply_playback_settings() -> void:
	if not quality_pending or not ready: return
	quality_pending = false
	await select_quality(session.settings.playback_mode, session.settings.transcode_resolution, session.settings.transcode_max_fps)

func select_quality(playback_mode: String, resolution: int, max_fps: int) -> void:
	if not ready: return
	if playback_mode not in JellyXRSettings.PLAYBACK_MODES or not JellyXRSettings.TRANSCODE_PRESETS.has(resolution): return
	if max_fps not in JellyXRSettings.TRANSCODE_MAX_FPS_OPTIONS: return
	if playback_mode == "original" and session.burn_subtitles: return
	var mode_changed := playback_mode != session.active_playback_mode
	var limits_changed := resolution != session.active_transcode_resolution or max_fps != session.active_transcode_max_fps
	session.active_playback_mode = playback_mode
	session.active_transcode_resolution = resolution
	session.active_transcode_max_fps = max_fps
	if not mode_changed and (not limits_changed or session.method != "Transcode"): return
	_begin_restart()
	await _open_replacement(not mode_changed and playback_mode == "auto")

func _begin_restart() -> void:
	pause_on_ready = video.paused
	state = PlaybackState.RESTARTING
	reporting.stop(session, video, true)

func _open_replacement(force_transcode: bool = false, target_ms: int = -1) -> void:
	if state != PlaybackState.RESTARTING: return
	var current := operation
	tracks_changed.emit()
	timeline_changed.emit()
	if target_ms >= 0:
		status_changed.emit("Seeking...")
	if current != operation: return
	if target_ms >= 0: session.position_ticks = target_ms * 10000
	await session.open(session.item, force_transcode, true)
	if current == operation and active: tracks_changed.emit()
