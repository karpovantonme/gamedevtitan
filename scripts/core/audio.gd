extends Node

# Audio — базовый звуковой слой. Проход 8 / Этап 2.
#
# Autoload "Audio". Генерирует все звуки процедурно (PCM sine/square/triangle)
# прямо в памяти — не зависит от внешних файлов. Для Фазы 1 / плейсхолдер-уровня
# это достаточно; реальные ассеты подключаются в Фазе 2 заменой _streams[key].
#
# Публичный API:
#   Audio.play_sfx(key: String)           — разовый звуковой эффект
#   Audio.play_music(key: String)         — фоновая музыка (fade)
#   Audio.stop_music()                    — остановить музыку
#   Audio.set_music_volume(db: float)     — громкость музыки (для экрана настроек)
#   Audio.set_sfx_volume(db: float)       — громкость SFX
#
# SFX keys: "tick_a" "tick_b" "tick_c" "tick_d"  (work-tick, 4 варианта)
#            "release"  — выпуск игры (arpeggio C-E-G)
#            "hire"     — найм сотрудника (ping 880 Hz)
#            "event"    — life-event (внимание, 2 ноты)
#            "click"    — UI кнопка (короткий square-click)
#            "click_b"  — альтернативный click
#            "era_change" — смена эпохи (широкая фанфара)
#
# Music keys: "menu"  "game"
#
# Разнообразие work-tick: play_sfx("tick") автоматически выбирает a/b/c/d
# по очереди. Прямые "tick_a".."tick_d" тоже работают.

# --- константы ---

const SAMPLE_RATE: int = 22050   # Гц; достаточно для плейсхолдеров

const MUSIC_BUS  := "Music"
const SFX_BUS    := "SFX"

const MUSIC_DB_DEFAULT := -12.0
const SFX_DB_DEFAULT   := -6.0

const FADE_DURATION := 0.8       # секунды для fade-out музыки при смене

# --- внутреннее состояние ---

var _music_player: AudioStreamPlayer
var _sfx_pool:    Array[AudioStreamPlayer] = []
var _sfx_pool_size := 6

var _streams: Dictionary = {}   # key -> AudioStreamWAV

var _tick_seq: int = 0          # циклический указатель work-tick 0..3

var _music_volume_db: float = MUSIC_DB_DEFAULT
var _sfx_volume_db:   float = SFX_DB_DEFAULT


# ===========================================================================
# _ready
# ===========================================================================

func _ready() -> void:
	_setup_audio_buses()
	_build_players()
	_generate_all_streams()
	_connect_game_signals()


# ===========================================================================
# Публичный API
# ===========================================================================

func play_sfx(key: String) -> void:
	# Поддержка "tick" → автоматический round-robin a/b/c/d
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
		return  # пул занят, пропускаем (не блокируем)
	player.stream = _streams[resolved_key]
	player.play()


func play_music(key: String) -> void:
	if not _streams.has(key):
		push_warning("[Audio] unknown music key: %s" % key)
		return
	if _music_player.playing and _music_player.stream == _streams[key]:
		return  # уже играет этот трек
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


# ===========================================================================
# Настройка шин AudioServer
# ===========================================================================

func _setup_audio_buses() -> void:
	# Music шина
	if AudioServer.get_bus_index(MUSIC_BUS) == -1:
		AudioServer.add_bus()
		var idx := AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(idx, MUSIC_BUS)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, MUSIC_DB_DEFAULT)

	# SFX шина
	if AudioServer.get_bus_index(SFX_BUS) == -1:
		AudioServer.add_bus()
		var idx := AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(idx, SFX_BUS)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, SFX_DB_DEFAULT)


# ===========================================================================
# AudioStreamPlayer'ы
# ===========================================================================

func _build_players() -> void:
	# Музыка — один плеер, loop
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = MUSIC_BUS
	_music_player.volume_db = _music_volume_db
	add_child(_music_player)

	# SFX пул — 6 плееров для параллельных эффектов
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
	return null   # все заняты — caller пропускает звук


# ===========================================================================
# Процедурная генерация PCM звуков
# ===========================================================================

# Главная точка — генерируем все стримы один раз при старте
func _generate_all_streams() -> void:
	# Work-tick: 4 варианта (разные частоты/формы)
	_streams["tick_a"] = _gen_sine(440.0, 0.06, 0.18)   # A4 sine 60ms
	_streams["tick_b"] = _gen_sine(523.0, 0.06, 0.18)   # C5 sine 60ms
	_streams["tick_c"] = _gen_tri(392.0, 0.07, 0.22)    # G4 triangle 70ms
	_streams["tick_d"] = _gen_tri(494.0, 0.07, 0.22)    # B4 triangle 70ms

	# UI click: 2 варианта
	_streams["click"]   = _gen_square(1000.0, 0.03, 0.35)  # 1kHz square 30ms
	_streams["click_b"] = _gen_square(800.0,  0.03, 0.30)  # 800Hz square 30ms

	# hire — приятный «пинг» (880 Hz sine, медленное затухание)
	_streams["hire"] = _gen_sine(880.0, 0.15, 0.50)

	# event — внимание: две ноты (descending minor third)
	_streams["event"] = _gen_two_tone(660.0, 550.0, 0.10, 0.08, 0.35)

	# release — мини-arpeggio C4-E4-G4
	_streams["release"] = _gen_arpeggio([261.6, 329.6, 392.0], 0.09, 0.12, 0.45)

	# era_change — C4-E4-G4-C5 arpeggio, длиннее и полнее
	_streams["era_change"] = _gen_arpeggio([261.6, 329.6, 392.0, 523.2], 0.12, 0.14, 0.55)

	# Фоновая музыка — процедурный ambient loop
	_streams["menu"] = _gen_ambient_loop(4.0)   # 4 секунды, зациклится через stream.loop
	_streams["game"] = _gen_ambient_loop(4.0)

	# Настройка loop для music стримов
	for key in ["menu", "game"]:
		var s: AudioStreamWAV = _streams[key]
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = s.get_length() * SAMPLE_RATE


# ---------------------------------------------------------------------------
# Примитивы генерации
# ---------------------------------------------------------------------------

# Создаёт AudioStreamWAV из PackedByteArray mono 16-bit samples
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


# Огибающая attack+decay (линейная)
func _envelope(i: int, total: int, attack_frac: float) -> float:
	var t := float(i) / float(total)
	var attack_end := attack_frac
	if t < attack_end:
		return t / attack_end
	else:
		return 1.0 - (t - attack_end) / (1.0 - attack_end)


# Sine wave с attack/decay envelope
# amplitude: пиковая амплитуда (0..1)
# duration_s: длительность в секундах
func _gen_sine(freq: float, amplitude: float, duration_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var env := _envelope(i, n, 0.05)
		samples[i] = amplitude * env * sin(TAU * freq * float(i) / SAMPLE_RATE)
	return _make_wav(samples)


# Triangle wave
func _gen_tri(freq: float, amplitude: float, duration_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var env := _envelope(i, n, 0.04)
		var phase := fmod(float(i) * freq / SAMPLE_RATE, 1.0)
		# triangle: 0→1 первые полпериода, 1→-1 следующие полпериода
		var tri := (2.0 * phase - 1.0) if phase < 0.5 else (3.0 - 2.0 * phase * 2.0)
		# точнее:
		if phase < 0.25:
			tri = 4.0 * phase
		elif phase < 0.75:
			tri = 2.0 - 4.0 * phase
		else:
			tri = 4.0 * phase - 4.0
		samples[i] = amplitude * env * tri
	return _make_wav(samples)


# Square wave (buzz, click-like)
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


# Две ноты последовательно (event/alarm sound)
func _gen_two_tone(freq1: float, freq2: float,
		amp: float, note_dur_s: float, total_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * total_s)
	var n1 := int(SAMPLE_RATE * note_dur_s)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var freq := freq1 if i < n1 else freq2
		# локальная огибающая каждой ноты
		var local_i := i if i < n1 else i - n1
		var local_n := n1
		var env := _envelope(local_i, local_n, 0.05)
		samples[i] = amp * env * sin(TAU * freq * float(i) / SAMPLE_RATE)
	return _make_wav(samples)


# Arpeggio — список частот, проигрываются последовательно
# note_amp: амплитуда каждой ноты
# note_dur: длительность одной ноты (сек)
# total: общая длина буфера (для тишины в конце)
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


# Процедурный ambient-loop: тихие sine ноты разной высоты, сменяются плавно.
# Генерирует duration_s секунд PCM.
func _gen_ambient_loop(duration_s: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration_s)
	var samples := PackedFloat32Array()
	samples.resize(n)

	# Четыре наложенных sine на тихой амплитуде
	# Ноты C3-G3-E3-B3 (гармоничный sus-chord)
	const FREQS := [130.8, 196.0, 164.8, 246.9]
	const AMP   := 0.08  # тихо — фон

	for i in n:
		var s := 0.0
		for fi in FREQS.size():
			# медленный LFO на амплитуде каждой ноты (0.1..1.0 Hz) для живости
			var lfo_rate := 0.1 + fi * 0.07
			var lfo := 0.5 + 0.5 * sin(TAU * lfo_rate * float(i) / SAMPLE_RATE)
			s += AMP * lfo * sin(TAU * FREQS[fi] * float(i) / SAMPLE_RATE)
		samples[i] = clamp(s, -1.0, 1.0)

	# Небольшой crossfade на стыке loop (последние 0.2s → первые 0.2s)
	var fade_n := int(SAMPLE_RATE * 0.2)
	for i in fade_n:
		var alpha := float(i) / float(fade_n)
		var head_i := i
		var tail_i := n - fade_n + i
		var head_v := samples[head_i]
		var tail_v := samples[tail_i]
		samples[tail_i] = lerp(tail_v, 0.0, alpha)          # tail → тишина
		samples[head_i] = lerp(0.0, head_v, alpha)          # head из тишины

	return _make_wav(samples)


# ===========================================================================
# Подписки на сигналы GameState
# ===========================================================================

func _connect_game_signals() -> void:
	# Сигналы GameState — подключаем через callable, guard'имся has_signal
	if GameState.has_signal("project_released"):
		GameState.project_released.connect(_on_project_released)

	if GameState.has_signal("life_event_pending"):
		GameState.life_event_pending.connect(_on_life_event_pending)

	if GameState.has_signal("team_changed"):
		GameState.team_changed.connect(_on_team_changed)

	# employee_left — более точный сигнал для hire-sound, но team_changed
	# эмитится и при найме, и при уходе. Используем employee_left для ухода
	# чтобы НЕ играть hire-sound при уходе.
	if GameState.has_signal("employee_left"):
		GameState.employee_left.connect(_on_employee_left)


# --- handlers ---

func _on_project_released(_released_game) -> void:
	play_sfx("release")


func _on_life_event_pending(_event: Dictionary) -> void:
	play_sfx("event")


# team_changed эмитится и при найме (add_employee) и при уходе (remove_employee).
# Чтобы отличить найм от ухода — смотрим employee_left: он приходит ТОЛЬКО при уходе.
# Поэтому: team_changed → hire-ping, но если в этом же кадре employee_left — пропустим.
# Простой флаг: если _last_left_frame == Engine.get_process_frames() — это уход.
var _last_left_frame: int = -1

func _on_team_changed() -> void:
	# Задержка 1 кадр — employee_left эмитится ДО team_changed (в remove_employee)
	call_deferred("_check_hire_sound")


func _check_hire_sound() -> void:
	if _last_left_frame >= Engine.get_process_frames() - 1:
		return  # это уход, не найм
	play_sfx("hire")


func _on_employee_left(_employee, _reason: String) -> void:
	_last_left_frame = Engine.get_process_frames()
	# Уход сотрудника — без звука (не хотим fanfare на плохом событии).
	# Можно добавить sfx "leave" в Фазе 2.
