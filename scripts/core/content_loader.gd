extends Node

# Autoload "ContentLoader". Loads all data/*.json files; content lives in JSON,
# not hard-coded in GDScript.

const PATH_CONSOLES: String = "res://data/consoles.json"
const PATH_GENRES: String = "res://data/genres.json"
const PATH_THEMES: String = "res://data/themes.json"
const PATH_ERAS: String = "res://data/eras.json"
const PATH_CRITICS: String = "res://data/critics.json"
const PATH_EVENT_FLAVOR: String = "res://data/event_flavor.json"
const PATH_UI_STRINGS: String = "res://data/ui_strings.json"
const PATH_DEV_EVENTS: String = "res://data/dev_events.json"
const PATH_PUBLICATIONS: String = "res://data/publications.json"
# Optional — when missing, EditionsManager falls back to in-code constants.
const PATH_EDITIONS: String = "res://data/editions.json"
# Optional — when missing, PlatformsManager falls back to in-code constants.
const PATH_PLATFORMS: String = "res://data/platforms.json"

var consoles: Dictionary = {}  # id -> {name, audience, power, era_id, release_year, obsolete_year, genre_bias}
var genres: Dictionary = {}    # id -> {name, stage_weights}
var themes: Dictionary = {}    # id -> {name, genre_fit}
var eras: Dictionary = {}      # id -> {name, start_year, end_year, tech_baseline, [tagline]}
# All three narrative files are optional — managers fall back to in-code constants if missing.
var critics: Dictionary = {}      # id -> {name, archetype, description, quotes:{high,good,medium,low}, [remaster_quote]}
var event_flavor: Dictionary = {} # event_type -> {variations:[{summary, options_summary:{key:text}}], [by_genre/by_age]}
var ui_strings: Dictionary = {}   # category -> Array[String] or dict
# event_type -> {variations:[{summary, options:[{key,label_pattern,summary,effects}]}], applicable_when?}
var dev_events: Dictionary = {}
var publications: Dictionary = {}  # id -> {name, circulation, editorial_policy, ...}
# Raw root with "editions" and "components" arrays; order is preserved for deterministic UI rendering.
var editions_raw: Dictionary = {}  # {editions: [...], components: [...]}
# Raw root: {form_factors, licensed_platforms, port_formula, exclusive, own_console}.
# Kept unindexed so PlatformsManager can read each branch on demand.
var platforms_raw: Dictionary = {}

var _loaded: bool = false


func _ready() -> void:
	load_all()


func load_all() -> void:
	consoles = _load_collection(PATH_CONSOLES, "consoles")
	genres = _load_collection(PATH_GENRES, "genres")
	themes = _load_collection(PATH_THEMES, "themes")
	eras = _load_collection(PATH_ERAS, "eras")
	# Optional files — absence is not an error; managers use in-code fallback.
	critics = _load_collection_optional(PATH_CRITICS, "critics")
	event_flavor = _load_dict_optional(PATH_EVENT_FLAVOR)
	ui_strings = _load_dict_optional(PATH_UI_STRINGS)
	dev_events = _load_dict_optional(PATH_DEV_EVENTS)
	publications = _load_collection_optional(PATH_PUBLICATIONS, "publications")
	editions_raw = _load_dict_optional(PATH_EDITIONS)
	platforms_raw = _load_dict_optional(PATH_PLATFORMS)
	_loaded = true
	var ff_count: int = 0
	var lp_count: int = 0
	var ff_v: Variant = platforms_raw.get("form_factors", [])
	if typeof(ff_v) == TYPE_ARRAY:
		ff_count = (ff_v as Array).size()
	var lp_v: Variant = platforms_raw.get("licensed_platforms", [])
	if typeof(lp_v) == TYPE_ARRAY:
		lp_count = (lp_v as Array).size()
	print("[ContentLoader] consoles=%d genres=%d themes=%d eras=%d critics=%d event_flavor=%d ui_strings=%d dev_events=%d publications=%d editions=%d components=%d form_factors=%d licensed_platforms=%d" % [
		consoles.size(), genres.size(), themes.size(), eras.size(),
		critics.size(), event_flavor.size(), ui_strings.size(), dev_events.size(),
		publications.size(), editions().size(), edition_components().size(),
		ff_count, lp_count,
	])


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


func get_critic(id: String) -> Dictionary:
	return critics.get(id, {})


func get_event_flavor(event_type: String) -> Dictionary:
	return event_flavor.get(event_type, {})


func get_ui_strings(category: String) -> Variant:
	return ui_strings.get(category, null)


func get_publication(id: String) -> Dictionary:
	return publications.get(id, {})


# Returns Array[Dictionary]; empty when editions.json is absent — EditionsManager
# falls back to in-code constants in that case.
func editions() -> Array:
	var arr: Variant = editions_raw.get("editions", [])
	if typeof(arr) != TYPE_ARRAY:
		return []
	return arr as Array


func edition_components() -> Array:
	var arr: Variant = editions_raw.get("components", [])
	if typeof(arr) != TYPE_ARRAY:
		return []
	return arr as Array


func get_dev_event(event_type: String) -> Dictionary:
	return dev_events.get(event_type, {})


func dev_event_types() -> Array:
	return dev_events.keys()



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


# Absence or parse error is not fatal — managers use their in-code fallback.
func _load_collection_optional(path: String, key: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("ContentLoader: cannot open optional %s (err=%d)" % [path, FileAccess.get_open_error()])
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("ContentLoader: JSON root is not an object in %s" % path)
		return {}
	if not parsed.has(key):
		push_warning("ContentLoader: missing key '%s' in optional %s" % [key, path])
		return {}
	var arr: Variant = parsed[key]
	if typeof(arr) != TYPE_ARRAY:
		push_warning("ContentLoader: '%s' must be array in %s" % [key, path])
		return {}
	var result: Dictionary = {}
	for item in arr:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		if not item.has("id"):
			continue
		result[str(item["id"])] = item
	return result


# Loads a flat Dictionary (arbitrary keys at root). Absence is OK.
func _load_dict_optional(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("ContentLoader: cannot open optional %s (err=%d)" % [path, FileAccess.get_open_error()])
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("ContentLoader: JSON root is not an object in %s" % path)
		return {}
	# Strip _comment keys that some JSON files include as authoring notes.
	var result: Dictionary = parsed
	if result.has("_comment"):
		result.erase("_comment")
	return result
