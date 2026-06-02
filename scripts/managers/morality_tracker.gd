class_name MoralityTracker
extends RefCounted

# Tracks the player's greed/ruthlessness score. Fed by prologue choices and
# in-game decisions; consumed by FinaleManager to pick between the default and
# negative endings.
#
# Weights (prologue / main game):
#   - prologue: prototype-grab +10, cut-corners +5, hard-push +3
#   - let_go on talent_poach or quit_offer: +5
#   - hype bubble: +10
#   - accept_big angel: +5
#   - remasters: 0 (re-releasing your own game is normal business, not greed)
#
# A clean playthrough should stay below TOTAL_NEGATIVE_THRESHOLD (verified by sweep).

const TOTAL_NEGATIVE_THRESHOLD: int = 50

const WEIGHT_LET_GO: int = 5
const WEIGHT_HYPE_BUBBLE: int = 10
const WEIGHT_ACCEPT_BIG: int = 5
# Crisis options. Layoff is mild (forced by desperation); investor is the main
# road to the negative branch (sold part of the studio).
const WEIGHT_LAYOFF: int = 2
const WEIGHT_INVESTOR: int = 5


# Add to greed_score and log the cause in event_log.
static func record(amount: int, reason: String) -> void:
	if amount == 0:
		return
	var before: int = GameState.greed_score
	GameState.greed_score += amount
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "greed_increment",
		"delta": amount,
		"value_before": before,
		"value_after": GameState.greed_score,
		"reason": reason,
	})
	# UI listens on this to update the greed chip and warning toasts at 25/50.
	GameState.greed_changed.emit(GameState.greed_score, amount, reason)


static func is_negative_branch() -> bool:
	return GameState.greed_score >= TOTAL_NEGATIVE_THRESHOLD


# Snapshot for UI/tests: score, branch, and the list of contributing reasons.
static func breakdown() -> Dictionary:
	var reasons: Array = []
	for entry in GameState.event_log:
		if String(entry.get("type", "")) == "greed_increment":
			reasons.append({
				"week": entry.get("week", 0),
				"delta": entry.get("delta", 0),
				"reason": entry.get("reason", ""),
			})
	return {
		"score": GameState.greed_score,
		"threshold": TOTAL_NEGATIVE_THRESHOLD,
		"branch": "negative" if is_negative_branch() else "default",
		"reasons": reasons,
	}
