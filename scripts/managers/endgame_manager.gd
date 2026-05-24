class_name EndgameManager
extends RefCounted

# Эндгейм-режим (рубеж 6 Фазы 1). Пост-кампанийный режим повышенных ставок.
# Карта механик, раздел 2 — атом «Эндгейм»; раздел 4 — ось «богатство → давление».
#
# Структура (по решениям PO рубежа 6):
#   A) Переход в эндгейм автоматический при наступлении ENDGAME_START_YEAR (1996).
#   B) Событие campaign_complete через pending_events.
#   C) pressure_level 0..4 от money/reputation/fanbase, пересчёт каждые 26 недель.
#   D) В эндгейме escalation повышен, кулдаун впрысков сокращён, больше кризисов.
#   E-G) 3 петли: prestige-очки (счётчик прогресса), 5 эндгейм-целей, эндгейм-вызовы.

const ENDGAME_START_YEAR: int = 1996
const PRESSURE_RECHECK_WEEKS: int = 26

# Pressure thresholds (решение C).
const PRESSURE_MONEY_TIER_1: float = 500_000.0
const PRESSURE_MONEY_TIER_2: float = 2_000_000.0
const PRESSURE_REPUTATION_TIER: float = 80.0
const PRESSURE_FANBASE_TIER: float = 1000.0

# Эндгейм-цели (решение F).
const GOAL_HALL_OF_FAME_COUNT: int = 5
const GOAL_HALL_OF_FAME_RATING: int = 90
const GOAL_FRANCHISE_PARTS: int = 5
const GOAL_FRANCHISE_WEIGHT: float = 80.0
const GOAL_TYCOON_MONEY: float = 5_000_000.0
const GOAL_CULT_FANBASE: float = 2000.0
const GOAL_REMASTER_RATING: int = 90

const GOAL_PRESTIGE_AWARD: int = 15
const PRESTIGE_GREAT_RELEASE: int = 5    # rating ≥ 85
const PRESTIGE_LEGENDARY_RELEASE: int = 10  # rating ≥ 95
const PRESTIGE_REMASTER: int = 5

const GOAL_IDS: Array[String] = ["hall_of_fame", "franchise_grand", "tycoon", "cult", "epochal_remaster"]


# --- переход ---

# Зовётся из GameState._on_week_tick: если кампания должна закончиться, создаём
# событие перехода (один раз).
static func maybe_trigger_endgame() -> void:
	if GameState.endgame_active:
		return
	if GameState.endgame_offered:
		return
	if TimeManager.get_year() < ENDGAME_START_YEAR:
		return
	# Создаём campaign_complete событие.
	GameState._events_counter += 1
	# Тёплый итог кампании — не отчётность, а зарисовка.
	var summary: String = "Кампания подошла к концу. %d г., %d релизов за плечами, репутация %.0f, фанбаза %.0f, %d франшиз, в кассе %.0f$. Это не конец — это переход в режим повышенных ставок: вас знают, и теперь индустрия будет проверять, что вы с этим сделаете." % [
		TimeManager.get_year(),
		GameState.released_games.size(),
		GameState.reputation,
		GameState.fanbase,
		GameState.franchises.size(),
		GameState.money,
	]
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "campaign_complete",
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + 12,
		"summary": summary,
		"options": [
			{"key": "begin", "label": "Войти в эндгейм", "summary": "Студия вступает в пост-кампанийный режим повышенных ставок."},
		],
		"default": "begin",
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": "campaign_complete",
		"summary": summary,
	})
	GameState.life_event_pending.emit(ev)
	GameState.endgame_offered = true


# Применить выбор перехода.
static func apply_campaign_complete(_choice_key: String) -> void:
	GameState.endgame_active = true
	GameState.endgame_pressure = compute_pressure()
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "endgame_started",
		"pressure": GameState.endgame_pressure,
	})
	GameState.endgame_started.emit(GameState.endgame_pressure)


# --- давление ---

static func compute_pressure() -> int:
	var p: int = 0
	if GameState.money >= PRESSURE_MONEY_TIER_1: p += 1
	if GameState.money >= PRESSURE_MONEY_TIER_2: p += 1
	if GameState.reputation >= PRESSURE_REPUTATION_TIER: p += 1
	if GameState.fanbase >= PRESSURE_FANBASE_TIER: p += 1
	return clampi(p, 0, 4)


# Пересчёт давления раз в PRESSURE_RECHECK_WEEKS недель в эндгейме.
static func maybe_recheck_pressure() -> void:
	if not GameState.endgame_active:
		return
	if GameState.endgame_last_pressure_check_week == 0:
		GameState.endgame_last_pressure_check_week = TimeManager.current_week
		return
	var weeks: int = TimeManager.current_week - GameState.endgame_last_pressure_check_week
	if weeks < PRESSURE_RECHECK_WEEKS:
		return
	GameState.endgame_last_pressure_check_week = TimeManager.current_week
	var before: int = GameState.endgame_pressure
	GameState.endgame_pressure = compute_pressure()
	if GameState.endgame_pressure != before:
		GameState.event_log.append({
			"week": TimeManager.current_week,
			"type": "endgame_pressure_change",
			"before": before,
			"after": GameState.endgame_pressure,
		})


# --- петли: prestige и цели ---

static func award_prestige(amount: int, reason: String) -> void:
	if amount <= 0:
		return
	GameState.prestige_points += amount
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "prestige_award",
		"amount": amount,
		"total": GameState.prestige_points,
		"reason": reason,
	})


# Эффект релиза на эндгейм-прогресс. Зовётся из ReleaseManager после release.
static func on_release(released_index: int) -> void:
	if not GameState.endgame_active:
		return
	if released_index < 0 or released_index >= GameState.released_games.size():
		return
	var rg: ReleasedGame = GameState.released_games[released_index]
	if rg.rating >= 95:
		award_prestige(PRESTIGE_LEGENDARY_RELEASE, "легендарный релиз rating=%d" % rg.rating)
	elif rg.rating >= 85:
		award_prestige(PRESTIGE_GREAT_RELEASE, "отличный релиз rating=%d" % rg.rating)
	check_goals()


# Эффект ремастера на эндгейм. Зовётся из RetroManager.
static func on_remaster(rg: ReleasedGame) -> void:
	if not GameState.endgame_active:
		return
	award_prestige(PRESTIGE_REMASTER, "ремастер «%s»" % rg.title)
	check_goals()


# Проверка целей — раз в неделю в эндгейме. Каждая цель срабатывает один раз.
# Ранний выход, если все 5 закрыты — иначе холостые проходы по релизам/франшизам
# каждый тик (правка из ревью рубежа 6).
static func check_goals() -> void:
	if not GameState.endgame_active:
		return
	if _all_goals_completed():
		return
	if not GameState.endgame_goals.get("hall_of_fame", false):
		if _count_releases_with_rating(GOAL_HALL_OF_FAME_RATING) >= GOAL_HALL_OF_FAME_COUNT:
			_complete_goal("hall_of_fame", "Зал славы. Пять игр от вашей студии, каждая — выше девяноста. Не каждый ремесленник доживает до этого.")
	if not GameState.endgame_goals.get("franchise_grand", false):
		if _has_grand_franchise():
			_complete_goal("franchise_grand", "Серия как имя. Пять игр одного мира — больше не «проект», а легенда индустрии.")
	if not GameState.endgame_goals.get("tycoon", false):
		if GameState.money >= GOAL_TYCOON_MONEY:
			_complete_goal("tycoon", "Магнат. Пять миллионов в банке. Деньги уже работают сами на себя, вы можете не работать. Но почему-то всё ещё работаете.")
	if not GameState.endgame_goals.get("cult", false):
		if GameState.fanbase >= GOAL_CULT_FANBASE:
			_complete_goal("cult", "Культ. Две тысячи человек по всему миру верят, что ваша студия — особенное. Они правы.")
	if not GameState.endgame_goals.get("epochal_remaster", false):
		if _has_epochal_remaster():
			_complete_goal("epochal_remaster", "Знамение эпохи. Старая игра вернулась — и оказалась лучше новых. Это редкость и удача.")


static func goals_summary() -> Array:
	var out: Array = []
	for id in GOAL_IDS:
		out.append({
			"id": id,
			"completed": bool(GameState.endgame_goals.get(id, false)),
		})
	return out


static func _all_goals_completed() -> bool:
	for id in GOAL_IDS:
		if not bool(GameState.endgame_goals.get(id, false)):
			return false
	return true


# --- internals ---

static func _complete_goal(goal_id: String, summary: String) -> void:
	GameState.endgame_goals[goal_id] = true
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "endgame_goal_completed",
		"goal_id": goal_id,
		"summary": summary,
	})
	award_prestige(GOAL_PRESTIGE_AWARD, "цель «%s»" % goal_id)
	GameState.endgame_goal_completed.emit(goal_id, summary)


static func _count_releases_with_rating(threshold: int) -> int:
	var n: int = 0
	for rg in GameState.released_games:
		if rg.rating >= threshold:
			n += 1
	return n


static func _has_grand_franchise() -> bool:
	for id in GameState.franchises.keys():
		var record: Dictionary = GameState.franchises[id]
		var parts: int = int(record.get("release_count", 0))
		if parts < GOAL_FRANCHISE_PARTS:
			continue
		if FranchiseManager.compute_weight(String(id)) >= GOAL_FRANCHISE_WEIGHT:
			return true
	return false


static func _has_epochal_remaster() -> bool:
	# Проходим event_log в поисках retro_release типа remaster, проверяем
	# rating оригинальной игры по released_index (надёжнее, чем по title —
	# два релиза могут совпадать по имени, особенно после франшиз).
	for entry in GameState.event_log:
		if String(entry.get("type", "")) != "retro_release":
			continue
		if String(entry.get("kind", "")) != "remaster":
			continue
		var idx: int = int(entry.get("released_index", -1))
		if idx < 0 or idx >= GameState.released_games.size():
			continue
		if GameState.released_games[idx].rating >= GOAL_REMASTER_RATING:
			return true
	return false
