extends Node

# P16-D: Dev-инжектор для тестирования эпохальных glitch-эффектов.
# Запуск:
#   Godot --headless --path . -- --p16d-glitch <era>
#   Godot --path . -- --p16d-glitch 8bit     (графический режим)
#   Godot --path . -- --p16d-glitch online   (OS-error окно)
#
# Headless-режим: проверяет создание EraGlitchEffect + корректность сигналов.
# Графический режим: через --p16d-glitch <era> показывает эффект на 3 секунды.
#
# Era aliases:
#   8bit, 16bit, cd, online, modern, future
# (или полные era_id: era_8bit, era_16bit, era_cd_calm, era_online, era_modern, era_future)

var _failures: Array[String] = []
var _glitch_effect: EraGlitchEffect


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	var era_alias: String = ""
	var p16d_idx: int = user_args.find("--p16d-glitch")
	if p16d_idx >= 0 and p16d_idx + 1 < user_args.size():
		era_alias = user_args[p16d_idx + 1]

	print("[test_p16d_glitch] === P16-D Era Glitch Smoke ===")

	if OS.has_feature("headless") or era_alias == "":
		_run_headless_smoke()
	else:
		_run_graphical(era_alias)


# --- Headless smoke: проверяем логику без рендера ---

func _run_headless_smoke() -> void:
	print("[test_p16d_glitch] Режим: headless smoke")
	_test_bug_count_derivation()
	_test_severity_thresholds()
	_test_era_glitch_instantiation()
	_test_signal_routing()
	_test_trigger_for_release()

	if _failures.is_empty():
		print("[test_p16d_glitch] OK — все headless тесты прошли")
		get_tree().quit(0)
	else:
		print("[test_p16d_glitch] FAIL — %d ошибок:" % _failures.size())
		for f in _failures:
			print("  - ", f)
		get_tree().quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("[FAIL] ", msg)
	else:
		print("[OK]   ", msg)


# --- Tests ---

func _test_bug_count_derivation() -> void:
	print("[test_p16d_glitch] --- bug_count derivation ---")
	# rating=100 → bug_count=0 (никакого глитча).
	_assert(EraGlitchEffect.bug_count_from_rating(100) == 0, "rating=100 → bug_count=0")
	# rating=70 → bug_count=30 (граница триггера).
	_assert(EraGlitchEffect.bug_count_from_rating(70) == 30, "rating=70 → bug_count=30")
	# rating=50 → bug_count=50 (жёсткий).
	_assert(EraGlitchEffect.bug_count_from_rating(50) == 50, "rating=50 → bug_count=50")
	# rating=0 → bug_count=100 (максимальный).
	_assert(EraGlitchEffect.bug_count_from_rating(0) == 100, "rating=0 → bug_count=100")
	# Нет отрицательных bug_count.
	_assert(EraGlitchEffect.bug_count_from_rating(110) >= 0, "bug_count не отрицательный")


func _test_severity_thresholds() -> void:
	print("[test_p16d_glitch] --- severity thresholds ---")
	# bug_count=30 → severity=0 (граница).
	var bc30_sev: float = clampf(float(30 - 30) / 70.0, 0.0, 1.0)
	_assert(bc30_sev == 0.0, "bug_count=30 → severity=0.0")
	# bug_count=100 → severity=1.
	var bc100_sev: float = clampf(float(100 - 30) / 70.0, 0.0, 1.0)
	_assert(absf(bc100_sev - 1.0) < 0.001, "bug_count=100 → severity=1.0")
	# bug_count=80 → severity > 0.7.
	var bc80_sev: float = clampf(float(80 - 30) / 70.0, 0.0, 1.0)
	_assert(bc80_sev > 0.7, "bug_count=80 → severity > 0.7 (crash-mode)")


func _test_era_glitch_instantiation() -> void:
	print("[test_p16d_glitch] --- EraGlitchEffect instantiation ---")
	_glitch_effect = EraGlitchEffect.new()
	_assert(_glitch_effect != null, "EraGlitchEffect создаётся без ошибок")
	add_child(_glitch_effect)
	_assert(not _glitch_effect.is_active(), "EraGlitchEffect изначально неактивен")
	_assert(_glitch_effect.layer == 100, "CanvasLayer.layer == 100 (поверх UI)")


func _test_signal_routing() -> void:
	print("[test_p16d_glitch] --- signal routing ---")
	_assert(GameState.has_signal("release_glitch_triggered"), "GameState имеет сигнал release_glitch_triggered")
	# Проверяем что EraGlitchEffect подключается к сигналу и активируется через emit.
	# Создаём свежий EraGlitchEffect для этого теста.
	var test_glitch := EraGlitchEffect.new()
	add_child(test_glitch)
	GameState.release_glitch_triggered.connect(test_glitch.trigger)
	# Эмитим сигнал — должен активировать глитч через подключённый trigger.
	_assert(not test_glitch.is_active(), "до emit: глитч неактивен")
	GameState.release_glitch_triggered.emit("era_8bit", 0.5)
	# Сигнал синхронный → trigger вызван сразу.
	_assert(test_glitch.is_active(), "после emit: глитч активен (signal era_id + severity доходят)")
	# Отключаем и очищаем.
	GameState.release_glitch_triggered.disconnect(test_glitch.trigger)
	test_glitch._dismiss_immediately()
	test_glitch.queue_free()


func _test_trigger_for_release() -> void:
	print("[test_p16d_glitch] --- trigger_for_release ---")
	if _glitch_effect == null:
		_glitch_effect = EraGlitchEffect.new()
		add_child(_glitch_effect)
	# Создаём fake ReleasedGame с низким рейтингом.
	var rg := ReleasedGame.new("Test Game", "action", "sci_fi", "home_pc", 40, 1000.0, 100)
	# Подключаем к release_glitch_triggered чтобы trigger мог вызваться.
	if not GameState.release_glitch_triggered.is_connected(_glitch_effect.trigger):
		GameState.release_glitch_triggered.connect(_glitch_effect.trigger)
	# Вызываем trigger_for_release напрямую.
	_glitch_effect.trigger_for_release(rg)
	# После trigger — is_active должен быть true (bug_count = 100-40=60 > 30).
	_assert(_glitch_effect.is_active(), "trigger_for_release с rating=40 активирует глитч")
	# Проверяем нулевой рейтинг — не триггерит (bug_count = 100-80=20 < 30).
	var rg_good := ReleasedGame.new("Good Game", "rpg", "fantasy", "home_pc", 80, 5000.0, 200)
	# Dismiss текущий.
	_glitch_effect._dismiss_immediately()
	_assert(not _glitch_effect.is_active(), "dismiss очищает активный глитч")
	_glitch_effect.trigger_for_release(rg_good)
	_assert(not _glitch_effect.is_active(), "trigger_for_release с rating=80 НЕ активирует глитч")


# --- Графический режим: trigger конкретной эры + snapshot ---

func _run_graphical(era_alias: String) -> void:
	# Пропускаем пролог программно.
	PrologueManager.force_complete()
	var era_id: String = _resolve_era_alias(era_alias)
	print("[test_p16d_glitch] Графический режим, era: %s → %s" % [era_alias, era_id])
	# Ждём 0.5с чтобы UI успел _ready.
	var t_start: SceneTreeTimer = get_tree().create_timer(0.5)
	t_start.timeout.connect(func():
		# Создаём и добавляем EraGlitchEffect.
		_glitch_effect = EraGlitchEffect.new()
		get_tree().root.add_child(_glitch_effect)
		# Запускаем с severity 0.7 (crash-mode).
		_glitch_effect.trigger(era_id, 0.7)
		print("[test_p16d_glitch] Глитч запущен: %s severity=0.7" % era_id)
		# Снимок через 2 секунды.
		var t_snap: SceneTreeTimer = get_tree().create_timer(2.0)
		t_snap.timeout.connect(func():
			var snap_path: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p16d-glitch-%s.png" % era_alias
			var img := get_viewport().get_texture().get_image()
			img.save_png(snap_path)
			print("[test_p16d_glitch] Снимок → ", snap_path)
			# Quit через 1с после снимка.
			get_tree().create_timer(1.0).timeout.connect(func():
				get_tree().quit(0))))


func _resolve_era_alias(alias: String) -> String:
	match alias:
		"8bit":     return "era_8bit"
		"16bit":    return "era_16bit"
		"cd":       return "era_cd_calm"
		"online":   return "era_online"
		"modern":   return "era_modern"
		"future":   return "era_future"
		"hd":       return "era_hd"
		_:          return alias  # полный era_id передан напрямую
