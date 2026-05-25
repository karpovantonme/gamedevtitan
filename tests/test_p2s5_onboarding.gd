extends Node

# Проход 2 / Этап 5 (Артдир) — disposable injector для скриншот-проверки
# онбординг-блоков:
#   1) Tier 0 setup-drawer — pickers с 3 жанрами / 3 темами / 1 консолью, нет НАЙМ.
#   2) Релиз → Game Report появляется в правой ленте, проверяем что card живая.
#   3) Tier 1 setup-drawer — pickers с 10/10 + НАЙМ-секция, кнопка РАЗВИТИЕ в HUD.
#
# Запуск:
#   Godot --path . -- --p2s5-onboarding
# Делает 3 снимка → quit(0).

const SNAP_TIER0: String = "/tmp/gdt-p2s5-tier0.png"
const SNAP_REPORT: String = "/tmp/gdt-p2s5-game-report.png"
const SNAP_TIER1: String = "/tmp/gdt-p2s5-tier1.png"
const SNAP_TIER2: String = "/tmp/gdt-p2s5-tier2.png"


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P2-S5 onboarding injector: старт ===")
	await _wait(0.4)
	# Пропустить пролог.
	if GameState.prologue_state == "in_progress":
		print("[P2-S5] force_complete prologue")
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(1.2)
	var ui: Node = _find_phase_0_ui()
	if ui == null:
		printerr("[P2-S5] phase_0_ui не найден — abort")
		get_tree().quit(1)
		return

	# --- 1) TIER 0: открываем setup-drawer и снимаем ---
	print("[P2-S5] TIER 0 verify: genres_open=%s themes_open=%s hiring_open=%s" % [
		str(GameState.tutorial_genres_open),
		str(GameState.tutorial_themes_open),
		str(GameState.tutorial_hiring_open),
	])
	var visible_genres: Array = ui.call("_visible_genre_ids")
	var visible_themes: Array = ui.call("_visible_theme_ids")
	var visible_consoles: Array = ui.call("_visible_console_ids")
	print("[P2-S5] TIER 0 visible genres count=%d (expect 3)" % visible_genres.size())
	print("[P2-S5] TIER 0 visible themes count=%d (expect 3)" % visible_themes.size())
	print("[P2-S5] TIER 0 visible consoles count=%d (expect 1)" % visible_consoles.size())
	# Откроем setup-drawer.
	ui.call("_on_setup_drawer_toggle")
	await _wait(0.4)
	_take_snapshot(SNAP_TIER0)

	# --- 2) Симулируем первый релиз → Game Report ---
	# Закрываем setup-drawer.
	ui.call("_on_setup_drawer_toggle")
	await _wait(0.4)
	# Создаём fake released_game с rating=55 (средне — даст что попробовать).
	var project := Project.new("Тестовый проект", "rpg", "fantasy", "home_pc")
	# Заполним прогресс на 1.0 чтобы выглядело как finished.
	for s in Project.STAGES:
		project.progress[s] = 1.0
		project.quality[s] = 50.0
	var rg := ReleasedGame.new(
		project.title,
		project.genre_id,
		project.theme_id,
		project.console_id,
		55,        # rating — попадает в категорию «что попробовать»
		15000.0,
		20
	)
	GameState.released_games.append(rg)
	# Дёрнем функцию report'а напрямую — без полного release-flow.
	if ui.has_method("_show_game_report"):
		ui.call("_show_game_report", rg)
		await _wait(1.0)
		# Проверим что game_report_panel_card существует.
		var card_exists: bool = ui.get("_game_report_panel_card") != null
		print("[P2-S5] game_report card exists after _show_game_report: %s" % str(card_exists))
		_take_snapshot(SNAP_REPORT)
	else:
		printerr("[P2-S5] _show_game_report not found on phase_0_ui")

	# --- 3) Симулируем Tier 1 (после 1-го релиза unlocks) ---
	GameState.tutorial_genres_open = true
	GameState.tutorial_themes_open = true
	GameState.tutorial_hiring_open = true
	GameState.tutorial_upgrades_open = true
	# Refresh UI.
	ui.call("_refresh_tutorial_unlocks")
	ui.call("_fill_choices")
	visible_genres = ui.call("_visible_genre_ids")
	visible_themes = ui.call("_visible_theme_ids")
	print("[P2-S5] TIER 1 visible genres count=%d (expect 10)" % visible_genres.size())
	print("[P2-S5] TIER 1 visible themes count=%d (expect 10)" % visible_themes.size())
	# Откроем setup-drawer заново.
	ui.call("_on_setup_drawer_toggle")
	await _wait(0.5)
	_take_snapshot(SNAP_TIER1)
	# --- 4) Симулируем Tier 2 (после 3-го релиза — открывается «свой выбор») ---
	GameState.tutorial_custom_focus_open = true
	ui.call("_refresh_tutorial_unlocks")
	await _wait(0.3)
	_take_snapshot(SNAP_TIER2)
	await _wait(0.3)
	print("=== P2-S5 onboarding injector: OK ===")
	get_tree().quit(0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _find_phase_0_ui() -> Node:
	var root: Window = get_tree().root
	for child in root.get_children():
		if child.has_method("_show_release_modal"):
			return child
		for grandchild in child.get_children():
			if grandchild.has_method("_show_release_modal"):
				return grandchild
	return null


func _take_snapshot(path: String) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[P2-S5] no viewport")
		return
	var tex: ViewportTexture = vp.get_texture()
	if tex == null:
		printerr("[P2-S5] no viewport texture")
		return
	var img: Image = tex.get_image()
	if img == null:
		printerr("[P2-S5] get_image() returned null")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P2-S5] save_png failed err=%d path=%s" % [err, path])
		return
	print("[P2-S5] snapshot saved → %s (size %dx%d)" % [path, img.get_width(), img.get_height()])
