class_name FinaleManager
extends RefCounted

# Мета-финал (рубеж 7 Фазы 1). Адверсариальный лабиринт после эндгейма:
# игрок пытается «выйти», финал затягивает обратно через 4 уровня. На каждом
# уровне 2 варианта; «выход» ведёт на следующий уровень с предвосхищением.
#
# Развилка обычная / негативная — по MoralityTracker.is_negative_branch().
# Тон — пост-ирония из tribute-manifesto. Лабиринт — это не злая шутка над
# игроком, а финальное мета-наблюдение: с играми трудно расставаться, и игра
# это знает.
#
# P7-нарратив: на финальном уровне default-ветка делится на 3 варианта по
# количеству выполненных эндгейм-целей (легенда / крепкий / скромный). Negative
# ветка — единая, тёплая грусть. См. tribute-manifesto §6: «не удар по слабому».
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
		"summary": "Студия дошла до своего финала. Что-то стучит изнутри игры — это или ваша первая игра, или ваша последняя.",
		"options": [
			{"key": "enter", "label": "Открыть дверь", "summary": "Студия принимает свой финал."},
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
	# P7-нарратив. Лабиринт = «выход» на одном уровне ведёт на следующий уровень
	# с мета-наблюдением. На level 3 — развязка: negative-ветка (greed_score ≥ 50)
	# или одна из трёх default-вариаций по количеству выполненных эндгейм-целей.
	match level:
		0:
			return {
				"level": 0,
				"title": "Конец",
				"prompt": "По экрану ползут титры. Имена сотрудников, которых вы когда-то наняли. Имена тех, кто ушёл. Год выпуска первой игры. Год выпуска последней. Курсор моргает над кнопкой «Выйти».",
				"options": [
					{"key": "exit", "label": "Выйти"},
					{"key": "stay", "label": "Остаться ещё на минуту"},
				],
			}
		1:
			return {
				"level": 1,
				"title": "Странное чувство",
				"prompt": "Кнопка «Выйти» сработала, но игра не закрылась. Студия снова перед вами. Кошка спит на стопке релизов. Кто-то заварил кофе. Команда смотрит так, как будто ждала вас.",
				"options": [
					{"key": "really_exit", "label": "Попробовать выйти ещё раз"},
					{"key": "look_around", "label": "Оглядеться"},
				],
			}
		2:
			return {
				"level": 2,
				"title": "Игра знает, что это лабиринт",
				"prompt": "Можно закрыть окно. Можно нажать «Выйти» — оно не сработает. Можно просто сидеть. Игра уже всё показала. Лабиринт — это не злая шутка. Это признание в любви: с играми трудно расставаться, и игра это знает.",
				"options": [
					{"key": "accept", "label": "Принять, что финал такой"},
					{"key": "search", "label": "Искать настоящий финал"},
				],
			}
		3:
			return _level_3_data()
	return {}


# Финальный экран level 3 — развязка по ветке.
# Negative: единая ветка (greed_score ≥ 50). Тёплая грусть.
# Default: 3 варианта по количеству эндгейм-целей (легенда / крепкий / скромный).
static func _level_3_data() -> Dictionary:
	if GameState.finale_branch == "negative":
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Студия достигла всех высот. К 2030 году индустрия регрессировала — игры опять считают на счётах, фанаты ушли в книги. Где-то это ваша заслуга: каждый раз, когда был выбор, вы выбирали деньги. И вы их получили. Они в вас сейчас, как тёплый чай в холодный вечер. И вы сидите один.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	var completed: int = _count_completed_goals()
	if completed >= 5:
		# Все 5 целей — легенда.
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Игра, которую вы сделали тридцать лет назад, до сих пор перевыпускается. Имя студии произносят шёпотом — не потому что её боятся, а потому что она стала именем. У кого-то на стене висит постер вашей первой игры, и этот кто-то — ребёнок, который теперь сам делает игры.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	if completed >= 3:
		# 3-4 цели — крепкий финал.
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Не каждый релиз был великим, но каждый был сделан. Тридцать лет — это много для студии и достаточно для пары имён, которые будут помнить. Вы выходите из офиса, закрываете дверь, и эта дверь больше не открывается.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	# 0-2 цели — скромный, грустно-тёплый.
	return {
		"level": 3,
		"title": "Студия дошла",
		"prompt": "Студия дошла. Не громко, но дошла. Где-то на ретро-форуме раз в год вспоминают одну из ваших игр — там было что-то особенное в музыке. Этого достаточно. Это даже много.",
		"options": [
			{"key": "close", "label": "Закрыть игру"},
		],
	}


# Подсчёт выполненных эндгейм-целей для развилки level 3.
# Источник истины — EndgameManager.GOAL_IDS и GameState.endgame_goals.
static func _count_completed_goals() -> int:
	var n: int = 0
	for goal_id in EndgameManager.GOAL_IDS:
		if bool(GameState.endgame_goals.get(goal_id, false)):
			n += 1
	return n
