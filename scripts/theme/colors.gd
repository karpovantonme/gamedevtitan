extends Node

# Colors — autoload, источник истины для всех цветов UI и игрового арта.
# По правилу дизайн-агента из HANDOFF §1: UI и игровой арт — одна система.
# Никогда не зашивай хексы в .tscn или .gd напрямую — только через эти константы.
# Это даёт переключение в Prologue mode одним override'ом.
#
# Источник истины: design/design-system/colors_and_type.css. Если CSS обновится,
# переноси построчно (читать в HANDOFF §2.1).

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

# --- Era tints — wash на era-transition + точка на era-bar ---
# Расширяй по мере добавления эпох (сейчас 3, в дизайне до 15).
const ERA_TINTS := {
	"era_dawn":  Color("#C9874A"),
	"era_8bit":  Color("#E53D3D"),
	"era_16bit": Color("#C645B8"),
	# Future: era_cd, era_3d, era_online, era_hd, era_mobile, era_streaming, era_vr, era_modern.
}


# --- Mapping helpers ---

# Stage → цвет. ЭТО ДОЛЖНО СОВПАДАТЬ с порядком фокус-ползунков в UI.
func for_stage(stage: String) -> Color:
	match stage:
		"design": return BLUE
		"code":   return VIOLET
		"art":    return ORANGE
		"sound":  return LIME
		_:        return INK


# Stage → второй (тёмный) цвет для gradient'а progress fill.
func for_stage_dark(stage: String) -> Color:
	match stage:
		"design": return BLUE_2
		"code":   return VIOLET_2
		"art":    return ORANGE_2
		"sound":  return LIME_2
		_:        return INK_2


# Era → цвет точки на era-bar и wash на era-transition.
func for_era(era_id: String) -> Color:
	return ERA_TINTS.get(era_id, MUSTARD)


# Rating → акцент по диапазону. Используется shelf-миниатюрами,
# release modal-ом, любыми pill'ами рейтинга. P5 §«Передача Внуку».
#   >= 75 → LIME (зелёное «хорошо»)
#   50-74 → MUSTARD (жёлтое «средне»)
#   <  50 → MAGENTA (красное «слабо»)
func for_rating(rating: int) -> Color:
	if rating >= 75:
		return LIME
	if rating >= 50:
		return MUSTARD
	return MAGENTA


# Rating → второй (тёмный) цвет — для border/текста rating box'а.
func for_rating_dark(rating: int) -> Color:
	if rating >= 75:
		return LIME_2
	if rating >= 50:
		return MUSTARD_2
	return MAGENTA_2


# Rating → подложка (tint) — для bg rating box'а.
func for_rating_tint(rating: int) -> Color:
	if rating >= 75:
		return LIME_TINT
	if rating >= 50:
		return MUSTARD_TINT
	return MAGENTA_TINT


# Money / hype / fanbase / reputation / tech / rating / prestige — семантика из CSS.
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
