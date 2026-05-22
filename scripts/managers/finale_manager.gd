class_name FinaleManager
extends RefCounted

# Мета-финал (рубеж 7 Фазы 1). Адверсариальный лабиринт после эндгейма:
# игрок пытается «выйти», финал затягивает обратно через 4 уровня. На каждом
# уровне 2 варианта; «выход» ведёт на следующий уровень с предвосхищением.
#
# Развилка обычная / негативная — по MoralityTracker.is_negative_branch().
# Тон — пост-ирония из tribute-manifesto. Тексты — структурные заглушки,
# нарративный дизайнер позже наполнит.
#
# Триггер (решение F):
#  - все 5 эндгейм-целей выполнены, ИЛИ
#  - год игры ≥ FINALE_TRIGGER_YEAR (2010), ИЛИ
#  - явная кнопка «Закончить партию» (вызывает request_finale()).

const FINALE_TRIGGER_YEAR: int = 2010
const FINALE_LEVELS: int = 4
const PROLOGUE_GREED_LIMIT: int = 50  # уже в MoralityTracker.TOTAL_NEGATIVE_THRESHOLD


# Зовётся раз в неделю в эндгейме (через GameState._on_week_tick).
static func maybe_trigger_finale() -> void:
	if not GameState.endgame_active:
		return
	if GameState.finale_offered:
		return
	if not _trigger_condition_met():
		return
	_spawn_finale_event("автоматический триггер")


# Явный запрос игрока через UI-кнопку «Закончить партию».
static func request_finale() -> bool:
	if not GameState.endgame_active or GameState.finale_offered:
		return false
	_spawn_finale_event("игрок выбрал завершить партию")
	return true


# Получить текущий «уровень лабиринта» как Dictionary с текстом и опциями.
static func current_level() -> Dictionary:
	if GameState.finale_state != "in_progress":
		return {}
	if GameState.finale_level < 0 or GameState.finale_level >= FINALE_LEVELS:
		return {}
	return _level_data(GameState.finale_level)


# Применить выбор на текущем уровне.
static func choose(option_key: String) -> bool:
	if GameState.finale_state != "in_progress":
		return false
	var level: Dictionary = current_level()
	if level.is_empty():
		return false
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_choice",
		"level": GameState.finale_level,
		"choice": option_key,
	})
	GameState.finale_level += 1
	if GameState.finale_level >= FINALE_LEVELS:
		_complete_finale()
	return true


# Применить выбор из EventsManager (вход в финал).
static func apply_choice(_ev: Dictionary, _choice_key: String) -> void:
	GameState.finale_state = "in_progress"
	GameState.finale_level = 0
	GameState.finale_branch = "negative" if MoralityTracker.is_negative_branch() else "default"
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_triggered",
		"branch": GameState.finale_branch,
		"greed_score": GameState.greed_score,
	})
	GameState.finale_triggered.emit(GameState.finale_branch)


# --- internals ---

static func _trigger_condition_met() -> bool:
	# Условие 1: все 5 эндгейм-целей.
	var all_goals: bool = true
	for id in EndgameManager.GOAL_IDS:
		if not bool(GameState.endgame_goals.get(id, false)):
			all_goals = false
			break
	if all_goals:
		return true
	# Условие 2: достигнут год FINALE_TRIGGER_YEAR.
	if TimeManager.get_year() >= FINALE_TRIGGER_YEAR:
		return true
	return false


static func _spawn_finale_event(reason: String) -> void:
	GameState._events_counter += 1
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "meta_finale_started",
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + 12,
		"summary": "Студия дошла до своего финала. Что-то стучит изнутри игры.",
		"options": [
			{"key": "enter", "label": "Войти в финал", "summary": "Студия принимает свой финал."},
		],
		"default": "enter",
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": "meta_finale_started",
		"reason": reason,
	})
	GameState.life_event_pending.emit(ev)
	GameState.finale_offered = true


static func _complete_finale() -> void:
	GameState.finale_state = "completed"
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_completed",
		"branch": GameState.finale_branch,
		"greed_score": GameState.greed_score,
	})
	GameState.finale_completed.emit(GameState.finale_branch)


static func _level_data(level: int) -> Dictionary:
	# Тексты структурные. Лабиринт = «выход» на одном уровне ведёт на «А вы точно
	# хотели выйти?» следующего. Финал — развязка по ветке.
	match level:
		0:
			return {
				"level": 0,
				"title": "Конец игры",
				"prompt": "На экране — титры. Готовы выйти?",
				"options": [
					{"key": "exit", "label": "Выйти"},
					{"key": "stay", "label": "Остаться ещё на минуту"},
				],
			}
		1:
			return {
				"level": 1,
				"title": "А вы точно хотели выйти?",
				"prompt": "Кнопка «Выйти» возвращает вас в игру. Команда смотрит на вас.",
				"options": [
					{"key": "really_exit", "label": "Точно выйти"},
					{"key": "look_around", "label": "Оглядеться"},
				],
			}
		2:
			return {
				"level": 2,
				"title": "Это ещё не настоящий финал",
				"prompt": "Игра уже всё показала, но что-то осталось недосказанным.",
				"options": [
					{"key": "accept", "label": "Принять, что финал такой"},
					{"key": "search", "label": "Искать настоящий финал"},
				],
			}
		3:
			# Финальный экран — развязка по ветке.
			if GameState.finale_branch == "negative":
				return {
					"level": 3,
					"title": "Развязка (негативная)",
					"prompt": "Студия достигла всех высот. Индустрия, увы, регрессировала: к 2030 году игры вновь играются на счётах. Где-то это ваша заслуга. Тон тёплый, ирония — не злая.",
					"options": [
						{"key": "close", "label": "Закрыть игру"},
					],
				}
			return {
				"level": 3,
				"title": "Развязка",
				"prompt": "Студия дошла. Индустрия идёт дальше. Где-то ваша игра 30-летней давности снова на чьём-то экране.",
				"options": [
					{"key": "close", "label": "Закрыть игру"},
				],
			}
	return {}
