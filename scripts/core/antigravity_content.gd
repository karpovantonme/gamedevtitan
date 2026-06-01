extends Node

# AntigravityContent — autoload-синглтон для контент-пака Antigravity texts-v1.
# Загружает 6 JSON при старте, хранит в типизированных полях, предоставляет API выборки.
#
# Проход 13 / A1 — ContentLoaderAntigravity.
# JSON остаются в assets/generated/antigravity-texts-v1/ (решение PO).
# Интеграция в менеджеры — A2/A3.

const BASE_PATH: String = "res://assets/generated/antigravity-texts-v1/"

# Типизированные поля хранения.
var events: Array = []                # 600 записей
var competitor_releases: Array = []   # 300 записей
var critic_reviews: Array = []        # 400 записей (score_bucket нормализован: P13/A1)
var team_replies: Dictionary = {}     # trigger (String) → Array[Dictionary]
# Pass 26 / Agent-1 — Section 1 (living studio).
# Secondary index over the same `team_replies.json` entries grouped by the
# new `category` field (work / life / world / relationship / money). The
# trigger index above is kept verbatim for the event-driven path (release,
# salary, hire, ...). This category index powers the idle chatter loop,
# where lines are picked by category WEIGHTS, not by trigger.
var team_replies_by_category: Dictionary = {}  # category (String) → Array[Dictionary]
# Idle chatter weights — work-heavy, money-rare. PO directive from the P26
# kickoff: ratio 45 / 20 / 15 / 15 / 5. Order intentional — work first because
# it's the most common visible state of the studio.
const TEAM_CHATTER_WEIGHTS: Dictionary = {
	"work":         45,
	"life":         20,
	"world":        15,
	"relationship": 15,
	"money":         5,
}
var media_events: Array = []          # 250 записей
var trends: Array = []                # 150 записей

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
	# P21 / B1 — E2: мёрж finale-реплик (meta_unrest и другие слоёвые триггеры).
	# A2 создал data/finale/layer_0_team_replies.json — подгружаем и мержим в индекс.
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

# get_event(filter) — фильтр по era/weight/cooldown_weeks.
# filter ключи (все опциональны):
#   era: String — точное совпадение поля "era" (или "any")
#   min_weight: int — минимальный вес события (поле "weight", если есть)
#   max_cooldown: int — максимальное cooldown_weeks события (поле "cooldown_weeks", если есть)
# Возвращает случайный словарь из пула или {} если пул пуст.
func get_event(filter: Dictionary = {}) -> Dictionary:
	var pool: Array = []
	var era_filter: String = filter.get("era", "")
	var min_weight: int = filter.get("min_weight", 0)
	var max_cooldown: int = filter.get("max_cooldown", 9999)
	for ev in events:
		if not ev is Dictionary:
			continue
		# era-фильтр
		if era_filter != "":
			var ev_era: String = ev.get("era", "")
			if ev_era != era_filter and ev_era != "any":
				continue
		# weight-фильтр (поле может отсутствовать — считаем вес=5)
		var w: int = int(ev.get("weight", 5))
		if w < min_weight:
			continue
		# cooldown-фильтр (поле может отсутствовать — считаем cooldown=0)
		var cd: int = int(ev.get("cooldown_weeks", 0))
		if cd > max_cooldown:
			continue
		pool.append(ev)
	if pool.is_empty():
		return {}
	return pool[randi() % pool.size()]


# get_critic_review(genre, era, score_bucket) — случайная рецензия из пула.
# Параметры совпадают с полями critic_reviews.json после нормализации.
# genre_trigger "any" подходит к любому жанру.
# Возвращает строку-текст рецензии или "" если пул пуст.
func get_critic_review(genre: String, era: String, score_bucket: String) -> String:
	var pool: Array = []
	for rev in critic_reviews:
		if not rev is Dictionary:
			continue
		if str(rev.get("era_trigger", "")) != era:
			continue
		if str(rev.get("score_bucket", "")) != score_bucket:
			continue
		# genre_trigger может быть null в данных Antigravity — трактуем как "any".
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


# get_team_reply(trigger, era) — случайная фраза из пула по триггеру.
# era — опциональный дополнительный фильтр (поле context_tags или era, если есть).
# Если era-специфичных нет — берём из всего пула триггера.
# Возвращает строку или "".
func get_team_reply(trigger: String, era: String = "") -> String:
	if not team_replies.has(trigger):
		return ""
	var pool: Array = team_replies[trigger]
	if pool.is_empty():
		return ""
	# Попробуем era-специфичный пул (поле "era" в записи, если Antigravity его добавил)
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


# get_competitor_releases_for_era(era_id, year) — релизы конкурентов эпохи.
# year=0 → все записи эпохи; year>0 → только за конкретный год.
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


# get_media_event_for_year(year) — медиа-событие, активное в заданный год.
# Возвращает словарь или {} если нет подходящего.
# Логика: ищем media_events с полем year == year; если несколько — random из них.
func get_media_event_for_year(year: int) -> Dictionary:
	var pool: Array = []
	for me in media_events:
		if not me is Dictionary:
			continue
		if int(me.get("year", -1)) == year:
			pool.append(me)
	if pool.is_empty():
		return {}
	return pool[randi() % pool.size()]


# get_active_trend(year) — активный тренд для года.
# Возвращает словарь или {}.
func get_active_trend(year: int) -> Dictionary:
	var pool: Array = []
	for tr in trends:
		if not tr is Dictionary:
			continue
		if int(tr.get("year", -1)) == year:
			pool.append(tr)
	if pool.is_empty():
		return {}
	return pool[randi() % pool.size()]


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

# P21 / B1 — E2: подгрузить finale team replies и смержить в существующий индекс.
# Формат файла: JSON array с теми же полями что team_replies.json (trigger, text, ...).
# Мёрж: trigger → append items в team_replies[trigger]; дублей не проверяем (разные id).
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

# Загрузить JSON-файл как Array. При ошибке — вернуть [].
# Файл должен содержать JSON array на корне.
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


# Построить индекс team_replies: trigger → Array[Dictionary].
# Это оптимизирует get_team_reply до O(1) по триггеру.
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


# Pass 26 / Agent-1: build the by-category index used by `pick_team_chatter`.
# Each entry in `team_replies.json` was tagged with a `category` field during
# P26 content prep — work / life / world / relationship / money. Entries that
# somehow lack the tag fall into "work" so the idle loop never returns "".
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
