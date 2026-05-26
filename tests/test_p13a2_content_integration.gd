extends Node

# Проход 13 / A2 — smoke-тест интеграции AntigravityContent в менеджеры.
# Запуск: Godot --headless --path . -- --p13a2-content-smoke
#
# Проверяет:
#   A) EventsManager.maybe_spawn_world_event — спавнит world-event в pending_events,
#      событие имеет маркер world_event:true, поля options/summary/deadline_week.
#      resolve() закрывает событие, эффект применяется (или «нарративный»).
#   B) CompetitorReleasesJournal — после year tick'а в журнал попадает 3-5 записей,
#      сигнал competitor_released эмитится, get_releases_for_year возвращает их.
#   C) CriticsManager.quote_for — для проекта возвращает непустую строку
#      (либо из data/critics.json, либо из AntigravityContent). Детерминированно:
#      повторный вызов с тем же score возвращает тот же текст.

var _failures: Array[String] = []
var _started: bool = false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if _started:
		return
	_started = true
	print("[p13a2-smoke] START")

	_complete_prologue()

	_check_world_event_spawn()
	_check_world_event_resolve()
	_check_competitor_journal()
	_check_critic_quote_basic()
	_check_critic_quote_deterministic()
	_check_critic_quote_distribution()

	_finish()


# --- A: World events ---

func _check_world_event_spawn() -> void:
	# Подготовка: чистим pending, обнуляем cooldowns.
	GameState.pending_events.clear()
	GameState.world_event_cooldowns.clear()
	GameState.last_world_event_week = -999
	GameState.events_rng.seed = 0xDEADBEEF
	# Гарантируем era_dawn — week=10 → year=1977 → era_dawn.
	TimeManager.current_week = 10
	# Принудительно спавним N раз — хоть один должен попасть.
	var spawned: int = 0
	for i in 50:
		var before: int = GameState.pending_events.size()
		EventsManager.maybe_spawn_world_event()
		if GameState.pending_events.size() > before:
			spawned += 1
		# Двигаем неделю, чтобы обновился gap.
		TimeManager.current_week += 7
	if spawned == 0:
		_fail("World events spawn: за 50 попыток ни один world-event не спавнился")
	else:
		print("[p13a2-smoke] World events spawn OK — %d за 50 попыток" % spawned)
	# Проверим маркер world_event=true на хотя бы одном.
	var found_marker: bool = false
	for ev in GameState.pending_events:
		if bool(ev.get("world_event", false)):
			found_marker = true
			# Проверим обязательные поля.
			if not ev.has("options") or (ev["options"] as Array).is_empty():
				_fail("world_event без options: %s" % ev.get("world_event_id", "?"))
			if not ev.has("deadline_week"):
				_fail("world_event без deadline_week: %s" % ev.get("world_event_id", "?"))
			if not ev.has("summary"):
				_fail("world_event без summary: %s" % ev.get("world_event_id", "?"))
			break
	if not found_marker:
		_fail("World events: маркер world_event=true не найден в pending")
	else:
		print("[p13a2-smoke] world_event marker + поля OK")


func _check_world_event_resolve() -> void:
	# Берём первый world-event из pending и резолвим.
	var target: Dictionary = {}
	for ev in GameState.pending_events:
		if bool(ev.get("world_event", false)):
			target = ev
			break
	if target.is_empty():
		_fail("World events resolve: pending пуст, не могу проверить resolve")
		return
	var ev_id: int = int(target.get("id", -1))
	var options: Array = target.get("options", [])
	if options.is_empty():
		_fail("World events resolve: options пуст")
		return
	var choice_key: String = String(options[0].get("key", "ignore"))
	var money_before: float = GameState.money
	var rep_before: float = GameState.reputation
	var ok: bool = EventsManager.resolve(ev_id, choice_key)
	if not ok:
		_fail("EventsManager.resolve(world_event, %s) вернул false" % choice_key)
		return
	# Проверим что событие ушло из pending.
	for ev in GameState.pending_events:
		if int(ev.get("id", -1)) == ev_id:
			_fail("World events resolve: событие осталось в pending после resolve")
			break
	# Проверим лог: должна быть запись event_resolved + world_event=true.
	var found_log: bool = false
	for log_entry in GameState.event_log:
		if String(log_entry.get("type", "")) == "event_resolved" and bool(log_entry.get("world_event", false)):
			found_log = true
			break
	if not found_log:
		_fail("World events resolve: лог event_resolved+world_event=true не найден")
	else:
		print("[p13a2-smoke] world_event resolve OK — money Δ=%.0f rep Δ=%.2f" % [GameState.money - money_before, GameState.reputation - rep_before])


# --- B: Competitor journal ---

func _check_competitor_journal() -> void:
	CompetitorReleasesJournal.reset()
	GameState.events_rng.seed = 0xCAFEBABE
	# Двигаем неделю до начала нового года: week=52 → year=1978.
	# Год должен инкрементироваться, _on_week_tick должен инжектнуть релизы.
	TimeManager.current_week = 51
	TimeManager.advance(1)  # week=52 → tick, year boundary
	# Должно быть 3-5 записей.
	var releases_1978: Array = CompetitorReleasesJournal.get_releases_for_year(1978)
	if releases_1978.size() < 3 or releases_1978.size() > 5:
		_fail("CompetitorJournal 1978: ожидаем 3-5 релизов, факт %d" % releases_1978.size())
	else:
		print("[p13a2-smoke] CompetitorJournal 1978 OK — %d релизов" % releases_1978.size())
	# Проверим что etalon поле существует (пустое валидно).
	for r in releases_1978:
		if not r is Dictionary:
			_fail("CompetitorJournal: запись не Dictionary")
			break
		if not r.has("etalon"):
			_fail("CompetitorJournal: запись %s не имеет поля etalon" % r.get("id", "?"))
			break
		if not r.has("_added_year") or int(r["_added_year"]) != 1978:
			_fail("CompetitorJournal: _added_year не выставлено корректно для %s" % r.get("id", "?"))
			break
	# Проверим API get_releases_for_era.
	var era_dawn_releases: Array = CompetitorReleasesJournal.get_releases_for_era("era_dawn")
	if era_dawn_releases.is_empty():
		_fail("CompetitorJournal era_dawn: пусто после инжекта 1978")
	else:
		print("[p13a2-smoke] CompetitorJournal era_dawn OK — %d записей" % era_dawn_releases.size())
	# Запустим ещё один year tick и проверим что общее число выросло.
	var size_before: int = CompetitorReleasesJournal.size()
	# Week=52 уже сделан. Идём на 53..104 (год 1979).
	TimeManager.current_week = 103
	TimeManager.advance(1)  # week=104 → year=1979 → новый инжект.
	var size_after: int = CompetitorReleasesJournal.size()
	if size_after <= size_before:
		_fail("CompetitorJournal: после второго year tick'а размер не вырос (%d → %d)" % [size_before, size_after])
	else:
		print("[p13a2-smoke] CompetitorJournal year+1 OK — %d → %d" % [size_before, size_after])


# --- C: Critic quotes ---

func _check_critic_quote_basic() -> void:
	# Создаём фейковый Project для evaluate.
	var p: Project = _make_fake_project("Тестовая игра", "rpg", "fantasy", "home_pc")
	# Перебираем критиков, для каждого score=60 (good bucket).
	CriticsManager.ensure_generated()
	if GameState.critics.is_empty():
		_fail("CriticsManager.ensure_generated: critics пуст")
		return
	for critic in GameState.critics:
		var critic_id: String = String(critic.id)
		var q: String = CriticsManager.quote_for(critic_id, p, 60)
		if q == "":
			_fail("CriticsManager.quote_for(%s, score=60): пустая строка" % critic_id)
		else:
			print("[p13a2-smoke] quote_for(%s, score=60) OK — '%s...'" % [critic_id, q.substr(0, 60)])


func _check_critic_quote_deterministic() -> void:
	# Тот же критик + тот же проект + тот же score → тот же текст.
	var p: Project = _make_fake_project("Стабильный", "puzzle", "mystery", "home_pc")
	var q1: String = CriticsManager.quote_for("critic_a", p, 75)
	var q2: String = CriticsManager.quote_for("critic_a", p, 75)
	if q1 != q2:
		_fail("CriticsManager.quote_for: не детерминированна — два вызова дали разные результаты")
	else:
		print("[p13a2-smoke] quote_for детерминированно OK")


func _check_critic_quote_distribution() -> void:
	# Проверка: при 20 случайных проектах с разными score часть цитат должна
	# прийти из AntigravityContent (содержит характерные слова типа «крем»/«мейнфрейм»).
	# Это эвристика — если 0 раз из Antigravity, шанс должен быть 50% → крайне маловероятно.
	# Подсчёт ведём по длине: AntigravityContent рецензии в era_dawn заметно длиннее
	# data/critics.json фраз; используем порог 100 символов.
	var antigravity_picked: int = 0
	var datafile_picked: int = 0
	for i in 20:
		var p: Project = _make_fake_project("Тест %d" % i, "rpg", "fantasy", "home_pc")
		var q: String = CriticsManager.quote_for("critic_a", p, 75)
		if q.length() > 100:
			antigravity_picked += 1
		else:
			datafile_picked += 1
	print("[p13a2-smoke] quote distribution: antigravity=%d datafile=%d" % [antigravity_picked, datafile_picked])
	if antigravity_picked == 0:
		_fail("quote_for: ни одна цитата не пришла из AntigravityContent за 20 попыток (ожидаемо ~50%)")


# --- helpers ---

func _make_fake_project(title: String, genre: String, theme: String, console: String) -> Project:
	var focus: Dictionary = {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25}
	var p: Project = Project.new(title, genre, theme, console, 0, focus, "")
	# Заполняем quality — для тестов quote_for сам score передаётся параметром,
	# но если какой-то путь обращается к quality (например, factor_blurbs) — пусть
	# будут средние значения.
	p.quality = {"design": 50.0, "code": 50.0, "art": 50.0, "sound": 50.0}
	return p


func _complete_prologue() -> void:
	var safe: Dictionary = {"morning": "observe", "idea": "silent", "witness": "deliver", "departure": "clean"}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))


func _finish() -> void:
	if _failures.is_empty():
		print("[p13a2-smoke] OK — все проверки прошли")
		get_tree().quit(0)
	else:
		print("[p13a2-smoke] FAIL — %d ошибок:" % _failures.size())
		for f in _failures:
			print("  FAIL: %s" % f)
		get_tree().quit(1)


func _fail(msg: String) -> void:
	push_error("[p13a2-smoke] FAIL: %s" % msg)
	_failures.append(msg)
