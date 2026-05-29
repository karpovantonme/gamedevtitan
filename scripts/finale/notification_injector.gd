extends Node

# Проход 21 / A3 — NotificationInjector (autoload "NotificationInjector").
#
# Канал «голос Рассказчика → игрок». Минует EventsManager (там обычные
# жизненные события), пишет напрямую в Feedback.toast и параллельно
# проигрывает .ogg через встроенный AudioStreamPlayer.
#
# API:
#   NotificationInjector.inject_notification(text, voice_clip = "", duration = 5.0)
#       Показывает уведомление (kind="info") и проигрывает голос (если есть файл).
#       voice_clip — basename без расширения, например "voice_try_close".
#       Реальный путь — "res://assets/voice/<voice_clip>.ogg". Если файла нет,
#       секция voice тихо пропускается (текст всё равно показывается).
#
#   NotificationInjector.inject_with_typewriter(text, speed = 0.04)
#       Эффект «по букве». Для P21 — placeholder: пушит как обычное уведомление.
#       Полная typewriter-анимация — Phase 2 (если потребуется). Структура API
#       сохранена, чтобы Слой 2 «text inverts/typewriter» из шейпинга 4.x не
#       требовал переделок call sites.
#
# Headless safe: если Feedback не autoloaded (тесты с pruned tree) или Audio
# bus не готов — fallback на push_warning (видно в логе headless --test).

# --- Состояние ---

var _audio_player: AudioStreamPlayer

# Кэш загруженных AudioStream — чтобы не дёргать диск каждую реакцию.
# Кеш по basename ("voice_try_close" → AudioStream).
var _voice_cache: Dictionary = {}


# --- Autoload lifecycle ---

func _ready() -> void:
	_audio_player = AudioStreamPlayer.new()
	_audio_player.name = "NarratorVoicePlayer"
	# Голос Рассказчика — отдельный bus от музыки и эффектов. Если bus "Voice"
	# не существует — fallback на "Master" (Godot не падает, просто бус Master).
	_audio_player.bus = "Master"
	add_child(_audio_player)


# --- Public API ---

func inject_notification(text: String, voice_clip: String = "", duration: float = 5.0) -> void:
	# Текст — обязательная часть. Пустая строка допустима только для silence-маркеров
	# концовок (паузы между репликами); пушим всё равно как short blank toast 1с,
	# чтобы Феедбэк не путался.
	var effective_text: String = text if text != "" else "…"
	var effective_duration: float = duration if text != "" else 1.0
	_push_to_feedback(effective_text, effective_duration)
	if voice_clip != "":
		_play_voice(voice_clip)


func inject_with_typewriter(text: String, _speed: float = 0.04) -> void:
	# Phase-1 placeholder: typewriter эффект — Phase 2 / задача Артдира.
	# Сейчас просто проксим к inject_notification, чтобы вызывающий код в Слое 2
	# уже мог звать этот API.
	inject_notification(text, "")


# Пересборка voice-кэша (вызывается если Антон положил новые .ogg во время сессии).
# В прод-флоу обычно не нужно: при старте сессии _voice_cache пуст, _play_voice
# подтягивает по требованию.
func clear_voice_cache() -> void:
	_voice_cache.clear()


# --- Internals ---

func _push_to_feedback(text: String, _duration: float) -> void:
	# Feedback.toast — autoload, kind: "info"/"good"/"bad"/"era".
	# Рассказчик идёт как "info" (нейтрально-серый), чтобы не путаться с
	# нормальными игровыми событиями.
	if Feedback != null and Feedback.has_method("toast"):
		Feedback.toast(text, "info")
		return
	# Headless / pruned tree — fallback в лог. Это видно в --test выводе.
	push_warning("[Narrator] %s" % text)


func _play_voice(voice_clip: String) -> void:
	if _audio_player == null:
		return
	var stream: AudioStream = _load_voice(voice_clip)
	if stream == null:
		return
	_audio_player.stop()
	_audio_player.stream = stream
	_audio_player.play()


func _load_voice(voice_clip: String) -> AudioStream:
	if _voice_cache.has(voice_clip):
		return _voice_cache[voice_clip]
	var path: String = "res://assets/voice/%s.ogg" % voice_clip
	if not ResourceLoader.exists(path):
		# Антон ещё не записал — нормально. Кешируем null чтобы не дёргать диск.
		_voice_cache[voice_clip] = null
		return null
	var stream: Resource = load(path)
	if stream == null or not (stream is AudioStream):
		_voice_cache[voice_clip] = null
		return null
	_voice_cache[voice_clip] = stream
	return stream
