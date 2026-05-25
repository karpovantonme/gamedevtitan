class_name CrisisManager
extends RefCounted

# P4: Мягкое банкротство (Артдир P4, Задача 3Б).
# Триггер: money < 0 после payroll-tick + cooldown 8 недель с последнего КРИЗИС'а.
# Событие "crisis" встаёт в стандартный pending_events pipeline. 4 варианта:
#   - layoff       — уволить самого дорогого (sub-modal с выбором, в UI)
#   - sell_project — продать незаконченный проект за половину ожидаемой выручки
#   - investor     — деньги взамен репутации + жадности (одна из дорог в negative финал)
#   - endure       — терпеть (мораль каждую неделю −5, default если игрок не решает)
#
# Не плодим новый модал — переиспользуем EventModal через events_manager.resolve
# pipeline (ветка в _apply_choice). UI окрашивает modal magenta.

const COOLDOWN_WEEKS: int = 8   # P4-ревью Редактора: 12→8. Спека была 8; sweep-tuning поднял до 12,
                                # но это делает КРИЗИС редчайшим событием за партию (3-4 модала). 8 нед —
                                # как в спеке, баланс держим через UNPAID/ENDURE а не через cooldown.
const CRISIS_DEADLINE_WEEKS: int = 2

# Минимум недель в минусе перед спавном кризиса. Спека: «КРИЗИС при money<0».
# Балансировка sweep'а после P4 показала: единичный недельный минус (касса
# нырнула за payroll до релиза, поднимется через 1 неделю продажи) не должен
# триггерить полноценный КРИЗИС-модал. Спавн срабатывает после 2 недель в
# минусе подряд — это даёт игроку modal раньше, чем команда начнёт уходить
# (UNPAID_WAGES_THRESHOLD = 8), и времени принять решение «инвестор/продать».
const MIN_RED_WEEKS_FOR_CRISIS: int = 2

# Веса/штрафы по спеке Артдира P4:
const LAYOFF_PROJECT_PROGRESS_LOSS: float = 0.15  # как departure shock, но через специальный путь
const LAYOFF_TEAM_MORALE_PENALTY: float = 10.0    # мягче чем добровольный уход (20.0)
const LAYOFF_REPUTATION_PENALTY: float = 5.0      # «студия как ненадёжный работодатель»
const LAYOFF_GREED: int = 2                       # MoralityTracker.WEIGHT_LAYOFF

const SELL_REVENUE_FACTOR: float = 0.5            # половина ожидаемой выручки
const SELL_PROJECT_RATING_ESTIMATE: int = 50      # грубая оценка незаконченного
const SELL_REPUTATION_PENALTY: float = 10.0       # бросил проект
const SELL_TEAM_MORALE_PENALTY: float = 5.0       # «зря работали»

const INVESTOR_MIN_AMOUNT: int = 10000
const INVESTOR_MAX_AMOUNT: int = 15000
const INVESTOR_REPUTATION_PENALTY: float = 12.0   # P4-ревью Редактора: 2.0→12.0. «Продал душу» должно
                                                  # серьёзно бить по репутации В МОМЕНТЕ, не только через
                                                  # greed-score → negative финал. Спека была 20.0; 12.0 —
                                                  # компромисс между «выхолощено» и «каскадом валит».
const INVESTOR_GREED: int = 5                     # MoralityTracker.WEIGHT_INVESTOR — главная дорога в negative финал

const ENDURE_MORALE_PENALTY: float = 2.5          # P4-ревью Редактора + повторная балансировка:
                                                  # 0.5 (Внук) → 4.0 (ревью) → 2.5 (компромисс). При 4.0
                                                  # sweep падал до avg=-73k (1/10 в плюс) — двойной удар
                                                  # с UNPAID=6. 2.5/нед даёт мораль 50→0 за 20 недель —
                                                  # видимая деградация, но не катастрофа. Спека была 5.0.

# P4 Задача 6: после N недель в минусе самый дорогой уходит.
# Спека Артдир: 3 недели как анти-чит «играю в минус и ничего не теряю».
# Балансировка: 3 (спека) → 16 (Внук, выхолощено) → 6 (ревью) → 10 (компромисс).
# При 6 sweep падал до avg=-73k — все команды уходили за 18-24 недели.
# 10 нед = 2.5 месяца: достаточно для 2 кризис-модалов (cooldown 8), не катастрофа.
#
# Проход 6 / Этап 1 (2026-05-25): 10 → 14 нед. После STARTING_MONEY +50% и
# PRICE_PER_COPY +17% порог 10 недель срабатывал слишком рано на seed'ах с
# неудачным первым релизом (rating ~30 → доход маленький → касса минус 2-3
# недели → ещё несколько недель → -10 → уход звезды). 14 недель = ~3 месяца:
# даёт игроку прожить 1.5 КРИЗИС-модала с cooldown=8 + дополнительное время на
# второй проект. Совокупно с STARTING_MONEY и PRICE_PER_COPY — «осторожная
# игра выживает» цель Антона.
const UNPAID_WAGES_THRESHOLD: int = 14


# Спавн КРИЗИС-события. Вызывается из GameState._on_week_tick после payroll.
# Условия: money < 0 + cooldown прошёл + событие не висит в pending.
static func maybe_spawn_crisis() -> bool:
	if GameState.money >= 0.0:
		return false
	# Минимум N недель в минусе — короткие просадки не триггерят модал.
	if GameState.consecutive_weeks_in_red < MIN_RED_WEEKS_FOR_CRISIS:
		return false
	if GameState.last_crisis_week >= 0 and TimeManager.current_week - GameState.last_crisis_week < COOLDOWN_WEEKS:
		return false
	if _has_pending_crisis():
		return false
	_spawn_crisis_event()
	return true


# --- internals ---

static func _has_pending_crisis() -> bool:
	for ev in GameState.pending_events:
		if String(ev.get("type", "")) == "crisis":
			return true
	return false


static func _spawn_crisis_event() -> void:
	GameState._events_counter += 1
	var abs_money: int = int(absf(GameState.money))
	var has_project: bool = GameState.has_active_project()
	var has_team: bool = not GameState.team.is_empty()
	# P7-нарратив: тёплый тон в кризисе (manifesto §6: «не удар по слабому»,
	# а кризис — момент, когда игрок слабый). Текст и summary вариантов
	# берутся из data/event_flavor.json с fallback на in-code default.
	var summary: String = "КРИЗИС. Касса в минусе на $ %d. Это не конец — это узел. У вас есть выбор, и каждый из них — не катастрофа." % abs_money
	var opt_layoff: String = "Уволили звезду команды — payroll упал, проект просел."
	var opt_sell: String = "Проект продан за половину ожидаемой выручки."
	var opt_investor: String = "Инвестор дал денег, но репутация упала."
	var opt_endure: String = "Команда продолжит работать, но мораль падает каждую неделю."
	var flavor_root: Dictionary = ContentLoader.get_event_flavor("crisis")
	if not flavor_root.is_empty():
		var raw_summary: String = String(flavor_root.get("summary", summary))
		summary = raw_summary.replace("{abs_money}", str(abs_money))
		var fopts: Dictionary = flavor_root.get("options", {})
		opt_layoff = String(fopts.get("layoff", opt_layoff))
		opt_sell = String(fopts.get("sell_project", opt_sell))
		opt_investor = String(fopts.get("investor", opt_investor))
		opt_endure = String(fopts.get("endure", opt_endure))
	var options: Array = [
		{
			"key": "layoff",
			"label": "Уволить сотрудника",
			"summary": opt_layoff,
			"enabled": has_team and GameState.team.size() >= 1,
		},
		{
			"key": "sell_project",
			"label": "Продать незавершённый проект",
			"summary": opt_sell,
			"enabled": has_project,
		},
		{
			"key": "investor",
			"label": "Найти инвестора",
			"summary": opt_investor,
			"enabled": true,
		},
		{
			"key": "endure",
			"label": "Терпеть",
			"summary": opt_endure,
			"enabled": true,
		},
	]
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "crisis",
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + CRISIS_DEADLINE_WEEKS,
		"summary": summary,
		"options": options,
		"default": "endure",
		"abs_money": abs_money,
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": "crisis",
		"summary": ev.summary,
	})
	GameState.life_event_pending.emit(ev)


# Точка входа из EventsManager._apply_choice (ветка "crisis").
# Для layoff игрок должен сам выбрать кого; UI открывает sub-modal и зовёт
# apply_layoff(emp_id). На headless'е default => endure (по полю default).
static func apply_choice(ev: Dictionary, choice_key: String) -> void:
	# Фиксируем «КРИЗИС был» для cooldown.
	GameState.last_crisis_week = TimeManager.current_week
	# Любой активный выбор кроме endure отменяет ранее установленный endure-флаг.
	# Семантика: «игрок решил действовать, мораль больше не падает за пассивность».
	if choice_key != "endure":
		GameState.crisis_endure_active = false
	match choice_key:
		"layoff":
			# Headless резолвится напрямую: выбираем самого дорогого.
			# UI на live-игре открывает sub-modal до resolve — там зовётся
			# apply_layoff(emp_id) явно. Если sub-modal не открыт, fallback —
			# увольняем самого дорогого (так же как unpaid_wages, но через crisis).
			var victim: Employee = TeamManager.most_expensive_employee(GameState.team)
			if victim != null:
				apply_layoff(victim.id)
		"sell_project":
			_apply_sell_project()
		"investor":
			_apply_investor()
		"endure", _:
			GameState.crisis_endure_active = true


# Уволить выбранного сотрудника как реакция на КРИЗИС.
# Public — UI sub-modal зовёт это после выбора игрока.
static func apply_layoff(employee_id: String) -> void:
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return
	# Прогресс активного проекта −15% по всем стадиям (мягче чем departure shock,
	# который уже работает на DEPARTURE_PROJECT_PROGRESS_LOSS = 0.15 — совпадает,
	# но идёт через remove_employee. Здесь мы делаем то же самое без двойного
	# учёта: remove_employee сам вызовет _apply_departure_shock с reason "layoff_crisis").
	GameState.remove_employee(emp.id, "layoff_crisis")
	# Дополнительные штрафы поверх (departure shock уже снизил мораль команды на 10,
	# тут добавляем только репутацию + greed).
	ReputationManager.apply_change(-LAYOFF_REPUTATION_PENALTY, "layoff во время КРИЗИС'а")
	MoralityTracker.record(LAYOFF_GREED, "layoff_crisis: уволили %s" % emp.employee_name)


static func _apply_sell_project() -> void:
	if not GameState.has_active_project():
		# Опция была disabled, но на всякий случай — на endure.
		GameState.crisis_endure_active = true
		return
	var project: Project = GameState.current_project
	var revenue: float = SalesManager.compute_revenue(project, SELL_PROJECT_RATING_ESTIMATE)
	var payout: float = revenue * SELL_REVENUE_FACTOR
	GameState.add_money(payout)
	# Команда: −5 морали («зря работали»).
	for emp in GameState.team:
		MoraleManager.apply_change(emp, -SELL_TEAM_MORALE_PENALTY, "продали наш проект")
	# Репутация −10.
	ReputationManager.apply_change(-SELL_REPUTATION_PENALTY, "бросили проект «%s»" % project.title)
	# Журналим в event_log + reset проекта.
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "project_cancelled",
		"project_title": project.title,
		"payout": payout,
		"reason": "crisis_sell",
	})
	GameState.current_project = null
	GameState.hype = 0.0  # хайп тухнет с отменённым проектом
	GameState.team_changed.emit()  # UI обновит панели


static func _apply_investor() -> void:
	var amount: int = GameState.events_rng.randi_range(INVESTOR_MIN_AMOUNT, INVESTOR_MAX_AMOUNT)
	GameState.add_money(float(amount))
	ReputationManager.apply_change(-INVESTOR_REPUTATION_PENALTY, "взяли инвестора в кризисе")
	MoralityTracker.record(INVESTOR_GREED, "crisis_investor: взяли %d$" % amount)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "crisis_investor",
		"amount": amount,
		"reputation_penalty": INVESTOR_REPUTATION_PENALTY,
		"greed_added": INVESTOR_GREED,
	})
