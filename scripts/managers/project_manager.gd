class_name ProjectManager
extends RefCounted

# Атом 1 карты механик: «Проект».
# Вход: решение игрока (жанр + тема + консоль + фокус), команда, технологии.
# Выход: готовая игра → Релиз.
# Не Node — статический помощник.


static func can_start(genre_id: String, theme_id: String, console_id: String) -> bool:
	if not ContentLoader.is_loaded():
		return false
	return ContentLoader.genres.has(genre_id) \
		and ContentLoader.themes.has(theme_id) \
		and ContentLoader.consoles.has(console_id)


# focus_weights — словарь stage -> вес. Сырые (не нормированные) значения,
# нормировку делает Project._init. Пустой словарь → равные доли.
static func start_project(title: String, genre_id: String, theme_id: String, console_id: String, focus_weights: Dictionary = {}) -> Project:
	if not can_start(genre_id, theme_id, console_id):
		push_error("ProjectManager.start_project: invalid selection (genre=%s theme=%s console=%s)" % [genre_id, theme_id, console_id])
		return null
	var week: int = TimeManager.current_week
	var project := Project.new(title, genre_id, theme_id, console_id, week, focus_weights)
	GameState.set_current_project(project)
	return project


# Утилита для UI и headless: дать списки выборов для меню.
static func available_choices() -> Dictionary:
	return {
		"genres": ContentLoader.genre_ids(),
		"themes": ContentLoader.theme_ids(),
		"consoles": ContentLoader.console_ids()
	}
