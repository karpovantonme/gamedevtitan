class_name EraThemeCrossfade
extends CanvasLayer

# Crossfade overlay played when EraThemeManager swaps the root theme. Half a
# second of soft ink fade hides the visual snap of a Theme replacement and
# gives the era change a sense of beat.
#
# Usage: instantiate, add to tree, call _begin(). EraThemeManager does this
# via load("res://scripts/ui/era_theme_crossfade.gd") to avoid autoload
# parse-order coupling.

const FADE_HALF_SEC: float = 0.21

var _rect: ColorRect = null


func _begin() -> void:
	_rect = ColorRect.new()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.0)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rect)
	var tw: Tween = create_tween()
	tw.tween_property(_rect, "color:a", 0.8, FADE_HALF_SEC)
	tw.tween_property(_rect, "color:a", 0.0, FADE_HALF_SEC)
	tw.tween_callback(queue_free)
