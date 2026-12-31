extends VBoxContainer

signal selected(user: Dictionary)

const TILE_SIZE := Vector2(164, 184)
const AVATAR_SIZE := 110

var artwork := ArtworkLoader.new()
var scroll := ScrollContainer.new()
var grid := GridContainer.new()

func _ready() -> void:
	add_child(artwork)
	add_theme_constant_override("separation", Widgets.style.group_gap)
	var heading := Widgets.label("Choose a user", self, Widgets.style.form_title_size)
	heading.custom_minimum_size.y = 76
	heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.custom_minimum_size.y = TILE_SIZE.y * 2 + Widgets.style.user_gap
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	grid.add_theme_constant_override("h_separation", Widgets.style.user_gap)
	grid.add_theme_constant_override("v_separation", Widgets.style.user_gap)
	grid.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	scroll.add_child(grid)
	scroll.resized.connect(_fit_columns)

func populate(api: JellyfinClient, users: Array) -> void:
	artwork.api = api
	for user in users:
		_add_user(user)
	_fit_columns()

func _fit_columns() -> void:
	var available := scroll.size.x - scroll.get_v_scroll_bar().get_combined_minimum_size().x
	grid.columns = maxi(1, floori((available + Widgets.style.user_gap) / (TILE_SIZE.x + Widgets.style.user_gap)))

func _add_user(user: Dictionary) -> void:
	var username: String = user.Name
	var button := Widgets.button("", selected.emit.bind(user), grid)
	button.custom_minimum_size = TILE_SIZE
	button.accessibility_name = username
	button.tooltip_text = username
	button.theme_type_variation = &"UserTile"
	var content := VBoxContainer.new()
	content.mouse_filter = MOUSE_FILTER_IGNORE
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", Widgets.style.list_gap)
	button.add_child(content)
	content.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 8)
	_add_avatar(content, user, button.get_index())
	var caption := Widgets.label(username, content, Widgets.style.description_size)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption.clip_text = true

func _add_avatar(parent: Control, user: Dictionary, index: int) -> void:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2.ONE * AVATAR_SIZE
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.mouse_filter = MOUSE_FILTER_IGNORE
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	frame.add_theme_stylebox_override("panel", Widgets.style.avatar(index, AVATAR_SIZE))
	parent.add_child(frame)
	var initial := Widgets.label(user.Name.left(1).to_upper(), frame, Widgets.style.avatar_size)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var avatar := TextureRect.new()
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	avatar.mouse_filter = MOUSE_FILTER_IGNORE
	avatar.draw.connect(func(): initial.visible = avatar.texture == null)
	frame.add_child(avatar)
	artwork.fetch_public_user(avatar, user)
