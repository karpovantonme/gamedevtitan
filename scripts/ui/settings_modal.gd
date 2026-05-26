class_name SettingsModal
extends ModalBase

# Экран настроек. Проход 8 / Этап 3.
#
# Доступен из:
#   - Главного меню — кнопка «Настройки» (ранее disabled).
#   - Pause-overlay — кнопка «Настройки».
#
# Параметры:
#   - Громкость музыки   (slider 0..100 → конвертируем в dB)
#   - Громкость эффектов (slider 0..100 → конвертируем в dB)
#
# Сохранение: user://settings.json (отдельно от save.json партии).
# Структура: { "volume_music": <float 0..100>, "volume_sfx": <float 0..100> }
#
# Загрузка: Audio.apply_settings() читает settings.json при старте.

signal settings_saved()

const SETTINGS_PATH: String = "user://settings.json"

const CARD_WIDTH  := 440
const CARD_HEIGHT := 320

var _music_slider:  HSlider
var _sfx_slider:    HSlider
var _music_value_label: Label
var _sfx_value_label:   Label


func _ready() -> void:
	_attach_full_rect()
	_build_layout()
	_load_and_apply()


func _build_layout() -> void:
	# Scrim — полупрозрачный фон.
	var scrim := ColorRect.new()
	scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.45)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(scrim)
	_install_scrim_click(scrim)

	# CenterContainer удерживает карточку в центре.
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	# Карточка.
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)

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
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top",    Spacing.SPACE_7)
	margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_7)
	margin.add_theme_constant_override("margin_left",   Spacing.SPACE_8)
	margin.add_theme_constant_override("margin_right",  Spacing.SPACE_8)
	card.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_6)
	margin.add_child(vbox)

	# Заголовок.
	var title := Label.new()
	title.text = "Настройки"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", Spacing.FS_H2)
	title.add_theme_color_override("font_color", Colors.INK)
	vbox.add_child(title)

	# Разделитель.
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Colors.PAPER_4)
	vbox.add_child(sep)

	# Слайдер громкости музыки.
	vbox.add_child(_make_slider_row("Громкость музыки", 80.0,
		func(val: float) -> void: _on_music_changed(val),
		func(ref_slider: HSlider, ref_label: Label) -> void:
			_music_slider = ref_slider
			_music_value_label = ref_label))

	# Слайдер громкости эффектов.
	vbox.add_child(_make_slider_row("Громкость эффектов", 85.0,
		func(val: float) -> void: _on_sfx_changed(val),
		func(ref_slider: HSlider, ref_label: Label) -> void:
			_sfx_slider = ref_slider
			_sfx_value_label = ref_label))

	# Spacer.
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, Spacing.SPACE_2)
	vbox.add_child(spacer)

	# Кнопка «Сохранить и закрыть».
	var btn_ok := _make_button("Сохранить и закрыть")
	btn_ok.pressed.connect(_on_ok_pressed)
	vbox.add_child(btn_ok)


func _make_slider_row(label_text: String, default_val: float,
		on_changed: Callable, out_refs: Callable) -> VBoxContainer:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)

	# Верхняя строка: подпись + значение.
	var header := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	lbl.add_theme_color_override("font_color", Colors.INK)
	header.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.text = "%d" % int(default_val)
	val_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	val_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.custom_minimum_size = Vector2(32, 0)
	header.add_child(val_lbl)

	row.add_child(header)

	# Слайдер.
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = default_val
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.focus_mode = Control.FOCUS_ALL
	# Стиль слайдера под paper+ink.
	_style_slider(slider)
	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = "%d" % int(v)
		on_changed.call(v))
	row.add_child(slider)

	# Передаём ссылки наружу через callable.
	out_refs.call(slider, val_lbl)

	return row


func _style_slider(slider: HSlider) -> void:
	# Трек — paper_3 фон с INK_FAINT border 1px, высота ~6px через expand_margin.
	var track_s := StyleBoxFlat.new()
	track_s.bg_color = Colors.PAPER_3
	track_s.border_color = Colors.INK_FAINT
	track_s.set_border_width_all(1)
	track_s.corner_radius_top_left     = Spacing.R_SM
	track_s.corner_radius_top_right    = Spacing.R_SM
	track_s.corner_radius_bottom_left  = Spacing.R_SM
	track_s.corner_radius_bottom_right = Spacing.R_SM
	# expand_margin даёт визуальную высоту трека ~6px вертикально.
	track_s.expand_margin_top    = 3.0
	track_s.expand_margin_bottom = 3.0
	slider.add_theme_stylebox_override("slider", track_s)

	# Заполненная часть — mustard с теми же радиусами.
	var fill_s := StyleBoxFlat.new()
	fill_s.bg_color = Colors.MUSTARD
	fill_s.corner_radius_top_left     = Spacing.R_SM
	fill_s.corner_radius_top_right    = Spacing.R_SM
	fill_s.corner_radius_bottom_left  = Spacing.R_SM
	fill_s.corner_radius_bottom_right = Spacing.R_SM
	fill_s.expand_margin_top    = 3.0
	fill_s.expand_margin_bottom = 3.0
	slider.add_theme_stylebox_override("grabber_area", fill_s)

	# Grabber (обычный) — ink круг 12×12.
	var grabber_s := StyleBoxFlat.new()
	grabber_s.bg_color = Colors.INK
	grabber_s.corner_radius_top_left     = 6
	grabber_s.corner_radius_top_right    = 6
	grabber_s.corner_radius_bottom_left  = 6
	grabber_s.corner_radius_bottom_right = 6
	slider.add_theme_stylebox_override("grabber", grabber_s)

	# Grabber highlight (hover/focus) — чуть светлее ink.
	var grabber_hl := StyleBoxFlat.new()
	grabber_hl.bg_color = Colors.INK_2
	grabber_hl.corner_radius_top_left     = 7
	grabber_hl.corner_radius_top_right    = 7
	grabber_hl.corner_radius_bottom_left  = 7
	grabber_hl.corner_radius_bottom_right = 7
	slider.add_theme_stylebox_override("grabber_highlight", grabber_hl)

	slider.add_theme_constant_override("grabber_offset", 0)


func _make_button(label_text: String) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_ALL
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var sn := StyleBoxFlat.new()
	sn.bg_color = Colors.MUSTARD_TINT
	sn.border_color = Colors.MUSTARD_2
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

	var sh := StyleBoxFlat.new()
	sh.bg_color = Colors.MUSTARD_TINT
	sh.border_color = Colors.MUSTARD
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

	var sp := StyleBoxFlat.new()
	sp.bg_color = Colors.MUSTARD_TINT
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

	btn.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	btn.add_theme_color_override("font_color", Colors.INK_2)
	btn.add_theme_color_override("font_hover_color", Colors.INK)
	btn.add_theme_color_override("font_pressed_color", Colors.INK)

	return btn


# --- Загрузка / сохранение settings.json ---

func _load_and_apply() -> void:
	var data: Dictionary = SettingsManager.load_settings()
	var vol_music: float = float(data.get("volume_music", 80.0))
	var vol_sfx:   float = float(data.get("volume_sfx",   85.0))
	# Устанавливаем слайдеры (value_changed → on_*_changed → Audio).
	if _music_slider != null:
		_music_slider.value = vol_music
	if _sfx_slider != null:
		_sfx_slider.value = vol_sfx


# --- Обработчики слайдеров ---

func _on_music_changed(val: float) -> void:
	Audio.set_music_volume(_pct_to_db(val))


func _on_sfx_changed(val: float) -> void:
	Audio.set_sfx_volume(_pct_to_db(val))


# Преобразование 0..100 → dB. 0% = тишина (-80 dB), 100% = 0 dB.
func _pct_to_db(pct: float) -> float:
	if pct <= 0.0:
		return -80.0
	return linear_to_db(pct / 100.0)


# --- OK ---

func _on_ok_pressed() -> void:
	Audio.play_sfx("click")
	_save_settings()
	settings_saved.emit()
	_dismiss()


func _save_settings() -> void:
	if _music_slider == null or _sfx_slider == null:
		return
	SettingsManager.save_settings({
		"volume_music": _music_slider.value,
		"volume_sfx":   _sfx_slider.value,
	})


# ESC тоже сохраняет.
func _handle_escape() -> void:
	_save_settings()
	settings_saved.emit()
	_dismiss()


# Fade-in при появлении (вызывается из pause_overlay и main_menu).
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_FAST)
