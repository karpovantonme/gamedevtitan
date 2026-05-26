class_name PauseOverlay
extends ModalBase

# Экран паузы. Проход 8 / Этап 3.
#
# Открывается по ESC в phase_0_ui когда нет других модалов.
# При открытии: TimeManager.push_modal_pause() (уже вызывается снаружи из phase_0_ui).
# При закрытии: TimeManager.pop_modal_pause().
#
# Кнопки:
#   «Продолжить»       — закрыть overlay (pop_modal_pause).
#   «Настройки»        — открыть SettingsModal поверх.
#   «В главное меню»   — confirm save → вернуться в меню.
#   «Выход»            — quit.
#
# Сигналы:
#   to_main_menu       — phase_0_ui слушает → делает transition в меню.

signal to_main_menu()

const CARD_WIDTH  := 360
const CARD_HEIGHT := 360

var _confirm_mode: bool = false  # true когда показываем «Сохранить?» confirm-строки
var _btn_resume:      Button
var _btn_settings:    Button
var _btn_main_menu:   Button
var _btn_quit:        Button
var _confirm_wrap:    VBoxContainer
var _main_buttons:    VBoxContainer


func _ready() -> void:
	_attach_full_rect()
	_build_layout()
	# Модальная пауза уже push'нута в phase_0_ui перед add_child.


func _build_layout() -> void:
	# Scrim.
	var scrim := ColorRect.new()
	scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.55)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(scrim)
	# Не ставим scrim_click — пауза не закрывается кликом вне карточки
	# (предотвращает случайный dismiss).

	# CenterContainer.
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
	vbox.add_theme_constant_override("separation", Spacing.SPACE_5)
	margin.add_child(vbox)

	# Заголовок.
	var title := Label.new()
	title.text = "Пауза"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", Spacing.FS_H2)
	title.add_theme_color_override("font_color", Colors.INK)
	vbox.add_child(title)

	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Colors.PAPER_4)
	vbox.add_child(sep)

	# Основные кнопки.
	_main_buttons = VBoxContainer.new()
	_main_buttons.add_theme_constant_override("separation", Spacing.SPACE_3)
	vbox.add_child(_main_buttons)

	_btn_resume    = _make_button("Продолжить",       true)
	_btn_settings  = _make_button("Настройки",        false)
	_btn_main_menu = _make_button("В главное меню",   false)
	_btn_quit      = _make_button("Выход из игры",    false)

	_main_buttons.add_child(_btn_resume)
	_main_buttons.add_child(_btn_settings)
	_main_buttons.add_child(_btn_main_menu)
	_main_buttons.add_child(_btn_quit)

	_btn_resume.pressed.connect(_on_resume_pressed)
	_btn_settings.pressed.connect(_on_settings_pressed)
	_btn_main_menu.pressed.connect(_on_main_menu_pressed)
	_btn_quit.pressed.connect(_on_quit_pressed)

	# Confirm-wrap — скрыт до «В главное меню».
	_confirm_wrap = VBoxContainer.new()
	_confirm_wrap.add_theme_constant_override("separation", Spacing.SPACE_3)
	_confirm_wrap.visible = false
	vbox.add_child(_confirm_wrap)

	var confirm_label := Label.new()
	confirm_label.text = "Сохранить партию перед выходом?"
	confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	confirm_label.add_theme_font_size_override("font_size", Spacing.FS_SM)
	confirm_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_wrap.add_child(confirm_label)

	var confirm_btns := HBoxContainer.new()
	confirm_btns.add_theme_constant_override("separation", Spacing.SPACE_3)
	confirm_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	_confirm_wrap.add_child(confirm_btns)

	# «Сохранить и выйти» — primary (accent mustard), остальные — ghost.
	var btn_yes := _make_button_accent_small("Сохранить и выйти")
	var btn_no  := _make_button_small("Выйти без сохранения")
	confirm_btns.add_child(btn_yes)
	confirm_btns.add_child(btn_no)

	btn_yes.pressed.connect(_on_confirm_yes)
	btn_no.pressed.connect(_on_confirm_no)

	var btn_cancel := _make_button_small("Отмена")
	btn_cancel.pressed.connect(_on_confirm_cancel)
	_confirm_wrap.add_child(btn_cancel)


# --- кнопка нормальная (как в main_menu) ---

func _make_button(label_text: String, primary: bool) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_ALL
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var bg_normal := Colors.PAPER_2 if not primary else Colors.MUSTARD_TINT
	var border_normal := Colors.INK if not primary else Colors.MUSTARD_2
	var bg_hover := Colors.PAPER_3 if not primary else Colors.MUSTARD_TINT
	var border_hover := Colors.INK_2 if not primary else Colors.MUSTARD

	var sn := StyleBoxFlat.new()
	sn.bg_color = bg_normal
	sn.border_color = border_normal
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
	sh.bg_color = bg_hover
	sh.border_color = border_hover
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
	sp.bg_color = bg_hover
	sp.border_color = Colors.INK_PRESS
	sp.set_border_width_all(Spacing.BORDER_W)
	sp.corner_radius_top_left     = Spacing.R_MD
	sp.corner_radius_top_right    = Spacing.R_MD
	sp.corner_radius_bottom_left  = Spacing.R_MD
	sp.corner_radius_bottom_right = Spacing.R_MD
	sp.shadow_offset = Vector2.ZERO
	sp.shadow_size   = 0
	sp.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("pressed", sp)

	btn.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	btn.add_theme_color_override("font_color",         Colors.INK)
	btn.add_theme_color_override("font_hover_color",   Colors.INK)
	btn.add_theme_color_override("font_pressed_color", Colors.INK)

	return btn


func _make_button_small(label_text: String) -> Button:
	var btn := _make_button(label_text, false)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", Spacing.FS_SM)
	return btn


# Primary-accent small кнопка (mustard) для «Сохранить и выйти» в confirm-диалоге.
func _make_button_accent_small(label_text: String) -> Button:
	var btn := _make_button(label_text, true)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", Spacing.FS_SM)
	return btn


# --- Обработчики ---

func _on_resume_pressed() -> void:
	Audio.play_sfx("click")
	_close_pause()


func _on_settings_pressed() -> void:
	Audio.play_sfx("click")
	var modal := SettingsModal.new()
	add_child(modal)
	# SettingsModal сам управляет push/pop? Нет — он не pausable сам по себе.
	# Мы уже в pause — дополнительного push не нужно.
	modal.appear()


func _on_main_menu_pressed() -> void:
	Audio.play_sfx("click")
	_show_confirm()


func _on_quit_pressed() -> void:
	Audio.play_sfx("click_b")
	get_tree().quit()


func _show_confirm() -> void:
	_confirm_mode = true
	_main_buttons.visible = false
	_confirm_wrap.visible = true


func _on_confirm_yes() -> void:
	Audio.play_sfx("click")
	SaveManager.save_to_file()
	_go_to_main_menu()


func _on_confirm_no() -> void:
	Audio.play_sfx("click_b")
	_go_to_main_menu()


func _on_confirm_cancel() -> void:
	Audio.play_sfx("click")
	_confirm_mode = false
	_confirm_wrap.visible = false
	_main_buttons.visible = true


func _go_to_main_menu() -> void:
	# pop_modal_pause произойдёт в _close_pause → _dismiss (через _dismiss override).
	to_main_menu.emit()
	_close_pause()


# Закрыть overlay: pop pause, dismiss.
func _close_pause() -> void:
	TimeManager.pop_modal_pause()
	# Переопределяем _escape_arms_close чтобы _dismiss не зациклился.
	_escape_arms_close = false
	_dismiss()


# ESC: если в confirm-режиме — отменить confirm, иначе — продолжить (закрыть паузу).
func _handle_escape() -> void:
	if _confirm_mode:
		_on_confirm_cancel()
	else:
		_on_resume_pressed()


# Fade-in при появлении.
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_FAST)
