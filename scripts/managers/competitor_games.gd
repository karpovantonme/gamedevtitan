extends Node
# class_name не задаётся — имя совпадает с autoload-синглтоном CompetitorGames.

# CompetitorGames — autoload-синглтон. Источник истины по всем играм индустрии.

const CompetitorGameScript: GDScript = preload("res://scripts/models/competitor_game.gd")
# Проход 17 / B.
#
# API (публичный):
#   CompetitorGames.get_all() -> Array[CompetitorGame]
#   CompetitorGames.filter(genre, era_id, year_from, year_to) -> Array[CompetitorGame]
#   CompetitorGames.generate_sparkline(game_id, peak, length) -> Array[float]
#
# Данные конкурентов: AntigravityContent.competitor_releases (300 шт).
# Данные игрока:     GameState.released_games.
# Кэш инвалидируется сигналом GameState.game_released.

var _cache: Array      = []   # Array[CompetitorGame]
var _cache_dirty: bool = true


func _ready() -> void:
	if GameState.has_signal("project_released"):
		GameState.project_released.connect(func(_rg): _cache_dirty = true)
	# Invalidate when the game year advances so newly "released" competitor
	# games (year <= current_game_year) become visible without restarting.
	if TimeManager.has_signal("year_changed"):
		TimeManager.year_changed.connect(func(_yr): _cache_dirty = true)


# ---------------------------------------------------------------------------
# API
# ---------------------------------------------------------------------------

# Все игры (конкуренты + игрок). Кэш перестраивается при first-call и после инвалидации.
func get_all() -> Array:
	if _cache_dirty:
		_rebuild_cache()
	return _cache.duplicate()


# Фильтр по жанру, эпохе, диапазону лет (пустая строка / 0 = «любой»).
func filter(
	genre: String = "",
	era_id: String = "",
	year_from: int = 0,
	year_to: int = 0
) -> Array:
	var result: Array = []
	for g in get_all():
		if genre != "" and g.genre != genre:
			continue
		if era_id != "" and g.era_id != era_id:
			continue
		if year_from > 0 and g.year < year_from:
			continue
		if year_to > 0 and g.year > year_to:
			continue
		result.append(g)
	return result


# Детерминированная sparkline: 16 точек — peak на week_peak, затухание × decay.
static func generate_sparkline(game_id: String, peak: float = 100.0, length: int = 16) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(hash(game_id))
	var week_peak: int = rng.randi_range(0, 2)
	var decay: float   = rng.randf_range(0.65, 0.85)
	var noise: float   = peak * 0.12
	var result: Array  = []
	for i: int in length:
		var v: float
		if i < week_peak:
			v = peak * lerp(0.3, 1.0, float(i) / float(max(1, week_peak)))
		elif i == week_peak:
			v = peak
		else:
			v = peak * pow(decay, i - week_peak)
		v += rng.randf_range(-noise, noise)
		result.append(maxf(0.0, v))
	return result


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _rebuild_cache() -> void:
	_cache.clear()

	# 1. Competitor releases from AntigravityContent.
	# Only include games released on or before the current in-game year —
	# this prevents future games (e.g. 2016) from appearing in a 1993 session.
	var current_game_year: int = TimeManager.get_year()
	var ac: Node = _get_node_in_tree("AntigravityContent")
	if ac != null:
		var releases: Array = ac.get("competitor_releases")
		if releases is Array:
			for d in releases:
				if d is Dictionary:
					var release_year: int = int(d.get("year", 0))
					if release_year > current_game_year:
						continue  # defer until timeline catches up
					var g: RefCounted = CompetitorGameScript.new()
					g.fill_from_antigravity(d)
					_cache.append(g)

	# 2. Игроковые релизы из GameState.released_games.
	# released_games содержит объекты ReleasedGame (не Dictionary).
	# Строим промежуточный словарь с ключами которые ожидает fill_from_player_release.
	var player_games: Variant = GameState.get("released_games")
	if player_games is Array:
		for d in player_games:
			var g: RefCounted = CompetitorGameScript.new()
			if d is Dictionary:
				# Fallback: если элемент — словарь (например, после from_dict deserialize).
				g.fill_from_player_release(d)
			else:
				# Нормальный путь: элемент — ReleasedGame (объект).
				var proxy: Dictionary = {
					"title":    d.title,
					"genre":    d.genre_id,
					"year":     TimeManager.START_YEAR + int(d.week_released / TimeManager.WEEKS_PER_YEAR),
					"console":  d.console_id,
					"rating":   d.rating,
					"sales":    float(d.sales_units),
					"era_id":   "",
					"theme":    d.theme_id,
				}
				g.fill_from_player_release(proxy)
			_cache.append(g)

	_cache_dirty = false


func _get_node_in_tree(node_name: String) -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(node_name)
