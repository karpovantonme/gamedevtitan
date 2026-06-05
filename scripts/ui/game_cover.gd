class_name GameCover
extends Control

# Procedural game box art. One Control with _draw — no child nodes (node
# discipline).
# Cover composition:
#   • background tinted by theme (fixed palette, see _color_for_theme),
#   • genre strip — genre colour,
#   • central motif — simple draw_* primitives keyed off theme,
#   • era styling — frame, plaque, attitude stripe,
#   • title — auto-truncated under the motif.
#
# Era styles:
#   era_dawn  (1972-1982) — pixel-blocky Atari "wood panel": thick INK frame,
#       brown wood title plaque, 2-3 colours max, no gradients.
#   era_8bit  (1983-1990) — NES "seal of quality": gold strip on top, vivid
#       saturated bg, thin INK frame, mustard tag.
#   era_16bit (1989-1995) — gradient + diagonal attitude stripe, drop shadow
#       on the motif. '90s box art.
#
# Size comes from Control.size. Default 96x128 (3:4 box art). Readable down to
# about 32x42 (motif + two strips + frame).
#
# Usage:
#   var cover := GameCover.new()
#   cover.size = Vector2(96, 128)
#   cover.populate("Космокурьер", "adventure", "sci_fi", "home_pc")
#   parent.add_child(cover)

const DEFAULT_W: float = 96.0
const DEFAULT_H: float = 128.0

# Cover-set wiring (153 PNG = 9 skin keys × 17 indices, but only 7 are used —
# game eras are 7 and there is no `era_3d` / mobile era at the game-data layer).
# Game-era → cover-skin key map. Matches the era-skin pairing used elsewhere
# in the project. era_online maps to the mobile skin (kickoff note: "online
# swallows mobile" — and the v2 mobile pool is the cleanest set for that
# slot). The `3d` skin folder stays out of rotation.
const ERA_TO_SKIN_KEY: Dictionary = {
	"era_dawn":   "dawn",
	"era_8bit":   "bit",
	"era_16bit":  "16bit",
	"era_cd":     "cd",
	"era_online": "mobile",
	"era_modern": "streaming",
	"era_future": "future",
}

# Pool size per skin key — every era folder ships indices 01..17.
const COVERS_PER_ERA: int = 17

# Skin-key → array of 1-based indices considered clean enough to ship.
# PO audit (2026-06-03) found ~80% of the 153 covers broken (Pollinations
# IMAGE API errors) or carrying third-party logos (Nintendo on bit, real
# PlayStation on cd). New strategy: opt-in whitelist instead of blacklist.
# Eras absent from this map fall through to legacy templates / placeholder.
# Whitelist grows as clean regenerations land under the same filenames.
#
# v2 batch (2026-06-06): 14 dawn + 10 cd + 10 mobile clean covers added at
# indices 18+. cd v2 still carries real PlayStation/ESRB marks — fine for
# personal playtest, must be swapped before public release.
const CLEAN_WHITELIST: Dictionary = {
	"dawn":   [1, 2, 3, 4, 5, 6, 7, 8, 9, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31],
	"cd":     [18, 19, 20, 21, 22, 23, 24, 25, 26, 27],
	"mobile": [18, 19, 20, 21, 22, 23, 24, 25, 26, 27],
}

# Legacy template paths kept as a safety net: per-era headless tests and a
# handful of older callers may still rely on the original template%d names.
# If both the new cover and the legacy template fail to load, the procedural
# _draw fallback kicks in (paper placeholder).
const LEGACY_TEMPLATES: Dictionary = {
	"era_dawn":   "res://assets/generated/covers/cover_era1_template%d.png",
	"era_8bit":   "res://assets/generated/covers/cover_era2_template%d.png",
	"era_16bit":  "res://assets/generated/covers/cover_era3_template%d.png",
	"era_cd":     "res://assets/generated/evolution/covers/cover_era4_template%d.png",
	"era_online": "res://assets/generated/evolution/covers/cover_era5_template%d.png",
	"era_modern": "res://assets/generated/evolution/covers/cover_era6_template%d.png",
}
const LEGACY_TEMPLATE_POOL: int = 5

# Fixed genre palette — one colour per genre.
const GENRE_COLORS: Dictionary = {
	"action":     Color("#E0612A"),  # ORANGE — действие
	"rpg":        Color("#7B4FE5"),  # VIOLET — фентезийный
	"strategy":   Color("#1E54B0"),  # BLUE_2 — тактика
	"puzzle":     Color("#E5A93B"),  # MUSTARD — головоломка
	"simulation": Color("#95B226"),  # LIME_2 — жизнь/процесс
	"racing":     Color("#C6225F"),  # MAGENTA_2 — скорость
	"sports":     Color("#2A6FDB"),  # BLUE — командное
	"shooter":    Color("#B7461A"),  # ORANGE_2 — огневая мощь
	"adventure":  Color("#BCD942"),  # LIME — путешествие
	"platformer": Color("#E53D7E"),  # MAGENTA — прыжок
}

# Fixed theme palette — theme drives the bg colour the motif sits on.
const THEME_COLORS: Dictionary = {
	"sci_fi":          Color("#1E2638"),  # тёмно-космический синий
	"fantasy":         Color("#2A1B3D"),  # глубокий фиолет
	"military":        Color("#3A3324"),  # хаки-оливковый
	"business":        Color("#1F2A36"),  # деловой графит
	"sports":          Color("#1A4F2B"),  # травяной зелёный
	"mystery":         Color("#241A2E"),  # сумеречный пурпурный
	"historical":      Color("#3D2A1A"),  # пергаментный коричневый
	"dystopia":        Color("#2B2A2E"),  # серый бетон
	"post_apocalypse": Color("#3A2A1E"),  # ржавая земля
	"fairytale":       Color("#3E2D5B"),  # сказочный лиловый
}

# Era config: frame width, plaque kind, title style.
const ERA_STYLES: Dictionary = {
	"era_dawn":  {"border": 3.0, "shield": "wood",   "tag": false, "shadow": false},
	"era_8bit":  {"border": 1.5, "shield": "gold",   "tag": true,  "shadow": false},
	"era_16bit": {"border": 1.0, "shield": "none",   "tag": false, "shadow": true, "stripe": true},
}

var title: String = ""
var genre_id: String = ""
var theme_id: String = ""
var console_id: String = ""
var era_id: String = ""
var _seed: int = 0
var _rng := RandomNumberGenerator.new()
# PNG cover asset, loaded in populate() via get_box_art_path().
# null means the procedural _draw fallback runs.
var _box_art_texture: Texture2D = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if size == Vector2.ZERO:
		custom_minimum_size = Vector2(DEFAULT_W, DEFAULT_H)
		size = Vector2(DEFAULT_W, DEFAULT_H)


# Resolve the box-art path for a project, preferring the real cover_<era>_NN
# set and falling back to the legacy template%d files. The chosen index is
# deterministic in the project identity (title+genre+theme) — the same game
# always renders with the same cover. Dirty indices (legal flags raised by PO)
# are skipped and the next clean slot is used instead.
#
# Backward-compatible signature: keeps the (genre, theme, console) shape that
# other callers already use, then layers the title on top via populate() so
# the hash is rich enough to give a stable per-project pick.
func get_box_art_path(p_genre: String, p_theme: String, p_console: String) -> String:
	var candidates: PackedStringArray = _box_art_candidates(p_genre, p_theme, p_console, "")
	if candidates.is_empty():
		return ""
	return candidates[0]


# Build the ordered list of candidate paths. First entry is the deterministic
# pick from the cover_<era>_NN set (skipping dirty indices). Following entries
# are the legacy template%d files as a safety net. populate() walks this list
# and stops at the first one that ResourceLoader can actually load.
func _box_art_candidates(p_genre: String, p_theme: String, p_console: String, p_title: String) -> PackedStringArray:
	var console_data: Dictionary = ContentLoader.get_console(p_console)
	var c_era_id: String = String(console_data.get("era_id", "era_dawn"))
	var out: PackedStringArray = []

	# Primary: new cover_<skin>_NN.png set.
	var skin_key: String = String(ERA_TO_SKIN_KEY.get(c_era_id, ""))
	if skin_key != "":
		var idx: int = _pick_clean_index(skin_key, p_title, p_genre, p_theme)
		if idx > 0:
			out.append("res://assets/generated/covers/cover_%s_%02d.png" % [skin_key, idx])

	# Safety net: legacy template%d files for the same era. Only useful if the
	# new set is missing on disk (e.g. asset regeneration in flight); the index
	# is recomputed in the 1..5 range to stay within the old pool size.
	if LEGACY_TEMPLATES.has(c_era_id):
		var legacy_idx: int = (_project_hash(p_title, p_genre, p_theme) % LEGACY_TEMPLATE_POOL) + 1
		out.append(String(LEGACY_TEMPLATES[c_era_id]) % legacy_idx)

	return out


# Deterministic hash of project identity. Console id is intentionally omitted:
# the same project re-released on a different console of the same era keeps
# its cover.
func _project_hash(p_title: String, p_genre: String, p_theme: String) -> int:
	return absi(hash("%s|%s|%s" % [p_title, p_genre, p_theme]))


# Pick a deterministic index from the era's whitelist. Returns 0 when the
# skin key has no whitelist entry (era pool not cleared yet) or the list is
# empty — caller falls through to legacy template / procedural placeholder.
func _pick_clean_index(skin_key: String, p_title: String, p_genre: String, p_theme: String) -> int:
	var whitelist_v: Variant = CLEAN_WHITELIST.get(skin_key, null)
	if whitelist_v == null:
		return 0
	var whitelist: Array = whitelist_v as Array
	if whitelist.is_empty():
		return 0
	var slot: int = _project_hash(p_title, p_genre, p_theme) % whitelist.size()
	return int(whitelist[slot])


# Single entry point. era_id is derived from console_id via ContentLoader.
func populate(p_title: String, p_genre: String, p_theme: String, p_console: String) -> void:
	title = p_title
	genre_id = p_genre
	theme_id = p_theme
	console_id = p_console
	# era_id from console.era_id (see consoles.json).
	var console_data: Dictionary = ContentLoader.get_console(p_console)
	era_id = String(console_data.get("era_id", ""))
	# Deterministic seed — same project must render identically on every
	# redraw, otherwise the motif would "twitch".
	_seed = abs(hash("%s|%s|%s|%s" % [p_title, p_genre, p_theme, p_console]))
	_rng.seed = _seed
	# Walk the candidate list (new cover_<era>_NN first, legacy template%d
	# second). The first path that resolves wins; if every one is missing the
	# procedural paper fallback in _draw() takes over.
	_box_art_texture = null
	var candidates: PackedStringArray = _box_art_candidates(p_genre, p_theme, p_console, p_title)
	for art_path in candidates:
		if ResourceLoader.exists(art_path):
			_box_art_texture = ResourceLoader.load(art_path, "Texture2D") as Texture2D
			if _box_art_texture != null:
				break
	queue_redraw()


# --- Draw -------------------------------------------------------------------

func _draw() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	var rect := Rect2(Vector2.ZERO, size)
	var era_style: Dictionary = ERA_STYLES.get(era_id, ERA_STYLES["era_8bit"])

	# PNG path: asset present — render PNG plus title overlay.
	if _box_art_texture != null:
		draw_texture_rect(_box_art_texture, rect, false)
		_draw_title_block(rect, era_style)
		# Thin INK frame over the PNG (keeps the era styling consistent).
		var border_w: float = float(era_style.get("border", 1.5))
		draw_rect(rect, Colors.INK, false, border_w)
		return

	# Procedural fallback when there is no PNG.
	var bg_color: Color = _color_for_theme(theme_id)
	var genre_color: Color = _color_for_genre(genre_id)

	# 1. Background.
	draw_rect(rect, bg_color, true)

	# 2. Era stripe (16bit gets the diagonal attitude stripe).
	if bool(era_style.get("stripe", false)):
		_draw_diagonal_stripe(rect, genre_color)

	# 3. Top plaque (gold seal for 8bit, wood plaque for dawn).
	var top_inset: float = 0.0
	var shield_kind: String = String(era_style.get("shield", "none"))
	if shield_kind == "gold":
		top_inset = _draw_gold_seal(rect)
	elif shield_kind == "wood":
		top_inset = _draw_wood_plaque(rect)

	# 4. Theme motif in the central zone.
	var motif_rect := Rect2(
		rect.position + Vector2(rect.size.x * 0.18, top_inset + rect.size.y * 0.10),
		Vector2(rect.size.x * 0.64, rect.size.y * 0.50)
	)
	# 16bit drop shadow on the motif.
	if bool(era_style.get("shadow", false)):
		var shadow_rect := motif_rect
		shadow_rect.position += Vector2(2, 2)
		_draw_motif_for_theme(theme_id, shadow_rect, Color(0, 0, 0, 0.35))
	_draw_motif_for_theme(theme_id, motif_rect, _ink_for_theme(theme_id))

	# 5. Bottom genre strip.
	var strip_h: float = max(6.0, rect.size.y * 0.08)
	var strip_rect := Rect2(
		rect.position + Vector2(0, rect.size.y - strip_h - rect.size.y * 0.18),
		Vector2(rect.size.x, strip_h)
	)
	draw_rect(strip_rect, genre_color, true)

	# 6. Title block at the bottom.
	_draw_title_block(rect, era_style)

	# 7. Era frame on top of everything.
	var border_w: float = float(era_style.get("border", 1.5))
	draw_rect(rect, Colors.INK, false, border_w)


# --- Theme motifs -----------------------------------------------------------

# Theme motifs (10 themes + a fallback geometric shape picked by seed).
# Each is a simple draw_* primitive — no assets, no glyph fonts.
func _draw_motif_for_theme(p_theme: String, r: Rect2, color: Color) -> void:
	var center: Vector2 = r.position + r.size * 0.5
	var unit: float = min(r.size.x, r.size.y)
	match p_theme:
		"sci_fi":
			_draw_motif_sci_fi(center, unit, color)
		"fantasy":
			_draw_motif_fantasy(center, unit, color)
		"military":
			_draw_motif_military(center, unit, color)
		"business":
			_draw_motif_business(center, unit, color)
		"sports":
			_draw_motif_sports(center, unit, color)
		"mystery":
			_draw_motif_mystery(center, unit, color)
		"historical":
			_draw_motif_historical(center, unit, color)
		"dystopia":
			_draw_motif_dystopia(center, unit, color)
		"post_apocalypse":
			_draw_motif_post_apocalypse(center, unit, color)
		"fairytale":
			_draw_motif_fairytale(center, unit, color)
		_:
			_draw_motif_fallback(center, unit, color)


# Sci-Fi: rocket — capsule body, wings, exhaust dots.
func _draw_motif_sci_fi(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# Тело ракеты — вертикальный capsule (прямоугольник + полукруг).
	var body_w: float = u * 0.30
	var body_h: float = u * 1.00
	var body_top: Vector2 = center + Vector2(0, -body_h * 0.45)
	draw_rect(Rect2(body_top - Vector2(body_w * 0.5, 0), Vector2(body_w, body_h)), color, true)
	# Нос — треугольник сверху.
	draw_colored_polygon([
		body_top + Vector2(-body_w * 0.5, 0),
		body_top + Vector2(body_w * 0.5, 0),
		body_top + Vector2(0, -u * 0.35),
	], color)
	# Крылья — две диагональные плашки.
	var wing_base: Vector2 = body_top + Vector2(0, body_h * 0.85)
	draw_colored_polygon([
		wing_base + Vector2(-body_w * 0.5, 0),
		wing_base + Vector2(-u * 0.55, u * 0.25),
		wing_base + Vector2(-body_w * 0.5, u * 0.10),
	], color)
	draw_colored_polygon([
		wing_base + Vector2(body_w * 0.5, 0),
		wing_base + Vector2(u * 0.55, u * 0.25),
		wing_base + Vector2(body_w * 0.5, u * 0.10),
	], color)
	# Звёзды-точки на фоне (если место есть).
	var stars: int = 5
	for i in stars:
		var offset := Vector2(
			_rng.randf_range(-unit * 0.45, unit * 0.45),
			_rng.randf_range(-unit * 0.40, unit * 0.40),
		)
		# Только за пределами тела.
		if absf(offset.x) < body_w * 0.7 and absf(offset.y) < body_h * 0.6:
			continue
		draw_circle(center + offset, max(1.0, unit * 0.015), color)


# Fantasy: sword — hilt, blade, crossguard.
func _draw_motif_fantasy(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# Лезвие — длинный треугольник вверх.
	draw_colored_polygon([
		center + Vector2(-u * 0.12, -u * 0.15),
		center + Vector2(u * 0.12, -u * 0.15),
		center + Vector2(0, -u * 1.15),
	], color)
	# Крестовина — горизонтальная полоса.
	draw_rect(Rect2(center + Vector2(-u * 0.55, -u * 0.15), Vector2(u * 1.1, u * 0.18)), color, true)
	# Рукоять — узкий вертикальный прямоугольник.
	draw_rect(Rect2(center + Vector2(-u * 0.10, u * 0.03), Vector2(u * 0.20, u * 0.55)), color, true)
	# Навершие — круг.
	draw_circle(center + Vector2(0, u * 0.70), u * 0.18, color)


# Military: simplified tank silhouette — body, turret, barrel.
func _draw_motif_military(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# Корпус.
	draw_rect(Rect2(center + Vector2(-u * 0.8, -u * 0.05), Vector2(u * 1.6, u * 0.45)), color, true)
	# Гусеницы — две полосы под корпусом.
	draw_rect(Rect2(center + Vector2(-u * 0.85, u * 0.40), Vector2(u * 1.7, u * 0.18)), color, true)
	# Башня — трапеция сверху.
	draw_colored_polygon([
		center + Vector2(-u * 0.40, -u * 0.05),
		center + Vector2(-u * 0.30, -u * 0.45),
		center + Vector2(u * 0.30, -u * 0.45),
		center + Vector2(u * 0.40, -u * 0.05),
	], color)
	# Дуло — узкий прямоугольник вправо.
	draw_rect(Rect2(center + Vector2(u * 0.30, -u * 0.30), Vector2(u * 0.95, u * 0.10)), color, true)


# Business: rising chart with axis.
func _draw_motif_business(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# Ось снизу + слева.
	var origin: Vector2 = center + Vector2(-u * 0.9, u * 0.7)
	draw_line(origin, origin + Vector2(u * 1.8, 0), color, max(1.0, unit * 0.02))
	draw_line(origin, origin + Vector2(0, -u * 1.4), color, max(1.0, unit * 0.02))
	# Линия графика — 5 точек ломаной.
	var points: Array[Vector2] = [
		origin + Vector2(u * 0.10, -u * 0.30),
		origin + Vector2(u * 0.50, -u * 0.70),
		origin + Vector2(u * 0.85, -u * 0.50),
		origin + Vector2(u * 1.20, -u * 1.10),
		origin + Vector2(u * 1.65, -u * 0.85),
	]
	for i in points.size() - 1:
		draw_line(points[i], points[i + 1], color, max(1.5, unit * 0.025))
	# Стрелка вверх в последней точке.
	var tip: Vector2 = points[points.size() - 1]
	draw_colored_polygon([
		tip + Vector2(-u * 0.10, u * 0.10),
		tip + Vector2(u * 0.10, u * 0.10),
		tip + Vector2(0, -u * 0.15),
	], color)


# Sports: ball — circle with curved seams.
func _draw_motif_sports(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# Большой круг.
	draw_circle(center, u * 0.85, color)
	# Контурная «вентиляция» — три тёмные дуги-сегмента.
	# Имитируем через arc'и контрастного цвета (взять INK всегда читается).
	var dark: Color = Colors.INK if color.get_luminance() > 0.4 else Colors.PAPER
	# Центральная вертикальная.
	draw_line(center + Vector2(0, -u * 0.85), center + Vector2(0, u * 0.85), dark, max(1.0, unit * 0.018))
	# Боковые дуги (через draw_polyline arc-апроксимация — 5 точек на полудугу).
	var seg_l: PackedVector2Array = []
	var seg_r: PackedVector2Array = []
	var steps: int = 6
	for i in steps + 1:
		var t: float = float(i) / float(steps)
		var angle: float = lerp(-PI * 0.5, PI * 0.5, t)
		# Эллиптические дуги — узкие, имитируют верхнюю/нижнюю шнуровку.
		var p_l: Vector2 = center + Vector2(-u * 0.55 + cos(angle) * u * 0.25, sin(angle) * u * 0.85)
		var p_r: Vector2 = center + Vector2(u * 0.55 + cos(PI - angle) * u * 0.25, sin(angle) * u * 0.85)
		seg_l.append(p_l)
		seg_r.append(p_r)
	draw_polyline(seg_l, dark, max(1.0, unit * 0.018))
	draw_polyline(seg_r, dark, max(1.0, unit * 0.018))


# Mystery: thick angular question mark from primitives.
func _draw_motif_mystery(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	var stroke_w: float = max(2.0, unit * 0.05)
	# Верхняя кривая — имитируем 7-сегментным polyline.
	var pts: PackedVector2Array = [
		center + Vector2(-u * 0.45, -u * 0.55),
		center + Vector2(-u * 0.20, -u * 0.95),
		center + Vector2(u * 0.30, -u * 0.95),
		center + Vector2(u * 0.55, -u * 0.55),
		center + Vector2(u * 0.30, -u * 0.20),
		center + Vector2(u * 0.05, -u * 0.05),
		center + Vector2(u * 0.05, u * 0.30),
	]
	draw_polyline(pts, color, stroke_w)
	# Точка под знаком.
	draw_circle(center + Vector2(u * 0.05, u * 0.65), stroke_w * 0.85, color)


# Historical: column — base, shaft, capital.
func _draw_motif_historical(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# База — широкий низкий прямоугольник.
	draw_rect(Rect2(center + Vector2(-u * 0.55, u * 0.55), Vector2(u * 1.10, u * 0.20)), color, true)
	# Ствол — узкий вертикальный с тонкими canelures (линии).
	draw_rect(Rect2(center + Vector2(-u * 0.35, -u * 0.65), Vector2(u * 0.70, u * 1.20)), color, true)
	# Канелюры (3 вертикальные тонкие тёмные линии).
	var dark: Color = Colors.INK if color.get_luminance() > 0.4 else Colors.PAPER
	for i in 3:
		var x: float = -u * 0.20 + float(i) * u * 0.20
		draw_line(center + Vector2(x, -u * 0.60), center + Vector2(x, u * 0.50), dark, max(1.0, unit * 0.012))
	# Капитель — широкая шапка.
	draw_rect(Rect2(center + Vector2(-u * 0.55, -u * 0.85), Vector2(u * 1.10, u * 0.20)), color, true)


# Dystopia: tower with antenna — body, antenna, window grid.
func _draw_motif_dystopia(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# Корпус-башня.
	draw_rect(Rect2(center + Vector2(-u * 0.35, -u * 0.50), Vector2(u * 0.70, u * 1.30)), color, true)
	# Антенна вверх.
	draw_rect(Rect2(center + Vector2(-u * 0.04, -u * 1.05), Vector2(u * 0.08, u * 0.55)), color, true)
	# Точки окон (рисуем темнее на корпусе, 3 ряда × 3 окна).
	var dark: Color = Colors.INK if color.get_luminance() > 0.4 else Colors.PAPER
	for row in 4:
		for col in 3:
			var px: float = -u * 0.22 + float(col) * u * 0.22
			var py: float = -u * 0.30 + float(row) * u * 0.30
			draw_rect(Rect2(center + Vector2(px - u * 0.04, py - u * 0.04), Vector2(u * 0.08, u * 0.08)), dark, true)


# Post-apocalypse: cracked planet — big circle, fissure line, two shards.
func _draw_motif_post_apocalypse(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# Полу-круг (главная часть планеты).
	draw_circle(center, u * 0.80, color)
	# Трещина-линия зигзагом сверху-вниз (контраст INK/PAPER).
	var dark: Color = Colors.INK if color.get_luminance() > 0.4 else Colors.PAPER
	var crack: PackedVector2Array = [
		center + Vector2(-u * 0.50, -u * 0.65),
		center + Vector2(-u * 0.20, -u * 0.30),
		center + Vector2(-u * 0.35, u * 0.05),
		center + Vector2(-u * 0.10, u * 0.30),
		center + Vector2(-u * 0.25, u * 0.65),
	]
	draw_polyline(crack, dark, max(2.0, unit * 0.04))
	# 2 малых осколка-треугольника снаружи планеты.
	draw_colored_polygon([
		center + Vector2(u * 0.85, -u * 0.55),
		center + Vector2(u * 1.05, -u * 0.40),
		center + Vector2(u * 0.95, -u * 0.30),
	], color)
	draw_colored_polygon([
		center + Vector2(-u * 0.85, u * 0.55),
		center + Vector2(-u * 1.05, u * 0.65),
		center + Vector2(-u * 0.90, u * 0.75),
	], color)


# Fairytale: crown — five spikes, band, three pearls.
func _draw_motif_fairytale(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	# Лента — широкий низкий прямоугольник.
	draw_rect(Rect2(center + Vector2(-u * 0.75, u * 0.05), Vector2(u * 1.50, u * 0.30)), color, true)
	# 5 зубцов — треугольники сверху ленты.
	var spike_x: Array[float] = [-0.60, -0.30, 0.00, 0.30, 0.60]
	var spike_h: Array[float] = [0.45, 0.65, 0.85, 0.65, 0.45]
	for i in spike_x.size():
		var bx: float = spike_x[i] * u
		var bh: float = spike_h[i] * u
		draw_colored_polygon([
			center + Vector2(bx - u * 0.15, u * 0.05),
			center + Vector2(bx + u * 0.15, u * 0.05),
			center + Vector2(bx, -bh),
		], color)
	# 3 жемчужины на ленте.
	for i in 3:
		var jx: float = -u * 0.50 + float(i) * u * 0.50
		draw_circle(center + Vector2(jx, u * 0.20), u * 0.08, Colors.PAPER_2)


# Fallback — deterministic geometric motif chosen by seed:
# concentric circles, rotated square, or triangle.
func _draw_motif_fallback(center: Vector2, unit: float, color: Color) -> void:
	var u: float = unit * 0.4
	var pick: int = _rng.randi() % 3
	match pick:
		0:
			# Три концентрических круга.
			draw_circle(center, u * 0.80, color)
			draw_circle(center, u * 0.55, _color_for_theme(theme_id))
			draw_circle(center, u * 0.30, color)
		1:
			# Повёрнутый квадрат (ромб).
			draw_colored_polygon([
				center + Vector2(0, -u * 0.85),
				center + Vector2(u * 0.85, 0),
				center + Vector2(0, u * 0.85),
				center + Vector2(-u * 0.85, 0),
			], color)
		_:
			# Большой треугольник.
			draw_colored_polygon([
				center + Vector2(0, -u * 0.85),
				center + Vector2(u * 0.80, u * 0.55),
				center + Vector2(-u * 0.80, u * 0.55),
			], color)


# --- Era styling ------------------------------------------------------------

# Gold "seal of quality" — narrow mustard band across the top.
# Returns the height it occupies (used as top_inset for the motif).
func _draw_gold_seal(rect: Rect2) -> float:
	var h: float = max(8.0, rect.size.y * 0.10)
	var seal_rect := Rect2(rect.position, Vector2(rect.size.x, h))
	draw_rect(seal_rect, Colors.MUSTARD_2, true)
	# Тонкая INK-линия снизу — визуальный разрез шильдика и поля.
	draw_line(rect.position + Vector2(0, h), rect.position + Vector2(rect.size.x, h), Colors.INK, 1.0)
	# Маленький круг-печать (имитация «знака качества»).
	var seal_x: float = rect.position.x + rect.size.x * 0.85
	var seal_y: float = rect.position.y + h * 0.5
	draw_circle(Vector2(seal_x, seal_y), h * 0.30, Colors.PAPER_2)
	draw_arc(Vector2(seal_x, seal_y), h * 0.30, 0, TAU, 20, Colors.INK, 1.0)
	return h


# Atari wood plaque — wide warm-wood band across the top.
func _draw_wood_plaque(rect: Rect2) -> float:
	var h: float = max(10.0, rect.size.y * 0.12)
	var wood_color := Color("#8C5A2E")  # warm wood brown
	var plaque_rect := Rect2(rect.position, Vector2(rect.size.x, h))
	draw_rect(plaque_rect, wood_color, true)
	# 3 тёмные линии текстуры дерева.
	for i in 3:
		var y: float = rect.position.y + h * (0.25 + float(i) * 0.25)
		draw_line(
			Vector2(rect.position.x, y),
			Vector2(rect.position.x + rect.size.x, y),
			Color("#5A3819"),
			max(0.5, h * 0.05)
		)
	# INK-линия отделяет шильдик.
	draw_line(rect.position + Vector2(0, h), rect.position + Vector2(rect.size.x, h), Colors.INK, 1.5)
	return h


# 16bit diagonal "attitude" stripe — '90s box-art tilt.
func _draw_diagonal_stripe(rect: Rect2, color: Color) -> void:
	# Полоса проходит через ⅓ высоты с наклоном вниз слева направо.
	var top_left: Vector2 = rect.position + Vector2(rect.size.x * 0.05, rect.size.y * 0.32)
	var top_right: Vector2 = rect.position + Vector2(rect.size.x, rect.size.y * 0.18)
	var thickness: float = rect.size.y * 0.05
	draw_colored_polygon([
		top_left,
		top_right,
		top_right + Vector2(0, thickness),
		top_left + Vector2(0, thickness),
	], color)


# --- Title block ------------------------------------------------------------

# Bottom title band. Era modulates: dawn -> wood plaque, 8bit -> paper-2 with
# mustard tag, 16bit -> paper-2 with drop shadow.
func _draw_title_block(rect: Rect2, era_style: Dictionary) -> void:
	if title.is_empty():
		return
	var band_h: float = max(14.0, rect.size.y * 0.16)
	var band_rect := Rect2(
		rect.position + Vector2(0, rect.size.y - band_h),
		Vector2(rect.size.x, band_h)
	)
	# Фон подписи — paper-2.
	draw_rect(band_rect, Colors.PAPER_2, true)
	# Mustard tag-полоса для 8-bit над band'ом.
	if bool(era_style.get("tag", false)):
		draw_rect(
			Rect2(band_rect.position + Vector2(0, -2.0), Vector2(rect.size.x, 2.0)),
			Colors.MUSTARD,
			true
		)
	# Drop-shadow для 16-bit под band'ом.
	if bool(era_style.get("shadow", false)):
		draw_rect(
			Rect2(band_rect.position + Vector2(2, 2), band_rect.size),
			Color(0, 0, 0, 0.20),
			true
		)
		# Перерисуем сам band поверх тени.
		draw_rect(band_rect, Colors.PAPER_2, true)
	# Тонкая ink-линия сверху band'а.
	draw_line(band_rect.position, band_rect.position + Vector2(rect.size.x, 0), Colors.INK, 1.0)
	# Текст — fallback font, размер ~band_h * 0.55 ограничивается шириной.
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	var font_size: int = int(clampf(band_h * 0.55, 7.0, 14.0))
	var max_w: float = rect.size.x - 8.0
	var draw_text: String = _fit_text(title, font, font_size, max_w)
	var text_size: Vector2 = font.get_string_size(draw_text, HORIZONTAL_ALIGNMENT_CENTER, max_w, font_size)
	var text_pos: Vector2 = band_rect.position + Vector2(
		(band_rect.size.x - text_size.x) * 0.5,
		(band_rect.size.y + text_size.y) * 0.5 - 2.0
	)
	draw_string(font, text_pos, draw_text, HORIZONTAL_ALIGNMENT_CENTER, max_w, font_size, Colors.INK)


# Fit text to width — truncate with an ellipsis when it overflows.
func _fit_text(text: String, font: Font, font_size: int, max_w: float) -> String:
	var size_full: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	if size_full.x <= max_w:
		return text
	# Greedy shrink from the end, append "…".
	var cut: String = text
	while cut.length() > 1:
		cut = cut.substr(0, cut.length() - 1)
		var probe: String = cut + "…"
		var sz: Vector2 = font.get_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		if sz.x <= max_w:
			return probe
	return "…"


# --- Color helpers ----------------------------------------------------------

func _color_for_genre(p_genre: String) -> Color:
	return GENRE_COLORS.get(p_genre, Colors.INK_SOFT)


func _color_for_theme(p_theme: String) -> Color:
	return THEME_COLORS.get(p_theme, Color("#2A2018"))


# Ink colour for the motif — light/dark depending on bg luminance.
# Dark bg (< 0.45) gets PAPER_2; lighter bg gets INK_2.
func _ink_for_theme(p_theme: String) -> Color:
	var bg: Color = _color_for_theme(p_theme)
	if bg.get_luminance() < 0.45:
		return Colors.PAPER_2
	return Colors.INK_2
