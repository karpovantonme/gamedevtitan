extends Node

# P10-S1 (Проход 10 / Этап 1) — disposable injector для скриншот-проверки
# live-focus block'а в project_modal. Игрок может менять фокус прямо
# по ходу разработки — это и есть «череда решений», а не «задал фокус на старте и жди».
#
# Запуск:
#   Godot --path . -- --p10s1-focus-live
#
# Делает: skip prologue → стартует проект с балансированным фокусом → крутит
# пару тиков для запуска прогресс-баров → открывает project_modal → меняет
# focus[design] = 0.50 через Project.set_focus (имитирует drag слайдера) →
# делает снимок. Видны:
#   1) 4 live-слайдера фокуса с метками («Дизайн: 50%»);
#   2) обновлённая верхняя строка «Фокус: свой расклад»;
#   3) обновлённый блок «Что влияет на результат» (LIME/MUSTARD под новый фокус).
#
# Sanity-проверка (live application): после двух тиков с {design: 1.0} прогресс design
# должен опередить code. Проверяется в --test (test_loop._cover_focus_model).

const SNAPSHOT_PATH: String = "/tmp/p10s1-focus-live.png"
const PRE_INJECT_WAIT: float = 1.2
const TICK_INTERVAL: float = 0.12
const POST_OPEN_WAIT: float = 0.6
const POST_SLIDE_WAIT: float = 0.5


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P10-S1 focus-live injector: старт ===")
	await _wait(0.4)
	if GameState.prologue_state == "in_progress":
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(PRE_INJECT_WAIT)
	if GameState.team.is_empty():
		printerr("[P10-S1] team пуста — abort")
		get_tree().quit(1)
		return
	if GameState.money < 5000.0:
		GameState.money = 5000.0
	# Балансированный фокус на старте — слайдеры будут все на 25%.
	var focus: Dictionary = {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25}
	var project: Project = ProjectManager.start_project("Тест: фокус по ходу", "rpg", "fantasy", "home_pc", focus)
	if project == null:
		printerr("[P10-S1] start_project null — abort")
		get_tree().quit(1)
		return
	print("[P10-S1] project started: %s" % project.title)
	# Несколько тиков, чтобы прогресс-бары были не на нуле — снимок информативнее.
	for _i in range(8):
		TimeManager.tick.emit(TimeManager.current_week)
		await _wait(TICK_INTERVAL)
	# Открываем project_modal — там должен появиться live-focus block.
	var ui: Node = _find_phase_0_ui()
	if ui == null:
		printerr("[P10-S1] phase_0_ui не найден — abort")
		get_tree().quit(1)
		return
	if not ui.has_method("_show_project_modal"):
		printerr("[P10-S1] phase_0_ui не имеет _show_project_modal — abort")
		get_tree().quit(1)
		return
	ui.call("_show_project_modal")
	print("[P10-S1] project_modal открыт")
	await _wait(POST_OPEN_WAIT)
	# Имитируем drag: игрок перетягивает design 0.25 → 0.50.
	# UI ловит project.focus_changed через _on_project_focus_changed → пересинк слайдеров
	# + обновление _project_focus_label + _refresh_project_factors.
	project.set_focus("design", 0.50)
	print("[P10-S1] focus updated → design=0.50, pro-rata code/art/sound")
	# Sanity: считаем что DevelopmentSim читает обновлённые веса.
	var d: float = float(project.focus_weights.get("design", 0.0))
	var c: float = float(project.focus_weights.get("code", 0.0))
	var a: float = float(project.focus_weights.get("art", 0.0))
	var s: float = float(project.focus_weights.get("sound", 0.0))
	var sum: float = d + c + a + s
	print("[P10-S1] new weights: design=%.3f code=%.3f art=%.3f sound=%.3f sum=%.3f" % [d, c, a, s, sum])
	if absf(sum - 1.0) > 0.001:
		printerr("[P10-S1] FAIL: сумма focus_weights должна быть 1.0, факт %.4f" % sum)
		get_tree().quit(1)
		return
	if absf(d - 0.50) > 0.001:
		printerr("[P10-S1] FAIL: design должен быть 0.50, факт %.4f" % d)
		get_tree().quit(1)
		return
	await _wait(POST_SLIDE_WAIT)
	_take_snapshot(SNAPSHOT_PATH)
	await _wait(0.3)
	print("=== P10-S1 focus-live injector: OK ===")
	get_tree().quit(0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _find_phase_0_ui() -> Node:
	var root: Window = get_tree().root
	for child in root.get_children():
		if child.has_method("_show_project_modal"):
			return child
		for grandchild in child.get_children():
			if grandchild.has_method("_show_project_modal"):
				return grandchild
	return null


func _take_snapshot(path: String) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[P10-S1] no viewport")
		return
	var img: Image = vp.get_texture().get_image()
	if img == null:
		printerr("[P10-S1] null image")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P10-S1] save_png err=%d" % err)
		return
	print("[P10-S1] snapshot → %s" % path)
