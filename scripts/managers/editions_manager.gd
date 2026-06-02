class_name EditionsManager
extends RefCounted

# Editions system. 4 edition types × 10 component types = modular cost / print
# run / revenue calculation. Data-driven through data/editions.json.
#
# Architecture:
#   • Static methods (EraManager pattern) — no state, no nodes.
#   • Source of truth: ContentLoader.editions() + ContentLoader.edition_components().
#   • Fallback (when data/editions.json is missing/broken): empty arrays, the
#     legacy release_manager branch handles projects without selected_editions.
#
# Revenue contract:
#   compute_total_revenue(project, base_audience, rating)
#     -> {total_revenue, per_edition: [...]}.
#   Each per_edition entry: {edition_id, copies, gross_revenue, cost, profit}.

# In-code fallback for when data/editions.json is missing or broken — a safety
# net, not the source of truth.
#
# Two multiplier roles to keep straight:
#   • EDITION_AUDIENCE_BONUS (below) is the ONLY source of truth for the
#     revenue calculation (through compute_total_audience_multiplier ->
#     SalesManager).
#   • copies_multiplier is UI-only — per-edition print-run forecast inside
#     edition_packaging.gd. NOT part of the money calculation. If the packaging
#     UI moves over to EDITION_AUDIENCE_BONUS the field can be dropped from
#     both the fallback and data/editions.json.
const _FALLBACK_EDITIONS: Array = [
	{"id": "digital",    "name": "Цифровое",      "base_price": 19.99, "base_cost": 0.50, "copies_multiplier": 3.0,  "default_active": true,  "min_era": "era_online"},  # copies_multiplier — UI-only forecast, see edition_packaging.gd
	{"id": "standard",   "name": "Стандартное",   "base_price": 39.99, "base_cost": 5.00, "copies_multiplier": 1.0,  "default_active": true,  "min_era": null},
	{"id": "deluxe",     "name": "Делюкс",        "base_price": 59.99, "base_cost": 12.00,"copies_multiplier": 0.4,  "default_active": false, "min_era": null},
	{"id": "collectors", "name": "Коллекционное", "base_price": 99.99, "base_cost": 25.00,"copies_multiplier": 0.15, "default_active": false, "min_era": null},
]
const _FALLBACK_COMPONENTS: Array = [
	{"id": "manual_bw",        "name": "Руководство ч/б",        "price": 0.50, "category": "print"},
	{"id": "manual_color",     "name": "Руководство цветное",    "price": 1.00, "category": "print"},
	{"id": "poster",           "name": "Плакат",                  "price": 0.25, "category": "print"},
	{"id": "sticker",          "name": "Наклейка",                "price": 0.30, "category": "print"},
	{"id": "map",              "name": "Карта мира игры",         "price": 0.50, "category": "print"},
	{"id": "playing_cards",    "name": "Игральные карты",         "price": 0.80, "category": "physical"},
	{"id": "button_badge",     "name": "Значок",                  "price": 1.00, "category": "physical"},
	{"id": "key_ring",         "name": "Брелок",                  "price": 1.20, "category": "physical"},
	{"id": "soundtrack",       "name": "Саундтрек на CD",         "price": 2.00, "category": "media"},
	{"id": "collector_figure", "name": "Коллекционная фигурка",   "price": 2.50, "category": "physical"},
]

# Local copy of SalesManager.RATING_EXPONENT so this module doesn't take a
# circular dependency. Keep in sync with the original when changed.
const RATING_EXPONENT_FOR_EDITIONS: float = 1.4

# Audience multipliers per edition (additive). Editions broaden the audience
# rather than running parallel revenue streams:
#   digital    +0.5  (mass impulse buyers)
#   standard   +1.0  (base audience — always the core)
#   deluxe     +0.3  (series / genre fans)
#   collectors +0.1  (hardcore collectors)
# All four active -> multiplier = 1.9 -> revenue ~+90% vs standard alone.
const EDITION_AUDIENCE_BONUS: Dictionary = {
	"digital":    0.5,
	"standard":   1.0,
	"deluxe":     0.3,
	"collectors": 0.1,
}


# Combined audience multiplier for a set of active editions.
# Empty set -> 1.0 (base audience, no editions).
# Floor at max(1.0, sum) as defense-in-depth. The editions modal locks "standard"
# on, but a corrupted save or a future UI path might send {deluxe, collectors}
# = 0.4 — we never want the multiplier to drop below the base 1.0 (it would
# punish the player for picking premium editions). The UI already guards this;
# this is the belt-and-braces backstop.
static func compute_total_audience_multiplier(active_editions: Array) -> float:
	if active_editions.is_empty():
		return 1.0
	var sum: float = 0.0
	for ed_id in active_editions:
		sum += float(EDITION_AUDIENCE_BONUS.get(String(ed_id), 0.0))
	return maxf(1.0, sum)


# All four editions. Loaded from ContentLoader; falls back to in-code defaults.
static func get_editions() -> Array:
	var arr: Array = []
	if ContentLoader != null and ContentLoader.is_loaded():
		arr = ContentLoader.editions()
	if arr.is_empty():
		return _FALLBACK_EDITIONS
	return arr


# All ten packaging components.
static func get_components() -> Array:
	var arr: Array = []
	if ContentLoader != null and ContentLoader.is_loaded():
		arr = ContentLoader.edition_components()
	if arr.is_empty():
		return _FALLBACK_COMPONENTS
	return arr


# Components in a category ("print", "physical", "media").
static func get_components_by_category(category: String) -> Array:
	var out: Array = []
	for comp in get_components():
		if String(comp.get("category", "")) == category:
			out.append(comp)
	return out


# Look up an edition definition by id.
static func get_edition(edition_id: String) -> Dictionary:
	for ed in get_editions():
		if String(ed.get("id", "")) == edition_id:
			return ed
	return {}


# Look up a component definition by id.
static func get_component(component_id: String) -> Dictionary:
	for comp in get_components():
		if String(comp.get("id", "")) == component_id:
			return comp
	return {}


# Per-copy edition cost = base_cost + sum of selected component prices.
# components — Array[String] (component_id) or empty.
static func compute_edition_cost(edition_id: String, components: Array) -> float:
	var ed: Dictionary = get_edition(edition_id)
	if ed.is_empty():
		return 0.0
	var total: float = float(ed.get("base_cost", 0.0))
	for comp_id in components:
		var comp: Dictionary = get_component(String(comp_id))
		if not comp.is_empty():
			total += float(comp.get("price", 0.0))
	return total


# Is the edition available in the given era? min_era=null -> always.
# min_era references an era_id from data/eras.json (e.g. era_online). If that
# era doesn't exist the edition is unavailable (guards against future eras
# referenced before they ship).
static func is_edition_available_for_era(edition_id: String, current_era: String) -> bool:
	var ed: Dictionary = get_edition(edition_id)
	if ed.is_empty():
		return false
	var min_era_v: Variant = ed.get("min_era", null)
	if min_era_v == null:
		return true
	var min_era_id: String = String(min_era_v)
	if min_era_id == "":
		return true
	# Both eras must exist and current.start_year >= min.start_year.
	if ContentLoader == null or not ContentLoader.is_loaded():
		return false
	var min_era_dict: Dictionary = ContentLoader.get_era(min_era_id)
	if min_era_dict.is_empty():
		return false  # min_era_id doesn't exist (e.g. era_online during Phase 1)
	var current_era_dict: Dictionary = ContentLoader.get_era(current_era)
	if current_era_dict.is_empty():
		return false
	return int(current_era_dict.get("start_year", 0)) >= int(min_era_dict.get("start_year", 0))


# Revenue from a single edition with the chosen components.
# Inputs:
#   project       — context (genre/console).
#   edition_id    — which edition to compute.
#   base_audience — console audience (caller passes; usually SalesManager._audience).
#   base_rating   — press rating (0..100).
#   components    — Array[String] of component_id for this edition.
# Returns {copies, gross_revenue, cost, profit}.
#
# Per-edition copies use EDITION_AUDIENCE_BONUS — the same source SalesManager
# does. copies_multiplier (a legacy second path) is UI-only and not used here.
static func compute_edition_revenue(
	project: Project,
	edition_id: String,
	base_audience: float,
	base_rating: int,
	components: Array = [],
) -> Dictionary:
	var ed: Dictionary = get_edition(edition_id)
	if ed.is_empty():
		return {"copies": 0, "gross_revenue": 0.0, "cost": 0.0, "profit": 0.0}
	# Non-linear rating multiplier on print run. Matches SalesManager.compute_revenue.
	var rating_factor: float = pow(clampf(float(base_rating) / 100.0, 0.0, 1.0), RATING_EXPONENT_FOR_EDITIONS)
	# Audience multiplier per edition (single source of truth).
	var audience_bonus: float = float(EDITION_AUDIENCE_BONUS.get(edition_id, 0.0))
	# Per-edition print run. base_audience already accounts for market_share /
	# downturn at the SalesManager level — we just distribute by audience_bonus.
	var copies: float = base_audience * rating_factor * audience_bonus
	var price: float = float(ed.get("base_price", 0.0))
	var per_unit_cost: float = compute_edition_cost(edition_id, components)
	var gross_revenue: float = copies * price
	var total_cost: float = copies * per_unit_cost
	var profit: float = gross_revenue - total_cost
	return {
		"copies": int(roundf(copies)),
		"gross_revenue": gross_revenue,
		"cost": total_cost,
		"profit": profit,
		"per_unit_price": price,
		"per_unit_cost": per_unit_cost,
	}


# Total revenue across all active editions of a project.
#   project.selected_editions — Array[edition_id]
#   project.edition_components — Dictionary[edition_id -> Array[component_id]]
# Returns {total_revenue, total_profit, per_edition: Array[Dictionary]}.
static func compute_total_revenue(
	project: Project,
	base_audience: float,
	rating: int,
) -> Dictionary:
	var per_edition: Array = []
	var total_revenue: float = 0.0
	var total_profit: float = 0.0
	if project == null:
		return {"total_revenue": 0.0, "total_profit": 0.0, "per_edition": per_edition}
	var selected: Array = project.selected_editions if not project.selected_editions.is_empty() else []
	if selected.is_empty():
		return {"total_revenue": 0.0, "total_profit": 0.0, "per_edition": per_edition}
	var components_map: Dictionary = project.edition_components if project.edition_components is Dictionary else {}
	for ed_id_v in selected:
		var ed_id: String = String(ed_id_v)
		var components_for_ed: Array = []
		var raw_comps: Variant = components_map.get(ed_id, [])
		if typeof(raw_comps) == TYPE_ARRAY:
			components_for_ed = raw_comps as Array
		var per: Dictionary = compute_edition_revenue(project, ed_id, base_audience, rating, components_for_ed)
		per["edition_id"] = ed_id
		per_edition.append(per)
		total_revenue += float(per.get("gross_revenue", 0.0))
		total_profit += float(per.get("profit", 0.0))
	return {
		"total_revenue": total_revenue,
		"total_profit": total_profit,
		"per_edition": per_edition,
	}


# Editions available in the given era. Used by the packaging UI to grey out
# unavailable ones. current_era is an era_id from EraManager.
static func available_editions_for_era(current_era: String) -> Array:
	var out: Array = []
	for ed in get_editions():
		var ed_id: String = String(ed.get("id", ""))
		if is_edition_available_for_era(ed_id, current_era):
			out.append(ed)
	return out
