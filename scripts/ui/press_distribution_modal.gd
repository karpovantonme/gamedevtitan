class_name PressDistributionModal
extends ModalBase

# "Distribute promo copies" modal shown before releasing a game.
# Opened from phase_0_ui._on_release_pressed — after the player clicks
# "Выпустить игру", before ReleaseManager.release(project) runs.
#
# Mechanics:
#   - Each era grants a fixed number of promo copies (see COPIES_PER_ERA).
#   - Player assigns copies to critics via checkbox or drag-and-drop.
#   - "Подтвердить" emits confirmed(promo_recipients).
#   - "Пропустить" performs a random distribution.
#   - ModalBase handles ESC + scrim click (dismiss without recipients == skip).
#
# Drag-and-drop layout:
#   - Left column — stack of DraggableCopy nodes (one per copy).
#   - Each critic row is a drop zone — drop a copy to assign it.
#   - Reverse: the "−" button (or dragging the critic row header) returns the
#     copy to the stack.
#   - "+/−" buttons remain as an alternative input.
#   - "Распределить автоматически" — top-tier first, then genre_affinity.
#   - Checkboxes stay in sync via _sync_from_assignments.
#
# Integration: phase_0_ui listens to confirmed(recipients) and then runs release.

signal confirmed(promo_recipients: Array)

# Promo copies per era.
const COPIES_PER_ERA: Dictionary = {
	"era_dawn": 3,
	"era_8bit": 5,
	"era_16bit": 8,
}
const COPIES_DEFAULT: int = 3

var _era_id: String = ""
var _copies_total: int = COPIES_DEFAULT
var _checkboxes: Dictionary = {}     # critic_id -> CheckBox
var _critics_data: Array = []
var _selected_count: int = 0
# Franchise id, used to bump goodwill when confirming.
var _franchise_id: String = ""

# Drag-and-drop state.
# Copies still available to assign (not in the stack and not bound to a check).
var _available_copies: int = 0
# critic_id -> number of copies currently assigned via DnD.
var _publication_assignments: Dictionary = {}
# Array of DraggableCopy nodes (one per copy in _copies_total).
var _copy_nodes: Array[DraggableCopy] = []
# critic_id -> drop-zone row node.
var _drop_rows: Dictionary = {}
# VBoxContainer that holds the copy stack.
var _stack_container: VBoxContainer
# "Distribute automatically" button.
var _auto_btn: Button
# Current game genre (used for affinity sorting).
var _genre_id: String = ""

var _scrim: ColorRect
var _title_label: Label
var _copies_label: Label
var _confirm_btn: Button
var _skip_btn: Button
var _critics_list: VBoxContainer


func _ready() -> void:
	super._ready()
	_attach_full_rect()
	_build_layout()


func _build_layout() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.45)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	_install_scrim_click(_scrim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wrap)

	# Main HBox — left stack + right card with critics.
	var outer_hbox := HBoxContainer.new()
	outer_hbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	outer_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(outer_hbox)

	# --- Left column: copy stack ---
	var stack_panel := PanelContainer.new()
	stack_panel.theme_type_variation = "CardLg"
	stack_panel.custom_minimum_size = Vector2(90, 0)
	stack_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	outer_hbox.add_child(stack_panel)

	var stack_vbox := VBoxContainer.new()
	stack_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	stack_panel.add_child(stack_vbox)

	var stack_title := Label.new()
	stack_title.theme_type_variation = "small"
	stack_title.text = "Копии"
	stack_title.add_theme_color_override("font_color", Colors.INK_SOFT)
	stack_vbox.add_child(stack_title)

	_stack_container = VBoxContainer.new()
	_stack_container.add_theme_constant_override("separation", Spacing.SPACE_1)
	_stack_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack_vbox.add_child(_stack_container)

	# Stack drop zone — to drag copies back from a critic to the stack.
	_stack_container.set_drag_forwarding(_stack_drag_data_fwd, _stack_can_drop_fwd, _stack_drop_fwd)

	# --- Right column: main card ---
	var card := PanelContainer.new()
	card.theme_type_variation = "CardLg"
	card.custom_minimum_size = Vector2(520, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	outer_hbox.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(vbox)

	# Title.
	_title_label = Label.new()
	_title_label.theme_type_variation = "h2"
	_title_label.text = "Распределить промо-копии"
	vbox.add_child(_title_label)

	var desc_lbl := Label.new()
	desc_lbl.theme_type_variation = "body"
	desc_lbl.text = "Критики, получившие копию, гарантированно напишут рецензию. Правильный жанр для архетипа даёт бонус к оценке. Перетаскивайте копии из стека слева или используйте кнопки +/−."
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(desc_lbl)

	# Copies counter.
	_copies_label = Label.new()
	_copies_label.theme_type_variation = "mono"
	vbox.add_child(_copies_label)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	# Critics list.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 200)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_critics_list = VBoxContainer.new()
	_critics_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	scroll.add_child(_critics_list)

	var sep2 := HSeparator.new()
	vbox.add_child(sep2)

	# Buttons.
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(btn_row)

	# "Distribute automatically" button.
	_auto_btn = Button.new()
	_auto_btn.text = "Авто-распределить"
	_auto_btn.focus_mode = Control.FOCUS_NONE
	_auto_btn.pressed.connect(_on_auto_distribute_pressed)
	btn_row.add_child(_auto_btn)

	_skip_btn = Button.new()
	_skip_btn.text = "Пропустить (случайно)"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.pressed.connect(_on_skip_pressed)
	btn_row.add_child(_skip_btn)

	_confirm_btn = Button.new()
	_confirm_btn.text = "Подтвердить"
	_confirm_btn.theme_type_variation = "Primary"
	_confirm_btn.focus_mode = Control.FOCUS_NONE
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	btn_row.add_child(_confirm_btn)


# Populate the modal with project data.
# franchise_id is optional — needed to bump goodwill on confirm.
# genre_id is optional — needed for affinity-based auto-distribution.
func populate(era_id: String, franchise_id: String = "", genre_id: String = "") -> void:
	_era_id = era_id
	_franchise_id = franchise_id
	_genre_id = genre_id
	_copies_total = int(COPIES_PER_ERA.get(era_id, COPIES_DEFAULT))
	_selected_count = 0
	_available_copies = _copies_total
	_publication_assignments.clear()
	_checkboxes.clear()

	_update_copies_label()
	_rebuild_critics_list()
	_rebuild_copy_stack()


func _rebuild_critics_list() -> void:
	for child in _critics_list.get_children():
		child.queue_free()
	_checkboxes.clear()
	_drop_rows.clear()

	CriticsManager.ensure_generated()
	_critics_data = GameState.critics

	for critic in _critics_data:
		var cid: String = String(critic.get("id", ""))
		var row := _build_critic_row(critic)
		_critics_list.add_child(row)


func _build_critic_row(critic: Dictionary) -> Control:
	var cid: String = String(critic.get("id", ""))

	# Row wrapper is the drop zone.
	var drop_zone := _DropZoneRow.new()
	drop_zone.critic_id = cid
	drop_zone.modal_ref = self
	drop_zone.add_theme_constant_override("separation", Spacing.SPACE_2)
	_drop_rows[cid] = drop_zone

	# Checkbox row.
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	drop_zone.add_child(hbox)

	var cb := CheckBox.new()
	cb.focus_mode = Control.FOCUS_NONE
	cb.toggled.connect(_on_checkbox_toggled.bind(cid))
	hbox.add_child(cb)
	_checkboxes[cid] = cb

	var info_vbox := VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(info_vbox)

	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h3"
	name_lbl.text = String(critic.get("name", "?"))
	info_vbox.add_child(name_lbl)

	var archetype_lbl := Label.new()
	archetype_lbl.theme_type_variation = "small"
	archetype_lbl.text = "%s · mood=%d · sev=%.2f" % [
		String(critic.get("archetype", "")),
		int(critic.get("mood", 50)),
		float(critic.get("severity", 1.0))
	]
	archetype_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	info_vbox.add_child(archetype_lbl)

	# Counter + ± buttons on the right.
	var counter_hbox := HBoxContainer.new()
	counter_hbox.add_theme_constant_override("separation", 4)
	hbox.add_child(counter_hbox)

	var minus_btn := Button.new()
	minus_btn.text = "−"
	minus_btn.flat = true
	minus_btn.focus_mode = Control.FOCUS_NONE
	minus_btn.custom_minimum_size = Vector2(24, 24)
	minus_btn.pressed.connect(_on_minus_pressed.bind(cid))
	counter_hbox.add_child(minus_btn)

	var count_lbl := Label.new()
	count_lbl.theme_type_variation = "mono"
	count_lbl.text = "0"
	count_lbl.custom_minimum_size = Vector2(20, 0)
	count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count_lbl.name = "CountLabel"
	counter_hbox.add_child(count_lbl)

	var plus_btn := Button.new()
	plus_btn.text = "+"
	plus_btn.flat = true
	plus_btn.focus_mode = Control.FOCUS_NONE
	plus_btn.custom_minimum_size = Vector2(24, 24)
	plus_btn.pressed.connect(_on_plus_pressed.bind(cid))
	counter_hbox.add_child(plus_btn)

	return drop_zone


# --- Copy stack ---
func _rebuild_copy_stack() -> void:
	for child in _stack_container.get_children():
		child.queue_free()
	_copy_nodes.clear()

	for i in range(_copies_total):
		var dc := DraggableCopy.new()
		dc.copy_index = i
		dc.era_id = _era_id
		dc.game_title = _get_current_game_title()
		dc.genre_color = _get_genre_color()
		dc.is_assigned = false
		_stack_container.add_child(dc)
		_copy_nodes.append(dc)


func _get_current_game_title() -> String:
	# Dictionary.get takes (key, default); Object.get takes (key) only.
	# Project is a RefCounted with a typed `title: String` field, so we read it
	# directly and only fall back to the dict-shaped path when current_project
	# happens to be a raw Dictionary (legacy callers).
	var proj_raw: Variant = GameState.current_project
	if proj_raw == null:
		return "GAME"
	if proj_raw is Dictionary:
		return String((proj_raw as Dictionary).get("title", "GAME")).left(10)
	if proj_raw is Project:
		var title: String = (proj_raw as Project).title
		if title == "":
			return "GAME"
		return title.left(10)
	return "GAME"


func _get_genre_color() -> Color:
	# Simple hash-based genre colour.
	var colors_palette: Array[Color] = [
		Color(0.4, 0.6, 0.85),   # RPG blue
		Color(0.85, 0.4, 0.4),   # Action red
		Color(0.4, 0.8, 0.5),    # Adventure green
		Color(0.85, 0.7, 0.3),   # Strategy gold
		Color(0.6, 0.4, 0.85),   # Puzzle violet
	]
	if _genre_id == "":
		return colors_palette[0]
	var idx: int = _genre_id.hash() % colors_palette.size()
	if idx < 0:
		idx = -idx
	return colors_palette[idx]


# --- Drop-zone callbacks (called from _DropZoneRow) ---
func _on_drop_on_critic(critic_id: String) -> void:
	if _available_copies <= 0:
		return
	_available_copies -= 1
	_publication_assignments[critic_id] = _publication_assignments.get(critic_id, 0) + 1
	# Sync the checkbox (first copy assigned = checkbox checked).
	_sync_checkbox_from_assignment(critic_id)
	_refresh_row_visual(critic_id)
	_refresh_stack_visual()
	_update_copies_label()
	_update_checkbox_disabled_states()
	_animate_copy_into_critic(critic_id)


# --- +/- buttons ---
func _on_plus_pressed(cid: String) -> void:
	if _available_copies <= 0:
		return
	_available_copies -= 1
	_publication_assignments[cid] = _publication_assignments.get(cid, 0) + 1
	_sync_checkbox_from_assignment(cid)
	_refresh_row_visual(cid)
	_refresh_stack_visual()
	_update_copies_label()
	_update_checkbox_disabled_states()


func _on_minus_pressed(cid: String) -> void:
	var cur: int = _publication_assignments.get(cid, 0)
	if cur <= 0:
		return
	_available_copies += 1
	_publication_assignments[cid] = cur - 1
	_sync_checkbox_from_assignment(cid)
	_refresh_row_visual(cid)
	_refresh_stack_visual()
	_update_copies_label()
	_update_checkbox_disabled_states()


# --- Sync helpers ---
func _sync_checkbox_from_assignment(cid: String) -> void:
	var cb: CheckBox = _checkboxes.get(cid)
	if cb == null:
		return
	var assigned: int = _publication_assignments.get(cid, 0)
	cb.set_pressed_no_signal(assigned > 0)
	# Recount _selected_count across all checkboxes.
	_selected_count = 0
	for k in _checkboxes:
		if (_checkboxes[k] as CheckBox).button_pressed:
			_selected_count += 1


func _refresh_row_visual(cid: String) -> void:
	var drop_zone = _drop_rows.get(cid)
	if drop_zone == null:
		return
	var count_lbl: Label = drop_zone.find_child("CountLabel", true, false) as Label
	if count_lbl == null:
		return
	var n: int = _publication_assignments.get(cid, 0)
	count_lbl.text = str(n)
	# Highlight the row when at least one copy is assigned.
	drop_zone.has_copy_assigned = (n > 0)


func _refresh_stack_visual() -> void:
	# Mark DraggableCopy nodes: the first _available_copies are free, the rest
	# (_copies_total - _available_copies) are assigned (greyed out).
	var assigned_count: int = _copies_total - _available_copies
	for i in range(_copy_nodes.size()):
		var dc: DraggableCopy = _copy_nodes[i]
		if not is_instance_valid(dc):
			continue
		dc.is_assigned = (i < assigned_count)


# --- Stack drop zone (reverse drag from a critic back to the stack) ---
func _stack_drag_data_fwd(_at: Vector2) -> Variant:
	return null


func _stack_can_drop_fwd(_at: Vector2, data: Variant) -> bool:
	if not data is Dictionary:
		return false
	return data.get("type", "") == "press_copy_return"


func _stack_drop_fwd(_at: Vector2, data: Variant) -> void:
	if not data is Dictionary:
		return
	if data.get("type", "") != "press_copy_return":
		return
	var cid: String = String(data.get("critic_id", ""))
	if cid == "":
		return
	var cur: int = _publication_assignments.get(cid, 0)
	if cur <= 0:
		return
	_available_copies += 1
	_publication_assignments[cid] = cur - 1
	_sync_checkbox_from_assignment(cid)
	_refresh_row_visual(cid)
	_refresh_stack_visual()
	_update_copies_label()
	_update_checkbox_disabled_states()


# --- "Box flies into the critic row" animation ---
func _animate_copy_into_critic(critic_id: String) -> void:
	# Resolve the visual positions in global coordinates.
	var drop_zone = _drop_rows.get(critic_id)
	if drop_zone == null or not is_instance_valid(drop_zone):
		return

	# Last assigned copy (last is_assigned == true entry).
	var last_dc: DraggableCopy = null
	for i in range(_copy_nodes.size() - 1, -1, -1):
		var dc: DraggableCopy = _copy_nodes[i]
		if is_instance_valid(dc) and dc.is_assigned:
			last_dc = dc
			break
	if last_dc == null:
		return

	var from_pos: Vector2 = last_dc.global_position
	var to_pos: Vector2 = drop_zone.global_position + drop_zone.size * 0.5

	# Ghost для анимации.
	var ghost := ColorRect.new()
	ghost.color = Colors.MUSTARD
	ghost.color.a = 0.8
	ghost.size = Vector2(36, 44)
	ghost.global_position = from_pos
	ghost.z_index = 200
	add_child(ghost)

	var tw := create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ghost, "global_position", to_pos - Vector2(18, 22), 0.28)
	tw.parallel().tween_property(ghost, "rotation_degrees", randf_range(-8.0, 8.0), 0.28)
	tw.tween_property(ghost, "scale", Vector2(0.1, 0.1), 0.12)
	tw.parallel().tween_property(ghost, "modulate:a", 0.0, 0.12)
	tw.tween_callback(ghost.queue_free)


# --- Auto-distribution ---
func _on_auto_distribute_pressed() -> void:
	# Reset current DnD assignments.
	_available_copies = _copies_total
	_publication_assignments.clear()
	# Reset checkboxes.
	for cid in _checkboxes:
		(_checkboxes[cid] as CheckBox).set_pressed_no_signal(false)
	_selected_count = 0

	# Sort critics: top-tier ("enthusiast" archetype + genre_affinity) first.
	var sorted: Array = _critics_data.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var score_a: float = _affinity_score(a)
		var score_b: float = _affinity_score(b)
		return score_a > score_b
	)

	# Hand out one copy at a time to the top critics until copies run out.
	var i: int = 0
	while _available_copies > 0 and i < sorted.size():
		var cid: String = String(sorted[i].get("id", ""))
		if cid != "":
			_available_copies -= 1
			_publication_assignments[cid] = _publication_assignments.get(cid, 0) + 1
			_sync_checkbox_from_assignment(cid)
			_refresh_row_visual(cid)
		i += 1

	_refresh_stack_visual()
	_update_copies_label()
	_update_checkbox_disabled_states()


func _affinity_score(critic: Dictionary) -> float:
	var archetype: String = String(critic.get("archetype", ""))
	var base: float = 1.0
	# enthusiast → бонус (они пишут позитивнее).
	if archetype == "enthusiast":
		base += 0.5
	elif archetype == "cynical_veteran":
		base -= 0.2
	# Genre affinity для текущего жанра.
	var bias: float = float(critic.get("genre_bias", {}).get(_genre_id, 1.0))
	return base * bias


# --- Original checkbox logic ---
func _on_checkbox_toggled(pressed: bool, cid: String) -> void:
	if pressed:
		if _available_copies <= 0 and _publication_assignments.get(cid, 0) == 0:
			# Limit hit — bounce back.
			var cb: CheckBox = _checkboxes.get(cid)
			if cb != null:
				cb.set_pressed_no_signal(false)
			return
		if _publication_assignments.get(cid, 0) == 0:
			# Checkbox включается — это эквивалент +1 копии через DnD.
			_available_copies -= 1
			_publication_assignments[cid] = 1
			_selected_count += 1
		# If already assigned via DnD, the checkbox just reflects state.
	else:
		var prev: int = _publication_assignments.get(cid, 0)
		if prev > 0:
			_available_copies += 1
			_publication_assignments[cid] = 0
			_selected_count = max(0, _selected_count - 1)
		else:
			_selected_count = max(0, _selected_count - 1)

	_refresh_row_visual(cid)
	_refresh_stack_visual()
	_update_copies_label()
	_update_checkbox_disabled_states()


func _update_checkbox_disabled_states() -> void:
	for cid in _checkboxes:
		var cb: CheckBox = _checkboxes[cid]
		if cb == null:
			continue
		# Disable unchecked checkboxes once the cap is hit.
		var can_assign: bool = _available_copies > 0
		if not cb.button_pressed:
			cb.disabled = not can_assign


func _update_copies_label() -> void:
	if _copies_label == null:
		return
	var used: int = _copies_total - _available_copies
	_copies_label.text = "Промо-копий: %d / %d использовано" % [used, _copies_total]


func _on_confirm_pressed() -> void:
	var recipients: Array[String] = []
	# Gather from DnD assignments (a critic may receive multiple copies).
	for cid in _publication_assignments:
		if _publication_assignments[cid] > 0:
			recipients.append(cid)
	# Fallback: include checked critics in case DnD was not used.
	for cid in _checkboxes:
		var cb: CheckBox = _checkboxes.get(cid)
		if cb != null and cb.button_pressed and not (cid in recipients):
			recipients.append(cid)
	# Goodwill is ALWAYS applied — including on the very first release.
	# Sequels key goodwill on franchise_id; first releases key it on "".
	_apply_promo_goodwill(recipients)
	confirmed.emit(recipients)
	_dismiss()


# Apply goodwill changes when the promo distribution is confirmed.
# Critics who received a promo aligned with their favourite genre gain
# +2 goodwill. Critics skipped by the player lose 1 goodwill.
#
# For sequels (franchise_id != ""), goodwill is bound to that franchise.
# For first releases (franchise_id == ""), goodwill accumulates under the ""
# key (studio-level reputation with the press, seeded from the first game).
func _apply_promo_goodwill(recipients: Array) -> void:
	# Sequel: use franchise data. First release: fall back to _genre_id.
	var goodwill_key: String = _franchise_id  # "" for first release, franchise_id for sequel
	var genre_for_bias: String = _genre_id
	if _franchise_id != "" and not GameState.franchises.get(_franchise_id, {}).is_empty():
		genre_for_bias = String(GameState.franchises[_franchise_id].get("genre_id", _genre_id))
	for critic in _critics_data:
		var cid: String = String(critic.get("id", ""))
		var received_promo: bool = cid in recipients
		if received_promo:
			# +2 goodwill если genre_bias > 1.0 для жанра игры (жанр совпадает с предпочтением).
			var bias: float = float(critic.get("genre_bias", {}).get(genre_for_bias, 1.0))
			if bias > 1.0:
				CriticsManager.modify_goodwill(cid, goodwill_key, 2)
		else:
			# -1 goodwill за игнор (пропустили критика — он обиделся).
			CriticsManager.modify_goodwill(cid, goodwill_key, -1)


func _on_skip_pressed() -> void:
	# Random distribution — pick _copies_total critics at random.
	var all_ids: Array[String] = []
	for critic in _critics_data:
		all_ids.append(String(critic.get("id", "")))
	all_ids.shuffle()
	var recipients: Array[String] = all_ids.slice(0, min(_copies_total, all_ids.size()))
	confirmed.emit(recipients)
	_dismiss()


# ESC без подтверждения → случайное распределение (не блокируем релиз).
func _handle_escape() -> void:
	_on_skip_pressed()


# Pop-in анимация (как EventModal).
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_BASE)


# ===========================================================================
# Inner Drop Zone Row class — critic row accepts the drag payload.
# ===========================================================================
class _DropZoneRow extends HBoxContainer:
	var critic_id: String = ""
	var modal_ref: PressDistributionModal = null
	var has_copy_assigned: bool = false : set = _set_has_copy_assigned

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _set_has_copy_assigned(val: bool) -> void:
		has_copy_assigned = val
		queue_redraw()

	# Highlight the drop zone while a drag hovers over it.
	func _draw() -> void:
		if has_copy_assigned:
			var r := Rect2(Vector2.ZERO, size)
			var highlight: Color = Colors.MUSTARD
			highlight.a = 0.18
			draw_rect(r, highlight, true)
			highlight.a = 0.6
			draw_rect(r, highlight, false, 1.5)

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		if not data is Dictionary:
			return false
		return data.get("type", "") == "press_copy"

	func _drop_data(_at: Vector2, data: Variant) -> void:
		if not data is Dictionary:
			return
		if data.get("type", "") != "press_copy":
			return
		if modal_ref == null or not is_instance_valid(modal_ref):
			return
		modal_ref._on_drop_on_critic(critic_id)

	# Reverse drag — drag from a critic row back to the stack.
	func _get_drag_data(_at: Vector2) -> Variant:
		if modal_ref == null:
			return null
		var assigned: int = modal_ref._publication_assignments.get(critic_id, 0)
		if assigned <= 0:
			return null
		# Ghost.
		var ghost := Label.new()
		ghost.text = "↩"
		ghost.add_theme_font_size_override("font_size", 24)
		set_drag_preview(ghost)
		return {"type": "press_copy_return", "critic_id": critic_id}
