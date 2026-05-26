class_name CompetitorGame
extends RefCounted

# Проход 17 / B — модель одного релиза индустрии (конкурент или игрок).
# Используется CompetitorGames-синглтоном и GamesBrowser.
#
# Два режима создания:
#   CompetitorGame.new()  — пустой объект, заполняется вручную
#   CompetitorGame.make_from_antigravity(d)  — из словаря AntigravityContent
#   CompetitorGame.make_from_player(d)       — из словаря GameState.released_games

var id: String        = ""
var title: String     = ""
var studio: String    = ""
var genre: String     = ""
var year: int         = 0
var platform: String  = ""
var rating: int       = 0
var sales: float      = 0.0
var era_id: String    = ""
var theme_id: String  = ""
var is_player: bool   = false
var etalon: String    = ""


# --- Fabric helpers (static-free; вызываются снаружи) ----------------------

# Заполнить из словаря AntigravityContent (конкурент).
func fill_from_antigravity(d: Dictionary) -> void:
	is_player = false
	id        = str(d.get("id", ""))
	title     = str(d.get("name", d.get("title", "")))
	studio    = str(d.get("developer", d.get("studio", "")))
	genre     = str(d.get("genre", ""))
	year      = int(d.get("year", 0))
	platform  = str(d.get("platform", ""))
	era_id    = str(d.get("era", ""))
	etalon    = str(d.get("etalon", ""))
	# rating / sales — детерминированно из id.
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(hash(id))
	rating    = rng.randi_range(38, 98)
	sales     = float(rng.randi_range(5, 500)) * 1000.0
	theme_id  = _theme_from_genre(genre)


# Заполнить из словаря GameState.released_games (игрок).
func fill_from_player_release(d: Dictionary) -> void:
	is_player = true
	id        = str(d.get("id", "player_%s" % str(d.get("title", "game"))))
	title     = str(d.get("title", ""))
	studio    = "Ваша студия"
	genre     = str(d.get("genre", ""))
	year      = int(d.get("year", 0))
	platform  = str(d.get("console", ""))
	rating    = int(d.get("rating", 0))
	sales     = float(d.get("sales", d.get("sales_units", 0.0)))
	era_id    = str(d.get("era_id", _era_from_year(year)))
	theme_id  = str(d.get("theme", ""))
	etalon    = ""


# --- Helpers ----------------------------------------------------------------

func _era_from_year(y: int) -> String:
	if y <= 1982:
		return "era_dawn"
	elif y <= 1990:
		return "era_8bit"
	elif y <= 1995:
		return "era_16bit"
	elif y <= 2000:
		return "era_3d"
	elif y <= 2006:
		return "era_online"
	elif y <= 2012:
		return "era_modern"
	elif y <= 2018:
		return "era_hd"
	else:
		return "era_future"


func _theme_from_genre(g: String) -> String:
	match g:
		"rpg":        return "fantasy"
		"strategy":   return "historical"
		"shooter":    return "military"
		"racing":     return "sports"
		"sports":     return "sports"
		"simulation": return "business"
		"puzzle":     return "mystery"
		"platformer": return "fairytale"
		"adventure":  return "sci_fi"
		"action":     return "dystopia"
		_:            return "sci_fi"
