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
# Public API (Feedback is the ONLY toast entrypoint in the game now):
#   Feedback.toast(text, opts: Dictionary)
#     opts keys (all optional):
#       "kind":     "gameplay" (default, suppressed in finale) | "narrator"
#                   (bypasses the finale gate) | legacy visual kinds
#                   "info"/"good"/"bad"/"era"/"warning"/"trend"/"success" —
#                   "success" is mapped to "good" so historical phase_0_ui
#                   call-sites keep their lime-border style.
#       "priority": 1..4 OR "P1".."P4". Empty → derived from kind.
#                   P1 — sticky crisis banner.    P2 — sticky milestone toast.
#                   P3 — auto-dismiss feed item.  P4 — quiet background trend.
#       "duration": float seconds. Overrides the per-tier default (P3/P4 only).
#                   E2 fix: notification_injector now actually delivers its
#                   duration here, the param used to be silently dropped.
#       "payload":  Dictionary forwarded to the "Открыть →" affordance and to
#                   the P2 sticky toast (keys: "open_id", "open_label").
#   Feedback.toast(text, kind: String, priority: String = "", payload: Dictionary = {}) —
#     legacy positional form kept for compatibility with the dozens of internal
#     call-sites (era polling, morale milestones, media trends). New code uses
#     the Dictionary form.
#   Feedback.set_chip_refs(refs) — accept chip refs from phase_0_ui (reserved
#                                  for future cross-layer integration; pulse
#                                  currently lives in phase_0_ui).
#   Feedback.debug_active_toast_count() -> int — headless inspector used by
#                                  tests/test_loop._cover_toast_finale_gate.
#
# Signals:
#   open_requested(open_id: String) — emitted when the "Открыть →" affordance
#                                     on a P2 toast (or the folder dialog) is
#                                     clicked. phase_0_ui listens and routes to
#                                     the relevant modal.
#
# Signal subscriptions in _ready:
#   TimeManager.tick         -> _on_week_tick (era polling)
#   GameState.morale_changed -> _on_morale_changed (high/low milestone toasts)

signal open_requested(open_id: String)

# --- Priority tiers ---
# P1 — crisis / heavy decision. Sticky overlay until the player closes it
#      (this layer does not own the per-event modal — it surfaces the toast
#      and the gameplay code is expected to open the modal in parallel).
# P2 — milestone / press-worthy. Big sticky toast with "Открыть →".
# P3 — everyday tick. Small feed item, auto-dismiss.
# P4 — background / trend. Small feed item, quieter style.
const PRIORITY_P1: String = "P1"
const PRIORITY_P2: String = "P2"
const PRIORITY_P3: String = "P3"
const PRIORITY_P4: String = "P4"

# Default priority per kind. The gameplay code can override by passing a
# priority explicitly to toast(); the table below keeps backward compatibility
# with every call-site that only passes (text, kind).
const KIND_DEFAULT_PRIORITY: Dictionary = {
	"era":     PRIORITY_P2,
	"good":    PRIORITY_P2,
	"success": PRIORITY_P2,
	"bad":     PRIORITY_P1,
	"warning": PRIORITY_P1,
	"trend":   PRIORITY_P4,
	"info":    PRIORITY_P3,
	# Narrator beats — P3 so they don't trigger the heavy P1 banner overlay
	# (designed for crisis events). The card body stays compact.
	"narrator": PRIORITY_P3,
	# "gameplay" is the new generic kind used when call-sites care only about
	# the finale gate (suppress) and not about a specific border colour. We
	# render it as plain "info".
	"gameplay": PRIORITY_P3,
}

# Alias map: visual kinds for callers that historically used "success" instead
# of "good". Resolved at render time so KIND_DEFAULT_PRIORITY can keep both.
const KIND_VISUAL_ALIAS: Dictionary = {
	"success": "good",
	"gameplay": "info",
}

# --- Constants ---

# Toast geometry — right column under the HUD bar (not top-center) so the
# stack stops covering the "Новый проект" / "$ ..." HUD buttons. The right
# events rail is 280px wide + 16px gap; toasts sit to the left of it.
const TOAST_OFFSET_TOP:   float = 76.0  # under the HUD (56 + padding)
const TOAST_RIGHT_GAP:    float = 280.0 + 16.0  # right events rail + gap
const TOAST_WIDTH_P2:     float = 360.0
const TOAST_DURATION_P3:  float = 3.0
const TOAST_DURATION_P4:  float = 4.0
const TOAST_MAX_BEFORE_FOLDER: int = 5      # >5 active → collapse to folder
const TOAST_DEBOUNCE_MS:  int = 500

# Morale thresholds for milestone toasts.
const MORALE_HIGH_THRESHOLD: float = 90.0
const MORALE_LOW_THRESHOLD:  float = 20.0
# Cooldown between repeat milestone toasts for the same employee (in weeks).
const MORALE_MILESTONE_COOLDOWN_WEEKS: int = 8

# --- State ---

var _toast_stack: VBoxContainer
var _toasts: Array[Control] = []
# Folder container — pinned at the top when _toasts.size() > N.
var _folder_panel: PanelContainer = null
var _folder_count_label: Label = null
# Archive of toasts that got folded — used to populate the journal modal.
var _folded_archive: Array[Dictionary] = []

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
	if TimeManager != null:
		TimeManager.tick.connect(_on_week_tick)
	if GameState != null:
		GameState.morale_changed.connect(_on_morale_changed)

	# MediaMultipliers is registered as an autoload after AntigravityContent.
	if MediaMultipliers != null:
		MediaMultipliers.media_event_started.connect(_on_media_event_started)
		MediaMultipliers.decade_trend_changed.connect(_on_decade_trend_changed)

	# The toast gate only blocks NEW gameplay toasts during the finale; a toast
	# born seconds before the finale used to survive on top of the dim overlay
	# (seen on the P39 recap frame). Sweep them on finale entry.
	if GameState != null and GameState.has_signal("finale_layer_changed"):
		GameState.finale_layer_changed.connect(_on_finale_layer_changed_sweep)


# ===========================================================================
# Public API
# ===========================================================================

# Show a toast. The single entrypoint for the whole game (gameplay tickers,
# narrator beats, era polling, morale milestones). Both legacy and new forms
# resolve through this function — see the header for the full opts spec.
#
# Legacy form:   toast(text, "info"/"good"/"warning"/..., "P1".."P4", payload)
# New form:      toast(text, {"kind": ..., "priority": ..., "duration": ...,
#                             "payload": ...})
func toast(text: String, opts_or_kind: Variant = {}, priority: String = "", payload: Dictionary = {}) -> void:
	# Resolve the (legacy positional, new dict) overloads into one shape.
	var kind: String = "info"
	var tier: String = priority
	var duration: float = -1.0  # -1 → use the per-tier default in _show_toast
	var pay: Dictionary = payload
	if typeof(opts_or_kind) == TYPE_DICTIONARY:
		var opts: Dictionary = opts_or_kind
		kind = String(opts.get("kind", "info"))
		var p: Variant = opts.get("priority", "")
		# priority accepts both string ("P1") and int (1..4) per the C-pass spec.
		if typeof(p) == TYPE_INT:
			tier = "P%d" % int(clamp(int(p), 1, 4))
		else:
			tier = String(p)
		duration = float(opts.get("duration", -1.0))
		if typeof(opts.get("payload", null)) == TYPE_DICTIONARY:
			pay = opts.get("payload")
	else:
		kind = String(opts_or_kind)

	# Finale presentation gate — the single owner. Gameplay-kind toasts (and
	# every legacy kind that isn't "narrator") silently drop while the layered
	# finale is active so they don't pile on top of the narrator's modal
	# theatre. Narrator-kind toasts bypass — they ARE the finale.
	if kind != "narrator" and _is_finale_active():
		return
	if tier == "":
		tier = String(KIND_DEFAULT_PRIORITY.get(kind, PRIORITY_P3))
	_show_toast(text, kind, tier, pay, duration)


# Inspector for headless tests — counts active (non-folder) toasts. Used by
# tests/test_loop._cover_toast_finale_gate to assert that a gameplay-kind
# toast silently dropped while finale was active.
func debug_active_toast_count() -> int:
	return _toasts.size()


# Fade out every pre-finale gameplay toast (and the collapsed folder) the
# moment the layered finale becomes active. Narrator-kind toasts stay — they
# ARE the finale.
func _on_finale_layer_changed_sweep(_new_layer: int) -> void:
	if not _is_finale_active():
		return
	# Tweens are bound to the toasts themselves: a toast may expire through
	# its own lifecycle mid-fade, and a layer-bound tween would then fire a
	# callback over a freed node ("lambda capture freed" spam in --sweep).
	# We also drop the swept controls from _toasts synchronously so the
	# headless inspector debug_active_toast_count() reflects the gate the same
	# frame, not after the 0.25 s fade settles.
	if _toast_stack != null:
		var survivors: Array[Control] = []
		for ctrl in _toasts:
			if ctrl == null or not is_instance_valid(ctrl):
				continue
			if String(ctrl.get_meta("kind", "")) == "narrator":
				survivors.append(ctrl)
				continue
			var tw: Tween = ctrl.create_tween()
			tw.tween_property(ctrl, "modulate:a", 0.0, 0.25)
			tw.tween_callback(ctrl.queue_free)
		_toasts = survivors
	if _folder_panel != null and is_instance_valid(_folder_panel):
		var ftw: Tween = _folder_panel.create_tween()
		ftw.tween_property(_folder_panel, "modulate:a", 0.0, 0.25)
		ftw.tween_callback(_folder_panel.queue_free)
		_folder_panel = null


# Reads GameState.finale_layer directly — same pattern as Narrator._is_finale_active.
# Kept self-contained so FeedbackLayer does not pull FinaleManager into its parse
# graph (FeedbackLayer is loaded earlier in the autoload order).
func _is_finale_active() -> bool:
	if GameState == null:
		return false
	if not ("finale_layer" in GameState):
		return false
	var v: int = int(GameState.finale_layer)
	# In-progress band: LAYER_0_BLEEDING (1) .. ENDING_PLAYING (5).
	return v >= 1 and v <= 5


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
		toast("Новая эпоха: %s" % era_name, "era", PRIORITY_P2,
				{"open_id": "era", "open_label": "К эпохе →"})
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
			toast("%s — высокий боевой дух" % employee.employee_name, "good")
			state["high_last_week"] = cur_week
			_morale_milestone_state[emp_id] = state

	# Low morale milestone: morale <= 20.
	if morale <= MORALE_LOW_THRESHOLD:
		var last_low: int = int(state.get("low_last_week", -999))
		if (cur_week - last_low) >= MORALE_MILESTONE_COOLDOWN_WEEKS:
			toast("%s — мораль падает" % employee.employee_name, "bad")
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

	toast(text, "warning")


# Decade trend changed — low-priority "trend" toast (muted style).
func _on_decade_trend_changed(trend_data: Dictionary) -> void:
	var trend_text: String = str(trend_data.get("text", ""))
	if trend_text.is_empty():
		return
	# Trim to the first sentence so the toast stays compact.
	var dot_idx: int = trend_text.find(".")
	var short_text: String = trend_text.substr(0, dot_idx + 1) if dot_idx > 0 else trend_text.substr(0, 80)
	toast("Тренд: " + short_text, "trend")


# ===========================================================================
# Toast — local CanvasLayer overlay implementation
# ===========================================================================

func _build_toast_stack() -> void:
	_toast_stack = VBoxContainer.new()
	# Right column under the HUD: anchored to the top-right corner, shifted
	# left by TOAST_RIGHT_GAP so it stays clear of the right events rail.
	_toast_stack.anchor_left   = 1.0
	_toast_stack.anchor_right  = 1.0
	_toast_stack.anchor_top    = 0.0
	_toast_stack.anchor_bottom = 0.0
	_toast_stack.offset_top    = TOAST_OFFSET_TOP
	_toast_stack.offset_left   = -(TOAST_RIGHT_GAP + TOAST_WIDTH_P2)
	_toast_stack.offset_right  = -TOAST_RIGHT_GAP
	_toast_stack.add_theme_constant_override("separation", Spacing.SPACE_2)
	_toast_stack.mouse_filter  = Control.MOUSE_FILTER_PASS  # children can click
	_toast_stack.alignment     = BoxContainer.ALIGNMENT_BEGIN
	add_child(_toast_stack)


func _show_toast(text: String, kind: String, priority: String, payload: Dictionary, duration_override: float = -1.0) -> void:
	if text.is_empty() or _toast_stack == null:
		return
	# Debounce identical messages.
	var now_ms: int = Time.get_ticks_msec()
	if text == _last_toast_text and (now_ms - _last_toast_ms) < TOAST_DEBOUNCE_MS:
		return
	_last_toast_text = text
	_last_toast_ms   = now_ms

	# Map "success" / "gameplay" onto their visual sibling so the stylebox
	# branch in _make_toast_sb keeps a single table.
	var visual_kind: String = String(KIND_VISUAL_ALIAS.get(kind, kind))

	# Branch by priority tier.
	match priority:
		PRIORITY_P1:
			# P1 is sticky — duration_override is silently ignored here.
			_show_p1_overlay(text, visual_kind, payload)
		PRIORITY_P2:
			# P2 is sticky — duration_override silently ignored as well.
			_spawn_toast(text, visual_kind, payload, true)
		PRIORITY_P4:
			var dwell_p4: float = duration_override if duration_override > 0.0 else TOAST_DURATION_P4
			_spawn_toast(text, visual_kind, payload, false, dwell_p4, true)
		_:
			# P3 default — small auto-dismiss feed item.
			var dwell_p3: float = duration_override if duration_override > 0.0 else TOAST_DURATION_P3
			_spawn_toast(text, visual_kind, payload, false, dwell_p3, false)


# --- P1: sticky banner -----------------------------------------------------
# We do not own the per-event modal here. Instead we show a thick magenta
# banner at the top of the feed column with a "ЗАКРЫТЬ" button. The gameplay
# code typically opens its own modal alongside — this banner makes the crisis
# read at a glance even if the modal hasn't opened yet.
func _show_p1_overlay(text: String, kind: String, payload: Dictionary) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := _make_toast_sb(kind, true)
	panel.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(row)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	lbl.add_theme_color_override("font_color", Colors.INK)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var close_btn := Button.new()
	close_btn.text = "ЗАКРЫТЬ"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.add_theme_font_size_override("font_size", Spacing.FS_SM)
	close_btn.pressed.connect(func(): _fast_dismiss(panel))
	row.add_child(close_btn)
	# If the caller provided open_id, also expose an "Open" affordance — useful
	# when the crisis modal hasn't auto-popped (older code paths).
	var open_id: String = String(payload.get("open_id", ""))
	if open_id != "":
		var open_btn := Button.new()
		open_btn.text = String(payload.get("open_label", "Открыть →"))
		open_btn.focus_mode = Control.FOCUS_NONE
		open_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		open_btn.add_theme_font_size_override("font_size", Spacing.FS_SM)
		open_btn.pressed.connect(func():
			emit_signal("open_requested", open_id)
			_fast_dismiss(panel))
		row.add_child(open_btn)
	_toast_stack.add_child(panel)
	_toasts.append(panel)
	# No auto-dismiss timer for P1 — sticky until the player closes it.
	panel.modulate.a = 0.0
	var tw_in: Tween = create_tween()
	tw_in.tween_property(panel, "modulate:a", 1.0, Spacing.MOTION_BASE)
	# Folder check.
	_apply_folder_collapse_if_needed()


# --- P2/P3/P4: regular toast ----------------------------------------------
# sticky=true: P2 — stays until player dismisses (or until folded). No timer.
# sticky=false: P3/P4 — auto-dismiss after `dwell` seconds.
# quiet=true (P4 only): muted style — paper background with low contrast.
func _spawn_toast(text: String, kind: String, payload: Dictionary,
		sticky: bool, dwell: float = 3.0, quiet: bool = false) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	# Kind is needed later: gameplay toasts born BEFORE the finale are swept
	# when the finale begins (narrator lines stay).
	panel.set_meta("kind", kind)

	var sb := _make_toast_sb(kind, false)
	if quiet:
		# Soften the background a little so background trends do not compete.
		sb.bg_color = Color(sb.bg_color.r, sb.bg_color.g, sb.bg_color.b, 0.85)
	panel.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", Spacing.SPACE_1)
	panel.add_child(col)

	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", Spacing.FS_SM if quiet else Spacing.FS_BODY)
	lbl.add_theme_color_override("font_color", Colors.INK_SOFT if quiet else Colors.INK)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(lbl)

	# C3 affordance — "Открыть →" only on sticky P2 toasts when the caller
	# provided an open_id. P3/P4 stay quiet (fyi only).
	var open_id: String = String(payload.get("open_id", ""))
	if sticky and open_id != "":
		var btn_row := HBoxContainer.new()
		btn_row.alignment = BoxContainer.ALIGNMENT_END
		col.add_child(btn_row)
		var open_btn := Button.new()
		open_btn.text = String(payload.get("open_label", "Открыть →"))
		open_btn.focus_mode = Control.FOCUS_NONE
		open_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		open_btn.add_theme_font_size_override("font_size", Spacing.FS_SM)
		open_btn.pressed.connect(func():
			emit_signal("open_requested", open_id)
			_fast_dismiss(panel))
		btn_row.add_child(open_btn)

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

	if not sticky:
		var tw_out: Tween = create_tween()
		tw_out.tween_interval(dwell)
		tw_out.tween_property(panel, "modulate:a", 0.0, Spacing.MOTION_SLOW)
		tw_out.parallel().tween_property(panel, "position:y", panel.position.y - 12.0, Spacing.MOTION_SLOW)
		tw_out.tween_callback(func(): _remove_toast(panel))
		panel.set_meta("dismiss_tween", tw_out)

	_apply_folder_collapse_if_needed()


# When >5 active toasts pile up — collapse the older ones into a single
# "folder" card with a +N badge. Click on the folder emits open_requested
# with id "feed_journal" so phase_0_ui can show the full log.
func _apply_folder_collapse_if_needed() -> void:
	if _toasts.size() <= TOAST_MAX_BEFORE_FOLDER:
		return
	# Move the oldest toasts (those above the limit) into the folder archive.
	while _toasts.size() > TOAST_MAX_BEFORE_FOLDER:
		var oldest: Control = _toasts[0]
		_toasts.remove_at(0)
		if is_instance_valid(oldest):
			# Snapshot the text from the panel's Label child for the archive.
			var snapshot_text: String = _extract_panel_text(oldest)
			if snapshot_text != "":
				_folded_archive.append({"text": snapshot_text})
			oldest.queue_free()
	_ensure_folder_panel()


func _ensure_folder_panel() -> void:
	if _folder_panel != null and is_instance_valid(_folder_panel):
		_refresh_folder_count()
		return
	_folder_panel = PanelContainer.new()
	_folder_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_folder_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_3
	sb.border_color = Colors.INK_FAINT
	sb.set_border_width_all(1)
	sb.corner_radius_top_left     = Spacing.R_MD
	sb.corner_radius_top_right    = Spacing.R_MD
	sb.corner_radius_bottom_left  = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.content_margin_left   = Spacing.SPACE_3
	sb.content_margin_right  = Spacing.SPACE_3
	sb.content_margin_top    = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	_folder_panel.add_theme_stylebox_override("panel", sb)
	# Click anywhere on the folder → open journal.
	var btn := Button.new()
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(func():
		emit_signal("open_requested", "feed_journal")
		_clear_folder())
	_folder_panel.add_child(btn)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)
	var icon := Label.new()
	icon.text = "▤"
	icon.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	icon.add_theme_color_override("font_color", Colors.INK_SOFT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var title := Label.new()
	title.text = "Свёрнутые события"
	title.add_theme_font_size_override("font_size", Spacing.FS_SM)
	title.add_theme_color_override("font_color", Colors.INK_SOFT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title)
	_folder_count_label = Label.new()
	_folder_count_label.add_theme_font_size_override("font_size", Spacing.FS_SM)
	_folder_count_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	_folder_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_folder_count_label)
	# Folder always sits at the top of the column.
	_toast_stack.add_child(_folder_panel)
	_toast_stack.move_child(_folder_panel, 0)
	_refresh_folder_count()


func _refresh_folder_count() -> void:
	if _folder_count_label == null:
		return
	_folder_count_label.text = "+%d" % _folded_archive.size()


func _clear_folder() -> void:
	_folded_archive.clear()
	if is_instance_valid(_folder_panel):
		_folder_panel.queue_free()
	_folder_panel = null
	_folder_count_label = null


# Pull the first Label text out of a toast panel so the folder archive can
# carry meaningful entries. Returns "" if nothing readable found.
func _extract_panel_text(panel: Control) -> String:
	for child in panel.get_children():
		if child is Label:
			return (child as Label).text
		# One level deep: VBox / HBox wrappers we use above.
		for grand in child.get_children():
			if grand is Label:
				return (grand as Label).text
	return ""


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
# heavy=true for P1 — thicker border to match crisis weight.
func _make_toast_sb(kind: String, heavy: bool) -> StyleBoxFlat:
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
	var bw: int = 3 if heavy else 2
	sb.border_width_left   = bw
	sb.border_width_right  = bw
	sb.border_width_top    = bw
	sb.border_width_bottom = bw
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
		"narrator":
			# Quiet ink border — the narrator is a voice, not an event. Toast
			# carrier is reserved for the layer-0 publication / silence beats;
			# Layer 1+ lines render inside the finale modal prompt via the
			# typewriter helper.
			sb.border_color = Colors.INK_FAINT
		_:  # "info"
			sb.border_color = Colors.INK_FAINT
	return sb
