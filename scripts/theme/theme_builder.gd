class_name ThemeBuilder
extends RefCounted

# ThemeBuilder — P16 era-aware theme factory.
#
# Паттерн:
#   ThemeBuilder.build_era_theme("era_dawn") -> Theme  # базовая paper+ink тема
#   ThemeBuilder.build_era_theme("era_8bit") -> Theme  # Sonnet-B добавит метод
#   ThemeBuilder.build_era_theme("era_16bit") -> Theme # Sonnet-B
#   ... остальные эпохи — Sonnet-C
#
# era_dawn — канонический baseline = текущий UIThemeBuilder.build_main() + P16 поправки:
#   - Button hover → MUSTARD border (вместо generic PAPER_3).
#   - Type variations полный набор: display/h1/h2/h3/body/small/xs/caps/mono/money.
#   - Label, Button, Panel, ProgressBar, HSlider, OptionButton — всё через токены.
#
# Применение (в main_menu, phase_0_ui _ready):
#   self.theme = ThemeBuilder.build_era_theme(EraManager.current_era_id)
#
# При смене эпохи (Sonnet-C, EraThemeManager autoload):
#   EraThemeManager.set_era_theme(era_id) вызывает build_era_theme и прокидывает тему в root.
#
# НЕ трогает scripts/managers/, scripts/ui/ — только theme-слой.


static func build_era_theme(era_id: String) -> Theme:
	match era_id:
		"era_dawn":
			return _build_era_dawn()
		# Заглушки для B/C агентов — возвращают era_dawn пока не реализованы.
		"era_8bit":
			return _build_era_dawn()   # Sonnet-B заменит
		"era_16bit":
			return _build_era_dawn()  # Sonnet-B заменит
		"era_cd_calm":
			return _build_era_dawn()  # Sonnet-B заменит
		"era_cd_crunch":
			return _build_era_dawn()  # Sonnet-B заменит
		"era_online":
			return _build_era_dawn()  # Sonnet-C заменит
		"era_hd":
			return _build_era_dawn()  # Sonnet-C заменит
		"era_modern":
			return _build_era_dawn()  # Sonnet-C заменит
		"era_future":
			return _build_era_dawn()  # Sonnet-C заменит
		_:
			return _build_era_dawn()


# --- era_dawn — paper+ink baseline ---

static func _build_era_dawn() -> Theme:
	var theme := Theme.new()
	var body_font: Font = _load_body_font()
	var display_font: Font = _load_display_font()
	var mono_font: Font = _load_mono_font()

	# Default font (D2)
	theme.default_font = body_font
	theme.default_font_size = Spacing.FS_BODY

	# Type variations (D1)
	_apply_type_variations(theme, body_font, display_font, mono_font)

	# StyleBox'ы (D3)
	_apply_panel_styleboxes(theme)
	_apply_button_styleboxes(theme, body_font)
	_apply_progress_styleboxes(theme)
	_apply_slider_styleboxes(theme)
	_apply_label_colors(theme)
	_apply_optionbutton_styleboxes(theme, body_font)

	return theme


# --- Fonts (D2) ---

static func _load_body_font() -> Font:
	var f: Font = _try_load("res://theme/fonts/Onest-Regular.ttf")
	if f != null:
		return f
	return _system_font(["Onest", "Inter", "Helvetica", "Arial", "sans-serif"])


static func _load_display_font() -> Font:
	var f: Font = _try_load("res://theme/fonts/Unbounded-Bold.ttf")
	if f != null:
		return f
	return _system_font(["Unbounded", "Onest", "Helvetica", "Arial", "sans-serif"])


static func _load_mono_font() -> Font:
	var f: Font = _try_load("res://theme/fonts/JetBrainsMono-Regular.ttf")
	if f != null:
		return f
	return _system_font(["JetBrains Mono", "Menlo", "Consolas", "monospace"])


static func _try_load(path: String) -> Font:
	if ResourceLoader.exists(path):
		return load(path) as Font
	return null


static func _system_font(family_names: Array) -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(family_names)
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


# --- Type variations (D1) ---
# Набор: display, h1, h2, h3, body, small, xs, caps, mono, money.
# Применяются через label.theme_type_variation = "h1" и т.п.

static func _apply_type_variations(theme: Theme, body: Font, display: Font, mono: Font) -> void:
	_set_label_var(theme, "display", display, Spacing.FS_DISPLAY, Colors.INK)
	_set_label_var(theme, "h1",      display, Spacing.FS_H1,      Colors.INK)
	_set_label_var(theme, "h2",      display, Spacing.FS_H2,      Colors.INK)
	_set_label_var(theme, "h3",      body,    Spacing.FS_H3,      Colors.INK)
	_set_label_var(theme, "body",    body,    Spacing.FS_BODY,    Colors.INK)
	_set_label_var(theme, "small",   body,    Spacing.FS_SM,      Colors.INK_SOFT)
	_set_label_var(theme, "xs",      body,    Spacing.FS_XS,      Colors.INK_FAINT)
	_set_label_var(theme, "caps",    display, Spacing.FS_H2,      Colors.INK)
	_set_label_var(theme, "mono",    mono,    Spacing.FS_MONO,    Colors.INK)
	_set_label_var(theme, "money",   mono,    Spacing.FS_H3,      Colors.MUSTARD)


static func _set_label_var(theme: Theme, name: String, font: Font, size: int, color: Color) -> void:
	theme.set_type_variation(name, "Label")
	theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)


# --- Panel StyleBox (D3 — card) ---
# card: bg=PAPER_2, border=INK_FAINT 1px, corner=R_LG, sticker-shadow offset (4,4).

static func _apply_panel_styleboxes(theme: Theme) -> void:
	theme.set_stylebox("panel", "PanelContainer", _make_card_stylebox(false))

	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_card_stylebox(true))

	# ChipHUD — компактная обёртка без sticker-shadow.
	theme.set_type_variation("ChipHUD", "PanelContainer")
	theme.set_stylebox("panel", "ChipHUD", _make_chip_stylebox())

	# Toast варианты.
	theme.set_type_variation("ToastInfo", "PanelContainer")
	theme.set_stylebox("panel", "ToastInfo", _make_toast_stylebox("info"))
	theme.set_type_variation("ToastSuccess", "PanelContainer")
	theme.set_stylebox("panel", "ToastSuccess", _make_toast_stylebox("success"))
	theme.set_type_variation("ToastWarning", "PanelContainer")
	theme.set_stylebox("panel", "ToastWarning", _make_toast_stylebox("warning"))


static func _make_card_stylebox(large: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK_FAINT
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	var radius: int = Spacing.R_XL if large else Spacing.R_LG
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	# Sticker-shadow: solid offset, no blur (HANDOFF §3.1).
	sb.shadow_color = Colors.INK
	sb.shadow_size = 0
	sb.shadow_offset = Spacing.SHADOW_OFFSET_LG if large else Spacing.SHADOW_OFFSET
	var pad: int = Spacing.SPACE_6 if large else Spacing.SPACE_5
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


static func _make_chip_stylebox() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	sb.shadow_size = 0
	sb.shadow_offset = Vector2.ZERO
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	return sb


static func _make_toast_stylebox(kind: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	match kind:
		"success": sb.bg_color = Colors.LIME_TINT
		"warning": sb.bg_color = Colors.MAGENTA_TINT
		_:         sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_MD
	sb.corner_radius_top_right = Spacing.R_MD
	sb.corner_radius_bottom_left = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.shadow_size = 0
	sb.shadow_offset = Vector2.ZERO
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	return sb


# --- Button StyleBox (D3) ---
# normal: PAPER_2 bg, INK border, sticker-shadow (4,4).
# hover:  PAPER_3 bg, MUSTARD border (P16 spec), shadow (3,3).
# pressed: INK_PRESS bg, INK border, shadow (0,0) + expand margins.
# disabled: PAPER_3 bg, INK_FAINT border, shadow (0,0), modulate alpha 0.45 via font_disabled_color.
# focus: transparent + MAGENTA outline, 3px expand.

static func _apply_button_styleboxes(theme: Theme, body: Font) -> void:
	theme.set_stylebox("normal",   "Button", _make_button_sb("normal"))
	theme.set_stylebox("hover",    "Button", _make_button_sb("hover"))
	theme.set_stylebox("pressed",  "Button", _make_button_sb("pressed"))
	theme.set_stylebox("disabled", "Button", _make_button_sb("disabled"))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb())
	theme.set_font("font", "Button", body)
	theme.set_font_size("font_size", "Button", Spacing.FS_BODY)
	theme.set_color("font_color",          "Button", Colors.INK)
	theme.set_color("font_hover_color",    "Button", Colors.INK)
	theme.set_color("font_pressed_color",  "Button", Colors.INK)
	theme.set_color("font_disabled_color", "Button", Colors.INK_FAINT)


static func _make_button_sb(state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_MD
	sb.corner_radius_top_right = Spacing.R_MD
	sb.corner_radius_bottom_left = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.shadow_size = 0
	sb.shadow_color = Colors.INK
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	match state:
		"normal":
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK
			sb.shadow_offset = Spacing.SHADOW_OFFSET
		"hover":
			# P16 spec: hover → MUSTARD border accent, paper_3 bg.
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.MUSTARD
			sb.shadow_offset = Vector2(3.0, 3.0)
		"pressed":
			sb.bg_color = Colors.INK_PRESS
			sb.border_color = Colors.INK
			sb.shadow_offset = Vector2.ZERO
			sb.expand_margin_left = -2.0
			sb.expand_margin_top = -2.0
		"disabled":
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK_FAINT
			sb.shadow_offset = Vector2.ZERO
	return sb


static func _make_button_focus_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.border_color = Colors.MAGENTA
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = Spacing.R_MD + 3
	sb.corner_radius_top_right = Spacing.R_MD + 3
	sb.corner_radius_bottom_left = Spacing.R_MD + 3
	sb.corner_radius_bottom_right = Spacing.R_MD + 3
	sb.expand_margin_left = 3.0
	sb.expand_margin_right = 3.0
	sb.expand_margin_top = 3.0
	sb.expand_margin_bottom = 3.0
	return sb


# --- Progress StyleBox (D3) ---
# bg-empty: PAPER_3, INK_FAINT border, R_SM corner.
# fill default: stage_color (design=BLUE, code=VIOLET, art=ORANGE, sound=LIME).

static func _apply_progress_styleboxes(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _make_progress_bg())
	# Default fill = sound (LIME). Per-stage override через UIThemeBuilder.stage_fill().
	theme.set_stylebox("fill", "ProgressBar", _make_progress_fill(Colors.LIME, Colors.LIME_2))


static func _make_progress_bg() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_3
	sb.border_color = Colors.INK_FAINT
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	return sb


static func _make_progress_fill(color_top: Color, _color_bottom: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color_top
	sb.corner_radius_top_left = Spacing.R_SM - 1
	sb.corner_radius_top_right = Spacing.R_SM - 1
	sb.corner_radius_bottom_left = Spacing.R_SM - 1
	sb.corner_radius_bottom_right = Spacing.R_SM - 1
	return sb


# Per-stage fill helper (зеркалит UIThemeBuilder.stage_fill для совместимости).
static func stage_fill(stage: String) -> StyleBoxFlat:
	var c: Color = Colors.for_stage(stage)
	var c2: Color = Colors.for_stage_dark(stage)
	return _make_progress_fill(c, c2)


# --- Slider StyleBox (D3) ---
# track: PAPER_3, INK_FAINT border, R_SM corner.
# grabber_area: MUSTARD fill (в focus).
# grabber: INK circle, MUSTARD on focus через highlight variant.

static func _apply_slider_styleboxes(theme: Theme) -> void:
	var bg := _make_progress_bg()
	theme.set_stylebox("slider", "HSlider", bg)
	theme.set_stylebox("grabber_area", "HSlider", _make_grabber_area(false))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _make_grabber_area(true))
	theme.set_icon("grabber", "HSlider", _make_grabber_texture(false))
	theme.set_icon("grabber_highlight", "HSlider", _make_grabber_texture(true))


static func _make_grabber_area(highlight: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	# highlight (focus) → MUSTARD акцент; normal → MAGENTA (как у UIThemeBuilder).
	sb.bg_color = Colors.MUSTARD if highlight else Colors.MAGENTA
	sb.corner_radius_top_left = Spacing.R_SM - 1
	sb.corner_radius_bottom_left = Spacing.R_SM - 1
	return sb


static func _make_grabber_texture(highlight: bool) -> Texture2D:
	var size := 28
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var bg_color: Color = Colors.MUSTARD if highlight else Colors.INK
	var shadow := Color(0.0, 0.0, 0.0, 0.55)
	_fill_circle(img, Vector2i(13, 13), 11, shadow)
	_fill_circle(img, Vector2i(12, 12), 11, bg_color)
	_stroke_circle(img, Vector2i(12, 12), 11, Colors.INK)
	return ImageTexture.create_from_image(img)


static func _fill_circle(img: Image, center: Vector2i, radius: int, color: Color) -> void:
	var r2: int = radius * radius
	for y in range(max(0, center.y - radius), min(img.get_height(), center.y + radius + 1)):
		for x in range(max(0, center.x - radius), min(img.get_width(), center.x + radius + 1)):
			var dx: int = x - center.x
			var dy: int = y - center.y
			if dx * dx + dy * dy <= r2:
				img.set_pixel(x, y, color)


static func _stroke_circle(img: Image, center: Vector2i, radius: int, color: Color) -> void:
	var r_out2: int = radius * radius
	var r_in2: int = (radius - 2) * (radius - 2)
	for y in range(max(0, center.y - radius), min(img.get_height(), center.y + radius + 1)):
		for x in range(max(0, center.x - radius), min(img.get_width(), center.x + radius + 1)):
			var dx: int = x - center.x
			var dy: int = y - center.y
			var d2: int = dx * dx + dy * dy
			if d2 <= r_out2 and d2 >= r_in2:
				img.set_pixel(x, y, color)


# --- Label colors ---

static func _apply_label_colors(theme: Theme) -> void:
	theme.set_color("font_color", "Label", Colors.INK)


# --- OptionButton ---

static func _apply_optionbutton_styleboxes(theme: Theme, body: Font) -> void:
	theme.set_stylebox("normal",   "OptionButton", _make_button_sb("normal"))
	theme.set_stylebox("hover",    "OptionButton", _make_button_sb("hover"))
	theme.set_stylebox("pressed",  "OptionButton", _make_button_sb("pressed"))
	theme.set_stylebox("disabled", "OptionButton", _make_button_sb("disabled"))
	theme.set_stylebox("focus",    "OptionButton", _make_button_focus_sb())
	theme.set_font("font", "OptionButton", body)
	theme.set_font_size("font_size", "OptionButton", Spacing.FS_BODY)
	theme.set_color("font_color", "OptionButton", Colors.INK)
	# PopupMenu
	theme.set_stylebox("panel", "PopupMenu", _make_card_stylebox(false))
	theme.set_font("font", "PopupMenu", body)
	theme.set_font_size("font_size", "PopupMenu", Spacing.FS_BODY)
	theme.set_color("font_color", "PopupMenu", Colors.INK)
	theme.set_color("font_hover_color", "PopupMenu", Colors.PAPER_2)
	var sb_hover := StyleBoxFlat.new()
	sb_hover.bg_color = Colors.MAGENTA
	sb_hover.corner_radius_top_left = Spacing.R_SM
	sb_hover.corner_radius_top_right = Spacing.R_SM
	sb_hover.corner_radius_bottom_left = Spacing.R_SM
	sb_hover.corner_radius_bottom_right = Spacing.R_SM
	theme.set_stylebox("hover", "PopupMenu", sb_hover)
