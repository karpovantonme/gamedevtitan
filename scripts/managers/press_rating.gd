class_name PressRating
extends RefCounted

# Атом 5 карты механик: «Оценка прессы (рейтинг)».
# Вход: качество проекта, соответствие тема↔жанр, соответствие жанр↔консоль, мощность платформы.
# Выход: целое 0..100 — модификатор продаж и запись о релизе.
#
# Формула (прозрачная — требование «прозрачности связей» из CLAUDE.md):
#   raw_quality       = project.overall_quality()       # ≈0..100, накоплено в DevelopmentSim
#   theme_genre_mult  = themes[theme_id].genre_fit[genre_id]   (по умолчанию 1.0)
#   console_genre_mult= consoles[console_id].genre_bias[genre_id] (по умолчанию 1.0)
#   power_mult        = 0.85 + console.power * 0.15     # мощная платформа слегка вытягивает
#   score             = raw_quality * theme_genre_mult * console_genre_mult * power_mult
#   rating            = clamp(round(score), 0, 100)
#
# Фаза 0: без критиков, репутации, трендов — это Фаза 1+.

const POWER_BASE: float = 0.85
const POWER_SCALE: float = 0.15
const RATING_MIN: int = 0
const RATING_MAX: int = 100


static func score(project: Project) -> int:
	if project == null:
		return 0
	var raw_quality: float = project.overall_quality()
	var theme_mult: float = _theme_genre_fit(project.theme_id, project.genre_id)
	var console_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var power_mult: float = _power_multiplier(project.console_id)
	var combined: float = raw_quality * theme_mult * console_mult * power_mult
	return clampi(int(roundf(combined)), RATING_MIN, RATING_MAX)


# Раскладка факторов для UI/headless-логов: пусть игрок видит, откуда что взялось.
static func breakdown(project: Project) -> Dictionary:
	if project == null:
		return {}
	return {
		"raw_quality": project.overall_quality(),
		"theme_genre_mult": _theme_genre_fit(project.theme_id, project.genre_id),
		"console_genre_mult": _console_genre_bias(project.console_id, project.genre_id),
		"power_mult": _power_multiplier(project.console_id),
		"rating": score(project),
	}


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
