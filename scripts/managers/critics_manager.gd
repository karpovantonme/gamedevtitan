class_name CriticsManager
extends RefCounted

# Critics and bloggers — anonymous archetypes for now (named real-world critics
# come with the content engine in Phase 2+).
#
# Setup:
#   - 4 critics, generated deterministically from seed in reset().
#   - Parameters per critic: genre_bias 0.85..1.15 per genre, severity 0.8..1.2,
#     mood 0..100.
#   - Single-critic score:
#       score = baseline × genre_bias[genre] × (0.85 + mood/200) × severity,
#       clamped to 0..100.
#   - Press rating = mean of all four critic scores.
#   - Mood drift: annual nudge toward 50 by ±1, plus echo from recent releases
#     in the critic's favoured genre (rating >= 70 -> +5, <= 40 -> -5).

const CRITICS_COUNT: int = 4
# Names that allude to four archetypes of 80s industry critics (blunt objectivist
# / academic dissector / cynical young Brit / retro nostalgist). Fair-use homage
# to the style, not to specific real people.
const CRITIC_NAMES: Array[String] = ["Хольгер Шмидт", "Григор Калинин", "Найджел Браун", "Гарри Хейзман"]
const CRITIC_IDS: Array[String] = ["critic_a", "critic_b", "critic_c", "critic_d"]

const GENRE_BIAS_MIN: float = 0.85
const GENRE_BIAS_MAX: float = 1.15
const SEVERITY_MIN: float = 0.8
const SEVERITY_MAX: float = 1.2
const STARTING_MOOD: float = 50.0
const MOOD_MIN: float = 0.0
const MOOD_MAX: float = 100.0
const MOOD_DRIFT_PER_YEAR: float = 1.0
const MOOD_ECHO_GOOD: float = 5.0
const MOOD_ECHO_BAD: float = -5.0

const RNG_OFFSET: int = 0xC2117C5  # separate RNG branch from events_rng

# Genre-affinity modifiers loaded from data/critic_genre_affinity.json.
# Runtime cache; not persisted in GameState because the data is static.
static var _affinity_cache: Dictionary = {}
static var _affinity_loaded: bool = false

# Per-critic runtime state (publication, history, goodwill, last_reviews).
# Lazy-initialized in _ensure_publication_state(); not stored in data/critics.json.
static var _critic_state: Dictionary = {}  # critic_id -> {publication_id, publication_history, goodwill, last_reviews}
static var _pub_state_initialized: bool = false

# Publication data, loaded from data/publications.json when present.
# Fallback: deterministic stubs, one per critic.
const DEFAULT_PUBLICATIONS: Array[String] = ["pub_igrotechnika", "pub_megapress", "pub_gamebit", "pub_retrovibe"]

# Cap on last_reviews entries per critic.
const LAST_REVIEWS_CAP: int = 10

# Chance per year that a critic moves to another publication (0..1).
const PUBLICATION_TRANSFER_CHANCE: float = 0.08

# Promo recipients per project. Project is a RefCounted without arbitrary fields,
# so we keep a parallel dict keyed by project title (one active project at a time
# is enough for the current pass). Cleared on new project.
static var _promo_sent: Dictionary = {}  # project_title -> Array[String] critic_ids


static func ensure_generated() -> void:
	if not GameState.critics.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ RNG_OFFSET
	for i in CRITICS_COUNT:
		var critic: Dictionary = {
			"id": CRITIC_IDS[i],
			"name": CRITIC_NAMES[i],
			"genre_bias": _random_genre_bias(rng),
			"severity": rng.randf_range(SEVERITY_MIN, SEVERITY_MAX),
			"mood": STARTING_MOOD,
		}
		GameState.critics.append(critic)


# Single critic's score — transparent formula. Archetype modifiers for sequels:
#   "cynical_veteran" -> extra -10 on sequels (on top of base fatigue).
#   "blind_fan"       -> ignores sequel fatigue (compensates fatigue_penalty,
#                        since the baseline already deducted it).
static func critic_score(critic: Dictionary, project: Project, baseline: float) -> float:
	if critic.is_empty() or project == null:
		return 0.0
	var bias_for_genre: float = float(critic.get("genre_bias", {}).get(project.genre_id, 1.0))
	var mood: float = float(critic.get("mood", STARTING_MOOD))
	var severity: float = float(critic.get("severity", 1.0))
	# Mood factor centred: 0.75..1.25 (mood=50 -> 1.0).
	var raw: float = baseline * bias_for_genre * (0.75 + mood / 200.0) * severity
	# Archetype modifier on sequel penalty.
	var archetype: String = archetype_for(String(critic.get("id", "")))
	if project.is_sequel():
		if archetype == "cynical_veteran":
			# Additional -10 on sequels (on top of base fatigue from baseline).
			raw -= 10.0
		elif archetype == "blind_fan":
			# Compensate the fatigue penalty baked into baseline for this critic.
			var franchise_id: String = String(project.parent_franchise_id)
			var fatigue: float = float(FranchiseManager.sequel_fatigue_penalty(franchise_id))
			raw += fatigue
	return clampf(raw, 0.0, 100.0)


# Final press rating — mean across the four critics.
static func final_score(project: Project) -> int:
	ensure_generated()
	var baseline: float = PressRating.baseline_score(project)
	var sum: float = 0.0
	for critic in GameState.critics:
		sum += critic_score(critic, project, baseline)
	var avg: float = sum / float(GameState.critics.size()) if not GameState.critics.is_empty() else 0.0
	return clampi(int(roundf(avg)), 0, 100)


# Per-critic breakdown for UI / logs. Each row carries quote/archetype/description
# from data/critics.json; the UI silently skips empty fields when the file is
# missing.
static func evaluate(project: Project) -> Array:
	ensure_generated()
	var baseline: float = PressRating.baseline_score(project)
	var out: Array = []
	for critic in GameState.critics:
		var score: int = int(roundf(critic_score(critic, project, baseline)))
		var q: String = quote_for(String(critic.id), project, score)
		# Record this review in the critic's last_reviews.
		var cid_ev: String = String(critic.id)
		_push_review(cid_ev, project, score, q)
		# Register in the top-3 buffer.
		_register_for_top3(cid_ev, project, score, q)
		out.append({
			"id": critic.id,
			"name": critic.name,
			"score": score,
			"genre_bias": float(critic.get("genre_bias", {}).get(project.genre_id, 1.0)),
			"mood": float(critic.get("mood", STARTING_MOOD)),
			"severity": float(critic.get("severity", 1.0)),
			"quote": q,
			"archetype": archetype_for(String(critic.id)),
		})
	return out


# Pick a critic quote keyed by rating bucket. Source: data/critics.json via
# ContentLoader. Missing file or unknown critic -> empty string and the UI skips
# the quote block. critic_d (the nostalgist) gets a remaster_quote when the
# studio has at least one remaster. Placeholders {genre}, {theme}, {title}.
#
# With probability ANTIGRAVITY_PICK_CHANCE we instead pull a review from
# AntigravityContent (~400 reviews indexed by genre/era/score_bucket). It's an
# additional pool, not a replacement — the nostalgist-remaster line and
# data/critics.json remain primary sources. Antigravity text is attributed to
# the current critic, which enriches voice without breaking archetype.
static func quote_for(critic_id: String, project: Project, score: int) -> String:
	# The nostalgist's remaster line wins over Antigravity — unique narrative.
	var critic_data: Dictionary = ContentLoader.get_critic(critic_id)
	if critic_id == "critic_d" and _studio_has_remaster() and not critic_data.is_empty() and critic_data.has("remaster_quote"):
		return _fill_quote_placeholders(String(critic_data["remaster_quote"]), project)
	# Antigravity source: ~50% (deterministic by critic_id + score + project.title).
	# Falls back to data/critics.json if AntigravityContent isn't loaded or no
	# entry matches.
	if _should_use_antigravity_quote(critic_id, project, score):
		var ag_text: String = _quote_from_antigravity(project, score)
		if ag_text != "":
			return _fill_quote_placeholders(ag_text, project)
	# Fallback path: data/critics.json.
	if critic_data.is_empty():
		return ""
	var quotes: Dictionary = critic_data.get("quotes", {})
	if quotes.is_empty():
		return ""
	var bucket: String = "low"
	if score >= 80:
		bucket = "high"
	elif score >= 60:
		bucket = "good"
	elif score >= 40:
		bucket = "medium"
	var raw_val: Variant = quotes.get(bucket, "")
	var raw: String = ""
	if typeof(raw_val) == TYPE_ARRAY and not (raw_val as Array).is_empty():
		# Bucket value can be an array of variations. Deterministic pick by
		# score so a single project always reads the same quote.
		var arr: Array = raw_val as Array
		raw = String(arr[score % arr.size()])
	elif typeof(raw_val) == TYPE_STRING:
		raw = raw_val
	if raw == "":
		return ""
	return _fill_quote_placeholders(raw, project)


# Chance to use an AntigravityContent quote. ~50%, deterministic from
# critic_id + score + project.title so the same critic on the same release gives
# a stable result in headless (sweep).
const ANTIGRAVITY_PICK_CHANCE: float = 0.5

static func _should_use_antigravity_quote(critic_id: String, project: Project, score: int) -> bool:
	if project == null:
		return false
	# Deterministic pick: hash(critic_id + title + score) % 100.
	var seed_str: String = critic_id + "|" + project.title + "|" + str(score)
	var h: int = 0
	for c in seed_str:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return float(h % 100) < ANTIGRAVITY_PICK_CHANCE * 100.0


# Pull a quote from AntigravityContent by genre/era/score_bucket. Returns "" if
# AntigravityContent isn't loaded or no matching entry exists.
static func _quote_from_antigravity(project: Project, score: int) -> String:
	if project == null:
		return ""
	var content: Node = _get_antigravity_content()
	if content == null:
		return ""
	if not bool(content.call("is_loaded")):
		return ""
	# Map score -> numeric bucket (as in AntigravityContent.critic_reviews).
	var bucket: String = _score_to_antigravity_bucket(score)
	# Default to the current era; if the project has shipped, use the era at release.
	var era_id: String = String(EraManager.current_era().get("id", ""))
	if project != null and project.week_released > 0:
		var rel_year: int = TimeManager.START_YEAR + int(project.week_released / TimeManager.WEEKS_PER_YEAR)
		era_id = String(EraManager.era_at_year(rel_year).get("id", era_id))
	if era_id == "":
		return ""
	# AntigravityContent.get_critic_review(genre, era, bucket) -> String or "".
	var text: String = String(content.call("get_critic_review", project.genre_id, era_id, bucket))
	return text


# Map a 0..100 score to the Antigravity bucket string.
static func _score_to_antigravity_bucket(score: int) -> String:
	if score <= 30:
		return "1-30"
	if score <= 50:
		return "31-50"
	if score <= 70:
		return "51-70"
	if score <= 85:
		return "71-85"
	return "86-100"


# Hardened lookup for the AntigravityContent autoload. Earlier passes printed
# "get_critic_review() not present" when this manager ran before the autoload
# finished _ready() (autoload race). We now:
#   1. tolerate a missing node (returns null, callers fall back),
#   2. tolerate the not-yet-loaded state (is_loaded() == false -> null),
#   3. only return the node once it's fully loaded, so any caller reaching
#      get_critic_review() through this path is guaranteed method + data ready.
static func _get_antigravity_content() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var node: Node = tree.root.get_node_or_null("AntigravityContent")
	if node == null:
		return null
	if not node.has_method("get_critic_review"):
		return null
	# Autoload race guard: if the content pack hasn't finished parsing yet,
	# treat as unavailable so callers fall back to data/critics.json.
	if node.has_method("is_loaded") and not bool(node.call("is_loaded")):
		return null
	return node


# Public helper: pull a review text or fall back to a warm canned line. Used by
# the cinematic release scene where an empty quote would leave the critic card
# visibly broken. Never returns "" — when both Antigravity and the data pack are
# silent we ship a human one-liner stitched from the genre and the score bucket
# so the moment keeps its texture.
#
# Optional focus_profile angle. When the caller passes the project's
# focus_profile_summary (from ProjectManager.focus_profile_summary), the
# fallback review gets a focus preface/suffix so the release scene answers
# "what's being praised / what's being slammed" the way the player set the
# slider:
#   - dominant_pct >= 0.40 -> preface "За {dominant_human}: хвалят."
#   - weak_pct    <= 0.10 -> suffix  "Жалуются на {weak_human}."
# Both can trigger together. AntigravityContent reviews stay untouched (writer's
# voice wins) — focus angle only shapes the fallback text. focus_profile
# defaults to {} so legacy callers are unaffected.
static func review_or_fallback(genre_id: String, era_id: String, score_bucket: String, focus_profile: Dictionary = {}) -> String:
	var content: Node = _get_antigravity_content()
	if content != null:
		var text: String = String(content.call("get_critic_review", genre_id, era_id, score_bucket))
		if text != "":
			return text
	var base: String = _warm_fallback_review(genre_id, score_bucket)
	return _apply_focus_angle(base, focus_profile)


# Wrap a fallback review with the player's focus angle. Reads dominant / weak
# stage ids from focus_profile (see ProjectManager.focus_profile_summary) and
# stitches a Russian preface + suffix using human stage names from
# _focus_human_name. Returns `base` unchanged when the profile is empty or both
# thresholds are inactive — neutral profiles (~0.25 across all four stages)
# don't add noise.
static func _apply_focus_angle(base: String, focus_profile: Dictionary) -> String:
	if focus_profile.is_empty():
		return base
	var dominant: String = String(focus_profile.get("dominant", ""))
	var weak: String = String(focus_profile.get("weak", ""))
	var dom_pct: float = float(focus_profile.get("dominant_pct", 0.0))
	var weak_pct: float = float(focus_profile.get("weak_pct", 0.0))
	var prefix: String = ""
	var suffix: String = ""
	if dominant != "" and dom_pct >= 0.40:
		prefix = "За %s: хвалят. — " % _focus_human_name(dominant)
	if weak != "" and weak_pct > 0.0 and weak_pct <= 0.10 and weak != dominant:
		suffix = " Жалуются на %s." % _focus_human_name(weak)
	if prefix == "" and suffix == "":
		return base
	return "%s%s%s" % [prefix, base, suffix]


# Russian noun phrase for a stage id, in the accusative form the prefix /
# suffix templates expect ("За {phrase}", "Жалуются на {phrase}"). Falls back
# to the stage id verbatim for an unknown string so we never silently swallow
# a typo.
static func _focus_human_name(stage_id: String) -> String:
	match stage_id:
		"design": return "продуманную механику"
		"code":   return "техническое исполнение"
		"art":    return "графику"
		"sound":  return "звуковое оформление"
		_:        return stage_id


# Warm fallback text — one-line review keyed by score bucket and shaped by genre.
# Tone is matter-of-fact era press, not parody, not memetic. Keeps the critic
# card alive even when both content sources are silent.
static func _warm_fallback_review(genre_id: String, score_bucket: String) -> String:
	var genre_name: String = String(ContentLoader.get_genre(genre_id).get("name", genre_id)).to_lower()
	if genre_name == "" or genre_name == genre_id:
		genre_name = "эта вещь"
	match score_bucket:
		"86-100":
			return "Редкий случай, когда %s удаётся почти всё: и атмосфера, и темп, и точность." % genre_name
		"71-85":
			return "Крепкая работа — %s сделана с уважением к жанру, без громких амбиций, но и без халтуры." % genre_name
		"51-70":
			return "Середняк, который не стыдно показать: %s где-то блестит, где-то скрипит — обычное дело." % genre_name
		"31-50":
			return "Идея на месте, исполнение хромает: %s оставляет странное чувство недоделанности." % genre_name
		"1-30":
			return "Сложно сказать что-то хорошее: %s выпускали будто торопясь, и это слышно в каждом такте." % genre_name
		_:
			return "Свежий релиз — рынок ещё не определился, что с ним делать."


# Critic archetype for tooltip / press cover (optional UI field).
static func archetype_for(critic_id: String) -> String:
	var critic_data: Dictionary = ContentLoader.get_critic(critic_id)
	if critic_data.is_empty():
		return ""
	return String(critic_data.get("archetype", ""))


static func _studio_has_remaster() -> bool:
	for rg in GameState.released_games:
		if rg.remaster_released:
			return true
	return false


static func _fill_quote_placeholders(template: String, project: Project) -> String:
	if project == null:
		return template
	var out: String = template
	var genre_name: String = String(ContentLoader.get_genre(project.genre_id).get("name", project.genre_id)).to_lower()
	var theme_name: String = String(ContentLoader.get_theme(project.theme_id).get("name", project.theme_id)).to_lower()
	out = out.replace("{genre}", genre_name)
	out = out.replace("{theme}", theme_name)
	out = out.replace("{title}", project.title)
	return out


# --- Publication state, goodwill, last_reviews ---

# Initialise runtime state for each critic on first call.
static func _ensure_publication_state() -> void:
	if _pub_state_initialized:
		return
	_pub_state_initialized = true
	for i in CRITICS_COUNT:
		var cid: String = CRITIC_IDS[i]
		if _critic_state.has(cid):
			continue
		var pub_id: String = DEFAULT_PUBLICATIONS[i]
		# Prefer publications.json when present; fall back to the deterministic stubs.
		var pubs: Array = _load_publications()
		if pubs.size() > i:
			pub_id = String(pubs[i].get("id", DEFAULT_PUBLICATIONS[i]))
		_critic_state[cid] = {
			"publication_id": pub_id,
			"publication_history": [{"pub_id": pub_id, "joined_week": -1, "left_week": -1}],
			"goodwill": {},          # franchise_id → int
			"last_reviews": [],      # Array of {project_id, score, quote, week}
		}


static func _load_publications() -> Array:
	var path: String = "res://data/publications.json"
	if not FileAccess.file_exists(path):
		return []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var arr: Variant = parsed.get("publications", [])
	if typeof(arr) == TYPE_ARRAY:
		return arr
	return []


# Critic's current publication id.
static func get_publication_id(critic_id: String) -> String:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return "unknown"
	return String(_critic_state[critic_id].get("publication_id", "unknown"))


# Critic's publication transfer history.
static func get_publication_history(critic_id: String) -> Array:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return []
	return Array(_critic_state[critic_id].get("publication_history", []))


# Critic's goodwill toward a specific franchise.
static func get_goodwill(critic_id: String, franchise_id: String) -> int:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return 0
	var gw: Dictionary = _critic_state[critic_id].get("goodwill", {})
	return int(gw.get(franchise_id, 0))


# Update a critic's goodwill toward a franchise by `delta`.
static func modify_goodwill(critic_id: String, franchise_id: String, delta: int) -> void:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return
	var gw: Dictionary = _critic_state[critic_id].get("goodwill", {})
	var current: int = int(gw.get(franchise_id, 0))
	gw[franchise_id] = clampi(current + delta, -100, 100)
	_critic_state[critic_id]["goodwill"] = gw


# The critic's last N reviews.
static func get_last_reviews(critic_id: String) -> Array:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return []
	return Array(_critic_state[critic_id].get("last_reviews", []))


# Append a review to the critic's last_reviews (called from quote_for).
static func _push_review(critic_id: String, project: Project, score: int, quote: String) -> void:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return
	var reviews: Array = _critic_state[critic_id].get("last_reviews", [])
	reviews.append({
		"project_title": project.title if project != null else "",
		"genre_id": project.genre_id if project != null else "",
		"score": score,
		"quote": quote,
		"week": TimeManager.current_week,
	})
	# Keep at most LAST_REVIEWS_CAP entries.
	while reviews.size() > LAST_REVIEWS_CAP:
		reviews.pop_front()
	_critic_state[critic_id]["last_reviews"] = reviews


# Per-project review buffer for the top-3 fullscreen reveal.
# project_title -> Array[{critic_id, score, quote, project}].
# Keyed by title (one active project at a time, no collisions). Cleared after
# the top-3 emit so it doesn't leak.
static var _top3_buffer: Dictionary = {}
# Minimum entries before emitting the top-3.
const TOP3_TRIGGER_COUNT: int = 3
# Fallback delay (seconds): if top-3 doesn't fill within this many seconds of
# the first review, emit whatever we have.
const TOP3_FALLBACK_DELAY: float = 8.0


# Record a review into the top-3 buffer and emit the signal when full. Called
# from evaluate() / evaluate_with_promo() / evaluate_with_breakdown() after
# _push_review.
static func _register_for_top3(critic_id: String, project: Project, score: int, quote: String) -> void:
	if project == null:
		return
	var pid: String = project.title
	if not _top3_buffer.has(pid):
		_top3_buffer[pid] = {"reviews": [], "fallback_set": false, "project": project}
	var entry: Dictionary = _top3_buffer[pid]
	var reviews: Array = entry.get("reviews", [])
	# Don't duplicate a critic.
	for r in reviews:
		if String(r.get("critic_id", "")) == critic_id:
			return
	reviews.append({"critic_id": critic_id, "score": score, "quote": quote, "project": project})
	entry["reviews"] = reviews
	_top3_buffer[pid] = entry

	# Start the fallback timer on the first entry.
	if reviews.size() == 1 and not bool(entry.get("fallback_set", false)):
		_top3_buffer[pid]["fallback_set"] = true
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		if tree != null:
			var t: SceneTreeTimer = tree.create_timer(TOP3_FALLBACK_DELAY)
			t.timeout.connect(func():
				_emit_top3_reviews_for_project(pid))

	# Emit immediately once we have enough entries.
	if reviews.size() >= TOP3_TRIGGER_COUNT:
		_emit_top3_reviews_for_project(pid)


# Pick top-3 from the buffer by score and emit fullscreen_review_requested for each.
static func _emit_top3_reviews_for_project(pid: String) -> void:
	if not _top3_buffer.has(pid):
		return
	var entry: Dictionary = _top3_buffer[pid]
	var reviews: Array = entry.get("reviews", [])
	if reviews.is_empty():
		_top3_buffer.erase(pid)
		return
	# Sort descending by score.
	reviews.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("score", 0)) > int(b.get("score", 0)))
	var top3: Array = reviews.slice(0, min(3, reviews.size()))
	_top3_buffer.erase(pid)
	# Stagger emissions so cards don't all appear simultaneously.
	for i in top3.size():
		var rev: Dictionary = top3[i]
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		if tree == null:
			break
		var delay: float = float(i) * 0.6
		var t: SceneTreeTimer = tree.create_timer(delay)
		t.timeout.connect(func():
			var project_ref: Project = rev.get("project")
			var cid: String = String(rev.get("critic_id", ""))
			var sc: int = int(rev.get("score", 0))
			var qt: String = String(rev.get("quote", ""))
			GameState.fullscreen_review_requested.emit(cid, project_ref, sc, qt))


# Annual publication-transfer check. Called from annual_mood_drift() which is
# invoked once a year from GameState._on_week_tick.
static func maybe_transfer_publications(rng: RandomNumberGenerator) -> void:
	_ensure_publication_state()
	var pubs: Array = _load_publications()
	var available_pubs: Array[String] = []
	if pubs.is_empty():
		available_pubs.assign(DEFAULT_PUBLICATIONS)
	else:
		for p in pubs:
			available_pubs.append(String(p.get("id", "")))
	if available_pubs.size() < 2:
		return
	for cid in CRITIC_IDS:
		if not _critic_state.has(cid):
			continue
		# PUBLICATION_TRANSFER_CHANCE roll per year for a random move.
		if rng.randf() >= PUBLICATION_TRANSFER_CHANCE:
			continue
		var current_pub: String = String(_critic_state[cid].get("publication_id", ""))
		# Pick a different publication.
		var candidates: Array[String] = []
		for p in available_pubs:
			if p != current_pub and p != "":
				candidates.append(p)
		if candidates.is_empty():
			continue
		var new_pub: String = candidates[rng.randi() % candidates.size()]
		# Update history.
		var history: Array = _critic_state[cid].get("publication_history", [])
		if not history.is_empty():
			history[-1]["left_week"] = TimeManager.current_week
		history.append({"pub_id": new_pub, "joined_week": TimeManager.current_week, "left_week": -1})
		_critic_state[cid]["publication_id"] = new_pub
		_critic_state[cid]["publication_history"] = history
		# Signal — Press Room UI updates the timeline.
		GameState.critic_changed_publication.emit(cid, current_pub, new_pub)


# --- Genre affinity and promo copies ---

# Load affinity from data/critic_genre_affinity.json (cached).
static func _ensure_affinity_loaded() -> void:
	if _affinity_loaded:
		return
	_affinity_loaded = true
	var path: String = "res://data/critic_genre_affinity.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var aff: Variant = parsed.get("affinity", {})
	if typeof(aff) == TYPE_DICTIONARY:
		_affinity_cache = aff


# Affinity modifier for a critic+genre pair. Returns int in -15..+15 (0 when unknown).
static func get_modifier_for_genre(critic_id: String, genre_id: String) -> int:
	_ensure_affinity_loaded()
	if not _affinity_cache.has(critic_id):
		return 0
	var critic_aff: Variant = _affinity_cache[critic_id]
	if typeof(critic_aff) != TYPE_DICTIONARY:
		return 0
	return int(critic_aff.get(genre_id, 0))


# Record that a promo copy was sent to a critic for a project. Implemented as a
# parallel dict since Project is a RefCounted without arbitrary fields; keyed by
# project.title.
static func send_promo_copy(critic_id: String, project: Project) -> void:
	if project == null:
		return
	var key: String = project.title
	if not _promo_sent.has(key):
		_promo_sent[key] = []
	var recipients: Array = _promo_sent[key]
	if critic_id not in recipients:
		recipients.append(critic_id)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "promo_copy_sent",
		"critic_id": critic_id,
		"project_title": project.title,
	})


# Did the critic receive a promo copy for this project?
static func has_received_promo(critic_id: String, project: Project) -> bool:
	if project == null:
		return false
	var key: String = project.title
	if not _promo_sent.has(key):
		return false
	return critic_id in _promo_sent[key]


# Critics who received a promo copy for this project.
static func promo_recipients_for(project: Project) -> Array:
	if project == null:
		return []
	return Array(_promo_sent.get(project.title, []))


# Clear promo data for a project. Call after release.
static func clear_promo_for(project: Project) -> void:
	if project == null:
		return
	_promo_sent.erase(project.title)


# --- Promo + affinity aware evaluate ---

# Extended evaluate: a critic with a promo copy always writes a review and gets
# the affinity modifier baked into the score. Without a promo copy the
# review-or-not coin flip is deterministic from seed.
static func evaluate_with_promo(project: Project) -> Array:
	ensure_generated()
	var baseline: float = PressRating.baseline_score(project)
	var out: Array = []
	for critic in GameState.critics:
		var cid: String = String(critic.id)
		# Does this critic write a review?
		var writes_review: bool = has_received_promo(cid, project)
		if not writes_review:
			# Deterministic coin flip.
			var seed_str: String = cid + "|" + project.title + "|review_chance"
			var h: int = 0
			for c in seed_str:
				h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
			writes_review = (h % 2 == 0)
		if not writes_review:
			continue
		# Base score.
		var base_score: int = int(roundf(critic_score(critic, project, baseline)))
		# Affinity modifier when a promo copy was sent.
		var affinity_mod: int = 0
		if has_received_promo(cid, project):
			affinity_mod = get_modifier_for_genre(cid, project.genre_id)
		var final_score: int = clampi(base_score + affinity_mod, 0, 100)
		var q: String = quote_for(cid, project, final_score)
		out.append({
			"id": cid,
			"name": critic.name,
			"score": final_score,
			"affinity_mod": affinity_mod,
			"had_promo": has_received_promo(cid, project),
			"genre_bias": float(critic.get("genre_bias", {}).get(project.genre_id, 1.0)),
			"mood": float(critic.get("mood", STARTING_MOOD)),
			"severity": float(critic.get("severity", 1.0)),
			"quote": q,
			"archetype": archetype_for(cid),
			"publication_id": get_publication_id(cid),
		})
	return out


# Evaluate with full modifier_breakdown for the cinematic review. Returns the
# same list as evaluate_with_promo plus a "modifier_breakdown": Array[Dictionary]
# field. Each entry: { "label": String, "value": int, "color": String } where
# color is "green" (positive), "red" (negative), or "neutral".
static func evaluate_with_breakdown(project: Project) -> Array:
	ensure_generated()
	var baseline: float = PressRating.baseline_score(project)
	var out: Array = []
	for critic in GameState.critics:
		var cid: String = String(critic.id)
		# Does this critic write a review?
		var writes_review: bool = has_received_promo(cid, project)
		if not writes_review:
			var seed_str: String = cid + "|" + project.title + "|review_chance"
			var h: int = 0
			for c in seed_str:
				h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
			writes_review = (h % 2 == 0)
		if not writes_review:
			continue
		# Base score.
		var base_score: int = int(roundf(critic_score(critic, project, baseline)))
		# Affinity modifier when a promo copy was sent.
		var affinity_mod: int = 0
		if has_received_promo(cid, project):
			affinity_mod = get_modifier_for_genre(cid, project.genre_id)
		var final_score: int = clampi(base_score + affinity_mod, 0, 100)
		var q: String = quote_for(cid, project, final_score)
		# --- Build modifier_breakdown ---
		var breakdown: Array = []
		# 1. Critic's genre bias.
		var bias: float = float(critic.get("genre_bias", {}).get(project.genre_id, 1.0))
		var bias_delta: int = int(roundf((bias - 1.0) * 100.0))
		if bias_delta != 0:
			var archetype_label: String = archetype_for(cid)
			var genre_data: Dictionary = ContentLoader.get_genre(project.genre_id)
			var genre_name: String = String(genre_data.get("name", project.genre_id)).to_lower()
			breakdown.append({
				"label": "Жанр %s × архетип %s" % [genre_name, archetype_label if archetype_label != "" else cid],
				"value": bias_delta,
				"color": "green" if bias_delta > 0 else "red",
			})
		# 2. Promo copy.
		if has_received_promo(cid, project):
			breakdown.append({
				"label": "Промо-копия получена",
				"value": affinity_mod if affinity_mod != 0 else 5,
				"color": "green" if (affinity_mod if affinity_mod != 0 else 5) > 0 else "red",
			})
		# 3. Sequel fatigue (via franchise).
		var archetype: String = archetype_for(cid)
		if project.is_sequel():
			var fatigue: int = FranchiseManager.sequel_fatigue_penalty(project.parent_franchise_id)
			if fatigue != 0:
				var franchise_dict: Dictionary = GameState.franchises.get(project.parent_franchise_id, {})
				var sequel_num: int = int(franchise_dict.get("release_indices", []).size()) + 1
				breakdown.append({
					"label": "Игра — %d-й сиквел (усталость франшизы)" % sequel_num,
					"value": -fatigue,
					"color": "red",
				})
			if archetype == "cynical_veteran":
				breakdown.append({
					"label": "Циничный ветеран — доп. штраф за сиквел",
					"value": -10,
					"color": "red",
				})
			elif archetype == "blind_fan":
				breakdown.append({
					"label": "Слепой фанат — игнорирует усталость серии",
					"value": FranchiseManager.sequel_fatigue_penalty(project.parent_franchise_id),
					"color": "green",
				})
		# 4. Mood deviation from 50.
		var mood: float = float(critic.get("mood", STARTING_MOOD))
		var mood_delta: int = int(roundf(mood - STARTING_MOOD))
		if abs(mood_delta) >= 10:
			breakdown.append({
				"label": "Настроение критика (%+d)" % mood_delta,
				"value": mood_delta / 5,
				"color": "green" if mood_delta > 0 else "red",
			})
		# 5. Era-specific modifiers when EraManager has data.
		var era_dict: Dictionary = EraManager.current_era()
		var era_name: String = String(era_dict.get("name", ""))
		if era_name != "":
			var era_penalty: int = 0
			# Market crash penalty on era_crash.
			var era_id_check: String = String(era_dict.get("id", ""))
			if era_id_check == "era_crash":
				era_penalty = -8
				breakdown.append({
					"label": "Эпоха: %s" % era_name,
					"value": era_penalty,
					"color": "red",
				})
		out.append({
			"id": cid,
			"name": critic.name,
			"score": final_score,
			"affinity_mod": affinity_mod,
			"had_promo": has_received_promo(cid, project),
			"genre_bias": float(critic.get("genre_bias", {}).get(project.genre_id, 1.0)),
			"mood": float(critic.get("mood", STARTING_MOOD)),
			"severity": float(critic.get("severity", 1.0)),
			"quote": q,
			"archetype": archetype_for(cid),
			"publication_id": get_publication_id(cid),
			"goodwill": get_goodwill(cid, String(project.parent_franchise_id if project.is_sequel() else "")),
			"modifier_breakdown": breakdown,
		})
		# Register in the top-3 buffer.
		_register_for_top3(cid, project, final_score, q)
	return out


# Serialize publication_state for SaveManager.
static func publication_state_to_dict() -> Dictionary:
	_ensure_publication_state()
	return _critic_state.duplicate(true)


# Restore publication_state from a save (for SaveManager).
static func publication_state_from_dict(d: Dictionary) -> void:
	_critic_state = d.duplicate(true)
	_pub_state_initialized = true


# Critics react to a competitor release. Called from
# CompetitorReleasesJournal._add_to_journal() after the emit. `entry` is a row
# from AntigravityContent.competitor_releases. Critics with genre_bias > 1.0
# on the competitor's genre react:
#   rating >= 70 -> mood -0.05 (saturated, stricter toward future entries)
#   rating < 50  -> mood +0.05 ("at least we know how not to")
# Missing rating defaults to 50 (no echo).
static func on_competitor_released(entry: Dictionary) -> void:
	ensure_generated()
	if GameState.critics.is_empty():
		return
	var genre_id: String = String(entry.get("genre", ""))
	if genre_id == "":
		return
	var comp_rating: int = int(entry.get("rating", 50))
	for critic in GameState.critics:
		var bias_for_genre: float = float(critic.get("genre_bias", {}).get(genre_id, 1.0))
		if bias_for_genre <= 1.0:
			continue  # critic is indifferent or negative on the genre — no echo
		var delta: float = 0.0
		if comp_rating >= 70:
			delta = -0.05  # saturated, stricter toward next entries
		elif comp_rating < 50:
			delta = 0.05   # competitor flopped, critics get a little gentler
		if is_equal_approx(delta, 0.0):
			continue
		_set_mood(critic, float(critic["mood"]) + delta,
			"конкурент-релиз жанр=%s rating=%d" % [genre_id, comp_rating])


# Post-release mood echo for critics whose favoured genre (genre_bias > 1.0)
# matches the project. Also updates goodwill for critics who wrote a review on
# this project.
static func apply_release_echo(project: Project, rating: int) -> void:
	if project == null or GameState.critics.is_empty():
		return
	_ensure_publication_state()
	var franchise_id: String = ""
	if project.is_sequel():
		franchise_id = String(project.parent_franchise_id)
	else:
		var fid_val = project.get("franchise_id")
		if fid_val != null and typeof(fid_val) == TYPE_STRING:
			franchise_id = fid_val as String
	for critic in GameState.critics:
		var cid: String = String(critic.get("id", ""))
		var bias_for_genre: float = float(critic.get("genre_bias", {}).get(project.genre_id, 1.0))
		if bias_for_genre <= 1.0:
			continue  # critic is indifferent or negative on this genre — no echo
		var delta: float = 0.0
		if rating >= 70:
			delta = MOOD_ECHO_GOOD
		elif rating <= 40:
			delta = MOOD_ECHO_BAD
		_set_mood(critic, float(critic["mood"]) + delta, "релиз %s rating=%d" % [project.genre_id, rating])
	# Goodwill update for critics who reviewed this project.
	if franchise_id == "":
		return  # goodwill is franchise-scoped — skip when there's no franchise
	for cid in CRITIC_IDS:
		if not _critic_state.has(cid):
			continue
		var reviews: Array = _critic_state[cid].get("last_reviews", [])
		var review_score: int = -1
		for rev in reviews:
			if String(rev.get("project_title", "")) == project.title:
				review_score = int(rev.get("score", -1))
				break
		if review_score < 0:
			continue  # critic didn't review this project
		var gw_delta: int = 0
		if review_score >= 70 and rating >= 70:
			gw_delta = 5   # review aligned with success
		elif review_score < 50 and rating >= 70:
			gw_delta = -5  # critic trashed a successful game — readers unhappy
		elif review_score < 50 and rating < 50:
			gw_delta = 3   # critic was honest in a flop — earned respect
		if gw_delta != 0:
			modify_goodwill(cid, franchise_id, gw_delta)


# Annual mood drift toward 50.
static func annual_mood_drift() -> void:
	for critic in GameState.critics:
		var current: float = float(critic.get("mood", STARTING_MOOD))
		if is_equal_approx(current, STARTING_MOOD):
			continue
		var step: float = MOOD_DRIFT_PER_YEAR
		var new_value: float = current
		if current > STARTING_MOOD:
			new_value = max(STARTING_MOOD, current - step)
		else:
			new_value = min(STARTING_MOOD, current + step)
		_set_mood(critic, new_value, "ежегодный drift")
	# Annual publication-transfer check.
	maybe_transfer_publications(GameState.events_rng)


# --- internals ---

static func _set_mood(critic: Dictionary, value: float, reason: String) -> void:
	var clamped: float = clampf(value, MOOD_MIN, MOOD_MAX)
	if is_equal_approx(critic["mood"], clamped):
		return
	var before: float = critic["mood"]
	critic["mood"] = clamped
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "critic_mood_change",
		"critic_id": critic.id,
		"critic_name": critic.name,
		"delta": clamped - before,
		"value_before": before,
		"value_after": clamped,
		"reason": reason,
	})


static func _random_genre_bias(rng: RandomNumberGenerator) -> Dictionary:
	var out: Dictionary = {}
	for genre_id in ContentLoader.genre_ids():
		out[String(genre_id)] = rng.randf_range(GENRE_BIAS_MIN, GENRE_BIAS_MAX)
	return out
