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

# Проход 17 / A — sparkline backend.
# weekly_sales_history: {game_title: Array[float]} — еженедельные продажи после релиза.
# HISTORY_WINDOW — максимум хранимых недель (FIFO).
const HISTORY_WINDOW: int = 16

# Статический словарь — живёт всю сессию, сбрасывается в reset_history().
# Ключ — ReleasedGame.title (уникален в рамках одной партии для студии).
static var _weekly_sales_history: Dictionary = {}


# Сбросить историю при старте новой партии.
static func reset_history() -> void:
	_weekly_sales_history.clear()


# Записать еженедельные продажи для игры (вызывается из GameState._on_week_tick
# через hook on_post_release_week). FIFO: если > HISTORY_WINDOW — удаляем первый.
static func record_weekly_sales(game_title: String, weekly_units: float) -> void:
	if game_title == "":
		return
	if not _weekly_sales_history.has(game_title):
		_weekly_sales_history[game_title] = []
	var history: Array = _weekly_sales_history[game_title]
	history.append(weekly_units)
	if history.size() > HISTORY_WINDOW:
		history.pop_front()
	_weekly_sales_history[game_title] = history


# API для P17-B (Games Browser sparkline).
# Возвращает Array[float] истории продаж (≤16 элементов) или [] если нет данных.
static func get_sparkline(game_title: String) -> Array:
	if game_title == "":
		return []
	return Array(_weekly_sales_history.get(game_title, []))


# Сериализация истории для SaveManager.
static func weekly_sales_history_to_dict() -> Dictionary:
	return _weekly_sales_history.duplicate(true)


# Десериализация из SaveManager.
static func weekly_sales_history_from_dict(d: Dictionary) -> void:
	_weekly_sales_history = d.duplicate(true)


static func compute_revenue(project: Project, rating: int) -> float:
	if project == null:
		return 0.0
	var audience: float = _audience(project.console_id)
	var rating_factor: float = pow(clampf(float(rating) / 100.0, 0.0, 1.0), RATING_EXPONENT)
	var genre_bias_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	# P20-B4 (ВАРИАНТ Б): издания = множители аудитории (additive).
	# selected_editions пуст → audience_mult = 1.0 (только base_audience × rating_factor).
	# Иначе → EditionsManager.compute_total_audience_multiplier суммирует EDITION_AUDIENCE_BONUS.
	var audience_mult: float
	if not project.selected_editions.is_empty():
		audience_mult = EditionsManager.compute_total_audience_multiplier(project.selected_editions)
	else:
		audience_mult = 1.0
	var total_copies: float = audience * rating_factor * genre_bias_mult * audience_mult
	var base_revenue: float = total_copies * PRICE_PER_COPY
	# Хайп подталкивает стартовые продажи (рубеж 3, F).
	var hype_mult: float = 1.0 + (GameState.hype / 100.0) * HypeManager.HYPE_SALES_FACTOR
	# Фанбаза — лояльные покупатели, доход поверх рейтингов (рубеж 3, H).
	var fanbase_revenue: float = FanbaseManager.revenue_from_fanbase()
	# Проход 13 / MediaTrends: культурный мультипликатор жанра (default 1.0).
	var media_mult: float = MediaMultipliers.get_active_multiplier(
		project.genre_id, TimeManager.current_week
	)
	# Проход 17 / A #19 — сиквел-бонус к продажам (лояльные фанаты серии).
	var sequel_bonus: float = sequel_sales_bonus(project)
	return base_revenue * hype_mult * media_mult * sequel_bonus + fanbase_revenue


# Проход 17 / A #19 — мультипликатор базовых продаж для сиквела.
# Делегирует в FranchiseManager.sequel_sales_bonus для реального контракта.
# Возвращает 1.0 если проект не является сиквелом.
static func sequel_sales_bonus(project: Project) -> float:
	if project == null:
		return 1.0
	if not project.is_sequel():
		return 1.0
	return FranchiseManager.sequel_sales_bonus(String(project.parent_franchise_id))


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
	# Проход 17 / A #19: сиквел-бонус.
	var seq_bonus: float = sequel_sales_bonus(project)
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
		"sequel_sales_bonus": seq_bonus,
		"revenue": base_revenue * hype_mult * media_mult * seq_bonus + fanbase_revenue,
		"weeks_in_dev": project.weeks_in_dev(TimeManager.current_week),
	}


static func _audience(console_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	var base: float = float(console.get("audience", 0.0))
	# P19-B Разрыв 3: market_share modifier от Hardware Lab.
	# Применяется ТОЛЬКО к tiger_pro — нашей консоли, продажи которой мы контролируем.
	# market_share хранится в процентах (0-100). Нормализуем в 0.0-1.0.
	# modifier = 0.5 + share → диапазон 0.5 (доля=0%) .. 1.5 (доля=100%).
	# При share=0  → аудитория × 0.5 (консоль только запущена, мало игроков).
	# При share=50% → аудитория × 1.0 (нейтрально, half market penetration).
	# При share=100% → аудитория × 1.5 (доминирует рынок, максимум игроков).
	# Для snes_pro/genesis_ii — стандартная аудитория без modifier (они не наши).
	if console_id == "tiger_pro" and GameState.console_in_production:
		var share_pct: float = float(GameState.market_share.get("tiger_pro", 0.0))
		var share: float = share_pct / 100.0  # 0.0..1.0
		var ms_modifier: float = 0.5 + share   # 0.5..1.5
		base = base * ms_modifier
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
