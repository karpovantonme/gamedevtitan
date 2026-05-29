class_name ProjectManager
extends RefCounted

# Атом 1 карты механик: «Проект».
# Вход: решение игрока (жанр + тема + консоль + фокус), команда, технологии.
# Выход: готовая игра → Релиз.
# Не Node — статический помощник.

# P4: символическая цена старта проекта — «дизайн-концепт, прототип, пейпер-работы».
# Не зависит от слайдеров/жанра — единый регулятор стоимости остаётся через
# payroll × weeks (см. EconomyForecast.predict_total_cost). Артдир P4, Задача 4:
# «$ 1000 — это символическая сумма (≈0.5-1 неделя payroll маленькой команды)».
const PROJECT_START_COST: float = 1000.0


static func can_start(genre_id: String, theme_id: String, console_id: String) -> bool:
	if not ContentLoader.is_loaded():
		return false
	# Пролог (рубеж 7) должен быть завершён, иначе студия ещё не основана.
	if GameState.prologue_state == "in_progress":
		return false
	# Финал не разрешает новые проекты — игра идёт по своему руслу.
	# Reads canonical finale_layer via FinaleManager (legacy String mirror is gone).
	if FinaleManager.is_finale_active():
		return false
	if not (ContentLoader.genres.has(genre_id) and ContentLoader.themes.has(theme_id) and ContentLoader.consoles.has(console_id)):
		return false
	# Платформа должна быть доступна в текущем году (release_year ≤ now ≤ obsolete_year).
	if not EraManager.is_console_available(console_id, TimeManager.get_year()):
		return false
	# P4: денег должно хватить на стартовый взнос.
	if GameState.money < PROJECT_START_COST:
		return false
	return true


# focus_weights — словарь stage -> вес. Сырые (не нормированные) значения,
# нормировку делает Project._init. Пустой словарь → равные доли.
# parent_franchise_id — если задан, проект стартует как сиквел: жанр и имя
# берутся из франшизы, тема и консоль остаются на выбор игрока.
static func start_project(title: String, genre_id: String, theme_id: String, console_id: String, focus_weights: Dictionary = {}, parent_franchise_id: String = "") -> Project:
	var effective_genre: String = genre_id
	var effective_title: String = title
	if parent_franchise_id != "":
		if not GameState.franchises.has(parent_franchise_id):
			push_error("ProjectManager.start_project: франшиза '%s' не найдена" % parent_franchise_id)
			return null
		# Сиквел наследует жанр серии и автоматически именуется следующей частью.
		effective_genre = FranchiseManager.genre_for_franchise(parent_franchise_id)
		effective_title = FranchiseManager.next_sequel_title(parent_franchise_id)
	if not can_start(effective_genre, theme_id, console_id):
		push_error("ProjectManager.start_project: invalid selection (genre=%s theme=%s console=%s)" % [effective_genre, theme_id, console_id])
		return null
	# P4: списываем стартовый взнос ДО создания проекта. spend_money может уйти
	# в минус, но can_start уже проверил GameState.money >= PROJECT_START_COST,
	# поэтому реально баланс упадёт максимум до 0.
	GameState.spend_money(PROJECT_START_COST)
	var week: int = TimeManager.current_week
	var project := Project.new(effective_title, effective_genre, theme_id, console_id, week, focus_weights, parent_franchise_id)
	GameState.set_current_project(project)
	# Сиквел получает стартовый хайп от веса франшизы (рубеж 4, решение D).
	if parent_franchise_id != "":
		var weight: float = FranchiseManager.compute_weight(parent_franchise_id)
		var bonus: float = clampf((weight - 50.0) * 0.5, 0.0, 100.0)
		if bonus > 0.0:
			HypeManager.apply_franchise_bonus(bonus, parent_franchise_id, weight)
	return project


# Утилита для UI и headless: дать списки выборов для меню.
# Консоли отфильтрованы по текущему году — нельзя выбрать ещё не вышедшую или устаревшую.
static func available_choices() -> Dictionary:
	return {
		"genres": ContentLoader.genre_ids(),
		"themes": ContentLoader.theme_ids(),
		"consoles": EraManager.available_console_ids(TimeManager.get_year()),
	}
