class_name ReleaseManager
extends RefCounted

# Атом 4 карты механик: «Релиз».
# Вход: готовая игра, выбор платформы (уже сделан в Project), тайминг (Фаза 1+).
# Выход: запись ReleasedGame с рейтингом и доходом; событие GameState.project_released.
# В Фазе 0 нет анонсов/предзаказов: релиз — это «отправить в прессу и в продажу».


static func can_release(project: Project) -> bool:
	if project == null:
		return false
	if project.is_released:
		return false
	return project.is_finished()


# Релизит проект: считает рейтинг, считает доход, регистрирует ReleasedGame.
# Доход считает SalesManager — Атомы 5 и 6 связаны через рейтинг.
static func release(project: Project) -> ReleasedGame:
	if not can_release(project):
		push_error("ReleaseManager.release: project не готов к релизу")
		return null
	var rating: int = PressRating.score(project)
	var revenue: float = SalesManager.compute_revenue(project, rating)
	var week: int = TimeManager.current_week
	project.is_released = true
	project.week_released = week
	var released := ReleasedGame.new(
		project.title,
		project.genre_id,
		project.theme_id,
		project.console_id,
		rating,
		revenue,
		week,
	)
	GameState.record_release(released)
	GameState.add_money(revenue)
	# Текущий проект «закрывается» — игрок может начать новый.
	GameState.current_project = null
	return released
