class_name PressRating
extends RefCounted

# Атом 5 карты механик: «Оценка прессы (рейтинг)».
# Вход: качество проекта, соответствие тема↔жанр, соответствие жанр↔консоль, мощность платформы.
# Выход: целое 0..100 — модификатор продаж и запись о релизе.
#
# Формула (прозрачная — требование «прозрачности связей» из CLAUDE.md):
#   raw_quality       = project.overall_quality()    # абсолютные единицы (фокус-модель)
#   normalized        = (raw_quality / NOMINAL_QUALITY) * 100   # ~0..100 при «эталонном» проекте
#   theme_genre_mult  = themes[theme_id].genre_fit[genre_id]    (по умолчанию 1.0)
#   console_genre_mult= consoles[console_id].genre_bias[genre_id] (по умолчанию 1.0)
#   power_mult        = 0.85 + console.power * 0.15  # мощная платформа слегка вытягивает
#   score             = normalized * theme_genre_mult * console_genre_mult * power_mult
#   rating            = clamp(round(score), 0, 100)
#
# Без критиков, репутации, трендов — они вне рубежей 1-2 Фазы 1 (следующие рубежи).
# Числа балансируются через headless-прогоны.

const POWER_BASE: float = 0.85
const POWER_SCALE: float = 0.15
const RATING_MIN: int = 0
const RATING_MAX: int = 100
# Quality «эталонного» проекта — целевой потолок для нормализации.
# Подбирается в блоке 4 по плейтестам; пока такое число, чтобы средне-хороший
# проект (фокус не размазан, ~3-4 сотрудника, разумный жанр+платформа)
# давал rating 70-85, идеальный — 95+, провальный — 20-40.
const NOMINAL_QUALITY: float = 1500.0


static func score(project: Project) -> int:
	if project == null:
		return 0
	var raw_quality: float = project.overall_quality()
	var normalized: float = (raw_quality / NOMINAL_QUALITY) * 100.0
	var theme_mult: float = _theme_genre_fit(project.theme_id, project.genre_id)
	var console_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var power_mult: float = _power_multiplier(project.console_id)
	var combined: float = normalized * theme_mult * console_mult * power_mult
	return clampi(int(roundf(combined)), RATING_MIN, RATING_MAX)


# Раскладка факторов для UI/headless-логов: пусть игрок видит, откуда что взялось.
static func breakdown(project: Project) -> Dictionary:
	if project == null:
		return {}
	var raw_quality: float = project.overall_quality()
	return {
		"raw_quality": raw_quality,
		"normalized": (raw_quality / NOMINAL_QUALITY) * 100.0,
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
