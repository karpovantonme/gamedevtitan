extends Node

# Soft-tech research nodes. Optional, additive: not unlocking a node leaves
# project quality identical to baseline (sweep-safe). Unlocking costs money
# (+ optional research weeks) and grants a permanent passive bonus to
# specific facets (design/code/art/sound) or genres — never a flat rating
# multiplier (which would inflate the average score).
#
# Persistence: GameState.unlocked_engine_techs (Array[String]) holds the
# unlocked ids; this manager only reads + serves the data catalog.

const TECHS_PATH: String = "res://data/engine_techs.json"

# Era progression order. Mirrors data/eras.json. Kept local because EraManager
# does not expose an ordered id list (era ids in JSON drive everything else).
const ERA_ORDER: Array[String] = [
	"era_dawn", "era_8bit", "era_16bit", "era_cd",
	"era_online", "era_modern", "era_future",
]

var _techs: Array = []           # raw catalog (Array[Dictionary])
var _by_id: Dictionary = {}      # id → tech Dictionary
var _by_era: Dictionary = {}     # era_id → Array of tech ids in catalog order


func _ready() -> void:
	_load_catalog()


func _load_catalog() -> void:
	var f := FileAccess.open(TECHS_PATH, FileAccess.READ)
	if f == null:
		push_warning("[EngineTechManager] cannot open %s" % TECHS_PATH)
		return
	var text: String = f.get_as_text()
	f.close()
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("[EngineTechManager] %s is not a JSON object" % TECHS_PATH)
		return
	var raw: Variant = (data as Dictionary).get("techs", [])
	if typeof(raw) != TYPE_ARRAY:
		return
	_techs = raw as Array
	for t in _techs:
		if typeof(t) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = t as Dictionary
		var id: String = String(d.get("id", ""))
		if id.is_empty():
			continue
		_by_id[id] = d
		var era: String = String(d.get("era_id", ""))
		if era.is_empty():
			continue
		if not _by_era.has(era):
			_by_era[era] = []
		(_by_era[era] as Array).append(id)


# All techs in a given era (catalog order). Returns Array[Dictionary].
func techs_for_era(era_id: String) -> Array:
	var out: Array = []
	if not _by_era.has(era_id):
		return out
	for id in _by_era[era_id]:
		if _by_id.has(id):
			out.append(_by_id[id])
	return out


# All techs from era_dawn up to (and including) the current era. Used by the
# Engine Lab modal to show the catalogue the player can still unlock today.
func techs_up_to_era(era_id: String) -> Array:
	var out: Array = []
	var cap_idx: int = ERA_ORDER.find(era_id)
	if cap_idx < 0:
		return out
	for i in cap_idx + 1:
		var era: String = ERA_ORDER[i]
		out.append_array(techs_for_era(era))
	return out


func get_tech(id: String) -> Dictionary:
	if _by_id.has(id):
		return _by_id[id]
	return {}


func is_unlocked(id: String) -> bool:
	return GameState.unlocked_engine_techs.has(id)


# Reason codes for UI tooltips (kept human-friendly there, machine-readable here).
const UNLOCK_OK: String = "ok"
const UNLOCK_ALREADY: String = "already"
const UNLOCK_UNKNOWN: String = "unknown"
const UNLOCK_FUTURE_ERA: String = "future_era"
const UNLOCK_NO_MONEY: String = "no_money"


# Diagnostic accessor — why a node cannot be unlocked right now. UI consumes
# this to render explanatory tooltips without re-implementing the gate logic.
func unlock_status(id: String) -> String:
	var t: Dictionary = get_tech(id)
	if t.is_empty():
		return UNLOCK_UNKNOWN
	if is_unlocked(id):
		return UNLOCK_ALREADY
	var era_now: String = String(EraManager.current_era().get("id", ""))
	var tech_era_idx: int = ERA_ORDER.find(String(t.get("era_id", "")))
	var now_idx: int = ERA_ORDER.find(era_now)
	if tech_era_idx < 0 or now_idx < 0:
		return UNLOCK_UNKNOWN
	if now_idx < tech_era_idx:
		return UNLOCK_FUTURE_ERA
	if GameState.money < float(t.get("cost", 0.0)):
		return UNLOCK_NO_MONEY
	return UNLOCK_OK


func can_unlock(id: String) -> bool:
	return unlock_status(id) == UNLOCK_OK


func unlock(id: String) -> bool:
	if not can_unlock(id):
		return false
	var t: Dictionary = get_tech(id)
	GameState.spend_money(float(t.get("cost", 0.0)))
	GameState.unlocked_engine_techs.append(id)
	return true


# --- Bonus accessors (called from DevelopmentSim) ---

# Returns sum of facet bonuses across unlocked techs for a given facet
# (design/code/art/sound). 0.0 if none — fast path keeps baseline runs
# arithmetically identical to pre-shaping (no unlocks → zero contribution).
func facet_bonus(facet: String) -> float:
	if GameState.unlocked_engine_techs.is_empty():
		return 0.0
	var sum: float = 0.0
	for id in GameState.unlocked_engine_techs:
		var t: Dictionary = get_tech(String(id))
		if t.is_empty():
			continue
		var bonuses: Dictionary = t.get("facet_bonuses", {}) as Dictionary
		sum += float(bonuses.get(facet, 0.0))
	return sum


# Returns sum of genre bonuses across unlocked techs for a given genre.
func genre_bonus(genre_id: String) -> float:
	if GameState.unlocked_engine_techs.is_empty():
		return 0.0
	var sum: float = 0.0
	for id in GameState.unlocked_engine_techs:
		var t: Dictionary = get_tech(String(id))
		if t.is_empty():
			continue
		var bonuses: Dictionary = t.get("genre_bonuses", {}) as Dictionary
		sum += float(bonuses.get(genre_id, 0.0))
	return sum
