class_name TweenHelpers
extends RefCounted

# Static helpers for tween transitions and generic UI animations.
#
# All functions are static. Call as TweenHelpers.animate_modal_open(modal).
# Duration constants come from Spacing.MOTION_* — shared motion grid with modal_base.gd.
#
# Contract:
#   - animate_modal_open / animate_modal_close — for any Control already in the tree
#     (pivot_offset depends on .size being set).
#   - pulse_button — short squash for press feedback.
#   - slide_in_from_right — for notification cards (competitor release).
#   - bounce_landing — for new hire avatars; node flies in from upper-right with EASE_OUT_BOUNCE.
#
# All Tweens are returned — callers can chain .finished.connect or add callbacks.


# ─────────────────────────────────────────────────────────────────────
# Modal open / close
# ─────────────────────────────────────────────────────────────────────

# Scale 0.8 → 1.0 + alpha 0 → 1, EASE_OUT_BACK (light overshoot).
# Duration: Spacing.MOTION_BASE (0.22 s). Modal must be in the scene tree.
static func animate_modal_open(modal: Control) -> Tween:
	if modal == null or not modal.is_inside_tree():
		return null
	modal.modulate.a = 0.0
	modal.scale = Vector2(0.8, 0.8)
	# pivot at card center. size may be 0 if PRESET_FULL_RECT hasn't resolved yet —
	# that's fine for root modals; child Controls (the card itself) have correct size.
	modal.pivot_offset = modal.size * 0.5
	var tw: Tween = modal.create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(modal, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw.tween_property(modal, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	return tw


# Alpha 1 → 0 + scale 1.0 → 0.95. EASE_IN_QUAD, duration MOTION_FAST.
# If on_complete is provided it is called via tween_callback (e.g. queue_free).
static func animate_modal_close(modal: Control, on_complete: Callable = Callable()) -> Tween:
	if modal == null or not modal.is_inside_tree():
		if on_complete.is_valid():
			on_complete.call()
		return null
	modal.pivot_offset = modal.size * 0.5
	var tw: Tween = modal.create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(modal, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_property(modal, "scale", Vector2(0.95, 0.95), Spacing.MOTION_FAST)
	if on_complete.is_valid():
		tw.chain().tween_callback(on_complete)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Button feedback
# ─────────────────────────────────────────────────────────────────────

# Squash on press: 1.0 → 0.92 → 1.0. ~120 ms total. Runs in parallel with pressed logic.
static func pulse_button(btn: Control) -> Tween:
	if btn == null or not btn.is_inside_tree():
		return null
	btn.pivot_offset = btn.size * 0.5
	var tw: Tween = btn.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(btn, "scale", Vector2(0.92, 0.92), 0.06)
	tw.tween_property(btn, "scale", Vector2.ONE, 0.10)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Slide in from right — for notification cards (competitor release)
# ─────────────────────────────────────────────────────────────────────

# Shifts node from off-screen right to its current position.
# Call after the node is already positioned at its final destination —
# this function temporarily moves it off-screen then animates it back.
# Default duration: Spacing.MOTION_SLOW.
static func slide_in_from_right(node: Control, duration: float = -1.0) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	if duration <= 0.0:
		duration = Spacing.MOTION_SLOW
	var target_pos: Vector2 = node.position
	var viewport_w: float = node.get_viewport_rect().size.x
	# Start fully off-screen to the right.
	node.position = Vector2(viewport_w + node.size.x, target_pos.y)
	node.modulate.a = 0.0
	var tw: Tween = node.create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "position", target_pos, duration)
	tw.tween_property(node, "modulate:a", 1.0, duration * 0.6)
	return tw


# Slide out to the right — convenient to chain via .finished.
static func slide_out_to_right(node: Control, duration: float = -1.0) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	if duration <= 0.0:
		duration = Spacing.MOTION_BASE
	var viewport_w: float = node.get_viewport_rect().size.x
	var target_x: float = viewport_w + node.size.x
	var tw: Tween = node.create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "position:x", target_x, duration)
	tw.tween_property(node, "modulate:a", 0.0, duration * 0.7)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Bounce landing — for new hire avatars
# ─────────────────────────────────────────────────────────────────────

# Flies node into target_pos from upper-right with EASE_OUT_BOUNCE.
# Used for new employee avatar entrances. Duration ~0.6 s.
static func bounce_landing(node: Control, target_pos: Vector2) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	# Start above and to the right — reads as "arrived from the upper right".
	node.position = target_pos + Vector2(120.0, -100.0)
	node.modulate.a = 0.0
	node.pivot_offset = node.size * 0.5
	node.scale = Vector2(0.7, 0.7)
	var tw: Tween = node.create_tween().set_parallel(true)
	var tw_pos := tw.tween_property(node, "position", target_pos, 0.55)
	tw_pos.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	var tw_a := tw.tween_property(node, "modulate:a", 1.0, 0.30)
	tw_a.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	var tw_sc := tw.tween_property(node, "scale", Vector2.ONE, 0.40)
	tw_sc.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Generic helpers (used by context_animations.gd and others)
# ─────────────────────────────────────────────────────────────────────

# Pulse 1.0 → mid_scale → 1.0. For chips and badges.
# Use pulse_button for pressed feedback instead.
static func pulse_scale(node: Control, mid_scale: float = 1.15, duration: float = -1.0) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	if duration <= 0.0:
		duration = Spacing.MOTION_BASE
	node.pivot_offset = node.size * 0.5
	var tw: Tween = node.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "scale", Vector2(mid_scale, mid_scale), duration * 0.5)
	tw.tween_property(node, "scale", Vector2.ONE, duration * 0.5)
	return tw


# Brief horizontal shake ±offset over duration. Returns node to its original position.
# Used for burnout desaturate effect.
static func shake_position(node: Control, offset: float = 2.0, duration: float = 0.5) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	var origin: Vector2 = node.position
	var tw: Tween = node.create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# 6 micro-shifts, each 1/6 of the total duration.
	var step: float = duration / 6.0
	tw.tween_property(node, "position", origin + Vector2(offset, 0), step)
	tw.tween_property(node, "position", origin + Vector2(-offset, 0), step)
	tw.tween_property(node, "position", origin + Vector2(offset, 0), step)
	tw.tween_property(node, "position", origin + Vector2(-offset, 0), step)
	tw.tween_property(node, "position", origin + Vector2(offset * 0.5, 0), step)
	tw.tween_property(node, "position", origin, step)
	return tw


# Looping red modulate flash for the money chip during a crisis.
# Caller holds the reference and calls .kill() when the crisis ends.
static func crisis_pulse_loop(node: CanvasItem) -> Tween:
	if node == null:
		return null
	var tw: Tween = node.create_tween().set_loops()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(node, "modulate:r", 1.0, 0.6)
	tw.tween_property(node, "modulate:r", 0.3, 0.6)
	return tw
