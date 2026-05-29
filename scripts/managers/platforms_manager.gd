class_name PlatformsManager
extends RefCounted

# Platforms and licenses (Pass 22). Static API, no state, no nodes.
# Source of truth: data/platforms.json (loaded via ContentLoader.platforms_raw).
# Fallback: in-code constants below (safety net when JSON missing or broken).
#
# Domain shape:
#   * form_factors: 4 profiles (home / handheld / arcade / mobile). Each carries
#     audience/margin/price multipliers, prestige delta, and era gating range.
#   * licensed_platforms: third-party consoles per era (parodied silhouettes,
#     not original names). Each has royalty_pct, base_audience_share, and an
#     exclusive advance override.
#   * port_formula: how many weeks/money it costs to add another platform after
#     the primary one.
#   * exclusive: hype bonus, marketing flag, and default advance percentage when
#     the project is exclusive to one platform.
#   * own_console: the player's self-made console (Hardware Lab Tier 5). Its id
#     is the fixed string "own_console" and royalty is always 0.
#
# Era gating semantics for form factors:
#   min_era == null → available from the first era.
#   max_era == null → available up to the last era.
#   Era ordering is read from ContentLoader.get_era(id).start_year so that any
#   reshuffle of eras.json does not break the comparison.
#
# Convention for own console:
#   id is the literal string "own_console". The player's Hardware Lab unlocks
#   the ability to publish under this id with 0% royalty. See is_own_console().
#   When Hardware Lab grows into a richer model that registers a unique id per
#   player console, swap the fixed comparison for a registry lookup.


# In-code fallback when data/platforms.json is missing or malformed.
# Values mirror the JSON; treat this as a safety net, not a second source.
const _FALLBACK_FORM_FACTORS: Array = [
	{"id": "home",     "name": "Стационарная",     "audience_mult": 1.0, "margin_mult": 1.0, "price_mult": 1.0, "prestige":  1, "min_era": null,         "max_era": null},
	{"id": "handheld", "name": "Карманная",        "audience_mult": 0.8, "margin_mult": 0.9, "price_mult": 1.0, "prestige":  0, "min_era": "era_8bit",   "max_era": null},
	{"id": "arcade",   "name": "Аркадный автомат", "audience_mult": 0.4, "margin_mult": 1.6, "price_mult": 1.0, "prestige":  1, "min_era": null,         "max_era": "era_8bit"},
	{"id": "mobile",   "name": "Мобильная",        "audience_mult": 3.0, "margin_mult": 0.2, "price_mult": 1.0, "prestige": -1, "min_era": "era_online", "max_era": null},
]

const _FALLBACK_LICENSED_PLATFORMS: Array = [
	{"id": "atapi_2700",     "name": "Ата-2700",       "era": "era_dawn",  "form_factor": "home",     "royalty_pct": 20, "base_audience_share": 0.35, "exclusive_advance_pct": 10},
	{"id": "kolekko_vision", "name": "Колекко-Вижн",   "era": "era_dawn",  "form_factor": "home",     "royalty_pct": 22, "base_audience_share": 0.30, "exclusive_advance_pct": 10},
	{"id": "polygon_arcade", "name": "Полигон-Аркада", "era": "era_dawn",  "form_factor": "arcade",   "royalty_pct": 18, "base_audience_share": 0.08, "exclusive_advance_pct": 12},
	{"id": "mendento_8",     "name": "Менденто-8",     "era": "era_8bit",  "form_factor": "home",     "royalty_pct": 25, "base_audience_share": 0.38, "exclusive_advance_pct": 12},
	{"id": "zega_master",    "name": "Зега-Мастер",    "era": "era_8bit",  "form_factor": "home",     "royalty_pct": 22, "base_audience_share": 0.28, "exclusive_advance_pct": 10},
	{"id": "gamman_boy",     "name": "Гамман-Бой",     "era": "era_8bit",  "form_factor": "handheld", "royalty_pct": 20, "base_audience_share": 0.20, "exclusive_advance_pct": 10},
	{"id": "mendento_16",    "name": "Менденто-16",    "era": "era_16bit", "form_factor": "home",     "royalty_pct": 22, "base_audience_share": 0.35, "exclusive_advance_pct": 12},
	{"id": "zega_16",        "name": "Зега-16",        "era": "era_16bit", "form_factor": "home",     "royalty_pct": 20, "base_audience_share": 0.32, "exclusive_advance_pct": 10},
	{"id": "gamman_gear",    "name": "Гамман-Гир",     "era": "era_16bit", "form_factor": "handheld", "royalty_pct": 18, "base_audience_share": 0.18, "exclusive_advance_pct": 10},
]

const _FALLBACK_PORT_FORMULA: Dictionary = {
	"dev_weeks_fraction": 0.3,
	"port_min_weeks": 2,
	"port_max_weeks": 26,
	"port_money_per_week_uses_burn": true,
}

const _FALLBACK_EXCLUSIVE: Dictionary = {
	"hype_bonus_pct": 25,
	"marketing_push": true,
	"advance_pct_of_dev_cost": 10,
}

# Fixed id for the player's self-made console (Hardware Lab Tier 5).
const OWN_CONSOLE_ID: String = "own_console"


# --- Raw data access (ContentLoader-backed, fallback aware) ---

static func _platforms_raw() -> Dictionary:
	if ContentLoader != null and ContentLoader.is_loaded():
		var raw: Variant = ContentLoader.platforms_raw
		if typeof(raw) == TYPE_DICTIONARY and not (raw as Dictionary).is_empty():
			return raw as Dictionary
	return {}


static func form_factors() -> Array:
	var raw: Dictionary = _platforms_raw()
	var arr: Variant = raw.get("form_factors", [])
	if typeof(arr) == TYPE_ARRAY and not (arr as Array).is_empty():
		return arr as Array
	return _FALLBACK_FORM_FACTORS


static func licensed_platforms() -> Array:
	var raw: Dictionary = _platforms_raw()
	var arr: Variant = raw.get("licensed_platforms", [])
	if typeof(arr) == TYPE_ARRAY and not (arr as Array).is_empty():
		return arr as Array
	return _FALLBACK_LICENSED_PLATFORMS


static func port_formula() -> Dictionary:
	var raw: Dictionary = _platforms_raw()
	var d: Variant = raw.get("port_formula", {})
	if typeof(d) == TYPE_DICTIONARY and not (d as Dictionary).is_empty():
		return d as Dictionary
	return _FALLBACK_PORT_FORMULA


static func exclusive_config() -> Dictionary:
	var raw: Dictionary = _platforms_raw()
	var d: Variant = raw.get("exclusive", {})
	if typeof(d) == TYPE_DICTIONARY and not (d as Dictionary).is_empty():
		return d as Dictionary
	return _FALLBACK_EXCLUSIVE


# --- Form factor API ---

# Return the form factor profile dict for a given id; empty dict if unknown.
static func form_factor_profile(form_factor_id: String) -> Dictionary:
	for ff in form_factors():
		if String(ff.get("id", "")) == form_factor_id:
			return ff
	return {}


# Compare two eras by their start_year via ContentLoader.
# Returns true if `era_a` is at or after `era_b` chronologically.
# If either id is missing from ContentLoader, returns false (defensive).
static func _era_at_or_after(era_a: String, era_b: String) -> bool:
	if ContentLoader == null or not ContentLoader.is_loaded():
		return false
	var a: Dictionary = ContentLoader.get_era(era_a)
	var b: Dictionary = ContentLoader.get_era(era_b)
	if a.is_empty() or b.is_empty():
		return false
	return int(a.get("start_year", 0)) >= int(b.get("start_year", 0))


# Whether the given form factor is available in the given era.
# Gating semantics:
#   min_era != null → era must be >= min_era by start_year.
#   max_era != null → era must be <= max_era by start_year.
#   If min/max references an era id that ContentLoader does not know about
#   (e.g. "era_online" in Phase 1) → form factor is unavailable. This is the
#   defensive Phase 1 gate for mobile.
static func form_factor_available_in_era(form_factor_id: String, era_id: String) -> bool:
	var ff: Dictionary = form_factor_profile(form_factor_id)
	if ff.is_empty():
		return false
	if ContentLoader == null or not ContentLoader.is_loaded():
		return false
	var current: Dictionary = ContentLoader.get_era(era_id)
	if current.is_empty():
		return false
	var min_era_v: Variant = ff.get("min_era", null)
	if min_era_v != null and String(min_era_v) != "":
		var min_era_dict: Dictionary = ContentLoader.get_era(String(min_era_v))
		if min_era_dict.is_empty():
			return false
		if int(current.get("start_year", 0)) < int(min_era_dict.get("start_year", 0)):
			return false
	var max_era_v: Variant = ff.get("max_era", null)
	if max_era_v != null and String(max_era_v) != "":
		var max_era_dict: Dictionary = ContentLoader.get_era(String(max_era_v))
		if max_era_dict.is_empty():
			return false
		if int(current.get("start_year", 0)) > int(max_era_dict.get("start_year", 0)):
			return false
	return true


# --- Licensed platforms API ---

# All licensed platforms valid for the given era.
# A platform is valid if:
#   * its era field equals era_id, AND
#   * its form_factor is available in era_id (gated by min/max).
# Returns an array of platform dictionaries (same shape as JSON entries).
static func available_platforms_for_era(era_id: String) -> Array:
	var out: Array = []
	for p in licensed_platforms():
		if String(p.get("era", "")) != era_id:
			continue
		var ff_id: String = String(p.get("form_factor", ""))
		if not form_factor_available_in_era(ff_id, era_id):
			continue
		out.append(p)
	return out


# Look up a licensed platform dict by id. Empty dict if unknown.
static func get_platform(platform_id: String) -> Dictionary:
	for p in licensed_platforms():
		if String(p.get("id", "")) == platform_id:
			return p
	return {}


# Royalty percentage for a platform.
# Own console → 0 (player keeps everything).
# Licensed platform → royalty_pct from the data entry.
# Unknown id → 0 (defensive; callers should validate ids upstream).
static func royalty_pct(platform_id: String) -> int:
	if is_own_console(platform_id):
		return 0
	var p: Dictionary = get_platform(platform_id)
	if p.is_empty():
		return 0
	return int(p.get("royalty_pct", 0))


# True for the player's self-made console (Hardware Lab).
# Convention: own console always has id "own_console". When Hardware Lab grows
# into a registry of player-made consoles, replace this with a lookup against
# that registry.
static func is_own_console(platform_id: String) -> bool:
	return platform_id == OWN_CONSOLE_ID


# True for any third-party licensed platform (not own console, not unknown).
static func is_licensed(platform_id: String) -> bool:
	if is_own_console(platform_id):
		return false
	return not get_platform(platform_id).is_empty()


# --- Exclusive deal API ---

# Effects of releasing a project exclusively on a single platform.
# Returns:
#   hype_bonus_pct  — additive bonus to hype emission (read by HypeManager).
#   marketing_push  — flag for SalesManager to apply a marketing multiplier.
#   advance_pct     — % of dev_cost paid as advance at exclusive signing.
#                     Per-platform override takes priority over the global
#                     advance_pct_of_dev_cost from the exclusive config.
# advance_money is intentionally NOT computed here: callers (ProjectManager /
# SalesManager) hold dev_cost in their own units and compute money = dev_cost
# * advance_pct / 100. Returning percentages keeps PlatformsManager pure.
static func exclusive_effect(platform_id: String) -> Dictionary:
	var cfg: Dictionary = exclusive_config()
	var advance_pct: int = int(cfg.get("advance_pct_of_dev_cost", 10))
	var p: Dictionary = get_platform(platform_id)
	if not p.is_empty() and p.has("exclusive_advance_pct"):
		advance_pct = int(p.get("exclusive_advance_pct", advance_pct))
	return {
		"hype_bonus_pct": int(cfg.get("hype_bonus_pct", 25)),
		"marketing_push": bool(cfg.get("marketing_push", true)),
		"advance_pct": advance_pct,
	}


# --- Port API ---

# How many weeks of dev time porting to another platform adds.
# Formula: clamp(round(dev_weeks * dev_weeks_fraction), port_min_weeks, port_max_weeks).
# dev_weeks is the original project's development duration (the one whose
# project is being ported). Floor + max guarantees that even microscopic
# projects pay at least the minimum porting cost.
static func compute_port_weeks(dev_weeks: int) -> int:
	var f: Dictionary = port_formula()
	var fraction: float = float(f.get("dev_weeks_fraction", 0.3))
	var min_weeks: int = int(f.get("port_min_weeks", 2))
	var max_weeks: int = int(f.get("port_max_weeks", 26))
	var raw: int = int(roundf(float(dev_weeks) * fraction))
	return clampi(raw, min_weeks, max_weeks)


# Money cost of a port. The convention is that porting consumes the team's
# weekly burn rate for the duration. Callers (ProjectManager) compute the
# weekly burn from team payroll and pass it here so this manager stays pure.
static func compute_port_money(port_weeks: int, weekly_team_burn: float) -> float:
	return float(port_weeks) * weekly_team_burn
