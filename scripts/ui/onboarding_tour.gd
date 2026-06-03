extends CanvasLayer

# First-run onboarding tour. A soft overlay that walks the new player through
# four key surfaces of the main UI in early-era language:
#   1. Studio   — "your team and room, they age with the era"
#   2. New project — "genre, theme, console + focus sliders"
#   3. Development — "stages run, events arrive"
#   4. Release    — "press, marks, sales, milestone"
#
# Behaviour:
#   - One paper-bubble + frame highlight per step. Player can step "Дальше"
#     or "Пропустить тур" at any moment. ESC also skips.
#   - The game is NOT hard-paused — the overlay is mouse-transparent except
#     for its own buttons, so time keeps ticking softly underneath (per PO
#     kickoff: "мягкий overlay, можно закрыть").
#   - On finish or skip — SettingsManager.mark_tutorial_seen() persists the
#     flag so the tour never re-triggers.
#   - If a target Control is missing from the tree (e.g. the release button
#     only exists inside project_modal), we fall back to a screen-area rect
#     so the step still renders and does not crash.
#
# API:
#   var tour := preload("res://scripts/ui/onboarding_tour.gd").new()
#   add_child(tour)
#   tour.start(steps)
#
# Steps schema (Array[Dictionary]):
#   {
#     "target":          Control (preferred, used when in_tree)
#     "fallback_anchor": String  ("center" / "top" / "bottom" / "left" / "right")
#                                 used when target is null or not in the tree
#     "text":            String  body text shown in the bubble
#     "title":           String  optional bold caption (default empty)
#   }


signal tour_finished()

# Sticker-style border + paper inside, matching the global paper+ink skin.
const HIGHLIGHT_PAD: float = 8.0       # extra space around the target rect
const HIGHLIGHT_BORDER_W: float = 2.0  # thickness of the ink frame
const BUBBLE_MAX_WIDTH: float = 420.0
const BUBBLE_GAP: float = 16.0         # vertical gap between target and bubble
const SCREEN_MARGIN: float = 24.0      # margin from window edges

# Layer above modal stack (60..70) — but below debug overlay (100). Tutorial
# should not be eaten by an event modal that fires under it.
const TOUR_LAYER: int = 80

var _steps: Array = []
var _step_idx: int = 0
var _finished: bool = false

# Root Control that holds the scrim + frame + bubble. Rebuilt per step.
var _root: Control = null
var _scrim: ColorRect = null
var _highlight: Control = null  # frame-only, no fill — draws via _draw()
var _bubble: PanelContainer = null
var _bubble_title: Label = null
var _bubble_body: Label = null
var _next_btn: Button = null
var _skip_btn: Button = null


func _ready() -> void:
	layer = TOUR_LAYER
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Let mouse clicks pass through everywhere except our buttons.
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	# Track viewport resize so the bubble reflows on window changes.
	get_viewport().size_changed.connect(_on_viewport_resized)
	set_process_unhandled_input(true)


func start(steps: Array) -> void:
	_steps = steps
	_step_idx = 0
	if _steps.is_empty():
		_finish(false)
		return
	_render_step()


func _render_step() -> void:
	# Clean up the previous step's nodes — every step rebuilds scrim + bubble.
	_clear_step_nodes()
	if _step_idx < 0 or _step_idx >= _steps.size():
		_finish(false)
		return
	var step: Dictionary = _steps[_step_idx]
	var target_rect: Rect2 = _resolve_target_rect(step)
	_build_scrim()
	_build_highlight(target_rect)
	_build_bubble(step, target_rect)
	# Fade-in the whole step.
	_root.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(_root, "modulate:a", 1.0, 0.22)


func _clear_step_nodes() -> void:
	for child in _root.get_children():
		child.queue_free()
	_scrim = null
	_highlight = null
	_bubble = null
	_bubble_title = null
	_bubble_body = null
	_next_btn = null
	_skip_btn = null


func _build_scrim() -> void:
	_scrim = ColorRect.new()
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Ink at 55% — matches kickoff spec, lets paper/studio breathe through.
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.55)
	# Mouse passes through the scrim — the game underneath remains clickable.
	# Only the bubble buttons grab input.
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_scrim)


func _build_highlight(target_rect: Rect2) -> void:
	# Frame-only highlight around the target: a PanelContainer-sized Control
	# with a transparent-fill StyleBoxFlat that only paints the border. The
	# target stays fully visible (no fill, no clip).
	_highlight = Panel.new()
	_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Position with HIGHLIGHT_PAD breathing room on all sides.
	var pad: Vector2 = Vector2(HIGHLIGHT_PAD, HIGHLIGHT_PAD)
	_highlight.position = target_rect.position - pad
	_highlight.size = target_rect.size + pad * 2.0
	# Frame-only stylebox: transparent fill + ink border + rounded corners.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Colors.INK
	sb.border_width_left = int(HIGHLIGHT_BORDER_W)
	sb.border_width_right = int(HIGHLIGHT_BORDER_W)
	sb.border_width_top = int(HIGHLIGHT_BORDER_W)
	sb.border_width_bottom = int(HIGHLIGHT_BORDER_W)
	sb.corner_radius_top_left = Spacing.R_LG
	sb.corner_radius_top_right = Spacing.R_LG
	sb.corner_radius_bottom_left = Spacing.R_LG
	sb.corner_radius_bottom_right = Spacing.R_LG
	_highlight.add_theme_stylebox_override("panel", sb)
	_root.add_child(_highlight)


func _build_bubble(step: Dictionary, target_rect: Rect2) -> void:
	_bubble = PanelContainer.new()
	# Paper sticker — PAPER_2 fill, INK border, R_MD corner.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_LG
	sb.corner_radius_top_right = Spacing.R_LG
	sb.corner_radius_bottom_left = Spacing.R_LG
	sb.corner_radius_bottom_right = Spacing.R_LG
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = Spacing.SPACE_4
	sb.content_margin_bottom = Spacing.SPACE_4
	# Soft sticker shadow — same offset as other paper cards.
	sb.shadow_color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.20)
	sb.shadow_size = 4
	sb.shadow_offset = Spacing.SHADOW_OFFSET
	_bubble.add_theme_stylebox_override("panel", sb)
	# Bubble must be clickable so its buttons receive input.
	_bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	# Size the bubble: max-width clamp; height auto from content.
	_bubble.custom_minimum_size = Vector2(BUBBLE_MAX_WIDTH, 0)
	_root.add_child(_bubble)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", Spacing.SPACE_3)
	_bubble.add_child(vb)

	var title_text: String = String(step.get("title", ""))
	if title_text != "":
		_bubble_title = Label.new()
		_bubble_title.text = title_text
		_bubble_title.theme_type_variation = "h3"
		_bubble_title.add_theme_color_override("font_color", Colors.INK)
		_bubble_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bubble_title.custom_minimum_size = Vector2(BUBBLE_MAX_WIDTH - 32, 0)
		vb.add_child(_bubble_title)

	_bubble_body = Label.new()
	_bubble_body.text = String(step.get("text", ""))
	_bubble_body.theme_type_variation = "body"
	_bubble_body.add_theme_color_override("font_color", Colors.INK)
	_bubble_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble_body.custom_minimum_size = Vector2(BUBBLE_MAX_WIDTH - 32, 0)
	vb.add_child(_bubble_body)

	# Progress + actions row.
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", Spacing.SPACE_3)
	vb.add_child(actions)

	var counter := Label.new()
	counter.text = "%d из %d" % [_step_idx + 1, _steps.size()]
	counter.theme_type_variation = "small"
	counter.add_theme_color_override("font_color", Colors.INK_FAINT)
	counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(counter)

	_skip_btn = Button.new()
	_skip_btn.text = "Пропустить тур"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_skip_btn.pressed.connect(_on_skip_pressed)
	actions.add_child(_skip_btn)

	_next_btn = Button.new()
	# Last step says "Готово" to mark the natural end of the tour.
	var is_last: bool = _step_idx == _steps.size() - 1
	_next_btn.text = "Готово" if is_last else "Дальше →"
	_next_btn.focus_mode = Control.FOCUS_NONE
	_next_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_next_btn.pressed.connect(_on_next_pressed)
	actions.add_child(_next_btn)

	# Position the bubble — call_deferred lets the layout settle so size.y is
	# correct before we measure against the screen.
	call_deferred("_position_bubble", target_rect)


func _position_bubble(target_rect: Rect2) -> void:
	if not is_instance_valid(_bubble):
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	# Prefer "under the target" if there's at least bubble_height + gap of room.
	var bubble_size: Vector2 = _bubble.size
	# Fall back to custom_minimum_size if the bubble has not laid out yet.
	if bubble_size.x <= 1.0:
		bubble_size = _bubble.custom_minimum_size
	if bubble_size.y <= 1.0:
		bubble_size.y = 160.0  # heuristic until the next frame
	var space_below: float = viewport_size.y - (target_rect.position.y + target_rect.size.y) - SCREEN_MARGIN
	var space_above: float = target_rect.position.y - SCREEN_MARGIN
	var pos_y: float = 0.0
	if space_below >= bubble_size.y + BUBBLE_GAP:
		pos_y = target_rect.position.y + target_rect.size.y + BUBBLE_GAP
	elif space_above >= bubble_size.y + BUBBLE_GAP:
		pos_y = target_rect.position.y - bubble_size.y - BUBBLE_GAP
	else:
		# Centre vertically when nothing else fits (very tall targets).
		pos_y = max(SCREEN_MARGIN, (viewport_size.y - bubble_size.y) * 0.5)
	# Horizontal: align bubble centre with target centre, clamped to viewport.
	var target_center_x: float = target_rect.position.x + target_rect.size.x * 0.5
	var pos_x: float = target_center_x - bubble_size.x * 0.5
	pos_x = clamp(pos_x, SCREEN_MARGIN, viewport_size.x - bubble_size.x - SCREEN_MARGIN)
	pos_y = clamp(pos_y, SCREEN_MARGIN, viewport_size.y - bubble_size.y - SCREEN_MARGIN)
	_bubble.position = Vector2(pos_x, pos_y)


# Resolve a target Control + fallback into a screen-space Rect2 we can frame.
# Falls back to a sensible screen region when the target is null / detached.
func _resolve_target_rect(step: Dictionary) -> Rect2:
	var target: Variant = step.get("target", null)
	if target is Control and (target as Control).is_inside_tree():
		var ctrl := target as Control
		var rect: Rect2 = ctrl.get_global_rect()
		# Guard against zero-sized controls that haven't laid out yet.
		if rect.size.x > 4.0 and rect.size.y > 4.0:
			return rect
	return _fallback_rect(String(step.get("fallback_anchor", "center")))


# Anchored fallback rectangles. Used when a target Control is missing — for
# example the release button only exists inside project_modal, which is closed
# during the tour. Keeps the step visible instead of crashing or jumping.
func _fallback_rect(anchor: String) -> Rect2:
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var w: float = vs.x * 0.5
	var h: float = vs.y * 0.5
	var rect_size: Vector2 = Vector2(w, h)
	match anchor:
		"top":
			return Rect2(Vector2(vs.x * 0.5 - w * 0.5, 24), Vector2(w, 96))
		"bottom":
			return Rect2(Vector2(vs.x * 0.5 - w * 0.5, vs.y - 24 - 96), Vector2(w, 96))
		"left":
			return Rect2(Vector2(24, vs.y * 0.5 - h * 0.5), Vector2(160, h))
		"right":
			return Rect2(Vector2(vs.x - 24 - 160, vs.y * 0.5 - h * 0.5), Vector2(160, h))
		"center", _:
			return Rect2((vs - rect_size) * 0.5, rect_size)


func _on_next_pressed() -> void:
	_step_idx += 1
	if _step_idx >= _steps.size():
		_finish(true)
		return
	_render_step()


func _on_skip_pressed() -> void:
	_finish(true)


# ESC also closes the tour. Wired through _unhandled_input so other modal
# layers (event modal, project modal) keep first crack at ESC if they are open.
func _unhandled_input(event: InputEvent) -> void:
	if _finished:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_finish(true)


func _on_viewport_resized() -> void:
	# Re-position the bubble on window resize — the highlight stays anchored
	# to the original target rect, but the bubble may need to flip top/bottom
	# if the window shrank vertically.
	if _finished or _steps.is_empty():
		return
	if _step_idx >= 0 and _step_idx < _steps.size():
		var step: Dictionary = _steps[_step_idx]
		var target_rect: Rect2 = _resolve_target_rect(step)
		_position_bubble(target_rect)


func _finish(persist: bool) -> void:
	if _finished:
		return
	_finished = true
	if persist:
		SettingsManager.mark_tutorial_seen()
	# Fade-out the overlay, then free.
	if is_instance_valid(_root):
		var tw: Tween = create_tween()
		tw.tween_property(_root, "modulate:a", 0.0, 0.18)
		tw.tween_callback(_emit_and_free)
	else:
		_emit_and_free()


func _emit_and_free() -> void:
	tour_finished.emit()
	queue_free()
