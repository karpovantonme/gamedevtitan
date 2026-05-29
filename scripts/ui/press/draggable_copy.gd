class_name DraggableCopy
extends Control

# P20-A4: Визуальная «коробка с копией игры» — перетаскиваемый объект.
# Используется в PressDistributionModal для drag-and-drop распределения промо-копий.
#
# Жизненный цикл:
#   1. PressDistributionModal создаёт N штук (N = _copies_total).
#   2. Пользователь начинает drag — _get_drag_data() возвращает payload.
#   3. Ghost-превью показывается чуть прозрачным и повёрнутым.
#   4. При drop на журнал — сигнал copy_delivered_to_critic эмитит PressDistributionModal.

# Порядковый номер в стеке (0-based). Нужен для payload.
var copy_index: int = 0

# Era-идентификатор для визуального стиля коробки.
var era_id: String = "era_dawn"

# Имя игры — выводится на коробке.
var game_title: String = "GAME"

# Цвет жанра для обложки.
var genre_color: Color = Color(0.4, 0.6, 0.8)

# Состояние: true если копия уже назначена критику (серая, не перетаскиваемая).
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


# --- Отрисовка коробки ---
func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, Vector2(_BOX_W, _BOX_H))
	var alpha: float = 0.35 if is_assigned else 1.0

	# Тело коробки.
	var body_col: Color = Colors.PAPER_2 if not is_assigned else Colors.INK_FAINT
	body_col.a = alpha
	draw_rect(rect, body_col, true, -1.0)

	# Рамка.
	var border_col: Color = Colors.INK if not is_assigned else Colors.INK_FAINT
	border_col.a = alpha
	draw_rect(rect, border_col, false, 1.5)

	# Цветная полоса жанра сверху (как era_16bit обложка).
	var stripe := Rect2(Vector2(2, 2), Vector2(_BOX_W - 4, 10))
	var stripe_col: Color = genre_color
	stripe_col.a = alpha * 0.85
	draw_rect(stripe, stripe_col, true)

	# Название игры (2 строки максимум, очень мелко).
	var title_short: String = game_title.left(8) if game_title.length() > 8 else game_title
	var font: Font = ThemeDB.fallback_font
	var font_size: int = 8
	var text_col: Color = Colors.INK
	text_col.a = alpha
	draw_string(font, Vector2(4, 24), title_short, HORIZONTAL_ALIGNMENT_LEFT, _BOX_W - 8, font_size, text_col)

	# Порядковый номер (маленький, внизу справа) — только когда не назначена.
	if not is_assigned:
		var idx_text: String = "#%d" % (copy_index + 1)
		var idx_col: Color = Colors.INK_SOFT
		idx_col.a = 0.7
		draw_string(font, Vector2(_BOX_W - 20, _BOX_H - 4), idx_text, HORIZONTAL_ALIGNMENT_LEFT, 20, 7, idx_col)

	# Крестик «назначена» поверх.
	if is_assigned:
		var x_col: Color = Colors.INK_FAINT
		x_col.a = 0.5
		draw_line(Vector2(8, 8), Vector2(_BOX_W - 8, _BOX_H - 8), x_col, 1.5)
		draw_line(Vector2(_BOX_W - 8, 8), Vector2(8, _BOX_H - 8), x_col, 1.5)


# --- Drag API ---
func _get_drag_data(_at: Vector2) -> Variant:
	if is_assigned:
		return null

	# Ghost-превью: duplicate + небольшой наклон + полупрозрачность.
	var ghost := duplicate() as Control
	ghost.modulate.a = 0.72
	ghost.rotation_degrees = randf_range(-4.0, 4.0)
	ghost.z_index = 100
	# Центрировать preview под курсором.
	set_drag_preview(ghost)

	return {"type": "press_copy", "copy_index": copy_index}


# Hover-подсветка при начале drag над данной коробкой.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not is_assigned:
			# Лёгкое визуальное нажатие — scale через Tween.
			var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			tw.tween_property(self, "scale", Vector2(0.9, 0.9), 0.08)
			tw.tween_property(self, "scale", Vector2(1.0, 1.0), 0.12)
