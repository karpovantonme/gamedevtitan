class_name FranchiseManager
extends RefCounted

# Атом «Вес франшиз» из слоя репутации и культуры (карта механик, раздел 5.7).
# Рубеж 4 Фазы 1. Принцип из карты: франшизы не деградируют случайно —
# вес отражает реальный track record (последние N релизов с весом по убыванию).
#
# Хранилище: GameState.franchises: Dictionary{ id → record }, где record:
#   id            : String (формат "franchise_<N>" — стабильный для логов).
#   name          : String — имя серии (имя первого релиза без номера).
#   genre_id      : String — жанр серии, фиксирован при создании.
#   release_count : int    — число выпущенных частей.
#   release_indices: Array[int] — индексы в GameState.released_games.
#   first_week    : int    — неделя выхода первой части.
#   last_week     : int    — неделя последнего релиза (для триггера ретро-бума, блок 3).
#   has_remaster  : bool   — был ли уже ремастер (блок 3).

const RECENT_RELEASES_FOR_WEIGHT: int = 3
# Веса последних релизов: последний — 1.0, предпоследний — 0.6, тот что до — 0.3.
const WEIGHT_DECAY: Array[float] = [1.0, 0.6, 0.3]

# Проход 10 / Этап 4 — sequel fatigue (2026-05-25).
# Проход 17 / A #19 — тиерный штраф (2026-05-26).
# Штраф растёт с каждой следующей частью серии:
#   Сиквел #2 →  0  (нейтрально)
#   Сиквел #3 → -5
#   Сиквел #4 → -10
#   Сиквел #5+ → -15
# release_count в записи франшизы — число выпущенных частей включая первую.
# Например, при выпуске 3-й части release_count уже == 3 (add_release уже
# инкрементировал). Штраф применяется к части с этим номером.
const SEQUEL_FATIGUE_THRESHOLD: int = 3
const SEQUEL_FATIGUE_PENALTY: int = 5  # legacy-константа, больше не используется напрямую


# Создаёт новую франшизу для только что выпущенного релиза (новый IP).
# Возвращает id созданной записи.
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


# Добавляет новый релиз в существующую франшизу (сиквел).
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


# Вес франшизы — средневзвешенный rating последних N релизов.
# Возвращает 0..100 (0 если релизов нет).
static func compute_weight(franchise_id: String) -> float:
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return 0.0
	var indices: Array = record.get("release_indices", [])
	if indices.is_empty():
		return 0.0
	# Берём последние RECENT_RELEASES_FOR_WEIGHT релизов с конца.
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


# Список франшиз студии с метаданными — для UI и AI.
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


# Готовое имя для следующего сиквела франшизы. "Имя II", "Имя III", ...
static func next_sequel_title(franchise_id: String) -> String:
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return ""
	var next_n: int = int(record.get("release_count", 0)) + 1
	return "%s %s" % [record.get("name", ""), _roman(next_n)]


# Жанр серии — фиксированный после создания, используется для валидации сиквела.
static func genre_for_franchise(franchise_id: String) -> String:
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	return String(record.get("genre_id", ""))


# Проход 10 / Этап 4 + Проход 17 / A #19 — тиерный sequel fatigue.
# Возвращает штраф к рейтингу для СЛЕДУЮЩЕГО сиквела франшизы.
# release_count — число уже выпущенных частей (включая оригинал).
# Следующая часть будет иметь номер release_count + 1.
#
#   Следующий номер | Штраф
#   2               |  0
#   3               |  5
#   4               | 10
#   5+              | 15
#
# Вызывается из PressRating.baseline_score() при расчёте рейтинга.
static func sequel_fatigue_penalty(franchise_id: String) -> int:
	if franchise_id == "":
		return 0
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return 0
	# release_count = число уже выпущенных частей.
	# Следующая часть = release_count + 1.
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
	# P20-B1: прибавляем extra_fatigue от конкурентных релизов в том же жанре.
	var extra: int = int(record.get("extra_fatigue", 0))
	return base_fatigue + extra


# Проход 17 / A #19 — бонус к продажам для следующего сиквела.
# Следующая часть получает мультипликатор базовых продаж:
#   Сиквел #2 → 1.0 (без бонуса)
#   Сиквел #3 → 1.20 (+20%)
#   Сиквел #4 → 1.30 (+30%)
#   Сиквел #5+ → 1.40 (+40%)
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


# P20-B1: обработка выхода игры конкурента. Если конкурент выпустил игру в том
# же жанре что одна из активных франшиз игрока — увеличить extra_fatigue +1.
# entry — Dictionary из CompetitorReleasesJournal (содержит поле genre_id).
static func on_competitor_released(entry: Dictionary) -> void:
	var entry_genre: String = String(entry.get("genre", ""))
	if entry_genre == "":
		return
	for fid in GameState.franchises.keys():
		var record: Dictionary = GameState.franchises[fid]
		if String(record.get("genre_id", "")) == entry_genre:
			record["extra_fatigue"] = int(record.get("extra_fatigue", 0)) + 1


# --- internals ---

# Убирает «II», «III» с конца имени, если есть. Имя первой части без номера.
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


# Простой конвертер целого в римское (для 1..30 — больше для рубежа 4 не нужно).
static func _roman(n: int) -> String:
	const ROMANS: Array[String] = ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X",
		"XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII", "XVIII", "XIX", "XX",
		"XXI", "XXII", "XXIII", "XXIV", "XXV", "XXVI", "XXVII", "XXVIII", "XXIX", "XXX"]
	if n >= 0 and n < ROMANS.size():
		return ROMANS[n]
	return str(n)
