extends Node

# Entry point. Маршрутизирует запуск по аргументам командной строки.
#   (без аргументов)            — UI-режим.
#   -- --test                   — smoke-тест полного цикла (tests/test_loop.gd).
#   -- --sim                    — реалистичный прогон одной партии (sim/headless_run.gd).
#   -- --sweep                  — прогон балансной матрицы по seed'ам (sim/balance_sweep.gd).
#   -- --p8-smoke               — UI-режим + инжекции эндгейма/финала (test_p8_ui_smoke.gd).
#   -- --snapshot [delay] [path]
#                               — Проход 2 / Этап 0. Через `delay` секунд после старта
#                                  сохраняет PNG-снимок в `path`. См. scripts/core/snapshot.gd.
#                                  Хоткей F12 — снимок в любой момент.
#   -- --snapshot-quit          — после --snapshot выходит из игры (CI-style захват).
#   -- --skip-prologue          — dev flag: пропускает пролог программно.
#                                  Удобно для снимков основного UI без 60с автопрогона.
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
	_start_ui()
	# Проход 2 / Этап 1 — dev flag для быстрых итераций по снимкам
	# основного UI (см. scripts/core/snapshot.gd + бриф P2).
	if "--skip-prologue" in user_args:
		# Через таймер 0с (= следующий кадр), чтобы UI _ready отработал
		# и подписался на сигналы раньше чем мы их эмиттим.
		var t: SceneTreeTimer = get_tree().create_timer(0.0)
		t.timeout.connect(func():
			PrologueManager.force_complete()
			# Минуем recap-сцену и bg-fade — сразу в main UI.
			GameState.dev_skip_to_main_ui.emit())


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
	var ui_scene: PackedScene = load("res://scenes/ui/phase_0_ui.tscn")
	if ui_scene == null:
		print("UI-сцена не найдена. Используется консольный режим.")
		return
	add_child(ui_scene.instantiate())
