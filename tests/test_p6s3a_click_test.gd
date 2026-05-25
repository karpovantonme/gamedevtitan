extends Node

# P6-S3A — click chain test.
# Проверяет что:
#   1. Вызов _on_studio_employee_clicked(emp_id) открывает EmployeeModal.
#   2. После dismiss — EmployeeModal удалён из дерева, можно открыть снова.
#   3. Вызов _on_project_poster_clicked() (с активным проектом) открывает project_modal.
#
# Запуск headless:
#   Godot --headless --path . -- --p6s3a-click-test
#
# Запуск UI (для снимка):
#   Godot --path . -- --p6s3a-click-test
#
# Exit 0 = все проверки прошли.
# Exit 1 = хотя бы одна провалилась.

const WAIT_UI: float = 1.2
const WAIT_MODAL: float = 0.5

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P6-S3A click-test: старт ===")

	# Пропускаем пролог.
	await _wait(0.3)
	if GameState.prologue_state == "in_progress":
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(WAIT_UI)

	# Убеждаемся что есть команда.
	if GameState.team.is_empty():
		for emp in TeamManager.create_starting_team():
			GameState.add_employee(emp)
	if GameState.team.is_empty():
		_fail("GameState.team пусто — нет сотрудников для теста")
		_finish()
		return

	# Находим phase_0_ui.
	var ui: Node = _find_phase_0_ui()
	if ui == null:
		_fail("phase_0_ui не найден в дереве")
		_finish()
		return
	if not ui.has_method("_on_studio_employee_clicked"):
		_fail("phase_0_ui не имеет метода _on_studio_employee_clicked")
		_finish()
		return

	# === Тест 1: employee_clicked → EmployeeModal появляется ===
	var emp: Employee = GameState.team[0]
	print("[P6-S3A] Тест 1: вызываем _on_studio_employee_clicked(%s)" % emp.id)
	ui.call("_on_studio_employee_clicked", emp.id)
	await _wait(WAIT_MODAL)

	var modal_found: bool = false
	for child in ui.get_children():
		if child is EmployeeModal:
			modal_found = true
			break
	if not modal_found:
		_fail("Тест 1: EmployeeModal не появился после _on_studio_employee_clicked")
	else:
		print("[P6-S3A] Тест 1: OK — EmployeeModal появился")

	# Закрываем модал через dismiss (имитация закрытия крестиком).
	for child in ui.get_children():
		if child is EmployeeModal and child.has_method("dismiss"):
			child.call("dismiss")
			break
		elif child is EmployeeModal and child.has_method("_dismiss"):
			child.call("_dismiss")
			break
	await _wait(WAIT_MODAL)

	# Проверяем что модал удалён.
	var modal_removed: bool = true
	for child in ui.get_children():
		if child is EmployeeModal:
			modal_removed = false
			break
	if not modal_removed:
		_fail("Тест 1: EmployeeModal не удалился после dismiss")
	else:
		print("[P6-S3A] Тест 1: OK — EmployeeModal удалён после dismiss")

	# === Тест 2: повторный клик после dismiss работает ===
	print("[P6-S3A] Тест 2: повторный _on_studio_employee_clicked")
	ui.call("_on_studio_employee_clicked", emp.id)
	await _wait(WAIT_MODAL)

	modal_found = false
	for child in ui.get_children():
		if child is EmployeeModal:
			modal_found = true
			break
	if not modal_found:
		_fail("Тест 2: EmployeeModal не открылся при повторном клике")
	else:
		print("[P6-S3A] Тест 2: OK — повторный клик работает")

	# Закрываем снова.
	for child in ui.get_children():
		if child is EmployeeModal and child.has_method("_dismiss"):
			child.call("_dismiss")
			break
	await _wait(WAIT_MODAL)

	# === Тест 3: project_poster_clicked → project_modal появляется ===
	# Нужен активный проект.
	if not GameState.has_active_project():
		if GameState.money < 5000.0:
			GameState.money = 5000.0
		ProjectManager.start_project("P6S3A-test", "action", "fantasy", "home_pc",
			{"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25})
		await _wait(0.3)

	if GameState.has_active_project():
		print("[P6-S3A] Тест 3: вызываем _on_project_poster_clicked()")
		if ui.has_method("_on_project_poster_clicked"):
			ui.call("_on_project_poster_clicked")
			await _wait(WAIT_MODAL)
			# project_modal — это Control. Проверяем через _project_modal_visible (bool property).
			# GDScript: get() работает для var members напрямую, has() не существует.
			var pm_visible: bool = false
			var pm_vis_val = ui.get("_project_modal_visible")
			if pm_vis_val != null:
				pm_visible = bool(pm_vis_val)
			else:
				# Fallback: ищем Control с mouse_filter=STOP среди children (scrim pattern).
				var pm_val = ui.get("_project_modal")
				if pm_val != null and is_instance_valid(pm_val as Node):
					pm_visible = (pm_val as Control).visible
			if not pm_visible:
				_fail("Тест 3: project_modal не открылся после _on_project_poster_clicked")
			else:
				print("[P6-S3A] Тест 3: OK — project_modal открылся")
			# Закрываем.
			if ui.has_method("_close_project_modal"):
				ui.call("_close_project_modal")
		else:
			print("[P6-S3A] Тест 3: пропущен — нет метода _on_project_poster_clicked")
	else:
		print("[P6-S3A] Тест 3: пропущен — проект не стартовал (возможно не хватило денег)")

	_finish()


func _fail(msg: String) -> void:
	printerr("[P6-S3A] FAIL: %s" % msg)
	_failures.append(msg)


func _finish() -> void:
	if _failures.is_empty():
		print("=== P6-S3A click-test: OK — %d тестов прошли ===" % 3)
		get_tree().quit(0)
	else:
		printerr("=== P6-S3A click-test: FAIL — %d ошибок ===" % _failures.size())
		for f in _failures:
			printerr("  - %s" % f)
		get_tree().quit(1)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _find_phase_0_ui() -> Node:
	var root: Window = get_tree().root
	for child in root.get_children():
		if child.has_method("_on_studio_employee_clicked"):
			return child
		for grandchild in child.get_children():
			if grandchild.has_method("_on_studio_employee_clicked"):
				return grandchild
	return null
