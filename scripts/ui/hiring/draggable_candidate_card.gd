class_name DraggableCandidateCard
extends Control

# P20-A3: Draggable карточка кандидата на найм.
# Реализует Godot 4.x drag-and-drop через _get_drag_data / _notification(DRAG_END).
# Параллельная тактика к кнопке «Нанять» — обе работают независимо.
#
# Визуальный feedback при drag:
#   - Карточка слегка наклоняется (rotation_degrees → 3°) и чуть вырастает (scale → 1.05).
#   - Ghost-превью полупрозрачный (alpha 0.8), повёрнут на 5°.
#   - При miss (NOTIFICATION_DRAG_END без drop) — Tween назад: scale 1.0, rotation 0°, opacity 1.
#
# Сигналы:
#   hire_requested(candidate_id) — кнопка «Нанять» (классический путь).
#   hired_via_dnd(candidate_id) — drag-and-drop путь (вызывается из HiringDropZone через group).

signal hire_requested(candidate_id: String)

var candidate_data: Dictionary  # из HiringManager.candidates()

# Внутренние references.
var _name_label: Label
var _role_label: Label
var _salary_label: Label
var _cost_label: Label
var _hire_btn: Button
var _skills_bar: Control

# Флаг — был ли drop засчитан (ставится через mark_dropped).
var _drop_was_accepted: bool = false

# Оригинальные transform-параметры для возврата при miss.
var _orig_rotation: float = 0.0
var _orig_scale: Vector2 = Vector2.ONE


func _ready() -> void:
	_orig_rotation = rotation_degrees
	_orig_scale = scale
	add_to_group("candidate_cards")
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Минимальный размер карточки.
	custom_minimum_size = Vector2(220, 110)


# ─── Построение визуала ─────────────────────────────────────────────────────

func setup(candidate: Dictionary) -> void:
	candidate_data = candidate
	_build_card()


func _build_card() -> void:
	# Очистить детей.
	for child in get_children():
		child.queue_free()

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(panel)

	# StyleBox — тёплая бумага, ink border.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.97, 0.95, 0.88)       # paper warm
	sb.border_color = Color(0.20, 0.16, 0.10)   # ink dark
	sb.set_border_width_all(1)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(vbox)

	# Имя + роль.
	_name_label = Label.new()
	_name_label.text = String(candidate_data.get("name", "?"))
	_name_label.add_theme_font_size_override("font_size", 13)
	_name_label.add_theme_color_override("font_color", Color(0.12, 0.10, 0.06))
	_name_label.clip_text = true
	vbox.add_child(_name_label)

	_role_label = Label.new()
	_role_label.text = _role_text()
	_role_label.add_theme_font_size_override("font_size", 10)
	_role_label.add_theme_color_override("font_color", Color(0.45, 0.38, 0.25))
	vbox.add_child(_role_label)

	# Навыки — горизонтальный набор bars.
	_skills_bar = _build_skills_bar()
	vbox.add_child(_skills_bar)

	# ЗП и стоимость найма.
	var cost_row := HBoxContainer.new()
	cost_row.add_theme_constant_override("separation", 6)
	vbox.add_child(cost_row)

	_salary_label = Label.new()
	_salary_label.text = "%.0f$/нед" % float(candidate_data.get("salary", 0))
	_salary_label.add_theme_font_size_override("font_size", 10)
	_salary_label.add_theme_color_override("font_color", Color(0.35, 0.30, 0.20))
	_salary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cost_row.add_child(_salary_label)

	_cost_label = Label.new()
	var cost: float = HiringManager.hire_cost(candidate_data)
	_cost_label.text = "Найм: %.0f$" % cost
	_cost_label.add_theme_font_size_override("font_size", 10)
	_cost_label.add_theme_color_override("font_color", Color(0.60, 0.20, 0.10))
	cost_row.add_child(_cost_label)

	# Кнопка «Нанять» — классический путь, остаётся как fallback.
	_hire_btn = Button.new()
	var can: bool = HiringManager.can_hire(candidate_data)
	_hire_btn.text = "Нанять" if can else "Недоступно"
	_hire_btn.disabled = not can
	_hire_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hire_btn.pressed.connect(_on_hire_btn_pressed)
	vbox.add_child(_hire_btn)

	# Подсказка drag.
	var tip := Label.new()
	tip.text = "или перетащи в студию"
	tip.add_theme_font_size_override("font_size", 9)
	tip.add_theme_color_override("font_color", Color(0.55, 0.50, 0.40))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.visible = can
	vbox.add_child(tip)


func _role_text() -> String:
	var skills: Dictionary = candidate_data.get("skills", {})
	var best_skill: String = "design"
	var best_val: float = 0.0
	for sk in skills.keys():
		if float(skills[sk]) > best_val:
			best_val = float(skills[sk])
			best_skill = String(sk)
	var map: Dictionary = {
		"design": "Дизайнер",
		"code": "Программист",
		"art": "Художник",
		"sound": "Звукорежиссёр",
	}
	return map.get(best_skill, "Специалист")


func _build_skills_bar() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var skills: Dictionary = candidate_data.get("skills", {})
	var order: Array[String] = ["design", "code", "art", "sound"]
	var glyphs: Dictionary = {"design": "D", "code": "C", "art": "A", "sound": "S"}
	for sk in order:
		if not skills.has(sk):
			continue
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 2)
		var g := Label.new()
		g.text = glyphs.get(sk, sk[0].to_upper())
		g.add_theme_font_size_override("font_size", 8)
		g.add_theme_color_override("font_color", Color(0.45, 0.38, 0.25))
		g.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(g)
		var bar := ProgressBar.new()
		bar.value = float(skills[sk]) * 100.0
		bar.max_value = 100.0
		bar.custom_minimum_size = Vector2(30, 6)
		bar.show_percentage = false
		cell.add_child(bar)
		row.add_child(cell)
	return row


# ─── Drag-and-drop ──────────────────────────────────────────────────────────

func _get_drag_data(_at: Vector2) -> Variant:
	if not HiringManager.can_hire(candidate_data):
		return null
	_drop_was_accepted = false
	# Visual feedback — наклон + масштаб.
	var tw := create_tween()
	tw.tween_property(self, "rotation_degrees", 3.0, 0.10)
	tw.parallel().tween_property(self, "scale", Vector2(1.05, 1.05), 0.10)
	# Ghost-превью.
	var preview := _build_drag_preview()
	set_drag_preview(preview)
	return {"type": "candidate", "candidate_id": String(candidate_data.get("id", "")), "card": self}


func _build_drag_preview() -> Control:
	# Дублируем карточку, делаем полупрозрачной и наклоняем.
	var ghost := PanelContainer.new()
	ghost.custom_minimum_size = Vector2(200, 90)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.97, 0.95, 0.88, 0.80)
	sb.border_color = Color(0.55, 0.40, 0.15, 0.90)
	sb.set_border_width_all(2)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.set_content_margin_all(8)
	ghost.add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	ghost.add_child(vb)

	var nl := Label.new()
	nl.text = String(candidate_data.get("name", "?"))
	nl.add_theme_font_size_override("font_size", 13)
	nl.add_theme_color_override("font_color", Color(0.12, 0.10, 0.06))
	vb.add_child(nl)

	var rl := Label.new()
	rl.text = _role_text()
	rl.add_theme_font_size_override("font_size", 10)
	rl.add_theme_color_override("font_color", Color(0.45, 0.38, 0.25))
	vb.add_child(rl)

	var il := Label.new()
	il.text = "  перетащи в студию  "
	il.add_theme_font_size_override("font_size", 9)
	il.add_theme_color_override("font_color", Color(0.60, 0.40, 0.10))
	il.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(il)

	ghost.rotation_degrees = 5.0
	ghost.modulate.a = 0.85
	return ghost


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		if not _drop_was_accepted:
			_animate_return()


func _animate_return() -> void:
	# Карточка возвращается в исходное положение.
	var tw := create_tween()
	tw.tween_property(self, "scale", _orig_scale, 0.20).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.parallel().tween_property(self, "rotation_degrees", _orig_rotation, 0.20)
	tw.parallel().tween_property(self, "modulate:a", 1.0, 0.15)


# Вызывается из HiringDropZone после успешного drop.
func mark_dropped() -> void:
	_drop_was_accepted = true


# ─── Кнопка «Нанять» (классический путь) ────────────────────────────────────

func _on_hire_btn_pressed() -> void:
	var candidate_id: String = String(candidate_data.get("id", ""))
	if candidate_id == "":
		return
	emit_signal("hire_requested", candidate_id)
