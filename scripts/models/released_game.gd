class_name ReleasedGame
extends RefCounted

# Запись о выпущенной игре. Хранится в GameState.released_games.

var title: String
var genre_id: String
var theme_id: String
var console_id: String
var rating: int        # 0..100, оценка прессы
var revenue: float     # доход с релиза
var week_released: int


func _init(p_title: String, p_genre: String, p_theme: String, p_console: String, p_rating: int, p_revenue: float, p_week: int) -> void:
	title = p_title
	genre_id = p_genre
	theme_id = p_theme
	console_id = p_console
	rating = p_rating
	revenue = p_revenue
	week_released = p_week
