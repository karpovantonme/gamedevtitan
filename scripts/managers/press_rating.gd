class_name PressRating
extends RefCounted

# Атом 5 карты механик: «Оценка прессы (рейтинг)».
# Рубеж 3: рейтинг — это не голая формула, а сумма мнений критиков (CriticsManager).
# Старая формула живёт как `baseline_score` — её критики используют как опору.
#
# Формула baseline (прозрачная — требование «прозрачности связей» из CLAUDE.md):
#   raw_quality       = project.overall_quality()
#   normalized        = (raw_quality / NOMINAL_QUALITY) * 100
#   theme_genre_mult  = themes[theme_id].genre_fit[genre_id]
#   console_genre_mult= consoles[console_id].genre_bias[genre_id]
#   power_mult        = 0.85 + console.power * 0.15
#   baseline          = normalized * theme_genre_mult * console_genre_mult * power_mult
#
# `score(project)` — финальный рейтинг прессы = CriticsManager.final_score(project),
# который опрашивает 4 критиков и усредняет их оценки. Каждый критик считает по
# собственной формуле с учётом своих genre_bias / mood / severity.

const POWER_BASE: float = 0.85
const POWER_SCALE: float = 0.15
const RATING_MIN: int = 0
const RATING_MAX: int = 100
const NOMINAL_QUALITY: float = 1500.0


static func score(project: Project) -> int:
	if project == null:
		return 0
	return CriticsManager.final_score(project)


# Базовая (внутрисистемная) оценка — БЕЗ clamp в 0..100 и без мнения критиков.
# Используется CriticsManager как «объективная подложка», на которую критики
# накладывают свои уклоны.
# Проход 10 / Этап 4: вычитает sequel fatigue penalty если серия утомлённая (≥3 части).
static func baseline_score(project: Project) -> float:
	if project == null:
		return 0.0
	var raw_quality: float = project.overall_quality()
	var normalized: float = (raw_quality / NOMINAL_QUALITY) * 100.0
	var theme_mult: float = _theme_genre_fit(project.theme_id, project.genre_id)
	var console_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var power_mult: float = _power_multiplier(project.console_id)
	var base: float = normalized * theme_mult * console_mult * power_mult
	# Sequel fatigue: аудитория устаёт от затянутой серии.
	var fatigue: int = FranchiseManager.sequel_fatigue_penalty(project.parent_franchise_id)
	return base - float(fatigue)


# Раскладка факторов для UI/headless-логов: всё видно — игроку понятно,
# откуда рейтинг и что думает каждый критик.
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
