extends Node

# Autoload journal of parody competitor releases.
# Source: AntigravityContent.competitor_releases (~300 records, era_dawn..era_future1).
#
# On every game-year boundary (week % WEEKS_PER_YEAR == 0) we pick 3..5 entries
# from the pool whose "year" matches the current year. If that pool is empty we
# fall back to the all-era pool. Each picked entry emits competitor_released.
#
# self.journal keeps the full history (Array[Dictionary]) ordered by week of arrival.
#
# API:
#   get_releases_for_year(year) -> Array
#   get_releases_for_era(era_id) -> Array

signal competitor_released(release_data: Dictionary)
signal year_releases_added(year: int, count: int)

const MIN_RELEASES_PER_YEAR: int = 3
const MAX_RELEASES_PER_YEAR: int = 5
const ANTIGRAVITY_NODE_PATH: String = "/root/AntigravityContent"

# Journal entries — each is a copy of the AntigravityContent record plus:
#   _added_week (int)  — game week of arrival.
#   _added_year (int)  — game year of arrival, for fast filtering.
var journal: Array = []

# Branch RNG offset so this stream stays deterministic vs GameState.events_rng
# without colliding with other RNG branches.
const RNG_OFFSET: int = 0xC04F03

var _last_year_processed: int = -1
var _ready_done: bool = false


func _ready() -> void:
	TimeManager.tick.connect(_on_week_tick)
	# reset() is called explicitly on new game start — no implicit subscription.
	_ready_done = true


func reset() -> void:
	# Clears the journal. Called from tests and on new game start.
	journal.clear()
	_last_year_processed = -1


# --- Public API ---


# All entries added in a given game year.
func get_releases_for_year(year: int) -> Array:
	var out: Array = []
	for r in journal:
		if int(r.get("_added_year", 0)) == year:
			out.append(r)
	return out


# All entries added during a given era_id.
func get_releases_for_era(era_id: String) -> Array:
	var out: Array = []
	for r in journal:
		if String(r.get("era", "")) == era_id:
			out.append(r)
	return out


# Full journal in chronological order.
func get_all_releases() -> Array:
	return journal.duplicate()


# Number of entries — handy for UI badges.
func size() -> int:
	return journal.size()


# --- Internal tick handler ---


func _on_week_tick(week: int) -> void:
	# Skip the start-of-game state.
	if week == 0:
		return
	# Trigger on the first week of every game year.
	if week % TimeManager.WEEKS_PER_YEAR != 0:
		return
	var year: int = TimeManager.get_year()
	if year == _last_year_processed:
		return
	_last_year_processed = year
	_inject_releases_for_year(year, week)


# Inject 3..5 releases into the journal. Try the by-year pool first (records
# whose "year" matches the current game year); if that runs out we fall back to
# the era pool, skipping anything already in the journal.
func _inject_releases_for_year(year: int, week: int) -> void:
	var content: Node = _get_content()
	if content == null:
		return
	var era_id: String = String(EraManager.era_at_year(year).get("id", ""))
	var by_year_pool: Array = _by_year_pool(content, year)
	var fallback_pool: Array = _by_era_unused_pool(content, era_id)
	# Target count picked deterministically from the MIN..MAX range.
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ RNG_OFFSET ^ year
	var target: int = rng.randi_range(MIN_RELEASES_PER_YEAR, MAX_RELEASES_PER_YEAR)
	var added: int = 0
	# By-year matches first — Antigravity ships the canonical year for each record.
	var picked_ids: Dictionary = {}
	for r in by_year_pool:
		if added >= target:
			break
		var rid: String = String(r.get("id", ""))
		if rid == "" or picked_ids.has(rid):
			continue
		_add_to_journal(r, year, week)
		picked_ids[rid] = true
		added += 1
	# Top up from the era pool when by-year ran out (skipping already-added ids).
	if added < target:
		# Deterministic shuffle so the same year produces the same set in headless,
		# keeping the sweep reproducible.
		_shuffle_deterministic(fallback_pool, rng)
		for r in fallback_pool:
			if added >= target:
				break
			var rid: String = String(r.get("id", ""))
			if rid == "" or picked_ids.has(rid):
				continue
			_add_to_journal(r, year, week)
			picked_ids[rid] = true
			added += 1
	if added > 0:
		year_releases_added.emit(year, added)


# Add a journal entry and emit the signal. `release` is a record from Antigravity.
func _add_to_journal(release: Dictionary, year: int, week: int) -> void:
	# Deep copy so we don't mutate AntigravityContent.
	var entry: Dictionary = release.duplicate(true)
	entry["_added_week"] = week
	entry["_added_year"] = year
	# `etalon` can validly be an empty string — guarantee the field exists for UI.
	if not entry.has("etalon"):
		entry["etalon"] = ""
	journal.append(entry)
	competitor_released.emit(entry)
	# Direct call into CriticsManager (static class, no _ready hook).
	CriticsManager.on_competitor_released(entry)
	# Extra franchise fatigue when a competitor ships in the same genre.
	FranchiseManager.on_competitor_released(entry)


# Candidates whose year field matches exactly. Doesn't dedupe — that's done by
# _inject_releases_for_year.
func _by_year_pool(content: Node, year: int) -> Array:
	var out: Array = []
	var all_arr: Array = content.get("competitor_releases")
	if all_arr.is_empty():
		return out
	for r in all_arr:
		if not r is Dictionary:
			continue
		if int(r.get("year", -1)) != year:
			continue
		out.append(r)
	return out


# Era-pool candidates, excluding anything already in the journal (matched by id).
func _by_era_unused_pool(content: Node, era_id: String) -> Array:
	var used_ids: Dictionary = {}
	for r in journal:
		used_ids[String(r.get("id", ""))] = true
	var out: Array = []
	var all_arr: Array = content.get("competitor_releases")
	if all_arr.is_empty() or era_id == "":
		return out
	for r in all_arr:
		if not r is Dictionary:
			continue
		if String(r.get("era", "")) != era_id:
			continue
		if used_ids.has(String(r.get("id", ""))):
			continue
		out.append(r)
	return out


# Fisher-Yates shuffle over a copy. Deterministic from rng.
func _shuffle_deterministic(arr: Array, rng: RandomNumberGenerator) -> void:
	var n: int = arr.size()
	for i in range(n - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		if j != i:
			var tmp = arr[i]
			arr[i] = arr[j]
			arr[j] = tmp


func _get_content() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var node: Node = tree.root.get_node_or_null("AntigravityContent")
	if node == null:
		return null
	if not node.has_method("get_competitor_releases_for_era"):
		return null
	return node
