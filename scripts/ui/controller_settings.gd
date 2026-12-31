class_name ControllerSettings
extends VBoxContainer

signal changed

const ChoicePopup = preload("res://scripts/ui/choice_popup.gd")

var bindings: ControllerBindings
var controller_profiles: Dictionary[String, ControllerBindings] = {}
var render_models: Object
var model_ids: Dictionary[String, RID] = {}
var models_changed := true
var draft := ControllerBindings.new()
var profile_drafts: Dictionary[String, ControllerBindings] = {}
var profiles: Dictionary[String, String] = {}
var binding_buttons: Dictionary = {}
var action_buttons: Dictionary = {}
var hand_views: Dictionary[String, ControllerMappingHand] = {}
var hands: BoxContainer
var hint: Label
var footer: HBoxContainer
var editor: ChoicePopup
var reset_button: Button
var apply_button: Button
var selected_key := ""
var save_failed := false

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	draft.overrides = bindings.overrides.duplicate()
	for profile in controller_profiles:
		var profile_draft := ControllerBindings.new(profile)
		profile_draft.overrides = controller_profiles[profile].overrides.duplicate()
		profile_drafts[profile] = profile_draft
	add_theme_constant_override("separation", Widgets.style.control_gap)
	if render_models == null and Engine.has_singleton("OpenXRRenderModelExtension"):
		render_models = Engine.get_singleton("OpenXRRenderModelExtension")
	if render_models != null:
		for event in ["render_model_added", "render_model_removed", "render_model_top_level_path_changed"]:
			render_models.connect(event, _models_changed)
	hint = Widgets.label("No controllers detected", self, Widgets.style.hint_size)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Widgets.style.hint)
	hands = BoxContainer.new()
	hands.add_theme_constant_override("separation", Widgets.style.column_gap)
	add_child(hands)
	_build_editor()
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(spacer)
	_build_footer()
	footer.hide()
	resized.connect(_adapt_layout)
	visibility_changed.connect(_close_if_hidden)
	_adapt_layout()
	if is_visible_in_tree(): _update_hands()

func _process(_delta: float) -> void:
	if is_visible_in_tree(): _update_hands()

func _models_changed(_id: RID) -> void:
	models_changed = true

func _update_hands() -> void:
	var left := ControllerBindings.active_profile(&"left_hand")
	var right := ControllerBindings.active_profile(&"right_hand")
	if not models_changed and left == profiles.get("left_hand") and right == profiles.get("right_hand"): return
	models_changed = false
	var available := {}
	if render_models != null and render_models.is_active():
		for id in render_models.render_model_get_all():
			available[render_models.render_model_get_top_level_path(id)] = id
	_update_hand("left_hand", left, available.get("/user/hand/left", RID()))
	_update_hand("right_hand", right, available.get("/user/hand/right", RID()))
	footer.visible = not hand_views.is_empty()
	hint.visible = hand_views.is_empty()
	refresh()

func _update_hand(hand: String, profile: String, id: RID) -> void:
	if profiles.get(hand) == profile and model_ids.get(hand) == id: return
	profiles[hand] = profile
	model_ids[hand] = id
	if hand_views.has(hand):
		var view := hand_views[hand]
		for key in view.binding_buttons: binding_buttons.erase(key)
		hand_views.erase(hand)
		var column := view.get_parent()
		hands.remove_child(column)
		column.queue_free()
		if selected_key.begins_with(hand + "/"): _close_editor()
	if not ControllerBindings.is_controller_profile(profile): return
	var scene := ControllerDiagramModel.snapshot(render_models, id) if id.is_valid() else null
	_build_hand(hand, scene, profile_drafts.get(profile, draft))

func _build_hand(hand: String, scene: Node3D, hand_bindings: ControllerBindings) -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hands.add_child(column)
	if hand == "left_hand": hands.move_child(column, 0)
	var label := Widgets.label("Left controller" if hand == "left_hand" else "Right controller", column)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if hand == "right_hand" else HORIZONTAL_ALIGNMENT_LEFT
	var view := ControllerMappingHand.new()
	view.hand = hand
	view.model_scene = scene
	view.bindings = hand_bindings
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.button_selected.connect(_select_button)
	column.add_child(view)
	hand_views[hand] = view
	binding_buttons.merge(view.binding_buttons)

func _build_editor() -> void:
	editor = ChoicePopup.new(ControllerBindings.ACTIONS)
	editor.selected.connect(_assign)
	editor.closed.connect(_close_editor)
	add_child(editor)
	action_buttons = editor.buttons

func _build_footer() -> void:
	footer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", Widgets.style.row_gap)
	add_child(footer)
	reset_button = Widgets.button("Reset to defaults", _reset, footer)
	apply_button = Widgets.button("Apply changes", _apply, footer)
	apply_button.theme_type_variation = &"AccentButton"

func _adapt_layout() -> void:
	hands.vertical = size.x < 780

func _select_button(key: String) -> void:
	selected_key = key
	var right := key.begins_with("right_hand/")
	var view := hand_views[key.get_slice("/", 0)]
	var title := "%s controller\n%s" % ["Right" if right else "Left", view.bindings.buttons()[key]]
	editor.show_choices(title, view.bindings.action_for(key))
	refresh()

func _close_editor() -> void:
	var previous_key := selected_key
	selected_key = ""
	editor.hide()
	refresh()
	if is_visible_in_tree() and binding_buttons.has(previous_key):
		binding_buttons[previous_key].grab_focus()

func _close_if_hidden() -> void:
	if editor != null and not is_visible_in_tree(): _close_editor()

func _assign(action: String) -> void:
	if selected_key.is_empty(): return
	var view := hand_views[selected_key.get_slice("/", 0)]
	view.bindings.assign(selected_key, action)
	_close_editor()

func _reset() -> void:
	for view in hand_views.values():
		for key in view.bindings.buttons():
			if key.begins_with(view.hand + "/"):
				view.bindings.overrides.erase(key)
	_close_editor()

func _apply() -> void:
	bindings.overrides = draft.overrides.duplicate()
	for profile in profile_drafts:
		controller_profiles[profile].overrides = profile_drafts[profile].overrides.duplicate()
	_close_editor()
	changed.emit()

func show_save_result(result: Error) -> void:
	save_failed = result != OK
	refresh()

func refresh() -> void:
	for view in hand_views.values():
		view.selected_key = selected_key
		view.refresh()
	var dirty := draft.overrides != bindings.overrides
	for profile in profile_drafts:
		dirty = dirty or profile_drafts[profile].overrides != controller_profiles[profile].overrides
	apply_button.disabled = not dirty and not save_failed
