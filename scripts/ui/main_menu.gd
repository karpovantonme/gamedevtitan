class_name MainMenu
extends Control

# Главное меню GameDevTitan. Проход 7 / Этап 2.
# Показывается при обычном запуске (без dev-флагов).
# Центрированная карточка paper+ink на тёплом paper-фоне.
#
# Signals:
#   new_game_pressed    — игрок выбрал «Новая игра».
#   continue_pressed    — игрок выбрал «Продолжить» (P8-S1, активна при наличии save).
#   quit_pressed        — игрок выбрал «Выход».
#
# «Настройки» — disabled заглушка до Прохода 8 / Этапа 3.

signal new_game_pressed
signal continue_pressed
signal quit_pressed

const CARD_WIDTH  := 480
const CARD_HEIGHT := 420

var _bg:    ColorRect
var _card:  PanelContainer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_deferred("size", get_parent_area_size())
	theme = UIThemeBuilder.build_main()
	_build_layout()


func _build_layout() -> void:
	# Фоновое изображение меню (menu_background.png) поверх paper-цвета.
	# Используем ColorRect как fallback если PNG не загружен.
	_bg = ColorRect.new()
	_bg.color = Colors.PAPER
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)
	const BG_PATH: String = "res://assets/generated/menu/menu_background.png"
	if ResourceLoader.exists(BG_PATH):
		var bg_tex := TextureRect.new()
		bg_tex.texture = load(BG_PATH)
		bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg_tex)

	# CenterContainer — держит карточку по центру.
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	# Карточка — PanelContainer с paper-2 фоном + sticker-shadow.
	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)

	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Colors.PAPER_2
	card_style.border_color = Colors.INK
	card_style.set_border_width_all(Spacing.BORDER_W)
	card_style.corner_radius_top_left     = Spacing.R_XL
	card_style.corner_radius_top_right    = Spacing.R_XL
	card_style.corner_radius_bottom_left  = Spacing.R_XL
	card_style.corner_radius_bottom_right = Spacing.R_XL
	card_style.shadow_color  = Colors.INK
	card_style.shadow_offset = Spacing.SHADOW_OFFSET_LG
	card_style.shadow_size   = 0
	_card.add_theme_stylebox_override("panel", card_style)
	center.add_child(_card)

	# Внутренняя колонка.
	var vbox := VBoxContainer.new()
	vbox.alignment     = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", Spacing.SPACE_6)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top",    Spacing.SPACE_8)
	margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_8)
	margin.add_theme_constant_override("margin_left",   Spacing.SPACE_9)
	margin.add_theme_constant_override("margin_right",  Spacing.SPACE_9)
	margin.add_child(vbox)
	_card.add_child(margin)

	# Логотип — TextureRect с logo_gamedevtitan.png.
	# Грузим через Image.load_from_file чтобы обойти .import valid=false
	# (PNG не прошёл через editor import pipeline, но файл существует).
	# Fallback: Label «GameDevTitan» если PNG не загружается.
	const LOGO_PATH: String = "res://assets/generated/menu/logo_gamedevtitan.png"
	var _logo_tex: Texture2D = null
	if ResourceLoader.exists(LOGO_PATH):
		var _img := Image.new()
		var _err := _img.load(ProjectSettings.globalize_path(LOGO_PATH))
		if _err == OK and not _img.is_empty():
			_logo_tex = ImageTexture.create_from_image(_img)
	if _logo_tex != null:
		var logo_rect := TextureRect.new()
		logo_rect.texture = _logo_tex
		logo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo_rect.custom_minimum_size = Vector2(360, 140)
		logo_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_child(logo_rect)
	else:
		var title := Label.new()
		title.text = "GameDevTitan"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", Spacing.FS_H1)
		title.add_theme_color_override("font_color", Colors.INK)
		vbox.add_child(title)

	# Subtitle — INK_SOFT (~4.8:1 на PAPER_2) вместо INK_FAINT (~3.2:1).
	var subtitle := Label.new()
	subtitle.text = "трибьют игровому сообществу"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", Spacing.FS_SM)
	subtitle.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(subtitle)

	# Разделитель.
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Colors.PAPER_4)
	sep.add_theme_constant_override("separation", Spacing.BORDER_W)
	vbox.add_child(sep)

	# Кнопки.
	var buttons_box := VBoxContainer.new()
	buttons_box.add_theme_constant_override("separation", Spacing.SPACE_3)
	vbox.add_child(buttons_box)

	# P8-S1: «Продолжить» активна, если SaveManager видит валидный save-файл.
	# has_valid_save() — file_exists + JSON parse + version match. Если save
	# чужой версии или сломан — кнопка остаётся disabled с понятным tooltip'ом.
	var has_save: bool = SaveManager.has_valid_save()
	var continue_tooltip: String = ""
	if not has_save:
		if SaveManager.has_save():
			continue_tooltip = "Сохранение от другой версии игры"
		else:
			continue_tooltip = "Нет сохранённой партии"

	var btn_new   := _make_button("Новая игра",   true)
	var btn_cont  := _make_button("Продолжить",   has_save, continue_tooltip)
	# P8-S3: кнопка «Настройки» теперь активна. Открывает SettingsModal.
	var btn_sett  := _make_button("Настройки",    true)
	var btn_quit  := _make_button("Выход",        true)

	buttons_box.add_child(btn_new)
	buttons_box.add_child(btn_cont)
	buttons_box.add_child(btn_sett)
	buttons_box.add_child(btn_quit)

	btn_new.pressed.connect(_on_new_game_pressed)
	btn_cont.pressed.connect(_on_continue_pressed)
	btn_sett.pressed.connect(_on_settings_pressed)
	btn_quit.pressed.connect(_on_quit_pressed)

	# Подвал — версия + год.
	var footer := Label.new()
	footer.text = "v0.1.0 · pre-alpha · 2026"
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_font_size_override("font_size", Spacing.FS_XS)
	footer.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(footer)


# Создаёт кнопку в стиле ghost-card (paper-2 bg, ink border, sticker-shadow).
# disabled=true → dashed border, opacity 0.5, tooltip.
func _make_button(label_text: String, enabled: bool,
		tooltip_text: String = "") -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.disabled = not enabled
	btn.focus_mode = Control.FOCUS_ALL
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.tooltip_text = tooltip_text
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	# Normal StyleBox.
	var sn := StyleBoxFlat.new()
	sn.bg_color = Colors.PAPER_2
	sn.border_color = Colors.INK
	sn.set_border_width_all(Spacing.BORDER_W)
	sn.corner_radius_top_left     = Spacing.R_MD
	sn.corner_radius_top_right    = Spacing.R_MD
	sn.corner_radius_bottom_left  = Spacing.R_MD
	sn.corner_radius_bottom_right = Spacing.R_MD
	sn.shadow_color  = Colors.INK
	sn.shadow_offset = Spacing.SHADOW_OFFSET_SM
	sn.shadow_size   = 0
	sn.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("normal", sn)

	# Hover StyleBox.
	var sh := StyleBoxFlat.new()
	sh.bg_color = Colors.PAPER_3
	sh.border_color = Colors.INK_2
	sh.set_border_width_all(Spacing.BORDER_W)
	sh.corner_radius_top_left     = Spacing.R_MD
	sh.corner_radius_top_right    = Spacing.R_MD
	sh.corner_radius_bottom_left  = Spacing.R_MD
	sh.corner_radius_bottom_right = Spacing.R_MD
	sh.shadow_color  = Colors.INK
	sh.shadow_offset = Vector2(3, 3)
	sh.shadow_size   = 0
	sh.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("hover", sh)

	# Pressed StyleBox — shadow collapse.
	var sp := StyleBoxFlat.new()
	sp.bg_color = Colors.PAPER_3
	sp.border_color = Colors.INK_PRESS
	sp.set_border_width_all(Spacing.BORDER_W)
	sp.corner_radius_top_left     = Spacing.R_MD
	sp.corner_radius_top_right    = Spacing.R_MD
	sp.corner_radius_bottom_left  = Spacing.R_MD
	sp.corner_radius_bottom_right = Spacing.R_MD
	sp.shadow_color  = Colors.INK
	sp.shadow_offset = Vector2.ZERO
	sp.shadow_size   = 0
	sp.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("pressed", sp)

	# Disabled StyleBox — dashed border illusion via ink_faint.
	var sd := StyleBoxFlat.new()
	sd.bg_color = Colors.PAPER_4
	sd.border_color = Colors.INK_FAINT
	sd.set_border_width_all(Spacing.BORDER_W)
	sd.corner_radius_top_left     = Spacing.R_MD
	sd.corner_radius_top_right    = Spacing.R_MD
	sd.corner_radius_bottom_left  = Spacing.R_MD
	sd.corner_radius_bottom_right = Spacing.R_MD
	sd.shadow_size = 0
	sd.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("disabled", sd)

	btn.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	btn.add_theme_color_override("font_color",          Colors.INK)
	btn.add_theme_color_override("font_hover_color",    Colors.INK)
	btn.add_theme_color_override("font_pressed_color",  Colors.INK)
	btn.add_theme_color_override("font_disabled_color", Colors.INK_FAINT)

	# Disabled: снижаем opacity всей кнопки до 0.45 (P8-S4).
	if not enabled:
		btn.self_modulate.a = 0.45

	return btn


func _on_new_game_pressed() -> void:
	Audio.play_sfx("click")
	new_game_pressed.emit()


# P8-S3: открываем SettingsModal поверх главного меню.
func _on_settings_pressed() -> void:
	Audio.play_sfx("click")
	var modal := SettingsModal.new()
	# Унаследовать тему от главного меню.
	modal.theme = theme
	add_child(modal)


# P8-S1: загрузка сохранённой партии. Сам load делает main.gd через
# SaveManager.load_from_file() уже после удаления меню — там же показывается UI.
func _on_continue_pressed() -> void:
	Audio.play_sfx("click")
	continue_pressed.emit()


func _on_quit_pressed() -> void:
	Audio.play_sfx("click_b")
	quit_pressed.emit()
