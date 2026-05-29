extends Node

# CompetitorReleasesJournal — autoload журнала пародийных конкурент-релизов.
# Источник: AntigravityContent.competitor_releases (300 записей, era_dawn..era_future1).
#
# Проход 13 / A2:
#   - При каждом game-year boundary (TimeManager.tick, week % WEEKS_PER_YEAR == 0)
#     выбираем 3-5 релизов из AntigravityContent.competitor_releases с матчем по
#     текущему году (поле "year") — если за год есть кандидаты в пуле, иначе
#     fallback на all-era pool.
#   - Каждый выбранный релиз эмитит сигнал competitor_released(release_data).
#   - Журнал держит историю в self.journal (Array[Dictionary], упорядоченный по
#     неделе появления).
#   - API:
#       get_releases_for_year(year) -> Array  — все попавшие в журнал за год.
#       get_releases_for_era(era_id) -> Array — все по эпохе.
#
# UI-интеграция отложена (другой Sonnet работает по phase_0_ui.gd) — слушатели
# подпишутся на competitor_released signal по готовности.

signal competitor_released(release_data: Dictionary)
signal year_releases_added(year: int, count: int)

const MIN_RELEASES_PER_YEAR: int = 3
const MAX_RELEASES_PER_YEAR: int = 5
const ANTIGRAVITY_NODE_PATH: String = "/root/AntigravityContent"

# Журнал: Array[Dictionary]. Каждая запись — копия AntigravityContent record +
# дополнительные поля:
#   _added_week (int)  — игровая неделя, когда релиз попал в журнал.
#   _added_year (int)  — игровой год для удобства выборок.
var journal: Array = []

# RNG отдельной ветки — детерминированно от GameState.events_rng, чтобы sweep
# давал воспроизводимые результаты, и не конфликтовал с другими RNG-ветками.
const RNG_OFFSET: int = 0xC04F03

var _last_year_processed: int = -1
var _ready_done: bool = false


func _ready() -> void:
	TimeManager.tick.connect(_on_week_tick)
	# Подписка на GameState.reset через project_started — нет; вместо этого
	# clear() при reset вызывается явно через прямой сигнал ниже. Если в будущем
	# понадобится — сделать GameState.world_reset() и связать сюда.
	_ready_done = true


func reset() -> void:
	# Сбрасывает журнал. Вызывается из тестов или при new game start.
	journal.clear()
	_last_year_processed = -1


# --- API публичный ---


# Все релизы, добавленные в журнал за указанный игровой год.
func get_releases_for_year(year: int) -> Array:
	var out: Array = []
	for r in journal:
		if int(r.get("_added_year", 0)) == year:
			out.append(r)
	return out


# Все релизы, добавленные в журнал за указанную эпоху (era_id).
func get_releases_for_era(era_id: String) -> Array:
	var out: Array = []
	for r in journal:
		if String(r.get("era", "")) == era_id:
			out.append(r)
	return out


# Все релизы в журнале (хронологически).
func get_all_releases() -> Array:
	return journal.duplicate()


# Количество в журнале — полезно для UI-индикатора.
func size() -> int:
	return journal.size()


# --- Внутренний tick-хендлер ---


func _on_week_tick(week: int) -> void:
	# Не процессим на week==0 (стартовое состояние).
	if week == 0:
		return
	# Триггер: год сменился (week % WEEKS_PER_YEAR == 0 — начало нового года).
	if week % TimeManager.WEEKS_PER_YEAR != 0:
		return
	var year: int = TimeManager.get_year()
	if year == _last_year_processed:
		return
	_last_year_processed = year
	_inject_releases_for_year(year, week)


# Инжект 3-5 релизов в журнал. Сначала пробуем by-year (поле "year" в Antigravity
# совпадает с игровым годом), если пуло пусто — fallback к by-era pool, выбираем
# из тех, что ещё не в журнале.
func _inject_releases_for_year(year: int, week: int) -> void:
	var content: Node = _get_content()
	if content == null:
		return
	var era_id: String = String(EraManager.era_at_year(year).get("id", ""))
	var by_year_pool: Array = _by_year_pool(content, year)
	var fallback_pool: Array = _by_era_unused_pool(content, era_id)
	# Целевое количество в диапазоне MIN..MAX.
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ RNG_OFFSET ^ year
	var target: int = rng.randi_range(MIN_RELEASES_PER_YEAR, MAX_RELEASES_PER_YEAR)
	var added: int = 0
	# Сначала берём по году (это самый «правильный» матч — Antigravity заложил год).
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
	# Если по году не хватило — добираем из era pool (исключая уже добавленные).
	if added < target:
		# Перемешиваем era-pool детерминированно — чтобы один и тот же год давал
		# тот же набор в headless-режиме (sweep-friendly).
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


# Добавить запись в журнал + эмитнуть сигнал. release — словарь из Antigravity.
func _add_to_journal(release: Dictionary, year: int, week: int) -> void:
	# Делаем поверхностную копию, чтобы не мутировать исходный AntigravityContent.
	var entry: Dictionary = release.duplicate(true)
	entry["_added_week"] = week
	entry["_added_year"] = year
	# etalon — может быть пустой строкой (валидное значение по PO-вердикту).
	# Гарантируем что поле существует, для удобства UI.
	if not entry.has("etalon"):
		entry["etalon"] = ""
	journal.append(entry)
	competitor_released.emit(entry)
	# P19-B Разрыв 1: прямой вызов CriticsManager (статический класс без _ready).
	CriticsManager.on_competitor_released(entry)
	# P20-B1: дополнительная усталость от конкурента в том же жанре.
	FranchiseManager.on_competitor_released(entry)


# Пул кандидатов с точным совпадением по году. Не учитывает уже добавленные —
# проверка дубликатов в _inject_releases_for_year.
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


# Пул кандидатов по эпохе, исключая уже добавленные в журнал (по id).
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


# Fisher-Yates на копии массива. Детерминированно от rng.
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
