extends Node

# Autoload "EraThemeManager". Applies the correct Godot Theme to the scene root
# whenever the in-game era changes. Setting root.theme in Godot 4 propagates
# to all Control nodes that do not override their own theme.
#
# Era → builder mapping:
#   era_dawn                              → UIThemeBuilder.build_main()
#   era_8bit / era_16bit / era_cd_*       → EraThemes4.*
#   era_online / era_hd / era_modern /
#   era_future_* / era_future_distributed → EraThemes5.*
#   era_glitch                            → EraGlitchEffect.*
#
# Eras 5-9 are not yet in eras.json; builder stubs are ready for when they land.


signal theme_changed(era_id: String)

var _current_era_id: String = ""

# Defer theme application by one frame so root.theme is not set before the
# scene tree is fully initialised.
var _pending_era_id: String = ""
var _apply_queued: bool = false


func _ready() -> void:
	if TimeManager.has_signal("year_changed"):
		TimeManager.year_changed.connect(_on_year_changed)
	set_theme_for_era("era_dawn")


func _process(_delta: float) -> void:
	if _apply_queued:
		_apply_queued = false
		_do_apply_theme(_pending_era_id)



func set_theme_for_era(era_id: String) -> void:
	if era_id == _current_era_id:
		return
	_pending_era_id = era_id
	_apply_queued = true


func get_current_era_id() -> String:
	return _current_era_id


func _on_year_changed(_year: int) -> void:
	var era: Dictionary = EraManager.current_era()
	var era_id: String = era.get("id", "era_dawn")
	if era_id != _current_era_id:
		set_theme_for_era(era_id)


func _do_apply_theme(era_id: String) -> void:
	var theme: Theme = _build_theme(era_id)
	if theme == null:
		push_warning("EraThemeManager: no theme for era_id='%s', falling back to era_dawn" % era_id)
		theme = _build_theme("era_dawn")
	if theme == null:
		push_error("EraThemeManager: era_dawn fallback also returned null — UIThemeBuilder unavailable?")
		return
	if get_tree() != null and get_tree().root != null:
		get_tree().root.theme = theme
	_current_era_id = era_id
	theme_changed.emit(era_id)


func _build_theme(era_id: String) -> Theme:
	match era_id:
		"era_dawn":
			return _theme_dawn_fallback()

		"era_8bit", "era_8bit_famicom":
			return _theme_4_or_fallback("era_8bit")
		"era_16bit", "era_16bit_bullfrog":
			return _theme_4_or_fallback("era_16bit")
		"era_cd", "era_cd_calm", "era_cd_win98":
			return _theme_4_or_fallback("era_cd_calm")
		"era_cd_crunch", "era_cd_diablo":
			return _theme_4_or_fallback("era_cd_crunch")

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
			return _theme_dawn_fallback()


# UIThemeBuilder is a static class (not autoload); check via ClassDB.
# Falls back to a minimal warm-paper theme when it is not available.
func _theme_dawn_fallback() -> Theme:
	if ClassDB.class_exists("UIThemeBuilder"):
		return UIThemeBuilder.build_main()
	return _minimal_dawn()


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


# Minimal warm-paper theme with no external dependencies — always succeeds.
func _minimal_dawn() -> Theme:
	var theme := Theme.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Inter", "Helvetica Neue", "Arial", "sans-serif"])
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	theme.default_font = f
	theme.default_font_size = 15
	theme.set_color("font_color", "Label", Color("#1B1410"))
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
