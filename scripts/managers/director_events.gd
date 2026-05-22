class_name DirectorEvents
extends RefCounted

# Палитра дирижёрских событий (рубеж 5 Фазы 1).
# 3 кризиса (для коастящих) + 3 шанса (для тонущих). Эффекты масштабируются
# через escalation_multiplier — late-game ставки выше.
#
# Все события приходят через тот же GameState.pending_events механизм,
# что и жизненные (рубеж 2) и ретро-бум (рубеж 4). Игрок не отличает их
# от «органичных» — F-решение PO о невидимом дирижёре.

# --- Кризисы ---
const MARKET_DOWNTURN_AUDIENCE_FACTOR: float = 0.7
const MARKET_DOWNTURN_DURATION_WEEKS: int = 26
const MARKET_DOWNTURN_INVEST_COST: float = 10000.0

const LAWSUIT_SETTLE_COST: float = 12000.0
const LAWSUIT_FIGHT_COST: float = 30000.0
const LAWSUIT_SETTLE_REPUTATION: float = -5.0

const TALENT_POACH_RETAIN_COST: float = 20000.0
const TALENT_POACH_RETAIN_MORALE: float = 30.0

# --- Шансы ---
const ANGEL_BIG_MONEY: float = 75000.0
const ANGEL_BIG_REPUTATION_PENALTY: float = -5.0
const ANGEL_SMALL_LOAN: float = 30000.0

const HYPE_WAVE_BOOST: float = 25.0
const HYPE_WAVE_REPUTATION_FALLBACK: float = 15.0

const EXPO_COST: float = 5000.0
const EXPO_HYPE_BOOST: float = 15.0

const DECISION_DEADLINE_WEEKS: int = 4


# Спавн события заданного типа. Эффекты числами уже учитывают escalation.
static func spawn(event_type: String, escalation: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ 0xD17EC7 ^ TimeManager.current_week
	var ev: Dictionary
	match event_type:
		"market_downturn": ev = _spawn_market_downturn(escalation)
		"lawsuit": ev = _spawn_lawsuit(escalation)
		"talent_poach": ev = _spawn_talent_poach(rng)
		"angel_investor": ev = _spawn_angel_investor(escalation)
		"genre_hype_wave": ev = _spawn_genre_hype_wave(rng)
		"expo_opportunity": ev = _spawn_expo_opportunity()
		_:
			return
	if ev.is_empty():
		return
	GameState._events_counter += 1
	ev["id"] = GameState._events_counter
	ev["director"] = true  # маркер «дирижёрское» для логов/AI/тестов
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": event_type,
		"director": true,
		"summary": ev.get("summary", ""),
	})
	GameState.life_event_pending.emit(ev)


# Диспатч в EventsManager._apply_choice — конкретные case для дирижёра.
static func apply_choice(ev: Dictionary, choice_key: String) -> void:
	match String(ev.get("type", "")):
		"market_downturn": _apply_market_downturn(ev, choice_key)
		"lawsuit": _apply_lawsuit(ev, choice_key)
		"talent_poach": _apply_talent_poach(ev, choice_key)
		"angel_investor": _apply_angel_investor(ev, choice_key)
		"genre_hype_wave": _apply_genre_hype_wave(ev, choice_key)
		"expo_opportunity": _apply_expo_opportunity(ev, choice_key)


# --- спавны (создание Dictionary события) ---

static func _spawn_market_downturn(escalation: int) -> Dictionary:
	var cost: float = MARKET_DOWNTURN_INVEST_COST * DirectorManager.escalation_multiplier()
	return {
		"type": "market_downturn",
		"escalation": escalation,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": "Рыночный спад: аудитория консолей сжимается ~30%% на полгода.",
		"options": [
			{"key": "invest_marketing", "label": "Усилить маркетинг (%.0f$, держим хайп)" % cost, "summary": "Студия удержала видимость в спад."},
			{"key": "adapt", "label": "Адаптироваться (бесплатно, переждать)", "summary": "Спад прошёл по студии без амортизации."},
		],
		"default": "adapt",
	}


static func _spawn_lawsuit(escalation: int) -> Dictionary:
	var settle: float = LAWSUIT_SETTLE_COST * DirectorManager.escalation_multiplier()
	var fight: float = LAWSUIT_FIGHT_COST * DirectorManager.escalation_multiplier()
	return {
		"type": "lawsuit",
		"escalation": escalation,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": "Иск к студии: требуют сатисфакции.",
		"options": [
			{"key": "settle", "label": "Урегулировать (%.0f$, −5 репутации)" % settle, "summary": "Студия откупилась — осадок остался."},
			{"key": "fight", "label": "Судиться (%.0f$, репутация цела)" % fight, "summary": "Студия отбилась через адвокатов — дорого."},
		],
		"default": "settle",
	}


static func _spawn_talent_poach(rng: RandomNumberGenerator) -> Dictionary:
	# Выбираем самого «сильного» сотрудника (max skill).
	if GameState.team.is_empty():
		return {}
	var best: Employee = null
	var best_skill: float = -1.0
	for emp in GameState.team:
		if not emp.is_available():
			continue
		var max_s: float = 0.0
		for s in ["design", "code", "art", "sound"]:
			max_s = max(max_s, emp.skill_for(s))
		if max_s > best_skill:
			best_skill = max_s
			best = emp
	if best == null:
		return {}
	var cost: float = TALENT_POACH_RETAIN_COST * DirectorManager.escalation_multiplier()
	return {
		"type": "talent_poach",
		"employee_id": best.id,
		"employee_name": best.employee_name,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": "Конкурент переманивает %s (топ-сотрудник)." % best.employee_name,
		"options": [
			{"key": "retain", "label": "Удержать бонусом (%.0f$, +%.0f морали)" % [cost, TALENT_POACH_RETAIN_MORALE], "summary": "%s остался." % best.employee_name},
			{"key": "let_go", "label": "Отпустить (минус сотрудник, удар по проекту)", "summary": "%s ушёл к конкурентам." % best.employee_name},
		],
		"default": "let_go",
	}


static func _spawn_angel_investor(escalation: int) -> Dictionary:
	var big: float = ANGEL_BIG_MONEY * DirectorManager.escalation_multiplier()
	var small: float = ANGEL_SMALL_LOAN * DirectorManager.escalation_multiplier()
	return {
		"type": "angel_investor",
		"escalation": escalation,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": "Ангел-инвестор предлагает помощь.",
		"options": [
			{"key": "accept_big", "label": "Принять долю (%.0f$, −5 репутации)" % big, "summary": "Инвестор взял долю в студии."},
			{"key": "small_loan", "label": "Скромный заём (%.0f$, без штрафа)" % small, "summary": "Помощь без долгосрочных обязательств."},
			{"key": "decline", "label": "Отказаться", "summary": "Студия осталась независимой."},
		],
		"default": "small_loan",
	}


static func _spawn_genre_hype_wave(rng: RandomNumberGenerator) -> Dictionary:
	# Случайный жанр.
	var genres: Array = ContentLoader.genre_ids()
	if genres.is_empty():
		return {}
	var hot_genre: String = String(genres[rng.randi() % genres.size()])
	var genre_name: String = String(ContentLoader.get_genre(hot_genre).get("name", hot_genre))
	return {
		"type": "genre_hype_wave",
		"hot_genre": hot_genre,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": "Хайп-волна на жанр «%s»." % genre_name,
		"options": [
			{"key": "ride", "label": "Поймать волну (+25 хайпа, если проект в жанре; иначе +15 репутации)", "summary": "Студия оседлала волну."},
			{"key": "skip", "label": "Пропустить", "summary": "Волна прошла мимо."},
		],
		"default": "ride",
	}


static func _spawn_expo_opportunity() -> Dictionary:
	var cost: float = EXPO_COST * DirectorManager.escalation_multiplier()
	return {
		"type": "expo_opportunity",
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": "Возможность представить проект на выставке.",
		"options": [
			{"key": "accept", "label": "Участвовать (%.0f$, +%.0f хайпа активному проекту)" % [cost, EXPO_HYPE_BOOST], "summary": "Выставка прошла удачно."},
			{"key": "skip", "label": "Пропустить", "summary": "Студия пропустила выставку."},
		],
		"default": "skip",
	}


# --- применение выборов ---

static func _apply_market_downturn(_ev: Dictionary, choice: String) -> void:
	if choice == "invest_marketing":
		GameState.spend_money(MARKET_DOWNTURN_INVEST_COST * DirectorManager.escalation_multiplier())
		if GameState.has_active_project():
			HypeManager.apply_franchise_bonus(15.0, "маркетинг в спад", 0.0)
	elif choice == "adapt":
		ReputationManager.apply_change(-1.0, "рыночный спад (адаптация)")


static func _apply_lawsuit(_ev: Dictionary, choice: String) -> void:
	if choice == "settle":
		GameState.spend_money(LAWSUIT_SETTLE_COST * DirectorManager.escalation_multiplier())
		ReputationManager.apply_change(LAWSUIT_SETTLE_REPUTATION, "иск — урегулирование")
	else:  # fight (или default settle, но default settle уже отработал)
		GameState.spend_money(LAWSUIT_FIGHT_COST * DirectorManager.escalation_multiplier())


static func _apply_talent_poach(ev: Dictionary, choice: String) -> void:
	var employee_id: String = String(ev.get("employee_id", ""))
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return
	if choice == "retain":
		GameState.spend_money(TALENT_POACH_RETAIN_COST * DirectorManager.escalation_multiplier())
		MoraleManager.apply_change(emp, TALENT_POACH_RETAIN_MORALE, "удержан против переманивания")
	else:  # let_go
		GameState.remove_employee(employee_id, "переманён конкурентом")


static func _apply_angel_investor(_ev: Dictionary, choice: String) -> void:
	match choice:
		"accept_big":
			GameState.add_money(ANGEL_BIG_MONEY * DirectorManager.escalation_multiplier())
			ReputationManager.apply_change(ANGEL_BIG_REPUTATION_PENALTY, "ангел получил долю")
		"small_loan":
			GameState.add_money(ANGEL_SMALL_LOAN * DirectorManager.escalation_multiplier())
		"decline":
			pass


static func _apply_genre_hype_wave(ev: Dictionary, choice: String) -> void:
	if choice != "ride":
		return
	var hot_genre: String = String(ev.get("hot_genre", ""))
	if GameState.has_active_project() and GameState.current_project.genre_id == hot_genre:
		HypeManager.apply_franchise_bonus(HYPE_WAVE_BOOST, "хайп-волна на %s" % hot_genre, 0.0)
	else:
		ReputationManager.apply_change(HYPE_WAVE_REPUTATION_FALLBACK, "хайп-волна на %s (без активного проекта в жанре)" % hot_genre)


static func _apply_expo_opportunity(_ev: Dictionary, choice: String) -> void:
	if choice != "accept":
		return
	if not GameState.has_active_project():
		return
	GameState.spend_money(EXPO_COST * DirectorManager.escalation_multiplier())
	HypeManager.apply_franchise_bonus(EXPO_HYPE_BOOST, "выставка", 0.0)
