extends Node

# Headless-демо полного цикла Фазы 0 с подробными логами.
# Запуск: Godot --headless --path . -- --sim  (см. main.gd).
#
# Цель — глазами увидеть, что 7 атомов работают вместе:
#   3 цикла «проект → назначение → симуляция → релиз → найм → следующий».

const CYCLES: int = 3


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_log("=== GameDevTitan headless-прогон, Фаза 0 ===")
	_log("Старт. Деньги: %.0f, контент: consoles=%d genres=%d themes=%d" % [
		GameState.money,
		ContentLoader.consoles.size(),
		ContentLoader.genres.size(),
		ContentLoader.themes.size(),
	])

	_seed_starting_team()
	_log("Команда: %s" % _team_names())

	for cycle in CYCLES:
		_log("\n--- Цикл %d ---" % (cycle + 1))
		_run_one_cycle(cycle)

	_log("\n=== Итог ===")
	_log("Деньги: %.0f" % GameState.money)
	_log("Релизов: %d" % GameState.released_games.size())
	for rg in GameState.released_games:
		_log("  - «%s» (%s/%s/%s): rating=%d revenue=%.0f week=%d" % [
			rg.title, rg.genre_id, rg.theme_id, rg.console_id, rg.rating, rg.revenue, rg.week_released
		])
	_log("Команда на конец: %s" % _team_names())
	_log("=== Готово ===")
	get_tree().quit(0)


func _seed_starting_team() -> void:
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)


func _run_one_cycle(cycle_index: int) -> void:
	var choice: Dictionary = _pick_choice_for_cycle(cycle_index)
	var project: Project = ProjectManager.start_project(
		"Проект-%d" % (cycle_index + 1),
		choice.genre, choice.theme, choice.console,
	)
	if project == null:
		_log("ОШИБКА: не удалось начать проект")
		return
	_log("Старт: %s / %s / %s (неделя %d)" % [
		choice.genre, choice.theme, choice.console, TimeManager.current_week
	])

	_assign_team_round_robin(project)
	_log("Назначения: %s" % str(project.assignment))

	var ticks: int = DevelopmentSim.run_until_finished(project, GameState.team)
	_log("Симуляция: %d тиков. Качество: design=%.0f code=%.0f art=%.0f sound=%.0f" % [
		ticks,
		project.quality.get("design", 0.0),
		project.quality.get("code", 0.0),
		project.quality.get("art", 0.0),
		project.quality.get("sound", 0.0),
	])

	TimeManager.advance(ticks)

	var rating_breakdown: Dictionary = PressRating.breakdown(project)
	_log("Рейтинг breakdown: %s" % str(rating_breakdown))

	var released: ReleasedGame = ReleaseManager.release(project)
	if released == null:
		_log("ОШИБКА: релиз не прошёл")
		return
	var sales_breakdown: Dictionary = SalesManager.breakdown(project, released.rating)
	_log("Продажи breakdown: %s" % str(sales_breakdown))
	_log("Релиз: rating=%d revenue=%.0f → деньги: %.0f" % [
		released.rating, released.revenue, GameState.money
	])

	_try_hire_after_cycle(cycle_index)


func _pick_choice_for_cycle(cycle_index: int) -> Dictionary:
	var choices: Array = [
		{"genre": "rpg",      "theme": "fantasy", "console": "home_pc"},
		{"genre": "shooter",  "theme": "sci_fi",  "console": "home_console_b"},
		{"genre": "strategy", "theme": "military","console": "advanced_pc"},
	]
	return choices[cycle_index % choices.size()]


func _assign_team_round_robin(project: Project) -> void:
	var stages: Array = Project.STAGES
	var idx: int = 0
	for emp in GameState.team:
		var stage: String = stages[idx % stages.size()]
		TeamManager.assign(project, emp.id, stage)
		idx += 1


func _try_hire_after_cycle(cycle_index: int) -> void:
	if cycle_index >= CYCLES - 1:
		return
	for candidate in HiringManager.candidates():
		if HiringManager.can_hire(candidate):
			var hired: Employee = HiringManager.hire(String(candidate.get("id", "")))
			if hired != null:
				_log("Нанят: %s (ЗП %.0f, стоимость найма %.0f). Деньги: %.0f" % [
					hired.employee_name, hired.salary_per_week,
					HiringManager.hire_cost(candidate), GameState.money
				])
			return
	_log("Найм пропущен: денег не хватает или все кандидаты уже в команде.")


func _team_names() -> String:
	var names: Array[String] = []
	for emp in GameState.team:
		names.append(emp.employee_name)
	return ", ".join(names)


func _log(msg: String) -> void:
	print(msg)
