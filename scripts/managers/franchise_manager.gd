class_name FranchiseManager
extends RefCounted

# Franchise weight ledger. Franchises don't decay randomly — the weight tracks
# a real record: the last N releases with decaying weights.
#
# Storage: GameState.franchises: Dictionary[id -> record], where record holds:
#   id              : String (format "franchise_<N>" — stable for logs)
#   name            : String — series name (first release title with no suffix)
#   genre_id        : String — fixed at creation
#   release_count   : int    — number of released entries
#   release_indices : Array[int] — indices into GameState.released_games
#   first_week      : int    — week the first entry shipped
#   last_week       : int    — week of the latest release (used by retro-boom)
#   has_remaster    : bool   — has a remaster been released yet

const RECENT_RELEASES_FOR_WEIGHT: int = 3
# Decay weights for the last N releases. Most recent first.
const WEIGHT_DECAY: Array[float] = [1.0, 0.6, 0.3]

# Sequel fatigue tiers — penalty grows with each later entry in a series:
#   sequel #2 →  0  (neutral)
#   sequel #3 → -5
#   sequel #4 → -10
#   sequel #5+ → -15
# release_count includes the original, so right after add_release for entry #3,
# record.release_count == 3. The penalty applies to that entry.
const SEQUEL_FATIGUE_THRESHOLD: int = 3
const SEQUEL_FATIGUE_PENALTY: int = 5  # legacy constant, no longer used directly


# Create a new franchise for the just-shipped release (new IP). Returns the id.
static func create_for_release(released_index: int) -> String:
	var released: ReleasedGame = GameState.released_games[released_index]
	GameState._franchise_counter += 1
	var id_value: String = "franchise_%d" % GameState._franchise_counter
	var name: String = _strip_sequel_suffix(released.title)
	var record: Dictionary = {
		"id": id_value,
		"name": name,
		"genre_id": released.genre_id,
		"release_count": 1,
		"release_indices": [released_index],
		"first_week": released.week_released,
		"last_week": released.week_released,
		"has_remaster": false,
		"extra_fatigue": 0,
	}
	GameState.franchises[id_value] = record
	released.franchise_id = id_value
	released.sequel_number = 1
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "franchise_created",
		"franchise_id": id_value,
		"name": name,
		"genre_id": released.genre_id,
	})
	return id_value


# Attach a new release to an existing franchise (sequel).
static func add_release(franchise_id: String, released_index: int) -> bool:
	if not GameState.franchises.has(franchise_id):
		return false
	var record: Dictionary = GameState.franchises[franchise_id]
	var released: ReleasedGame = GameState.released_games[released_index]
	record["release_count"] = int(record.get("release_count", 0)) + 1
	var indices: Array = record.get("release_indices", [])
	indices.append(released_index)
	record["release_indices"] = indices
	record["last_week"] = released.week_released
	released.franchise_id = franchise_id
	released.sequel_number = int(record["release_count"])
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "franchise_sequel",
		"franchise_id": franchise_id,
		"name": record.get("name", ""),
		"sequel_number": released.sequel_number,
	})
	return true


# Franchise weight — weighted average rating of the last N releases.
# Returns 0..100 (0 if there are no releases).
static func compute_weight(franchise_id: String) -> float:
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return 0.0
	var indices: Array = record.get("release_indices", [])
	if indices.is_empty():
		return 0.0
	# Most recent RECENT_RELEASES_FOR_WEIGHT releases, last-first.
	var start: int = max(0, indices.size() - RECENT_RELEASES_FOR_WEIGHT)
	var ratings: Array[int] = []
	for i in range(indices.size() - 1, start - 1, -1):
		var idx: int = int(indices[i])
		if idx < 0 or idx >= GameState.released_games.size():
			continue
		ratings.append(GameState.released_games[idx].rating)
	if ratings.is_empty():
		return 0.0
	var weighted_sum: float = 0.0
	var weight_total: float = 0.0
	for i in ratings.size():
		var w: float = WEIGHT_DECAY[i] if i < WEIGHT_DECAY.size() else 0.0
		weighted_sum += float(ratings[i]) * w
		weight_total += w
	if weight_total <= 0.0:
		return 0.0
	return weighted_sum / weight_total


# Studio franchise list with metadata for UI and AI consumers.
static func owned_franchises_summary() -> Array:
	var out: Array = []
	for id in GameState.franchises.keys():
		var record: Dictionary = GameState.franchises[id]
		out.append({
			"id": id,
			"name": record.get("name", ""),
			"genre_id": record.get("genre_id", ""),
			"release_count": int(record.get("release_count", 0)),
			"weight": compute_weight(String(id)),
			"last_week": int(record.get("last_week", 0)),
			"has_remaster": bool(record.get("has_remaster", false)),
		})
	return out


# Auto-generated title for the next sequel. "Name II", "Name III", ...
static func next_sequel_title(franchise_id: String) -> String:
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return ""
	var next_n: int = int(record.get("release_count", 0)) + 1
	return "%s %s" % [record.get("name", ""), _roman(next_n)]


# Series genre — fixed at creation; used to validate sequel choices.
static func genre_for_franchise(franchise_id: String) -> String:
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	return String(record.get("genre_id", ""))


# Tiered sequel-fatigue penalty for the NEXT sequel of a franchise.
# record.release_count = entries already shipped (including the original);
# the next entry is release_count + 1.
#
#   Next entry | Penalty
#   2          |  0
#   3          |  5
#   4          | 10
#   5+         | 15
#
# Called from PressRating.baseline_score() during rating calculation.
static func sequel_fatigue_penalty(franchise_id: String) -> int:
	if franchise_id == "":
		return 0
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return 0
	# release_count = entries shipped so far; the next entry is release_count + 1.
	var count: int = int(record.get("release_count", 0))
	var next_number: int = count + 1
	var base_fatigue: int
	match next_number:
		2:
			base_fatigue = 0
		3:
			base_fatigue = 5
		4:
			base_fatigue = 10
		_:
			base_fatigue = 15 if next_number >= 5 else 0
	# Add extra_fatigue accumulated from competitor releases in the same genre.
	var extra: int = int(record.get("extra_fatigue", 0))
	return base_fatigue + extra


# Sales bonus for the next sequel. Multiplier on the base sales:
#   sequel #2 → 1.0 (no bonus)
#   sequel #3 → 1.20 (+20%)
#   sequel #4 → 1.30 (+30%)
#   sequel #5+ → 1.40 (+40%)
static func sequel_sales_bonus(franchise_id: String) -> float:
	if franchise_id == "":
		return 1.0
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return 1.0
	var count: int = int(record.get("release_count", 0))
	var next_number: int = count + 1
	match next_number:
		2:
			return 1.0
		3:
			return 1.20
		4:
			return 1.30
		_:
			if next_number >= 5:
				return 1.40
	return 1.0


# Hook for competitor releases. When a competitor ships a game in the same
# genre as one of the player's franchises, bump that franchise's extra_fatigue
# by 1. entry is a record from CompetitorReleasesJournal (carries the genre).
static func on_competitor_released(entry: Dictionary) -> void:
	var entry_genre: String = String(entry.get("genre", ""))
	if entry_genre == "":
		return
	for fid in GameState.franchises.keys():
		var record: Dictionary = GameState.franchises[fid]
		if String(record.get("genre_id", "")) == entry_genre:
			record["extra_fatigue"] = int(record.get("extra_fatigue", 0)) + 1


# --- internals ---

# Strip a trailing "II", "III", ... from the title — returns the bare series name.
static func _strip_sequel_suffix(title: String) -> String:
	var parts: PackedStringArray = title.split(" ")
	if parts.size() < 2:
		return title
	var last: String = parts[parts.size() - 1]
	if _is_roman(last):
		var without_last: Array[String] = []
		for i in parts.size() - 1:
			without_last.append(parts[i])
		return " ".join(without_last)
	return title


static func _is_roman(s: String) -> bool:
	if s.is_empty():
		return false
	for c in s:
		if not c in "IVXLCDM":
			return false
	return true


# Integer -> Roman numeral converter. Covers 1..30, which is plenty for this layer.
static func _roman(n: int) -> String:
	const ROMANS: Array[String] = ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X",
		"XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII", "XVIII", "XIX", "XX",
		"XXI", "XXII", "XXIII", "XXIV", "XXV", "XXVI", "XXVII", "XXVIII", "XXIX", "XXX"]
	if n >= 0 and n < ROMANS.size():
		return ROMANS[n]
	return str(n)
