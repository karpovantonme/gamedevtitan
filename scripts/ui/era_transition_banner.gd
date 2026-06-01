class_name EraTransitionBanner
extends CanvasLayer

# Pass 30 / Stream A — "the new era arrived" full-screen moment.
# Sibling to EraWash (which is a paper-wipe between eras). This banner is the
# *named* moment — the year, the era name, the tagline — held briefly so the
# player feels the turning page before HUD goes back to its usual rhythm.
#
# Self-contained: instantiate, call show_for(...), it adds itself to the tree,
# plays the fade-in/hold/fade-out tween, then queue_frees itself. No coupling
# to event_modal — wiring it into the "era_transition" event dismissal lives
# in Stream D's modal layer (TODO P30.1).
#
# Usage:
#   var banner := EraTransitionBanner.new()
#   parent.add_child(banner)
#   banner.show_for("era_cd", "CD/3D", "1996–2001 · Прыжок в третье измерение")

const HOLD_SECONDS: float = 2.4
const FADE_SECONDS: float = 0.4

# Optional callback fired once the banner is done. Mostly so the trigger can
# resume time or queue the next event.
signal banner_dismissed


func show_for(era_id: String, era_name: String, tagline: String) -> void:
	# Background tint — same era color EraWash uses, kept faint so HUD shows through.
	var bg := ColorRect.new()
	bg.color = Colors.PAPER.lerp(Colors.for_era(era_id), 0.35)
	bg.color.a = 0.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP  # eat clicks during banner
	var vs: Vector2 = get_tree().root.get_viewport().get_visible_rect().size
	bg.size = vs
	bg.position = Vector2.ZERO
	add_child(bg)

	# Centered stack: big "year + era name" + tagline.
	var year_int: int = TimeManager.get_year()
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.anchor_left = 0.0
	stack.anchor_top = 0.0
	stack.anchor_right = 1.0
	stack.anchor_bottom = 1.0
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(stack)

	var title := Label.new()
	title.text = "%d — Эпоха «%s»" % [year_int, era_name]
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Colors.INK)
	title.add_theme_font_size_override("font_size", 48)
	stack.add_child(title)

	if tagline != "":
		var sub := Label.new()
		sub.text = tagline
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub.add_theme_color_override("font_color", Colors.INK_FAINT)
		sub.add_theme_font_size_override("font_size", 22)
		stack.add_child(sub)

	# Tween: fade in → hold → fade out → cleanup.
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(bg, "color:a", 0.92, FADE_SECONDS)
	tw.tween_interval(HOLD_SECONDS)
	tw.tween_property(bg, "color:a", 0.0, FADE_SECONDS)
	tw.tween_callback(_finish)


func _finish() -> void:
	banner_dismissed.emit()
	queue_free()
