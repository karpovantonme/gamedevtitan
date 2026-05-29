extends Node

# Проход 20.2 / S2 — Smoke-тест: авто-смена темы при смене эпохи.
# Запуск: Godot --headless --path . -- --p20s2-test
#
# Проверяет:
#   1. TimeManager.year_changed эмитится при переходе года (52 недели).
#   2. EraThemeManager.set_theme_for_era() меняет _current_era_id.
#   3. signal theme_changed(era_id) эмитится с правильным era_id.
#   4. has_signal("year_changed") возвращает true (гард в era_theme_manager подключится).

var _failures: Array[String] = []
var _year_changed_received: bool = false
var _year_changed_value: int = -1
var _theme_changed_received: bool = false
var _theme_changed_era: String = ""


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("[p20s2-test] START")

	_test_year_changed_signal()
	_test_has_signal_guard()
	_test_set_theme_for_era()
	_test_theme_changed_signal()

	if _failures.is_empty():
		print("[p20s2-test] OK — 4 теста прошли")
		get_tree().quit(0)
	else:
		for f in _failures:
			print("[p20s2-test] FAIL: ", f)
		get_tree().quit(1)


# --- Тест 1: year_changed эмитится при переходе года ---
func _test_year_changed_signal() -> void:
	var tm := TimeManager
	tm.reset()
	tm.year_changed.connect(_on_year_changed_test1)

	# 52 недели = 1 год, при 53-й должен быть emit
	tm.advance(TimeManager.WEEKS_PER_YEAR)
	_assert(_year_changed_received, "T1: year_changed не получен после 52 недель")
	_assert(
		_year_changed_value == TimeManager.START_YEAR + 1,
		"T1: year_changed вернул неверный год (ожидался %d, получен %d)" % [
			TimeManager.START_YEAR + 1, _year_changed_value
		]
	)

	tm.year_changed.disconnect(_on_year_changed_test1)
	tm.reset()


func _on_year_changed_test1(year: int) -> void:
	_year_changed_received = true
	_year_changed_value = year


# --- Тест 2: has_signal("year_changed") теперь true → гард не блокирует подписку ---
func _test_has_signal_guard() -> void:
	_assert(
		TimeManager.has_signal("year_changed"),
		"T2: TimeManager.has_signal('year_changed') = false — гард в EraThemeManager заблокирует подписку"
	)


# --- Тест 3: set_theme_for_era меняет current_era_id ---
func _test_set_theme_for_era() -> void:
	var etm := EraThemeManager

	# Принудительно сбрасываем состояние — ставим dawn
	etm._current_era_id = "era_dawn"
	etm._apply_queued = false
	etm._pending_era_id = ""

	# Вызываем смену на 8bit
	etm.set_theme_for_era("era_8bit")
	_assert(etm._apply_queued, "T3: _apply_queued не стал true после set_theme_for_era")
	_assert(etm._pending_era_id == "era_8bit", "T3: _pending_era_id не 'era_8bit'")

	# Симулируем _process: вызываем _do_apply_theme напрямую
	# (в headless нет кадров, _process не гонится)
	etm._apply_queued = false
	etm._do_apply_theme("era_8bit")
	_assert(etm._current_era_id == "era_8bit", "T3: current_era_id не сменился на 'era_8bit' после _do_apply_theme")

	# Восстанавливаем dawn
	etm._do_apply_theme("era_dawn")


# --- Тест 4: theme_changed signal эмитится при смене темы ---
func _test_theme_changed_signal() -> void:
	var etm := EraThemeManager
	etm._do_apply_theme("era_dawn")  # сброс

	etm.theme_changed.connect(_on_theme_changed_test4)
	etm._do_apply_theme("era_16bit")

	_assert(_theme_changed_received, "T4: signal theme_changed не получен")
	_assert(_theme_changed_era == "era_16bit", "T4: theme_changed вернул era_id='%s', ожидался 'era_16bit'" % _theme_changed_era)

	etm.theme_changed.disconnect(_on_theme_changed_test4)
	etm._do_apply_theme("era_dawn")


func _on_theme_changed_test4(era_id: String) -> void:
	_theme_changed_received = true
	_theme_changed_era = era_id


# --- Утилита ---
func _assert(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
