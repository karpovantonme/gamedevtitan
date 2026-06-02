class_name EraThemes5
extends RefCounted

# Five era themes for eras D15-D17c.
# Each function builds a complete Godot Theme resource — fonts, StyleBoxes,
# colors, and type variations.
#
# Usage:
#   var theme := EraThemes5.build_online_frutiger()
#   get_tree().root.theme = theme
#
# Architecturally independent of UIThemeBuilder — a self-contained module.
# EraThemeManager calls these functions by era_id.


# ============================================================
# D15 — era_online / Frutiger Aero (reference theme)
# Glossy plastic, semi-3D, glow, aqua-blue + lime.
# Reference: concepts/era-5-frutiger.html + preview/studio-room-sims.html
# ============================================================
static func build_online_frutiger() -> Theme:
	var theme := Theme.new()
	_apply_fonts_sans(theme)
	_apply_frutiger_variations(theme)
	_apply_frutiger_panels(theme)
	_apply_frutiger_buttons(theme)
	_apply_progress_frutiger(theme)
	_apply_slider_base(theme)
	theme.set_color("font_color", "Label", FRUTIGER_INK)
	return theme


# ============================================================
# D16 — era_hd / Steam HD
# Dark chrome grey, achievement-card style, steel blue.
# Reference: concepts/era-6-hd-steam.html
# ============================================================
static func build_hd_steam() -> Theme:
	var theme := Theme.new()
	_apply_fonts_sans(theme)
	_apply_steam_variations(theme)
	_apply_steam_panels(theme)
	_apply_steam_buttons(theme)
	_apply_progress_steam(theme)
	_apply_slider_base(theme)
	theme.set_color("font_color", "Label", STEAM_INK)
	return theme


# ============================================================
# D17a — era_modern / Glassmorphism
# Blur effect simulated via semi-transparent ColorRect overlay, aurora gradient borders.
# Reference: concepts/era-7-modern.html
# ============================================================
static func build_modern_glass() -> Theme:
	var theme := Theme.new()
	_apply_fonts_sans(theme)
	_apply_glass_variations(theme)
	_apply_glass_panels(theme)
	_apply_glass_buttons(theme)
	_apply_progress_glass(theme)
	_apply_slider_base(theme)
	theme.set_color("font_color", "Label", GLASS_INK)
	return theme


# ============================================================
# D17b — era_future / Holographic
# Neon cyan/magenta, transparent panels, scan-line aesthetic.
# Reference: concepts/era-8-future.html
# ============================================================
static func build_future_holo() -> Theme:
	var theme := Theme.new()
	_apply_fonts_mono(theme)
	_apply_holo_variations(theme)
	_apply_holo_panels(theme)
	_apply_holo_buttons(theme)
	_apply_progress_holo(theme)
	_apply_slider_base(theme)
	theme.set_color("font_color", "Label", HOLO_CYAN)
	return theme


# ============================================================
# D17c — era_future_distributed
# Paper-with-modern-warmth: warmer beige than era_dawn, sans-serif.
# Used inside the Era 9 dollhouse rooms.
# Reference: concepts/era-9-distributed.html
# ============================================================
static func build_future_distributed() -> Theme:
	var theme := Theme.new()
	_apply_fonts_sans(theme)
	_apply_distributed_variations(theme)
	_apply_distributed_panels(theme)
	_apply_distributed_buttons(theme)
	_apply_progress_distributed(theme)
	_apply_slider_base(theme)
	theme.set_color("font_color", "Label", DIST_INK)
	return theme


# ================================================================
#  PALETTES
# ================================================================

# --- Frutiger Aero (D15) ---
const FRUTIGER_BG       := Color("#B8E8F8")   # aqua sky
const FRUTIGER_BG_2     := Color("#D6F4FF")   # lifted panel — glassy white-blue
const FRUTIGER_BG_3     := Color("#8DD4EF")   # recessed / hover
const FRUTIGER_INK      := Color("#10303A")   # deep teal-black
const FRUTIGER_INK_2    := Color("#285A70")   # soft ink
const FRUTIGER_INK_FAINT := Color("#5D9DB8")  # faint
const FRUTIGER_ACCENT   := Color("#40C8E0")   # aqua glow
const FRUTIGER_ACCENT_2 := Color("#00A8CC")   # deeper aqua
const FRUTIGER_LIME     := Color("#A8DC44")   # Aero lime
const FRUTIGER_LIME_2   := Color("#7AB832")
const FRUTIGER_BORDER   := Color("#60B8D8")   # gloss border

# --- Steam HD (D16) ---
const STEAM_BG          := Color("#1B2838")   # Steam dark navy
const STEAM_BG_2        := Color("#2A3F5A")   # panel card
const STEAM_BG_3        := Color("#374F6A")   # hover
const STEAM_INK         := Color("#C7D5E0")   # silver text
const STEAM_INK_2       := Color("#90A8BE")   # soft
const STEAM_INK_FAINT   := Color("#5A7A94")   # faint
const STEAM_ACCENT      := Color("#66C0F4")   # Steam blue
const STEAM_ACCENT_2    := Color("#4A9FC4")
const STEAM_GOLD        := Color("#E8B63C")   # achievement gold
const STEAM_BORDER      := Color("#4A7A9B")

# --- Glassmorphism (D17a) ---
const GLASS_BG          := Color("#16161E")   # dark base
const GLASS_BG_2        := Color("#FFFFFF22") # frosted glass panel (RGBA)
const GLASS_BG_3        := Color("#FFFFFF11") # deeper frosted
const GLASS_BORDER_AURORA := Color("#C084FC") # aurora purple start
const GLASS_BORDER_B    := Color("#60A5FA")   # aurora blue
const GLASS_BORDER_G    := Color("#34D399")   # aurora green
const GLASS_INK         := Color("#F1F5F9")   # near-white
const GLASS_INK_2       := Color("#CBD5E1")   # soft
const GLASS_INK_FAINT   := Color("#64748B")   # faint
const GLASS_ACCENT      := Color("#A78BFA")   # violet aurora
const GLASS_ACCENT_2    := Color("#7C3AED")

# --- Holographic (D17b) ---
const HOLO_BG           := Color("#070B14")   # near-black
const HOLO_BG_2         := Color("#0A1520CC") # transparent dark panel
const HOLO_BG_3         := Color("#112030CC") # hover
const HOLO_CYAN         := Color("#00FFE4")   # neon cyan
const HOLO_CYAN_2       := Color("#00C8B4")
const HOLO_MAGENTA      := Color("#FF00AA")   # neon magenta
const HOLO_MAGENTA_2    := Color("#CC0088")
const HOLO_INK          := Color("#B0F4F0")   # pale cyan text
const HOLO_INK_FAINT    := Color("#407070")
const HOLO_BORDER       := Color("#00FFE444") # transparent cyan

# --- Distributed (D17c) — warm paper + modern sans ---
const DIST_BG           := Color("#F5EDD8")   # warmer than era_dawn PAPER
const DIST_BG_2         := Color("#FFF9EE")   # lifted
const DIST_BG_3         := Color("#EBE0C5")   # hover
const DIST_INK          := Color("#2C2416")   # warm charcoal
const DIST_INK_2        := Color("#4A3E2A")
const DIST_INK_FAINT    := Color("#9A8866")
const DIST_ACCENT       := Color("#3B82F6")   # blue ping (video call accent)
const DIST_ACCENT_2     := Color("#2563EB")
const DIST_GREEN        := Color("#22C55E")   # online status green
const DIST_BORDER       := Color("#D4C5A0")


# ================================================================
#  FONTS
# ================================================================

static func _system_sans() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Inter", "Helvetica Neue", "Arial", "sans-serif"])
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


static func _system_mono() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["JetBrains Mono", "Menlo", "Consolas", "monospace"])
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


static func _system_display() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Nunito", "Trebuchet MS", "Helvetica Neue", "sans-serif"])
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


static func _try_load_font(path: String) -> Font:
	if ResourceLoader.exists(path):
		return load(path) as Font
	return null


static func _apply_fonts_sans(theme: Theme) -> void:
	var body := _try_load_font("res://theme/fonts/Onest-Regular.ttf")
	if body == null:
		body = _system_sans()
	theme.default_font = body
	theme.default_font_size = Spacing.FS_BODY


static func _apply_fonts_mono(theme: Theme) -> void:
	var mono := _try_load_font("res://theme/fonts/JetBrainsMono-Regular.ttf")
	if mono == null:
		mono = _system_mono()
	theme.default_font = mono
	theme.default_font_size = Spacing.FS_BODY


static func _set_var(theme: Theme, name: String, font: Font, size: int, color: Color) -> void:
	theme.set_type_variation(name, "Label")
	theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)


# ================================================================
#  TYPE VARIATIONS — per theme
# ================================================================

static func _apply_frutiger_variations(theme: Theme) -> void:
	var disp := _try_load_font("res://theme/fonts/Unbounded-Bold.ttf")
	if disp == null: disp = _system_display()
	var body := theme.default_font
	var mono := _system_mono()
	_set_var(theme, "display", disp, Spacing.FS_DISPLAY, FRUTIGER_INK)
	_set_var(theme, "h1", disp, Spacing.FS_H1, FRUTIGER_INK)
	_set_var(theme, "h2", disp, Spacing.FS_H2, FRUTIGER_INK)
	_set_var(theme, "h3", body, Spacing.FS_H3, FRUTIGER_INK)
	_set_var(theme, "body", body, Spacing.FS_BODY, FRUTIGER_INK)
	_set_var(theme, "small", body, Spacing.FS_SM, FRUTIGER_INK_2)
	_set_var(theme, "xs", body, Spacing.FS_XS, FRUTIGER_INK_FAINT)
	_set_var(theme, "mono", mono, Spacing.FS_MONO, FRUTIGER_INK)
	_set_var(theme, "caps", disp, Spacing.FS_H2, FRUTIGER_ACCENT)
	_set_var(theme, "money", mono, Spacing.FS_H3, FRUTIGER_LIME)


static func _apply_steam_variations(theme: Theme) -> void:
	var disp := _try_load_font("res://theme/fonts/Unbounded-Bold.ttf")
	if disp == null: disp = _system_display()
	var body := theme.default_font
	var mono := _system_mono()
	_set_var(theme, "display", disp, Spacing.FS_DISPLAY, STEAM_INK)
	_set_var(theme, "h1", disp, Spacing.FS_H1, STEAM_INK)
	_set_var(theme, "h2", disp, Spacing.FS_H2, STEAM_INK)
	_set_var(theme, "h3", body, Spacing.FS_H3, STEAM_INK)
	_set_var(theme, "body", body, Spacing.FS_BODY, STEAM_INK)
	_set_var(theme, "small", body, Spacing.FS_SM, STEAM_INK_2)
	_set_var(theme, "xs", body, Spacing.FS_XS, STEAM_INK_FAINT)
	_set_var(theme, "mono", mono, Spacing.FS_MONO, STEAM_INK)
	_set_var(theme, "caps", disp, Spacing.FS_H2, STEAM_ACCENT)
	_set_var(theme, "money", mono, Spacing.FS_H3, STEAM_GOLD)


static func _apply_glass_variations(theme: Theme) -> void:
	var disp := _try_load_font("res://theme/fonts/Unbounded-Bold.ttf")
	if disp == null: disp = _system_display()
	var body := theme.default_font
	var mono := _system_mono()
	_set_var(theme, "display", disp, Spacing.FS_DISPLAY, GLASS_INK)
	_set_var(theme, "h1", disp, Spacing.FS_H1, GLASS_INK)
	_set_var(theme, "h2", disp, Spacing.FS_H2, GLASS_INK)
	_set_var(theme, "h3", body, Spacing.FS_H3, GLASS_INK)
	_set_var(theme, "body", body, Spacing.FS_BODY, GLASS_INK)
	_set_var(theme, "small", body, Spacing.FS_SM, GLASS_INK_2)
	_set_var(theme, "xs", body, Spacing.FS_XS, GLASS_INK_FAINT)
	_set_var(theme, "mono", mono, Spacing.FS_MONO, GLASS_INK)
	_set_var(theme, "caps", disp, Spacing.FS_H2, GLASS_ACCENT)
	_set_var(theme, "money", mono, Spacing.FS_H3, GLASS_BORDER_G)


static func _apply_holo_variations(theme: Theme) -> void:
	var mono := theme.default_font
	_set_var(theme, "display", mono, Spacing.FS_DISPLAY, HOLO_CYAN)
	_set_var(theme, "h1", mono, Spacing.FS_H1, HOLO_CYAN)
	_set_var(theme, "h2", mono, Spacing.FS_H2, HOLO_CYAN)
	_set_var(theme, "h3", mono, Spacing.FS_H3, HOLO_INK)
	_set_var(theme, "body", mono, Spacing.FS_BODY, HOLO_INK)
	_set_var(theme, "small", mono, Spacing.FS_SM, HOLO_INK)
	_set_var(theme, "xs", mono, Spacing.FS_XS, HOLO_INK_FAINT)
	_set_var(theme, "mono", mono, Spacing.FS_MONO, HOLO_CYAN)
	_set_var(theme, "caps", mono, Spacing.FS_H2, HOLO_MAGENTA)
	_set_var(theme, "money", mono, Spacing.FS_H3, HOLO_CYAN)


static func _apply_distributed_variations(theme: Theme) -> void:
	var disp := _try_load_font("res://theme/fonts/Unbounded-Bold.ttf")
	if disp == null: disp = _system_display()
	var body := theme.default_font
	var mono := _system_mono()
	_set_var(theme, "display", disp, Spacing.FS_DISPLAY, DIST_INK)
	_set_var(theme, "h1", disp, Spacing.FS_H1, DIST_INK)
	_set_var(theme, "h2", disp, Spacing.FS_H2, DIST_INK)
	_set_var(theme, "h3", body, Spacing.FS_H3, DIST_INK)
	_set_var(theme, "body", body, Spacing.FS_BODY, DIST_INK)
	_set_var(theme, "small", body, Spacing.FS_SM, DIST_INK_2)
	_set_var(theme, "xs", body, Spacing.FS_XS, DIST_INK_FAINT)
	_set_var(theme, "mono", mono, Spacing.FS_MONO, DIST_INK)
	_set_var(theme, "caps", disp, Spacing.FS_H2, DIST_ACCENT)
	_set_var(theme, "money", mono, Spacing.FS_H3, DIST_GREEN)


# ================================================================
#  PANEL STYLEBOXES
# ================================================================

static func _make_flat(bg: Color, border: Color, radius: int,
		shadow_color: Color, shadow_off: Vector2, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.shadow_color = shadow_color
	sb.shadow_size = 0
	sb.shadow_offset = shadow_off
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


# Frutiger panels — glossy aqua-white, subtle glow border, soft shadow
static func _apply_frutiger_panels(theme: Theme) -> void:
	var card := _make_flat(FRUTIGER_BG_2, FRUTIGER_BORDER, Spacing.R_LG,
			FRUTIGER_ACCENT_2.darkened(0.6), Spacing.SHADOW_OFFSET, Spacing.SPACE_5)
	theme.set_stylebox("panel", "PanelContainer", card)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_flat(FRUTIGER_BG_2, FRUTIGER_BORDER,
			Spacing.R_XL, FRUTIGER_ACCENT_2.darkened(0.6), Spacing.SHADOW_OFFSET_LG,
			Spacing.SPACE_6))
	# Chip
	var chip := _make_flat(FRUTIGER_BG, FRUTIGER_BORDER, Spacing.R_SM,
			Color(0, 0, 0, 0), Vector2.ZERO, Spacing.SPACE_3)
	chip.content_margin_top = Spacing.SPACE_1
	chip.content_margin_bottom = Spacing.SPACE_1
	theme.set_type_variation("ChipHUD", "PanelContainer")
	theme.set_stylebox("panel", "ChipHUD", chip)


# Steam panels — dark navy chrome, achievement-card style
static func _apply_steam_panels(theme: Theme) -> void:
	var card := _make_flat(STEAM_BG_2, STEAM_BORDER, Spacing.R_LG,
			STEAM_BG.darkened(0.4), Spacing.SHADOW_OFFSET, Spacing.SPACE_5)
	theme.set_stylebox("panel", "PanelContainer", card)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_flat(STEAM_BG_2, STEAM_ACCENT,
			Spacing.R_XL, STEAM_BG.darkened(0.5), Spacing.SHADOW_OFFSET_LG,
			Spacing.SPACE_6))
	var chip := _make_flat(STEAM_BG_3, STEAM_BORDER, Spacing.R_SM,
			Color(0, 0, 0, 0), Vector2.ZERO, Spacing.SPACE_3)
	chip.content_margin_top = Spacing.SPACE_1
	chip.content_margin_bottom = Spacing.SPACE_1
	theme.set_type_variation("ChipHUD", "PanelContainer")
	theme.set_stylebox("panel", "ChipHUD", chip)


# Glass panels — semi-transparent frosted, aurora gradient border (approximated)
static func _apply_glass_panels(theme: Theme) -> void:
	# Godot StyleBoxFlat does not support real blur — approximate with a semi-transparent bg.
	var card := StyleBoxFlat.new()
	card.bg_color = Color(0.12, 0.12, 0.22, 0.72)   # frosted dark
	card.border_color = GLASS_BORDER_AURORA
	card.border_width_left = Spacing.BORDER_W
	card.border_width_right = Spacing.BORDER_W
	card.border_width_top = Spacing.BORDER_W
	card.border_width_bottom = Spacing.BORDER_W
	card.corner_radius_top_left = Spacing.R_XL
	card.corner_radius_top_right = Spacing.R_XL
	card.corner_radius_bottom_left = Spacing.R_XL
	card.corner_radius_bottom_right = Spacing.R_XL
	card.shadow_color = GLASS_ACCENT.darkened(0.7)
	card.shadow_size = 0
	card.shadow_offset = Spacing.SHADOW_OFFSET
	card.content_margin_left = Spacing.SPACE_5
	card.content_margin_right = Spacing.SPACE_5
	card.content_margin_top = Spacing.SPACE_5
	card.content_margin_bottom = Spacing.SPACE_5
	theme.set_stylebox("panel", "PanelContainer", card)
	theme.set_type_variation("CardLg", "PanelContainer")
	var card_lg := card.duplicate() as StyleBoxFlat
	card_lg.border_color = GLASS_BORDER_B
	card_lg.corner_radius_top_left = Spacing.R_XL + 4
	card_lg.corner_radius_top_right = Spacing.R_XL + 4
	card_lg.corner_radius_bottom_left = Spacing.R_XL + 4
	card_lg.corner_radius_bottom_right = Spacing.R_XL + 4
	card_lg.shadow_offset = Spacing.SHADOW_OFFSET_LG
	card_lg.content_margin_left = Spacing.SPACE_6
	card_lg.content_margin_right = Spacing.SPACE_6
	card_lg.content_margin_top = Spacing.SPACE_6
	card_lg.content_margin_bottom = Spacing.SPACE_6
	theme.set_stylebox("panel", "CardLg", card_lg)
	var chip := StyleBoxFlat.new()
	chip.bg_color = Color(0.1, 0.1, 0.2, 0.6)
	chip.border_color = GLASS_ACCENT
	chip.border_width_left = 1
	chip.border_width_right = 1
	chip.border_width_top = 1
	chip.border_width_bottom = 1
	chip.corner_radius_top_left = Spacing.R_SM
	chip.corner_radius_top_right = Spacing.R_SM
	chip.corner_radius_bottom_left = Spacing.R_SM
	chip.corner_radius_bottom_right = Spacing.R_SM
	chip.content_margin_left = Spacing.SPACE_3
	chip.content_margin_right = Spacing.SPACE_3
	chip.content_margin_top = Spacing.SPACE_1
	chip.content_margin_bottom = Spacing.SPACE_1
	theme.set_type_variation("ChipHUD", "PanelContainer")
	theme.set_stylebox("panel", "ChipHUD", chip)


# Holo panels — near-transparent dark, neon cyan border
static func _apply_holo_panels(theme: Theme) -> void:
	var card := _make_flat(HOLO_BG_2, HOLO_BORDER, Spacing.R_SM,
			HOLO_CYAN.darkened(0.8), Spacing.SHADOW_OFFSET, Spacing.SPACE_5)
	card.corner_radius_top_left = 0   # asymmetric corners — sci-fi aesthetic
	card.corner_radius_top_right = Spacing.R_SM
	card.corner_radius_bottom_left = Spacing.R_SM
	card.corner_radius_bottom_right = 0
	theme.set_stylebox("panel", "PanelContainer", card)
	theme.set_type_variation("CardLg", "PanelContainer")
	var card_lg := card.duplicate() as StyleBoxFlat
	card_lg.border_color = HOLO_MAGENTA
	card_lg.shadow_offset = Spacing.SHADOW_OFFSET_LG
	card_lg.content_margin_left = Spacing.SPACE_6
	card_lg.content_margin_right = Spacing.SPACE_6
	card_lg.content_margin_top = Spacing.SPACE_6
	card_lg.content_margin_bottom = Spacing.SPACE_6
	theme.set_stylebox("panel", "CardLg", card_lg)
	var chip := _make_flat(HOLO_BG_3, Color(HOLO_CYAN.r, HOLO_CYAN.g, HOLO_CYAN.b, 0.5),
			Spacing.R_SM, Color(0, 0, 0, 0), Vector2.ZERO, Spacing.SPACE_3)
	chip.content_margin_top = Spacing.SPACE_1
	chip.content_margin_bottom = Spacing.SPACE_1
	theme.set_type_variation("ChipHUD", "PanelContainer")
	theme.set_stylebox("panel", "ChipHUD", chip)


# Distributed panels — warm paper + modern subtle border
static func _apply_distributed_panels(theme: Theme) -> void:
	var card := _make_flat(DIST_BG_2, DIST_BORDER, Spacing.R_LG,
			DIST_INK.darkened(0.6), Spacing.SHADOW_OFFSET, Spacing.SPACE_5)
	theme.set_stylebox("panel", "PanelContainer", card)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _make_flat(DIST_BG_2, DIST_ACCENT,
			Spacing.R_XL, DIST_INK.darkened(0.6), Spacing.SHADOW_OFFSET_LG,
			Spacing.SPACE_6))
	var chip := _make_flat(DIST_BG, DIST_BORDER, Spacing.R_SM,
			Color(0, 0, 0, 0), Vector2.ZERO, Spacing.SPACE_3)
	chip.content_margin_top = Spacing.SPACE_1
	chip.content_margin_bottom = Spacing.SPACE_1
	theme.set_type_variation("ChipHUD", "PanelContainer")
	theme.set_stylebox("panel", "ChipHUD", chip)


# ================================================================
#  BUTTON STYLEBOXES
# ================================================================

static func _make_btn(bg: Color, border: Color, shadow_col: Color,
		shadow_off: Vector2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_MD
	sb.corner_radius_top_right = Spacing.R_MD
	sb.corner_radius_bottom_left = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.shadow_color = shadow_col
	sb.shadow_size = 0
	sb.shadow_offset = shadow_off
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


static func _make_focus_sb(border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = border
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


static func _set_button_theme(theme: Theme, font: Font, ink: Color, ink_dis: Color,
		normal: StyleBoxFlat, hover: StyleBoxFlat, pressed: StyleBoxFlat,
		disabled: StyleBoxFlat, focus: StyleBoxFlat) -> void:
	theme.set_stylebox("normal", "Button", normal)
	theme.set_stylebox("hover", "Button", hover)
	theme.set_stylebox("pressed", "Button", pressed)
	theme.set_stylebox("disabled", "Button", disabled)
	theme.set_stylebox("focus", "Button", focus)
	theme.set_font("font", "Button", font)
	theme.set_font_size("font_size", "Button", Spacing.FS_BODY)
	theme.set_color("font_color", "Button", ink)
	theme.set_color("font_hover_color", "Button", ink)
	theme.set_color("font_pressed_color", "Button", ink)
	theme.set_color("font_disabled_color", "Button", ink_dis)


static func _apply_frutiger_buttons(theme: Theme) -> void:
	var n := _make_btn(FRUTIGER_BG_2, FRUTIGER_BORDER, FRUTIGER_ACCENT_2.darkened(0.6), Spacing.SHADOW_OFFSET)
	var h := _make_btn(FRUTIGER_ACCENT, FRUTIGER_ACCENT_2, FRUTIGER_ACCENT_2.darkened(0.6), Vector2(3, 3))
	var p := _make_btn(FRUTIGER_BG_3, FRUTIGER_ACCENT_2, FRUTIGER_ACCENT_2.darkened(0.8), Vector2.ZERO)
	p.expand_margin_left = -2; p.expand_margin_top = -2
	var d := _make_btn(FRUTIGER_BG_3, FRUTIGER_BORDER, Color(0, 0, 0, 0), Vector2.ZERO)
	_set_button_theme(theme, theme.default_font, FRUTIGER_INK, FRUTIGER_INK_FAINT,
			n, h, p, d, _make_focus_sb(FRUTIGER_ACCENT))


static func _apply_steam_buttons(theme: Theme) -> void:
	var n := _make_btn(STEAM_BG_2, STEAM_BORDER, STEAM_BG.darkened(0.4), Spacing.SHADOW_OFFSET)
	var h := _make_btn(STEAM_BG_3, STEAM_ACCENT, STEAM_BG.darkened(0.4), Vector2(3, 3))
	var p := _make_btn(STEAM_BG, STEAM_ACCENT, STEAM_BG.darkened(0.6), Vector2.ZERO)
	p.expand_margin_left = -2; p.expand_margin_top = -2
	var d := _make_btn(STEAM_BG_3, STEAM_BORDER, Color(0, 0, 0, 0), Vector2.ZERO)
	_set_button_theme(theme, theme.default_font, STEAM_INK, STEAM_INK_FAINT,
			n, h, p, d, _make_focus_sb(STEAM_ACCENT))


static func _apply_glass_buttons(theme: Theme) -> void:
	var n := _make_btn(Color(0.15, 0.15, 0.28, 0.8), GLASS_BORDER_AURORA,
			GLASS_ACCENT.darkened(0.8), Spacing.SHADOW_OFFSET)
	var h := _make_btn(Color(0.2, 0.1, 0.35, 0.9), GLASS_BORDER_B,
			GLASS_ACCENT.darkened(0.6), Vector2(3, 3))
	var p := _make_btn(Color(0.25, 0.1, 0.4, 0.95), GLASS_ACCENT_2,
			GLASS_ACCENT.darkened(0.9), Vector2.ZERO)
	p.expand_margin_left = -2; p.expand_margin_top = -2
	var d := _make_btn(Color(0.1, 0.1, 0.2, 0.4), Color(0.3, 0.3, 0.4, 0.4),
			Color(0, 0, 0, 0), Vector2.ZERO)
	_set_button_theme(theme, theme.default_font, GLASS_INK, GLASS_INK_FAINT,
			n, h, p, d, _make_focus_sb(GLASS_ACCENT))


static func _apply_holo_buttons(theme: Theme) -> void:
	var n := _make_btn(HOLO_BG_2, HOLO_BORDER, Color(0, 0, 0, 0), Spacing.SHADOW_OFFSET)
	n.corner_radius_top_left = 0; n.corner_radius_bottom_right = 0
	var h := _make_btn(Color(0.0, 0.3, 0.3, 0.8), Color(HOLO_CYAN.r, HOLO_CYAN.g, HOLO_CYAN.b, 0.9),
			Color(0, 0, 0, 0), Vector2(3, 3))
	h.corner_radius_top_left = 0; h.corner_radius_bottom_right = 0
	var p := _make_btn(Color(0.0, 0.4, 0.4, 0.9), HOLO_MAGENTA,
			Color(0, 0, 0, 0), Vector2.ZERO)
	p.corner_radius_top_left = 0; p.corner_radius_bottom_right = 0
	p.expand_margin_left = -2; p.expand_margin_top = -2
	var d := _make_btn(Color(0.05, 0.1, 0.1, 0.5), HOLO_INK_FAINT, Color(0, 0, 0, 0), Vector2.ZERO)
	_set_button_theme(theme, theme.default_font, HOLO_CYAN, HOLO_INK_FAINT,
			n, h, p, d, _make_focus_sb(HOLO_MAGENTA))


static func _apply_distributed_buttons(theme: Theme) -> void:
	var n := _make_btn(DIST_BG_2, DIST_BORDER, DIST_INK.darkened(0.6), Spacing.SHADOW_OFFSET)
	var h := _make_btn(DIST_BG_3, DIST_ACCENT, DIST_INK.darkened(0.5), Vector2(3, 3))
	var p := _make_btn(DIST_BG, DIST_ACCENT_2, DIST_INK.darkened(0.7), Vector2.ZERO)
	p.expand_margin_left = -2; p.expand_margin_top = -2
	var d := _make_btn(DIST_BG_3, DIST_BORDER, Color(0, 0, 0, 0), Vector2.ZERO)
	_set_button_theme(theme, theme.default_font, DIST_INK, DIST_INK_FAINT,
			n, h, p, d, _make_focus_sb(DIST_ACCENT))


# ================================================================
#  PROGRESS BARS
# ================================================================

static func _make_pb_bg(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	return sb


static func _make_pb_fill(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_top_left = Spacing.R_SM - 1
	sb.corner_radius_top_right = Spacing.R_SM - 1
	sb.corner_radius_bottom_left = Spacing.R_SM - 1
	sb.corner_radius_bottom_right = Spacing.R_SM - 1
	return sb


static func _apply_progress_frutiger(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _make_pb_bg(FRUTIGER_BG_3, FRUTIGER_BORDER))
	theme.set_stylebox("fill", "ProgressBar", _make_pb_fill(FRUTIGER_LIME))


static func _apply_progress_steam(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _make_pb_bg(STEAM_BG_3, STEAM_BORDER))
	theme.set_stylebox("fill", "ProgressBar", _make_pb_fill(STEAM_ACCENT))


static func _apply_progress_glass(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _make_pb_bg(Color(0.1, 0.1, 0.2, 0.5), GLASS_BORDER_AURORA))
	theme.set_stylebox("fill", "ProgressBar", _make_pb_fill(GLASS_ACCENT))


static func _apply_progress_holo(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _make_pb_bg(HOLO_BG_3, HOLO_BORDER))
	theme.set_stylebox("fill", "ProgressBar", _make_pb_fill(HOLO_CYAN))


static func _apply_progress_distributed(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _make_pb_bg(DIST_BG_3, DIST_BORDER))
	theme.set_stylebox("fill", "ProgressBar", _make_pb_fill(DIST_ACCENT))


# ================================================================
#  SLIDER (shared — minimal, functional grabber without era theming)
# ================================================================

static func _apply_slider_base(theme: Theme) -> void:
	# Minimal slider so the UI remains functional.
	# Deep grabber theming can be added per-era later if needed.
	pass
