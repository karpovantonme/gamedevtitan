class_name PressRating
extends RefCounted

# Press rating is the average of four critics' opinions (CriticsManager), not a
# raw formula. The old single-number formula now lives here as `baseline_score`
# and is consumed by each critic as the objective starting point on top of which
# their bias is applied.
#
# Baseline formula (kept transparent so it's visible to the player):
#   raw_quality        = project.overall_quality()
#   normalized         = (raw_quality / NOMINAL_QUALITY) * 100
#   theme_genre_mult   = themes[theme_id].genre_fit[genre_id]
#   console_genre_mult = consoles[console_id].genre_bias[genre_id]
#   power_mult         = 0.85 + console.power * 0.15
#   baseline           = normalized * theme_genre_mult * console_genre_mult * power_mult

const POWER_BASE: float = 0.85
const POWER_SCALE: float = 0.15
const RATING_MIN: int = 0
const RATING_MAX: int = 100
const NOMINAL_QUALITY: float = 1500.0


static func score(project: Project) -> int:
	if project == null:
		return 0
	return CriticsManager.final_score(project)


# Objective base score, NOT clamped to 0..100 and without critic bias. Each
# critic adds their own slant on top of this. Subtracts sequel-fatigue penalty
# for tired franchises (3+ entries).
static func baseline_score(project: Project) -> float:
	if project == null:
		return 0.0
	var raw_quality: float = project.overall_quality()
	var normalized: float = (raw_quality / NOMINAL_QUALITY) * 100.0
	var theme_mult: float = _theme_genre_fit(project.theme_id, project.genre_id)
	var console_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var power_mult: float = _power_multiplier(project.console_id)
	var base: float = normalized * theme_mult * console_mult * power_mult
	# Audience fatigue from a long-running franchise.
	var fatigue: int = FranchiseManager.sequel_fatigue_penalty(project.parent_franchise_id)
	return base - float(fatigue)


# Factor breakdown for UI/headless logs — the player can see where the rating
# comes from and what each critic thinks.
static func breakdown(project: Project) -> Dictionary:
	if project == null:
		return {}
	var raw_quality: float = project.overall_quality()
	var bl: float = baseline_score(project)
	return {
		"raw_quality": raw_quality,
		"normalized": (raw_quality / NOMINAL_QUALITY) * 100.0,
		"theme_genre_mult": _theme_genre_fit(project.theme_id, project.genre_id),
		"console_genre_mult": _console_genre_bias(project.console_id, project.genre_id),
		"power_mult": _power_multiplier(project.console_id),
		"baseline": bl,
		"critics": CriticsManager.evaluate(project),
		"rating": score(project),
	}


# --- internals ---

static func _theme_genre_fit(theme_id: String, genre_id: String) -> float:
	var theme: Dictionary = ContentLoader.get_theme(theme_id)
	if theme.is_empty():
		return 1.0
	var fits: Dictionary = theme.get("genre_fit", {})
	return float(fits.get(genre_id, 1.0))


static func _console_genre_bias(console_id: String, genre_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	if console.is_empty():
		return 1.0
	var biases: Dictionary = console.get("genre_bias", {})
	return float(biases.get(genre_id, 1.0))


static func _power_multiplier(console_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	if console.is_empty():
		return 1.0
	var power: float = float(console.get("power", 1.0))
	return POWER_BASE + power * POWER_SCALE
