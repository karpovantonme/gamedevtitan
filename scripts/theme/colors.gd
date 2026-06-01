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

# --- Finale palette — «сумерки эпохи», фиолетово-серый ----------------------
# Default (партия по совестливому пути): лавандово-белый ink, фиолетовый акцент.
# Пролог = «гараж 1982», финал = «студия 30 лет спустя», холоднее и серее.
# Использовать ТОЛЬКО через UIThemeBuilder.build_finale(branch) — не inline.
const FIN_BG        := Color("#1F1D2B")  # тёмно-фиолетово-серый (сумерки) — bg-rect
const FIN_BG_2      := Color("#36344A")  # paper card в финале
const FIN_BG_3      := Color("#56546E")  # heavy borders
const FIN_INK       := Color("#D6D2E4")  # лавандово-белый текст
const FIN_INK_2     := Color("#9C9AB0")  # soft текст
const FIN_ACCENT    := Color("#A37BC2")  # фиолетовый акцент (default ветка)

# Negative ветка — холодный синий-серый сдвиг, ещё темнее. P8 §«Задача 3».
const FIN_NEG_BG    := Color("#1A1C26")  # ещё темнее, синий уклон
const FIN_NEG_BG_2  := Color("#2E3140")
const FIN_NEG_BG_3  := Color("#4E5266")
const FIN_NEG_INK   := Color("#B8C2D0")  # холоднее кремового
const FIN_NEG_INK_2 := Color("#8E94A6")
const FIN_NEG_ACCENT := Color("#5E7BA8") # стальной синий (вместо фиолетового)

# --- Era tints — wash на era-transition + точка на era-bar ---
# Расширяй по мере добавления эпох (сейчас 3, в дизайне до 15).
# Проход 3 / Этап 3 (Внук): tints выбраны под дух эпох из `lore/epohi-i-platformy.md`.
# era_dawn — гаражный oranжево-коричневый (наследие Atari 2600 wood panel, осенний свет
#   гаражного рассвета).
# era_8bit — «возрождение и вера»: тёплый жёлто-зеленоватый mustard (золотая печать
#   «знака качества» РСН, отбившая рынок после Краха 1983).
# era_16bit — «дворовое соперничество»: бирюзово-фиолетовый (два лагеря логотипов,
#   неоновые сумерки молла; узнаваемая 90-х палитра рекламных постеров).
const ERA_TINTS := {
	"era_dawn":   Color("#C9874A"),  # garage amber — Atari wood-panel warmth
	"era_8bit":   Color("#D6B845"),  # mustard gold — NES/Famicom quality seal
	"era_16bit":  Color("#9C6DC9"),  # neon violet — SNES/Genesis mall poster dusk
	# CD/3D era (mid-90s): metallic blue + teal — 3D polygons, CD jewel case shine.
	"era_cd":     Color("#2A6FDB"),
	# Online era (2000s): broadband green — always-on buzz, green loading bars.
	"era_online": Color("#43B86A"),
	# Modern era (2010s): warm orange on near-white — flat design, iOS/Android clean.
	"era_modern": Color("#E0612A"),
	# Future era (2020s+): holographic purple — AI studios, holo-glass surfaces.
	"era_future": Color("#7B4FE5"),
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


# Проход 2 / Этап 3 (Артдир): fit-color по multiplier'у bias из themes.json
# (genre_fit) и consoles.json (genre_bias). 1.0 = нейтрально, отсутствие = 1.0.
#   >= 1.10 → LIME_2 (хорошо подходит)
#   1.0  - 1.09 → INK_FAINT (нейтрально, без бонуса)
#   <  0.95 → MUSTARD_2 (субоптимально, нет бонуса и риск)
# Magenta НЕ используем — в данных отрицательных bias'ов нет; «нет бонуса» =
# серый, не красный. Только для era-конфликта magenta уместна (но он жёстко
# фильтруется ProjectManager.start_project + EraManager.is_console_available).
func for_fit(bias: float) -> Color:
	if bias >= 1.10:
		return LIME_2
	if bias < 0.95:
		return MUSTARD_2
	return INK_FAINT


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
