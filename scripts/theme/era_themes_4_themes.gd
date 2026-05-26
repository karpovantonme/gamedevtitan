class_name EraThemes4
extends RefCounted

# Четыре темы эпох — P16-B (Sonnet-B).
# Поток B: era_8bit_famicom (D11), era_16bit_bullfrog (D12),
#           era_cd_win98 (D13), era_cd_diablo (D14 event-trigger mode).
#
# Использование:
#   var theme := EraThemes4.build_8bit_famicom()
#   get_tree().root.theme = theme
#
# Все цвета — локальные константы внутри каждой функции.
# Не загрязняем Colors autoload — это era-специфичные токены.
#
# Шрифты: пробуем загрузить era-specific .ttf из res://theme/fonts/.
# Если не найден — SystemFont fallback.
# Pixel font (8-bit): PressStart2P → fallback to monospace.
# Serif (16-bit/Diablo): Cinzel → fallback to Georgia/serif.
# Sans (Win98): Tahoma/Verdana → fallback to system sans-serif.

# ---------------------------------------------------------------------------
# D11 — era_8bit_famicom
# Источник: concepts/era-2-8bit.html
# Famicom Disk System warm. 1983–1988.
# Палитра: тёплый кремовый (#FFE4A8) фон, тёмно-синие JRPG-боксы (#102058),
# оранжевые рамки (#F26B1F), белый текст на тёмном.
# StyleBox: pixel-bordered — никаких скруглений, solid 2-3px border.
# ---------------------------------------------------------------------------

# era_8bit палитра (из era-2-8bit.html :root + JRPG box semantics)
const _8BIT_CREAM        := Color("#FFE4A8")  # --cream: основной тёплый bg
const _8BIT_CREAM_2      := Color("#F2C97A")  # --cream-2: hover / отступление
const _8BIT_ORANGE       := Color("#F26B1F")  # --orange: акцент, рамки
const _8BIT_ORANGE_D     := Color("#B83A00")  # --orange-d: pressed / тёмный
const _8BIT_RED          := Color("#D43017")  # --red: опасность, важные элементы
const _8BIT_NAVY         := Color("#102058")  # --navy: JRPG box bg (карточки)
const _8BIT_NAVY_2       := Color("#06112E")  # --navy-2: pressed card / тёмный
const _8BIT_WHITE        := Color("#FFFFFF")  # --white: текст на тёмном bg
const _8BIT_GOLD         := Color("#FFD040")  # --gold: highlight, деньги
const _8BIT_BLACK        := Color("#000000")  # --black: outer border
const _8BIT_GREEN        := Color("#58D044")  # --green: успех / прогресс fill
const _8BIT_MAGENTA      := Color("#E04098")  # --magenta: фокус outline

static func build_8bit_famicom() -> Theme:
	var theme := Theme.new()
	var pixel_font: Font = _load_pixel_font()
	var display_font: Font = pixel_font  # 8-bit — один шрифт везде

	# --- Default font ---
	theme.default_font = pixel_font
	theme.default_font_size = 11  # Press Start 2P читается на 10-12px

	# --- Label ---
	theme.set_color("font_color", "Label", _8BIT_WHITE)
	theme.set_font("font", "Label", pixel_font)
	theme.set_font_size("font_size", "Label", 11)

	# Type variations
	_set_label_var(theme, "display", display_font, 18, _8BIT_GOLD)
	_set_label_var(theme, "h1",      display_font, 16, _8BIT_GOLD)
	_set_label_var(theme, "h2",      display_font, 13, _8BIT_WHITE)
	_set_label_var(theme, "h3",      pixel_font,   11, _8BIT_WHITE)
	_set_label_var(theme, "body",    pixel_font,   10, _8BIT_WHITE)
	_set_label_var(theme, "small",   pixel_font,    9, _8BIT_CREAM)
	_set_label_var(theme, "xs",      pixel_font,    8, _8BIT_CREAM_2)
	_set_label_var(theme, "mono",    pixel_font,   10, _8BIT_GREEN)
	_set_label_var(theme, "caps",    display_font, 13, _8BIT_GOLD)
	_set_label_var(theme, "money",   pixel_font,   12, _8BIT_GOLD)

	# --- PanelContainer (карточка) — JRPG navy box ---
	# Sharp corners (0 radius), 2px outer black border + 1px inner white border = double-pixel border.
	# В Godot StyleBoxFlat нет double-border, имитируем: border=3, border_color=black, bg=navy.
	# Pixel-art: никаких radius, никакого shadow blur.
	var card := StyleBoxFlat.new()
	card.bg_color = _8BIT_NAVY
	card.border_color = _8BIT_BLACK
	card.border_width_left   = 3
	card.border_width_right  = 3
	card.border_width_top    = 3
	card.border_width_bottom = 3
	card.corner_radius_top_left     = 0
	card.corner_radius_top_right    = 0
	card.corner_radius_bottom_left  = 0
	card.corner_radius_bottom_right = 0
	card.shadow_size = 0
	card.shadow_offset = Vector2(4, 4)
	card.shadow_color = _8BIT_BLACK
	card.content_margin_left   = 16
	card.content_margin_right  = 16
	card.content_margin_top    = 16
	card.content_margin_bottom = 16
	theme.set_stylebox("panel", "PanelContainer", card)

	theme.set_type_variation("CardLg", "PanelContainer")
	var card_lg := card.duplicate() as StyleBoxFlat
	card_lg.content_margin_left   = 24
	card_lg.content_margin_right  = 24
	card_lg.content_margin_top    = 24
	card_lg.content_margin_bottom = 24
	card_lg.shadow_offset = Vector2(6, 6)
	theme.set_stylebox("panel", "CardLg", card_lg)

	# ChipHUD — orange-bordered compact chip
	theme.set_type_variation("ChipHUD", "PanelContainer")
	var chip := StyleBoxFlat.new()
	chip.bg_color = _8BIT_NAVY
	chip.border_color = _8BIT_ORANGE
	chip.border_width_left   = 2
	chip.border_width_right  = 2
	chip.border_width_top    = 2
	chip.border_width_bottom = 2
	chip.corner_radius_top_left     = 0
	chip.corner_radius_top_right    = 0
	chip.corner_radius_bottom_left  = 0
	chip.corner_radius_bottom_right = 0
	chip.shadow_size = 0
	chip.shadow_offset = Vector2.ZERO
	chip.content_margin_left   = 12
	chip.content_margin_right  = 12
	chip.content_margin_top    = 4
	chip.content_margin_bottom = 4
	theme.set_stylebox("panel", "ChipHUD", chip)

	# --- Button — pixel-art стиль ---
	# Normal: navy bg, orange 2px border, square corners.
	# Hover:  cream bg, orange border — инверсия.
	# Pressed: navy-2 bg, offset-down.
	# Disabled: dim version.
	var btn_normal := _make_8bit_button("normal")
	var btn_hover  := _make_8bit_button("hover")
	var btn_press  := _make_8bit_button("pressed")
	var btn_dis    := _make_8bit_button("disabled")
	theme.set_stylebox("normal",   "Button", btn_normal)
	theme.set_stylebox("hover",    "Button", btn_hover)
	theme.set_stylebox("pressed",  "Button", btn_press)
	theme.set_stylebox("disabled", "Button", btn_dis)
	var btn_focus := StyleBoxFlat.new()
	btn_focus.bg_color = Color(0, 0, 0, 0)
	btn_focus.border_color = _8BIT_MAGENTA
	btn_focus.border_width_left   = 2
	btn_focus.border_width_right  = 2
	btn_focus.border_width_top    = 2
	btn_focus.border_width_bottom = 2
	btn_focus.corner_radius_top_left     = 0
	btn_focus.corner_radius_top_right    = 0
	btn_focus.corner_radius_bottom_left  = 0
	btn_focus.corner_radius_bottom_right = 0
	btn_focus.expand_margin_left   = 3
	btn_focus.expand_margin_right  = 3
	btn_focus.expand_margin_top    = 3
	btn_focus.expand_margin_bottom = 3
	theme.set_stylebox("focus", "Button", btn_focus)
	theme.set_font("font", "Button", pixel_font)
	theme.set_font_size("font_size", "Button", 10)
	theme.set_color("font_color",          "Button", _8BIT_WHITE)
	theme.set_color("font_hover_color",    "Button", _8BIT_NAVY)
	theme.set_color("font_pressed_color",  "Button", _8BIT_WHITE)
	theme.set_color("font_disabled_color", "Button", _8BIT_CREAM_2)

	# --- ProgressBar — 8-bit dithered fill ---
	# Trough: cream bg, black border.
	# Fill: solid green — дизайн-намёк на 8-bit.
	var prog_bg := StyleBoxFlat.new()
	prog_bg.bg_color = _8BIT_CREAM_2
	prog_bg.border_color = _8BIT_BLACK
	prog_bg.border_width_left   = 2
	prog_bg.border_width_right  = 2
	prog_bg.border_width_top    = 2
	prog_bg.border_width_bottom = 2
	prog_bg.corner_radius_top_left     = 0
	prog_bg.corner_radius_top_right    = 0
	prog_bg.corner_radius_bottom_left  = 0
	prog_bg.corner_radius_bottom_right = 0
	theme.set_stylebox("background", "ProgressBar", prog_bg)

	var prog_fill := StyleBoxFlat.new()
	prog_fill.bg_color = _8BIT_GREEN
	prog_fill.corner_radius_top_left     = 0
	prog_fill.corner_radius_top_right    = 0
	prog_fill.corner_radius_bottom_left  = 0
	prog_fill.corner_radius_bottom_right = 0
	theme.set_stylebox("fill", "ProgressBar", prog_fill)

	# --- HSlider — chunky pixel grabber ---
	var slider_bg := prog_bg.duplicate() as StyleBoxFlat
	theme.set_stylebox("slider", "HSlider", slider_bg)

	var grabber_area := StyleBoxFlat.new()
	grabber_area.bg_color = _8BIT_ORANGE
	grabber_area.corner_radius_top_left     = 0
	grabber_area.corner_radius_bottom_left  = 0
	theme.set_stylebox("grabber_area",           "HSlider", grabber_area)
	theme.set_stylebox("grabber_area_highlight",  "HSlider", grabber_area)

	# Chunky 12×20 rect grabber (pixel-art square)
	theme.set_icon("grabber",           "HSlider", _make_pixel_grabber(_8BIT_ORANGE, _8BIT_BLACK))
	theme.set_icon("grabber_highlight", "HSlider", _make_pixel_grabber(_8BIT_GOLD,   _8BIT_BLACK))

	# --- OptionButton ---
	theme.set_stylebox("normal",   "OptionButton", btn_normal)
	theme.set_stylebox("hover",    "OptionButton", btn_hover)
	theme.set_stylebox("pressed",  "OptionButton", btn_press)
	theme.set_stylebox("disabled", "OptionButton", btn_dis)
	theme.set_stylebox("focus",    "OptionButton", btn_focus)
	theme.set_font("font", "OptionButton", pixel_font)
	theme.set_font_size("font_size", "OptionButton", 10)
	theme.set_color("font_color", "OptionButton", _8BIT_WHITE)
	theme.set_stylebox("panel", "PopupMenu", card)
	theme.set_font("font", "PopupMenu", pixel_font)
	theme.set_font_size("font_size", "PopupMenu", 10)
	theme.set_color("font_color",       "PopupMenu", _8BIT_WHITE)
	theme.set_color("font_hover_color", "PopupMenu", _8BIT_NAVY)
	var popup_hover := StyleBoxFlat.new()
	popup_hover.bg_color = _8BIT_ORANGE
	popup_hover.corner_radius_top_left     = 0
	popup_hover.corner_radius_top_right    = 0
	popup_hover.corner_radius_bottom_left  = 0
	popup_hover.corner_radius_bottom_right = 0
	theme.set_stylebox("hover", "PopupMenu", popup_hover)

	return theme


static func _make_8bit_button(state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.border_width_left   = 2
	sb.border_width_right  = 2
	sb.border_width_top    = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left     = 0
	sb.corner_radius_top_right    = 0
	sb.corner_radius_bottom_left  = 0
	sb.corner_radius_bottom_right = 0
	sb.shadow_size = 0
	sb.content_margin_left   = 16
	sb.content_margin_right  = 16
	sb.content_margin_top    = 10
	sb.content_margin_bottom = 10
	match state:
		"normal":
			sb.bg_color    = _8BIT_NAVY
			sb.border_color = _8BIT_ORANGE
			sb.shadow_color = _8BIT_BLACK
			sb.shadow_offset = Vector2(4, 4)
		"hover":
			sb.bg_color    = _8BIT_CREAM
			sb.border_color = _8BIT_ORANGE
			sb.shadow_offset = Vector2(3, 3)
		"pressed":
			sb.bg_color    = _8BIT_NAVY_2
			sb.border_color = _8BIT_ORANGE_D
			sb.shadow_offset = Vector2(0, 0)
			sb.expand_margin_left = -2
			sb.expand_margin_top  = -2
		"disabled":
			sb.bg_color    = _8BIT_NAVY
			sb.border_color = Color("#4A4A4A")
			sb.shadow_offset = Vector2(0, 0)
	return sb


static func _make_pixel_grabber(fill_color: Color, border_color: Color) -> Texture2D:
	# 14×22 pixel-art rect grabber — solid, no rounding.
	var img := Image.create(14, 22, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# Border (1px all sides)
	for x in range(14):
		for y in range(22):
			if x == 0 or x == 13 or y == 0 or y == 21:
				img.set_pixel(x, y, border_color)
			else:
				img.set_pixel(x, y, fill_color)
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------------------
# D12 — era_16bit_bullfrog
# Источник: concepts/era-3-bullfrog.html
# Theme Hospital / Dungeon Keeper / Syndicate aesthetic. 1989–1995.
# Палитра: медно-латунная (#C8A040), тёмно-коричневое дерево (#4A2A10),
# бледная бумага (#E8D8A8), зелёный LCD (#58E040).
# StyleBox: skeumorphic beveled borders, no pure-flat fills.
# ---------------------------------------------------------------------------

const _16BIT_BRASS       := Color("#C8A040")  # --brass: основной металл
const _16BIT_BRASS_HI    := Color("#F0D070")  # --brass-hi: highlight (svет)
const _16BIT_BRASS_MD    := Color("#A88030")  # --brass-md: средний
const _16BIT_BRASS_LO    := Color("#604018")  # --brass-lo: тень бортика
const _16BIT_BRASS_DEEP  := Color("#2A1A08")  # --brass-deep: самая тёмная тень
const _16BIT_STEEL       := Color("#9E988C")  # --steel: сталь (нейтральный)
const _16BIT_STEEL_HI    := Color("#D4D0BC")  # --steel-hi: светлый блик стали
const _16BIT_WOOD        := Color("#4A2A10")  # --wood: морёное дерево (bg panels)
const _16BIT_WOOD_LO     := Color("#1F1006")  # --wood-lo: тёмный край дерева
const _16BIT_PAPER       := Color("#E8D8A8")  # --paper: текст/контент
const _16BIT_GREEN_LCD   := Color("#58E040")  # --green-lcd: LCD/индикатор
const _16BIT_GREEN_LCD_D := Color("#1A6020")  # --green-lcd-d: LCD темнее

static func build_16bit_bullfrog() -> Theme:
	var theme := Theme.new()
	var serif_font: Font = _load_serif_font()
	var display_font: Font = _load_display_serif_font()
	var mono_font: Font = _load_mono_font()

	# --- Default font ---
	theme.default_font = serif_font
	theme.default_font_size = 14

	# --- Label ---
	theme.set_color("font_color", "Label", _16BIT_PAPER)
	theme.set_font("font", "Label", serif_font)
	theme.set_font_size("font_size", "Label", 14)

	# Type variations — тяжёлый serif, бронзовые заголовки
	_set_label_var(theme, "display", display_font, 36, _16BIT_BRASS_HI)
	_set_label_var(theme, "h1",      display_font, 28, _16BIT_BRASS_HI)
	_set_label_var(theme, "h2",      display_font, 20, _16BIT_BRASS)
	_set_label_var(theme, "h3",      serif_font,   16, _16BIT_BRASS_MD)
	_set_label_var(theme, "body",    serif_font,   14, _16BIT_PAPER)
	_set_label_var(theme, "small",   serif_font,   12, _16BIT_STEEL_HI)
	_set_label_var(theme, "xs",      serif_font,   10, _16BIT_STEEL)
	_set_label_var(theme, "mono",    mono_font,    12, _16BIT_GREEN_LCD)
	_set_label_var(theme, "caps",    display_font, 20, _16BIT_BRASS)
	_set_label_var(theme, "money",   mono_font,    16, _16BIT_BRASS_HI)

	# --- PanelContainer (латунная рамка) ---
	# Beveled-эффект через вложенный bevel: offset shadow top-left = highlight,
	# bottom-right shadow = dark.
	# Godot StyleBoxFlat: shadow_offset (4,4) = heavy shadow один раз с нижнего-правого.
	# Имитируем латунный bevel через border_color = BRASS, bg = WOOD.
	var card := _make_bullfrog_card(false)
	theme.set_stylebox("panel", "PanelContainer", card)

	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_bullfrog_card(true))

	theme.set_type_variation("ChipHUD", "PanelContainer")
	var chip := StyleBoxFlat.new()
	chip.bg_color = _16BIT_BRASS_DEEP
	chip.border_color = _16BIT_BRASS_MD
	chip.border_width_left   = 2
	chip.border_width_right  = 2
	chip.border_width_top    = 2
	chip.border_width_bottom = 2
	chip.corner_radius_top_left     = 3
	chip.corner_radius_top_right    = 3
	chip.corner_radius_bottom_left  = 3
	chip.corner_radius_bottom_right = 3
	chip.shadow_size = 0
	chip.shadow_offset = Vector2.ZERO
	chip.content_margin_left   = 12
	chip.content_margin_right  = 12
	chip.content_margin_top    = 4
	chip.content_margin_bottom = 4
	theme.set_stylebox("panel", "ChipHUD", chip)

	# --- Button — brass beveled ---
	theme.set_stylebox("normal",   "Button", _make_bullfrog_button("normal"))
	theme.set_stylebox("hover",    "Button", _make_bullfrog_button("hover"))
	theme.set_stylebox("pressed",  "Button", _make_bullfrog_button("pressed"))
	theme.set_stylebox("disabled", "Button", _make_bullfrog_button("disabled"))
	var btn_focus := StyleBoxFlat.new()
	btn_focus.bg_color = Color(0, 0, 0, 0)
	btn_focus.border_color = _16BIT_BRASS_HI
	btn_focus.border_width_left   = 2
	btn_focus.border_width_right  = 2
	btn_focus.border_width_top    = 2
	btn_focus.border_width_bottom = 2
	btn_focus.corner_radius_top_left     = 5
	btn_focus.corner_radius_top_right    = 5
	btn_focus.corner_radius_bottom_left  = 5
	btn_focus.corner_radius_bottom_right = 5
	btn_focus.expand_margin_left   = 3
	btn_focus.expand_margin_right  = 3
	btn_focus.expand_margin_top    = 3
	btn_focus.expand_margin_bottom = 3
	theme.set_stylebox("focus", "Button", btn_focus)
	theme.set_font("font", "Button", serif_font)
	theme.set_font_size("font_size", "Button", 14)
	theme.set_color("font_color",          "Button", _16BIT_PAPER)
	theme.set_color("font_hover_color",    "Button", _16BIT_BRASS_HI)
	theme.set_color("font_pressed_color",  "Button", _16BIT_PAPER)
	theme.set_color("font_disabled_color", "Button", _16BIT_STEEL)

	# --- ProgressBar ---
	var prog_bg := StyleBoxFlat.new()
	prog_bg.bg_color = _16BIT_WOOD_LO
	prog_bg.border_color = _16BIT_BRASS_MD
	prog_bg.border_width_left   = 2
	prog_bg.border_width_right  = 2
	prog_bg.border_width_top    = 2
	prog_bg.border_width_bottom = 2
	prog_bg.corner_radius_top_left     = 3
	prog_bg.corner_radius_top_right    = 3
	prog_bg.corner_radius_bottom_left  = 3
	prog_bg.corner_radius_bottom_right = 3
	theme.set_stylebox("background", "ProgressBar", prog_bg)

	var prog_fill := StyleBoxFlat.new()
	prog_fill.bg_color = _16BIT_GREEN_LCD
	prog_fill.corner_radius_top_left     = 2
	prog_fill.corner_radius_top_right    = 2
	prog_fill.corner_radius_bottom_left  = 2
	prog_fill.corner_radius_bottom_right = 2
	theme.set_stylebox("fill", "ProgressBar", prog_fill)

	# --- HSlider ---
	theme.set_stylebox("slider", "HSlider", prog_bg.duplicate())
	var grabber_area := StyleBoxFlat.new()
	grabber_area.bg_color = _16BIT_BRASS
	grabber_area.corner_radius_top_left     = 2
	grabber_area.corner_radius_bottom_left  = 2
	theme.set_stylebox("grabber_area",           "HSlider", grabber_area)
	theme.set_stylebox("grabber_area_highlight",  "HSlider", grabber_area)
	theme.set_icon("grabber",           "HSlider", _make_bullfrog_grabber(false))
	theme.set_icon("grabber_highlight", "HSlider", _make_bullfrog_grabber(true))

	# --- OptionButton ---
	theme.set_stylebox("normal",   "OptionButton", _make_bullfrog_button("normal"))
	theme.set_stylebox("hover",    "OptionButton", _make_bullfrog_button("hover"))
	theme.set_stylebox("pressed",  "OptionButton", _make_bullfrog_button("pressed"))
	theme.set_stylebox("disabled", "OptionButton", _make_bullfrog_button("disabled"))
	theme.set_stylebox("focus",    "OptionButton", btn_focus)
	theme.set_font("font", "OptionButton", serif_font)
	theme.set_font_size("font_size", "OptionButton", 14)
	theme.set_color("font_color", "OptionButton", _16BIT_PAPER)
	theme.set_stylebox("panel", "PopupMenu", card)
	theme.set_font("font", "PopupMenu", serif_font)
	theme.set_font_size("font_size", "PopupMenu", 13)
	theme.set_color("font_color",       "PopupMenu", _16BIT_PAPER)
	theme.set_color("font_hover_color", "PopupMenu", _16BIT_BRASS_HI)
	var popup_hover := StyleBoxFlat.new()
	popup_hover.bg_color = _16BIT_BRASS_LO
	popup_hover.corner_radius_top_left     = 3
	popup_hover.corner_radius_top_right    = 3
	popup_hover.corner_radius_bottom_left  = 3
	popup_hover.corner_radius_bottom_right = 3
	theme.set_stylebox("hover", "PopupMenu", popup_hover)

	return theme


static func _make_bullfrog_card(large: bool) -> StyleBoxFlat:
	# Латунная рамка: border = BRASS (2px), внутри offset = BRASS_LO (имитация bevel).
	# bg = WOOD (тёмная деревянная панель). shadow = BRASS_DEEP offset (4,4).
	var sb := StyleBoxFlat.new()
	sb.bg_color = _16BIT_WOOD
	sb.border_color = _16BIT_BRASS
	var bw: int = 3
	sb.border_width_left   = bw
	sb.border_width_right  = bw
	sb.border_width_top    = bw
	sb.border_width_bottom = bw
	var r: int = 5 if not large else 7
	sb.corner_radius_top_left     = r
	sb.corner_radius_top_right    = r
	sb.corner_radius_bottom_left  = r
	sb.corner_radius_bottom_right = r
	# Sticker-shadow = BRASS_DEEP, offset (4,4) — золотая тень (skeumorphic)
	sb.shadow_color = _16BIT_BRASS_DEEP
	sb.shadow_size = 0
	sb.shadow_offset = Vector2(6, 6) if large else Vector2(4, 4)
	var pad: int = 24 if large else 20
	sb.content_margin_left   = pad
	sb.content_margin_right  = pad
	sb.content_margin_top    = pad
	sb.content_margin_bottom = pad
	return sb


static func _make_bullfrog_button(state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.border_width_left   = 2
	sb.border_width_right  = 2
	sb.border_width_top    = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left     = 4
	sb.corner_radius_top_right    = 4
	sb.corner_radius_bottom_left  = 4
	sb.corner_radius_bottom_right = 4
	sb.shadow_size = 0
	sb.content_margin_left   = 16
	sb.content_margin_right  = 16
	sb.content_margin_top    = 10
	sb.content_margin_bottom = 10
	match state:
		"normal":
			sb.bg_color    = _16BIT_WOOD
			sb.border_color = _16BIT_BRASS
			sb.shadow_color = _16BIT_BRASS_DEEP
			sb.shadow_offset = Vector2(4, 4)
		"hover":
			sb.bg_color    = _16BIT_WOOD
			sb.border_color = _16BIT_BRASS_HI
			sb.shadow_color = _16BIT_BRASS_DEEP
			sb.shadow_offset = Vector2(3, 3)
		"pressed":
			sb.bg_color    = _16BIT_BRASS_DEEP
			sb.border_color = _16BIT_BRASS_MD
			sb.shadow_offset = Vector2(0, 0)
			sb.expand_margin_left = -2
			sb.expand_margin_top  = -2
		"disabled":
			sb.bg_color    = _16BIT_WOOD_LO
			sb.border_color = _16BIT_STEEL
			sb.shadow_offset = Vector2(0, 0)
	return sb


static func _make_bullfrog_grabber(highlight: bool) -> Texture2D:
	# 20×28 — brass riveted grabber: round rect с highlight strip top.
	var w := 20
	var h := 28
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var fill_color: Color = _16BIT_BRASS_HI if highlight else _16BIT_BRASS
	var border_color: Color = _16BIT_BRASS_LO
	# Заполняем rect с 2px rounded bevel
	for y in range(h):
		for x in range(w):
			var on_border: bool = (x < 2 or x >= w - 2 or y < 2 or y >= h - 2)
			# corner cut (1px corner)
			var corner: bool = (x == 0 and y == 0) or (x == 0 and y == h-1) or \
							   (x == w-1 and y == 0) or (x == w-1 and y == h-1)
			if corner:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif on_border:
				img.set_pixel(x, y, border_color)
			elif y < 4:
				# Highlight strip top — bevel highlight
				img.set_pixel(x, y, _16BIT_BRASS_HI)
			else:
				img.set_pixel(x, y, fill_color)
	# Rivet: 2×2 dot in center
	var cx: int = w / 2 - 1
	var cy: int = h / 2 - 1
	for dy in range(2):
		for dx in range(2):
			img.set_pixel(cx + dx, cy + dy, _16BIT_BRASS_DEEP)
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------------------
# D13 — era_cd_win98
# Источник: concepts/era-4a-win98.html
# Win98 chrome. 1996–2002. Windows 98 / Theme Hospital / RollerCoaster Tycoon.
# Палитра: серый (#C0C0C0), белый highlight (#FFFFFF), тёмно-серый shadow (#404040),
# синий title bar (#0A246A → #A6CAF0).
# StyleBox: 2px outset bevel (top+left light, bottom+right dark) — классический 3D.
# ---------------------------------------------------------------------------

const _WIN98_GRAY        := Color("#C0C0C0")  # --gray: основной chrome bg
const _WIN98_LIGHT       := Color("#DFDFDF")  # --light: lighter gray
const _WIN98_HI          := Color("#FFFFFF")  # --hi: outset top+left highlight
const _WIN98_MD          := Color("#808080")  # --md: mid-gray shadow
const _WIN98_LO          := Color("#404040")  # --lo: dark shadow
const _WIN98_INK         := Color("#000000")  # --ink: text
const _WIN98_TB_BLUE     := Color("#0A246A")  # --tb-1: title bar dark blue
const _WIN98_TB_LIGHT    := Color("#A6CAF0")  # --tb-2: title bar light gradient
const _WIN98_TEAL        := Color("#008080")  # Windows 98 desktop teal
const _WIN98_CD_CYAN     := Color("#00C0C0")  # --cd-cyan: CD-era cyan accent

static func build_cd_win98() -> Theme:
	var theme := Theme.new()
	var sans_font: Font = _load_win98_font()
	var mono_font: Font = _load_mono_font()

	# --- Default ---
	theme.default_font = sans_font
	theme.default_font_size = 12

	# --- Label ---
	theme.set_color("font_color", "Label", _WIN98_INK)
	theme.set_font("font", "Label", sans_font)
	theme.set_font_size("font_size", "Label", 12)

	# Type variations — Tahoma-like compact sans
	_set_label_var(theme, "display", sans_font, 24, _WIN98_TB_BLUE)
	_set_label_var(theme, "h1",      sans_font, 20, _WIN98_TB_BLUE)
	_set_label_var(theme, "h2",      sans_font, 16, _WIN98_INK)
	_set_label_var(theme, "h3",      sans_font, 13, _WIN98_INK)
	_set_label_var(theme, "body",    sans_font, 12, _WIN98_INK)
	_set_label_var(theme, "small",   sans_font, 11, _WIN98_MD)
	_set_label_var(theme, "xs",      sans_font,  9, _WIN98_MD)
	_set_label_var(theme, "mono",    mono_font, 12, _WIN98_INK)
	_set_label_var(theme, "caps",    sans_font, 16, _WIN98_TB_BLUE)
	_set_label_var(theme, "money",   mono_font, 14, _WIN98_TB_BLUE)

	# --- PanelContainer (flat gray, outset border) ---
	# Win98 card = solid gray + 1px outset bevel.
	# Outset bevel: border_color = top+left HI (light), bottom+right LO (dark).
	# StyleBoxFlat один border_color — симулируем через shadow (bottom-right dark).
	var card := _make_win98_card(false)
	theme.set_stylebox("panel", "PanelContainer", card)

	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_win98_card(true))

	theme.set_type_variation("ChipHUD", "PanelContainer")
	var chip := StyleBoxFlat.new()
	chip.bg_color = _WIN98_GRAY
	chip.border_color = _WIN98_MD
	chip.border_width_left   = 1
	chip.border_width_right  = 1
	chip.border_width_top    = 1
	chip.border_width_bottom = 1
	chip.corner_radius_top_left     = 0
	chip.corner_radius_top_right    = 0
	chip.corner_radius_bottom_left  = 0
	chip.corner_radius_bottom_right = 0
	chip.shadow_size = 0
	chip.shadow_offset = Vector2.ZERO
	chip.content_margin_left   = 12
	chip.content_margin_right  = 12
	chip.content_margin_top    = 4
	chip.content_margin_bottom = 4
	theme.set_stylebox("panel", "ChipHUD", chip)

	# --- Button — beveled Win98 style ---
	# Normal: outset (light top+left, dark bottom+right).
	# Pressed: inset (reverse).
	theme.set_stylebox("normal",   "Button", _make_win98_button("normal"))
	theme.set_stylebox("hover",    "Button", _make_win98_button("hover"))
	theme.set_stylebox("pressed",  "Button", _make_win98_button("pressed"))
	theme.set_stylebox("disabled", "Button", _make_win98_button("disabled"))
	var btn_focus := StyleBoxFlat.new()
	btn_focus.bg_color = Color(0, 0, 0, 0)
	btn_focus.border_color = _WIN98_INK
	btn_focus.border_width_left   = 1
	btn_focus.border_width_right  = 1
	btn_focus.border_width_top    = 1
	btn_focus.border_width_bottom = 1
	btn_focus.corner_radius_top_left     = 0
	btn_focus.corner_radius_top_right    = 0
	btn_focus.corner_radius_bottom_left  = 0
	btn_focus.corner_radius_bottom_right = 0
	btn_focus.expand_margin_left   = 2
	btn_focus.expand_margin_right  = 2
	btn_focus.expand_margin_top    = 2
	btn_focus.expand_margin_bottom = 2
	theme.set_stylebox("focus", "Button", btn_focus)
	theme.set_font("font", "Button", sans_font)
	theme.set_font_size("font_size", "Button", 12)
	theme.set_color("font_color",          "Button", _WIN98_INK)
	theme.set_color("font_hover_color",    "Button", _WIN98_INK)
	theme.set_color("font_pressed_color",  "Button", _WIN98_INK)
	theme.set_color("font_disabled_color", "Button", _WIN98_MD)

	# --- ProgressBar ---
	var prog_bg := StyleBoxFlat.new()
	prog_bg.bg_color = _WIN98_LIGHT
	prog_bg.border_color = _WIN98_MD
	prog_bg.border_width_left   = 1
	prog_bg.border_width_right  = 1
	prog_bg.border_width_top    = 1
	prog_bg.border_width_bottom = 1
	prog_bg.corner_radius_top_left     = 0
	prog_bg.corner_radius_top_right    = 0
	prog_bg.corner_radius_bottom_left  = 0
	prog_bg.corner_radius_bottom_right = 0
	theme.set_stylebox("background", "ProgressBar", prog_bg)

	var prog_fill := StyleBoxFlat.new()
	prog_fill.bg_color = _WIN98_TB_BLUE
	prog_fill.corner_radius_top_left     = 0
	prog_fill.corner_radius_top_right    = 0
	prog_fill.corner_radius_bottom_left  = 0
	prog_fill.corner_radius_bottom_right = 0
	theme.set_stylebox("fill", "ProgressBar", prog_fill)

	# --- HSlider ---
	theme.set_stylebox("slider", "HSlider", prog_bg.duplicate())
	var grabber_area := StyleBoxFlat.new()
	grabber_area.bg_color = _WIN98_TB_LIGHT
	grabber_area.corner_radius_top_left     = 0
	grabber_area.corner_radius_bottom_left  = 0
	theme.set_stylebox("grabber_area",           "HSlider", grabber_area)
	theme.set_stylebox("grabber_area_highlight",  "HSlider", grabber_area)
	theme.set_icon("grabber",           "HSlider", _make_win98_grabber(false))
	theme.set_icon("grabber_highlight", "HSlider", _make_win98_grabber(true))

	# --- OptionButton ---
	theme.set_stylebox("normal",   "OptionButton", _make_win98_button("normal"))
	theme.set_stylebox("hover",    "OptionButton", _make_win98_button("hover"))
	theme.set_stylebox("pressed",  "OptionButton", _make_win98_button("pressed"))
	theme.set_stylebox("disabled", "OptionButton", _make_win98_button("disabled"))
	theme.set_stylebox("focus",    "OptionButton", btn_focus)
	theme.set_font("font", "OptionButton", sans_font)
	theme.set_font_size("font_size", "OptionButton", 12)
	theme.set_color("font_color", "OptionButton", _WIN98_INK)
	theme.set_stylebox("panel", "PopupMenu", card)
	theme.set_font("font", "PopupMenu", sans_font)
	theme.set_font_size("font_size", "PopupMenu", 12)
	theme.set_color("font_color",       "PopupMenu", _WIN98_INK)
	theme.set_color("font_hover_color", "PopupMenu", _WIN98_HI)
	var popup_hover := StyleBoxFlat.new()
	popup_hover.bg_color = _WIN98_TB_BLUE
	popup_hover.corner_radius_top_left     = 0
	popup_hover.corner_radius_top_right    = 0
	popup_hover.corner_radius_bottom_left  = 0
	popup_hover.corner_radius_bottom_right = 0
	theme.set_stylebox("hover", "PopupMenu", popup_hover)

	return theme


static func _make_win98_card(large: bool) -> StyleBoxFlat:
	# Flat gray + outset bevel simulation.
	# StyleBoxFlat имеет один border_color — используем LIGHT (top highlight).
	# Shadow (4,4) = LO (имитирует bottom+right dark bevel выступающий).
	var sb := StyleBoxFlat.new()
	sb.bg_color = _WIN98_GRAY
	sb.border_color = _WIN98_HI  # top+left highlight
	var bw: int = 2
	sb.border_width_left   = bw
	sb.border_width_right  = bw
	sb.border_width_top    = bw
	sb.border_width_bottom = bw
	sb.corner_radius_top_left     = 0
	sb.corner_radius_top_right    = 0
	sb.corner_radius_bottom_left  = 0
	sb.corner_radius_bottom_right = 0
	# Shadow = bottom+right dark border (offset 2,2 = Win98 bevel depth)
	sb.shadow_color = _WIN98_LO
	sb.shadow_size = 0
	sb.shadow_offset = Vector2(2, 2)
	var pad: int = 24 if large else 20
	sb.content_margin_left   = pad
	sb.content_margin_right  = pad
	sb.content_margin_top    = pad
	sb.content_margin_bottom = pad
	return sb


static func _make_win98_button(state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.border_width_left   = 2
	sb.border_width_right  = 2
	sb.border_width_top    = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left     = 0
	sb.corner_radius_top_right    = 0
	sb.corner_radius_bottom_left  = 0
	sb.corner_radius_bottom_right = 0
	sb.shadow_size = 0
	sb.content_margin_left   = 16
	sb.content_margin_right  = 16
	sb.content_margin_top    = 8
	sb.content_margin_bottom = 8
	match state:
		"normal":
			sb.bg_color    = _WIN98_GRAY
			sb.border_color = _WIN98_HI     # outset: top+left light
			sb.shadow_color = _WIN98_LO     # bottom+right dark
			sb.shadow_offset = Vector2(2, 2)
		"hover":
			sb.bg_color    = _WIN98_LIGHT
			sb.border_color = _WIN98_HI
			sb.shadow_color = _WIN98_LO
			sb.shadow_offset = Vector2(2, 2)
		"pressed":
			# Inset bevel (reverse) — border_color = dark, shadow = light
			sb.bg_color    = _WIN98_GRAY
			sb.border_color = _WIN98_MD     # inset: top+left dark (sunken)
			sb.shadow_color = _WIN98_HI
			sb.shadow_offset = Vector2(-1, -1)
			sb.expand_margin_left = 1
			sb.expand_margin_top  = 1
		"disabled":
			sb.bg_color    = _WIN98_GRAY
			sb.border_color = _WIN98_MD
			sb.shadow_offset = Vector2(0, 0)
	return sb


static func _make_win98_grabber(highlight: bool) -> Texture2D:
	# 16×20 — Win98 slider thumb: gray rect with outset bevel.
	var w := 16
	var h := 20
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(_WIN98_GRAY)
	# Outset bevel: top+left = HI, bottom+right = LO
	for x in range(w):
		img.set_pixel(x, 0,   _WIN98_HI)   # top
		img.set_pixel(x, h-1, _WIN98_LO)   # bottom
	for y in range(h):
		img.set_pixel(0,   y, _WIN98_HI)   # left
		img.set_pixel(w-1, y, _WIN98_LO)   # right
	# Second bevel layer
	for x in range(1, w - 1):
		img.set_pixel(x, 1,   _WIN98_LIGHT)
		img.set_pixel(x, h-2, _WIN98_MD)
	for y in range(1, h - 1):
		img.set_pixel(1,   y, _WIN98_LIGHT)
		img.set_pixel(w-2, y, _WIN98_MD)
	if highlight:
		# Blue tint when highlighted (focus)
		img.set_pixel(w/2, h/2, _WIN98_TB_LIGHT)
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------------------
# D14 — era_cd_diablo (event-trigger mode)
# Источник: concepts/era-4b-diablo.html
# Diablo II / AoE II / Heroes III dark. 1996–2002.
# Event-trigger mode: включается при event_diablo_commission (жанр dark_fantasy).
# Палитра: тёмный камень (#2A1E14), кость/пергамент (#C8B080),
# кровь (#8C1414), золото (#D4A030).
# StyleBox: готическая орнаментика через border, тёмные панели.
# ---------------------------------------------------------------------------

const _DIB_STONE_D    := Color("#2A1E14")  # --stone-d: тёмная каменная база
const _DIB_STONE      := Color("#4A3828")  # --stone: каменная поверхность
const _DIB_STONE_H    := Color("#6E5238")  # --stone-h: highlight камня
const _DIB_STONE_MID  := Color("#1A100A")  # --stone-mid: inner border/mortise
const _DIB_BONE       := Color("#C8B080")  # --bone: текст — пергамент/кость
const _DIB_BONE_D     := Color("#806040")  # --bone-d: border/frame
const _DIB_BLOOD      := Color("#8C1414")  # --blood: акцент (опасность, focus)
const _DIB_BLOOD_H    := Color("#C82828")  # --blood-h: hover accent
const _DIB_GOLD       := Color("#D4A030")  # --gold: заголовки, монеты
const _DIB_GOLD_H     := Color("#F8D070")  # --gold-h: highlight заголовков
const _DIB_PARCH      := Color("#E0C890")  # --parch: пергаментный текст

static func build_cd_diablo() -> Theme:
	var theme := Theme.new()
	var gothic_font: Font = _load_gothic_font()
	var body_font: Font = _load_serif_font()
	var mono_font: Font = _load_mono_font()

	# --- Default ---
	theme.default_font = body_font
	theme.default_font_size = 14

	# --- Label ---
	theme.set_color("font_color", "Label", _DIB_BONE)
	theme.set_font("font", "Label", body_font)
	theme.set_font_size("font_size", "Label", 14)

	# Type variations — gothic / medieval feel
	_set_label_var(theme, "display", gothic_font, 36, _DIB_GOLD_H)
	_set_label_var(theme, "h1",      gothic_font, 28, _DIB_GOLD)
	_set_label_var(theme, "h2",      gothic_font, 20, _DIB_GOLD)
	_set_label_var(theme, "h3",      body_font,   16, _DIB_BONE)
	_set_label_var(theme, "body",    body_font,   14, _DIB_BONE)
	_set_label_var(theme, "small",   body_font,   12, _DIB_BONE_D)
	_set_label_var(theme, "xs",      body_font,   10, _DIB_BONE_D)
	_set_label_var(theme, "mono",    mono_font,   12, _DIB_GOLD)
	_set_label_var(theme, "caps",    gothic_font, 20, _DIB_GOLD)
	_set_label_var(theme, "money",   mono_font,   16, _DIB_GOLD_H)

	# --- PanelContainer (dark stone + ornamental border) ---
	var card := _make_diablo_card(false)
	theme.set_stylebox("panel", "PanelContainer", card)

	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_diablo_card(true))

	theme.set_type_variation("ChipHUD", "PanelContainer")
	var chip := StyleBoxFlat.new()
	chip.bg_color = _DIB_STONE_MID
	chip.border_color = _DIB_BONE_D
	chip.border_width_left   = 2
	chip.border_width_right  = 2
	chip.border_width_top    = 2
	chip.border_width_bottom = 2
	chip.corner_radius_top_left     = 2
	chip.corner_radius_top_right    = 2
	chip.corner_radius_bottom_left  = 2
	chip.corner_radius_bottom_right = 2
	chip.shadow_size = 0
	chip.shadow_offset = Vector2.ZERO
	chip.content_margin_left   = 12
	chip.content_margin_right  = 12
	chip.content_margin_top    = 4
	chip.content_margin_bottom = 4
	theme.set_stylebox("panel", "ChipHUD", chip)

	# --- Button — dark stone с gold border ---
	theme.set_stylebox("normal",   "Button", _make_diablo_button("normal"))
	theme.set_stylebox("hover",    "Button", _make_diablo_button("hover"))
	theme.set_stylebox("pressed",  "Button", _make_diablo_button("pressed"))
	theme.set_stylebox("disabled", "Button", _make_diablo_button("disabled"))
	var btn_focus := StyleBoxFlat.new()
	btn_focus.bg_color = Color(0, 0, 0, 0)
	btn_focus.border_color = _DIB_BLOOD_H
	btn_focus.border_width_left   = 2
	btn_focus.border_width_right  = 2
	btn_focus.border_width_top    = 2
	btn_focus.border_width_bottom = 2
	btn_focus.corner_radius_top_left     = 2
	btn_focus.corner_radius_top_right    = 2
	btn_focus.corner_radius_bottom_left  = 2
	btn_focus.corner_radius_bottom_right = 2
	btn_focus.expand_margin_left   = 3
	btn_focus.expand_margin_right  = 3
	btn_focus.expand_margin_top    = 3
	btn_focus.expand_margin_bottom = 3
	theme.set_stylebox("focus", "Button", btn_focus)
	theme.set_font("font", "Button", body_font)
	theme.set_font_size("font_size", "Button", 14)
	theme.set_color("font_color",          "Button", _DIB_PARCH)
	theme.set_color("font_hover_color",    "Button", _DIB_GOLD_H)
	theme.set_color("font_pressed_color",  "Button", _DIB_BONE)
	theme.set_color("font_disabled_color", "Button", _DIB_BONE_D)

	# --- ProgressBar ---
	var prog_bg := StyleBoxFlat.new()
	prog_bg.bg_color = _DIB_STONE_MID
	prog_bg.border_color = _DIB_BONE_D
	prog_bg.border_width_left   = 2
	prog_bg.border_width_right  = 2
	prog_bg.border_width_top    = 2
	prog_bg.border_width_bottom = 2
	prog_bg.corner_radius_top_left     = 2
	prog_bg.corner_radius_top_right    = 2
	prog_bg.corner_radius_bottom_left  = 2
	prog_bg.corner_radius_bottom_right = 2
	theme.set_stylebox("background", "ProgressBar", prog_bg)

	var prog_fill := StyleBoxFlat.new()
	prog_fill.bg_color = _DIB_BLOOD
	prog_fill.corner_radius_top_left     = 1
	prog_fill.corner_radius_top_right    = 1
	prog_fill.corner_radius_bottom_left  = 1
	prog_fill.corner_radius_bottom_right = 1
	theme.set_stylebox("fill", "ProgressBar", prog_fill)

	# --- HSlider ---
	theme.set_stylebox("slider", "HSlider", prog_bg.duplicate())
	var grabber_area := StyleBoxFlat.new()
	grabber_area.bg_color = _DIB_BLOOD
	grabber_area.corner_radius_top_left     = 1
	grabber_area.corner_radius_bottom_left  = 1
	theme.set_stylebox("grabber_area",           "HSlider", grabber_area)
	theme.set_stylebox("grabber_area_highlight",  "HSlider", grabber_area)
	theme.set_icon("grabber",           "HSlider", _make_diablo_grabber(false))
	theme.set_icon("grabber_highlight", "HSlider", _make_diablo_grabber(true))

	# --- OptionButton ---
	theme.set_stylebox("normal",   "OptionButton", _make_diablo_button("normal"))
	theme.set_stylebox("hover",    "OptionButton", _make_diablo_button("hover"))
	theme.set_stylebox("pressed",  "OptionButton", _make_diablo_button("pressed"))
	theme.set_stylebox("disabled", "OptionButton", _make_diablo_button("disabled"))
	theme.set_stylebox("focus",    "OptionButton", btn_focus)
	theme.set_font("font", "OptionButton", body_font)
	theme.set_font_size("font_size", "OptionButton", 14)
	theme.set_color("font_color", "OptionButton", _DIB_PARCH)
	theme.set_stylebox("panel", "PopupMenu", card)
	theme.set_font("font", "PopupMenu", body_font)
	theme.set_font_size("font_size", "PopupMenu", 13)
	theme.set_color("font_color",       "PopupMenu", _DIB_BONE)
	theme.set_color("font_hover_color", "PopupMenu", _DIB_GOLD_H)
	var popup_hover := StyleBoxFlat.new()
	popup_hover.bg_color = _DIB_BLOOD
	popup_hover.corner_radius_top_left     = 2
	popup_hover.corner_radius_top_right    = 2
	popup_hover.corner_radius_bottom_left  = 2
	popup_hover.corner_radius_bottom_right = 2
	theme.set_stylebox("hover", "PopupMenu", popup_hover)

	return theme


static func _make_diablo_card(large: bool) -> StyleBoxFlat:
	# Тёмный камень. Внешний border = BONE_D (орнаментальный).
	# Внутренний эффект = shadow STONE_MID offset (2,2) = inset mortise.
	var sb := StyleBoxFlat.new()
	sb.bg_color = _DIB_STONE_D
	# Ornamental border: тройная граница — STONE_MID (outer mortar) + BONE_D (frame) + STONE (inner).
	# В StyleBoxFlat один border_color — берём BONE_D как основную латунь обводки.
	sb.border_color = _DIB_BONE_D
	var bw: int = 3
	sb.border_width_left   = bw
	sb.border_width_right  = bw
	sb.border_width_top    = bw
	sb.border_width_bottom = bw
	var r: int = 2  # минимальный радиус — не pure square, но почти
	sb.corner_radius_top_left     = r
	sb.corner_radius_top_right    = r
	sb.corner_radius_bottom_left  = r
	sb.corner_radius_bottom_right = r
	# Shadow = STONE_MID, offset (4,4) = тёмная пещерная тень
	sb.shadow_color = _DIB_STONE_MID
	sb.shadow_size = 0
	sb.shadow_offset = Vector2(6, 6) if large else Vector2(4, 4)
	var pad: int = 24 if large else 20
	sb.content_margin_left   = pad
	sb.content_margin_right  = pad
	sb.content_margin_top    = pad
	sb.content_margin_bottom = pad
	return sb


static func _make_diablo_button(state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.border_width_left   = 2
	sb.border_width_right  = 2
	sb.border_width_top    = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left     = 2
	sb.corner_radius_top_right    = 2
	sb.corner_radius_bottom_left  = 2
	sb.corner_radius_bottom_right = 2
	sb.shadow_size = 0
	sb.content_margin_left   = 16
	sb.content_margin_right  = 16
	sb.content_margin_top    = 10
	sb.content_margin_bottom = 10
	match state:
		"normal":
			sb.bg_color    = _DIB_STONE
			sb.border_color = _DIB_BONE_D
			sb.shadow_color = _DIB_STONE_MID
			sb.shadow_offset = Vector2(4, 4)
		"hover":
			sb.bg_color    = _DIB_STONE_H
			sb.border_color = _DIB_GOLD
			sb.shadow_color = _DIB_STONE_MID
			sb.shadow_offset = Vector2(3, 3)
		"pressed":
			sb.bg_color    = _DIB_STONE_MID
			sb.border_color = _DIB_BLOOD
			sb.shadow_offset = Vector2(0, 0)
			sb.expand_margin_left = -2
			sb.expand_margin_top  = -2
		"disabled":
			sb.bg_color    = _DIB_STONE_D
			sb.border_color = _DIB_STONE
			sb.shadow_offset = Vector2(0, 0)
	return sb


static func _make_diablo_grabber(highlight: bool) -> Texture2D:
	# 18×26 — stone-carved grabber: тёмный прямоугольник с gold accent line.
	var w := 18
	var h := 26
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(_DIB_STONE)
	# Border = BONE_D
	for x in range(w):
		img.set_pixel(x, 0,   _DIB_BONE_D)
		img.set_pixel(x, h-1, _DIB_STONE_MID)
	for y in range(h):
		img.set_pixel(0,   y, _DIB_BONE_D)
		img.set_pixel(w-1, y, _DIB_STONE_MID)
	# Gold accent center line (horizontal) = ornament
	var accent_color: Color = _DIB_GOLD_H if highlight else _DIB_GOLD
	var mid_y: int = h / 2
	for x in range(3, w - 3):
		img.set_pixel(x, mid_y, accent_color)
	# Blood dot when highlighted
	if highlight:
		img.set_pixel(w/2, mid_y - 2, _DIB_BLOOD_H)
		img.set_pixel(w/2, mid_y + 2, _DIB_BLOOD_H)
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------------------
# Shared font helpers
# ---------------------------------------------------------------------------

static func _load_pixel_font() -> Font:
	# Press Start 2P = идеальный pixel font для 8-bit эпохи.
	var f: Font = _try_load_font("res://theme/fonts/PressStart2P-Regular.ttf")
	if f != null: return f
	# Fallback: monospace SystemFont (максимально pixel-like из системных)
	return _system_font(["Courier New", "Menlo", "Consolas", "monospace"])


static func _load_serif_font() -> Font:
	# Для 16-bit Bullfrog и Diablo: Cinzel или IM Fell.
	var cinzel: Font = _try_load_font("res://theme/fonts/Cinzel-Regular.ttf")
	if cinzel != null: return cinzel
	var im: Font = _try_load_font("res://theme/fonts/IMFellDWPica-Regular.ttf")
	if im != null: return im
	return _system_font(["Georgia", "Times New Roman", "serif"])


static func _load_display_serif_font() -> Font:
	var cinzel_bold: Font = _try_load_font("res://theme/fonts/Cinzel-Bold.ttf")
	if cinzel_bold != null: return cinzel_bold
	var cinzel: Font = _try_load_font("res://theme/fonts/Cinzel-Regular.ttf")
	if cinzel != null: return cinzel
	return _system_font(["Georgia", "Times New Roman", "serif"])


static func _load_gothic_font() -> Font:
	# Для Diablo: готический/средневековый шрифт.
	var frak: Font = _try_load_font("res://theme/fonts/UnifrakturMaguntia.ttf")
	if frak != null: return frak
	# Fallback to Cinzel (latin serif, достаточно medieval feel)
	return _load_display_serif_font()


static func _load_win98_font() -> Font:
	# Tahoma / Verdana / MS Sans Serif для Win98.
	return _system_font(["Tahoma", "Verdana", "MS Sans Serif", "Arial", "sans-serif"])


static func _load_mono_font() -> Font:
	var m: Font = _try_load_font("res://theme/fonts/JetBrainsMono-Regular.ttf")
	if m != null: return m
	return _system_font(["JetBrains Mono", "Menlo", "Consolas", "monospace"])


static func _try_load_font(path: String) -> Font:
	if ResourceLoader.exists(path):
		return load(path) as Font
	return null


static func _system_font(family_names: Array) -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(family_names)
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


# Shared type variation helper (mirrors UIThemeBuilder pattern).
static func _set_label_var(theme: Theme, name: String, font: Font, size: int, color: Color) -> void:
	theme.set_type_variation(name, "Label")
	theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)
