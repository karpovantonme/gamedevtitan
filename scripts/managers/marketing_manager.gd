extends Node

# Marketing campaign — optional, additive layer applied at release.
#
# Defaults to "none" so any path that bypasses the picker (sweep, headless,
# legacy saves) preserves baseline economy. The level is chosen by the player
# on the MarketingPickerModal between editions and the actual release call.
#
# Cost is taken at release through GameState.spend_money (single money path).
# Effect is routed through the existing hype channel: ReleaseManager bumps
# GameState.hype before PressRating/SalesManager run, so the press already
# perceives the hype-driven first-week buzz. We do NOT add a new top-level
# multiplier to the sales formula — the hype curve stays canonical.
#
# Quality cap (anti-exploit): hype bonus delivered = base × min(1, quality/0.7).
# Promoting a low-quality game tapers the bonus to zero — money is wasted.
# This keeps blockbuster spending honest: the game has to carry the ad campaign.

const LEVELS: Array[String] = ["none", "small", "medium", "blockbuster"]

# cost_mult: multiplied by the project's dev cost estimate.
# hype_bonus: multiplicative bonus added to GameState.hype at release
#   (hype_after = hype_before * (1 + hype_bonus × quality_taper)).
# Decay-shaped on purpose: 0.3/0.8/2.0× cost map to 0.15/0.30/0.50 hype —
# the blockbuster is NOT linearly better than the medium tier.
# PO seed — verified by sweep; if revenue inflates, drop hype_bonus first.
const LEVEL_SPEC: Dictionary = {
	"none": {
		"cost_mult": 0.0,
		"hype_bonus": 0.0,
		"label": "Нет",
		"label_early": "Нет",
	},
	"small": {
		"cost_mult": 0.3,
		"hype_bonus": 0.15,
		"label": "Малая кампания",
		"label_early": "Скромное продвижение",
	},
	"medium": {
		"cost_mult": 0.8,
		"hype_bonus": 0.30,
		"label": "Средняя кампания",
		"label_early": "Заметное продвижение",
	},
	"blockbuster": {
		"cost_mult": 2.0,
		"hype_bonus": 0.50,
		"label": "Блокбастер",
		"label_early": "Громкая рекламная кампания",
	},
}

# Quality taper: full bonus at quality_norm >= 0.7, linear taper to 0 below.
# Above 0.7 the player gets the full promised hype boost; below 0.7 the
# campaign starts wasting money. quality_norm comes from predicted rating
# divided by 100 — same scale players see on the press preview chip.
const QUALITY_TAPER_PIVOT: float = 0.7


func cost_for(level: String, dev_cost: float) -> float:
	var spec: Dictionary = LEVEL_SPEC.get(level, {}) as Dictionary
	var mult: float = float(spec.get("cost_mult", 0.0))
	return max(0.0, dev_cost * mult)


# Effective hype bonus (multiplicative) for the chosen level given the project's
# expected quality. quality_norm in [0..1] — typically predicted_rating / 100.
# Returns 0.0 for "none" or unknown level. Returns 0.0 when quality_norm is 0.
func hype_bonus_for(level: String, quality_norm: float) -> float:
	var spec: Dictionary = LEVEL_SPEC.get(level, {}) as Dictionary
	var base: float = float(spec.get("hype_bonus", 0.0))
	if base <= 0.0:
		return 0.0
	var q: float = clampf(quality_norm, 0.0, 1.0)
	if q <= 0.0:
		return 0.0
	# Linear taper to QUALITY_TAPER_PIVOT, clamped at 1.0 above.
	var taper: float = clampf(q / QUALITY_TAPER_PIVOT, 0.0, 1.0)
	return base * taper


# Player-facing label. Early eras use friendlier wording — the term
# "marketing campaign" doesn't belong in the dawn/8-bit garage years.
func label_for(level: String, era_id: String) -> String:
	var spec: Dictionary = LEVEL_SPEC.get(level, {}) as Dictionary
	if era_id == "era_dawn" or era_id == "era_8bit" or era_id == "era_16bit":
		return String(spec.get("label_early", spec.get("label", level)))
	return String(spec.get("label", level))


func can_afford(level: String, dev_cost: float) -> bool:
	if level == "none":
		return true
	return GameState.money >= cost_for(level, dev_cost)


# True if the level is a known entry. Defensive — caller may pass legacy or
# corrupted data; falling back to "none" is the safe move.
func is_known_level(level: String) -> bool:
	return LEVEL_SPEC.has(level)
