extends Node

# P4-S1 (Проход 4 / Этап 1) — disposable injector для скриншот-проверки
# auto-pop project_modal при достижении проекта 100%.
#
# Запуск:
#   Godot --path . -- --p4s1-auto-release
#
# Делает:
#   • skip prologue → ждёт сборки UI;
#   • стартует проект (через картинку из setup-panel);
#   • forсе-выставляет progress[*] = 1.0;
#   • эмитит project_progressed — phase_0_ui._on_project_progressed детектит
#     is_finished() и автоматически поднимает project_modal через
#     _maybe_auto_pop_project_modal();
#   • ждёт reveal → /tmp/p4s1-auto-release.png → quit(0).
#
# Цель снимка: проверить что Этап 1 закрылся — project_modal сам всплыл, видна
# карточка с _dev_panel_card (прогресс-бары всех 4 стадий = 100%) и кнопкой
# «Выпустить игру» enabled.

const SNAPSHOT_PATH: String = "/tmp/p4s1-auto-release.png"
const PRE_INJECT_WAIT: float = 1.2
const POP_IN_WAIT: float = 0.8


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P4-S1 auto-release injector: старт ===")
	await _wait(0.4)
	if GameState.prologue_state == "in_progress":
		print("[P4-S1] force_complete prologue")
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(PRE_INJECT_WAIT)
	# Стартуем проект напрямую через ProjectManager — минуем UI-setup.
	# Заодно даём команде немного денег чтобы не сорваться.
	if GameState.money < 5000.0:
		GameState.money = 5000.0
	# Базовая команда если пусто.
	if GameState.team.is_empty():
		for emp in TeamManager.create_starting_team():
			GameState.add_employee(emp)
	var focus: Dictionary = {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25}
	var project: Project = ProjectManager.start_project(
		"Tест: авто-релиз",
		"action",
		"fantasy",
		"home_pc",
		focus
	)
	if project == null:
		printerr("[P4-S1] start_project вернул null — abort")
		get_tree().quit(1)
		return
	print("[P4-S1] проект стартовал: %s" % project.title)
	await _wait(0.3)
	# Форсим progress 100% на все 4 стадии. Quality тоже выставляем — иначе
	# release_manager.release может выдать нулевой рейтинг и сломать снимок.
	for stage in ["design", "code", "art", "sound"]:
		project.progress[stage] = 1.0
		project.quality[stage] = 60.0  # приличное качество для рейтинга
	# Эмитим сигнал — phase_0_ui ловит и поднимает project_modal автоматически.
	GameState.project_progressed.emit(project)
	print("[P4-S1] progress форсированный, project_progressed эмитнут")
	await _wait(POP_IN_WAIT)
	_take_snapshot(SNAPSHOT_PATH)
	await _wait(0.3)
	print("=== P4-S1 auto-release injector: OK ===")
	get_tree().quit(0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _take_snapshot(path: String) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[P4-S1] no viewport")
		return
	var img: Image = vp.get_texture().get_image()
	if img == null:
		printerr("[P4-S1] get_image() returned null")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P4-S1] save_png failed err=%d path=%s" % [err, path])
		return
	print("[P4-S1] snapshot saved → %s (%dx%d)" % [path, img.get_width(), img.get_height()])
