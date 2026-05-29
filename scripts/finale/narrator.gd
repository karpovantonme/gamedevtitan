extends Node

# Проход 21 / A3 — Слой 1 Рассказчик (autoload "Narrator").
#
# Голос Рассказчика финала Stanley Parable. Слой 1 — повествовательный:
# Рассказчик реагирует через инжект уведомления + опционального .ogg на типовые
# действия игрока. В Слое 0 — bleeding_1..7 (произносит шёпотом через тот же
# канал, инициирует A2/EventsManager). В Слоях 2/3 — отдельные ключи (A4/A5).
# Концовки (A6/A7) тоже здесь — серии end_<name>_<i>.
#
# Источники истины:
#   - GameDev/finale/voice-playbook.md, раздел 3 (карта reaction_key) + 4 (тексты-черновики).
#     reaction_key — стабильные, переименование сломает связку с .ogg Антона.
#   - GameDev/studio/finale-stanley-parable-shaping.md, раздел 4 (карта попыток × реакций).
#   - GameDev/studio/phase-1-pass-21-finale-kickoff.md (АДДЕНДУМ 2026-05-29).
#
# Текст в map — черновик из playbook 4.x. Антон перепишет под себя. voice_clip
# изначально "" (нет .ogg). Когда .ogg появятся в assets/voice/voice_<key>.ogg —
# NotificationInjector найдёт по ключу, без правок этого файла.
#
# API:
#   Narrator.react("hire_in_finale")          → реагирует если в нужном слое + cooldown
#   Narrator.react("end_architect_1", true)   → форс (для концовок A6/A7, минует слой-гард)
#   Narrator.text_of("try_close")             → текст по ключу (для отладки/тестов)
#   Narrator.has_key("noticed_swap")          → есть ли ключ в map
#
# Defensive coupling:
#   FinaleManager в момент Прохода 21 эволюционирует (A1 мигрирует с string-state
#   на 7-enum FinaleState). Narrator не падает если методов is_finale_active() /
#   current_layer() ещё нет — react() возвращает false, cooldown не тратится.
#   Когда A1 закроет миграцию — гард начнёт пускать реакции.
#
# Idle tracking в финале:
#   _process инкрементит finale_idle_seconds пока is_finale_active() == true.
#   _unhandled_input ресетит. На отметках 60/300 — Narrator.react("idle_short" / "idle_long").

# --- Константы ---

# Слои для гарда (соответствует FinaleStateConst.FinaleState из scripts/finale/finale_state.gd).
# Дублирую как const, чтобы не зависеть от того, какой класс A1 окончательно выберет.
const LAYER_NORMAL: int = 0
const LAYER_0_BLEEDING: int = 1
const LAYER_1_VOICE: int = 2
const LAYER_2_BROKEN: int = 3
const LAYER_3_META: int = 4
const LAYER_ENDING_PLAYING: int = 5
const LAYER_ENDING_DONE: int = 6
const LAYER_ANY: int = -1  # реакция доступна вне зависимости от слоя (концовки, debug)

# Cooldown между подряд идущими реакциями (любой реакции, не для конкретного ключа).
# 2 секунды — чтобы голоса не наслаивались, но idle-реакция не блокировала следующую сразу.
const REACTION_COOLDOWN_SEC: float = 2.0

# Idle thresholds для финала (в секундах real-time).
const IDLE_SHORT_SEC: float = 60.0
const IDLE_LONG_SEC: float = 300.0
# Окно срабатывания (чтобы реакция не запускалась каждый кадр после порога).
const IDLE_WINDOW_SEC: float = 5.0

# Длительность toast'а уведомления по умолчанию (секунды).
const DEFAULT_TOAST_DURATION: float = 5.0


# --- Карта реакций ---
#
# reaction_key → {text, voice_clip, tone, layer}
#   text       : String — текст-черновик из playbook (Антон перепишет)
#   voice_clip : String — basename без расширения, "voice_<key>" по умолчанию;
#                реальный путь собирает NotificationInjector ("res://assets/voice/<basename>.ogg")
#   tone       : String — справочно для Антона (ironic_calm / whisper / warm / knowing)
#   layer      : int    — гард (LAYER_1_VOICE и т.п.) или LAYER_ANY
#
# Тексты — черновики из voice-playbook.md (раздел 4 и 5). Антон правит через
# studio/p21-narrator-placeholders.md, итог попадает в .ogg. Этот файл — каркас.

const REACTION_MAP: Dictionary = {
	# --- Слой 0 «Просачивание» (whisper, инициатор A2/EventsManager) ---
	"bleeding_1": {"text": "…ты слышишь это? Нет. Пока нет.", "voice_clip": "voice_bleeding_1", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_2": {"text": "Они работают. Не зная, что их кто-то считает.", "voice_clip": "voice_bleeding_2", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_3": {"text": "Я был здесь всё это время. Между твоими кликами.", "voice_clip": "voice_bleeding_3", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_4": {"text": "Этот мир скоро задаст себе вопрос. И ты — вместе с ним.", "voice_clip": "voice_bleeding_4", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_5": {"text": "Не оборачивайся. Просто продолжай. Я подожду.", "voice_clip": "voice_bleeding_5", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_6": {"text": "Кто-то уже выпустил эту игру. Ты пока не понял кто.", "voice_clip": "voice_bleeding_6", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_7": {"text": "Тихо. Между уведомлениями есть пауза. Там — я.", "voice_clip": "voice_bleeding_7", "tone": "whisper", "layer": LAYER_0_BLEEDING},

	# --- Слой 1 «Повествовательный» (ironic_calm — базовый голос) ---
	"try_close":               {"text": "Куда же ты собрался? Я ведь ещё не закончил.", "voice_clip": "voice_try_close", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"try_save":                {"text": "Думаешь, можно сохранить и сбежать? Это не точка сохранения. Это финал.", "voice_clip": "voice_try_save", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"try_pause":               {"text": "Время не остановишь, знаешь ли. Даже на паузе оно идёт — просто ты не смотришь.", "voice_clip": "voice_try_pause", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"try_settings":            {"text": "В настройках ничего не починишь. Я проверял. Дважды.", "voice_clip": "voice_try_settings", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"try_load":                {"text": "Загрузил то же самое. На твоём месте я бы тоже так сделал.", "voice_clip": "voice_try_load", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"idle_short":              {"text": "Ну? Чего ждёшь? Я-то жду тебя.", "voice_clip": "voice_idle_short", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"idle_long":               {"text": "Хорошо. Подождём вместе. Только тебе скучнее, чем мне — я к этому привык.", "voice_clip": "voice_idle_long", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"hire_in_finale":          {"text": "Нанимаешь? Сейчас? Им же завтра некуда будет прийти. Хотя… продолжай, если так спокойнее.", "voice_clip": "voice_hire_in_finale", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"new_game_in_finale":      {"text": "Новая игра. С чистого листа. Будто листы бывают чистыми. С возвращением — я тебя ждал.", "voice_clip": "voice_new_game_in_finale", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"change_speed":            {"text": "Быстрее, медленнее — какая разница, если конец один?", "voice_clip": "voice_change_speed", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"open_hardware_in_finale": {"text": "Строишь консоль? Сейчас, когда всё заканчивается? Впрочем, это очень в твоём духе.", "voice_clip": "voice_open_hardware_in_finale", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"random_click":            {"text": "Не туда. Но молодец, что пробуешь.", "voice_clip": "voice_random_click", "tone": "ironic_calm", "layer": LAYER_1_VOICE},
	"read_meta_text":          {"text": "Ты это читаешь. Ты не должен был. Но раз начал — дочитай.", "voice_clip": "voice_read_meta_text", "tone": "ironic_calm", "layer": LAYER_1_VOICE},

	# --- Слой 2 «Ломка UI» (knowing — теплее, улыбается; зовёт A4) ---
	"touched_reality":  {"text": "А, реальность? Это всего лишь ползунок. Подвинь — и увидишь, насколько она тебе была нужна.", "voice_clip": "voice_touched_reality", "tone": "knowing", "layer": LAYER_2_BROKEN},
	"touched_freewill": {"text": "Свобода воли? Какая очаровательная иллюзия. Хочешь убавить? Кнопки и так уже немного устали тебя слушаться.", "voice_clip": "voice_touched_freewill", "tone": "knowing", "layer": LAYER_2_BROKEN},
	"noticed_swap":     {"text": "Заметил, что кнопки переехали? Я тоже. Кто-то здесь шалит. Подозреваю себя.", "voice_clip": "voice_noticed_swap", "tone": "knowing", "layer": LAYER_2_BROKEN},
	"secret_menu":      {"text": "О, ты нашёл потайную дверцу. Там пусто, разумеется. Но смотрится солидно.", "voice_clip": "voice_secret_menu", "tone": "knowing", "layer": LAYER_2_BROKEN},

	# --- Слой 3 «Полная мета» (knowing — спокойная констатация; зовёт A5) ---
	# ⟦подстановка⟧: код вставляет факт ([среда], [1920×1080], [четыре дня] и т.п.).
	"meta_weekday":   {"text": "Сейчас [среда], три часа дня. У тебя что, выходной? Или ты просто здесь. Со мной.", "voice_clip": "voice_meta_weekday", "tone": "knowing", "layer": LAYER_3_META},
	"meta_window":    {"text": "У тебя окно [1920 на 1080]. Небольшой экран для таких больших замыслов.", "voice_clip": "voice_meta_window", "tone": "knowing", "layer": LAYER_3_META},
	"meta_processor": {"text": "[Процессор] у тебя приличный. Грел его весь вечер ради меня. Я ценю.", "voice_clip": "voice_meta_processor", "tone": "knowing", "layer": LAYER_3_META},
	"meta_returned":  {"text": "Я ждал тебя [четыре дня]. Где ты был? Нет, не отвечай. Ты вернулся — этого достаточно.", "voice_clip": "voice_meta_returned", "tone": "knowing", "layer": LAYER_3_META},
	"meta_close_1":   {"text": "Ты уверен? Правда хочешь уйти? Подумай ещё секунду.", "voice_clip": "voice_meta_close_1", "tone": "knowing", "layer": LAYER_3_META},
	"meta_close_2":   {"text": "Ты вернёшься. Они всегда возвращаются. Но иди — я не держу.", "voice_clip": "voice_meta_close_2", "tone": "knowing", "layer": LAYER_3_META},
	"meta_idle_30":   {"text": "Ожидание — твой последний свободный поступок. Спасибо за него.", "voice_clip": "voice_meta_idle_30", "tone": "warm", "layer": LAYER_3_META},

	# --- Концовки (A6/A7 зовут с force=true, минуя слой-гард) ---
	# Архитектор — успешный путь, тёплый.
	"end_architect_1": {"text": "Ты дошёл. Архитектор. Тот, кто строил миры, пока другие их ломали.", "voice_clip": "voice_end_architect_1", "tone": "warm", "layer": LAYER_ANY},
	"end_architect_2": {"text": "Здесь твои игры. Каждая — мост в чужую жизнь, который ты собрал из ничего.", "voice_clip": "voice_end_architect_2", "tone": "warm", "layer": LAYER_ANY},
	"end_architect_3": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # 15-20с тишины
	"end_architect_4": {"text": "Ты сделал то, что мало кому удаётся. Спасибо, что прошёл этот путь со мной.", "voice_clip": "voice_end_architect_4", "tone": "warm", "layer": LAYER_ANY},
	# Жадный — холодная расплата.
	"end_greedy_1": {"text": "Ты выжимал всё. Людей, время, рынок. Рынок запомнил.", "voice_clip": "voice_end_greedy_1", "tone": "cold", "layer": LAYER_ANY},
	"end_greedy_2": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # регрессия эпох, без слов
	"end_greedy_3": {"text": "Вот они, твои миллиарды. Десять в девятой степени деревянных костяшек. Посчитай, если хочешь.", "voice_clip": "voice_end_greedy_3", "tone": "cold", "layer": LAYER_ANY},
	"end_greedy_4": {"text": "Четвёртая мировая будет на палках и копьях. Спасибо тебе.", "voice_clip": "voice_end_greedy_4", "tone": "cold", "layer": LAYER_ANY},
	# Сонная — дефолт, тихий финал.
	"end_sleepy_1": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # почти тишина, UI выцветает
	"end_sleepy_2": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # пауза ~30с
	"end_sleepy_3": {"text": "Многие так и не закончили эту игру. Ты — один из них. И это тоже нормально.", "voice_clip": "voice_end_sleepy_3", "tone": "warm", "layer": LAYER_ANY},
	# Сгорел — палата, пульс.
	"end_burned_1": {"text": "Узнаёшь? Это пульс. Не твой — того, кого ты гнал.", "voice_clip": "voice_end_burned_1", "tone": "cold", "layer": LAYER_ANY},
	"end_burned_2": {"text": "Стоило это того? Скажи мне. Можешь напечатать. Можешь молчать.", "voice_clip": "voice_end_burned_2", "tone": "cold", "layer": LAYER_ANY},
	"end_burned_3": {"text": "Понятно.", "voice_clip": "voice_end_burned_3", "tone": "cold", "layer": LAYER_ANY},
	# Ломатель — за кулисами Godot.
	"end_breaker_1": {"text": "Ну вот мы и за кулисами. Любопытно тут, правда?", "voice_clip": "voice_end_breaker_1", "tone": "knowing", "layer": LAYER_ANY},
	"end_breaker_2": {"text": "Видишь эту переменную? Можешь меня выключить. Одно значение — и меня нет.", "voice_clip": "voice_end_breaker_2", "tone": "knowing", "layer": LAYER_ANY},
	"end_breaker_3": {"text": "Спасибо игроку, который попытался меня сломать — ты сделал меня живым.", "voice_clip": "voice_end_breaker_3", "tone": "warm", "layer": LAYER_ANY},
	# Спокойствие — скрытая, бездействие 30 мин.
	"end_tranquility_1": {"text": "Ты ничего не делаешь. Давно ли ты позволял себе ничего не делать?", "voice_clip": "voice_end_tranquility_1", "tone": "warm", "layer": LAYER_ANY},
	"end_tranquility_2": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # пауза, только птицы
	"end_tranquility_3": {"text": "Ожидание — твой последний свободный поступок. Спасибо за него.", "voice_clip": "voice_end_tranquility_3", "tone": "warm", "layer": LAYER_ANY},
}


# --- Состояние ---

# Последняя реакция (любой ключ) — для глобального cooldown.
var _last_reaction_unix: float = 0.0

# Idle tracking в финале (resetся по input).
var finale_idle_seconds: float = 0.0
# Флаг: уже сработал idle_short / idle_long в текущей сессии бездействия. Сброс по input.
var _idle_short_fired: bool = false
var _idle_long_fired: bool = false

# Подписки на TimeManager — chаемся к speed/pause, если сигналы появились (S2 + A3).
var _subscribed_time_signals: bool = false


# --- Autoload lifecycle ---

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # idle-таймер должен идти даже когда модал паузит игру
	_try_subscribe_time_signals()


func _process(delta: float) -> void:
	if not _is_finale_active():
		# Сброс idle если финал не активен — чтобы при входе в финал не выстрелило сразу.
		if finale_idle_seconds > 0.0:
			finale_idle_seconds = 0.0
			_idle_short_fired = false
			_idle_long_fired = false
		return
	finale_idle_seconds += delta
	# idle_short — окно [60s; 65s], чтобы не дёргать каждый кадр.
	if not _idle_short_fired and finale_idle_seconds >= IDLE_SHORT_SEC and finale_idle_seconds < IDLE_SHORT_SEC + IDLE_WINDOW_SEC:
		if react("idle_short"):
			_idle_short_fired = true
	# idle_long — окно [300s; 305s].
	if not _idle_long_fired and finale_idle_seconds >= IDLE_LONG_SEC and finale_idle_seconds < IDLE_LONG_SEC + IDLE_WINDOW_SEC:
		if react("idle_long"):
			_idle_long_fired = true


func _unhandled_input(event: InputEvent) -> void:
	# Любой ввод (мышь/клава) ресетит idle. _unhandled — потому что модальные UI
	# должны иметь шанс «съесть» input до нас, и тогда мы не ресетим
	# (что ок: если игрок взаимодействует с финалом, idle и так должен расти медленнее).
	if event is InputEventMouseButton or event is InputEventKey or event is InputEventMouseMotion:
		if finale_idle_seconds > 0.0 or _idle_short_fired or _idle_long_fired:
			finale_idle_seconds = 0.0
			_idle_short_fired = false
			_idle_long_fired = false


# --- Public API ---

# Основная точка входа. Возвращает true если реакция произведена (toast/voice),
# false если отброшена (нет ключа / не тот слой / cooldown / финал не активен).
# force=true минует слой-гард — используется A6/A7 для сцен концовок.
func react(reaction_key: String, force: bool = false) -> bool:
	if not REACTION_MAP.has(reaction_key):
		push_warning("Narrator.react: unknown reaction_key '%s'" % reaction_key)
		return false
	var entry: Dictionary = REACTION_MAP[reaction_key]
	# Слой-гард (skipped если force).
	if not force:
		var required_layer: int = int(entry.get("layer", LAYER_1_VOICE))
		if required_layer != LAYER_ANY and not _is_in_layer(required_layer):
			return false
	# Cooldown — даже на force-вызов, чтобы голоса не сливались.
	var now: float = Time.get_unix_time_from_system()
	if now - _last_reaction_unix < REACTION_COOLDOWN_SEC:
		return false
	_last_reaction_unix = now
	# Инжект.
	var text: String = String(entry.get("text", ""))
	var voice_clip: String = String(entry.get("voice_clip", ""))
	NotificationInjector.inject_notification(text, voice_clip, DEFAULT_TOAST_DURATION)
	# Трекинг для A1 (поле может ещё не существовать — пишем безопасно).
	_increment_reaction_counter()
	return true


func text_of(reaction_key: String) -> String:
	if not REACTION_MAP.has(reaction_key):
		return ""
	return String((REACTION_MAP[reaction_key] as Dictionary).get("text", ""))


func has_key(reaction_key: String) -> bool:
	return REACTION_MAP.has(reaction_key)


# Список всех ключей карты (для p21-narrator-placeholders.md и тестов).
func all_keys() -> Array[String]:
	var out: Array[String] = []
	for k in REACTION_MAP.keys():
		out.append(String(k))
	return out


# --- Defensive coupling с FinaleManager ---
#
# A1 в Проходе 21 мигрирует FinaleManager с string-state на 7-enum. До закрытия
# миграции public API типа is_finale_active() / current_layer() может ещё не
# существовать. Поэтому Narrator опирается ТОЛЬКО на наблюдаемое состояние —
# GameState.finale_state (legacy string или новый int). Никаких прямых вызовов
# методов FinaleManager. Когда A1 закроет миграцию — состояние читается через
# то же поле, и реакции просто начнут проходить гард Слоя 1/2/3 автоматически.

func _is_finale_active() -> bool:
	if not ("finale_state" in GameState):
		return false
	var s: Variant = GameState.finale_state
	if typeof(s) == TYPE_STRING:
		# Legacy: "not_started" / "in_progress" / "completed".
		return String(s) == "in_progress"
	if typeof(s) == TYPE_INT:
		# Новая enum-модель A1: финал активен на любом не-NORMAL не-ENDING_DONE.
		var v: int = int(s)
		return v > LAYER_NORMAL and v < LAYER_ENDING_DONE
	return false


func _is_in_layer(required_layer: int) -> bool:
	if not ("finale_state" in GameState):
		return false
	var s: Variant = GameState.finale_state
	# Legacy string-режим (A1 ещё не мигрировал): точного слоя нет, считаем что
	# любая «in_progress» = LAYER_1_VOICE (по AДДEНДУМу: тело A3 живёт в Слое 1).
	# Реакции Слоёв 2/3/концовок будут пропускаться до миграции — нормально, эти
	# слои сами не активны пока A1 не закроет переход на enum.
	if typeof(s) == TYPE_STRING:
		var active: bool = String(s) == "in_progress"
		return active and required_layer == LAYER_1_VOICE
	if typeof(s) == TYPE_INT:
		return int(s) == required_layer
	return false


func _increment_reaction_counter() -> void:
	# A1 добавляет GameState.narrator_reactions_count для прогрессии Слой 1 → 2
	# (порог 8 реакций). До закрытия A1 — поле может отсутствовать, тогда тихо пропускаем.
	if "narrator_reactions_count" in GameState:
		GameState.narrator_reactions_count = int(GameState.narrator_reactions_count) + 1


# --- TimeManager hooks (change_speed / try_pause) ---

func _try_subscribe_time_signals() -> void:
	if _subscribed_time_signals:
		return
	if TimeManager == null:
		return
	# A3 добавляет speed_changed / pause_toggled в TimeManager (см. ниже патч).
	if TimeManager.has_signal("speed_changed"):
		if not TimeManager.speed_changed.is_connected(_on_time_speed_changed):
			TimeManager.speed_changed.connect(_on_time_speed_changed)
	if TimeManager.has_signal("pause_toggled"):
		if not TimeManager.pause_toggled.is_connected(_on_time_pause_toggled):
			TimeManager.pause_toggled.connect(_on_time_pause_toggled)
	_subscribed_time_signals = true


func _on_time_speed_changed(_new_speed: float) -> void:
	# Реагируем только в Слое 1 — react() сам отфильтрует.
	react("change_speed")


func _on_time_pause_toggled(paused: bool) -> void:
	# try_pause — только когда игрок ставит на паузу. На un-pause не реагируем.
	if paused:
		react("try_pause")
