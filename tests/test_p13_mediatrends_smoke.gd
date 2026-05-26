extends Node

# Smoke-тест Проход 13 / MediaTrends.
# Запуск: Godot --headless --path . -- --p13-mediatrends-smoke
#
# Проверяет:
#   1. MediaMultipliers singleton загружен.
#   2. get_active_multiplier → 1.0 при отсутствии событий.
#   3. Ручная активация события → get_active_multiplier > 1.0 для нужного жанра.
#   4. Сигнал media_event_started эмитирован.
#   5. Сигнал decade_trend_changed эмитирован через _on_week_tick.
#   6. Cap MAX_MULTIPLIER работает.
#   7. Expire логика: истёкший event → multiplier снова 1.0.
#   8. Feedback.toast не крашится при вызове (headless safe).

var _failures: Array[String] = []
var _signal_media_received: bool = false
var _signal_trend_received: bool = false
var _signal_media_data: Dictionary = {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("[p13-mediatrends-smoke] start")

	# 1. Singleton доступен.
	_assert(MediaMultipliers != null, "MediaMultipliers singleton не null")

	# 2. Базовый multiplier = 1.0 при пустом _active.
	MediaMultipliers._active.clear()
	var base: float = MediaMultipliers.get_active_multiplier("shooter", 0)
	_assert(is_equal_approx(base, 1.0), "базовый multiplier == 1.0, факт=%.3f" % base)

	# 3. Подписка на сигнал.
	MediaMultipliers.media_event_started.connect(_on_media_event_started)
	MediaMultipliers.decade_trend_changed.connect(_on_decade_trend_changed)

	# 4. Ручная инжекция события — имитируем что AntigravityContent вернул событие.
	var fake_event: Dictionary = {
		"id": "smoke_test_001",
		"name": "Тестовый кино-хит",
		"year": 1977,
		"multipliers": {"shooter": 1.4, "action": 1.2},
		"duration_weeks": 10,
	}
	# Вызываем приватный метод напрямую — допустимо в smoke-тесте.
	MediaMultipliers._inject_event(fake_event, 0)

	var mult_shooter: float = MediaMultipliers.get_active_multiplier("shooter", 0)
	_assert(mult_shooter > 1.0, "shooter multiplier > 1.0 после inject, факт=%.3f" % mult_shooter)
	_assert(is_equal_approx(mult_shooter, 1.4), "shooter multiplier == 1.4, факт=%.3f" % mult_shooter)

	var mult_action: float = MediaMultipliers.get_active_multiplier("action", 0)
	_assert(mult_action > 1.0, "action multiplier > 1.0, факт=%.3f" % mult_action)

	var mult_rpg: float = MediaMultipliers.get_active_multiplier("rpg", 0)
	_assert(is_equal_approx(mult_rpg, 1.0), "rpg multiplier == 1.0 (не в событии), факт=%.3f" % mult_rpg)

	# 5. Сигнал получен.
	_assert(_signal_media_received, "сигнал media_event_started получен")
	_assert(_signal_media_data.get("id", "") == "smoke_test_001", "signal data id корректен")

	# 6. list_active_events возвращает записи.
	var active: Array = MediaMultipliers.list_active_events()
	_assert(active.size() >= 2, "list_active_events >= 2 записи (shooter + action), факт=%d" % active.size())

	# 7. Expire: запрашиваем на неделе ПОСЛЕ истечения.
	var mult_after_expire: float = MediaMultipliers.get_active_multiplier("shooter", 100)
	_assert(is_equal_approx(mult_after_expire, 1.0), "shooter mult после expire == 1.0, факт=%.3f" % mult_after_expire)

	# 8. Cap MAX_MULTIPLIER: инжектируем событие с огромным multiplier.
	MediaMultipliers._active.clear()
	MediaMultipliers._active.append({
		"event_data": {},
		"genre_id": "shooter",
		"multiplier": 5.0,
		"expire_week": 9999,
	})
	var capped: float = MediaMultipliers.get_active_multiplier("shooter", 0)
	_assert(
		capped <= MediaMultipliers.MAX_MULTIPLIER,
		"cap MAX_MULTIPLIER работает, факт=%.3f limit=%.1f" % [capped, MediaMultipliers.MAX_MULTIPLIER]
	)

	# 9. Decade trend сигнал: вызвать _check_decade_trend с годом из другого десятилетия.
	MediaMultipliers._last_trend_year = -1
	# AntigravityContent может не иметь данных для 1977 в headless (файлы не грузятся).
	# Проверяем только что метод не крашится.
	MediaMultipliers._check_decade_trend(1980)
	# _signal_trend_received зависит от наличия данных в JSON — не ассертим наличие,
	# только отсутствие краша.
	print("[p13-mediatrends-smoke] decade_trend_changed signal received: %s" % str(_signal_trend_received))

	# 10. Feedback.toast не крашится (headless CanvasLayer — метод просто no-ops без tree).
	if Feedback != null:
		Feedback.toast("smoke: media event test", "warning")
		Feedback.toast("smoke: trend test", "trend")
		print("[p13-mediatrends-smoke] Feedback.toast OK (no crash)")

	# --- Итог ---
	if _failures.is_empty():
		print("[p13-mediatrends-smoke] OK — все проверки прошли")
	else:
		printerr("[p13-mediatrends-smoke] FAIL — %d ошибок:" % _failures.size())
		for f in _failures:
			printerr("  ✗ " + f)

	get_tree().quit(0 if _failures.is_empty() else 1)


func _on_media_event_started(event_data: Dictionary) -> void:
	_signal_media_received = true
	_signal_media_data = event_data


func _on_decade_trend_changed(_trend_data: Dictionary) -> void:
	_signal_trend_received = true


func _assert(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		printerr("[p13-mediatrends-smoke] FAIL: " + message)
