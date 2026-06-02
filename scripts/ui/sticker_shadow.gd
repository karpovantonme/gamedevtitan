class_name StickerShadow
extends Control

# Hard offset sticker shadow that mimics CSS box-shadow: Xpx Ypx 0 ink.
#
# Godot's StyleBoxFlat.shadow blurs by default, while the design system asks
# for a crisp ink offset block — so the shadow is rendered as a sibling
# PanelContainer drawn behind the target Control. On button_down the target
# slides toward the shadow and the shadow collapses to zero — the
# "slam-in-paper" press effect from ERA_SKIN_SPEC (dawn → 3d eras).
#
# Usage:
#   StickerShadow.attach_to(button)                       # default 4px offset
#   StickerShadow.attach_to(card, Vector2(6, 6))          # larger offset for cards
#   StickerShadow.attach_to(btn, Vector2(2, 2))           # subtle for cd/online
#
# attach_to() inserts a Panel sibling behind `target` so the existing parent
# layout is undisturbed. The shadow lives as long as the target does.
#
# Per ERA_SKIN_SPEC the hard sticker shadow applies to eras dawn → 3d (paper
# era). Eras mobile, streaming and future use blurred / glow shadows via
# StyleBoxFlat.shadow_size instead — don't attach this component there.

const DEFAULT_OFFSET: Vector2 = Vector2(4, 4)

# How far the target moves on press (towards the shadow). Shadow collapses by
# the same amount, so the two slam together.
const PRESS_SLIDE: Vector2 = Vector2(2, 2)

var _target: Control = null
var _shadow_panel: Panel = null
var _shadow_offset: Vector2 = DEFAULT_OFFSET
var _target_base_position: Vector2 = Vector2.ZERO


# Attach a sticker shadow behind `target`. Returns the StickerShadow instance
# so the caller can re-theme the inner Panel (e.g. tint per era).
static func attach_to(target: Control, offset: Vector2 = DEFAULT_OFFSET) -> StickerShadow:
	if target == null:
		push_warning("StickerShadow.attach_to: target is null")
		return null
	var instance := StickerShadow.new()
	instance._target = target
	instance._shadow_offset = offset
	if target.is_inside_tree():
		instance._install(target)
	else:
		target.tree_entered.connect(instance._install.bind(target), CONNECT_ONE_SHOT)
	return instance


# Returns the actual Panel rendering the shadow, or null if the install has
# not run yet. Callers can override its panel stylebox per era.
func get_shadow_panel() -> Panel:
	return _shadow_panel


func _install(target: Control) -> void:
	if not is_instance_valid(target):
		return
	var parent: Node = target.get_parent()
	if parent == null:
		# No parent — cannot place a sibling; bail silently.
		return
	_shadow_panel = Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Colors.INK
	var fallback_radius: int = 8
	style.corner_radius_top_left = _read_corner_radius(target, "corner_radius_top_left", fallback_radius)
	style.corner_radius_top_right = _read_corner_radius(target, "corner_radius_top_right", fallback_radius)
	style.corner_radius_bottom_left = _read_corner_radius(target, "corner_radius_bottom_left", fallback_radius)
	style.corner_radius_bottom_right = _read_corner_radius(target, "corner_radius_bottom_right", fallback_radius)
	_shadow_panel.add_theme_stylebox_override("panel", style)
	_shadow_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shadow_panel.size = target.size
	_shadow_panel.position = target.position + _shadow_offset
	parent.add_child(_shadow_panel)
	# Move shadow just before target so the target paints on top.
	parent.move_child(_shadow_panel, target.get_index())
	_target_base_position = target.position
	if not target.resized.is_connected(_resync_to_target):
		target.resized.connect(_resync_to_target)
	if not target.tree_exited.is_connected(_on_target_freed):
		target.tree_exited.connect(_on_target_freed)
	if target is BaseButton:
		var btn: BaseButton = target
		btn.button_down.connect(_on_press_begin)
		btn.button_up.connect(_on_press_end)


func _resync_to_target() -> void:
	if _shadow_panel == null or _target == null:
		return
	if not is_instance_valid(_shadow_panel) or not is_instance_valid(_target):
		return
	_shadow_panel.size = _target.size
	_shadow_panel.position = _target.position + _shadow_offset


func _on_press_begin() -> void:
	if not is_instance_valid(_target) or not is_instance_valid(_shadow_panel):
		return
	_target.position = _target_base_position + PRESS_SLIDE
	# Shadow collapses by the same amount — the two slam together.
	_shadow_panel.position = _target.position + (_shadow_offset - PRESS_SLIDE)


func _on_press_end() -> void:
	if not is_instance_valid(_target) or not is_instance_valid(_shadow_panel):
		return
	_target.position = _target_base_position
	_shadow_panel.position = _target.position + _shadow_offset


func _on_target_freed() -> void:
	if is_instance_valid(_shadow_panel):
		_shadow_panel.queue_free()
	_shadow_panel = null
	_target = null


# Read corner radius from the target's panel stylebox, falling back to
# `fallback` when the target has not been themed yet. Avoids strict type
# coupling — works with any Control that may carry a "panel" stylebox.
static func _read_corner_radius(target: Control, prop: String, fallback: int) -> int:
	if target == null:
		return fallback
	if not target.has_theme_stylebox("panel"):
		return fallback
	var sb: StyleBox = target.get_theme_stylebox("panel")
	if sb == null or not (sb is StyleBoxFlat):
		return fallback
	var sbf: StyleBoxFlat = sb
	if not (prop in sbf):
		return fallback
	return int(sbf.get(prop))
