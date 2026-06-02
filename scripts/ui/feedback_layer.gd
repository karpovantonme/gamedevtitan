extends CanvasLayer

# FeedbackLayer — autoload "Feedback".
# Adds visual feedback that did not fit in phase_0_ui: era toasts and morale
# milestone toasts.
#
# Does NOT duplicate:
#   - pulse chip + floating delta (live in phase_0_ui._pulse_chip + _spawn_floating_delta)
#   - money/rep/hype/fan signal handlers (already in phase_0_ui)
#   - unlock_acquired toast (already in phase_0_ui._on_unlock_acquired)
#   - release sparkle (already in studio_room._play_release_celebration)
#   - audio (already in audio.gd)
#   - onboarding toasts (already in phase_0_ui)
#
# Public API:
#   Feedback.toast(text, kind)   — show a toast. kind: "info"/"good"/"bad"/"era"/"warning"/"trend"
#   Feedback.set_chip_refs(refs) — accept chip refs from phase_0_ui (reserved
#                                  for future cross-layer integration; pulse
#                                  currently lives in phase_0_ui).
#
# Signal subscriptions in _ready:
#   TimeManager.tick         -> _on_week_tick (era polling)
#   GameState.morale_changed -> _on_morale_changed (high/low milestone toasts)

# --- Constants ---

# Toast geometry — same position as phase_0_ui._build_toast_stack.
const TOAST_OFFSET_TOP:  float = 76.0   # directly under the HUD bar
const TOAST_WIDTH:       float = 480.0
const TOAST_DURATION:    float = 3.0    # seconds before fade-out
const TOAST_MAX_STACK:   int   = 2      # max simultaneous toasts (ours, not counting phase_0_ui)
const TOAST_DEBOUNCE_MS: int   = 500    # debounce identical text

# Morale thresholds for milestone toasts.
const MORALE_HIGH_THRESHOLD: float = 90.0
const MORALE_LOW_THRESHOLD:  float = 20.0
# Cooldown between repeat milestone toasts for the same employee (in weeks).
const MORALE_MILESTONE_COOLDOWN_WEEKS: int = 8

# --- State ---

var _toast_stack: VBoxContainer
var _toasts: Array[Control] = []
var _last_toast_text: String = ""
var _last_toast_ms:   int   = 0

# Era tracking — detect era changes for the toast. phase_0_ui already triggers
# EraWash + sound; this layer adds only the textual toast.
var _last_era_id: String = ""

# Morale milestones: emp_id -> {high_last_week, low_last_week}.
# Prevents spam when morale hovers near a threshold.
var _morale_milestone_state: Dictionary = {}

# chip refs from phase_0_ui (reserved; pulse currently lives there).
var _chip_refs: Dictionary = {}

# Last shown media-event id, for deduplication.
var _last_media_event_id: String = ""


# ===========================================================================
# Autoload lifecycle
# ===========================================================================

func _ready() -> void:
	# CanvasLayer on top of all UI — layer 10, above the standard 0..5 range.
	layer = 10
	_build_toast_stack()

	# Subscribe with autoload guards so headless smoke tests stay safe.
	if Engine.has_singleton("TimeManager") or TimeManager != null:
		TimeManager.tick.connect(_on_week_tick)
	if Engine.has_singleton("GameState") or GameState != null:
		GameState.morale_changed.connect(_on_morale_changed)

	# MediaMultipliers is registered as an autoload after AntigravityContent.
	if Engine.has_singleton("MediaMultipliers") or MediaMultipliers != null:
		MediaMultipliers.media_event_started.connect(_on_media_event_started)
		MediaMultipliers.decade_trend_changed.connect(_on_decade_trend_changed)


# ===========================================================================
# Public API
# ===========================================================================

# Show a toast. kind: "info" / "good" / "bad" / "era" / "warning" / "trend".
func toast(text: String, kind: String = "info") -> void:
	_show_toast(text, kind)


# Accept chip refs from phase_0_ui. Currently a no-op because pulse is owned
# by phase_0_ui — reserved for future cross-layer use.
func set_chip_refs(refs: Dictionary) -> void:
	_chip_refs = refs


# ===========================================================================
# Signal handlers
# ===========================================================================

# Weekly tick — detect era change and add a textual toast. phase_0_ui already
# fires EraWash + sound; this is only the "Новая эпоха: X" line.
func _on_week_tick(_week: int) -> void:
	var era: Dictionary = EraManager.current_era()
	var era_id: String  = String(era.get("id", ""))
	if era_id == "":
		return
	# First tick — initialise without toasting the starting era.
	if _last_era_id == "":
		_last_era_id = era_id
		return
	if era_id != _last_era_id:
		var era_name: String = String(era.get("name", era_id))
		_show_toast("Новая эпоха: %s" % era_name, "era")
		_last_era_id = era_id


# Employee morale changed — check the milestone thresholds (>=90 / <=20).
# phase_0_ui already toasts/pulses on absf(delta) >= 10; this layer only
# toasts when morale CROSSES a threshold, not every tick.
func _on_morale_changed(employee: Employee, _delta: float, _reason: String) -> void:
	if employee == null:
		return
	var emp_id: String  = employee.id
	var morale: float   = employee.morale
	var cur_week: int   = TimeManager.current_week

	# Initialise the record for a new employee.
	if not _morale_milestone_state.has(emp_id):
		_morale_milestone_state[emp_id] = {"high_last_week": -999, "low_last_week": -999}

	var state: Dictionary = _morale_milestone_state[emp_id]

	# High morale milestone: morale >= 90.
	if morale >= MORALE_HIGH_THRESHOLD:
		var last_high: int = int(state.get("high_last_week", -999))
		if (cur_week - last_high) >= MORALE_MILESTONE_COOLDOWN_WEEKS:
			_show_toast("%s — высокий боевой дух" % employee.employee_name, "good")
			state["high_last_week"] = cur_week
			_morale_milestone_state[emp_id] = state

	# Low morale milestone: morale <= 20.
	if morale <= MORALE_LOW_THRESHOLD:
		var last_low: int = int(state.get("low_last_week", -999))
		if (cur_week - last_low) >= MORALE_MILESTONE_COOLDOWN_WEEKS:
			_show_toast("%s — мораль падает" % employee.employee_name, "bad")
			state["low_last_week"] = cur_week
			_morale_milestone_state[emp_id] = state


# ===========================================================================
# MediaTrends signal handlers
# ===========================================================================

# A new media event went live — show a "warning" toast (orange border —
# unobtrusive but visible).
func _on_media_event_started(event_data: Dictionary) -> void:
	var event_id: String = str(event_data.get("id", ""))
	# One toast per event.
	if event_id != "" and event_id == _last_media_event_id:
		return
	_last_media_event_id = event_id

	var name_str: String = str(event_data.get("name", ""))
	if name_str.is_empty():
		return

	# Compose the genre hint for the toast.
	var multipliers: Dictionary = event_data.get("multipliers", {})
	var genre_hint: String = ""
	if not multipliers.is_empty():
		var genres: Array = multipliers.keys()
		genre_hint = ", ".join(genres.slice(0, 2))  # max 2 genres to keep the line short
		if multipliers.size() > 2:
			genre_hint += " и др."

	var text: String = "Культурный хит: «%s»" % name_str
	if genre_hint != "":
		text += " — %s в моде" % genre_hint

	_show_toast(text, "warning")


# Decade trend changed — low-priority "trend" toast (muted style).
func _on_decade_trend_changed(trend_data: Dictionary) -> void:
	var trend_text: String = str(trend_data.get("text", ""))
	if trend_text.is_empty():
		return
	# Trim to the first sentence so the toast stays compact.
	var dot_idx: int = trend_text.find(".")
	var short_text: String = trend_text.substr(0, dot_idx + 1) if dot_idx > 0 else trend_text.substr(0, 80)
	_show_toast("Тренд: " + short_text, "trend")


# ===========================================================================
# Toast — local CanvasLayer overlay implementation
# ===========================================================================

func _build_toast_stack() -> void:
	_toast_stack = VBoxContainer.new()
	_toast_stack.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_toast_stack.anchor_left  = 0.5
	_toast_stack.anchor_right = 0.5
	_toast_stack.anchor_top   = 0.0
	_toast_stack.anchor_bottom = 0.0
	_toast_stack.offset_top   = TOAST_OFFSET_TOP + 36.0  # slightly below phase_0_ui's stack
	_toast_stack.offset_left  = -TOAST_WIDTH / 2.0
	_toast_stack.offset_right = TOAST_WIDTH / 2.0
	_toast_stack.add_theme_constant_override("separation", Spacing.SPACE_2)
	_toast_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_stack.alignment    = BoxContainer.ALIGNMENT_CENTER
	add_child(_toast_stack)


func _show_toast(text: String, kind: String) -> void:
	if text.is_empty() or _toast_stack == null:
		return
	# Debounce identical messages.
	var now_ms: int = Time.get_ticks_msec()
	if text == _last_toast_text and (now_ms - _last_toast_ms) < TOAST_DEBOUNCE_MS:
		return
	_last_toast_text = text
	_last_toast_ms   = now_ms

	# Drop the oldest if we already hit TOAST_MAX_STACK.
	if _toasts.size() >= TOAST_MAX_STACK:
		_fast_dismiss(_toasts[0])

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	# Stylebox from the design system (warm paper + coloured border per kind).
	var sb := _make_toast_sb(kind)
	panel.add_theme_stylebox_override("panel", sb)

	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	lbl.add_theme_color_override("font_color", Colors.INK)
	lbl.add_theme_constant_override("outline_size", 0)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lbl)

	panel.modulate.a = 0.0
	panel.scale = Vector2(0.94, 0.94)
	_toast_stack.add_child(panel)
	_toasts.append(panel)

	# Pivot for the scale tween.
	await get_tree().process_frame
	if not is_instance_valid(panel):
		return
	panel.pivot_offset = panel.size / 2.0

	var tw_in: Tween = create_tween().set_parallel(true)
	tw_in.tween_property(panel, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw_in.tween_property(panel, "scale",      Vector2.ONE, Spacing.MOTION_BASE)

	var tw_out: Tween = create_tween()
	tw_out.tween_interval(TOAST_DURATION)
	tw_out.tween_property(panel, "modulate:a", 0.0, Spacing.MOTION_SLOW)
	tw_out.parallel().tween_property(panel, "position:y", panel.position.y - 12.0, Spacing.MOTION_SLOW)
	tw_out.tween_callback(func(): _remove_toast(panel))
	panel.set_meta("dismiss_tween", tw_out)


func _fast_dismiss(panel: Control) -> void:
	if not is_instance_valid(panel):
		return
	if panel.has_meta("dismiss_tween"):
		var prev: Variant = panel.get_meta("dismiss_tween")
		if prev is Tween:
			(prev as Tween).kill()
	var tw: Tween = create_tween()
	tw.tween_property(panel, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_callback(func(): _remove_toast(panel))


func _remove_toast(panel: Control) -> void:
	_toasts.erase(panel)
	if is_instance_valid(panel):
		panel.queue_free()


# Per-kind toast stylebox: warm-paper background plus a coloured border.
func _make_toast_sb(kind: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.corner_radius_top_left     = Spacing.R_MD
	sb.corner_radius_top_right    = Spacing.R_MD
	sb.corner_radius_bottom_left  = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.content_margin_left   = Spacing.SPACE_3
	sb.content_margin_right  = Spacing.SPACE_3
	sb.content_margin_top    = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	# Per-kind border.
	sb.border_width_left   = 2
	sb.border_width_right  = 2
	sb.border_width_top    = 2
	sb.border_width_bottom = 2
	match kind:
		"good":
			sb.border_color = Colors.LIME_2
		"bad":
			sb.border_color = Colors.MAGENTA_2
		"era":
			sb.border_color = Colors.MUSTARD_2
		"warning":
			# Orange — warning, sits between bad-magenta and era-mustard.
			sb.border_color = Color(0.9, 0.55, 0.1)
		"trend":
			# Muted blue-grey — background context, not urgency. Quieter than
			# "info" so it does not compete with era/good/bad.
			sb.border_color = Color(0.5, 0.6, 0.72)
			sb.bg_color = Color(Colors.PAPER_2.r, Colors.PAPER_2.g, Colors.PAPER_2.b, 0.85)
		_:  # "info"
			sb.border_color = Colors.INK_FAINT
	return sb
