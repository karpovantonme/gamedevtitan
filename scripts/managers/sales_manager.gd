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

# Pass 30 / Stream A — console lifecycle curve.
# A platform is not a flat audience number across all years. It ramps up at launch,
# plateaus while it sells, then fades after it's discontinued. Without this, a 1977
# home_pc still pulls the full audience in 2020 and the sim happily ships modern
# games on a dead 8-bit. Curve shape:
#   year < release_year                            -> 0.0   (not on the market yet)
#   release_year .. +RAMP                          -> 0.2..1.0 linear  (early adopters)
#   +RAMP .. obsolete_year                         -> 1.0              (plateau)
#   obsolete_year+1 .. +TAIL                       -> 1.0..RESIDUAL    (legacy hardware tail)
#   beyond +TAIL                                   -> RESIDUAL         (residual nostalgia floor)
# RESIDUAL stays nonzero on purpose: releasing on a dead platform should feel
# pointless, not be blocked. The "no" comes from the math, not from a hard gate.
# Tuning lives in code (not data/consoles.json) — consoles.json is the balance zone.
const LIFECYCLE_RAMP_YEARS: int = 2
const LIFECYCLE_TAIL_YEARS: int = 5
const LIFECYCLE_RESIDUAL: float = 0.05
# Defensive fallback when a console row lacks obsolete_year — treat it as "still alive".
const LIFECYCLE_FALLBACK_OBSOLETE_YEAR: int = 2030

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
	# Editions layer (P20-B4): audience_mult from selected editions (additive pool).
	# Empty selected_editions → 1.0 (base only). Platforms layer applied on top below.
	var audience_mult: float
	if not project.selected_editions.is_empty():
		audience_mult = EditionsManager.compute_total_audience_multiplier(project.selected_editions)
	else:
		audience_mult = 1.0
	# Platforms layer: each selected platform contributes its form-factor audience
	# multiplier weighted by that platform's base_audience_share. Applied on top of
	# the editions multiplier so both compound independently.
	var selected_platforms: Array = project.get("selected_platforms") if project.get("selected_platforms") != null else []
	var audience_mult_platforms: float = _compute_audience_mult_platforms(selected_platforms)
	var total_copies: float = audience * rating_factor * genre_bias_mult * audience_mult * audience_mult_platforms
	var base_revenue: float = total_copies * PRICE_PER_COPY
	# Hype multiplier — exclusive deal can boost it before the standard hype factor.
	var hype_mult: float = 1.0 + (GameState.hype / 100.0) * HypeManager.HYPE_SALES_FACTOR
	# Exclusive hype bonus: when the project is locked to one platform, the platform
	# holder promotes it via a hype_bonus_pct additive to hype_mult.
	# marketing_push flag is consumed by other systems (EventsManager etc.) —
	# TODO(P22.1): emit an event/signal here for EventsManager to react.
	var is_exclusive: bool = project.get("is_exclusive") if project.get("is_exclusive") != null else false
	if is_exclusive and selected_platforms.size() == 1:
		var ex_eff: Dictionary = PlatformsManager.exclusive_effect(String(selected_platforms[0]))
		hype_mult *= (1.0 + float(ex_eff.get("hype_bonus_pct", 0)) / 100.0)
	# Fanbase — loyal buyers on top of press ratings (milestone 3, H).
	var fanbase_revenue: float = FanbaseManager.revenue_from_fanbase()
	# MediaTrends: cultural genre multiplier (default 1.0).
	var media_mult: float = MediaMultipliers.get_active_multiplier(
		project.genre_id, TimeManager.current_week
	)
	# Sequel bonus to sales (loyal franchise fans, P17-A #19).
	var sequel_bonus: float = sequel_sales_bonus(project)
	# Gross revenue before platform royalties.
	var gross_revenue: float = base_revenue * hype_mult * media_mult * sequel_bonus + fanbase_revenue
	# Royalty deduction: distribute gross revenue across platforms proportionally
	# to each platform's audience share, then deduct each platform's royalty_pct.
	var royalty_total: float = _compute_royalty_total(gross_revenue, selected_platforms)
	return gross_revenue - royalty_total


# Проход 17 / A #19 — мультипликатор базовых продаж для сиквела.
# Делегирует в FranchiseManager.sequel_sales_bonus для реального контракта.
# Возвращает 1.0 если проект не является сиквелом.
static func sequel_sales_bonus(project: Project) -> float:
	if project == null:
		return 1.0
	if not project.is_sequel():
		return 1.0
	return FranchiseManager.sequel_sales_bonus(String(project.parent_franchise_id))


# Breakdown for UI / headless inspection: shows every factor that shaped revenue.
static func breakdown(project: Project, rating: int) -> Dictionary:
	if project == null:
		return {}
	var audience: float = _audience(project.console_id)
	var rating_factor: float = pow(clampf(float(rating) / 100.0, 0.0, 1.0), RATING_EXPONENT)
	var genre_bias_mult: float = _console_genre_bias(project.console_id, project.genre_id)
	var selected_platforms: Array = project.get("selected_platforms") if project.get("selected_platforms") != null else []
	var audience_mult_platforms: float = _compute_audience_mult_platforms(selected_platforms)
	var base_revenue: float = audience * rating_factor * PRICE_PER_COPY * genre_bias_mult * audience_mult_platforms
	var hype_mult: float = 1.0 + (GameState.hype / 100.0) * HypeManager.HYPE_SALES_FACTOR
	var is_exclusive: bool = project.get("is_exclusive") if project.get("is_exclusive") != null else false
	var exclusive_hype_bonus: float = 0.0
	if is_exclusive and selected_platforms.size() == 1:
		var ex_eff: Dictionary = PlatformsManager.exclusive_effect(String(selected_platforms[0]))
		exclusive_hype_bonus = float(ex_eff.get("hype_bonus_pct", 0)) / 100.0
		hype_mult *= (1.0 + exclusive_hype_bonus)
	var fanbase_revenue: float = FanbaseManager.revenue_from_fanbase()
	# MediaTrends cultural multiplier — visible in breakdown for debugging.
	var media_mult: float = MediaMultipliers.get_active_multiplier(
		project.genre_id, TimeManager.current_week
	)
	# Sequel bonus (P17-A #19).
	var seq_bonus: float = sequel_sales_bonus(project)
	var gross_revenue: float = base_revenue * hype_mult * media_mult * seq_bonus + fanbase_revenue
	var royalty_total: float = _compute_royalty_total(gross_revenue, selected_platforms)
	return {
		"audience": audience,
		"rating_factor": rating_factor,
		"genre_bias_mult": genre_bias_mult,
		"audience_mult_platforms": audience_mult_platforms,
		"base_revenue": base_revenue,
		"hype_mult": hype_mult,
		"exclusive_hype_bonus_pct": exclusive_hype_bonus * 100.0,
		"hype": GameState.hype,
		"fanbase_revenue": fanbase_revenue,
		"fanbase": GameState.fanbase,
		"media_mult": media_mult,
		"sequel_sales_bonus": seq_bonus,
		"royalty_total": royalty_total,
		"selected_platforms": selected_platforms.duplicate(),
		"revenue": gross_revenue - royalty_total,
		"weeks_in_dev": project.weeks_in_dev(TimeManager.current_week),
	}


static func _audience(console_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	var base: float = float(console.get("audience", 0.0))
	# Pass 30 / Stream A — lifecycle curve weighting.
	# A console that's been retired for years pulls almost no one; a brand new
	# console hasn't reached its full audience yet. tiger_pro deliberately uses
	# the same curve: even our own platform ramps up after launch.
	var lifecycle: float = _lifecycle_factor(
		int(console.get("release_year", TimeManager.START_YEAR)),
		int(console.get("obsolete_year", LIFECYCLE_FALLBACK_OBSOLETE_YEAR)),
		TimeManager.get_year()
	)
	base = base * lifecycle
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


# Pass 30 / Stream A — lifecycle multiplier for a console at a given year.
# See LIFECYCLE_* constants above for the shape. Public-static so tests can probe it.
static func _lifecycle_factor(release_year: int, obsolete_year: int, current_year: int) -> float:
	if current_year < release_year:
		return 0.0
	# Ramp-up: linear from 0.2 to 1.0 over LIFECYCLE_RAMP_YEARS years post-release.
	# 0.2 not 0.0 because day-one audience exists — fans, early adopters.
	if current_year < release_year + LIFECYCLE_RAMP_YEARS:
		var ramp_t: float = float(current_year - release_year) / float(LIFECYCLE_RAMP_YEARS)
		return lerpf(0.2, 1.0, ramp_t)
	if current_year <= obsolete_year:
		return 1.0
	# Tail: linear decay from 1.0 down to LIFECYCLE_RESIDUAL across LIFECYCLE_TAIL_YEARS.
	# Linear (not exp) keeps the math obvious — exp would feel arbitrary in playtest.
	var into_tail: int = current_year - obsolete_year
	if into_tail <= LIFECYCLE_TAIL_YEARS:
		var tail_t: float = float(into_tail) / float(LIFECYCLE_TAIL_YEARS)
		return lerpf(1.0, LIFECYCLE_RESIDUAL, tail_t)
	return LIFECYCLE_RESIDUAL


static func _console_genre_bias(console_id: String, genre_id: String) -> float:
	var console: Dictionary = ContentLoader.get_console(console_id)
	if console.is_empty():
		return 1.0
	var biases: Dictionary = console.get("genre_bias", {})
	return float(biases.get(genre_id, 1.0))


# --- Platform helpers (Pass 22.1 — additive expansion model) ---

# Pass 22 originally summed (audience_mult × base_audience_share) across every
# selected platform, which made a single-license release multiply audience by
# ~0.3 and drove the sweep to 0/10. The 22.1 rule from PO: shipping anywhere
# must preserve baseline (1.0), and licenses are an ADDITIVE expansion on top.
#
# Contribution model:
#   * Primary platform (selected_platforms[0]) always contributes 1.0.
#   * Each secondary platform adds (form_factor.audience_mult × bonus_share),
#     where bonus_share is its data-driven base_audience_share (0.2..0.4).
# Result: ship-on-one-thing == baseline, multiplatform == additive reach.
static func _compute_audience_mult_platforms(selected_platforms: Array) -> float:
	if selected_platforms.is_empty():
		return 1.0
	var total: float = 1.0
	for i in range(1, selected_platforms.size()):
		var plat_id: String = String(selected_platforms[i])
		var ff_id: String = _form_factor_of(plat_id)
		if ff_id == "":
			continue
		var profile: Dictionary = PlatformsManager.form_factor_profile(ff_id)
		var bonus: float = _audience_bonus_share_of(plat_id)
		total += float(profile.get("audience_mult", 1.0)) * bonus
	return total


# Royalty is deducted only from the slice of revenue each platform actually
# contributes, so own-console-only releases pay zero (matches PO principle:
# "своя консоль без лицензий = baseline"). Slice = platform contribution /
# total contribution (primary 1.0 + secondary bonuses).
static func _compute_royalty_total(gross_revenue: float, selected_platforms: Array) -> float:
	if selected_platforms.is_empty():
		return 0.0
	var contributions: Array[float] = []
	contributions.append(1.0)
	for i in range(1, selected_platforms.size()):
		var plat_id: String = String(selected_platforms[i])
		var ff_id: String = _form_factor_of(plat_id)
		if ff_id == "":
			contributions.append(0.0)
			continue
		var profile: Dictionary = PlatformsManager.form_factor_profile(ff_id)
		var bonus: float = _audience_bonus_share_of(plat_id)
		contributions.append(float(profile.get("audience_mult", 1.0)) * bonus)
	var total_contrib: float = 0.0
	for c in contributions:
		total_contrib += c
	if total_contrib <= 0.0:
		return 0.0
	var royalty_total: float = 0.0
	for i in selected_platforms.size():
		var plat_id: String = String(selected_platforms[i])
		var slice: float = contributions[i] / total_contrib
		var royalty_pct: int = PlatformsManager.royalty_pct(plat_id)
		royalty_total += gross_revenue * slice * (float(royalty_pct) / 100.0)
	return royalty_total


# Form factor lookup. Own console uses "home" as a sensible default (Hardware Lab
# stores the player-chosen form factor in GameState; that integration lands later).
static func _form_factor_of(platform_id: String) -> String:
	if PlatformsManager.is_own_console(platform_id):
		return "home"
	var p: Dictionary = PlatformsManager.get_platform(platform_id)
	return String(p.get("form_factor", ""))


# Incremental audience contribution when this platform is added on top of a
# primary pick. Own console as a secondary makes no economic sense (player ships
# on it as primary), so 0. Licensed platforms contribute their base_audience_share
# (data-driven, typically 0.2..0.4).
static func _audience_bonus_share_of(platform_id: String) -> float:
	if PlatformsManager.is_own_console(platform_id):
		return 0.0
	var p: Dictionary = PlatformsManager.get_platform(platform_id)
	return float(p.get("base_audience_share", 0.0))


# Revenue for a port release on a single target platform.
# Ports arrive after the day-one hype window, so audience reach is capped by a
# decay factor. Editions / franchise / hype multipliers are intentionally excluded:
# the port is a follow-up delivery, not a new launch event.
const PORT_RATING_DECAY: float = 0.6

static func compute_port_revenue(target_platform: String, rating: float) -> float:
	if target_platform == "":
		return 0.0
	var ff_id: String = _form_factor_of(target_platform)
	if ff_id == "":
		return 0.0
	var profile: Dictionary = PlatformsManager.form_factor_profile(ff_id)
	# Own console as port target gets full audience contribution; licensed targets
	# use their data-driven base_audience_share as the incremental reach fraction.
	var bonus_share: float
	if PlatformsManager.is_own_console(target_platform):
		bonus_share = 1.0
	else:
		bonus_share = _audience_bonus_share_of(target_platform)
	var port_audience: float = float(profile.get("audience_mult", 1.0)) * bonus_share
	var rating_factor: float = clampf(rating / 100.0, 0.0, 1.5)
	# 1000.0 scales the audience fraction to a unit-copy count comparable to the
	# main compute_revenue path (which uses a raw console audience in the thousands).
	var gross: float = port_audience * rating_factor * PORT_RATING_DECAY * PRICE_PER_COPY * 1000.0
	var royalty_pct: int = PlatformsManager.royalty_pct(target_platform)
	return gross * (1.0 - float(royalty_pct) / 100.0)
