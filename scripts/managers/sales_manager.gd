class_name SalesManager
extends RefCounted

# Атом 6 карты механик: «Продажи и доход».
# Вход: рейтинг прессы, платформа (audience), вычисленная нагрузка на ЗП за разработку.
# Выход: доход (может быть отрицательным, если ЗП > выручка — реалистичный провал).
#
# Формула (прозрачная):
#   rating_factor   = (rating / 100) ^ RATING_EXPONENT
#   gross_revenue   = audience * rating_factor * PRICE_PER_COPY * GENRE_BIAS_MULT
#   weeks_in_dev    = max(1, current_week - week_started)
#   payroll_cost    = weekly_payroll * weeks_in_dev
#   revenue         = gross_revenue - payroll_cost
#
# Жадная формула умышленно: посредственная игра (rating ~50) ≈ окупает ЗП,
# хорошая (rating ~75+) — даёт явный плюс, провал (rating <30) — минус.
# Точная балансировка — задача Фазы 1+ через плейтесты.

const PRICE_PER_COPY: float = 300.0
const RATING_EXPONENT: float = 1.4


static func compute_revenue(project: Project, rating: int) -> float:
	if project == null:
		return 0.0
	var audience: float = _audience(project.console_id)
	var rating_factor: float = pow(clampf(float(rating) / 100.0, 0.0, 1.0), RATING_EXPONENT)
	var genre_bias_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var gross: float = audience * rating_factor * PRICE_PER_COPY * genre_bias_mult
	var payroll: float = _dev_payroll_cost(project)
	return gross - payroll


# Раскладка для UI/headless-логов: видно, что хитом или провалом сделал доход.
static func breakdown(project: Project, rating: int) -> Dictionary:
	if project == null:
		return {}
	var audience: float = _audience(project.console_id)
	var rating_factor: float = pow(clampf(float(rating) / 100.0, 0.0, 1.0), RATING_EXPONENT)
	var genre_bias_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var gross: float = audience * rating_factor * PRICE_PER_COPY * genre_bias_mult
	var payroll: float = _dev_payroll_cost(project)
	return {
		"audience": audience,
		"rating_factor": rating_factor,
		"genre_bias_mult": genre_bias_mult,
		"gross_revenue": gross,
		"payroll_cost": payroll,
		"net_revenue": gross - payroll,
		"weeks_in_dev": _weeks_in_dev(project),
	}


static func _audience(console_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	return float(console.get("audience", 0.0))


static func _console_genre_bias(console_id: String, genre_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	if console.is_empty():
		return 1.0
	var biases: Dictionary = console.get("genre_bias", {})
	return float(biases.get(genre_id, 1.0))


static func _dev_payroll_cost(project: Project) -> float:
	var weeks: int = _weeks_in_dev(project)
	var payroll: float = TeamManager.weekly_payroll(GameState.team)
	return payroll * float(weeks)


static func _weeks_in_dev(project: Project) -> int:
	var now: int = TimeManager.current_week
	return max(1, now - project.week_started)
