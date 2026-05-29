class_name ButtonSwapManipulator
extends RefCounted

# Проход 21 / A4 — Слой 2 «Ломка UI».
# ButtonSwapManipulator — служба для манипуляции UI «изнутри».
#
# Три операции:
#   • swap_buttons(a, b, duration)      — анимированный обмен позициями двух Button-ов.
#   • random_swap_in_panel(panel)       — выбрать случайные 2 не-«критические» кнопки
#                                         в подузлах panel и поменять их местами.
#   • move_to_corner(button, corner)    — переместить кнопку в один из 4 углов
#                                         родителя (0 TL, 1 TR, 2 BR, 3 BL).
#
# «Не-критическая» кнопка — у которой `get_meta("critical", false)` == false.
# Критические (закрыть модал, выйти из финала и т.д.) помечаются вызовом
# mark_critical(btn). Если все кнопки критические — swap не делается.
#
# ВАЖНО про координаты. Button может располагаться в Container (HBox/VBox)
# или быть «свободным» в Control. В Container Layout перетирает position
# каждый кадр — swap визуально «отменится». Поэтому swap осмыслен только для
# Button-ов, у которых родитель НЕ Container (или Container с
# `set_sort_children` отключённым). random_swap_in_panel игнорирует кнопки
# внутри Container.
#
# Счётчики:
#   GameState.ui_manipulations_count += 1 при каждом успешном swap.
#   GameState.broke_ui_count          += 1 (фиксируем «ломку», влияет на Ending.BREAKER).

const META_CRITICAL := "critical"

# Помечает кнопку как критическую — её НЕ выберут для swap'а.
static func mark_critical(btn: Button) -> void:
	if btn == null:
		return
	btn.set_meta(META_CRITICAL, true)


static func is_critical(btn: Button) -> bool:
	if btn == null:
		return true
	return bool(btn.get_meta(META_CRITICAL, false))


# Анимированный обмен позициями двух Button-ов.
# Работает на абсолютных position-ах внутри общего родителя или
# на global_position если родители разные.
static func swap_buttons(a: Button, b: Button, duration: float = 0.3) -> void:
	if a == null or b == null:
		return
	if not a.is_inside_tree() or not b.is_inside_tree():
		return
	if is_critical(a) or is_critical(b):
		return

	var tree: SceneTree = a.get_tree()
	if tree == null:
		return

	# Свободный режим: меняем locals если общий родитель.
	var common_parent: Node = a.get_parent() if a.get_parent() == b.get_parent() else null
	if common_parent != null and not (common_parent is Container):
		var pa: Vector2 = a.position
		var pb: Vector2 = b.position
		var ta: Tween = a.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		ta.tween_property(a, "position", pb, duration)
		var tb: Tween = b.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tb.tween_property(b, "position", pa, duration)
	else:
		# Fallback: global_position swap (родители разные или Container — анимация
		# может «вернуться» если родитель Container, но мы хотя бы пробуем).
		var ga: Vector2 = a.global_position
		var gb: Vector2 = b.global_position
		var ta2: Tween = a.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		ta2.tween_property(a, "global_position", gb, duration)
		var tb2: Tween = b.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tb2.tween_property(b, "global_position", ga, duration)

	_bump_counters()


# Выбрать случайные 2 не-критические Button-ы среди прямых детей panel
# (рекурсивно, но не залезая внутрь под-модалов) и поменять местами.
# Возвращает true если swap успешно выполнен.
static func random_swap_in_panel(panel: Control) -> bool:
	if panel == null or not panel.is_inside_tree():
		return false
	var candidates: Array[Button] = []
	_collect_buttons(panel, candidates, 0, 4)  # depth limit 4
	if candidates.size() < 2:
		return false
	# RNG — детерминированный seed не критичен (это UI-шалость).
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var i: int = rng.randi_range(0, candidates.size() - 1)
	var j: int = rng.randi_range(0, candidates.size() - 1)
	var guard: int = 0
	while j == i and guard < 8:
		j = rng.randi_range(0, candidates.size() - 1)
		guard += 1
	if j == i:
		return false
	swap_buttons(candidates[i], candidates[j], 0.3)
	# Narrator: «Заметил, что кнопки переехали?»
	_notify_narrator("noticed_swap")
	return true


# Переместить кнопку в один из 4 углов области родителя.
# corner: 0 = top-left, 1 = top-right, 2 = bottom-right, 3 = bottom-left.
static func move_to_corner(button: Button, corner: int) -> void:
	if button == null or not button.is_inside_tree():
		return
	if is_critical(button):
		return
	var parent_ctl: Control = button.get_parent() as Control
	if parent_ctl == null:
		return
	if parent_ctl is Container:
		# Container перетрёт — для корнера нужен свободный родитель.
		return
	var area: Vector2 = parent_ctl.size
	var btn_size: Vector2 = button.size
	var margin: float = 8.0
	var target := Vector2.ZERO
	match corner:
		0:
			target = Vector2(margin, margin)
		1:
			target = Vector2(area.x - btn_size.x - margin, margin)
		2:
			target = Vector2(area.x - btn_size.x - margin, area.y - btn_size.y - margin)
		3:
			target = Vector2(margin, area.y - btn_size.y - margin)
		_:
			target = Vector2(margin, margin)
	var tw: Tween = button.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(button, "position", target, 0.4)
	_bump_counters()


# «Само-клик» по случайной не-критической кнопке из panel.
# Используется при Свободе воли < 50 (см. settings_modal.gd).
# Возвращает true если эмит был.
static func auto_press_random(panel: Control) -> bool:
	if panel == null or not panel.is_inside_tree():
		return false
	var candidates: Array[Button] = []
	_collect_buttons(panel, candidates, 0, 4)
	if candidates.is_empty():
		return false
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var pick: Button = candidates[rng.randi_range(0, candidates.size() - 1)]
	if not pick.disabled:
		pick.emit_signal("pressed")
		# Это тоже «ломка» — игрок видит как кнопка нажалась сама.
		GameState.set("broke_ui_count", int(GameState.get("broke_ui_count")) + 1)
		return true
	return false


# === internals ===

static func _collect_buttons(node: Node, acc: Array[Button], depth: int, max_depth: int) -> void:
	if depth > max_depth:
		return
	for child in node.get_children():
		if child is Button:
			var b: Button = child as Button
			if not is_critical(b) and b.visible:
				acc.append(b)
		# Не лезем внутрь под-модалов (есть group или meta).
		if child is Node and not (child is Window):
			_collect_buttons(child, acc, depth + 1, max_depth)


static func _bump_counters() -> void:
	# GameState — autoload. Поля могут быть ещё не объявлены, если A1 не докатил
	# — поэтому используем set/get с defaults.
	var ui_m: int = int(GameState.get("ui_manipulations_count"))
	var broke: int = int(GameState.get("broke_ui_count"))
	GameState.set("ui_manipulations_count", ui_m + 1)
	GameState.set("broke_ui_count", broke + 1)


static func _notify_narrator(reaction_key: String) -> void:
	var narrator: Node = Engine.get_main_loop().root.get_node_or_null("Narrator") if Engine.get_main_loop() != null else null
	if narrator != null and narrator.has_method("react"):
		narrator.call("react", reaction_key)
