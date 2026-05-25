class_name ModalBase
extends Control

# Базовый класс для всех модалов игры. Проход 4 / Этап 1 — системное правило.
# Закрепляет общее поведение, которое в Проходе 3 ввели для employee_modal:
#   • ESC закрывает модал (через `_unhandled_input` — фокус-владелец первым).
#   • Клик по scrim'у (пустое место вне карточки) — закрывает.
#   • CenterContainer-обёртка для card'а + `set_deferred("size", get_parent_area_size())`
#     (без этого PRESET_FULL_RECT даёт прилипание к (0,0) на одном кадре).
#   • Auto-close после действия — дочерний модал сам зовёт `dismiss()` после
#     основного действия (например, choice_selected.emit + dismiss в EventModal).
#
# Виртуальные точки расширения:
#   • `_dismiss()` — анимация закрытия. Default — fade + queue_free.
#     Модалы с reveal-секвенцией (release/endgame/finale) переопределяют
#     `_handle_escape()` чтобы первое нажатие ESC скипало reveal, а второе —
#     закрывало. Sentinel `_escape_arms_close` управляется автоматически.
#   • `_install_scrim_click(scrim_node)` — добавляет invisible Button поверх scrim'а
#     для dismiss по клику. Использовать в `_build_layout()` после `add_child(scrim)`.
#   • `_attach_full_rect()` — анкорит self под FULL_RECT + deferred size.
#
# Использование (пример employee_modal — образцовый):
#   class_name EmployeeModal
#   extends ModalBase
#   ...
#   func _ready() -> void:
#       _attach_full_rect()  # вместо ручного set_anchors_preset + set_deferred
#       _build_layout()
#   func _build_layout() -> void:
#       _scrim = ColorRect.new()
#       ...
#       add_child(_scrim)
#       _install_scrim_click(_scrim)  # ESC + клик-по-scrim теперь работают
#       ...

signal dismissed()

# Sentinel для модалов с reveal-секвенцией: первое ESC скипнуло — второе закроет.
# Базовая реализация _handle_escape() сразу зовёт _dismiss(), reveal-модалы
# переопределяют логику.
var _escape_arms_close: bool = true


func _ready() -> void:
	# По умолчанию модал ловит клики (не пропускает сквозь).
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Тема — наследуется от parent (main paper-theme) если не задана явно.
	if theme == null and get_parent() is Control:
		theme = (get_parent() as Control).theme


# ESC обрабатываем через _unhandled_input — focused button (тренировка, choice
# и т.д.) перехватит ESC первой только если у неё свой handler. По умолчанию
# фокус-владелец ESC не съедает, поэтому модал получит событие здесь.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			_handle_escape()
			get_viewport().set_input_as_handled()


# Default ESC — сразу закрыть. Reveal-модалы переопределяют: первое нажатие
# скипает reveal (_escape_arms_close=false), второе — закрывает.
func _handle_escape() -> void:
	if _escape_arms_close:
		_dismiss()


# Default _dismiss — fade + free. Модалы с собственной анимацией (pause-pop,
# scrim-fade) переопределяют, но обязаны эмить `dismissed` и звать `queue_free`.
func _dismiss() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_callback(func():
		dismissed.emit()
		queue_free())


# Установить self полноэкранно + deferred size. Без deferred FULL_RECT не успевает
# рассчитать size за 1 кадр → CenterContainer мерит 0×0 → card прилипает к (0,0).
# Урок 29 CLAUDE.md (Проход 3 / Этап 1).
func _attach_full_rect() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parent_size: Vector2 = get_parent_area_size()
	if parent_size.x > 0 and parent_size.y > 0:
		set_deferred("size", parent_size)


# Поверх scrim'а добавляет невидимую Button которая ловит клик и зовёт _dismiss().
# Это надёжнее чем gui_input — Godot уже знает что Button = клик, не вмешивается
# pivot/anchor поведение.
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
