extends Node

# SettingsManager — сохранение/загрузка настроек игры. Проход 8 / Этап 3.
#
# Autoload "SettingsManager". Отдельно от SaveManager (партия) — settings.json
# сохраняется независимо от игрового прогресса.
#
# Структура user://settings.json:
#   {
#     "volume_music": <float 0..100>,
#     "volume_sfx":   <float 0..100>
#   }
#
# API:
#   SettingsManager.load_settings() -> Dictionary   — читает файл (дефолты если нет)
#   SettingsManager.save_settings(data: Dictionary) — пишет файл
#   SettingsManager.apply_to_audio()                — применяет к Audio-шинам

const SETTINGS_PATH := "user://settings.json"

const DEFAULT_VOLUME_MUSIC := 80.0
const DEFAULT_VOLUME_SFX   := 85.0


func _ready() -> void:
	# Применяем сохранённые настройки при старте — до того как любой UI
	# успеет воспроизвести звук.
	apply_to_audio()


func load_settings() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return _defaults()
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return _defaults()
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return _defaults()
	var d: Dictionary = parsed
	# Validate ranges — на случай ручного редактирования файла.
	return {
		"volume_music": clamp(float(d.get("volume_music", DEFAULT_VOLUME_MUSIC)), 0.0, 100.0),
		"volume_sfx":   clamp(float(d.get("volume_sfx",   DEFAULT_VOLUME_SFX)),  0.0, 100.0),
	}


func save_settings(data: Dictionary) -> void:
	var to_save: Dictionary = {
		"volume_music": clamp(float(data.get("volume_music", DEFAULT_VOLUME_MUSIC)), 0.0, 100.0),
		"volume_sfx":   clamp(float(data.get("volume_sfx",   DEFAULT_VOLUME_SFX)),  0.0, 100.0),
	}
	var text := JSON.stringify(to_save, "\t")
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("[SettingsManager] cannot write %s" % SETTINGS_PATH)
		return
	f.store_string(text)
	f.close()


func apply_to_audio() -> void:
	var data: Dictionary = load_settings()
	var vol_music := float(data.get("volume_music", DEFAULT_VOLUME_MUSIC))
	var vol_sfx   := float(data.get("volume_sfx",   DEFAULT_VOLUME_SFX))
	Audio.set_music_volume(_pct_to_db(vol_music))
	Audio.set_sfx_volume(_pct_to_db(vol_sfx))


# 0..100 → dB. 0% → -80 dB (инаудибельно), 100% → 0 dB.
func _pct_to_db(pct: float) -> float:
	if pct <= 0.0:
		return -80.0
	return linear_to_db(pct / 100.0)


func _defaults() -> Dictionary:
	return {
		"volume_music": DEFAULT_VOLUME_MUSIC,
		"volume_sfx":   DEFAULT_VOLUME_SFX,
	}
