extends Node

# P4-S3 (Проход 4 / Этап 3) — disposable injector для скриншот-проверки
# блока «Что влияет на результат» в project_modal.
#
# Запуск:
#   Godot --path . -- --p4s3-factors
#
# Делает: skip prologue → стартует проект (Экшн / Sci-Fi / Домашний ПК
# с фокус-перекосом на arts чтобы показать «⚠ Фокус не подходит жанру»),
# даёт ~3 tick'а развития → программно открывает project_modal →
# снимает /tmp/p4s3-factors.png → quit(0).

const SNAPSHOT_PATH: String = "/tmp/p4s3-factors.png"
const PRE_INJECT_WAIT: float = 1.2
const POST_OPEN_WAIT: float = 0.8


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P4-S3 factors injector: старт ===")
	await _wait(0.4)
	if GameState.prologue_state == "in_progress":
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(PRE_INJECT_WAIT)
	# Стартовая команда — Алекс (дизайн-уклон) + Бора (код-арт уклон).
	if GameState.team.is_empty():
		printerr("[P4-S3] team пуста — abort")
		get_tree().quit(1)
		return
	# Жанр «Экшн» (stage_weights: design=1.0, code=1.2, art=1.0, sound=0.8)
	# с фокусом на arts/sound — показывает «⚠ Фокус не попадает в жанр».
	var gid: String = "action"
	var tid: String = "sci_fi"
	var cid: String = "home_pc"
	var focus: Dictionary = {"design": 0.10, "code": 0.10, "art": 0.40, "sound": 0.40}
	var project: Project = ProjectManager.start_project("Тест-факторы", gid, tid, cid, focus)
	if project == null:
		printerr("[P4-S3] start_project null — abort")
		get_tree().quit(1)
		return
	# Пара тиков чтобы quality накопилось — нужно для «Команда: сильна в …».
	for _i in range(8):
		TimeManager.tick.emit(TimeManager.current_week)
	await _wait(0.3)
	# Открываем project_modal программно (как клик по плакату).
	var ui: Node = _find_phase_0_ui()
	if ui == null:
		printerr("[P4-S3] phase_0_ui не найден — abort")
		get_tree().quit(1)
		return
	if not ui.has_method("_show_project_modal"):
		printerr("[P4-S3] phase_0_ui не имеет _show_project_modal — abort")
		get_tree().quit(1)
		return
	ui.call("_show_project_modal")
	print("[P4-S3] project_modal открыт, ждём reveal")
	await _wait(POST_OPEN_WAIT)
	_take_snapshot(SNAPSHOT_PATH)
	await _wait(0.3)
	print("=== P4-S3 factors injector: OK ===")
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
		printerr("[P4-S3] no viewport")
		return
	var img: Image = vp.get_texture().get_image()
	if img == null:
		printerr("[P4-S3] null image")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P4-S3] save_png err=%d" % err)
		return
	print("[P4-S3] snapshot → %s" % path)
