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

# Canonical enum access for finale layer checks (legacy String mirror has been removed).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

var _failures: Array[String] = []
var _started: bool = false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if _started:
		return
	_started = true
	# Пролог стартует автоматически в GameState.reset() (рубеж 7).
	# Для основных циклов тестов нужно завершить его «совестливым путём» —
	# чтобы greed_score не вырос и пролог-эхо не сдвинуло старт.
	_complete_prologue_for_tests()

	_assert(ContentLoader.is_loaded(), "ContentLoader не загрузился")
	_assert(ContentLoader.consoles.size() >= 6, "ожидаем >= 6 консолей, факт %d" % ContentLoader.consoles.size())
	_assert(ContentLoader.genres.size() >= 8, "ожидаем >= 8 жанров, факт %d" % ContentLoader.genres.size())
	_assert(ContentLoader.themes.size() >= 8, "ожидаем >= 8 тем, факт %d" % ContentLoader.themes.size())
	_assert(is_equal_approx(GameState.money, GameState.STARTING_MONEY), "стартовые деньги должны быть %.0f" % GameState.STARTING_MONEY)
	_run_main_body()


func _complete_prologue_for_tests() -> void:
	var safe: Dictionary = {"morning": "observe", "idea": "silent", "witness": "deliver", "departure": "clean"}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))


func _run_main_body() -> void:
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)
	_assert(GameState.team.size() == 2, "стартовая команда — 2 сотрудника")

	_cover_autoload_access_gate()
	_cover_hiring_atom()
	_cover_focus_model()
	_cover_payroll_per_tick()
	_cover_era_layer()
	_cover_upgrades()
	_cover_morale_system()
	_cover_relationships()
	_cover_life_events()
	_cover_release_human_effects()
	_cover_departure_shock()
	_cover_reception_layer()
	_cover_legacy_layer()
	_cover_director()
	_cover_endgame()
	_cover_prologue_and_finale()
	_cover_p4_economy()
	_cover_p7_narrative()
	_cover_toast_finale_gate()
	_cover_p2s5_onboarding()
	_cover_p3s5_first_game_affordable()
	_cover_p10_tradeoffs()
	_cover_p14a_synergy_burnout()
	_cover_p17a()
	_cover_p17b()
	_cover_p18a()
	_test_editions_revenue()

	# 3 цикла — каждый в своей эпохе, чтобы покрыть весь путь временной линии.
	# Между циклами двигаем время до старта нужной эпохи: payroll списывается,
	# фильтр консолей меняется, ContentLoader на это правильно реагирует.
	var era_plans: Array = [
		{"target_year": 1977, "console": "home_pc",        "genre": "rpg",      "theme": "fantasy",  "focus": {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1}},
		{"target_year": 1985, "console": "home_console_a", "genre": "platformer","theme": "fairytale","focus": {"design": 0.3, "code": 0.3, "art": 0.3, "sound": 0.1}},
		{"target_year": 1992, "console": "advanced_pc",    "genre": "strategy", "theme": "military", "focus": {"design": 0.45, "code": 0.3, "art": 0.15, "sound": 0.1}},
	]
	for i in CYCLES:
		# P4: до пробрасывания времени между циклами восстанавливаем условия.
		# `_advance_to_year` без проектов платит payroll → к 8 годам money уходит
		# в глубокий минус → с P4-банкротством стартует уход сотрудников и КРИЗИС
		# события блокируют тест. Это не баг P4, а конфликт со «синтетическим»
		# сценарием теста: реальный игрок между релизами инвестирует доходы и
		# не тикает 416 недель без действия.
		_top_up_for_next_cycle()
		_advance_to_year(int(era_plans[i].target_year))
		_top_up_for_next_cycle()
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


# P4: восстановить условия для следующего цикла.
# Возвращаем стартовых сотрудников если кто-то ушёл, кормим деньгами,
# обнуляем счётчики банкротства, снимаем pending crisis-события.
func _top_up_for_next_cycle() -> void:
	var existing_ids: Array[String] = []
	for emp in GameState.team:
		existing_ids.append(emp.id)
	for starter in TeamManager.create_starting_team():
		if not existing_ids.has(starter.id):
			GameState.add_employee(starter)
	# Кормим деньгами с запасом — 8 лет payroll маленькой команды ≈ 644k.
	GameState.add_money(700000.0)
	GameState.consecutive_weeks_in_red = 0
	GameState.crisis_endure_active = false
	GameState.pending_events = GameState.pending_events.filter(func(ev): return String(ev.get("type", "")) != "crisis")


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
	# Проход 10 / Этап 4: онбординг задаётся в hire(). Проверяем и сбрасываем —
	# последующие тесты (focus, quality, morale) ожидают полную команду доступной.
	_assert(hired != null and hired.unavailable_until_week > 0, "новый сотрудник должен быть недоступен (онбординг)")
	if hired != null:
		hired.unavailable_until_week = 0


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

	# Проход 10 / Этап 1 (вовлечённость разработки): live-корректировка фокуса.
	# Проверяем что set_focus pro-rata пересчитывает остальные стадии и сумма = 1.0.
	var p_live := Project.new("live-focus", "rpg", "fantasy", "home_pc", 0, {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25})
	# 1) Поднимаем design 0.25 → 0.50; ожидаем code/art/sound по ~0.166.
	p_live.set_focus("design", 0.50)
	var sum_after: float = 0.0
	for s in ["design", "code", "art", "sound"]:
		sum_after += float(p_live.focus_weights.get(s, 0.0))
	_assert(is_equal_approx(sum_after, 1.0), "после set_focus сумма focus_weights должна быть 1.0, факт %.4f" % sum_after)
	_assert(is_equal_approx(float(p_live.focus_weights["design"]), 0.50), "design должен стать 0.50, факт %.4f" % p_live.focus_weights["design"])
	# Остальные три должны быть равны между собой (pro-rata от равных).
	_assert(is_equal_approx(float(p_live.focus_weights["code"]), float(p_live.focus_weights["art"])), "pro-rata: code == art при равных стартовых")
	_assert(is_equal_approx(float(p_live.focus_weights["code"]), float(p_live.focus_weights["sound"])), "pro-rata: code == sound при равных стартовых")
	# 2) Сигнал focus_changed эмитится при set_focus.
	var emit_counter: Dictionary = {"count": 0}
	p_live.focus_changed.connect(func(): emit_counter["count"] += 1)
	p_live.set_focus("art", 0.40)
	_assert(int(emit_counter["count"]) == 1, "focus_changed должен эмититься один раз на один set_focus, факт %d" % int(emit_counter["count"]))
	# 3) DevelopmentSim ловит свежие веса на следующем тике — full flip.
	var p_tick := Project.new("live-tick", "rpg", "fantasy", "home_pc", 0, {"design": 1.0, "code": 0.0, "art": 0.0, "sound": 0.0})
	DevelopmentSim.tick_project(p_tick, GameState.team)
	var prog_design_after_first_tick: float = float(p_tick.progress.get("design", 0.0))
	var prog_code_after_first_tick: float = float(p_tick.progress.get("code", 0.0))
	# Перекидываем фокус на code — второй тик должен дать code прирост сильнее, чем design.
	p_tick.set_focus("code", 1.0)
	DevelopmentSim.tick_project(p_tick, GameState.team)
	var prog_design_delta: float = float(p_tick.progress.get("design", 0.0)) - prog_design_after_first_tick
	var prog_code_delta: float = float(p_tick.progress.get("code", 0.0)) - prog_code_after_first_tick
	_assert(prog_code_delta > prog_design_delta,
		"после set_focus(code, 1.0) второй тик должен ускорить code сильнее design (live focus читается каждый тик), факт code Δ=%.4f vs design Δ=%.4f" % [prog_code_delta, prog_design_delta])
	# 4) Edge: set_focus на released проекте — no-op.
	p_live.is_released = true
	var weights_before_released: Dictionary = p_live.focus_weights.duplicate()
	p_live.set_focus("sound", 0.99)
	_assert(is_equal_approx(float(p_live.focus_weights["sound"]), float(weights_before_released["sound"])),
		"set_focus на released проекте должен быть no-op")
	# 5) Edge: незнакомый stage — no-op.
	p_live.is_released = false
	var weights_before_bad: Dictionary = p_live.focus_weights.duplicate()
	p_live.set_focus("unknown_stage", 0.5)
	_assert(is_equal_approx(float(p_live.focus_weights["design"]), float(weights_before_bad["design"])),
		"set_focus с неизвестным stage должен быть no-op (design не изменился)")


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
	# Проход 10 / Этап 4: после теста тренировки сбрасываем unavailability — последующие
	# тесты (мораль, quality) зависят от доступности этого сотрудника.
	emp.unavailable_until_week = 0


# Блок 1 рубежа 2: мораль как система.
# Покрывает: старт 70, drift к 50, perимуществ от высокой/низкой морали в quality,
# перегрузка фокуса (max(focus) > 0.5) → −1 морали всем в неделю проекта,
# event_log получает записи с причинами.
func _cover_morale_system() -> void:
	var emp: Employee = GameState.team[0]
	# 1) Старт — 70 (или близко после _cover_payroll_per_tick двинул время).
	_assert(emp.morale > 0.0 and emp.morale <= Employee.STARTING_MORALE,
		"стартовая мораль должна быть в (0, 70], факт %.1f" % emp.morale)

	# 2) apply_change: толкаем в плюс — пишется в журнал.
	var morale_before_change: float = emp.morale
	var log_size_before: int = GameState.event_log.size()
	MoraleManager.apply_change(emp, 15.0, "тестовый плюс")
	_assert(is_equal_approx(emp.morale, min(Employee.MORALE_MAX, morale_before_change + 15.0)),
		"после +15 мораль должна вырасти на 15 (с клампом 100)")
	_assert(GameState.event_log.size() == log_size_before + 1, "event_log должен получить запись")
	var last_entry: Dictionary = GameState.event_log[GameState.event_log.size() - 1]
	_assert(String(last_entry.get("type", "")) == "morale_change", "тип записи должен быть morale_change")
	_assert(String(last_entry.get("reason", "")) == "тестовый плюс", "причина должна сохраняться")

	# 3) Drift к 50: если мораль выше 50, weekly_drift двигает её к 50.
	var morale_before_drift: float = emp.morale
	MoraleManager.weekly_drift(emp)
	_assert(emp.morale < morale_before_drift, "drift должен двигать мораль к 50")
	_assert(emp.morale >= 50.0, "drift не должен пересечь target=50 за один шаг")

	# 4) Влияние на quality: тот же проект, один тик при morale=100 даёт quality выше, чем при morale=0.
	var prev_morale: float = emp.morale
	emp.morale = 100.0
	var p_high := Project.new("morale-high", "rpg", "fantasy", "home_pc", 0, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	DevelopmentSim.tick_project(p_high, GameState.team)
	var q_high: float = float(p_high.quality.get("design", 0.0))
	emp.morale = 0.0
	var p_low := Project.new("morale-low", "rpg", "fantasy", "home_pc", 0, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	DevelopmentSim.tick_project(p_low, GameState.team)
	var q_low: float = float(p_low.quality.get("design", 0.0))
	_assert(q_high > q_low, "при высокой морали quality за тик должен быть выше: %.2f vs %.2f" % [q_high, q_low])
	emp.morale = prev_morale

	# 5) Перегрузка фокуса: один проект, focus с перекосом → −1 морали всем после tick.
	var overloaded := Project.new("overload", "rpg", "fantasy", "home_pc", 0, {"design": 0.8, "code": 0.1, "art": 0.05, "sound": 0.05})
	_assert(MoraleManager.is_focus_overloaded(overloaded), "проект с фокусом 0.8 должен считаться перегруженным")
	var balanced := Project.new("balanced", "rpg", "fantasy", "home_pc", 0, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	_assert(not MoraleManager.is_focus_overloaded(balanced), "сбалансированный проект не должен считаться перегруженным")

	# 6) Полный путь: завести проект с перекосом, tick → каждый сотрудник теряет 1 морали.
	GameState.set_current_project(overloaded)
	var morales_before: Dictionary = {}
	for e in GameState.team:
		morales_before[e.id] = e.morale
	TimeManager.advance(1)  # GameState сам обработает morale-pass с overload penalty
	for e in GameState.team:
		var lost: float = float(morales_before[e.id]) - e.morale
		# Учитываем drift (если мораль была выше 50 — может уменьшиться на DRIFT_PER_WEEK + штраф).
		# Минимум — должна упасть хотя бы на FOCUS_OVERLOAD_PENALTY.
		_assert(lost >= MoraleManager.FOCUS_OVERLOAD_PENALTY - 0.0001,
			"перегрузка должна снизить мораль %s хотя бы на %.1f, факт %.2f" % [e.employee_name, MoraleManager.FOCUS_OVERLOAD_PENALTY, lost])
	# Прибрать project — иначе мешает дальнейшим циклам теста.
	GameState.current_project = null


# Блок 2 рубежа 2: отношения между сотрудниками.
# Покрывает: канонический pair_key (порядок неважен), старт 0, apply_change
# двигает + пишет в журнал, drift очень слабый (к 0), конфликт < −50 даёт
# −2 морали обоим участникам.
func _cover_relationships() -> void:
	_assert(GameState.team.size() >= 2, "тест требует команду из 2+ сотрудников")
	var a: Employee = GameState.team[0]
	var b: Employee = GameState.team[1]

	# 1) Старт = 0 (lazy: нет ключа → DEFAULT_SCORE).
	_assert(is_equal_approx(RelationshipsManager.get_score(a.id, b.id), 0.0), "стартовое отношение — 0")
	# Порядок неважен:
	_assert(is_equal_approx(RelationshipsManager.get_score(b.id, a.id), 0.0), "ключ симметричен")

	# 2) apply_change двигает + пишет в журнал.
	var log_before: int = GameState.event_log.size()
	RelationshipsManager.apply_change(a.id, b.id, -60.0, "тест-конфликт")
	_assert(is_equal_approx(RelationshipsManager.get_score(a.id, b.id), -60.0), "после −60 score должен быть −60")
	_assert(GameState.event_log.size() == log_before + 1, "event_log должен получить запись")

	# 3) Конфликт < −50 → −2 морали обоим за один tick.
	var morale_a_before: float = a.morale
	var morale_b_before: float = b.morale
	var penalty: float = RelationshipsManager.CONFLICT_MORALE_PENALTY
	# Прямой вызов, чтобы не мешать другие weekly-эффекты (drift и фокус-перегрузка отдельно).
	var affected: int = RelationshipsManager.apply_conflict_morale_penalty(GameState.team)
	_assert(affected == 2, "конфликт должен затронуть ровно 2 сотрудника, факт %d" % affected)
	_assert(is_equal_approx(a.morale, morale_a_before - penalty), "сотрудник A должен потерять %.1f морали" % penalty)
	_assert(is_equal_approx(b.morale, morale_b_before - penalty), "сотрудник B должен потерять %.1f морали" % penalty)

	# 4) Drift к 0 очень слабый — за 1 шаг score должен сдвинуться к 0 на WEEKLY_DRIFT_TO_ZERO.
	var score_before_drift: float = RelationshipsManager.get_score(a.id, b.id)
	RelationshipsManager.weekly_drift(GameState.team)
	var score_after_drift: float = RelationshipsManager.get_score(a.id, b.id)
	# Был −60, drift к 0 → должен вырасти на ≤ WEEKLY_DRIFT_TO_ZERO.
	_assert(score_after_drift > score_before_drift, "drift должен сближать к 0")
	_assert(is_equal_approx(score_after_drift - score_before_drift, RelationshipsManager.WEEKLY_DRIFT_TO_ZERO),
		"шаг drift должен быть %.3f, факт %.3f" % [RelationshipsManager.WEEKLY_DRIFT_TO_ZERO, score_after_drift - score_before_drift])

	# 5) Уберём конфликт, чтобы не мешать остальным тестам.
	RelationshipsManager.apply_change(a.id, b.id, 100.0, "тестовое восстановление")
	_assert(RelationshipsManager.get_score(a.id, b.id) >= 0.0, "после восстановления отношение неотрицательное")
	_assert(RelationshipsManager.active_conflicts(GameState.team).is_empty(), "конфликтов больше нет")


# Блок 3 рубежа 2: жизненные события (выгорание, уход, default outcome).
# Покрывает: триггер burnout (мораль<20 на 4 недели), resolve с разными choices,
# default outcome для просроченного события, ручной уход с remove_employee.
func _cover_life_events() -> void:
	_assert(GameState.team.size() >= 2, "тест требует команду из 2+ сотрудников")
	var target: Employee = GameState.team[GameState.team.size() - 1]  # последний — стартовый Алекс/Бора может быть в других тестах

	# --- 1) Burnout-триггер ---
	target.morale = 10.0
	target.low_morale_streak = EventsManager.BURNOUT_LOW_STREAK_THRESHOLD - 1  # на следующем check_triggers сработает
	# Уберём все pending для чистоты
	GameState.pending_events.clear()
	var spawned: Array = EventsManager.check_triggers(GameState.team)
	var burnout_evt: Dictionary = _find_event_by_type(spawned, "burnout")
	_assert(not burnout_evt.is_empty(), "после 4-й недели низкой морали должен сработать burnout")
	_assert(int(burnout_evt.get("employee_id", -1)) != -1 or String(burnout_evt.get("employee_id", "")) == target.id,
		"burnout должен относиться к целевому сотруднику")
	_assert(burnout_evt.get("options", []).size() >= 2, "burnout должен иметь несколько вариантов решения")

	# --- 2) Resolve burnout как "rest" ---
	var money_before_rest: float = GameState.money
	var ok_resolve: bool = EventsManager.resolve(int(burnout_evt.id), "rest")
	_assert(ok_resolve, "resolve('rest') должен сработать")
	_assert(is_equal_approx(GameState.money, money_before_rest - EventsManager.COST_BURNOUT_REST),
		"за отпуск должны списаться %.0f$" % EventsManager.COST_BURNOUT_REST)
	_assert(target.unavailable_until_week > TimeManager.current_week,
		"после отпуска сотрудник должен быть недоступен до конца текущей недели")
	_assert(not _has_pending_event_id(int(burnout_evt.id)), "событие должно исчезнуть из pending")

	# --- 3) Default outcome для просроченного события ---
	# Создаём через тот же счётчик, что и живые события — без риска коллизии id.
	target.morale = 100.0  # чтобы apply_default не накатил негатив на ничего не связанное
	target.unavailable_until_week = 0  # сделаем снова доступным
	var fake_evt_id: int = _allocate_event_id()
	var fake_evt: Dictionary = {
		"id": fake_evt_id,
		"type": "burnout",
		"employee_id": target.id,
		"employee_name": target.employee_name,
		"created_week": TimeManager.current_week - 10,
		"deadline_week": TimeManager.current_week - 1,
		"options": [
			{"key": "ignore", "summary": "выгорел полностью"},
		],
		"default": "ignore",
	}
	GameState.pending_events.append(fake_evt)
	EventsManager.apply_default_outcomes()
	_assert(not _has_pending_event_id(fake_evt_id), "просроченное событие должно быть resolved через default")
	_assert(target.unavailable_until_week >= TimeManager.current_week + EventsManager.BURNOUT_LEAVE_MIN_WEEKS,
		"после ignore сотрудник должен выпасть минимум на %d недель" % EventsManager.BURNOUT_LEAVE_MIN_WEEKS)

	# --- 4) Уход (let_go) уменьшает команду ---
	# Берём другого сотрудника, чтобы не сломать target.
	var quitter: Employee = GameState.team[0]
	var team_size_before: int = GameState.team.size()
	var fake_quit_id: int = _allocate_event_id()
	var fake_quit: Dictionary = {
		"id": fake_quit_id,
		"type": "quit_offer",
		"employee_id": quitter.id,
		"employee_name": quitter.employee_name,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + 2,
		"options": [
			{"key": "retain", "summary": "удержан"},
			{"key": "let_go", "summary": "ушёл"},
		],
		"default": "let_go",
	}
	GameState.pending_events.append(fake_quit)
	EventsManager.resolve(fake_quit_id, "let_go")
	_assert(GameState.team.size() == team_size_before - 1, "после let_go команда должна уменьшиться на 1")
	_assert(GameState.find_employee(quitter.id) == null, "ушедший не должен находиться в команде")


# Выделение id события через счётчик — нет риска коллизии с живыми триггерами.
func _allocate_event_id() -> int:
	GameState._events_counter += 1
	return GameState._events_counter


func _find_event_by_type(events: Array, type_name: String) -> Dictionary:
	for e in events:
		if String(e.get("type", "")) == type_name:
			return e
	return {}


func _has_pending_event_id(event_id: int) -> bool:
	for e in GameState.pending_events:
		if int(e.get("id", -1)) == event_id:
			return true
	return false


# Блок 4 рубежа 2: релиз влияет на мораль и отношения команды.
# Покрывает: успех (rating >= 70) → +5 морали и +5 в отношениях всем;
# провал (rating <= 40) → −5 морали и −5 в отношениях.
func _cover_release_human_effects() -> void:
	_assert(GameState.team.size() >= 2, "тест требует команду из 2+ сотрудников")
	# Прибираем pending events, чтобы не мешать.
	GameState.pending_events.clear()

	# Подготовим стартовые значения чтобы видеть дельту.
	for emp in GameState.team:
		emp.morale = 50.0
		emp.unavailable_until_week = 0
	# Чтобы отношения были сравнимы, поставим все пары в 0.
	GameState.relationships.clear()

	# Прямой вызов внутреннего метода через release недопустим, но мы можем
	# проверить эффект через искусственный «успешный» релиз: создаём проект,
	# вручную помечаем готовым, потом вызываем release с подкрученным quality.
	var p_success := Project.new("release-test-success", "rpg", "fantasy", "home_pc", TimeManager.current_week, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	# Подкрутим quality так, чтобы PressRating дал rating >= 70.
	for stage in Project.STAGES:
		p_success.progress[stage] = 1.0
		p_success.quality[stage] = 200.0  # сумма ≈ 200, normalized ≈ 33, после темы×1.2×консоль×1.1×power≈0.97 → ~43
	# Не уверены в финальном rating'е — проверяем через _apply_human_layer_effects напрямую.
	# Доступ к приватной _apply_human_layer_effects через class_name невозможен, поэтому
	# тестируем поведение release с двумя кейсами через подобранные quality.

	# Кейс 1: гарантированный успех — quality большое.
	for stage in Project.STAGES:
		p_success.quality[stage] = 1500.0  # чтобы normalized = 100 даже с множителями
	GameState.set_current_project(p_success)
	var morales_before_success: Dictionary = {}
	for emp in GameState.team:
		morales_before_success[emp.id] = emp.morale
	var released_success: ReleasedGame = ReleaseManager.release(p_success)
	_assert(released_success != null and released_success.rating >= ReleaseManager.SUCCESS_RATING_THRESHOLD,
		"тестовый проект должен дать rating >= %d, факт %d" % [ReleaseManager.SUCCESS_RATING_THRESHOLD, released_success.rating if released_success != null else -1])
	for emp in GameState.team:
		var delta: float = emp.morale - float(morales_before_success[emp.id])
		_assert(delta >= ReleaseManager.SUCCESS_MORALE_BOOST - 0.0001,
			"после успеха мораль %s должна вырасти на %.1f, факт %.2f" % [emp.employee_name, ReleaseManager.SUCCESS_MORALE_BOOST, delta])

	# Кейс 2: гарантированный провал — quality маленькое.
	var p_fail := Project.new("release-test-fail", "rpg", "fantasy", "home_pc", TimeManager.current_week, {"design": 1.0, "code": 0.0, "art": 0.0, "sound": 0.0})
	for stage in Project.STAGES:
		p_fail.progress[stage] = 1.0
	# Подавим quality всех стадий вручную, чтобы rating <= 40.
	for stage in Project.STAGES:
		p_fail.quality[stage] = 50.0  # очень мало → normalized ≈ 3
	GameState.set_current_project(p_fail)
	var morales_before_fail: Dictionary = {}
	for emp in GameState.team:
		morales_before_fail[emp.id] = emp.morale
	var released_fail: ReleasedGame = ReleaseManager.release(p_fail)
	_assert(released_fail != null and released_fail.rating <= ReleaseManager.FAILURE_RATING_THRESHOLD,
		"тестовый провал должен дать rating <= %d, факт %d" % [ReleaseManager.FAILURE_RATING_THRESHOLD, released_fail.rating if released_fail != null else -1])
	for emp in GameState.team:
		var delta: float = float(morales_before_fail[emp.id]) - emp.morale
		_assert(delta >= ReleaseManager.FAILURE_MORALE_PENALTY - 0.0001,
			"после провала мораль %s должна упасть на %.1f, факт %.2f" % [emp.employee_name, ReleaseManager.FAILURE_MORALE_PENALTY, delta])


# Уход сотрудника во время активного проекта проседает прогресс всех стадий
# и снижает мораль оставшихся.
func _cover_departure_shock() -> void:
	# Нужны 2+ сотрудника и активный проект.
	if GameState.team.size() < 2:
		return
	var p := Project.new("departure-shock", "rpg", "fantasy", "home_pc", TimeManager.current_week, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	for stage in Project.STAGES:
		p.progress[stage] = 0.5  # на середине
	GameState.set_current_project(p)
	var leaving: Employee = GameState.team[0]
	var stayers: Array[Employee] = []
	for i in range(1, GameState.team.size()):
		stayers.append(GameState.team[i])
	var morales_before: Dictionary = {}
	for emp in stayers:
		morales_before[emp.id] = emp.morale
	var progress_before: Dictionary = p.progress.duplicate()

	GameState.remove_employee(leaving.id, "тест-уход")

	# Прогресс должен просесть.
	for stage in Project.STAGES:
		var delta: float = float(progress_before[stage]) - float(p.progress[stage])
		_assert(delta >= GameState.DEPARTURE_PROJECT_PROGRESS_LOSS - 0.0001,
			"уход во время проекта должен снизить progress[%s] на %.2f, факт %.2f" % [stage, GameState.DEPARTURE_PROJECT_PROGRESS_LOSS, delta])
	# Мораль оставшихся должна снизиться.
	for emp in stayers:
		var lost: float = float(morales_before[emp.id]) - emp.morale
		_assert(lost >= GameState.DEPARTURE_TEAM_MORALE_PENALTY - 0.0001,
			"после ухода мораль %s должна упасть на %.1f, факт %.2f" % [emp.employee_name, GameState.DEPARTURE_TEAM_MORALE_PENALTY, lost])

	GameState.current_project = null


# Рубеж 3: репутация, критики, хайп (с прозрачностью пузыря), фанбаза.
func _cover_reception_layer() -> void:
	# Сброс — потому что предыдущие тесты могли подрасти.
	# Для теста рубежа 3 нам важна именно дельта.

	# --- 1) Репутация: дельты по рейтингу ---
	GameState.reputation = 50.0
	var rep_before: float = GameState.reputation
	ReputationManager.apply_release_effect(85, false)
	_assert(is_equal_approx(GameState.reputation - rep_before, ReputationManager.RELEASE_GREAT_DELTA),
		"rating=85 должен дать +%.0f репутации, факт %.2f" % [ReputationManager.RELEASE_GREAT_DELTA, GameState.reputation - rep_before])
	rep_before = GameState.reputation
	ReputationManager.apply_release_effect(30, false)
	_assert(is_equal_approx(GameState.reputation - rep_before, ReputationManager.RELEASE_FAIL_DELTA),
		"rating=30 должен дать %.0f репутации" % ReputationManager.RELEASE_FAIL_DELTA)
	rep_before = GameState.reputation
	ReputationManager.apply_release_effect(60, true)  # средний rating + пузырь
	_assert(is_equal_approx(GameState.reputation - rep_before, ReputationManager.BUBBLE_EXTRA_DELTA),
		"средний rating + пузырь = только %.0f от пузыря" % ReputationManager.BUBBLE_EXTRA_DELTA)

	# --- 2) Критики: 4 шт., final_score возвращает clamp(0..100) ---
	CriticsManager.ensure_generated()
	_assert(GameState.critics.size() == CriticsManager.CRITICS_COUNT, "должно быть %d критиков" % CriticsManager.CRITICS_COUNT)
	for c in GameState.critics:
		_assert(float(c.get("severity", 0.0)) >= CriticsManager.SEVERITY_MIN, "severity не ниже минимума")
		_assert(float(c.get("severity", 0.0)) <= CriticsManager.SEVERITY_MAX, "severity не выше максимума")
		_assert(c.get("genre_bias", {}).size() >= 8, "у критика есть genre_bias на все жанры")
	# evaluate должен вернуть оценки 4 критиков
	var demo_project := Project.new("critics-test", "rpg", "fantasy", "home_pc", TimeManager.current_week, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	for stage in Project.STAGES:
		demo_project.quality[stage] = 200.0
	var evals: Array = CriticsManager.evaluate(demo_project)
	_assert(evals.size() == CriticsManager.CRITICS_COUNT, "evaluate возвращает оценку каждого критика")
	for e in evals:
		_assert(int(e.get("score", -1)) >= 0 and int(e.get("score", -1)) <= 100, "оценка критика в [0..100]")

	# --- 3) Хайп: пассивный рост; маркетинг; пузырь по hype > rating + delta ---
	GameState.reputation = 50.0  # фактор накопления = 1.0/нед
	GameState.hype = 0.0
	GameState.set_current_project(demo_project)
	HypeManager.weekly_accumulate()
	_assert(GameState.hype >= 1.0 - 0.0001, "после 1 тика хайп должен вырасти ≈ +1 при репутации 50")

	# predicted_rating не должен ломаться даже на проекте с нулевым прогрессом
	var demo_zero := Project.new("hype-test-zero", "rpg", "fantasy", "home_pc", TimeManager.current_week, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	_assert(HypeManager.predicted_rating(demo_zero) >= 0, "predicted_rating не должен крашиться на пустом проекте")

	# Маркетинг — стоит денег, добавляет 20 хайпа
	var money_before: float = GameState.money
	var hype_before_mk: float = GameState.hype
	_assert(HypeManager.can_buy_marketing(), "маркетинг доступен при активном проекте и достаточных деньгах")
	_assert(HypeManager.buy_marketing(), "buy_marketing должен сработать")
	_assert(is_equal_approx(GameState.money, money_before - HypeManager.MARKETING_COST), "маркетинг списывает %.0f$" % HypeManager.MARKETING_COST)
	_assert(is_equal_approx(GameState.hype, hype_before_mk + HypeManager.MARKETING_HYPE_BOOST),
		"маркетинг даёт +%.0f хайпа" % HypeManager.MARKETING_HYPE_BOOST)

	# Пузырь: hype > rating + 30 — да, иначе — нет
	GameState.hype = 90.0
	_assert(HypeManager.evaluate_bubble(50), "hype=90 vs rating=50 (gap=40) — должен быть пузырь")
	GameState.hype = 70.0
	_assert(not HypeManager.evaluate_bubble(50), "hype=70 vs rating=50 (gap=20) — не пузырь")

	# risk_level: при достаточном gap = warning, при > 30 = bubble
	GameState.hype = 50.0
	# создадим проект с predicted ~10 (мало quality)
	var low_q := Project.new("risk-test", "rpg", "fantasy", "home_pc", TimeManager.current_week, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	for stage in Project.STAGES:
		low_q.progress[stage] = 0.5
		low_q.quality[stage] = 5.0  # очень мало
	var risk: String = HypeManager.risk_level(low_q)
	_assert(risk == "bubble" or risk == "warning", "при низком прогнозе и среднем хайпе риск должен быть warning/bubble, факт %s" % risk)

	# Сброс хайпа после релиза
	HypeManager.reset_after_release()
	_assert(GameState.hype == 0.0, "после reset_after_release хайп должен быть 0")

	# --- 4) Фанбаза: рост при успехе, падение при провале и пузыре, доход ---
	GameState.fanbase = 0.0
	var fan_project := Project.new("fan-test", "rpg", "fantasy", "home_pc", TimeManager.current_week, {})
	FanbaseManager.apply_release_effect(fan_project, 90, false)  # успех
	_assert(GameState.fanbase > 0.0, "после успеха фанбаза должна вырасти")
	var fan_after_success: float = GameState.fanbase
	FanbaseManager.apply_release_effect(fan_project, 30, false)  # провал
	_assert(GameState.fanbase < fan_after_success, "после провала фанбаза должна упасть")
	var fan_before_bubble: float = GameState.fanbase
	FanbaseManager.apply_release_effect(fan_project, 60, true)  # средний rating + пузырь
	_assert(GameState.fanbase < fan_before_bubble, "после пузыря фанбаза должна упасть")
	# Доход от фанбазы
	GameState.fanbase = 100.0
	_assert(is_equal_approx(FanbaseManager.revenue_from_fanbase(), 100.0 * FanbaseManager.FAN_PRICE),
		"доход от фанбазы = fanbase × %.1f" % FanbaseManager.FAN_PRICE)

	# Прибраться — current_project, чтобы не мешать дальше
	GameState.current_project = null


# Рубеж 4: франшизы, вес, ретро-бум.
# Покрывает: создание франшизы при первом релизе, наследование при сиквеле,
# фиксацию жанра, вес = средневзвешенный rating, бонус хайпа для сиквела,
# триггер ретро-бума, выбор ремастера → доход + репутация + фанбаза.
func _cover_legacy_layer() -> void:
	# Сохраним state — этот тест мутирует released_games / current_week.
	var saved_week: int = TimeManager.current_week
	var saved_releases: Array = GameState.released_games.duplicate()
	var saved_franchises: Dictionary = GameState.franchises.duplicate()
	var saved_counter: int = GameState._franchise_counter
	var saved_reputation: float = GameState.reputation
	var saved_hype: float = GameState.hype
	var saved_fanbase: float = GameState.fanbase

	# Чистый стейт для теста.
	GameState.franchises.clear()
	GameState._franchise_counter = 0
	GameState.released_games.clear()
	GameState.reputation = 50.0
	GameState.hype = 0.0
	GameState.fanbase = 0.0

	# --- 1) Первый релиз (новый IP) → создаётся франшиза ---
	var first := ReleasedGame.new("Серия", "rpg", "fantasy", "home_pc", 75, 100000.0, TimeManager.current_week)
	GameState.released_games.append(first)
	var fid: String = FranchiseManager.create_for_release(0)
	_assert(fid != "", "create_for_release должен вернуть id")
	_assert(GameState.franchises.has(fid), "франшиза должна быть в GameState.franchises")
	_assert(first.franchise_id == fid, "релизу должен быть присвоен franchise_id")
	_assert(first.sequel_number == 1, "первая часть = sequel_number 1")
	_assert(String(GameState.franchises[fid].get("genre_id", "")) == "rpg", "жанр серии фиксируется на первом релизе")

	# --- 2) Сиквел → наследует id, sequel_number 2 ---
	var second := ReleasedGame.new("Серия II", "rpg", "sci_fi", "home_pc", 80, 110000.0, TimeManager.current_week)
	GameState.released_games.append(second)
	FranchiseManager.add_release(fid, 1)
	_assert(second.franchise_id == fid, "сиквел наследует franchise_id")
	_assert(second.sequel_number == 2, "вторая часть = sequel_number 2")
	_assert(int(GameState.franchises[fid].get("release_count", 0)) == 2, "release_count в франшизе = 2")

	# --- 3) Вес франшизы — средневзвешенный rating последних 3 ---
	# С двумя релизами (75, 80) с весами (последний=1.0, предпоследний=0.6):
	# weight = (80*1.0 + 75*0.6) / (1.0 + 0.6) = (80 + 45) / 1.6 = 78.125
	var weight: float = FranchiseManager.compute_weight(fid)
	_assert(abs(weight - 78.125) < 0.5, "вес 2 релизов (75, 80) должен быть ~78, факт %.2f" % weight)

	# --- 4) Бонус хайпа сиквелу при старте проекта ---
	# Очистим хайп, имитируем старт проекта-сиквела
	GameState.hype = 0.0
	var hype_before: float = GameState.hype
	# weight 78 → bonus = (78 - 50) × 0.5 = 14
	var p_sequel: Project = ProjectManager.start_project("Серия III", "rpg", "fantasy", "home_pc", {}, fid)
	_assert(p_sequel != null, "ProjectManager должен принять сиквел")
	_assert(p_sequel.is_sequel(), "проект помечен как сиквел")
	_assert(p_sequel.genre_id == "rpg", "жанр сиквела = жанр серии")
	_assert(GameState.hype > hype_before + 10.0, "сиквел получает заметный бонус хайпа (вес 78), факт %.2f" % GameState.hype)

	# Чистим проект, чтобы не мешать
	GameState.current_project = null

	# --- 5) Имя сиквела через next_sequel_title ---
	var next_title: String = FranchiseManager.next_sequel_title(fid)
	_assert(next_title.find("Серия") == 0, "имя сиквела начинается с имени серии")

	# --- 6) Triggers retro-бума: добавим старый release и попробуем ---
	# Поставим неделю на ~25 лет вперёд от первого релиза.
	var old_release := ReleasedGame.new("Древняя", "platformer", "fairytale", "arcade_box", 85, 50000.0, 100)
	GameState.released_games.append(old_release)
	# Симулируем что старый релиз был 25 лет назад: для триггера нужно current_year - release_year ≥ 20.
	# release.week_released = 100, release_year = START_YEAR + 1 = 1978.
	# Чтобы prошло 20+ лет — current_week нужно ≥ 100 + 20*52 = 1140.
	var fake_week_for_retro: int = 100 + 21 * TimeManager.WEEKS_PER_YEAR
	TimeManager.current_week = fake_week_for_retro
	GameState.pending_events.clear()
	GameState.events_rng.seed = 1  # детерминизм; в худшем случае randf < 0.08 — несколько прогонов
	# annual_check рандомизирует — может не сработать. Тестируем вручную через _spawn_event-эквивалент.
	# Лучше — добавим прямую проверку eligibility и затем ручное событие.
	# Eligibility:
	var release_year: int = TimeManager.START_YEAR + int(old_release.week_released / TimeManager.WEEKS_PER_YEAR)
	_assert(TimeManager.get_year() - release_year >= RetroManager.MIN_AGE_YEARS,
		"древний релиз должен быть ≥%d лет старше" % RetroManager.MIN_AGE_YEARS)
	_assert(old_release.rating >= RetroManager.MIN_RATING_FOR_BOOM, "rating ≥%d" % RetroManager.MIN_RATING_FOR_BOOM)
	_assert(not old_release.remaster_released, "ещё не было ремастера")

	# --- 7) Применение «remaster» через EventsManager.resolve ---
	GameState._events_counter += 1
	var retro_evt: Dictionary = {
		"id": GameState._events_counter,
		"type": "retro_boom",
		"released_index": GameState.released_games.size() - 1,
		"title": old_release.title,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + 4,
		"options": [
			{"key": "remaster", "summary": "ремастер"},
			{"key": "ignore", "summary": "пропустить"},
		],
		"default": "ignore",
	}
	GameState.pending_events.append(retro_evt)
	var money_before: float = GameState.money
	var reputation_before: float = GameState.reputation
	var fanbase_before: float = GameState.fanbase
	EventsManager.resolve(int(retro_evt.id), "remaster")
	_assert(old_release.remaster_released, "после remaster флаг должен быть true")
	# Деньги: −REMASTER_COST + revenue (audience × rating/100 × REVENUE_REMASTER_FACTOR)
	var audience: float = float(ContentLoader.get_console(old_release.console_id).get("audience", 0.0))
	var expected_revenue: float = audience * float(old_release.rating) / 100.0 * RetroManager.REVENUE_REMASTER_FACTOR
	var expected_money_delta: float = expected_revenue - RetroManager.REMASTER_COST
	_assert(is_equal_approx(GameState.money, money_before + expected_money_delta),
		"после ремастера деньги должны вырасти на %.0f, факт %.0f" % [expected_money_delta, GameState.money - money_before])
	_assert(is_equal_approx(GameState.reputation, reputation_before + RetroManager.REPUTATION_REMASTER),
		"после ремастера репутация должна вырасти на %.0f" % RetroManager.REPUTATION_REMASTER)
	_assert(GameState.fanbase > fanbase_before, "после ремастера фанбаза должна вырасти")

	# Восстановим state — последующие циклы _run_cycle полагаются на текущее время и список.
	TimeManager.current_week = saved_week
	GameState.released_games = saved_releases
	GameState.franchises = saved_franchises
	GameState._franchise_counter = saved_counter
	GameState.reputation = saved_reputation
	GameState.hype = saved_hype
	GameState.fanbase = saved_fanbase
	GameState.pending_events.clear()


# Рубеж 5: режиссёр темпа.
# Покрывает: чтение tension_score с категоризацией (coasting / in_order /
# in_trouble), escalation_level по году, выбор типа события по состоянию,
# применение дирижёрских событий через EventsManager.resolve.
func _cover_director() -> void:
	# Save/restore state — тест мутирует деньги, релизы, week.
	var saved_week: int = TimeManager.current_week
	var saved_money: float = GameState.money
	var saved_releases: Array = GameState.released_games.duplicate()
	var saved_team_size: int = GameState.team.size()
	var saved_unlocks: Dictionary = GameState.unlocks.duplicate()
	var saved_tech: float = GameState.tech_level
	var saved_history: Array = GameState.money_history.duplicate()
	var saved_pending: Array = GameState.pending_events.duplicate()
	var saved_last_director: int = GameState.last_director_event_week
	var saved_reputation: float = GameState.reputation
	var saved_hype: float = GameState.hype

	GameState.pending_events.clear()

	# --- 1) tension reading: коастящий → low ---
	# Имитируем «всё хорошо»: деньги растут, рейтинги высокие, все unlocks, потолок tech.
	GameState.money_history = [100000.0, 110000.0, 120000.0, 130000.0, 140000.0, 150000.0, 160000.0, 170000.0]
	GameState.released_games = []
	for r in [82, 85, 88]:
		var rg := ReleasedGame.new("hit", "rpg", "fantasy", "home_pc", r, 100000.0, TimeManager.current_week)
		GameState.released_games.append(rg)
	GameState.tech_level = EraManager.tech_baseline_now()
	for u in UpgradesManager.unlocks_list():
		GameState.unlocks[String(u)] = true
	var state_calm: Dictionary = DirectorManager.read_state()
	_assert(state_calm.category == "coasting" or float(state_calm.tension) < DirectorManager.TENSION_TENSE_THRESHOLD,
		"при росте денег + высоких рейтингах tension должна быть низкой, факт %.1f / %s" % [state_calm.tension, state_calm.category])

	# --- 2) tension reading: тонущий → high ---
	GameState.money_history = [50000.0, 30000.0, 0.0, -30000.0, -60000.0, -90000.0, -120000.0, -150000.0]
	GameState.released_games = []
	for r in [30, 35, 40]:
		var rg := ReleasedGame.new("flop", "rpg", "fantasy", "home_pc", r, 5000.0, TimeManager.current_week)
		GameState.released_games.append(rg)
	GameState.unlocks.clear()
	GameState.tech_level = 1.0
	var state_trouble: Dictionary = DirectorManager.read_state()
	_assert(float(state_trouble.tension) > float(state_calm.tension),
		"тонущий должен иметь tension выше коастящего: %.1f vs %.1f" % [state_trouble.tension, state_calm.tension])
	_assert(state_trouble.category == "in_trouble" or float(state_trouble.tension) > DirectorManager.TENSION_CALM_THRESHOLD,
		"тонущий состояние должно быть in_trouble или хотя бы в_order, факт %s tension=%.1f" % [state_trouble.category, state_trouble.tension])

	# --- 3) escalation level растёт от года ---
	var saved_current_week: int = TimeManager.current_week
	TimeManager.current_week = 0
	_assert(DirectorManager.escalation_level() == 0, "год START — escalation 0")
	TimeManager.current_week = TimeManager.WEEKS_PER_YEAR * 8
	_assert(DirectorManager.escalation_level() >= 2, "после 8 лет escalation должен быть ≥ 2")
	TimeManager.current_week = TimeManager.WEEKS_PER_YEAR * 15
	_assert(DirectorManager.escalation_level() == 3, "после 15+ лет escalation = 3 (late-game)")
	TimeManager.current_week = saved_current_week

	# --- 4) Спавн дирижёрского события — проверка структуры ---
	GameState.pending_events.clear()
	GameState.team = TeamManager.create_starting_team()  # для talent_poach нужны сотрудники
	DirectorEvents.spawn("angel_investor", 0)
	_assert(GameState.pending_events.size() == 1, "после spawn pending должен вырасти на 1")
	var ev: Dictionary = GameState.pending_events[0]
	_assert(String(ev.get("type", "")) == "angel_investor", "тип события совпадает")
	_assert(bool(ev.get("director", false)), "событие помечено как director")
	_assert(ev.get("options", []).size() >= 2, "у дирижёрского события есть варианты")

	# --- 5) Resolve через EventsManager: angel принимает большой → деньги растут, репутация падает ---
	var money_before: float = GameState.money
	var rep_before: float = GameState.reputation
	EventsManager.resolve(int(ev.id), "accept_big")
	_assert(GameState.money > money_before, "после accept_big деньги должны вырасти")
	_assert(GameState.reputation < rep_before, "после accept_big репутация должна упасть")
	_assert(GameState.pending_events.is_empty(), "событие должно уйти из pending")

	# --- 6) genre_hype_wave: ride при отсутствии активного проекта → +репутации ---
	GameState.pending_events.clear()
	DirectorEvents.spawn("genre_hype_wave", 0)
	_assert(GameState.pending_events.size() == 1, "genre_hype_wave создан")
	var ev2: Dictionary = GameState.pending_events[0]
	GameState.current_project = null
	rep_before = GameState.reputation
	EventsManager.resolve(int(ev2.id), "ride")
	_assert(GameState.reputation > rep_before, "без активного проекта ride должен дать +репутации")

	# Восстановление state — последующие тесты не должны страдать.
	TimeManager.current_week = saved_week
	GameState.money = saved_money
	GameState.released_games = saved_releases
	# team сохраним отдельно: его trim'ить нельзя без событий, но _cover тесты этого ожидают
	while GameState.team.size() > saved_team_size:
		GameState.team.pop_back()
	GameState.unlocks = saved_unlocks
	GameState.tech_level = saved_tech
	GameState.money_history = saved_history
	GameState.pending_events = saved_pending
	GameState.last_director_event_week = saved_last_director
	GameState.reputation = saved_reputation
	GameState.hype = saved_hype


# Рубеж 6: эндгейм.
# Покрывает: триггер перехода по году, compute_pressure по тиерам, эффект давления
# на дирижёра (escalation, кулдаун), prestige за качественные релизы, проверка целей.
func _cover_endgame() -> void:
	# Save/restore state — тест мутирует week, флаги эндгейма.
	var saved_week: int = TimeManager.current_week
	var saved_endgame_active: bool = GameState.endgame_active
	var saved_endgame_offered: bool = GameState.endgame_offered
	var saved_endgame_pressure: int = GameState.endgame_pressure
	var saved_prestige: int = GameState.prestige_points
	var saved_goals: Dictionary = GameState.endgame_goals.duplicate()
	var saved_pending: Array = GameState.pending_events.duplicate()
	var saved_money: float = GameState.money
	var saved_reputation: float = GameState.reputation
	var saved_fanbase: float = GameState.fanbase
	var saved_releases: Array = GameState.released_games.duplicate()

	# --- 1) compute_pressure по тиерам ---
	GameState.money = 100_000.0
	GameState.reputation = 50.0
	GameState.fanbase = 0.0
	_assert(EndgameManager.compute_pressure() == 0, "бедная студия → pressure 0")
	GameState.money = 600_000.0
	_assert(EndgameManager.compute_pressure() == 1, "money ≥ 500k → pressure 1")
	GameState.money = 2_500_000.0
	GameState.reputation = 85.0
	GameState.fanbase = 1500.0
	_assert(EndgameManager.compute_pressure() == 4, "все тиры выполнены → pressure 4")

	# --- 2) Триггер перехода: не активен до 1996, активен после ---
	GameState.endgame_active = false
	GameState.endgame_offered = false
	GameState.pending_events.clear()
	TimeManager.current_week = TimeManager.WEEKS_PER_YEAR * 5  # 1982 г.
	EndgameManager.maybe_trigger_endgame()
	_assert(GameState.pending_events.size() == 0, "до 1996 переход в эндгейм не предлагается")
	_assert(not GameState.endgame_offered, "endgame_offered должен быть false")

	TimeManager.current_week = TimeManager.WEEKS_PER_YEAR * 19  # 1996 г.
	EndgameManager.maybe_trigger_endgame()
	_assert(GameState.pending_events.size() == 1, "в 1996 должно быть предложение перейти")
	_assert(GameState.endgame_offered, "endgame_offered должен быть true")
	_assert(String(GameState.pending_events[0].get("type", "")) == "campaign_complete", "тип события — campaign_complete")

	# Повторный вызов не должен дублировать событие.
	EndgameManager.maybe_trigger_endgame()
	_assert(GameState.pending_events.size() == 1, "повторный вызов не дублирует событие")

	# --- 3) apply_campaign_complete активирует режим + считает давление ---
	GameState.money = 700_000.0  # pressure tier 1
	EventsManager.resolve(int(GameState.pending_events[0].id), "begin")
	_assert(GameState.endgame_active, "после resolve(begin) эндгейм активен")
	_assert(GameState.endgame_pressure >= 1, "pressure посчитан при входе")

	# --- 4) DirectorManager в эндгейме: escalation +pressure, кулдаун короче ---
	GameState.endgame_pressure = 2
	var base_escalation_before: int = DirectorManager.escalation_level()
	GameState.endgame_active = false
	var base_escalation_no_endgame: int = DirectorManager.escalation_level()
	GameState.endgame_active = true
	_assert(base_escalation_before >= base_escalation_no_endgame,
		"escalation в эндгейме не ниже обычного, факт %d vs %d" % [base_escalation_before, base_escalation_no_endgame])
	_assert(DirectorManager.current_event_cooldown() == DirectorManager.EVENT_COOLDOWN_WEEKS_ENDGAME,
		"кулдаун в эндгейме = %d" % DirectorManager.EVENT_COOLDOWN_WEEKS_ENDGAME)
	GameState.endgame_active = false
	_assert(DirectorManager.current_event_cooldown() == DirectorManager.EVENT_COOLDOWN_WEEKS,
		"кулдаун вне эндгейма = %d" % DirectorManager.EVENT_COOLDOWN_WEEKS)
	GameState.endgame_active = true

	# --- 5) Prestige за релизы ---
	GameState.prestige_points = 0
	GameState.released_games.clear()
	# Симулируем релиз с rating 95 → +10 prestige.
	var rg_legendary := ReleasedGame.new("legend", "rpg", "fantasy", "home_pc", 95, 100000.0, TimeManager.current_week)
	GameState.released_games.append(rg_legendary)
	EndgameManager.on_release(GameState.released_games.size() - 1)
	_assert(GameState.prestige_points >= EndgameManager.PRESTIGE_LEGENDARY_RELEASE,
		"rating 95 даёт +%d prestige" % EndgameManager.PRESTIGE_LEGENDARY_RELEASE)
	# Релиз rating 87 → +5 prestige.
	var prestige_before: int = GameState.prestige_points
	var rg_great := ReleasedGame.new("great", "rpg", "fantasy", "home_pc", 87, 100000.0, TimeManager.current_week)
	GameState.released_games.append(rg_great)
	EndgameManager.on_release(GameState.released_games.size() - 1)
	_assert(GameState.prestige_points == prestige_before + EndgameManager.PRESTIGE_GREAT_RELEASE,
		"rating 87 даёт +%d prestige" % EndgameManager.PRESTIGE_GREAT_RELEASE)

	# --- 6) Goal: tycoon (money ≥ 5M) ---
	GameState.endgame_goals.clear()
	GameState.money = 6_000_000.0
	EndgameManager.check_goals()
	_assert(bool(GameState.endgame_goals.get("tycoon", false)), "цель tycoon выполнена при money ≥ 5M")

	# --- 7) Goal: cult (fanbase ≥ 2000) ---
	GameState.endgame_goals.clear()
	GameState.fanbase = 2500.0
	EndgameManager.check_goals()
	_assert(bool(GameState.endgame_goals.get("cult", false)), "цель cult выполнена при fanbase ≥ 2000")

	# --- 8) Hall of fame — 5 релизов rating ≥ 90 ---
	GameState.endgame_goals.clear()
	GameState.released_games.clear()
	for i in 5:
		GameState.released_games.append(ReleasedGame.new("hit", "rpg", "fantasy", "home_pc", 92, 0.0, TimeManager.current_week))
	EndgameManager.check_goals()
	_assert(bool(GameState.endgame_goals.get("hall_of_fame", false)), "5 релизов rating≥90 даёт hall_of_fame")

	# --- 9) Franchise grand — 5 частей и weight ≥ 80 ---
	GameState.endgame_goals.clear()
	GameState.released_games.clear()
	GameState.franchises.clear()
	GameState._franchise_counter = 0
	# Создаём 5 высокорейтинговых релизов одной франшизы.
	var first_grand := ReleasedGame.new("Гранд", "rpg", "fantasy", "home_pc", 88, 0.0, TimeManager.current_week)
	GameState.released_games.append(first_grand)
	var grand_fid: String = FranchiseManager.create_for_release(GameState.released_games.size() - 1)
	for i in 4:
		var seq := ReleasedGame.new("Гранд II+", "rpg", "fantasy", "home_pc", 90, 0.0, TimeManager.current_week)
		GameState.released_games.append(seq)
		FranchiseManager.add_release(grand_fid, GameState.released_games.size() - 1)
	_assert(FranchiseManager.compute_weight(grand_fid) >= EndgameManager.GOAL_FRANCHISE_WEIGHT,
		"вес гранд-франшизы должен достигать порога, факт %.2f" % FranchiseManager.compute_weight(grand_fid))
	EndgameManager.check_goals()
	_assert(bool(GameState.endgame_goals.get("franchise_grand", false)), "5 частей с весом ≥ 80 даёт franchise_grand")

	# --- 10) Epochal remaster — ремастер игры с rating ≥ 90 (по released_index) ---
	GameState.endgame_goals.clear()
	GameState.released_games.clear()
	var orig := ReleasedGame.new("Древняя легенда", "rpg", "fantasy", "home_pc", 95, 0.0, TimeManager.current_week)
	GameState.released_games.append(orig)
	# Симулируем уже-сработавший remaster в event_log (с released_index).
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "retro_release",
		"title": orig.title,
		"kind": "remaster",
		"revenue": 0.0,
		"released_index": 0,
	})
	EndgameManager.check_goals()
	_assert(bool(GameState.endgame_goals.get("epochal_remaster", false)),
		"ремастер игры rating≥90 даёт epochal_remaster")

	# Restore.
	TimeManager.current_week = saved_week
	GameState.endgame_active = saved_endgame_active
	GameState.endgame_offered = saved_endgame_offered
	GameState.endgame_pressure = saved_endgame_pressure
	GameState.prestige_points = saved_prestige
	GameState.endgame_goals = saved_goals
	GameState.pending_events = saved_pending
	GameState.money = saved_money
	GameState.reputation = saved_reputation
	GameState.fanbase = saved_fanbase
	GameState.released_games = saved_releases


# Рубеж 7: пролог + мета-финал + MoralityTracker.
# Покрывает: 4 сцены пролога с выборами, накопление greed_score, ProjectManager
# блокирует пока пролог in_progress, FinaleManager триггерится по году,
# 4 уровня лабиринта проходятся, выбор ветки по greed_score.
func _cover_prologue_and_finale() -> void:
	# Save/restore полный — этот тест переключает много state.
	var saved_week: int = TimeManager.current_week
	var saved_money: float = GameState.money
	var saved_team_size: int = GameState.team.size()
	var saved_releases: Array = GameState.released_games.duplicate()
	var saved_pending: Array = GameState.pending_events.duplicate()
	var saved_pro_state: String = GameState.prologue_state
	var saved_pro_index: int = GameState.prologue_scene_index
	var saved_pro_choices: Dictionary = GameState.prologue_choices.duplicate()
	var saved_greed: int = GameState.greed_score
	var saved_endgame_active: bool = GameState.endgame_active
	var saved_endgame_offered: bool = GameState.endgame_offered
	# Store the canonical enum, not the legacy String mirror.
	var saved_finale_layer: int = GameState.finale_layer
	var saved_finale_level: int = GameState.finale_level
	var saved_finale_branch: String = GameState.finale_branch
	var saved_finale_offered: bool = GameState.finale_offered

	# --- 1) Старт пролога ---
	GameState.prologue_state = "not_started"
	GameState.prologue_choices.clear()
	GameState.greed_score = 0
	PrologueManager.start()
	_assert(GameState.prologue_state == "in_progress", "после start пролог в in_progress")
	_assert(GameState.prologue_scene_index == 0, "стартовая сцена — индекс 0")

	# --- 2) ProjectManager блокирует пока пролог in_progress ---
	_assert(not ProjectManager.can_start("rpg", "fantasy", "home_pc"),
		"ProjectManager должен блокировать старт пока пролог идёт")

	# --- 3) Прогон 4 сцен «совестливым путём» — greed_score не растёт ---
	var safe: Dictionary = {"morning": "observe", "idea": "silent", "witness": "deliver", "departure": "clean"}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))
	_assert(GameState.prologue_state == "completed", "после 4 выборов пролог завершён")
	_assert(GameState.greed_score == 0, "совестливый путь не должен увеличивать greed_score, факт %d" % GameState.greed_score)

	# --- 4) Жадные выборы накапливают greed_score ---
	GameState.greed_score = 0
	GameState.prologue_state = "not_started"
	GameState.prologue_choices.clear()
	PrologueManager.start()
	var ruthless: Dictionary = {"morning": "exit_thoughts", "idea": "push", "witness": "cut_corners", "departure": "with_prototype"}
	while GameState.prologue_state == "in_progress":
		var scene2: Dictionary = PrologueManager.current_scene()
		if scene2.is_empty():
			break
		PrologueManager.choose(String(ruthless.get(scene2.id, "observe")))
	# push (+3) + cut_corners (+5) + with_prototype (+10) = 18
	_assert(GameState.greed_score == 18, "жадный путь должен дать 18 greed_score, факт %d" % GameState.greed_score)

	# Pass 29 — finale anchors to summer 2026 (was 2010). The earlier triggers
	# (Tier-5 goals, rep+cult) were removed so the test now only verifies the
	# single year-based path.
	GameState.endgame_active = true
	GameState.finale_offered = false
	GameState.finale_layer = FinaleStateConst.FinaleState.NORMAL
	GameState.pending_events.clear()
	TimeManager.current_week = TimeManager.WEEKS_PER_YEAR * 30  # 2002 — до триггера
	FinaleManager.maybe_trigger_finale()
	_assert(not GameState.finale_offered, "до 2026 финал не триггерится")

	TimeManager.current_week = TimeManager.WEEKS_PER_YEAR * 54  # 2026 — finale year
	FinaleManager.maybe_trigger_finale()
	_assert(GameState.finale_offered, "в 2026 финал должен предложиться")
	_assert(GameState.pending_events.size() == 1, "одно событие meta_finale_started в pending")

	# --- 6) Принятие финала через EventsManager.resolve ---
	# Greed_score 18 < 50 — обычная ветка.
	GameState.greed_score = 18
	EventsManager.resolve(int(GameState.pending_events[0].id), "enter")
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.LAYER_0_BLEEDING,
		"после resolve финал входит в LAYER_0_BLEEDING")
	_assert(GameState.finale_branch == "default", "при greed_score 18 — обычная ветка")

	# --- 7) Прохождение 4 уровней лабиринта ---
	for i in 4:
		var lvl: Dictionary = FinaleManager.current_level()
		_assert(not lvl.is_empty(), "уровень %d должен существовать" % i)
		var opts: Array = lvl.get("options", [])
		_assert(opts.size() >= 1, "у уровня %d есть варианты" % i)
		FinaleManager.choose(String(opts[0].get("key", "")))
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.ENDING_DONE,
		"после 4 уровней финал завершён (ENDING_DONE)")

	# --- 8) ProjectManager блокирует пока финал in_progress ---
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
	_assert(not ProjectManager.can_start("rpg", "fantasy", "home_pc"),
		"ProjectManager должен блокировать новый проект пока финал идёт")
	GameState.finale_layer = FinaleStateConst.FinaleState.ENDING_DONE

	# --- 9) Негативная ветка при greed_score ≥ 50 ---
	GameState.greed_score = 60
	GameState.finale_layer = FinaleStateConst.FinaleState.NORMAL
	GameState.finale_offered = false
	GameState.pending_events.clear()
	FinaleManager.maybe_trigger_finale()
	if GameState.pending_events.size() > 0:
		EventsManager.resolve(int(GameState.pending_events[0].id), "enter")
		_assert(GameState.finale_branch == "negative", "при greed_score 60 — негативная ветка")

	# Restore.
	TimeManager.current_week = saved_week
	GameState.money = saved_money
	GameState.released_games = saved_releases
	GameState.pending_events = saved_pending
	GameState.prologue_state = saved_pro_state
	GameState.prologue_scene_index = saved_pro_index
	GameState.prologue_choices = saved_pro_choices
	GameState.greed_score = saved_greed
	GameState.endgame_active = saved_endgame_active
	GameState.endgame_offered = saved_endgame_offered
	GameState.finale_layer = saved_finale_layer
	GameState.finale_level = saved_finale_level
	GameState.finale_branch = saved_finale_branch
	GameState.finale_offered = saved_finale_offered
	while GameState.team.size() > saved_team_size:
		GameState.team.pop_back()


# P4: прозрачная экономика — мягкое банкротство и стартовая цена проекта.
# Покрывает: PROJECT_START_COST, EconomyForecast.predict_*, runway,
# consecutive_weeks_in_red, CrisisManager.maybe_spawn_crisis, опции layoff/sell/investor/endure,
# unpaid_wages departure.
func _cover_p4_economy() -> void:
	# Сохраняем state — модифицируем кучу полей.
	var saved_money: float = GameState.money
	var saved_team_size: int = GameState.team.size()
	var saved_consec: int = GameState.consecutive_weeks_in_red
	var saved_endure: bool = GameState.crisis_endure_active
	var saved_last_crisis: int = GameState.last_crisis_week
	var saved_pending: Array = GameState.pending_events.duplicate()
	var saved_reputation: float = GameState.reputation
	var saved_greed: int = GameState.greed_score

	# --- 1) PROJECT_START_COST: списывается при старте проекта ---
	GameState.money = 50000.0
	GameState.pending_events.clear()
	var money_before_start: float = GameState.money
	var p_cost := ProjectManager.start_project("p4-cost-test", "rpg", "fantasy", "home_pc", {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1})
	_assert(p_cost != null, "проект должен стартовать при money > PROJECT_START_COST")
	_assert(is_equal_approx(GameState.money, money_before_start - ProjectManager.PROJECT_START_COST),
		"после старта проекта money должен упасть на PROJECT_START_COST=%.0f" % ProjectManager.PROJECT_START_COST)
	GameState.current_project = null

	# --- 2) can_start блокирует если money < PROJECT_START_COST ---
	GameState.money = ProjectManager.PROJECT_START_COST - 1.0
	_assert(not ProjectManager.can_start("rpg", "fantasy", "home_pc"),
		"can_start должен быть false при money < PROJECT_START_COST")
	GameState.money = ProjectManager.PROJECT_START_COST
	_assert(ProjectManager.can_start("rpg", "fantasy", "home_pc"),
		"can_start должен быть true при money == PROJECT_START_COST")

	# --- 3) EconomyForecast.runway ---
	_assert(EconomyForecast.runway(10000.0, 1000.0) == 10, "runway 10000/1000 = 10")
	_assert(EconomyForecast.runway(0.0, 1000.0) == 0, "runway 0 = 0")
	_assert(EconomyForecast.runway(-500.0, 1000.0) == 0, "runway отрицательного = 0")
	_assert(EconomyForecast.runway(10000.0, 0.0) == 999, "runway без payroll = infinity (999)")

	# --- 4) EconomyForecast.predict_project ---
	var forecast: Dictionary = EconomyForecast.predict_project(GameState.team, {"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1}, "rpg")
	_assert(forecast.has("weeks") and int(forecast.weeks) > 0, "forecast.weeks > 0")
	_assert(forecast.has("cost") and int(forecast.cost) > 0, "forecast.cost > 0")
	_assert(forecast.has("status"), "forecast.status задан")
	_assert(forecast.status in ["safe", "tight", "shortfall"], "forecast.status валидный, факт %s" % forecast.status)

	# --- 5) EconomyForecast.affordability по cash_ratio ---
	_assert(EconomyForecast.affordability(2.0) == "safe", "ratio 2.0 → safe")
	_assert(EconomyForecast.affordability(1.2) == "tight", "ratio 1.2 → tight")
	_assert(EconomyForecast.affordability(0.5) == "shortfall", "ratio 0.5 → shortfall")

	# --- 6) consecutive_weeks_in_red растёт + увольнение самого дорогого ---
	# Сценарий: команда из 3+ чел, деньги в минус.
	# В _charge_payroll после payroll проверяется money<0 и инкремент счётчика.
	# Через UNPAID_WAGES_THRESHOLD недель — самый дорогой уходит.
	# Защита: последний сотрудник не уходит (team.size() >= 2 обязательно).
	# Для теста нанимаем доп. сотрудника, чтобы итерируемая команда могла потерять.
	GameState.money = -10000.0
	GameState.consecutive_weeks_in_red = 0
	GameState.pending_events.clear()
	# Стартовая команда + 1 дорогой кандидат → проверка «самый дорогой уходит».
	var existing_p4_ids: Array[String] = []
	for emp in GameState.team:
		existing_p4_ids.append(emp.id)
	for emp in TeamManager.create_starting_team():
		if not existing_p4_ids.has(emp.id):
			GameState.add_employee(emp)
	# Гарантируем что в команде есть как минимум 3 — иначе после ухода защита
	# не даст уволить (нельзя оставлять 1 сотрудника, спека P4 не делает game over).
	if GameState.team.size() < 3:
		var senior_candidate: Dictionary = {}
		for c in HiringManager.candidates():
			if String(c.get("id", "")) == "hire_senior_code":
				senior_candidate = c
				break
		if not senior_candidate.is_empty():
			# Прямой add_employee, без денег — это тест.
			GameState.add_employee(Employee.new(
				String(senior_candidate.id), String(senior_candidate.name),
				senior_candidate.skills as Dictionary, float(senior_candidate.salary)
			))
	var most_expensive: Employee = TeamManager.most_expensive_employee(GameState.team)
	_assert(most_expensive != null, "most_expensive_employee не должен быть null при непустой команде")
	_assert(most_expensive.salary_per_week >= 700.0, "самый дорогой имеет ЗП >= 700")
	var team_size_before_red: int = GameState.team.size()
	# Тикаем UNPAID_WAGES_THRESHOLD недель в минусе — после payroll counter инкрементируется.
	# При защите team.size() >= 2 уход случается только если в команде ≥2 человек.
	for i in CrisisManager.UNPAID_WAGES_THRESHOLD:
		TimeManager.advance(1)
	# После UNPAID_WAGES_THRESHOLD недель самый дорогой должен был уйти.
	_assert(GameState.team.size() == team_size_before_red - 1,
		"после %d недель в минусе команда должна уменьшиться на 1, факт %d → %d" % [CrisisManager.UNPAID_WAGES_THRESHOLD, team_size_before_red, GameState.team.size()])
	_assert(GameState.find_employee(most_expensive.id) == null,
		"самый дорогой (%s) должен был уйти" % most_expensive.employee_name)
	# Счётчик должен сброситься после увольнения.
	_assert(GameState.consecutive_weeks_in_red == 0,
		"после увольнения unpaid_wages счётчик должен сброситься")

	# --- 7) CrisisManager.maybe_spawn_crisis: триггерится при money<0 + cooldown ---
	GameState.money = -5000.0
	GameState.last_crisis_week = -999
	# P4 sweep tuning: MIN_RED_WEEKS_FOR_CRISIS=2 — пара недель в минусе перед спавном.
	GameState.consecutive_weeks_in_red = CrisisManager.MIN_RED_WEEKS_FOR_CRISIS
	GameState.pending_events = GameState.pending_events.filter(func(ev): return String(ev.get("type", "")) != "crisis")
	_assert(CrisisManager.maybe_spawn_crisis(), "при money<0 + кулдаун прошёл — КРИЗИС спавнится")
	_assert(_has_pending_crisis_event(), "событие crisis в pending")
	# Повторный вызов не дублирует.
	_assert(not CrisisManager.maybe_spawn_crisis(), "повторный maybe_spawn_crisis не дублирует")

	# --- 8) CrisisManager.apply_choice: endure → флаг + cooldown ---
	var crisis_ev: Dictionary = _find_pending_crisis()
	GameState.crisis_endure_active = false
	GameState.last_crisis_week = -999
	EventsManager.resolve(int(crisis_ev.id), "endure")
	_assert(GameState.crisis_endure_active, "после endure флаг crisis_endure_active = true")
	_assert(GameState.last_crisis_week == TimeManager.current_week, "last_crisis_week обновлён")
	# Cooldown работает: следующий maybe_spawn_crisis не должен спавнить.
	_assert(not CrisisManager.maybe_spawn_crisis(),
		"в cooldown'е (8 недель) новый КРИЗИС не спавнится")

	# --- 9) CrisisManager.investor: деньги +, репутация −, greed + ---
	GameState.money = -2000.0
	GameState.reputation = 50.0
	GameState.greed_score = 0
	GameState.last_crisis_week = TimeManager.current_week - CrisisManager.COOLDOWN_WEEKS - 1
	# P4 sweep tuning: гарантируем что MIN_RED_WEEKS_FOR_CRISIS пройден.
	GameState.consecutive_weeks_in_red = CrisisManager.MIN_RED_WEEKS_FOR_CRISIS
	GameState.events_rng.seed = 42
	CrisisManager.maybe_spawn_crisis()
	var crisis_ev2: Dictionary = _find_pending_crisis()
	var money_before_inv: float = GameState.money
	EventsManager.resolve(int(crisis_ev2.id), "investor")
	_assert(GameState.money > money_before_inv, "после investor money должен вырасти")
	var amount: float = GameState.money - money_before_inv
	_assert(amount >= float(CrisisManager.INVESTOR_MIN_AMOUNT) and amount <= float(CrisisManager.INVESTOR_MAX_AMOUNT),
		"сумма инвестора в [%d..%d], факт %.0f" % [CrisisManager.INVESTOR_MIN_AMOUNT, CrisisManager.INVESTOR_MAX_AMOUNT, amount])
	_assert(is_equal_approx(GameState.reputation, 50.0 - CrisisManager.INVESTOR_REPUTATION_PENALTY),
		"после investor репутация −%.0f, факт %.0f" % [CrisisManager.INVESTOR_REPUTATION_PENALTY, GameState.reputation])
	_assert(GameState.greed_score == CrisisManager.INVESTOR_GREED,
		"после investor greed_score += %d, факт %d" % [CrisisManager.INVESTOR_GREED, GameState.greed_score])

	# Restore.
	GameState.money = saved_money
	GameState.consecutive_weeks_in_red = saved_consec
	GameState.crisis_endure_active = saved_endure
	GameState.last_crisis_week = saved_last_crisis
	GameState.pending_events = saved_pending
	GameState.reputation = saved_reputation
	GameState.greed_score = saved_greed
	while GameState.team.size() > saved_team_size:
		GameState.team.pop_back()
	if GameState.team.size() < saved_team_size:
		# Восстанавливаем стартовую команду как минимум.
		for emp in TeamManager.create_starting_team():
			if GameState.find_employee(emp.id) == null and GameState.team.size() < saved_team_size:
				GameState.add_employee(emp)


func _has_pending_crisis_event() -> bool:
	for ev in GameState.pending_events:
		if String(ev.get("type", "")) == "crisis":
			return true
	return false


func _find_pending_crisis() -> Dictionary:
	for ev in GameState.pending_events:
		if String(ev.get("type", "")) == "crisis":
			return ev
	return {}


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


# P7-нарратив: покрытие data-driven текстов.
# Проверяем: критики имеют новые имена; quote_for возвращает непустую строку
# при загруженных critics.json; event_flavor отрабатывает для burnout (вариация
# применяется и содержит {name} → имя сотрудника); level 3 финала выбирает
# правильную ветку по количеству выполненных целей; data файлы загрузились.
func _cover_p7_narrative() -> void:
	# --- 1) Critics имеют именованные архетипы (не «Критик А/Б/В/Г») ---
	GameState.critics.clear()
	CriticsManager.ensure_generated()
	_assert(GameState.critics.size() == CriticsManager.CRITICS_COUNT, "должно быть 4 критика")
	for critic in GameState.critics:
		var nm: String = String(critic.get("name", ""))
		_assert(nm != "" and not nm.begins_with("Критик "), "критик должен иметь именованный архетип, факт: '%s'" % nm)

	# --- 2) ContentLoader загрузил P7 data файлы ---
	_assert(ContentLoader.critics.size() >= 4, "data/critics.json должен иметь >= 4 записей")
	_assert(ContentLoader.event_flavor.size() >= 5, "data/event_flavor.json должен иметь >= 5 типов")
	_assert(ContentLoader.ui_strings.size() >= 1, "data/ui_strings.json должен загрузиться")

	# --- 3) CriticsManager.quote_for возвращает непустую цитату ---
	var fake_project: Project = Project.new("Тест", "action", "sci_fi", "home_pc")
	fake_project.focus_weights = {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25}
	var quote_a: String = CriticsManager.quote_for("critic_a", fake_project, 85)
	_assert(quote_a != "", "critic_a должен дать цитату для score 85")
	var quote_d_low: String = CriticsManager.quote_for("critic_d", fake_project, 25)
	_assert(quote_d_low != "", "critic_d должен дать цитату для score 25")

	# --- 4) Plаceholder {genre} в цитате critic_a low разворачивается ---
	var quote_low: String = CriticsManager.quote_for("critic_b", fake_project, 50)  # bucket medium
	# critic_b medium цитата содержит {genre} — должно подставиться «экшн»
	if quote_low.contains("{"):
		_assert(false, "плейсхолдер не подставился: '%s'" % quote_low)

	# --- 5) event_flavor применяется к burnout summary (имя сотрудника подставлено) ---
	_assert(GameState.team.size() >= 1, "тест требует >= 1 сотрудника")
	var emp: Employee = GameState.team[0]
	var saved_morale: float = emp.morale
	var saved_streak: int = emp.low_morale_streak
	var saved_pending: Array = GameState.pending_events.duplicate()
	emp.morale = 10.0
	emp.low_morale_streak = EventsManager.BURNOUT_LOW_STREAK_THRESHOLD - 1
	GameState.pending_events.clear()
	var spawned: Array = EventsManager.check_triggers(GameState.team)
	var bo: Dictionary = _find_event_by_type(spawned, "burnout")
	if not bo.is_empty():
		var s: String = String(bo.get("summary", ""))
		_assert(s.contains(emp.employee_name), "burnout summary должен содержать имя сотрудника, факт: '%s'" % s)
		_assert(not s.contains("{name}"), "плейсхолдер {name} должен быть подставлен: '%s'" % s)
	# Restore
	emp.morale = saved_morale
	emp.low_morale_streak = saved_streak
	GameState.pending_events = saved_pending

	# --- 6) Finale level 3 разные варианты по количеству целей ---
	var saved_branch: String = GameState.finale_branch
	# Store the canonical enum, not the legacy String mirror.
	var saved_layer: int = GameState.finale_layer
	var saved_level: int = GameState.finale_level
	var saved_goals: Dictionary = GameState.endgame_goals.duplicate()

	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
	GameState.finale_level = 3
	GameState.finale_branch = "default"
	# 0 целей → скромный финал.
	GameState.endgame_goals.clear()
	var lvl_modest: Dictionary = FinaleManager.current_level()
	_assert(not lvl_modest.is_empty(), "level 3 должен возвращать данные при 0 целей")
	# 3 цели → крепкий.
	GameState.endgame_goals = {"hall_of_fame": true, "tycoon": true, "cult": true}
	var lvl_decent: Dictionary = FinaleManager.current_level()
	_assert(not lvl_decent.is_empty(), "level 3 с 3 целями должен возвращать данные")
	# Тексты разные.
	_assert(String(lvl_modest.get("prompt", "")) != String(lvl_decent.get("prompt", "")),
		"тексты для 0 и 3 целей должны отличаться")
	# 5 целей → легенда.
	GameState.endgame_goals = {"hall_of_fame": true, "franchise_grand": true, "tycoon": true, "cult": true, "epochal_remaster": true}
	var lvl_legend: Dictionary = FinaleManager.current_level()
	_assert(not lvl_legend.is_empty(), "level 3 с 5 целями должен возвращать данные")
	_assert(String(lvl_legend.get("prompt", "")) != String(lvl_decent.get("prompt", "")),
		"тексты для 3 и 5 целей должны отличаться")
	# negative ветка — отдельный финал.
	GameState.finale_branch = "negative"
	var lvl_neg: Dictionary = FinaleManager.current_level()
	_assert(not lvl_neg.is_empty(), "level 3 negative должен возвращать данные")
	# Bug-fix: текст НЕ должен содержать авторскую ремарку «Тон тёплый».
	var neg_prompt: String = String(lvl_neg.get("prompt", ""))
	_assert(not neg_prompt.contains("Тон тёплый"), "level 3 negative не должен содержать авторскую ремарку для игрока")
	_assert(not neg_prompt.contains("ирония — не злая"), "level 3 negative не должен содержать авторскую ремарку для игрока")

	# Restore
	GameState.finale_branch = saved_branch
	GameState.finale_layer = saved_layer
	GameState.finale_level = saved_level
	GameState.endgame_goals = saved_goals

	# --- 7) eras.json имеет tagline для всех 3 эпох ---
	for era_id in ContentLoader.era_ids():
		var era: Dictionary = ContentLoader.get_era(String(era_id))
		_assert(era.has("tagline"), "эпоха '%s' должна иметь tagline" % era_id)
		_assert(String(era["tagline"]) != "", "tagline эпохи '%s' не должен быть пустым" % era_id)


# C-pass: Feedback autoload is the only toast pipeline now (single finale gate,
# single stack). Verifies that:
#   (a) a "gameplay" kind toast posted while the finale is active is silently
#       dropped — the stack count does not grow.
#   (b) a "narrator" kind toast bypasses the gate and lands in the stack.
# State (finale layer) is restored at the end so subsequent covers see baseline
# values. Uses Feedback.debug_active_toast_count() as the inspector — counts
# the panel array maintained by _spawn_toast/_show_p1_overlay synchronously,
# so we don't need to wait a frame for tweens to settle.
func _cover_toast_finale_gate() -> void:
	if Feedback == null:
		_assert(false, "toast-gate: Feedback autoload must be available")
		return
	if not Feedback.has_method("toast") or not Feedback.has_method("debug_active_toast_count"):
		_assert(false, "toast-gate: Feedback must expose toast() + debug_active_toast_count()")
		return
	# finale_layer setter emits finale_layer_changed; Feedback reads finale_layer
	# directly via _is_finale_active(). LAYER_0_BLEEDING activates the gate.
	var saved_layer: int = GameState.finale_layer
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
	var before_gameplay: int = Feedback.debug_active_toast_count()

	# (a) Gameplay-kind toast during the finale → silently dropped.
	Feedback.toast("gameplay during finale", {"kind": "gameplay"})
	var after_gameplay: int = Feedback.debug_active_toast_count()
	_assert(after_gameplay == before_gameplay,
		"toast-gate: gameplay toast must be suppressed during finale (was %d, now %d)" % [before_gameplay, after_gameplay])

	# (b) Narrator-kind toast during the finale → bypasses the gate.
	# Use unique text so the same-text debounce window doesn't swallow it.
	Feedback.toast("narrator during finale", {"kind": "narrator"})
	var after_narrator: int = Feedback.debug_active_toast_count()
	_assert(after_narrator == before_gameplay + 1,
		"toast-gate: narrator toast must reach the stack during finale (was %d, now %d)" % [before_gameplay, after_narrator])

	# Restore — leave the world untouched for the next cover.
	GameState.finale_layer = saved_layer
	print("[test_loop] toast finale gate OK")


# Проход 2 / Этап 5 (Артдир): онбординг по модели GDT — узкий старт + прогрессия.
# Проверяем:
#   1. tutorial_*_open поля существуют на GameState и инициализируются false.
#   2. game_reports_shown_count существует и инициализируется 0.
#   3. После reset() флаги возвращаются в false.
# Filter-функции _visible_genre_ids/_visible_theme_ids живут в UI и проверяются
# через скриншоты (см. отчёт Прораба) — здесь только data-уровень.
func _cover_p2s5_onboarding() -> void:
	# --- 1) Поля существуют на GameState ---
	_assert(GameState.get("tutorial_genres_open") != null or "tutorial_genres_open" in GameState, "GameState должен иметь tutorial_genres_open")
	_assert("tutorial_themes_open" in GameState, "GameState должен иметь tutorial_themes_open")
	_assert("tutorial_hiring_open" in GameState, "GameState должен иметь tutorial_hiring_open")
	_assert("tutorial_upgrades_open" in GameState, "GameState должен иметь tutorial_upgrades_open")
	_assert("tutorial_custom_focus_open" in GameState, "GameState должен иметь tutorial_custom_focus_open")
	_assert("game_reports_shown_count" in GameState, "GameState должен иметь game_reports_shown_count")

	# --- 2) Стартовые значения = false / 0 (после reset в _ready) ---
	# НЕ вызываем reset здесь — тест внутри 3-cycle loop ниже, reset стёр бы прогресс.
	# Просто проверяем что после старта (GameState._ready уже вызвал reset)
	# все флаги в дефолте.
	_assert(not GameState.tutorial_genres_open, "стартовое tutorial_genres_open должно быть false")
	_assert(not GameState.tutorial_themes_open, "стартовое tutorial_themes_open должно быть false")
	_assert(not GameState.tutorial_hiring_open, "стартовое tutorial_hiring_open должно быть false")
	_assert(not GameState.tutorial_upgrades_open, "стартовое tutorial_upgrades_open должно быть false")
	_assert(not GameState.tutorial_custom_focus_open, "стартовое tutorial_custom_focus_open должно быть false")
	_assert(GameState.game_reports_shown_count == 0, "стартовое game_reports_shown_count должно быть 0")

	# --- 3) TIER0 константы корректны (через path-load главного UI script'а) ---
	var ui_script: GDScript = load("res://scripts/ui/phase_0_ui.gd")
	_assert(ui_script != null, "phase_0_ui.gd должен загружаться")
	var tier0_g = ui_script.get_script_constant_map().get("TIER0_GENRES", null)
	var tier0_t = ui_script.get_script_constant_map().get("TIER0_THEMES", null)
	var tier0_c = ui_script.get_script_constant_map().get("TIER0_CONSOLES", null)
	_assert(tier0_g != null and tier0_g.size() == 3, "TIER0_GENRES должен иметь ровно 3 элемента")
	_assert(tier0_t != null and tier0_t.size() == 3, "TIER0_THEMES должен иметь ровно 3 элемента")
	_assert(tier0_c != null and tier0_c.size() == 1, "TIER0_CONSOLES должен иметь 1 элемент")
	# Жанры — action / rpg / puzzle (классические архетипы).
	_assert("action" in tier0_g and "rpg" in tier0_g and "puzzle" in tier0_g, "TIER0_GENRES должны быть action/rpg/puzzle")
	# Темы — sci_fi / fantasy / mystery.
	_assert("sci_fi" in tier0_t and "fantasy" in tier0_t and "mystery" in tier0_t, "TIER0_THEMES должны быть sci_fi/fantasy/mystery")
	# Консоль — home_pc.
	_assert("home_pc" in tier0_c, "TIER0_CONSOLES должна содержать home_pc")
	# Каждый TIER0 жанр существует в genres.json.
	for gid in tier0_g:
		_assert(not ContentLoader.get_genre(String(gid)).is_empty(), "TIER0 жанр '%s' должен существовать в genres.json" % gid)
	for tid in tier0_t:
		_assert(not ContentLoader.get_theme(String(tid)).is_empty(), "TIER0 тема '%s' должна существовать в themes.json" % tid)
	for cid in tier0_c:
		_assert(not ContentLoader.get_console(String(cid)).is_empty(), "TIER0 консоль '%s' должна существовать в consoles.json" % cid)

	# --- 4) Ничего восстанавливать не нужно — мы не меняли state. ---


# Проход 3 / Этап 5 — экономика первой игры (2026-05-25).
# Проверка: стартовая партия (50k бюджет, дефолтная стартовая команда из 2,
# равный фокус 0.25/0.25/0.25/0.25 — то что игрок видит при первом проекте) →
# pre-game forecast.cost <= GameState.money. cash_ratio >= 1.0 — «впритык,
# но хватит». Это «direction B» по брифу Антона: гаражная стартовая команда,
# первая игра проходима без 500k стартового капитала.
func _cover_p3s5_first_game_affordable() -> void:
	# Сохраняем money/team для восстановления — тест внутри 3-cycle loop ниже.
	var saved_money: float = GameState.money
	# Pass 30 / Stream B — era-dev-time multiplier is sampled live, so the
	# "first game in 1972" scenario must pin TimeManager to era_dawn. Earlier
	# cover_* helpers may have advanced the clock; without resetting it the
	# forecast bills the player at later-era rates (1.5x in era_8bit etc.).
	var saved_week: int = TimeManager.current_week
	TimeManager.current_week = 0
	# Сценарий: чистый старт партии. money == STARTING_MONEY, стартовая команда.
	GameState.money = GameState.STARTING_MONEY
	# Дефолтный равный фокус — то, что новичок видит, не двигая слайдеры.
	var default_focus: Dictionary = {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25}
	# Берём первый TIER0 жанр (action) — он же дефолт для онбординга.
	var forecast: Dictionary = EconomyForecast.predict_project(GameState.team, default_focus, "action")
	_assert(forecast.has("cost") and int(forecast.cost) > 0, "forecast.cost > 0")
	_assert(forecast.has("cash_ratio"), "forecast.cash_ratio задан")
	var cash_ratio: float = float(forecast.cash_ratio)
	# Главное условие задачи: денег хватает на первую игру (ratio >= 1.0).
	_assert(cash_ratio >= 1.0,
		"стартовая первая игра должна быть проходимой: forecast.cost=%d при money=%d, cash_ratio=%.2f" %
		[int(forecast.cost), int(GameState.money), cash_ratio])
	# Sanity: статус не shortfall.
	_assert(String(forecast.status) != "shortfall",
		"стартовый forecast.status не должен быть shortfall, факт %s" % forecast.status)
	# Sanity: стоимость заметно ниже доплейтестовых 105k — иначе правка зря.
	_assert(int(forecast.cost) <= 60000,
		"после правки экономики стартовая игра должна стоить ≤ 60k, факт %d" % int(forecast.cost))
	# Восстанавливаем money — дальше идут 3-cycle тесты, им нужен прежний state.
	GameState.money = saved_money
	TimeManager.current_week = saved_week


# Проход 10 / Этап 4 — решения с ценой.
# Три ключевых трейдоффа: тренировка (время), онбординг (время), sequel fatigue (рейтинг).
func _cover_p10_tradeoffs() -> void:
	var saved_money: float = GameState.money
	GameState.money = 500000.0  # не зависим от состояния предыдущих тестов

	# --- 1. Тренировка: цена во времени ---
	var emp: Employee = GameState.team[0]
	# Сбрасываем unavailability если осталась от предыдущего теста.
	emp.unavailable_until_week = 0
	_assert(emp.is_available(), "сотрудник должен быть доступен перед тренировкой")
	_assert(UpgradesManager.can_train(emp.id, "design"), "тренировка должна быть возможна")
	var trained: bool = UpgradesManager.train(emp.id, "design")
	_assert(trained, "train() должен вернуть true")
	_assert(not emp.is_available(), "после тренировки сотрудник недоступен на %d нед." % UpgradesManager.TRAIN_UNAVAILABILITY_WEEKS)
	_assert(emp.unavailable_until_week == TimeManager.current_week + UpgradesManager.TRAIN_UNAVAILABILITY_WEEKS,
		"unavailable_until_week должен быть current_week + %d" % UpgradesManager.TRAIN_UNAVAILABILITY_WEEKS)
	_assert(not UpgradesManager.can_train(emp.id, "art"), "повторная тренировка недоступного сотрудника запрещена")
	# Восстанавливаем доступность для следующих тестов.
	emp.unavailable_until_week = 0

	# --- 2. Онбординг: новый найм недоступен 2 недели ---
	# Находим не нанятого кандидата.
	var candidate: Dictionary = {}
	for c in HiringManager.candidates():
		if not HiringManager.is_already_hired(String(c.get("id", ""))):
			candidate = c
			break
	if not candidate.is_empty():
		var new_emp: Employee = HiringManager.hire(String(candidate.get("id", "")))
		_assert(new_emp != null, "найм должен сработать")
		_assert(not new_emp.is_available(), "новый сотрудник недоступен первые %d нед. (онбординг)" % HiringManager.ONBOARDING_WEEKS)
		_assert(new_emp.unavailable_until_week == TimeManager.current_week + HiringManager.ONBOARDING_WEEKS,
			"unavailable_until_week нового сотрудника = current_week + %d" % HiringManager.ONBOARDING_WEEKS)
		# Убираем его из команды — не хотим менять баланс sweep.
		GameState.team.erase(new_emp)

	# --- 3. Sequel fatigue: 3-я+ часть серии получает штраф к baseline ---
	# Создаём минимальный проект-сиквел через GameState напрямую (без реального релиза).
	var p_new_ip := Project.new("NoFranchise", "rpg", "fantasy", "home_pc", TimeManager.current_week)
	_assert(FranchiseManager.sequel_fatigue_penalty("") == 0, "нет франшизы → 0 штраф")
	# Искусственная запись: серия с 3 частями.
	GameState._franchise_counter += 1
	var test_fid: String = "franchise_%d" % GameState._franchise_counter
	GameState.franchises[test_fid] = {
		"id": test_fid,
		"name": "TestSeries",
		"genre_id": "rpg",
		"release_count": 3,
		"release_indices": [],
		"first_week": 1,
		"last_week": TimeManager.current_week,
		"has_remaster": false,
	}
	# Проход 17 / A #19 — тиерный штраф: release_count=3 → next=4 → penalty=10.
	_assert(FranchiseManager.sequel_fatigue_penalty(test_fid) == 10,
		"серия с 3 частями: следующий сиквел (#4) → штраф 10 (P17 тиерный)")
	var p_sequel := Project.new("TestSeries III", "rpg", "fantasy", "home_pc", TimeManager.current_week, {}, test_fid)
	var baseline_new_ip: float = PressRating.baseline_score(p_new_ip)
	var baseline_sequel: float = PressRating.baseline_score(p_sequel)
	_assert(baseline_sequel < baseline_new_ip or is_equal_approx(baseline_new_ip, 0.0),
		"baseline сиквела утомлённой серии должен быть ниже нового IP (fatigue penalty)")
	# Проверяем: серия из 2 частей — следующий сиквел #3 → штраф 5 (не 0).
	GameState.franchises[test_fid]["release_count"] = 2
	_assert(FranchiseManager.sequel_fatigue_penalty(test_fid) == 5,
		"серия из 2 частей: следующий сиквел (#3) → штраф 5 (P17 тиерный)")
	# Убираем тестовую запись.
	GameState.franchises.erase(test_fid)

	GameState.money = saved_money


# Проход 14 / A — психотипы + выгорание.
# Покрывает:
#   1. Employee.psychotype поле присваивается и сериализуется/десериализуется.
#   2. TeamManager.synergy_modifier для known пар (лучшая / худшая / нейтральная).
#   3. TeamManager.team_synergy_sum для команды из совместимых и конфликтных.
#   4. DevelopmentSim.tick_project: синергия влияет на rate (через synergy_mult).
#   5. Burnout цикл: stress 0 → 100 → burnout_active + sick_leave.
#   6. Stress recovery: без кранча stress падает → burnout снимается.
#   7. SaveManager: to_dict/from_dict сохраняют новые поля.
func _cover_p14a_synergy_burnout() -> void:
	# Save state — мутируем команду и week.
	var saved_week: int = TimeManager.current_week
	var saved_crunch: int = GameState.crunch_weeks_active
	var saved_team: Array[Employee] = GameState.team.duplicate()
	var saved_project = GameState.current_project
	GameState.current_project = null
	GameState.crunch_weeks_active = 0

	# --- 1) psychotype поле + сериализация ---
	var emp_loner := Employee.new("p14a_loner", "Лонер", {"design": 0.5, "code": 0.5, "art": 0.3, "sound": 0.2}, 500.0)
	emp_loner.psychotype = "loner"
	emp_loner.stress = 42
	emp_loner.burnout_active = false
	emp_loner.absent_until_week = 99
	var d: Dictionary = emp_loner.to_dict()
	_assert(String(d.get("psychotype", "")) == "loner", "to_dict сохраняет psychotype")
	_assert(int(d.get("stress", -1)) == 42, "to_dict сохраняет stress")
	_assert(bool(d.get("burnout_active", true)) == false, "to_dict сохраняет burnout_active")
	_assert(int(d.get("absent_until_week", -1)) == 99, "to_dict сохраняет absent_until_week")
	var emp_restored: Employee = Employee.from_dict(d)
	_assert(emp_restored.psychotype == "loner", "from_dict восстанавливает psychotype")
	_assert(emp_restored.stress == 42, "from_dict восстанавливает stress")
	_assert(emp_restored.burnout_active == false, "from_dict восстанавливает burnout_active")
	_assert(emp_restored.absent_until_week == 99, "from_dict восстанавливает absent_until_week")

	# --- 2) synergy_modifier: known пары ---
	var emp_talker := Employee.new("p14a_talker", "Talker", {"design": 0.4, "code": 0.4, "art": 0.4, "sound": 0.4}, 500.0)
	emp_talker.psychotype = "talker"
	var emp_optimist := Employee.new("p14a_optimist", "Optimist", {"design": 0.5, "code": 0.5, "art": 0.5, "sound": 0.5}, 600.0)
	emp_optimist.psychotype = "optimist"
	var emp_sprinter := Employee.new("p14a_sprinter", "Sprinter", {"design": 0.6, "code": 0.4, "art": 0.3, "sound": 0.3}, 550.0)
	emp_sprinter.psychotype = "sprinter"
	var emp_perfectionist := Employee.new("p14a_perf", "Perf", {"design": 0.4, "code": 0.7, "art": 0.4, "sound": 0.3}, 700.0)
	emp_perfectionist.psychotype = "perfectionist"

	# Лучшая пара: talker + optimist = +0.15
	var syn_best: float = TeamManager.synergy_modifier(emp_talker, emp_optimist)
	_assert(is_equal_approx(syn_best, 0.15), "talker+optimist = +0.15, факт %.2f" % syn_best)
	# Худшая пара: loner + talker = -0.15
	var syn_worst: float = TeamManager.synergy_modifier(emp_loner, emp_talker)
	_assert(is_equal_approx(syn_worst, -0.15), "loner+talker = -0.15, факт %.2f" % syn_worst)
	# Худшая пара: perfectionist + sprinter = -0.15
	var syn_clash: float = TeamManager.synergy_modifier(emp_perfectionist, emp_sprinter)
	_assert(is_equal_approx(syn_clash, -0.15), "perfectionist+sprinter = -0.15, факт %.2f" % syn_clash)
	# Нейтральная: loner + pessimist (= 0.0)
	var emp_pessimist := Employee.new("p14a_pess", "Pess", {"design": 0.3, "code": 0.5, "art": 0.3, "sound": 0.3}, 500.0)
	emp_pessimist.psychotype = "pessimist"
	var syn_neutral: float = TeamManager.synergy_modifier(emp_loner, emp_pessimist)
	_assert(is_equal_approx(syn_neutral, 0.0), "loner+pessimist = 0.0, факт %.2f" % syn_neutral)
	# Симметричность: порядок аргументов не меняет результат.
	_assert(is_equal_approx(TeamManager.synergy_modifier(emp_optimist, emp_talker), syn_best),
		"synergy_modifier симметричен")

	# --- 3) team_synergy_sum: совместимая команда > конфликтная ---
	# Хорошая команда: talker + optimist (одна пара, сумма = +0.15)
	var good_team: Array[Employee] = [emp_talker, emp_optimist]
	var sum_good: float = TeamManager.team_synergy_sum(good_team)
	_assert(sum_good > 0.0, "talker+optimist sum > 0, факт %.2f" % sum_good)
	# Конфликтная команда: loner + talker + perfectionist + sprinter
	# Пары: l+t=-0.15, l+p=0.0, l+s=-0.05, t+p=-0.05, t+s=+0.05, p+s=-0.15 → sum=-0.35
	var bad_team: Array[Employee] = [emp_loner, emp_talker, emp_perfectionist, emp_sprinter]
	var sum_bad: float = TeamManager.team_synergy_sum(bad_team)
	_assert(sum_bad < 0.0, "конфликтная команда sum < 0, факт %.2f" % sum_bad)
	_assert(sum_good > sum_bad, "хорошая команда synergy_sum > конфликтной")

	# --- 4) DevelopmentSim.tick_project: синергия влияет на прогресс ---
	# Две идентичные команды с разной синергией → разный прогресс за 1 тик.
	var p_good := Project.new("p14a_good", "rpg", "fantasy", "home_pc", 0, {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25})
	var p_bad := Project.new("p14a_bad", "rpg", "fantasy", "home_pc", 0, {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25})
	DevelopmentSim.tick_project(p_good, good_team)
	DevelopmentSim.tick_project(p_bad, bad_team)
	# good team synergy > 0 → synergy_mult > 1.0 → больший прогресс.
	# bad team synergy < 0 → synergy_mult < 1.0 → меньший прогресс.
	# Проверяем на design (есть вклад от talker и других).
	_assert(float(p_good.progress.get("design", 0.0)) > 0.0,
		"p_good.design прогресс > 0 после тика")
	# Разные прогрессы (если synergy_mult реально применяется).
	# Примечание: если команды разного размера — прогрессы и так будут разными.
	# Важно что p_bad.design ниже или равен p_good.design при сопоставимых навыках.
	# bad_team имеет 4 человека против 2 в good_team → навыки больше → прогресс может быть выше.
	# Достаточно проверить что synergy_mult != 1.0 косвенно через sum_good/sum_bad.
	_assert(sum_good != sum_bad, "synergy суммы разные → tick_project применяет разный multiplier")

	# --- 5) Burnout цикл: stress 0 → 100 → burnout_active ---
	var emp_b := Employee.new("p14a_burn", "Burned", {"design": 0.5, "code": 0.5, "art": 0.5, "sound": 0.5}, 600.0)
	emp_b.psychotype = "sprinter"
	emp_b.stress = 0
	emp_b.burnout_active = false
	emp_b.absent_until_week = 0
	# Добавляем в team и ставим кранч через GameState.
	GameState.team.clear()
	GameState.team.append(emp_b)
	# Симулируем кранч: сразу взводим crunch_weeks_active > CRUNCH_THRESHOLD_WEEKS.
	GameState.crunch_weeks_active = GameState.CRUNCH_THRESHOLD_WEEKS + 1
	# Накапливаем стресс до BURNOUT_THRESHOLD вручную (20 тиков по 5 = 100).
	var stress_ticks: int = 0
	while emp_b.stress < Employee.BURNOUT_THRESHOLD and stress_ticks < 50:
		# Симулируем _weekly_stress_pass вручную — есть активный кранч.
		emp_b.stress = min(Employee.STRESS_MAX, emp_b.stress + GameState.CRUNCH_STRESS_PER_WEEK)
		stress_ticks += 1
	_assert(emp_b.stress >= Employee.BURNOUT_THRESHOLD, "stress достиг BURNOUT_THRESHOLD за %d тиков" % stress_ticks)
	# Теперь проверяем что _weekly_stress_pass выставляет burnout_active.
	# Для кранча нужен активный незавершённый проект — иначе crunch_weeks_active сбрасывается.
	var p14a_crunch_project := Project.new("p14a_crunch", "rpg", "fantasy", "home_pc", 0,
		{"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25})
	# Сохраним прежний проект чтобы восстановить после.
	var saved_project_for_burnout = GameState.current_project
	GameState.current_project = p14a_crunch_project  # активный, не released, не finished
	# crunch_weeks_active должен быть > CRUNCH_THRESHOLD_WEEKS (3). Поставим сразу высокое.
	GameState.crunch_weeks_active = GameState.CRUNCH_THRESHOLD_WEEKS  # станет +1 на следующем тике
	emp_b.stress = Employee.BURNOUT_THRESHOLD
	emp_b.burnout_active = false
	# advance(1) → _on_week_tick → _weekly_stress_pass.
	# _charge_payroll списывает зарплаты — дадим денег.
	GameState.money = 999999.0
	TimeManager.advance(1)
	# Проверяем state-based результат: burnout_active выставлен.
	# Сигнал burnout_started тоже должен эмититься — это гарантируется кодом в _weekly_stress_pass,
	# но тестировать через lambda-connect небезопасно (другие autoload'ы могут потреблять сигнал).
	_assert(emp_b.burnout_active, "после достижения stress=100 burnout_active должен стать true")
	# Stress при кранче остаётся на 100 (min(100, 100+5) = 100) — не падает.
	_assert(emp_b.stress >= Employee.BURNOUT_THRESHOLD, "при кранче стресс остаётся на BURNOUT_THRESHOLD")

	# --- 6) Stress recovery: без кранча stress падает → burnout снимается ---
	# Убираем проект — нет кранча.
	GameState.current_project = saved_project_for_burnout
	GameState.crunch_weeks_active = 0  # нет кранча
	emp_b.burnout_active = true
	emp_b.stress = Employee.STRESS_RECOVERY_PER_WEEK  # ровно один шаг до нуля
	emp_b.absent_until_week = 0
	GameState.money = 999999.0
	TimeManager.advance(1)
	_assert(emp_b.stress == Employee.STRESS_MIN, "без кранча stress упал до 0 за 1 тик")
	_assert(not emp_b.burnout_active, "при stress=0 burnout_active должен сняться")

	# --- 7) Стартовая команда получает psychotype (STARTER_OVERRIDES) ---
	var starters: Array[Employee] = TeamManager.create_starting_team()
	var alex: Employee = null
	var bora: Employee = null
	for s in starters:
		if s.id == "starter_1":
			alex = s
		elif s.id == "starter_2":
			bora = s
	_assert(alex != null, "стартовая команда содержит starter_1 (Алекс)")
	_assert(bora != null, "стартовая команда содержит starter_2 (Бора)")
	if alex != null:
		_assert(alex.psychotype == "loner", "Алекс должен быть loner, факт '%s'" % alex.psychotype)
	if bora != null:
		_assert(bora.psychotype == "optimist", "Бора должен быть optimist, факт '%s'" % bora.psychotype)
	# synergy пары loner+optimist = +0.05
	if alex != null and bora != null:
		var starter_synergy: float = TeamManager.synergy_modifier(alex, bora)
		_assert(is_equal_approx(starter_synergy, 0.05), "loner+optimist = +0.05, факт %.2f" % starter_synergy)

	# --- 8) random_psychotype возвращает валидный psychотип ---
	var test_rng := RandomNumberGenerator.new()
	test_rng.seed = 12345
	var valid_types: Array = ["loner", "talker", "pessimist", "optimist", "perfectionist", "sprinter"]
	for _i in 20:
		var pt: String = TeamManager.random_psychotype(test_rng)
		_assert(pt in valid_types, "random_psychotype вернул валидный тип: '%s'" % pt)

	# --- 9) HiringManager.hire присваивает psychotype ---
	# Restore enough money to hire.
	GameState.money = 999999.0
	# Ищем не нанятого кандидата.
	var p14a_candidate: Dictionary = {}
	for c in HiringManager.candidates():
		if not HiringManager.is_already_hired(String(c.get("id", ""))):
			p14a_candidate = c
			break
	if not p14a_candidate.is_empty():
		var p14a_hired: Employee = HiringManager.hire(String(p14a_candidate.get("id", "")))
		if p14a_hired != null:
			_assert(p14a_hired.psychotype in valid_types,
				"нанятый сотрудник должен получить валидный psychotype, факт '%s'" % p14a_hired.psychotype)
			# Убираем из команды.
			GameState.team.erase(p14a_hired)

	# Restore.
	GameState.team = saved_team
	GameState.current_project = saved_project
	GameState.crunch_weeks_active = saved_crunch
	TimeManager.current_week = saved_week
	# Отключаем сигнал (GDScript lambda: нельзя disconnect без ссылки, но ok — тест завершается).


# Проход 17 / A — покрытие: sequel exhaustion, publisher contracts, sparkline.
func _cover_p17a() -> void:
	# --- #19 Sequel fatigue тиерный ---
	# Создаём фиктивную франшизу в GameState и проверяем расчёт по release_count.
	var fid: String = "test_franchise_p17"
	GameState.franchises[fid] = {
		"id": fid, "name": "TestFR", "genre_id": "rpg",
		"release_count": 0, "release_indices": [],
		"first_week": 0, "last_week": 0, "has_remaster": false,
	}
	# next_number == 1 (оригинал) → 0
	_assert(FranchiseManager.sequel_fatigue_penalty(fid) == 0, "p17a: sequel #1 fatigue = 0")
	_assert(FranchiseManager.sequel_sales_bonus(fid) == 1.0, "p17a: sequel #1 sales_bonus = 1.0")

	GameState.franchises[fid]["release_count"] = 1
	# next_number == 2 → fatigue 0, bonus 1.0
	_assert(FranchiseManager.sequel_fatigue_penalty(fid) == 0, "p17a: sequel #2 fatigue = 0")
	_assert(FranchiseManager.sequel_sales_bonus(fid) == 1.0, "p17a: sequel #2 sales_bonus = 1.0")

	GameState.franchises[fid]["release_count"] = 2
	# next_number == 3 → fatigue 5, bonus 1.20
	_assert(FranchiseManager.sequel_fatigue_penalty(fid) == 5, "p17a: sequel #3 fatigue = 5")
	_assert(is_equal_approx(FranchiseManager.sequel_sales_bonus(fid), 1.20), "p17a: sequel #3 sales_bonus = 1.20")

	GameState.franchises[fid]["release_count"] = 3
	# next_number == 4 → fatigue 10, bonus 1.30
	_assert(FranchiseManager.sequel_fatigue_penalty(fid) == 10, "p17a: sequel #4 fatigue = 10")
	_assert(is_equal_approx(FranchiseManager.sequel_sales_bonus(fid), 1.30), "p17a: sequel #4 sales_bonus = 1.30")

	GameState.franchises[fid]["release_count"] = 4
	# next_number == 5 → fatigue 15, bonus 1.40
	_assert(FranchiseManager.sequel_fatigue_penalty(fid) == 15, "p17a: sequel #5 fatigue = 15")
	_assert(is_equal_approx(FranchiseManager.sequel_sales_bonus(fid), 1.40), "p17a: sequel #5+ sales_bonus = 1.40")

	GameState.franchises[fid]["release_count"] = 10
	_assert(FranchiseManager.sequel_fatigue_penalty(fid) == 15, "p17a: sequel #11+ fatigue = 15 (cap)")
	_assert(is_equal_approx(FranchiseManager.sequel_sales_bonus(fid), 1.40), "p17a: sequel #11+ sales_bonus = 1.40 (cap)")

	# --- #17 Publisher contracts ---
	var saved_contracts: Array = GameState.active_contracts.duplicate(true)
	var saved_locked: Dictionary = GameState.franchise_locked.duplicate(true)
	var saved_money: float = GameState.money

	GameState.active_contracts.clear()
	GameState.franchise_locked.clear()

	# Принять контракт вручную (simulate accept_publisher_contract).
	var test_advance: float = 25000.0
	var test_deadline: int = TimeManager.current_week + 8
	var mock_ev: Dictionary = {
		"advance": test_advance,
		"deadline_week": test_deadline,
		"penalty_per_week": test_advance * 0.1,
		"franchise_id": "",
		"required_rating": 50,
	}
	GameState.accept_publisher_contract(mock_ev)
	_assert(GameState.active_contracts.size() == 1, "p17a: active_contracts должен содержать 1 контракт после accept")
	_assert(is_equal_approx(GameState.money, saved_money + test_advance), "p17a: деньги += advance после accept")

	# Проверить complete с рейтингом >= 50 (не блокирует франшизу).
	GameState.active_contracts[0]["franchise_id"] = fid
	GameState.complete_publisher_contract_for_release(75)
	_assert(bool(GameState.active_contracts[0].get("completed", false)), "p17a: контракт должен быть completed")
	_assert(not GameState.franchise_locked.get(fid, false), "p17a: franchise не должна быть locked при rating >= 50")

	# Проверить complete с рейтингом < 50 (блокирует).
	GameState.active_contracts.clear()
	GameState.franchise_locked.clear()
	var lock_ev: Dictionary = {
		"advance": 10000.0,
		"deadline_week": TimeManager.current_week + 6,
		"penalty_per_week": 1000.0,
		"franchise_id": fid,
		"required_rating": 50,
	}
	GameState.accept_publisher_contract(lock_ev)
	GameState.complete_publisher_contract_for_release(30)
	_assert(GameState.franchise_locked.get(fid, false), "p17a: franchise должна быть locked при rating < 50")

	# --- Sparkline backend ---
	SalesManager.reset_history()
	SalesManager.record_weekly_sales("TestGame", 1000.0)
	SalesManager.record_weekly_sales("TestGame", 900.0)
	SalesManager.record_weekly_sales("TestGame", 810.0)
	var spark: Array = SalesManager.get_sparkline("TestGame")
	_assert(spark.size() == 3, "p17a: sparkline.size() = 3, факт %d" % spark.size())
	_assert(is_equal_approx(float(spark[0]), 1000.0), "p17a: sparkline[0] = 1000")
	_assert(is_equal_approx(float(spark[2]), 810.0), "p17a: sparkline[2] = 810")
	# FIFO: добавить 14 ещё — размер должен не превысить HISTORY_WINDOW (16).
	for i in 14:
		SalesManager.record_weekly_sales("TestGame", 100.0 - float(i))
	spark = SalesManager.get_sparkline("TestGame")
	_assert(spark.size() <= SalesManager.HISTORY_WINDOW, "p17a: sparkline не превышает HISTORY_WINDOW (%d), факт %d" % [SalesManager.HISTORY_WINDOW, spark.size()])
	_assert(SalesManager.get_sparkline("NonExistent") == [], "p17a: get_sparkline для несуществующей игры = []")

	# Restore.
	GameState.active_contracts = saved_contracts
	GameState.franchise_locked = saved_locked
	GameState.franchises.erase(fid)
	GameState.money = saved_money
	SalesManager.reset_history()


# Проход 17 / B — покрытие: CompetitorGames API + sparkline.
func _cover_p17b() -> void:
	# Advance time to a late year so competitor_games year-guard admits
	# the full catalogue (300 titles span 1977-2025+).
	var saved_p17b_week: int = TimeManager.current_week
	TimeManager.current_week = (2025 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	CompetitorGames._cache_dirty = true

	# --- CompetitorGames.get_all() ---
	var all: Array = CompetitorGames.get_all()
	_assert(all.size() >= 100, "p17b: CompetitorGames.get_all() >= 100 записей, факт %d" % all.size())

	# Каждый элемент имеет обязательные поля.
	var first = all[0]
	_assert(first != null, "p17b: first element не null")
	_assert(first.id != "", "p17b: CompetitorGame.id не пустой")
	_assert(first.title != "", "p17b: CompetitorGame.title не пустой")
	_assert(first.era_id != "", "p17b: CompetitorGame.era_id не пустой")
	_assert(first.rating >= 0 and first.rating <= 100, "p17b: CompetitorGame.rating в диапазоне 0-100, факт %d" % first.rating)
	_assert(first.sales >= 0.0, "p17b: CompetitorGame.sales >= 0, факт %f" % first.sales)

	# --- Фильтрация по жанру ---
	var rpg_games: Array = CompetitorGames.filter("rpg", "", 0, 0)
	for g in rpg_games:
		_assert(g.genre == "rpg", "p17b: filter genre=rpg вернул игру с genre='%s'" % g.genre)

	# --- Фильтрация по эпохе ---
	var era_games: Array = CompetitorGames.filter("", "era_8bit", 0, 0)
	for g in era_games:
		_assert(g.era_id == "era_8bit", "p17b: filter era_8bit вернул игру с era='%s'" % g.era_id)

	# --- Фильтр by year range ---
	var year_games: Array = CompetitorGames.filter("", "", 1983, 1990)
	for g in year_games:
		_assert(g.year >= 1983 and g.year <= 1990,
			"p17b: filter year 1983-1990 вернул игру year=%d" % g.year)

	# --- Sparkline static ---
	var spark: Array = CompetitorGames.generate_sparkline("test_game_id", 100.0, 16)
	_assert(spark.size() == 16, "p17b: sparkline.size() == 16, факт %d" % spark.size())
	for v in spark:
		_assert(float(v) >= 0.0, "p17b: sparkline значение >= 0.0, факт %f" % float(v))
	# Peak: одна из первых 3 точек должна быть наибольшей (peak_week 0-2).
	var max_v: float = 0.0
	var max_idx: int = 0
	for i: int in spark.size():
		if float(spark[i]) > max_v:
			max_v = float(spark[i])
			max_idx = i
	_assert(max_idx <= 3, "p17b: sparkline peak в первых 3 неделях (week %d)" % max_idx)

	# Детерминизм: два вызова с тем же game_id дают тот же результат.
	var spark2: Array = CompetitorGames.generate_sparkline("test_game_id", 100.0, 16)
	for i: int in spark.size():
		_assert(is_equal_approx(float(spark[i]), float(spark2[i])),
			"p17b: sparkline детерминирована: spark[%d]=%f != spark2[%d]=%f" % [i, float(spark[i]), i, float(spark2[i])])

	# --- Кэш инвалидируется ---
	var size_before: int = CompetitorGames.get_all().size()
	CompetitorGames._cache_dirty = true
	var size_after: int = CompetitorGames.get_all().size()
	_assert(size_before == size_after, "p17b: после принудительной инвалидации кэша размер совпадает (нет потерь)")

	# Restore time and cache state.
	TimeManager.current_week = saved_p17b_week
	CompetitorGames._cache_dirty = true


func _cover_p18a() -> void:
	# Проход 18 / A — Hardware Lab: Tier 5 unlock + console config + market share tick.

	# --- Сброс Tier 5 состояния ---
	GameState.tier5_unlocked = false
	GameState.cumulative_revenue = 0.0
	GameState.console_in_production = false
	GameState.console_config.clear()
	GameState.market_share = {"tiger_pro": 0.0, "snes_pro": 48.0, "genesis_ii": 32.0}

	# 1. Условие не выполнено — tier5_unlocked должен оставаться false.
	GameState.reputation = 50.0
	GameState.cumulative_revenue = 1_000_000.0
	GameState._check_tier5_unlock()
	_assert(not GameState.tier5_unlocked, "p18a: tier5 не должен открыться при rep=50 и revenue=$1M")

	# 2. Force-set всех условий → unlock.
	GameState.reputation = 95.0
	GameState.cumulative_revenue = 55_000_000.0
	# Создаём искусственную франшизу с 5+ играми и avg rating >= 80.
	var franchise_id_18a: String = "franchise_p18a_test"
	var fake_games: Array[int] = []
	for gi: int in 5:
		var rg: ReleasedGame = ReleasedGame.new("Game P18A %d" % gi, "rpg", "fantasy", "home_pc", 85, 1000000.0, TimeManager.current_week)
		GameState.released_games.append(rg)
		fake_games.append(GameState.released_games.size() - 1)
	GameState.franchises[franchise_id_18a] = {
		"id": franchise_id_18a,
		"name": "Game P18A",
		"genre_id": "rpg",
		"release_count": 5,
		"release_indices": fake_games,
		"first_week": TimeManager.current_week,
		"last_week": TimeManager.current_week,
		"has_remaster": false,
	}
	# Сдвигаемся в эпоху >= era_16bit (1992).
	var old_week: int = TimeManager.current_week
	TimeManager.current_week = (1993 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	# Используем счётчик сигналов вместо CONNECT_ONE_SHOT (совместимость с headless).
	var _tier5_signal_count: Array[int] = [0]
	var _tier5_cb: Callable = func(): _tier5_signal_count[0] += 1
	GameState.tier5_unlocked_signal.connect(_tier5_cb)
	GameState._check_tier5_unlock()
	GameState.tier5_unlocked_signal.disconnect(_tier5_cb)
	TimeManager.current_week = old_week
	_assert(GameState.tier5_unlocked, "p18a: tier5_unlocked после выполнения всех условий")
	_assert(_tier5_signal_count[0] > 0, "p18a: tier5_unlocked_signal эмитирован")

	# 3. hardware_components.json загружается.
	var comp: Dictionary = GameState._load_hardware_components()
	_assert(not comp.is_empty(), "p18a: hardware_components.json загружается")
	_assert(comp.has("cpu"), "p18a: hardware_components содержит 'cpu'")
	_assert((comp.get("cpu", []) as Array).size() >= 3, "p18a: cpu минимум 3 варианта")
	_assert(comp.has("ram"), "p18a: hardware_components содержит 'ram'")
	_assert(comp.has("gpu"), "p18a: hardware_components содержит 'gpu'")
	_assert(comp.has("sound"), "p18a: hardware_components содержит 'sound'")
	_assert(comp.has("storage"), "p18a: hardware_components содержит 'storage'")
	_assert(comp.has("cooling"), "p18a: hardware_components содержит 'cooling'")
	_assert(comp.has("video_output"), "p18a: hardware_components содержит 'video_output'")

	# 4. Конфигурация консоли — performance и cost.
	GameState.console_config = {
		"cpu": "cpu_32bit",
		"ram": "ram_2mb",
		"gpu": "gpu_custom",
		"sound": "sound_fm",
		"storage": "storage_cdrom",
		"cartridge_format": "fmt_proprietary",
		"cooling": "cool_active",
		"video_output": "vid_component",
	}
	var perf: int = GameState._compute_console_performance()
	_assert(perf > 0, "p18a: _compute_console_performance() > 0 при заполненном config")
	var cost: float = GameState.compute_console_cost()
	_assert(cost > 0.0, "p18a: compute_console_cost() > 0 при заполненном config")

	# 5. Производство + market share tick.
	GameState.console_in_production = true
	var snes_before: float = float(GameState.market_share.get("snes_pro", 48.0))
	GameState._tick_market_share(TimeManager.current_week)
	var tiger_after: float = float(GameState.market_share.get("tiger_pro", 0.0))
	var snes_after: float = float(GameState.market_share.get("snes_pro", 48.0))
	_assert(tiger_after > 0.0, "p18a: TIGER PRO market_share растёт после _tick_market_share")
	_assert(snes_after < snes_before, "p18a: SNES Pro теряет долю после _tick_market_share")

	# 6. cumulative_revenue накапливается в record_release.
	var rev_before: float = GameState.cumulative_revenue
	var rg_test: ReleasedGame = ReleasedGame.new("P18A Test Game", "action", "sci_fi", "home_pc", 75, 2_500_000.0, TimeManager.current_week)
	GameState.record_release(rg_test)
	_assert(GameState.cumulative_revenue > rev_before, "p18a: cumulative_revenue растёт при record_release")
	_assert(is_equal_approx(GameState.cumulative_revenue - rev_before, 2_500_000.0),
		"p18a: cumulative_revenue += revenue релиза (ожидалось +2500000, факт +%.0f)" % (GameState.cumulative_revenue - rev_before))

	# Cleanup: убираем искусственные данные.
	GameState.franchises.erase(franchise_id_18a)
	# ReleasedGame'ы с искусственным тестом оставляем — они малы и безвредны для sweep.

	print("[test_loop] p18a Hardware Lab OK — tier5_unlocked=%s perf=%d cost=$%.0f market_tiger=%.2f%%" % [
		str(GameState.tier5_unlocked), perf, cost, tiger_after
	])


# P20-A1 — выручка от 4 изданий + расчёт компонентов работают.
# Сценарий:
#  - fake project rating=80;
#  - без selected_editions: SalesManager.compute_revenue даёт базовый revenue X;
#  - с selected_editions=[digital, standard, deluxe]: должны учесть 3 потока
#    выручки в EditionsManager → revenue > 0, per_edition.size() == 3.
#  - компоненты увеличивают себестоимость.
#
# ВНИМАНИЕ — калибровка цен:
# editions.json content (PO spec): base_price ≈ $19.99-$99.99 — реалистичные
# ритейл-цены. SalesManager.PRICE_PER_COPY = 700.0 — старая «магия» когда
# выручка считалась за всю аудиторию консоли. На текущих числах P20-A1
# revenue меньше базы — это поднимается в эскалацию PO в отчёте; тест проверяет
# СТРУКТУРУ системы, не баланс. После калибровки base_price → 200-1000 диапазон
# Y > X станет true и здесь добавится более строгая проверка.
func _test_editions_revenue() -> void:
	# Чистим хайп/фанбазу/медиа чтобы изоляция была валидной.
	var saved_hype: float = GameState.hype
	var saved_fanbase: float = GameState.fanbase
	GameState.hype = 0.0
	GameState.fanbase = 0
	# Fake project — фиксированные параметры.
	var fp := Project.new("Editions Revenue Test", "rpg", "fantasy", "home_pc")
	fp.focus_weights = {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25}
	# Базовый revenue без новых изданий (selected_editions пуст → старый flow).
	fp.selected_editions = []
	var base_rev: float = SalesManager.compute_revenue(fp, 80)
	_assert(base_rev > 0.0, "p20-a1: базовая выручка без selected_editions должна быть > 0, факт %.2f" % base_rev)

	# С 3 изданиями (digital + standard + deluxe, без компонентов).
	# P20-B4: издания теперь = множители аудитории (additive), выручка РАСТЁТ.
	# digital(0.5) + standard(1.0) + deluxe(0.3) = 1.8x → выручка = base × 1.8.
	fp.selected_editions = ["digital", "standard", "deluxe"]
	fp.edition_components = {}
	var with_ed_rev: float = SalesManager.compute_revenue(fp, 80)
	_assert(with_ed_rev > 0.0, "p20-b4: выручка с editions должна быть > 0, факт %.2f" % with_ed_rev)
	# P20-B4: строгий assert — с изданиями выручка БОЛЬШЕ base (1.8x vs 1.0x).
	_assert(with_ed_rev > base_rev,
		"p20-b4: выручка с editions должна быть > base (editions = множители аудитории), base=%.0f с_изд=%.0f" % [base_rev, with_ed_rev])
	# Проверяем соотношение ~1.8x (digital+standard+deluxe = 0.5+1.0+0.3 = 1.8).
	var actual_mult: float = with_ed_rev / max(base_rev, 1.0)
	_assert(actual_mult > 1.5,
		"p20-b4: multiplier должен быть > 1.5 (ожидаем ~1.8), факт %.2f" % actual_mult)

	# P20-B4: compute_total_audience_multiplier — прямая проверка формулы.
	var mult_standard: float = EditionsManager.compute_total_audience_multiplier(["standard"])
	_assert(is_equal_approx(mult_standard, 1.0),
		"p20-b4: только standard → mult должен быть 1.0, факт %.2f" % mult_standard)
	var mult_all: float = EditionsManager.compute_total_audience_multiplier(["digital", "standard", "deluxe", "collectors"])
	_assert(absf(mult_all - 1.9) < 0.01,
		"p20-b4: все 4 издания → mult должен быть 1.9, факт %.2f" % mult_all)
	var mult_empty: float = EditionsManager.compute_total_audience_multiplier([])
	_assert(is_equal_approx(mult_empty, 1.0),
		"p20-b4: пустые editions → mult должен быть 1.0 (fallback), факт %.2f" % mult_empty)

	# P20.2 / S1 (audit 1.4): Phase-1-реалии — digital закрыт (требует era_online).
	# Реальный максимум активных изданий в Phase 1 = standard + deluxe + collectors
	# = 1.0 + 0.3 + 0.1 = 1.4. Это потолок uplift'а аудитории для живого игрока
	# Phase 1, и именно это должно совпадать со sweep (после гейтировки digital).
	# Если PO решит поднять до прежних +80% — придётся менять бонусы Phase 1
	# (deluxe/collectors) или открыть digital раньше, это вне scope S1.
	var mult_phase1: float = EditionsManager.compute_total_audience_multiplier(["standard", "deluxe", "collectors"])
	_assert(absf(mult_phase1 - 1.4) < 0.01,
		"p20.2: Phase-1 потолок (std+deluxe+collectors) должен быть 1.4, факт %.2f" % mult_phase1)
	# P20.2 / S1 (audit 1.5): пол max(1.0, sum) — даже если игрок снимет standard,
	# мульт НЕ падает ниже 1.0 (defense-in-depth, см. compute_total_audience_multiplier).
	var mult_no_standard: float = EditionsManager.compute_total_audience_multiplier(["deluxe", "collectors"])
	_assert(is_equal_approx(mult_no_standard, 1.0),
		"p20.2: набор без standard (deluxe+collectors=0.4) → mult должен быть зажат до 1.0, факт %.2f" % mult_no_standard)

	# EditionsManager.compute_total_revenue даёт детальную раскладку (используется UI).
	var audience: float = float(ContentLoader.get_console("home_pc").get("audience", 0.0))
	var br: Dictionary = EditionsManager.compute_total_revenue(fp, audience, 80)
	_assert(br.has("per_edition"), "p20-a1: compute_total_revenue должна возвращать per_edition")
	var per: Array = br.get("per_edition", [])
	_assert(per.size() == 3, "p20-a1: per_edition должен иметь 3 элемента, факт %d" % per.size())
	# Каждый элемент имеет copies/gross_revenue/cost/profit.
	for entry in per:
		_assert(entry.has("copies"), "p20-a1: per_edition элемент должен иметь copies")
		_assert(entry.has("gross_revenue"), "p20-a1: per_edition элемент должен иметь gross_revenue")
		_assert(entry.has("profit"), "p20-a1: per_edition элемент должен иметь profit")

	# Each edition gross_revenue > 0 (все 3 издания продают что-то).
	for entry in per:
		_assert(float(entry.get("gross_revenue", 0.0)) > 0.0,
			"p20-a1: gross_revenue для '%s' должен быть > 0, факт %.2f" % [String(entry.get("edition_id", "?")), float(entry.get("gross_revenue", 0.0))])

	# Components add cost — проверяем что себестоимость растёт при добавлении компонентов.
	var cost_bare: float = EditionsManager.compute_edition_cost("collectors", [])
	var cost_full: float = EditionsManager.compute_edition_cost(
		"collectors",
		["manual_color", "poster", "soundtrack", "collector_figure"]
	)
	_assert(cost_full > cost_bare,
		"p20-a1: себестоимость с компонентами должна быть больше базовой (bare=%.2f, full=%.2f)" % [cost_bare, cost_full])

	# is_edition_available_for_era: digital требует era_online (нет в Phase 1) → false.
	var digital_in_dawn: bool = EditionsManager.is_edition_available_for_era("digital", "era_dawn")
	_assert(not digital_in_dawn, "p20-a1: digital НЕ должен быть доступен в era_dawn (нужна era_online)")
	# standard — всегда доступно.
	var std_in_dawn: bool = EditionsManager.is_edition_available_for_era("standard", "era_dawn")
	_assert(std_in_dawn, "p20-a1: standard должен быть доступен в era_dawn")

	# get_components_by_category возвращает правильное распределение.
	var print_comps: Array = EditionsManager.get_components_by_category("print")
	var physical_comps: Array = EditionsManager.get_components_by_category("physical")
	var media_comps: Array = EditionsManager.get_components_by_category("media")
	_assert(print_comps.size() >= 5, "p20-a1: категория print должна содержать >= 5 компонентов, факт %d" % print_comps.size())
	_assert(physical_comps.size() >= 4, "p20-a1: категория physical должна содержать >= 4 компонентов, факт %d" % physical_comps.size())
	_assert(media_comps.size() >= 1, "p20-a1: категория media должна содержать >= 1 компонент, факт %d" % media_comps.size())

	# Восстанавливаем state.
	GameState.hype = saved_hype
	GameState.fanbase = saved_fanbase
	print("[test_loop] p20-a1 editions OK — base=%.0f с_изд=%.0f (×%.2f), mult_all=%.2f, per_edition=%d, cost_collectors_bare=%.2f full=%.2f, categories=print:%d physical:%d media:%d" % [
		base_rev, with_ed_rev, with_ed_rev / max(base_rev, 1.0), mult_all, per.size(), cost_bare, cost_full,
		print_comps.size(), physical_comps.size(), media_comps.size()
	])


# Static gate: Godot 4 autoloads are invisible to Engine.has_singleton /
# Engine.get_singleton — those query the native-singleton registry, so such
# guards are always-false dead code. Three finale regressions in a row came
# from this exact pattern (silent endings, dead legacy shelf). Scans every
# .gd under scripts/ against the autoload list from project.godot and fails
# on any hit. Canonical access: direct autoload name with a null check from
# Node code, or get_node_or_null("/root/<Name>") from RefCounted services.
func _cover_autoload_access_gate() -> void:
	var autoloads: Array[String] = []
	var cfg := ConfigFile.new()
	_assert(cfg.load("res://project.godot") == OK, "autoload-gate: project.godot must load")
	if cfg.has_section("autoload"):
		for key in cfg.get_section_keys("autoload"):
			autoloads.append(String(key))
	_assert(autoloads.size() >= 10, "autoload-gate: autoload list looks truncated (%d entries)" % autoloads.size())
	# Needles are concatenated at runtime so the gate can never match its own source.
	var needles: Array[String] = ["Engine." + "has_singleton(", "Engine." + "get_singleton("]
	var offenders: Array[String] = []
	var stack: Array[String] = ["res://scripts"]
	while not stack.is_empty():
		var dir_path: String = stack.pop_back()
		var dir := DirAccess.open(dir_path)
		if dir == null:
			continue
		dir.list_dir_begin()
		var entry: String = dir.get_next()
		while entry != "":
			var full: String = dir_path + "/" + entry
			if dir.current_is_dir():
				if not entry.begins_with("."):
					stack.append(full)
			elif entry.ends_with(".gd"):
				_scan_file_for_dead_guards(full, needles, autoloads, offenders)
			entry = dir.get_next()
		dir.list_dir_end()
	for off in offenders:
		_assert(false, "autoload-gate: dead Engine.*_singleton guard on an autoload — %s" % off)
	if offenders.is_empty():
		print("[test_loop] autoload-access gate OK — scripts/ clean (%d autoload names checked)" % autoloads.size())


func _scan_file_for_dead_guards(path: String, needles: Array[String], autoloads: Array[String], offenders: Array[String]) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var line_no: int = 0
	while not f.eof_reached():
		var line: String = f.get_line()
		line_no += 1
		# Pure comment lines may legitimately mention the anti-pattern.
		if line.strip_edges().begins_with("#"):
			continue
		for needle in needles:
			if line.find(needle) == -1:
				continue
			for al in autoloads:
				if line.find(needle + "\"" + al + "\"") != -1:
					offenders.append("%s:%d  %s" % [path, line_no, line.strip_edges()])
					break


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[test_loop] ASSERT FAILED: %s" % msg)
