extends Node

# P6-S2 (Проход 6 / Этап 2) — disposable injector для скриншот-проверки
# «глубины и прозрачности разработки»: work-ticks с quality-color + hot/cold
# подсветка горящей стадии на плакате + динамическая pulse-line + 4-я строка
# факторов «По ходу разработки» в project_modal.
#
# Запуск:
#   Godot --path . -- --p6s2-depth
#   → /tmp/p6s2-depth.png (общий вид: плакат с hot-stage и pulse-line, ticks в полёте)
#   → /tmp/p6s2-depth-modal.png (project_modal с 4-й строкой факторов)
#
# Делает: skip prologue → стартует проект (Экшн / Sci-Fi / Домашний ПК) с
# несбалансированным фокусом (упор на arts чтобы получить cold-стадию code).
# Гонит TimeManager.tick'ов 15× с задержками — тики успевают спавниться визуально.
# В середине открывает project_modal для второго снимка.

const SNAPSHOT_PATH: String = "/tmp/p6s2-depth.png"
const SNAPSHOT_MODAL_PATH: String = "/tmp/p6s2-depth-modal.png"
const PRE_INJECT_WAIT: float = 1.2
const TICK_INTERVAL: float = 0.18  # достаточно чтобы видеть рост mini-bars
const POST_OPEN_WAIT: float = 0.8


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P6-S2 depth injector: старт ===")
	await _wait(0.4)
	if GameState.prologue_state == "in_progress":
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(PRE_INJECT_WAIT)
	if GameState.team.is_empty():
		printerr("[P6-S2] team пуста — abort")
		get_tree().quit(1)
		return
	# Жанр «Экшн» с upper-arts фокусом и unbalanced team — гарантированно даёт
	# и hot и cold стадии (cold = код или sound при стартовой команде).
	var gid: String = "action"
	var tid: String = "sci_fi"
	var cid: String = "home_pc"
	var focus: Dictionary = {"design": 0.10, "code": 0.20, "art": 0.50, "sound": 0.20}
	var project: Project = ProjectManager.start_project("Тест-глубина", gid, tid, cid, focus)
	if project == null:
		printerr("[P6-S2] start_project null — abort")
		get_tree().quit(1)
		return
	# 15 тиков с задержкой — work-ticks успевают всплывать и pulse_line меняется
	# (раз в 3 тика). Игрок видит «дыхание проекта».
	for _i in range(15):
		TimeManager.tick.emit(TimeManager.current_week)
		await _wait(TICK_INTERVAL)
	await _wait(0.4)
	_take_snapshot(SNAPSHOT_PATH)
	print("[P6-S2] первый снимок снят — главный экран с дыханием проекта")
	await _wait(0.3)
	# Открываем project_modal — там должна появиться 4-я строка «По ходу разработки».
	var ui: Node = _find_phase_0_ui()
	if ui == null:
		printerr("[P6-S2] phase_0_ui не найден — abort")
		get_tree().quit(1)
		return
	if not ui.has_method("_show_project_modal"):
		printerr("[P6-S2] phase_0_ui не имеет _show_project_modal — abort")
		get_tree().quit(1)
		return
	ui.call("_show_project_modal")
	print("[P6-S2] project_modal открыт")
	await _wait(POST_OPEN_WAIT)
	_take_snapshot(SNAPSHOT_MODAL_PATH)
	await _wait(0.3)
	print("=== P6-S2 depth injector: OK ===")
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
		printerr("[P6-S2] no viewport")
		return
	var img: Image = vp.get_texture().get_image()
	if img == null:
		printerr("[P6-S2] null image")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P6-S2] save_png err=%d" % err)
		return
	print("[P6-S2] snapshot → %s" % path)
