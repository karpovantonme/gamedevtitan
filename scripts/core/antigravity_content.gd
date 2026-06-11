extends Node

# Autoload "AntigravityContent". Loads the Antigravity texts-v1 content pack
# (6 JSON files) at startup and provides typed query APIs.
# Files live in assets/generated/antigravity-texts-v1/.

const BASE_PATH: String = "res://assets/generated/antigravity-texts-v1/"

# Типизированные поля хранения.
var events: Array = []                # ~600 entries
var competitor_releases: Array = []   # ~300 entries
var critic_reviews: Array = []        # ~400 entries; score_bucket is normalised on load
var team_replies: Dictionary = {}     # trigger (String) → Array[Dictionary]
# Secondary index over team_replies.json grouped by the `category` field
# (work / life / world / relationship / money). The trigger index is kept for
# event-driven lookups (release, salary, hire, ...); this category index
# powers the idle chatter loop where selection is by weight, not trigger.
var team_replies_by_category: Dictionary = {}  # category (String) → Array[Dictionary]
# Idle chatter weights: work-heavy, money-rare.
# Ratio 45/20/15/15/5 per PO directive. Order matters — work first because
# it is the most commonly visible studio state.
const TEAM_CHATTER_WEIGHTS: Dictionary = {
	"work":         45,
	"life":         20,
	"world":        15,
	"relationship": 15,
	"money":         5,
}
var media_events: Array = []          # ~250 entries
var trends: Array = []                # ~150 entries

var _loaded: bool = false


func _ready() -> void:
	_load_all()


func _load_all() -> void:
	events = _load_array(BASE_PATH + "events.json")
	competitor_releases = _load_array(BASE_PATH + "competitor_releases.json")
	critic_reviews = _load_array(BASE_PATH + "critic_reviews.json")
	var team_replies_raw: Array = _load_array(BASE_PATH + "team_replies.json")
	team_replies = _build_team_replies_index(team_replies_raw)
	team_replies_by_category = _build_team_replies_by_category(team_replies_raw)
	# Merge finale-specific replies (meta_unrest and other layer triggers) into
	# the same index. data/finale/layer_0_team_replies.json was added for the
	# finale arc; duplicates are intentional (distinct ids).
	_merge_finale_team_replies("res://data/finale/layer_0_team_replies.json")
	media_events = _load_array(BASE_PATH + "media_events.json")
	trends = _load_array(BASE_PATH + "trends.json")
	_loaded = true
	print(
		"[AntigravityContent] events=%d competitor_releases=%d critic_reviews=%d team_reply_triggers=%d media_events=%d trends=%d" % [
			events.size(),
			competitor_releases.size(),
			critic_reviews.size(),
			team_replies.size(),
			media_events.size(),
			trends.size(),
		]
	)


func is_loaded() -> bool:
	return _loaded


# ---------------------------------------------------------------------------
# API
# ---------------------------------------------------------------------------

# Returns a random event matching the filter, or {} if the pool is empty.
# Filter keys (all optional):
#   era: String        — exact match on "era" field (or "any")
#   min_weight: int    — minimum "weight" value (default 0)
#   max_cooldown: int  — maximum "cooldown_weeks" value (default 9999)
func get_event(filter: Dictionary = {}) -> Dictionary:
	var pool: Array = []
	var era_filter: String = filter.get("era", "")
	var min_weight: int = filter.get("min_weight", 0)
	var max_cooldown: int = filter.get("max_cooldown", 9999)
	for ev in events:
		if not ev is Dictionary:
			continue
		if era_filter != "":
			var ev_era: String = ev.get("era", "")
			if ev_era != era_filter and ev_era != "any":
				continue
		var w: int = int(ev.get("weight", 5))  # absent field defaults to 5
		if w < min_weight:
			continue
		var cd: int = int(ev.get("cooldown_weeks", 0))  # absent field defaults to 0
		if cd > max_cooldown:
			continue
		pool.append(ev)
	if pool.is_empty():
		return {}
	return pool[randi() % pool.size()]


# Returns a random review text matching genre/era/score_bucket, or "" if empty.
# genre_trigger "any" matches any genre.
func get_critic_review(genre: String, era: String, score_bucket: String) -> String:
	var pool: Array = []
	for rev in critic_reviews:
		if not rev is Dictionary:
			continue
		if str(rev.get("era_trigger", "")) != era:
			continue
		if str(rev.get("score_bucket", "")) != score_bucket:
			continue
		# Antigravity data may have null genre_trigger — treat as "any".
		var gt_raw: Variant = rev.get("genre_trigger", "any")
		var gt: String = "any" if gt_raw == null else str(gt_raw)
		if gt != "any" and gt != genre:
			continue
		pool.append(rev)
	if pool.is_empty():
		return ""
	var picked: Dictionary = pool[randi() % pool.size()]
	var text_raw: Variant = picked.get("text", "")
	return "" if text_raw == null else str(text_raw)


# Returns a random reply string for the trigger, optionally biased by era.
# Falls back to the full trigger pool when no era-specific entries exist.
func get_team_reply(trigger: String, era: String = "") -> String:
	if not team_replies.has(trigger):
		return ""
	var pool: Array = team_replies[trigger]
	if pool.is_empty():
		return ""
	if era != "":
		var era_pool: Array = pool.filter(func(r: Dictionary) -> bool:
			var r_era: String = r.get("era", "")
			return r_era == "" or r_era == era
		)
		if not era_pool.is_empty():
			return era_pool[randi() % era_pool.size()].get("text", "")
	return pool[randi() % pool.size()].get("text", "")


# Pass 26 / Agent-1: idle chatter for the studio room. The studio room calls
# this every 25-40 seconds (real time) to spawn one bubble over a random
# avatar. The result is a single string of prose; era_id biases the pool
# towards lines that "fit" the current epoch (era field on the entry), with
# graceful fallback to era-agnostic entries when nothing era-specific matches
# the rolled category. Returns "" when the content pack is missing data —
# caller should silently skip the bubble.
func pick_team_chatter(era_id: String = "") -> String:
	if team_replies_by_category.is_empty():
		return ""
	# 1. Pick category by weight.
	var total_weight: int = 0
	for w in TEAM_CHATTER_WEIGHTS.values():
		total_weight += int(w)
	if total_weight <= 0:
		return ""
	var roll: int = randi() % total_weight
	var cumulative: int = 0
	var picked_category: String = "work"
	for cat in TEAM_CHATTER_WEIGHTS.keys():
		cumulative += int(TEAM_CHATTER_WEIGHTS[cat])
		if roll < cumulative:
			picked_category = String(cat)
			break
	# 2. Pull pool for that category, fall back to "work" if empty.
	var pool: Array = team_replies_by_category.get(picked_category, [])
	if pool.is_empty():
		pool = team_replies_by_category.get("work", [])
	if pool.is_empty():
		return ""
	# 3. Era-bias: prefer entries whose "era" matches or is "" (era-agnostic).
	# Falls through to the full pool when nothing matches — e.g. money lines
	# carry no era tag, so they always reach this branch.
	if era_id != "":
		var era_pool: Array = pool.filter(func(r: Dictionary) -> bool:
			var r_era: String = r.get("era", "")
			return r_era == "" or r_era == era_id
		)
		if not era_pool.is_empty():
			return String(era_pool[randi() % era_pool.size()].get("text", ""))
	return String(pool[randi() % pool.size()].get("text", ""))


# year=0 returns all entries for the era; year>0 filters to that specific year.
func get_competitor_releases_for_era(era_id: String, year: int = 0) -> Array:
	var result: Array = []
	for rel in competitor_releases:
		if not rel is Dictionary:
			continue
		if rel.get("era", "") != era_id:
			continue
		if year > 0 and int(rel.get("year", 0)) != year:
			continue
		result.append(rel)
	return result


# Media events and decade trends feed sales multipliers — economy, not
# flavor. Picking them with the GLOBAL randi() (auto-randomized per process)
# was the sweep's money nondeterminism: cash drifted up to 15% per seed while
# releases and ratings stayed bit-identical, the first divergence always a
# release week's media_mult. Seeded like critics/retro: one cultural calendar
# per run, stable when the same year is queried twice.
const YEAR_PICK_RNG_OFFSET: int = 0x3D1A71C5


func _year_pick_rng(year: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ YEAR_PICK_RNG_OFFSET ^ year
	return rng


# Returns a random media event active in the given year, or {} if none.
func get_media_event_for_year(year: int) -> Dictionary:
	var pool: Array = []
	for me in media_events:
		if not me is Dictionary:
			continue
		if int(me.get("year", -1)) == year:
			pool.append(me)
	if pool.is_empty():
		return {}
	return pool[_year_pick_rng(year).randi() % pool.size()]


# Returns a random active trend for the given year, or {}.
func get_active_trend(year: int) -> Dictionary:
	var pool: Array = []
	for tr in trends:
		if not tr is Dictionary:
			continue
		if int(tr.get("year", -1)) == year:
			pool.append(tr)
	if pool.is_empty():
		return {}
	return pool[_year_pick_rng(year).randi() % pool.size()]


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

# Appends entries from a supplemental JSON array into the existing trigger index.
# No duplicate check — entries have distinct ids.
func _merge_finale_team_replies(path: String) -> void:
	if not FileAccess.file_exists(path):
		push_warning("[AntigravityContent] finale team replies not found: %s" % path)
		return
	var raw: Array = _load_array(path)
	if raw.is_empty():
		return
	var added: int = 0
	for item in raw:
		if not item is Dictionary:
			continue
		var trigger: String = item.get("trigger", "")
		if trigger == "":
			continue
		if not team_replies.has(trigger):
			team_replies[trigger] = []
		team_replies[trigger].append(item)
		added += 1
	print("[AntigravityContent] merged %d finale team replies from %s" % [added, path])

# Loads a JSON file whose root is an Array. Returns [] on any error.
func _load_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		push_warning("[AntigravityContent] file not found: %s" % path)
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("[AntigravityContent] cannot open: %s (err=%d)" % [path, FileAccess.get_open_error()])
		return []
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_ARRAY:
		push_warning("[AntigravityContent] JSON root is not array in: %s" % path)
		return []
	return parsed


# Builds trigger → Array[Dictionary] index for O(1) lookup by trigger.
func _build_team_replies_index(raw: Array) -> Dictionary:
	var index: Dictionary = {}
	for item in raw:
		if not item is Dictionary:
			continue
		var trigger: String = item.get("trigger", "")
		if trigger == "":
			continue
		if not index.has(trigger):
			index[trigger] = []
		index[trigger].append(item)
	return index


# Builds category → Array[Dictionary] index for idle chatter.
# Entries without a category tag default to "work" so the loop never returns "".
func _build_team_replies_by_category(raw: Array) -> Dictionary:
	var index: Dictionary = {}
	for item in raw:
		if not item is Dictionary:
			continue
		var category: String = item.get("category", "work")
		if category == "":
			category = "work"
		if not index.has(category):
			index[category] = []
		index[category].append(item)
	return index
