class_name DirectorManager
extends RefCounted

# AI Director / pace storyteller. Reads the play state (tension_score) and
# injects events to keep the rhythm: crises for a coasting player, chances for
# one in trouble, alternating in the middle.
#
# Visible in the logs but invisible to the player — every injection arrives as
# a regular pending_events branch, so it doesn't feel like rails.
#
# Tuning:
#   - tension_score 0..100 with breakdown components.
#   - tick every 13 weeks (one quarter).
#   - 26-week cooldown between injections (13 in the endgame).
#   - 6 event types (3 crises + 3 chances).
#   - escalation_level 0..3 scales effect magnitudes.

const TICK_INTERVAL_WEEKS: int = 13
const EVENT_COOLDOWN_WEEKS: int = 26
const EVENT_COOLDOWN_WEEKS_ENDGAME: int = 13  # endgame: injections more often
const MONEY_HISTORY_SIZE: int = 8

const TENSION_BASELINE: float = 50.0
const TENSION_CALM_THRESHOLD: float = 35.0      # below -> coasting
const TENSION_TENSE_THRESHOLD: float = 65.0     # above -> in trouble

# Tension component weights (+/-).
const MONEY_TREND_WEIGHT: float = 15.0
const RECENT_RATINGS_WEIGHT: float = 15.0
const CEILINGS_WEIGHT: float = -10.0            # hit progression ceilings -> coast
const CONFLICT_WEIGHT: float = 5.0
const CONFLICT_CAP: float = 15.0
const PENDING_WEIGHT: float = 3.0
const PENDING_CAP: float = 10.0
const IDLE_QUARTER_WEIGHT: float = -5.0
const IDLE_CAP: float = -20.0

# Money-trend thresholds (delta money over MONEY_HISTORY_SIZE weeks).
const MONEY_TREND_POSITIVE: float = 50000.0     # rising -> -tension
const MONEY_TREND_NEGATIVE: float = -50000.0    # falling -> +tension

# Recent ratings thresholds.
const RATING_GOOD: float = 75.0
const RATING_BAD: float = 45.0


# --- Main director loop ---

# Called from GameState._on_week_tick every week. Self-gates whether it actually
# runs based on TICK_INTERVAL_WEEKS.
static func maybe_tick() -> void:
	var weeks_since_tick: int = TimeManager.current_week - GameState.last_director_tick_week
	if weeks_since_tick < TICK_INTERVAL_WEEKS:
		return
	GameState.last_director_tick_week = TimeManager.current_week
	_perform_tick()


# --- State read ---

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


# Escalation level 0..3 by year. Late-game raises the stakes; endgame adds
# pressure_level on top, capped at 3.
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


# Injection cooldown. Shorter in the endgame — events more often, higher stakes.
static func current_event_cooldown() -> int:
	if GameState.endgame_active:
		return EVENT_COOLDOWN_WEEKS_ENDGAME
	return EVENT_COOLDOWN_WEEKS


# --- Tension components ---

static func _money_trend_component() -> float:
	var history: Array = GameState.money_history
	if history.size() < MONEY_HISTORY_SIZE:
		return 0.0
	var first: float = float(history[0])
	var last: float = float(history[history.size() - 1])
	var delta: float = last - first
	# >= POSITIVE -> -WEIGHT, <= NEGATIVE -> +WEIGHT, in between scales linearly.
	if delta >= MONEY_TREND_POSITIVE:
		return -MONEY_TREND_WEIGHT
	if delta <= MONEY_TREND_NEGATIVE:
		return MONEY_TREND_WEIGHT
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
	# Linear interpolation between thresholds.
	var mid: float = (RATING_GOOD + RATING_BAD) / 2.0
	if avg >= mid:
		return -RECENT_RATINGS_WEIGHT * ((avg - mid) / (RATING_GOOD - mid))
	return RECENT_RATINGS_WEIGHT * ((mid - avg) / (mid - RATING_BAD))


static func _ceilings_component() -> float:
	# "Hit the ceiling": tech_level >= era baseline AND every unlock owned.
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
		return 0.0  # nothing injected yet — don't count idle time
	var weeks_idle: int = TimeManager.current_week - GameState.last_director_event_week
	if weeks_idle < TimeManager.WEEKS_PER_YEAR:
		return 0.0
	var quarters_extra: int = int((weeks_idle - TimeManager.WEEKS_PER_YEAR) / 13)
	return clampf(float(quarters_extra) * IDLE_QUARTER_WEIGHT, IDLE_CAP, 0.0)


# --- Internal injection loop ---

static func _perform_tick() -> void:
	var state: Dictionary = read_state()
	# Log state for transparency (not shown to the player).
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "director_tick",
		"tension": state.tension,
		"category": state.category,
		"escalation": state.escalation,
		"components": state.components,
	})
	# Cooldown between injections (shorter in the endgame).
	if GameState.last_director_event_week > 0:
		var weeks_since_event: int = TimeManager.current_week - GameState.last_director_event_week
		if weeks_since_event < current_event_cooldown():
			return
	# Don't inject if the queue is already piled up (player is struggling).
	if GameState.pending_events.size() >= 3:
		return
	# Pick which event type to inject.
	var event_type: String = _choose_event_type(state)
	if event_type == "":
		return
	# Delegate spawn to the matching DirectorEvents method.
	DirectorEvents.spawn(event_type, state.escalation)
	GameState.last_director_event_week = TimeManager.current_week


static func _choose_event_type(state: Dictionary) -> String:
	# Coasting -> crisis. In trouble -> chance. Middle -> usually skip, sometimes
	# a mild mix. Endgame skews toward crises with fewer skips: stakes are higher.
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
			# Normal: 30% neutral mix. Endgame: 60%, half of which are crises.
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
