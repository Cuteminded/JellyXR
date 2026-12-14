extends RefCounted

const PROGRESS_INTERVAL := 10.0
const TICKS_PER_MS := 10000

var offset_ticks := 0
var _elapsed := 0.0

func stream_opened(session: PlaybackSession) -> void:
	offset_ticks = session.position_ticks if session.method != "DirectPlay" and not session.is_hls() else 0
	_elapsed = 0.0

func offset_ms() -> int:
	return int(offset_ticks / TICKS_PER_MS)

func position_ms(video: VideoBackend) -> int:
	return offset_ms() + video.position_ms()

func prepared(session: PlaybackSession, video: VideoBackend) -> void:
	session.report("Playing", video.paused)

func update(delta: float, session: PlaybackSession, video: VideoBackend) -> void:
	_elapsed += delta
	if _elapsed >= PROGRESS_INTERVAL: progress(session, video)

func progress(session: PlaybackSession, video: VideoBackend) -> void:
	_elapsed = 0.0
	_capture_position(session, video)
	session.report("Progress", video.paused)

func close_decoder(session: PlaybackSession, video: VideoBackend, ready: bool, completed_ms: int = 0) -> void:
	if ready: _capture_position(session, video)
	if completed_ms > 0: session.position_ticks = maxi(session.position_ticks, completed_ms * TICKS_PER_MS)
	video.stop()
	offset_ticks = 0
	_elapsed = 0.0

func stop(session: PlaybackSession, video: VideoBackend, ready: bool, completed_ms: int = 0) -> void:
	close_decoder(session, video, ready, completed_ms)
	await session.finish_reporting()

func _capture_position(session: PlaybackSession, video: VideoBackend) -> void:
	session.position_ticks = offset_ticks + video.position_ms() * TICKS_PER_MS
