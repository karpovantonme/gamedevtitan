extends Node

# P7-S4A — hover feedback smoke test.
# Проверяет что mouse_entered / mouse_exited подключены на:
#   1. Аватаре сотрудника (Button wrap в StudioRoom).
#   2. Плакате проекта (_ProjectPoster в StudioRoom).
#   3. Миниатюре полки (Button в phase_0_ui._studio_shelf).
#
# Запуск headless:
#   Godot --headless --path . -- --p7s4a-hover-smoke
#
# Exit 0 = все проверки прошли.
# Exit 1 = хотя бы одна провалилась.

const WAIT_UI: float = 1.0
const WAIT_SHORT: float = 0.4

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P7-S4A hover-smoke: старт ===")

	await _wait(0.3)
	# Пропускаем пролог.
	if GameState.prologue_state == "in_progress":
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(WAIT_UI)

	# Нужна команда.
	if GameState.team.is_empty():
		for emp in TeamManager.create_starting_team():
			GameState.add_employee(emp)
	if GameState.team.is_empty():
		_fail("GameState.team пусто — нет сотрудников")
		_finish()
		return

	# === Тест 1: аватар — mouse_entered / mouse_exited подключены ===
	print("[P7-S4A] Тест 1: hover-сигналы на аватаре")
	var studio_room: Node = _find_studio_room()
	if studio_room == null:
		_fail("StudioRoom не найден")
		_finish()
		return

	var avatar_ctrl: Control = _find_avatar_in_room(studio_room)
	if avatar_ctrl == null:
		_fail("Тест 1: аватар-контрол не найден в StudioRoom")
	else:
		var entered_conns: Array = avatar_ctrl.mouse_entered.get_connections()
		var exited_conns: Array = avatar_ctrl.mouse_exited.get_connections()
		if entered_conns.is_empty():
			_fail("Тест 1: mouse_entered НЕ подключён на аватаре")
		else:
			print("[P7-S4A] Тест 1a: OK — mouse_entered подключён на аватаре (%d handlers)" % entered_conns.size())
		if exited_conns.is_empty():
			_fail("Тест 1: mouse_exited НЕ подключён на аватаре")
		else:
			print("[P7-S4A] Тест 1b: OK — mouse_exited подключён на аватаре (%d handlers)" % exited_conns.size())
		# Проверяем cursor shape.
		if avatar_ctrl.mouse_default_cursor_shape != Control.CURSOR_POINTING_HAND:
			_fail("Тест 1: cursor_shape != CURSOR_POINTING_HAND на аватаре")
		else:
			print("[P7-S4A] Тест 1c: OK — CURSOR_POINTING_HAND на аватаре")

	# === Тест 2: плакат — mouse_entered / mouse_exited подключены ===
	print("[P7-S4A] Тест 2: hover-сигналы на плакате")
	# Нужен активный проект чтобы плакат появился.
	if not GameState.has_active_project():
		if GameState.money < 5000.0:
			GameState.money = 5000.0
		ProjectManager.start_project("P7S4A-hover-test", "rpg", "fantasy", "home_pc",
			{"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25})
		await _wait(WAIT_SHORT)

	var poster_ctrl: Control = _find_poster_in_room(studio_room)
	if poster_ctrl == null:
		_fail("Тест 2: _project_poster не найден в StudioRoom (проект есть: %s)" % GameState.has_active_project())
	else:
		var entered_conns: Array = poster_ctrl.mouse_entered.get_connections()
		var exited_conns: Array = poster_ctrl.mouse_exited.get_connections()
		if entered_conns.is_empty():
			_fail("Тест 2: mouse_entered НЕ подключён на плакате")
		else:
			print("[P7-S4A] Тест 2a: OK — mouse_entered подключён на плакате (%d handlers)" % entered_conns.size())
		if exited_conns.is_empty():
			_fail("Тест 2: mouse_exited НЕ подключён на плакате")
		else:
			print("[P7-S4A] Тест 2b: OK — mouse_exited подключён на плакате (%d handlers)" % exited_conns.size())
		if poster_ctrl.mouse_default_cursor_shape != Control.CURSOR_POINTING_HAND:
			_fail("Тест 2: cursor_shape != CURSOR_POINTING_HAND на плакате")
		else:
			print("[P7-S4A] Тест 2c: OK — CURSOR_POINTING_HAND на плакате")

	# === Тест 3: миниатюра полки — mouse_entered / mouse_exited подключены ===
	print("[P7-S4A] Тест 3: hover-сигналы на миниатюре полки")
	# Нужен хотя бы один релиз.
	if GameState.released_games.is_empty():
		# Завершаем проект напрямую.
		if GameState.has_active_project():
			var proj: Project = GameState.current_project
			for stage in Project.STAGES:
				proj.progress[stage] = proj.budget
			ReleaseManager.release_game(proj)
			await _wait(0.5)

	var shelf_mini: Control = _find_shelf_mini()
	if shelf_mini == null:
		print("[P7-S4A] Тест 3: пропущен — полка пуста (released_games=%d)" % GameState.released_games.size())
	else:
		var entered_conns: Array = shelf_mini.mouse_entered.get_connections()
		var exited_conns: Array = shelf_mini.mouse_exited.get_connections()
		if entered_conns.is_empty():
			_fail("Тест 3: mouse_entered НЕ подключён на миниатюре полки")
		else:
			print("[P7-S4A] Тест 3a: OK — mouse_entered подключён на миниатюре (%d handlers)" % entered_conns.size())
		if exited_conns.is_empty():
			_fail("Тест 3: mouse_exited НЕ подключён на миниатюре")
		else:
			print("[P7-S4A] Тест 3b: OK — mouse_exited подключён на миниатюре (%d handlers)" % exited_conns.size())

	_finish()


func _fail(msg: String) -> void:
	printerr("[P7-S4A] FAIL: %s" % msg)
	_failures.append(msg)


func _finish() -> void:
	if _failures.is_empty():
		print("=== P7-S4A hover-smoke: OK — все проверки прошли ===")
		get_tree().quit(0)
	else:
		printerr("=== P7-S4A hover-smoke: FAIL — %d ошибок ===" % _failures.size())
		for f in _failures:
			printerr("  - %s" % f)
		get_tree().quit(1)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _find_studio_room() -> Node:
	# StudioRoom — class_name, ищем в дереве.
	var root: Window = get_tree().root
	return _find_by_class_recursive(root, "StudioRoom")


func _find_by_class_recursive(node: Node, class_n: String) -> Node:
	if node.get_class() == class_n or (node is Control and node.get_script() != null and \
			node.get_script().get_global_name() == class_n):
		return node
	for child in node.get_children():
		var found: Node = _find_by_class_recursive(child, class_n)
		if found != null:
			return found
	return null


func _find_avatar_in_room(room: Node) -> Control:
	# Аватары — Button'ы с meta("emp_id") внутри StudioRoom.
	for child in room.get_children():
		if child is Button and child.has_meta("emp_id"):
			return child as Control
	return null


func _find_poster_in_room(room: Node) -> Control:
	# _project_poster — var на StudioRoom. Используем get() через GDScript.
	var poster = room.get("_project_poster")
	if poster != null and is_instance_valid(poster as Node):
		return poster as Control
	return null


func _find_shelf_mini() -> Control:
	# Ищем _studio_shelf (HBoxContainer) в phase_0_ui → первый child.
	var root: Window = get_tree().root
	var ui: Node = _find_by_method(root, "_rebuild_studio_shelf")
	if ui == null:
		return null
	var shelf = ui.get("_studio_shelf")
	if shelf == null or not is_instance_valid(shelf as Node):
		return null
	var children: Array = (shelf as Node).get_children()
	if children.is_empty():
		return null
	return children[0] as Control


func _find_by_method(node: Node, method_name: String) -> Node:
	if node.has_method(method_name):
		return node
	for child in node.get_children():
		var found: Node = _find_by_method(child, method_name)
		if found != null:
			return found
	return null
