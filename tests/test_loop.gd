extends Node

# Smoke-тест полного цикла Фазы 1 рубежа 1.
# Запуск: Godot --headless --path . -- --test  (см. main.gd).
#
# Покрывает:
#   - все 7 атомов (атом 7 «найм» — отдельным блоком до циклов);
#   - фокус-модель: разный фокус → разные quality;
#   - подписку DevelopmentSim на TimeManager.tick через GameState;
#   - payroll-снимок «по факту» (списывается еженедельно);
#   - закрытие техдолга Фазы 0.

const CYCLES: int = 3
const STAGES: Array[String] = ["design", "code", "art", "sound"]
const TICK_CAP: int = 500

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
	_cover_focus_model()
	_cover_payroll_per_tick()
	_cover_era_layer()
	_cover_upgrades()

	# 3 цикла — каждый в своей эпохе, чтобы покрыть весь путь временной линии.
	# Между циклами двигаем время до старта нужной эпохи: payroll списывается,
	# фильтр консолей меняется, ContentLoader на это правильно реагирует.
	var era_plans: Array = [
		{"target_year": 1977, "console": "home_pc",        "genre": "rpg",      "theme": "fantasy",  "focus": {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1}},
		{"target_year": 1985, "console": "home_console_a", "genre": "platformer","theme": "fairytale","focus": {"design": 0.3, "code": 0.3, "art": 0.3, "sound": 0.1}},
		{"target_year": 1992, "console": "advanced_pc",    "genre": "strategy", "theme": "military", "focus": {"design": 0.45, "code": 0.3, "art": 0.15, "sound": 0.1}},
	]
	for i in CYCLES:
		_advance_to_year(int(era_plans[i].target_year))
		_run_cycle(i, era_plans[i])

	_assert(GameState.released_games.size() >= CYCLES, "ожидаем >= %d релизов" % CYCLES)
	_assert(GameState.current_project == null, "после релиза current_project должен быть null")
	for rg in GameState.released_games:
		_assert(rg.rating >= 0 and rg.rating <= 100, "рейтинг вне [0..100]: %d" % rg.rating)
		_assert(rg.revenue >= 0.0, "revenue релиза должен быть >= 0 (payroll списан отдельно)")
		_assert(rg.genre_id != "" and rg.theme_id != "", "ReleasedGame должен сохранять genre_id и theme_id")

	if _failures.is_empty():
		print("[test_loop] OK — %d циклов прошли" % CYCLES)
		print("[test_loop] деньги=%.0f релизов=%d команда=%d неделя=%d" % [
			GameState.money, GameState.released_games.size(),
			GameState.team.size(), TimeManager.current_week,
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
		choice.focus,
	)
	_assert(project != null, "start_project вернул null")
	_assert(GameState.current_project == project, "GameState.current_project не выставлен")
	_assert_focus_normalized(project)

	_advance_until_finished(project)
	_assert(project.is_finished(), "проект не дошёл до финиша за %d тиков" % TICK_CAP)

	_assert(ReleaseManager.can_release(project), "проект не готов к релизу")
	var released: ReleasedGame = ReleaseManager.release(project)
	_assert(released != null, "release вернул null")
	_assert(project.is_released, "флаг is_released не выставился")
	_assert(GameState.current_project == null, "current_project должен сбрасываться")


# Атом 7 (найм) — гарантированное покрытие до первого проекта,
# пока стартовых денег точно хватает.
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


# Фокус-модель: для одного проекта проверяем, что 1 тик с разными фокусами
# даёт разные quality breakdowns. Покрывает: focus_weights влияет на результат,
# tick_breakdown отдаёт прозрачную раскладку.
func _cover_focus_model() -> void:
	var p_design := Project.new("focus-design", "rpg", "fantasy", "home_pc", 0, {"design": 1.0, "code": 0.0, "art": 0.0, "sound": 0.0})
	var p_code := Project.new("focus-code", "rpg", "fantasy", "home_pc", 0, {"design": 0.0, "code": 1.0, "art": 0.0, "sound": 0.0})
	DevelopmentSim.tick_project(p_design, GameState.team)
	DevelopmentSim.tick_project(p_code, GameState.team)
	_assert(p_design.progress["design"] > p_design.progress["code"], "при фокусе на дизайн прогресс design должен опережать code")
	_assert(p_code.progress["code"] > p_code.progress["design"], "при фокусе на код прогресс code должен опережать design")
	_assert(p_design.quality["design"] > p_design.quality["code"], "при фокусе на дизайн quality design должен опережать code")
	_assert(p_design.progress["sound"] > 0.0, "стадия с фокусом 0 всё равно должна двигаться (MIN_FOCUS_FRACTION)")
	var bd: Dictionary = DevelopmentSim.tick_breakdown(p_design, GameState.team)
	_assert(bd.has("design") and bd.has("code"), "tick_breakdown должен включать все стадии")
	_assert(float(bd["design"]["focus_share"]) > float(bd["code"]["focus_share"]), "focus_share design > code при фокусе 1:0")


# Слой мира: эпохи и доступность консолей по году.
# Покрывает: ContentLoader подхватил eras, EraManager.era_at_year выбирает правильную,
# is_console_available учитывает release_year/obsolete_year, available_console_ids
# отсекает несуществующие/устаревшие. Проверка ProjectManager.can_start.
func _cover_era_layer() -> void:
	_assert(ContentLoader.eras.size() >= 3, "ожидаем >= 3 эпохи, факт %d" % ContentLoader.eras.size())

	var dawn: Dictionary = EraManager.era_at_year(1977)
	_assert(String(dawn.get("id", "")) == "era_dawn", "1977 должен быть в era_dawn, факт %s" % dawn.get("id", "?"))
	var era_8: Dictionary = EraManager.era_at_year(1985)
	_assert(String(era_8.get("id", "")) == "era_8bit", "1985 должен быть в era_8bit, факт %s" % era_8.get("id", "?"))
	var era_16: Dictionary = EraManager.era_at_year(1992)
	_assert(String(era_16.get("id", "")) == "era_16bit", "1992 должен быть в era_16bit, факт %s" % era_16.get("id", "?"))

	# home_console_b релиз 1989 — в 1977 недоступен, в 1992 доступен.
	_assert(not EraManager.is_console_available("home_console_b", 1977), "home_console_b не должен быть доступен в 1977")
	_assert(EraManager.is_console_available("home_console_b", 1992), "home_console_b должен быть доступен в 1992")
	# arcade_box релиз 1975 — в 1977 доступен.
	_assert(EraManager.is_console_available("arcade_box", 1977), "arcade_box должен быть доступен в 1977")

	# ProjectManager.can_start должен отсекать недоступную консоль.
	_assert(not ProjectManager.can_start("rpg", "fantasy", "home_console_b"),
		"ProjectManager.can_start должен запрещать home_console_b в стартовом году")
	_assert(ProjectManager.can_start("rpg", "fantasy", "home_pc"),
		"ProjectManager.can_start должен разрешать home_pc в стартовом году")


# Блок 3: tech_level (скорость), разблокировки (quality), тренировки (skill).
# Каждый инструмент даёт понятный измеримый эффект.
func _cover_upgrades() -> void:
	# --- tech_level ---
	_assert(is_equal_approx(GameState.tech_level, GameState.STARTING_TECH_LEVEL),
		"стартовый tech_level должен быть %.2f" % GameState.STARTING_TECH_LEVEL)
	_assert(UpgradesManager.can_upgrade_tech(), "после стартовых денег апгрейд tech_level должен быть возможен")
	var tech_before: float = GameState.tech_level
	var money_before: float = GameState.money
	_assert(UpgradesManager.upgrade_tech(), "upgrade_tech должен сработать")
	_assert(is_equal_approx(GameState.tech_level, tech_before + UpgradesManager.TECH_LEVEL_STEP),
		"tech_level должен вырасти на %.2f" % UpgradesManager.TECH_LEVEL_STEP)
	_assert(is_equal_approx(GameState.money, money_before - UpgradesManager.TECH_LEVEL_COST),
		"деньги должны упасть на стоимость апгрейда tech_level")

	# Tech speed реально влияет на progress_per_tick через DevelopmentSim.
	var p_base := Project.new("speed-base", "rpg", "fantasy", "home_pc", 0, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	var saved_tech: float = GameState.tech_level
	GameState.tech_level = 1.0
	var bd_slow: Dictionary = DevelopmentSim.tick_breakdown(p_base, GameState.team)
	GameState.tech_level = 2.0
	var bd_fast: Dictionary = DevelopmentSim.tick_breakdown(p_base, GameState.team)
	_assert(float(bd_fast["design"]["rate_per_tick"]) > float(bd_slow["design"]["rate_per_tick"]),
		"при tech_level 2.0 rate_per_tick должен быть выше, чем при 1.0")
	GameState.tech_level = saved_tech

	# --- разблокировки ---
	var any_unlock_id: String = String(UpgradesManager.unlocks_list()[0])
	_assert(not UpgradesManager.is_unlocked(any_unlock_id), "разблокировка не должна быть активна сразу")
	# Эффект на quality_mult — до и после.
	var spec: Dictionary = UpgradesManager.get_unlock(any_unlock_id)
	var stage: String = String(spec.get("stage", ""))
	var mult_before: float = UpgradesManager.unlock_quality_mult(stage)
	_assert(UpgradesManager.can_buy_unlock(any_unlock_id), "стартовых денег должно хватать на хотя бы одну разблокировку")
	_assert(UpgradesManager.buy_unlock(any_unlock_id), "buy_unlock должен сработать")
	_assert(UpgradesManager.is_unlocked(any_unlock_id), "после покупки is_unlocked должен быть true")
	var mult_after: float = UpgradesManager.unlock_quality_mult(stage)
	_assert(mult_after > mult_before, "unlock_quality_mult должен вырасти после покупки")
	_assert(not UpgradesManager.can_buy_unlock(any_unlock_id), "повторная покупка той же разблокировки должна быть запрещена")

	# --- тренировки ---
	var emp_id: String = String(GameState.team[0].id)
	var emp: Employee = GameState.find_employee(emp_id)
	var skill_before: float = emp.skill_for("code")
	_assert(UpgradesManager.can_train(emp_id, "code"), "тренировка стартового сотрудника должна быть возможна")
	_assert(UpgradesManager.train(emp_id, "code"), "train должен сработать")
	_assert(emp.skill_for("code") > skill_before, "после тренировки skill_for(code) должен вырасти")
	_assert(is_equal_approx(emp.skill_for("code"), min(UpgradesManager.TRAIN_SKILL_CAP, skill_before + UpgradesManager.TRAIN_SKILL_STEP)),
		"шаг тренировки должен быть %.2f с кэпом %.2f" % [UpgradesManager.TRAIN_SKILL_STEP, UpgradesManager.TRAIN_SKILL_CAP])


# Payroll списывается еженедельно: один тик TimeManager.advance — одно списание.
func _cover_payroll_per_tick() -> void:
	var weekly: float = TeamManager.weekly_payroll(GameState.team)
	_assert(weekly > 0.0, "payroll команды должен быть > 0")
	var money_before: float = GameState.money
	TimeManager.advance(1)
	_assert(is_equal_approx(GameState.money, money_before - weekly),
		"после tick должны списаться зарплаты ровно за одну неделю (%.2f), факт дельта=%.2f" % [weekly, money_before - GameState.money])


# Прокрутка времени до целевого года (для смены эпохи между циклами).
func _advance_to_year(target_year: int) -> void:
	while TimeManager.get_year() < target_year:
		TimeManager.advance(1)


# Прокрутка времени до завершения проекта. Цикл tick идёт через GameState
# (он подписан на TimeManager.tick) — DevelopmentSim не вызывается напрямую.
func _advance_until_finished(project: Project) -> void:
	var ticks: int = 0
	while not project.is_finished() and ticks < TICK_CAP:
		TimeManager.advance(1)
		ticks += 1
	_assert(ticks < TICK_CAP, "проект не закрылся за %d тиков" % TICK_CAP)


func _assert_focus_normalized(project: Project) -> void:
	var sum: float = 0.0
	for stage in STAGES:
		sum += float(project.focus_weights.get(stage, 0.0))
	_assert(is_equal_approx(sum, 1.0), "сумма focus_weights должна быть 1.0, факт %.4f" % sum)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[test_loop] ASSERT FAILED: %s" % msg)
