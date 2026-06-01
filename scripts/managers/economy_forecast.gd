class_name EconomyForecast
extends RefCounted

# Атом P4: «Прозрачная экономика — прогноз перед действием».
# Не Node, не autoload — статический помощник (как DevelopmentSim/SalesManager).
# Цель: дать UI грубое предсказание длительности и стоимости проекта без
# вмешательства в DevelopmentSim (тот считает по тикам, не предсказывает).
#
# Принцип спеки Артдира P4: UI не должен знать формул. UI зовёт
# `predict_project(team, focus_weights, genre_id)` и получает Dictionary с
# «weeks», «cost», «cash_ratio», «status». Никаких rate_per_tick игроку
# (это P9 territory — отладочные внутренности).
#
# Формула предсказания — грубая (rounded к человеческим числам):
#   weeks = max over stages of (1.0 / rate_per_tick at this stage)
#   cost  = weeks × weekly_payroll + PROJECT_START_COST
#   ratio = money / cost
#   status = "safe" / "tight" / "shortfall" по ratio

const BASE_RATE: float = DevelopmentSim.BASE_RATE
const RATE_PER_SKILL: float = DevelopmentSim.RATE_PER_SKILL
const MIN_FOCUS_FRACTION: float = DevelopmentSim.MIN_FOCUS_FRACTION
const STAGES_COUNT: int = DevelopmentSim.STAGES_COUNT
const STAGES: Array[String] = DevelopmentSim.STAGES

const SAFE_CASH_RATIO: float = 1.5      # money / cost ≥ 1.5 → «хватит с запасом»
const TIGHT_CASH_RATIO: float = 1.0     # 1.0 ≤ ratio < 1.5 → «впритык»

# --- Главный вход ---

# Предсказание проекта при заданной команде / фокусе / жанре.
# focus_weights — Dictionary stage -> 0..1, ненормированный (UI читает сырые
# слайдеры). Внутри нормируется как в Project._normalize_focus.
# Возвращает: { "weeks": int, "cost": int, "payroll_weekly": int,
#               "cash_ratio": float, "status": String, "start_cost": int }
static func predict_project(team: Array[Employee], focus_weights: Dictionary, genre_id: String) -> Dictionary:
	var payroll: float = TeamManager.weekly_payroll(team)
	var weeks: int = predict_project_weeks(team, focus_weights, genre_id)
	var start_cost: float = ProjectManager.PROJECT_START_COST
	var cost: float = payroll * float(weeks) + start_cost
	var money: float = GameState.money
	var cash_ratio: float = _safe_ratio(money, cost)
	var status: String = affordability(cash_ratio)
	return {
		"weeks": weeks,
		"cost": int(round(cost)),
		"payroll_weekly": int(round(payroll)),
		"start_cost": int(round(start_cost)),
		"cash_ratio": cash_ratio,
		"status": status,
		"missing": int(max(0.0, cost - money)),
	}


# Сколько недель работы хватит money при текущем payroll.
# Если payroll нулевой (команда пуста) — runway бесконечный (999).
# Если money <= 0 — runway 0.
static func runway(money: float, weekly_payroll: float) -> int:
	if weekly_payroll <= 0.0:
		return 999
	if money <= 0.0:
		return 0
	return int(floor(money / weekly_payroll))


# Прогноз длительности проекта в неделях.
# Грубо: проект готов когда «самая медленная» стадия достигла progress=1.0.
# При равных скиллах + равном фокусе все стадии идут синхронно. При перекосе
# фокуса слабая стадия определяет общее время. Не учитываем morale_mult
# (он редко больше ±0.1, для прогноза не критично).
static func predict_project_weeks(team: Array[Employee], focus_weights: Dictionary, _genre_id: String) -> int:
	var normalized: Dictionary = _normalize_focus(focus_weights)
	var tech_speed: float = UpgradesManager.tech_speed_mult()
	# Pass 30 / Stream B: mirror DevelopmentSim era pace scaling so the forecast
	# (weeks/cost) stays honest in later eras. Without this the player sees
	# "8 weeks" in 2010 while the actual sim takes 64 — UI lies.
	var era_mult: float = DevelopmentSim.current_era_dev_multiplier()
	var max_weeks: float = 0.0
	for stage in STAGES:
		var weight: float = float(normalized.get(stage, 1.0 / float(STAGES_COUNT)))
		var focus_share: float = max(MIN_FOCUS_FRACTION, weight * float(STAGES_COUNT))
		var team_skill: float = TeamManager.team_skill_sum(team, stage)
		var effective: float = team_skill * focus_share
		var rate: float = (BASE_RATE + effective * RATE_PER_SKILL) * tech_speed / era_mult
		if rate <= 0.0:
			return 999  # защита от деления на 0; быть не должно
		var weeks_for_stage: float = 1.0 / rate
		if weeks_for_stage > max_weeks:
			max_weeks = weeks_for_stage
	return _round_to_human(max_weeks)


# Полная стоимость проекта (payroll × weeks + start_cost). Для UI «Прогноз стоимости».
static func predict_total_cost(team: Array[Employee], focus_weights: Dictionary, genre_id: String) -> int:
	var weeks: int = predict_project_weeks(team, focus_weights, genre_id)
	var payroll: float = TeamManager.weekly_payroll(team)
	var start_cost: float = ProjectManager.PROJECT_START_COST
	return int(round(payroll * float(weeks) + start_cost))


# affordability по cash_ratio. UI использует это для цвета статус-строки.
# "safe"      — хватит с запасом (lime)
# "tight"     — впритык, но хватит (mustard)
# "shortfall" — не хватит (magenta)
static func affordability(cash_ratio: float) -> String:
	if cash_ratio >= SAFE_CASH_RATIO:
		return "safe"
	if cash_ratio >= TIGHT_CASH_RATIO:
		return "tight"
	return "shortfall"


# Прогноз для уже идущего проекта (dev-режим).
# Возвращает: оставшиеся недели + ожидаемая полная стоимость с учётом
# уже потраченного. weeks_in_dev читается из самого Project.
static func predict_remaining(project: Project, team: Array[Employee]) -> Dictionary:
	if project == null:
		return {}
	var payroll: float = TeamManager.weekly_payroll(team)
	# Оценка оставшегося прогресса: 1.0 - min(progress по всем стадиям).
	# Минимум — потому что самая отстающая стадия определяет завершение.
	var min_progress: float = 1.0
	for stage in STAGES:
		var p: float = float(project.progress.get(stage, 0.0))
		if p < min_progress:
			min_progress = p
	var remaining_fraction: float = max(0.0, 1.0 - min_progress)
	# Оставшиеся недели = прогноз * remaining_fraction.
	var total_weeks: int = predict_project_weeks(team, project.focus_weights, project.genre_id)
	var remaining_weeks: int = int(round(float(total_weeks) * remaining_fraction))
	var remaining_cost: float = payroll * float(remaining_weeks)
	return {
		"remaining_weeks": remaining_weeks,
		"remaining_cost": int(round(remaining_cost)),
		"total_weeks": total_weeks,
		"weeks_in_dev": project.weeks_in_dev(TimeManager.current_week),
		"payroll_weekly": int(round(payroll)),
	}


# P9 Задача 5a: грубый диапазон ожидаемого дохода от продажи будущей игры.
# Используется в карточке БЮДЖЕТ в setup-режиме, чтобы игрок видел не только
# расходы (payroll/forecast), но и потенциальную отдачу.
# Формула:
#   estimated ≈ audience(console) * 0.4 * PRICE_PER_COPY * genre_bias(console, genre)
#   low  = int(estimated * 0.7)
#   high = int(estimated * 1.3)
# Округление к человеческим тысячам (см. _round_money_human ниже).
# Если console/genre пусты — возвращает {} (UI рисует «—»).
static func predict_revenue_range(console_id: String, genre_id: String) -> Dictionary:
	if console_id == "" or genre_id == "":
		return {}
	var console: Dictionary = ContentLoader.get_console(console_id)
	if console.is_empty():
		return {}
	var audience: float = float(console.get("audience", 0.0))
	if audience <= 0.0:
		return {}
	var biases: Dictionary = console.get("genre_bias", {})
	var bias: float = float(biases.get(genre_id, 1.0))
	# Базовая средняя — rating_factor=0.4 (как если бы рейтинг получился ~58/100).
	# Грубое предположение «средний релиз без хайпа/фанов».
	var estimated: float = audience * 0.4 * SalesManager.PRICE_PER_COPY * bias
	if estimated <= 0.0:
		return {}
	var low: int = _round_money_human(estimated * 0.7)
	var high: int = _round_money_human(estimated * 1.3)
	return {
		"low": low,
		"high": high,
		"mid": _round_money_human(estimated),
	}


# Округление денежной суммы к «человеческим тысячам»:
#  < 1k    → к 100
#  < 10k   → к 500
#  < 100k  → к 1000
#  ≥ 100k  → к 10000
static func _round_money_human(amount: float) -> int:
	if amount <= 0.0:
		return 0
	if amount < 1000.0:
		return int(round(amount / 100.0)) * 100
	if amount < 10000.0:
		return int(round(amount / 500.0)) * 500
	if amount < 100000.0:
		return int(round(amount / 1000.0)) * 1000
	return int(round(amount / 10000.0)) * 10000


# Прогноз эффекта найма — для tooltip кнопки «Нанять».
# Возвращает Dictionary с payroll_before/after, словесной характеристикой роста
# («небольшой» / «заметный» / «удвоит»), runway до/после.
static func predict_hire_effect(candidate: Dictionary, team: Array[Employee]) -> Dictionary:
	var payroll_before: float = TeamManager.weekly_payroll(team)
	var candidate_salary: float = float(candidate.get("salary", 0.0))
	var payroll_after: float = payroll_before + candidate_salary
	var hire_cost: float = HiringManager.hire_cost(candidate)
	# Деньги ПОСЛЕ найма (списали HIRE_COST_WEEKS × salary).
	var money_after: float = GameState.money - hire_cost
	var runway_before: int = runway(GameState.money, payroll_before)
	var runway_after: int = runway(money_after, payroll_after)
	# Словесная характеристика роста payroll.
	var growth_phrase: String = ""
	if payroll_before > 0.0:
		var ratio: float = (payroll_after - payroll_before) / payroll_before
		if ratio < 0.30:
			growth_phrase = "небольшой рост payroll"
		elif ratio < 0.70:
			growth_phrase = "заметный рост payroll"
		else:
			growth_phrase = "удвоит payroll"
	else:
		growth_phrase = "первый сотрудник"
	return {
		"payroll_before": int(round(payroll_before)),
		"payroll_after": int(round(payroll_after)),
		"hire_cost": int(round(hire_cost)),
		"money_after": int(round(money_after)),
		"runway_before": runway_before,
		"runway_after": runway_after,
		"growth_phrase": growth_phrase,
	}


# --- internals ---

static func _normalize_focus(raw: Dictionary) -> Dictionary:
	var sum: float = 0.0
	var out: Dictionary = {}
	for stage in STAGES:
		var v: float = max(0.0, float(raw.get(stage, 0.0)))
		out[stage] = v
		sum += v
	if sum <= 0.0:
		for stage in STAGES:
			out[stage] = 1.0 / float(STAGES_COUNT)
		return out
	for stage in STAGES:
		out[stage] = float(out[stage]) / sum
	return out


# Округление к человеческим числам — игрок не должен видеть «13.7 нед».
# < 8  → к 1; < 20 → к 2; ≥ 20 → к 4.
static func _round_to_human(weeks: float) -> int:
	if weeks <= 0.0:
		return 0
	if weeks < 8.0:
		return int(round(weeks))
	if weeks < 20.0:
		return int(round(weeks / 2.0)) * 2
	return int(round(weeks / 4.0)) * 4


# Защита от деления на 0 (нет команды → нет затрат → ratio = inf).
static func _safe_ratio(money: float, cost: float) -> float:
	if cost <= 0.0:
		return 999.0
	return money / cost
