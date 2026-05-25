extends Node

# P3-S4 (Проход 3 / Этап 4) — disposable injector для скриншот-проверки
# позы «работает» — аватары с лёгким наклоном вперёд после project_started.
#
# Запуск:
#   Godot --path . -- --p3s4-working

const SNAPSHOT_PATH: String = "/tmp/p3s4-working.png"
const PRE_INJECT_WAIT: float = 1.2
const POSE_WAIT: float = 0.8


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P3-S4 working injector: старт ===")
	await _wait(0.4)
	if GameState.prologue_state == "in_progress":
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(PRE_INJECT_WAIT)
	# Запустим первый доступный проект — стартовая команда, дефолт жанр/тема.
	if GameState.team.is_empty():
		printerr("[P3-S4] team пуста — abort")
		get_tree().quit(1)
		return
	# Берём первые доступные жанр/тему/консоль из ProjectManager.available_choices.
	var ch: Dictionary = ProjectManager.available_choices()
	if ch.genres.is_empty() or ch.themes.is_empty() or ch.consoles.is_empty():
		printerr("[P3-S4] available_choices пуст — abort")
		get_tree().quit(1)
		return
	var gid: String = String(ch.genres[0])
	var tid: String = String(ch.themes[0])
	var cid: String = String(ch.consoles[0])
	var focus: Dictionary = {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25}
	var project: Project = ProjectManager.start_project("Тест", gid, tid, cid, focus)
	if project == null:
		printerr("[P3-S4] start_project null — abort")
		get_tree().quit(1)
		return
	print("[P3-S4] project started → working pose")
	await _wait(POSE_WAIT)
	_take_snapshot(SNAPSHOT_PATH)
	await _wait(0.3)
	get_tree().quit(0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _take_snapshot(path: String) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[P3-S4] no viewport")
		return
	var img: Image = vp.get_texture().get_image()
	if img == null:
		printerr("[P3-S4] null image")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P3-S4] save_png err=%d" % err)
		return
	print("[P3-S4] snapshot → %s" % path)
