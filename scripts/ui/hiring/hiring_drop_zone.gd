class_name HiringDropZone
extends Control

const DraggableCandidateCardScript := preload("res://scripts/ui/hiring/draggable_candidate_card.gd")

# P20-A3: Зона drop в студии для найма через drag-and-drop.
# Размещается как child StudioRoom'а через _ready() studio_room.gd.
# При drop валидного candidate — вызывает HiringManager.hire() и уведомляет pile.
#
# Визуальный feedback:
#   - Зона нормально — тонкая пунктирная рамка «бросить сюда».
#   - При hover (can_drop_data) — подсветка тёплым amber.
#   - При успешном drop — flash зелёного, потом fade к обычному состоянию.

signal candidate_dropped(candidate_id: String)

# Цвета зоны.
const COLOR_NORMAL_BG: Color = Color(0.30, 0.22, 0.10, 0.08)
const COLOR_NORMAL_BORDER: Color = Color(0.55, 0.42, 0.18, 0.50)
const COLOR_HOVER_BG: Color = Color(0.75, 0.55, 0.15, 0.18)
const COLOR_HOVER_BORDER: Color = Color(0.80, 0.58, 0.10, 0.90)
const COLOR_DROP_FLASH: Color = Color(0.20, 0.65, 0.30, 0.35)

var _is_hovering: bool = false
var _sb: StyleBoxFlat


func _ready() -> void:
	# Зона занимает нижнюю часть студии (подбирается через size в studio_room).
	custom_minimum_size = Vector2(200, 60)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_sb = StyleBoxFlat.new()
	_sb.bg_color = COLOR_NORMAL_BG
	_sb.border_color = COLOR_NORMAL_BORDER
	_sb.set_border_width_all(2)
	_sb.border_blend = true
	_sb.corner_radius_top_left = 8
	_sb.corner_radius_top_right = 8
	_sb.corner_radius_bottom_left = 8
	_sb.corner_radius_bottom_right = 8

	# Нет встроенного PanelContainer — рисуем через _draw + StyleBox.
	add_to_group("hiring_drop_zones")
	# Сброс hover-подсветки когда мышь уходит с зоны.
	mouse_exited.connect(func(): _set_hover(false))

	var lbl := Label.new()
	lbl.text = "Перетащи кандидата сюда"
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.55, 0.42, 0.18, 0.80))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lbl)


func _draw() -> void:
	if _sb != null:
		_sb.draw(get_canvas_item(), Rect2(Vector2.ZERO, size))


# ─── Drag-and-drop protocol ─────────────────────────────────────────────────

func _drop_data(_at: Vector2, data: Variant) -> void:
	# Type-guard: защита от drop из стороннего источника (гонка drag).
	if not data is Dictionary:
		return
	var candidate_id: String = String(data.get("candidate_id", ""))
	if candidate_id == "":
		return

	# Сказать карточке что drop принят — чтобы она не делала animate_return.
	var card: Control = data.get("card", null)
	if card != null and is_instance_valid(card) and card.has_method("mark_dropped"):
		card.mark_dropped()

	var emp: Employee = HiringManager.hire(candidate_id)
	if emp == null:
		# Не удалось нанять (нет денег или уже нанят) — flash красного.
		_flash_fail()
		return

	# Успешный найм.
	emit_signal("candidate_dropped", candidate_id)
	_flash_success()

	# Уведомить hiring pile / modal через group.
	get_tree().call_group("hiring_modals", "on_candidate_hired_dnd", candidate_id)
	get_tree().call_group("hiring_piles", "refresh")


# ─── Hover feedback ─────────────────────────────────────────────────────────

# Godot 4.x: нет NOTIFICATION_DRAG_ENTER/EXIT на Control.
# Используем _can_drop_data как триггер hover — Godot вызывает его каждый frame
# пока drag-cursor над этим Control. Сброс — через _process пока drag не активен.
func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	var is_valid: bool = data is Dictionary and data.get("type", "") == "candidate"
	if is_valid and not _is_hovering:
		_set_hover(true)
	elif not is_valid and _is_hovering:
		_set_hover(false)
	return is_valid


func _set_hover(val: bool) -> void:
	_is_hovering = val
	if _sb == null:
		return
	if val:
		_sb.bg_color = COLOR_HOVER_BG
		_sb.border_color = COLOR_HOVER_BORDER
	else:
		_sb.bg_color = COLOR_NORMAL_BG
		_sb.border_color = COLOR_NORMAL_BORDER
	queue_redraw()


func _flash_success() -> void:
	_sb.bg_color = COLOR_DROP_FLASH
	queue_redraw()
	var tw := create_tween()
	tw.tween_interval(0.25)
	tw.tween_callback(func():
		_sb.bg_color = COLOR_NORMAL_BG
		_sb.border_color = COLOR_NORMAL_BORDER
		queue_redraw()
	)


func _flash_fail() -> void:
	_sb.bg_color = Color(0.75, 0.12, 0.08, 0.25)
	queue_redraw()
	var tw := create_tween()
	tw.tween_interval(0.30)
	tw.tween_callback(func():
		_sb.bg_color = COLOR_NORMAL_BG
		_sb.border_color = COLOR_NORMAL_BORDER
		queue_redraw()
	)
