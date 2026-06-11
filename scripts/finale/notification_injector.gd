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

# Structured diagnostic log + dev-beep fallback flag. Mirrors
# Narrator.DEBUG_VOICE_LOG so the whole chain (react → injector → audio bus)
# logs at the same level. Off in release builds (export); F5 / headless see it.
# A `var` (not `const`) so the initialiser can read OS at autoload time.
var DEBUG_VOICE_LOG: bool = OS.is_debug_build()

# Dev-beep parameters — short 880 Hz sine triggered when a voice clip is
# missing in debug builds. Quieter than the normal narrator volume so it
# reads as "diagnostic, not narrator". 0.2 s is long enough to notice
# without overlapping the next reaction (REACTION_COOLDOWN_SEC = 2.0 s).
const DEV_BEEP_FREQ_HZ: float = 880.0
const DEV_BEEP_DURATION_SEC: float = 0.2
const DEV_BEEP_VOLUME_DB: float = -12.0
const DEV_BEEP_SAMPLE_RATE: int = 22050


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
	# P38-B: audit the bus chain on autoload boot so silence at runtime has a
	# paper trail. Anton reads the console at session start and knows whether
	# the Narrator bus is muted / silenced / routed to a dead send.
	_audit_narrator_bus()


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


# Length of a voice clip in seconds, 0.0 when the clip is missing or empty.
# Ending scenes size their beat pauses from this so a line is never cut
# mid-word by the next react() (the shared player stops the running stream).
func voice_length_of(voice_clip: String) -> float:
	if voice_clip == "":
		return 0.0
	var stream: AudioStream = _load_voice(voice_clip)
	if stream == null or not stream.has_method("get_length"):
		return 0.0
	return stream.get_length()


# --- Internals ---

func _push_to_feedback(text: String, duration: float, is_narrator: bool = false) -> void:
	# Narrator-marked lines route through the unified Feedback entrypoint with
	# kind="narrator" so the in-finale gate lets them through; everything else
	# is "gameplay" and gets suppressed during the layered finale. duration
	# used to be dropped on the floor — now it lands in opts and reaches the
	# actual dwell timer (E2: silence markers stay short, normal lines hold).
	var kind: String = NARRATOR_TOAST_KIND if is_narrator else "gameplay"
	if Feedback != null and Feedback.has_method("toast"):
		Feedback.toast(text, {"kind": kind, "duration": duration})
		return
	# Headless / pruned tree — log the line so --test output shows it.
	push_warning("[Narrator] %s" % text)


func _play_voice(voice_clip: String) -> void:
	if _audio_player == null:
		if DEBUG_VOICE_LOG:
			print("[NotificationInjector._play_voice] clip=%s → REJECT reason=player_null" % voice_clip)
		return
	var path: String = "res://assets/voice/%s.ogg" % voice_clip
	var resource_exists: bool = ResourceLoader.exists(path)
	var stream: AudioStream = _load_voice(voice_clip)
	if stream == null:
		if DEBUG_VOICE_LOG:
			print("[NotificationInjector._play_voice] clip=%s resource_exists=%s → MISS reason=%s" % [
				voice_clip,
				str(resource_exists),
				"file_absent" if not resource_exists else "load_failed_or_wrong_type",
			])
		# Dev-beep fallback — only in debug builds. Silence in release means
		# "asset not recorded yet" (graceful); beep in debug means "react fired,
		# asset missing". Distinguishes the two failure modes for QA.
		if OS.is_debug_build():
			_play_dev_beep()
		return
	# Layer 0 whisper bleeding_* clips play softer to preserve the "near-threshold"
	# tone after Anton's master normalisation. Detected by filename prefix so the
	# Injector stays decoupled from Narrator.REACTION_MAP shape.
	var vol_db: float = WHISPER_VOLUME_DB if voice_clip.begins_with("voice_bleeding_") else NORMAL_VOLUME_DB
	_audio_player.volume_db = vol_db
	_audio_player.stop()
	_audio_player.stream = stream
	_audio_player.play()
	if DEBUG_VOICE_LOG:
		var length_s: float = stream.get_length() if stream.has_method("get_length") else -1.0
		var bus_idx: int = AudioServer.get_bus_index(String(NARRATOR_BUS))
		var bus_mute: bool = AudioServer.is_bus_mute(bus_idx) if bus_idx >= 0 else true
		var bus_vol: float = AudioServer.get_bus_volume_db(bus_idx) if bus_idx >= 0 else -80.0
		var bus_send: String = AudioServer.get_bus_send(bus_idx) if bus_idx >= 0 else "(none)"
		print("[NotificationInjector._play_voice] clip=%s stream=%s length=%.2fs vol_db=%.1f bus=%s(idx=%d, mute=%s, vol=%.1fdB, send=%s) → play()" % [
			voice_clip,
			stream.get_class(),
			length_s,
			vol_db,
			String(NARRATOR_BUS),
			bus_idx,
			str(bus_mute),
			bus_vol,
			bus_send,
		])


# Lifts the cat ambient slightly during Layer 0 — the studio is still "ordinary"
# while the whisper begins. Callable from FinaleManager on layer change.
func set_cat_ambient_layer0(active: bool) -> void:
	if _cat_ambient_player == null:
		return
	_cat_ambient_player.volume_db = CAT_AMBIENT_LAYER0_DB if active else CAT_AMBIENT_BASE_DB


# P38-B: bus chain audit. Prints Narrator / Master state at boot and warns
# loud when either is muted or silenced — Anton sees the cause in the console
# before the first F5 line ever fires. WARN, not push_warning: this is
# diagnostic context, not a code bug.
func _audit_narrator_bus() -> void:
	if not DEBUG_VOICE_LOG:
		return
	var narrator_idx: int = AudioServer.get_bus_index(String(NARRATOR_BUS))
	var master_idx: int = AudioServer.get_bus_index("Master")
	if narrator_idx < 0:
		print("[NotificationInjector] WARNING: Narrator bus NOT FOUND — react() will be silent")
		return
	var n_mute: bool = AudioServer.is_bus_mute(narrator_idx)
	var n_vol: float = AudioServer.get_bus_volume_db(narrator_idx)
	var n_send: String = AudioServer.get_bus_send(narrator_idx)
	var m_mute: bool = AudioServer.is_bus_mute(master_idx) if master_idx >= 0 else true
	var m_vol: float = AudioServer.get_bus_volume_db(master_idx) if master_idx >= 0 else -80.0
	print("[NotificationInjector] Narrator bus: idx=%d, mute=%s, volume=%.1fdB, send=%s" % [narrator_idx, str(n_mute), n_vol, n_send])
	print("[NotificationInjector] Master bus: idx=%d, mute=%s, volume=%.1fdB" % [master_idx, str(m_mute), m_vol])
	var effective_db: float = n_vol + m_vol
	print("[NotificationInjector] Effective volume_chain: Narrator(%.1fdB) → Master(%.1fdB) = %.1fdB" % [n_vol, m_vol, effective_db])
	# Loud warnings if anything in the chain mutes / silences the voice.
	if n_mute:
		print("[NotificationInjector] WARNING: Narrator bus muted — react() calls will be silent")
	if m_mute:
		print("[NotificationInjector] WARNING: Master bus muted — entire game audio silent")
	if n_vol <= -60.0:
		print("[NotificationInjector] WARNING: Narrator volume %.1fdB ≈ inaudible" % n_vol)
	if m_vol <= -60.0:
		print("[NotificationInjector] WARNING: Master volume %.1fdB ≈ inaudible" % m_vol)
	# Confirm the send chain reaches Master — a typo'd send would make the bus
	# silent even at 0 dB. Master bus is always idx=0 by Godot convention.
	if n_send != "Master":
		print("[NotificationInjector] WARNING: Narrator bus send is '%s', not 'Master' — output may not reach speakers" % n_send)
	# SettingsManager controls Music/SFX volumes only — Narrator bus is NOT
	# tied to the settings sliders. Log so Anton knows turning down "volume"
	# in settings has no effect on Narrator output (and vice versa).
	print("[NotificationInjector] Narrator bus is independent of SettingsManager volumes (music/sfx only)")


# P38-B: short 880 Hz sine fallback for missing voice clips in debug builds.
# Generated procedurally (mirrors Audio._gen_sine) so the injector doesn't
# need an extra .ogg dependency. Routed through the same _audio_player so
# the bus chain audit covers the beep too.
func _play_dev_beep() -> void:
	if _audio_player == null:
		return
	var n: int = int(DEV_BEEP_SAMPLE_RATE * DEV_BEEP_DURATION_SEC)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	for i in n:
		# Linear attack+decay envelope, 5% attack — same shape as Audio._gen_sine.
		var t: float = float(i) / float(n)
		var env: float = (t / 0.05) if t < 0.05 else (1.0 - (t - 0.05) / 0.95)
		samples[i] = 0.4 * env * sin(TAU * DEV_BEEP_FREQ_HZ * float(i) / float(DEV_BEEP_SAMPLE_RATE))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = DEV_BEEP_SAMPLE_RATE
	wav.stereo = false
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var s: int = int(clamp(samples[i], -1.0, 1.0) * 32767.0)
		bytes[i * 2] = s & 0xFF
		bytes[i * 2 + 1] = (s >> 8) & 0xFF
	wav.data = bytes
	_audio_player.stop()
	_audio_player.volume_db = DEV_BEEP_VOLUME_DB
	_audio_player.stream = wav
	_audio_player.play()
	if DEBUG_VOICE_LOG:
		print("[NotificationInjector._play_dev_beep] 880Hz 0.2s → play() (debug build, voice missing)")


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
