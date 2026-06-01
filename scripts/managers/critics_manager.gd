class_name CriticsManager
extends RefCounted

# Атом «Критики и блогеры» из слоя репутации и культуры (карта механик, раздел 5).
# Рубеж 3: критики обезличенные («Критик А», «Критик Б»...). Реальные именные
# (Asmongold и т.п.) — контент-движок Фазы 2+, не здесь (забор рубежа).
#
# По решению PO (C, D):
# - 4 критика, генерируются детерминированно по seed при reset().
# - Параметры: genre_bias 0.85..1.15 на каждый жанр, severity 0.8..1.2, mood 0..100.
# - Оценка одного критика:
#     score = baseline × genre_bias[genre] × (0.85 + mood/200) × severity
#     clamp(0..100)
# - Итоговый рейтинг прессы — среднее оценок 4 критиков.
# - Mood drift: раз в год лёгкий ход к 50 ±1, плюс эхо от последних релизов
#   в его «любимом» жанре (rating ≥70 → +5, ≤40 → −5).

const CRITICS_COUNT: int = 4
# P7-нарратив: имена-аллюзии на 4 архетипа критиков-обозревателей 80-х индустрии.
# Намеренно созвучны архетипам (грубый объективист / академический разборщик /
# циничный молодой англичанин / ностальгик ретро), но НЕ копируют реальных людей
# по имени. Fair-use оммаж стилю, не плагиат. TODO(PO Ловчий): подтвердить или
# заменить, если сходство кажется чрезмерным. См. phase-1-p7-artdir-narrative.md.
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

const RNG_OFFSET: int = 0xC2117C5  # отдельная ветка RNG, не конфликтует с events_rng

# P15-A #7: Genre affinity modifiers. Загружается из data/critic_genre_affinity.json.
# Runtime-кэш; не хранится в GameState (данные статичны).
static var _affinity_cache: Dictionary = {}
static var _affinity_loaded: bool = false

# P15-A §3: Runtime-state критиков (publication, history, goodwill, last_reviews).
# Хранится как словарь critic_id → state Dictionary.
# Инициализируется в _ensure_publication_state() при первом вызове.
# Не кладётся в data/critics.json — данные там защищены.
static var _critic_state: Dictionary = {}  # critic_id → {publication_id, publication_history, goodwill, last_reviews}
static var _pub_state_initialized: bool = false

# P15-A: данные публикаций. Загружаются из data/publications.json если файл есть.
# Fallback: детерминированные заглушки по 4 критикам.
const DEFAULT_PUBLICATIONS: Array[String] = ["pub_igrotechnika", "pub_megapress", "pub_gamebit", "pub_retrovibe"]

# Максимум отзывов в last_reviews на критика.
const LAST_REVIEWS_CAP: int = 10

# Шанс перехода критика в другое издание (раз в год проверяется). 0..1.
const PUBLICATION_TRANSFER_CHANCE: float = 0.08

# Promo recipients хранятся как дополнительное поле в объектах проектов (runtime).
# Ключ в project_meta — "_promo_recipients": Array[String].
# Поскольку Project — RefCounted без произвольных полей, используем параллельный
# словарь keyed по project title (достаточно для текущего паса — у игрока один
# проект за раз). Сбрасывается при новом проекте.
static var _promo_sent: Dictionary = {}  # project_title → Array[String] critic_ids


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


# Оценка одного критика — прозрачная формула.
# Проход 17 / A #19: архетип-модификаторы для сиквелов.
#   «Циничный ветеран» (archetype == "cynical_veteran") → дополнительно -10
#     если проект является сиквелом (project.parent_franchise_id != "").
#   «Слепой поклонник» (archetype == "blind_fan") → игнорирует sequel-penalty
#     (нет дополнительного штрафа; базовый fatigue_penalty из baseline уже
#      применён — его убрать нельзя без доступа к PressRating, поэтому
#      компенсируем +fatigue_penalty для этого критика).
static func critic_score(critic: Dictionary, project: Project, baseline: float) -> float:
	if critic.is_empty() or project == null:
		return 0.0
	var bias_for_genre: float = float(critic.get("genre_bias", {}).get(project.genre_id, 1.0))
	var mood: float = float(critic.get("mood", STARTING_MOOD))
	var severity: float = float(critic.get("severity", 1.0))
	# Mood-фактор центрирован: 0.75..1.25 (при mood=50 → 1.0).
	var raw: float = baseline * bias_for_genre * (0.75 + mood / 200.0) * severity
	# Проход 17 / A #19: архетип-модификатор сиквельного штрафа.
	var archetype: String = archetype_for(String(critic.get("id", "")))
	if project.is_sequel():
		if archetype == "cynical_veteran":
			# Дополнительно -10 на сиквел (поверх базового fatigue из baseline).
			raw -= 10.0
		elif archetype == "blind_fan":
			# Компенсируем fatigue-штраф из baseline для этого критика.
			var franchise_id: String = String(project.parent_franchise_id)
			var fatigue: float = float(FranchiseManager.sequel_fatigue_penalty(franchise_id))
			raw += fatigue
	return clampf(raw, 0.0, 100.0)


# Итоговая оценка прессы — среднее по 4 критикам.
static func final_score(project: Project) -> int:
	ensure_generated()
	var baseline: float = PressRating.baseline_score(project)
	var sum: float = 0.0
	for critic in GameState.critics:
		sum += critic_score(critic, project, baseline)
	var avg: float = sum / float(GameState.critics.size()) if not GameState.critics.is_empty() else 0.0
	return clampi(int(roundf(avg)), 0, 100)


# Развёрнутая раскладка для UI/логов: список «Критик X: N».
# P7-нарратив: каждой строке прикладывается quote/archetype/description из
# data/critics.json. Если файла нет — поля пустые, UI пропустит.
static func evaluate(project: Project) -> Array:
	ensure_generated()
	var baseline: float = PressRating.baseline_score(project)
	var out: Array = []
	for critic in GameState.critics:
		var score: int = int(roundf(critic_score(critic, project, baseline)))
		var q: String = quote_for(String(critic.id), project, score)
		# P15-A §3: фиксируем обзор в last_reviews критика.
		var cid_ev: String = String(critic.id)
		_push_review(cid_ev, project, score, q)
		# P20-A5: регистрируем в буфере топ-3.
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


# P7-нарратив: подобрать цитату критика по rating-bucket. Источник — data/critics.json
# через ContentLoader. Если файла нет или критика нет — возвращаем пустую строку
# (UI пропустит блок цитаты, ничего не сломается). Бонус: critic_d (ностальгик)
# даёт remaster_quote если в студии есть хотя бы один remaster в анамнезе.
# Плейсхолдеры подставляются: {genre}, {theme}, {title}.
#
# P13-A2: с шансом ANTIGRAVITY_PICK_CHANCE можем взять рецензию из
# AntigravityContent (400 рецензий, индексированы по genre/era/score_bucket).
# Это «дополнительный pool», не замена: ностальгик-remaster и data/critics.json
# остаются первичными источниками. Antigravity-рецензия атрибутируется текущему
# критику (имя оставляем) — текст обогащает арсенал, не разрушает архетипы.
static func quote_for(critic_id: String, project: Project, score: int) -> String:
	# Спец-цитата для ностальгика (critic_d), если был хоть один remaster — приоритет
	# выше Antigravity: это уникальный нарратив, который нельзя терять.
	var critic_data: Dictionary = ContentLoader.get_critic(critic_id)
	if critic_id == "critic_d" and _studio_has_remaster() and not critic_data.is_empty() and critic_data.has("remaster_quote"):
		return _fill_quote_placeholders(String(critic_data["remaster_quote"]), project)
	# Antigravity-источник: 50% (детерминированно от critic_id+score+project.title).
	# Если AntigravityContent не загружен / нет подходящей записи — fallback на
	# data/critics.json.
	if _should_use_antigravity_quote(critic_id, project, score):
		var ag_text: String = _quote_from_antigravity(project, score)
		if ag_text != "":
			return _fill_quote_placeholders(ag_text, project)
	# Fallback: data/critics.json (как было до P13-A2).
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
		# Проход 11: bucket-значение может быть массивом вариаций.
		# Детерминированный выбор по score чтобы один проект давал одну цитату.
		var arr: Array = raw_val as Array
		raw = String(arr[score % arr.size()])
	elif typeof(raw_val) == TYPE_STRING:
		raw = raw_val
	if raw == "":
		return ""
	return _fill_quote_placeholders(raw, project)


# P13-A2: шанс взять цитату из AntigravityContent. ~50% и детерминированно
# от seed(критик+score+project.title), чтобы тот же критик на том же релизе давал
# стабильный результат в headless-режиме (sweep).
const ANTIGRAVITY_PICK_CHANCE: float = 0.5

static func _should_use_antigravity_quote(critic_id: String, project: Project, score: int) -> bool:
	if project == null:
		return false
	# Детерминированный выбор: hash(critic_id + title + score) % 100.
	var seed_str: String = critic_id + "|" + project.title + "|" + str(score)
	var h: int = 0
	for c in seed_str:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return float(h % 100) < ANTIGRAVITY_PICK_CHANCE * 100.0


# Достать цитату из AntigravityContent по genre/era/score_bucket. Возвращает
# пустую строку если AntigravityContent не загружен или нет подходящей записи.
static func _quote_from_antigravity(project: Project, score: int) -> String:
	if project == null:
		return ""
	var content: Node = _get_antigravity_content()
	if content == null:
		return ""
	if not bool(content.call("is_loaded")):
		return ""
	# Маппинг score → numeric bucket (как в AntigravityContent.critic_reviews).
	var bucket: String = _score_to_antigravity_bucket(score)
	# Era: текущая эпоха проекта (если у проекта есть era_id_at_release — берём её,
	# иначе текущая эпоха игры). Проект может ещё не иметь release-метаданных,
	# поэтому берём EraManager.current_era() как fallback.
	var era_id: String = String(EraManager.current_era().get("id", ""))
	# Если проект релизнут — используем era_id на момент релиза (через год недели).
	if project != null and project.week_released > 0:
		var rel_year: int = TimeManager.START_YEAR + int(project.week_released / TimeManager.WEEKS_PER_YEAR)
		era_id = String(EraManager.era_at_year(rel_year).get("id", era_id))
	if era_id == "":
		return ""
	# AntigravityContent.get_critic_review(genre, era, bucket) → строка или "".
	var text: String = String(content.call("get_critic_review", project.genre_id, era_id, bucket))
	return text


# 0..100 score → строка bucket в формате Antigravity.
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


# Section 4 (Pass 26): hardened lookup for the AntigravityContent autoload.
# Earlier passes printed "get_critic_review() not present" when this manager ran
# before the autoload finished _ready() (autoload race). The race was transient
# but cost reviewer beats their fallback text. Now we:
#   1. tolerate missing node (returns null, callers fall back),
#   2. tolerate not-yet-loaded state (is_loaded() == false → null),
#   3. only return the node once it is fully loaded so any caller who reaches
#      get_critic_review() through this path is guaranteed a method+data ready.
static func _get_antigravity_content() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var node: Node = tree.root.get_node_or_null("AntigravityContent")
	if node == null:
		return null
	if not node.has_method("get_critic_review"):
		return null
	# Guard against autoload race: if the content pack has not finished parsing
	# its JSON yet, treat as "not available" so callers fall back to data/critics.json.
	if node.has_method("is_loaded") and not bool(node.call("is_loaded")):
		return null
	return node


# Public helper: pull a review text or fall back to a warm canned line.
# Used by the cinematic release scene where an empty quote would leave the
# critic card visibly broken. Never returns "" — even if both Antigravity and
# the data pack are silent, we ship a human one-liner stitched from the genre
# and the score bucket so the moment keeps its texture.
#
# Pass 27 / Agent-2 — optional focus_profile angle.
# When the caller passes the project's focus_profile_summary (from
# ProjectManager.focus_profile_summary), the fallback review is wrapped with
# a focus angle so the release scene answers "за что хвалят / за что ругают"
# the way the player set the focus slider:
#   - dominant_pct >= 0.40 → preface "За {dominant_human}: хвалят."
#   - weak_pct    <= 0.10 → suffix  "Жалуются на {weak_human}."
# Both can trigger together — the player who threw all weight onto art and
# starved sound earns both halves of the sentence.
#
# AntigravityContent reviews are left untouched (writer's voice wins) — the
# focus angle only shapes the fallback text. focus_profile defaults to an
# empty dict so legacy call sites keep their current behaviour.
static func review_or_fallback(genre_id: String, era_id: String, score_bucket: String, focus_profile: Dictionary = {}) -> String:
	var content: Node = _get_antigravity_content()
	if content != null:
		var text: String = String(content.call("get_critic_review", genre_id, era_id, score_bucket))
		if text != "":
			return text
	var base: String = _warm_fallback_review(genre_id, score_bucket)
	return _apply_focus_angle(base, focus_profile)


# Pass 27 / Agent-2 — wrap a fallback review with the player's focus angle.
# Reads dominant / weak stage ids out of focus_profile (see
# ProjectManager.focus_profile_summary) and stitches a Russian preface +
# suffix using human stage names from `_focus_human_name`. Returns `base`
# unchanged when the profile is empty or both thresholds are inactive — so
# neutral focus profiles (~0.25 across all four stages) don't add noise.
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


# Russian human-readable noun phrase for a stage id, in the accusative form
# the prefix / suffix templates expect ("За {phrase}", "Жалуются на {phrase}").
# Falls back to the stage id verbatim if it's an unknown string so we never
# silently swallow a typo'd stage id.
static func _focus_human_name(stage_id: String) -> String:
	match stage_id:
		"design": return "продуманную механику"
		"code":   return "техническое исполнение"
		"art":    return "графику"
		"sound":  return "звуковое оформление"
		_:        return stage_id


# Warm fallback text — a one-line review keyed by score bucket and shaped by genre.
# Tone: matter-of-fact era press, not parody, not memetic. Stays out of the player's way
# but does not leave the card empty (compass: no stub sections).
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


# P7-нарратив: архетип критика для tooltip / press cover (опциональное поле UI).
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


# --- P15-A: publication state, goodwill, last_reviews ---

# Инициализировать runtime-state для критика (если ещё нет).
static func _ensure_publication_state() -> void:
	if _pub_state_initialized:
		return
	_pub_state_initialized = true
	for i in CRITICS_COUNT:
		var cid: String = CRITIC_IDS[i]
		if _critic_state.has(cid):
			continue
		var pub_id: String = DEFAULT_PUBLICATIONS[i]
		# Если publications.json существует — взяли бы оттуда, но файл создаётся P15-B.
		# Пробуем загрузить, fallback на детерминированный DEFAULT.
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


# P15-A §3: Получить текущее издание критика.
static func get_publication_id(critic_id: String) -> String:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return "unknown"
	return String(_critic_state[critic_id].get("publication_id", "unknown"))


# P15-A §3: Получить историю переходов критика.
static func get_publication_history(critic_id: String) -> Array:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return []
	return Array(_critic_state[critic_id].get("publication_history", []))


# P15-A §3: Получить goodwill критика по конкретной франшизе.
static func get_goodwill(critic_id: String, franchise_id: String) -> int:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return 0
	var gw: Dictionary = _critic_state[critic_id].get("goodwill", {})
	return int(gw.get(franchise_id, 0))


# P15-A §3: Изменить goodwill критика к франшизе.
static func modify_goodwill(critic_id: String, franchise_id: String, delta: int) -> void:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return
	var gw: Dictionary = _critic_state[critic_id].get("goodwill", {})
	var current: int = int(gw.get(franchise_id, 0))
	gw[franchise_id] = clampi(current + delta, -100, 100)
	_critic_state[critic_id]["goodwill"] = gw


# P15-A §3: Получить последние N обзоров критика.
static func get_last_reviews(critic_id: String) -> Array:
	_ensure_publication_state()
	if not _critic_state.has(critic_id):
		return []
	return Array(_critic_state[critic_id].get("last_reviews", []))


# P15-A: Добавить обзор в last_reviews критика (вызывается из quote_for).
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
	# Держим не более LAST_REVIEWS_CAP записей.
	while reviews.size() > LAST_REVIEWS_CAP:
		reviews.pop_front()
	_critic_state[critic_id]["last_reviews"] = reviews


# P20-A5: Буфер рецензий по проекту для выбора топ-3 полноэкранного разворота.
# project_title → Array[{critic_id, score, quote, project}]
# Используем title как ключ (у игрока один проект за раз — коллизий нет).
# Сбрасывается после emit'а топ-3 чтобы не засорять память.
static var _top3_buffer: Dictionary = {}
# Сколько рецензий ожидается для проекта (определяется при первом добавлении
# как min(CRITICS_COUNT, реально написавших рецензии при evaluate).
# Значение -1 означает «не инициализировано для этого проекта».
const TOP3_TRIGGER_COUNT: int = 3  # минимум записей перед emit
# Fallback: если через FALLBACK_WEEKS недель после 1-й рецензии топ-3 не добраны —
# emit что есть. В секундах через get_tree().create_timer.
const TOP3_FALLBACK_DELAY: float = 8.0  # 8 секунд реального времени


# Записать рецензию в буфер топ-3 и при необходимости эмитить сигнал.
# Вызывается из evaluate() / evaluate_with_promo() / evaluate_with_breakdown() ПОСЛЕ _push_review.
static func _register_for_top3(critic_id: String, project: Project, score: int, quote: String) -> void:
	if project == null:
		return
	var pid: String = project.title
	if not _top3_buffer.has(pid):
		_top3_buffer[pid] = {"reviews": [], "fallback_set": false, "project": project}
	var entry: Dictionary = _top3_buffer[pid]
	var reviews: Array = entry.get("reviews", [])
	# Не дублируем одного критика.
	for r in reviews:
		if String(r.get("critic_id", "")) == critic_id:
			return
	reviews.append({"critic_id": critic_id, "score": score, "quote": quote, "project": project})
	entry["reviews"] = reviews
	_top3_buffer[pid] = entry

	# При первой записи — ставим fallback-таймер.
	if reviews.size() == 1 and not bool(entry.get("fallback_set", false)):
		_top3_buffer[pid]["fallback_set"] = true
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		if tree != null:
			var t: SceneTreeTimer = tree.create_timer(TOP3_FALLBACK_DELAY)
			t.timeout.connect(func():
				_emit_top3_reviews_for_project(pid))

	# Если собрали достаточно — эмитим сразу.
	if reviews.size() >= TOP3_TRIGGER_COUNT:
		_emit_top3_reviews_for_project(pid)


# Выбрать топ-3 из буфера по score, эмитить fullscreen_review_requested для каждой.
static func _emit_top3_reviews_for_project(pid: String) -> void:
	if not _top3_buffer.has(pid):
		return
	var entry: Dictionary = _top3_buffer[pid]
	var reviews: Array = entry.get("reviews", [])
	if reviews.is_empty():
		_top3_buffer.erase(pid)
		return
	# Сортировка по убыванию score.
	reviews.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("score", 0)) > int(b.get("score", 0)))
	var top3: Array = reviews.slice(0, min(3, reviews.size()))
	_top3_buffer.erase(pid)
	# Эмитим с задержкой 0.5с между карточками чтобы не спавнить все сразу.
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


# P15-A: Ежегодная проверка переходов критиков между изданиями.
# Вызывается из annual_mood_drift() (уже вызывается раз в год из GameState._on_week_tick).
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
		# PUBLICATION_TRANSFER_CHANCE раз в год — случайный переход.
		if rng.randf() >= PUBLICATION_TRANSFER_CHANCE:
			continue
		var current_pub: String = String(_critic_state[cid].get("publication_id", ""))
		# Выбрать другое издание.
		var candidates: Array[String] = []
		for p in available_pubs:
			if p != current_pub and p != "":
				candidates.append(p)
		if candidates.is_empty():
			continue
		var new_pub: String = candidates[rng.randi() % candidates.size()]
		# Обновить историю.
		var history: Array = _critic_state[cid].get("publication_history", [])
		if not history.is_empty():
			history[-1]["left_week"] = TimeManager.current_week
		history.append({"pub_id": new_pub, "joined_week": TimeManager.current_week, "left_week": -1})
		_critic_state[cid]["publication_id"] = new_pub
		_critic_state[cid]["publication_history"] = history
		# Сигнал — UI Press Room обновит timeline.
		GameState.critic_changed_publication.emit(cid, current_pub, new_pub)


# --- P15-A #7: Genre affinity и promo-copy ---

# Загрузить affinity из data/critic_genre_affinity.json (кэшируется).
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


# P15-A #7: Получить affinity-модификатор для критика и жанра.
# Возвращает int в диапазоне -15..+15 (0 если данных нет).
static func get_modifier_for_genre(critic_id: String, genre_id: String) -> int:
	_ensure_affinity_loaded()
	if not _affinity_cache.has(critic_id):
		return 0
	var critic_aff: Variant = _affinity_cache[critic_id]
	if typeof(critic_aff) != TYPE_DICTIONARY:
		return 0
	return int(critic_aff.get(genre_id, 0))


# P15-A #7: Записать факт отправки промо-копии критику для данного проекта.
# Project.promo_recipients реализован как parallel dict (Project — RefCounted без
# произвольных полей). Ключ — project.title.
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


# P15-A #7: Проверить, получил ли критик промо-копию для данного проекта.
static func has_received_promo(critic_id: String, project: Project) -> bool:
	if project == null:
		return false
	var key: String = project.title
	if not _promo_sent.has(key):
		return false
	return critic_id in _promo_sent[key]


# P15-A #7: Список критиков, получивших промо-копию для данного проекта.
static func promo_recipients_for(project: Project) -> Array:
	if project == null:
		return []
	return Array(_promo_sent.get(project.title, []))


# P15-A #7: Очистить промо-данные для проекта (вызывать после релиза).
static func clear_promo_for(project: Project) -> void:
	if project == null:
		return
	_promo_sent.erase(project.title)


# --- P15-A: расширенный evaluate с учётом промо и affinity ---

# Расширенный evaluate: если критик получил промо-копию — гарантированно пишет
# обзор и его score корректируется на affinity modifier.
# Без промо-копии — 50/50 random (детерминированный от seed).
static func evaluate_with_promo(project: Project) -> Array:
	ensure_generated()
	var baseline: float = PressRating.baseline_score(project)
	var out: Array = []
	for critic in GameState.critics:
		var cid: String = String(critic.id)
		# Пишет ли критик обзор?
		var writes_review: bool = has_received_promo(cid, project)
		if not writes_review:
			# 50/50 детерминированный.
			var seed_str: String = cid + "|" + project.title + "|review_chance"
			var h: int = 0
			for c in seed_str:
				h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
			writes_review = (h % 2 == 0)
		if not writes_review:
			continue
		# Базовая оценка.
		var base_score: int = int(roundf(critic_score(critic, project, baseline)))
		# Affinity modifier если промо-копия.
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


# P18-C: Расширенный evaluate с полным modifier_breakdown для CinematicReview.
# Возвращает тот же список что evaluate_with_promo + поле "modifier_breakdown": Array[Dictionary].
# Каждый элемент breakdown: { "label": String, "value": int, "color": String }
# color: "green" (положительный) | "red" (отрицательный) | "neutral"
static func evaluate_with_breakdown(project: Project) -> Array:
	ensure_generated()
	var baseline: float = PressRating.baseline_score(project)
	var out: Array = []
	for critic in GameState.critics:
		var cid: String = String(critic.id)
		# Пишет ли критик обзор?
		var writes_review: bool = has_received_promo(cid, project)
		if not writes_review:
			var seed_str: String = cid + "|" + project.title + "|review_chance"
			var h: int = 0
			for c in seed_str:
				h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
			writes_review = (h % 2 == 0)
		if not writes_review:
			continue
		# Базовая оценка.
		var base_score: int = int(roundf(critic_score(critic, project, baseline)))
		# Affinity modifier если промо-копия.
		var affinity_mod: int = 0
		if has_received_promo(cid, project):
			affinity_mod = get_modifier_for_genre(cid, project.genre_id)
		var final_score: int = clampi(base_score + affinity_mod, 0, 100)
		var q: String = quote_for(cid, project, final_score)
		# --- Построить modifier_breakdown ---
		var breakdown: Array = []
		# 1. Жанровый bias критика.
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
		# 2. Promo-copy.
		if has_received_promo(cid, project):
			breakdown.append({
				"label": "Промо-копия получена",
				"value": affinity_mod if affinity_mod != 0 else 5,
				"color": "green" if (affinity_mod if affinity_mod != 0 else 5) > 0 else "red",
			})
		# 3. Sequel fatigue (через franchise).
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
		# 4. Mood отклонение от 50.
		var mood: float = float(critic.get("mood", STARTING_MOOD))
		var mood_delta: int = int(roundf(mood - STARTING_MOOD))
		if abs(mood_delta) >= 10:
			breakdown.append({
				"label": "Настроение критика (%+d)" % mood_delta,
				"value": mood_delta / 5,
				"color": "green" if mood_delta > 0 else "red",
			})
		# 5. Era-специфика (опционально — если EraManager даёт данные).
		var era_dict: Dictionary = EraManager.current_era()
		var era_name: String = String(era_dict.get("name", ""))
		if era_name != "":
			var era_penalty: int = 0
			# Краш рынка: era_8bit / era_crash — если описание содержит "крах"
			# или era_id == "era_crash".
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
		# P20-A5: регистрируем в буфере топ-3.
		_register_for_top3(cid, project, final_score, q)
	return out


# P15-A #5: Сериализация publication_state (для SaveManager).
static func publication_state_to_dict() -> Dictionary:
	_ensure_publication_state()
	return _critic_state.duplicate(true)


# P15-A #5: Восстановление publication_state из save (для SaveManager).
static func publication_state_from_dict(d: Dictionary) -> void:
	_critic_state = d.duplicate(true)
	_pub_state_initialized = true


# P19-B Разрыв 1: реакция критиков на релиз конкурента.
# Вызывается из CompetitorReleasesJournal._add_to_journal() после emit.
# entry — словарь из AntigravityContent.competitor_releases.
# Критики с genre_bias > 1.0 по жанру конкурента реагируют:
#   rating >= 70 → mood -0.05 (насыщены жанром, строже к следующим)
#   rating < 50  → mood +0.05 («показали как не надо»)
# Поле "rating" в Antigravity записях хранится как число 0-100.
# Если поля нет — считаем 50 (нейтрально, эха нет).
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
			continue  # критик равнодушен или негативен к этому жанру — эха нет
		var delta: float = 0.0
		if comp_rating >= 70:
			delta = -0.05  # насытились жанром — строже к следующим
		elif comp_rating < 50:
			delta = 0.05   # конкурент провалился — критики менее суровы
		if is_equal_approx(delta, 0.0):
			continue
		_set_mood(critic, float(critic["mood"]) + delta,
			"конкурент-релиз жанр=%s rating=%d" % [genre_id, comp_rating])


# После релиза — эхо в mood критика, если жанр совпадает с его уклоном.
# «Любимый жанр» — тот, где genre_bias > 1.0 (положительный уклон).
# P19-B Разрыв 2: goodwill обновляется для критиков, писавших рецензии на этот проект.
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
			continue  # критик к этому жанру равнодушен или негативен — эха нет
		var delta: float = 0.0
		if rating >= 70:
			delta = MOOD_ECHO_GOOD
		elif rating <= 40:
			delta = MOOD_ECHO_BAD
		_set_mood(critic, float(critic["mood"]) + delta, "релиз %s rating=%d" % [project.genre_id, rating])
	# P19-B Разрыв 2: goodwill по рецензиям критиков.
	# Ищем критиков, писавших обзоры на этот проект, и обновляем goodwill.
	if franchise_id == "":
		return  # goodwill привязан к франшизе — без неё пропускаем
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
			continue  # критик не писал обзор на этот проект
		var gw_delta: int = 0
		if review_score >= 70 and rating >= 70:
			gw_delta = 5   # рецензия совпала с успехом
		elif review_score < 50 and rating >= 70:
			gw_delta = -5  # критик обгадил успешную игру — читатели недовольны
		elif review_score < 50 and rating < 50:
			gw_delta = 3   # критик был честен в провале — уважение
		if gw_delta != 0:
			modify_goodwill(cid, franchise_id, gw_delta)


# Ежегодный drift mood к 50.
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
	# P15-A §3: ежегодная проверка переходов критиков между изданиями.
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
