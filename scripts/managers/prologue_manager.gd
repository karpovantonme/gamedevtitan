class_name PrologueManager
extends RefCounted

# Prologue: the player is a junior at someone else's studio, a few months
# before founding their own. Four scenes, each with branching choices that are
# stored in GameState.prologue_choices and fed to MoralityTracker. After the
# last scene the main game begins with a light "echo" applied to starting
# morale and reputation.
#
# Setting: December 1982 — end of the Dawn era, on the eve of the 1983 console
# crash. Tone is slow and atmospheric. Every choice should read as "both paths
# carry truth" — no black-and-white morality.

const SCENE_IDS: Array[String] = ["morning", "idea", "witness", "departure"]

# Echo deltas applied to the starting state of the main game.
const ECHO_MORALE_DELTA_PUSHY: int = -5    # "hard-pushed" — team is wary
const ECHO_MORALE_DELTA_SOFT: int = 5      # "soft-suggested" — team is sympathetic
const ECHO_REPUTATION_DELTA_CLEAN: float = 5.0
const ECHO_REPUTATION_DELTA_PROTOTYPE: float = -5.0


# Currently active scene (Dictionary with id, title, prompt, options).
static func current_scene() -> Dictionary:
	if GameState.prologue_state != "in_progress":
		return {}
	if GameState.prologue_scene_index < 0 or GameState.prologue_scene_index >= SCENE_IDS.size():
		return {}
	return _scene_data(SCENE_IDS[GameState.prologue_scene_index])


# Start the prologue. Called on new-game init (GameState.reset).
static func start() -> void:
	GameState.prologue_state = "in_progress"
	GameState.prologue_scene_index = 0
	GameState.prologue_choices.clear()
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "prologue_started",
	})


# Apply the player's choice in the current scene, then advance or end the prologue.
static func choose(option_key: String) -> bool:
	if GameState.prologue_state != "in_progress":
		return false
	var scene: Dictionary = current_scene()
	if scene.is_empty():
		return false
	var scene_id: String = String(scene.get("id", ""))
	GameState.prologue_choices[scene_id] = option_key
	# Record greed-coded choices in MoralityTracker.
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


# Dev-only fast-forward for --skip-prologue. Applies echo effects and flips
# state to "completed". Used when iterating on the main-screen UI; not part of
# the player-facing flow.
static func force_complete() -> void:
	if GameState.prologue_state == "completed":
		return
	_complete_prologue()


# Finish the prologue and apply the echo to the main game's starting state.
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
	# "Idea" scene — colours the team's attitude.
	var idea_choice: String = String(GameState.prologue_choices.get("idea", ""))
	if idea_choice == "push":
		for emp in GameState.team:
			MoraleManager.apply_change(emp, ECHO_MORALE_DELTA_PUSHY, "эхо пролога: продавил идею")
	elif idea_choice == "soft":
		for emp in GameState.team:
			MoraleManager.apply_change(emp, ECHO_MORALE_DELTA_SOFT, "эхо пролога: мягко предложил")
	# "Departure" scene — sets starting reputation.
	var dep_choice: String = String(GameState.prologue_choices.get("departure", ""))
	if dep_choice == "clean":
		ReputationManager.apply_change(ECHO_REPUTATION_DELTA_CLEAN, "эхо пролога: ушёл красиво")
	elif dep_choice == "with_prototype":
		ReputationManager.apply_change(ECHO_REPUTATION_DELTA_PROTOTYPE, "эхо пролога: ушёл с прототипом")


# Static prologue script: four scenes, read-only.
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
