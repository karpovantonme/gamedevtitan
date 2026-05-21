extends Node

# Headless-демо полного цикла Фазы 1 рубежа 1 с подробными логами.
# Запуск: Godot --headless --path . -- --sim  (см. main.gd).
#
# Цель — глазами видеть, что фокус-модель работает:
#   3 цикла с разным фокусом → разный профиль качества и рейтинг.
# Время двигает только TimeManager.advance; GameState сам тикает симуляцию
# и списывает payroll по сигналу TimeManager.tick.

const CYCLES: int = 3
const TICK_CAP: int = 500


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_log("=== GameDevTitan headless-прогон, Фаза 1 рубеж 1 ===")
	_log("Старт. Деньги: %.0f, контент: consoles=%d genres=%d themes=%d" % [
		GameState.money,
		ContentLoader.consoles.size(),
		ContentLoader.genres.size(),
		ContentLoader.themes.size(),
	])

	_seed_starting_team()
	_log("Команда: %s (недельный payroll=%.0f)" % [_team_names(), TeamManager.weekly_payroll(GameState.team)])

	for cycle in CYCLES:
		_log("\n--- Цикл %d ---" % (cycle + 1))
		_run_one_cycle(cycle)

	_log("\n=== Итог ===")
	_log("Деньги: %.0f | Неделя: %d" % [GameState.money, TimeManager.current_week])
	_log("Релизов: %d" % GameState.released_games.size())
	for rg in GameState.released_games:
		_log("  - «%s» (%s/%s/%s): rating=%d revenue=%.0f week=%d" % [
			rg.title, rg.genre_id, rg.theme_id, rg.console_id,
			rg.rating, rg.revenue, rg.week_released,
		])
	_log("Команда на конец: %s" % _team_names())
	_log("=== Готово ===")
	get_tree().quit(0)


func _seed_starting_team() -> void:
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)


func _run_one_cycle(cycle_index: int) -> void:
	var plan: Dictionary = _plan_for_cycle(cycle_index)
	var project: Project = ProjectManager.start_project(
		"Проект-%d" % (cycle_index + 1),
		plan.genre, plan.theme, plan.console,
		plan.focus,
	)
	if project == null:
		_log("ОШИБКА: не удалось начать проект")
		return
	_log("Старт: %s / %s / %s (неделя %d)" % [
		plan.genre, plan.theme, plan.console, TimeManager.current_week
	])
	_log("Фокус: %s" % _format_focus(project.focus_weights))

	_advance_until_finished(project)
	_log("Готов: %d недель в разработке. Качество по стадиям:" % project.weeks_in_dev(TimeManager.current_week))
	for stage in Project.STAGES:
		_log("  %s: progress=%.2f quality=%.0f" % [
			stage, float(project.progress.get(stage, 0.0)), float(project.quality.get(stage, 0.0)),
		])

	var rating_breakdown: Dictionary = PressRating.breakdown(project)
	_log("Рейтинг: %d (raw_q=%.1f, тема×%.2f, консоль×%.2f, power×%.2f)" % [
		int(rating_breakdown.get("rating", 0)),
		float(rating_breakdown.get("raw_quality", 0.0)),
		float(rating_breakdown.get("theme_genre_mult", 1.0)),
		float(rating_breakdown.get("console_genre_mult", 1.0)),
		float(rating_breakdown.get("power_mult", 1.0)),
	])

	var released: ReleasedGame = ReleaseManager.release(project)
	if released == null:
		_log("ОШИБКА: релиз не прошёл")
		return
	var sales_bd: Dictionary = SalesManager.breakdown(project, released.rating)
	_log("Доход: revenue=%.0f (audience=%.0f × rating_f=%.2f × genre_bias=%.2f)" % [
		float(sales_bd.get("revenue", 0.0)),
		float(sales_bd.get("audience", 0.0)),
		float(sales_bd.get("rating_factor", 0.0)),
		float(sales_bd.get("genre_bias_mult", 1.0)),
	])
	_log("Деньги после релиза: %.0f" % GameState.money)

	_try_hire_after_cycle(cycle_index)


func _plan_for_cycle(cycle_index: int) -> Dictionary:
	# Три прохода — разные жанры/темы и разные фокусы, чтобы видеть влияние фокуса.
	var plans: Array = [
		{
			"genre": "rpg", "theme": "fantasy", "console": "home_pc",
			"focus": {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1},
		},
		{
			"genre": "shooter", "theme": "sci_fi", "console": "home_console_b",
			"focus": {"design": 0.2, "code": 0.4, "art": 0.3, "sound": 0.1},
		},
		{
			"genre": "strategy", "theme": "military", "console": "advanced_pc",
			"focus": {"design": 0.45, "code": 0.3, "art": 0.15, "sound": 0.1},
		},
	]
	return plans[cycle_index % plans.size()]


func _advance_until_finished(project: Project) -> void:
	var ticks: int = 0
	while not project.is_finished() and ticks < TICK_CAP:
		TimeManager.advance(1)
		ticks += 1
	if ticks >= TICK_CAP:
		_log("ВНИМАНИЕ: проект не закрылся за %d тиков (cap)" % TICK_CAP)


func _try_hire_after_cycle(cycle_index: int) -> void:
	if cycle_index >= CYCLES - 1:
		return
	for candidate in HiringManager.candidates():
		if HiringManager.can_hire(candidate):
			var hired: Employee = HiringManager.hire(String(candidate.get("id", "")))
			if hired != null:
				_log("Нанят: %s (ЗП %.0f/нед, стоимость %.0f). Деньги: %.0f" % [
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


func _format_focus(focus: Dictionary) -> String:
	var parts: Array[String] = []
	for stage in Project.STAGES:
		parts.append("%s=%.2f" % [stage, float(focus.get(stage, 0.0))])
	return ", ".join(parts)


func _log(msg: String) -> void:
	print(msg)
