extends SceneTree

func _initialize() -> void:
	call_deferred("capture")

func capture() -> void:
	root.size = ViewingWorld.MENU_SIZE
	var app: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.viewport.get_parent().hide()
	app.playback.session.item = {"Name": "The long way home", "SeriesName": "Example series", "Type": "Episode", "ParentIndexNumber": 1, "IndexNumber": 2}
	app._show_playback()
	app.screen.show()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color("16334b"), Color("bf9874")])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	material.albedo_texture = texture
	app.screen.material_override = material
	app.player_overlay.update_time(1425000, 6780000, true, true)
	app.player_overlay.timeline.update_buffer(2300000, 6780000, true)
	await create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://dist/player-preview.png")
	app.player_overlay._show_tooltip(app.player_overlay.pause_button)
	await RenderingServer.frame_post_draw
	app.player_overlay.viewport.get_texture().get_image().save_png("res://dist/player-controls-preview.png")
	app.player_overlay._hide_tooltip(app.player_overlay.pause_button)
	app.playback.session.source = {"DefaultAudioStreamIndex": 1, "MediaStreams": [{"Type": "Audio", "Index": 1, "DisplayTitle": "English · OPUS · Stereo · Default"}, {"Type": "Audio", "Index": 2, "DisplayTitle": "Dutch · AAC · Stereo"}]}
	app.player_overlay.submenu_buttons["audio"].pressed.emit()
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	app.player_overlay.viewport.get_texture().get_image().save_png("res://dist/player-audio-preview.png")
	app.player_overlay.submenu_buttons["screen_mode"].pressed.emit()
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	app.player_overlay.viewport.get_texture().get_image().save_png("res://dist/quick-screen-mode-preview.png")
	app.player_overlay._show_tooltip(app.player_overlay.submenu_buttons["screen_mode"])
	await RenderingServer.frame_post_draw
	app.player_overlay.viewport.get_texture().get_image().save_png("res://dist/player-submenu-tooltip-preview.png")
	app.player_overlay._hide_tooltip(app.player_overlay.submenu_buttons["screen_mode"])
	app.playback.session.method = "DirectPlay"
	app.playback.session.source = {"Bitrate": 25000000, "MediaStreams": [{"Type": "Video", "Width": 3840, "Height": 2160, "AverageFrameRate": 23.976, "Codec": "hevc"}]}
	app.player_overlay.set_statistics_visible(true)
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	app.player_overlay.viewport.get_texture().get_image().save_png("res://dist/player-statistics-preview.png")
	app.player_overlay.set_photo_mode(true)
	app.player_overlay.set_media({"Name": "Mountain panorama", "Type": "Photo"})
	app.player_overlay.show_menu("screen_mode")
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	app.player_overlay.viewport.get_texture().get_image().save_png("res://dist/photo-screen-mode-preview.png")
	quit()
