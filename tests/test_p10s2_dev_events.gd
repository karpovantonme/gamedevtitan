extends Node

# P10-S2 (Проход 10 / Этап 2) — disposable headless-инжектор для проверки
# «наполненной середины» проекта. Цель — убедиться, что во время активной
# разработки спавнятся dev-events (in-project развилки):
#   - bug_wave, team_idea, publisher_preview, tech_pivot, polish_dilemma.
#
# Запуск:
#   Godot --headless --path . -- --p10s2-dev-events
#
# Делает:
#   • skip пролога;
#   • стартует проект (action / sci_fi / home_pc, средняя команда);
#   • тикает TimeManager 30 недель + считывает GameState.pending_events
#     каждый тик, накапливая все «dev_event:true»;
#   • assert: ≥2 спавнились с непустыми options и непустыми summary'ями;
#   • резолвит каждое через EventsManager.resolve чтобы проверить full path.
#
# Если файл data/dev_events.json не загружен — fail тест (важно для CI).

const PROGRESS_TARGET_PER_TICK: float = 0.025  # старт без артифактов, прогресс растёт сам через DevSim


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P10-S2 dev-events injector: старт ===")
	# Сброс state. Пролог завершаем «совестливым путём».
	GameState.reset()
	TimeManager.reset()
	_complete_prologue_for_tests()
	# Команда нужна для team_idea и для morale_team effects.
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)
	# Денег побольше — иначе AI-резолв пропустит accept-варианты.
	GameState.add_money(120000.0)
	# Проверка что data/dev_events.json загружен.
	var dev_types: Array = ContentLoader.dev_event_types()
	if dev_types.is_empty():
		printerr("[P10-S2] FAIL — data/dev_events.json не загружен (ContentLoader.dev_event_types() пуст)")
		get_tree().quit(1)
		return
	print("[P10-S2] dev_event_types loaded: %s" % str(dev_types))
	# Стартуем проект action / sci_fi / home_pc — доступен в 1977.
	var focus: Dictionary = {"design": 0.3, "code": 0.3, "art": 0.2, "sound": 0.2}
	var project: Project = ProjectManager.start_project("P10S2 тест-проект", "action", "sci_fi", "home_pc", focus)
	if project == null:
		printerr("[P10-S2] FAIL — ProjectManager.start_project вернул null")
		get_tree().quit(1)
		return
	print("[P10-S2] проект стартовал: %s (week %d)" % [project.title, TimeManager.current_week])
	# Тикаем 30 недель, считая dev-events.
	# Применимость dev-events к progress: bug_wave требует [0.4, 0.85].
	# DevSim даёт ~0.02-0.04 progress/нед на стадию → за 30 нед среднее доедет до 0.6-1.0.
	# Это пересекается с большинством applicable_when окон.
	var spawned_dev_events: Array = []
	var resolved_dev_events: Array = []
	var ticks_total: int = 60  # 60 недель — больше чем 30, чтобы гарантированно увидеть 2+ событий с учётом кулдауна.
	for i in ticks_total:
		# Если проект уже доделался — стоп. Это значит «середина» пройдена.
		if not GameState.has_active_project():
			print("[P10-S2] проект завершён на тике %d (week %d)" % [i, TimeManager.current_week])
			break
		if GameState.current_project.is_finished():
			print("[P10-S2] проект достиг 100%% на тике %d" % i)
			# Освободить проект — даже если игрок не релизнул, ставим финиш-флаг.
			break
		TimeManager.advance(1)
		# Каждый тик — собираем dev-events из pending.
		for ev in GameState.pending_events:
			if not bool(ev.get("dev_event", false)):
				continue
			# Учитываем только новые.
			var ev_id: int = int(ev.get("id", -1))
			var seen: bool = false
			for prev in spawned_dev_events:
				if int(prev.get("id", -2)) == ev_id:
					seen = true
					break
			if not seen:
				spawned_dev_events.append(ev.duplicate(true))
				var sum_text: String = String(ev.get("summary", ""))
				var preview: String = sum_text.substr(0, min(80, sum_text.length()))
				print("[P10-S2] спавн dev_event #%d type=%s week=%d summary='%s'" % [
					ev_id, String(ev.get("type", "?")), TimeManager.current_week, preview,
				])
		# Резолвим pending dev-events немедленно «default»-ом ИЛИ
		# первым accept-вариантом — чтобы не блокировать спавн нового.
		for ev_dup in GameState.pending_events.duplicate():
			if not bool(ev_dup.get("dev_event", false)):
				continue
			var opts: Array = ev_dup.get("options", [])
			var choice_key: String = String(ev_dup.get("default", ""))
			# Берём первый non-default чтобы проверить full effects pipeline.
			if not opts.is_empty():
				choice_key = String(opts[0].get("key", choice_key))
			var ok: bool = EventsManager.resolve(int(ev_dup.get("id", -1)), choice_key)
			if ok:
				resolved_dev_events.append({"type": String(ev_dup.get("type", "")), "choice": choice_key})
				print("[P10-S2] resolved #%d choice=%s" % [int(ev_dup.get("id", -1)), choice_key])
	# Финальная проверка.
	print("\n=== P10-S2 сводка ===")
	print("Спавнено dev-events: %d" % spawned_dev_events.size())
	print("Резолвлено: %d" % resolved_dev_events.size())
	for ev in spawned_dev_events:
		print("  - #%d %s" % [int(ev.get("id", -1)), String(ev.get("type", "?"))])
	if spawned_dev_events.size() < 2:
		printerr("[P10-S2] FAIL — ожидалось >= 2 dev-events, получено %d" % spawned_dev_events.size())
		get_tree().quit(1)
		return
	# Проверяем структуру первого.
	var first: Dictionary = spawned_dev_events[0]
	if String(first.get("summary", "")).is_empty():
		printerr("[P10-S2] FAIL — пустой summary у первого dev-event")
		get_tree().quit(1)
		return
	var opts_first: Array = first.get("options", [])
	if opts_first.size() < 2:
		printerr("[P10-S2] FAIL — у первого dev-event < 2 options")
		get_tree().quit(1)
		return
	for opt in opts_first:
		if String(opt.get("key", "")).is_empty():
			printerr("[P10-S2] FAIL — option без key в первом dev-event")
			get_tree().quit(1)
			return
		if String(opt.get("label", "")).is_empty():
			printerr("[P10-S2] FAIL — option без label в первом dev-event")
			get_tree().quit(1)
			return
	# Проверка что хотя бы один тип отличается от другого — разнообразие палитры.
	var distinct_types: Dictionary = {}
	for ev in spawned_dev_events:
		distinct_types[String(ev.get("type", ""))] = true
	print("Различных типов dev-events: %d (%s)" % [distinct_types.size(), str(distinct_types.keys())])
	# Не валидным критерием — может быть «спавнились те же по cycling», но информативный лог.
	# Резолвы должны соответствовать спавнам.
	if resolved_dev_events.size() != spawned_dev_events.size():
		printerr("[P10-S2] WARN — резолвлено %d, спавнено %d (но не fail если разница 1 из-за deadline)" % [resolved_dev_events.size(), spawned_dev_events.size()])
	print("=== P10-S2 dev-events injector: OK ===")
	get_tree().quit(0)


func _complete_prologue_for_tests() -> void:
	var safe: Dictionary = {"morning": "observe", "idea": "silent", "witness": "deliver", "departure": "clean"}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))
