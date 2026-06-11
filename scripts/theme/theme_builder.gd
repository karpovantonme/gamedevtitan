class_name ThemeBuilder
extends RefCounted

# ThemeBuilder — era-aware theme factory (Design System 10).
#
# Each era reconstructs the **chrome** of the high-visibility controls — Button,
# Panel/Card, Chip, LineEdit, OptionButton + PopupMenu, HSlider, ProgressBar,
# HUDBar — by the recipe in handoff/ERA_SKIN_SPEC.md (terminal keys, notched
# pixel, emboss, gloss, lozenge, neon, glass). Shared infrastructure (fonts,
# type variations, toasts) stays identical across eras so the era-swap only
# changes the surfaces the player consciously notices.
#
# Stage-progress fills are LOCKED across eras (design=BLUE, code=VIOLET,
# art=ORANGE, sound=LIME, hype=MAGENTA). The trough varies per era; the fill
# colour is an identity constant — that is the storytelling beat for the
# "tool ages, stages keep their identity" rule.
#
# Theme variations exposed on every era:
#   - "Calm" (Button)   — HUD calm-buttons.
#   - "Primary" (Button) — blue identity, used for "Continue" main-menu.
#   - "Accent" (Button)  — era-specific accent, used for "New game".
#   - "Card" / "CardLg" (PanelContainer) — era surface, lifted variant.
#   - "Chip" (PanelContainer)   — compact era badge.
#   - "ChipHUD" (PanelContainer)— compact non-bordered HUD chip.
#   - "HUDBar" (PanelContainer) — top bar surface per era.
#   - "ProgressDesign/Code/Art/Sound" (ProgressBar) — stage-locked fills.
#   - "ProgressHype"   (ProgressBar) — magenta identity, every era.
#   - "ToastInfo/Success/Warning" (PanelContainer) — era-agnostic toasts.
#
# Usage:
#   ThemeBuilder.build_era_theme("era_dawn") -> Theme
#   ... etc for all 7 eras (era_dawn / era_8bit / era_16bit / era_cd /
#       era_online / era_modern / era_future)
#
# On era change (EraThemeManager autoload) pushes the resulting theme to the
# tree root with a ~420ms crossfade.

const ERA_DAWN := "era_dawn"
const ERA_8BIT := "era_8bit"
const ERA_16BIT := "era_16bit"
const ERA_CD := "era_cd"
const ERA_ONLINE := "era_online"
const ERA_MODERN := "era_modern"
const ERA_FUTURE := "era_future"


static func build_era_theme(era_id: String) -> Theme:
	match era_id:
		ERA_DAWN:   return _build_era_dawn()
		ERA_8BIT:   return _build_era_8bit()
		ERA_16BIT:  return _build_era_16bit()
		ERA_CD:     return _build_era_cd()
		ERA_ONLINE: return _build_era_online()
		ERA_MODERN: return _build_era_modern()
		ERA_FUTURE: return _build_era_future()
		_:          return _build_era_dawn()


# ============================================================================
# Shared assembly — fonts, type variations, controls that don't change per era.
# ============================================================================

# Build a theme with the baseline non-era pieces installed. Per-era builders
# call this first then override Button / Card / Chip / Calm by recipe.
static func _build_baseline() -> Theme:
	var theme := Theme.new()
	var body_font: Font = _load_body_font()
	var display_font: Font = _load_display_font()
	var mono_font: Font = _load_mono_font()

	theme.default_font = body_font
	theme.default_font_size = Spacing.FS_BODY

	_apply_type_variations(theme, body_font, display_font, mono_font)
	_apply_label_colors(theme)
	_apply_progress_styleboxes(theme)
	_apply_slider_styleboxes(theme)
	_apply_optionbutton_styleboxes(theme, body_font)
	_apply_popup_styleboxes(theme, body_font)
	_apply_toast_variations(theme)
	_apply_chip_hud_variation(theme)
	return theme


# --- Fonts ---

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


# --- Type variations (display/h1/h2/h3/body/small/xs/caps/mono/money) ---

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


static func _apply_label_colors(theme: Theme) -> void:
	theme.set_color("font_color", "Label", Colors.INK)


# --- Toast variants (era-agnostic) ---

static func _apply_toast_variations(theme: Theme) -> void:
	theme.set_type_variation("ToastInfo", "PanelContainer")
	theme.set_stylebox("panel", "ToastInfo", _make_toast_stylebox("info"))
	theme.set_type_variation("ToastSuccess", "PanelContainer")
	theme.set_stylebox("panel", "ToastSuccess", _make_toast_stylebox("success"))
	theme.set_type_variation("ToastWarning", "PanelContainer")
	theme.set_stylebox("panel", "ToastWarning", _make_toast_stylebox("warning"))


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


# --- ChipHUD (compact non-bordered) ---

static func _apply_chip_hud_variation(theme: Theme) -> void:
	theme.set_type_variation("ChipHUD", "PanelContainer")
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
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	theme.set_stylebox("panel", "ChipHUD", sb)


# --- ProgressBar (background + lime default fill) ---

static func _apply_progress_styleboxes(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _make_progress_bg())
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


# Per-stage fill helper (UIThemeBuilder.stage_fill compatibility shim).
static func stage_fill(stage: String) -> StyleBoxFlat:
	var c: Color = Colors.for_stage(stage)
	var c2: Color = Colors.for_stage_dark(stage)
	return _make_progress_fill(c, c2)


# --- HSlider ---

static func _apply_slider_styleboxes(theme: Theme) -> void:
	var bg := _make_progress_bg()
	theme.set_stylebox("slider", "HSlider", bg)
	theme.set_stylebox("grabber_area", "HSlider", _make_grabber_area(false))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _make_grabber_area(true))
	theme.set_icon("grabber", "HSlider", _make_grabber_texture(false))
	theme.set_icon("grabber_highlight", "HSlider", _make_grabber_texture(true))


static func _make_grabber_area(highlight: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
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


# --- OptionButton + PopupMenu (use same Button styling as the era; baseline
#     hooks era's Button stylebox via theme.get_stylebox indirection.) ---

static func _apply_optionbutton_styleboxes(theme: Theme, body: Font) -> void:
	# Mirror Button styles — set after era-specific Button overrides land.
	# Done by copying from "Button" via a deferred step at the end of each era
	# builder (see _mirror_button_to_optionbutton).
	theme.set_font("font", "OptionButton", body)
	theme.set_font_size("font_size", "OptionButton", Spacing.FS_BODY)
	theme.set_color("font_color", "OptionButton", Colors.INK)


static func _apply_popup_styleboxes(theme: Theme, body: Font) -> void:
	# Popup uses a generic card stylebox; per-era cards are wired into "panel"
	# at the end of each era builder via _mirror_card_to_popup.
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


# After per-era Button styles land, mirror them onto OptionButton so the
# dropdown picks up the same chrome.
static func _mirror_button_to_optionbutton(theme: Theme) -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		if theme.has_stylebox(state, "Button"):
			theme.set_stylebox(state, "OptionButton", theme.get_stylebox(state, "Button"))


# Mirror the era's Card panel into PopupMenu so dropdowns match the era.
static func _mirror_card_to_popup(theme: Theme, card_sb: StyleBox) -> void:
	theme.set_stylebox("panel", "PopupMenu", card_sb)


# --- Button font wiring (shared across eras, color override per era) ---

static func _wire_button_fonts(theme: Theme, body: Font, fg: Color, fg_disabled: Color) -> void:
	theme.set_font("font", "Button", body)
	theme.set_font_size("font_size", "Button", Spacing.FS_BODY)
	theme.set_color("font_color",          "Button", fg)
	theme.set_color("font_hover_color",    "Button", fg)
	theme.set_color("font_pressed_color",  "Button", fg)
	theme.set_color("font_disabled_color", "Button", fg_disabled)


# --- Calm HUD button variation — shared across eras (P26 migration target) ---
# phase_0_ui sets `theme_type_variation = "Calm"` on HUD buttons and inline
# _apply_calm_hud_button_style becomes dead code.

static func _apply_calm_variation(theme: Theme, body: Font) -> void:
	theme.set_type_variation("Calm", "Button")
	theme.set_stylebox("normal",   "Calm", _make_calm_sb("normal"))
	theme.set_stylebox("hover",    "Calm", _make_calm_sb("hover"))
	theme.set_stylebox("pressed",  "Calm", _make_calm_sb("pressed"))
	theme.set_stylebox("disabled", "Calm", _make_calm_sb("disabled"))
	theme.set_stylebox("focus",    "Calm", _make_button_focus_sb_paper())
	theme.set_font("font",      "Calm", body)
	theme.set_font_size("font_size", "Calm", Spacing.FS_BODY)
	theme.set_color("font_color",          "Calm", Colors.INK)
	theme.set_color("font_hover_color",    "Calm", Colors.INK)
	theme.set_color("font_pressed_color",  "Calm", Colors.INK)
	theme.set_color("font_disabled_color", "Calm", Colors.INK_FAINT)


static func _make_calm_sb(state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.corner_radius_top_left = Spacing.R_MD
	sb.corner_radius_top_right = Spacing.R_MD
	sb.corner_radius_bottom_left = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.shadow_size = 0
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	match state:
		"normal":
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK_FAINT
			sb.border_width_left = 1
			sb.border_width_right = 1
			sb.border_width_top = 1
			sb.border_width_bottom = 1
		"hover":
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.MUSTARD_2
			sb.border_width_left = 1
			sb.border_width_right = 1
			sb.border_width_top = 1
			sb.border_width_bottom = 1
		"pressed":
			sb.bg_color = Colors.PAPER_4
			sb.border_color = Colors.INK_SOFT
			sb.border_width_left = Spacing.BORDER_W
			sb.border_width_right = Spacing.BORDER_W
			sb.border_width_top = Spacing.BORDER_W
			sb.border_width_bottom = Spacing.BORDER_W
		"disabled":
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK_FAINT
			sb.border_width_left = 1
			sb.border_width_right = 1
			sb.border_width_top = 1
			sb.border_width_bottom = 1
	return sb


# Paper focus ring (used by Calm + paper-era buttons).
static func _make_button_focus_sb_paper() -> StyleBoxFlat:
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


# Generic button helpers ----------------------------------------------------

# Apply uniform corner radius.
static func _corners(sb: StyleBoxFlat, r: int) -> void:
	sb.corner_radius_top_left = r
	sb.corner_radius_top_right = r
	sb.corner_radius_bottom_left = r
	sb.corner_radius_bottom_right = r


# Apply uniform border width.
static func _borders(sb: StyleBoxFlat, w: int) -> void:
	sb.border_width_left = w
	sb.border_width_right = w
	sb.border_width_top = w
	sb.border_width_bottom = w


# Apply uniform content margin (px). Accepts any StyleBox subclass.
static func _padding(sb: StyleBox, h: int, v: int) -> void:
	sb.content_margin_left = h
	sb.content_margin_right = h
	sb.content_margin_top = v
	sb.content_margin_bottom = v


# ============================================================================
# Era control helpers — LineEdit / OptionButton / HSlider / ProgressBar / HUDBar
# ============================================================================
# All five control families wear the same era idiom as Button (recessed
# terminal field, notched cartridge, embossed plastic, glossy pill, aqua
# lozenge, dark neon, glass). Idiom names follow ERA_SKIN_SPEC.md.
#
# Public per-era entry points (called from each `_build_era_*`):
#   _apply_era_lineedit(theme, era_id, body)
#   _apply_era_progress_and_slider(theme, era_id)
#   _apply_era_hudbar(theme, era_id)
#
# Stage-locked progress variations (Design/Code/Art/Sound + Hype) are wired
# inside _apply_era_progress_and_slider so each era keeps the four identity
# colours regardless of trough chrome.

# Round circle texture for HSlider grabber (fill + 1-px ink ring + soft drop
# shadow). Used by glossy / aqua / neon / glass eras; dawn and 8-bit override
# with their own shape (beveled / square notched).
static func _make_circle_texture(fill: Color, ring: Color, diameter: int) -> ImageTexture:
	var size: int = diameter + 4
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c: Vector2i = Vector2i(size / 2, size / 2)
	var r: int = diameter / 2
	# Soft 1-px drop shadow.
	_fill_circle(img, c + Vector2i(0, 1), r, Color(0, 0, 0, 0.40))
	# Body.
	_fill_circle(img, c, r, fill)
	# Ring.
	_stroke_circle(img, c, r, ring)
	return ImageTexture.create_from_image(img)


# Square pixel grabber (for 8-bit). Notched corners + ink fill.
static func _make_square_pixel_grabber(fill: Color, border: Color, size_px: int) -> ImageTexture:
	var img := Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.fill(fill)
	# 1-px notch corners (just paint corners transparent).
	img.set_pixel(0, 0, Color(0, 0, 0, 0))
	img.set_pixel(size_px - 1, 0, Color(0, 0, 0, 0))
	img.set_pixel(0, size_px - 1, Color(0, 0, 0, 0))
	img.set_pixel(size_px - 1, size_px - 1, Color(0, 0, 0, 0))
	# 1-px ink border.
	for i in size_px:
		if i == 0 or i == size_px - 1:
			continue
		img.set_pixel(i, 0, border)
		img.set_pixel(i, size_px - 1, border)
		img.set_pixel(0, i, border)
		img.set_pixel(size_px - 1, i, border)
	return ImageTexture.create_from_image(img)


# --- LineEdit per era -------------------------------------------------------

static func _apply_era_lineedit(theme: Theme, era_id: String, body: Font) -> void:
	var normal: StyleBox = _make_lineedit_sb(era_id, "normal")
	var focus: StyleBox  = _make_lineedit_sb(era_id, "focus")
	var read_only: StyleBox = _make_lineedit_sb(era_id, "read_only")
	theme.set_stylebox("normal",    "LineEdit", normal)
	theme.set_stylebox("focus",     "LineEdit", focus)
	theme.set_stylebox("read_only", "LineEdit", read_only)
	# Fonts + colours per era.
	var fg: Color = Colors.ERA_STREAMING_TEXT if era_id == ERA_MODERN else Colors.INK
	var placeholder: Color = Color(0.95, 0.78, 0.86, 0.55) if era_id == ERA_MODERN else Colors.INK_FAINT
	theme.set_font("font", "LineEdit", body)
	theme.set_font_size("font_size", "LineEdit", Spacing.FS_BODY)
	theme.set_color("font_color",                "LineEdit", fg)
	theme.set_color("font_placeholder_color",    "LineEdit", placeholder)
	theme.set_color("font_selected_color",       "LineEdit", Colors.PAPER_2)
	theme.set_color("selection_color",           "LineEdit", _era_caret_color(era_id))
	theme.set_color("caret_color",               "LineEdit", _era_caret_color(era_id))


# Pick the caret / accent colour the field signals focus with.
static func _era_caret_color(era_id: String) -> Color:
	match era_id:
		ERA_DAWN:   return Colors.ERA_DAWN_AMBER
		ERA_8BIT:   return Colors.ERA_8BIT_RED
		ERA_16BIT:  return Colors.ERA_16BIT_ACCENT_1
		ERA_CD:     return Colors.ERA_CD_CYAN
		ERA_ONLINE: return Colors.ERA_ONLINE_GREEN_LO
		ERA_MODERN: return Colors.MAGENTA
		ERA_FUTURE: return Colors.ERA_FUTURE_TEAL
		_:          return Colors.MUSTARD


# Recipe-driven LineEdit stylebox. Each era picks a recessed/notched/glass
# variant; focus draws a thicker era-accent border without changing geometry.
static func _make_lineedit_sb(era_id: String, state: String) -> StyleBox:
	var sb := StyleBoxFlat.new()
	var accent: Color = _era_caret_color(era_id)
	match era_id:
		ERA_DAWN:
			# Recessed paper-3 terminal field with brown frame.
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.ERA_DAWN_BROWN
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, 3)
		ERA_8BIT:
			# Notched corners are heavier than StyleBoxFlat — pixel ink frame
			# stands in until a 9-patch swap (TODO P36).
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W_MD)
			_corners(sb, 0)
		ERA_16BIT:
			# Soft emboss (lighter bottom edge to fake inverse bevel).
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK_SOFT
			sb.border_width_top = Spacing.BORDER_W_SM
			sb.border_width_bottom = 1
			sb.border_width_left = Spacing.BORDER_W_SM
			sb.border_width_right = Spacing.BORDER_W_SM
			_corners(sb, 3)
		ERA_CD:
			# Glossy pill, ink frame, recessed top highlight.
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, Spacing.R_PILL)
		ERA_ONLINE:
			# Aqua pill input: paler than the Aqua green button base.
			sb.bg_color = Color("#F2FBE7")
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, Spacing.R_PILL)
		ERA_MODERN:
			# Streaming: dark fill, magenta hairline border.
			sb.bg_color = Colors.ERA_STREAMING_DARK
			sb.border_color = Colors.ERA_STREAMING_BORDER
			_borders(sb, Spacing.BORDER_W_SM)
			_corners(sb, 11)
		ERA_FUTURE:
			# Glass: translucent warm-white over violet tint.
			sb.bg_color = Color(1.0, 0.96, 0.88, 0.32)
			sb.border_color = Colors.ERA_FUTURE_BORDER
			_borders(sb, Spacing.BORDER_W_HAIRLINE)
			_corners(sb, 12)
		_:
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK_FAINT
			_borders(sb, 1)
			_corners(sb, Spacing.R_MD)
	# Padding mirrors button vertical rhythm so a row of LineEdit + Button
	# aligns without nudging.
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_2)
	# State overlay.
	match state:
		"focus":
			# Replace the border colour with the era accent, keep geometry.
			sb.border_color = accent
			# Bump streaming/future glow a touch on focus.
			if era_id == ERA_MODERN:
				sb.shadow_color = Colors.ERA_STREAMING_GLOW
				sb.shadow_size = 8
			elif era_id == ERA_FUTURE:
				sb.shadow_color = Colors.ERA_FUTURE_GLOW
				sb.shadow_size = 8
		"read_only":
			sb.bg_color = Colors.PAPER_4 if era_id != ERA_MODERN else Color("#1B121E")
			sb.border_color = Colors.INK_FAINT if era_id != ERA_MODERN else Color("#7C5F6F")
		_:
			pass
	return sb


# --- OptionButton & PopupMenu finish -----------------------------------------
# Mirroring of Button → OptionButton already happens via
# _mirror_button_to_optionbutton. Here we also paint PopupMenu hover so the
# dropdown row reads the era accent on hover.
static func _apply_era_popup_hover(theme: Theme, era_id: String) -> void:
	var sb := StyleBoxFlat.new()
	match era_id:
		ERA_DAWN:
			sb.bg_color = Colors.ERA_DAWN_AMBER
			theme.set_color("font_hover_color", "PopupMenu", Color("#1F1108"))
		ERA_8BIT:
			sb.bg_color = Colors.ERA_8BIT_RED
			theme.set_color("font_hover_color", "PopupMenu", Colors.PAPER_2)
		ERA_16BIT:
			sb.bg_color = Colors.ERA_16BIT_ACCENT_1
			theme.set_color("font_hover_color", "PopupMenu", Colors.PAPER_2)
		ERA_CD:
			sb.bg_color = Colors.ERA_CD_CYAN
			theme.set_color("font_hover_color", "PopupMenu", Colors.ERA_CD_TEAL)
		ERA_ONLINE:
			sb.bg_color = Colors.ERA_ONLINE_GREEN_HI
			theme.set_color("font_hover_color", "PopupMenu", Color("#06301A"))
		ERA_MODERN:
			sb.bg_color = Color("#3A1F35")
			theme.set_color("font_hover_color", "PopupMenu", Colors.ERA_STREAMING_TEXT)
		ERA_FUTURE:
			sb.bg_color = Color(0.48, 0.31, 0.90, 0.45)
			theme.set_color("font_hover_color", "PopupMenu", Color("#FFFFFF"))
		_:
			sb.bg_color = Colors.MAGENTA
			theme.set_color("font_hover_color", "PopupMenu", Colors.PAPER_2)
	_corners(sb, Spacing.R_SM)
	theme.set_stylebox("hover", "PopupMenu", sb)
	# Default font_color follows era surface — streaming/future need light text
	# so labels stay legible on dark/glass panels.
	if era_id == ERA_MODERN:
		theme.set_color("font_color", "PopupMenu", Colors.ERA_STREAMING_TEXT)
	elif era_id == ERA_FUTURE:
		theme.set_color("font_color", "PopupMenu", Colors.INK)
	else:
		theme.set_color("font_color", "PopupMenu", Colors.INK)


# --- HSlider per era ---------------------------------------------------------

static func _apply_era_slider(theme: Theme, era_id: String) -> void:
	var track: StyleBox = _make_progress_trough_sb(era_id)
	# Slider trough — same recipe as ProgressBar background.
	theme.set_stylebox("slider", "HSlider", track)
	theme.set_stylebox("grabber_area",           "HSlider", _make_grabber_fill_sb(era_id, false))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _make_grabber_fill_sb(era_id, true))
	theme.set_icon("grabber",           "HSlider", _make_era_grabber_tex(era_id, false))
	theme.set_icon("grabber_highlight", "HSlider", _make_era_grabber_tex(era_id, true))
	# VSlider mirrors HSlider so vertical sliders match (rare but used in HUD).
	theme.set_stylebox("slider", "VSlider", track)
	theme.set_stylebox("grabber_area",           "VSlider", _make_grabber_fill_sb(era_id, false))
	theme.set_stylebox("grabber_area_highlight", "VSlider", _make_grabber_fill_sb(era_id, true))
	theme.set_icon("grabber",           "VSlider", _make_era_grabber_tex(era_id, false))
	theme.set_icon("grabber_highlight", "VSlider", _make_era_grabber_tex(era_id, true))


# Fill behind grabber (left-of-knob trail). Era accent tint at 70% alpha so the
# track shape stays visible.
static func _make_grabber_fill_sb(era_id: String, highlight: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var base: Color = _era_caret_color(era_id)
	if highlight:
		sb.bg_color = base
	else:
		sb.bg_color = Color(base.r, base.g, base.b, 0.75)
	match era_id:
		ERA_DAWN, ERA_8BIT, ERA_16BIT:
			_corners(sb, 2)
		ERA_CD, ERA_ONLINE:
			_corners(sb, Spacing.R_PILL)
		_:
			_corners(sb, Spacing.R_SM)
	return sb


# Era-shaped grabber knob.
static func _make_era_grabber_tex(era_id: String, highlight: bool) -> Texture2D:
	match era_id:
		ERA_DAWN:
			# Beveled amber knob — round but warm (terminal switch).
			var fill: Color = Colors.ERA_DAWN_AMBER if not highlight else Color("#F2B45E")
			return _make_circle_texture(fill, Colors.ERA_DAWN_BROWN, 18)
		ERA_8BIT:
			# Square ink knob with paper centre.
			var paper: Color = Colors.PAPER_2 if not highlight else Color("#FFFFFF")
			return _make_square_pixel_grabber(paper, Colors.INK, 14)
		ERA_16BIT:
			# Emboss-feel knob: paper-2 with brown ring.
			var fill16: Color = Color("#FFF8EC") if not highlight else Color("#FFFFFF")
			return _make_circle_texture(fill16, Colors.ERA_16BIT_BROWN, 18)
		ERA_CD:
			# Glossy cyan pill knob.
			var fillcd: Color = Colors.ERA_CD_CYAN if not highlight else Colors.ERA_CD_CYAN_HI
			return _make_circle_texture(fillcd, Colors.INK, 20)
		ERA_ONLINE:
			# Aqua green glass knob.
			var fillon: Color = Colors.ERA_ONLINE_GREEN_HI if not highlight else Color("#A6F2BD")
			return _make_circle_texture(fillon, Colors.INK, 20)
		ERA_MODERN:
			# Dark knob with magenta ring + neon glow (glow comes from stylebox).
			var fillst: Color = Color("#3A1F35") if not highlight else Color("#4F2A48")
			return _make_circle_texture(fillst, Colors.MAGENTA, 20)
		ERA_FUTURE:
			# Glass violet knob with teal ring.
			var fillf: Color = Color(0.48, 0.31, 0.90, 0.85) if not highlight else Color(0.62, 0.45, 1.0, 0.95)
			return _make_circle_texture(fillf, Colors.ERA_FUTURE_TEAL, 20)
		_:
			return _make_circle_texture(Colors.INK, Colors.INK, 18)


# --- ProgressBar per era (trough) + stage-locked fill variations -------------

static func _apply_era_progress(theme: Theme, era_id: String) -> void:
	var trough: StyleBox = _make_progress_trough_sb(era_id)
	# Base ProgressBar — same trough; default fill stays mustard so legacy
	# uses (no variation set) keep working.
	theme.set_stylebox("background", "ProgressBar", trough)
	theme.set_stylebox("fill", "ProgressBar", _make_progress_fill_sb(Colors.MUSTARD, era_id))
	# Stage-locked variations — fill colour is identity, trough follows era.
	_apply_stage_progress_variation(theme, "ProgressDesign", Colors.BLUE,    trough, era_id)
	_apply_stage_progress_variation(theme, "ProgressCode",   Colors.VIOLET,  trough, era_id)
	_apply_stage_progress_variation(theme, "ProgressArt",    Colors.ORANGE,  trough, era_id)
	_apply_stage_progress_variation(theme, "ProgressSound",  Colors.LIME,    trough, era_id)
	# Hype identity — magenta in every era (HUD identity rule).
	_apply_stage_progress_variation(theme, "ProgressHype",   Colors.MAGENTA, trough, era_id)


static func _apply_stage_progress_variation(
		theme: Theme, name: String, fill_color: Color, trough: StyleBox, era_id: String) -> void:
	theme.set_type_variation(name, "ProgressBar")
	theme.set_stylebox("background", name, trough)
	theme.set_stylebox("fill", name, _make_progress_fill_sb(fill_color, era_id))


# Era-shaped progress trough. Matches LineEdit recess for visual rhyme.
static func _make_progress_trough_sb(era_id: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	match era_id:
		ERA_DAWN:
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.ERA_DAWN_BROWN
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, 3)
		ERA_8BIT:
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W_MD)
			_corners(sb, 0)
		ERA_16BIT:
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK_SOFT
			sb.border_width_top = Spacing.BORDER_W_SM
			sb.border_width_bottom = 1
			sb.border_width_left = Spacing.BORDER_W_SM
			sb.border_width_right = Spacing.BORDER_W_SM
			_corners(sb, 3)
		ERA_CD:
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, Spacing.R_PILL)
		ERA_ONLINE:
			sb.bg_color = Color("#E6F5DC")
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, Spacing.R_PILL)
		ERA_MODERN:
			sb.bg_color = Colors.ERA_STREAMING_DARK
			sb.border_color = Colors.ERA_STREAMING_BORDER
			_borders(sb, Spacing.BORDER_W_SM)
			_corners(sb, 8)
			sb.shadow_color = Colors.ERA_STREAMING_GLOW
			sb.shadow_size = 4
			sb.shadow_offset = Vector2.ZERO
		ERA_FUTURE:
			sb.bg_color = Color(1.0, 0.96, 0.88, 0.28)
			sb.border_color = Colors.ERA_FUTURE_BORDER
			_borders(sb, Spacing.BORDER_W_HAIRLINE)
			_corners(sb, 10)
		_:
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK_FAINT
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, Spacing.R_SM)
	return sb


# Era-aware progress fill. Color is identity (stage-locked); shape inherits
# era trough; modern/future add a neon/holo glow to the fill so it pops.
static func _make_progress_fill_sb(color: Color, era_id: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	match era_id:
		ERA_DAWN, ERA_16BIT:
			_corners(sb, 2)
		ERA_8BIT:
			_corners(sb, 0)
		ERA_CD, ERA_ONLINE:
			_corners(sb, Spacing.R_PILL)
		ERA_MODERN:
			_corners(sb, 6)
			sb.shadow_color = Color(color.r, color.g, color.b, 0.45)
			sb.shadow_size = 6
			sb.shadow_offset = Vector2.ZERO
		ERA_FUTURE:
			_corners(sb, 8)
			sb.shadow_color = Color(color.r, color.g, color.b, 0.40)
			sb.shadow_size = 5
			sb.shadow_offset = Vector2.ZERO
		_:
			_corners(sb, Spacing.R_SM - 1)
	return sb


# --- HUDBar (top panel) per era ----------------------------------------------

static func _apply_era_hudbar(theme: Theme, era_id: String) -> void:
	theme.set_type_variation("HUDBar", "PanelContainer")
	theme.set_stylebox("panel", "HUDBar", _make_hudbar_sb(era_id))


# --- Scrollbar (V/H) per era ----------------------------------------------
# Track = paper-3 with a 2px ink edge; grabber = ink fill with 2px paper
# inner rim. Per-era grabber tint follows the dominant accent (dawn brown,
# 8-bit square ink, cd cyan pill, online faint, streaming magenta on dark,
# future violet holo). The same recipe wires both VScrollBar and HScrollBar.
static func _apply_era_scrollbar(theme: Theme, era_id: String) -> void:
	var track: StyleBoxFlat = _make_scrollbar_track_sb(era_id)
	var grabber_normal: StyleBoxFlat = _make_scrollbar_grabber_sb(era_id, "normal")
	var grabber_hover: StyleBoxFlat = _make_scrollbar_grabber_sb(era_id, "hover")
	var grabber_pressed: StyleBoxFlat = _make_scrollbar_grabber_sb(era_id, "pressed")
	for cls in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll",             cls, track)
		theme.set_stylebox("scroll_focus",       cls, track)
		theme.set_stylebox("grabber",            cls, grabber_normal)
		theme.set_stylebox("grabber_highlight",  cls, grabber_hover)
		theme.set_stylebox("grabber_pressed",    cls, grabber_pressed)


static func _make_scrollbar_track_sb(era_id: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	match era_id:
		ERA_MODERN:
			# Streaming track stays dark so the magenta grabber pops.
			sb.bg_color = Colors.ERA_STREAMING_DARK
			sb.border_color = Colors.ERA_STREAMING_BORDER
		ERA_FUTURE:
			# Faint glass track — translucent paper over violet tint.
			sb.bg_color = Color(1.0, 0.96, 0.88, 0.22)
			sb.border_color = Colors.ERA_FUTURE_BORDER
		_:
			# Paper-3 fill + 2px ink edge — same recipe across paper eras.
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK
	_borders(sb, Spacing.BORDER_W)
	# Corners pick up the era's surface vocabulary.
	match era_id:
		ERA_8BIT:                 _corners(sb, 0)
		ERA_CD, ERA_ONLINE:       _corners(sb, Spacing.R_PILL)
		ERA_MODERN, ERA_FUTURE:   _corners(sb, 6)
		_:                        _corners(sb, 3)
	_padding(sb, 2, 2)
	return sb


# Era accent for the scrollbar grabber tint. Paper eras keep ink with a
# 2-px paper inner rim; modern/future shift to glow.
static func _scrollbar_grabber_tint(era_id: String) -> Color:
	match era_id:
		ERA_DAWN:   return Colors.ERA_DAWN_BROWN
		ERA_8BIT:   return Colors.INK
		ERA_16BIT:  return Colors.ERA_16BIT_BROWN
		ERA_CD:     return Colors.ERA_CD_CYAN
		ERA_ONLINE: return Colors.ERA_ONLINE_GREEN_LO
		ERA_MODERN: return Colors.MAGENTA
		ERA_FUTURE: return Color(0.48, 0.31, 0.90, 0.85)
		_:          return Colors.INK


static func _make_scrollbar_grabber_sb(era_id: String, state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var tint: Color = _scrollbar_grabber_tint(era_id)
	# Base: era accent fill, paper inner rim (2px) acts as a "drawn-in" frame
	# so the grabber reads as a hand-cut piece sitting in the track.
	sb.bg_color = tint
	sb.border_color = Colors.PAPER_2
	if era_id == ERA_MODERN or era_id == ERA_FUTURE:
		# Modern/future use accent border to keep the neon/holo identity.
		sb.border_color = tint
	_borders(sb, Spacing.BORDER_W)
	match era_id:
		ERA_8BIT:                 _corners(sb, 0)
		ERA_CD, ERA_ONLINE:       _corners(sb, Spacing.R_PILL)
		ERA_MODERN, ERA_FUTURE:   _corners(sb, 6)
		_:                        _corners(sb, 3)
	# State overlays — keep base tint, just brighten on hover / inset on press,
	# and add a small glow on the screen-glass eras.
	match state:
		"hover":
			if era_id == ERA_MODERN:
				sb.shadow_color = Colors.ERA_STREAMING_GLOW
				sb.shadow_size = 6
			elif era_id == ERA_FUTURE:
				sb.shadow_color = Colors.ERA_FUTURE_GLOW
				sb.shadow_size = 6
			else:
				# Paper eras: lift the grabber a touch by lightening fill.
				sb.bg_color = Color(tint.r * 1.08, tint.g * 1.08, tint.b * 1.08, tint.a)
		"pressed":
			# Inset feel: darker fill across all eras.
			sb.bg_color = Color(tint.r * 0.85, tint.g * 0.85, tint.b * 0.85, tint.a)
		_:
			pass
	_padding(sb, 1, 1)
	return sb


# --- Tooltip (panel + label) per era --------------------------------------
# Godot 4 draws tooltips via an autonomous panel; styling it through the
# root theme's TooltipPanel + TooltipLabel entries is enough for every
# Control to pick up the era's sticker bubble.
static func _apply_era_tooltip(theme: Theme, era_id: String) -> void:
	var body_font: Font = _load_body_font()
	var mono_font: Font = _load_mono_font()
	theme.set_stylebox("panel", "TooltipPanel", _make_tooltip_panel_sb(era_id))
	# Font picks: 8-bit speaks mono to match the cartridge label feel.
	var font: Font = mono_font if era_id == ERA_8BIT else body_font
	theme.set_font("font", "TooltipLabel", font)
	theme.set_font_size("font_size", "TooltipLabel", Spacing.FS_SM)
	theme.set_color("font_color", "TooltipLabel", _tooltip_text_color(era_id))
	# Shadow color is era-specific (dark + magenta glow on streaming; teal on
	# future). For paper eras the sticker shadow is implicit through the
	# panel stylebox below.
	theme.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0))
	theme.set_constant("shadow_outline_size", "TooltipLabel", 0)


static func _tooltip_text_color(era_id: String) -> Color:
	match era_id:
		ERA_MODERN: return Colors.ERA_STREAMING_TEXT
		ERA_FUTURE: return Colors.INK
		_:          return Colors.INK


static func _make_tooltip_panel_sb(era_id: String) -> StyleBoxFlat:
	# Ink-sticker bubble: paper-2 fill, 1px ink frame, hard 3px shadow. Per
	# era we tilt the bubble surface so the bubble feels like it belongs to
	# the same world as the buttons around it.
	var sb := StyleBoxFlat.new()
	match era_id:
		ERA_DAWN:
			# Paper-warm bubble — slightly amber tint via paper-2.
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.ERA_DAWN_BROWN
			_borders(sb, 1)
			_corners(sb, 3)
			sb.shadow_color = Colors.INK
			sb.shadow_size = 0
			sb.shadow_offset = Vector2(3, 3)
		ERA_8BIT:
			# Square pixel sticker, mono label, no radius.
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W_MD)
			_corners(sb, 0)
			sb.shadow_color = Colors.INK
			sb.shadow_size = 0
			sb.shadow_offset = Vector2(4, 4)
		ERA_16BIT:
			sb.bg_color = Color("#FFF7E8")
			sb.border_color = Colors.ERA_16BIT_BROWN
			_borders(sb, 1)
			_corners(sb, 5)
			sb.shadow_color = Colors.INK
			sb.shadow_size = 0
			sb.shadow_offset = Vector2(3, 3)
		ERA_CD:
			# CD-era cyan accent border on a glossy paper bubble.
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.ERA_CD_CYAN_LO
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, 10)
			sb.shadow_color = Colors.INK
			sb.shadow_size = 0
			sb.shadow_offset = Vector2(3, 3)
		ERA_ONLINE:
			# Aqua lozenge tooltip with soft green glow.
			sb.bg_color = Colors.ERA_ONLINE_BG_HI
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W_SM)
			_corners(sb, 12)
			sb.shadow_color = Colors.ERA_ONLINE_GLOW
			sb.shadow_size = 6
			sb.shadow_offset = Vector2(0, 2)
		ERA_MODERN:
			# Dark bubble with magenta glow accent.
			sb.bg_color = Colors.ERA_STREAMING_DARK
			sb.border_color = Colors.ERA_STREAMING_BORDER
			_borders(sb, Spacing.BORDER_W_SM)
			_corners(sb, 10)
			sb.shadow_color = Colors.ERA_STREAMING_GLOW
			sb.shadow_size = 10
			sb.shadow_offset = Vector2(0, 0)
		ERA_FUTURE:
			# Glass bubble: translucent paper-warm + teal accent glow.
			sb.bg_color = Color(1.0, 0.96, 0.88, 0.55)
			sb.border_color = Colors.ERA_FUTURE_TEAL
			_borders(sb, Spacing.BORDER_W_HAIRLINE)
			_corners(sb, 12)
			sb.shadow_color = Colors.ERA_FUTURE_GLOW
			sb.shadow_size = 10
			sb.shadow_offset = Vector2(0, 0)
		_:
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK
			_borders(sb, 1)
			_corners(sb, Spacing.R_SM)
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_2)
	return sb


# --- P32-P34 debt closure (gated by Stream B assets / shaders) -------------
# These helpers attempt to load shader/texture assets created by Stream B
# (Colors/Gradient consts, era_progress_glow / era_glass_blur /
# era_16bit_emboss shaders, dawn_scanline.png). When the resource is not
# present we fall back to the existing P32 chrome — that keeps the theme
# usable in partial Stream B states.

const _DAWN_SCANLINE_PATH := "res://assets/generated/era/dawn_scanline.png"
const _PROGRESS_GLOW_SHADER_PATH := "res://scripts/shaders/era_progress_glow.gdshader"
const _GLASS_BLUR_SHADER_PATH := "res://scripts/shaders/era_glass_blur.gdshader"
const _EMBOSS_16BIT_SHADER_PATH := "res://scripts/shaders/era_16bit_emboss.gdshader"
# CD pill polar shader — created but NOT wired anywhere yet (the old comment
# pointed at a _bake_cd_pill_texture that never existed): Godot 4 Theme does
# not allow a ShaderMaterial on a StyleBox or auto-spawning a ColorRect under
# each Button, so the hook-up needs a per-node attach (e.g. a ColorRect child
# on the era chip). Conscious backlog: needs an Artdir spec of WHICH node
# carries the pill and how it should read before wiring.
const _CD_PILL_SHADER_PATH := "res://scripts/shaders/cd_pill.gdshader"
const _PRIMARY_GRAD_16BIT_PATH := "res://theme/gradients/primary_16bit.tres"
const _PRIMARY_GRAD_ONLINE_PATH := "res://theme/gradients/primary_online.tres"


# Optional Gradient resource — Stream B may pre-bake the 16-bit primary
# gradient into colors.gd-aligned .tres. Falls back to the inline gradient
# used by _get_16bit_btn_primary_grad when the resource is missing.
static func _load_optional_gradient(path: String) -> Gradient:
	if ResourceLoader.exists(path):
		var r: Resource = load(path)
		if r is Gradient:
			return r
	return null


# Optional Shader resource — gated load for Stream B shader files.
static func _load_optional_shader(path: String) -> Shader:
	if ResourceLoader.exists(path):
		var r: Resource = load(path)
		if r is Shader:
			return r
	return null


# Optional Texture resource — for the dawn scanline overlay if Stream B
# baked a tile asset; otherwise the procedural _get_dawn_scanline_tex() does
# the same job.
static func _load_optional_texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var r: Resource = load(path)
		if r is Texture2D:
			return r
	return null


# Apply a ShaderMaterial overlay to a StyleBoxTexture if the shader exists.
# Godot 4 StyleBox does not own a material — but ShaderMaterial can be
# attached to ProgressBar via theme override at the control level. For
# theme-level wiring we return the material and let callers decide what to
# do with it. Returning null = no material, use the base stylebox as-is.
static func _make_optional_material(shader_path: String) -> ShaderMaterial:
	var sh: Shader = _load_optional_shader(shader_path)
	if sh == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat


# 8-bit LineEdit notched chrome — swap the StyleBoxFlat fallback for a
# StyleBoxTexture re-using the cartridge notch generator. Smaller notch
# (3px) matches the LineEdit's tighter rhythm vs the Button.
static var _8bit_lineedit_tex_normal: ImageTexture = null
static var _8bit_lineedit_tex_focus: ImageTexture = null
static var _8bit_lineedit_tex_readonly: ImageTexture = null


static func _get_8bit_lineedit_tex(state: String) -> ImageTexture:
	match state:
		"focus":
			if _8bit_lineedit_tex_focus == null:
				_8bit_lineedit_tex_focus = _generate_notched_texture(
					Colors.PAPER_2, Colors.ERA_8BIT_RED, 3, 3, 28)
			return _8bit_lineedit_tex_focus
		"read_only":
			if _8bit_lineedit_tex_readonly == null:
				_8bit_lineedit_tex_readonly = _generate_notched_texture(
					Colors.PAPER_4, Colors.INK_FAINT, 2, 3, 28)
			return _8bit_lineedit_tex_readonly
		_:
			if _8bit_lineedit_tex_normal == null:
				_8bit_lineedit_tex_normal = _generate_notched_texture(
					Colors.PAPER_2, Colors.INK, 2, 3, 28)
			return _8bit_lineedit_tex_normal


static func _make_8bit_lineedit_sb(state: String) -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_8bit_lineedit_tex(state)
	sb.texture_margin_left = 6
	sb.texture_margin_right = 6
	sb.texture_margin_top = 6
	sb.texture_margin_bottom = 6
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	return sb


# 16-bit emboss gloss helper. When the era_16bit_emboss shader is present
# we attach it via a sibling overlay material on the era's Card / Button
# variations. Without the shader the existing dual-gradient already conveys
# the SNES plastic feel — gated via ResourceLoader.exists().
static var _16bit_emboss_material: ShaderMaterial = null


static func _get_16bit_emboss_material() -> ShaderMaterial:
	if _16bit_emboss_material == null:
		_16bit_emboss_material = _make_optional_material(_EMBOSS_16BIT_SHADER_PATH)
	return _16bit_emboss_material


# Future glass blur material — for CardGlass variation. Same gating rules.
static var _future_glass_material: ShaderMaterial = null


static func _get_future_glass_material() -> ShaderMaterial:
	if _future_glass_material == null:
		_future_glass_material = _make_optional_material(_GLASS_BLUR_SHADER_PATH)
	return _future_glass_material


# Modern/future progress glow material — replaces the declarative shadow on
# the ProgressBar fill stylebox. Pre-warmed once per session.
static var _progress_glow_material: ShaderMaterial = null


static func _get_progress_glow_material() -> ShaderMaterial:
	if _progress_glow_material == null:
		_progress_glow_material = _make_optional_material(_PROGRESS_GLOW_SHADER_PATH)
	return _progress_glow_material


# Dawn scanline overlay — prefer baked asset from Stream B if present,
# otherwise the procedural 4px tile already used by the HUD identity.
static func _get_dawn_scanline_tile() -> Texture2D:
	var baked: Texture2D = _load_optional_texture(_DAWN_SCANLINE_PATH)
	if baked != null:
		return baked
	return _get_dawn_scanline_tex()


# Dawn card / LineEdit / HUDBar scanline overlay stylebox. Composes the
# paper-2 base with the 4px scanline tile by baking both into a small
# image — StyleBoxFlat cannot composite a tiled texture, so we hand off to
# StyleBoxTexture with a stretched 9-patch. The composed image is cached
# per kind ("card", "lineedit", "hudbar") so the bake runs once.
static var _dawn_card_scanline_tex: ImageTexture = null
static var _dawn_lineedit_scanline_tex: ImageTexture = null
static var _dawn_hudbar_scanline_tex: ImageTexture = null


static func _bake_dawn_scanline_surface(size: int, frame_color: Color) -> ImageTexture:
	# Paper-2 fill with horizontal scanlines + 1px brown frame. Width/height
	# fixed at `size` to keep 9-patch margins predictable.
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Colors.PAPER_2)
	# Paint horizontal scanlines (rows 0,1 in every 4-row band).
	for y in size:
		if y % 4 == 0 or y % 4 == 1:
			for x in size:
				img.set_pixel(x, y, Colors.PAPER_2.blend(Colors.ERA_DAWN_SCANLINE))
	# 1px frame in dawn brown.
	for i in size:
		img.set_pixel(i, 0, frame_color)
		img.set_pixel(i, size - 1, frame_color)
		img.set_pixel(0, i, frame_color)
		img.set_pixel(size - 1, i, frame_color)
	return ImageTexture.create_from_image(img)


static func _get_dawn_card_scanline_tex() -> ImageTexture:
	if _dawn_card_scanline_tex == null:
		_dawn_card_scanline_tex = _bake_dawn_scanline_surface(40, Colors.ERA_DAWN_BROWN)
	return _dawn_card_scanline_tex


static func _get_dawn_lineedit_scanline_tex() -> ImageTexture:
	if _dawn_lineedit_scanline_tex == null:
		_dawn_lineedit_scanline_tex = _bake_dawn_scanline_surface(28, Colors.ERA_DAWN_BROWN)
	return _dawn_lineedit_scanline_tex


static func _get_dawn_hudbar_scanline_tex() -> ImageTexture:
	if _dawn_hudbar_scanline_tex == null:
		_dawn_hudbar_scanline_tex = _bake_dawn_scanline_surface(32, Colors.ERA_DAWN_BROWN)
	return _dawn_hudbar_scanline_tex


# Replacement dawn card stylebox carrying the baked scanline overlay.
static func _dawn_card_sb_scanline(large: bool) -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_dawn_card_scanline_tex()
	var margin: int = 10 if large else 8
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	_padding(sb, Spacing.SPACE_5 if not large else Spacing.SPACE_6,
			 Spacing.SPACE_5 if not large else Spacing.SPACE_6)
	return sb


# Dawn LineEdit normal/focus/read_only with baked scanline. Border colour is
# implicit (frame painted in the texture); focus picks an amber overlay.
static func _dawn_lineedit_sb_scanline(state: String) -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_dawn_lineedit_scanline_tex()
	sb.texture_margin_left = 6
	sb.texture_margin_right = 6
	sb.texture_margin_top = 6
	sb.texture_margin_bottom = 6
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_2)
	match state:
		"focus":
			sb.modulate_color = Color(1.02, 0.98, 0.86, 1)
		"read_only":
			sb.modulate_color = Color(0.92, 0.90, 0.86, 1)
		_:
			pass
	return sb


# Dawn HUDBar with baked scanline. HUD identity stays paper + brown frame.
static func _dawn_hudbar_sb_scanline() -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_dawn_hudbar_scanline_tex()
	sb.texture_margin_left = 8
	sb.texture_margin_right = 8
	sb.texture_margin_top = 8
	sb.texture_margin_bottom = 8
	_padding(sb, Spacing.SPACE_4, Spacing.SPACE_2)
	return sb


# CD pill clip — Button corner_radius is honored by StyleBoxFlat but the
# current StyleBoxTexture gloss bake doesn't carry corners. Wrap the gloss
# texture inside a corner-clipping StyleBoxFlat shell (paper-2 base) so the
# Pill silhouette stays even when the gradient texture is square. Applied
# on the Card/LineEdit/HUDBar paths where StyleBoxFlat already lives — the
# Button gloss texture itself stays unchanged (rebuilding it as a true
# polar-sampled pill is left as a documented residual: needs a shader, no
# clean StyleBox path).


static func _make_hudbar_sb(era_id: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	match era_id:
		ERA_DAWN:
			# CRT-tinted bar — paper-2 base, brown 1px frame, no shadow.
			# A real horizontal scanline would need a child TextureRect; we
			# carry the colour identity via the brown frame for now.
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.ERA_DAWN_BROWN
			_borders(sb, 1)
			_corners(sb, 3)
		ERA_8BIT:
			# Notched feel via straight ink frame (chamfer reserved for TODO P36).
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W_MD)
			_corners(sb, 0)
		ERA_16BIT:
			# Emboss panel — light top, soft radius.
			sb.bg_color = Colors.ERA_16BIT_HI
			sb.border_color = Colors.ERA_16BIT_BROWN
			sb.border_width_top = 1
			sb.border_width_bottom = Spacing.BORDER_W
			sb.border_width_left = 1
			sb.border_width_right = 1
			_corners(sb, 5)
		ERA_CD:
			# Glossy strip — paper-2 with soft pill ends.
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, 18)
		ERA_ONLINE:
			# Aqua pill HUD with subtle green glow underneath.
			sb.bg_color = Colors.ERA_ONLINE_BG_HI
			sb.border_color = Colors.INK
			_borders(sb, Spacing.BORDER_W)
			_corners(sb, 18)
			sb.shadow_color = Colors.ERA_ONLINE_GLOW
			sb.shadow_size = 6
			sb.shadow_offset = Vector2(0, 2)
		ERA_MODERN:
			# Dark HUD with neon magenta underline glow.
			sb.bg_color = Colors.ERA_STREAMING_DARK
			sb.border_color = Color(0.90, 0.24, 0.49, 0.45)
			_borders(sb, Spacing.BORDER_W_SM)
			_corners(sb, 14)
			sb.shadow_color = Colors.ERA_STREAMING_GLOW
			sb.shadow_size = 12
			sb.shadow_offset = Vector2(0, 3)
		ERA_FUTURE:
			# Glass HUD with violet tint + holo teal glow.
			sb.bg_color = Color(1.0, 0.96, 0.88, 0.28)
			sb.border_color = Color(0.48, 0.31, 0.90, 0.40)
			_borders(sb, Spacing.BORDER_W_HAIRLINE)
			_corners(sb, 16)
			sb.shadow_color = Colors.ERA_FUTURE_GLOW
			sb.shadow_size = 12
			sb.shadow_offset = Vector2(0, 3)
		_:
			sb.bg_color = Colors.PAPER_2
			sb.border_color = Colors.INK_FAINT
			_borders(sb, 1)
			_corners(sb, Spacing.R_MD)
	_padding(sb, Spacing.SPACE_4, Spacing.SPACE_2)
	return sb


# ============================================================================
# ЗАРЯ — beige mainframe terminal keys (dawn)
# ============================================================================
# Idiom: beveled plastic terminal key, mono uppercase label, amber accent.
# - Vertical gradient bevel via GradientTexture2D + StyleBoxTexture.
# - Hard sticker shadow 2px (applied via StickerShadow component on instances).
# - Card paper-2 + faint horizontal scanlines.

static var _dawn_btn_grad: GradientTexture2D = null
static var _dawn_btn_accent_grad: GradientTexture2D = null
static var _dawn_btn_primary_grad: GradientTexture2D = null
static var _dawn_scanline_tex: ImageTexture = null


static func _get_dawn_btn_grad() -> GradientTexture2D:
	if _dawn_btn_grad == null:
		_dawn_btn_grad = _make_vertical_gradient(
			Colors.ERA_DAWN_GRAD_HI, Colors.ERA_DAWN_GRAD_LO)
	return _dawn_btn_grad


static func _get_dawn_btn_accent_grad() -> GradientTexture2D:
	if _dawn_btn_accent_grad == null:
		_dawn_btn_accent_grad = _make_vertical_gradient(
			Colors.ERA_DAWN_AMBER, Colors.ERA_DAWN_AMBER_2)
	return _dawn_btn_accent_grad


static func _get_dawn_btn_primary_grad() -> GradientTexture2D:
	if _dawn_btn_primary_grad == null:
		_dawn_btn_primary_grad = _make_vertical_gradient(
			Colors.BLUE, Colors.BLUE_2)
	return _dawn_btn_primary_grad


# Faint amber horizontal scanline texture (4-px row repeating).
static func _get_dawn_scanline_tex() -> ImageTexture:
	if _dawn_scanline_tex == null:
		var w := 4
		var h := 4
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for x in w:
			img.set_pixel(x, 0, Colors.ERA_DAWN_SCANLINE)
			img.set_pixel(x, 1, Colors.ERA_DAWN_SCANLINE)
		_dawn_scanline_tex = ImageTexture.create_from_image(img)
	return _dawn_scanline_tex


static func _build_era_dawn() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()
	var mono_font: Font = _load_mono_font()

	# Button (Normal variant): mono uppercase amber-gradient terminal key.
	theme.set_stylebox("normal",   "Button", _dawn_button_sb("normal", "default"))
	theme.set_stylebox("hover",    "Button", _dawn_button_sb("hover",  "default"))
	theme.set_stylebox("pressed",  "Button", _dawn_button_sb("pressed","default"))
	theme.set_stylebox("disabled", "Button", _dawn_button_sb("disabled","default"))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, mono_font, Colors.INK, Colors.INK_FAINT)

	# Accent variant (amber terminal screen).
	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _dawn_button_sb("normal", "accent"))
	theme.set_stylebox("hover",    "Accent", _dawn_button_sb("hover",  "accent"))
	theme.set_stylebox("pressed",  "Accent", _dawn_button_sb("pressed","accent"))
	theme.set_stylebox("disabled", "Accent", _dawn_button_sb("disabled","accent"))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", mono_font)
	theme.set_font_size("font_size", "Accent", Spacing.FS_BODY)
	theme.set_color("font_color",       "Accent", Color("#1F1108"))
	theme.set_color("font_hover_color", "Accent", Color("#1F1108"))

	# Primary variant (blue identity for "Continue") — same key shape, blue key.
	theme.set_type_variation("Primary", "Button")
	theme.set_stylebox("normal",   "Primary", _dawn_button_sb("normal", "primary"))
	theme.set_stylebox("hover",    "Primary", _dawn_button_sb("hover",  "primary"))
	theme.set_stylebox("pressed",  "Primary", _dawn_button_sb("pressed","primary"))
	theme.set_stylebox("disabled", "Primary", _dawn_button_sb("disabled","primary"))
	theme.set_stylebox("focus",    "Primary", _make_button_focus_sb_paper())
	theme.set_font("font", "Primary", mono_font)
	theme.set_font_size("font_size", "Primary", Spacing.FS_BODY)
	theme.set_color("font_color",       "Primary", Colors.PAPER_2)
	theme.set_color("font_hover_color", "Primary", Colors.PAPER_2)

	# Card — switch to scanline-baked surface for the CRT terminal idiom.
	# StyleBoxFlat cannot composite a tiled texture, so the card / lineedit /
	# hudbar move to StyleBoxTexture with a pre-baked paper+scanline surface.
	var card_sb := _dawn_card_sb_scanline(false)
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _dawn_card_sb_scanline(true))
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	# Chip — dark surface with lime mono label.
	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _dawn_chip_sb())

	_apply_calm_variation(theme, body_font)
	_apply_era_lineedit(theme, ERA_DAWN, mono_font)
	# Replace the era LineEdit with scanline-baked surface for dawn only.
	theme.set_stylebox("normal",    "LineEdit", _dawn_lineedit_sb_scanline("normal"))
	theme.set_stylebox("focus",     "LineEdit", _dawn_lineedit_sb_scanline("focus"))
	theme.set_stylebox("read_only", "LineEdit", _dawn_lineedit_sb_scanline("read_only"))
	_apply_era_slider(theme, ERA_DAWN)
	_apply_era_progress(theme, ERA_DAWN)
	_apply_era_hudbar(theme, ERA_DAWN)
	theme.set_stylebox("panel", "HUDBar", _dawn_hudbar_sb_scanline())
	_apply_era_scrollbar(theme, ERA_DAWN)
	_apply_era_tooltip(theme, ERA_DAWN)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	_apply_era_popup_hover(theme, ERA_DAWN)
	return theme


static func _dawn_button_sb(state: String, kind: String) -> StyleBox:
	# Build a 2-layer StyleBoxTexture so the gradient survives Godot's
	# StyleBoxFlat solid-fill limitation. `kind` picks the gradient palette:
	# "default" = beige terminal key, "accent" = amber screen, "primary" =
	# blue continue-key.
	var sb := StyleBoxTexture.new()
	var tex: GradientTexture2D
	match kind:
		"accent":  tex = _get_dawn_btn_accent_grad()
		"primary": tex = _get_dawn_btn_primary_grad()
		_:         tex = _get_dawn_btn_grad()
	sb.texture = tex
	sb.region_rect = Rect2(0, 0, tex.width, tex.height)
	# Modulate to slightly darken on press; transparent on disabled-overlay later.
	match state:
		"normal":
			sb.modulate_color = Color(1, 1, 1, 1)
		"hover":
			# Lifted: subtly brighter.
			sb.modulate_color = Color(1.04, 1.04, 1.04, 1)
		"pressed":
			# Slammed in: darken.
			sb.modulate_color = Color(0.92, 0.90, 0.86, 1)
		"disabled":
			sb.modulate_color = Color(1, 1, 1, 0.55)
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	# 9-patch margins so texture stretches across width.
	sb.texture_margin_left = 0
	sb.texture_margin_right = 0
	sb.texture_margin_top = 0
	sb.texture_margin_bottom = 0
	# Outer brown border simulated by a sibling overlay isn't worth it for a
	# StyleBoxTexture; the dark frame around the key is acceptable as
	# StyleBoxFlat top layer in the future. For now the gradient + dark
	# letters reads as a key.
	return sb


static func _dawn_card_sb(large: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.ERA_DAWN_BROWN
	_borders(sb, 1)
	var r: int = Spacing.R_SM if not large else Spacing.R_MD
	_corners(sb, r)
	sb.shadow_color = Colors.INK
	sb.shadow_size = 0
	sb.shadow_offset = Vector2(3, 3) if not large else Vector2(4, 4)
	_padding(sb, Spacing.SPACE_5 if not large else Spacing.SPACE_6,
			 Spacing.SPACE_5 if not large else Spacing.SPACE_6)
	# TODO P36 — overlay scanline texture via a child TextureRect (StyleBoxFlat
	# cannot composite a tiled texture on top of bg). The constant exists in
	# Colors.ERA_DAWN_SCANLINE for that later pass.
	return sb


static func _dawn_chip_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#2A2016")
	sb.border_color = Color("#2A2016")
	_borders(sb, 0)
	_corners(sb, 2)
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_1)
	return sb


# ============================================================================
# 8-БИТ — NES pixel notched corners (bit)
# ============================================================================
# Idiom: chunky cartridge button, chamfered corners, flat fill.
# - Notched corners via a procedurally-generated ImageTexture used in a
#   StyleBoxTexture (9-patch). When pixel font is loaded it would also be
#   set to TEXTURE_FILTER_NEAREST.

static var _8bit_btn_tex_paper: ImageTexture = null
static var _8bit_btn_tex_red: ImageTexture = null
static var _8bit_btn_tex_blue: ImageTexture = null
static var _8bit_card_tex: ImageTexture = null
static var _8bit_chip_tex: ImageTexture = null


static func _get_8bit_btn_tex_paper() -> ImageTexture:
	if _8bit_btn_tex_paper == null:
		_8bit_btn_tex_paper = _generate_notched_texture(
			Colors.PAPER_2, Colors.INK, 3, 4, 32)
	return _8bit_btn_tex_paper


static func _get_8bit_btn_tex_red() -> ImageTexture:
	if _8bit_btn_tex_red == null:
		_8bit_btn_tex_red = _generate_notched_texture(
			Colors.ERA_8BIT_RED, Colors.INK, 3, 4, 32)
	return _8bit_btn_tex_red


static func _get_8bit_btn_tex_blue() -> ImageTexture:
	if _8bit_btn_tex_blue == null:
		_8bit_btn_tex_blue = _generate_notched_texture(
			Colors.BLUE, Colors.INK, 3, 4, 32)
	return _8bit_btn_tex_blue


static func _get_8bit_card_tex() -> ImageTexture:
	if _8bit_card_tex == null:
		_8bit_card_tex = _generate_notched_texture(
			Colors.PAPER_2, Colors.INK, 3, 6, 40)
	return _8bit_card_tex


static func _get_8bit_chip_tex() -> ImageTexture:
	if _8bit_chip_tex == null:
		_8bit_chip_tex = _generate_notched_texture(
			Colors.PAPER_2, Colors.INK, 2, 3, 24)
	return _8bit_chip_tex


# Generate a notched (chamfered-corner) texture for 9-patch use.
# `notch_px` corner pixels are transparent so the StyleBoxTexture renders the
# classic NES box-art silhouette.
static func _generate_notched_texture(
		fill: Color, border: Color, border_w: int, notch_px: int, size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(fill)
	for y in size:
		for x in size:
			# Corner notches (transparent triangles).
			# Top-left: x + y < notch
			if x + y < notch_px:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			# Top-right.
			if (size - 1 - x) + y < notch_px:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			# Bottom-left.
			if x + (size - 1 - y) < notch_px:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			# Bottom-right.
			if (size - 1 - x) + (size - 1 - y) < notch_px:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			# Border ring (after notches so notch corners stay transparent).
			var on_border := (
				x < border_w + notch_px and y < border_w + notch_px and
				(x < border_w or y < border_w)
			)
			if x < border_w or x >= size - border_w or y < border_w or y >= size - border_w:
				# Edge border — but only the straight parts (after the notch).
				if (x < notch_px and y < notch_px) \
				or (x >= size - notch_px and y < notch_px) \
				or (x < notch_px and y >= size - notch_px) \
				or (x >= size - notch_px and y >= size - notch_px):
					# In a corner region — draw border along the diagonal cut.
					# Test if pixel is on the diagonal cut line.
					var dist_tl: int = (x + y) - notch_px
					var dist_tr: int = ((size - 1 - x) + y) - notch_px
					var dist_bl: int = (x + (size - 1 - y)) - notch_px
					var dist_br: int = ((size - 1 - x) + (size - 1 - y)) - notch_px
					var min_dist: int = min(dist_tl, dist_tr, dist_bl, dist_br)
					if min_dist >= 0 and min_dist < border_w:
						img.set_pixel(x, y, border)
				else:
					img.set_pixel(x, y, border)
	var tex := ImageTexture.create_from_image(img)
	return tex


static func _build_era_8bit() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()
	var mono_font: Font = _load_mono_font()

	# Button: paper-2 flat fill, ink notched border, no radius.
	theme.set_stylebox("normal",   "Button", _8bit_button_sb("normal", "default"))
	theme.set_stylebox("hover",    "Button", _8bit_button_sb("hover", "default"))
	theme.set_stylebox("pressed",  "Button", _8bit_button_sb("pressed", "default"))
	theme.set_stylebox("disabled", "Button", _8bit_button_sb("disabled", "default"))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, mono_font, Colors.INK, Colors.INK_FAINT)

	# Primary (blue) + Accent (red) variations.
	theme.set_type_variation("Primary", "Button")
	theme.set_stylebox("normal",   "Primary", _8bit_button_sb("normal", "blue"))
	theme.set_stylebox("hover",    "Primary", _8bit_button_sb("hover", "blue"))
	theme.set_stylebox("pressed",  "Primary", _8bit_button_sb("pressed", "blue"))
	theme.set_stylebox("disabled", "Primary", _8bit_button_sb("disabled", "blue"))
	theme.set_stylebox("focus",    "Primary", _make_button_focus_sb_paper())
	theme.set_font("font", "Primary", mono_font)
	theme.set_color("font_color", "Primary", Colors.PAPER_2)
	theme.set_color("font_hover_color", "Primary", Colors.PAPER_2)

	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _8bit_button_sb("normal", "red"))
	theme.set_stylebox("hover",    "Accent", _8bit_button_sb("hover", "red"))
	theme.set_stylebox("pressed",  "Accent", _8bit_button_sb("pressed", "red"))
	theme.set_stylebox("disabled", "Accent", _8bit_button_sb("disabled", "red"))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", mono_font)
	theme.set_color("font_color", "Accent", Colors.PAPER_2)
	theme.set_color("font_hover_color", "Accent", Colors.PAPER_2)

	# Card — notched 6px, paper-2, hard 6px shadow (applied via StickerShadow).
	var card_sb := _8bit_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	# Chip — notched 3px, smaller.
	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _8bit_chip_sb())

	_apply_calm_variation(theme, body_font)
	_apply_era_lineedit(theme, ERA_8BIT, mono_font)
	# Notched LineEdit — reuse the cartridge notch generator at 3px notch
	# so the field reads like a chunky pixel input next to its Button.
	theme.set_stylebox("normal",    "LineEdit", _make_8bit_lineedit_sb("normal"))
	theme.set_stylebox("focus",     "LineEdit", _make_8bit_lineedit_sb("focus"))
	theme.set_stylebox("read_only", "LineEdit", _make_8bit_lineedit_sb("read_only"))
	_apply_era_slider(theme, ERA_8BIT)
	_apply_era_progress(theme, ERA_8BIT)
	_apply_era_hudbar(theme, ERA_8BIT)
	_apply_era_scrollbar(theme, ERA_8BIT)
	_apply_era_tooltip(theme, ERA_8BIT)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	_apply_era_popup_hover(theme, ERA_8BIT)
	return theme


static func _8bit_button_sb(state: String, color: String) -> StyleBox:
	var sb := StyleBoxTexture.new()
	match color:
		"red":  sb.texture = _get_8bit_btn_tex_red()
		"blue": sb.texture = _get_8bit_btn_tex_blue()
		_:      sb.texture = _get_8bit_btn_tex_paper()
	# 9-patch margins — leave the 8-px chamfered corner zone fixed.
	sb.texture_margin_left = 8
	sb.texture_margin_right = 8
	sb.texture_margin_top = 8
	sb.texture_margin_bottom = 8
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	match state:
		"normal":
			sb.modulate_color = Color(1, 1, 1, 1)
		"hover":
			sb.modulate_color = Color(1.05, 1.05, 1.05, 1)
		"pressed":
			sb.modulate_color = Color(0.85, 0.85, 0.85, 1)
		"disabled":
			sb.modulate_color = Color(1, 1, 1, 0.55)
	return sb


static func _8bit_card_sb() -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_8bit_card_tex()
	sb.texture_margin_left = 10
	sb.texture_margin_right = 10
	sb.texture_margin_top = 10
	sb.texture_margin_bottom = 10
	_padding(sb, Spacing.SPACE_5, Spacing.SPACE_5)
	return sb


static func _8bit_chip_sb() -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_8bit_chip_tex()
	sb.texture_margin_left = 6
	sb.texture_margin_right = 6
	sb.texture_margin_top = 6
	sb.texture_margin_bottom = 6
	_padding(sb, Spacing.SPACE_2, Spacing.SPACE_1)
	return sb


# ============================================================================
# 16-БИТ — SNES emboss (16bit)
# ============================================================================
# Idiom: embossed plastic, soft vertical gradient, slight radius.

static var _16bit_btn_grad: GradientTexture2D = null
static var _16bit_btn_accent_grad: GradientTexture2D = null
static var _16bit_btn_primary_grad: GradientTexture2D = null
static var _16bit_card_grad: GradientTexture2D = null


static func _get_16bit_btn_grad() -> GradientTexture2D:
	if _16bit_btn_grad == null:
		_16bit_btn_grad = _make_vertical_gradient(Colors.ERA_16BIT_HI, Colors.ERA_16BIT_LO)
	return _16bit_btn_grad


static func _get_16bit_btn_accent_grad() -> GradientTexture2D:
	if _16bit_btn_accent_grad == null:
		_16bit_btn_accent_grad = _make_vertical_gradient(
			Colors.ERA_16BIT_ACCENT_1, Colors.ERA_16BIT_ACCENT_2)
	return _16bit_btn_accent_grad


static func _get_16bit_btn_primary_grad() -> GradientTexture2D:
	if _16bit_btn_primary_grad == null:
		# Primary = blue identity, mapped to the 16-bit embossed-gradient palette.
		# When Stream B ships primary_16bit.tres we adopt its hand-tuned stops;
		# otherwise the inline ramp (light blue → BLUE_2) holds.
		var ext: Gradient = _load_optional_gradient(_PRIMARY_GRAD_16BIT_PATH)
		if ext != null:
			var tex := GradientTexture2D.new()
			tex.gradient = ext
			tex.fill = GradientTexture2D.FILL_LINEAR
			tex.fill_from = Vector2(0, 0)
			tex.fill_to = Vector2(0, 1)
			tex.width = 4
			tex.height = 32
			_16bit_btn_primary_grad = tex
		else:
			_16bit_btn_primary_grad = _make_vertical_gradient(
				Color("#5C8FF0"), Colors.BLUE_2)
	return _16bit_btn_primary_grad


static func _get_16bit_card_grad() -> GradientTexture2D:
	if _16bit_card_grad == null:
		_16bit_card_grad = _make_vertical_gradient(Color("#FFF7E8"), Colors.PAPER_2)
	return _16bit_card_grad


static func _build_era_16bit() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()

	theme.set_stylebox("normal",   "Button", _16bit_button_sb("normal", "default"))
	theme.set_stylebox("hover",    "Button", _16bit_button_sb("hover",  "default"))
	theme.set_stylebox("pressed",  "Button", _16bit_button_sb("pressed","default"))
	theme.set_stylebox("disabled", "Button", _16bit_button_sb("disabled","default"))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, body_font, Colors.INK, Colors.INK_FAINT)

	# Accent — magenta embossed plastic (SNES era pink).
	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _16bit_button_sb("normal", "accent"))
	theme.set_stylebox("hover",    "Accent", _16bit_button_sb("hover",  "accent"))
	theme.set_stylebox("pressed",  "Accent", _16bit_button_sb("pressed","accent"))
	theme.set_stylebox("disabled", "Accent", _16bit_button_sb("disabled","accent"))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Colors.PAPER_2)
	theme.set_color("font_hover_color", "Accent", Colors.PAPER_2)

	# Primary — blue embossed plastic (Continue button identity).
	theme.set_type_variation("Primary", "Button")
	theme.set_stylebox("normal",   "Primary", _16bit_button_sb("normal", "primary"))
	theme.set_stylebox("hover",    "Primary", _16bit_button_sb("hover",  "primary"))
	theme.set_stylebox("pressed",  "Primary", _16bit_button_sb("pressed","primary"))
	theme.set_stylebox("disabled", "Primary", _16bit_button_sb("disabled","primary"))
	theme.set_stylebox("focus",    "Primary", _make_button_focus_sb_paper())
	theme.set_font("font", "Primary", body_font)
	theme.set_color("font_color", "Primary", Colors.PAPER_2)
	theme.set_color("font_hover_color", "Primary", Colors.PAPER_2)

	var card_sb := _16bit_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _16bit_chip_sb())

	_apply_calm_variation(theme, body_font)
	_apply_era_lineedit(theme, ERA_16BIT, body_font)
	_apply_era_slider(theme, ERA_16BIT)
	_apply_era_progress(theme, ERA_16BIT)
	_apply_era_hudbar(theme, ERA_16BIT)
	_apply_era_scrollbar(theme, ERA_16BIT)
	_apply_era_tooltip(theme, ERA_16BIT)
	# Optional emboss highlight pass — only when Stream B's shader exists.
	# Without the shader the dual-gradient already conveys the SNES plastic
	# feel; with it the inner-highlight reads more like injection-moulded
	# plastic. Materials are attached at the control level by consumers
	# (callers may read this material off the theme via metadata).
	var emboss_mat: ShaderMaterial = _get_16bit_emboss_material()
	if emboss_mat != null:
		theme.set_constant("emboss_material_available", "Button", 1)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	_apply_era_popup_hover(theme, ERA_16BIT)
	return theme


static func _16bit_button_sb(state: String, kind: String) -> StyleBox:
	var sb := StyleBoxTexture.new()
	match kind:
		"accent":  sb.texture = _get_16bit_btn_accent_grad()
		"primary": sb.texture = _get_16bit_btn_primary_grad()
		_:         sb.texture = _get_16bit_btn_grad()
	sb.texture_margin_left = 0
	sb.texture_margin_right = 0
	sb.texture_margin_top = 0
	sb.texture_margin_bottom = 0
	_padding(sb, Spacing.SPACE_4, 10)
	match state:
		"normal":
			sb.modulate_color = Color(1, 1, 1, 1)
		"hover":
			sb.modulate_color = Color(1.06, 1.06, 1.06, 1)
		"pressed":
			# Press: subtle shift down (translate via expand_margin equivalent
			# isn't ideal on StyleBoxTexture; we darken instead — slam-in feel
			# stays via StickerShadow).
			sb.modulate_color = Color(0.88, 0.88, 0.88, 1)
		"disabled":
			sb.modulate_color = Color(1, 1, 1, 0.55)
	# TODO P36 — overlay inner emboss highlights (top white, bottom brown) via
	# a child StyleBox layer or a custom shader. Today gradient + StickerShadow
	# carries the 16-bit feel.
	return sb


static func _16bit_card_sb() -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_16bit_card_grad()
	_padding(sb, Spacing.SPACE_5, Spacing.SPACE_5)
	return sb


static func _16bit_chip_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#FFF2DC")
	sb.border_color = Colors.ERA_16BIT_BROWN
	_borders(sb, 1)
	_corners(sb, 3)
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_1)
	return sb


# ============================================================================
# CD — mid-90s CD-ROM gloss (cd)
# ============================================================================
# Idiom: glossy specular pill, big highlight band, saturated cyan accent.
# - 4-stop gloss: white → mid-hi → mid-lo → bottom-warm. The 48/52 split is
#   the specular line.

static var _cd_btn_grad: GradientTexture2D = null
static var _cd_btn_accent_grad: GradientTexture2D = null
static var _cd_btn_primary_grad: GradientTexture2D = null
static var _cd_card_grad: GradientTexture2D = null


static func _get_cd_btn_grad() -> GradientTexture2D:
	if _cd_btn_grad == null:
		_cd_btn_grad = _make_4_stop_gradient(
			Colors.ERA_CD_GLOSS_TOP,
			Colors.ERA_CD_GLOSS_MID_HI, 0.48,
			Colors.ERA_CD_GLOSS_MID_LO, 0.52,
			Colors.ERA_CD_GLOSS_BOT)
	return _cd_btn_grad


static func _get_cd_btn_accent_grad() -> GradientTexture2D:
	if _cd_btn_accent_grad == null:
		_cd_btn_accent_grad = _make_4_stop_gradient(
			Colors.ERA_CD_CYAN_HI,
			Colors.ERA_CD_CYAN, 0.47,
			Colors.ERA_CD_CYAN_LO, 0.53,
			Color("#6FE0E4"))
	return _cd_btn_accent_grad


static func _get_cd_btn_primary_grad() -> GradientTexture2D:
	# Primary = blue identity, run through the same 4-stop CD gloss recipe.
	if _cd_btn_primary_grad == null:
		_cd_btn_primary_grad = _make_4_stop_gradient(
			Color("#B6C8F7"),
			Color("#5C8FF0"), 0.47,
			Colors.BLUE_2, 0.53,
			Color("#7396E8"))
	return _cd_btn_primary_grad


static func _get_cd_card_grad() -> GradientTexture2D:
	if _cd_card_grad == null:
		_cd_card_grad = _make_vertical_gradient(Color("#FFF7E8"), Colors.PAPER_2)
	return _cd_card_grad


static func _build_era_cd() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()

	theme.set_stylebox("normal",   "Button", _cd_button_sb("normal", "default"))
	theme.set_stylebox("hover",    "Button", _cd_button_sb("hover",  "default"))
	theme.set_stylebox("pressed",  "Button", _cd_button_sb("pressed","default"))
	theme.set_stylebox("disabled", "Button", _cd_button_sb("disabled","default"))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, body_font, Colors.INK, Colors.INK_FAINT)

	# Accent — cyan gloss (saturated CD jewel-case identity).
	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _cd_button_sb("normal", "accent"))
	theme.set_stylebox("hover",    "Accent", _cd_button_sb("hover",  "accent"))
	theme.set_stylebox("pressed",  "Accent", _cd_button_sb("pressed","accent"))
	theme.set_stylebox("disabled", "Accent", _cd_button_sb("disabled","accent"))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Colors.ERA_CD_TEAL)
	theme.set_color("font_hover_color", "Accent", Colors.ERA_CD_TEAL)

	# Primary — blue gloss (Continue identity).
	theme.set_type_variation("Primary", "Button")
	theme.set_stylebox("normal",   "Primary", _cd_button_sb("normal", "primary"))
	theme.set_stylebox("hover",    "Primary", _cd_button_sb("hover",  "primary"))
	theme.set_stylebox("pressed",  "Primary", _cd_button_sb("pressed","primary"))
	theme.set_stylebox("disabled", "Primary", _cd_button_sb("disabled","primary"))
	theme.set_stylebox("focus",    "Primary", _make_button_focus_sb_paper())
	theme.set_font("font", "Primary", body_font)
	theme.set_color("font_color", "Primary", Colors.PAPER_2)
	theme.set_color("font_hover_color", "Primary", Colors.PAPER_2)

	var card_sb := _cd_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _cd_chip_sb())

	_apply_calm_variation(theme, body_font)
	_apply_era_lineedit(theme, ERA_CD, body_font)
	_apply_era_slider(theme, ERA_CD)
	_apply_era_progress(theme, ERA_CD)
	_apply_era_hudbar(theme, ERA_CD)
	_apply_era_scrollbar(theme, ERA_CD)
	_apply_era_tooltip(theme, ERA_CD)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	_apply_era_popup_hover(theme, ERA_CD)
	return theme


static func _cd_button_sb(state: String, kind: String) -> StyleBox:
	var sb := StyleBoxTexture.new()
	match kind:
		"accent":  sb.texture = _get_cd_btn_accent_grad()
		"primary": sb.texture = _get_cd_btn_primary_grad()
		_:         sb.texture = _get_cd_btn_grad()
	# Pill corners — large radius; StyleBoxTexture doesn't enforce corners but
	# the 9-patch margins keep the gloss highlight band intact.
	_padding(sb, Spacing.SPACE_5, 10)
	match state:
		"normal":   sb.modulate_color = Color(1, 1, 1, 1)
		"hover":    sb.modulate_color = Color(1.04, 1.04, 1.04, 1)
		"pressed":  sb.modulate_color = Color(0.92, 0.92, 0.92, 1)
		"disabled": sb.modulate_color = Color(1, 1, 1, 0.55)
	# TODO P36 — true pill clipping requires a shader-based round rect with
	# the gradient sampled as polar. Today gradient + StickerShadow conveys
	# CD-ROM gloss feel; corners stay square-ish.
	return sb


static func _cd_card_sb() -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_cd_card_grad()
	_padding(sb, Spacing.SPACE_5, Spacing.SPACE_5)
	return sb


static func _cd_chip_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#E8F8F9")
	sb.border_color = Colors.ERA_CD_CYAN_LO
	_borders(sb, 1)
	_corners(sb, Spacing.R_PILL)
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_1)
	return sb


# ============================================================================
# ОНЛАЙН — Aqua / Y2K glass lozenge (online)
# ============================================================================
# Idiom: glossy lozenge, white top gloss overlay, soft colored outer glow.

static var _online_btn_grad: GradientTexture2D = null
static var _online_btn_accent_grad: GradientTexture2D = null
static var _online_btn_primary_grad: GradientTexture2D = null


static func _get_online_btn_grad() -> GradientTexture2D:
	if _online_btn_grad == null:
		_online_btn_grad = _make_vertical_gradient(
			Colors.ERA_ONLINE_BG_HI, Colors.ERA_ONLINE_BG_LO)
	return _online_btn_grad


static func _get_online_btn_accent_grad() -> GradientTexture2D:
	if _online_btn_accent_grad == null:
		_online_btn_accent_grad = _make_vertical_gradient(
			Colors.ERA_ONLINE_GREEN_HI, Colors.ERA_ONLINE_GREEN_LO)
	return _online_btn_accent_grad


static func _get_online_btn_primary_grad() -> GradientTexture2D:
	# Primary = blue lozenge (Aqua-Win XP "blue button" identity). When
	# Stream B ships primary_online.tres we adopt its hand-tuned stops;
	# otherwise the inline ramp (light blue → BLUE_2) holds.
	if _online_btn_primary_grad == null:
		var ext: Gradient = _load_optional_gradient(_PRIMARY_GRAD_ONLINE_PATH)
		if ext != null:
			var tex := GradientTexture2D.new()
			tex.gradient = ext
			tex.fill = GradientTexture2D.FILL_LINEAR
			tex.fill_from = Vector2(0, 0)
			tex.fill_to = Vector2(0, 1)
			tex.width = 4
			tex.height = 32
			_online_btn_primary_grad = tex
		else:
			_online_btn_primary_grad = _make_vertical_gradient(
				Color("#92B9F7"), Colors.BLUE_2)
	return _online_btn_primary_grad


static func _build_era_online() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()

	theme.set_stylebox("normal",   "Button", _online_button_sb("normal", "default"))
	theme.set_stylebox("hover",    "Button", _online_button_sb("hover",  "default"))
	theme.set_stylebox("pressed",  "Button", _online_button_sb("pressed","default"))
	theme.set_stylebox("disabled", "Button", _online_button_sb("disabled","default"))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, body_font, Colors.INK, Colors.INK_FAINT)

	# Accent — green Aqua lozenge.
	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _online_button_sb("normal", "accent"))
	theme.set_stylebox("hover",    "Accent", _online_button_sb("hover",  "accent"))
	theme.set_stylebox("pressed",  "Accent", _online_button_sb("pressed","accent"))
	theme.set_stylebox("disabled", "Accent", _online_button_sb("disabled","accent"))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Color("#06301A"))
	theme.set_color("font_hover_color", "Accent", Color("#06301A"))

	# Primary — blue Aqua lozenge (Continue identity).
	theme.set_type_variation("Primary", "Button")
	theme.set_stylebox("normal",   "Primary", _online_button_sb("normal", "primary"))
	theme.set_stylebox("hover",    "Primary", _online_button_sb("hover",  "primary"))
	theme.set_stylebox("pressed",  "Primary", _online_button_sb("pressed","primary"))
	theme.set_stylebox("disabled", "Primary", _online_button_sb("disabled","primary"))
	theme.set_stylebox("focus",    "Primary", _make_button_focus_sb_paper())
	theme.set_font("font", "Primary", body_font)
	theme.set_color("font_color", "Primary", Colors.PAPER_2)
	theme.set_color("font_hover_color", "Primary", Colors.PAPER_2)

	var card_sb := _online_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _online_chip_sb())

	_apply_calm_variation(theme, body_font)
	_apply_era_lineedit(theme, ERA_ONLINE, body_font)
	_apply_era_slider(theme, ERA_ONLINE)
	_apply_era_progress(theme, ERA_ONLINE)
	_apply_era_hudbar(theme, ERA_ONLINE)
	_apply_era_scrollbar(theme, ERA_ONLINE)
	_apply_era_tooltip(theme, ERA_ONLINE)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	_apply_era_popup_hover(theme, ERA_ONLINE)
	return theme


static func _online_button_sb(state: String, kind: String) -> StyleBox:
	# Online: gradient + soft glow via StyleBoxTexture base, shadow is the
	# Aqua green glow (blurred is fine here per ERA_SKIN_SPEC).
	var sb := StyleBoxTexture.new()
	match kind:
		"accent":  sb.texture = _get_online_btn_accent_grad()
		"primary": sb.texture = _get_online_btn_primary_grad()
		_:         sb.texture = _get_online_btn_grad()
	_padding(sb, Spacing.SPACE_5, 10)
	# Glow is rendered separately via a StyleBoxFlat overlay — skip on the
	# Texture box (Godot doesn't compose glow on StyleBoxTexture). To keep the
	# glow we promote disabled/normal states to ALSO own a glow StyleBoxFlat,
	# but mixing is complex; documented as TODO. For now the green tint reads
	# as Aqua at distance, StickerShadow off (mobile-era boundary).
	match state:
		"normal":   sb.modulate_color = Color(1, 1, 1, 1)
		"hover":    sb.modulate_color = Color(1.06, 1.06, 1.06, 1)
		"pressed":  sb.modulate_color = Color(0.90, 0.92, 0.90, 1)
		"disabled": sb.modulate_color = Color(1, 1, 1, 0.55)
	return sb


static func _online_card_sb() -> StyleBoxFlat:
	# Cards use blurred-glow shadow (Aqua green); pill-ish radius.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.ERA_ONLINE_BG_HI
	sb.border_color = Colors.INK
	_borders(sb, Spacing.BORDER_W_SM)
	_corners(sb, 14)
	# Glow via shadow_size (allowed for online — mobile/streaming/future
	# transition zone).
	sb.shadow_color = Colors.ERA_ONLINE_GLOW
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 2)
	_padding(sb, Spacing.SPACE_5, Spacing.SPACE_5)
	return sb


static func _online_chip_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.ERA_ONLINE_BG_HI
	sb.border_color = Colors.ERA_ONLINE_GREEN_LO
	_borders(sb, 1)
	_corners(sb, Spacing.R_PILL)
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_1)
	return sb


# ============================================================================
# СТРИМИНГ — dark neon (modern → streaming)
# ============================================================================
# Idiom: dark controls, neon magenta edge glow, light text.

static var _streaming_accent_grad: GradientTexture2D = null


static func _get_streaming_accent_grad() -> GradientTexture2D:
	if _streaming_accent_grad == null:
		_streaming_accent_grad = _make_vertical_gradient(
			Color("#F0468C"), Color("#C6225F"))
	return _streaming_accent_grad


static func _build_era_modern() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()

	theme.set_stylebox("normal",   "Button", _streaming_button_sb("normal", "default"))
	theme.set_stylebox("hover",    "Button", _streaming_button_sb("hover",  "default"))
	theme.set_stylebox("pressed",  "Button", _streaming_button_sb("pressed","default"))
	theme.set_stylebox("disabled", "Button", _streaming_button_sb("disabled","default"))
	theme.set_stylebox("focus",    "Button", _streaming_focus_sb())
	_wire_button_fonts(theme, body_font, Colors.ERA_STREAMING_TEXT, Color("#7C5F6F"))

	# Accent — magenta neon.
	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _streaming_button_sb("normal", "accent"))
	theme.set_stylebox("hover",    "Accent", _streaming_button_sb("hover",  "accent"))
	theme.set_stylebox("pressed",  "Accent", _streaming_button_sb("pressed","accent"))
	theme.set_stylebox("disabled", "Accent", _streaming_button_sb("disabled","accent"))
	theme.set_stylebox("focus",    "Accent", _streaming_focus_sb())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Color("#FFFFFF"))
	theme.set_color("font_hover_color", "Accent", Color("#FFFFFF"))

	# Primary — blue neon (Continue identity).
	theme.set_type_variation("Primary", "Button")
	theme.set_stylebox("normal",   "Primary", _streaming_button_sb("normal", "primary"))
	theme.set_stylebox("hover",    "Primary", _streaming_button_sb("hover",  "primary"))
	theme.set_stylebox("pressed",  "Primary", _streaming_button_sb("pressed","primary"))
	theme.set_stylebox("disabled", "Primary", _streaming_button_sb("disabled","primary"))
	theme.set_stylebox("focus",    "Primary", _streaming_focus_sb())
	theme.set_font("font", "Primary", body_font)
	theme.set_color("font_color", "Primary", Color("#FFFFFF"))
	theme.set_color("font_hover_color", "Primary", Color("#FFFFFF"))

	var card_sb := _streaming_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _streaming_chip_sb())

	# Override Label color so default labels are readable on dark surface.
	theme.set_color("font_color", "Label", Colors.ERA_STREAMING_TEXT)

	_apply_calm_variation(theme, body_font)
	_apply_era_lineedit(theme, ERA_MODERN, body_font)
	_apply_era_slider(theme, ERA_MODERN)
	_apply_era_progress(theme, ERA_MODERN)
	_apply_era_hudbar(theme, ERA_MODERN)
	_apply_era_scrollbar(theme, ERA_MODERN)
	_apply_era_tooltip(theme, ERA_MODERN)
	# Optional progress glow shader. When present the ProgressBar fill picks
	# up a neon glow via ShaderMaterial; without it the declarative shadow
	# in _make_progress_fill_sb() already conveys the streaming neon feel.
	if _get_progress_glow_material() != null:
		theme.set_constant("progress_glow_available", "ProgressBar", 1)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	_apply_era_popup_hover(theme, ERA_MODERN)
	return theme


static func _streaming_button_sb(state: String, kind: String) -> StyleBox:
	var sb := StyleBoxFlat.new()
	match kind:
		"accent":
			# Accent buttons use a gradient bg via a separate StyleBoxTexture path;
			# here a saturated magenta flat fill stands in (Godot doesn't compose
			# gradient + glow + radius natively on one StyleBox).
			sb.bg_color = Color("#D62D6D")
			sb.border_color = Color("#FF6FA8")
		"primary":
			# Primary — blue neon, same glow recipe as accent.
			sb.bg_color = Colors.BLUE
			sb.border_color = Color("#7AA3F0")
		_:
			sb.bg_color = Colors.ERA_STREAMING_DARK
			sb.border_color = Colors.ERA_STREAMING_BORDER
	var accent := kind == "accent" or kind == "primary"
	_borders(sb, 2)  # 1.5px → rounded up to 2 since border_width is int.
	_corners(sb, 11)
	# Neon glow.
	sb.shadow_color = Colors.ERA_STREAMING_GLOW
	sb.shadow_size = 8 if accent else 6
	sb.shadow_offset = Vector2(0, 0)
	_padding(sb, Spacing.SPACE_4, 10)
	match state:
		"normal":
			pass
		"hover":
			sb.shadow_size += 4  # stronger glow
		"pressed":
			# Inset feel: ink the bg a touch. Each kind picks its own darker tint.
			match kind:
				"accent":  sb.bg_color = Color("#B81E5A")
				"primary": sb.bg_color = Colors.BLUE_2
				_:         sb.bg_color = Color("#1B121E")
			sb.shadow_size = max(2, sb.shadow_size - 3)
		"disabled":
			sb.bg_color = Color("#1B121E")
			sb.border_color = Color("#7C5F6F")
			sb.shadow_size = 0
	return sb


static func _streaming_focus_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color("#FF6FA8")
	_borders(sb, 2)
	_corners(sb, 13)
	sb.expand_margin_left = 2.0
	sb.expand_margin_right = 2.0
	sb.expand_margin_top = 2.0
	sb.expand_margin_bottom = 2.0
	return sb


static func _streaming_card_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.ERA_STREAMING_DARK
	sb.border_color = Color(0.90, 0.24, 0.49, 0.4)
	_borders(sb, Spacing.BORDER_W_HAIRLINE * 2)  # ~2 px
	_corners(sb, 16)
	sb.shadow_color = Color(0.90, 0.24, 0.49, 0.18)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(3, 3)
	_padding(sb, Spacing.SPACE_5, Spacing.SPACE_5)
	return sb


static func _streaming_chip_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.ERA_STREAMING_DARK
	sb.border_color = Colors.ERA_STREAMING_BORDER
	_borders(sb, 1)
	_corners(sb, Spacing.R_SM)
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_1)
	return sb


# ============================================================================
# БУДУЩЕЕ — glassmorphism (future)
# ============================================================================
# Idiom: frosted translucent glass, thin glowing hairline, holo teal accent.
# - Backdrop blur via shader → simplified to a semi-transparent gradient fill
#   for P32; TODO P36 to add a BackBufferCopy + blur shader.

static var _future_btn_grad: GradientTexture2D = null
static var _future_accent_grad: GradientTexture2D = null


static func _get_future_btn_grad() -> GradientTexture2D:
	if _future_btn_grad == null:
		_future_btn_grad = _make_diagonal_gradient(
			Colors.ERA_FUTURE_FILL_HI, Colors.ERA_FUTURE_FILL_LO)
	return _future_btn_grad


static func _get_future_accent_grad() -> GradientTexture2D:
	if _future_accent_grad == null:
		_future_accent_grad = _make_diagonal_gradient(
			Color(0.48, 0.31, 0.90, 0.85), Color(0.35, 0.19, 0.74, 0.85))
	return _future_accent_grad


static func _build_era_future() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()

	theme.set_stylebox("normal",   "Button", _future_button_sb("normal", "default"))
	theme.set_stylebox("hover",    "Button", _future_button_sb("hover",  "default"))
	theme.set_stylebox("pressed",  "Button", _future_button_sb("pressed","default"))
	theme.set_stylebox("disabled", "Button", _future_button_sb("disabled","default"))
	theme.set_stylebox("focus",    "Button", _future_focus_sb())
	_wire_button_fonts(theme, body_font, Colors.INK, Colors.INK_FAINT)

	# Accent — violet glass with teal ring.
	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _future_button_sb("normal", "accent"))
	theme.set_stylebox("hover",    "Accent", _future_button_sb("hover",  "accent"))
	theme.set_stylebox("pressed",  "Accent", _future_button_sb("pressed","accent"))
	theme.set_stylebox("disabled", "Accent", _future_button_sb("disabled","accent"))
	theme.set_stylebox("focus",    "Accent", _future_focus_sb())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Color("#FFFFFF"))
	theme.set_color("font_hover_color", "Accent", Color("#FFFFFF"))

	# Primary — blue glass (Continue identity).
	theme.set_type_variation("Primary", "Button")
	theme.set_stylebox("normal",   "Primary", _future_button_sb("normal", "primary"))
	theme.set_stylebox("hover",    "Primary", _future_button_sb("hover",  "primary"))
	theme.set_stylebox("pressed",  "Primary", _future_button_sb("pressed","primary"))
	theme.set_stylebox("disabled", "Primary", _future_button_sb("disabled","primary"))
	theme.set_stylebox("focus",    "Primary", _future_focus_sb())
	theme.set_font("font", "Primary", body_font)
	theme.set_color("font_color", "Primary", Color("#FFFFFF"))
	theme.set_color("font_hover_color", "Primary", Color("#FFFFFF"))

	var card_sb := _future_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _future_chip_sb())

	_apply_calm_variation(theme, body_font)
	_apply_era_lineedit(theme, ERA_FUTURE, body_font)
	_apply_era_slider(theme, ERA_FUTURE)
	_apply_era_progress(theme, ERA_FUTURE)
	_apply_era_hudbar(theme, ERA_FUTURE)
	_apply_era_scrollbar(theme, ERA_FUTURE)
	_apply_era_tooltip(theme, ERA_FUTURE)
	# Optional progress glow + glass blur shaders. Both are gated; without
	# them the existing translucent fills carry the holo identity.
	if _get_progress_glow_material() != null:
		theme.set_constant("progress_glow_available", "ProgressBar", 1)
	# CardGlass variation — heavier glass surface for callers that opt in
	# (theme_type_variation = "CardGlass" on a Panel). The glass blur shader,
	# if available, is exposed via metadata so consumers can attach it as a
	# material to their specific Panel without paying the cost on every Card.
	theme.set_type_variation("CardGlass", "PanelContainer")
	theme.set_stylebox("panel", "CardGlass", _future_glass_card_sb())
	if _get_future_glass_material() != null:
		theme.set_constant("glass_blur_available", "CardGlass", 1)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	_apply_era_popup_hover(theme, ERA_FUTURE)
	return theme


# Heavier-glass card surface for the future era's CardGlass variation. Same
# silhouette as the base future card but with deeper transparency so a blur
# material (when present) has something to dissolve into. When the shader
# is missing the surface still reads as glass via violet tint + teal ring.
static func _future_glass_card_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.96, 0.88, 0.18)
	sb.border_color = Colors.ERA_FUTURE_TEAL
	_borders(sb, Spacing.BORDER_W_HAIRLINE)
	_corners(sb, 16)
	sb.shadow_color = Colors.ERA_FUTURE_GLOW
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 4)
	_padding(sb, Spacing.SPACE_5, Spacing.SPACE_5)
	return sb


static func _future_button_sb(state: String, kind: String) -> StyleBox:
	# Glass effect = semi-transparent fill. Backdrop blur is not native in
	# Godot StyleBox — TODO P36 to add BackBufferCopy + blur shader layer.
	var sb := StyleBoxFlat.new()
	var accent := kind != "default"
	match kind:
		"accent":
			sb.bg_color = Color(0.48, 0.31, 0.90, 0.85)  # violet glass
			sb.border_color = Colors.ERA_FUTURE_TEAL
		"primary":
			sb.bg_color = Color(0.16, 0.43, 0.86, 0.85)  # blue glass
			sb.border_color = Colors.ERA_FUTURE_TEAL
		_:
			# Glass: warm-tint white at low alpha.
			sb.bg_color = Color(1.0, 0.96, 0.88, 0.35)
			sb.border_color = Colors.ERA_FUTURE_BORDER
	_borders(sb, Spacing.BORDER_W_HAIRLINE)
	_corners(sb, 12)
	# Holo glow.
	sb.shadow_color = Colors.ERA_FUTURE_GLOW
	sb.shadow_size = 14 if accent else 10
	sb.shadow_offset = Vector2(0, 0)
	_padding(sb, Spacing.SPACE_4, 10)
	match state:
		"hover":
			sb.shadow_size += 4
		"pressed":
			sb.bg_color = Color(sb.bg_color.r, sb.bg_color.g, sb.bg_color.b,
								min(1.0, sb.bg_color.a + 0.2))
			sb.shadow_size = max(2, sb.shadow_size - 3)
		"disabled":
			sb.bg_color = Color(sb.bg_color.r, sb.bg_color.g, sb.bg_color.b, 0.2)
			sb.shadow_size = 0
		_:
			pass
	return sb


static func _future_focus_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Colors.ERA_FUTURE_TEAL
	_borders(sb, 2)
	_corners(sb, 14)
	sb.expand_margin_left = 2.0
	sb.expand_margin_right = 2.0
	sb.expand_margin_top = 2.0
	sb.expand_margin_bottom = 2.0
	return sb


static func _future_card_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.96, 0.88, 0.30)
	sb.border_color = Color(0.48, 0.31, 0.90, 0.35)
	_borders(sb, Spacing.BORDER_W_HAIRLINE)
	_corners(sb, 16)
	sb.shadow_color = Color(0.48, 0.31, 0.90, 0.22)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 4)
	_padding(sb, Spacing.SPACE_5, Spacing.SPACE_5)
	return sb


static func _future_chip_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.96, 0.88, 0.40)
	sb.border_color = Colors.ERA_FUTURE_BORDER
	_borders(sb, Spacing.BORDER_W_HAIRLINE)
	_corners(sb, 10)
	_padding(sb, Spacing.SPACE_3, Spacing.SPACE_1)
	return sb


# ============================================================================
# Gradient texture helpers
# ============================================================================

static func _make_vertical_gradient(top: Color, bottom: Color) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_offset(0, 0.0)
	g.set_color(0, top)
	g.add_point(1.0, bottom)
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 4
	tex.height = 32
	return tex


# 4-stop gradient with two near-coincident middle stops — the CD-ROM gloss
# specular line trick from ERA_SKIN_SPEC.
static func _make_4_stop_gradient(
		top: Color,
		mid_hi: Color, mid_hi_pos: float,
		mid_lo: Color, mid_lo_pos: float,
		bot: Color) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_offset(0, 0.0)
	g.set_color(0, top)
	g.add_point(mid_hi_pos, mid_hi)
	g.add_point(mid_lo_pos, mid_lo)
	g.add_point(1.0, bot)
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 4
	tex.height = 32
	return tex


static func _make_diagonal_gradient(top_left: Color, bot_right: Color) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_offset(0, 0.0)
	g.set_color(0, top_left)
	g.add_point(1.0, bot_right)
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(1, 1)
	tex.width = 32
	tex.height = 32
	return tex
