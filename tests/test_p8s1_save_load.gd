extends Node

# Canonical enum access for finale layer (legacy String mirror has been removed).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Smoke-тест save/load roundtrip (Проход 8 / Этап 1).
# Запуск: Godot --headless --path . -- --p8s1-save-load
#
# Сценарий:
#   1. Подготовить «живое» состояние: команда, деньги, релиз, current project,
#      tutorial-флаги, эндгейм-параметры, прологовые выборы, RNG.
#   2. SaveManager.save_to_file() → save.json в user://.
#   3. GameState.reset() + TimeManager.reset() → состояние «новой партии».
#   4. SaveManager.load_from_file().
#   5. Assert: все поля восстановлены.
#   6. clear_save() → файл удалён.

var _failures: Array[String] = []
var _started: bool = false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if _started:
		return
	_started = true

	# --- 1. Подготовка состояния ---

	# Пролог — пропускаем «безопасным» путём (без greed-score).
	_complete_prologue_for_tests()

	# Команда.
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)
	_assert(GameState.team.size() == 2, "стартовая команда — 2 сотрудника")

	# Меняем поля сотрудников — чтобы убедиться что они сохраняются «как есть».
	GameState.team[0].morale = 42.5
	GameState.team[0].low_morale_streak = 3
	GameState.team[0].unavailable_until_week = 17

	# Деньги — отличные от стартовых.
	GameState.money = 123456.78
	GameState.tech_level = 1.42
	GameState.reputation = 67.3
	GameState.hype = 28.5
	GameState.fanbase = 15042.0

	# Tutorial-флаги — частично открытые.
	GameState.tutorial_genres_open = true
	GameState.tutorial_hiring_open = true
	GameState.game_reports_shown_count = 2

	# Time — продвинуть до конкретной недели + speed.
	TimeManager.current_week = 137
	TimeManager.set_speed(2.0)

	# Релиз — добавляем в released_games напрямую.
	var rg := ReleasedGame.new("Test Title", "rpg", "fantasy", "home_pc", 74, 250000.0, 130)
	rg.franchise_id = "franchise_1"
	rg.sequel_number = 1
	rg.sales_units = 12500
	GameState.released_games.append(rg)
	GameState.franchises["franchise_1"] = {
		"id": "franchise_1",
		"name": "Test",
		"genre_id": "rpg",
		"release_count": 1,
		"release_indices": [0],
		"first_week": 130,
		"last_week": 130,
		"has_remaster": false,
	}
	GameState._franchise_counter = 1

	# Current project в активной разработке.
	var p := Project.new("WIP Project", "puzzle", "sci_fi", "home_pc", 135,
		{"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1}, "")
	p.progress["design"] = 0.6
	p.progress["code"] = 0.45
	p.quality["design"] = 22.0
	p.quality["code"] = 14.5
	GameState.set_current_project(p)

	# Эндгейм / финал / пролог-флаги.
	GameState.endgame_active = true
	GameState.endgame_pressure = 2
	GameState.endgame_goals = {"goal_a": true, "goal_b": false}
	GameState.prestige_points = 4
	GameState.greed_score = 7
	# Write canonical enum; legacy String mirror finale_state has been removed.
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
	GameState.finale_level = 1
	GameState.finale_branch = "default"
	GameState.finale_offered = true

	# Pending events + event_log — Dictionary'и.
	GameState.pending_events.append({
		"id": 99,
		"type": "burnout",
		"employee_id": GameState.team[0].id,
		"summary": "test pending",
		"deadline_week": 145,
		"default": "decline",
		"options": [{"key": "accept", "label": "OK", "summary": ""}],
	})
	GameState.event_log.append({"week": 130, "type": "test_marker", "delta": 1.0})

	# RNG seed — должен пережить save/load.
	GameState.events_rng.seed = 0xC0FFEE

	# Relationships + unlocks — простые Dict.
	GameState.relationships["a__b"] = -25.0
	GameState.unlocks["studio_chair"] = true
	GameState.unlocks["studio_lamp"] = false

	# Critics — генерим, чтобы был непустой массив для сравнения.
	CriticsManager.ensure_generated()
	_assert(GameState.critics.size() == 4, "должно быть 4 критика")

	# Money history.
	GameState.money_history.clear()
	for v in [100000.0, 110000.0, 120000.0]:
		GameState.money_history.append(v)

	# --- Снимок ожидаемых значений (до save) ---
	var expected: Dictionary = _snapshot_state()

	# --- 2. Save ---
	var save_ok: bool = SaveManager.save_to_file()
	_assert(save_ok, "save_to_file должен вернуть true")
	_assert(SaveManager.has_save(), "после save файл должен существовать")
	_assert(SaveManager.has_valid_save(), "save должен быть валидным")

	# --- 3. Reset до «пустого» состояния ---
	GameState.reset()
	TimeManager.reset()
	# После reset() — пролог стартует заново, current_week = 0 и т.д.
	_assert(GameState.money == GameState.STARTING_MONEY, "после reset money == STARTING_MONEY")
	_assert(GameState.team.size() == 0, "после reset team пуста")
	_assert(GameState.released_games.size() == 0, "после reset released_games пустой")
	_assert(GameState.current_project == null, "после reset current_project = null")
	_assert(TimeManager.current_week == 0, "после reset current_week = 0")

	# --- 4. Load ---
	var load_ok: bool = SaveManager.load_from_file()
	_assert(load_ok, "load_from_file должен вернуть true")

	# --- 5. Сверка восстановленного state ---
	var actual: Dictionary = _snapshot_state()
	_compare_snapshots(expected, actual)

	# Структурные проверки по типам.
	_assert(GameState.current_project != null, "current_project должен восстановиться")
	if GameState.current_project != null:
		_assert(GameState.current_project.title == "WIP Project", "title проекта восстановлен")
		_assert(is_equal_approx(GameState.current_project.progress["design"], 0.6), "progress design 0.6")
		_assert(is_equal_approx(GameState.current_project.quality["code"], 14.5), "quality code 14.5")
	_assert(GameState.team.size() == 2, "команда из 2 восстановлена")
	if GameState.team.size() >= 1:
		_assert(is_equal_approx(GameState.team[0].morale, 42.5), "morale сотрудника 42.5")
		_assert(GameState.team[0].low_morale_streak == 3, "low_morale_streak 3")
	_assert(GameState.released_games.size() == 1, "1 релиз восстановлен")
	if GameState.released_games.size() >= 1:
		var loaded_rg: ReleasedGame = GameState.released_games[0]
		_assert(loaded_rg.title == "Test Title", "title релиза восстановлен")
		_assert(loaded_rg.rating == 74, "rating релиза 74")
		_assert(loaded_rg.sales_units == 12500, "sales_units 12500")
		_assert(loaded_rg.franchise_id == "franchise_1", "franchise_id восстановлен")
	_assert(GameState.pending_events.size() == 1, "1 pending event восстановлен")
	_assert(GameState.event_log.size() >= 1, "event_log не пустой")
	_assert(int(GameState.events_rng.seed) == 0xC0FFEE, "RNG seed 0xC0FFEE")
	_assert(GameState.critics.size() == 4, "4 критика восстановлены")
	_assert(GameState.franchises.has("franchise_1"), "franchise восстановлена")
	_assert(GameState.money_history.size() == 3, "money_history восстановлен")

	# Tutorial-флаги.
	_assert(GameState.tutorial_genres_open, "tutorial_genres_open true")
	_assert(GameState.tutorial_hiring_open, "tutorial_hiring_open true")
	_assert(not GameState.tutorial_themes_open, "tutorial_themes_open false")
	_assert(GameState.game_reports_shown_count == 2, "game_reports_shown_count 2")

	# Эндгейм.
	_assert(GameState.endgame_active, "endgame_active true")
	_assert(GameState.endgame_pressure == 2, "endgame_pressure 2")
	_assert(GameState.greed_score == 7, "greed_score 7")
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.LAYER_0_BLEEDING,
		"finale_layer LAYER_0_BLEEDING")
	_assert(GameState.finale_level == 1, "finale_level 1")

	# Time: current_week восстановлен, weeks_per_second сброшен в 0 (см. SaveManager).
	_assert(TimeManager.current_week == 137, "current_week 137")
	_assert(TimeManager.weeks_per_second == 0.0, "weeks_per_second сброшен в 0 (пауза при загрузке)")

	# --- 6. clear_save ---
	var cleared: bool = SaveManager.clear_save()
	_assert(cleared, "clear_save должен вернуть true")
	_assert(not SaveManager.has_save(), "после clear_save файла нет")

	# --- 7. Версионирование: подсунем save с чужой версией ---
	_test_version_mismatch()

	# --- Финал ---
	if _failures.is_empty():
		print("[test_p8s1_save_load] OK — save/load roundtrip восстановил всё")
		get_tree().quit(0)
	else:
		printerr("[test_p8s1_save_load] FAIL — %d ошибок:" % _failures.size())
		for msg in _failures:
			printerr("  - %s" % msg)
		get_tree().quit(1)


# --- helpers ---


func _complete_prologue_for_tests() -> void:
	var safe: Dictionary = {"morning": "observe", "idea": "silent", "witness": "deliver", "departure": "clean"}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))


# Снимок только тех полей, которые тривиально сравниваются (примитивы).
# Композиты (team/released_games/current_project/etc.) проверяем отдельными asserts.
func _snapshot_state() -> Dictionary:
	return {
		"money": GameState.money,
		"tech_level": GameState.tech_level,
		"reputation": GameState.reputation,
		"hype": GameState.hype,
		"fanbase": GameState.fanbase,
		"_franchise_counter": GameState._franchise_counter,
		"endgame_active": GameState.endgame_active,
		"endgame_pressure": GameState.endgame_pressure,
		"endgame_offered": GameState.endgame_offered,
		"prestige_points": GameState.prestige_points,
		"greed_score": GameState.greed_score,
		# Snapshot the canonical enum field.
		"finale_layer": GameState.finale_layer,
		"finale_level": GameState.finale_level,
		"finale_branch": GameState.finale_branch,
		"finale_offered": GameState.finale_offered,
		"prologue_state": GameState.prologue_state,
		"prologue_scene_index": GameState.prologue_scene_index,
		"tutorial_genres_open": GameState.tutorial_genres_open,
		"tutorial_themes_open": GameState.tutorial_themes_open,
		"tutorial_hiring_open": GameState.tutorial_hiring_open,
		"tutorial_upgrades_open": GameState.tutorial_upgrades_open,
		"tutorial_custom_focus_open": GameState.tutorial_custom_focus_open,
		"game_reports_shown_count": GameState.game_reports_shown_count,
		"current_week": TimeManager.current_week,
	}


func _compare_snapshots(expected: Dictionary, actual: Dictionary) -> void:
	for key in expected.keys():
		var e: Variant = expected[key]
		var a: Variant = actual.get(key)
		var equal: bool = false
		if typeof(e) == TYPE_FLOAT:
			equal = is_equal_approx(float(e), float(a))
		else:
			equal = (e == a)
		_assert(equal, "поле '%s' восстановлено: ожидалось %s, факт %s" % [key, str(e), str(a)])


func _test_version_mismatch() -> void:
	# Пишем save с заведомо чужой версией — load должен отказаться.
	var bad_path: String = "user://save.json"
	var f := FileAccess.open(bad_path, FileAccess.WRITE)
	if f == null:
		_assert(false, "не удалось открыть user://save.json для записи тест-байт")
		return
	f.store_string(JSON.stringify({"version": 999, "time": {}, "game_state": {}}))
	f.close()
	_assert(not SaveManager.has_valid_save(), "save с чужой версией не должен быть valid")
	var ok: bool = SaveManager.load_from_file()
	_assert(not ok, "load_from_file должен вернуть false для чужой версии")
	# Чистим за собой.
	SaveManager.clear_save()


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
