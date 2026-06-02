class_name CrisisManager
extends RefCounted

# Soft bankruptcy. Triggers when money < 0 after a payroll tick, gated by an
# 8-week cooldown since the last crisis. A "crisis" event enters the regular
# pending_events pipeline with four options:
#   - layoff       — fire someone (UI shows a sub-modal to pick whom).
#   - sell_project — sell the in-progress project for half its expected revenue.
#   - investor     — money in exchange for reputation + greed (a road to the
#                    negative finale).
#   - endure       — wait it out (morale drops weekly; default if the player
#                    doesn't choose in time).
#
# Reuses EventModal via events_manager.resolve — the UI just tints it magenta.

const COOLDOWN_WEEKS: int = 8
const CRISIS_DEADLINE_WEEKS: int = 2

# Minimum weeks in the red before a crisis modal can spawn. A single-week dip
# (cash dropped below payroll the week before a release lands) shouldn't fire
# the full modal. Two weeks gives the player the modal before the team starts
# leaving over unpaid wages (UNPAID_WAGES_THRESHOLD), with enough room to pick
# "investor" or "sell project".
const MIN_RED_WEEKS_FOR_CRISIS: int = 2

# Weights / penalties per option.
const LAYOFF_PROJECT_PROGRESS_LOSS: float = 0.15  # matches departure shock
const LAYOFF_TEAM_MORALE_PENALTY: float = 10.0    # softer than a voluntary quit (20.0)
const LAYOFF_REPUTATION_PENALTY: float = 5.0      # "studio is an unreliable employer"
const LAYOFF_GREED: int = 2                       # MoralityTracker.WEIGHT_LAYOFF

const SELL_REVENUE_FACTOR: float = 0.5            # half of expected revenue
const SELL_PROJECT_RATING_ESTIMATE: int = 50      # rough rating for an unfinished game
const SELL_REPUTATION_PENALTY: float = 10.0       # for abandoning the project
const SELL_TEAM_MORALE_PENALTY: float = 5.0       # "all that work for nothing"

const INVESTOR_MIN_AMOUNT: int = 10000
const INVESTOR_MAX_AMOUNT: int = 15000
# Investor must hit reputation hard right now, not only via greed -> negative
# finale. 12 is the balance between "feels empty" and "cascades into collapse".
const INVESTOR_REPUTATION_PENALTY: float = 12.0
const INVESTOR_GREED: int = 5                     # the main road to the negative finale

# Endure morale tick. Calibrated to 2.5: morale 50 -> 0 in ~20 weeks — visible
# decay without a catastrophic cascade alongside UNPAID_WAGES_THRESHOLD.
const ENDURE_MORALE_PENALTY: float = 2.5

# Weeks of unpaid wages before the most expensive employee leaves. 14 weeks
# (~3 months) gives the player room for ~1.5 crisis modals with cooldown=8
# and time to ship a second project — matches the "careful play survives"
# design goal.
const UNPAID_WAGES_THRESHOLD: int = 14


# Spawn a crisis event. Called from GameState._on_week_tick after payroll.
# Preconditions: money < 0, cooldown elapsed, no crisis already pending.
static func maybe_spawn_crisis() -> bool:
	if GameState.money >= 0.0:
		return false
	# Short dips don't trigger the modal — need a sustained run in the red.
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
	# Warm tone — a crisis is the moment the player is weak. Summary/options
	# come from data/event_flavor.json with the in-code defaults as fallback.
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


# Entry point from EventsManager._apply_choice ("crisis" branch).
# For "layoff" the UI opens a sub-modal so the player picks the victim and then
# calls apply_layoff(emp_id) explicitly. Headless falls back to the default
# below (most expensive employee).
static func apply_choice(ev: Dictionary, choice_key: String) -> void:
	# Mark the crisis week for the cooldown.
	GameState.last_crisis_week = TimeManager.current_week
	# Any active choice clears the endure flag — "player decided to act, morale
	# stops bleeding from passivity".
	if choice_key != "endure":
		GameState.crisis_endure_active = false
	match choice_key:
		"layoff":
			# Headless path — pick the most expensive automatically. UI opens
			# the sub-modal before resolve and calls apply_layoff explicitly.
			# When the sub-modal isn't open we fall back to firing the most
			# expensive employee (same path as unpaid_wages, but flagged crisis).
			var victim: Employee = TeamManager.most_expensive_employee(GameState.team)
			if victim != null:
				apply_layoff(victim.id)
		"sell_project":
			_apply_sell_project()
		"investor":
			_apply_investor()
		"endure", _:
			GameState.crisis_endure_active = true


# Fire the chosen employee as the crisis response. Public — the UI sub-modal
# calls this after the player picks.
static func apply_layoff(employee_id: String) -> void:
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return
	# remove_employee already runs _apply_departure_shock (project progress
	# −15%, team morale −10) tagged with reason "layoff_crisis"; we only add
	# the extra reputation hit and greed here to avoid double-counting.
	GameState.remove_employee(emp.id, "layoff_crisis")
	ReputationManager.apply_change(-LAYOFF_REPUTATION_PENALTY, "layoff во время КРИЗИС'а")
	MoralityTracker.record(LAYOFF_GREED, "layoff_crisis: уволили %s" % emp.employee_name)


static func _apply_sell_project() -> void:
	if not GameState.has_active_project():
		# Option was disabled, but guard anyway — fall back to endure.
		GameState.crisis_endure_active = true
		return
	var project: Project = GameState.current_project
	var revenue: float = SalesManager.compute_revenue(project, SELL_PROJECT_RATING_ESTIMATE)
	var payout: float = revenue * SELL_REVENUE_FACTOR
	GameState.add_money(payout)
	# Team morale hit — "all that work for nothing".
	for emp in GameState.team:
		MoraleManager.apply_change(emp, -SELL_TEAM_MORALE_PENALTY, "продали наш проект")
	ReputationManager.apply_change(-SELL_REPUTATION_PENALTY, "бросили проект «%s»" % project.title)
	# Log to event_log and reset the project state.
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "project_cancelled",
		"project_title": project.title,
		"payout": payout,
		"reason": "crisis_sell",
	})
	GameState.current_project = null
	GameState.hype = 0.0  # hype dies with the cancelled project
	GameState.team_changed.emit()  # UI refreshes its panels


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
