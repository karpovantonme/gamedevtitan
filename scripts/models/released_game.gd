class_name ReleasedGame
extends RefCounted

# Запись о выпущенной игре. Хранится в GameState.released_games.
# Поля franchise_id/sequel_number — рубеж 4 (наследие студии).

var title: String
var genre_id: String
var theme_id: String
var console_id: String
var rating: int        # 0..100, оценка прессы
var revenue: float     # доход с релиза
var week_released: int
var franchise_id: String = ""        # пустая строка = франшиза ещё не создана/не привязана
var sequel_number: int = 0           # 1 = первая часть серии, 2 = II, и т.д.
var remaster_released: bool = false  # исходная игра пережила ремастер/re-release (постоянный)
var retro_cooldown_until_week: int = 0  # «Пропустить волну» ставит кулдаун, чтобы не долбило каждый год
# P10-E1: единый источник истины для «проданных копий». Раньше tooltip миниатюры
# считал copies = revenue / PRICE_PER_COPY, release_modal — audience * rating_factor * hype_mult.
# Числа разные → игрок видит discrepancy. Теперь sales_units проставляется в ReleaseManager
# один раз и читается обоими UI (tooltip + release modal).
var sales_units: int = 0
# P20-A6: выбор дистрибуции после релиза. Значения:
#   "self_publish"         — 100% выручки нам (по умолчанию).
#   "publisher:<pub_id>"   — 60% выручки (40% издателю) + marketing_boost 1.3×.
#   "skipped"              — игрок нажал «Пропустить», treated как self_publish.
var distribution_choice: String = "self_publish"
# P20-A6: маркетинговый буст от издателя. 1.0 = нет буста, 1.3 = +30% хайп/фанбаза.
# Применяется в будущих тиках хайп-менеджера; пока хранится для будущего использования.
var marketing_boost: float = 1.0
# Pass 27 — milestone indices this game has crossed (LegacyManager thresholds).
# Index aligns with LegacyManager.MILESTONE_THRESHOLDS / MILESTONE_LABELS.
# Optional field — empty array for legacy saves and games released before the
# milestones feature.
var milestones_passed: Array[int] = []


func _init(p_title: String, p_genre: String, p_theme: String, p_console: String, p_rating: int, p_revenue: float, p_week: int) -> void:
	title = p_title
	genre_id = p_genre
	theme_id = p_theme
	console_id = p_console
	rating = p_rating
	revenue = p_revenue
	week_released = p_week


# P8-S1: сериализация для save.json.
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


# P8-S1: восстановление выпущенной игры из dict.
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
	# milestones_passed — optional; defaults to empty for legacy saves.
	var raw_ms: Variant = d.get("milestones_passed", [])
	if raw_ms is Array:
		var ms: Array[int] = []
		for v in raw_ms:
			ms.append(int(v))
		rg.milestones_passed = ms
	return rg
