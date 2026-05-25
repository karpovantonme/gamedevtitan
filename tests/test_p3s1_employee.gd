extends Node

# P3-S1 (Проход 3 / Этап 1) — disposable injector для скриншот-проверки
# employee_modal без полного прогона партии.
#
# Запуск:
#   Godot --path . -- --p3s1-employee
#
# Делает: skip prologue → ждёт сборки UI → берёт первого сотрудника из
# GameState.team → дёргает phase_0_ui._on_studio_employee_clicked → ждёт
# pop-in → сохраняет /tmp/p3s1-employee.png → quit(0).
#
# Цель снимка: проверить что Этап 1 закрылся: заголовок «Навыки», нет
# сырых чисел (0.30, ♥61/100), модал центрирован, не приклеен к левому
# краю.

const SNAPSHOT_PATH: String = "/tmp/p3s1-employee.png"
const PRE_INJECT_WAIT: float = 1.2
const POP_IN_WAIT: float = 0.8


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P3-S1 employee modal injector: старт ===")
	await _wait(0.4)
	if GameState.prologue_state == "in_progress":
		print("[P3-S1] force_complete prologue")
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(PRE_INJECT_WAIT)
	# Поднимаем мораль первого сотрудника до 71, чтобы цвет был LIME-зоны
	# (показывает что без числа 71/100 всё равно понятно «много» по полоске).
	if GameState.team.is_empty():
		printerr("[P3-S1] GameState.team пусто — abort")
		get_tree().quit(1)
		return
	var emp: Employee = GameState.team[0]
	emp.morale = 71.0
	var ui: Node = _find_phase_0_ui()
	if ui == null or not ui.has_method("_on_studio_employee_clicked"):
		printerr("[P3-S1] phase_0_ui без _on_studio_employee_clicked — abort")
		get_tree().quit(1)
		return
	print("[P3-S1] инжект employee_modal для %s (morale=%d)" % [emp.employee_name, int(emp.morale)])
	ui.call("_on_studio_employee_clicked", emp.id)
	await _wait(POP_IN_WAIT)
	_take_snapshot(SNAPSHOT_PATH)
	await _wait(0.3)
	print("=== P3-S1 employee modal injector: OK ===")
	get_tree().quit(0)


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


func _take_snapshot(path: String) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[P3-S1] no viewport")
		return
	var img: Image = vp.get_texture().get_image()
	if img == null:
		printerr("[P3-S1] get_image() returned null")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P3-S1] save_png failed err=%d path=%s" % [err, path])
		return
	print("[P3-S1] snapshot saved → %s (%dx%d)" % [path, img.get_width(), img.get_height()])
