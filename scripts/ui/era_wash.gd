class_name EraWash
extends CanvasLayer

# Era-transition wash — paper wipe left-to-right when the era changes.
# The single moment in the game with a large screen-wide gesture, ~1.2s.
# Overlays UI for the duration of the transition.

signal wash_midpoint  # fired at the midpoint, for swapping era assets


func play(era_id: String) -> void:
	var era_color: Color = Colors.for_era(era_id)
	var wash := ColorRect.new()
	wash.color = Colors.PAPER.lerp(era_color, 0.25)  # warm mix
	var vs: Vector2 = get_tree().root.get_viewport().get_visible_rect().size
	wash.size = vs
	wash.position = Vector2(-vs.x, 0)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wash)
	# Left -> centre -> right, signal emitted at the midpoint.
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(wash, "position:x", 0, Spacing.MOTION_ERA * 0.5)
	tw.tween_callback(_emit_midpoint)
	tw.tween_property(wash, "position:x", vs.x, Spacing.MOTION_ERA * 0.5)
	tw.tween_callback(wash.queue_free)
	# Free the EraWash CanvasLayer itself too — otherwise empty layers
	# accumulate across a run (~14 era changes).
	tw.tween_callback(queue_free)


func _emit_midpoint() -> void:
	wash_midpoint.emit()


# Returns the era tint color used by the wash overlay.
static func tint_for(era_id: String) -> Color:
	return Colors.for_era(era_id)
