extends Node

# ContentLoader — загрузка data/*.json (autoload).
# Принцип «движок + данные»: контент — в JSON, код не зашивает названия.

const PATH_CONSOLES: String = "res://data/consoles.json"
const PATH_GENRES: String = "res://data/genres.json"
const PATH_THEMES: String = "res://data/themes.json"
const PATH_ERAS: String = "res://data/eras.json"

var consoles: Dictionary = {}  # id -> {name, audience, power, era_id, release_year, obsolete_year, genre_bias}
var genres: Dictionary = {}    # id -> {name, stage_weights}
var themes: Dictionary = {}    # id -> {name, genre_fit}
var eras: Dictionary = {}      # id -> {name, start_year, end_year, tech_baseline}

var _loaded: bool = false


func _ready() -> void:
	load_all()


func load_all() -> void:
	consoles = _load_collection(PATH_CONSOLES, "consoles")
	genres = _load_collection(PATH_GENRES, "genres")
	themes = _load_collection(PATH_THEMES, "themes")
	eras = _load_collection(PATH_ERAS, "eras")
	_loaded = true
	print("[ContentLoader] consoles=%d genres=%d themes=%d eras=%d" % [consoles.size(), genres.size(), themes.size(), eras.size()])


func is_loaded() -> bool:
	return _loaded


func console_ids() -> Array:
	return consoles.keys()


func genre_ids() -> Array:
	return genres.keys()


func theme_ids() -> Array:
	return themes.keys()


func era_ids() -> Array:
	return eras.keys()


func get_console(id: String) -> Dictionary:
	return consoles.get(id, {})


func get_genre(id: String) -> Dictionary:
	return genres.get(id, {})


func get_theme(id: String) -> Dictionary:
	return themes.get(id, {})


func get_era(id: String) -> Dictionary:
	return eras.get(id, {})


# --- internals ---

func _load_collection(path: String, key: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("ContentLoader: file not found: %s" % path)
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("ContentLoader: cannot open %s (err=%d)" % [path, FileAccess.get_open_error()])
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("ContentLoader: JSON root is not an object in %s" % path)
		return {}
	if not parsed.has(key):
		push_error("ContentLoader: missing key '%s' in %s" % [key, path])
		return {}
	var arr: Variant = parsed[key]
	if typeof(arr) != TYPE_ARRAY:
		push_error("ContentLoader: '%s' must be array in %s" % [key, path])
		return {}
	var result: Dictionary = {}
	for item in arr:
		if typeof(item) != TYPE_DICTIONARY:
			push_warning("ContentLoader: skipping non-object entry in %s" % path)
			continue
		if not item.has("id"):
			push_warning("ContentLoader: entry without id in %s" % path)
			continue
		var id_value: String = str(item["id"])
		if result.has(id_value):
			push_warning("ContentLoader: duplicate id '%s' in %s" % [id_value, path])
		result[id_value] = item
	return result
