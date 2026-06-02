extends Node

# Colors — autoload, single source of truth for all UI and game-art colors.
# Per design-system rule (HANDOFF §1): UI and game art share one palette.
# Never hard-code hex values in .tscn or .gd — use these constants instead.
# This enables single-override palette switching in Prologue mode.
#
# Source of truth: design/design-system/colors_and_type.css.
# When the CSS is updated, carry changes over here line-by-line (HANDOFF §2.1).

# --- Paper / surfaces — warm cream ---
const PAPER     := Color("#F2E7D3")
const PAPER_2   := Color("#FFF5E1")  # card / lifted
const PAPER_3   := Color("#E4D6BD")  # hover / recessed
const PAPER_4   := Color("#D4C3A4")  # dim — disabled bg, dividers

# --- Ink — deep brown-charcoal, never pure black ---
const INK       := Color("#1B1410")
const INK_2     := Color("#2A2018")
const INK_PRESS := Color("#0E0907")
const INK_SOFT  := Color("#4A3F33")
const INK_FAINT := Color("#8E7C66")

# --- Accents — saturated stickers ---
const MAGENTA       := Color("#E53D7E")
const MAGENTA_2     := Color("#C6225F")
const MAGENTA_TINT  := Color("#FCE0EC")

const BLUE          := Color("#2A6FDB")
const BLUE_2        := Color("#1E54B0")
const BLUE_TINT     := Color("#DCEAFB")

const LIME          := Color("#BCD942")
const LIME_2        := Color("#95B226")
const LIME_TINT     := Color("#EFF6CF")

const MUSTARD       := Color("#E5A93B")
const MUSTARD_2     := Color("#C18617")
const MUSTARD_TINT  := Color("#FBEDCC")

const ORANGE        := Color("#E0612A")
const ORANGE_2      := Color("#B7461A")
const ORANGE_TINT   := Color("#FBDDCC")

const VIOLET        := Color("#7B4FE5")
const VIOLET_2      := Color("#5A30BD")
const VIOLET_TINT   := Color("#E4DAFA")

# --- Prologue palette — desaturated charcoals + single dim amber ---
const PRO_BG        := Color("#14110D")
const PRO_BG_2      := Color("#2A2622")
const PRO_BG_3      := Color("#4A3F33")
const PRO_INK       := Color("#C9B89A")
const PRO_INK_2     := Color("#8E7C66")
const PRO_ACCENT    := Color("#C97A3E")
const PRO_ACCENT_2  := Color("#9C5320")

# --- Finale palette — twilight of an era, violet-grey ----------------------
# Default branch (clean conscience): lavender-white ink, violet accent.
# Prologue = "garage 1982", finale = "studio 30 years later" — cooler, greyer.
# Use ONLY via UIThemeBuilder.build_finale(branch) — never inline.
const FIN_BG        := Color("#1F1D2B")  # dark violet-grey (dusk) — bg-rect
const FIN_BG_2      := Color("#36344A")  # paper card in finale
const FIN_BG_3      := Color("#56546E")  # heavy borders
const FIN_INK       := Color("#D6D2E4")  # lavender-white text
const FIN_INK_2     := Color("#9C9AB0")  # soft text
const FIN_ACCENT    := Color("#A37BC2")  # violet accent (default branch)

# Negative branch — cold blue-grey shift, even darker.
const FIN_NEG_BG    := Color("#1A1C26")  # deeper, blue tilt
const FIN_NEG_BG_2  := Color("#2E3140")
const FIN_NEG_BG_3  := Color("#4E5266")
const FIN_NEG_INK   := Color("#B8C2D0")  # cooler than cream
const FIN_NEG_INK_2 := Color("#8E94A6")
const FIN_NEG_ACCENT := Color("#5E7BA8") # steel blue (instead of violet)

# --- Era-specific accent palettes (Pass 32, Design System 10) ---
# These are the per-era tints layered on top of the shared identity palette
# (paper / ink / hype). Source: handoff/ERA_SKIN_SPEC.md.
# Used by ThemeBuilder._build_era_* when constructing per-era StyleBoxes.
# Identity colors (PAPER, PAPER_2, INK, MAGENTA) are shared — only era
# accents change.

# ЗАРЯ — beige mainframe terminal (vertical bevel gradient + amber accent).
const ERA_DAWN_AMBER     := Color("#D89A4E")
const ERA_DAWN_AMBER_2   := Color("#B5712C")
const ERA_DAWN_BROWN     := Color("#6E5226")
const ERA_DAWN_GRAD_HI   := Color("#EBDABA")
const ERA_DAWN_GRAD_LO   := Color("#D2BC93")
const ERA_DAWN_SCANLINE  := Color(0.43, 0.32, 0.15, 0.05)

# 8-БИТ — NES notched corners, flat fill.
const ERA_8BIT_RED       := Color("#E53D3D")
const ERA_8BIT_CREAM     := Color("#FFF5E1")  # = PAPER_2

# 16-БИТ — SNES emboss + soft vertical gradient.
const ERA_16BIT_HI       := Color("#FFF8EC")
const ERA_16BIT_LO       := Color("#E6D3B6")
const ERA_16BIT_BROWN    := Color("#785A32")
const ERA_16BIT_ACCENT_1 := Color("#E061CF")
const ERA_16BIT_ACCENT_2 := Color("#B838A6")

# CD — mid-90s CD-ROM 4-stop gloss + saturated cyan accent.
const ERA_CD_GLOSS_TOP    := Color("#FFFFFF")
const ERA_CD_GLOSS_MID_HI := Color("#EDE0C8")
const ERA_CD_GLOSS_MID_LO := Color("#D8C6A4")
const ERA_CD_GLOSS_BOT    := Color("#F0E4CE")
const ERA_CD_CYAN_HI      := Color("#B6F6F8")
const ERA_CD_CYAN         := Color("#4FD3D8")
const ERA_CD_CYAN_LO      := Color("#29B0B6")
const ERA_CD_TEAL         := Color("#06302F")

# ОНЛАЙН — Aqua / Y2K glossy lozenge, soft green glow.
const ERA_ONLINE_BG_HI    := Color("#F4FBEF")
const ERA_ONLINE_BG_LO    := Color("#D7EFCB")
const ERA_ONLINE_GREEN_HI := Color("#6FE08C")
const ERA_ONLINE_GREEN_LO := Color("#34A150")
const ERA_ONLINE_GLOW     := Color(0.27, 0.78, 0.42, 0.25)

# СТРИМИНГ — dark neon magenta edge glow on dark surfaces.
const ERA_STREAMING_DARK   := Color("#241826")
const ERA_STREAMING_TEXT   := Color("#FBE3EF")
const ERA_STREAMING_BORDER := Color("#E53D7E")  # = MAGENTA
const ERA_STREAMING_GLOW   := Color(0.90, 0.24, 0.49, 0.35)

# БУДУЩЕЕ — frosted glass + holo teal accent.
const ERA_FUTURE_BORDER  := Color(0.48, 0.31, 0.90, 0.50)
const ERA_FUTURE_FILL_HI := Color(1.0, 0.96, 0.88, 0.55)
const ERA_FUTURE_FILL_LO := Color(0.48, 0.31, 0.90, 0.12)
const ERA_FUTURE_TEAL    := Color("#6FE5C8")
const ERA_FUTURE_GLOW    := Color(0.44, 0.90, 0.78, 0.35)


# --- Primary-button gradients (centralised, P36-B) ---
# These two Gradients used to live inline in theme_builder._get_16bit_btn_primary_grad
# and _get_online_btn_primary_grad. Pulled out so future palette tweaks land in one
# place and so other layers (e.g. card backings, modal headers) can reuse them.
#
# Stream A reads them via `Colors.PRIMARY_GRAD_16BIT` / `Colors.PRIMARY_GRAD_ONLINE`.
# Initialised once in `_static_init` — Gradient.new() can't run at constant-eval
# time, so a static var + _static_init is the cleanest equivalent of `const`.

static var PRIMARY_GRAD_16BIT: Gradient = null
static var PRIMARY_GRAD_ONLINE: Gradient = null


static func _static_init() -> void:
	# Two-stop SNES-emboss blue: lighter blue top → BLUE_2 bottom. Matches the
	# Primary button fill used by `_get_16bit_btn_primary_grad` before P36-B.
	PRIMARY_GRAD_16BIT = Gradient.new()
	PRIMARY_GRAD_16BIT.set_offset(0, 0.0)
	PRIMARY_GRAD_16BIT.set_color(0, Color("#5C8FF0"))  # 16-bit emboss blue (HI)
	PRIMARY_GRAD_16BIT.add_point(1.0, BLUE_2)          # blue identity (LO)

	# Four-stop Web 2.0 Aqua gloss in the blue identity space. The two near-
	# coincident middle stops (0.46 / 0.52) bake the specular band that gives
	# the Aqua lozenge its glass-pill look — same trick as ERA_CD_GLOSS_*.
	PRIMARY_GRAD_ONLINE = Gradient.new()
	PRIMARY_GRAD_ONLINE.set_offset(0, 0.0)
	PRIMARY_GRAD_ONLINE.set_color(0, Color("#92B9F7"))     # lightest-top
	PRIMARY_GRAD_ONLINE.add_point(0.46, Color("#5C8FF0"))  # mid-hi pre-specular
	PRIMARY_GRAD_ONLINE.add_point(0.52, BLUE)              # mid-lo post-specular
	PRIMARY_GRAD_ONLINE.add_point(1.0, BLUE_2)             # darkest-bottom


# --- Stage colors (lookup dict — mirrors for_stage() method) ---
# Locked: design=BLUE, code=VIOLET, art=ORANGE, sound=LIME.
# Use either STAGE_COLOR[id] directly (static contexts) or the for_stage()
# method via autoload (instance contexts). Both stay in sync.
const STAGE_COLOR: Dictionary = {
	"design": Color("#2A6FDB"),  # BLUE
	"code":   Color("#7B4FE5"),  # VIOLET
	"art":    Color("#E0612A"),  # ORANGE
	"sound":  Color("#BCD942"),  # LIME
}


# --- Motion constants (mirrored from Spacing for color/animation co-location) ---
# Use Spacing.MOTION_* for animation timing; these live here for cases where
# only the color module is imported (eg StickerShadow).
const MOTION_FAST_SEC: float       = 0.12
const MOTION_BASE_SEC: float       = 0.24
const MOTION_CROSSFADE_SEC: float  = 0.42


# --- Era tints — wash on era-transition + dot on era-bar ---
# Extend as new eras are added (currently 7, design targets up to 15).
# Tints chosen to match the spirit of each era (see lore/epohi-i-platformy.md):
#   era_dawn   — garage amber: Atari 2600 wood-panel warmth, autumn light.
#   era_8bit   — mustard gold: NES quality seal, post-crash market revival.
#   era_16bit  — neon violet: SNES/Genesis mall-poster dusk, two-camp rivalry.
#   era_cd     — metallic blue/teal: 3D polygons, CD jewel-case shine.
#   era_online — broadband green: always-on buzz, green loading bars.
#   era_modern — warm orange: flat design, iOS/Android clean aesthetic.
#   era_future — holographic purple: AI studios, holo-glass surfaces.
const ERA_TINTS := {
	"era_dawn":   Color("#C9874A"),  # garage amber — Atari wood-panel warmth
	"era_8bit":   Color("#D6B845"),  # mustard gold — NES/Famicom quality seal
	"era_16bit":  Color("#9C6DC9"),  # neon violet — SNES/Genesis mall poster dusk
	"era_cd":     Color("#2A6FDB"),  # metallic blue — 3D polygons, CD jewel case shine
	"era_online": Color("#43B86A"),  # broadband green — always-on loading bars
	"era_modern": Color("#E0612A"),  # warm orange — flat design, iOS/Android clean
	"era_future": Color("#7B4FE5"),  # holographic purple — AI studios, holo-glass
}


# --- Mapping helpers ---

# Stage → color. Must match the order of focus sliders in UI.
func for_stage(stage: String) -> Color:
	match stage:
		"design": return BLUE
		"code":   return VIOLET
		"art":    return ORANGE
		"sound":  return LIME
		_:        return INK


# Stage → dark (secondary) color for gradient progress fill.
func for_stage_dark(stage: String) -> Color:
	match stage:
		"design": return BLUE_2
		"code":   return VIOLET_2
		"art":    return ORANGE_2
		"sound":  return LIME_2
		_:        return INK_2


# Era → color for the era-bar dot and era-transition wash.
func for_era(era_id: String) -> Color:
	return ERA_TINTS.get(era_id, MUSTARD)


# Rating → accent by range. Used by shelf thumbnails, release modal, rating pills.
#   >= 75 → LIME   (good)
#   50-74 → MUSTARD (average)
#   <  50 → MAGENTA (weak)
func for_rating(rating: int) -> Color:
	if rating >= 75:
		return LIME
	if rating >= 50:
		return MUSTARD
	return MAGENTA


# Rating → dark (secondary) color for rating box border / text.
func for_rating_dark(rating: int) -> Color:
	if rating >= 75:
		return LIME_2
	if rating >= 50:
		return MUSTARD_2
	return MAGENTA_2


# Rating → tint (background) for rating box.
func for_rating_tint(rating: int) -> Color:
	if rating >= 75:
		return LIME_TINT
	if rating >= 50:
		return MUSTARD_TINT
	return MAGENTA_TINT


# Fit color by genre/console bias multiplier from themes.json / consoles.json.
# 1.0 = neutral, absent = 1.0.
#   >= 1.10 → LIME_2    (good fit)
#   1.0-1.09 → INK_FAINT (neutral, no bonus)
#   <  0.95 → MUSTARD_2 (sub-optimal, no bonus)
# Magenta is not used — data has no negative bias values; "no bonus" = grey not red.
# Era conflict uses Magenta but is filtered hard in ProjectManager + EraManager.
func for_fit(bias: float) -> Color:
	if bias >= 1.10:
		return LIME_2
	if bias < 0.95:
		return MUSTARD_2
	return INK_FAINT


# Semantic color for meta stats shown in HUD chips.
func for_meta(kind: String) -> Color:
	match kind:
		"money":      return MUSTARD
		"hype":       return MAGENTA
		"fanbase":    return MAGENTA
		"reputation": return VIOLET
		"tech":       return BLUE
		"rating":     return MUSTARD
		"prestige":   return ORANGE
		_:            return INK
