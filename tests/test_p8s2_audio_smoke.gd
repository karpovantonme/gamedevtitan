extends Node

# test_p8s2_audio_smoke.gd — Проход 8 / Этап 2: smoke-тест звукового слоя.
# Запуск: Godot --headless --path . -- --p8s2-audio-smoke
#
# Проверяет:
#   1. Audio autoload существует и имеет метод play_sfx / play_music.
#   2. _streams заполнен всеми ожидаемыми ключами.
#   3. play_sfx не падает для каждого ключа.
#   4. play_sfx("tick") корректно циклится по a/b/c/d (4 итерации = 4 уникальных ключа).
#   5. Процедурно сгенерированные стримы имеют ненулевую длину.
#
# Exit 0 = OK, exit 1 = FAIL.

const EXPECTED_SFX := [
	"tick_a", "tick_b", "tick_c", "tick_d",
	"click", "click_b",
	"hire", "event",
	"release", "era_change",
]

const EXPECTED_MUSIC := ["menu", "game"]


func _ready() -> void:
	# Дать autoload'ам (особенно Audio._generate_all_streams) завершить _ready
	await get_tree().process_frame
	await get_tree().process_frame
	_run()


func _run() -> void:
	var ok := true

	# 1. Autoload доступен
	if not has_node("/root/Audio"):
		printerr("[p8s2-smoke] FAIL: Audio autoload не найден")
		get_tree().quit(1)
		return
	var audio := get_node("/root/Audio")

	# 2. Методы существуют
	for method in ["play_sfx", "play_music", "stop_music", "set_music_volume", "set_sfx_volume"]:
		if not audio.has_method(method):
			printerr("[p8s2-smoke] FAIL: Audio.%s не найден" % method)
			ok = false

	# 3. Все SFX ключи в _streams
	var streams: Dictionary = audio.get("_streams")
	if streams == null:
		printerr("[p8s2-smoke] FAIL: Audio._streams недоступен")
		ok = false
	else:
		for key in EXPECTED_SFX:
			if not streams.has(key):
				printerr("[p8s2-smoke] FAIL: _streams отсутствует ключ '%s'" % key)
				ok = false

		for key in EXPECTED_MUSIC:
			if not streams.has(key):
				printerr("[p8s2-smoke] FAIL: _streams отсутствует music ключ '%s'" % key)
				ok = false

		# 4. Ненулевая длина стримов
		for key in streams.keys():
			var s: AudioStreamWAV = streams[key]
			if s == null:
				printerr("[p8s2-smoke] FAIL: stream[%s] = null" % key)
				ok = false
				continue
			if s.data.size() == 0:
				printerr("[p8s2-smoke] FAIL: stream[%s] пустой PCM" % key)
				ok = false

	# 5. play_sfx не падает (headless — AudioStreamPlayer не может играть, но не должен crash)
	for key in EXPECTED_SFX:
		audio.play_sfx(key)

	# 6. tick round-robin — _tick_seq увеличивается
	var before_seq: int = audio.get("_tick_seq")
	audio.play_sfx("tick")
	audio.play_sfx("tick")
	audio.play_sfx("tick")
	audio.play_sfx("tick")
	var after_seq: int = audio.get("_tick_seq")
	if after_seq != before_seq + 4:
		printerr("[p8s2-smoke] FAIL: tick round-robin seq: expected +4, got %d→%d" % [before_seq, after_seq])
		ok = false

	# 7. AudioServer шины зарегистрированы
	if AudioServer.get_bus_index("Music") == -1:
		printerr("[p8s2-smoke] FAIL: шина 'Music' не зарегистрирована")
		ok = false
	if AudioServer.get_bus_index("SFX") == -1:
		printerr("[p8s2-smoke] FAIL: шина 'SFX' не зарегистрирована")
		ok = false

	if ok:
		print("[p8s2-smoke] OK — audio layer готов: %d SFX ключей, %d music ключей, шины Music+SFX" % [
			EXPECTED_SFX.size(), EXPECTED_MUSIC.size()
		])
		get_tree().quit(0)
	else:
		get_tree().quit(1)
