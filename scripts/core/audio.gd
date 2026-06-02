extends Node

# Autoload "Audio". All sounds are generated procedurally from PCM
# (sine/square/triangle) — no external asset files required. Real assets
# can be swapped in later by replacing _streams[key].
#
# Public API:
#   Audio.play_sfx(key: String)      — one-shot sound effect
#   Audio.play_music(key: String)    — background music (with fade)
#   Audio.stop_music()               — stop music
#   Audio.set_music_volume(db: float)
#   Audio.set_sfx_volume(db: float)
#
# SFX keys: "tick_a" "tick_b" "tick_c" "tick_d"  (work-tick, 4 variants)
#            "release"    — game shipped (C-E-G arpeggio)
#            "hire"       — hired employee (880 Hz ping)
#            "event"      — life event (two-note alert)
#            "click"      — UI button (short square click)
#            "click_b"    — alternate click
#            "era_change" — era transition (wide fanfare)
#
# Music keys: "menu"  "game"
#
# Work-tick variety: play_sfx("tick") auto-cycles a/b/c/d.
# Direct "tick_a".."tick_d" also work.

const SAMPLE_RATE: int = 22050   # Hz; sufficient for procedural placeholders

const MUSIC_BUS  := "Music"
const SFX_BUS    := "SFX"

const MUSIC_DB_DEFAULT := -12.0
const SFX_DB_DEFAULT   := -6.0

const FADE_DURATION := 0.8       # seconds for music fade-out on track switch

var _music_player: AudioStreamPlayer
var _sfx_pool:    Array[AudioStreamPlayer] = []
var _sfx_pool_size := 6

var _streams: Dictionary = {}   # key -> AudioStreamWAV

var _tick_seq: int = 0          # round-robin cursor for work-tick variants 0..3

var _music_volume_db: float = MUSIC_DB_DEFAULT
var _sfx_volume_db:   float = SFX_DB_DEFAULT


func _ready() -> void:
	_setup_audio_buses()
	_build_players()
	_generate_all_streams()
	_connect_game_signals()


func play_sfx(key: String) -> void:
	# "tick" resolves to round-robin a/b/c/d automatically
	var resolved_key := key
	if key == "tick":
		var variants := ["tick_a", "tick_b", "tick_c", "tick_d"]
		resolved_key = variants[_tick_seq % 4]
		_tick_seq += 1

	if not _streams.has(resolved_key):
		push_warning("[Audio] unknown sfx key: %s" % resolved_key)
		return

	var player := _get_free_sfx_player()
	if player == null:
		return  # pool busy — skip rather than block
	player.stream = _streams[resolved_key]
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


func set_music_volume(db: float) -> void:
	_music_volume_db = db
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(MUSIC_BUS), db)


func set_sfx_volume(db: float) -> void:
	_sfx_volume_db = db
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(SFX_BUS), db)


func _setup_audio_buses() -> void:
	if AudioServer.get_bus_index(MUSIC_BUS) == -1:
		AudioServer.add_bus()
		var idx := AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(idx, MUSIC_BUS)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, MUSIC_DB_DEFAULT)

	if AudioServer.get_bus_index(SFX_BUS) == -1:
		AudioServer.add_bus()
		var idx := AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(idx, SFX_BUS)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, SFX_DB_DEFAULT)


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
