class_name DirectorManager
extends RefCounted

# «Режиссёр темпа» / AI Storyteller (карта механик, раздел 4 — оси регулирования).
# Рубеж 5 Фазы 1. Дирижёр читает состояние партии (tension_score) и впрыскивает
# события, чтобы держать ритм: коастящему — кризис, тонущему — шанс, чередовать.
#
# **Прозрачно для нас (логи), невидимо для игрока** (UI не показывает tension).
# Каждое впрыснутое событие приходит как обычная развилка через pending_events —
# игрок не должен чувствовать «рельсы».
#
# Решения PO (рубеж 5, вопросы A-J):
#   A: единый tension_score 0..100 с breakdown.
#   B: тик раз в 13 недель (квартал).
#   C: кулдаун между впрысками — 26 недель.
#   D: 6 типов событий (3 кризиса + 3 шанса).
#   E: escalation_level 0..3, масштабирует эффекты.

const TICK_INTERVAL_WEEKS: int = 13
const EVENT_COOLDOWN_WEEKS: int = 26
const EVENT_COOLDOWN_WEEKS_ENDGAME: int = 13  # эндгейм: впрыски чаще (рубеж 6, D)
const MONEY_HISTORY_SIZE: int = 8

const TENSION_BASELINE: float = 50.0
const TENSION_CALM_THRESHOLD: float = 35.0      # ниже → коастит
const TENSION_TENSE_THRESHOLD: float = 65.0     # выше → в беде

# Веса компонентов tension (в баллах, +/-).
const MONEY_TREND_WEIGHT: float = 15.0
const RECENT_RATINGS_WEIGHT: float = 15.0
const CEILINGS_WEIGHT: float = -10.0            # уперлись в потолки → коаст
const CONFLICT_WEIGHT: float = 5.0
const CONFLICT_CAP: float = 15.0
const PENDING_WEIGHT: float = 3.0
const PENDING_CAP: float = 10.0
const IDLE_QUARTER_WEIGHT: float = -5.0
const IDLE_CAP: float = -20.0

# Пороги денежного тренда (delta money за MONEY_HISTORY_SIZE недель).
const MONEY_TREND_POSITIVE: float = 50000.0     # растёт → −tension
const MONEY_TREND_NEGATIVE: float = -50000.0    # падает → +tension

# Пороги недавних рейтингов.
const RATING_GOOD: float = 75.0
const RATING_BAD: float = 45.0


# --- главный цикл дирижёра ---

# Вызывается из GameState._on_week_tick каждую неделю.
# Сам решает, пора ли тикнуть.
static func maybe_tick() -> void:
	var weeks_since_tick: int = TimeManager.current_week - GameState.last_director_tick_week
	if weeks_since_tick < TICK_INTERVAL_WEEKS:
		return
	GameState.last_director_tick_week = TimeManager.current_week
	_perform_tick()


# --- чтение состояния ---

static func read_state() -> Dictionary:
	var money_trend: float = _money_trend_component()
	var recent_ratings: float = _recent_ratings_component()
	var ceilings: float = _ceilings_component()
	var conflicts: float = _conflicts_component()
	var pending: float = _pending_component()
	var idle_time: float = _idle_time_component()
	var tension: float = clampf(
		TENSION_BASELINE + money_trend + recent_ratings + ceilings + conflicts + pending + idle_time,
		0.0, 100.0,
	)
	return {
		"tension": tension,
		"category": categorize(tension),
		"escalation": escalation_level(),
		"components": {
			"money_trend": money_trend,
			"recent_ratings": recent_ratings,
			"ceilings": ceilings,
			"conflicts": conflicts,
			"pending": pending,
			"idle_time": idle_time,
		},
	}


static func categorize(tension: float) -> String:
	if tension < TENSION_CALM_THRESHOLD:
		return "coasting"
	if tension > TENSION_TENSE_THRESHOLD:
		return "in_trouble"
	return "in_order"


# Escalation level: 0..3 по году. Late-game поднимает ставки.
# В эндгейме (рубеж 6, D) дополнительно прибавляется pressure_level, cap 3.
static func escalation_level() -> int:
	var year_offset: int = TimeManager.get_year() - TimeManager.START_YEAR
	var base: int
	if year_offset < 3:
		base = 0
	elif year_offset < 7:
		base = 1
	elif year_offset < 11:
		base = 2
	else:
		base = 3
	if GameState.endgame_active:
		return clampi(base + GameState.endgame_pressure, 0, 3)
	return base


static func escalation_multiplier() -> float:
	return 1.0 + float(escalation_level()) * 0.5


# Кулдаун между впрысками — в эндгейме короче (события чаще, ставки выше).
static func current_event_cooldown() -> int:
	if GameState.endgame_active:
		return EVENT_COOLDOWN_WEEKS_ENDGAME
	return EVENT_COOLDOWN_WEEKS


# --- внутренние компоненты tension ---

static func _money_trend_component() -> float:
	var history: Array = GameState.money_history
	if history.size() < MONEY_HISTORY_SIZE:
		return 0.0
	var first: float = float(history[0])
	var last: float = float(history[history.size() - 1])
	var delta: float = last - first
	# Растут (>= POSITIVE) → −WEIGHT; падают (<= NEGATIVE) → +WEIGHT; промежуток — пропорция.
	if delta >= MONEY_TREND_POSITIVE:
		return -MONEY_TREND_WEIGHT
	if delta <= MONEY_TREND_NEGATIVE:
		return MONEY_TREND_WEIGHT
	# Линейная интерполяция между.
	if delta >= 0.0:
		return -MONEY_TREND_WEIGHT * (delta / MONEY_TREND_POSITIVE)
	return MONEY_TREND_WEIGHT * (delta / MONEY_TREND_NEGATIVE)


static func _recent_ratings_component() -> float:
	var games: Array = GameState.released_games
	if games.is_empty():
		return 0.0
	var n: int = min(3, games.size())
	var sum: float = 0.0
	for i in range(games.size() - n, games.size()):
		sum += float(games[i].rating)
	var avg: float = sum / float(n)
	if avg >= RATING_GOOD:
		return -RECENT_RATINGS_WEIGHT
	if avg <= RATING_BAD:
		return RECENT_RATINGS_WEIGHT
	# Линейная между порогами.
	var mid: float = (RATING_GOOD + RATING_BAD) / 2.0
	if avg >= mid:
		return -RECENT_RATINGS_WEIGHT * ((avg - mid) / (RATING_GOOD - mid))
	return RECENT_RATINGS_WEIGHT * ((mid - avg) / (mid - RATING_BAD))


static func _ceilings_component() -> float:
	# Уперлись в потолки: tech_level ≥ tech_baseline эпохи минус погрешность + все unlocks куплены.
	var tech_at_cap: bool = GameState.tech_level >= EraManager.tech_baseline_now() - 0.0001
	var all_unlocks_owned: bool = GameState.unlocks.size() >= UpgradesManager.unlocks_list().size()
	if tech_at_cap and all_unlocks_owned:
		return CEILINGS_WEIGHT
	return 0.0


static func _conflicts_component() -> float:
	var n: int = RelationshipsManager.active_conflicts(GameState.team).size()
	return clampf(float(n) * CONFLICT_WEIGHT, 0.0, CONFLICT_CAP)


static func _pending_component() -> float:
	var n: int = GameState.pending_events.size()
	return clampf(float(n) * PENDING_WEIGHT, 0.0, PENDING_CAP)


static func _idle_time_component() -> float:
	if GameState.last_director_event_week == 0:
		return 0.0  # ещё ни одного впрыска, не считаем простой
	var weeks_idle: int = TimeManager.current_week - GameState.last_director_event_week
	if weeks_idle < TimeManager.WEEKS_PER_YEAR:
		return 0.0
	var quarters_extra: int = int((weeks_idle - TimeManager.WEEKS_PER_YEAR) / 13)
	return clampf(float(quarters_extra) * IDLE_QUARTER_WEIGHT, IDLE_CAP, 0.0)


# --- внутренний цикл (блок 2 — впрыски) ---

static func _perform_tick() -> void:
	var state: Dictionary = read_state()
	# Лог состояния для нашей прозрачности (не для игрока).
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "director_tick",
		"tension": state.tension,
		"category": state.category,
		"escalation": state.escalation,
		"components": state.components,
	})
	# Кулдаун между впрысками (решение C, в эндгейме сокращён — рубеж 6).
	if GameState.last_director_event_week > 0:
		var weeks_since_event: int = TimeManager.current_week - GameState.last_director_event_week
		if weeks_since_event < current_event_cooldown():
			return
	# Не впрыскивать, если уже куча pending (игрок не справляется).
	if GameState.pending_events.size() >= 3:
		return
	# Решение: какой тип впрыснуть.
	var event_type: String = _choose_event_type(state)
	if event_type == "":
		return
	# Делегируем спавн соответствующему методу.
	DirectorEvents.spawn(event_type, state.escalation)
	GameState.last_director_event_week = TimeManager.current_week


static func _choose_event_type(state: Dictionary) -> String:
	# Коастящий — кризис. Тонущий — шанс. Средний — обычно пропуск, иногда лёгкое.
	# В эндгейме (рубеж 6, D) — чаще кризисы, реже пропуски: ставки повышены.
	var category: String = String(state.category)
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ 0xD1EC70 ^ TimeManager.current_week
	var crises: Array[String] = ["market_downturn", "lawsuit", "talent_poach"]
	var chances: Array[String] = ["angel_investor", "genre_hype_wave", "expo_opportunity"]
	var mix: Array[String] = ["genre_hype_wave", "expo_opportunity"]
	match category:
		"coasting":
			return crises[rng.randi() % crises.size()]
		"in_trouble":
			return chances[rng.randi() % chances.size()]
		"in_order":
			# В обычном режиме — 30% нейтральное; в эндгейме — 60% и из них половина кризисы.
			if GameState.endgame_active:
				var roll: float = rng.randf()
				if roll < 0.3:
					return crises[rng.randi() % crises.size()]
				if roll < 0.6:
					return mix[rng.randi() % mix.size()]
				return ""
			if rng.randf() < 0.3:
				return mix[rng.randi() % mix.size()]
			return ""
	return ""
