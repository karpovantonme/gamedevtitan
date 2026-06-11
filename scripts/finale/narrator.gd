extends Node

# Narrator autoload — Layer 1 "Voice" of the Stanley Parable-style finale.
#
# Reacts to player actions by injecting a notification toast + optional .ogg voice clip.
# Layer 0 uses the whisper set (bleeding_1..7). Layers 2/3 have their own key sets.
# Ending sequences (A6/A7) use the end_<name>_<i> keys with force=true.
#
# Sources of truth:
#   - GameDev/finale/voice-playbook.md §3 (reaction_key map) + §4 (draft texts).
#     reaction_key strings are stable — renaming breaks the link to Anton's .ogg files.
#   - GameDev/studio/finale-stanley-parable-shaping.md §4 (attempt × reaction map).
#
# The text in REACTION_MAP is Anton's draft voice content. voice_clip defaults to
# "" (no .ogg yet). When .ogg files arrive at assets/voice/voice_<key>.ogg,
# NotificationInjector picks them up by key — no changes to this file needed.
#
# API:
#   Narrator.react("hire_in_finale")          — fires if in the right layer + cooldown clear
#   Narrator.react("end_architect_1", true)   — force (ending scenes bypass layer guard)
#   Narrator.text_of("try_close")             — text for a key (debug / tests)
#   Narrator.has_key("noticed_swap")          — check if a key exists in the map
#
# Defensive coupling: Narrator reads GameState.finale_layer directly and never calls
# FinaleManager methods — stays self-contained so it parses and tests independently.

# --- Constants ---

# Layer ints mirror FinaleStateConst.FinaleState — duplicated here so Narrator
# parses independently of FinaleManager's parse state.
const LAYER_NORMAL: int = 0
const LAYER_0_BLEEDING: int = 1
const LAYER_1_VOICE: int = 2
const LAYER_2_BROKEN: int = 3
const LAYER_3_META: int = 4
const LAYER_ENDING_PLAYING: int = 5
const LAYER_ENDING_DONE: int = 6
const LAYER_ANY: int = -1  # reaction fires regardless of layer (endings, debug)

# Global cooldown between any two reactions — prevents voice clips from overlapping
# while still allowing the next reaction soon after.
const REACTION_COOLDOWN_SEC: float = 2.0

# One-line structured diagnostic log for every react() call. Walks the
# whole chain (key → gate → cooldown → clip → injector). Off in release builds
# so exported binaries stay quiet; F5 / headless still see the full paper trail.
# A `var` (not `const`) — initialiser must read OS at autoload time, and `const`
# requires a compile-time literal.
var DEBUG_VOICE_LOG: bool = OS.is_debug_build()

# Idle thresholds (real-time seconds).
const IDLE_SHORT_SEC: float = 60.0
const IDLE_LONG_SEC: float = 300.0
# 5 s window prevents the idle reaction from firing on every frame after the threshold.
const IDLE_WINDOW_SEC: float = 5.0

const DEFAULT_TOAST_DURATION: float = 5.0


# --- Reaction map ---
#
# reaction_key → {text, voice_clip, tone, layer}
#   text       : Anton's draft narrator line (player-facing — do not edit without review)
#   voice_clip : basename without extension; NotificationInjector resolves
#                "res://assets/voice/<basename>.ogg"
#   tone       : reference for Anton's delivery (ironic_calm / whisper / warm / knowing)
#   layer      : layer guard int or LAYER_ANY (endings / debug)

const REACTION_MAP: Dictionary = {
	# --- Layer 0 "Bleeding" (whisper, triggers A2/EventsManager) ---
	"bleeding_1": {"text": "…ты слышишь это? Нет. Пока нет.", "voice_clip": "voice_bleeding_1", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_2": {"text": "Они работают. Не зная, что их кто-то считает.", "voice_clip": "voice_bleeding_2", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_3": {"text": "Я был здесь всё это время. Между твоими кликами.", "voice_clip": "voice_bleeding_3", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_4": {"text": "Этот мир скоро задаст себе вопрос. И ты — вместе с ним.", "voice_clip": "voice_bleeding_4", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_5": {"text": "Не оборачивайся. Просто продолжай. Я подожду.", "voice_clip": "voice_bleeding_5", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_6": {"text": "Кто-то уже выпустил эту игру. Ты пока не понял кто.", "voice_clip": "voice_bleeding_6", "tone": "whisper", "layer": LAYER_0_BLEEDING},
	"bleeding_7": {"text": "Тихо. Между уведомлениями есть пауза. Там — я.", "voice_clip": "voice_bleeding_7", "tone": "whisper", "layer": LAYER_0_BLEEDING},

	# --- Layer 1 "Narrative" (ironic_calm — default voice) ---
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

	# --- Layer 2 "UI Breakage" (knowing — warmer, amused) ---
	"touched_reality":  {"text": "А, реальность? Это всего лишь ползунок. Подвинь — и увидишь, насколько она тебе была нужна.", "voice_clip": "voice_touched_reality", "tone": "knowing", "layer": LAYER_2_BROKEN},
	"touched_freewill": {"text": "Свобода воли? Какая очаровательная иллюзия. Хочешь убавить? Кнопки и так уже немного устали тебя слушаться.", "voice_clip": "voice_touched_freewill", "tone": "knowing", "layer": LAYER_2_BROKEN},
	"noticed_swap":     {"text": "Заметил, что кнопки переехали? Я тоже. Кто-то здесь шалит. Подозреваю себя.", "voice_clip": "voice_noticed_swap", "tone": "knowing", "layer": LAYER_2_BROKEN},
	"secret_menu":      {"text": "О, ты нашёл потайную дверцу. Там пусто, разумеется. Но смотрится солидно.", "voice_clip": "voice_secret_menu", "tone": "knowing", "layer": LAYER_2_BROKEN},

	# --- Layer 3 "Full Meta" (knowing — calm statement of fact) ---
	# ⟦substitution⟧: code inserts the actual fact ([Wednesday], [1920×1080], etc.).
	"meta_weekday":   {"text": "Сейчас [среда], три часа дня. У тебя что, выходной? Или ты просто здесь. Со мной.", "voice_clip": "voice_meta_weekday", "tone": "knowing", "layer": LAYER_3_META},
	"meta_window":    {"text": "У тебя окно [1920 на 1080]. Небольшой экран для таких больших замыслов.", "voice_clip": "voice_meta_window", "tone": "knowing", "layer": LAYER_3_META},
	"meta_processor": {"text": "[Процессор] у тебя приличный. Грел его весь вечер ради меня. Я ценю.", "voice_clip": "voice_meta_processor", "tone": "knowing", "layer": LAYER_3_META},
	"meta_returned":  {"text": "Я ждал тебя [четыре дня]. Где ты был? Нет, не отвечай. Ты вернулся — этого достаточно.", "voice_clip": "voice_meta_returned", "tone": "knowing", "layer": LAYER_3_META},
	"meta_close_1":   {"text": "Ты уверен? Правда хочешь уйти? Подумай ещё секунду.", "voice_clip": "voice_meta_close_1", "tone": "knowing", "layer": LAYER_3_META},
	"meta_close_2":   {"text": "Ты вернёшься. Они всегда возвращаются. Но иди — я не держу.", "voice_clip": "voice_meta_close_2", "tone": "knowing", "layer": LAYER_3_META},
	"meta_idle_30":   {"text": "Ожидание — твой последний свободный поступок. Спасибо за него.", "voice_clip": "voice_meta_idle_30", "tone": "warm", "layer": LAYER_3_META},

	# --- Endings (called with force=true, bypass layer guard) ---
	# Architect — successful path, warm.
	"end_architect_1": {"text": "Ты дошёл. Архитектор. Тот, кто строил миры, пока другие их ломали.", "voice_clip": "voice_end_architect_1", "tone": "warm", "layer": LAYER_ANY},
	"end_architect_2": {"text": "Здесь твои игры. Каждая — мост в чужую жизнь, который ты собрал из ничего.", "voice_clip": "voice_end_architect_2", "tone": "warm", "layer": LAYER_ANY},
	"end_architect_3": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # 15–20 s silence
	"end_architect_4": {"text": "Ты сделал то, что мало кому удаётся. Спасибо, что прошёл этот путь со мной.", "voice_clip": "voice_end_architect_3", "tone": "warm", "layer": LAYER_ANY},
	# Greedy — cold reckoning.
	"end_greedy_1": {"text": "Ты выжимал всё. Людей, время, рынок. Рынок запомнил.", "voice_clip": "voice_end_greedy_1", "tone": "cold", "layer": LAYER_ANY},
	"end_greedy_2": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # era regression, wordless
	"end_greedy_3": {"text": "Вот они, твои миллиарды. Десять в девятой степени деревянных костяшек. Посчитай, если хочешь.", "voice_clip": "voice_end_greedy_2", "tone": "cold", "layer": LAYER_ANY},
	"end_greedy_4": {"text": "Четвёртая мировая будет на палках и копьях. Спасибо тебе.", "voice_clip": "voice_end_greedy_3", "tone": "cold", "layer": LAYER_ANY},
	# Sleepy — default, quiet ending.
	"end_sleepy_1": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # near silence, UI fades
	"end_sleepy_2": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # ~30 s pause
	"end_sleepy_3": {"text": "Многие так и не закончили эту игру. Ты — один из них. И это тоже нормально.", "voice_clip": "voice_end_sleepy_1", "tone": "warm", "layer": LAYER_ANY},
	# Burned — hospital ward, pulse. Final beat branches by player reply:
	# 3a = warm acknowledgement ("yes, it was worth it"); 3b = cold close-out
	# (silence / "no"). Legacy end_burned_3 kept as silent fallback so any older
	# call sites still parse without playing the wrong clip.
	"end_burned_1": {"text": "Узнаёшь? Это пульс. Не твой — того, кого ты гнал.", "voice_clip": "voice_end_burned_1", "tone": "cold", "layer": LAYER_ANY},
	"end_burned_2": {"text": "Стоило это того? Скажи мне. Можешь напечатать. Можешь молчать.", "voice_clip": "voice_end_burned_2", "tone": "cold", "layer": LAYER_ANY},
	"end_burned_3a": {"text": "Я надеялся, что ты так скажешь.", "voice_clip": "voice_end_burned_3a", "tone": "warm", "layer": LAYER_ANY},
	"end_burned_3b": {"text": "Понятно.", "voice_clip": "voice_end_burned_3b", "tone": "cold", "layer": LAYER_ANY},
	"end_burned_3": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # deprecated — silent backward-compatible fallback
	# Breaker — behind the scenes of Godot. 3a = switched off ("false"),
	# 3b = compiled / kept alive ("true"). end_breaker_3 kept as silent fallback.
	"end_breaker_1": {"text": "Ну вот мы и за кулисами. Любопытно тут, правда?", "voice_clip": "voice_end_breaker_1", "tone": "knowing", "layer": LAYER_ANY},
	"end_breaker_2": {"text": "Видишь эту переменную? Можешь меня выключить. Одно значение — и меня нет.", "voice_clip": "voice_end_breaker_2", "tone": "knowing", "layer": LAYER_ANY},
	"end_breaker_3a": {"text": "Ты можешь меня выключить. Но я уже здесь. Спасибо за попытку.", "voice_clip": "voice_end_breaker_3a", "tone": "warm", "layer": LAYER_ANY},
	"end_breaker_3b": {"text": "Компилируешь. Храбро. Спасибо игроку, который попытался меня сломать — ты сделал меня живым.", "voice_clip": "voice_end_breaker_3b", "tone": "warm", "layer": LAYER_ANY},
	"end_breaker_3": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # deprecated — silent backward-compatible fallback
	# Tranquility — hidden ending, 30 min of inaction. Only _1 and _2 were
	# ever recorded; the final beat now lands on _2. _3 kept as silent fallback
	# in case any older code still references it.
	"end_tranquility_1": {"text": "Ты ничего не делаешь. Давно ли ты позволял себе ничего не делать?", "voice_clip": "voice_end_tranquility_1", "tone": "warm", "layer": LAYER_ANY},
	"end_tranquility_2": {"text": "Ожидание — твой последний свободный поступок. Спасибо за него.", "voice_clip": "voice_end_tranquility_2", "tone": "warm", "layer": LAYER_ANY},
	"end_tranquility_3": {"text": "", "voice_clip": "", "tone": "silence", "layer": LAYER_ANY},  # deprecated — silent backward-compatible fallback
}


# --- State ---

# Unix time of the last reaction (any key) — for the global cooldown.
var _last_reaction_unix: float = 0.0

# Idle tracking during the finale. Reset on any input.
var finale_idle_seconds: float = 0.0
# One-shot flags per idle session — reset when the player acts.
var _idle_short_fired: bool = false
var _idle_long_fired: bool = false

var _subscribed_time_signals: bool = false


# --- Autoload lifecycle ---

func _ready() -> void:
	# PROCESS_MODE_ALWAYS — idle timer must tick even when a modal pauses the game.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_try_subscribe_time_signals()


func _process(delta: float) -> void:
	if not _is_finale_active():
		# Reset idle counter when outside the finale so it doesn't fire immediately on entry.
		if finale_idle_seconds > 0.0:
			finale_idle_seconds = 0.0
			_idle_short_fired = false
			_idle_long_fired = false
		return
	finale_idle_seconds += delta
	# idle_short fires in the window [60 s, 65 s] — prevents repeated per-frame triggering.
	if not _idle_short_fired and finale_idle_seconds >= IDLE_SHORT_SEC and finale_idle_seconds < IDLE_SHORT_SEC + IDLE_WINDOW_SEC:
		if react("idle_short"):
			_idle_short_fired = true
	# idle_long window: [300 s, 305 s].
	if not _idle_long_fired and finale_idle_seconds >= IDLE_LONG_SEC and finale_idle_seconds < IDLE_LONG_SEC + IDLE_WINDOW_SEC:
		if react("idle_long"):
			_idle_long_fired = true


func _unhandled_input(event: InputEvent) -> void:
	# Any mouse/keyboard input resets the idle counter. Using _unhandled so modal UI
	# can consume input first — if the player is interacting with the finale that's fine,
	# idle grows more slowly anyway.
	if event is InputEventMouseButton or event is InputEventKey or event is InputEventMouseMotion:
		if finale_idle_seconds > 0.0 or _idle_short_fired or _idle_long_fired:
			finale_idle_seconds = 0.0
			_idle_short_fired = false
			_idle_long_fired = false


# --- Public API ---

# Main entry point. Returns true if the reaction was delivered (toast + optional voice),
# false if rejected (unknown key, wrong layer, cooldown active, or finale not active).
# force=true bypasses the layer guard — used by ending scenes.
func react(reaction_key: String, force: bool = false) -> bool:
	if not REACTION_MAP.has(reaction_key):
		push_warning("Narrator.react: unknown reaction_key '%s'" % reaction_key)
		if DEBUG_VOICE_LOG:
			print("[Narrator.react] key=%s force=%s → REJECT reason=unknown_key" % [reaction_key, str(force)])
		return false
	var entry: Dictionary = REACTION_MAP[reaction_key]
	var current_layer: int = int(GameState.finale_layer) if "finale_layer" in GameState else -99
	var required_layer: int = int(entry.get("layer", LAYER_1_VOICE))
	# Layer guard (skipped when force=true).
	if not force:
		if required_layer != LAYER_ANY and not _is_in_layer(required_layer):
			if DEBUG_VOICE_LOG:
				print("[Narrator.react] key=%s force=false current_layer=%d required_layer=%d → REJECT reason=layer_guard" % [reaction_key, current_layer, required_layer])
			return false
	# Cooldown — force calls bypass it. Entry-beats for layer transitions
	# fire back-to-back (publication → entry → meta-returned) and must not be
	# dropped just because the previous react was <2 s ago. Non-force calls
	# still respect the global cooldown so gameplay reactions can't overlap.
	var now: float = Time.get_unix_time_from_system()
	var cooldown_remaining: float = max(0.0, REACTION_COOLDOWN_SEC - (now - _last_reaction_unix))
	if not force and cooldown_remaining > 0.0:
		if DEBUG_VOICE_LOG:
			print("[Narrator.react] key=%s force=false current_layer=%d → REJECT reason=cooldown remaining=%.2fs" % [reaction_key, current_layer, cooldown_remaining])
		return false
	_last_reaction_unix = now
	var text: String = String(entry.get("text", ""))
	var voice_clip: String = String(entry.get("voice_clip", ""))
	if DEBUG_VOICE_LOG:
		print("[Narrator.react] key=%s force=%s current_layer=%d required_layer=%d cooldown_remaining=%.2fs → PASS clip=%s text='%s'" % [
			reaction_key, str(force), current_layer, required_layer, cooldown_remaining,
			voice_clip if voice_clip != "" else "(silent)",
			text.substr(0, 40) + ("…" if text.length() > 40 else ""),
		])
	# is_narrator=true so the line bypasses the in-finale toast gate in
	# FeedbackLayer.toast / phase_0_ui._show_toast (B1 of the P37-B pass).
	NotificationInjector.inject_notification(text, voice_clip, DEFAULT_TOAST_DURATION, true)
	# Increment the reaction counter for layer progression (field may not exist yet — safe).
	_increment_reaction_counter()
	return true


func text_of(reaction_key: String) -> String:
	if not REACTION_MAP.has(reaction_key):
		return ""
	return String((REACTION_MAP[reaction_key] as Dictionary).get("text", ""))


func has_key(reaction_key: String) -> bool:
	return REACTION_MAP.has(reaction_key)


# Voice length for a reaction key — 0.0 for silence markers, unknown keys and
# unrecorded clips. Ending scenes derive their beat pacing from this.
func voice_length_of_key(reaction_key: String) -> float:
	if not REACTION_MAP.has(reaction_key):
		return 0.0
	var clip: String = String((REACTION_MAP[reaction_key] as Dictionary).get("voice_clip", ""))
	if clip == "":
		return 0.0
	return NotificationInjector.voice_length_of(clip)


# All reaction keys in the map — for the voice-playbook reference doc and tests.
func all_keys() -> Array[String]:
	var out: Array[String] = []
	for k in REACTION_MAP.keys():
		out.append(String(k))
	return out


# --- Coupling with FinaleManager ---
#
# Narrator reads the canonical enum field GameState.finale_layer directly. No
# direct FinaleManager calls — keeps Narrator self-contained for tests. The
# legacy String fallback was removed once the mirror field was dropped.

func _is_finale_active() -> bool:
	if not ("finale_layer" in GameState):
		return false
	var v: int = int(GameState.finale_layer)
	return v > LAYER_NORMAL and v < LAYER_ENDING_DONE


func _is_in_layer(required_layer: int) -> bool:
	if not ("finale_layer" in GameState):
		return false
	return int(GameState.finale_layer) == required_layer


func _increment_reaction_counter() -> void:
	# GameState.narrator_reactions_count drives Layer 1 → 2 progression (threshold: 8).
	# Field may be absent in legacy saves — guard before writing.
	if "narrator_reactions_count" in GameState:
		GameState.narrator_reactions_count = int(GameState.narrator_reactions_count) + 1


# --- TimeManager hooks (change_speed / try_pause) ---

func _try_subscribe_time_signals() -> void:
	if _subscribed_time_signals:
		return
	if TimeManager == null:
		return
	if TimeManager.has_signal("speed_changed"):
		if not TimeManager.speed_changed.is_connected(_on_time_speed_changed):
			TimeManager.speed_changed.connect(_on_time_speed_changed)
	if TimeManager.has_signal("pause_toggled"):
		if not TimeManager.pause_toggled.is_connected(_on_time_pause_toggled):
			TimeManager.pause_toggled.connect(_on_time_pause_toggled)
	_subscribed_time_signals = true


func _on_time_speed_changed(_new_speed: float) -> void:
	# react() will filter by layer — no extra guard needed here.
	react("change_speed")


func _on_time_pause_toggled(paused: bool) -> void:
	# try_pause fires only when the player pauses, not on un-pause.
	if paused:
		react("try_pause")
