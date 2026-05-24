class_name UIThemeBuilder
extends RefCounted

# Сборщик Theme-ресурса GameDevTitan (рубежи D1-D3 дизайн-системы).
# Дизайн-агент сделал HANDOFF — переносим построчно: типографика, StyleBox'ы,
# type variations для h1/h2/h3/display/caps/mono/xs.
#
# Использование:
#   var theme := UIThemeBuilder.build_main()
#   self.theme = theme   # на root Control сцены
#
# Если придут реальные .ttf шрифты — положить в res://theme/fonts/ и
# заменить _load_font() ниже. Сейчас SystemFont fallback с Кириллицей.

const PRO_MODE := "prologue"
const FIN_MODE := "finale"
const FIN_BRANCH_DEFAULT := "default"
const FIN_BRANCH_NEGATIVE := "negative"


static func build_main() -> Theme:
	var theme := Theme.new()
	_apply_fonts(theme, false)
	_apply_type_variations(theme, false)
	_apply_panel_styleboxes(theme, false)
	_apply_button_styleboxes(theme, false)
	_apply_progress_styleboxes(theme, false)
	_apply_slider_styleboxes(theme, false)
	_apply_label_colors(theme, false)
	_apply_optionbutton_styleboxes(theme, false)
	return theme


static func build_prologue() -> Theme:
	var theme := Theme.new()
	_apply_fonts(theme, true)
	_apply_type_variations(theme, true)
	_apply_panel_styleboxes(theme, true)
	_apply_button_styleboxes(theme, true)
	_apply_progress_styleboxes(theme, true)
	_apply_slider_styleboxes(theme, true)
	_apply_label_colors(theme, true)
	_apply_optionbutton_styleboxes(theme, true)
	return theme


# P8 Задача 2 — финал-тема. Серединная между прологом и main:
#   - серифный шрифт (как в прологе) — оба «театральные» акта.
#   - палитра — FIN_* (default) или FIN_NEG_* (negative): фиолетово-серая /
#     синяя-стальная — выбор по ветке `MoralityTracker.is_negative_branch()`.
#   - card stylebox со sticker-shadow (как в main), но в финал-цветах.
# Темы переключаются мгновенно в `_show_finale_mode`; bg-tween (`_bg_rect.color
# → FIN_BG`) делает «занавес». См. phase-1-p8-artdir-endgame-finale.md §«Задача 2».
static func build_finale(branch: String = FIN_BRANCH_DEFAULT) -> Theme:
	var negative: bool = branch == FIN_BRANCH_NEGATIVE
	var theme := Theme.new()
	_apply_fonts(theme, true)  # серифный шрифт = тот же что в прологе
	_apply_finale_type_variations(theme, negative)
	_apply_finale_panel_styleboxes(theme, negative)
	_apply_finale_button_styleboxes(theme, negative)
	_apply_progress_styleboxes(theme, true)
	_apply_slider_styleboxes(theme, true)
	_apply_finale_label_colors(theme, negative)
	_apply_finale_optionbutton_styleboxes(theme, negative)
	return theme


# --- Fonts (D2) ---

static func _apply_fonts(theme: Theme, prologue: bool) -> void:
	var body_font: Font = _load_body_font(prologue)
	var display_font: Font = _load_display_font(prologue)
	var mono_font: Font = _load_mono_font()

	theme.default_font = body_font
	theme.default_font_size = Spacing.FS_BODY

	# Сохраняем display/mono как ресурсы — type variations берут их.
	# Godot 4.6 Theme не имеет «именованных шрифтов»; каждый class+variation указывает свой font.


static func _load_body_font(prologue: bool) -> Font:
	# Попытка загрузить пользовательский .ttf, иначе SystemFont с Кириллицей.
	if prologue:
		var pro: Font = _try_load("res://theme/fonts/IMFellDWPica-Regular.ttf")
		if pro != null: return pro
		return _system_font(["IM Fell DW Pica", "DejaVu Serif", "Georgia", "serif"])
	var body: Font = _try_load("res://theme/fonts/Onest-Regular.ttf")
	if body != null: return body
	return _system_font(["Onest", "Inter", "Helvetica", "Arial", "sans-serif"])


static func _load_display_font(prologue: bool) -> Font:
	if prologue:
		return _load_body_font(true)  # пролог использует один и тот же серифный
	var display: Font = _try_load("res://theme/fonts/Unbounded-Bold.ttf")
	if display != null: return display
	return _system_font(["Unbounded", "Onest", "Helvetica", "Arial", "sans-serif"])


static func _load_mono_font() -> Font:
	var m: Font = _try_load("res://theme/fonts/JetBrainsMono-Regular.ttf")
	if m != null: return m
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


# --- Type variations (D2) ---
# Type variations — это «именованные стили текста» в Godot Theme. Применяются
# через `label.theme_type_variation = "h1"` и т.п.

static func _apply_type_variations(theme: Theme, prologue: bool) -> void:
	var display_font: Font = _load_display_font(prologue)
	var body_font: Font = _load_body_font(prologue)
	var mono_font: Font = _load_mono_font()
	var text_color: Color = Colors.PRO_INK if prologue else Colors.INK
	var soft_color: Color = Colors.PRO_INK_2 if prologue else Colors.INK_SOFT
	var faint_color: Color = Colors.PRO_INK_2 if prologue else Colors.INK_FAINT

	_set_label_variation(theme, "display", display_font, Spacing.FS_DISPLAY, text_color)
	_set_label_variation(theme, "h1", display_font, Spacing.FS_H1, text_color)
	_set_label_variation(theme, "h2", display_font, Spacing.FS_H2, text_color)
	_set_label_variation(theme, "h3", body_font, Spacing.FS_H3, text_color)
	_set_label_variation(theme, "body", body_font, Spacing.FS_BODY, text_color)
	_set_label_variation(theme, "small", body_font, Spacing.FS_SM, soft_color)
	_set_label_variation(theme, "xs", body_font, Spacing.FS_XS, faint_color)
	_set_label_variation(theme, "mono", mono_font, Spacing.FS_MONO, text_color)
	_set_label_variation(theme, "caps", display_font, Spacing.FS_H2, text_color)
	_set_label_variation(theme, "money", mono_font, Spacing.FS_H3, Colors.MUSTARD if not prologue else Colors.PRO_ACCENT)


static func _set_label_variation(theme: Theme, name: String, font: Font, size: int, color: Color) -> void:
	# theme_type_variation в Godot — это базовый тип Label с переопределёнными свойствами.
	theme.set_type_variation(name, "Label")
	theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)


# --- Panel StyleBox (D3) ---

static func _apply_panel_styleboxes(theme: Theme, prologue: bool) -> void:
	# PanelContainer — карточка с sticker-shadow по HANDOFF §3.1.
	var card := _make_card_stylebox(prologue, false)
	theme.set_stylebox("panel", "PanelContainer", card)
	# Расширения для отдельных вариаций панели:
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_card_stylebox(prologue, true))
	# P2: chip-stylebox для HUD chip'ов (без sticker-shadow, R_SM, 1px border).
	# Артдир P2 §«Chip-stylebox»: тонкий компактный stylebox для HUD chip'ов,
	# чтобы они визуально не «звенели» с большими карточками.
	theme.set_type_variation("ChipHUD", "PanelContainer")
	theme.set_stylebox("panel", "ChipHUD", _make_chip_stylebox(prologue))
	# P2: 3 типа toast'ов — info / success / warning. У каждого свой фон-tint,
	# но общая форма: R_MD corner, 2px ink border, без sticker-shadow (toast плавает).
	theme.set_type_variation("ToastInfo", "PanelContainer")
	theme.set_stylebox("panel", "ToastInfo", _make_toast_stylebox(prologue, "info"))
	theme.set_type_variation("ToastSuccess", "PanelContainer")
	theme.set_stylebox("panel", "ToastSuccess", _make_toast_stylebox(prologue, "success"))
	theme.set_type_variation("ToastWarning", "PanelContainer")
	theme.set_stylebox("panel", "ToastWarning", _make_toast_stylebox(prologue, "warning"))
	# Background — голый ColorRect-цвет для root.
	# Godot 4.6: Theme не задаёт root background; делается через ColorRect в сцене.


# P2: chip-stylebox — компактная обёртка для HUD chip'ов (money / time / rep / hype / fan /
# warning / endgame). НЕ для era-pill (у того свой inline pill-stylebox с R_PILL).
# Параметры по спеке Артдира P2 §«Chip-stylebox»:
#   bg_color           = PAPER_2 (PRO_BG_2 в прологе)
#   border_color       = INK (PRO_INK_2 в прологе)
#   border_width_*     = 1 (тоньше чем 2px card)
#   corner_radius_*    = R_SM (6) (компактнее R_LG)
#   нет shadow_size/shadow_offset (без sticker-shadow)
#   content_margin l/r = SPACE_3 (12)
#   content_margin t/b = SPACE_1 (4)  (вертикально тонкий)
static func _make_chip_stylebox(prologue: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PRO_BG_2 if prologue else Colors.PAPER_2
	sb.border_color = Colors.PRO_INK_2 if prologue else Colors.INK
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	# Без sticker-shadow.
	sb.shadow_size = 0
	sb.shadow_offset = Vector2.ZERO
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	return sb


# P2: toast-stylebox — overlay поверх HUD. Три варианта по типу события.
# Параметры по спеке Артдира P2 §«Слой 2: Toast»:
#   info     → bg PAPER_2,        border INK,         2px
#   success  → bg LIME_TINT,      border INK,         2px
#   warning  → bg MAGENTA_TINT,   border INK,         2px
# corner = R_MD (8), padding horizontal=SPACE_3, vertical=SPACE_2.
# Без sticker-shadow — toast не «лежит», он плавает.
static func _make_toast_stylebox(prologue: bool, kind: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var bg: Color = Colors.PAPER_2
	match kind:
		"success": bg = Colors.LIME_TINT
		"warning": bg = Colors.MAGENTA_TINT
		_:         bg = Colors.PAPER_2
	if prologue:
		bg = Colors.PRO_BG_2
	sb.bg_color = bg
	sb.border_color = Colors.PRO_INK_2 if prologue else Colors.INK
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


static func _make_card_stylebox(prologue: bool, large: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PRO_BG_2 if prologue else Colors.PAPER_2
	sb.border_color = Colors.PRO_INK_2 if prologue else Colors.INK
	var bw: int = Spacing.BORDER_W
	sb.border_width_left = bw
	sb.border_width_right = bw
	sb.border_width_top = bw
	sb.border_width_bottom = bw
	var radius: int = Spacing.R_XL if large else Spacing.R_LG
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	# Sticker shadow — solid offset, no blur (HANDOFF §3.1 предупреждение).
	sb.shadow_color = Colors.PRO_BG if prologue else Colors.INK
	sb.shadow_size = 0
	sb.shadow_offset = Spacing.SHADOW_OFFSET_LG if large else Spacing.SHADOW_OFFSET
	# Padding (content margin) — внутренние отступы карточки.
	var pad: int = Spacing.SPACE_6 if large else Spacing.SPACE_5
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


# --- Button StyleBox (D3) ---

static func _apply_button_styleboxes(theme: Theme, prologue: bool) -> void:
	theme.set_stylebox("normal", "Button", _make_button_stylebox(prologue, "normal"))
	theme.set_stylebox("hover", "Button", _make_button_stylebox(prologue, "hover"))
	theme.set_stylebox("pressed", "Button", _make_button_stylebox(prologue, "pressed"))
	theme.set_stylebox("disabled", "Button", _make_button_stylebox(prologue, "disabled"))
	theme.set_stylebox("focus", "Button", _make_button_focus_stylebox(prologue))
	# Font для Button — то же, что body.
	theme.set_font("font", "Button", _load_body_font(prologue))
	theme.set_font_size("font_size", "Button", Spacing.FS_BODY)
	theme.set_color("font_color", "Button", Colors.PRO_INK if prologue else Colors.INK)
	theme.set_color("font_hover_color", "Button", Colors.PRO_INK if prologue else Colors.INK)
	theme.set_color("font_pressed_color", "Button", Colors.PRO_INK if prologue else Colors.INK)
	theme.set_color("font_disabled_color", "Button", Colors.PRO_INK_2 if prologue else Colors.INK_FAINT)


static func _make_button_stylebox(prologue: bool, state: String) -> StyleBoxFlat:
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
	sb.shadow_color = Colors.PRO_BG if prologue else Colors.INK
	# Padding for clickable comfort.
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	match state:
		"normal":
			sb.bg_color = Colors.PRO_BG_2 if prologue else Colors.PAPER_2
			sb.border_color = Colors.PRO_INK_2 if prologue else Colors.INK
			sb.shadow_offset = Spacing.SHADOW_OFFSET
		"hover":
			sb.bg_color = Colors.PRO_BG_3 if prologue else Colors.PAPER_3
			sb.border_color = Colors.PRO_INK_2 if prologue else Colors.INK_2
			sb.shadow_offset = Vector2(3, 3)
		"pressed":
			sb.bg_color = Colors.PRO_BG if prologue else Colors.INK_PRESS
			sb.border_color = Colors.PRO_INK_2 if prologue else Colors.INK
			sb.shadow_offset = Vector2(0, 0)
			# expand_margin симулирует «вдавленный» сдвиг.
			sb.expand_margin_left = -2
			sb.expand_margin_top = -2
		"disabled":
			sb.bg_color = Colors.PRO_BG_3 if prologue else Colors.PAPER_3
			sb.border_color = Colors.PRO_INK_2 if prologue else Colors.INK
			sb.shadow_offset = Vector2(0, 0)
	return sb


static func _make_button_focus_stylebox(prologue: bool) -> StyleBoxFlat:
	# Outline focus — 2px outline в magenta, offset 3px (HANDOFF §3.2).
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)  # прозрачный фон
	sb.border_color = Colors.PRO_ACCENT if prologue else Colors.MAGENTA
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = Spacing.R_MD + 3
	sb.corner_radius_top_right = Spacing.R_MD + 3
	sb.corner_radius_bottom_left = Spacing.R_MD + 3
	sb.corner_radius_bottom_right = Spacing.R_MD + 3
	sb.expand_margin_left = 3
	sb.expand_margin_right = 3
	sb.expand_margin_top = 3
	sb.expand_margin_bottom = 3
	return sb


# --- Progress StyleBox (D3) ---

static func _apply_progress_styleboxes(theme: Theme, prologue: bool) -> void:
	# Background (trough) — recessed.
	theme.set_stylebox("background", "ProgressBar", _make_progress_bg_stylebox(prologue))
	# Fill default — lime (sound). Per-stage заменяется в коде через override.
	theme.set_stylebox("fill", "ProgressBar", _make_progress_fill_stylebox(Colors.LIME, Colors.LIME_2))


static func _make_progress_bg_stylebox(prologue: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PRO_BG_3 if prologue else Colors.PAPER_3
	sb.border_color = Colors.PRO_INK_2 if prologue else Colors.INK
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	return sb


static func _make_progress_fill_stylebox(color_top: Color, color_bottom: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color_top
	# Gradient: Godot StyleBoxFlat не имеет настоящего gradient, эмулируем border фоном.
	sb.corner_radius_top_left = Spacing.R_SM - 1
	sb.corner_radius_top_right = Spacing.R_SM - 1
	sb.corner_radius_bottom_left = Spacing.R_SM - 1
	sb.corner_radius_bottom_right = Spacing.R_SM - 1
	return sb


# Per-stage fill — публичный helper, чтобы UI мог переопределить fill ProgressBar.
static func stage_fill(stage: String) -> StyleBoxFlat:
	var color: Color = Colors.for_stage(stage)
	var color_dark: Color = Colors.for_stage_dark(stage)
	return _make_progress_fill_stylebox(color, color_dark)


# --- Slider (D3) ---

static func _apply_slider_styleboxes(theme: Theme, prologue: bool) -> void:
	# Slider тоже использует stylebox для grabber, но Godot HSlider grabber'a через icon ставит.
	# Сделаем grabber через theme icon (см. ниже).
	var bg: StyleBoxFlat = _make_progress_bg_stylebox(prologue)
	theme.set_stylebox("slider", "HSlider", bg)
	theme.set_stylebox("grabber_area", "HSlider", _make_grabber_area_stylebox(prologue))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _make_grabber_area_stylebox(prologue))
	theme.set_icon("grabber", "HSlider", _make_grabber_texture(prologue))
	theme.set_icon("grabber_highlight", "HSlider", _make_grabber_texture(prologue))


static func _make_grabber_area_stylebox(prologue: bool) -> StyleBoxFlat:
	# Заполненная часть слайдера — fill за позицией grabber'а.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PRO_ACCENT if prologue else Colors.MAGENTA
	sb.corner_radius_top_left = Spacing.R_SM - 1
	sb.corner_radius_bottom_left = Spacing.R_SM - 1
	return sb


static func _make_grabber_texture(prologue: bool) -> Texture2D:
	# 24×24 чёрный круг с offset shadow. Готовим как ImageTexture в рантайме.
	var size := 28
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var bg: Color = Colors.PRO_BG if prologue else Colors.INK
	var shadow: Color = Color(0, 0, 0, 0.55) if not prologue else Color(0, 0, 0, 0.8)
	# Сначала тень (offset 2,2), потом основной круг.
	_fill_circle(img, Vector2i(13, 13), 11, shadow)
	_fill_circle(img, Vector2i(12, 12), 11, bg)
	# Border ink ring.
	_stroke_circle(img, Vector2i(12, 12), 11, Colors.INK if not prologue else Colors.PRO_INK_2)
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


# --- Label colors (D3) ---

static func _apply_label_colors(theme: Theme, prologue: bool) -> void:
	theme.set_color("font_color", "Label", Colors.PRO_INK if prologue else Colors.INK)


# --- OptionButton (dropdown) ---

static func _apply_optionbutton_styleboxes(theme: Theme, prologue: bool) -> void:
	# OptionButton — наследуется от Button, но имеет ещё popup и item theme.
	theme.set_stylebox("normal", "OptionButton", _make_button_stylebox(prologue, "normal"))
	theme.set_stylebox("hover", "OptionButton", _make_button_stylebox(prologue, "hover"))
	theme.set_stylebox("pressed", "OptionButton", _make_button_stylebox(prologue, "pressed"))
	theme.set_stylebox("disabled", "OptionButton", _make_button_stylebox(prologue, "disabled"))
	theme.set_stylebox("focus", "OptionButton", _make_button_focus_stylebox(prologue))
	theme.set_font("font", "OptionButton", _load_body_font(prologue))
	theme.set_font_size("font_size", "OptionButton", Spacing.FS_BODY)
	theme.set_color("font_color", "OptionButton", Colors.PRO_INK if prologue else Colors.INK)
	# PopupMenu для OptionButton — отдельный класс.
	theme.set_stylebox("panel", "PopupMenu", _make_card_stylebox(prologue, false))
	theme.set_font("font", "PopupMenu", _load_body_font(prologue))
	theme.set_font_size("font_size", "PopupMenu", Spacing.FS_BODY)
	theme.set_color("font_color", "PopupMenu", Colors.PRO_INK if prologue else Colors.INK)
	theme.set_color("font_hover_color", "PopupMenu", Colors.PRO_BG if prologue else Colors.PAPER_2)
	theme.set_stylebox("hover", "PopupMenu", _make_popup_hover_stylebox(prologue))


static func _make_popup_hover_stylebox(prologue: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PRO_ACCENT if prologue else Colors.MAGENTA
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	return sb


# === P8 Финал-тема — отдельные применятели по веткам (default/negative) =====
# Тут не передаём `prologue` булкой — вместо этого `negative` определяет
# смещение палитры. Шрифты используем общие с прологом (серифный IM Fell).

static func _finale_palette(negative: bool) -> Dictionary:
	# Источник цветов для финал-темы. Возвращает Dictionary, чтобы не плодить
	# дублирующие if'ы в каждом _apply_*.
	if negative:
		return {
			"bg":      Colors.FIN_NEG_BG,
			"bg_2":    Colors.FIN_NEG_BG_2,
			"bg_3":    Colors.FIN_NEG_BG_3,
			"ink":     Colors.FIN_NEG_INK,
			"ink_2":   Colors.FIN_NEG_INK_2,
			"accent":  Colors.FIN_NEG_ACCENT,
		}
	return {
		"bg":      Colors.FIN_BG,
		"bg_2":    Colors.FIN_BG_2,
		"bg_3":    Colors.FIN_BG_3,
		"ink":     Colors.FIN_INK,
		"ink_2":   Colors.FIN_INK_2,
		"accent":  Colors.FIN_ACCENT,
	}


static func _apply_finale_type_variations(theme: Theme, negative: bool) -> void:
	var pal: Dictionary = _finale_palette(negative)
	var display_font: Font = _load_display_font(true)
	var body_font: Font = _load_body_font(true)
	var mono_font: Font = _load_mono_font()
	var text_color: Color = pal["ink"]
	var soft_color: Color = pal["ink_2"]
	var faint_color: Color = pal["ink_2"]
	_set_label_variation(theme, "display", display_font, Spacing.FS_DISPLAY, text_color)
	_set_label_variation(theme, "h1", display_font, Spacing.FS_H1, text_color)
	_set_label_variation(theme, "h2", display_font, Spacing.FS_H2, text_color)
	_set_label_variation(theme, "h3", body_font, Spacing.FS_H3, text_color)
	_set_label_variation(theme, "body", body_font, Spacing.FS_BODY, text_color)
	_set_label_variation(theme, "small", body_font, Spacing.FS_SM, soft_color)
	_set_label_variation(theme, "xs", body_font, Spacing.FS_XS, faint_color)
	_set_label_variation(theme, "mono", mono_font, Spacing.FS_MONO, text_color)
	_set_label_variation(theme, "caps", display_font, Spacing.FS_H2, text_color)
	_set_label_variation(theme, "money", mono_font, Spacing.FS_H3, pal["accent"])


static func _apply_finale_panel_styleboxes(theme: Theme, negative: bool) -> void:
	# Card stylebox: bg_2 + bg_3 border, R_LG, sticker-shadow на bg.darkened.
	theme.set_stylebox("panel", "PanelContainer", _make_finale_card_stylebox(negative, false))
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_finale_card_stylebox(negative, true))


static func _make_finale_card_stylebox(negative: bool, large: bool) -> StyleBoxFlat:
	var pal: Dictionary = _finale_palette(negative)
	var sb := StyleBoxFlat.new()
	sb.bg_color = pal["bg_2"]
	sb.border_color = pal["bg_3"]
	var bw: int = Spacing.BORDER_W
	sb.border_width_left = bw
	sb.border_width_right = bw
	sb.border_width_top = bw
	sb.border_width_bottom = bw
	var radius: int = Spacing.R_XL if large else Spacing.R_LG
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	# Sticker-shadow по спеке: offset 4×4, цвет = bg.darkened(0.5), без blur.
	sb.shadow_color = pal["bg"].darkened(0.5)
	sb.shadow_size = 0
	sb.shadow_offset = Spacing.SHADOW_OFFSET_LG if large else Spacing.SHADOW_OFFSET
	var pad: int = Spacing.SPACE_6 if large else Spacing.SPACE_5
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


static func _apply_finale_button_styleboxes(theme: Theme, negative: bool) -> void:
	theme.set_stylebox("normal", "Button", _make_finale_button_stylebox(negative, "normal"))
	theme.set_stylebox("hover", "Button", _make_finale_button_stylebox(negative, "hover"))
	theme.set_stylebox("pressed", "Button", _make_finale_button_stylebox(negative, "pressed"))
	theme.set_stylebox("disabled", "Button", _make_finale_button_stylebox(negative, "disabled"))
	theme.set_stylebox("focus", "Button", _make_finale_button_focus_stylebox(negative))
	var pal: Dictionary = _finale_palette(negative)
	theme.set_font("font", "Button", _load_body_font(true))
	theme.set_font_size("font_size", "Button", Spacing.FS_BODY)
	theme.set_color("font_color", "Button", pal["ink"])
	theme.set_color("font_hover_color", "Button", pal["ink"])
	theme.set_color("font_pressed_color", "Button", pal["ink"])
	theme.set_color("font_disabled_color", "Button", pal["ink_2"])


static func _make_finale_button_stylebox(negative: bool, state: String) -> StyleBoxFlat:
	var pal: Dictionary = _finale_palette(negative)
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
	sb.shadow_color = pal["bg"]
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	match state:
		"normal":
			sb.bg_color = pal["bg_2"]
			sb.border_color = pal["bg_3"]
			sb.shadow_offset = Spacing.SHADOW_OFFSET
		"hover":
			sb.bg_color = pal["bg_3"]
			sb.border_color = pal["accent"]
			sb.shadow_offset = Vector2(3, 3)
		"pressed":
			sb.bg_color = pal["bg"]
			sb.border_color = pal["accent"]
			sb.shadow_offset = Vector2(0, 0)
			sb.expand_margin_left = -2
			sb.expand_margin_top = -2
		"disabled":
			sb.bg_color = pal["bg_3"]
			sb.border_color = pal["bg_3"]
			sb.shadow_offset = Vector2(0, 0)
	return sb


static func _make_finale_button_focus_stylebox(negative: bool) -> StyleBoxFlat:
	var pal: Dictionary = _finale_palette(negative)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = pal["accent"]
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = Spacing.R_MD + 3
	sb.corner_radius_top_right = Spacing.R_MD + 3
	sb.corner_radius_bottom_left = Spacing.R_MD + 3
	sb.corner_radius_bottom_right = Spacing.R_MD + 3
	sb.expand_margin_left = 3
	sb.expand_margin_right = 3
	sb.expand_margin_top = 3
	sb.expand_margin_bottom = 3
	return sb


static func _apply_finale_label_colors(theme: Theme, negative: bool) -> void:
	var pal: Dictionary = _finale_palette(negative)
	theme.set_color("font_color", "Label", pal["ink"])


static func _apply_finale_optionbutton_styleboxes(theme: Theme, negative: bool) -> void:
	var pal: Dictionary = _finale_palette(negative)
	theme.set_stylebox("normal", "OptionButton", _make_finale_button_stylebox(negative, "normal"))
	theme.set_stylebox("hover", "OptionButton", _make_finale_button_stylebox(negative, "hover"))
	theme.set_stylebox("pressed", "OptionButton", _make_finale_button_stylebox(negative, "pressed"))
	theme.set_stylebox("disabled", "OptionButton", _make_finale_button_stylebox(negative, "disabled"))
	theme.set_stylebox("focus", "OptionButton", _make_finale_button_focus_stylebox(negative))
	theme.set_font("font", "OptionButton", _load_body_font(true))
	theme.set_font_size("font_size", "OptionButton", Spacing.FS_BODY)
	theme.set_color("font_color", "OptionButton", pal["ink"])
	theme.set_stylebox("panel", "PopupMenu", _make_finale_card_stylebox(negative, false))
	theme.set_font("font", "PopupMenu", _load_body_font(true))
	theme.set_font_size("font_size", "PopupMenu", Spacing.FS_BODY)
	theme.set_color("font_color", "PopupMenu", pal["ink"])
	theme.set_color("font_hover_color", "PopupMenu", pal["bg"])
	var sb_hover := StyleBoxFlat.new()
	sb_hover.bg_color = pal["accent"]
	sb_hover.corner_radius_top_left = Spacing.R_SM
	sb_hover.corner_radius_top_right = Spacing.R_SM
	sb_hover.corner_radius_bottom_left = Spacing.R_SM
	sb_hover.corner_radius_bottom_right = Spacing.R_SM
	theme.set_stylebox("hover", "PopupMenu", sb_hover)
