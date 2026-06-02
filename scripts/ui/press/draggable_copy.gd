class_name DraggableCopy
extends Control

# Draggable "promo copy" box used by PressDistributionModal for the
# drag-and-drop assignment of review copies to critics.
#
# Lifecycle:
#   1. PressDistributionModal spawns N boxes (N = _copies_total).
#   2. User starts a drag — _get_drag_data() returns the payload.
#   3. A ghost preview appears slightly transparent and rotated.
#   4. On drop over a magazine, PressDistributionModal emits
#      copy_delivered_to_critic.

# Index in the stack (0-based). Travels in the drag payload.
var copy_index: int = 0

# Era id for the box's visual style.
var era_id: String = "era_dawn"

# Game title printed on the box.
var game_title: String = "GAME"

# Genre colour band on the cover.
var genre_color: Color = Color(0.4, 0.6, 0.8)

# True when the copy has already been assigned (greyed out, not draggable).
var is_assigned: bool = false : set = _set_is_assigned

const _BOX_W: int = 52
const _BOX_H: int = 64
const _CORNER: float = 4.0


func _ready() -> void:
	custom_minimum_size = Vector2(_BOX_W, _BOX_H)
	size = Vector2(_BOX_W, _BOX_H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	queue_redraw()


func _set_is_assigned(val: bool) -> void:
	is_assigned = val
	mouse_default_cursor_shape = Control.CURSOR_ARROW if val else Control.CURSOR_POINTING_HAND
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, Vector2(_BOX_W, _BOX_H))
	var alpha: float = 0.35 if is_assigned else 1.0

	# Box body.
	var body_col: Color = Colors.PAPER_2 if not is_assigned else Colors.INK_FAINT
	body_col.a = alpha
	draw_rect(rect, body_col, true, -1.0)

	# Border.
	var border_col: Color = Colors.INK if not is_assigned else Colors.INK_FAINT
	border_col.a = alpha
	draw_rect(rect, border_col, false, 1.5)

	# Coloured genre band along the top edge.
	var stripe := Rect2(Vector2(2, 2), Vector2(_BOX_W - 4, 10))
	var stripe_col: Color = genre_color
	stripe_col.a = alpha * 0.85
	draw_rect(stripe, stripe_col, true)

	# Game title — clipped to 8 chars.
	var title_short: String = game_title.left(8) if game_title.length() > 8 else game_title
	var font: Font = ThemeDB.fallback_font
	var font_size: int = 8
	var text_col: Color = Colors.INK
	text_col.a = alpha
	draw_string(font, Vector2(4, 24), title_short, HORIZONTAL_ALIGNMENT_LEFT, _BOX_W - 8, font_size, text_col)

	# Stack index in the bottom-right — only while the box is still draggable.
	if not is_assigned:
		var idx_text: String = "#%d" % (copy_index + 1)
		var idx_col: Color = Colors.INK_SOFT
		idx_col.a = 0.7
		draw_string(font, Vector2(_BOX_W - 20, _BOX_H - 4), idx_text, HORIZONTAL_ALIGNMENT_LEFT, 20, 7, idx_col)

	# Cross-out overlay for "assigned" state.
	if is_assigned:
		var x_col: Color = Colors.INK_FAINT
		x_col.a = 0.5
		draw_line(Vector2(8, 8), Vector2(_BOX_W - 8, _BOX_H - 8), x_col, 1.5)
		draw_line(Vector2(_BOX_W - 8, 8), Vector2(8, _BOX_H - 8), x_col, 1.5)


# --- Drag API ---
func _get_drag_data(_at: Vector2) -> Variant:
	if is_assigned:
		return null

	# Ghost preview: duplicate with a small tilt and translucency.
	var ghost := duplicate() as Control
	ghost.modulate.a = 0.72
	ghost.rotation_degrees = randf_range(-4.0, 4.0)
	ghost.z_index = 100
	set_drag_preview(ghost)

	return {"type": "press_copy", "copy_index": copy_index}


# Press-down feedback when the player begins dragging this box.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not is_assigned:
			var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			tw.tween_property(self, "scale", Vector2(0.9, 0.9), 0.08)
			tw.tween_property(self, "scale", Vector2(1.0, 1.0), 0.12)
