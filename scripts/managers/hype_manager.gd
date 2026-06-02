class_name HypeManager
extends RefCounted

# Hype, 0..100, resets to 0 after every release.
#   - Passive growth while developing: weekly += reputation/50.
#   - Optional marketing campaign: +MARKETING_HYPE_BOOST for MARKETING_COST.
#   - Sales impact: revenue *= 1 + hype/100 * HYPE_SALES_FACTOR.
#
# Hype-bubble is a critical mechanic and must be transparent — the player sees
# the risk before release:
#   - predicted_rating(project) projects current quality to 100% progress.
#   - risk_level(project) returns "safe" / "warning" / "bubble" based on the gap
#     between hype and predicted_rating.
#   - At release: if actual hype > actual rating + BUBBLE_DELTA the bubble pops
#     (−10 reputation, fanbase × 0.7).
#
# Every change is recorded in event_log.

const HYPE_MIN: float = 0.0
const HYPE_MAX: float = 100.0
const HYPE_SALES_FACTOR: float = 0.3            # revenue *= 1 + hype/100 * 0.3

const MARKETING_COST: float = 5000.0            # $5000 per marketing campaign
const MARKETING_HYPE_BOOST: float = 20.0

const BUBBLE_DELTA: int = 30                    # bubble if hype > rating + 30
const BUBBLE_REPUTATION_PENALTY: float = 10.0   # applied by ReputationManager
const BUBBLE_FANBASE_MULT: float = 0.7          # fanbase × 0.7 on a bubble

const RISK_WARNING_GAP: int = 15                # "⚠" marker when hype − predicted > 15
const RISK_BUBBLE_GAP: int = 30                 # real bubble threshold


# Passive hype growth during an active project. Called from GameState._on_week_tick
# while current_project is set.
static func weekly_accumulate() -> void:
	var factor: float = ReputationManager.hype_accumulation_factor()
	if factor <= 0.0:
		return
	_set_hype(GameState.hype + factor, "пассивный рост (репутация %.0f)" % GameState.reputation)


# Player buys a marketing campaign.
static func can_buy_marketing() -> bool:
	if not GameState.has_active_project():
		return false
	if GameState.hype >= HYPE_MAX:
		return false
	return GameState.money >= MARKETING_COST


static func buy_marketing() -> bool:
	if not can_buy_marketing():
		return false
	GameState.spend_money(MARKETING_COST)
	_set_hype(GameState.hype + MARKETING_HYPE_BOOST, "маркетинговая кампания")
	return true


# Projected rating from current quality (used to show bubble risk transparently).
# Linear extrapolation: for a stage with progress P and quality Q, the final
# quality is Q/P (P>0). With P=0 we treat current Q as the zero baseline.
static func predicted_rating(project: Project) -> int:
	if project == null:
		return 0
	var hypothetical := Project.new(project.title, project.genre_id, project.theme_id, project.console_id, project.week_started, project.focus_weights)
	for stage in Project.STAGES:
		var p: float = float(project.progress.get(stage, 0.0))
		var q: float = float(project.quality.get(stage, 0.0))
		hypothetical.progress[stage] = 1.0  # overall_quality only reads weights/quality
		if p > 0.0:
			hypothetical.quality[stage] = q / p
		else:
			hypothetical.quality[stage] = 0.0
	# Use baseline (no critic mood); average critic multiplier is roughly 1.0, so
	# baseline alone is a good enough forecast.
	var baseline: float = PressRating.baseline_score(hypothetical)
	return clampi(int(roundf(baseline)), 0, 100)


# Bubble risk category shown in the UI before release.
static func risk_level(project: Project) -> String:
	var predicted: int = predicted_rating(project)
	var gap: float = GameState.hype - float(predicted)
	if gap >= float(RISK_BUBBLE_GAP):
		return "bubble"
	if gap >= float(RISK_WARNING_GAP):
		return "warning"
	return "safe"


# At release time: did a bubble actually pop? Returns true if yes.
static func evaluate_bubble(actual_rating: int) -> bool:
	return GameState.hype > float(actual_rating) + float(BUBBLE_DELTA)


# Reset hype after a release.
static func reset_after_release() -> void:
	_set_hype(0.0, "сброс после релиза")


# Sequel start bonus from franchise weight: strong series open with hype, tired
# ones open at zero. Applied only when a sequel starts.
static func apply_franchise_bonus(bonus: float, franchise_id: String, weight: float) -> void:
	if bonus <= 0.0:
		return
	_set_hype(GameState.hype + bonus, "вес франшизы %s = %.0f" % [franchise_id, weight])


# --- internals ---

static func _set_hype(value: float, reason: String) -> void:
	var clamped: float = clampf(value, HYPE_MIN, HYPE_MAX)
	if is_equal_approx(GameState.hype, clamped):
		return
	var before: float = GameState.hype
	GameState.hype = clamped
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "hype_change",
		"delta": clamped - before,
		"value_before": before,
		"value_after": clamped,
		"reason": reason,
	})
	GameState.hype_changed.emit(GameState.hype, clamped - before, reason)
