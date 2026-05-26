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
#   -- --p16d-glitch [era]      — Проход 16 / D: smoke эпохальных glitch-эффектов.
#   -- --p17b-browser           — Проход 17 / B: UI-снимок Games Browser (1000+ карточек),
#                                  snapshot → studio/p17b-games-browser.png.
#   -- --p17c-editions          — Проход 17 / C: UI-снимок EditionsModal (4 карточки),
#                                  snapshot → studio/p17c-editions.png.
#   -- --p17a-market-smoke      — Проход 17 / A: smoke sequel fatigue тиерный,
#                                  publisher contracts, sparkline backend (через test_loop.gd).
#                                  Headless без era: проверка логики (bug_count/severity/сигналы).
#                                  Графический с era (8bit|16bit|cd|online|modern|future):
#                                  триггерит эффект severity=0.7 + snapshot → studio/p16d-glitch-<era>.png.
# Двойное тире — стандартный разделитель Godot: всё после `--` идёт в user args.


func _ready() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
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

	# P9-S3: --p9s3-feedback-burst — dev-флаг для проверки FeedbackLayer.
	# Skip prologue → искусственно эмит changes на каждом chip → показывает
	# era-toast + morale-milestone toast'ы. Snapshot после 2.5с.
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


# Проход 3 / Этап 3 — dev-инжектор смены эпохи для снимков 8-бит и 16-бит.
# Сдвигает TimeManager.current_week до целевого года (середина эпохи, чтобы не
# зависеть от граничных значений) и эмитит tick — StudioRoom._on_week_tick детектит
# смену era_id через EraManager.current_era() и запускает cross-fade на новый
# overlay. Используется только PO для снимков; не идёт в release-билд.
# Mapping (TimeManager.START_YEAR = 1977, WEEKS_PER_YEAR = 52):
#   "8bit"  → 1985 → week = (1985-1977)*52 = 416 (era_8bit: 1983-1988)
#   "16bit" → 1992 → week = (1992-1977)*52 = 780 (era_16bit: 1989-1995)
func _inject_era(era_key: String) -> void:
	var target_week: int = -1
	match era_key:
		"8bit", "era_8bit":
			target_week = (1985 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		"16bit", "era_16bit":
			target_week = (1992 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		"dawn", "era_dawn":
			target_week = (1977 - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
		_:
			printerr("[main] --era: неизвестный ключ '%s' (ожидается 8bit | 16bit | dawn)" % era_key)
			return
	# Прямое присваивание + эмит tick — StudioRoom детектит смену эры через _on_week_tick.
	# Чтобы симуляция не «улетела» по 8 лет за кадр (payroll, events и т.д.) —
	# ставим скорость в 0 до конца сессии. Это dev-инжектор для снимков, не gameplay.
	TimeManager.pause()
	TimeManager.current_week = target_week
	TimeManager.tick.emit(target_week)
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
	# Переключаем на игровую музыку (P8/S2). stop_music + play_music для fade-смены.
	Audio.stop_music()
	var t: SceneTreeTimer = get_tree().create_timer(0.9)
	t.timeout.connect(func(): Audio.play_music("game"))
	var ui_scene: PackedScene = load("res://scenes/ui/phase_0_ui.tscn")
	if ui_scene == null:
		print("UI-сцена не найдена. Используется консольный режим.")
		return
	add_child(ui_scene.instantiate())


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
		_start_ui())
	(menu as MainMenu).continue_pressed.connect(func():
		menu.queue_free()
		# Грузим перед стартом UI. SaveManager.load_from_file() переписывает
		# GameState/TimeManager и эмитит финальные _changed-сигналы, которые
		# UI поймает уже на старте _ready (он подписан на эти сигналы).
		var ok: bool = SaveManager.load_from_file()
		if not ok:
			printerr("[main] load_from_file failed — старт новой игры")
		_start_ui())
	(menu as MainMenu).quit_pressed.connect(func():
		get_tree().quit())
