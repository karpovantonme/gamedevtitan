extends Node
# class_name intentionally omitted — this Node is registered as the autoload
# singleton CompetitorGames, so the global name already exists.

# Autoload singleton — single source of truth for every released game in the industry.
#
# Public API:
#   CompetitorGames.get_all() -> Array[CompetitorGame]
#   CompetitorGames.filter(genre, era_id, year_from, year_to) -> Array[CompetitorGame]
#   CompetitorGames.generate_sparkline(game_id, peak, length) -> Array[float]
#
# Competitor data: AntigravityContent.competitor_releases (~300 entries).
# Player data:     GameState.released_games.
# Cache is invalidated on GameState.project_released.

const CompetitorGameScript: GDScript = preload("res://scripts/models/competitor_game.gd")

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

# All games (competitors + player). Cache rebuilt on first call and after invalidation.
func get_all() -> Array:
	if _cache_dirty:
		_rebuild_cache()
	return _cache.duplicate()


# Filter by genre, era and year range. Empty string / 0 means "any".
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


# Deterministic sparkline: 16 points, peak at week_peak, exponential decay afterwards.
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

	# 2. Player releases from GameState.released_games. The array holds
	# ReleasedGame objects, not Dictionaries — build a proxy dict with the
	# keys fill_from_player_release expects.
	var player_games: Variant = GameState.get("released_games")
	if player_games is Array:
		for d in player_games:
			var g: RefCounted = CompetitorGameScript.new()
			if d is Dictionary:
				# Fallback path — element is a Dictionary (e.g. after from_dict deserialize).
				g.fill_from_player_release(d)
			else:
				# Normal path — element is a ReleasedGame object.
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
