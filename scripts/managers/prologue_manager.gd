class_name PrologueManager
extends RefCounted

# Пролог (рубеж 7 Фазы 1). Игрок — наёмный работяга в чужой студии «Ловчий Games»,
# несколько месяцев до основания собственной. 4 сцены с выборами; выборы пишутся
# в GameState.prologue_choices и кормят MoralityTracker. После 4-й сцены —
# переход в основную игру с лёгким «эхом пролога» (мораль команды и репутация).
#
# P7-нарратив: пролог происходит в декабре 1982 — конец «Зари», накануне обвала
# рынка приставок 1983 года. Тон — медленный, атмосферный, гаражная Калифорния.
# Тонкие моральные оси без чёрного и белого. См. tribute-manifesto §2-§3:
# «глубокий лор + ирония + прожарка → любовь». Каждый выбор должен ощущаться
# как «и в этом, и в том есть правда».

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


# Проход 2 / Этап 1 — dev flag --skip-prologue. Пропускает пролог
# программно: применяет echo-effects и переключает state в "completed".
# Не для production-флоу, только для разработки UI основного экрана,
# когда нужно мгновенно попасть в main UI для снимка.
static func force_complete() -> void:
	if GameState.prologue_state == "completed":
		return
	_complete_prologue()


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


# P7-нарратив: 4 сцены пролога. Тон — пост-ирония из tribute-manifesto.
# Эпоха: декабрь 1982, гаражная Калифорния. Структура (id, keys) — read-only.
static func _scene_data(id: String) -> Dictionary:
	match id:
		"morning":
			return {
				"id": "morning",
				"title": "1982. Гараж Ловчего",
				"prompt": "Декабрь. В гараже пахнет паяльной канифолью и вчерашним кофе. На полу — три самодельных терминала, моток кабеля и кошка, которая выбрала угол с обогревателем. «Это наш новый», — говорит Ловчий двум парням за столом. — «Покажем ему, что мы тут делаем?»",
				"options": [
					{"key": "observe", "label": "Промолчать. Сначала посмотреть, как они работают."},
					{"key": "introduce", "label": "Представиться. Сказать, что три года ждал такого предложения."},
					{"key": "exit_thoughts", "label": "Кивнуть. Уже думать, как уйти и сделать свою студию."},
				],
			}
		"idea":
			return {
				"id": "idea",
				"title": "Идея",
				"prompt": "На летучке ты предлагаешь идею проекта. У тебя в блокноте — наброски трёх недель. Ловчий хмурится: он только что объяснил, что в этом квартале студия доделывает чужой контракт, а не запускает новое. Парни за столом смотрят на тебя — кто с интересом, кто с усталостью.",
				"options": [
					{"key": "push", "label": "Продавить. Эта идея стоит того, чтобы её услышали сейчас."},
					{"key": "soft", "label": "Положить блокнот на стол. «Подумайте, когда будет минута»."},
					{"key": "silent", "label": "Закрыть блокнот. Не сегодня — может быть, никогда."},
				],
			}
		"witness":
			return {
				"id": "witness",
				"title": "Срочно к пятнице",
				"prompt": "Релиз через четыре дня. Один из парней — третьи сутки спит на матрасе под столом, потому что баг с обработкой ввода не лечится без полной переписи. Ловчий смотрит на тебя и говорит: «У нас есть три пути». Один из них — пометить баг как «известную особенность» и идти на пятницу. Никто, кроме игроков, никогда не узнает.",
				"options": [
					{"key": "help", "label": "Сесть рядом. Найти баг до пятницы или сорвать дедлайн вместе."},
					{"key": "deliver", "label": "Доделать свою задачу. Чужие баги — не твоя ответственность."},
					{"key": "cut_corners", "label": "Сказать Ловчему: помечаем как особенность. Игроки разные бывают."},
				],
			}
		"departure":
			return {
				"id": "departure",
				"title": "Последний день",
				"prompt": "Решение принято: открываешь свою студию. На столе — твой прототип, который ты писал по вечерам полгода. Технически он твой — писал в свободное время. Юридически — ты писал его, сидя в чужой студии, на чужом столе. Ловчий ушёл на встречу. Дверь закрывается за тобой через час.",
				"options": [
					{"key": "clean", "label": "Уйти с пустыми руками. Удалить прототип с рабочей машины."},
					{"key": "argue", "label": "Уйти с прототипом. Сказать Ловчему в лицо — рискнуть скандалом."},
					{"key": "with_prototype", "label": "Уйти с прототипом. Ничего никому не говорить. Он мой."},
				],
			}
	return {}
