class_name SalesManager
extends RefCounted

# Атом 6 карты механик: «Продажи и доход».
# Вход: рейтинг прессы, платформа (audience), genre_bias консоли.
# Выход: доход (всегда ≥ 0). Зарплаты НЕ вычитаются здесь — payroll списывается
# каждый тик в GameState (фокус-модель Фазы 1 рубеж 1).
#
# Формула (прозрачная):
#   rating_factor = (rating / 100) ^ RATING_EXPONENT
#   revenue       = audience * rating_factor * PRICE_PER_COPY * genre_bias_mult
#
# Точная балансировка — в блоке 4 рубежа 1 (через headless-прогоны).

# Проход 6 / Этап 1 — баланс петли (2026-05-25).
# До правки: 600.0 → первый релиз rating ~40-50 даёт $5-15k. Не покрывает payroll
# второго цикла. После: 700.0 (+17%) — доход растёт пропорционально, но не до
# «золотых гор». При rating=50 audience=2000 base = 2000 × 0.5^1.4 × 700 ≈ $531k
# (для крупной консоли) или $15-25k для гаражной home_microcomputer. Это даёт
# буфер на второй проект, не превращая в money printer. Альтернатива 800 —
# финальные avg улетели в 7M$+ на seed 0x1234567. 700 — sweet spot.
const PRICE_PER_COPY: float = 700.0
const RATING_EXPONENT: float = 1.4


static func compute_revenue(project: Project, rating: int) -> float:
	if project == null:
		return 0.0
	var audience: float = _audience(project.console_id)
	var rating_factor: float = pow(clampf(float(rating) / 100.0, 0.0, 1.0), RATING_EXPONENT)
	var genre_bias_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var base_revenue: float = audience * rating_factor * PRICE_PER_COPY * genre_bias_mult
	# Хайп подталкивает стартовые продажи (рубеж 3, F).
	var hype_mult: float = 1.0 + (GameState.hype / 100.0) * HypeManager.HYPE_SALES_FACTOR
	# Фанбаза — лояльные покупатели, доход поверх рейтингов (рубеж 3, H).
	var fanbase_revenue: float = FanbaseManager.revenue_from_fanbase()
	# Проход 13 / MediaTrends: культурный мультипликатор жанра (default 1.0).
	# Активируется AntigravityContent media_events при совпадении жанра проекта.
	var media_mult: float = MediaMultipliers.get_active_multiplier(
		project.genre_id, TimeManager.current_week
	)
	return base_revenue * hype_mult * media_mult + fanbase_revenue


# Раскладка для UI/headless: видно, из чего получился доход.
static func breakdown(project: Project, rating: int) -> Dictionary:
	if project == null:
		return {}
	var audience: float = _audience(project.console_id)
	var rating_factor: float = pow(clampf(float(rating) / 100.0, 0.0, 1.0), RATING_EXPONENT)
	var genre_bias_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var base_revenue: float = audience * rating_factor * PRICE_PER_COPY * genre_bias_mult
	var hype_mult: float = 1.0 + (GameState.hype / 100.0) * HypeManager.HYPE_SALES_FACTOR
	var fanbase_revenue: float = FanbaseManager.revenue_from_fanbase()
	# Проход 13 / MediaTrends: культурный мультипликатор — отображается в breakdown.
	var media_mult: float = MediaMultipliers.get_active_multiplier(
		project.genre_id, TimeManager.current_week
	)
	return {
		"audience": audience,
		"rating_factor": rating_factor,
		"genre_bias_mult": genre_bias_mult,
		"base_revenue": base_revenue,
		"hype_mult": hype_mult,
		"hype": GameState.hype,
		"fanbase_revenue": fanbase_revenue,
		"fanbase": GameState.fanbase,
		"media_mult": media_mult,
		"revenue": base_revenue * hype_mult * media_mult + fanbase_revenue,
		"weeks_in_dev": project.weeks_in_dev(TimeManager.current_week),
	}


static func _audience(console_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	var base: float = float(console.get("audience", 0.0))
	# Рыночный спад от дирижёра (рубеж 5): audience × 0.7 пока market_downturn активен.
	if TimeManager.current_week < GameState.market_downturn_end_week:
		return base * 0.7
	return base


static func _console_genre_bias(console_id: String, genre_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	if console.is_empty():
		return 1.0
	var biases: Dictionary = console.get("genre_bias", {})
	return float(biases.get(genre_id, 1.0))
