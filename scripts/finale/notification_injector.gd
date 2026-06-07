extends Node

# NotificationInjector (autoload "NotificationInjector").
#
# Narrator-to-player channel. Bypasses EventsManager (which handles normal
# in-game events) and writes directly to Feedback.toast, while playing the
# corresponding .ogg via a built-in AudioStreamPlayer.
#
# API:
#   NotificationInjector.inject_notification(text, voice_clip = "", duration = 5.0,
#                                            is_narrator = false)
#       Shows a notification and plays the voice clip if the file exists.
#       voice_clip — basename without extension, e.g. "voice_try_close".
#       Resolved to "res://assets/voice/<voice_clip>.ogg". Missing files are silently
#       skipped; the text notification is shown regardless.
#       is_narrator — set to true by Narrator.react / Layer0Publication so the
#       finale toast gate (FeedbackLayer.toast, phase_0_ui._show_toast) lets the
#       line through. Gameplay call sites leave it false and get suppressed while
#       the layered finale is active.
#
#   NotificationInjector.inject_with_typewriter(text, speed = 0.04)
#       Typewriter reveal of `text` directly inside the topmost finale modal's
#       prompt label, character by character. Falls back to a plain inject_notification
#       call if no finale prompt is currently mounted (e.g. early Layer 0 toast,
#       headless tests). Used by Layer 2 / Layer 3 beats that want the text to
#       appear inside the narrator card, not as a HUD toast.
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

# Toast `kind` used for narrator lines. FeedbackLayer.toast and
# phase_0_ui._show_toast let this kind through their finale gate; everything
# else is suppressed while the layered finale is active.
const NARRATOR_TOAST_KIND: String = "narrator"

# Typewriter cadence — ~30 ms/char gives the prompt a deliberate, intimate
# reveal without dragging long lines past the player's attention span.
const TYPEWRITER_INTERVAL_SEC: float = 0.035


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

func inject_notification(text: String, voice_clip: String = "", duration: float = 5.0, is_narrator: bool = false) -> void:
	# Empty text is valid for silence markers between lines; push a 1 s blank toast
	# so Feedback doesn't get confused.
	var effective_text: String = text if text != "" else "…"
	var effective_duration: float = duration if text != "" else 1.0
	_push_to_feedback(effective_text, effective_duration, is_narrator)
	if voice_clip != "":
		_play_voice(voice_clip)


# Typewriter reveal inside a finale modal prompt. Looks up the active
# phase_0_ui via the "phase_ui" group and asks it to start a per-character
# fill on its current prompt label. Plays the optional voice in parallel.
# Falls back to a regular inject_notification (HUD toast) if no prompt is
# mounted — keeps Layer 0 publication-style beats working unchanged.
func inject_with_typewriter(text: String, voice_clip: String = "", speed: float = TYPEWRITER_INTERVAL_SEC) -> void:
	if voice_clip != "":
		_play_voice(voice_clip)
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var ui_nodes: Array = tree.get_nodes_in_group("phase_ui")
	for n in ui_nodes:
		if n != null and n.has_method("finale_typewriter_to_prompt"):
			n.call("finale_typewriter_to_prompt", text, speed)
			return
	# No prompt mounted — fall back to a narrator-kind HUD toast so the line
	# still reaches the player (Layer 0 publication / headless tests).
	inject_notification(text, "", 5.0, true)


# Clears the voice cache — call if new .ogg files are dropped in during a session.
# In normal prod flow the cache starts empty and _play_voice lazy-loads on demand.
func clear_voice_cache() -> void:
	_voice_cache.clear()


# --- Internals ---

func _push_to_feedback(text: String, _duration: float, is_narrator: bool = false) -> void:
	# Narrator-marked lines use NARRATOR_TOAST_KIND so FeedbackLayer.toast's
	# in-finale gate lets them through. Non-narrator calls (legacy / dev) use
	# "info" and are subject to the gate like every other gameplay toast.
	var kind: String = NARRATOR_TOAST_KIND if is_narrator else "info"
	if Feedback != null and Feedback.has_method("toast"):
		Feedback.toast(text, kind)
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
