class_name HiringPile
extends Control

const DraggableCandidateCardScript := preload("res://scripts/ui/hiring/draggable_candidate_card.gd")

# P20-A3: Стопка карточек кандидатов на найм.
# 3-5 верхних карточек видны (со смещением для эффекта стопки), остальные «свёрнуты» снизу.
# При найме (через DnD или кнопку) — карточка убирается, следующая всплывает.
#
# Использование:
#   var pile := HiringPile.new()
#   pile.candidate_hired.connect(_on_candidate_hired)
#   pile.refresh()   # вызвать после изменений команды

signal candidate_hired(candidate_id: String)

# Сколько карточек видно максимум (с полным отображением).
const MAX_VISIBLE_FULL: int = 5
# Смещение стопки: каждая следующая карточка смещена вниз и вправо.
const STACK_OFFSET_Y: float = 6.0
const STACK_OFFSET_X: float = 3.0
# Карточка имеет фиксированную высоту для расчёта стека.
const CARD_HEIGHT: float = 130.0
const CARD_WIDTH: float = 240.0


func _ready() -> void:
	custom_minimum_size = Vector2(CARD_WIDTH + MAX_VISIBLE_FULL * STACK_OFFSET_X,
								  CARD_HEIGHT + MAX_VISIBLE_FULL * STACK_OFFSET_Y + 20.0)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	refresh()


# Перестроить список карточек из HiringManager.candidates().
func refresh() -> void:
	# Удалить всех детей.
	for child in get_children():
		child.queue_free()
	# Строим карточки для незанятых кандидатов.
	var all_candidates: Array = HiringManager.candidates()
	var available: Array = []
	for c in all_candidates:
		var id_value: String = String(c.get("id", ""))
		if not HiringManager.is_already_hired(id_value):
			available.append(c)
	if available.is_empty():
		_show_empty_state()
		return
	# Рисуем снизу вверх (нижние карточки добавляются первыми → z-order ниже).
	# Верхняя (index 0) рисуется последней → поверх всех.
	var count: int = available.size()
	for i in range(count - 1, -1, -1):
		var candidate: Dictionary = available[i]
		# «Ниже» MAX_VISIBLE_FULL — показываем как заглушку (только рамку, не полную карточку).
		var is_full_card: bool = i < MAX_VISIBLE_FULL
		if is_full_card:
			var card: Node = DraggableCandidateCardScript.new()
			# candidate_data и setup() — из DraggableCandidateCard (duck-typing).
			card.set("candidate_data", candidate)
			card.call("setup", candidate)
			(card as Control).custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
			(card as Control).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			# Позиция стека: верхняя карточка (i=0) в исходной позиции,
			# следующие чуть смещены вниз и вправо.
			(card as Control).position = Vector2(float(i) * STACK_OFFSET_X, float(i) * STACK_OFFSET_Y)
			(card as Control).z_index = MAX_VISIBLE_FULL - i  # верхняя карточка — наивысший z.
			card.connect("hire_requested", _on_card_hire_requested)
			add_child(card)
		else:
			# Скрытые карточки — только декоративная рамка внизу стека.
			var stub := _build_stub(i)
			stub.position = Vector2(float(i) * STACK_OFFSET_X, float(i) * STACK_OFFSET_Y)
			stub.z_index = MAX_VISIBLE_FULL - i
			add_child(stub)


func _build_stub(idx: int) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	var sb := StyleBoxFlat.new()
	# Цвет чуть темнее с глубиной.
	var darkness: float = clampf(float(idx - MAX_VISIBLE_FULL) * 0.015, 0.0, 0.10)
	sb.bg_color = Color(0.92 - darkness, 0.89 - darkness, 0.80 - darkness)
	sb.border_color = Color(0.35, 0.28, 0.18, 0.60)
	sb.set_border_width_all(1)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


func _show_empty_state() -> void:
	var lbl := Label.new()
	lbl.text = "Нет доступных кандидатов"
	lbl.add_theme_color_override("font_color", Color(0.55, 0.50, 0.40))
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(lbl)


func _on_card_hire_requested(candidate_id: String) -> void:
	var emp: Employee = HiringManager.hire(candidate_id)
	if emp != null:
		emit_signal("candidate_hired", candidate_id)
		# Пересобрать стопку: нанятый кандидат исчез из пула.
		_animate_top_card_exit(candidate_id)


func _animate_top_card_exit(hired_id: String) -> void:
	# Найти карточку с этим ID и animate её вправо+fade.
	for child in get_children():
		if child.get_script() == DraggableCandidateCardScript:
			var card: Control = child as Control
			# Duck-type доступ к candidate_data через get().
			var card_data: Dictionary = card.get("candidate_data") as Dictionary
			var card_id: String = String(card_data.get("id", "")) if card_data != null else ""
			if card_id == hired_id:
				var tw := card.create_tween()
				tw.tween_property(card, "position:x", card.position.x + 120.0, 0.25)
				tw.parallel().tween_property(card, "modulate:a", 0.0, 0.20)
				tw.tween_callback(refresh)
				return
	# Карточки уже нет (DnD путь уже убрал её) — просто refresh.
	refresh()
