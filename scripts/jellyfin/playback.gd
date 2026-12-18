class_name PlaybackSession
extends Node

signal failed(message: String)
signal retrying_transcode
signal stream_ready(url: String, source: Dictionary, start_ms: int)
signal reporting_failed(message: String)
signal cleanup_finished

const PC_VIDEO_CODECS := "h264,hevc,av1,vp8,vp9,mpeg2video,mpeg4,vc1,wmv3"
const PC_AUDIO_CODECS := "aac,mp3,opus,vorbis,flac,alac,ac3,eac3,dts,truehd,mp2,pcm_s16le,pcm_s24le,pcm_s32le,pcm_f32le"
const PC_VIDEO_RANGES := "SDR|HDR10|HDR10Plus|HLG|DOVIWithHDR10|DOVIWithHDR10Plus|DOVIWithHLG|DOVIWithSDR"

var api: JellyfinClient
var settings: JellyXRSettings
var video_backend: VideoBackend
var active_playback_mode := "auto"
var active_transcode_resolution := 1080
var active_transcode_max_fps := JellyXRSettings.DEFAULT_TRANSCODE_MAX_FPS
var item: Dictionary = {}
var source: Dictionary = {}
var session_id := ""
var method := "DirectPlay"
var position_ticks := 0
var started := false
var fallback_attempted := false
var media_source_id := ""
var library_id := ""
var library_views: Array = []
var audio_index := -1
var subtitle_index := -1
var burn_subtitles := false
var generation := 0
var _pending_stops := 0
var _encoding_cleanup_pending := false

func open(selected: Dictionary, transcode: bool = false, continuing: bool = false) -> void:
	generation += 1
	var current := generation
	item = selected
	if not transcode and not continuing:
		library_id = ""
		audio_index = -1
		subtitle_index = -1
		burn_subtitles = false
		media_source_id = str(item.get("SelectedMediaSourceId", ""))
		if media_source_id.is_empty() and item.get("MediaSources") is Array and not item.MediaSources.is_empty():
			media_source_id = str(item.MediaSources[0].get("Id", ""))
		position_ticks = int(item.get("UserData", {}).get("PlaybackPositionTicks", 0))
		fallback_attempted = false
		active_playback_mode = settings.playback_mode if settings != null else "auto"
		active_transcode_resolution = settings.transcode_resolution if settings != null else 1080
		active_transcode_max_fps = settings.transcode_max_fps if settings != null else JellyXRSettings.DEFAULT_TRANSCODE_MAX_FPS
	started = false
	_encoding_cleanup_pending = false
	var use_transcode := transcode or burn_subtitles or active_playback_mode == "transcoded"
	var original := active_playback_mode == "original"
	var video_stream := _source_video(_selected_source(continuing))
	if not use_transcode and not original:
		use_transcode = fallback_attempted or _decode_support(video_stream) == VideoBackend.DecodeSupport.UNSUPPORTED
	var profile := _device_profile(use_transcode, original, str(video_stream.get("Codec", "")))
	var remux_audio := audio_index >= 0 and not use_transcode
	if remux_audio: _configure_audio_remux(profile, original, video_stream, _selected_source(continuing))
	if use_transcode and profile.TranscodingProfiles.is_empty():
		failed.emit("This device reported no supported H.264 conversion target for the selected playback limits.")
		return
	var body := {
		"UserId": api.user_id, "StartTimeTicks": position_ticks, "IsPlayback": true,
		"AutoOpenLiveStream": true, "EnableDirectPlay": not use_transcode and audio_index < 0, "EnableDirectStream": not use_transcode and (not original or remux_audio),
		"EnableTranscoding": not original or remux_audio, "AllowVideoStreamCopy": not use_transcode, "AllowAudioStreamCopy": true,
		"DeviceProfile": profile, "MaxStreamingBitrate": profile.MaxStreamingBitrate
	}
	body["SubtitleStreamIndex"] = subtitle_index if burn_subtitles else -1
	if burn_subtitles: body["AlwaysBurnInSubtitleWhenTranscoding"] = true
	if audio_index >= 0: body["AudioStreamIndex"] = audio_index
	if not media_source_id.is_empty(): body["MediaSourceId"] = media_source_id
	var needs_source_selection := media_source_id.is_empty()
	var result := await api.request("/Items/%s/PlaybackInfo" % str(item.Id).uri_encode(), HTTPClient.METHOD_POST, body)
	if current != generation: return
	if not result.ok:
		failed.emit(result.error)
		return
	if result.data.get("MediaSources", []).is_empty():
		failed.emit("Jellyfin could not provide a video stream. Check your account's playback permissions.")
		return
	source = {}
	for candidate in result.data.MediaSources:
		if media_source_id.is_empty() or str(candidate.get("Id", "")) == media_source_id:
			source = candidate
			break
	if source.is_empty():
		failed.emit("The selected version is no longer available. Reopen the item and choose another version.")
		return
	media_source_id = str(source.Id)
	var initial_audio := selected_audio_index()
	if audio_index < 0 and initial_audio >= 0 and _audio_streams().size() > 1:
		audio_index = initial_audio
		await open(item, transcode, true)
		return
	var resolved_video := _source_video(source)
	if not use_transcode and not original and resolved_video != video_stream \
			and _decode_support(resolved_video) == VideoBackend.DecodeSupport.UNSUPPORTED:
		await open(item, true, true)
		return
	if video_backend != null and not use_transcode and not original and video_stream.is_empty() \
			and not str(resolved_video.get("Codec", "")).is_empty():
		await open(item, false, true)
		return
	if needs_source_selection and source.get("DefaultSubtitleStreamIndex") != null and int(source.DefaultSubtitleStreamIndex) >= 0:
		await open(item, transcode, true)
		return
	session_id = result.data.get("PlaySessionId", "")
	var url: String
	var start_ms := int(position_ticks / 10000)
	if original and not remux_audio and not source.get("SupportsDirectPlay", false):
		failed.emit("Jellyfin cannot provide the original video. Choose Transcoded in Settings > Playback.")
		return
	if source.get("SupportsDirectPlay", false) and not use_transcode and audio_index < 0:
		method = "DirectPlay"
		url = api.server + "/Videos/%s/stream" % str(item.Id).uri_encode() + api.query({"Static": "true", "MediaSourceId": source.Id})
	else:
		method = "Transcode"
		var path: String = source.get("TranscodingUrl", "")
		if path.is_empty():
			failed.emit("Jellyfin needs to convert this video but did not provide a stream.")
			return
		if remux_audio:
			path = _audio_remux_path(path, original)
			if path.is_empty():
				failed.emit("Jellyfin requires conversion for this stream. Audio switching without conversion is unavailable.")
				return
		if not use_transcode and (source.get("SupportsDirectStream", false) or _copies_video(path)):
			method = "DirectStream"
		url = api.stream_url(path)
		if url.is_empty():
			failed.emit("The server returned an unsupported stream address.")
			return
		if not is_hls(): start_ms = 0
	if library_id.is_empty() and settings != null and settings.has_library_playback_defaults() \
			and not VideoProjection.has_vr180_name(source, item) \
			and Stereo.detected_mode(source) < 0 and VideoProjection.detect(source) == VideoProjection.Mode.SCREEN:
		var resolved_library := await resolve_library(_library_item_id(), ["movies", "tvshows"])
		if current != generation: return
		library_id = resolved_library
	_encoding_cleanup_pending = method != "DirectPlay" and not session_id.is_empty()
	stream_ready.emit(url, source, start_ms)

func _library_item_id() -> String:
	var detail: Dictionary = item.get("ExtraReturnItem", item)
	for key in ["MovieParentId", "SeriesId"]:
		var parent_id: Variant = detail.get(key)
		if parent_id is String and not parent_id.is_empty(): return parent_id
	return str(detail.get("Id", ""))

func resolve_library(item_id: String, grouped_types: Array) -> String:
	var current := generation
	var result := await api.ancestors(item_id)
	if current != generation or not result.ok or not result.data is Array: return ""
	var containing_library := ""
	for ancestor in result.data:
		if ancestor.get("Type") in ["CollectionFolder", "UserView"]:
			containing_library = str(ancestor.get("Id", ""))
			break
	if library_views.any(func(view: Dictionary): return view.get("Id") == containing_library):
		return containing_library
	for view in library_views:
		if view.get("Type") != "UserView" or view.get("CollectionType", "") not in grouped_types: continue
		var view_id := str(view.get("Id", ""))
		var preferences := settings.library_preferences(view_id)
		if preferences.stereo == Stereo.Mode.MONO and preferences.projection == VideoProjection.Mode.SCREEN: continue
		var contains := await api.library_contains(view_id, item_id)
		if current != generation: return ""
		if contains: return view_id
	return containing_library

func stream_bitrate(url: String) -> int:
	if method == "Transcode":
		var bitrate := 0
		for pair in url.get_slice("?", 1).split("&", false):
			if pair.get_slice("=", 0).to_lower() in ["videobitrate", "audiobitrate"]:
				bitrate += maxi(0, int(pair.get_slice("=", 1).uri_decode()))
		return bitrate
	var bitrate := int(str(source.get("Bitrate", 0)))
	return bitrate if bitrate > 0 else maxi(0, int(str(_source_video(source).get("BitRate", 0))))

func is_hls() -> bool:
	if method == "DirectPlay": return false
	var protocol := str(source.get("TranscodingSubProtocol", "")).to_lower()
	var path := str(source.get("TranscodingUrl", "")).get_slice("?", 0).to_lower()
	return protocol == "hls" or path.ends_with(".m3u8")

func _audio_streams() -> Array:
	return source.get("MediaStreams", []).filter(func(stream: Dictionary): return stream.get("Type") == "Audio")

func selected_audio_index() -> int:
	if audio_index >= 0: return audio_index
	var streams := _audio_streams()
	var preferred: Variant = source.get("DefaultAudioStreamIndex")
	for stream in streams:
		if preferred != null and int(stream.get("Index", -1)) == int(preferred): return int(preferred)
	for stream in streams:
		if stream.get("IsDefault", false): return int(stream.get("Index", -1))
	return int(streams[0].get("Index", -1)) if not streams.is_empty() else -1

func _selected_source(continuing: bool) -> Dictionary:
	if continuing and not source.is_empty(): return source
	var candidates: Variant = item.get("MediaSources")
	if candidates is Array:
		for candidate in candidates:
			if str(candidate.get("Id", "")) == media_source_id: return candidate
	return {}

func _source_video(candidate: Dictionary) -> Dictionary:
	var streams: Variant = candidate.get("MediaStreams")
	if streams is Array:
		for stream in streams:
			if stream.get("Type") == "Video": return stream
	return {}

func _decode_support(stream: Dictionary) -> VideoBackend.DecodeSupport:
	if video_backend == null or stream.is_empty(): return VideoBackend.DecodeSupport.UNKNOWN
	return video_backend.decode_support(stream)

func _transcode_limits() -> Dictionary:
	var preset: Dictionary = JellyXRSettings.TRANSCODE_PRESETS.get(active_transcode_resolution, JellyXRSettings.TRANSCODE_PRESETS[1080])
	var requested := {"width": preset.width, "height": preset.height, "fps": active_transcode_max_fps, "bitrate": preset.bitrate}
	if active_playback_mode != "auto" or video_backend == null: return requested
	var unverified := {}
	for height in [2160, 1440, 1080, 720]:
		if height > active_transcode_resolution: continue
		var candidate: Dictionary = JellyXRSettings.TRANSCODE_PRESETS[height]
		for fps in [active_transcode_max_fps, 30, 24]:
			if fps > active_transcode_max_fps: continue
			var stream := {"Codec": "h264", "Profile": "High", "BitDepth": 8,
				"Width": candidate.width, "Height": height, "RealFrameRate": fps}
			var support := _decode_support(stream)
			var limits := {"width": candidate.width, "height": height, "fps": fps, "bitrate": candidate.bitrate}
			if support == VideoBackend.DecodeSupport.HARDWARE: return limits
			if support == VideoBackend.DecodeSupport.UNKNOWN and unverified.is_empty(): unverified = limits
	return unverified

func _device_profile(transcode: bool, original: bool = false, selected_codec: String = "") -> Dictionary:
	var native_pc := _uses_native_pc_decoder()
	var direct_profile := {"Container": "mp4,m4v,mkv,webm", "Type": "Video"}
	if not original:
		if video_backend == null:
			direct_profile["VideoCodec"] = PC_VIDEO_CODECS if native_pc else "h264,hevc,vp9"
		elif not selected_codec.is_empty():
			direct_profile["VideoCodec"] = selected_codec
		direct_profile["AudioCodec"] = PC_AUDIO_CODECS if native_pc else "aac,mp3,opus,vorbis"
	var transcoding_profile := {"Container": "ts", "Type": "Video", "VideoCodec": "h264", "AudioCodec": "aac", "Protocol": "hls", "Context": "Streaming", "MaxAudioChannels": "2", "MinSegments": 2, "BreakOnNonKeyFrames": true}
	var codec_conditions := [{"Condition": "Equals", "Property": "VideoRangeType", "Value": "SDR", "IsRequired": true}]
	if native_pc and not transcode:
		codec_conditions = [{"Condition": "EqualsAny", "Property": "VideoRangeType", "Value": PC_VIDEO_RANGES, "IsRequired": true}]
	var preset := _transcode_limits()
	transcoding_profile["Conditions"] = []
	if not preset.is_empty():
		for limit in [["Width", preset.width], ["Height", preset.height], ["VideoFramerate", preset.fps], ["VideoBitrate", preset.bitrate]]:
			transcoding_profile.Conditions.append({"Condition": "LessThanEqual", "Property": limit[0], "Value": str(limit[1]), "IsRequired": true})
	if transcode: codec_conditions.append_array(transcoding_profile.Conditions)
	return {
		"Name": ("jellyXR original " if original else ("jellyXR native " if native_pc else "jellyXR SDR ")) + OS.get_name(),
		"MaxStreamingBitrate": 2147483647 if original or native_pc else 80000000,
		"DirectPlayProfiles": [] if transcode else [direct_profile],
		"TranscodingProfiles": [] if original or preset.is_empty() else [transcoding_profile],
		"CodecProfiles": [] if original else [{"Type": "Video", "Conditions": codec_conditions}],
		"SubtitleProfiles": [{"Format": "vtt", "Method": "External"}, {"Format": "pgssub", "Method": "Encode"}, {"Format": "dvdsub", "Method": "Encode"}, {"Format": "dvbsub", "Method": "Encode"}]
	}

func _uses_native_pc_decoder() -> bool:
	return OS.get_name() in ["Windows", "Linux"] and ClassDB.class_exists("JellyXRMpv")

func _configure_audio_remux(profile: Dictionary, original: bool, video_stream: Dictionary, selected_source: Dictionary) -> void:
	var audio_codecs := PC_AUDIO_CODECS if _uses_native_pc_decoder() else "aac,mp3,opus,vorbis"
	if original:
		for stream in selected_source.get("MediaStreams", []):
			if stream.get("Type") == "Audio" and int(stream.get("Index", -1)) == audio_index:
				audio_codecs = str(stream.get("Codec", ""))
	profile.CodecProfiles = []
	profile.MaxStreamingBitrate = 2147483647
	profile.TranscodingProfiles = [{
		"Container": "mp4", "Type": "Video", "Protocol": "hls", "Context": "Streaming",
		"VideoCodec": str(video_stream.get("Codec", PC_VIDEO_CODECS)), "AudioCodec": audio_codecs,
		"MinSegments": 2, "BreakOnNonKeyFrames": true
	}]

func _audio_remux_path(path: String, copy_audio: bool) -> String:
	var parameters := PackedStringArray()
	for pair in path.get_slice("?", 1).split("&", false):
		var key := pair.get_slice("=", 0).uri_decode().to_lower()
		var value := pair.get_slice("=", 1).uri_decode().to_lower()
		if key == "allowvideostreamcopy" or (copy_audio and key == "allowaudiostreamcopy"):
			if value == "false": return ""
		if key == "videocodec" or (copy_audio and key == "audiocodec"): continue
		parameters.append(pair)
	parameters.append("VideoCodec=copy")
	if copy_audio: parameters.append("AudioCodec=copy")
	return path.get_slice("?", 0) + "?" + "&".join(parameters)

func retry_transcode() -> void:
	if active_playback_mode == "original":
		failed.emit("The original video failed to play. Choose Transcoded in Settings > Playback.")
		return
	if fallback_attempted or method == "Transcode":
		failed.emit("Playback failed after Jellyfin tried to convert the video. Check the server's transcoding settings and logs.")
		return
	fallback_attempted = true
	var current := generation
	retrying_transcode.emit()
	await finish_reporting()
	if current == generation: await open(item, true, true)

func finish_reporting() -> void:
	_pending_stops += 1
	await report("Stopped")
	_pending_stops -= 1
	if _pending_stops == 0: cleanup_finished.emit()

func wait_for_cleanup() -> void:
	while _pending_stops > 0: await cleanup_finished

func report(event: String, paused: bool = false) -> void:
	if session_id.is_empty(): return
	if event == "Playing": started = true
	if event != "Stopped":
		if started: await _send_report(event, paused)
		return
	if not started and not _encoding_cleanup_pending: return
	var was_started := started
	started = false
	_encoding_cleanup_pending = false
	var client := api
	var server := client.server
	var user := client.user_id
	var cleanup_path := ""
	if method != "DirectPlay":
		cleanup_path = "/Videos/ActiveEncodings" + client.query({"DeviceId": client.device_id, "PlaySessionId": session_id})
	if was_started: await _send_report(event, paused)
	if not cleanup_path.is_empty() and client.server == server and client.user_id == user:
		await client.request(cleanup_path, HTTPClient.METHOD_DELETE)

func _send_report(event: String, paused: bool) -> void:
	var current := generation
	var path := "/Sessions/Playing" + ("/" + event if event != "Playing" else "")
	var body := _report_body(paused)
	var result := await api.request(path, HTTPClient.METHOD_POST, body)
	if not result.ok:
		var message := "Jellyfin playback report (%s) failed: %s" % [event, result.get("error", "Unknown error.")]
		push_warning(message)
		if current == generation and session_id == body.PlaySessionId: reporting_failed.emit(message)

func _report_body(paused: bool) -> Dictionary:
	var body := {
		"ItemId": item.Id, "MediaSourceId": source.Id, "PlaySessionId": session_id,
		"PositionTicks": position_ticks, "IsPaused": paused, "CanSeek": true,
		"PlayMethod": method, "SubtitleStreamIndex": subtitle_index
	}
	var selected_audio := selected_audio_index()
	if selected_audio >= 0: body["AudioStreamIndex"] = selected_audio
	return body

func cancel_pending() -> void:
	generation += 1

func _copies_video(path: String) -> bool:
	for pair in path.get_slice("?", 1).split("&"):
		if pair.get_slice("=", 0).to_lower() == "videocodec":
			return pair.get_slice("=", 1).uri_decode().to_lower() == "copy"
	return false
