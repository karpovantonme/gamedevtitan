class_name GameCover
extends Control

# Проход 7 / Этап 1 — Процедурная обложка игры (бокс-арт).
#
# Лицо каждой игры. Один Control с _draw — никаких дочерних узлов
# (дисциплина узлов из CLAUDE.md). Параметры обложки и стиль:
#   • фон зависит от ТЕМЫ (фиксированная палитра, см. _color_for_theme),
#   • жанровая лента (`stage-strip` сверху/снизу) — цвет ЖАНРА,
#   • главный мотив (символ темы) — простые draw_* примитивы,
#   • era-стиль (рамка, шрифт-плашка, attitude-полоса) — из ContentLoader,
#   • подпись — title под мотивом, авто-обрезка.
#
# Era-стили (из `lore/epohi-i-platformy.md`):
#   era_dawn  (1972-1982) — pixel-blocky, «деревянная панель» Atari 2600:
#       толстая INK-рамка, brown wood поле снизу под названием,
#       2-3 цвета максимум, без градиентов.
#   era_8bit  (1983-1990) — «знак качества» NES: золотой ярлык-шильдик
#       сверху, яркий насыщенный фон, тонкая INK-рамка, mustard tag.
#   era_16bit (1989-1995) — gradient + attitude-полоса диагональю,
#       тонкая drop-shadow на мотиве. «90-е дворовое соперничество».
#
# Размер задаётся через `size` Control. Стандарт — 96×128 (3:4 бокс-арт).
# Минимально читаемо от 32×42 (мотив + 2 ленты + рамка).
#
# Использование:
#   var cover := GameCover.new()
#   cover.size = Vector2(96, 128)
#   cover.populate("Космокурьер", "adventure", "sci_fi", "home_pc")
#   parent.add_child(cover)

const DEFAULT_W: float = 96.0
const DEFAULT_H: float = 128.0

# Фиксированная палитра жанров (стрипы и акценты).
# Решение Внука: один цвет = один жанр, узнаваемо со временем.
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

# Фиксированная палитра тем (фон обложки).
# Решение Внука: тема даёт основной цвет фона, на котором рисуется мотив.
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

# Era-конфиг: толщина рамки, наличие «шильдика», стиль подписи.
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
# PNG-ассет обложки. Загружается в populate() через get_box_art_path().
# null → процедурный _draw (fallback).
var _box_art_texture: Texture2D = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if size == Vector2.ZERO:
		custom_minimum_size = Vector2(DEFAULT_W, DEFAULT_H)
		size = Vector2(DEFAULT_W, DEFAULT_H)


# Детерминированный путь к PNG-ассету по эпохе консоли.
# Индекс шаблона: hash(genre+theme) % 5 + 1, диапазон 1..5.
# Era 1-3 → assets/generated/covers/ (исторический путь, оставлен для совместимости).
# Era 4-6 → assets/generated/evolution/covers/ (wave evolution Прохода 13).
# Fallback: cover_<genre>_<theme>.png (genre×theme комбинации).
func get_box_art_path(p_genre: String, p_theme: String, p_console: String) -> String:
	var console_data: Dictionary = ContentLoader.get_console(p_console)
	var c_era_id: String = String(console_data.get("era_id", "era_dawn"))
	var template_idx: int = (abs(hash(p_genre + p_theme)) % 5) + 1
	match c_era_id:
		"era_dawn":   return "res://assets/generated/covers/cover_era1_template%d.png" % template_idx
		"era_8bit":   return "res://assets/generated/covers/cover_era2_template%d.png" % template_idx
		"era_16bit":  return "res://assets/generated/covers/cover_era3_template%d.png" % template_idx
		# Проход 13 / Поток B — wave evolution era4-6 (2026-05-26):
		# 15 PNG (3 эпохи × 5 шаблонов) в assets/generated/evolution/covers/.
		# era_3d     = Era 4 (CD / ранний 3D, ~1996-2000).
		# era_online = Era 5 (онлайн / сетевое, ~2001-2006).
		# era_modern = Era 6 (HD / Steam, ~2007+).
		"era_3d":     return "res://assets/generated/evolution/covers/cover_era4_template%d.png" % template_idx
		"era_online": return "res://assets/generated/evolution/covers/cover_era5_template%d.png" % template_idx
		"era_modern": return "res://assets/generated/evolution/covers/cover_era6_template%d.png" % template_idx
		_:            return "res://assets/generated/covers/cover_%s_%s.png" % [p_genre, p_theme]


# Единая точка входа. era_id выводится из console_id через ContentLoader.
func populate(p_title: String, p_genre: String, p_theme: String, p_console: String) -> void:
	title = p_title
	genre_id = p_genre
	theme_id = p_theme
	console_id = p_console
	# era_id из консоли — у каждой консоли поле era_id (см. consoles.json).
	var console_data: Dictionary = ContentLoader.get_console(p_console)
	era_id = String(console_data.get("era_id", ""))
	# Детерминированный seed: хеш по содержательным полям. Один и тот же проект
	# всегда рисуется одинаково — иначе на каждом redraw мотив «дёргался» бы.
	_seed = abs(hash("%s|%s|%s|%s" % [p_title, p_genre, p_theme, p_console]))
	_rng.seed = _seed
	# Попытка загрузить PNG-ассет. ResourceLoader.exists → load.
	# Если файла нет — _box_art_texture остаётся null, рисуем процедурно.
	_box_art_texture = null
	var art_path: String = get_box_art_path(p_genre, p_theme, p_console)
	if ResourceLoader.exists(art_path):
		_box_art_texture = ResourceLoader.load(art_path, "Texture2D") as Texture2D
	queue_redraw()


# --- Draw -------------------------------------------------------------------

func _draw() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	var rect := Rect2(Vector2.ZERO, size)
	var era_style: Dictionary = ERA_STYLES.get(era_id, ERA_STYLES["era_8bit"])

	# PNG-ветка: есть ассет — рисуем PNG + title-подпись поверх.
	if _box_art_texture != null:
		draw_texture_rect(_box_art_texture, rect, false)
		_draw_title_block(rect, era_style)
		# Тонкая INK-рамка поверх PNG (согласованность с era-стилем).
		var border_w: float = float(era_style.get("border", 1.5))
		draw_rect(rect, Colors.INK, false, border_w)
		return

	# Процедурная ветка (fallback когда PNG нет).
	var bg_color: Color = _color_for_theme(theme_id)
	var genre_color: Color = _color_for_genre(genre_id)

	# 1. Фон.
	draw_rect(rect, bg_color, true)

	# 2. Era-полоса/градиент-имитация (для 16bit — диагональная attitude-полоса).
	if bool(era_style.get("stripe", false)):
		_draw_diagonal_stripe(rect, genre_color)

	# 3. Era-шильдик сверху (для 8-bit золотой «знак качества», для dawn деревянный).
	var top_inset: float = 0.0
	var shield_kind: String = String(era_style.get("shield", "none"))
	if shield_kind == "gold":
		top_inset = _draw_gold_seal(rect)
	elif shield_kind == "wood":
		top_inset = _draw_wood_plaque(rect)

	# 4. Главный мотив темы (символ) — в центральной зоне.
	var motif_rect := Rect2(
		rect.position + Vector2(rect.size.x * 0.18, top_inset + rect.size.y * 0.10),
		Vector2(rect.size.x * 0.64, rect.size.y * 0.50)
	)
	# Drop-shadow для 16-bit поверх мотива.
	if bool(era_style.get("shadow", false)):
		var shadow_rect := motif_rect
		shadow_rect.position += Vector2(2, 2)
		_draw_motif_for_theme(theme_id, shadow_rect, Color(0, 0, 0, 0.35))
	_draw_motif_for_theme(theme_id, motif_rect, _ink_for_theme(theme_id))

	# 5. Жанровая лента снизу.
	var strip_h: float = max(6.0, rect.size.y * 0.08)
	var strip_rect := Rect2(
		rect.position + Vector2(0, rect.size.y - strip_h - rect.size.y * 0.18),
		Vector2(rect.size.x, strip_h)
	)
	draw_rect(strip_rect, genre_color, true)

	# 6. Подпись (title) — внизу обложки на полосе paper.
	_draw_title_block(rect, era_style)

	# 7. Рамка эпохи поверх всего.
	var border_w: float = float(era_style.get("border", 1.5))
	# era_dawn — двойная рамка чёрная (Atari wood-panel attitude).
	draw_rect(rect, Colors.INK, false, border_w)


# --- Theme motifs -----------------------------------------------------------

# Главные мотивы для 10 тем + fallback (random geometric shape по seed).
# Каждый — простой draw_* примитив, без ассетов и без шрифтов символов.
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


# Sci-Fi: ракета (тело-капсула + крылья + пламя из 3 кружков).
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


# Fantasy: меч (рукоять + лезвие + крестовина).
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


# Military: танк-силуэт (корпус + башня + дуло) — упрощённый профиль.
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


# Business: график-«гора» (вверх-вниз) + ось.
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


# Sports: мяч (круг + изогнутые линии-сегменты).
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


# Mystery: знак вопроса — толстый угловатый «?» из примитивов.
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


# Historical: колонна (база + ствол + капитель).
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


# Dystopia: высотка с антенной (квадрат + узкая башня + точки окон).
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


# Post-apocalypse: расколотая планета (большой круг + трещина-линия + 2 куска).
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


# Fairytale: корона (5 зубцов + лента + 3 «жемчужины»).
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


# Fallback — детерминированный геометрический мотив (по seed):
# либо 3 концентрических круга, либо квадрат повёрнутый, либо треугольник.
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

# Золотой «знак качества» — узкая лента сверху обложки с golden mustard.
# Возвращает высоту, занятую шильдиком (для top_inset мотива).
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


# Деревянная плашка (Atari 2600 wood-panel) — широкая полоса PAPER_3
# сверху обложки, имитирующая шильдик-наклейку.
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


# Диагональная attitude-полоса (для 16-bit): magenta-наклон с 60° через
# полигон. «90-е cover-design» (Sonic-стиль, Mortal Kombat-стиль).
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

# Нижняя плашка с подписью игры. Era влияет: dawn — wood-plaque стиль;
# 8bit — paper-2 на mustard tag; 16bit — paper-2 с drop-shadow.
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


# Подгоняем текст под ширину: если не влезает — обрезаем + многоточие.
func _fit_text(text: String, font: Font, font_size: int, max_w: float) -> String:
	var size_full: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	if size_full.x <= max_w:
		return text
	# Жадно сокращаем с конца, добавляем «…».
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


# Цвет «чернил» для мотива — светлый/тёмный в зависимости от фона.
# Если фон тёмный (luminance < 0.45) — берём PAPER_2, иначе INK_2.
func _ink_for_theme(p_theme: String) -> Color:
	var bg: Color = _color_for_theme(p_theme)
	if bg.get_luminance() < 0.45:
		return Colors.PAPER_2
	return Colors.INK_2
