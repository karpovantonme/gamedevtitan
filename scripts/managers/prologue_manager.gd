class_name PrologueManager
extends RefCounted

# Пролог (рубеж 7 Фазы 1). Игрок — наёмный работяга в чужой студии «Ловчий Games»,
# несколько месяцев до основания собственной. 4 сцены с выборами; выборы пишутся
# в GameState.prologue_choices и кормят MoralityTracker. После 4-й сцены —
# переход в основную игру с лёгким «эхом пролога» (мораль команды и репутация).
#
# Тексты структурные — нарративный дизайнер позже наполнит. Цель рубежа —
# рабочий первый проход и базовая развилка пролог → основная игра.

const SCENE_IDS: Array[String] = ["morning", "idea", "witness", "departure"]

# Списанная мораль / репутация старта основной игры по совокупности выборов (D).
const ECHO_MORALE_DELTA_PUSHY: int = -5    # «продавил настойчиво» — команда насторожена
const ECHO_MORALE_DELTA_SOFT: int = 5      # «мягко предложил» — команда сочувствует
const ECHO_REPUTATION_DELTA_CLEAN: float = 5.0
const ECHO_REPUTATION_DELTA_PROTOTYPE: float = -5.0


# Получить текущую активную сцену (Dictionary с id, title, prompt, options).
static func current_scene() -> Dictionary:
	if GameState.prologue_state != "in_progress":
		return {}
	if GameState.prologue_scene_index < 0 or GameState.prologue_scene_index >= SCENE_IDS.size():
		return {}
	return _scene_data(SCENE_IDS[GameState.prologue_scene_index])


# Старт пролога. Зовётся при инициализации новой партии (GameState.reset).
static func start() -> void:
	GameState.prologue_state = "in_progress"
	GameState.prologue_scene_index = 0
	GameState.prologue_choices.clear()
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "prologue_started",
	})


# Применить выбор игрока в текущей сцене. Перейти к следующей или завершить пролог.
static func choose(option_key: String) -> bool:
	if GameState.prologue_state != "in_progress":
		return false
	var scene: Dictionary = current_scene()
	if scene.is_empty():
		return false
	var scene_id: String = String(scene.get("id", ""))
	GameState.prologue_choices[scene_id] = option_key
	# Записываем «жадные» выборы в MoralityTracker.
	_apply_greed_for_choice(scene_id, option_key)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "prologue_choice",
		"scene": scene_id,
		"choice": option_key,
	})
	GameState.prologue_scene_index += 1
	if GameState.prologue_scene_index >= SCENE_IDS.size():
		_complete_prologue()
	else:
		GameState.prologue_scene_progressed.emit(current_scene())
	return true


# Завершение пролога — применить «эхо» к старту основной игры.
static func _complete_prologue() -> void:
	_apply_echo_effects()
	GameState.prologue_state = "completed"
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "prologue_completed",
		"choices": GameState.prologue_choices.duplicate(),
		"greed_score": GameState.greed_score,
	})
	GameState.prologue_completed.emit(GameState.prologue_choices)


static func _apply_greed_for_choice(scene_id: String, choice: String) -> void:
	match scene_id:
		"idea":
			if choice == "push": MoralityTracker.record(3, "пролог: продавил идею")
		"witness":
			if choice == "cut_corners": MoralityTracker.record(5, "пролог: срезал углы")
		"departure":
			if choice == "with_prototype": MoralityTracker.record(10, "пролог: ушёл с прототипом")


static func _apply_echo_effects() -> void:
	# «Идея» — отношение команды.
	var idea_choice: String = String(GameState.prologue_choices.get("idea", ""))
	if idea_choice == "push":
		for emp in GameState.team:
			MoraleManager.apply_change(emp, ECHO_MORALE_DELTA_PUSHY, "эхо пролога: продавил идею")
	elif idea_choice == "soft":
		for emp in GameState.team:
			MoraleManager.apply_change(emp, ECHO_MORALE_DELTA_SOFT, "эхо пролога: мягко предложил")
	# «Уход» — стартовая репутация.
	var dep_choice: String = String(GameState.prologue_choices.get("departure", ""))
	if dep_choice == "clean":
		ReputationManager.apply_change(ECHO_REPUTATION_DELTA_CLEAN, "эхо пролога: ушёл красиво")
	elif dep_choice == "with_prototype":
		ReputationManager.apply_change(ECHO_REPUTATION_DELTA_PROTOTYPE, "эхо пролога: ушёл с прототипом")


# Структурные тексты (заглушки). Нарративный дизайнер позже заменит.
static func _scene_data(id: String) -> Dictionary:
	match id:
		"morning":
			return {
				"id": "morning",
				"title": "Утро у Ловчего",
				"prompt": "Первый день в чужой гаражной студии. Босс представляет тебя команде.",
				"options": [
					{"key": "observe", "label": "Промолчать и наблюдать"},
					{"key": "introduce", "label": "Представиться оживлённо"},
					{"key": "exit_thoughts", "label": "Уже думать, как уйти"},
				],
			}
		"idea":
			return {
				"id": "idea",
				"title": "Идея",
				"prompt": "На летучке ты предлагаешь идею проекта. Босс хмурится.",
				"options": [
					{"key": "push", "label": "Продавить настойчиво"},
					{"key": "soft", "label": "Мягко предложить"},
					{"key": "silent", "label": "Промолчать"},
				],
			}
		"witness":
			return {
				"id": "witness",
				"title": "Свидетель",
				"prompt": "Ты наблюдаешь, как команда вытягивает чужой проект к релизу. Видишь, где режут углы.",
				"options": [
					{"key": "help", "label": "Помочь коллеге бесплатно"},
					{"key": "deliver", "label": "Довести задачу до конца молча"},
					{"key": "cut_corners", "label": "Срезать углы — никто не заметит"},
				],
			}
		"departure":
			return {
				"id": "departure",
				"title": "Уход",
				"prompt": "Решение принято. Сейчас ты выходишь из этой студии последним.",
				"options": [
					{"key": "clean", "label": "Уйти красиво, без злости"},
					{"key": "argue", "label": "Уйти, поссорившись"},
					{"key": "with_prototype", "label": "Уйти, прихватив прототип"},
				],
			}
	return {}
