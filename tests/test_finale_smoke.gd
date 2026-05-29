extends Node

# Preload — даёт доступ к enum'ам даже если class_name registry не подхватил
# (например при параллельных компиляционных ошибках в других модулях).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Проход 21 / A1 — Smoke-тест ядра финала.
# Запуск: Godot --headless -- --p21-test
# Зарегистрирован в main.gd рядом с другими --pN-теста ми.
#
# Что покрывает:
#   1. Триггер: meta_finale_started event при выполнении условий (rep+cult / год / цели).
#   2. apply_choice → переключение в LAYER_0_BLEEDING.
#   3. progress_to_layer для каждого слоя.
#   4. choose_ending для каждого профиля (BREAKER, BURNED, ARCHITECT, GREEDY, SLEEPY, TRANQUILITY).
#   5. Миграция legacy save: {finale_state: "completed"} → ENDING_DONE.
#   6. is_finale_active / is_in_layer_3 — гарды для WM_CLOSE.

var _passed: int = 0
var _failed: int = 0
var _fail_log: Array[String] = []


func _ready() -> void:
	# Дать autoload'ам подняться.
	await get_tree().process_frame
	await get_tree().process_frame

	print("[P21/A1 smoke] start")
	_test_state_enum_layout()
	_test_trigger_year()
	_test_trigger_cult_rep()
	_test_apply_choice_enters_layer_0()
	_test_progress_layer_chain()
	_test_choose_ending_breaker()
	_test_choose_ending_burned()
	_test_choose_ending_architect()
	_test_choose_ending_greedy()
	_test_choose_ending_sleepy_default()
	_test_choose_ending_tranquility()
	_test_choose_ending_priority_tranquility_over_breaker()
	_test_save_migration_completed()
	_test_save_migration_in_progress()
	_test_is_finale_active_and_layer_3()
	_test_play_ending_emits_signal()
	_test_reset_finale()
	# P21 / B1 — E5: complete_ending wrapper
	_test_complete_ending_wrapper()
	# P21 / B1 — E1: setter sync legacy string
	_test_finale_layer_setter_syncs_legacy()
	# P21 / B1 — E3: reality signal
	_test_reality_signal_emitted()

	print("[P21/A1 smoke] ── PASSED %d / FAILED %d" % [_passed, _failed])
	if _failed > 0:
		for line in _fail_log:
			print("  ✗ ", line)
		get_tree().quit(1)
	else:
		print("[P21/A1 smoke] OK")
		get_tree().quit(0)


# ──────── helpers ────────

func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_fail_log.append(label)
		push_error("[P21/A1 smoke] FAIL: %s" % label)


func _reset_game_state_for_test() -> void:
	# Полный сброс полей финала + минимальный контекст под тесты выбора.
	GameState.endgame_active = false
	GameState.endgame_offered = false
	GameState.endgame_goals.clear()
	GameState.finale_state = "not_started"
	GameState.finale_level = 0
	GameState.finale_branch = ""
	GameState.finale_offered = false
	GameState.finale_layer = FinaleStateConst.FinaleState.NORMAL
	GameState.finale_ending = -1
	GameState.finale_idle_seconds = 0.0
	GameState.broke_ui_count = 0
	GameState.narrator_reactions_count = 0
	GameState.ui_manipulations_count = 0
	GameState.team_high_burnout_count = 0
	GameState.cult_followers = 0
	GameState.money = 75000.0
	GameState.reputation = 50.0
	GameState.released_games.clear()
	GameState.franchises.clear()
	GameState.event_log.clear()
	GameState.pending_events.clear()
	GameState.last_crisis_week = -999


# ──────── tests ────────

# Sanity: enum значения как обещано в кикофе.
func _test_state_enum_layout() -> void:
	_assert(FinaleStateConst.FinaleState.NORMAL == 0, "FinaleState.NORMAL == 0")
	_assert(FinaleStateConst.FinaleState.LAYER_0_BLEEDING == 1, "LAYER_0_BLEEDING == 1")
	_assert(FinaleStateConst.FinaleState.LAYER_1_VOICE == 2, "LAYER_1_VOICE == 2")
	_assert(FinaleStateConst.FinaleState.LAYER_2_BROKEN == 3, "LAYER_2_BROKEN == 3")
	_assert(FinaleStateConst.FinaleState.LAYER_3_META == 4, "LAYER_3_META == 4")
	_assert(FinaleStateConst.FinaleState.ENDING_PLAYING == 5, "ENDING_PLAYING == 5")
	_assert(FinaleStateConst.FinaleState.ENDING_DONE == 6, "ENDING_DONE == 6")
	_assert(FinaleStateConst.ENDING_NAMES.size() == 6, "ENDING_NAMES has 6 entries")


# Триггер по году (legacy путь, без era_9_distributed).
func _test_trigger_year() -> void:
	_reset_game_state_for_test()
	GameState.endgame_active = true
	# Прыгаем в 2010 (порог FINALE_TRIGGER_YEAR).
	TimeManager.current_week = (2010 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	FinaleManager.maybe_trigger_finale()
	_assert(GameState.finale_offered, "trigger by year >= 2010 → finale_offered")
	var has_event: bool = false
	for ev in GameState.pending_events:
		if String(ev.get("type", "")) == "meta_finale_started":
			has_event = true
	_assert(has_event, "meta_finale_started event spawned")


# P21 решение 1: триггер через rep + cult_followers (без era_9_distributed).
func _test_trigger_cult_rep() -> void:
	_reset_game_state_for_test()
	GameState.endgame_active = true
	TimeManager.current_week = (2000 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	GameState.reputation = 96.0
	GameState.cult_followers = 100
	FinaleManager.maybe_trigger_finale()
	_assert(GameState.finale_offered, "trigger by rep>=95 + cult_followers>0")


# apply_choice выставляет slow-mode legacy «in_progress» + новый LAYER_0_BLEEDING.
func _test_apply_choice_enters_layer_0() -> void:
	_reset_game_state_for_test()
	GameState.endgame_active = true
	FinaleManager.apply_choice({}, "enter")
	_assert(GameState.finale_state == "in_progress", "legacy finale_state == in_progress")
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.LAYER_0_BLEEDING,
		"new finale_layer == LAYER_0_BLEEDING")
	_assert(FinaleManager.is_finale_active(), "is_finale_active() == true")
	_assert(not FinaleManager.is_in_layer_3(), "is_in_layer_3() == false in L0")


# Цепочка прогрессии слоёв через progress_to_layer.
func _test_progress_layer_chain() -> void:
	_reset_game_state_for_test()
	GameState.endgame_active = true
	FinaleManager.apply_choice({}, "enter")

	var ok_l1: bool = FinaleManager.progress_to_layer(FinaleStateConst.FinaleState.LAYER_1_VOICE)
	_assert(ok_l1, "progress L0 → L1 ok")
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.LAYER_1_VOICE, "now in L1")

	var ok_l2: bool = FinaleManager.progress_to_layer(FinaleStateConst.FinaleState.LAYER_2_BROKEN)
	_assert(ok_l2, "progress L1 → L2 ok")
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.LAYER_2_BROKEN, "now in L2")

	var ok_l3: bool = FinaleManager.progress_to_layer(FinaleStateConst.FinaleState.LAYER_3_META)
	_assert(ok_l3, "progress L2 → L3 ok")
	_assert(FinaleManager.is_in_layer_3(), "is_in_layer_3() == true in L3")

	# Назад не пускаем.
	var ok_back: bool = FinaleManager.progress_to_layer(FinaleStateConst.FinaleState.LAYER_1_VOICE)
	_assert(not ok_back, "progress backwards rejected")


func _test_choose_ending_breaker() -> void:
	_reset_game_state_for_test()
	GameState.broke_ui_count = 10
	_assert(FinaleManager.choose_ending() == FinaleStateConst.Ending.BREAKER,
		"BREAKER when broke_ui_count >= 5")


func _test_choose_ending_burned() -> void:
	_reset_game_state_for_test()
	GameState.team_high_burnout_count = 4
	_assert(FinaleManager.choose_ending() == FinaleStateConst.Ending.BURNED,
		"BURNED when burnout count >= 3")


func _test_choose_ending_architect() -> void:
	_reset_game_state_for_test()
	# Делаем 1 франшизу с 5 играми, у каждой rating=85 → среднее >= 80.
	for i in range(5):
		var rg := ReleasedGame.new("Arch %d" % i, "rpg", "fantasy", "home_pc", 85, 100000.0, 1)
		GameState.released_games.append(rg)
	GameState.franchises["arch_f"] = {
		"title": "Arch Saga",
		"release_count": 5,
		"release_indices": [0, 1, 2, 3, 4],
	}
	_assert(FinaleManager.choose_ending() == FinaleStateConst.Ending.ARCHITECT,
		"ARCHITECT when 5+ franchise games avg>=80")


func _test_choose_ending_greedy() -> void:
	_reset_game_state_for_test()
	GameState.money = -1000.0
	_assert(FinaleManager.choose_ending() == FinaleStateConst.Ending.GREEDY,
		"GREEDY when money < 0")


func _test_choose_ending_sleepy_default() -> void:
	_reset_game_state_for_test()
	_assert(FinaleManager.choose_ending() == FinaleStateConst.Ending.SLEEPY,
		"SLEEPY default when no other condition")


func _test_choose_ending_tranquility() -> void:
	_reset_game_state_for_test()
	GameState.finale_idle_seconds = 30.0 * 60.0 + 1.0  # порог 30 мин
	_assert(FinaleManager.choose_ending() == FinaleStateConst.Ending.TRANQUILITY,
		"TRANQUILITY when idle >= 30min")


# Приоритет TRANQUILITY выше BREAKER (по спецификации).
func _test_choose_ending_priority_tranquility_over_breaker() -> void:
	_reset_game_state_for_test()
	GameState.broke_ui_count = 99
	GameState.finale_idle_seconds = 30.0 * 60.0 + 1.0
	_assert(FinaleManager.choose_ending() == FinaleStateConst.Ending.TRANQUILITY,
		"priority: TRANQUILITY beats BREAKER")


# Миграция: legacy save {finale_state: "completed"} → ENDING_DONE.
func _test_save_migration_completed() -> void:
	_reset_game_state_for_test()
	# Симулируем legacy payload без finale_layer ключа.
	var legacy: Dictionary = {
		"studio_name": "Old Studio",
		"money": 10000.0,
		"finale_state": "completed",
		"finale_level": 3,
		"finale_branch": "default",
		"finale_offered": true,
	}
	SaveManager._apply_game_state(legacy)
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.ENDING_DONE,
		"legacy 'completed' → ENDING_DONE")


# Миграция: legacy save {finale_state: "in_progress"} → NORMAL
# (по решению PO #2 — не зависаем в полу-финале новой модели).
func _test_save_migration_in_progress() -> void:
	_reset_game_state_for_test()
	var legacy: Dictionary = {
		"studio_name": "Mid Studio",
		"money": 10000.0,
		"finale_state": "in_progress",
		"finale_level": 1,
		"finale_branch": "default",
		"finale_offered": true,
	}
	SaveManager._apply_game_state(legacy)
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.NORMAL,
		"legacy 'in_progress' → NORMAL (не зависаем)")


# WM_CLOSE guard зависит от is_finale_active + is_in_layer_3 — sanity их.
func _test_is_finale_active_and_layer_3() -> void:
	_reset_game_state_for_test()
	_assert(not FinaleManager.is_finale_active(), "NORMAL → not active")
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
	_assert(FinaleManager.is_finale_active(), "L0 → active")
	_assert(not FinaleManager.is_in_layer_3(), "L0 → not layer3")
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_3_META
	_assert(FinaleManager.is_finale_active(), "L3 → active")
	_assert(FinaleManager.is_in_layer_3(), "L3 → is_in_layer_3")
	GameState.finale_layer = FinaleStateConst.FinaleState.ENDING_DONE
	_assert(not FinaleManager.is_finale_active(), "ENDING_DONE → not active anymore")


# play_ending переключает в ENDING_PLAYING и эмитит сигнал.
func _test_play_ending_emits_signal() -> void:
	_reset_game_state_for_test()
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_3_META
	var received: Array = []
	var captor: Callable = func(e: int) -> void:
		received.append(e)
	GameState.finale_ending_chosen.connect(captor)
	FinaleManager.play_ending(FinaleStateConst.Ending.SLEEPY)
	GameState.finale_ending_chosen.disconnect(captor)
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.ENDING_PLAYING,
		"after play_ending → ENDING_PLAYING")
	_assert(GameState.finale_ending == FinaleStateConst.Ending.SLEEPY,
		"finale_ending recorded")
	_assert(received.size() == 1 and received[0] == FinaleStateConst.Ending.SLEEPY,
		"ending_chosen signal emitted")


func _test_reset_finale() -> void:
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_3_META
	GameState.finale_ending = 2
	GameState.broke_ui_count = 9
	GameState.narrator_reactions_count = 9
	FinaleManager.reset_finale()
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.NORMAL, "reset → NORMAL")
	_assert(GameState.finale_ending == -1, "reset → ending = -1")
	_assert(GameState.broke_ui_count == 0, "reset → broke_ui_count = 0")
	_assert(GameState.narrator_reactions_count == 0, "reset → narrator_reactions_count = 0")


# P21 / B1 — E5: complete_ending wrapper.
func _test_complete_ending_wrapper() -> void:
	_reset_game_state_for_test()
	FinaleManager.complete_ending(FinaleStateConst.Ending.BREAKER)
	_assert(GameState.finale_layer == FinaleStateConst.FinaleState.ENDING_DONE,
		"E5: complete_ending → ENDING_DONE")
	_assert(GameState.finale_ending == FinaleStateConst.Ending.BREAKER,
		"E5: complete_ending → finale_ending == BREAKER")
	# Legacy sync: ENDING_DONE → "completed"
	_assert(GameState.finale_state == "completed",
		"E5: complete_ending → legacy finale_state == completed")


# P21 / B1 — E1: setter finale_layer синхронизирует legacy String.
func _test_finale_layer_setter_syncs_legacy() -> void:
	_reset_game_state_for_test()
	GameState.finale_layer = FinaleStateConst.FinaleState.NORMAL
	_assert(GameState.finale_state == "not_started",
		"E1: NORMAL → not_started")
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
	_assert(GameState.finale_state == "in_progress",
		"E1: LAYER_0 → in_progress")
	GameState.finale_layer = FinaleStateConst.FinaleState.ENDING_DONE
	_assert(GameState.finale_state == "completed",
		"E1: ENDING_DONE → completed")


# P21 / B1 — E3: установка finale_reality_value эмитит сигнал.
func _test_reality_signal_emitted() -> void:
	_reset_game_state_for_test()
	var received: Array = []
	var captor: Callable = func(v: float) -> void:
		received.append(v)
	if not GameState.has_signal("finale_reality_changed"):
		_assert(false, "E3: finale_reality_changed signal must exist")
		return
	GameState.finale_reality_changed.connect(captor)
	GameState.finale_reality_value = 50.0
	GameState.finale_reality_changed.disconnect(captor)
	_assert(received.size() == 1, "E3: signal emitted once")
	_assert(received[0] == 50.0, "E3: signal value == 50.0")
