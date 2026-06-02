class_name EconomyForecast
extends RefCounted

# Pre-action economy forecast. Static helper (no Node, no autoload). Gives the
# UI a rough duration and cost estimate without touching DevelopmentSim, which
# advances tick-by-tick rather than predicting.
#
# The UI never sees formulas — it calls predict_project(team, focus_weights,
# genre_id) and gets back {weeks, cost, cash_ratio, status, ...}.
#
# Rough formulas (rounded to human numbers):
#   weeks  = max over stages of (1.0 / rate_per_tick at that stage)
#   cost   = weeks × weekly_payroll + PROJECT_START_COST
#   ratio  = money / cost
#   status = "safe" / "tight" / "shortfall" by ratio

const BASE_RATE: float = DevelopmentSim.BASE_RATE
const RATE_PER_SKILL: float = DevelopmentSim.RATE_PER_SKILL
const MIN_FOCUS_FRACTION: float = DevelopmentSim.MIN_FOCUS_FRACTION
const STAGES_COUNT: int = DevelopmentSim.STAGES_COUNT
const STAGES: Array[String] = DevelopmentSim.STAGES

const SAFE_CASH_RATIO: float = 1.5      # money / cost >= 1.5 -> "comfortably enough"
const TIGHT_CASH_RATIO: float = 1.0     # 1.0 <= ratio < 1.5 -> "tight but enough"

# --- Main entry ---

# Project forecast for a given team / focus / genre.
# focus_weights is Dictionary[stage -> 0..1], un-normalized (UI passes the raw
# slider values). Normalized internally the same way as Project._normalize_focus.
# Returns:
#   { "weeks": int, "cost": int, "payroll_weekly": int,
#     "cash_ratio": float, "status": String, "start_cost": int }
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


# How many weeks the current money covers at the given payroll.
# Empty team (payroll == 0) -> "infinite" (999). Non-positive money -> 0.
static func runway(money: float, weekly_payroll: float) -> int:
	if weekly_payroll <= 0.0:
		return 999
	if money <= 0.0:
		return 0
	return int(floor(money / weekly_payroll))


# Project duration forecast in weeks. The slowest stage decides completion;
# with equal skills + equal focus every stage finishes in lockstep, with a skew
# the weakest stage drags the rest. morale_mult is ignored (rarely ±0.1, not
# material for a forecast).
static func predict_project_weeks(team: Array[Employee], focus_weights: Dictionary, _genre_id: String) -> int:
	var normalized: Dictionary = _normalize_focus(focus_weights)
	var tech_speed: float = UpgradesManager.tech_speed_mult()
	# Mirror DevelopmentSim's era pace scaling so the forecast stays honest in
	# later eras. Without this the player sees "8 weeks" in 2010 while the
	# actual sim takes 64 — UI would lie.
	var era_mult: float = DevelopmentSim.current_era_dev_multiplier()
	var max_weeks: float = 0.0
	for stage in STAGES:
		var weight: float = float(normalized.get(stage, 1.0 / float(STAGES_COUNT)))
		var focus_share: float = max(MIN_FOCUS_FRACTION, weight * float(STAGES_COUNT))
		var team_skill: float = TeamManager.team_skill_sum(team, stage)
		var effective: float = team_skill * focus_share
		var rate: float = (BASE_RATE + effective * RATE_PER_SKILL) * tech_speed / era_mult
		if rate <= 0.0:
			return 999  # divide-by-zero guard; shouldn't happen in practice
		var weeks_for_stage: float = 1.0 / rate
		if weeks_for_stage > max_weeks:
			max_weeks = weeks_for_stage
	return _round_to_human(max_weeks)


# Total project cost (payroll × weeks + start_cost) for the budget UI.
static func predict_total_cost(team: Array[Employee], focus_weights: Dictionary, genre_id: String) -> int:
	var weeks: int = predict_project_weeks(team, focus_weights, genre_id)
	var payroll: float = TeamManager.weekly_payroll(team)
	var start_cost: float = ProjectManager.PROJECT_START_COST
	return int(round(payroll * float(weeks) + start_cost))


# Affordability bucket by cash_ratio. UI uses it for the status line colour.
#   "safe"      — comfortably enough (lime)
#   "tight"     — tight but enough (mustard)
#   "shortfall" — won't cover the cost (magenta)
static func affordability(cash_ratio: float) -> String:
	if cash_ratio >= SAFE_CASH_RATIO:
		return "safe"
	if cash_ratio >= TIGHT_CASH_RATIO:
		return "tight"
	return "shortfall"


# In-flight forecast for a project already in development. Returns remaining
# weeks plus expected total cost, accounting for what's already been spent.
# weeks_in_dev is read from the Project itself.
static func predict_remaining(project: Project, team: Array[Employee]) -> Dictionary:
	if project == null:
		return {}
	var payroll: float = TeamManager.weekly_payroll(team)
	# Remaining progress: 1.0 - min(progress across stages). Min because the
	# slowest stage decides completion.
	var min_progress: float = 1.0
	for stage in STAGES:
		var p: float = float(project.progress.get(stage, 0.0))
		if p < min_progress:
			min_progress = p
	var remaining_fraction: float = max(0.0, 1.0 - min_progress)
	# Remaining weeks = forecast × remaining_fraction.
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


# Rough expected revenue range from selling the future game. Used in the
# budget card so the player sees potential return alongside cost.
#   estimated ≈ audience(console) * 0.4 * PRICE_PER_COPY * genre_bias(console, genre)
#   low  = int(estimated * 0.7)
#   high = int(estimated * 1.3)
# Rounded via _round_money_human. Returns {} when console/genre are empty (UI
# then shows "—").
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
	# Baseline assumes rating_factor=0.4 (~rating 58/100): "average release,
	# no hype, no fanbase".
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


# Round money to "human thousands":
#  < 1k    -> to 100
#  < 10k   -> to 500
#  < 100k  -> to 1000
#  >= 100k -> to 10000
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


# Hire-effect forecast for the Hire button tooltip. Returns payroll before/after,
# a word characterisation of the growth ("small" / "noticeable" / "doubles"),
# and runway before/after.
static func predict_hire_effect(candidate: Dictionary, team: Array[Employee]) -> Dictionary:
	var payroll_before: float = TeamManager.weekly_payroll(team)
	var candidate_salary: float = float(candidate.get("salary", 0.0))
	var payroll_after: float = payroll_before + candidate_salary
	var hire_cost: float = HiringManager.hire_cost(candidate)
	# Money AFTER the signing bonus is deducted.
	var money_after: float = GameState.money - hire_cost
	var runway_before: int = runway(GameState.money, payroll_before)
	var runway_after: int = runway(money_after, payroll_after)
	# Word for the payroll growth size.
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


# Round to human numbers — no "13.7 weeks" in the UI.
#   < 8  -> to 1; < 20 -> to 2; >= 20 -> to 4.
static func _round_to_human(weeks: float) -> int:
	if weeks <= 0.0:
		return 0
	if weeks < 8.0:
		return int(round(weeks))
	if weeks < 20.0:
		return int(round(weeks / 2.0)) * 2
	return int(round(weeks / 4.0)) * 4


# Divide-by-zero guard (empty team -> no cost -> ratio is "infinite").
static func _safe_ratio(money: float, cost: float) -> float:
	if cost <= 0.0:
		return 999.0
	return money / cost
