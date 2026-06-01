class_name LegacyManager
extends RefCounted

# Studio legacy ledger — Pass 27 (milestones + heritage).
#
# Why this exists: the release scene already tells the player "your game shipped",
# but nothing keeps a running tally of "your studio has shipped legendary games".
# LegacyManager is the bridge between per-release sales_units crossings and a
# studio-wide narrative ("first million", "five million", "phenomenon").
#
# Sales scale: the release model emits sales_units as a condensed audience unit
# (one sales_unit ≈ 1000 displayed copies — see release_modal DISPLAY_SCALE).
# Thresholds below are kept in sales_units so a milestone check is a simple
# integer compare, and the displayed milestone labels are presented to the
# player as "сто тысяч / миллион / пять миллионов" copies.
#
# Persistence note: the legacy ledger currently lives in this RefCounted's
# static state. SaveManager integration is deferred to Pass 27.1 — see TODO at
# the bottom of this file. Until then, _passed_milestones resets on game reload
# and rebuilds itself as the player ships new games (existing released_games
# carry milestones_passed in ReleasedGame.from_dict, so the per-game memory
# survives the round-trip even though the studio-level summary is rebuilt).
#
# Static API:
#   LegacyManager.record_milestone(game_title, milestone_idx)
#   LegacyManager.milestones_for(game_title) -> Array[int]
#   LegacyManager.milestone_index_for(sales_units) -> int
#   LegacyManager.studio_legacy_summary() -> Dictionary
#   LegacyManager.reset()
#
# The HUD widget on phase_0_ui (Pass 27 Agent-1 zone) reads
# studio_legacy_summary() — kept return-shape stable so the consumer
# does not need to know about internal storage.


# --- Milestone thresholds (in sales_units; × DISPLAY_SCALE for displayed copies) ---
# 100 sales_units  → 100k displayed copies     ("first hundred thousand")
# 500              → 500k                      ("half a million")
# 1000             → 1M                        ("a million copies")
# 5000             → 5M                        ("five million")
# 10000            → 10M                       ("ten million")
# 25000            → 25M                       ("phenomenon of the era")
const MILESTONE_THRESHOLDS: Array[int] = [100, 500, 1000, 5000, 10000, 25000]

# Russian-language labels shown in toasts and the legacy widget. Index-aligned
# with MILESTONE_THRESHOLDS — keep arrays the same length.
const MILESTONE_LABELS: Array[String] = [
	"Первая сотня тысяч",
	"Полмиллиона",
	"Миллион копий",
	"Пять миллионов",
	"Десять миллионов",
	"Феномен эпохи",
]

# Per-game milestone history. Key = released game title, value = Array[int] of
# milestone indices the game has crossed. We key by title because ReleasedGame
# doesn't carry a stable id — the release_modal hands us a title and a
# sales_units count.
static var _passed_milestones: Dictionary = {}


# Record a milestone crossing for a specific game.
# Idempotent — if the same (title, idx) pair is recorded twice, only the first
# entry is kept (so re-running Beat 2 after a save reload doesn't double-count).
static func record_milestone(game_title: String, milestone_idx: int) -> void:
	if game_title.is_empty():
		return
	if milestone_idx < 0 or milestone_idx >= MILESTONE_THRESHOLDS.size():
		return
	var existing: Array = _passed_milestones.get(game_title, [])
	if existing.has(milestone_idx):
		return
	existing = existing.duplicate()
	existing.append(milestone_idx)
	existing.sort()
	_passed_milestones[game_title] = existing


# Return the list of milestone indices a specific game has crossed.
# Returns an empty Array if the game has no recorded milestones.
static func milestones_for(game_title: String) -> Array:
	return (_passed_milestones.get(game_title, []) as Array).duplicate()


# Highest milestone index reached for a given sales_units total.
# Returns -1 when the game has not crossed even the lowest threshold.
# Used by release_modal Beat 2 to decide whether to fire a celebration when the
# partial counter sweeps over a threshold mid-beat.
static func milestone_index_for(sales_units: int) -> int:
	var best: int = -1
	for i in MILESTONE_THRESHOLDS.size():
		if sales_units >= MILESTONE_THRESHOLDS[i]:
			best = i
		else:
			break
	return best


# Studio-wide legacy summary for the HUD widget (Pass 27 Agent-1 will consume).
# Shape:
#   {
#     "total_milestones": int,                    # sum across all games
#     "legendary_count":  int,                    # games at milestone idx >= 3 (5M+)
#     "top_hits": Array of {
#         "title":        String,
#         "sales_units":  int,
#         "milestone":    int (highest idx),
#     }
#   }
# top_hits is sorted by sales_units descending, capped at 5 entries.
# We rebuild on every call rather than caching — the released_games list is
# small (10s, maybe 100s by endgame) and rebuilds keep state consistent with
# GameState on save reload.
static func studio_legacy_summary() -> Dictionary:
	var total: int = 0
	var legendary: int = 0
	var hits: Array = []
	if GameState == null:
		return _empty_summary()
	for rg in GameState.released_games:
		if rg == null:
			continue
		# Walk milestones_passed if present, otherwise re-derive from sales_units.
		# Re-derivation keeps the summary honest after a save reload before any
		# new milestone events have fired.
		var passed: Array = []
		if rg.has_method("get") and rg.get("milestones_passed") != null:
			passed = (rg.get("milestones_passed") as Array).duplicate()
		if passed.is_empty():
			var top_idx: int = milestone_index_for(rg.sales_units)
			if top_idx >= 0:
				for i in top_idx + 1:
					passed.append(i)
		total += passed.size()
		var top: int = -1
		for idx in passed:
			if int(idx) > top:
				top = int(idx)
		if top >= 3:
			legendary += 1
		if top >= 0:
			hits.append({
				"title": rg.title,
				"sales_units": rg.sales_units,
				"milestone": top,
			})
	# Sort by sales_units descending, cap top_hits at 5.
	hits.sort_custom(func(a, b): return int(a.get("sales_units", 0)) > int(b.get("sales_units", 0)))
	if hits.size() > 5:
		hits.resize(5)
	return {
		"total_milestones": total,
		"legendary_count": legendary,
		"top_hits": hits,
	}


# Wipe the ledger. Called from GameState.reset() when a new game starts so the
# next playthrough doesn't inherit the previous studio's hit list.
static func reset() -> void:
	_passed_milestones.clear()


# Serialise the ledger into a JSON-friendly dictionary so SaveManager can
# round-trip it. Values are int arrays per game title; duplicates avoid the
# caller mutating the manager's internal dictionary.
static func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for key in _passed_milestones.keys():
		var arr: Array = _passed_milestones[key]
		out[String(key)] = arr.duplicate()
	return out


# Restore the ledger from a saved dictionary. Tolerates an empty input (legacy
# saves with no studio_legacy field) and skips malformed entries silently —
# we'd rather lose stale ledger data than refuse to load an otherwise valid
# save file.
static func from_dict(d: Dictionary) -> void:
	_passed_milestones.clear()
	if d == null or d.is_empty():
		return
	for key in d.keys():
		var arr: Variant = d[key]
		if typeof(arr) != TYPE_ARRAY:
			continue
		var clean: Array = []
		for v in (arr as Array):
			clean.append(int(v))
		_passed_milestones[String(key)] = clean


# Lookup the prose label for a milestone index. Falls back to a generic line
# if the index is out of range — defensive against schema drift.
static func label_for(milestone_idx: int) -> String:
	if milestone_idx < 0 or milestone_idx >= MILESTONE_LABELS.size():
		return "Вошла в историю"
	return MILESTONE_LABELS[milestone_idx]


# --- Internal helpers ------------------------------------------------------

static func _empty_summary() -> Dictionary:
	return {
		"total_milestones": 0,
		"legendary_count": 0,
		"top_hits": [],
	}


# TODO P27.1: persist _passed_milestones through SaveManager.
# Today: per-game memory survives via ReleasedGame.milestones_passed (round-trip
# through to_dict/from_dict). Studio-level ledger _passed_milestones is rebuilt
# from released_games at studio_legacy_summary() time, so the widget stays
# correct after reload — but transient ledger state (e.g. "did we already
# celebrate this in this session?") resets. A proper SaveManager hook would
# add a "studio_legacy" key to the save payload and rehydrate this dictionary
# on load, removing the need for the milestones_passed fallback inside
# studio_legacy_summary().
