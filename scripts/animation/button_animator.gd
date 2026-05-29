class_name ButtonAnimator
extends Node

# P20-A2 / Слой 4 — Hover-эффекты на кнопках.
#
# Компонент. Прикрепляется к Button как child:
#   button.add_child(ButtonAnimator.new())
#
# При _ready() сам ищет родителя-Button, подписывается на mouse_entered /
# mouse_exited / pressed. Hover → scale 1.05, click → squash 0.92, disabled →
# opacity 0.5.
#
# Use case:
#   for child in hud_inner.get_children():
#       if child is Button:
#           child.add_child(ButtonAnimator.new())
#
# Safety:
#   - Если parent — НЕ Button (или Button дисконнектится) — silently skips.
#   - При queue_free корректно отписывается (Godot обнуляет connect'ы).
#   - В _exit_tree() возвращаем scale/opacity к норме чтобы при reparent'е не
#     остались поломанные значения.

var _btn: Button
var _is_hovered: bool = false
var _orig_scale: Vector2 = Vector2.ONE
var _orig_modulate_a: float = 1.0
var _hover_tween: Tween


func _ready() -> void:
	_btn = get_parent() as Button
	if _btn == null:
		# Parent — не Button. Silently отключаемся — не push_error, чтобы
		# не загромождать лог если по ошибке прикрепили к не-Button.
		return
	_orig_scale = _btn.scale
	_orig_modulate_a = _btn.modulate.a
	# Pivot ставим в центр для squash/scale без смещения. Если caller сам
	# управляет pivot_offset — он переопределит после add_child.
	_btn.pivot_offset = _btn.size * 0.5
	_btn.mouse_entered.connect(_on_mouse_entered)
	_btn.mouse_exited.connect(_on_mouse_exited)
	_btn.pressed.connect(_on_pressed)
	# Disabled state — реагируем на изменения через signal. Button сам не
	# имеет changed-signal для disabled, но мы можем проверять при events.
	# Применяем сразу.
	_apply_disabled_visual()


func _exit_tree() -> void:
	if _btn != null and is_instance_valid(_btn):
		_btn.scale = _orig_scale
		_btn.modulate.a = _orig_modulate_a


func _process(_delta: float) -> void:
	# Cheap-check disabled state каждый frame — если parent изменил .disabled,
	# подхватываем без явного signal'а.
	if _btn != null and is_instance_valid(_btn):
		_apply_disabled_visual()


# ─────────────────────────────────────────────────────────────────────
# Handlers
# ─────────────────────────────────────────────────────────────────────

func _on_mouse_entered() -> void:
	if _btn == null or _btn.disabled:
		return
	_is_hovered = true
	# Pivot пересчитываем — size мог измениться (resize HUD).
	_btn.pivot_offset = _btn.size * 0.5
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = _btn.create_tween()
	_hover_tween.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(_btn, "scale", _orig_scale * 1.05, 0.10)


func _on_mouse_exited() -> void:
	if _btn == null:
		return
	_is_hovered = false
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = _btn.create_tween()
	_hover_tween.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(_btn, "scale", _orig_scale, 0.12)


func _on_pressed() -> void:
	if _btn == null or _btn.disabled:
		return
	# Squash — короткая последовательность scale 0.92 → 1.0 (или к hover-scale
	# если кнопка под hover).
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	var return_scale: Vector2 = _orig_scale * 1.05 if _is_hovered else _orig_scale
	_btn.pivot_offset = _btn.size * 0.5
	_hover_tween = _btn.create_tween()
	_hover_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(_btn, "scale", _orig_scale * 0.92, 0.06)
	_hover_tween.tween_property(_btn, "scale", return_scale, 0.10)


# Disabled state: alpha 0.5 (видимость есть, но кнопка не активна на вид).
func _apply_disabled_visual() -> void:
	if _btn == null:
		return
	if _btn.disabled:
		if not is_equal_approx(_btn.modulate.a, _orig_modulate_a * 0.5):
			_btn.modulate.a = _orig_modulate_a * 0.5
	else:
		if not is_equal_approx(_btn.modulate.a, _orig_modulate_a):
			_btn.modulate.a = _orig_modulate_a


# ─────────────────────────────────────────────────────────────────────
# Static helper — массовое прикрепление
# ─────────────────────────────────────────────────────────────────────

# Проходит по children парента и прикрепляет ButtonAnimator к каждому Button
# (включая вложенные через recurse=true). Удобно для HUD'а.
static func attach_to_buttons_in(parent: Node, recurse: bool = true) -> int:
	if parent == null:
		return 0
	var count: int = 0
	var stack: Array = [parent]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for child in n.get_children():
			if child is Button:
				# Skip если уже есть ButtonAnimator.
				var already: bool = false
				for sub in child.get_children():
					if sub is ButtonAnimator:
						already = true
						break
				if not already:
					(child as Button).add_child(ButtonAnimator.new())
					count += 1
			if recurse and child is Node:
				stack.push_back(child)
	return count
