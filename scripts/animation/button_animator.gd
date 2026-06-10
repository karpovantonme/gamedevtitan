class_name ButtonAnimator
extends Node

# Hover and click animations for Button nodes.
#
# Attach as a child of any Button:
#   button.add_child(ButtonAnimator.new())
#
# On _ready() finds its Button parent automatically and subscribes to
# mouse_entered / mouse_exited / pressed. Hover → scale 1.05, click → squash 0.92,
# disabled → opacity 0.5.
#
# Safe to use with any Button:
#   - If the parent is not a Button — silently does nothing.
#   - On queue_free, Godot clears all signal connections.
#   - In _exit_tree() scale/opacity are restored so reparenting leaves no artifacts.

var _btn: Button
var _is_hovered: bool = false
var _orig_scale: Vector2 = Vector2.ONE
var _orig_modulate_a: float = 1.0
var _hover_tween: Tween
var _last_disabled: bool = false


func _ready() -> void:
	_btn = get_parent() as Button
	if _btn == null:
		# Parent is not a Button — silently skip (not an error).
		return
	_orig_scale = _btn.scale
	# Pivot at center so scale animations don't shift the button's position.
	# Callers that manage pivot_offset themselves can override after add_child.
	_btn.pivot_offset = _btn.size * 0.5
	_btn.mouse_entered.connect(_on_mouse_entered)
	_btn.mouse_exited.connect(_on_mouse_exited)
	_btn.pressed.connect(_on_pressed)
	# Apply disabled visual immediately in case button starts disabled.
	_last_disabled = _btn.disabled
	if _btn.disabled:
		_set_dim(true)


func _exit_tree() -> void:
	if _btn != null and is_instance_valid(_btn):
		_btn.scale = _orig_scale
		# Only undo our own dim — the button's alpha may be animated by
		# others (avatar fades); stomping it here strands them mid-value.
		if _last_disabled:
			_btn.modulate.a = _orig_modulate_a


func _process(_delta: float) -> void:
	# Watch for .disabled TRANSITIONS only. The old per-frame enforcement of
	# a baseline alpha silently pinned any externally animated Button (seated
	# avatars are Buttons!) to whatever alpha it happened to have at attach —
	# fades froze at 0 with no error anywhere.
	if _btn == null or not is_instance_valid(_btn):
		return
	if _btn.disabled != _last_disabled:
		_last_disabled = _btn.disabled
		_set_dim(_btn.disabled)


# ─────────────────────────────────────────────────────────────────────
# Handlers
# ─────────────────────────────────────────────────────────────────────

func _on_mouse_entered() -> void:
	if _btn == null or _btn.disabled:
		return
	_is_hovered = true
	# Recalculate pivot — button size may have changed since _ready.
	_btn.pivot_offset = _btn.size * 0.5
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = _btn.create_tween()
	_hover_tween.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(_btn, "scale", _orig_scale * 1.05, 0.10)


func _on_mouse_exited() -> void:
	if _btn == null:
		return
	_is_hovered = false
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = _btn.create_tween()
	_hover_tween.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(_btn, "scale", _orig_scale, 0.12)


func _on_pressed() -> void:
	if _btn == null or _btn.disabled:
		return
	# Squash: 0.92 → restore (or to hover-scale if the cursor is still over the button).
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	var return_scale: Vector2 = _orig_scale * 1.05 if _is_hovered else _orig_scale
	_btn.pivot_offset = _btn.size * 0.5
	_hover_tween = _btn.create_tween()
	_hover_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(_btn, "scale", _orig_scale * 0.92, 0.06)
	_hover_tween.tween_property(_btn, "scale", return_scale, 0.10)


# Disabled state: alpha 0.5 — visible but clearly inactive. The pre-dim
# alpha is captured at the moment of dimming and restored on re-enable.
func _set_dim(on: bool) -> void:
	if _btn == null:
		return
	if on:
		_orig_modulate_a = _btn.modulate.a
		_btn.modulate.a = _orig_modulate_a * 0.5
	else:
		_btn.modulate.a = _orig_modulate_a


# ─────────────────────────────────────────────────────────────────────
# Static helper — bulk attachment
# ─────────────────────────────────────────────────────────────────────

# Walks parent's children and attaches ButtonAnimator to every Button found.
# With recurse=true descends into child nodes. Convenient for HUD setup.
# Returns the number of animators attached.
static func attach_to_buttons_in(parent: Node, recurse: bool = true) -> int:
	if parent == null:
		return 0
	var count: int = 0
	var stack: Array = [parent]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for child in n.get_children():
			if child is Button:
				# Skip if a ButtonAnimator is already attached.
				var already: bool = false
				for sub in child.get_children():
					if sub is ButtonAnimator:
						already = true
						break
				if not already:
					(child as Button).add_child(ButtonAnimator.new())
					count += 1
			if recurse and child is Node:
				stack.push_back(child)
	return count
