extends Node

# NotificationInjector (autoload "NotificationInjector").
#
# Narrator-to-player channel. Bypasses EventsManager (which handles normal
# in-game events) and writes directly to Feedback.toast, while playing the
# corresponding .ogg via a built-in AudioStreamPlayer.
#
# API:
#   NotificationInjector.inject_notification(text, voice_clip = "", duration = 5.0)
#       Shows a notification (kind="info") and plays the voice clip if the file exists.
#       voice_clip — basename without extension, e.g. "voice_try_close".
#       Resolved to "res://assets/voice/<voice_clip>.ogg". Missing files are silently
#       skipped; the text notification is shown regardless.
#
#   NotificationInjector.inject_with_typewriter(text, speed = 0.04)
#       Phase-1 placeholder: proxies to inject_notification.
#       Full typewriter animation is Phase 2. The API is kept stable so Layer 2
#       call sites don't need to change when it's implemented.
#
# Headless safe: if Feedback is not autoloaded (pruned test tree) or the audio
# bus is not ready — falls back to push_warning (visible in --test log output).

# --- Constants ---

# Whisper layer (bleeding_*) plays softer than the normal voice — keeps the
# intimate near-threshold feel even after Anton normalises master volume.
const WHISPER_VOLUME_DB: float = -7.5
const NORMAL_VOLUME_DB: float = 0.0

# Cat ambient: low background hum that grounds the studio. Slightly louder
# during Layer 0 finale ("world is still ordinary, the cat is eating").
const CAT_AMBIENT_BASE_DB: float = -22.0
const CAT_AMBIENT_LAYER0_DB: float = -16.0

const NARRATOR_BUS: StringName = &"Narrator"


# --- State ---

var _audio_player: AudioStreamPlayer
var _cat_ambient_player: AudioStreamPlayer

# Cache of loaded AudioStreams — avoids hitting the disk on every Narrator reaction.
# Key: basename ("voice_try_close") → AudioStream or null.
var _voice_cache: Dictionary = {}


# --- Autoload lifecycle ---

func _ready() -> void:
	_ensure_narrator_bus()
	_audio_player = AudioStreamPlayer.new()
	_audio_player.name = "NarratorVoicePlayer"
	_audio_player.bus = String(NARRATOR_BUS)
	add_child(_audio_player)
	_setup_cat_ambient()


# Programmatic bus add — keeps the project free of a default_bus_layout.tres
# while still routing voice through its own fader for runtime mixing.
func _ensure_narrator_bus() -> void:
	for i in range(AudioServer.bus_count):
		if AudioServer.get_bus_name(i) == String(NARRATOR_BUS):
			return
	var idx: int = AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, String(NARRATOR_BUS))
	AudioServer.set_bus_send(idx, "Master")


func _setup_cat_ambient() -> void:
	var path: String = "res://assets/voice/ambient_cat_eating.ogg"
	if not ResourceLoader.exists(path):
		return
	var stream: Resource = load(path)
	if stream == null or not (stream is AudioStream):
		return
	_cat_ambient_player = AudioStreamPlayer.new()
	_cat_ambient_player.name = "CatAmbientPlayer"
	_cat_ambient_player.bus = String(NARRATOR_BUS)
	_cat_ambient_player.stream = stream
	_cat_ambient_player.volume_db = CAT_AMBIENT_BASE_DB
	# Autoplay so the ambient is on from the first frame of the studio session.
	# loop=true is set on the .ogg.import — Godot keeps the stream alive across stops.
	_cat_ambient_player.autoplay = true
	add_child(_cat_ambient_player)


# --- Public API ---

func inject_notification(text: String, voice_clip: String = "", duration: float = 5.0) -> void:
	# Empty text is valid for silence markers between lines; push a 1 s blank toast
	# so Feedback doesn't get confused.
	var effective_text: String = text if text != "" else "…"
	var effective_duration: float = duration if text != "" else 1.0
	_push_to_feedback(effective_text, effective_duration)
	if voice_clip != "":
		_play_voice(voice_clip)


func inject_with_typewriter(text: String, _speed: float = 0.04) -> void:
	# Phase-1 placeholder — full typewriter effect is deferred to Phase 2.
	# Proxying here keeps Layer 2 call sites stable for when it's implemented.
	inject_notification(text, "")


# Clears the voice cache — call if new .ogg files are dropped in during a session.
# In normal prod flow the cache starts empty and _play_voice lazy-loads on demand.
func clear_voice_cache() -> void:
	_voice_cache.clear()


# --- Internals ---

func _push_to_feedback(text: String, _duration: float) -> void:
	# Narrator uses kind "info" (neutral) so it doesn't look like a gameplay event.
	if Feedback != null and Feedback.has_method("toast"):
		Feedback.toast(text, "info")
		return
	# Headless / pruned tree — log the line so --test output shows it.
	push_warning("[Narrator] %s" % text)


func _play_voice(voice_clip: String) -> void:
	if _audio_player == null:
		return
	var stream: AudioStream = _load_voice(voice_clip)
	if stream == null:
		return
	# Layer 0 whisper bleeding_* clips play softer to preserve the "near-threshold"
	# tone after Anton's master normalisation. Detected by filename prefix so the
	# Injector stays decoupled from Narrator.REACTION_MAP shape.
	_audio_player.volume_db = WHISPER_VOLUME_DB if voice_clip.begins_with("voice_bleeding_") else NORMAL_VOLUME_DB
	_audio_player.stop()
	_audio_player.stream = stream
	_audio_player.play()


# Lifts the cat ambient slightly during Layer 0 — the studio is still "ordinary"
# while the whisper begins. Callable from FinaleManager on layer change.
func set_cat_ambient_layer0(active: bool) -> void:
	if _cat_ambient_player == null:
		return
	_cat_ambient_player.volume_db = CAT_AMBIENT_LAYER0_DB if active else CAT_AMBIENT_BASE_DB


func _load_voice(voice_clip: String) -> AudioStream:
	if _voice_cache.has(voice_clip):
		return _voice_cache[voice_clip]
	var path: String = "res://assets/voice/%s.ogg" % voice_clip
	if not ResourceLoader.exists(path):
		# Not recorded yet — cache null so we don't hit the disk again.
		_voice_cache[voice_clip] = null
		return null
	var stream: Resource = load(path)
	if stream == null or not (stream is AudioStream):
		_voice_cache[voice_clip] = null
		return null
	_voice_cache[voice_clip] = stream
	return stream
