extends Node

# Smoke-тест полного цикла Фазы 0.
# Запуск: Godot --headless --path . -- --test  (см. main.gd).
# Проверяет контракт: 3 цикла «проект → симуляция → релиз → найм» проходят,
# в конце есть ≥3 релиза, GameState консистентен. exit code 0 = успех, 1 = провал.

const CYCLES: int = 3
const STAGES: Array[String] = ["design", "code", "art", "sound"]

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_assert(ContentLoader.is_loaded(), "ContentLoader не загрузился")
	_assert(ContentLoader.consoles.size() >= 6, "ожидаем >= 6 консолей, факт %d" % ContentLoader.consoles.size())
	_assert(ContentLoader.genres.size() >= 8, "ожидаем >= 8 жанров, факт %d" % ContentLoader.genres.size())
	_assert(ContentLoader.themes.size() >= 8, "ожидаем >= 8 тем, факт %d" % ContentLoader.themes.size())
	_assert(is_equal_approx(GameState.money, GameState.STARTING_MONEY), "стартовые деньги должны быть %.0f" % GameState.STARTING_MONEY)

	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)
	_assert(GameState.team.size() == 2, "стартовая команда — 2 сотрудника")

	_cover_hiring_atom()

	var choices: Array = [
		{"genre": "rpg",      "theme": "fantasy",  "console": "home_pc"},
		{"genre": "shooter",  "theme": "sci_fi",   "console": "home_console_b"},
		{"genre": "strategy", "theme": "military", "console": "advanced_pc"},
	]
	for i in CYCLES:
		_run_cycle(i, choices[i])

	_assert(GameState.released_games.size() >= CYCLES, "ожидаем >= %d релизов" % CYCLES)
	_assert(GameState.current_project == null, "после релиза current_project должен быть null")
	for rg in GameState.released_games:
		_assert(rg.rating >= 0 and rg.rating <= 100, "рейтинг вне [0..100]: %d" % rg.rating)

	if _failures.is_empty():
		print("[test_loop] OK — %d циклов прошли" % CYCLES)
		print("[test_loop] деньги=%.0f релизов=%d команда=%d" % [
			GameState.money, GameState.released_games.size(), GameState.team.size()
		])
		get_tree().quit(0)
	else:
		printerr("[test_loop] FAIL — %d ошибок:" % _failures.size())
		for msg in _failures:
			printerr("  - %s" % msg)
		get_tree().quit(1)


func _run_cycle(cycle_index: int, choice: Dictionary) -> void:
	_assert(
		ProjectManager.can_start(choice.genre, choice.theme, choice.console),
		"can_start = false для %s" % choice,
	)
	var project: Project = ProjectManager.start_project(
		"Тест-проект-%d" % (cycle_index + 1),
		choice.genre, choice.theme, choice.console,
	)
	_assert(project != null, "start_project вернул null")
	_assert(GameState.current_project == project, "GameState.current_project не выставлен")

	var idx: int = 0
	for emp in GameState.team:
		var stage: String = STAGES[idx % STAGES.size()]
		_assert(TeamManager.assign(project, emp.id, stage), "assign провалился")
		idx += 1

	var any_assigned: bool = false
	for s in STAGES:
		if not project.assignment.get(s, []).is_empty():
			any_assigned = true
			break
	_assert(any_assigned, "нет ни одного назначения на стадии")

	var ticks: int = DevelopmentSim.run_until_finished(project, GameState.team)
	_assert(project.is_finished(), "проект не дошёл до финиша за %d тиков" % ticks)
	TimeManager.advance(ticks)

	_assert(ReleaseManager.can_release(project), "проект не готов к релизу")
	var released: ReleasedGame = ReleaseManager.release(project)
	_assert(released != null, "release вернул null")
	_assert(project.is_released, "флаг is_released не выставился")
	_assert(GameState.current_project == null, "current_project должен сбрасываться")


# Атом 7 (найм) — гарантированное покрытие до первого проекта,
# пока стартовых денег точно хватает. Best-effort найма между циклами
# тут нет умышленно: при минусовом балансе он не сработал бы и пропал бы из проверки.
func _cover_hiring_atom() -> void:
	var candidates: Array = HiringManager.candidates()
	_assert(candidates.size() > 0, "должен быть хотя бы один кандидат")
	var first: Dictionary = candidates[0]
	var candidate_id: String = String(first.get("id", ""))
	_assert(candidate_id != "", "у кандидата должен быть id")
	_assert(not HiringManager.is_already_hired(candidate_id), "кандидат не должен уже быть в команде")
	_assert(HiringManager.can_hire(first), "стартовых денег должно хватать на найм первого кандидата")

	var cost: float = HiringManager.hire_cost(first)
	var team_before: int = GameState.team.size()
	var money_before: float = GameState.money

	var hired: Employee = HiringManager.hire(candidate_id)
	_assert(hired != null, "HiringManager.hire вернул null")
	_assert(hired.id == candidate_id, "id нанятого должен совпадать с кандидатом")
	_assert(GameState.team.size() == team_before + 1, "после найма команда должна вырасти на 1")
	_assert(is_equal_approx(GameState.money, money_before - cost), "после найма деньги должны упасть на стоимость найма")
	_assert(HiringManager.is_already_hired(candidate_id), "после найма is_already_hired должен быть true")
	_assert(not HiringManager.can_hire(first), "повторный найм того же кандидата должен быть запрещён")


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[test_loop] ASSERT FAILED: %s" % msg)
