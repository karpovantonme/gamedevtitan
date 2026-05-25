extends Node

# P2-S4 (Проход 2 / Этап 4) — disposable injector для скриншот-проверки
# release_modal без полного прогона партии.
#
# Запуск:
#   Godot --path . -- --p2s4-release-modal
#
# Делает: skip prologue → создаёт Project + ReleasedGame с осмысленными
# значениями → инжектит phase_0_ui._show_release_modal → ждёт 3.5с до
# полного reveal → сохраняет /tmp/p2s4-release-modal.png → quit(0).
#
# Это dev-tool, не входит в обычный CI. После закрытия P2-S4 можно удалить
# или оставить как reference для будущих UI-снимков.

const SNAPSHOT_PATH: String = "/tmp/p2s4-release-modal.png"
const REVEAL_TOTAL_S: float = 3.8  # 3.4 reveal + 0.4 запас на close button alpha
const PRE_INJECT_WAIT: float = 1.2  # дать UI собраться + скипнуть пролог


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P2-S4 release modal injector: старт ===")
	await _wait(0.4)
	# Пропустить пролог через готовый API (как в test_p8_ui_smoke).
	if GameState.prologue_state == "in_progress":
		print("[P2-S4] force_complete prologue")
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(PRE_INJECT_WAIT)
	# Соберём осмысленный project + released_game.
	var project := Project.new(
		"Космическая Карамель",  # title
		"adventure",              # genre — даст «любит/не любит» bias в press cover
		"sci_fi",                 # theme — Проход 7 Этап 1: корректный id (не «space»)
		"home_pc",                # console — Проход 7 Этап 1: корректный id (был «atari_st»)
		1,                        # week_started
		{"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1},
		""                        # new IP
	)
	# Заполним progress=1 для всех стадий, чтобы is_finished()=true.
	for s in Project.STAGES:
		project.progress[s] = 1.0
		project.quality[s] = 60.0
	# ReleasedGame с rating=71 (mustard зона — sparkline станет mustard).
	var rg := ReleasedGame.new(
		project.title,
		project.genre_id,
		project.theme_id,
		project.console_id,
		71,         # rating
		18940.0,    # revenue $
		47          # week_released
	)
	rg.sales_units = 47350
	# Effects-Dictionary — те же ключи что emит phase_0_ui после релиза.
	var effects: Dictionary = {
		"rep_delta": 12.0,
		"fan_delta": 150.0,
		"hype_at_release": 38.0,
		"prestige_delta": 2.0,
	}
	# Найдём активный phase_0_ui — он в корневой scene.
	var ui: Node = _find_phase_0_ui()
	if ui == null:
		printerr("[P2-S4] phase_0_ui не найден — abort")
		get_tree().quit(1)
		return
	# Дёрнем _show_release_modal — это публичная (Internal) точка входа.
	# В phase_0_ui.gd это func _show_release_modal(rg, project, effects).
	if not ui.has_method("_show_release_modal"):
		printerr("[P2-S4] phase_0_ui не имеет _show_release_modal — abort")
		get_tree().quit(1)
		return
	print("[P2-S4] инжект release_modal: rating=71 копий=47350 доход=$18940")
	ui.call("_show_release_modal", rg, project, effects)
	# Ждём полный reveal (3.4с + запас).
	await _wait(REVEAL_TOTAL_S)
	# Снимаем PNG через тот же путь что Snapshot autoload.
	_take_snapshot(SNAPSHOT_PATH)
	await _wait(0.3)
	print("=== P2-S4 release modal injector: OK ===")
	get_tree().quit(0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _find_phase_0_ui() -> Node:
	# phase_0_ui — instance scene phase_0_ui.tscn, добавляется в root через main.gd.
	var root: Window = get_tree().root
	for child in root.get_children():
		# Класс phase_0_ui — extends Control. Ищем по наличию метода.
		if child.has_method("_show_release_modal"):
			return child
		# Глубже один уровень — на случай wrapper'а.
		for grandchild in child.get_children():
			if grandchild.has_method("_show_release_modal"):
				return grandchild
	return null


func _take_snapshot(path: String) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[P2-S4] no viewport")
		return
	var tex: ViewportTexture = vp.get_texture()
	if tex == null:
		printerr("[P2-S4] no viewport texture")
		return
	var img: Image = tex.get_image()
	if img == null:
		printerr("[P2-S4] get_image() returned null")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P2-S4] save_png failed err=%d path=%s" % [err, path])
		return
	print("[P2-S4] snapshot saved → %s (size %dx%d)" % [path, img.get_width(), img.get_height()])
