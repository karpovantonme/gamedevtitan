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


func _init(p_title: String, p_genre: String, p_theme: String, p_console: String, p_rating: int, p_revenue: float, p_week: int) -> void:
	title = p_title
	genre_id = p_genre
	theme_id = p_theme
	console_id = p_console
	rating = p_rating
	revenue = p_revenue
	week_released = p_week
