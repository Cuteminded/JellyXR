extends SceneTree

class PlatformSession extends PlaybackSession:
	var native_pc := false
	func _uses_native_pc_decoder() -> bool:
		return native_pc

class FixtureDecoder extends VideoBackend:
	func decode_support(stream: Dictionary) -> DecodeSupport:
		if stream.Codec == "hevc": return DecodeSupport.UNSUPPORTED
		if stream.Codec == "av1": return DecodeSupport.HARDWARE
		if stream.Codec == "h264":
			return DecodeSupport.HARDWARE if stream.Height <= 1080 and stream.RealFrameRate <= 30 else DecodeSupport.UNSUPPORTED
		return DecodeSupport.UNKNOWN

class FixtureClient extends JellyfinClient:
	var bodies: Array[Dictionary] = []
	var direct := true
	var transcode_path := "/Videos/fixture/master.m3u8"
	var sources: Array = []

	func request(path: String, _method: HTTPClient.Method = HTTPClient.METHOD_GET, body: Dictionary = {}) -> Dictionary:
		bodies.append(body)
		if not sources.is_empty(): return {"ok": true, "data": {"MediaSources": sources, "PlaySessionId": "versions"}}
		return {"ok": true, "data": {"MediaSources": [{"Id": "fixture-source", "SupportsDirectPlay": direct, "TranscodingUrl": transcode_path, "Bitrate": 24000000}]}}

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	var session := PlatformSession.new()
	root.add_child(session)
	var api := FixtureClient.new()
	api.server = "https://fixture.invalid"
	root.add_child(api)
	session.api = api
	var streams: Array = []
	session.stream_ready.connect(func(url: String, _source: Dictionary, start_ms: int): streams.append([url, start_ms]))
	await session.open({"Id": "fixture", "UserData": {"PlaybackPositionTicks": 300000000}})
	assert(session.method == "DirectPlay" and streams[0][1] == 30000, "Compatible titles keep direct playback and the resume position")
	assert("Static=true" in streams[0][0], "Direct playback uses the original file")
	assert(session.stream_bitrate(streams[0][0]) == 24000000, "Direct playback uses the selected source bitrate")
	api.direct = false
	api.transcode_path = "/Videos/fixture/master.m3u8?VideoBitrate=8000000&AudioBitrate=192000"
	await session.open({"Id": "fixture"}, true)
	assert(session.method == "Transcode" and streams[1][1] == 30000, "HLS resumes at the absolute position in the decoder")
	assert(session.stream_bitrate(streams[1][0]) == 8192000, "Transcoding uses the output bitrate for buffer sizing")
	assert(not api.bodies[1].EnableDirectPlay and api.bodies[1].DeviceProfile.DirectPlayProfiles.is_empty(), "Recovery requests conversion instead of the failed direct stream")
	var automatic_profile := session._device_profile(false)
	assert(automatic_profile.MaxStreamingBitrate == 80000000, "Direct playback retains its original bitrate budget")
	assert(not automatic_profile.DirectPlayProfiles.is_empty(), "Automatic mode still negotiates original-quality direct playback")
	assert(automatic_profile.CodecProfiles.size() == 1, "Transcoding limits do not restrict direct-play codecs")
	var limits: Dictionary = {}
	for condition in automatic_profile.TranscodingProfiles[0].Conditions:
		assert(condition.Condition == "LessThanEqual", "Transcoding uses maximum values rather than fixed dimensions")
		limits[condition.Property] = condition.Value
	assert(limits == {"Width": "1920", "Height": "1080", "VideoFramerate": "30", "VideoBitrate": "12000000"}, "Conversion requests a lower-cost output on PC and Android")
	var retry_profile := session._device_profile(true)
	assert(retry_profile.DirectPlayProfiles.is_empty(), "Decoder recovery disables the failed direct-play path")
	assert(retry_profile.TranscodingProfiles == automatic_profile.TranscodingProfiles, "Decoder recovery retains conversion limits")
	assert(api.bodies[1].DeviceProfile.TranscodingProfiles[0].Conditions == retry_profile.TranscodingProfiles[0].Conditions, "The playback request sends the conversion limits on the current platform")
	await check_playback_choices(session, api, streams)
	await check_transcode_resolutions(session, api, streams)
	await check_media_versions(session, api, streams)
	await check_native_pc_profile(session, api)
	await check_hardware_profile(session, api)
	await check_initial_negotiation(session, api)
	session.queue_free()
	api.queue_free()
	print("Playback profile checks: PASS")
	quit()

func check_initial_negotiation(session: PlaybackSession, api: FixtureClient) -> void:
	var decoder := FixtureDecoder.new()
	session.add_child(decoder)
	session.video_backend = decoder
	var selected := {
		"Id": "chosen", "DefaultAudioStreamIndex": 7, "DefaultSubtitleStreamIndex": 9,
		"SupportsDirectPlay": true, "TranscodingUrl": "/chosen.m3u8",
		"MediaStreams": [
			{"Type": "Video", "Codec": "av1"},
			{"Type": "Audio", "Index": 2, "Codec": "ac3", "IsDefault": true},
			{"Type": "Audio", "Index": 7, "Codec": "aac"},
		]
	}
	api.sources = [{"Id": "first", "MediaStreams": [{"Type": "Video", "Codec": "hevc"}]}, selected]
	var item := {"Id": "film", "MediaSources": api.sources, "SelectedMediaSourceId": "chosen", "UserData": {"PlaybackPositionTicks": 340000000}}
	for mode in ["auto", "original", "transcoded"]:
		session.settings.playback_mode = mode
		api.bodies.clear()
		await session.open(item)
		assert(api.bodies.size() == 1, "Complete version metadata needs one PlaybackInfo request in " + mode)
		var request := api.bodies[0]
		assert(request.MediaSourceId == "chosen" and request.AudioStreamIndex == 7 and request.SubtitleStreamIndex == -1)
		assert(request.StartTimeTicks == 340000000 and request.AllowVideoStreamCopy == (mode != "transcoded"))
		if mode == "original": assert(request.DeviceProfile.TranscodingProfiles[0].AudioCodec == "aac")
	session.settings.playback_mode = "auto"
	selected.MediaStreams[0].Codec = "hevc"
	var partial := {"Id": "chosen", "DefaultAudioStreamIndex": 7}
	api.bodies.clear()
	await session.open({"Id": "film", "MediaSources": [partial], "MediaStreams": selected.MediaStreams})
	assert(api.bodies.size() == 1 and not api.bodies[0].AllowVideoStreamCopy and api.bodies[0].AudioStreamIndex == 7, "Title streams can fill in missing single-version metadata")
	assert(not partial.has("MediaStreams"), "Negotiation leaves cached library metadata untouched")
	api.bodies.clear()
	await session.open(item)
	assert(api.bodies.size() == 1 and not api.bodies[0].AllowVideoStreamCopy and api.bodies[0].AudioStreamIndex == 7, "The first request combines audio preference and decoder limits")
	api.sources = [selected]
	api.bodies.clear()
	await session.open({"Id": "film"})
	assert(api.bodies.size() == 2, "Unknown source, audio, subtitles and hardware support need only one combined retry")
	assert(api.bodies[1].MediaSourceId == "chosen" and api.bodies[1].AudioStreamIndex == 7 and not api.bodies[1].AllowVideoStreamCopy)
	var stale := selected.duplicate(true)
	stale.DefaultAudioStreamIndex = 2
	stale.MediaStreams[0].Codec = "av1"
	api.bodies.clear()
	await session.open({"Id": "film", "MediaSources": [stale]})
	assert(api.bodies.size() == 2 and api.bodies[0].AudioStreamIndex == 2 and api.bodies[1].AudioStreamIndex == 7, "Updated server preferences override stale details")
	assert(session.method == "Transcode" and session.selected_audio_index() == 7)
	session.audio_index = 2
	api.bodies.clear()
	await session.open(session.item, false, true)
	assert(api.bodies.size() == 1 and api.bodies[0].AudioStreamIndex == 2, "A manual track selection overrides the default")
	selected.MediaStreams.remove_at(1)
	selected.MediaStreams[0].Codec = "av1"
	api.bodies.clear()
	await session.open({"Id": "film", "MediaSources": [selected]})
	assert(api.bodies.size() == 1 and not api.bodies[0].has("AudioStreamIndex") and session.method == "DirectPlay", "Single-track files keep direct playback")
	session.video_backend = null
	decoder.queue_free()

func check_hardware_profile(session: PlaybackSession, api: FixtureClient) -> void:
	var decoder := FixtureDecoder.new()
	session.add_child(decoder)
	session.video_backend = decoder
	session.settings.playback_mode = "auto"
	session.settings.transcode_resolution = 2160
	session.settings.transcode_max_fps = 60
	var video_stream := {"Type": "Video", "Codec": "hevc", "Height": 2160, "RealFrameRate": 60}
	var media_source := {"Id": "hardware-fixture", "MediaStreams": [video_stream],
		"SupportsDirectPlay": true, "TranscodingUrl": "/hardware.m3u8"}
	api.sources = [media_source]
	await session.open({"Id": "fixture", "MediaSources": [media_source]})
	var request: Dictionary = api.bodies.back()
	assert(not request.EnableDirectPlay and not request.AllowVideoStreamCopy, "Unsupported video is converted before opening the player")
	session.audio_index = 2
	await session.open(session.item, false, true)
	assert(not api.bodies.back().AllowVideoStreamCopy and session.method == "Transcode", "Changing audio still converts video when the decoder cannot play it")
	var output: Array = request.DeviceProfile.TranscodingProfiles[0].Conditions
	assert(output[1].Value == "1080" and output[2].Value == "30", "Automatic conversion chooses a hardware-decodable output")
	await session.open({"Id": "fixture"})
	assert(not api.bodies.back().AllowVideoStreamCopy, "Server-resolved video is checked when item metadata is missing")
	video_stream.Codec = "av1"
	await session.open({"Id": "fixture", "MediaSources": [media_source]})
	assert(session.method == "DirectPlay" and api.bodies.back().DeviceProfile.DirectPlayProfiles[0].VideoCodec == "av1",
		"Hardware-supported AV1 can be advertised on Android")
	session.video_backend = null
	decoder.queue_free()

func check_native_pc_profile(session: PlatformSession, api: FixtureClient) -> void:
	session.native_pc = true
	session.settings.playback_mode = "auto"
	api.sources = []
	api.direct = true
	await session.open({"Id": "native-video"})
	var request: Dictionary = api.bodies.back()
	var profile: Dictionary = request.DeviceProfile
	assert(session.method == "DirectPlay" and request.EnableDirectPlay, "Native PC Automatic playback tries the original stream")
	assert("av1" in str(profile.DirectPlayProfiles[0].VideoCodec).split(","), "Native PC advertises its AV1 decoder")
	for codec in ["ac3", "eac3", "dts", "truehd", "flac"]:
		assert(codec in str(profile.DirectPlayProfiles[0].AudioCodec).split(","), "Supported native audio does not force video conversion")
	assert(request.MaxStreamingBitrate == 2147483647, "Native PC 8K files are not rejected by the old 80 Mbps cap")
	var range_condition: Dictionary = profile.CodecProfiles[0].Conditions[0]
	assert(range_condition.Condition == "EqualsAny", "Native PC advertises supported SDR and HDR ranges")
	for video_range in ["SDR", "HDR10", "HDR10Plus", "HLG"]:
		assert(video_range in str(range_condition.Value).split("|"), "Supported native HDR is eligible for direct playback")
	assert("DOVI" not in str(range_condition.Value).split("|"), "Pure Dolby Vision is not advertised as supported")
	var recovery := session._device_profile(true)
	assert(recovery.DirectPlayProfiles.is_empty(), "Native decoder recovery still forces conversion")
	assert(recovery.CodecProfiles[0].Conditions[0].Value == "SDR", "Native recovery still requests SDR output")
	assert(recovery.TranscodingProfiles[0].Conditions == profile.TranscodingProfiles[0].Conditions, "Recovery keeps the configured conversion limits")
	session.native_pc = false
	var constrained := session._device_profile(false)
	assert(constrained.MaxStreamingBitrate == 80000000 and constrained.CodecProfiles[0].Conditions[0].Value == "SDR", "Other platform profiles keep their existing limits")
	assert("av1" not in str(constrained.DirectPlayProfiles[0].VideoCodec).split(","), "Native PC codec support does not change the Android profile")

func check_media_versions(session: PlaybackSession, api: FixtureClient, streams: Array) -> void:
	api.sources = [
		{"Id": "first", "SupportsDirectPlay": true, "TranscodingUrl": "/first.m3u8"},
		{"Id": "second", "SupportsDirectPlay": true, "TranscodingUrl": "/second.m3u8"}
	]
	var selected := {"Id": "fixture", "SelectedMediaSourceId": "second", "UserData": {"PlaybackPositionTicks": 450000000}}
	await session.open(selected)
	assert(api.bodies.back().MediaSourceId == "second", "Negotiation requests the selected version")
	assert("MediaSourceId=second" in streams.back()[0] and streams.back()[1] == 45000, "Direct playback resumes the selected version even when it is returned second")
	await session.report("Playing")
	assert(api.bodies.back().MediaSourceId == "second", "Playback reports identify the selected version")
	await session.retry_transcode()
	assert(api.bodies.back().MediaSourceId == "second" and streams.back()[0].contains("/second.m3u8"), "Decoder fallback keeps the selected version")
	session.position_ticks = 900000000
	await session.open(selected, true)
	assert(api.bodies.back().MediaSourceId == "second" and streams.back()[1] == 90000, "Transcoded seeks keep the version and absolute position")
	var errors: Array = []
	session.failed.connect(func(message: String): errors.append(message))
	api.sources.remove_at(1)
	var count := streams.size()
	await session.open(selected)
	assert(streams.size() == count and errors.size() == 1, "A missing version fails instead of playing another version")
	await session.open({"Id": "another-item"})
	assert(not api.bodies.back().has("MediaSourceId") and session.media_source_id == "first", "A new item clears the previous version choice")

func check_playback_choices(session: PlaybackSession, api: FixtureClient, streams: Array) -> void:
	session.settings = JellyXRSettings.new()
	session.settings.playback_mode = "original"
	api.direct = true
	await session.open({"Id": "fixture"})
	assert(session.method == "DirectPlay" and not api.bodies.back().EnableTranscoding, "Original playback disables server conversion")
	assert(api.bodies.back().DeviceProfile.CodecProfiles.is_empty(), "Original playback does not force SDR conversion")
	assert(not api.bodies.back().DeviceProfile.DirectPlayProfiles[0].has("VideoCodec"), "Original playback lets the user try AV1 without conversion")
	var failures: Array[String] = []
	session.failed.connect(func(message: String): failures.append(message))
	var requests_before := api.bodies.size()
	await session.retry_transcode()
	assert(api.bodies.size() == requests_before and failures.size() == 1, "Original playback errors never silently downgrade to transcoding")
	api.direct = false
	var streams_before := streams.size()
	await session.open({"Id": "fixture"})
	assert(streams.size() == streams_before and failures.size() == 2, "Unsupported original playback reports an error instead of opening a converted stream")
	session.settings.playback_mode = "transcoded"
	api.direct = true
	await session.open({"Id": "fixture", "UserData": {"PlaybackPositionTicks": 450000000}})
	assert(session.method == "Transcode" and not api.bodies.back().EnableDirectPlay, "Transcoded playback bypasses a supported original stream")
	assert(not api.bodies.back().AllowVideoStreamCopy, "Transcoded playback requests actual video conversion")
	session.audio_index = 2
	await session.open(session.item, false, true)
	assert(session.method == "Transcode" and not api.bodies.back().AllowVideoStreamCopy, "Audio changes respect explicitly selected video transcoding")
	assert(api.bodies.back().StartTimeTicks == 450000000 and streams.back()[1] == 45000, "Forced HLS conversion preserves the resume position in the decoder")
	session.settings.playback_mode = "original"
	session.position_ticks = 900000000
	await session.open(session.item, true)
	assert(session.method == "Transcode" and api.bodies.back().StartTimeTicks == 900000000, "Seeking keeps the active playback choice even if the next-video preference changes")
	assert(streams.back()[1] == 90000, "Reopened HLS streams retain the requested decoder position")
	api.transcode_path = "/Videos/fixture/stream.mp4?StartTimeTicks=900000000"
	await session.open(session.item, true)
	assert(not session.is_hls() and streams.back()[1] == 0, "Progressive transcoding starts at the server offset without a second decoder seek")
	session.source["TranscodingSubProtocol"] = "hls"
	assert(session.is_hls(), "The advertised HLS protocol is recognized without a playlist extension")

func check_transcode_resolutions(session: PlaybackSession, api: FixtureClient, streams: Array) -> void:
	session.settings.playback_mode = "transcoded"
	session.settings.transcode_max_fps = 50
	api.direct = true
	api.transcode_path = "/Videos/fixture/master.m3u8"
	for sample in [[720, "1280", "720", "6000000"], [1080, "1920", "1080", "12000000"], [1440, "2560", "1440", "20000000"], [2160, "3840", "2160", "40000000"]]:
		session.settings.transcode_resolution = sample[0]
		await session.open({"Id": "fixture", "UserData": {"PlaybackPositionTicks": 450000000}})
		var request: Dictionary = api.bodies.back()
		var expected := {"Width": sample[1], "Height": sample[2], "VideoFramerate": "50", "VideoBitrate": sample[3]}
		var limits := {}
		for condition in request.DeviceProfile.TranscodingProfiles[0].Conditions:
			assert(condition.Condition == "LessThanEqual", "Resolution choices set a maximum and do not force upscaling")
			limits[condition.Property] = condition.Value
		assert(limits == expected, "Forced conversion sends the selected frame rate limit and the resolution's dimensions and bitrate")
		for condition in request.DeviceProfile.CodecProfiles[0].Conditions:
			if expected.has(condition.Property):
				assert(condition.Value == expected[condition.Property], "Codec limits match the selected conversion quality")
		assert(not request.EnableDirectPlay and not request.AllowVideoStreamCopy, "Each resolution forces conversion even for a directly playable source")
		assert(streams.back()[1] == 45000, "Each resolution preserves the HLS resume position")

	session.settings.transcode_resolution = 720
	session.settings.transcode_max_fps = 24
	session.position_ticks = 900000000
	await session.open(session.item, true)
	assert(session.active_transcode_resolution == 2160 and streams.back()[1] == 90000, "Seeking keeps the active 4K quality and requested position")
	assert(session.active_transcode_max_fps == 50, "Seeking keeps the active frame rate limit")
	await session.open({"Id": "fixture"})
	assert(session.active_transcode_resolution == 720, "A new video uses the updated resolution preference")
	assert(session.active_transcode_max_fps == 24, "A new video uses the updated frame rate limit")
	session.settings.playback_mode = "auto"
	session.settings.transcode_resolution = 1440
	session.settings.transcode_max_fps = 60
	api.direct = false
	await session.open({"Id": "fixture"})
	var automatic_request: Dictionary = api.bodies.back()
	var limits: Array = automatic_request.DeviceProfile.TranscodingProfiles[0].Conditions
	assert(session.method == "Transcode" and automatic_request.EnableDirectPlay, "Automatic mode lets Jellyfin choose to transcode")
	assert(limits[0].Value == "2560" and limits[1].Value == "1440", "Automatic negotiation sends the selected 2K conversion limits")
	assert(limits[2].Property == "VideoFramerate" and limits[2].Value == "60", "Automatic negotiation sends the selected frame rate limit")
	assert(automatic_request.DeviceProfile.CodecProfiles[0].Conditions.size() == 1, "Transcoding limits do not affect direct playback")
	api.direct = true
	await session.open({"Id": "fixture"})
	assert(session.method == "DirectPlay", "Automatic mode still plays compatible originals")
	session.settings.transcode_resolution = 720
	session.settings.transcode_max_fps = 30
	await session.retry_transcode()
	var retry_request: Dictionary = api.bodies.back()
	assert(session.method == "Transcode" and not retry_request.AllowVideoStreamCopy, "Automatic recovery forces video conversion")
	assert(retry_request.DeviceProfile.TranscodingProfiles[0].Conditions == limits, "Automatic recovery keeps the resolution and frame rate selected at playback start")
