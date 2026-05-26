extends Node

# EraThemeManager — autoload. P16-C.
# Диспетчер тем: при смене эпохи применяет соответствующую Theme к корневому UI.
#
# API: EraThemeManager.set_theme_for_era(era_id: String)
#
# Применение темы: get_tree().root.theme = theme
# В Godot 4 это применяет тему ко всем Control-узлам в дереве,
# если они сами не override'нули свою тему.
#
# Связь с параллельными модулями:
#   era_dawn → UIThemeBuilder.build_main()                    (Sonnet-A)
#   era_8bit / era_16bit / era_cd_calm / era_cd_crunch →
#             era_themes_4_themes.*                           (Sonnet-B)
#   era_online / era_hd / era_modern / era_future_holo /
#   era_future_distributed → EraThemes5.*                    (этот файл / Sonnet-C)
#   era_glitch → EraGlitchEffect.*                           (Sonnet-D)
#
# Эпохи 5-9 в data/eras.json пока не добавлены — функции хранятся «впрок».
# Когда eras.json получит эти id — диспетчер уже готов.


signal theme_changed(era_id: String)

var _current_era_id: String = ""

# Флаг: подождать один кадр до применения темы, чтобы root.theme не ставилась
# до того как сцена инициализировалась.
var _pending_era_id: String = ""
var _apply_queued: bool = false


func _ready() -> void:
	# Подписываемся на сигнал смены года от TimeManager, чтобы определять смену эпохи.
	# TimeManager — autoload; сигнал year_changed эмитируется каждый игровой тик.
	if TimeManager.has_signal("year_changed"):
		TimeManager.year_changed.connect(_on_year_changed)
	# Применяем стартовую тему era_dawn.
	set_theme_for_era("era_dawn")


func _process(_delta: float) -> void:
	if _apply_queued:
		_apply_queued = false
		_do_apply_theme(_pending_era_id)


# --- Публичный API ---

func set_theme_for_era(era_id: String) -> void:
	if era_id == _current_era_id:
		return
	_pending_era_id = era_id
	_apply_queued = true


func get_current_era_id() -> String:
	return _current_era_id


# --- Внутренние ---

func _on_year_changed(_year: int) -> void:
	# EraManager.current_era() — static метод; читает data/eras.json через ContentLoader.
	var era: Dictionary = EraManager.current_era()
	var era_id: String = era.get("id", "era_dawn")
	if era_id != _current_era_id:
		set_theme_for_era(era_id)


func _do_apply_theme(era_id: String) -> void:
	var theme: Theme = _build_theme(era_id)
	if theme == null:
		push_warning("EraThemeManager: нет темы для era_id='%s', применяю era_dawn" % era_id)
		theme = _build_theme("era_dawn")
	if theme == null:
		push_error("EraThemeManager: fallback era_dawn тоже вернул null — UIThemeBuilder недоступен?")
		return
	# Применяем к корню — все Control'ы наследуют тему.
	if get_tree() != null and get_tree().root != null:
		get_tree().root.theme = theme
	_current_era_id = era_id
	theme_changed.emit(era_id)


func _build_theme(era_id: String) -> Theme:
	match era_id:
		# --- era_dawn (Sonnet-A: UIThemeBuilder) ---
		"era_dawn":
			return _theme_dawn_fallback()

		# --- Sonnet-B: era_themes_4_themes ---
		"era_8bit", "era_8bit_famicom":
			return _theme_4_or_fallback("era_8bit")
		"era_16bit", "era_16bit_bullfrog":
			return _theme_4_or_fallback("era_16bit")
		"era_cd", "era_cd_calm", "era_cd_win98":
			return _theme_4_or_fallback("era_cd_calm")
		"era_cd_crunch", "era_cd_diablo":
			return _theme_4_or_fallback("era_cd_crunch")

		# --- Sonnet-C (этот модуль): era_themes_5_themes ---
		"era_online", "era_online_frutiger":
			return EraThemes5.build_online_frutiger()
		"era_hd", "era_hd_steam":
			return EraThemes5.build_hd_steam()
		"era_modern", "era_modern_glass":
			return EraThemes5.build_modern_glass()
		"era_future", "era_future_holo", "era_future1":
			return EraThemes5.build_future_holo()
		"era_future_distributed", "era_future2_distributed", "era_future2":
			return EraThemes5.build_future_distributed()

		_:
			# Неизвестная era_id — fallback на dawn.
			return _theme_dawn_fallback()


# Вызываем UIThemeBuilder если он доступен (Sonnet-A сборка).
# Если Sonnet-A ещё не готов — строим минимальный dawn-compatible через _minimal_dawn().
func _theme_dawn_fallback() -> Theme:
	# UIThemeBuilder — static class, не autoload. Проверяем наличие через ClassDB.
	if ClassDB.class_exists("UIThemeBuilder"):
		return UIThemeBuilder.build_main()
	# Fallback: минимальная warm-paper тема без зависимостей.
	return _minimal_dawn()


# Вызываем EraThemes4 если он доступен (Sonnet-B).
# Если нет — fallback на dawn.
func _theme_4_or_fallback(era_id: String) -> Theme:
	if ClassDB.class_exists("EraThemes4"):
		var et4 := EraThemes4.new()
		match era_id:
			"era_8bit":    return et4.build_era_8bit()
			"era_16bit":   return et4.build_era_16bit()
			"era_cd_calm": return et4.build_era_cd_calm()
			"era_cd_crunch": return et4.build_era_cd_crunch()
		return et4.build_era_8bit()
	return _theme_dawn_fallback()


# Минимальная warm-paper тема — не зависит ни от чего, всегда работает.
func _minimal_dawn() -> Theme:
	var theme := Theme.new()
	# Базовый шрифт
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Inter", "Helvetica Neue", "Arial", "sans-serif"])
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	theme.default_font = f
	theme.default_font_size = 15
	# Базовые цвета Label
	theme.set_color("font_color", "Label", Color("#1B1410"))
	# Минимальный card Panel
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#FFF5E1")
	sb.border_color = Color("#1B1410")
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.corner_radius_bottom_left = 12
	sb.corner_radius_bottom_right = 12
	sb.shadow_size = 0
	sb.shadow_offset = Vector2(4, 4)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	theme.set_stylebox("panel", "PanelContainer", sb)
	# Минимальная кнопка
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color("#FFF5E1")
	btn.border_color = Color("#1B1410")
	btn.border_width_left = 2
	btn.border_width_right = 2
	btn.border_width_top = 2
	btn.border_width_bottom = 2
	btn.corner_radius_top_left = 8
	btn.corner_radius_top_right = 8
	btn.corner_radius_bottom_left = 8
	btn.corner_radius_bottom_right = 8
	btn.shadow_size = 0
	btn.shadow_offset = Vector2(4, 4)
	btn.content_margin_left = 16
	btn.content_margin_right = 16
	btn.content_margin_top = 10
	btn.content_margin_bottom = 10
	theme.set_stylebox("normal", "Button", btn)
	theme.set_color("font_color", "Button", Color("#1B1410"))
	theme.set_font("font", "Button", f)
	theme.set_font_size("font_size", "Button", 15)
	return theme
