extends Node

# P16-B smoke-тест: 4 темы эпох (8-bit Famicom, 16-bit Bullfrog, Win98, Diablo).
# Запуск: Godot --headless --path . -- --p16b-test
#
# Проверяет:
#   1. build_8bit_famicom()   → Theme != null, PanelContainer stylebox валиден.
#   2. build_16bit_bullfrog() → Theme != null, Button normal stylebox валиден.
#   3. build_cd_win98()       → Theme != null, ProgressBar bg stylebox валиден.
#   4. build_cd_diablo()      → Theme != null, HSlider grabber_area валиден.
#   5. Шрифты созданы (default_font != null).
#   6. 0 corner radius у 8-bit (pixel-art правило).
#   7. 0 corner radius у Win98 (flat chrome правило).

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("[p16b-test] START")

	_test_8bit_famicom()
	_test_16bit_bullfrog()
	_test_cd_win98()
	_test_cd_diablo()

	if _failures.is_empty():
		print("[p16b-test] OK — все 4 темы прошли")
		get_tree().quit(0)
	else:
		for f in _failures:
			print("[p16b-test] FAIL: ", f)
		get_tree().quit(1)


func _test_8bit_famicom() -> void:
	var theme: Theme = EraThemes4.build_8bit_famicom()
	_assert(theme != null, "8bit: build_8bit_famicom() returned null")
	if theme == null:
		return

	# default_font
	_assert(theme.default_font != null, "8bit: default_font is null")

	# PanelContainer stylebox
	var sb: StyleBox = theme.get_stylebox("panel", "PanelContainer")
	_assert(sb != null, "8bit: PanelContainer/panel stylebox is null")
	if sb is StyleBoxFlat:
		var sbf := sb as StyleBoxFlat
		# Pixel-art: no rounding
		_assert(sbf.corner_radius_top_left == 0,    "8bit: corner_radius_top_left != 0 (must be pixel)")
		_assert(sbf.corner_radius_top_right == 0,   "8bit: corner_radius_top_right != 0")
		_assert(sbf.corner_radius_bottom_left == 0, "8bit: corner_radius_bottom_left != 0")
		# Navy card bg
		_assert(sbf.bg_color.b > 0.2, "8bit: card bg should be bluish (navy)")

	# Button normal
	var btn_sb: StyleBox = theme.get_stylebox("normal", "Button")
	_assert(btn_sb != null, "8bit: Button/normal stylebox is null")
	if btn_sb is StyleBoxFlat:
		var sbf := btn_sb as StyleBoxFlat
		_assert(sbf.corner_radius_top_left == 0, "8bit: button must have 0 corner radius")

	# ProgressBar fill
	_assert(theme.get_stylebox("fill", "ProgressBar") != null, "8bit: ProgressBar/fill is null")
	_assert(theme.get_stylebox("background", "ProgressBar") != null, "8bit: ProgressBar/background is null")

	# HSlider
	_assert(theme.get_stylebox("slider", "HSlider") != null, "8bit: HSlider/slider is null")
	_assert(theme.get_icon("grabber", "HSlider") != null, "8bit: HSlider/grabber icon is null")


func _test_16bit_bullfrog() -> void:
	var theme: Theme = EraThemes4.build_16bit_bullfrog()
	_assert(theme != null, "16bit: build_16bit_bullfrog() returned null")
	if theme == null:
		return

	_assert(theme.default_font != null, "16bit: default_font is null")

	var card_sb: StyleBox = theme.get_stylebox("panel", "PanelContainer")
	_assert(card_sb != null, "16bit: PanelContainer/panel stylebox is null")
	if card_sb is StyleBoxFlat:
		var sbf := card_sb as StyleBoxFlat
		# Bullfrog: wood dark bg (#4A2A10 ≈ r=0.29, g=0.16, b=0.06)
		_assert(sbf.bg_color.r > sbf.bg_color.b, "16bit: card bg should be warm (wood)")
		# Some rounding (not pure square like 8-bit)
		_assert(sbf.corner_radius_top_left > 0, "16bit: card should have some corner radius (skeu)")

	var btn_sb: StyleBox = theme.get_stylebox("normal", "Button")
	_assert(btn_sb != null, "16bit: Button/normal is null")

	_assert(theme.get_stylebox("fill", "ProgressBar") != null, "16bit: ProgressBar/fill is null")
	_assert(theme.get_icon("grabber", "HSlider") != null, "16bit: HSlider/grabber is null")


func _test_cd_win98() -> void:
	var theme: Theme = EraThemes4.build_cd_win98()
	_assert(theme != null, "win98: build_cd_win98() returned null")
	if theme == null:
		return

	_assert(theme.default_font != null, "win98: default_font is null")

	var card_sb: StyleBox = theme.get_stylebox("panel", "PanelContainer")
	_assert(card_sb != null, "win98: PanelContainer/panel is null")
	if card_sb is StyleBoxFlat:
		var sbf := card_sb as StyleBoxFlat
		# Win98: gray bg (r≈g≈b≈0.75)
		_assert(sbf.bg_color.r > 0.6, "win98: card bg should be gray (chrome)")
		# Flat: no rounded corners
		_assert(sbf.corner_radius_top_left == 0, "win98: must be sharp corners (win98 chrome)")

	var prog_bg: StyleBox = theme.get_stylebox("background", "ProgressBar")
	_assert(prog_bg != null, "win98: ProgressBar/background is null")
	if prog_bg is StyleBoxFlat:
		var sbf := prog_bg as StyleBoxFlat
		_assert(sbf.corner_radius_top_left == 0, "win98: progress bg must be sharp")

	_assert(theme.get_stylebox("fill", "ProgressBar") != null, "win98: ProgressBar/fill is null")
	_assert(theme.get_icon("grabber", "HSlider") != null, "win98: HSlider/grabber is null")


func _test_cd_diablo() -> void:
	var theme: Theme = EraThemes4.build_cd_diablo()
	_assert(theme != null, "diablo: build_cd_diablo() returned null")
	if theme == null:
		return

	_assert(theme.default_font != null, "diablo: default_font is null")

	var card_sb: StyleBox = theme.get_stylebox("panel", "PanelContainer")
	_assert(card_sb != null, "diablo: PanelContainer/panel is null")
	if card_sb is StyleBoxFlat:
		var sbf := card_sb as StyleBoxFlat
		# Diablo: very dark stone bg (#2A1E14 ≈ r=0.16, g=0.12, b=0.08)
		_assert(sbf.bg_color.r < 0.3, "diablo: card bg should be dark (stone)")

	var grabber_area: StyleBox = theme.get_stylebox("grabber_area", "HSlider")
	_assert(grabber_area != null, "diablo: HSlider/grabber_area is null")
	if grabber_area is StyleBoxFlat:
		var sbf := grabber_area as StyleBoxFlat
		# Blood fill = red accent (#8C1414 ≈ r=0.55, g=0.08, b=0.08)
		_assert(sbf.bg_color.r > sbf.bg_color.g, "diablo: grabber_area should be reddish (blood)")

	_assert(theme.get_stylebox("fill", "ProgressBar") != null, "diablo: ProgressBar/fill is null")
	_assert(theme.get_icon("grabber", "HSlider") != null, "diablo: HSlider/grabber icon is null")

	# Focus button = blood outline
	var focus_sb: StyleBox = theme.get_stylebox("focus", "Button")
	_assert(focus_sb != null, "diablo: Button/focus is null")
	if focus_sb is StyleBoxFlat:
		var sbf := focus_sb as StyleBoxFlat
		# Blood-H (#C82828) ≈ r=0.78, g=0.16, b=0.16
		_assert(sbf.border_color.r > 0.5, "diablo: focus border should be reddish (blood)")


func _assert(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
