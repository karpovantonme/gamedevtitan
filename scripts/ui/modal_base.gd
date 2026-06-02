class_name ModalBase
extends Control

# Base class for every in-game modal. Locks in shared behaviour:
#   • ESC dismisses the modal via _unhandled_input.
#   • Clicking the scrim (empty space outside the card) dismisses.
#   • CenterContainer wrapper + set_deferred("size", get_parent_area_size())
#     (without the deferred call PRESET_FULL_RECT measures 0x0 for one frame
#     and the card snaps to (0,0)).
#   • Auto-close after the primary action — child modals emit their result
#     signal and then call dismiss() (e.g. choice_selected.emit + dismiss in
#     EventModal).
#
# Override hooks:
#   • _dismiss() — close animation. Default: fade + queue_free.
#   • _handle_escape() — reveal-sequence modals (release/endgame/finale)
#     override so the first ESC skips the reveal and the second closes.
#     Sentinel _escape_arms_close is toggled automatically.
#   • _install_scrim_click(scrim_node) — adds an invisible Button over the
#     scrim that calls _dismiss(). Use inside _build_layout() after the scrim
#     has been added.
#   • _attach_full_rect() — anchor self to FULL_RECT plus deferred size.

signal dismissed()

# Sentinel for reveal-sequence modals: first ESC skips the reveal, second
# closes. The default _handle_escape() simply calls _dismiss(); reveal modals
# override the logic.
var _escape_arms_close: bool = true


func _ready() -> void:
	# Modals swallow clicks by default.
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Inherit theme from parent (paper theme) unless one is explicitly set.
	if theme == null and get_parent() is Control:
		theme = (get_parent() as Control).theme


# ESC is handled via _unhandled_input so the focused button only intercepts it
# if it has its own handler; by default the focus owner does not eat ESC, so
# the modal receives the event here.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			_handle_escape()
			get_viewport().set_input_as_handled()


# Default ESC closes immediately. Reveal modals override: first ESC skips the
# reveal (_escape_arms_close = false), second closes.
func _handle_escape() -> void:
	if _escape_arms_close:
		_dismiss()


# Default close: fade + free. Modals with their own animation (pause pop,
# scrim fade) override but must still emit `dismissed` and call queue_free.
func _dismiss() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_callback(func():
		dismissed.emit()
		queue_free())


# Anchor self full-screen with a deferred size. Without the deferred call
# FULL_RECT cannot resolve size in one frame, so the CenterContainer measures
# 0x0 and the card snaps to (0,0).
func _attach_full_rect() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parent_size: Vector2 = get_parent_area_size()
	if parent_size.x > 0 and parent_size.y > 0:
		set_deferred("size", parent_size)


# Drops an invisible Button over the scrim that listens for clicks and calls
# _dismiss(). More robust than gui_input — Godot treats Button presses as
# first-class events and pivot/anchor quirks do not interfere.
func _install_scrim_click(scrim_node: Control) -> void:
	if scrim_node == null:
		return
	var btn := Button.new()
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.pressed.connect(_dismiss)
	scrim_node.add_child(btn)
