extends Node

# Entry point. Маршрутизирует запуск по аргументам командной строки.
#   (без аргументов)            — UI-режим.
#   -- --test                   — smoke-тест полного цикла (tests/test_loop.gd).
#   -- --sim                    — реалистичный прогон одной партии (sim/headless_run.gd).
#   -- --sweep                  — прогон балансной матрицы по seed'ам (sim/balance_sweep.gd).
#   -- --p8-smoke               — UI-режим + инжекции эндгейма/финала (test_p8_ui_smoke.gd).
#   -- --p7s4a-hover-smoke      — hover-сигналы на аватарах, плакате, полке (test_p7s4a_hover_smoke.gd).
#   -- --p8s1-save-load         — save/load roundtrip (tests/test_p8s1_save_load.gd).
#   -- --snapshot [delay] [path]
#                               — Проход 2 / Этап 0. Через `delay` секунд после старта
#                                  сохраняет PNG-снимок в `path`. См. scripts/core/snapshot.gd.
#                                  Хоткей F12 — снимок в любой момент.
#   -- --snapshot-quit          — после --snapshot выходит из игры (CI-style захват).
#   -- --skip-prologue          — dev flag: пропускает пролог программно + обходит главное меню.
#                                  Удобно для снимков основного UI без 60с автопрогона.
#   -- --era 8bit | 16bit       — Проход 3 / Этап 3: dev-инжектор смены эпохи.
#                                  После dev_skip_to_main_ui сдвигает TimeManager.current_week
#                                  до начала era_8bit (1985 → week=416) или era_16bit (1992 →
#                                  week=780) и эмитит tick — StudioRoom детектит смену
#                                  через _start_era_furniture_crossfade и рисует
#                                  соответствующий натюрморт. Используется только PO для
#                                  снимков облика 8-бит / 16-бит, не идёт в release-билд.
#   -- --p13a1-content-smoke    — Проход 13 / A1: smoke AntigravityContent singleton.
#   -- --p13a2-content-smoke    — Проход 13 / A2: интеграция world events / competitor
#                                  releases journal / critic quotes из AntigravityContent.
#   -- --p13-mediatrends-smoke  — Проход 13 / MediaTrends: smoke MediaMultipliers + FeedbackLayer.
#                                  Headless-only. Статистика + тестовые выборки API.
#   -- --p16b-test              — Проход 16 / B: smoke 4 тем эпох (8-bit/16-bit/Win98/Diablo).
#   -- --p20s2-test             — Проход 20.2 / S2: smoke авто-смены темы эпохи (year_changed + set_theme_for_era).
#   -- --p16d-glitch [era]      — Проход 16 / D: smoke эпохальных glitch-эффектов.
#   -- --p17b-browser           — Проход 17 / B: UI-снимок Games Browser (1000+ карточек),
#                                  snapshot → studio/p17b-games-browser.png.
#   -- --p17c-editions          — Проход 17 / C: UI-снимок EditionsModal (4 карточки),
#                                  snapshot → studio/p17c-editions.png.
#   -- --p18b-prologue [--p18b-stage N]
#                               — Проход 18 / B: тест Prologue scene (повествовательное вступление).
#                                  После завершения → Studio Room. --p18b-stage 0..6 — прыжок к Stage.
#                                  Snapshot stage1 → studio/p18b-prologue-stage1.png.
#   -- --p17a-market-smoke      — Проход 17 / A: smoke sequel fatigue тиерный,
#                                  publisher contracts, sparkline backend (через test_loop.gd).
#                                  Headless без era: проверка логики (bug_count/severity/сигналы).
#                                  Графический с era (8bit|16bit|cd|online|modern|future):
#                                  триггерит эффект severity=0.7 + snapshot → studio/p16d-glitch-<era>.png.
#   -- --p20a5-cinematic          — Проход 20 / A5: снимок полноэкранного газетного разворота.
#                                  Fake project + score=85 + lorem-ipsum → populate + appear.
#                                  Snapshot → studio/p20-a5-fullscreen-review.png → quit.
#   -- --p22a1-test               — Pass 22 / A1: smoke test for PlatformsManager + data/platforms.json.
#                                  Headless-only. See tests/test_p22a1_platforms.gd.
#   -- --p22a3-test               — Pass 22 / A3: smoke test for release-flow platform layer.
#                                  Covers Project platform fields, _resolve_platforms,
#                                  _ensure_platforms, is_exclusive, pending_ports.
#                                  Headless-only. See tests/test_p22a3_release_flow.gd.
#   -- --p38-voice-test           — Pass 38 / Stream B: headless self-test for finale voice.
#                                  Walks layer entry beats + every Narrator.REACTION_MAP
#                                  voice_clip, asserts each resolves to a non-zero-length
#                                  AudioStream, audits the Narrator bus chain.
#                                  Final summary line: "N/M OK, K FAIL".
#   -- --p25w1-test               — Pass 25 / Wave 1: smoke test for era_cd + era_online unlock.
#                                  Covers 5 eras, EraManager progression, 7 new consoles,
#                                  licensed platforms (CD/Online), mobile form-factor gate,
#                                  finale-year inside era_online. Headless-only.
#                                  See tests/test_p25_era_unlock_wave1.gd.
# Двойное тире — стандартный разделитель Godot: всё после `--` идёт в user args.


func _ready() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	# P19 / Поток A — Debug-оверлей.
	# --debug активирует GameState.debug_mode + показывает overlay через F12.
	if "--debug" in user_args:
		GameState.debug_mode = true
		_schedule_debug_overlay()
	if "--test" in user_args:
		_run_node("res://tests/test_loop.gd")
		return
	if "--sim" in user_args:
		_run_node("res://sim/headless_run.gd")
		return
	if "--sweep" in user_args:
		_run_node("res://sim/balance_sweep.gd")
		return
	if "--p8-smoke" in user_args:
		# UI-режим + инжекции endgame и finale. Smoke-тест P8.
		_start_ui()
		_run_node("res://tests/test_p8_ui_smoke.gd")
		return
	if "--p2s4-release-modal" in user_args:
		# Проход 2 / Этап 4 — disposable injector для скриншота release_modal.
		# Skip prologue → fake project+ReleasedGame → modal.populate → /tmp/p2s4-release-modal.png.
		_start_ui()
		_run_node("res://tests/test_p2s4_release_modal.gd")
		return
	if "--p2s5-onboarding" in user_args:
		# Проход 2 / Этап 5 — disposable injector для скриншотов tutorial-unlocks
		# и Game Report (см. tests/test_p2s5_onboarding.gd).
		_start_ui()
		_run_node("res://tests/test_p2s5_onboarding.gd")
		return
	if "--p3s1-employee" in user_args:
		# Проход 3 / Этап 1 — disposable injector для скриншота employee_modal
		# после UX-доводки (см. tests/test_p3s1_employee.gd).
		_start_ui()
		_run_node("res://tests/test_p3s1_employee.gd")
		return
	if "--p3s4-working" in user_args:
		# Проход 3 / Этап 4 — disposable injector для скриншота позы «работает»
		# (см. tests/test_p3s4_working.gd).
		_start_ui()
		_run_node("res://tests/test_p3s4_working.gd")
		return
	if "--p4s1-auto-release" in user_args:
		# Проход 4 / Этап 1 — disposable injector для проверки auto-pop
		# project_modal при достижении 100% (см. tests/test_p4s1_auto_release.gd).
		_start_ui()
		_run_node("res://tests/test_p4s1_auto_release.gd")
		return
	if "--p4s3-factors" in user_args:
		# Проход 4 / Этап 3 — disposable injector для проверки блока «Что влияет
		# на результат» в project_modal (см. tests/test_p4s3_factors.gd).
		_start_ui()
		_run_node("res://tests/test_p4s3_factors.gd")
		return
	if "--p6s3a-click-test" in user_args:
		# Проход 6 / Этап 3a — click chain test: employee + poster (см. tests/test_p6s3a_click_test.gd).
		_start_ui()
		_run_node("res://tests/test_p6s3a_click_test.gd")
		return
	if "--p6s2-depth" in user_args:
		# Проход 6 / Этап 2 — disposable injector для скриншот-проверки «глубины и
		# прозрачности разработки» (см. tests/test_p6s2_depth.gd).
		_start_ui()
		_run_node("res://tests/test_p6s2_depth.gd")
		return
	if "--p10s1-focus-live" in user_args:
		# Проход 10 / Этап 1 — disposable injector для скриншот-проверки live-focus
		# block'а в project_modal: 4 слайдера фокуса, которые меняются по ходу
		# разработки + pro-rata пересчёт остальных (см. tests/test_p10s1_focus_live.gd).
		_start_ui()
		_run_node("res://tests/test_p10s1_focus_live.gd")
		return
	if "--p8s2-audio-smoke" in user_args:
		# Проход 8 / Этап 2 — smoke-тест звукового слоя (audio.gd). Headless-only.
		_run_node("res://tests/test_p8s2_audio_smoke.gd")
		return
	if "--p8s1-save-load" in user_args:
		# Проход 8 / Этап 1 — smoke save/load: подготовить state, save, reset,
		# load, проверить восстановление полей (см. tests/test_p8s1_save_load.gd).
		_run_node("res://tests/test_p8s1_save_load.gd")
		return
	if "--p7s4a-hover-smoke" in user_args:
		# Проход 7 / Этап 4a — hover-сигналы на аватарах, плакате, миниатюрах полки.
		_start_ui()
		_run_node("res://tests/test_p7s4a_hover_smoke.gd")
		return
	if "--p7s1-cover" in user_args:
		# Проход 7 / Этап 1 — grid процедурных обложек 4×3 для era_dawn/8bit/16bit.
		# Snapshot /tmp/p7s1-cover.png. См. tests/test_p7s1_cover.gd.
		_start_ui()
		_run_node("res://tests/test_p7s1_cover.gd")
		return
	if "--p10s2-dev-events" in user_args:
		# Проход 10 / Этап 2 — headless-инжектор для проверки спавна dev-events
		# («наполненная середина» проекта). См. tests/test_p10s2_dev_events.gd.
		_run_node("res://tests/test_p10s2_dev_events.gd")
		return
	if "--p10s3-stories" in user_args:
		# Проход 10 / Этап 3 — headless-тест эмерджентных историй (StoryFeedback).
		# Спавнит state'ы для 4 историй и проверяет детекцию.
		# См. tests/test_p10s3_stories.gd.
		_run_node("res://tests/test_p10s3_stories.gd")
		return
	if "--p13a1-content-smoke" in user_args:
		# Проход 13 / A1 — smoke-тест AntigravityContent singleton.
		# Печатает статистику загруженных данных и тестовые выборки API.
		# Headless-only. Не требует UI.
		_run_node("res://tests/test_p13a1_content_smoke.gd")
		return
	if "--p13a2-content-smoke" in user_args:
		# Проход 13 / A2 — smoke-тест интеграции AntigravityContent в менеджеры
		# (EventsManager world events, CompetitorReleasesJournal, CriticsManager).
		# Headless-only.
		_run_node("res://tests/test_p13a2_content_integration.gd")
		return
	if "--p13-mediatrends-smoke" in user_args:
		# Проход 13 / MediaTrends — smoke-тест MediaMultipliers + FeedbackLayer.
		# Headless-only. Не требует UI.
		_run_node("res://tests/test_p13_mediatrends_smoke.gd")
		return
	if "--p15a-cult-targeting-smoke" in user_args:
		# Проход 15 / A — smoke-тест культового резонанса + таргет-рассылки прессы.
		# Headless-only. Проверяет cult_combinations.json, critic_genre_affinity.json,
		# send_promo_copy, get_modifier_for_genre, _check_cult_resonance, cult_followers.
		_run_node("res://tests/test_p15a.gd")
		return
	if "--p16b-test" in user_args:
		# Проход 16 / B — smoke-тест 4 тем эпох (8-bit Famicom, 16-bit Bullfrog,
		# Win98 chrome, Diablo dark). Headless-only. Не требует UI.
		_run_node("res://tests/test_p16b_era_themes.gd")
		return
	if "--p20s2-test" in user_args:
		# Проход 20.2 / S2 — smoke-тест авто-смены темы эпохи:
		#   year_changed сигнал, has_signal гард, set_theme_for_era, theme_changed.
		_run_node("res://tests/test_era_theme_trigger.gd")
		return
	if "--p21-test" in user_args:
		# Проход 21 / A1 — smoke-тест ядра финала Stanley Parable:
		#   FinaleState enum, прогрессия слоёв, choose_ending, миграция legacy save,
		#   WM_CLOSE guard. Headless-only. См. tests/test_finale_smoke.gd.
		_run_node("res://tests/test_finale_smoke.gd")
		return
	if "--finale-e2e" in user_args:
		# Ending-scene e2e: instantiates all six ending scenes, drives their
		# beats, asserts react() really fired / no "[TODO" on screen / honest
		# architect shelf / ENDING_DONE reached, plus the "recorded but never
		# wired" key invariant. Headless-only. See tests/test_finale_e2e.gd.
		_run_node("res://tests/test_finale_e2e.gd")
		return
	if "--p22a1-test" in user_args:
		# Pass 22 / A1 — smoke test for PlatformsManager + data/platforms.json.
		# Covers form-factor profiles, era gating, royalty lookup, port formula,
		# and exclusive deal effects. Headless-only. See tests/test_p22a1_platforms.gd.
		_run_node("res://tests/test_p22a1_platforms.gd")
		return
	if "--p22a3-test" in user_args:
		# Pass 22 / A3 — smoke test for release-flow platform layer.
		# Covers Project platform fields, _resolve_platforms, _ensure_platforms,
		# is_exclusive flag, multi-platform revenue, GameState.pending_ports.
		# Headless-only. See tests/test_p22a3_release_flow.gd.
		_run_node("res://tests/test_p22a3_release_flow.gd")
		return
	if "--p25w1-test" in user_args:
		# Pass 25 / Wave 1 — smoke test for era_cd + era_online unlock.
		# Covers: 5 eras present, EraManager.era_at_year() progression, 7 new
		# consoles available, licensed platforms for CD + Online eras, mobile
		# form-factor gate active in era_online, finale-year inside era_online.
		# Headless-only. See tests/test_p25_era_unlock_wave1.gd.
		_run_node("res://tests/test_p25_era_unlock_wave1.gd")
		return
	if "--p38-voice-test" in user_args:
		# Pass 38 / Stream B — headless voice self-test. Walks the four layer
		# entry beats and every Narrator.REACTION_MAP voice_clip, checking
		# that each .ogg resolves to a non-zero-length AudioStream. Also
		# audits the Narrator bus chain via NotificationInjector. Headless-safe
		# (no UI, no Audio.play_sfx, no scene tree assumptions). Final summary
		# is "N/M OK, K FAIL" — Anton sees the exact count on the console.
		_run_p38_voice_self_test()
		return
	if "--p28w2-test" in user_args:
		# Pass 28 / Wave 2 — smoke test for era_modern + era_future unlock.
		# Covers: 7 eras present, era_at_year() across all epochs (1972→2028),
		# 7 new consoles (5 modern + 2 future), karman_platform mobile form_factor,
		# oblakopotok short lifespan, licensed platforms for modern/future eras,
		# mobile gate in era_modern/future, finale year 2010 still in era_online,
		# TIER5_ERA_ORDER covers era_modern and era_future.
		# Headless-only. See tests/test_p28w2_era_unlock_wave2.gd.
		_run_node("res://tests/test_p28w2_era_unlock_wave2.gd")
		return
	if "--p17a-market-smoke" in user_args:
		# Проход 17 / A — headless smoke-тест рыночных механик:
		#   sequel fatigue тиерный, publisher contracts, sparkline backend.
		# Покрывается через test_loop.gd::_cover_p17a.
		_run_node("res://tests/test_loop.gd")
		return
	if "--p17b-browser" in user_args:
		# Проход 17 / B — UI-снимок Games Browser.
		# Стартует UI, пропускает пролог, открывает GamesBrowser через 1.5с.
		# Snapshot → studio/p17b-games-browser.png.
		_start_ui()
		var t_p17b_0: SceneTreeTimer = get_tree().create_timer(0.3)
		t_p17b_0.timeout.connect(func():
			PrologueManager.force_complete()
			GameState.dev_skip_to_main_ui.emit())
		var t_p17b_1: SceneTreeTimer = get_tree().create_timer(1.5)
		t_p17b_1.timeout.connect(func():
			var ui_nodes: Array = get_tree().get_nodes_in_group("phase_ui")
			var target_parent: Node = get_tree().current_scene
			if ui_nodes.size() > 0:
				target_parent = ui_nodes[0]
			var browser_script: GDScript = load("res://scripts/ui/games_browser.gd")
			var browser: Control = browser_script.new() as Control
			if browser != null:
				target_parent.add_child(browser)
				browser.call("appear"))
		var t_p17b_snap: SceneTreeTimer = get_tree().create_timer(3.5)
		t_p17b_snap.timeout.connect(func():
			var img: Image = get_viewport().get_texture().get_image()
			var snap_path: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p17b-games-browser.png"
			img.save_png(snap_path)
			print("[P17B] browser snapshot → ", snap_path))
		return
	if "--p17c-editions" in user_args:
		# Проход 17 / C — UI-снимок EditionsModal с 4 карточками изданий.
		# Стартует UI, пропускает пролог, инжектирует EditionsModal через 1с.
		# Snapshot → studio/p17c-editions.png.
		_start_ui()
		var t_p17c: SceneTreeTimer = get_tree().create_timer(0.3)
		t_p17c.timeout.connect(func():
			PrologueManager.force_complete()
			GameState.dev_skip_to_main_ui.emit())
		var t_modal_p17c: SceneTreeTimer = get_tree().create_timer(1.5)
		t_modal_p17c.timeout.connect(func():
			# Найти PhaseUI в дереве и инжектировать EditionsModal.
			var ui_nodes: Array = get_tree().get_nodes_in_group("phase_ui")
			var target_parent: Node = null
			if not ui_nodes.is_empty():
				target_parent = ui_nodes[0]
			else:
				# Fallback — ищем Control-потомка корня.
				for ch in get_children():
					if ch is Control:
						target_parent = ch
						break
			if target_parent == null:
				target_parent = self
			var ed_script = load("res://scripts/ui/editions_modal.gd")
			var ed_modal: Control = ed_script.new()
			target_parent.add_child(ed_modal)
			ed_modal.call("populate", "era_8bit", false)
			ed_modal.call("appear"))
		var t_snap_p17c: SceneTreeTimer = get_tree().create_timer(3.0)
		t_snap_p17c.timeout.connect(func():
			var img: Image = get_viewport().get_texture().get_image()
			var snap_path: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p17c-editions.png"
			img.save_png(snap_path)
			print("[P17C] editions snapshot → ", snap_path))
		return
	if "--p16d-glitch" in user_args:
		# Проход 16 / D — эпохальные glitch-эффекты.
		# Headless: smoke-тест логики (bug_count, severity, сигналы).
		# Графический: --p16d-glitch <era> триггерит эффект + snapshot через 2с.
		# Era aliases: 8bit | 16bit | cd | online | modern | future
		var p16d_args: PackedStringArray = user_args
		var p16d_idx_check: int = p16d_args.find("--p16d-glitch")
		var has_era_arg: bool = (p16d_idx_check + 1 < p16d_args.size() and not p16d_args[p16d_idx_check + 1].begins_with("--"))
		if has_era_arg:
			# Графический: нужен UI.
			_start_ui()
		_run_node("res://tests/test_p16d_glitch.gd")
		return
	# P8-S3: --p8s3-settings — показываем главное меню и сразу открываем SettingsModal
	# через 0.5с для скриншота. Snapshot → studio/p8s3-settings.png.
	if "--p8s3-settings" in user_args:
		_start_main_menu()
		var t_sett: SceneTreeTimer = get_tree().create_timer(0.5)
		t_sett.timeout.connect(func():
			var snap_node := get_node_or_null("/root/Main")
			# Ищем MainMenu в дереве и открываем settings_modal.
			for child in get_children():
				if child is MainMenu:
					(child as MainMenu)._on_settings_pressed()
					break)
		# После settings открыт — snapshot через 1.5с.
		var snap_path: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p8s3-settings.png"
		var t_snap: SceneTreeTimer = get_tree().create_timer(1.5)
		t_snap.timeout.connect(func():
			var img := get_viewport().get_texture().get_image()
			img.save_png(snap_path)
			print("[P8S3] settings snapshot → ", snap_path))
		return

	# Проход 18 / A — Hardware Lab: --p18a-hardware
	# Force-unlock Tier 5, открывает HardwareLab overlay, snapshot → studio/p18a-hardware-lab.png.
	if "--p18a-hardware" in user_args:
		_start_ui()
		var t_hw: SceneTreeTimer = get_tree().create_timer(0.3)
		t_hw.timeout.connect(func():
			PrologueManager.force_complete()
			GameState.dev_skip_to_main_ui.emit())
		var t_hw2: SceneTreeTimer = get_tree().create_timer(1.5)
		t_hw2.timeout.connect(func():
			# Force-unlock Tier 5.
			GameState.reputation = 95.0
			GameState.cumulative_revenue = 55_000_000.0
			GameState.tier5_unlocked = true
			GameState.tier5_unlocked_signal.emit()
			# Открываем Hardware Lab.
			var ui_nodes: Array = get_tree().get_nodes_in_group("phase_ui")
			var target_parent: Node = get_tree().current_scene
			if ui_nodes.size() > 0:
				target_parent = ui_nodes[0]
			var lab_script: GDScript = load("res://scripts/ui/hardware_lab.gd")
			if lab_script != null:
				var lab: Control = lab_script.new() as Control
				if lab != null:
					target_parent.add_child(lab))
		var t_hw_snap: SceneTreeTimer = get_tree().create_timer(3.5)
		t_hw_snap.timeout.connect(func():
			var img: Image = get_viewport().get_texture().get_image()
			var snap_path_hw: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p18a-hardware-lab.png"
			img.save_png(snap_path_hw)
			print("[P18A] hardware-lab snapshot → ", snap_path_hw))
		return

	# P18C: --p18c-cinematic — dev-флаг для тестирования CinematicReview.
	# Запускает Studio Room, создаёт синтетический проект + промо-критика,
	# открывает CinematicReview с typewriter + pop-in модификаторами.
	# Snapshot через 4 сек (середина typewriter) → studio/p18c-cinematic-review.png.
	if "--p18c-cinematic" in user_args:
		_start_ui()
		var t_cin: SceneTreeTimer = get_tree().create_timer(0.4)
		t_cin.timeout.connect(func():
			PrologueManager.force_complete()
			GameState.dev_skip_to_main_ui.emit())
		var t_cin2: SceneTreeTimer = get_tree().create_timer(1.2)
		t_cin2.timeout.connect(func():
			# Синтетический critic_entry с modifiers.
			CriticsManager.ensure_generated()
			var fake_project: Project = null
			# Используем current_project или создаём stub.
			if GameState.current_project != null:
				fake_project = GameState.current_project
			var fake_entry: Dictionary = {
				"id": "critic_a",
				"name": "Хольгер Шмидт",
				"score": 78,
				"archetype": "строгий объективист",
				"mood": 62.0,
				"severity": 1.1,
				"had_promo": true,
				"affinity_mod": 5,
				"goodwill": 10,
				"publication_id": "pub_igrotechnika",
				"quote": "Игра демонстрирует редкую для жанра внимательность к деталям. Механики продуманы, хотя до совершенства ещё далеко. Разработчики явно понимают свою аудиторию — и это чувствуется в каждом уровне.",
				"modifier_breakdown": [
					{"label": "Жанр rpg × архетип строгий объективист", "value": 8, "color": "green"},
					{"label": "Промо-копия получена", "value": 5, "color": "green"},
					{"label": "Игра — 3-й сиквел (усталость франшизы)", "value": -10, "color": "red"},
					{"label": "Настроение критика (+12)", "value": 2, "color": "green"},
				],
			}
			var cin_script: GDScript = load("res://scripts/ui/cinematic_review.gd")
			if cin_script == null:
				printerr("[P18C] cinematic_review.gd не найден")
				return
			var cin: Control = cin_script.new() as Control
			var target_parent: Node = get_tree().current_scene
			target_parent.add_child(cin)
			cin.call("populate", fake_entry, fake_project)
			cin.call("appear"))
		# Snapshot после 4 секунд (typewriter наполовину).
		var t_snap: SceneTreeTimer = get_tree().create_timer(5.0)
		t_snap.timeout.connect(func():
			var img: Image = get_viewport().get_texture().get_image()
			var snap_path: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p18c-cinematic-review.png"
			img.save_png(snap_path)
			print("[P18C] cinematic snapshot → ", snap_path)
			get_tree().quit())
		return

	# P18B: --p18b-prologue — dev-флаг для изолированного тестирования Prologue scene.
	# Показывает Prologue, после завершения переходит в Studio Room.
	# Полезно при QA сцены без прогона через главное меню.
	# Доп. флаг: --p18b-stage <N> (0-6) — прыгнуть к конкретному Stage.
	if "--p18b-prologue" in user_args:
		var prologue_scene_p18b: PackedScene = load("res://scenes/screens/prologue.tscn")
		if prologue_scene_p18b == null:
			printerr("[main] --p18b-prologue: prologue.tscn не найдена")
			get_tree().quit(1)
			return
		var prologue_p18b: Node = prologue_scene_p18b.instantiate()
		add_child(prologue_p18b)
		# Опциональный прыжок к Stage.
		var p18b_stage_idx: int = user_args.find("--p18b-stage")
		if p18b_stage_idx >= 0 and p18b_stage_idx + 1 < user_args.size():
			var stage_n: int = int(String(user_args[p18b_stage_idx + 1]))
			stage_n = clampi(stage_n, 0, 6)
			var t_jump: SceneTreeTimer = get_tree().create_timer(0.1)
			t_jump.timeout.connect(func():
				prologue_p18b.call("dev_jump_to_stage", stage_n))
		# После завершения — snapshot + переход в Studio Room.
		prologue_p18b.prologue_completed.connect(func(studio_name: String, _cc: String):
			GameState.studio_name = studio_name
			var pn: Node = prologue_p18b
			# Snapshot перед переходом.
			var snap_path_p18b: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p18b-prologue-final.png"
			var img_p18b: Image = get_viewport().get_texture().get_image()
			img_p18b.save_png(snap_path_p18b)
			print("[P18B] prologue snapshot → ", snap_path_p18b)
			pn.queue_free()
			_start_ui())
		# Snapshot Stage 1 (черный текст) — после 1.5 с.
		var t_snap1: SceneTreeTimer = get_tree().create_timer(1.5)
		t_snap1.timeout.connect(func():
			var img: Image = get_viewport().get_texture().get_image()
			img.save_png("/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p18b-prologue-stage1.png")
			print("[P18B] stage1 snapshot saved"))
		return

	# P20-A5: --p20a5-cinematic — dev-флаг для снимка FullscreenReview с тестовыми данными.
	# Создаёт fake Project + fake critic_data + score=85 + lorem-ipsum текст → populate + appear.
	# Snapshot после 3с → studio/p20-a5-fullscreen-review.png → quit.
	if "--p20a5-cinematic" in user_args:
		_start_ui()
		var t_a5_skip: SceneTreeTimer = get_tree().create_timer(0.3)
		t_a5_skip.timeout.connect(func():
			PrologueManager.force_complete()
			GameState.dev_skip_to_main_ui.emit())
		var t_a5_inject: SceneTreeTimer = get_tree().create_timer(1.5)
		t_a5_inject.timeout.connect(func():
			# Fake Project — передаём все 4 обязательных аргумента в _init.
			var fake_p: Project = Project.new("Тени Алтаира", "rpg", "fantasy", "home_pc")
			# Fake critic_data.
			var fake_critic: Dictionary = {
				"id": "critic_a",
				"name": "Хольгер Шмидт",
				"publication_name": "Игротехника",
				"publication_id": "pub_igrotechnika",
				"mood": 65.0,
				"severity": 1.05,
				"genre_bias": {"rpg": 1.12},
			}
			var fake_score: int = 85
			var fake_text: String = (
				"Перед нами — редкий случай, когда небольшая команда создаёт нечто " +
				"впечатляюще цельное. «Тени Алтаира» — это магия в чистом виде. " +
				"Механики продуманы до мелочей, атмосфера затягивает с первых минут. " +
				"Провал здесь невозможен по определению — игра слишком хорошо знает " +
				"свою аудиторию. Гениально выстроенный баланс сложности и удовольствия. " +
				"Волшебно и незабываемо — редкий шедевр в море посредственных клонов. " +
				"Рекомендую без оговорок: 85/100."
			)
			# Эмитируем сигнал — phase_0_ui поймает и создаст FullscreenReview.
			GameState.fullscreen_review_requested.emit("critic_a", fake_p, fake_score, fake_text))
		var t_a5_snap: SceneTreeTimer = get_tree().create_timer(5.0)
		t_a5_snap.timeout.connect(func():
			var img_a5: Image = get_viewport().get_texture().get_image()
			var snap_a5: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p20-a5-fullscreen-review.png"
			img_a5.save_png(snap_a5)
			print("[P20A5] fullscreen-review snapshot → ", snap_a5)
			get_tree().quit())
		return

	# P9-S3: --p9s3-feedback-burst — dev-флаг для проверки FeedbackLayer.
	# Skip prologue → искусственно эмит changes на каждом chip → показывает
	# era-toast + morale-milestone toast'ы. Snapshot после 2.5с.
	if "--p39" in user_args:
		# P39 snapshot-run injector: frames that need prepared state (toasts,
		# finale path, endings, marketing picker, tutorial, release media).
		# Usage (graphical): --p39 <frame>. See tests/test_p39_snapshots.gd.
		_start_ui()
		_run_node("res://tests/test_p39_snapshots.gd")
		return
	if "--room-diff" in user_args:
		# Etalon-diff gate for the studio scene rebuild: renders the registry
		# StudioScene standalone (no HUD) and measures per-zone divergence
		# against the accepted concepts-pack-3 frame. Graphical run only.
		# Usage: --room-diff dawn [8bit] [cd]. See tests/test_room_diff.gd.
		_run_node("res://tests/test_room_diff.gd")
		return
	if "--p9s3-feedback-burst" in user_args:
		_start_ui()
		var t_fb: SceneTreeTimer = get_tree().create_timer(0.5)
		t_fb.timeout.connect(func():
			PrologueManager.force_complete()
			GameState.dev_skip_to_main_ui.emit())
		var t_burst: SceneTreeTimer = get_tree().create_timer(1.5)
		t_burst.timeout.connect(_inject_feedback_burst)
		return

	# Проход 7 / Этап 2 — главное меню при обычном старте.
	# Если нет dev-флагов — показываем MainMenu перед игрой.
	# Dev-флаги --skip-prologue / --open-drawer / --inject-events / --era
	# идут прямо в _start_ui() минуя меню (нужен UI в дереве сразу).
	var has_dev_skip: bool = (
		"--skip-prologue" in user_args or
		"--open-drawer" in user_args or
		"--inject-events" in user_args or
		"--era" in user_args or
		"--p14b-studio-v3" in user_args
	)
	if has_dev_skip:
		_start_ui()
		# Проход 2 / Этап 1 — пропустить пролог программно.
		if "--skip-prologue" in user_args:
			# Через таймер 0с (= следующий кадр), чтобы UI _ready отработал
			# и подписался на сигналы раньше чем мы их эмиттим.
			var t: SceneTreeTimer = get_tree().create_timer(0.0)
			t.timeout.connect(func():
				PrologueManager.force_complete()
				# Минуем recap-сцену и bg-fade — сразу в main UI.
				GameState.dev_skip_to_main_ui.emit())
		# Проход 2 / Этап 2 — dev flag «--open-drawer <name>» для скриншотов drawer'ов
		# открытыми. name: setup | upgrades | budget. После dev_skip_to_main_ui +
		# через ~1.0с — toggle drawer. Использование:
		# --skip-prologue --open-drawer setup --snapshot 3 /tmp/X.png --snapshot-quit
		# --inject-events N — инжектирует N тестовых life-event'ов в ленту.
		# Проход 3 / Этап 3 — --era <key> для смены эпохи на снимках облика.
		var i: int = 0
		while i < user_args.size():
			if String(user_args[i]) == "--open-drawer" and i + 1 < user_args.size():
				var which: String = String(user_args[i + 1])
				var t2: SceneTreeTimer = get_tree().create_timer(1.0)
				t2.timeout.connect(_open_drawer.bind(which))
			elif String(user_args[i]) == "--inject-events" and i + 1 < user_args.size():
				var n: int = int(String(user_args[i + 1]).to_int())
				var t3: SceneTreeTimer = get_tree().create_timer(1.0)
				t3.timeout.connect(_inject_test_events.bind(n))
			elif String(user_args[i]) == "--era" and i + 1 < user_args.size():
				var era_key: String = String(user_args[i + 1])
				var t4: SceneTreeTimer = get_tree().create_timer(0.5)
				t4.timeout.connect(_inject_era.bind(era_key))
			elif String(user_args[i]) == "--replay-room-intro":
				# Acceptance snapshots: the real build cascade finishes before the
				# window shows on --skip-prologue; replay it at 3s so a --snapshot
				# series can catch the veil / furniture-pop / people phases.
				var t_ri: SceneTreeTimer = get_tree().create_timer(3.0)
				t_ri.timeout.connect(_call_studio_scene.bind("debug_replay_intro"))
			elif String(user_args[i]) == "--replay-walk-in":
				var t_rw: SceneTreeTimer = get_tree().create_timer(3.0)
				t_rw.timeout.connect(_call_studio_scene.bind("debug_replay_walk_ins"))
			elif String(user_args[i]) == "--p14b-studio-v3":
				# Проход 14 / Поток B — открыть StudioRoomV3 overlay для снимка.
				# Если в args ещё есть --p14b-stress-burnout — впрыснем визуальные кейсы:
				# Алекс stress=92, Бора stress=55 + active_until_week вперёд.
				var inject_burnout: bool = "--p14b-stress-burnout" in user_args
				var t5: SceneTreeTimer = get_tree().create_timer(1.2)
				t5.timeout.connect(_open_studio_room_v3.bind(inject_burnout))
			i += 1
	else:
		_start_main_menu()


# Хелпер: ищет UI-узел и зовёт нужный toggle.
# Проход 5 / Этап 1: алиасы для трёх новых drawer'ов.
# "setup" / "new_project" → _on_setup_drawer_toggle (drawer «Новый проект»)
# "team"                  → _on_team_drawer_toggle (drawer «Команда»)
# "upgrades" / "studio"   → _on_upgrades_drawer_toggle (drawer «Студия»)
func _open_drawer(which: String) -> void:
	var queue: Array = [get_tree().root]
	while not queue.is_empty():
		var node: Node = queue.pop_front()
		if node.has_method("_on_setup_drawer_toggle"):
			match which:
				"setup", "new_project": node.call("_on_setup_drawer_toggle")
				"team":                 node.call("_on_team_drawer_toggle")
				"upgrades", "studio":   node.call("_on_upgrades_drawer_toggle")
				"budget":               node.call("_on_budget_chip_pressed")
			return
		for c in node.get_children():
			queue.append(c)


# Проход 14 / Поток B — dev-флаг: открыть StudioRoomV3 overlay поверх UI.
# Опционально (если passed inject_burnout=true) — инжектирует stress в команду
# для демонстрации stress-bars + sick-leave pill.
# Использование:
#   --skip-prologue --p14b-studio-v3 --snapshot 3 /path/to/snap.png --snapshot-quit
#   --skip-prologue --p14b-studio-v3 --p14b-stress-burnout --snapshot 3 ... (с burnout-кейсами)
func _open_studio_room_v3(inject_burnout: bool = false) -> void:
	if inject_burnout:
		# Инжектируем тестовые значения stress (для визуала). Не идёт в release.
		if GameState.team.size() >= 1:
			GameState.team[0].stress = 92  # MAGENTA + pulse
			GameState.team[0].burnout_active = true
			GameState.team[0].absent_until_week = TimeManager.current_week + 7
		if GameState.team.size() >= 2:
			GameState.team[1].stress = 55  # MUSTARD
	# Найти phase_0_ui и позвать _open_studio_room_v3.
	var queue: Array = [get_tree().root]
	while not queue.is_empty():
		var node: Node = queue.pop_front()
		if node.has_method("_open_studio_room_v3") and node.get_script() != null and String(node.get_script().resource_path).ends_with("phase_0_ui.gd"):
			node.call("_open_studio_room_v3")
			return
		for c in node.get_children():
			queue.append(c)
	printerr("[main] --p14b-studio-v3: phase_0_ui не найден")


# Dev helper: find the live StudioScene (the registry room) and call a
# zero-arg method on it. Used by the acceptance-snapshot replay flags.
func _call_studio_scene(method: String) -> void:
	var queue: Array = [get_tree().root]
	while not queue.is_empty():
		var node: Node = queue.pop_front()
		if node is StudioScene:
			node.call(method)
			return
		for c in node.get_children():
			queue.append(c)
	printerr("[main] StudioScene not found for %s" % method)


# Проход 3 / Этап 3 — dev-инжектор смены эпохи для снимков 8-бит и 16-бит.
# Сдвигает TimeManager.current_week до целевого года (середина эпохи, чтобы не
# зависеть от граничных значений) и эмитит tick — StudioRoom._on_week_tick детектит
# смену era_id через EraManager.current_era() и запускает cross-fade на новый
# overlay. Используется только PO для снимков; не идёт в release-билд.
# Mapping (TimeManager.START_YEAR = 1977, WEEKS_PER_YEAR = 52):
#   "8bit"  → 1985 → week = (1985-1977)*52 = 416 (era_8bit: 1983-1988)
#   "16bit" → 1992 → week = (1992-1977)*52 = 780 (era_16bit: 1989-1995)
func _inject_era(era_key: String) -> void:
	# Mid-era years per data/eras.json so the skin is unambiguous on snapshots.
	var target_week: int = -1
	match era_key:
		"dawn", "era_dawn":
			target_week = (1977 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		"8bit", "era_8bit":
			target_week = (1985 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		"16bit", "era_16bit":
			target_week = (1992 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		"cd", "era_cd":
			target_week = (1998 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		"online", "era_online":
			target_week = (2007 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		"modern", "era_modern":
			target_week = (2018 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		"future", "era_future":
			target_week = (2028 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		_:
			printerr("[main] --era: неизвестный ключ '%s' (dawn | 8bit | 16bit | cd | online | modern | future)" % era_key)
			return
	# Прямое присваивание + эмит tick — StudioRoom детектит смену эры через _on_week_tick.
	# Чтобы симуляция не «улетела» по 8 лет за кадр (payroll, events и т.д.) —
	# ставим скорость в 0 до конца сессии. Это dev-инжектор для снимков, не gameplay.
	TimeManager.pause()
	TimeManager.current_week = target_week
	TimeManager.tick.emit(target_week)
	# The teleport jumps years, so listeners keyed on year_changed (era theme,
	# contextual hints) must hear it too — otherwise injector frames diverge
	# from real gameplay, where the year ticks past the boundary naturally.
	TimeManager.year_changed.emit(TimeManager.get_year())
	print("[main] --era %s → week=%d, year=%d" % [era_key, target_week, TimeManager.get_year()])


# Проход 2 / Этап 2 — dev flag: инжектируем тестовые life-events в GameState.pending_events.
# Использование: --skip-prologue --inject-events N (N в [1..5]) — добавляет N разнотипных событий.
func _inject_test_events(count: int) -> void:
	# Простейший детерминированный набор — burnout / parental / quit / inv / hype.
	var types: Array[String] = ["burnout", "parental_leave", "quit_offer", "angel_investor", "genre_hype_wave"]
	for i in min(count, types.size()):
		var emp_id: String = ""
		var emp_name: String = ""
		if i < GameState.team.size():
			emp_id = GameState.team[i].id
			emp_name = GameState.team[i].employee_name
		var ev: Dictionary = {
			"id": 1000 + i,
			"type": types[i],
			"employee_id": emp_id,
			"summary": "Тест событие %s для %s" % [types[i], emp_name if emp_name != "" else "—"],
			"deadline_week": TimeManager.current_week + 10 + i,
			"default": "decline",
			"options": [
				{"key": "accept", "label": "Принять", "summary": ""},
				{"key": "decline", "label": "Отклонить", "summary": ""},
			],
		}
		GameState.pending_events.append(ev)
		GameState.life_event_pending.emit(ev)


func _run_node(script_path: String) -> void:
	var script: Script = load(script_path)
	if script == null:
		printerr("main: не удалось загрузить %s" % script_path)
		get_tree().quit(1)
		return
	var node: Node = Node.new()
	node.set_script(script)
	add_child(node)


func _start_ui() -> void:
	print("GameDevTitan — Фаза 1 — boot OK")
	# Проход 20.2 / S5: подписываемся на save_completed/load_completed один раз
	# при старте UI. Сбой сохранения не должен проходить молча.
	if not SaveManager.save_completed.is_connected(_on_save_completed):
		SaveManager.save_completed.connect(_on_save_completed)
	if not SaveManager.load_completed.is_connected(_on_load_completed):
		SaveManager.load_completed.connect(_on_load_completed)
	# Переключаем на игровую музыку (P8/S2). stop_music + play_music для fade-смены.
	Audio.stop_music()
	var t: SceneTreeTimer = get_tree().create_timer(0.9)
	t.timeout.connect(func(): Audio.play_music("game"))
	var ui_scene: PackedScene = load("res://scenes/ui/phase_0_ui.tscn")
	if ui_scene == null:
		print("UI-сцена не найдена. Используется консольный режим.")
		return
	add_child(ui_scene.instantiate())


# Проход 20.2 / S5 — Задача 12: слушаем результаты сохранения/загрузки.
# Сбой логируется push_warning + тост через FeedbackLayer если доступен.
# Успех молчит — не спамим игроку при каждом автосейве.
func _on_save_completed(success: bool) -> void:
	if not success:
		push_warning("[SaveManager] save failed — данные не записаны на диск")
		# Попытка показать тост если FeedbackLayer доступен в дереве.
		var fl: Node = get_node_or_null("/root/FeedbackLayer")
		if fl != null and fl.has_method("push_toast"):
			fl.call("push_toast", "Ошибка сохранения — данные не записаны", "warning")


func _on_load_completed(success: bool) -> void:
	if not success:
		push_warning("[SaveManager] load failed — прогресс не восстановлен")


# Проход 7 / Этап 2 — главное меню при обычном старте (без dev-флагов).
# Инстанцирует MainMenu; при «Новая игра» удаляет меню и запускает _start_ui().
# При «Продолжить» (P8-S1) — load save, потом _start_ui() с уже восстановленным GameState.
# При «Выход» — quit.
# P9-S3: искусственный burst для проверки FeedbackLayer.
# Эмитит смену эры + крайние значения морали → показывает era-toast и morale-toast'ы.
func _inject_feedback_burst() -> void:
	# Эмит изменений HUD chips — phase_0_ui._pulse_chip срабатывает через существующие
	# signal handlers money_changed / reputation_changed / hype_changed / fanbase_changed.
	GameState.money_changed.emit(GameState.money + 5000.0)
	GameState.reputation_changed.emit(GameState.reputation + 5.0, 5.0, "feedback_burst")
	GameState.hype_changed.emit(GameState.hype + 10.0, 10.0, "feedback_burst")
	GameState.fanbase_changed.emit(GameState.fanbase + 250.0, 250.0, "feedback_burst")

	# Эра: сдвигаем в era_8bit чтобы FeedbackLayer._on_week_tick детектил смену.
	TimeManager.current_week = (1985 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	TimeManager.tick.emit(TimeManager.current_week)

	# Мораль: если есть команда — устанавливаем крайние значения и эмитим morale_changed.
	if GameState.team.size() >= 1:
		var emp_high: Employee = GameState.team[0]
		emp_high.morale = 92.0  # выше MORALE_HIGH_THRESHOLD=90
		GameState.morale_changed.emit(emp_high, 5.0, "feedback_burst_high")
	if GameState.team.size() >= 2:
		var emp_low: Employee = GameState.team[1]
		emp_low.morale = 18.0   # ниже MORALE_LOW_THRESHOLD=20
		GameState.morale_changed.emit(emp_low, -5.0, "feedback_burst_low")

	# Snapshot через 1с.
	var snap_path: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/studio/p9s3-feedback-burst.png"
	var t_snap: SceneTreeTimer = get_tree().create_timer(1.0)
	t_snap.timeout.connect(func():
		var img: Image = get_viewport().get_texture().get_image()
		img.save_png(snap_path)
		print("[P9S3] feedback-burst snapshot → ", snap_path))


func _start_main_menu() -> void:
	var menu_scene: PackedScene = load("res://scenes/ui/main_menu.tscn")
	if menu_scene == null:
		printerr("[main] main_menu.tscn не найдена — fallback в _start_ui()")
		_start_ui()
		return
	var menu: Node = menu_scene.instantiate()
	add_child(menu)
	# Фоновая музыка главного меню (P8/S2 звук).
	Audio.play_music("menu")
	(menu as MainMenu).new_game_pressed.connect(func():
		menu.queue_free()
		_start_new_game_flow())
	(menu as MainMenu).continue_pressed.connect(func():
		menu.queue_free()
		# Load before starting UI. SaveManager.load_from_file() rewrites
		# GameState/TimeManager and emits _changed signals that the UI
		# catches in _ready() (it subscribes to these signals on start).
		var ok: bool = SaveManager.load_from_file()
		if not ok:
			printerr("[main] load_from_file failed — starting new game")
		# P37-B3: tell phase_0_ui this session entered through a load, so a
		# save sitting mid-finale can show the recap bridge before the maze.
		if "session_loaded_save" in GameState:
			GameState.session_loaded_save = ok
		_start_ui())
	(menu as MainMenu).saves_pressed.connect(func():
		_open_saves_modal(menu))
	(menu as MainMenu).quit_pressed.connect(func():
		get_tree().quit())


# Opens SaveSlotsModal over the main menu. If player picks "Загрузить",
# removes the menu and starts the game with the restored save.
func _open_saves_modal(menu: Node) -> void:
	var modal_script: GDScript = load("res://scripts/ui/save_slots_modal.gd")
	if modal_script == null:
		printerr("[main] save_slots_modal.gd not found")
		return
	var modal: Control = modal_script.new() as Control
	menu.add_child(modal)
	modal.load_requested.connect(func():
		menu.queue_free()
		var ok: bool = SaveManager.load_from_file()
		if not ok:
			printerr("[main] load_from_file failed from saves modal — starting new game")
		# P37-B3: same recap-bridge signal as the main-menu Continue path.
		if "session_loaded_save" in GameState:
			GameState.session_loaded_save = ok
		_start_ui())


# P18B — Новая игра: Prologue → Studio Room.
# Если settings.show_prologue=false (игрок отключил) — сразу _start_ui().
func _start_new_game_flow() -> void:
	var settings: Dictionary = SettingsManager.load_settings()
	var show_prologue: bool = bool(settings.get("show_prologue", true))
	if not show_prologue:
		_start_ui()
		return
	var prologue_scene: PackedScene = load("res://scenes/screens/prologue.tscn")
	if prologue_scene == null:
		printerr("[main] prologue.tscn не найдена — fallback в _start_ui()")
		_start_ui()
		return
	Audio.stop_music()
	var prologue: Node = prologue_scene.instantiate()
	add_child(prologue)
	prologue.connect("prologue_completed", _on_prologue_completed)


# P18B — после Prologue: запускаем Studio Room с результатами.
func _on_prologue_completed(studio_name: String, _console_choice: String) -> void:
	# Сохраняем имя студии в GameState.
	GameState.studio_name = studio_name if studio_name.length() > 0 else "Безымянная студия"
	# console_choice зарезервирован для будущей механики — пока не используется.
	# Удаляем Prologue из дерева.
	var prologue_node: Node = null
	for ch in get_children():
		if ch.get_script() != null and String(ch.get_script().resource_path).ends_with("prologue.gd"):
			prologue_node = ch
			break
	if prologue_node != null:
		prologue_node.queue_free()
	# Стартуем игровой UI.
	_start_ui()


# P19 / Поток A — Debug-оверлей.
# Инстанцировать DebugOverlay и добавить в дерево как CanvasLayer-дочерний.
# Вызывается после установки GameState.debug_mode = true из _ready().
# Overlay всегда добавляется к main — видим поверх любой сцены.
# Ставит таймер 0.5с чтобы дать время _start_ui/_start_main_menu отработать.
func _schedule_debug_overlay() -> void:
	var t: SceneTreeTimer = get_tree().create_timer(0.5)
	t.timeout.connect(_attach_debug_overlay)


func _attach_debug_overlay() -> void:
	var overlay_scene: PackedScene = load("res://scenes/debug/debug_overlay.tscn")
	if overlay_scene == null:
		printerr("[main] debug_overlay.tscn не найдена")
		return
	var layer := CanvasLayer.new()
	layer.layer = 100  # поверх всего
	add_child(layer)
	var overlay: Control = overlay_scene.instantiate() as Control
	layer.add_child(overlay)
	# Сразу показываем overlay в debug-режиме.
	overlay.visible = true
	print("[P19] debug overlay attached — F12 для toggle")


# Pass 38 / Stream B — headless voice self-test.
#
# What it covers:
#   1. Narrator bus audit (volume / mute / send chain) — via NotificationInjector
#      which logs the chain at autoload _ready (so the audit lines appear
#      above the self-test summary).
#   2. Every voice_clip in Narrator.REACTION_MAP: file exists, loads, is an
#      AudioStream, length > 0. Empty clips (intentional silence beats like
#      end_architect_3) are counted as SKIP, not FAIL.
#   3. The four layer entry beats (LAYER_0_BLEEDING, LAYER_1_VOICE,
#      LAYER_2_BROKEN, LAYER_3_META) — mirrors FinaleManager._narrator_entry_key_for_layer
#      so the entry chain Anton hits on F5 is checked end-to-end.
#
# Headless-safe: no UI, no Audio.play_sfx, no SceneTree group lookups. Quits
# with exit code 0 (all OK or only SKIP) or 1 (any FAIL) so CI can gate on it.
func _run_p38_voice_self_test() -> void:
	print("[p38-selftest] ===== Pass 38 / Stream B — voice self-test =====")
	# --- Layer entry beats — mirrors FinaleManager._narrator_entry_key_for_layer.
	# Layers 1..3 own entry keys; LAYER_3_META is handled by meta_layer.gd not
	# by the entry key, but we check meta_returned here for parity.
	var entry_map: Dictionary = {
		"LAYER_0_BLEEDING (1)": "bleeding_1",
		"LAYER_1_VOICE (2)":    "read_meta_text",
		"LAYER_2_BROKEN (3)":   "noticed_swap",
		"LAYER_3_META (4)":     "meta_returned",
	}
	print("[p38-selftest] --- Layer entry beats ---")
	for layer_label in entry_map.keys():
		var key: String = String(entry_map[layer_label])
		if not Narrator.has_key(key):
			print("[p38-selftest] FAIL: %s entry '%s' missing from REACTION_MAP" % [layer_label, key])
			continue
		var entry: Dictionary = Narrator.REACTION_MAP[key]
		var clip: String = String(entry.get("voice_clip", ""))
		print("[p38-selftest] %s entry key=%s clip=%s" % [layer_label, key, clip if clip != "" else "(silent)"])
	# --- Full sweep over every voice_clip in REACTION_MAP. ---
	print("[p38-selftest] --- Full sweep (%d entries) ---" % Narrator.REACTION_MAP.size())
	var ok_count: int = 0
	var fail_count: int = 0
	var skip_count: int = 0
	var fail_keys: Array[String] = []
	for k in Narrator.REACTION_MAP.keys():
		var entry: Dictionary = Narrator.REACTION_MAP[k]
		var clip: String = String(entry.get("voice_clip", ""))
		if clip == "":
			# Intentional silence beat (e.g. end_architect_3 — the 15-20 s pause).
			print("[p38-selftest] SKIP key=%s reason=intentional_silence" % k)
			skip_count += 1
			continue
		var path: String = "res://assets/voice/%s.ogg" % clip
		if not ResourceLoader.exists(path):
			print("[p38-selftest] FAIL key=%s clip=%s reason=file_not_found (%s)" % [k, clip, path])
			fail_count += 1
			fail_keys.append(String(k))
			continue
		var stream: Resource = load(path)
		if stream == null:
			print("[p38-selftest] FAIL key=%s clip=%s reason=load_returned_null" % [k, clip])
			fail_count += 1
			fail_keys.append(String(k))
			continue
		if not (stream is AudioStream):
			print("[p38-selftest] FAIL key=%s clip=%s reason=not_an_AudioStream (class=%s)" % [k, clip, stream.get_class()])
			fail_count += 1
			fail_keys.append(String(k))
			continue
		var length_s: float = (stream as AudioStream).get_length()
		if length_s <= 0.0:
			print("[p38-selftest] FAIL key=%s clip=%s reason=zero_length" % [k, clip])
			fail_count += 1
			fail_keys.append(String(k))
			continue
		print("[p38-selftest] OK   key=%s clip=%s (%.2fs)" % [k, clip, length_s])
		ok_count += 1
	# --- Summary ---
	var total_with_clip: int = ok_count + fail_count
	print("[p38-selftest] ===== Summary: %d/%d OK, %d FAIL, %d SKIP (silent) =====" % [ok_count, total_with_clip, fail_count, skip_count])
	if fail_count > 0:
		print("[p38-selftest] Failed keys: %s" % str(fail_keys))
	# --- Bus chain reminder ---
	# NotificationInjector._audit_narrator_bus() already printed the bus state
	# at autoload _ready. Re-print the effective chain here for the summary view.
	var n_idx: int = AudioServer.get_bus_index("Narrator")
	if n_idx >= 0:
		print("[p38-selftest] Narrator bus: idx=%d mute=%s vol=%.1fdB send=%s" % [
			n_idx,
			str(AudioServer.is_bus_mute(n_idx)),
			AudioServer.get_bus_volume_db(n_idx),
			AudioServer.get_bus_send(n_idx),
		])
	else:
		print("[p38-selftest] WARNING: Narrator bus not registered")
	get_tree().quit(0 if fail_count == 0 else 1)
