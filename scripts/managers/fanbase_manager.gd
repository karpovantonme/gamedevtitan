class_name FanbaseManager
extends RefCounted

# Loyal-buyer pool. Stored as float to keep precision through repeated 0.85 / 0.7
# multiplications.
#
# Rules:
#   - Start at 0.
#   - rating >= 70 grows it by audience * FAN_GAIN_FACTOR * rating/100.
#   - rating <= 40 multiplies it by FAN_FAIL_MULT (~15% loss).
#   - Bubble burst multiplies by FAN_BUBBLE_MULT (~30% loss), stacks with a flop.
#   - Each tick they contribute revenue += fanbase * FAN_PRICE regardless of rating.

const FAN_GAIN_FACTOR: float = 0.02
const FAN_FAIL_MULT: float = 0.85
const FAN_BUBBLE_MULT: float = 0.7
const FAN_PRICE: float = 4.0


# Returns the fanbase delta produced by this release (used for logging).
static func apply_release_effect(project: Project, rating: int, was_bubble: bool) -> float:
	var before: float = GameState.fanbase
	var audience: float = float(ContentLoader.get_console(project.console_id).get("audience", 0.0))

	if rating >= 70:
		var gain: float = audience * FAN_GAIN_FACTOR * (float(rating) / 100.0)
		_set_fanbase(GameState.fanbase + gain, "успешный релиз rating=%d (+%.0f)" % [rating, gain])
	elif rating <= 40:
		_set_fanbase(GameState.fanbase * FAN_FAIL_MULT, "провал релиза rating=%d (×%.2f)" % [rating, FAN_FAIL_MULT])

	if was_bubble:
		_set_fanbase(GameState.fanbase * FAN_BUBBLE_MULT, "хайп-пузырь лопнул (×%.2f)" % FAN_BUBBLE_MULT)

	return GameState.fanbase - before


# Per-tick revenue contribution from loyal buyers (added by SalesManager).
static func revenue_from_fanbase() -> float:
	return GameState.fanbase * FAN_PRICE


# Old fans returning from a remaster / re-release event.
static func apply_remaster_gain(gain: float, reason: String) -> void:
	if gain <= 0.0:
		return
	_set_fanbase(GameState.fanbase + gain, reason)


# --- internals ---

static func _set_fanbase(value: float, reason: String) -> void:
	var new_value: float = max(0.0, value)
	if is_equal_approx(GameState.fanbase, new_value):
		return
	var before: float = GameState.fanbase
	GameState.fanbase = new_value
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "fanbase_change",
		"delta": new_value - before,
		"value_before": before,
		"value_after": new_value,
		"reason": reason,
	})
	GameState.fanbase_changed.emit(new_value, new_value - before, reason)
