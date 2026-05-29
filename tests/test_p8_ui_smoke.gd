extends Node

# Canonical enum access for finale layer (legacy String mirror has been removed).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# P8 smoke-test для UI-режима.
# Запуск: Godot --headless --path . -- --p8-smoke
# Цель — убедиться, что:
#  1) Endgame trigger (signal endgame_started) → _on_endgame_started +
#     _refresh_endgame_panel не падает с новым layout (pressure-pill,
#     prestige-row, 5 goal-rows с прогрессом).
#  2) Endgame goal completed → pulse + sub-text update без error'ов.
#  3) Finale trigger (signal finale_triggered) → _show_finale_mode +
#     build_finale(branch) + bg-tween + level 0 stats-screen рендерится.
#  4) Negative branch — палитра переключается на FIN_NEG_*.
#  5) Все 4 уровня финала проходятся.
#
# Не требует MCP, не требует graphical display. Headless OK.
# Sequence:
#   t=1.0  inject endgame (presure=2, all goals false → пустые чекбоксы)
#   t=2.0  complete 2 goals → checkmarks should appear + pulse
#   t=3.0  inject finale (default branch) → bg tween, level 0 stats
#   t=4.5  choose level 0 → level 1
#   t=5.5  choose level 1 → level 2
#   t=6.5  choose level 2 → level 3
#   t=7.0  reset to negative branch + re-trigger finale level 0
#   t=8.0  quit(0)
#
# Любой SCRIPT ERROR / FATAL в логе = тест провалился.


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P8 UI smoke: старт ===")
	# 1) Дать UI прогрузиться + дёрнуть прологи в обход.
	# P6 typewriter + ack-pause: каждая сцена пролога ~2с на UI-tween'ы. Даём
	# время чтобы _on_prologue_summary_close_pressed закончил bg-tween (0.8с).
	await _wait(0.5)
	_skip_prologue_safely()
	await _wait(2.0)
	# 2) Inject endgame.
	print("[P8 smoke] inject endgame_started(pressure=2)")
	_inject_endgame(2)
	await _wait(1.0)
	# 3) Complete 2 goals.
	print("[P8 smoke] complete goal: tycoon")
	_inject_goal_complete("tycoon", "Магнат")
	await _wait(0.5)
	print("[P8 smoke] complete goal: cult")
	_inject_goal_complete("cult", "Культ")
	await _wait(1.0)
	# 4) Inject finale (default branch).
	print("[P8 smoke] inject finale_triggered(default)")
	_inject_finale("default")
	await _wait(1.5)
	# 5) Click через 3 уровня.
	for level in [0, 1, 2]:
		print("[P8 smoke] finale level %d → choose first option" % level)
		_finale_choose_first()
		await _wait(0.8)
	# Level 3 reached — не выбираем «close» чтобы не quit.
	print("[P8 smoke] finale level 3 reached, branch=%s" % GameState.finale_branch)
	await _wait(0.5)
	# 6) Negative branch re-test.
	print("[P8 smoke] reset to negative branch")
	GameState.finale_layer = FinaleStateConst.FinaleState.NORMAL
	GameState.finale_level = 0
	GameState.finale_branch = "negative"
	GameState.greed_score = 60
	# Manually trigger _show_finale_mode by re-calling refresh_modes.
	_inject_finale("negative")
	await _wait(2.0)
	print("=== P8 UI smoke: OK ===")
	get_tree().quit(0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _skip_prologue_safely() -> void:
	var safe: Dictionary = {"morning": "observe", "idea": "silent", "witness": "deliver", "departure": "clean"}
	var iters: int = 0
	while GameState.prologue_state == "in_progress" and iters < 10:
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))
		iters += 1


func _inject_endgame(initial_pressure: int) -> void:
	# Set state and emit signal — UI reagiruet через _on_endgame_started.
	GameState.endgame_active = true
	GameState.endgame_pressure = initial_pressure
	GameState.prestige_points = 0
	GameState.endgame_goals.clear()
	GameState.endgame_started.emit(initial_pressure)


func _inject_goal_complete(goal_id: String, _label: String) -> void:
	GameState.endgame_goals[goal_id] = true
	GameState.prestige_points += EndgameManager.GOAL_PRESTIGE_AWARD
	GameState.endgame_goal_completed.emit(goal_id, "Цель «%s» достигнута" % goal_id)


func _inject_finale(branch: String) -> void:
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
	GameState.finale_level = 0
	GameState.finale_branch = branch
	GameState.finale_triggered.emit(branch)


func _finale_choose_first() -> void:
	var lvl: Dictionary = FinaleManager.current_level()
	if lvl.is_empty():
		return
	var opts: Array = lvl.get("options", [])
	if opts.is_empty():
		return
	# Делаем выбор первой опции напрямую через FinaleManager — это пройдёт
	# через UI _on_finale_choice_pressed механизм если кнопки построены.
	# Используем напрямую FinaleManager.choose для гарантии прогресса.
	FinaleManager.choose(String(opts[0].get("key", "")))
