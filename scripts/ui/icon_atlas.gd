class_name IconAtlas
extends RefCounted

# Icon atlas helper for genre and platform icons.
# Source: art/icons/iconography.png — 1920×1080 sprite sheet.
#
# Layout (from iconography.html source):
#   Genres block: origin (70, 150), icons at x = ox + 150 + style*92, y = oy + 22 + genre_row*72
#   Platforms block: origin (1010, 150), same formula
#   Icon render size: 60×60 px
#
# Era style mapping:
#   STYLE_ZARYA  (0) — pixel-mono phosphor, dawn/8bit/16bit eras
#   STYLE_MODERN (1) — flat-vector, cd/online/modern eras
#   STYLE_FUTURE (2) — holo-glow, future era
#
# Usage:
#   var tex := IconAtlas.icon_for_genre("rpg", IconAtlas.STYLE_MODERN)
#   texture_rect.texture = tex

const SHEET_PATH: String = "res://art/icons/iconography.png"

# Genre order matches iconography.html GENRES array.
const GENRE_ORDER: Array[String] = [
	"rpg", "shooter", "strategy", "puzzle",
	"sports", "racing", "platformer", "adventure"
]

# Platform order matches iconography.html PLATS array.
const PLATFORM_ORDER: Array[String] = [
	"pc", "console", "handheld", "mobile", "arcade", "vr"
]

const STYLE_ZARYA: int  = 0    # pixel-mono phosphor — era_dawn / era_8bit / era_16bit
const STYLE_MODERN: int = 1    # flat-vector         — era_cd / era_online / era_modern / era_3d / era_hd
const STYLE_FUTURE: int = 2    # holo-glow           — era_future

# Sheet pixel dimensions (verified: 1920×1080).
const SHEET_W: int = 1920
const SHEET_H: int = 1080

# Icon geometry derived from iconography.html render logic.
# Genres block top-left origin.
const GENRES_OX: int = 70
const GENRES_OY: int = 150

# Platforms block top-left origin.
const PLATS_OX: int = 1010
const PLATS_OY: int = 150

# Cell layout: icon at (ox + 150 + style*92, oy + 22 + row*72), size 60×60.
const LABEL_OFFSET_X: int = 150   # px before first icon column
const STYLE_STRIDE_X: int = 92    # px between style columns
const ROW_STRIDE_Y: int   = 72    # px between icon rows
const ICON_Y_PAD: int     = 22    # py from block oy to first icon row top
const ICON_SIZE: int      = 60    # icon render width and height

static var _sheet: Texture2D = null


static func _ensure_sheet() -> Texture2D:
	if _sheet == null:
		_sheet = load(SHEET_PATH)
	return _sheet


# Returns the era-appropriate style constant for a given era_id.
static func style_for_era(era_id: String) -> int:
	match era_id:
		"era_dawn", "era_8bit", "era_16bit":
			return STYLE_ZARYA
		"era_future":
			return STYLE_FUTURE
		_:
			# era_3d, era_cd, era_online, era_modern, era_hd → flat modern
			return STYLE_MODERN


# Returns an AtlasTexture for the given genre_id and style.
# Returns null if genre_id is not in GENRE_ORDER or sheet fails to load.
static func icon_for_genre(genre_id: String, style: int = STYLE_MODERN) -> AtlasTexture:
	var sheet: Texture2D = _ensure_sheet()
	if sheet == null:
		return null
	var row: int = GENRE_ORDER.find(genre_id)
	if row < 0:
		return null
	var style_clamped: int = clampi(style, 0, 2)
	var px: float = float(GENRES_OX + LABEL_OFFSET_X + style_clamped * STYLE_STRIDE_X)
	var py: float = float(GENRES_OY + ICON_Y_PAD + row * ROW_STRIDE_Y)
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = Rect2(px, py, float(ICON_SIZE), float(ICON_SIZE))
	return atlas


# Returns an AtlasTexture for the given platform_id and style.
# Returns null if platform_id is not in PLATFORM_ORDER or sheet fails to load.
static func icon_for_platform(platform_id: String, style: int = STYLE_MODERN) -> AtlasTexture:
	var sheet: Texture2D = _ensure_sheet()
	if sheet == null:
		return null
	var row: int = PLATFORM_ORDER.find(platform_id)
	if row < 0:
		return null
	var style_clamped: int = clampi(style, 0, 2)
	var px: float = float(PLATS_OX + LABEL_OFFSET_X + style_clamped * STYLE_STRIDE_X)
	var py: float = float(PLATS_OY + ICON_Y_PAD + row * ROW_STRIDE_Y)
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = Rect2(px, py, float(ICON_SIZE), float(ICON_SIZE))
	return atlas


# Returns an AtlasTexture for a platform icon using a console_id string.
# Maps known console aliases to canonical platform categories.
static func icon_for_console(console_id: String, style: int = STYLE_MODERN) -> AtlasTexture:
	var platform_id: String = _console_to_platform(console_id)
	return icon_for_platform(platform_id, style)


static func _console_to_platform(console_id: String) -> String:
	match console_id:
		"atari_2600", "nes", "snes", "ps1", "ps2", "ps3", "ps4", "ps5", \
		"xbox", "xbox360", "xboxone":
			return "console"
		"gameboy", "gameboy_color", "gba", "ds", "3ds", "psp", "vita":
			return "handheld"
		"iphone", "android":
			return "mobile"
		"arcade_cabinet":
			return "arcade"
		"vr_headset", "oculus", "index":
			return "vr"
		_:
			# home_pc, any unknown → pc
			return "pc"
