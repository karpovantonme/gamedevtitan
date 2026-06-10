class_name ReleasedGame
extends RefCounted

# Record of a released game. Stored in GameState.released_games.
# franchise_id / sequel_number support the studio legacy system.

var title: String
var genre_id: String
var theme_id: String
var console_id: String
var rating: int        # 0..100, press score
var revenue: float     # release revenue
var week_released: int
var franchise_id: String = ""        # empty string = no franchise yet
var sequel_number: int = 0           # 1 = first in series, 2 = II, etc.
var remaster_released: bool = false  # original game received a remaster/re-release (permanent)
var retro_cooldown_until_week: int = 0  # "Skip wave" sets a cooldown to prevent annual spam
# Single source of truth for units sold. Previously tooltip and release_modal computed
# different copy counts from the same revenue; now sales_units is written once in
# ReleaseManager and read by both UI surfaces.
var sales_units: int = 0
# Distribution choice made after release.
#   "self_publish"         — 100 % revenue (default).
#   "publisher:<pub_id>"   — 60 % revenue (40 % to publisher) + marketing_boost 1.3×.
#   "skipped"              — player pressed Skip, treated as self_publish.
var distribution_choice: String = "self_publish"
# Marketing boost from publisher. 1.0 = no boost, 1.3 = +30 % hype / fanbase.
# Applied on future hype-manager ticks; stored here for future use.
var marketing_boost: float = 1.0
# Milestone indices this game has crossed (LegacyManager thresholds).
# Index aligns with LegacyManager.MILESTONE_THRESHOLDS / MILESTONE_LABELS.
# Empty array for legacy saves and games released before the milestones feature.
var milestones_passed: Array[int] = []


func _init(p_title: String, p_genre: String, p_theme: String, p_console: String, p_rating: int, p_revenue: float, p_week: int) -> void:
	title = p_title
	genre_id = p_genre
	theme_id = p_theme
	console_id = p_console
	rating = p_rating
	revenue = p_revenue
	week_released = p_week


# Serialises for save.json.
func to_dict() -> Dictionary:
	return {
		"title": title,
		"genre_id": genre_id,
		"theme_id": theme_id,
		"console_id": console_id,
		"rating": rating,
		"revenue": revenue,
		"week_released": week_released,
		"franchise_id": franchise_id,
		"sequel_number": sequel_number,
		"remaster_released": remaster_released,
		"retro_cooldown_until_week": retro_cooldown_until_week,
		"sales_units": sales_units,
		"distribution_choice": distribution_choice,
		"marketing_boost": marketing_boost,
		"milestones_passed": milestones_passed.duplicate(),
	}


# Restores a released game from dict.
static func from_dict(d: Dictionary) -> ReleasedGame:
	var rg := ReleasedGame.new(
		String(d.get("title", "")),
		String(d.get("genre_id", "")),
		String(d.get("theme_id", "")),
		String(d.get("console_id", "")),
		int(d.get("rating", 0)),
		float(d.get("revenue", 0.0)),
		int(d.get("week_released", 0))
	)
	rg.franchise_id = String(d.get("franchise_id", ""))
	rg.sequel_number = int(d.get("sequel_number", 0))
	rg.remaster_released = bool(d.get("remaster_released", false))
	rg.retro_cooldown_until_week = int(d.get("retro_cooldown_until_week", 0))
	rg.sales_units = int(d.get("sales_units", 0))
	rg.distribution_choice = String(d.get("distribution_choice", "self_publish"))
	rg.marketing_boost = float(d.get("marketing_boost", 1.0))
	# milestones_passed is optional — defaults to empty for legacy saves.
	var raw_ms: Variant = d.get("milestones_passed", [])
	if raw_ms is Array:
		var ms: Array[int] = []
		for v in raw_ms:
			ms.append(int(v))
		rg.milestones_passed = ms
	return rg
