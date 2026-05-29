extends Node

# ContentLoader — загрузка data/*.json (autoload).
# Принцип «движок + данные»: контент — в JSON, код не зашивает названия.

const PATH_CONSOLES: String = "res://data/consoles.json"
const PATH_GENRES: String = "res://data/genres.json"
const PATH_THEMES: String = "res://data/themes.json"
const PATH_ERAS: String = "res://data/eras.json"
# P7-нарратив: data-driven тексты.
const PATH_CRITICS: String = "res://data/critics.json"
const PATH_EVENT_FLAVOR: String = "res://data/event_flavor.json"
const PATH_UI_STRINGS: String = "res://data/ui_strings.json"
# P10-S2 — события «наполненной середины» проекта.
const PATH_DEV_EVENTS: String = "res://data/dev_events.json"
# P15-B: издания прессы.
const PATH_PUBLICATIONS: String = "res://data/publications.json"
# P20-A1: типы изданий (4) + компоненты упаковки (10). Опциональный — если файла
# нет, EditionsManager возвращает встроенный fallback из in-code констант.
const PATH_EDITIONS: String = "res://data/editions.json"
# Pass 22 / A1: platforms and licenses. Optional — when missing, PlatformsManager
# falls back to in-code constants.
const PATH_PLATFORMS: String = "res://data/platforms.json"

var consoles: Dictionary = {}  # id -> {name, audience, power, era_id, release_year, obsolete_year, genre_bias}
var genres: Dictionary = {}    # id -> {name, stage_weights}
var themes: Dictionary = {}    # id -> {name, genre_fit}
var eras: Dictionary = {}      # id -> {name, start_year, end_year, tech_baseline, [tagline]}
# P7-нарратив: data-driven нарратив. Все три файла опциональны — managers имеют
# in-code fallback на случай, если файл не найден или сломан.
var critics: Dictionary = {}      # id -> {name, archetype, description, quotes:{high,good,medium,low}, [remaster_quote]}
var event_flavor: Dictionary = {} # event_type -> {variations:[{summary, options_summary:{key:text}}], [by_genre/by_age]}
var ui_strings: Dictionary = {}   # ключ-категория -> массив строк / dict
# P10-S2: dev_events — события активной разработки. Корень — Dictionary
# event_type -> {variations:[{summary, options:[{key,label_pattern,summary,effects}]}], applicable_when?}.
var dev_events: Dictionary = {}
# P15-B: издания прессы. Опционально — CriticsManager/PressRoom работают без него.
var publications: Dictionary = {}  # id -> {name, circulation, editorial_policy, ...}
# P20-A1: editions.json — корневой Dictionary с двумя ключами: "editions" (Array)
# и "components" (Array). Храним «как есть», без id-индексации, чтобы порядок
# изданий и компонентов был детерминирован (UI рисует в этом порядке).
var editions_raw: Dictionary = {}  # {editions: [...], components: [...]}
# Pass 22 / A1: platforms root — {form_factors, licensed_platforms, port_formula, exclusive, own_console}.
# Kept as raw Dictionary so PlatformsManager can read each branch on demand.
var platforms_raw: Dictionary = {}

var _loaded: bool = false


func _ready() -> void:
	load_all()


func load_all() -> void:
	consoles = _load_collection(PATH_CONSOLES, "consoles")
	genres = _load_collection(PATH_GENRES, "genres")
	themes = _load_collection(PATH_THEMES, "themes")
	eras = _load_collection(PATH_ERAS, "eras")
	# P7-нарратив: грузим опциональные data файлы. Отсутствие — не ошибка
	# (тогда managers упадут на in-code fallback).
	critics = _load_collection_optional(PATH_CRITICS, "critics")
	event_flavor = _load_dict_optional(PATH_EVENT_FLAVOR)
	ui_strings = _load_dict_optional(PATH_UI_STRINGS)
	# P10-S2: dev_events — опциональный. Отсутствие → DirectorEvents просто не
	# спавнит dev-события (in-project середина остаётся как было до P10-S2).
	dev_events = _load_dict_optional(PATH_DEV_EVENTS)
	# P15-B: издания прессы — опционально.
	publications = _load_collection_optional(PATH_PUBLICATIONS, "publications")
	# P20-A1: editions.json — корневой объект с editions+components массивами.
	editions_raw = _load_dict_optional(PATH_EDITIONS)
	# Pass 22 / A1: platforms.json — root object with form_factors / licensed_platforms / port_formula / exclusive / own_console.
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


# P7-нарратив: доступ к критику по id. Возвращает пустой Dict, если data-файл
# не загружен — managers сами решат через in-code fallback.
func get_critic(id: String) -> Dictionary:
	return critics.get(id, {})


# P7-нарратив: доступ к flavor-вариациям событий. Возвращает {} если нет.
func get_event_flavor(event_type: String) -> Dictionary:
	return event_flavor.get(event_type, {})


# P7-нарратив: доступ к UI-строкам.
func get_ui_strings(category: String) -> Variant:
	return ui_strings.get(category, null)


# P15-B: доступ к изданию по id.
func get_publication(id: String) -> Dictionary:
	return publications.get(id, {})


# P20-A1: editions list (4 типа). Возвращает Array of Dictionary; пустой если
# data/editions.json отсутствует — EditionsManager в этом случае использует
# встроенный fallback.
func editions() -> Array:
	var arr: Variant = editions_raw.get("editions", [])
	if typeof(arr) != TYPE_ARRAY:
		return []
	return arr as Array


# P20-A1: components list (10 компонентов упаковки).
func edition_components() -> Array:
	var arr: Variant = editions_raw.get("components", [])
	if typeof(arr) != TYPE_ARRAY:
		return []
	return arr as Array


# P10-S2: доступ к описанию dev-event (in-project event). {} если нет.
func get_dev_event(event_type: String) -> Dictionary:
	return dev_events.get(event_type, {})


# P10-S2: список зарегистрированных dev-event типов (для DirectorEvents выбора).
func dev_event_types() -> Array:
	return dev_events.keys()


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


# P7-нарратив: загрузить коллекцию из опционального data-файла. Отсутствие или
# ошибка — НЕ push_error, только лог. Managers упадут на in-code fallback.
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


# P7-нарратив: загрузить плоский Dictionary (event_flavor / ui_strings).
# Корень JSON — Dictionary с произвольными ключами. Опционально: отсутствие OK.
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
	# Возвращаем как есть — структура зависит от файла.
	# Чтобы не нести служебный ключ _comment, удаляем.
	var result: Dictionary = parsed
	if result.has("_comment"):
		result.erase("_comment")
	return result
