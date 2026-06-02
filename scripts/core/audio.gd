extends Node

# Autoload "Audio". Plays SFX from real .ogg cues under res://assets/sfx/ when
# available and falls back to procedural PCM (sine/square/triangle) when a cue
# file is missing — so the existing call-site keys keep working even on a fresh
# checkout. Music currently uses a silent procedural loop; era loops will be
# swapped in via apply_music_for_era() once Suno-generated tracks land under
# res://assets/music/era_<key>_loop.ogg.
#
# Public API (stable — call sites must not change):
#   Audio.play_sfx(key: String)              — one-shot sound effect
#   Audio.play_music(key: String)            — background music (with fade)
#   Audio.stop_music()                       — stop music
#   Audio.set_music_volume(db: float)
#   Audio.set_sfx_volume(db: float)
#   Audio.apply_music_for_era(era_id: String) — fade to era loop (no-op if absent)
#
# Internal SFX keys (game code already calls these):
#   "tick_a" "tick_b" "tick_c" "tick_d"  — work-tick, 4 variants (round-robin
#                                          on play_sfx("tick"))
#   "release"     — game shipped
#   "hire"        — hired employee
#   "event"       — life event
#   "click"       — UI button
#   "click_b"     — alternate click
#   "era_change"  — era transition
#   "achievement" — extra cue (no current call sites; API ready for milestones)
#
# Music keys: "menu"  "game"  + era loops (resolved via apply_music_for_era).
#
# Bus topology: Master -> Music, Master -> SFX (both created programmatically
# at startup if absent — keeps the project free of a default_bus_layout.tres,
# mirroring NotificationInjector._ensure_narrator_bus()). Volumes flow from
# SettingsManager via set_music_volume / set_sfx_volume during its own _ready
# (autoload order: Audio first, SettingsManager next).
#
# Era music wiring: subscribed to EraThemeManager.theme_changed via deferred
# connect (EraThemeManager autoloads after Audio).
#
# Caller for apply_music_for_era when a smoother integration is needed:
#   studio_room.gd::_finalize_era_crossfade -> Audio.apply_music_for_era(new_era_id)
# (out of scope here; current wiring listens to EraThemeManager directly.)

const SAMPLE_RATE: int = 22050   # Hz; sufficient for procedural placeholders

const MUSIC_BUS  := "Music"
const SFX_BUS    := "SFX"

const MUSIC_DB_DEFAULT := -12.0
const SFX_DB_DEFAULT   := -6.0

const FADE_DURATION := 0.8       # seconds for music fade-out on track switch

# SFX key -> .ogg cue filename under res://assets/sfx/.
# tick_a..d split across 4 cues to keep the existing perceptual variety
# (work-tick used to be 4 distinct procedural pitches); secondary/alternate
# events route to the closest cue from the 8-cue chiptune palette.
const SFX_OGG_MAP: Dictionary = {
	"tick_a":      "click.ogg",
	"tick_b":      "nav.ogg",
	"tick_c":      "pop.ogg",
	"tick_d":      "hit.ogg",
	"click":       "click.ogg",
	"click_b":     "nav.ogg",
	"hire":        "hire.ogg",
	"event":       "pop.ogg",   # no dedicated 'event' cue — pop reads as alert
	"release":     "release.ogg",
	"era_change":  "era.ogg",
	"achievement": "achievement.ogg",
}

# Era id -> short key used in res://assets/music/era_<key>_loop.ogg.
# Mirrors the cover/skin mapping so a single naming convention covers art+audio.
const ERA_MUSIC_KEY_MAP: Dictionary = {
	"era_dawn":   "dawn",
	"era_8bit":   "bit",
	"era_16bit":  "16bit",
	"era_cd":     "cd",
	"era_online": "online",
	"era_modern": "streaming",
	"era_future": "future",
}

var _music_player: AudioStreamPlayer
var _sfx_pool:    Array[AudioStreamPlayer] = []
var _sfx_pool_size := 6

# Procedural placeholder streams (PCM) — used as fallback when a cue file is
# missing, and as the source for music ("menu"/"game") until Suno tracks land.
var _streams: Dictionary = {}        # key -> AudioStreamWAV

# Real .ogg cues, loaded once on startup and reused for the lifetime of the
# session. Key: SFX_OGG_MAP key -> AudioStream (OggVorbis).
var _sfx_streams: Dictionary = {}    # key -> AudioStream

# Era music loops, lazily cached on first apply_music_for_era() request.
# Key: era_id -> AudioStream or null (null means "tried, file absent").
var _era_music_cache: Dictionary = {}

var _tick_seq: int = 0          # round-robin cursor for work-tick variants 0..3

var _music_volume_db: float = MUSIC_DB_DEFAULT
var _sfx_volume_db:   float = SFX_DB_DEFAULT

var _current_era_music_id: String = ""


func _ready() -> void:
	_setup_audio_buses()
	_build_players()
	_generate_all_streams()
	_load_sfx_ogg_cache()
	_connect_game_signals()
	# EraThemeManager autoloads after Audio — connect on the next frame so the
	# autoload exists. Safe no-op if it never registers (headless smoke etc.).
	call_deferred("_connect_era_theme_signal")


func play_sfx(key: String) -> void:
	# "tick" resolves to round-robin a/b/c/d automatically
	var resolved_key := key
	if key == "tick":
		var variants := ["tick_a", "tick_b", "tick_c", "tick_d"]
		resolved_key = variants[_tick_seq % 4]
		_tick_seq += 1

	var stream: AudioStream = _resolve_sfx_stream(resolved_key)
	if stream == null:
		push_warning("[Audio] unknown sfx key: %s" % resolved_key)
		return

	var player := _get_free_sfx_player()
	if player == null:
		return  # pool busy — skip rather than block
	player.stream = stream
	player.play()


func play_music(key: String) -> void:
	if not _streams.has(key):
		push_warning("[Audio] unknown music key: %s" % key)
		return
	if _music_player.playing and _music_player.stream == _streams[key]:
		return  # already playing this track
	_music_player.stream = _streams[key]
	_music_player.volume_db = _music_volume_db
	_music_player.play()


func stop_music() -> void:
	if not _music_player.playing:
		return
	var tw := create_tween()
	tw.tween_property(_music_player, "volume_db", -80.0, FADE_DURATION)
	tw.tween_callback(_music_player.stop)


# Swaps the music player onto the era loop with a fade-out/in. No-op if the
# era key is unmapped or the .ogg file is absent — keeps the procedural music
# already playing (or silence) rather than yanking it.
func apply_music_for_era(era_id: String) -> void:
	if era_id == _current_era_music_id:
		return
	var stream: AudioStream = _get_era_music_stream(era_id)
	if stream == null:
		# Graceful: warn once per era (cache stores the negative result too).
		return
	_current_era_music_id = era_id
	_crossfade_music_to(stream)


func set_music_volume(db: float) -> void:
	_music_volume_db = db
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(MUSIC_BUS), db)


func set_sfx_volume(db: float) -> void:
	_sfx_volume_db = db
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(SFX_BUS), db)


# Programmatic bus add — mirrors NotificationInjector._ensure_narrator_bus()
# so the project ships without a default_bus_layout.tres while still routing
# music/SFX through dedicated faders. Master always exists by default.
func _setup_audio_buses() -> void:
	_ensure_bus(MUSIC_BUS, MUSIC_DB_DEFAULT)
	_ensure_bus(SFX_BUS,   SFX_DB_DEFAULT)


func _ensure_bus(bus_name: String, default_db: float) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	var idx: int = AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")
	AudioServer.set_bus_volume_db(idx, default_db)


func _build_players() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = MUSIC_BUS
	_music_player.volume_db = _music_volume_db
	add_child(_music_player)

	# Pool of 6 players allows simultaneous SFX without allocation per frame.
	for i in _sfx_pool_size:
		var p := AudioStreamPlayer.new()
		p.bus = SFX_BUS
		p.volume_db = _sfx_volume_db
		add_child(p)
		_sfx_pool.append(p)


func _get_free_sfx_player() -> AudioStreamPlayer:
	for p in _sfx_pool:
		if not p.playing:
			return p
	return null   # all slots busy — caller drops the sound


# Prefers a real .ogg cue when it loaded successfully; falls back to the
# procedural PCM stream so the call site keeps working on a fresh checkout
# without sfx assets.
func _resolve_sfx_stream(key: String) -> AudioStream:
	if _sfx_streams.has(key):
		return _sfx_streams[key]
	if _streams.has(key):
		return _streams[key]
	return null


# Loads .ogg cues once at startup. Missing files are skipped silently — the
# PCM fallback in _streams covers those keys.
func _load_sfx_ogg_cache() -> void:
	for key in SFX_OGG_MAP.keys():
		var path := "res://assets/sfx/%s" % SFX_OGG_MAP[key]
		if not ResourceLoader.exists(path):
			continue
		var stream: Resource = load(path)
		if stream == null or not (stream is AudioStream):
			continue
		_sfx_streams[key] = stream


# Returns the cached era music stream or loads it on first request. Stores
# null in the cache when the file is absent so repeated era changes do not
# hit the disk over and over.
func _get_era_music_stream(era_id: String) -> AudioStream:
	if _era_music_cache.has(era_id):
		return _era_music_cache[era_id]
	if not ERA_MUSIC_KEY_MAP.has(era_id):
		_era_music_cache[era_id] = null
		return null
	var key: String = ERA_MUSIC_KEY_MAP[era_id]
	var path := "res://assets/music/era_%s_loop.ogg" % key
	if not ResourceLoader.exists(path):
		_era_music_cache[era_id] = null
		return null
	var stream: Resource = load(path)
	if stream == null or not (stream is AudioStream):
		_era_music_cache[era_id] = null
		return null
	# OggVorbis streams expose a loop flag programmatically — set it so the
	# era loop seamlessly repeats even if the .import sidecar defaults to off.
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_era_music_cache[era_id] = stream
	return stream


func _crossfade_music_to(new_stream: AudioStream) -> void:
	if _music_player.stream == new_stream and _music_player.playing:
		return
	if _music_player.playing:
		var tw := create_tween()
		tw.tween_property(_music_player, "volume_db", -80.0, FADE_DURATION)
		tw.tween_callback(Callable(self, "_swap_music_stream").bind(new_stream))
	else:
		_swap_music_stream(new_stream)


func _swap_music_stream(new_stream: AudioStream) -> void:
	_music_player.stop()
	_music_player.stream = new_stream
	_music_player.volume_db = -80.0
	_music_player.play()
	var tw := create_tween()
	tw.tween_property(_music_player, "volume_db", _music_volume_db, FADE_DURATION)


func _connect_era_theme_signal() -> void:
	# EraThemeManager is the canonical source of era changes — subscribing here
	# means caller code (studio_room, era_wash, etc.) does not need to know
	# about the audio layer. No-op if the autoload is absent (e.g. headless
	# smoke tests that strip non-essential autoloads).
	var node: Node = get_node_or_null("/root/EraThemeManager")
	if node == null:
		return
	if not node.has_signal("theme_changed"):
		return
	if node.is_connected("theme_changed", Callable(self, "apply_music_for_era")):
		return
	node.connect("theme_changed", Callable(self, "apply_music_for_era"))


# Generates all streams once at startup.
func _generate_all_streams() -> void:
	# Work-tick: 4 pitch/waveform variants for perceptual variety
	_streams["tick_a"] = _gen_sine(440.0, 0.06, 0.18)   # A4 sine 60ms
	_streams["tick_b"] = _gen_sine(523.0, 0.06, 0.18)   # C5 sine 60ms
	_streams["tick_c"] = _gen_tri(392.0, 0.07, 0.22)    # G4 triangle 70ms
	_streams["tick_d"] = _gen_tri(494.0, 0.07, 0.22)    # B4 triangle 70ms

	_streams["click"]   = _gen_square(1000.0, 0.03, 0.35)  # 1kHz square 30ms
	_streams["click_b"] = _gen_square(800.0,  0.03, 0.30)  # 800Hz square 30ms

	_streams["hire"] = _gen_sine(880.0, 0.15, 0.50)

	# Descending minor third (two-note alert)
	_streams["event"] = _gen_two_tone(660.0, 550.0, 0.10, 0.08, 0.35)

	_streams["release"] = _gen_arpeggio([261.6, 329.6, 392.0], 0.09, 0.12, 0.45)

	# Wider C4-E4-G4-C5 arpeggio for era transitions
	_streams["era_change"] = _gen_arpeggio([261.6, 329.6, 392.0, 523.2], 0.12, 0.14, 0.55)

	# Procedural milestone arpeggio — fallback when achievement.ogg is missing.
	_streams["achievement"] = _gen_arpeggio([523.2, 659.3, 784.0, 1046.5], 0.10, 0.11, 0.50)

	_streams["menu"] = _gen_ambient_loop(4.0)
	_streams["game"] = _gen_ambient_loop(4.0)

	for key in ["menu", "game"]:
		var s: AudioStreamWAV = _streams[key]
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = s.get_length() * SAMPLE_RATE


# Builds an AudioStreamWAV from a PackedFloat32Array of mono 16-bit samples.
func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format    = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate  = SAMPLE_RATE
	wav.stereo    = false

	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var s := int(clamp(samples[i], -1.0, 1.0) * 32767.0)
		bytes[i * 2]     = s & 0xFF
		bytes[i * 2 + 1] = (s >> 8) & 0xFF
	wav.data = bytes
	return wav


# Linear attack+decay envelope.
func _envelope(i: int, total: int, attack_frac: float) -> float:
	var t := float(i) / float(total)
	var attack_end := attack_frac
	if t < attack_end:
		return t / attack_end
	else:
		return 1.0 - (t - attack_end) / (1.0 - attack_end)


func _gen_sine(freq: float, amplitude: float, duration_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var env := _envelope(i, n, 0.05)
		samples[i] = amplitude * env * sin(TAU * freq * float(i) / SAMPLE_RATE)
	return _make_wav(samples)


func _gen_tri(freq: float, amplitude: float, duration_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var env := _envelope(i, n, 0.04)
		var phase := fmod(float(i) * freq / SAMPLE_RATE, 1.0)
		# Piecewise triangle formula: rise [0,0.25], fall [0.25,0.75], rise [0.75,1]
		var tri := (2.0 * phase - 1.0) if phase < 0.5 else (3.0 - 2.0 * phase * 2.0)
		if phase < 0.25:
			tri = 4.0 * phase
		elif phase < 0.75:
			tri = 2.0 - 4.0 * phase
		else:
			tri = 4.0 * phase - 4.0
		samples[i] = amplitude * env * tri
	return _make_wav(samples)


func _gen_square(freq: float, amplitude: float, duration_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var env := _envelope(i, n, 0.02)
		var phase := fmod(float(i) * freq / SAMPLE_RATE, 1.0)
		var sq := 1.0 if phase < 0.5 else -1.0
		samples[i] = amplitude * env * sq
	return _make_wav(samples)


func _gen_two_tone(freq1: float, freq2: float,
		amp: float, note_dur_s: float, total_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * total_s)
	var n1 := int(SAMPLE_RATE * note_dur_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var freq := freq1 if i < n1 else freq2
		var local_i := i if i < n1 else i - n1
		var local_n := n1
		var env := _envelope(local_i, local_n, 0.05)
		samples[i] = amp * env * sin(TAU * freq * float(i) / SAMPLE_RATE)
	return _make_wav(samples)


func _gen_arpeggio(freqs: Array, note_amp: float, note_dur_s: float,
		total_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * total_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var note_samples := int(SAMPLE_RATE * note_dur_s)
	for fi in freqs.size():
		var start := fi * note_samples
		var freq: float = freqs[fi]
		for j in note_samples:
			var idx := start + j
			if idx >= n:
				break
			var env := _envelope(j, note_samples, 0.08)
			samples[idx] = note_amp * env * sin(TAU * freq * float(j) / SAMPLE_RATE)
	return _make_wav(samples)


# Silence loop — placeholder until real tracks arrive.
# The original sus-chord had a bad loop point causing a click every ~2s.
# Replacing with silence eliminates the discontinuity.
func _gen_ambient_loop(duration_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	return _make_wav(samples)


func _connect_game_signals() -> void:
	if GameState.has_signal("project_released"):
		GameState.project_released.connect(_on_project_released)

	if GameState.has_signal("life_event_pending"):
		GameState.life_event_pending.connect(_on_life_event_pending)

	if GameState.has_signal("team_changed"):
		GameState.team_changed.connect(_on_team_changed)

	# employee_left fires only on departure; team_changed fires on both hire and
	# departure. Using both lets us play hire-ping for hires without triggering it
	# on departures.
	if GameState.has_signal("employee_left"):
		GameState.employee_left.connect(_on_employee_left)


func _on_project_released(_released_game) -> void:
	play_sfx("release")


func _on_life_event_pending(_event: Dictionary) -> void:
	play_sfx("event")


# employee_left fires BEFORE team_changed inside remove_employee.
# Deferring by one frame lets _on_employee_left set _last_left_frame first.
var _last_left_frame: int = -1

func _on_team_changed() -> void:
	call_deferred("_check_hire_sound")


func _check_hire_sound() -> void:
	if _last_left_frame >= Engine.get_process_frames() - 1:
		return  # departure, not a hire
	play_sfx("hire")


func _on_employee_left(_employee, _reason: String) -> void:
	_last_left_frame = Engine.get_process_frames()
	# No sound on departure — fanfare on a bad event feels wrong.
