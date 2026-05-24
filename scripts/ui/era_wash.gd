class_name EraWash
extends CanvasLayer

# Era-transition wash — paper-wipe слева направо при смене эпохи.
# HANDOFF §6.5: «единственное место, где мы делаем большое движение».
# Длительность ~1.2s. Перекрывает UI на время перехода.

signal wash_midpoint  # вызывается на середине, для смены era assets


func play(era_id: String) -> void:
	# Tint от эры — добавляет цвет к paper-wash.
	var era_color: Color = Colors.for_era(era_id)
	var wash := ColorRect.new()
	wash.color = Colors.PAPER.lerp(era_color, 0.25)  # тёплый mix
	var vs: Vector2 = get_tree().root.get_viewport().get_visible_rect().size
	wash.size = vs
	wash.position = Vector2(-vs.x, 0)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wash)
	# Tween: слева → центр → справа, в середине emit signal.
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(wash, "position:x", 0, Spacing.MOTION_ERA * 0.5)
	tw.tween_callback(_emit_midpoint)
	tw.tween_property(wash, "position:x", vs.x, Spacing.MOTION_ERA * 0.5)
	tw.tween_callback(wash.queue_free)
	# P10-A2: сам EraWash (CanvasLayer) тоже free'ится — иначе за партию
	# накапливаются пустые висячие слои (~14 смен эпох).
	tw.tween_callback(queue_free)


func _emit_midpoint() -> void:
	wash_midpoint.emit()
