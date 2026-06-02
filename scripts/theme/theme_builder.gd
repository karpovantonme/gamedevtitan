class_name ThemeBuilder
extends RefCounted

# ThemeBuilder — era-aware theme factory (Pass 32, Design System 10).
#
# Each era reconstructs the **chrome** of the three core controls — Button,
# Panel/Card, Chip — by the recipe in handoff/ERA_SKIN_SPEC.md (terminal keys,
# notched pixel, emboss, gloss, lozenge, neon, glass). Shared infrastructure
# (fonts, type variations, ProgressBar/HSlider, OptionButton, toasts, popup
# menu) stays identical across eras so the era-swap only changes the surfaces
# the player consciously notices.
#
# Theme variation "Calm" is exposed on every era (HUD calm-buttons from P26).
# phase_0_ui migrates inline _apply_calm_hud_button_style into
# `button.theme_type_variation = "Calm"` in pass C (Agent-C).
#
# Usage:
#   ThemeBuilder.build_era_theme("era_dawn") -> Theme
#   ... etc for all 7 eras (era_dawn / era_8bit / era_16bit / era_cd /
#       era_online / era_modern / era_future)
#
# On era change (EraThemeManager autoload, Pass 32 Stream B) pushes the
# resulting theme to the tree root with a ~420ms crossfade.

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
# ЗАРЯ — beige mainframe terminal keys (dawn)
# ============================================================================
# Idiom: beveled plastic terminal key, mono uppercase label, amber accent.
# - Vertical gradient bevel via GradientTexture2D + StyleBoxTexture.
# - Hard sticker shadow 2px (applied via StickerShadow component on instances).
# - Card paper-2 + faint horizontal scanlines.

static var _dawn_btn_grad: GradientTexture2D = null
static var _dawn_btn_accent_grad: GradientTexture2D = null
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
	theme.set_stylebox("normal",   "Button", _dawn_button_sb("normal", false))
	theme.set_stylebox("hover",    "Button", _dawn_button_sb("hover", false))
	theme.set_stylebox("pressed",  "Button", _dawn_button_sb("pressed", false))
	theme.set_stylebox("disabled", "Button", _dawn_button_sb("disabled", false))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, mono_font, Colors.INK, Colors.INK_FAINT)

	# Accent variant (amber).
	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _dawn_button_sb("normal", true))
	theme.set_stylebox("hover",    "Accent", _dawn_button_sb("hover", true))
	theme.set_stylebox("pressed",  "Accent", _dawn_button_sb("pressed", true))
	theme.set_stylebox("disabled", "Accent", _dawn_button_sb("disabled", true))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", mono_font)
	theme.set_font_size("font_size", "Accent", Spacing.FS_BODY)
	theme.set_color("font_color",       "Accent", Color("#1F1108"))
	theme.set_color("font_hover_color", "Accent", Color("#1F1108"))

	# Card.
	var card_sb := _dawn_card_sb(false)
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", _dawn_card_sb(true))
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	# Chip — dark surface with lime mono label.
	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _dawn_chip_sb())

	_apply_calm_variation(theme, body_font)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	return theme


static func _dawn_button_sb(state: String, accent: bool) -> StyleBox:
	# Build a 2-layer StyleBoxTexture so the gradient survives Godot's
	# StyleBoxFlat solid-fill limitation.
	var sb := StyleBoxTexture.new()
	var tex: GradientTexture2D
	if accent:
		tex = _get_dawn_btn_accent_grad()
	else:
		tex = _get_dawn_btn_grad()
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
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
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


static func _get_16bit_card_grad() -> GradientTexture2D:
	if _16bit_card_grad == null:
		_16bit_card_grad = _make_vertical_gradient(Color("#FFF7E8"), Colors.PAPER_2)
	return _16bit_card_grad


static func _build_era_16bit() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()

	theme.set_stylebox("normal",   "Button", _16bit_button_sb("normal", false))
	theme.set_stylebox("hover",    "Button", _16bit_button_sb("hover", false))
	theme.set_stylebox("pressed",  "Button", _16bit_button_sb("pressed", false))
	theme.set_stylebox("disabled", "Button", _16bit_button_sb("disabled", false))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, body_font, Colors.INK, Colors.INK_FAINT)

	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _16bit_button_sb("normal", true))
	theme.set_stylebox("hover",    "Accent", _16bit_button_sb("hover", true))
	theme.set_stylebox("pressed",  "Accent", _16bit_button_sb("pressed", true))
	theme.set_stylebox("disabled", "Accent", _16bit_button_sb("disabled", true))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Colors.PAPER_2)
	theme.set_color("font_hover_color", "Accent", Colors.PAPER_2)

	var card_sb := _16bit_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _16bit_chip_sb())

	_apply_calm_variation(theme, body_font)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	return theme


static func _16bit_button_sb(state: String, accent: bool) -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_16bit_btn_accent_grad() if accent else _get_16bit_btn_grad()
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


static func _get_cd_card_grad() -> GradientTexture2D:
	if _cd_card_grad == null:
		_cd_card_grad = _make_vertical_gradient(Color("#FFF7E8"), Colors.PAPER_2)
	return _cd_card_grad


static func _build_era_cd() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()

	theme.set_stylebox("normal",   "Button", _cd_button_sb("normal", false))
	theme.set_stylebox("hover",    "Button", _cd_button_sb("hover", false))
	theme.set_stylebox("pressed",  "Button", _cd_button_sb("pressed", false))
	theme.set_stylebox("disabled", "Button", _cd_button_sb("disabled", false))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, body_font, Colors.INK, Colors.INK_FAINT)

	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _cd_button_sb("normal", true))
	theme.set_stylebox("hover",    "Accent", _cd_button_sb("hover", true))
	theme.set_stylebox("pressed",  "Accent", _cd_button_sb("pressed", true))
	theme.set_stylebox("disabled", "Accent", _cd_button_sb("disabled", true))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Colors.ERA_CD_TEAL)
	theme.set_color("font_hover_color", "Accent", Colors.ERA_CD_TEAL)

	var card_sb := _cd_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _cd_chip_sb())

	_apply_calm_variation(theme, body_font)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	return theme


static func _cd_button_sb(state: String, accent: bool) -> StyleBox:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_cd_btn_accent_grad() if accent else _get_cd_btn_grad()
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


static func _build_era_online() -> Theme:
	var theme: Theme = _build_baseline()
	var body_font: Font = _load_body_font()

	theme.set_stylebox("normal",   "Button", _online_button_sb("normal", false))
	theme.set_stylebox("hover",    "Button", _online_button_sb("hover", false))
	theme.set_stylebox("pressed",  "Button", _online_button_sb("pressed", false))
	theme.set_stylebox("disabled", "Button", _online_button_sb("disabled", false))
	theme.set_stylebox("focus",    "Button", _make_button_focus_sb_paper())
	_wire_button_fonts(theme, body_font, Colors.INK, Colors.INK_FAINT)

	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _online_button_sb("normal", true))
	theme.set_stylebox("hover",    "Accent", _online_button_sb("hover", true))
	theme.set_stylebox("pressed",  "Accent", _online_button_sb("pressed", true))
	theme.set_stylebox("disabled", "Accent", _online_button_sb("disabled", true))
	theme.set_stylebox("focus",    "Accent", _make_button_focus_sb_paper())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Color("#06301A"))
	theme.set_color("font_hover_color", "Accent", Color("#06301A"))

	var card_sb := _online_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _online_chip_sb())

	_apply_calm_variation(theme, body_font)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	return theme


static func _online_button_sb(state: String, accent: bool) -> StyleBox:
	# Online: gradient + soft glow via StyleBoxTexture base, shadow is the
	# Aqua green glow (blurred is fine here per ERA_SKIN_SPEC).
	var sb := StyleBoxTexture.new()
	sb.texture = _get_online_btn_accent_grad() if accent else _get_online_btn_grad()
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

	theme.set_stylebox("normal",   "Button", _streaming_button_sb("normal", false))
	theme.set_stylebox("hover",    "Button", _streaming_button_sb("hover", false))
	theme.set_stylebox("pressed",  "Button", _streaming_button_sb("pressed", false))
	theme.set_stylebox("disabled", "Button", _streaming_button_sb("disabled", false))
	theme.set_stylebox("focus",    "Button", _streaming_focus_sb())
	_wire_button_fonts(theme, body_font, Colors.ERA_STREAMING_TEXT, Color("#7C5F6F"))

	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _streaming_button_sb("normal", true))
	theme.set_stylebox("hover",    "Accent", _streaming_button_sb("hover", true))
	theme.set_stylebox("pressed",  "Accent", _streaming_button_sb("pressed", true))
	theme.set_stylebox("disabled", "Accent", _streaming_button_sb("disabled", true))
	theme.set_stylebox("focus",    "Accent", _streaming_focus_sb())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Color("#FFFFFF"))
	theme.set_color("font_hover_color", "Accent", Color("#FFFFFF"))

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
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	return theme


static func _streaming_button_sb(state: String, accent: bool) -> StyleBox:
	var sb := StyleBoxFlat.new()
	if accent:
		# Accent buttons use a gradient bg via a separate StyleBoxTexture path;
		# here a saturated magenta flat fill stands in (Godot doesn't compose
		# gradient + glow + radius natively on one StyleBox).
		sb.bg_color = Color("#D62D6D")
		sb.border_color = Color("#FF6FA8")
	else:
		sb.bg_color = Colors.ERA_STREAMING_DARK
		sb.border_color = Colors.ERA_STREAMING_BORDER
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
			# Inset feel: ink the bg a touch.
			if accent:
				sb.bg_color = Color("#B81E5A")
			else:
				sb.bg_color = Color("#1B121E")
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

	theme.set_stylebox("normal",   "Button", _future_button_sb("normal", false))
	theme.set_stylebox("hover",    "Button", _future_button_sb("hover", false))
	theme.set_stylebox("pressed",  "Button", _future_button_sb("pressed", false))
	theme.set_stylebox("disabled", "Button", _future_button_sb("disabled", false))
	theme.set_stylebox("focus",    "Button", _future_focus_sb())
	_wire_button_fonts(theme, body_font, Colors.INK, Colors.INK_FAINT)

	theme.set_type_variation("Accent", "Button")
	theme.set_stylebox("normal",   "Accent", _future_button_sb("normal", true))
	theme.set_stylebox("hover",    "Accent", _future_button_sb("hover", true))
	theme.set_stylebox("pressed",  "Accent", _future_button_sb("pressed", true))
	theme.set_stylebox("disabled", "Accent", _future_button_sb("disabled", true))
	theme.set_stylebox("focus",    "Accent", _future_focus_sb())
	theme.set_font("font", "Accent", body_font)
	theme.set_color("font_color", "Accent", Color("#FFFFFF"))
	theme.set_color("font_hover_color", "Accent", Color("#FFFFFF"))

	var card_sb := _future_card_sb()
	theme.set_stylebox("panel", "PanelContainer", card_sb)
	theme.set_type_variation("CardLg", "PanelContainer")
	theme.set_stylebox("panel", "CardLg", card_sb)
	theme.set_type_variation("Card", "PanelContainer")
	theme.set_stylebox("panel", "Card", card_sb)

	theme.set_type_variation("Chip", "PanelContainer")
	theme.set_stylebox("panel", "Chip", _future_chip_sb())

	_apply_calm_variation(theme, body_font)
	_mirror_button_to_optionbutton(theme)
	_mirror_card_to_popup(theme, card_sb)
	return theme


static func _future_button_sb(state: String, accent: bool) -> StyleBox:
	# Glass effect = semi-transparent gradient. Backdrop blur is not native in
	# Godot StyleBox — TODO P36 to add BackBufferCopy + blur shader layer.
	var sb := StyleBoxFlat.new()
	if accent:
		sb.bg_color = Color(0.48, 0.31, 0.90, 0.85)
		sb.border_color = Colors.ERA_FUTURE_TEAL
	else:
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
