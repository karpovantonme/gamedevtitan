class_name ButtonSwapManipulator
extends RefCounted

# Layer 2 "UI Breakage" — service for manipulating UI from the inside.
#
# Three operations:
#   swap_buttons(a, b, duration)      — animated position swap of two Buttons.
#   random_swap_in_panel(panel)       — pick two random non-critical Buttons in
#                                       panel's subtree and swap them.
#   move_to_corner(button, corner)    — move a button to one of 4 corners
#                                       of its parent (0 TL, 1 TR, 2 BR, 3 BL).
#
# A "non-critical" button has get_meta("critical", false) == false.
# Critical buttons (close modal, exit finale, etc.) are marked via mark_critical(btn).
# If all candidates are critical — the swap is skipped.
#
# Coordinate note: Buttons inside a Container have their position overridden every
# frame by the Container's layout pass — the swap would visually revert immediately.
# Swap only works for Buttons whose parent is NOT a Container (or a Container with
# sort_children disabled). random_swap_in_panel ignores buttons inside Containers.
#
# Counters:
#   GameState.ui_manipulations_count += 1 on each successful swap.
#   GameState.broke_ui_count          += 1 (tracked for Ending.BREAKER).

const META_CRITICAL := "critical"

# Marks a button as critical — it will never be selected for a swap.
static func mark_critical(btn: Button) -> void:
	if btn == null:
		return
	btn.set_meta(META_CRITICAL, true)


static func is_critical(btn: Button) -> bool:
	if btn == null:
		return true
	return bool(btn.get_meta(META_CRITICAL, false))


# Animated position swap of two Buttons.
# Uses local positions if they share a common non-Container parent;
# falls back to global_position otherwise.
static func swap_buttons(a: Button, b: Button, duration: float = 0.3) -> void:
	if a == null or b == null:
		return
	if not a.is_inside_tree() or not b.is_inside_tree():
		return
	if is_critical(a) or is_critical(b):
		return

	var tree: SceneTree = a.get_tree()
	if tree == null:
		return

	var common_parent: Node = a.get_parent() if a.get_parent() == b.get_parent() else null
	if common_parent != null and not (common_parent is Container):
		var pa: Vector2 = a.position
		var pb: Vector2 = b.position
		var ta: Tween = a.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		ta.tween_property(a, "position", pb, duration)
		var tb: Tween = b.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tb.tween_property(b, "position", pa, duration)
	else:
		# Fallback: global_position swap. If the parent is a Container the
		# animation may revert on the next layout pass, but we still try.
		var ga: Vector2 = a.global_position
		var gb: Vector2 = b.global_position
		var ta2: Tween = a.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		ta2.tween_property(a, "global_position", gb, duration)
		var tb2: Tween = b.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tb2.tween_property(b, "global_position", ga, duration)

	_bump_counters()


# Pick two random non-critical Buttons from panel's subtree (up to depth 4)
# and swap them. Returns true if the swap was performed.
static func random_swap_in_panel(panel: Control) -> bool:
	if panel == null or not panel.is_inside_tree():
		return false
	var candidates: Array[Button] = []
	_collect_buttons(panel, candidates, 0, 4)
	if candidates.size() < 2:
		return false
	# Non-deterministic seed is fine here — this is a UI prank, not a game mechanic.
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var i: int = rng.randi_range(0, candidates.size() - 1)
	var j: int = rng.randi_range(0, candidates.size() - 1)
	var guard: int = 0
	while j == i and guard < 8:
		j = rng.randi_range(0, candidates.size() - 1)
		guard += 1
	if j == i:
		return false
	swap_buttons(candidates[i], candidates[j], 0.3)
	_notify_narrator("noticed_swap")
	return true


# Moves a button to one of the 4 corners of its parent Control.
# corner: 0 = top-left, 1 = top-right, 2 = bottom-right, 3 = bottom-left.
static func move_to_corner(button: Button, corner: int) -> void:
	if button == null or not button.is_inside_tree():
		return
	if is_critical(button):
		return
	var parent_ctl: Control = button.get_parent() as Control
	if parent_ctl == null:
		return
	if parent_ctl is Container:
		# Container overrides position every frame — corner movement won't stick.
		return
	var area: Vector2 = parent_ctl.size
	var btn_size: Vector2 = button.size
	var margin: float = 8.0
	var target := Vector2.ZERO
	match corner:
		0:
			target = Vector2(margin, margin)
		1:
			target = Vector2(area.x - btn_size.x - margin, margin)
		2:
			target = Vector2(area.x - btn_size.x - margin, area.y - btn_size.y - margin)
		3:
			target = Vector2(margin, area.y - btn_size.y - margin)
		_:
			target = Vector2(margin, margin)
	var tw: Tween = button.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(button, "position", target, 0.4)
	_bump_counters()


# Auto-presses a random non-critical button in panel.
# Used when the player's Free Will slider drops below 50.
# Returns true if a press was emitted.
static func auto_press_random(panel: Control) -> bool:
	if panel == null or not panel.is_inside_tree():
		return false
	var candidates: Array[Button] = []
	_collect_buttons(panel, candidates, 0, 4)
	if candidates.is_empty():
		return false
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var pick: Button = candidates[rng.randi_range(0, candidates.size() - 1)]
	if not pick.disabled:
		pick.emit_signal("pressed")
		# Counts as a "breakage" — the player sees the button press itself.
		GameState.set("broke_ui_count", int(GameState.get("broke_ui_count")) + 1)
		return true
	return false


# === internals ===

static func _collect_buttons(node: Node, acc: Array[Button], depth: int, max_depth: int) -> void:
	if depth > max_depth:
		return
	for child in node.get_children():
		if child is Button:
			var b: Button = child as Button
			if not is_critical(b) and b.visible:
				acc.append(b)
		# Don't descend into sub-modals (Window nodes).
		if child is Node and not (child is Window):
			_collect_buttons(child, acc, depth + 1, max_depth)


static func _bump_counters() -> void:
	# GameState is an autoload. Fields may not be declared yet if FinaleManager
	# hasn't run — use set/get with defaults to avoid property-not-found errors.
	var ui_m: int = int(GameState.get("ui_manipulations_count"))
	var broke: int = int(GameState.get("broke_ui_count"))
	GameState.set("ui_manipulations_count", ui_m + 1)
	GameState.set("broke_ui_count", broke + 1)


static func _notify_narrator(reaction_key: String) -> void:
	var narrator: Node = Engine.get_main_loop().root.get_node_or_null("Narrator") if Engine.get_main_loop() != null else null
	if narrator != null and narrator.has_method("react"):
		narrator.call("react", reaction_key)
