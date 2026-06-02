class_name RetroManager
extends RefCounted

# Retro-boom events: an old game of the studio gets a nostalgia revival. Goes
# through the same pending_events pipeline as life events.
#
# Trigger (rolled once per year):
#   - game age >= MIN_AGE_YEARS,
#   - rating >= MIN_RATING_FOR_BOOM,
#   - no remaster yet,
#   - CHANCE_PER_YEAR probability.
#
# Options:
#   - "remaster":  revenue = audience × rating/100 × REVENUE_REMASTER_FACTOR,
#                  +REPUTATION_REMASTER reputation.
#   - "rerelease": modest, revenue × REVENUE_RERELEASE_FACTOR, +REPUTATION_RERELEASE.
#   - "ignore":    nothing happens (default if the player misses the deadline).

const MIN_AGE_YEARS: int = 20
const MIN_RATING_FOR_BOOM: int = 65
const CHANCE_PER_YEAR: float = 0.08
const DECISION_DEADLINE_WEEKS: int = 4

const REMASTER_COST: float = 10000.0
const RERELEASE_COST: float = 3000.0

# Multiplier on the "effective income" of audience × rating/100.
const REVENUE_REMASTER_FACTOR: float = 50.0
const REVENUE_RERELEASE_FACTOR: float = 20.0

const REPUTATION_REMASTER: float = 5.0
const REPUTATION_RERELEASE: float = 2.0
const FANBASE_REMASTER_GAIN: float = 100.0  # nostalgia brings back old fans
const FANBASE_RERELEASE_GAIN: float = 40.0

# Ignoring a wave is a cooldown, not a permanent flag — the same game can ride
# another wave later, but not every year.
const IGNORE_COOLDOWN_YEARS: int = 9

const RNG_OFFSET: int = 0xBA5EBA11


# Annual roll. Called from GameState on year change.
static func annual_check() -> void:
	if GameState.released_games.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ RNG_OFFSET ^ TimeManager.current_week
	var current_year: int = TimeManager.get_year()
	for i in GameState.released_games.size():
		var rg: ReleasedGame = GameState.released_games[i]
		if not _eligible(rg, current_year):
			continue
		if _has_pending_retro_for(i):
			continue
		if rng.randf() >= CHANCE_PER_YEAR:
			continue
		_spawn_event(i, rg)


# Apply the player's choice — called from EventsManager.resolve for retro_boom.
static func apply_choice(ev: Dictionary, choice_key: String) -> void:
	var released_index: int = int(ev.get("released_index", -1))
	if released_index < 0 or released_index >= GameState.released_games.size():
		return
	var rg: ReleasedGame = GameState.released_games[released_index]
	var audience: float = float(ContentLoader.get_console(rg.console_id).get("audience", 0.0))
	match choice_key:
		"remaster":
			GameState.spend_money(REMASTER_COST)
			var revenue: float = audience * float(rg.rating) / 100.0 * REVENUE_REMASTER_FACTOR
			GameState.add_money(revenue)
			ReputationManager.apply_change(REPUTATION_REMASTER, "ремастер «%s»" % rg.title)
			FanbaseManager.apply_remaster_gain(FANBASE_REMASTER_GAIN, "ремастер «%s»" % rg.title)
			rg.remaster_released = true
			_log_event(rg, "remaster", revenue)
			EndgameManager.on_remaster(rg)
		"rerelease":
			GameState.spend_money(RERELEASE_COST)
			var revenue: float = audience * float(rg.rating) / 100.0 * REVENUE_RERELEASE_FACTOR
			GameState.add_money(revenue)
			ReputationManager.apply_change(REPUTATION_RERELEASE, "скромный re-release «%s»" % rg.title)
			FanbaseManager.apply_remaster_gain(FANBASE_RERELEASE_GAIN, "re-release «%s»" % rg.title)
			rg.remaster_released = true
			_log_event(rg, "rerelease", revenue)
		"ignore", _:
			rg.retro_cooldown_until_week = TimeManager.current_week + IGNORE_COOLDOWN_YEARS * TimeManager.WEEKS_PER_YEAR
			GameState.event_log.append({
				"week": TimeManager.current_week,
				"type": "retro_ignored",
				"title": rg.title,
				"released_index": released_index,
				"cooldown_until_week": rg.retro_cooldown_until_week,
			})


# --- internals ---

static func _eligible(rg: ReleasedGame, current_year: int) -> bool:
	if rg.remaster_released:
		return false
	if rg.retro_cooldown_until_week > TimeManager.current_week:
		return false
	if rg.rating < MIN_RATING_FOR_BOOM:
		return false
	var release_year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	return (current_year - release_year) >= MIN_AGE_YEARS


static func _has_pending_retro_for(released_index: int) -> bool:
	for ev in GameState.pending_events:
		if String(ev.get("type", "")) == "retro_boom" and int(ev.get("released_index", -1)) == released_index:
			return true
	return false


static func _spawn_event(released_index: int, rg: ReleasedGame) -> void:
	GameState._events_counter += 1
	var age: int = TimeManager.get_year() - (TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR))
	# Flavor text with fallback. Variation index is the released_index, so a game
	# riding the wave a second time keeps the same voice.
	var summary: String = "Ретро-волна: «%s» (rating %d, выпущена ~%d лет назад) снова на слуху." % [rg.title, rg.rating, age]
	var opt_remaster: String = "Полноценный ремастер «%s» — большой всплеск." % rg.title
	var opt_rerelease: String = "Скромное переиздание «%s»." % rg.title
	var opt_ignore: String = "Не воспользовались ретро-волной «%s»." % rg.title
	var flavor_root: Dictionary = ContentLoader.get_event_flavor("retro_boom")
	if not flavor_root.is_empty():
		var variations: Array = flavor_root.get("variations", [])
		if variations.size() > 0:
			var idx: int = released_index % variations.size()
			var picked: Variant = variations[idx]
			if typeof(picked) == TYPE_DICTIONARY:
				summary = _fill_retro_placeholders(String(picked.get("summary", summary)), rg.title, age)
				var fopts: Dictionary = picked.get("options", {})
				opt_remaster = _fill_retro_placeholders(String(fopts.get("remaster", opt_remaster)), rg.title, age)
				opt_rerelease = _fill_retro_placeholders(String(fopts.get("rerelease", opt_rerelease)), rg.title, age)
				opt_ignore = _fill_retro_placeholders(String(fopts.get("ignore", opt_ignore)), rg.title, age)
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "retro_boom",
		"released_index": released_index,
		"title": rg.title,
		"original_rating": rg.rating,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": summary,
		"options": [
			{
				"key": "remaster",
				"label": "Ремастер (%.0f$, +%.0f репутации, +%.0f фанбазе)" % [REMASTER_COST, REPUTATION_REMASTER, FANBASE_REMASTER_GAIN],
				"summary": opt_remaster,
			},
			{
				"key": "rerelease",
				"label": "Скромный re-release (%.0f$, +%.0f репутации)" % [RERELEASE_COST, REPUTATION_RERELEASE],
				"summary": opt_rerelease,
			},
			{
				"key": "ignore",
				"label": "Пропустить волну",
				"summary": opt_ignore,
			},
		],
		"default": "ignore",
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": "retro_boom",
		"summary": ev.summary,
	})
	GameState.life_event_pending.emit(ev)


static func _fill_retro_placeholders(template: String, title: String, age: int) -> String:
	var out: String = template.replace("{title}", title)
	out = out.replace("{age}", str(age))
	return out


static func _log_event(rg: ReleasedGame, kind: String, revenue: float) -> void:
	# Store released_index explicitly — _has_epochal_remaster matches on title,
	# which would false-positive between two games sharing a name.
	var released_index: int = GameState.released_games.find(rg)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "retro_release",
		"title": rg.title,
		"kind": kind,
		"revenue": revenue,
		"released_index": released_index,
	})
