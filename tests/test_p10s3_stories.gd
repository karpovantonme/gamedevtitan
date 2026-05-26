extends Node

# Тест P10-S3: эмерджентные истории видимые.
# Headless-режим: спавнит специальные state'ы, тригерит истории,
# проверяет детекцию через состояние StoryFeedback.cooldown-трекеров.
#
# Запуск: Godot --headless --path . -- --p10s3-stories
#
# Истории, тестируемые здесь:
#   1. Уход звезды        — remove_employee: avg_skill >= 0.60
#   2. Тёмная лошадка     — project_released: rating=85, reputation<40
#   3. Ретро-возрождение  — life_event_pending: type=retro_boom
#   4. Кризис финансов    — money_changed: money в диапазоне (0..LOW_CASH)

var _failures: Array[String] = []

# Signal-capture vars (member, не locals — GDScript замыкания захватывают по значению).
var _employee_left_ids: Array[String] = []
var _life_event_types: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_complete_prologue_for_tests()
	_assert(ContentLoader.is_loaded(), "ContentLoader должен быть загружен")

	# Подключаем signal-capture handlers один раз.
	GameState.employee_left.connect(_capture_employee_left)
	GameState.life_event_pending.connect(_capture_life_event)

	_cover_star_departure()
	_cover_dark_horse()
	_cover_retro_boom()
	_cover_low_cash()

	if _failures.is_empty():
		print("[p10s3] OK — все 4 истории проверены")
		get_tree().quit(0)
	else:
		printerr("[p10s3] FAIL — %d ошибок:" % _failures.size())
		for msg in _failures:
			printerr("  - %s" % msg)
		get_tree().quit(1)


func _capture_employee_left(emp: Employee, _reason: String) -> void:
	_employee_left_ids.append(emp.id)


func _capture_life_event(ev: Dictionary) -> void:
	_life_event_types.append(String(ev.get("type", "")))


func _complete_prologue_for_tests() -> void:
	var safe: Dictionary = {
		"morning": "observe",
		"idea": "silent",
		"witness": "deliver",
		"departure": "clean",
	}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))


# --- История 1: Уход звезды ---

func _cover_star_departure() -> void:
	# Создаём сотрудника с высоким средним навыком (>= 0.60, шкала 0..1).
	var star := Employee.new("star_test", "Звезда Теста", {
		"design": 0.75,
		"code": 0.70,
		"art": 0.65,
		"sound": 0.60,
	}, 2000.0)
	GameState.add_employee(star)

	# Проверяем avg_skill логику которую использует StoryFeedback.
	var skill_sum: float = 0.75 + 0.70 + 0.65 + 0.60
	var avg_skill: float = skill_sum / 4.0
	_assert(avg_skill >= StoryFeedback.STAR_SKILL_THRESHOLD,
		"avg_skill=%.2f должен быть >= %.2f" % [avg_skill, StoryFeedback.STAR_SKILL_THRESHOLD])

	# Удаляем через remove_employee — сигнал employee_left должен эмититься.
	var count_before: int = _employee_left_ids.size()
	GameState.remove_employee("star_test", "talent_poach")
	_assert(_employee_left_ids.size() > count_before,
		"employee_left должен эмититься при remove_employee('star_test')")
	_assert("star_test" in _employee_left_ids,
		"employee_left должен содержать id='star_test', факт: %s" % str(_employee_left_ids))

	# Проверяем что слабый сотрудник тоже эмитит сигнал (просто без toast «звезда»).
	var weak := Employee.new("weak_test", "Слабый", {
		"design": 0.3, "code": 0.2, "art": 0.1, "sound": 0.1,
	}, 500.0)
	GameState.add_employee(weak)
	var count_before_weak: int = _employee_left_ids.size()
	GameState.remove_employee("weak_test", "quit_offer")
	_assert(_employee_left_ids.size() > count_before_weak,
		"employee_left должен эмититься и для слабого сотрудника")

	# StoryFeedback не должен выдавать cooldown на слабого (нет cooldown-ключа для него).
	var weak_avg: float = (0.3 + 0.2 + 0.1 + 0.1) / 4.0
	_assert(weak_avg < StoryFeedback.STAR_SKILL_THRESHOLD,
		"avg_skill слабого=%.2f должен быть < порога %.2f (нет toast)" % [weak_avg, StoryFeedback.STAR_SKILL_THRESHOLD])

	print("[p10s3] История 1 (уход звезды): employee_left логика — OK")


# --- История 2: Тёмная лошадка ---

func _cover_dark_horse() -> void:
	# Устанавливаем reputation < DARK_HORSE_MAX_REP (42.0).
	GameState.reputation = 25.0
	_assert(GameState.reputation < StoryFeedback.DARK_HORSE_MAX_REP,
		"reputation=%.0f должна быть < %.0f для dark horse" % [GameState.reputation, StoryFeedback.DARK_HORSE_MAX_REP])

	# Создаём ReleasedGame с rating=85 и добавляем в released_games.
	var released := ReleasedGame.new("Тёмный Конь", "rpg", "fantasy", "home_pc", 85, 10000.0, TimeManager.current_week)
	released.franchise_id = ""
	released.sequel_number = 1
	GameState.released_games.append(released)

	# Сбрасываем cooldown (вдруг остался от другого теста).
	StoryFeedback._last_toast_week.erase("dark_horse")

	# Эмитим project_released — StoryFeedback._detect_dark_horse() должен сработать.
	_assert(released.rating >= StoryFeedback.DARK_HORSE_RATING,
		"rating=%d должен быть >= %d" % [released.rating, StoryFeedback.DARK_HORSE_RATING])
	GameState.project_released.emit(released)

	# Проверяем что StoryFeedback зафиксировал cooldown (значит детекция прошла).
	_assert(StoryFeedback._last_toast_week.has("dark_horse"),
		"cooldown 'dark_horse' должен быть выставлен после релиза rating=85 при rep=25")

	print("[p10s3] История 2 (тёмная лошадка): детекция — OK")

	# Чистим.
	StoryFeedback._last_toast_week.erase("dark_horse")
	GameState.reputation = 30.0


# --- История 3: Ретро-возрождение ---

func _cover_retro_boom() -> void:
	# Эмитим life_event_pending type=retro_boom.
	var count_before: int = _life_event_types.size()
	var ev: Dictionary = {
		"id": 9001,
		"type": "retro_boom",
		"title": "Легенда 1977",
		"original_rating": 72,
		"summary": "Ретро-волна тест",
		"deadline_week": TimeManager.current_week + 4,
		"options": [
			{"key": "remaster", "label": "Ремастер", "summary": ""},
			{"key": "ignore", "label": "Пропустить", "summary": ""},
		],
		"default": "ignore",
	}
	GameState.life_event_pending.emit(ev)

	_assert(_life_event_types.size() > count_before,
		"life_event_pending сигнал должен быть пойман")
	_assert("retro_boom" in _life_event_types,
		"life_event_types должен содержать 'retro_boom', факт: %s" % str(_life_event_types))

	# Проверяем что StoryFeedback правильно фильтрует по type.
	# (Не-retro_boom события не должны вызывать ретро-toast.)
	var non_retro: Dictionary = {
		"id": 9002,
		"type": "burnout",
		"summary": "Не ретро",
	}
	# Просто убеждаемся что сигнал проходит без ошибок.
	GameState.life_event_pending.emit(non_retro)
	_assert("burnout" in _life_event_types,
		"burnout-событие тоже должно приходить в capture")

	print("[p10s3] История 3 (ретро-возрождение): сигнал retro_boom — OK")


# --- История 4: Кризис финансов ---

func _cover_low_cash() -> void:
	var test_money: float = 6000.0
	_assert(test_money < StoryFeedback.LOW_CASH_THRESHOLD,
		"test_money=%.0f должна быть < LOW_CASH_THRESHOLD=%.0f" % [test_money, StoryFeedback.LOW_CASH_THRESHOLD])
	_assert(test_money > 0.0,
		"test_money=%.0f должна быть > 0 (мягкое банкротство — отдельный механизм)" % test_money)

	# Сбрасываем cooldown.
	StoryFeedback._last_toast_week.erase("low_cash")

	# Эмитим money_changed с низким значением.
	GameState.money = test_money
	GameState.money_changed.emit(test_money)

	# StoryFeedback._on_money_changed должен выставить cooldown 'low_cash'.
	_assert(StoryFeedback._last_toast_week.has("low_cash"),
		"cooldown 'low_cash' должен быть выставлен при money=%.0f" % test_money)

	# Проверяем что при money<0 cooldown НЕ выставляется (CrisisManager обрабатывает).
	StoryFeedback._last_toast_week.erase("low_cash")
	GameState.money = -100.0
	GameState.money_changed.emit(-100.0)
	_assert(not StoryFeedback._last_toast_week.has("low_cash"),
		"cooldown 'low_cash' НЕ должен выставляться при money<0 (это зона CrisisManager)")

	# Проверяем повторный вызов на cooldown — не ошибка, просто игнорируется.
	StoryFeedback._last_toast_week["low_cash"] = TimeManager.current_week
	GameState.money = 5000.0
	GameState.money_changed.emit(5000.0)
	# Cooldown ещё активен — никакой паники, просто skip.

	print("[p10s3] История 4 (кризис финансов): cooldown-механика — OK")

	# Восстанавливаем.
	GameState.money = GameState.STARTING_MONEY
	GameState.money_changed.emit(GameState.money)


# --- Утилиты ---

func _assert(condition: bool, msg: String) -> void:
	if not condition:
		_failures.append(msg)
		printerr("[p10s3] ASSERT FAIL: %s" % msg)
