class_name MainMenu
extends Control

# GameDevTitan main menu shown at normal launch (no dev flags).
# Centred paper+ink card on a warm paper background.
#
# Signals:
#   new_game_pressed — "New game" selected.
#   continue_pressed — "Continue" selected (active when a valid save exists).
#   quit_pressed     — "Quit" selected.

signal new_game_pressed
signal continue_pressed
signal saves_pressed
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
	# Menu background image (menu_background.png) layered over paper colour;
	# ColorRect fallback if the PNG is missing.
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

	# CenterContainer keeps the card centred.
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	# Card — PanelContainer with paper-2 background and sticker shadow.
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

	# Inner column.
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

	# Logo TextureRect using logo_gamedevtitan.png.
	# Loaded via Image.load_from_file to work around .import valid=false (PNG
	# bypassed the editor import pipeline but the file is on disk).
	# Falls back to a Label if the PNG fails to load.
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

	# Subtitle — INK_SOFT (~4.8:1 on PAPER_2) instead of INK_FAINT (~3.2:1)
	# for contrast.
	var subtitle := Label.new()
	subtitle.text = "тайкун-трибьют тем, кто делает игры"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", Spacing.FS_SM)
	subtitle.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(subtitle)

	# Separator.
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Colors.PAPER_4)
	sep.add_theme_constant_override("separation", Spacing.BORDER_W)
	vbox.add_child(sep)

	# Buttons.
	var buttons_box := VBoxContainer.new()
	buttons_box.add_theme_constant_override("separation", Spacing.SPACE_3)
	vbox.add_child(buttons_box)

	# "Continue" is active only when SaveManager sees a valid save file.
	# has_valid_save() = file_exists + JSON parse + version match. Saves from
	# another version or broken files leave the button disabled with a tooltip
	# explaining why.
	var has_save: bool = SaveManager.has_valid_save()
	var continue_tooltip: String = ""
	if not has_save:
		if SaveManager.has_save():
			continue_tooltip = "Сохранение от другой версии игры"
		else:
			continue_tooltip = "Нет сохранённой партии"

	var btn_new   := _make_button("Новая игра",   true,     "",               "Accent")
	var btn_cont  := _make_button("Продолжить",   has_save, continue_tooltip, "Primary")

	# Bottom row: Settings + Saves side by side.
	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	var btn_sett  := _make_button("Настройки",    true)
	var btn_saves := _make_button("Сохранения",   true)
	bottom_row.add_child(btn_sett)
	bottom_row.add_child(btn_saves)

	buttons_box.add_child(btn_new)
	buttons_box.add_child(btn_cont)
	buttons_box.add_child(bottom_row)

	btn_new.pressed.connect(_on_new_game_pressed)
	btn_cont.pressed.connect(_on_continue_pressed)
	btn_sett.pressed.connect(_on_settings_pressed)
	btn_saves.pressed.connect(_on_saves_pressed)

	# Footer — engine, build, studio.
	var footer := Label.new()
	footer.text = "Godot 4.6 · v0.32 «Рубеж 1» · MEDIATiger"
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_font_size_override("font_size", Spacing.FS_XS)
	footer.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(footer)


# Builds a ghost-card style button (paper-2 bg, ink border, sticker shadow).
# enabled=false yields a dashed border, 0.45 opacity, and tooltip text.
# variation maps to a theme_type_variation ("Accent", "Primary", or "" for default ghost).
func _make_button(label_text: String, enabled: bool,
		tooltip_text: String = "", variation: String = "") -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.disabled = not enabled
	btn.focus_mode = Control.FOCUS_ALL
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.tooltip_text = tooltip_text
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if not variation.is_empty():
		btn.theme_type_variation = variation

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

	# Disabled state — drop opacity for the whole button.
	if not enabled:
		btn.self_modulate.a = 0.45

	return btn


func _on_new_game_pressed() -> void:
	Audio.play_sfx("click")
	new_game_pressed.emit()


# Opens SettingsModal over the main menu.
func _on_settings_pressed() -> void:
	Audio.play_sfx("click")
	var modal := SettingsModal.new()
	# Inherit theme from the main menu.
	modal.theme = theme
	add_child(modal)


func _on_saves_pressed() -> void:
	Audio.play_sfx("click")
	saves_pressed.emit()


# Loading the saved run happens in main.gd via SaveManager.load_from_file()
# after the menu is removed; the UI is shown there.
func _on_continue_pressed() -> void:
	Audio.play_sfx("click")
	continue_pressed.emit()


func _on_quit_pressed() -> void:
	Audio.play_sfx("click_b")
	quit_pressed.emit()
