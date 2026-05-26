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
static func critic_score(critic: Dictionary, project: Project, baseline: float) -> float:
	if critic.is_empty() or project == null:
		return 0.0
	var bias_for_genre: float = float(critic.get("genre_bias", {}).get(project.genre_id, 1.0))
	var mood: float = float(critic.get("mood", STARTING_MOOD))
	var severity: float = float(critic.get("severity", 1.0))
	# Mood-фактор центрирован: 0.75..1.25 (при mood=50 → 1.0).
	var raw: float = baseline * bias_for_genre * (0.75 + mood / 200.0) * severity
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
		out.append({
			"id": critic.id,
			"name": critic.name,
			"score": score,
			"genre_bias": float(critic.get("genre_bias", {}).get(project.genre_id, 1.0)),
			"mood": float(critic.get("mood", STARTING_MOOD)),
			"severity": float(critic.get("severity", 1.0)),
			"quote": quote_for(String(critic.id), project, score),
			"archetype": archetype_for(String(critic.id)),
		})
	return out


# P7-нарратив: подобрать цитату критика по rating-bucket. Источник — data/critics.json
# через ContentLoader. Если файла нет или критика нет — возвращаем пустую строку
# (UI пропустит блок цитаты, ничего не сломается). Бонус: critic_d (ностальгик)
# даёт remaster_quote если в студии есть хотя бы один remaster в анамнезе.
# Плейсхолдеры подставляются: {genre}, {theme}, {title}.
static func quote_for(critic_id: String, project: Project, score: int) -> String:
	var critic_data: Dictionary = ContentLoader.get_critic(critic_id)
	if critic_data.is_empty():
		return ""
	# Спец-цитата для ностальгика, если был хоть один remaster в студии.
	if critic_id == "critic_d" and _studio_has_remaster() and critic_data.has("remaster_quote"):
		return _fill_quote_placeholders(String(critic_data["remaster_quote"]), project)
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


# После релиза — эхо в mood критика, если жанр совпадает с его уклоном.
# «Любимый жанр» — тот, где genre_bias > 1.0 (положительный уклон).
static func apply_release_echo(project: Project, rating: int) -> void:
	if project == null or GameState.critics.is_empty():
		return
	for critic in GameState.critics:
		var bias_for_genre: float = float(critic.get("genre_bias", {}).get(project.genre_id, 1.0))
		if bias_for_genre <= 1.0:
			continue  # критик к этому жанру равнодушен или негативен — эха нет
		var delta: float = 0.0
		if rating >= 70:
			delta = MOOD_ECHO_GOOD
		elif rating <= 40:
			delta = MOOD_ECHO_BAD
		_set_mood(critic, float(critic["mood"]) + delta, "релиз %s rating=%d" % [project.genre_id, rating])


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
