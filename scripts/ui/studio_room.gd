class_name StudioRoom
extends Control

# Изометрическая комната студии (HANDOFF §9). 2:1 projection,
# tile_width=80px, tile_depth=40px.
#
# Этот рубеж D8 — структура и рабочий первый проход. Спрайт-шиты сотрудников
# (idle / typing / coffee-sip) не присланы — используем круглые SVG-аватары как
# фолбэк (HANDOFF §9.2: «корректный фолбэк, не недоделка»).
#
# Work-ticks (HANDOFF §9.3) — главная фича: над сотрудником каждые ~2 сек
# появляется круг с глифом + ×N, цвет = текущая стадия проекта.
#
# Клик по сотруднику → emit signal employee_clicked(emp_id) — родительский
# UI открывает модал сотрудника.

signal employee_clicked(employee_id: String)
# Проход 2 / Этап 2 (Артдир правило 8): клик по плакату проекта → открыть
# project-modal с детальной информацией о проекте.
signal project_poster_clicked()

# Проход 3 / Этап 2 (Внук, продолжение): сцена резиновая — TILE_W/TILE_D и
# WALL_HEIGHT теперь не const, а dynamic var, пересчитываются в _draw из
# _compute_scale(). BASE_* — минимальные значения при крошечном Control. IDEAL_*
# — целевой размер Control'а, при котором scale=1.0. Гибрид: 9×6 клеток + scale
# upper-bound 2.2 → при панели 1280×900 сцена занимает ~85% площади (бриф «80-90%
# заполненности»). Раньше: фикс 7×5 × 80px = 480×420 в 1280×900 — 18% площади.
const BASE_TILE_W: float = 80.0
const BASE_TILE_D: float = 40.0
const BASE_WALL_HEIGHT: float = 180.0
const IDEAL_W: float = 1280.0
const IDEAL_H: float = 900.0
const SCALE_MIN: float = 1.0
const SCALE_MAX: float = 2.2
const FLOOR_TILES_X: int = 11
const FLOOR_TILES_Y: int = 6
# Текущие отрисовочные размеры (пересчитываются в _draw / iso_point).
var TILE_W: float = BASE_TILE_W
var TILE_D: float = BASE_TILE_D
var WALL_HEIGHT: float = BASE_WALL_HEIGHT
# Проход 3 / Этап 2: 6 SEAT на 11×6 сетке. Раньше (на 7×5): X∈{1,3,5}, Y∈{1,3}.
# Теперь раздвинули: X∈{1, 5, 9} (3 ряда по 2 = 6), Y∈{1, 4} — между рядами есть
# свободные тайлы для будущей мебели/прохода, мебель не «слипается» в центре,
# wide-формат panel'а лучше заполняется.
const SEAT_POSITIONS: Array[Vector2] = [
	Vector2(1, 1),
	Vector2(5, 1),
	Vector2(9, 1),
	Vector2(1, 4),
	Vector2(5, 4),
	Vector2(9, 4),
]
const WORK_TICK_INTERVAL_WEEKS: int = 1  # каждый игровой тик
const WORK_TICK_LIFETIME: float = 1.4
const WORK_TICK_RISE: float = 60.0

# Стороны экрана для render origin (центр верха комнаты в screen-space).
var _origin: Vector2 = Vector2.ZERO

# Текущие avatar-controls по employee_id для клика и привязки тиков.
var _avatars: Dictionary = {}

# Spawned work-tick controls (для очистки и анимации).
var _ticks: Array = []

# Random для разнообразия типа тика и позиции.
var _rng := RandomNumberGenerator.new()

# P2: постоянные маркеры `!` над аватарами с unresolved life events.
# emp_id -> Control. Очищаются по life_event_resolved.
var _life_event_markers: Dictionary = {}

# P2: трекинг ID-ов команды для детекта найма/увольнения в _on_team_changed.
# Без него _rebuild_seats тупо пересоздаёт всех, и pop-in происходит у всех.
var _seen_emp_ids: Array[String] = []

# P3: stage-бэйджи 16×16 слева-сверху над каждым аватаром (постоянный статус
# «команда сейчас на стадии X»). emp_id -> Control. Цвет = Colors.for_stage().
var _stage_badges: Dictionary = {}
# P3: последний нарисованный dominant_stage (для детекта смены и fade-анимации).
var _last_drawn_stage: String = ""

# P3: era-specific furniture overlay (телетайп / 8-bit CRT / 16-bit color CRT).
# Отдельный Control поверх StudioRoom рисует натюрморт на каждом столе.
# При смене эры — второй overlay, cross-fade 0.8с, старый queue_free.
var _furniture_overlay: Control = null
var _furniture_overlay_next: Control = null  # активен только во время cross-fade
var _drawn_era_id: String = ""

# P3: плакат проекта на правой стене. Появляется на project_started (fade-in 0.4с),
# исчезает через 1.5с после релиз-celebration (fade-out 0.6с).
var _project_poster: Control = null


func _ready() -> void:
	clip_contents = true
	# Проход 2 / Этап 1 (Артдир): min 360×320 (было 560×480). Это разблокирует
	# main_frame при 1280-окне — центральная колонка получает прагматичный нижний
	# предел, а stretch_ratio 5.0 даёт ей расти когда окно шире. Work-ticks
	# rise space (60px) + аватар 48px = 108px, в 320px помещается с запасом.
	custom_minimum_size = Vector2(360, 320)
	# Подписки.
	GameState.team_changed.connect(_on_team_changed)
	GameState.project_started.connect(_on_project_started)
	GameState.project_progressed.connect(_on_project_progressed)
	GameState.project_released.connect(_on_project_released)
	GameState.employee_left.connect(_on_employee_left)
	GameState.life_event_pending.connect(_on_life_event_pending)
	GameState.life_event_resolved.connect(_on_life_event_resolved)
	# Проход 3 / Этап 4 (Внук): morale_changed → пересчёт позы конкретного
	# аватара (low_morale → съёженная поза, восстановление → обычная).
	GameState.morale_changed.connect(_on_morale_changed)
	TimeManager.tick.connect(_on_week_tick)
	# P3-долг (Редактор P2.2): plaque-layout пересчитывается на resize, не каждый
	# кадр. _layout_project_poster теперь подписан на resized signal самого StudioRoom.
	resized.connect(_layout_project_poster)
	# P10-B1: relayout аватаров/маркеров/бэйджей на resized (раньше каждый кадр в _process).
	resized.connect(_relayout_seats)
	_rng.seed = 0xD0117EAA
	# P3-ревью Редактора (P1.1 z-order): сначала рисуемые слои фона (furniture
	# overlay + project poster), затем аватары поверх них. Артдир заказал
	# floor → walls → desks → furniture → poster → avatars → badges → ticks → markers.
	# Floor/walls/desks рисуются в `_draw` самой StudioRoom (z-индекс 0 control'а).
	# Children list — это слои ПОВЕРХ собственного `_draw`, последние рисуются сверху.
	_drawn_era_id = String(EraManager.current_era().get("id", ""))
	_furniture_overlay = _make_furniture_overlay(_drawn_era_id)
	add_child(_furniture_overlay)
	_ensure_project_poster()
	# Аватары — поверх furniture overlay и project poster.
	_rebuild_seats()
	# Заполняем _seen_emp_ids первичным составом.
	for emp in GameState.team:
		_seen_emp_ids.append(emp.id)
	# P3: если на старте уже есть активный проект — показываем плакат и спавним
	# stage-бэйджи. _ensure_stage_badges проверит has_active_project внутри.
	if GameState.has_active_project():
		_ensure_project_poster_visible()
	_ensure_stage_badges()
	# P10-B1: первичный layout аватаров — после _draw (когда _origin корректен).
	# Раньше это делалось в _process автоматически каждый кадр, теперь — один раз.
	call_deferred("_relayout_seats")


func _compute_scale() -> float:
	# Проход 3 / Этап 2: scale считается из текущего size Control'а, чтобы пол
	# + стены заполняли ~85% panel'а. Берём min из (width / native_w, height /
	# native_h) — сцена помещается, не вылезает. Clamp [SCALE_MIN, SCALE_MAX].
	# native_w = (FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_W / 2
	# native_h = (FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_D / 2 + BASE_WALL_HEIGHT
	if size.x <= 0.0 or size.y <= 0.0:
		return SCALE_MIN
	var native_w: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_W * 0.5
	var native_h: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_D * 0.5 + BASE_WALL_HEIGHT
	# Target = 0.96 of size — 4% padding по краям (рамки/тени не упираются).
	# 0.92 даёт 65% width fill; 0.96 даёт ~85% width fill — цель брифа 80-90%.
	var sx: float = (size.x * 0.96) / native_w
	var sy: float = (size.y * 0.96) / native_h
	return clampf(min(sx, sy), SCALE_MIN, SCALE_MAX)


func _refresh_iso_scale() -> void:
	var s: float = _compute_scale()
	TILE_W = BASE_TILE_W * s
	TILE_D = BASE_TILE_D * s
	WALL_HEIGHT = BASE_WALL_HEIGHT * s


func _draw() -> void:
	# Проход 3 / Этап 2: пересчёт scale ПЕРЕД любым iso-расчётом — иначе
	# floor/walls используют старые TILE_W из предыдущего frame.
	_refresh_iso_scale()
	# Origin: y должен быть >= WALL_HEIGHT + padding, иначе декор стен (anchor
	# = iso_point(x, 0) + (0, -WALL_HEIGHT + small)) уйдёт в отрицательный Y.
	# При scale 1.0 / WALL=180: origin.y=192 — стены сверху упираются в y=12 (norm).
	# При scale 2.2 / WALL=396: origin.y=408 — стены сверху ≈ y=12, всё уложится.
	# Центрируем содержимое по Y дополнительно: вычитаем половину floor-depth от
	# середины Control, чтобы пол был внизу, стены — наверху, без сдвига в угол.
	var floor_depth: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * TILE_D * 0.5
	var content_h: float = floor_depth + WALL_HEIGHT
	var top_pad: float = max(12.0, (size.y - content_h) * 0.5)
	_origin = Vector2(size.x / 2.0, WALL_HEIGHT + top_pad)
	_draw_floor()
	# Проход 3 / Этап 2: ковёр поверх пола, под стенами.
	_draw_floor_rug()
	_draw_floor_scuffs()
	_draw_walls()
	# Проход 3 / Этап 2: декор стен поверх wall-полигонов, под мебелью.
	_draw_wall_back_left_decor()   # постеры, доска заметок
	_draw_wall_back_right_decor()  # окно, полка, kanban с тикетами
	# Проход 3 / Этап 2: углы — мебель НЕ era-specific (нейтральная обжитость).
	_draw_corner_coffee()     # левый-передний — кофе-уголок
	_draw_corner_plant()      # левый-задний — растение
	_draw_corner_sofa()       # правый-передний — диван + торшер
	_draw_desks()
	# Проход 3 / Этап 2: кабели/мусорка под столами + мелочи на пустых столах.
	_draw_floor_cables()
	_draw_desk_clutter()


# Изометрические утилиты.
func iso(tx: float, ty: float) -> Vector2:
	return Vector2((tx - ty) * TILE_W * 0.5, (tx + ty) * TILE_D * 0.5)


func iso_point(tile: Vector2) -> Vector2:
	return _origin + iso(tile.x, tile.y)


# Проход 3 / Этап 2: scale pixel-сonstants в декор-функциях. Постер 44×56 при
# scale=1.0 → 82×104 при scale=1.87. Без этого декор «тонет» в крупной сцене.
func _s(value: float) -> float:
	return value * (TILE_W / BASE_TILE_W)


func _draw_floor() -> void:
	# Diamond tile pattern, slightly noisy (тёплый paper тон).
	var floor_color: Color = Colors.PAPER_2
	var tile_dark: Color = Colors.PAPER_3
	for ty in FLOOR_TILES_Y:
		for tx in FLOOR_TILES_X:
			var top: Vector2 = iso_point(Vector2(tx, ty))
			var right: Vector2 = iso_point(Vector2(tx + 1, ty))
			var bottom: Vector2 = iso_point(Vector2(tx + 1, ty + 1))
			var left: Vector2 = iso_point(Vector2(tx, ty + 1))
			var pts := PackedVector2Array([top, right, bottom, left])
			var fill: Color = floor_color if (tx + ty) % 2 == 0 else tile_dark
			draw_colored_polygon(pts, fill)
			draw_polyline(PackedVector2Array([top, right, bottom, left, top]), Colors.INK, 1.0)


func _draw_walls() -> void:
	# Левая стена и правая стена — параллелограммы с era-tint.
	var era_color: Color = Colors.for_era(String(EraManager.current_era().get("id", "")))
	var wall_tint: Color = Colors.PAPER_3.lerp(era_color, 0.18)
	# Левая стена — поднимаем правый-верхний край комнаты вверх.
	var l_top: Vector2 = iso_point(Vector2(0, 0))
	var l_top_up: Vector2 = l_top + Vector2(0, -WALL_HEIGHT)
	var l_bot: Vector2 = iso_point(Vector2(0, FLOOR_TILES_Y))
	var l_bot_up: Vector2 = l_bot + Vector2(0, -WALL_HEIGHT)
	draw_colored_polygon(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot]), wall_tint)
	draw_polyline(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot, l_top]), Colors.INK, 1.5)
	# Правая стена.
	var r_top: Vector2 = iso_point(Vector2(0, 0))
	var r_top_up: Vector2 = r_top + Vector2(0, -WALL_HEIGHT)
	var r_bot: Vector2 = iso_point(Vector2(FLOOR_TILES_X, 0))
	var r_bot_up: Vector2 = r_bot + Vector2(0, -WALL_HEIGHT)
	draw_colored_polygon(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot]), wall_tint.darkened(0.05))
	draw_polyline(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot, r_top]), Colors.INK, 1.5)


func _draw_desks() -> void:
	# Простые изометрические столы под каждой посадкой.
	for tile in SEAT_POSITIONS:
		var center: Vector2 = iso_point(tile)
		var desk_w: float = TILE_W * 0.9
		var desk_d: float = TILE_D * 0.9
		var pts := PackedVector2Array([
			center + Vector2(0, -desk_d * 0.4),
			center + Vector2(desk_w * 0.4, -desk_d * 0.05),
			center + Vector2(0, desk_d * 0.3),
			center + Vector2(-desk_w * 0.4, -desk_d * 0.05),
		])
		draw_colored_polygon(pts, Colors.INK_SOFT)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, 1.0)


# =============================================================================
# Проход 3 / Этап 2 (Внук) — обстановка офиса (нейтральная, НЕ era-specific).
# Цель брифа: «офис выглядит как место, где работают люди», заполнить мёртвые
# пустоты главного экрана. Этап 3 наполнит столы era-натюрмортом (это есть с
# Прохода 2 — `_FurnitureOverlay`). Этап 2 — общий слой: пол, стены, углы.
#
# Правила Внука:
# - Все координаты через iso_point(Vector2)/_origin → resize-устойчиво.
# - Палитра только из Colors.* (PAPER_*/INK_*/era-tints/MUSTARD/ORANGE/...).
# - Не трогать FLOOR_TILES_X/Y и SEAT_POSITIONS — Этап 3 рассчитывает на ту же
#   геометрию.
# - Z-order: floor → rug → scuffs → walls → wall-decor → corners → desks →
#   cables/clutter → furniture overlay (children) → poster (children) → avatars.
# =============================================================================

# Ковёр-«дорожка» по центру: между задним (y=1) и передним (y=4) рядами столов.
# Проход 3 / Этап 2: сдвинуты Y (2.0..3.2) и X (1.5..7.5) под 9×6 сетку.
func _draw_floor_rug() -> void:
	var t0: Vector2 = iso_point(Vector2(2.5, 2.1))
	var t1: Vector2 = iso_point(Vector2(8.5, 2.1))
	var t2: Vector2 = iso_point(Vector2(8.5, 3.1))
	var t3: Vector2 = iso_point(Vector2(2.5, 3.1))
	var pts := PackedVector2Array([t0, t1, t2, t3])
	draw_colored_polygon(pts, Colors.MUSTARD_TINT)
	draw_polyline(PackedVector2Array([t0, t1, t2, t3, t0]), Colors.MUSTARD_2, max(1.0, _s(1.0)))
	# Три тонкие полосы вдоль ковра — стилизация ткани.
	for i in 3:
		var f: float = 0.25 + float(i) * 0.25
		var a: Vector2 = t0.lerp(t3, f)
		var b: Vector2 = t1.lerp(t2, f)
		draw_line(a, b, Colors.MUSTARD_2, max(1.0, _s(1.0)))


# Тёмные пятна-«затёртость» на полу — обозначают что место живёт.
# Проход 3 / Этап 2: tile-координаты подстроены под 9×6 сетку и новые SEAT'ы
# (передний ряд y=4, X={1,4,7}). Размеры пятен через _s() — растут с scale.
func _draw_floor_scuffs() -> void:
	var scuff_color: Color = Colors.PAPER_3.darkened(0.12)
	var spots: Array[Vector2] = [
		Vector2(1.2, 4.3),  # под передним левым столом (X=1)
		Vector2(5.3, 4.4),  # под передним средним (X=5)
		Vector2(9.4, 4.3),  # под передним правым (X=9)
		Vector2(0.6, 5.4),  # перед кофе-уголком
	]
	for tile in spots:
		var c: Vector2 = iso_point(tile)
		# Эллипс через draw_colored_polygon из 12 точек (TAU/12 шаг).
		var pts := PackedVector2Array()
		var rx: float = _s(14.0)
		var ry: float = _s(5.5)
		for i in 16:
			var ang: float = (float(i) / 16.0) * TAU
			pts.append(c + Vector2(cos(ang) * rx, sin(ang) * ry))
		draw_colored_polygon(pts, scuff_color)


# Кабели от back-стены к back-row столам. Тонкие чёрные линии-«провода».
# Проход 3 / Этап 2: tile X={1,4,7} (новые SEAT_POSITIONS), кабель-offset через _s().
func _draw_floor_cables() -> void:
	var back_x_anchors: Array[Vector2] = [
		iso_point(Vector2(1.0, 0.05)),  # начало кабеля у back wall (X=1)
		iso_point(Vector2(5.0, 0.05)),
		iso_point(Vector2(9.0, 0.05)),
	]
	var back_seats: Array[Vector2] = [
		iso_point(Vector2(1.0, 1.0)),
		iso_point(Vector2(5.0, 1.0)),
		iso_point(Vector2(9.0, 1.0)),
	]
	for i in 3:
		var a: Vector2 = back_x_anchors[i]
		var d: Vector2 = back_seats[i]
		# Кабель идёт волной: 3-point bezier через мид-поинт + offset.
		var mid: Vector2 = a.lerp(d, 0.5) + Vector2((-_s(3.0) if i % 2 == 0 else _s(3.0)), 0.0)
		var prev: Vector2 = a
		var steps: int = 8
		for s in steps:
			var t: float = float(s + 1) / float(steps)
			# Quadratic bezier.
			var inv: float = 1.0 - t
			var p: Vector2 = inv * inv * a + 2.0 * inv * t * mid + t * t * d
			draw_line(prev, p, Colors.INK_2, max(1.0, _s(1.2)))
			prev = p


# Постеры и доска заметок на левой стене (back-left).
# Левая стена идёт от iso_point(0,0) до iso_point(0,FLOOR_TILES_Y), uplift -WALL_HEIGHT.
# Постеры — paper rectangles с magenta/orange/mustard полосами (стиль 70-х).
# Проход 3 / Этап 2: размеры/оффсеты через _s(), tile-Y разнесены по 6-длинной стене.
func _draw_wall_back_left_decor() -> void:
	# Постер 1 «STUDIO» — у дальнего края (tile y=1, было y=1 — сохраняем).
	var p1_anchor: Vector2 = iso_point(Vector2(0.0, 1.2)) + Vector2(_s(8.0), -WALL_HEIGHT + _s(30.0))
	_draw_wall_poster(p1_anchor, _s(44.0), _s(56.0), Colors.MAGENTA, Colors.MUSTARD)
	# Маркер-доска (whiteboard) — посередине (теперь tile y=3.0 для 6-длинной стены).
	var w_anchor: Vector2 = iso_point(Vector2(0.0, 3.0)) + Vector2(_s(8.0), -WALL_HEIGHT + _s(38.0))
	_draw_wall_whiteboard(w_anchor, _s(60.0), _s(40.0))
	# Постер 2 «GAME» — ближе к переднему углу (tile y=4.8 для 6-длинной стены).
	var p2_anchor: Vector2 = iso_point(Vector2(0.0, 4.8)) + Vector2(_s(8.0), -WALL_HEIGHT + _s(32.0))
	_draw_wall_poster(p2_anchor, _s(38.0), _s(52.0), Colors.ORANGE, Colors.LIME_2)


# Окно, полка с книгами, доска с тикетами на правой стене (back-right).
# Проход 3 / Этап 2: tile-X разнесены по 11-длинной стене, размеры через _s().
func _draw_wall_back_right_decor() -> void:
	# Окно — крупное, ближе к back-углу (tile x=3.0 для 11-длинной стены).
	var win_anchor: Vector2 = iso_point(Vector2(3.0, 0.0)) + Vector2(0.0, -WALL_HEIGHT + _s(26.0))
	_draw_wall_window(win_anchor, _s(70.0), _s(50.0))
	# Полка с книгами — между окном и kanban (tile x=6.5).
	var shelf_anchor: Vector2 = iso_point(Vector2(6.5, 0.0)) + Vector2(0.0, -WALL_HEIGHT + _s(70.0))
	_draw_wall_shelf(shelf_anchor, _s(56.0), _s(14.0))
	# Mini-kanban — у переднего угла правой стены (tile x=9.4).
	var kb_anchor: Vector2 = iso_point(Vector2(9.4, 0.0)) + Vector2(0.0, -WALL_HEIGHT + _s(110.0))
	_draw_wall_kanban(kb_anchor, _s(48.0), _s(36.0))


# Постер: paper bg + ink border + 2 цветные полосы (sticker-стиль 70-х).
# Проход 3 / Этап 2: внутренние оффсеты — доли от w/h, чтобы детали росли вместе
# с постером при крупном scale (вместо хардкода 4/6/8/20 px).
func _draw_wall_poster(anchor: Vector2, w: float, h: float, c1: Color, c2: Color) -> void:
	var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
	# Сoft shadow.
	var sh_off: float = max(2.0, w * 0.04)
	draw_rect(Rect2(rect.position + Vector2(sh_off, sh_off), rect.size), Color(0, 0, 0, 0.25), true)
	draw_rect(rect, Colors.PAPER_2, true)
	draw_rect(rect, Colors.INK, false, max(1.5, w * 0.03))
	# Верхняя цветная полоса.
	var px_pad: float = w * 0.09
	var stripe_h: float = max(4.0, h * 0.11)
	draw_rect(Rect2(rect.position.x + px_pad, rect.position.y + h * 0.10, rect.size.x - px_pad * 2, stripe_h), c1, true)
	# Большая буква (через ink-блоки — 3 тонких прямоугольника как «логотип»).
	for i in 3:
		var bar_y: float = rect.position.y + h * 0.36 + float(i) * h * 0.10
		var bar_w: float = rect.size.x * (0.4 + float(i) * 0.15)
		draw_rect(Rect2(rect.position.x + px_pad, bar_y, bar_w, max(2.0, h * 0.04)), Colors.INK_SOFT, true)
	# Нижний треугольник-«акцент».
	var tri := PackedVector2Array([
		Vector2(rect.position.x + w * 0.14, rect.end.y - h * 0.14),
		Vector2(rect.position.x + w * 0.42, rect.end.y - h * 0.14),
		Vector2(rect.position.x + w * 0.28, rect.end.y - h * 0.32),
	])
	draw_colored_polygon(tri, c2)


# Whiteboard: paper-фон + ink-border + 4 строки «текста» (тонкие линии).
# Проход 3 / Этап 2: внутренние оффсеты — доли от w/h.
func _draw_wall_whiteboard(anchor: Vector2, w: float, h: float) -> void:
	var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
	# Рама-«доска».
	var fr_pad: float = max(2.0, w * 0.035)
	var frame := Rect2(rect.position - Vector2(fr_pad, fr_pad), rect.size + Vector2(fr_pad * 2, fr_pad * 2))
	draw_rect(frame, Colors.INK_SOFT, true)
	draw_rect(rect, Colors.PAPER_2.lerp(Colors.LIME_TINT, 0.18), true)
	draw_rect(rect, Colors.INK, false, max(1.2, w * 0.022))
	# 4 строки «маркером» — каждая чуть короче следующей, как настоящий brainstorm.
	var line_colors: Array[Color] = [Colors.BLUE_2, Colors.MAGENTA_2, Colors.VIOLET_2, Colors.MUSTARD_2]
	var line_step: float = h * 0.18
	for i in 4:
		var ly: float = rect.position.y + h * 0.13 + float(i) * line_step
		var lw: float = rect.size.x * (0.7 - float(i) * 0.1)
		draw_rect(Rect2(rect.position.x + w * 0.06, ly, lw, max(1.5, h * 0.035)), line_colors[i], true)
	# Маленький стикер-«post-it» снизу-справа.
	var sticker_size: float = max(8.0, min(w, h) * 0.22)
	var sticker_pos: Vector2 = rect.end - Vector2(sticker_size + w * 0.05, sticker_size + h * 0.10)
	draw_rect(Rect2(sticker_pos, Vector2(sticker_size, sticker_size)), Colors.MUSTARD, true)
	draw_rect(Rect2(sticker_pos, Vector2(sticker_size, sticker_size)), Colors.MUSTARD_2, false, max(0.8, w * 0.014))


# Окно с видом: голубой фон + переплёт + силуэт дерева/неба.
# Проход 3 / Этап 2: рамка/переплёт/солнце — доли от w/h.
func _draw_wall_window(anchor: Vector2, w: float, h: float) -> void:
	var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
	# Рама.
	var fr_pad: float = max(3.0, w * 0.045)
	var frame := Rect2(rect.position - Vector2(fr_pad, fr_pad), rect.size + Vector2(fr_pad * 2, fr_pad * 2))
	draw_rect(frame, Colors.INK_SOFT, true)
	# Небо (внутри окна).
	draw_rect(rect, Colors.BLUE_TINT, true)
	# Дальние «холмы»/силуэт — простая горизонтальная полоса.
	var hill_pts := PackedVector2Array([
		Vector2(rect.position.x, rect.position.y + h * 0.65),
		Vector2(rect.position.x + w * 0.3, rect.position.y + h * 0.55),
		Vector2(rect.position.x + w * 0.55, rect.position.y + h * 0.62),
		Vector2(rect.position.x + w * 0.8, rect.position.y + h * 0.50),
		Vector2(rect.end.x, rect.position.y + h * 0.58),
		Vector2(rect.end.x, rect.end.y),
		Vector2(rect.position.x, rect.end.y),
	])
	draw_colored_polygon(hill_pts, Colors.BLUE_2.lerp(Colors.INK, 0.3))
	# Солнце.
	draw_circle(rect.position + Vector2(w * 0.78, h * 0.30), max(5.0, min(w, h) * 0.08), Colors.MUSTARD)
	# Переплёт — крест (vertical + horizontal).
	var mull_w: float = max(2.5, w * 0.04)
	draw_line(
		Vector2(rect.position.x + w * 0.5, rect.position.y),
		Vector2(rect.position.x + w * 0.5, rect.end.y),
		Colors.INK_SOFT, mull_w
	)
	draw_line(
		Vector2(rect.position.x, rect.position.y + h * 0.5),
		Vector2(rect.end.x, rect.position.y + h * 0.5),
		Colors.INK_SOFT, mull_w
	)
	# Внешняя обводка.
	draw_rect(rect, Colors.INK, false, max(1.5, w * 0.025))


# Полка с книгами: горизонтальный INK_SOFT-«брус» + 5 разноцветных корешков.
# Проход 3 / Этап 2: размеры книг и pad — пропорционально h/w.
func _draw_wall_shelf(anchor: Vector2, w: float, h: float) -> void:
	# Брус полки.
	var shelf_t: float = max(3.0, h * 0.18)
	var shelf_rect := Rect2(anchor.x - w * 0.5, anchor.y, w, shelf_t)
	draw_rect(shelf_rect, Colors.INK_SOFT, true)
	# Книги — стоящие корешки. Базовая ширина корешка — доля w.
	var book_colors: Array[Color] = [Colors.MAGENTA_2, Colors.BLUE_2, Colors.LIME_2, Colors.ORANGE_2, Colors.VIOLET_2]
	var book_base_w: float = w * 0.11
	var book_x: float = shelf_rect.position.x + w * 0.06
	for i in book_colors.size():
		var bh: float = h + float(i % 3) * (h * 0.10) - h * 0.05
		var bw: float = book_base_w + float(i % 2) * (w * 0.03)
		var br := Rect2(book_x, shelf_rect.position.y - bh, bw, bh)
		draw_rect(br, book_colors[i], true)
		draw_rect(br, Colors.INK, false, max(0.8, w * 0.013))
		# Маленькая «полоска» на корешке.
		draw_rect(Rect2(br.position.x + bw * 0.12, br.position.y + bh * 0.5, bw * 0.76, max(1.0, h * 0.05)), Colors.PAPER_2, true)
		book_x += bw + w * 0.025


# Mini-kanban — 3 колонки × 3 стикера, доска студии.
# Проход 3 / Этап 2: разделители/стикеры — доли от w/h.
func _draw_wall_kanban(anchor: Vector2, w: float, h: float) -> void:
	var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
	# Подложка-доска.
	draw_rect(rect, Colors.PAPER_3, true)
	draw_rect(rect, Colors.INK, false, max(1.0, w * 0.022))
	# 3 вертикальных разделителя — границы колонок.
	var sep_pad: float = h * 0.10
	for i in range(1, 3):
		var x: float = rect.position.x + rect.size.x * float(i) / 3.0
		draw_line(Vector2(x, rect.position.y + sep_pad), Vector2(x, rect.end.y - sep_pad), Colors.INK_SOFT, max(0.8, w * 0.015))
	# Полоска заголовка наверху.
	draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, max(4.0, h * 0.11)), Colors.INK_SOFT, true)
	# Стикеры — 3 в каждой колонке. Цвета: TODO=MUSTARD, DOING=BLUE, DONE=LIME.
	var col_colors: Array[Color] = [Colors.MUSTARD_TINT, Colors.BLUE_TINT, Colors.LIME_TINT]
	var col_borders: Array[Color] = [Colors.MUSTARD_2, Colors.BLUE_2, Colors.LIME_2]
	var col_w: float = rect.size.x / 3.0
	var sticker_h: float = max(7.0, h * 0.19)
	var sticker_gap: float = max(2.0, h * 0.06)
	var col_pad: float = max(2.0, col_w * 0.08)
	for col in 3:
		var col_x: float = rect.position.x + col_w * float(col)
		# Сколько стикеров в колонке (имитация загрузки).
		var n: int = 3 - col  # TODO: 3, DOING: 2, DONE: 1 — типичная картинка
		for row in n:
			var sx: float = col_x + col_pad
			var sy: float = rect.position.y + h * 0.20 + float(row) * (sticker_h + sticker_gap)
			var sw: float = col_w - col_pad * 2
			draw_rect(Rect2(sx, sy, sw, sticker_h), col_colors[col], true)
			draw_rect(Rect2(sx, sy, sw, sticker_h), col_borders[col], false, max(0.6, w * 0.012))


# Кофе-уголок — левый-передний угол (вне seat-tiles, на полу за tile 0, FLOOR_Y-0.4).
# Проход 3 / Этап 2: все pixel-сonstants через _s() — мебель растёт со сценой.
func _draw_corner_coffee() -> void:
	var base: Vector2 = iso_point(Vector2(0.0, FLOOR_TILES_Y - 0.4))
	# Тумба-«стол» (низкая, шире обычного стола).
	var counter_top: Vector2 = base + Vector2(_s(8.0), _s(-16.0))
	var counter_w: float = _s(56.0)
	var counter_d: float = _s(18.0)
	# Перспектива «вид сверху» — простой ромб (как обычный стол).
	var top_pts := PackedVector2Array([
		counter_top + Vector2(0, -counter_d * 0.4),
		counter_top + Vector2(counter_w * 0.5, -counter_d * 0.08),
		counter_top + Vector2(counter_w * 0.5, counter_d * 0.3),
		counter_top + Vector2(0, counter_d * 0.7),
		counter_top + Vector2(-counter_w * 0.5, counter_d * 0.3),
		counter_top + Vector2(-counter_w * 0.5, -counter_d * 0.08),
	])
	draw_colored_polygon(top_pts, Colors.PAPER_3.darkened(0.10))
	draw_polyline(top_pts + PackedVector2Array([top_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Ножка тумбы — небольшой прямоугольник в нижней части.
	var leg_h: float = _s(14.0)
	var leg_left: Vector2 = counter_top + Vector2(-counter_w * 0.4, counter_d * 0.3)
	var leg_right: Vector2 = counter_top + Vector2(counter_w * 0.4, counter_d * 0.3)
	draw_line(leg_left, leg_left + Vector2(0, leg_h), Colors.INK_SOFT, max(1.0, _s(1.5)))
	draw_line(leg_right, leg_right + Vector2(0, leg_h), Colors.INK_SOFT, max(1.0, _s(1.5)))
	draw_line(leg_left + Vector2(0, leg_h), leg_right + Vector2(0, leg_h), Colors.INK_SOFT, max(1.0, _s(1.5)))
	# Кофеварка на тумбе — двухсекционная коробка.
	var machine_base: Vector2 = counter_top + Vector2(_s(-10.0), _s(-4.0))
	var m_w: float = _s(16.0)
	var m_h: float = _s(18.0)
	var body_rect := Rect2(machine_base.x - m_w * 0.5, machine_base.y - m_h, m_w, m_h * 0.7)
	draw_rect(body_rect, Colors.INK_SOFT.darkened(0.10), true)
	draw_rect(body_rect, Colors.INK, false, max(1.0, _s(1.2)))
	# Кнопка «вкл».
	draw_circle(body_rect.position + Vector2(m_w * 0.75, _s(3.0)), max(1.2, _s(1.5)), Colors.LIME_2)
	# Носик — короткая горизонтальная линия + капля.
	var spout_y: float = body_rect.end.y - 1
	draw_line(Vector2(body_rect.position.x + m_w * 0.4, spout_y), Vector2(body_rect.position.x + m_w * 0.4, spout_y + _s(4.0)), Colors.INK_SOFT, max(1.0, _s(1.5)))
	# Чайник/нижняя секция — стеклянная.
	var pot_rect := Rect2(body_rect.position.x, body_rect.end.y + _s(2.0), m_w, m_h * 0.35)
	draw_rect(pot_rect, Colors.ORANGE_2.lerp(Colors.INK, 0.3), true)
	draw_rect(pot_rect, Colors.INK, false, max(0.8, _s(0.8)))
	# Чашка рядом с кофеваркой.
	var cup_center: Vector2 = counter_top + Vector2(_s(14.0), _s(-3.0))
	var cup_r: float = max(2.5, _s(3.5))
	draw_circle(cup_center, cup_r, Colors.PAPER_2)
	draw_arc(cup_center, cup_r, 0, TAU, 18, Colors.INK, max(1.0, _s(1.0)), true)
	# «Ручка» чашки.
	draw_arc(cup_center + Vector2(_s(4.0), 0), max(2.0, _s(2.5)), -PI * 0.4, PI * 0.4, 10, Colors.INK, max(1.0, _s(1.0)), true)


# Растение у левой стены, между задним и средним рядом столов.
# Проход 3 / Этап 2: pixel-сonstants через _s().
# Проход 3 / Этап 2 (fix Прораба): tile был (0.2, 0.2) — совпадал с iso-осью
# заднего seat (1,1), растение торчало «короной» над головой аватара.
# Перевод к левой стене (0.3, 2.7) — между рядами Y=1 и Y=4, далеко влево
# от любого SEAT.
func _draw_corner_plant() -> void:
	var base: Vector2 = iso_point(Vector2(0.3, 2.7)) + Vector2(_s(-8.0), _s(-2.0))
	# Горшок — трапеция.
	var pot_top_y: float = base.y
	var pot_pts := PackedVector2Array([
		base + Vector2(_s(-10.0), 0),
		base + Vector2(_s(10.0), 0),
		base + Vector2(_s(7.0), _s(16.0)),
		base + Vector2(_s(-7.0), _s(16.0)),
	])
	draw_colored_polygon(pot_pts, Colors.ORANGE_2.lerp(Colors.INK, 0.20))
	draw_polyline(PackedVector2Array([pot_pts[0], pot_pts[1], pot_pts[2], pot_pts[3], pot_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Грунт — тёмная полоска сверху.
	draw_rect(Rect2(base.x - _s(9.0), pot_top_y - 1, _s(18.0), max(2.0, _s(2.0))), Colors.INK_2, true)
	# Листья — 3 «капли» эллипсов разных оттенков LIME.
	var leaf_colors: Array[Color] = [Colors.LIME_2, Colors.LIME_2.darkened(0.10), Colors.LIME.lerp(Colors.INK, 0.15)]
	var leaf_offsets: Array[Vector2] = [Vector2(_s(-6.0), _s(-10.0)), Vector2(0, _s(-16.0)), Vector2(_s(7.0), _s(-8.0))]
	for i in 3:
		var lc: Vector2 = base + leaf_offsets[i]
		var lpts := PackedVector2Array()
		var rx: float = _s(5.0 + float(i) * 0.5)
		var ry: float = _s(8.0 + float(i % 2) * 1.5)
		for j in 14:
			var ang: float = (float(j) / 14.0) * TAU
			lpts.append(lc + Vector2(cos(ang) * rx, sin(ang) * ry - ry * 0.2))
		draw_colored_polygon(lpts, leaf_colors[i])
		draw_polyline(lpts + PackedVector2Array([lpts[0]]), Colors.INK_SOFT, max(0.6, _s(0.6)))


# Диван + торшер в правом-переднем углу. Низкий «пуф» + спинка + подушка.
# Проход 3 / Этап 2: pixel-сonstants через _s().
func _draw_corner_sofa() -> void:
	var base: Vector2 = iso_point(Vector2(float(FLOOR_TILES_X) - 0.2, float(FLOOR_TILES_Y) - 0.3))
	# Диван — две части: основание + спинка.
	var seat_w: float = _s(50.0)
	var seat_d: float = _s(22.0)
	var seat_top: Vector2 = base + Vector2(_s(-12.0), _s(-16.0))
	# Основание (вид сверху — ромб).
	var seat_pts := PackedVector2Array([
		seat_top + Vector2(0, -seat_d * 0.45),
		seat_top + Vector2(seat_w * 0.5, -seat_d * 0.1),
		seat_top + Vector2(seat_w * 0.5, seat_d * 0.3),
		seat_top + Vector2(0, seat_d * 0.6),
		seat_top + Vector2(-seat_w * 0.5, seat_d * 0.3),
		seat_top + Vector2(-seat_w * 0.5, -seat_d * 0.1),
	])
	draw_colored_polygon(seat_pts, Colors.VIOLET_TINT.lerp(Colors.PAPER_3, 0.4))
	draw_polyline(seat_pts + PackedVector2Array([seat_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Спинка — вертикальная панель за основанием.
	var back_top: Vector2 = seat_top + Vector2(-seat_w * 0.5, -seat_d * 0.45)
	var back_w: float = seat_w
	var back_h: float = _s(18.0)
	var back_pts := PackedVector2Array([
		back_top + Vector2(0, 0),
		back_top + Vector2(back_w, -seat_d * 0.35),
		back_top + Vector2(back_w, -back_h - seat_d * 0.35),
		back_top + Vector2(0, -back_h),
	])
	draw_colored_polygon(back_pts, Colors.VIOLET_TINT.lerp(Colors.INK, 0.18))
	draw_polyline(back_pts + PackedVector2Array([back_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Подушка — magenta-tint квадратик на основании.
	var pillow_center: Vector2 = seat_top + Vector2(seat_w * 0.18, -seat_d * 0.08)
	var pillow_rect := Rect2(pillow_center.x - _s(6.0), pillow_center.y - _s(4.0), _s(12.0), _s(8.0))
	draw_rect(pillow_rect, Colors.MAGENTA_TINT, true)
	draw_rect(pillow_rect, Colors.MAGENTA_2, false, max(0.8, _s(0.8)))
	# Торшер — рядом с диваном (правее, ближе к стене).
	var lamp_base: Vector2 = base + Vector2(_s(20.0), _s(-4.0))
	# Подставка.
	draw_rect(Rect2(lamp_base.x - _s(4.0), lamp_base.y - _s(2.0), _s(8.0), _s(2.0)), Colors.INK_SOFT, true)
	# Стойка — длинная вертикальная линия.
	var lamp_h: float = _s(38.0)
	draw_line(lamp_base, lamp_base + Vector2(0, -lamp_h), Colors.INK_SOFT, max(1.0, _s(1.5)))
	# Абажур — трапеция MUSTARD.
	var shade_top: Vector2 = lamp_base + Vector2(0, -lamp_h)
	var shade_pts := PackedVector2Array([
		shade_top + Vector2(_s(-5.0), 0),
		shade_top + Vector2(_s(5.0), 0),
		shade_top + Vector2(_s(8.0), _s(10.0)),
		shade_top + Vector2(_s(-8.0), _s(10.0)),
	])
	draw_colored_polygon(shade_pts, Colors.MUSTARD)
	draw_polyline(PackedVector2Array([shade_pts[0], shade_pts[1], shade_pts[2], shade_pts[3], shade_pts[0]]), Colors.MUSTARD_2, max(1.0, _s(1.0)))


# Мусорка под одним из задних столов + клатер на пустых столах + банки/коробки.
# Это слой ПОД furniture overlay (era-specific). Не мешает Этапу 3 — мы
# рисуем по бокам стола, а overlay — по центру натюрморта.
# Проход 3 / Этап 2: tile-координаты привязаны к новым SEAT_POSITIONS X={1,4,7},
# Y={1,4}. Pixel-сonstants — через _s().
func _draw_desk_clutter() -> void:
	# Мусорка — под задним левым столом.
	var bin_tile: Vector2 = Vector2(1.0, 1.6)
	var bin_center: Vector2 = iso_point(bin_tile)
	# Трапеция-«ведро».
	var bin_pts := PackedVector2Array([
		bin_center + Vector2(_s(-5.0), _s(-6.0)),
		bin_center + Vector2(_s(5.0), _s(-6.0)),
		bin_center + Vector2(_s(3.0), _s(6.0)),
		bin_center + Vector2(_s(-3.0), _s(6.0)),
	])
	draw_colored_polygon(bin_pts, Colors.INK_SOFT.darkened(0.10))
	draw_polyline(PackedVector2Array([bin_pts[0], bin_pts[1], bin_pts[2], bin_pts[3], bin_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Скомканная бумажка торчит сверху.
	var paper_r: float = max(2.0, _s(2.5))
	draw_circle(bin_center + Vector2(_s(-1.0), _s(-7.0)), paper_r, Colors.PAPER_2)
	draw_arc(bin_center + Vector2(_s(-1.0), _s(-7.0)), paper_r, 0, TAU, 12, Colors.INK_SOFT, max(0.6, _s(0.6)), true)
	# Стикеры по краю стола tile (5, 1) — задний центральный (новый X=5).
	var stick_anchor: Vector2 = iso_point(Vector2(5.0, 1.0)) + Vector2(_s(-22.0), _s(-6.0))
	for i in 2:
		var sx: float = stick_anchor.x + float(i) * _s(4.0)
		var sy: float = stick_anchor.y - float(i) * _s(2.0)
		var sc: Color = Colors.MUSTARD if i % 2 == 0 else Colors.LIME
		draw_rect(Rect2(sx, sy, _s(4.0), _s(5.0)), sc, true)
		draw_rect(Rect2(sx, sy, _s(4.0), _s(5.0)), sc.darkened(0.15), false, max(0.4, _s(0.4)))
	# Пицца-коробка — на переднем центральном столе (tile 5, 4), в углу.
	var pizza_anchor: Vector2 = iso_point(Vector2(5.0, 4.0)) + Vector2(_s(-26.0), _s(-3.0))
	var pizza_rect := Rect2(pizza_anchor.x, pizza_anchor.y, _s(16.0), _s(10.0))
	draw_rect(pizza_rect, Colors.PAPER_3, true)
	draw_rect(pizza_rect, Colors.ORANGE_2, false, max(1.0, _s(1.0)))
	# Полоска-сгиб посередине.
	draw_line(Vector2(pizza_rect.position.x, pizza_rect.position.y + _s(5.0)), Vector2(pizza_rect.end.x, pizza_rect.position.y + _s(5.0)), Colors.ORANGE_2, max(0.5, _s(0.5)))
	# Банка газировки — на переднем правом столе (tile 9, 4).
	var can_anchor: Vector2 = iso_point(Vector2(9.0, 4.0)) + Vector2(_s(20.0), _s(-8.0))
	var can_rect := Rect2(can_anchor.x, can_anchor.y, _s(5.0), _s(10.0))
	draw_rect(can_rect, Colors.MAGENTA, true)
	draw_rect(can_rect, Colors.INK, false, max(0.8, _s(0.8)))
	# «Этикетка».
	draw_rect(Rect2(can_rect.position.x, can_rect.position.y + _s(3.0), _s(5.0), _s(2.0)), Colors.PAPER_2, true)
	# Кружка кофе — на переднем левом столе (tile 1, 4).
	var mug_anchor: Vector2 = iso_point(Vector2(1.0, 4.0)) + Vector2(_s(20.0), _s(-4.0))
	var mug_r: float = max(2.5, _s(3.5))
	draw_circle(mug_anchor, mug_r, Colors.PAPER_2)
	draw_arc(mug_anchor, mug_r, 0, TAU, 16, Colors.INK, max(1.0, _s(1.0)), true)
	draw_arc(mug_anchor + Vector2(_s(4.0), 0), max(1.5, _s(2.0)), -PI * 0.4, PI * 0.4, 8, Colors.INK, max(1.0, _s(1.0)), true)
	# Стопка бумаг — на заднем правом столе (tile 9, 1).
	var pap_anchor: Vector2 = iso_point(Vector2(9.0, 1.0)) + Vector2(_s(-24.0), _s(-2.0))
	for i in 3:
		var py: float = pap_anchor.y + float(i) * _s(-1.0)
		var px: float = pap_anchor.x + float(i % 2) * _s(1.0)
		var pr := Rect2(px, py, _s(10.0), _s(6.0))
		draw_rect(pr, Colors.PAPER_2, true)
		draw_rect(pr, Colors.INK_SOFT, false, max(0.5, _s(0.5)))


# --- Сотрудники как Control'ы (аватары) ---

func _rebuild_seats() -> void:
	for c in _avatars.values():
		(c as Node).queue_free()
	_avatars.clear()
	queue_redraw()
	# Проход 2 / Этап 1 (Артдир): Y-sort. Сортируем seats ASC по y (затем x) —
	# задний ряд (y=1) рисуется первым, передний (y=3) последним → передний
	# поверх заднего при перекрытии. Godot 4: порядок children = порядок draw.
	var ordered_indices: Array[int] = []
	for i in min(GameState.team.size(), SEAT_POSITIONS.size()):
		ordered_indices.append(i)
	ordered_indices.sort_custom(func(a: int, b: int) -> bool:
		var ta: Vector2 = SEAT_POSITIONS[a]
		var tb: Vector2 = SEAT_POSITIONS[b]
		if ta.y != tb.y:
			return ta.y < tb.y
		return ta.x < tb.x)
	for i in ordered_indices:
		var emp: Employee = GameState.team[i]
		var seat: Vector2 = SEAT_POSITIONS[i]
		var avatar := _make_seated_avatar(emp, seat)
		add_child(avatar)
		_avatars[emp.id] = avatar


func _make_seated_avatar(emp: Employee, tile: Vector2) -> Control:
	# Проход 2 / Этап 1 (Артдир): size_px=48 (было 56). SVG native — 96×96, поэтому
	# **обязательно** фиксируем wrap.size в (48,48) и НЕ ставим PRESET_FULL_RECT
	# у TextureRect — иначе TextureRect раздуется до родительского Button (а тот
	# через theme content_margin может уехать до 96px) и аватары наезжают на столы.
	# wrap.clip_contents=true — последний рубеж: даже если что-то перебило size,
	# не выйдет за 48px квадрат.
	#
	# Проход 3 / Этап 4 (Внук, «человечки глубже»): wrap получает pivot=centre +
	# мы навешиваем _AvatarOverlay (моргание + детерминированный «шарф») поверх
	# SVG. Поза определяется в _update_avatar_pose(): working (наклон ~2°),
	# resting (прямо, дышит), low_morale (съёжен). Состояния переключаются
	# signals project_started/released, morale_changed, team_changed.
	var size_px: int = 48
	var wrap := Button.new()
	wrap.flat = true
	wrap.focus_mode = Control.FOCUS_NONE
	wrap.custom_minimum_size = Vector2(size_px, size_px)
	wrap.size = Vector2(size_px, size_px)
	# Проход 3 / Этап 4: pivot = центр-низ (точка опоры — «шея»), чтобы наклон
	# вращал голову вокруг плечей, а не вокруг угла. Y=size_px (нижний край) —
	# работает с tilt 0.04 rad без визуального «прыжка» головы вбок.
	wrap.pivot_offset = Vector2(size_px / 2.0, size_px)
	wrap.clip_contents = true
	# Позиционирование: центр над столом, чуть выше. _relayout_seats применит
	# offset = -(0.6 × size) = -28 (сидит за столом, ноги скрыты столом).
	wrap.set_meta("tile", tile)
	wrap.set_meta("emp_id", emp.id)
	# Проход 3 / Этап 4: meta-флаги для текущей позы (для idempotence). Без них
	# каждый _on_week_tick применял бы tween поверх tween, тратя CPU и плодя
	# мерцание. См. _update_avatar_pose.
	wrap.set_meta("pose", "")
	wrap.pressed.connect(_on_seat_pressed.bind(emp.id))
	# Проход 2 / Этап 3 (stretch): tooltip — закрывает known issue Этапа 2.
	# Игрок hover'ом видит «Имя — роль» без открытия employee_modal.
	wrap.tooltip_text = "%s — %s" % [emp.employee_name, _role_hint_for(emp)]
	# Аватар-изображение — переиспользуем глобальный helper из родительского UI
	# (но StudioRoom самостоятелен, поэтому создаём здесь).
	var svg_path: String = _avatar_svg_for(emp.id)
	if ResourceLoader.exists(svg_path):
		var tex := TextureRect.new()
		tex.texture = load(svg_path)
		tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.custom_minimum_size = Vector2(size_px, size_px)
		tex.size = Vector2(size_px, size_px)
		# Анкер TOP_LEFT (без PRESET_FULL_RECT) — TextureRect занимает ровно
		# 48×48 в углу wrap'а; SVG скейлится через STRETCH_KEEP_ASPECT_CENTERED.
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(tex)
	else:
		var lbl := Label.new()
		lbl.theme_type_variation = "h3"
		lbl.text = emp.employee_name.substr(0, 1).to_upper()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(lbl)
	# Проход 3 / Этап 4: оверлей поверх SVG — рисует «шарф» (детерм. цвет по
	# emp.id) и моргание (короткая чёрная полоска по глазам). SVG портреты
	# уже разные, но шарф разводит цветовое впечатление 6 столов даже если
	# двое сотрудников разделяют один SVG (4 SVG × 6 seat'ов).
	var overlay := _AvatarOverlay.new()
	overlay.size = Vector2(size_px, size_px)
	overlay.custom_minimum_size = Vector2(size_px, size_px)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.scarf_color = _scarf_color_for(emp.id)
	wrap.add_child(overlay)
	wrap.set_meta("overlay", overlay)
	# Запустить blink-loop (раз в 3-5с короткое моргание).
	_start_blink_loop(overlay)
	# Установить начальную позу. Без активного проекта — resting (дышит).
	_update_avatar_pose_for_emp(emp)
	return wrap


func _avatar_svg_for(employee_id: String) -> String:
	const PATHS: Array[String] = [
		"res://assets/characters/alisa.svg",
		"res://assets/characters/anya.svg",
		"res://assets/characters/dima.svg",
		"res://assets/characters/igor.svg",
	]
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return PATHS[h % PATHS.size()]


# Проход 3 / Этап 4: цвет «шарфа» аватара — детерминированно по emp.id.
# Разводит цветовое впечатление 6 столов даже если двое разделяют один SVG.
func _scarf_color_for(employee_id: String) -> Color:
	var palette: Array[Color] = [Colors.MAGENTA, Colors.BLUE, Colors.LIME, Colors.MUSTARD, Colors.ORANGE, Colors.VIOLET]
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return palette[h % palette.size()]


# Проход 3 / Этап 4: blink-loop оверлея. Раз в 3-5 сек короткая чёрная
# полоска по eye-line на 80мс — «моргает». Рекурсивно перезапускает себя.
func _start_blink_loop(overlay: Control) -> void:
	if not is_instance_valid(overlay):
		return
	var delay: float = randf_range(3.0, 5.0)
	var t: SceneTreeTimer = get_tree().create_timer(delay)
	t.timeout.connect(func() -> void:
		if not is_instance_valid(overlay):
			return
		overlay.set("blinking", true)
		overlay.queue_redraw()
		var t2: SceneTreeTimer = get_tree().create_timer(0.08)
		t2.timeout.connect(func() -> void:
			if not is_instance_valid(overlay):
				return
			overlay.set("blinking", false)
			overlay.queue_redraw()
			_start_blink_loop(overlay)))


# Проход 3 / Этап 4: поза аватара по состоянию сотрудника.
# - low_morale (morale < 30): чуть «съёжен», лёгкий наклон назад.
# - working (есть активный проект): наклон вперёд «печатает».
# - resting (нет проекта): прямо, без наклона.
# Meta «pose» хранит текущую позу, чтобы не запускать tween поверх tween
# (CPU + мерцание). Без изменений — выходим.
func _update_avatar_pose_for_emp(emp: Employee) -> void:
	if emp == null or not _avatars.has(emp.id):
		return
	var wrap = _avatars[emp.id]
	if wrap == null or not is_instance_valid(wrap):
		return
	var ctrl: Control = wrap as Control
	var new_pose: String = "resting"
	if emp.morale < 30.0:
		new_pose = "low_morale"
	elif GameState.has_active_project():
		new_pose = "working"
	var prev_pose: String = String(ctrl.get_meta("pose", ""))
	if prev_pose == new_pose:
		return
	ctrl.set_meta("pose", new_pose)
	var tw: Tween = ctrl.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	match new_pose:
		"working":
			tw.tween_property(ctrl, "rotation", 0.04, 0.25)
			tw.parallel().tween_property(ctrl, "scale", Vector2.ONE, 0.25)
		"low_morale":
			tw.tween_property(ctrl, "rotation", -0.05, 0.3)
			tw.parallel().tween_property(ctrl, "scale", Vector2(0.92, 0.92), 0.3)
		_:
			tw.tween_property(ctrl, "rotation", 0.0, 0.25)
			tw.parallel().tween_property(ctrl, "scale", Vector2.ONE, 0.25)


func _update_all_avatar_poses() -> void:
	for emp in GameState.team:
		_update_avatar_pose_for_emp(emp)


# Проход 2 / Этап 3 (stretch): роль по доминирующему скиллу — для tooltip.
# Дублирует _role_hint_for_employee из phase_0_ui.gd, чтобы StudioRoom оставался
# самостоятельной сценой (не тянет родителя через get_parent()).
func _role_hint_for(emp: Employee) -> String:
	var best_stage: String = ""
	var best_value: float = -1.0
	for stage in ["design", "code", "art", "sound"]:
		var v: float = emp.skill_for(stage)
		if v > best_value:
			best_value = v
			best_stage = stage
	if best_value < 0.55:
		return "универсал"
	match best_stage:
		"design": return "дизайнер"
		"code":   return "программист"
		"art":    return "художник"
		"sound":  return "звуковик"
	return "член команды"


# P10-B1: позиции аватаров/маркеров/бэйджей пересчитываются только при
# изменении геометрии (resized signal + team_changed + создание новых маркеров).
# Раньше _process обходил все три словаря каждый кадр (18 итераций × 60fps =
# 1080 пересчётов/сек впустую). Теперь _relayout_seats дёргается signal-driven.
func _relayout_seats() -> void:
	# Сидушки позиционируем после первого draw (когда _origin корректен).
	# Проход 2 / Этап 1 ревью: _relayout_seats через call_deferred срабатывал
	# ДО первого _draw, где вычисляется _origin = (size.x/2, 40). На момент
	# первого layout _origin == (0,0) → аватары оказывались в верхнем-левом
	# углу карточки СТУДИЯ, не на тайлах. Антон видел это на F5 как
	# «студия разъезжается». Синхронизируем _origin прямо здесь — тот же
	# расчёт что в _draw. Гарантия что аватары на тайлах с первого кадра.
	# Проход 3 / Этап 2: re-compute scale здесь тоже — _relayout_seats может быть
	# вызван до первого _draw (через call_deferred в _ready). Без этого аватары
	# окажутся на iso_point() со старыми TILE_W=80, не совпадающими с тем что
	# _draw нарисует на этом же frame. Origin — та же формула что в _draw.
	_refresh_iso_scale()
	var floor_depth: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * TILE_D * 0.5
	var content_h: float = floor_depth + WALL_HEIGHT
	var top_pad: float = max(12.0, (size.y - content_h) * 0.5)
	_origin = Vector2(size.x / 2.0, WALL_HEIGHT + top_pad)
	# P2: игнорируем аватары, которые в процессе fade-out (увольнение) —
	# им tween двигает position.y, не перетираем.
	for emp_id in _avatars.keys():
		var ctrl: Control = _avatars[emp_id]
		if ctrl == null or not is_instance_valid(ctrl):
			continue
		# Если modulate.a < 1.0 — fade-out идёт, не двигаем.
		if ctrl.modulate.a < 0.99:
			continue
		var tile: Vector2 = ctrl.get_meta("tile")
		var iso_pos: Vector2 = iso_point(tile)
		# Проход 2 / Этап 1 (Артдир): offset = -28 ≈ 60% от 48px высоты аватара.
		# Аватар сидит **за** столом — голова + плечи видны над столом, ноги
		# скрыты столом. iso_point(tile) даёт центр стола в screen-space.
		ctrl.position = iso_pos - ctrl.size / 2.0 - Vector2(0, 28)
	# P2: life event markers следуют за аватарами.
	for emp_id in _life_event_markers.keys():
		var marker: Control = _life_event_markers[emp_id]
		if marker == null or not is_instance_valid(marker):
			continue
		if not _avatars.has(emp_id):
			continue
		var avatar: Control = _avatars[emp_id]
		if avatar == null or not is_instance_valid(avatar):
			continue
		marker.position = avatar.position + Vector2(avatar.size.x - marker.size.x, -20.0)
	# P3: stage-бэйджи слева-сверху над аватаром (не пересекаются с life-marker
	# справа и work-tick по центру).
	for emp_id in _stage_badges.keys():
		var badge: Control = _stage_badges[emp_id]
		if badge == null or not is_instance_valid(badge):
			continue
		if not _avatars.has(emp_id):
			continue
		var av: Control = _avatars[emp_id]
		if av == null or not is_instance_valid(av):
			continue
		# Левый-верх над аватаром: offset (-12, -20) от позиции, как в спеке Артдира.
		badge.position = av.position + Vector2(-12.0, -20.0)
	# P3-долг (Редактор P2.2): plaque-layout убран из _process. Теперь дёргается
	# только на resized signal (см. _ready) + один раз в _ensure_project_poster.


func _on_seat_pressed(employee_id: String) -> void:
	employee_clicked.emit(employee_id)


# --- Signals ---

func _on_team_changed() -> void:
	# P2: вместо тупого _rebuild_seats() — точечно: новые pop-in анимируются,
	# существующие остаются. Удаление обрабатывается _on_employee_left (fade-out).
	var current_ids: Array[String] = []
	for emp in GameState.team:
		current_ids.append(emp.id)
	# Добавленные: в current, но не в _seen_emp_ids.
	var added: Array[String] = []
	for id in current_ids:
		if not _seen_emp_ids.has(id):
			added.append(id)
	# Идентификация удалённых — обработана через employee_left signal (fade-out
	# с _avatars.erase). На этом этапе если что-то осталось — это рассинхрон.
	# Для безопасности: добавим новых аватаров.
	for emp_id in added:
		var emp: Employee = GameState.find_employee(emp_id)
		if emp == null:
			continue
		# Подбираем первый свободный seat.
		var seat_idx: int = -1
		for i in SEAT_POSITIONS.size():
			# Свободный — если на этом seat'е нет аватара.
			var occupied: bool = false
			for existing_id in _avatars.keys():
				var existing: Control = _avatars[existing_id]
				if existing != null and existing.has_meta("tile") and existing.get_meta("tile") == SEAT_POSITIONS[i]:
					occupied = true
					break
			if not occupied:
				seat_idx = i
				break
		if seat_idx < 0:
			continue
		var avatar := _make_seated_avatar(emp, SEAT_POSITIONS[seat_idx])
		add_child(avatar)
		_avatars[emp.id] = avatar
		_animate_new_avatar(avatar)
		# P3: если идёт активный проект — спавним stage-бэйдж для нового сотрудника.
		if GameState.has_active_project():
			_create_stage_badge_for(emp.id)
	_seen_emp_ids = current_ids
	queue_redraw()
	# P10-B1: relayout новых аватаров (раньше делалось в _process автоматически).
	_relayout_seats()


# Pop-in нового аватара + lime «+» glyph над головой.
func _animate_new_avatar(avatar: Control) -> void:
	if avatar == null:
		return
	avatar.modulate.a = 0.0
	avatar.scale = Vector2(0.5, 0.5)
	avatar.pivot_offset = avatar.size / 2.0
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(avatar, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw.tween_property(avatar, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	# `+` lime over-head — спавним отдельный label через _spawn_overhead_glyph.
	_spawn_overhead_glyph(avatar, "+", Colors.LIME_2, 1.2)


func _on_project_started(_project) -> void:
	# P3: плакат проекта на правой стене — fade-in 0.4с.
	_ensure_project_poster_visible()
	# Сразу спавним stage-бэйджи (если ещё не созданы) и обновляем dominant_stage.
	_ensure_stage_badges()
	# Проход 3 / Этап 4: переключаем всех в позу «работает» (лёгкий наклон).
	_update_all_avatar_poses()


func _on_project_progressed(_project) -> void:
	# Каждую неделю случайному сотруднику — work-tick.
	_spawn_random_tick()
	# P3: проверяем смену dominant_stage — если изменилась, fade-перекраска бэйджей.
	_refresh_stage_badges()
	# Плакат — обновляем stage-полоску под текущую dominant_stage.
	_refresh_poster_stage_strip()
	# P5: обновляем 4 мини-полоски прогресса на плакате (анимированный fill).
	_refresh_poster_stage_bars()


func _on_project_released(_rg) -> void:
	# P2: celebration — все аватары jump + конфетти.
	_play_release_celebration()
	# P3: бэйджи скрываем (проект окончен).
	_hide_all_stage_badges()
	# Плакат — fade-out через 1.5с после celebration (даём конфетти долететь).
	_hide_project_poster_delayed()
	# Проход 3 / Этап 4: после celebration возвращаем всех в позу «отдыхает».
	# Небольшая задержка — даём jump-tween в _play_release_celebration отыграть
	# (он длится ~0.3с), потом переключаем pose. Без задержки rotation-tween
	# из _update_avatar_pose накатывался бы на jump position-tween и Y-шёл криво.
	var t := Timer.new()
	t.one_shot = true
	t.wait_time = 0.4
	add_child(t)
	t.start()
	t.timeout.connect(func():
		_update_all_avatar_poses()
		if is_instance_valid(t):
			t.queue_free())


func _on_employee_left(employee: Employee, _reason: String) -> void:
	# P2: fade-out + scale + slide вниз, затем queue_free.
	if not _avatars.has(employee.id):
		return
	var avatar: Control = _avatars[employee.id]
	if avatar == null or not is_instance_valid(avatar):
		_avatars.erase(employee.id)
		return
	# Убираем life event marker если был.
	if _life_event_markers.has(employee.id):
		var marker: Control = _life_event_markers[employee.id]
		if is_instance_valid(marker):
			marker.queue_free()
		_life_event_markers.erase(employee.id)
	# P3: убираем stage-бэйдж параллельно с fade аватара.
	if _stage_badges.has(employee.id):
		var badge: Control = _stage_badges[employee.id]
		if is_instance_valid(badge):
			var btw: Tween = create_tween()
			btw.tween_property(badge, "modulate:a", 0.0, Spacing.MOTION_BASE)
			btw.tween_callback(func():
				if is_instance_valid(badge):
					badge.queue_free())
		_stage_badges.erase(employee.id)
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(avatar, "modulate:a", 0.0, 1.5)
	tw.tween_property(avatar, "scale", Vector2(0.7, 0.7), 1.5)
	tw.tween_property(avatar, "position:y", avatar.position.y + 40.0, 1.5)
	tw.chain().tween_callback(func():
		if is_instance_valid(avatar):
			avatar.queue_free())
	_avatars.erase(employee.id)
	# Сразу обновляем _seen_emp_ids чтобы _on_team_changed не подумал что emp всё ещё тут.
	_seen_emp_ids.erase(employee.id)


# Проход 3 / Этап 4: morale пересекла порог 30 → переключить позу аватара
# (low_morale ↔ resting/working). Сигнал из GameState — (employee, delta, reason).
func _on_morale_changed(employee: Employee, _delta: float, _reason: String) -> void:
	if employee == null:
		return
	_update_avatar_pose_for_emp(employee)


func _on_life_event_pending(event: Dictionary) -> void:
	var emp_id: String = String(event.get("employee_id", ""))
	if emp_id == "":
		return
	if not _avatars.has(emp_id):
		return
	# Если маркер уже есть — не дублируем.
	if _life_event_markers.has(emp_id):
		return
	var avatar: Control = _avatars[emp_id]
	if avatar == null or not is_instance_valid(avatar):
		return
	var marker := _make_life_event_marker()
	add_child(marker)
	# Позиционируем над аватаром (чуть выше +offset).
	marker.position = avatar.position + Vector2(avatar.size.x - marker.size.x, -20.0)
	_life_event_markers[emp_id] = marker
	# Маркер постоянный — без tween до resolve. Но pop-in делаем.
	marker.modulate.a = 0.0
	marker.scale = Vector2(0.6, 0.6)
	marker.pivot_offset = marker.size / 2.0
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(marker, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw.tween_property(marker, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	# P3: пока life-event активен — скрываем stage-бэйдж этого сотрудника.
	_hide_stage_badge_for(emp_id)


func _on_life_event_resolved(event: Dictionary, _choice_key: String) -> void:
	var emp_id: String = String(event.get("employee_id", ""))
	if emp_id == "" or not _life_event_markers.has(emp_id):
		return
	var marker: Control = _life_event_markers[emp_id]
	if marker == null or not is_instance_valid(marker):
		_life_event_markers.erase(emp_id)
		return
	var tw: Tween = create_tween()
	tw.tween_property(marker, "modulate:a", 0.0, 0.4)
	tw.tween_callback(func():
		if is_instance_valid(marker):
			marker.queue_free())
	_life_event_markers.erase(emp_id)
	# P3: восстанавливаем stage-бэйдж (если активный проект и сотрудник доступен).
	_show_stage_badge_for(emp_id)


# Публичный метод — звезда тренировки над аватаром. Вызывается из phase_0_ui
# когда тренировка завершилась.
func on_employee_trained(emp_id: String, stage: String) -> void:
	if not _avatars.has(emp_id):
		return
	var avatar: Control = _avatars[emp_id]
	if avatar == null or not is_instance_valid(avatar):
		return
	var color: Color = Colors.for_stage(stage)
	_spawn_overhead_glyph(avatar, "★", color, 1.2)


# Универсальный overhead glyph (Label с шрифтом h3, цвет, lifetime). Используется
# для +найма (`+` lime) и звезды тренировки (`★` цвет stage).
func _spawn_overhead_glyph(avatar: Control, text: String, color: Color, lifetime: float) -> void:
	if avatar == null:
		return
	var lbl := Label.new()
	lbl.text = text
	lbl.theme_type_variation = "h3"
	lbl.add_theme_color_override("font_color", color)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lbl)
	# Позиция: над аватаром.
	await get_tree().process_frame
	if not is_instance_valid(lbl):
		return
	lbl.position = avatar.position + Vector2((avatar.size.x - lbl.size.x) / 2.0, -16.0)
	lbl.modulate.a = 0.0
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 1.0, lifetime * 0.3)
	tw.tween_property(lbl, "modulate:a", 0.0, lifetime * 0.7).set_delay(lifetime * 0.3)
	tw.tween_property(lbl, "position:y", lbl.position.y - 40.0, lifetime)
	tw.chain().tween_callback(lbl.queue_free)


# `!` маркер на постоянку (визуально как work-tick, но не fade'ится).
func _make_life_event_marker() -> Control:
	var wrap := Control.new()
	var diameter: int = 24
	wrap.custom_minimum_size = Vector2(diameter, diameter)
	wrap.size = Vector2(diameter, diameter)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var circle := _CircleDraw.new()
	circle.diameter = diameter
	circle.color = Colors.MAGENTA
	circle.position = Vector2.ZERO
	circle.size = Vector2(diameter, diameter)
	wrap.add_child(circle)
	var glyph := Label.new()
	glyph.text = "!"
	glyph.theme_type_variation = "h3"
	glyph.add_theme_color_override("font_color", Colors.PAPER_2)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.size = Vector2(diameter, diameter)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(glyph)
	return wrap


# Релиз: все аватары jump + конфетти.
func _play_release_celebration() -> void:
	# Jump каждого аватара со случайной задержкой 0-100ms.
	for emp_id in _avatars.keys():
		var avatar: Control = _avatars[emp_id]
		if avatar == null or not is_instance_valid(avatar):
			continue
		var delay: float = _rng.randf_range(0.0, 0.1)
		var start_y: float = avatar.position.y
		var tw: Tween = create_tween().set_trans(Tween.TRANS_QUART)
		tw.tween_interval(delay)
		tw.tween_property(avatar, "position:y", start_y - 16.0, 0.15).set_ease(Tween.EASE_OUT)
		tw.tween_property(avatar, "position:y", start_y, 0.15).set_ease(Tween.EASE_IN)
	# Конфетти — 8-12 ColorRect-квадратиков 4×4px, разные stage-цвета, падают вниз.
	var count: int = _rng.randi_range(8, 12)
	var stage_colors: Array[Color] = [Colors.BLUE, Colors.VIOLET, Colors.ORANGE, Colors.LIME, Colors.MAGENTA, Colors.MUSTARD]
	for _i in count:
		var c := ColorRect.new()
		c.size = Vector2(4, 4)
		c.color = stage_colors[_rng.randi() % stage_colors.size()]
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
		# Стартуем сверху по случайной x.
		c.position = Vector2(_rng.randf_range(size.x * 0.2, size.x * 0.8), 40.0)
		var target_y: float = c.position.y + _rng.randf_range(120.0, 220.0)
		var target_x: float = c.position.x + _rng.randf_range(-40.0, 40.0)
		var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
		tw.tween_property(c, "position:y", target_y, 1.0)
		tw.tween_property(c, "position:x", target_x, 1.0)
		tw.tween_property(c, "modulate:a", 0.0, 1.0)
		tw.chain().tween_callback(c.queue_free)


func _on_week_tick(week: int) -> void:
	# Перерисовка era-wall (цвет может меняться).
	queue_redraw()
	# P3: детект смены эры — cross-fade мебели 0.8с между двумя overlay'ями.
	var current_era_id: String = String(EraManager.current_era().get("id", ""))
	if current_era_id != "" and current_era_id != _drawn_era_id:
		_start_era_furniture_crossfade(current_era_id)
	# Проход 2 / Этап 1 (Артдир): idle-микроанимация — каждый ~3-й tick случайному
	# аватару body-bounce (modulate.a 1 → 0.92 → 1). Третий канал «время идёт»
	# даже когда проекта нет (без проекта work-ticks не спавнятся).
	if week % 3 == 0 and not _avatars.is_empty():
		_play_idle_microanim()


# Body-bounce одного случайного аватара. Лёгкий fade модуляции — «дышит».
# 0.92×1.0× не сильный, чтобы не привлекать лишнего внимания.
func _play_idle_microanim() -> void:
	var ids: Array = _avatars.keys()
	if ids.is_empty():
		return
	var pick_id: String = String(ids[_rng.randi() % ids.size()])
	var avatar: Control = _avatars.get(pick_id)
	if avatar == null or not is_instance_valid(avatar):
		return
	# Пропускаем если уже в fade-out / другой анимации (modulate.a меньше 1).
	if avatar.modulate.a < 0.99:
		return
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(avatar, "modulate:a", 0.92, Spacing.MOTION_FAST)
	tw.tween_property(avatar, "modulate:a", 1.0, Spacing.MOTION_FAST)


# --- Work-ticks (HANDOFF §9.3 + P2 §«Расширение work-ticks») ---

func _spawn_random_tick() -> void:
	if GameState.team.is_empty():
		return
	if not GameState.has_active_project():
		return
	var emp_idx: int = _rng.randi() % min(GameState.team.size(), SEAT_POSITIONS.size())
	var emp: Employee = GameState.team[emp_idx]
	if not emp.is_available():
		return
	var project: Project = GameState.current_project
	var stage: String = project.dominant_stage()
	# P2: тип tick определяется по правилам Артдира.
	#  - bug (12%) — если quality.code < 30 на code/art stage; 4% базово.
	#  - debug (5%) — если bug на code-stage И quality.code > 50.
	#  - research (8% на старте, 30% на design в первые 2 недели).
	# P10-D1: шкала quality НЕ 0-1, а ~0-600+ (DevelopmentSim QUALITY_PER_SKILL=9.0).
	# Раньше threshold 0.4/0.7 → bug-tick никогда не срабатывал в late-game (quality
	# уходит за единицы уже на 2-ю неделю). Возвращаем к спеке: 30/50.
	var weeks_in_dev: int = project.weeks_in_dev(TimeManager.current_week)
	var quality_code: float = float(project.quality.get("code", 0.0))
	var tick_type: String = stage
	var multiplier: int = max(1, int(emp.skill_for(stage) * 4.0))
	# Research priority (start phase).
	if weeks_in_dev < 2 and stage == "design":
		if _rng.randf() < 0.30:
			tick_type = "research"
			multiplier = 1
	elif _rng.randf() < 0.08 and weeks_in_dev < 2:
		tick_type = "research"
		multiplier = 1
	else:
		# Bug / debug проверки.
		var bug_chance: float = 0.04
		if (stage == "code" or stage == "art") and quality_code < 30.0:
			bug_chance = 0.12
		if _rng.randf() < bug_chance:
			# Debug если на code-stage и quality > 50.
			if stage == "code" and quality_code > 50.0:
				tick_type = "debug"
			else:
				tick_type = "bug"
			multiplier = 1
	_spawn_tick(emp.id, tick_type, multiplier)


func _spawn_tick(employee_id: String, tick_type: String, multiplier: int) -> void:
	if not _avatars.has(employee_id):
		return
	var anchor: Control = _avatars[employee_id]
	var tick := _make_tick(tick_type, multiplier)
	add_child(tick)
	# Старт — над головой, случайный horizontal offset.
	var jitter: Vector2 = Vector2(_rng.randf_range(-8, 8), 0)
	tick.position = anchor.position + Vector2(anchor.size.x / 2.0 - tick.size.x / 2.0, -24) + jitter
	# Анимация: pop-in scale, поднимаемся вверх, fade out.
	tick.modulate.a = 0.0
	tick.scale = Vector2(0.7, 0.7)
	tick.pivot_offset = tick.size / 2.0
	var pop := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(tick, "modulate:a", 1.0, 0.18)
	pop.parallel().tween_property(tick, "scale", Vector2.ONE, 0.18)
	var rise := create_tween().set_trans(Tween.TRANS_LINEAR)
	rise.tween_property(tick, "position:y", tick.position.y - WORK_TICK_RISE, WORK_TICK_LIFETIME)
	var fade := create_tween().set_trans(Tween.TRANS_LINEAR)
	fade.tween_property(tick, "modulate:a", 0.0, WORK_TICK_LIFETIME * 0.7).set_delay(WORK_TICK_LIFETIME * 0.3)
	# P10-A1: убираем ссылку из _ticks ДО queue_free, иначе массив копит мёртвые
	# ссылки (250+ за 4-часовую партию).
	fade.tween_callback(func():
		_ticks.erase(tick)
		if is_instance_valid(tick):
			tick.queue_free())
	_ticks.append(tick)


func _make_tick(tick_type: String, multiplier: int) -> Control:
	var wrap := Control.new()
	var diameter: int = 28
	wrap.custom_minimum_size = Vector2(diameter * 2, diameter)
	wrap.size = Vector2(diameter * 2, diameter)
	# Цвет круга по типу (HANDOFF §9.3).
	var tick_color: Color = _tick_color(tick_type)
	# Тень + круг + глиф.
	var circle := _CircleDraw.new()
	circle.diameter = diameter
	circle.color = tick_color
	circle.position = Vector2(0, 0)
	circle.size = Vector2(diameter, diameter)
	wrap.add_child(circle)
	# Глиф (символ типа) — белая буква по центру круга.
	var glyph := Label.new()
	glyph.text = _tick_glyph(tick_type)
	glyph.theme_type_variation = "h3"
	glyph.add_theme_color_override("font_color", Colors.PAPER_2)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.size = Vector2(diameter, diameter)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(glyph)
	# Множитель «×N» справа от круга.
	var mul := Label.new()
	mul.theme_type_variation = "caps"
	mul.text = "×%d" % multiplier
	mul.position = Vector2(diameter + 4, 4)
	mul.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(mul)
	return wrap


func _tick_color(tick_type: String) -> Color:
	match tick_type:
		"design", "code", "art", "sound":
			return Colors.for_stage(tick_type)
		"bug":
			return Colors.MAGENTA
		"debug":
			# P2: debug — «работа над качеством», не «проблема». Mustard вместо magenta.
			return Colors.MUSTARD
		"research":
			return Colors.MUSTARD
		_:
			return Colors.MUSTARD


func _tick_glyph(tick_type: String) -> String:
	# Лаконичные буквы — место под кастомные глифы от дизайн-агента (HANDOFF §9.3).
	match tick_type:
		"design": return "Д"
		"code":   return "К"
		"art":    return "А"
		"sound":  return "З"
		"bug":    return "!"
		"debug":  return "~"
		"research": return "?"
		_:        return "✦"


# =============================================================================
# P3: мебель по эпохам (Задача 1) — era-specific furniture overlay.
# Спека Артдира: 3 натюрморта (телетайп / 8-bit CRT / 16-bit color CRT),
# нарисованные draw-примитивами (никаких SVG), cross-fade 0.8с при смене эры.
# Cross-fade не блокирует симуляцию — work-ticks/найм/увольнения продолжают.
# Палитра только через Colors.*, никаких inline hex.
# =============================================================================

func _make_furniture_overlay(era_id: String) -> Control:
	var overlay := _FurnitureOverlay.new()
	overlay.era_id = era_id
	overlay.parent_room = self
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.clip_contents = false
	return overlay


func _start_era_furniture_crossfade(new_era_id: String) -> void:
	if new_era_id == _drawn_era_id:
		return  # защита от двойного триггера
	# Если cross-fade уже в процессе — добиваем старый мгновенно (кейс быстрых смен).
	if _furniture_overlay_next != null and is_instance_valid(_furniture_overlay_next):
		if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
			_furniture_overlay.queue_free()
		_furniture_overlay = _furniture_overlay_next
		_furniture_overlay_next = null
	# Спавним новый overlay поверх старого.
	_furniture_overlay_next = _make_furniture_overlay(new_era_id)
	_furniture_overlay_next.modulate.a = 0.0
	add_child(_furniture_overlay_next)
	# P3-ревью Редактора (P1.2 z-order): новый overlay при cross-fade нужно
	# положить под project poster и под аватары, чтобы не выглядывал поверх
	# плаката/голов. Целевой индекс — сразу после `_furniture_overlay` (старый).
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
		move_child(_furniture_overlay_next, _furniture_overlay.get_index() + 1)
	# Cross-fade 0.8с параллельно. Не блокирует — без await.
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_LINEAR)
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
		tw.tween_property(_furniture_overlay, "modulate:a", 0.0, 0.8)
	tw.tween_property(_furniture_overlay_next, "modulate:a", 1.0, 0.8)
	# По завершении: старый free, next становится текущим.
	tw.chain().tween_callback(_finalize_era_crossfade.bind(new_era_id))


func _finalize_era_crossfade(new_era_id: String) -> void:
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
		_furniture_overlay.queue_free()
	_furniture_overlay = _furniture_overlay_next
	_furniture_overlay_next = null
	_drawn_era_id = new_era_id


# =============================================================================
# P3: stage-бэйджи (Задача 2) — постоянный значок 16×16 над аватаром.
# Слева-сверху от головы (offset -12,-20) — не конфликтует с life-event (справа)
# и work-tick (центр). Цвет/глиф = dominant_stage проекта. Все 6 одинаковые —
# команда синхронизирована. Скрыт: без проекта / в life event / на тренировке.
# =============================================================================

func _ensure_stage_badges() -> void:
	if not GameState.has_active_project():
		_last_drawn_stage = ""
		return
	var project: Project = GameState.current_project
	var stage: String = project.dominant_stage()
	_last_drawn_stage = stage
	for emp_id in _avatars.keys():
		if not _stage_badges.has(emp_id):
			_create_stage_badge_for(emp_id)


func _create_stage_badge_for(emp_id: String) -> void:
	if not GameState.has_active_project():
		return
	if _stage_badges.has(emp_id):
		return
	if not _avatars.has(emp_id):
		return
	var project: Project = GameState.current_project
	var stage: String = project.dominant_stage()
	var badge := _make_stage_badge(stage)
	add_child(badge)
	# Сразу позиционируем (точная позиция перерисуется в _process на след. кадре).
	var avatar: Control = _avatars[emp_id]
	if avatar != null and is_instance_valid(avatar):
		badge.position = avatar.position + Vector2(-12.0, -20.0)
	# Скрыт ли сотрудник под life-event — тогда badge сразу невидим.
	var hidden_by_event: bool = _life_event_markers.has(emp_id)
	if hidden_by_event:
		badge.modulate.a = 0.0
	else:
		# Pop-in fade.
		badge.modulate.a = 0.0
		var tw: Tween = create_tween()
		tw.tween_property(badge, "modulate:a", 1.0, Spacing.MOTION_BASE)
	_stage_badges[emp_id] = badge


func _make_stage_badge(stage: String) -> Control:
	var wrap := Control.new()
	var diameter: int = 16
	wrap.size = Vector2(diameter, diameter)
	wrap.custom_minimum_size = Vector2(diameter, diameter)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.pivot_offset = Vector2(diameter, diameter) * 0.5
	var circle := _CircleDraw.new()
	circle.diameter = diameter
	circle.color = Colors.for_stage(stage)
	circle.position = Vector2.ZERO
	circle.size = Vector2(diameter, diameter)
	wrap.add_child(circle)
	# Глиф (Д/К/А/З) — белая буква по центру.
	var glyph := Label.new()
	glyph.text = _stage_glyph(stage)
	glyph.theme_type_variation = "xs"
	glyph.add_theme_color_override("font_color", Colors.PAPER_2)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.size = Vector2(diameter, diameter)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(glyph)
	# Метим текущую стадию (для рефреша).
	wrap.set_meta("stage", stage)
	return wrap


func _stage_glyph(stage: String) -> String:
	match stage:
		"design": return "Д"
		"code":   return "К"
		"art":    return "А"
		"sound":  return "З"
		_:        return "·"


func _refresh_stage_badges() -> void:
	# Смена dominant_stage → fade-перекраска всех бэйджей разом.
	if not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	var new_stage: String = project.dominant_stage()
	if new_stage == _last_drawn_stage:
		return
	_last_drawn_stage = new_stage
	# Для каждого бэйджа: fade alpha 1→0→1 с пересборкой circle.color + glyph в нуле.
	for emp_id in _stage_badges.keys():
		var badge: Control = _stage_badges[emp_id]
		if badge == null or not is_instance_valid(badge):
			continue
		# Не трогаем бэйджи, скрытые под life-event (visible_a=0): они вернутся сами.
		if _life_event_markers.has(emp_id):
			# Только обновим meta — при resolve fade-in уже с новым цветом.
			badge.set_meta("stage", new_stage)
			# Сразу перекрашиваем (badge невидим — не «прыгнет»).
			_recolor_stage_badge(badge, new_stage)
			continue
		var tw: Tween = create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(badge, "modulate:a", 0.0, Spacing.MOTION_BASE * 0.5)
		tw.tween_callback(_recolor_stage_badge.bind(badge, new_stage))
		tw.tween_property(badge, "modulate:a", 1.0, Spacing.MOTION_BASE * 0.5)


func _recolor_stage_badge(badge: Control, stage: String) -> void:
	if badge == null or not is_instance_valid(badge):
		return
	# Внутри — _CircleDraw и Label. Перекрашиваем оба.
	for child in badge.get_children():
		if child is _CircleDraw:
			(child as _CircleDraw).color = Colors.for_stage(stage)
			(child as _CircleDraw).queue_redraw()
		elif child is Label:
			(child as Label).text = _stage_glyph(stage)
	badge.set_meta("stage", stage)


func _hide_stage_badge_for(emp_id: String) -> void:
	if not _stage_badges.has(emp_id):
		return
	var badge: Control = _stage_badges[emp_id]
	if badge == null or not is_instance_valid(badge):
		return
	var tw: Tween = create_tween()
	tw.tween_property(badge, "modulate:a", 0.0, Spacing.MOTION_BASE)


func _show_stage_badge_for(emp_id: String) -> void:
	if not GameState.has_active_project():
		return
	if not _avatars.has(emp_id):
		return
	if not _stage_badges.has(emp_id):
		# Может ещё не создан (сотрудник нанят без active project, потом project_started).
		_create_stage_badge_for(emp_id)
		return
	var badge: Control = _stage_badges[emp_id]
	if badge == null or not is_instance_valid(badge):
		return
	# Если стадия успела поменяться пока был скрыт — пересоберём цвет.
	var stage: String = GameState.current_project.dominant_stage()
	_recolor_stage_badge(badge, stage)
	var tw: Tween = create_tween()
	tw.tween_property(badge, "modulate:a", 1.0, Spacing.MOTION_BASE)


func _hide_all_stage_badges() -> void:
	for emp_id in _stage_badges.keys():
		var badge: Control = _stage_badges[emp_id]
		if badge == null or not is_instance_valid(badge):
			continue
		var tw: Tween = create_tween()
		tw.tween_property(badge, "modulate:a", 0.0, Spacing.MOTION_BASE)
		tw.tween_callback(func():
			if is_instance_valid(badge):
				badge.queue_free())
	_stage_badges.clear()
	_last_drawn_stage = ""


# =============================================================================
# P3: плакат проекта (Задача 3) — на правой стене, 120×80, paper-фон, ink-border,
# stage-полоска внизу. fade-in на project_started (0.4с), fade-out через 1.5с
# после релиз-celebration (0.6с). Z-order: ниже work-ticks, выше desks.
# =============================================================================

const POSTER_W: float = 120.0
const POSTER_H: float = 80.0
const POSTER_PADDING: float = 8.0


func _ensure_project_poster() -> void:
	if _project_poster != null and is_instance_valid(_project_poster):
		return
	_project_poster = _ProjectPoster.new()
	(_project_poster as _ProjectPoster).set_room(self)
	_project_poster.size = Vector2(POSTER_W, POSTER_H)
	_project_poster.custom_minimum_size = Vector2(POSTER_W, POSTER_H)
	# Проход 2 / Этап 2 (Артдир правило 8): плакат кликабелен. STOP — съедает
	# клик, не пропуская дальше. gui_input — детект клика → emit signal.
	_project_poster.mouse_filter = Control.MOUSE_FILTER_STOP
	_project_poster.gui_input.connect(_on_poster_gui_input)
	_project_poster.tooltip_text = "Подробности проекта (клик)"
	_project_poster.modulate.a = 0.0
	# Добавляем ПОСЛЕ furniture overlay, но позже его аватары/бэйджи родятся —
	# чтобы плакат остался на правой стене, под аватарами по визуальной глубине.
	# Z-order GUI: parent.add_child order = back→front. Plaque add_child СЕЙЧАС,
	# avatars и бэйджи добавляются после ready через _on_team_changed — они окажутся
	# выше. Это соответствует правилу #6 Артдира (plaque между desks и avatars).
	add_child(_project_poster)
	_layout_project_poster()


func _on_poster_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			project_poster_clicked.emit()
			get_viewport().set_input_as_handled()


func _layout_project_poster() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	# Правая стена идёт от _origin (центр верх) вправо до iso_point(FLOOR_TILES_X, 0).
	# Помещаем плакат «на стене»: ближе к фронт-углу комнаты, чуть выше середины стены.
	var wall_top: Vector2 = iso_point(Vector2(FLOOR_TILES_X * 0.55, 0))
	var pos: Vector2 = wall_top + Vector2(-POSTER_W * 0.5, -WALL_HEIGHT * 0.55)
	_project_poster.position = pos


func _ensure_project_poster_visible() -> void:
	_ensure_project_poster()
	# Обновляем содержимое (название/жанр/платформа/stage-strip).
	(_project_poster as _ProjectPoster).refresh_from_state()
	# Fade-in 0.4с.
	if _project_poster.has_meta("hide_timer"):
		var t: Variant = _project_poster.get_meta("hide_timer")
		if t != null and t is Timer and is_instance_valid(t):
			(t as Timer).queue_free()
		_project_poster.remove_meta("hide_timer")
	var tw: Tween = create_tween()
	tw.tween_property(_project_poster, "modulate:a", 1.0, 0.4)


func _refresh_poster_stage_strip() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	(_project_poster as _ProjectPoster).refresh_stage_strip()


# P5 Задача 4: обновление 4 мини-полосок прогресса на плакате.
# Передаём stage_progresses {stage: 0.0..1.0} — каждая bar tween'ится на новое значение.
func _refresh_poster_stage_bars() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	var progresses: Dictionary = {}
	for stage in Project.STAGES:
		progresses[stage] = float(project.progress.get(stage, 0.0))
	(_project_poster as _ProjectPoster).set_stage_progress(progresses)


# P5 Задача 2: возвращает текущий плакат для клонирования в shelf-flight.
# Phase_0_ui клонирует Visual представление до того, как _hide_project_poster_delayed
# его скроет. Если плакат не виден — возвращаем null.
func get_project_poster() -> Control:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return null
	return _project_poster


func _hide_project_poster_delayed() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	# Через 1.5с после релиза — fade-out 0.6с. Используем Timer чтобы не блокировать.
	var t := Timer.new()
	t.one_shot = true
	t.wait_time = 1.5
	add_child(t)
	t.start()
	_project_poster.set_meta("hide_timer", t)
	t.timeout.connect(_do_hide_project_poster)


func _do_hide_project_poster() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	var tw: Tween = create_tween()
	tw.tween_property(_project_poster, "modulate:a", 0.0, 0.6)


# =============================================================================
# Inner classes: _FurnitureOverlay рисует era-specific натюрморт на каждом столе.
# _ProjectPoster рисует прямоугольный плакат + текст + stage-strip.
# =============================================================================

# Проход 3 / Этап 4: оверлей поверх SVG-аватара. Рисует «шарф» (цветовая
# индивидуализация) + моргание (короткая чёрная полоска на eye-line при
# blinking=true). Не блокирует click — mouse_filter=IGNORE.
class _AvatarOverlay extends Control:
	var scarf_color: Color = Color.WHITE
	var blinking: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
		queue_redraw()

	func _draw() -> void:
		# Шарф — заметная полоса под лицом, нижняя треть. До правки была 4px на 48 —
		# почти невидно; теперь ~7px с контуром 2px.
		var scarf_y: float = size.y * 0.62
		var scarf_h: float = max(4.0, size.y * 0.14)
		var scarf_x: float = size.x * 0.12
		var scarf_w: float = size.x * 0.76
		draw_rect(Rect2(scarf_x, scarf_y, scarf_w, scarf_h), scarf_color, true)
		draw_rect(Rect2(scarf_x, scarf_y, scarf_w, scarf_h), Colors.INK, false, max(1.5, size.y * 0.04))
		# Узелок шарфа — маленький квадратик слева.
		var knot_size: float = max(3.0, size.y * 0.06)
		draw_rect(Rect2(scarf_x - knot_size * 0.4, scarf_y + scarf_h * 0.2, knot_size, knot_size * 1.3), scarf_color.darkened(0.15), true)
		draw_rect(Rect2(scarf_x - knot_size * 0.4, scarf_y + scarf_h * 0.2, knot_size, knot_size * 1.3), Colors.INK, false, max(1.0, size.y * 0.03))
		# Моргание — чёрная полоска по eye-line, перекрывает глаза SVG на 80мс.
		if blinking:
			var eye_y: float = size.y * 0.40
			var eye_h: float = max(2.0, size.y * 0.06)
			draw_rect(Rect2(size.x * 0.28, eye_y, size.x * 0.44, eye_h), Colors.INK, true)


class _FurnitureOverlay extends Control:
	var era_id: String = "era_dawn"
	var parent_room: StudioRoom = null

	# Проход 3 / Этап 3 (Внук): scale-хелпер через parent_room. До этого Этап 3
	# рисовал натюрморт жёстко 32×14 — при scale 2.2 техника тонула относительно
	# выросших столов. Теперь все pixel-сonstants множатся на (TILE_W/BASE_TILE_W).
	func _s(value: float) -> float:
		if parent_room == null:
			return value
		return parent_room._s(value)

	func _draw() -> void:
		if parent_room == null:
			return
		# Проход 3 / Этап 3 (Внук): era-specific wash на стены — рисуется ПЕРВЫМ,
		# чтобы натюрморт столов и трофеи лежали поверх тонировки. Только для
		# era_dawn — «гаражная» бежево-зеленовато-коричневая тонкая тонировка
		# поверх PAPER_3 walls.
		if era_id == "era_dawn":
			_draw_dawn_wall_tint()
		# Натюрморт на каждом столе. Индекс seat'а передаём — детерминированно
		# варьируем «вспомогательную мелочь» (один и тот же комплект, но трофеи
		# и атрибуты — на разных столах разные, чтобы 6 столов не были близнецами).
		var seat_idx: int = 0
		for tile in StudioRoom.SEAT_POSITIONS:
			var center: Vector2 = parent_room.iso_point(tile)
			match era_id:
				"era_dawn":  _draw_dawn_desk(center, seat_idx)
				"era_8bit":  _draw_8bit_desk(center)
				"era_16bit": _draw_16bit_desk(center)
				_:           _draw_dawn_desk(center, seat_idx)
			seat_idx += 1
		# Era-specific стенной декор и пол-props — поверх нейтрального декора Этапа 2.
		# Этап 2 рисует «STUDIO/GAME» постеры, окно, полку, kanban в коде самой
		# StudioRoom (Z-order: walls → wall_decor → corners → ...). Этот overlay
		# лежит ПОВЕРХ всего этого в children-цепочке — значит era-трофеи и доп-
		# постеры рисуются сверху и читаются как «эпоха пришла поверх обжитого офиса».
		if era_id == "era_dawn":
			_draw_dawn_wall_decor()
			_draw_dawn_floor_props()

	# Эпоха «Заря» (1972-1982): телетайп с амбер-фосфором + перфокарты + бобинная
	# кассета + кружка + один из трофеев (Atari-картридж / паяльник) в зависимости
	# от seat_idx. Один общий комплект — узнаваемо, что эпоха одна на всех столах.
	# Проход 3 / Этап 3 (Внук): все pixel-сonstants — через _s(), масштабируется
	# вместе с iso-сценой. Старая версия 32×14 жёстко — тонула при scale 2.2.
	func _draw_dawn_desk(center: Vector2, seat_idx: int = 0) -> void:
		# --- Главное: маленький CRT-телетайп с деревянной панелью (Odyssey/2600 эра) ---
		# Деревянная нижняя панель — чуть шире/ниже корпуса (характерная "wood grain"
		# отделка домашних приставок 70-х; Atari 2600 — деревянная вставка спереди).
		var tt_anchor: Vector2 = center + Vector2(0, _s(-10.0))
		var tt_w: float = _s(34.0)
		var tt_h: float = _s(16.0)
		# Деревянная база — выступает ниже корпуса.
		var wood_rect := Rect2(
			tt_anchor.x - tt_w * 0.55,
			tt_anchor.y + tt_h * 0.40,
			tt_w * 1.1,
			_s(4.0),
		)
		draw_rect(wood_rect, Colors.ORANGE_2.lerp(Colors.INK, 0.45), true)
		draw_rect(wood_rect, Colors.INK, false, max(0.8, _s(0.8)))
		# Корпус телетайпа — серовато-бежевый «пластик» эпохи.
		var tt_pts := PackedVector2Array([
			tt_anchor + Vector2(-tt_w * 0.5, -tt_h * 0.5),
			tt_anchor + Vector2(tt_w * 0.5, -tt_h * 0.5),
			tt_anchor + Vector2(tt_w * 0.5, tt_h * 0.5),
			tt_anchor + Vector2(-tt_w * 0.5, tt_h * 0.5),
		])
		draw_colored_polygon(tt_pts, Colors.PAPER_4)
		draw_polyline(PackedVector2Array([tt_pts[0], tt_pts[1], tt_pts[2], tt_pts[3], tt_pts[0]]), Colors.INK, max(1.0, _s(1.2)))
		# --- Экран: амбер- или зелёно-фосфорный (по seat_idx) ---
		# Чётные seat'ы — амбер (наследие Маяк ТВ-Спорт/Odyssey/телетайп), нечётные
		# — зелёный (PDP-11/осциллограф). Тонкая «реалистичность»: в одном офисе
		# техника от разных производителей, не близнецы.
		var screen_rect := Rect2(
			tt_anchor.x - tt_w * 0.36,
			tt_anchor.y - tt_h * 0.36,
			tt_w * 0.72,
			tt_h * 0.55,
		)
		var phosphor_bg: Color = Colors.INK_2  # «чёрный экран»
		var phosphor_fg: Color
		if seat_idx % 2 == 0:
			phosphor_fg = Colors.MUSTARD  # амбер
		else:
			phosphor_fg = Colors.LIME_2   # зелёный фосфор
		draw_rect(screen_rect, phosphor_bg, true)
		# Глиф на экране — 3 строки «текста» (тонкие полоски) + мигающий курсор-блок.
		for i in 3:
			var ly: float = screen_rect.position.y + _s(1.5) + float(i) * _s(2.4)
			var lw_frac: float = 0.65 - float(i) * 0.12
			var lr := Rect2(screen_rect.position.x + _s(1.2), ly, screen_rect.size.x * lw_frac, max(0.8, _s(0.9)))
			draw_rect(lr, phosphor_fg, true)
		# Курсор-блок (фосфорный квадратик в конце последней строки).
		var cursor_rect := Rect2(
			screen_rect.position.x + screen_rect.size.x * 0.42,
			screen_rect.position.y + _s(7.0),
			max(1.2, _s(1.6)),
			max(1.2, _s(1.6)),
		)
		draw_rect(cursor_rect, phosphor_fg, true)
		# Клавиатура — 2 ряда «клавиш» на нижней половине корпуса.
		for row in 2:
			var ky: float = tt_anchor.y + _s(3.0) + float(row) * _s(2.2)
			var key_rect := Rect2(tt_anchor.x - tt_w * 0.42, ky, tt_w * 0.84, max(0.8, _s(1.2)))
			draw_rect(key_rect, Colors.INK_SOFT.darkened(0.15), true)
		# --- Лента бумаги (телетайп выплевывает) — свешивается с переднего края ---
		var paper_color: Color = Colors.PAPER_2.lerp(Colors.INK_SOFT, 0.35)
		var paper_top: Vector2 = tt_anchor + Vector2(tt_w * 0.30, tt_h * 0.50 + _s(4.0))
		draw_line(paper_top, paper_top + Vector2(_s(1.0), _s(18.0)), paper_color, max(1.5, _s(2.2)))
		# --- Стопка перфокарт — левый-задний угол стола ---
		# 4 штуки, сдвинуты с небольшим offset (имитация bound-стопки).
		var cards_anchor: Vector2 = center + Vector2(_s(-22.0), _s(-12.0))
		for k in 4:
			var off: Vector2 = Vector2(float(k) * _s(0.8), float(k) * _s(-0.6))
			var card_rect := Rect2(cards_anchor + off, Vector2(_s(10.0), _s(4.0)))
			draw_rect(card_rect, Colors.PAPER_2.darkened(0.06), true)
			draw_rect(card_rect, Colors.INK_SOFT, false, max(0.5, _s(0.5)))
			# 3 микро-«дырочки» — характерный паттерн перфокарт IBM.
			for hole in 3:
				var hx: float = card_rect.position.x + _s(1.5) + float(hole) * _s(2.8)
				var hy: float = card_rect.position.y + _s(1.5)
				draw_rect(Rect2(hx, hy, max(0.6, _s(0.8)), max(0.6, _s(0.8))), Colors.INK_2, true)
		# --- Бобинная кассета (на seat_idx 1, 3, 5) или мини-осциллограф (0, 2, 4) ---
		var aux_anchor: Vector2 = center + Vector2(_s(22.0), _s(-10.0))
		if seat_idx % 2 == 1:
			# Бобинная кассета: 2 круглых катушки на горизонтальной панели.
			var reel_panel := Rect2(aux_anchor.x - _s(8.0), aux_anchor.y - _s(4.0), _s(16.0), _s(8.0))
			draw_rect(reel_panel, Colors.PAPER_3, true)
			draw_rect(reel_panel, Colors.INK, false, max(0.8, _s(0.8)))
			# 2 катушки.
			var reel_r: float = max(2.0, _s(2.5))
			var reel_l: Vector2 = aux_anchor + Vector2(_s(-4.0), 0)
			var reel_r_pos: Vector2 = aux_anchor + Vector2(_s(4.0), 0)
			draw_circle(reel_l, reel_r, Colors.INK_SOFT)
			draw_circle(reel_l, reel_r * 0.4, Colors.MUSTARD_2)
			draw_circle(reel_r_pos, reel_r, Colors.INK_SOFT)
			draw_circle(reel_r_pos, reel_r * 0.4, Colors.MUSTARD_2)
			# Лента между катушками.
			draw_line(reel_l + Vector2(reel_r, 0), reel_r_pos + Vector2(-reel_r, 0), Colors.INK_2, max(0.8, _s(0.8)))
		else:
			# Мини-осциллограф: круглый экран с зелёной синусоидой.
			var osc_center: Vector2 = aux_anchor
			var osc_r: float = max(3.5, _s(5.0))
			# Корпус (квадрат).
			draw_rect(Rect2(osc_center.x - osc_r, osc_center.y - osc_r, osc_r * 2.0, osc_r * 2.0), Colors.PAPER_4, true)
			draw_rect(Rect2(osc_center.x - osc_r, osc_center.y - osc_r, osc_r * 2.0, osc_r * 2.0), Colors.INK, false, max(0.6, _s(0.6)))
			# Экран-кругляш.
			draw_circle(osc_center, osc_r * 0.75, Colors.INK_2)
			# Синусоида — 8 точек.
			var prev_pt: Vector2 = osc_center + Vector2(-osc_r * 0.7, 0)
			for j in 8:
				var t: float = (float(j + 1) / 8.0) * TAU
				var px: float = osc_center.x - osc_r * 0.7 + (osc_r * 1.4) * (float(j + 1) / 8.0)
				var py: float = osc_center.y + sin(t) * osc_r * 0.3
				draw_line(prev_pt, Vector2(px, py), Colors.LIME_2, max(0.8, _s(0.8)))
				prev_pt = Vector2(px, py)
		# --- Лампа Anglepoise в левом-заднем углу ---
		var lamp_base: Vector2 = center + Vector2(_s(-18.0), _s(-3.0))
		var lamp_top: Vector2 = lamp_base + Vector2(0, _s(-14.0))
		draw_line(lamp_base, lamp_top, Colors.INK_SOFT, max(1.0, _s(1.5)))
		var shade_pts := PackedVector2Array([
			lamp_top + Vector2(_s(-3.0), 0),
			lamp_top + Vector2(_s(3.0), 0),
			lamp_top + Vector2(_s(6.0), _s(6.0)),
			lamp_top + Vector2(_s(-6.0), _s(6.0)),
		])
		draw_colored_polygon(shade_pts, Colors.MUSTARD_TINT)
		draw_polyline(PackedVector2Array([shade_pts[0], shade_pts[1], shade_pts[2], shade_pts[3], shade_pts[0]]), Colors.MUSTARD_2, max(0.8, _s(1.0)))
		# --- Кружка кофе — правый-передний угол ---
		var mug_center: Vector2 = center + Vector2(tt_w * 0.45, _s(8.0))
		var mug_r: float = max(2.5, _s(3.5))
		draw_circle(mug_center, mug_r, Colors.ORANGE_2)
		draw_arc(mug_center, mug_r, 0, TAU, 16, Colors.INK, max(1.0, _s(1.0)), true)
		# --- Картонная коробка от Atari 2600 как трофей (на одном из 6 столов: seat_idx=2) ---
		# Это «Лесопилка 2600» из лора — деревянная панель, лидер второго поколения,
		# эпицентр Великого обвала. Один на офис — не у всех, чтобы было заметно.
		if seat_idx == 2:
			var box_anchor: Vector2 = center + Vector2(_s(-16.0), _s(8.0))
			var box_rect := Rect2(box_anchor.x, box_anchor.y, _s(14.0), _s(8.0))
			# Коробка — оранжевая с деревянной полосой.
			draw_rect(box_rect, Colors.ORANGE_2, true)
			# Деревянная полоса посередине (как фронтальная панель 2600).
			draw_rect(Rect2(box_rect.position.x, box_rect.position.y + box_rect.size.y * 0.35, box_rect.size.x, box_rect.size.y * 0.30), Colors.ORANGE_2.lerp(Colors.INK, 0.55), true)
			draw_rect(box_rect, Colors.INK, false, max(0.8, _s(0.8)))
			# Маленький логотип-«знак» в виде креста-плюса.
			var logo_c: Vector2 = box_rect.position + Vector2(box_rect.size.x * 0.78, box_rect.size.y * 0.22)
			draw_rect(Rect2(logo_c.x - _s(1.5), logo_c.y - _s(0.5), _s(3.0), _s(1.0)), Colors.PAPER_2, true)
			draw_rect(Rect2(logo_c.x - _s(0.5), logo_c.y - _s(1.5), _s(1.0), _s(3.0)), Colors.PAPER_2, true)
		# --- Паяльник на seat_idx=4 (передний центр) — гаражность вырывается из стола ---
		if seat_idx == 4:
			# Ручка — короткий цилиндр (rect), жало — тонкая линия.
			var iron_anchor: Vector2 = center + Vector2(_s(-12.0), _s(10.0))
			draw_rect(Rect2(iron_anchor.x, iron_anchor.y, _s(10.0), _s(3.0)), Colors.MUSTARD_2.lerp(Colors.INK, 0.30), true)
			draw_rect(Rect2(iron_anchor.x, iron_anchor.y, _s(10.0), _s(3.0)), Colors.INK, false, max(0.5, _s(0.5)))
			# Жало — длинная тонкая линия с раскалённым кончиком (orange tip).
			var tip_start: Vector2 = iron_anchor + Vector2(_s(10.0), _s(1.5))
			var tip_end: Vector2 = tip_start + Vector2(_s(6.0), _s(-1.0))
			draw_line(tip_start, tip_end, Colors.INK_SOFT, max(0.8, _s(1.2)))
			draw_circle(tip_end, max(0.8, _s(1.0)), Colors.ORANGE)

	# Проход 3 / Этап 3 (Внук): тонкая «гаражная» wash на back-стены.
	# Поверх PAPER_3.lerp(era_color 0.18) из _draw_walls — добавляем
	# зеленовато-коричневый бежевый оттенок. modulate.a низкая (0.10), чтобы
	# не «перекрашивать» а «тонировать». Только верхняя половина стен — нижняя
	# скрыта мебелью.
	func _draw_dawn_wall_tint() -> void:
		var pr := parent_room
		if pr == null:
			return
		# Wash полигоны = повтор геометрии back-стен из _draw_walls.
		var tint: Color = Colors.LIME_TINT.lerp(Colors.ORANGE_2, 0.45)
		tint.a = 0.10
		# Левая стена.
		var l_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var l_top_up: Vector2 = l_top + Vector2(0, -pr.WALL_HEIGHT)
		var l_bot: Vector2 = pr.iso_point(Vector2(0, pr.FLOOR_TILES_Y))
		var l_bot_up: Vector2 = l_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot]), tint)
		# Правая стена.
		var r_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var r_top_up: Vector2 = r_top + Vector2(0, -pr.WALL_HEIGHT)
		var r_bot: Vector2 = pr.iso_point(Vector2(pr.FLOOR_TILES_X, 0))
		var r_bot_up: Vector2 = r_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot]), tint)

	# Проход 3 / Этап 3 (Внук): стенные трофеи Зари. Лежат ПОВЕРХ нейтрального
	# декора Этапа 2 (постеры STUDIO/GAME, окно с холмами, полка корешков, kanban).
	# - 2 мини-плаката Space Invaders + Pong на левой стене (между и около нейтральных)
	# - На полке справа — Atari-консоль (трофей) + журнал Byte + пачка перфокарт
	# - На kanban — пиксельный паттерн (полу-прозрачный, поверх стикеров)
	# - На окне — гаражный навес (балка) + силуэт универсала-car 70-х в нижней половине стекла
	func _draw_dawn_wall_decor() -> void:
		var pr := parent_room
		if pr == null:
			return
		_draw_dawn_left_wall_posters()
		_draw_dawn_right_wall_shelf_trophies()
		_draw_dawn_right_wall_window_garage()
		_draw_dawn_right_wall_kanban_pixels()

	# Мини-постеры на левой стене: Space Invaders + Pong. Размер ~30×38 (меньше
	# нейтральных STUDIO/GAME=44×56), располагаются между и рядом — игрок видит
	# «эпоха пришла поверх обжитого офиса».
	func _draw_dawn_left_wall_posters() -> void:
		var pr := parent_room
		# Pong-плакат: y=2.2 (между STUDIO y=1.2 и whiteboard y=3.0).
		var pong_anchor: Vector2 = pr.iso_point(Vector2(0.0, 2.2)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(50.0))
		_draw_dawn_pong_poster(pong_anchor, pr._s(30.0), pr._s(22.0))
		# Space Invaders плакат: y=3.9 (между whiteboard y=3.0 и GAME y=4.8).
		var si_anchor: Vector2 = pr.iso_point(Vector2(0.0, 3.9)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(56.0))
		_draw_dawn_invaders_poster(si_anchor, pr._s(30.0), pr._s(36.0))

	# Pong-плакат: paper-фон, INK border, две вертикальные «ракетки» по краям +
	# маленький точечный «мяч» по центру. Узнаваемо за 1 секунду.
	func _draw_dawn_pong_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		# Тень.
		var sh_off: float = max(1.5, w * 0.04)
		draw_rect(Rect2(rect.position + Vector2(sh_off, sh_off), rect.size), Color(0, 0, 0, 0.30), true)
		# «Чёрный экран» — INK_2.
		draw_rect(rect, Colors.INK_2, true)
		draw_rect(rect, Colors.INK, false, max(1.0, w * 0.04))
		# Левая ракетка.
		var paddle_w: float = max(1.5, w * 0.05)
		var paddle_h: float = h * 0.30
		draw_rect(Rect2(rect.position.x + w * 0.10, rect.position.y + h * 0.35, paddle_w, paddle_h), Colors.PAPER_2, true)
		# Правая ракетка.
		draw_rect(Rect2(rect.position.x + w * 0.85 - paddle_w, rect.position.y + h * 0.22, paddle_w, paddle_h), Colors.PAPER_2, true)
		# Мяч-точка.
		var ball_size: float = max(1.5, w * 0.06)
		draw_rect(Rect2(rect.position.x + w * 0.55 - ball_size * 0.5, rect.position.y + h * 0.48 - ball_size * 0.5, ball_size, ball_size), Colors.PAPER_2, true)
		# Тонкая центральная линия — характерный пунктир Pong.
		var dash_count: int = 4
		var dash_w: float = max(0.8, w * 0.02)
		var dash_h: float = max(0.8, h * 0.08)
		for d in dash_count:
			var dy: float = rect.position.y + h * 0.05 + float(d) * (h * 0.95 - dash_h) / float(dash_count - 1)
			draw_rect(Rect2(rect.position.x + w * 0.50 - dash_w * 0.5, dy, dash_w, dash_h * 0.5), Colors.PAPER_3, true)

	# Space Invaders плакат: paper-фон, INK border, 3 ряда пиксельных «инвейдеров»
	# (по 4 в ряд) на чёрном «экране», нижняя ракета-«базы».
	func _draw_dawn_invaders_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		# Тень.
		var sh_off: float = max(1.5, w * 0.04)
		draw_rect(Rect2(rect.position + Vector2(sh_off, sh_off), rect.size), Color(0, 0, 0, 0.30), true)
		# Экран (чёрный).
		draw_rect(rect, Colors.INK_2, true)
		draw_rect(rect, Colors.INK, false, max(1.0, w * 0.04))
		# 3 ряда «инвейдеров» — 4×4 пиксельный H-силуэт.
		# Цвета по рядам: верхний LIME, средний MUSTARD, нижний MAGENTA.
		var row_colors: Array[Color] = [Colors.LIME, Colors.MUSTARD, Colors.MAGENTA]
		var pad: float = w * 0.08
		var cell: float = (w - pad * 2.0) / 16.0  # 4 инвейдера × 4 ширины
		for row in 3:
			for col in 4:
				var ix: float = rect.position.x + pad + float(col) * (cell * 4.0)
				var iy: float = rect.position.y + h * 0.10 + float(row) * (h * 0.18)
				# Каждый «инвейдер» — H-форма из 5 точек 3×3.
				# (центр + 2 «ноги» + 2 «глаза»)
				var p: float = max(0.8, cell * 0.8)
				draw_rect(Rect2(ix, iy, cell * 3.0, p), row_colors[row], true)
				draw_rect(Rect2(ix, iy + p * 1.2, p, p), row_colors[row], true)
				draw_rect(Rect2(ix + cell * 2.0, iy + p * 1.2, p, p), row_colors[row], true)
				draw_rect(Rect2(ix + cell * 0.7, iy + p * 2.4, p * 0.7, p * 0.7), row_colors[row], true)
				draw_rect(Rect2(ix + cell * 2.2, iy + p * 2.4, p * 0.7, p * 0.7), row_colors[row], true)
		# Нижняя ракета-«база» — простая трапеция-пушка.
		var base_w: float = w * 0.18
		var base_h: float = h * 0.10
		var base_x: float = rect.position.x + (w - base_w) * 0.5
		var base_y: float = rect.position.y + h * 0.86
		draw_rect(Rect2(base_x, base_y, base_w, base_h * 0.7), Colors.PAPER_2, true)
		# Ствол.
		var barrel_w: float = max(1.2, w * 0.03)
		draw_rect(Rect2(base_x + base_w * 0.5 - barrel_w * 0.5, base_y - base_h * 0.5, barrel_w, base_h * 0.6), Colors.PAPER_2, true)

	# На полке (правая стена, поверх 5 корешков Этапа 2): Atari-консоль трофей в
	# самом правом углу + журнал Byte + пачка перфокарт. Этап 2 нарисовал
	# нейтральные корешки — мы добавляем era-трофеи поверх.
	func _draw_dawn_right_wall_shelf_trophies() -> void:
		var pr := parent_room
		# Якорь полки — тот же что в _draw_wall_back_right_decor: tile x=6.5,
		# offset Y = -WALL_HEIGHT + _s(70).
		var shelf_anchor: Vector2 = pr.iso_point(Vector2(6.5, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(70.0))
		# Шкала: w=56, расположение элементов на верхней плоскости полки.
		# Слева — журнал Byte (стоит «обложкой к зрителю»).
		var byte_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-22.0), pr._s(-10.0))
		var byte_rect := Rect2(byte_anchor.x, byte_anchor.y, pr._s(8.0), pr._s(11.0))
		draw_rect(byte_rect, Colors.MUSTARD, true)
		draw_rect(byte_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		# Большая буква «B» как заглавная Byte-обложки — 3 параллельных штриха.
		for b in 3:
			var by: float = byte_rect.position.y + pr._s(2.0) + float(b) * pr._s(2.5)
			draw_rect(Rect2(byte_rect.position.x + pr._s(1.5), by, pr._s(5.0), max(0.5, pr._s(0.8))), Colors.INK, true)
		# Центр — пачка перфокарт (квадратный «стэк» 3 штук).
		var deck_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-2.0), pr._s(-6.0))
		for d in 3:
			var off: Vector2 = Vector2(float(d) * pr._s(0.6), float(d) * pr._s(-0.5))
			var card_rect := Rect2(deck_anchor + off, Vector2(pr._s(11.0), pr._s(5.0)))
			draw_rect(card_rect, Colors.PAPER_2.darkened(0.04), true)
			draw_rect(card_rect, Colors.INK_SOFT, false, max(0.4, pr._s(0.4)))
			# Микро-«дырочки» — характерный паттерн.
			for hole in 3:
				var hx: float = card_rect.position.x + pr._s(1.2) + float(hole) * pr._s(3.0)
				var hy: float = card_rect.position.y + pr._s(1.5)
				draw_rect(Rect2(hx, hy, max(0.5, pr._s(0.7)), max(0.5, pr._s(0.7))), Colors.INK_2, true)
		# Справа — Atari-2600 консоль трофей.
		# Имитация: оранжевый прямоугольник с деревянной полосой и тонкими «переключателями» наверху.
		var atari_anchor: Vector2 = shelf_anchor + Vector2(pr._s(18.0), pr._s(-9.0))
		var atari_rect := Rect2(atari_anchor.x, atari_anchor.y, pr._s(14.0), pr._s(9.0))
		draw_rect(atari_rect, Colors.ORANGE_2, true)
		# Деревянная панель в верхней половине.
		draw_rect(Rect2(atari_rect.position.x, atari_rect.position.y, atari_rect.size.x, atari_rect.size.y * 0.40), Colors.ORANGE_2.lerp(Colors.INK, 0.55), true)
		draw_rect(atari_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		# 4 «переключателя» — тонкие чёрточки на деревянной панели.
		for sw in 4:
			var sx: float = atari_rect.position.x + pr._s(1.0) + float(sw) * pr._s(3.0)
			var sy: float = atari_rect.position.y + pr._s(1.5)
			draw_rect(Rect2(sx, sy, max(0.6, pr._s(0.8)), max(0.6, pr._s(0.8))), Colors.MUSTARD, true)

	# На окне правой стены: гаражный навес (горизонтальная балка над окном) +
	# силуэт универсала-car 70-х в нижней четверти стекла. Этап 2 нарисовал
	# небо + холмы + солнце — этот штрих превращает «вид на холмы» в «вид из
	# гаража на стоянку».
	func _draw_dawn_right_wall_window_garage() -> void:
		var pr := parent_room
		# Якорь окна из _draw_wall_back_right_decor: tile x=3.0, offset Y =
		# -WALL_HEIGHT + _s(26).
		var win_anchor: Vector2 = pr.iso_point(Vector2(3.0, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(26.0))
		var w: float = pr._s(70.0)
		var h: float = pr._s(50.0)
		var rect := Rect2(win_anchor.x - w * 0.5, win_anchor.y - h * 0.5, w, h)
		# --- Гаражный навес — толстая балка сверху, поверх рамы окна ---
		var beam_h: float = max(3.0, pr._s(4.5))
		var beam_rect := Rect2(rect.position.x - pr._s(6.0), rect.position.y - beam_h - pr._s(3.0), rect.size.x + pr._s(12.0), beam_h)
		draw_rect(beam_rect, Colors.ORANGE_2.lerp(Colors.INK, 0.40), true)
		draw_rect(beam_rect, Colors.INK, false, max(0.8, pr._s(0.8)))
		# 2 вертикальных «гаражных столба» под балкой по бокам окна.
		var post_w: float = max(2.0, pr._s(3.0))
		var post_h: float = h * 0.30
		draw_rect(Rect2(rect.position.x - post_w * 0.5, rect.position.y - pr._s(2.0), post_w, post_h), Colors.ORANGE_2.lerp(Colors.INK, 0.40), true)
		draw_rect(Rect2(rect.end.x - post_w * 0.5, rect.position.y - pr._s(2.0), post_w, post_h), Colors.ORANGE_2.lerp(Colors.INK, 0.40), true)
		# --- Силуэт универсала-car 70-х в нижней части стекла ---
		# Кузов — горизонтальный rounded-rect (rect + 2 квадратика по углам).
		var car_w: float = w * 0.50
		var car_h: float = h * 0.16
		var car_x: float = rect.position.x + w * 0.15
		var car_y: float = rect.position.y + h * 0.68
		var car_body := Rect2(car_x, car_y, car_w, car_h)
		draw_rect(car_body, Colors.INK.lerp(Colors.ORANGE_2, 0.30), true)
		# Окна машины — pair of squares в верхней половине кузова.
		var win_w: float = car_w * 0.20
		var win_h: float = car_h * 0.45
		draw_rect(Rect2(car_x + car_w * 0.08, car_y + car_h * 0.10, win_w, win_h), Colors.BLUE_TINT.darkened(0.30), true)
		draw_rect(Rect2(car_x + car_w * 0.36, car_y + car_h * 0.10, win_w, win_h), Colors.BLUE_TINT.darkened(0.30), true)
		draw_rect(Rect2(car_x + car_w * 0.66, car_y + car_h * 0.10, win_w, win_h), Colors.BLUE_TINT.darkened(0.30), true)
		# Линии кузова — характерные для универсалов (Volkswagen Type 2 / Ford Country Squire тип).
		draw_line(Vector2(car_x, car_y + car_h * 0.65), Vector2(car_x + car_w, car_y + car_h * 0.65), Colors.INK, max(0.6, pr._s(0.6)))
		# 2 круглых колеса — снизу.
		var wheel_r: float = car_h * 0.35
		draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h + wheel_r * 0.20), wheel_r, Colors.INK)
		draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h + wheel_r * 0.20), wheel_r, Colors.INK)
		# «Колпаки» — мелкие светлые точки внутри колёс.
		draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h + wheel_r * 0.20), wheel_r * 0.35, Colors.PAPER_3)
		draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h + wheel_r * 0.20), wheel_r * 0.35, Colors.PAPER_3)

	# На kanban (правая стена, поверх 6 нейтральных стикеров Этапа 2): полу-
	# прозрачная пиксельная сетка 8-bit стиля. Не закрывает стикеры, а
	# «накладывает» поверх — намёк что эпоха пришла, а доска осталась прежней.
	func _draw_dawn_right_wall_kanban_pixels() -> void:
		var pr := parent_room
		var kb_anchor: Vector2 = pr.iso_point(Vector2(9.4, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(110.0))
		var w: float = pr._s(48.0)
		var h: float = pr._s(36.0)
		var rect := Rect2(kb_anchor.x - w * 0.5, kb_anchor.y - h * 0.5, w, h)
		# Сетка из мелких "пикселей" — 12×9 cell'ов. Только ~30% заполнены
		# (имитирует "арт-пиксель" в стиле раннего bitmap).
		var cell_w: float = w / 12.0
		var cell_h: float = h / 9.0
		var pixel_color: Color = Colors.MAGENTA
		pixel_color.a = 0.20
		# Детерминированный «арт» — паттерн в форме мини-инвейдера в центре kanban.
		var pattern: Array = [
			[0,0,1,0,0,0,0,0,1,0,0,0],
			[0,0,0,1,0,0,0,1,0,0,0,0],
			[0,0,1,1,1,1,1,1,1,1,0,0],
			[0,1,1,0,1,1,1,1,0,1,1,0],
			[1,1,1,1,1,1,1,1,1,1,1,1],
			[1,0,1,1,1,1,1,1,1,1,0,1],
			[1,0,1,0,0,0,0,0,0,1,0,1],
			[0,0,0,1,1,0,0,1,1,0,0,0],
			[0,0,0,0,0,0,0,0,0,0,0,0],
		]
		for row in pattern.size():
			for col in (pattern[row] as Array).size():
				if int((pattern[row] as Array)[col]) == 1:
					var px: float = rect.position.x + float(col) * cell_w
					var py: float = rect.position.y + float(row) * cell_h
					draw_rect(Rect2(px, py, cell_w * 0.85, cell_h * 0.85), pixel_color, true)

	# Гаражные мелочи на полу: деревянный ящик + моток ленты + чемоданчик
	# инструментов + «толстый магистральный» кабель. Лежат у левой стены,
	# дальше от seat'ов — не мешают аватарам и зоне fade-overlay.
	func _draw_dawn_floor_props() -> void:
		var pr := parent_room
		# --- 1. Деревянный ящик у левой стены (между растением и углом) ---
		# Растение Этапа 2 — в tile (0.3, 2.7). Ставим ящик в (0.3, 1.4) — выше
		# растения, у задней левой стены.
		var crate_center: Vector2 = pr.iso_point(Vector2(0.3, 1.6))
		_draw_dawn_crate(crate_center, pr._s(20.0), pr._s(14.0))
		# --- 2. Чемоданчик инструментов — у правой стены, между окном и полкой по полу ---
		# Tile (4.5, 0.6) — между tx=3 (окно) и tx=6.5 (полка), близко к стене.
		var case_center: Vector2 = pr.iso_point(Vector2(4.5, 0.6))
		_draw_dawn_toolcase(case_center, pr._s(22.0), pr._s(10.0))
		# --- 3. Моток изоляционной ленты + паяльник на полу — между ящиком и seat'ом ---
		var tape_center: Vector2 = pr.iso_point(Vector2(0.6, 2.3))
		_draw_dawn_tape_roll(tape_center, pr._s(5.0))
		# --- 4. «Толстый магистральный» кабель — лента от ящика через ряд к seat'ам ---
		# Идёт от ящика в (0.3, 1.6) вдоль задней стены к seat'у (5, 1).
		_draw_dawn_thick_cable(crate_center, pr.iso_point(Vector2(4.6, 0.9)), pr)

	# Деревянный ящик с фронтальной планкой-«логотипом».
	func _draw_dawn_crate(center: Vector2, w: float, h: float) -> void:
		# Верх ящика — ромб (iso).
		var top_pts := PackedVector2Array([
			center + Vector2(0, -h * 0.40),
			center + Vector2(w * 0.50, -h * 0.10),
			center + Vector2(0, h * 0.20),
			center + Vector2(-w * 0.50, -h * 0.10),
		])
		draw_colored_polygon(top_pts, Colors.ORANGE_2.lerp(Colors.INK, 0.30))
		draw_polyline(PackedVector2Array([top_pts[0], top_pts[1], top_pts[2], top_pts[3], top_pts[0]]), Colors.INK, max(1.0, parent_room._s(1.0)))
		# Фронт — параллелограмм.
		var front_pts := PackedVector2Array([
			top_pts[2],
			top_pts[3],
			top_pts[3] + Vector2(0, h * 0.60),
			top_pts[2] + Vector2(0, h * 0.60),
		])
		draw_colored_polygon(front_pts, Colors.ORANGE_2.lerp(Colors.INK, 0.45))
		draw_polyline(PackedVector2Array([front_pts[0], front_pts[1], front_pts[2], front_pts[3], front_pts[0]]), Colors.INK, max(1.0, parent_room._s(1.0)))
		# 2 горизонтальные «планки» на фронте — характерные деревянные ящики 70-х.
		for k in 2:
			var py: float = front_pts[1].y + h * 0.18 + float(k) * h * 0.20
			draw_line(Vector2(front_pts[1].x, py), Vector2(front_pts[0].x, py), Colors.INK, max(0.6, parent_room._s(0.6)))
		# Бок — параллелограмм (правая сторона).
		var side_pts := PackedVector2Array([
			top_pts[1],
			top_pts[2],
			top_pts[2] + Vector2(0, h * 0.60),
			top_pts[1] + Vector2(0, h * 0.60),
		])
		draw_colored_polygon(side_pts, Colors.ORANGE_2.lerp(Colors.INK, 0.55))
		draw_polyline(PackedVector2Array([side_pts[0], side_pts[1], side_pts[2], side_pts[3], side_pts[0]]), Colors.INK, max(1.0, parent_room._s(1.0)))

	# Чемоданчик инструментов — горизонтальный прямоугольник с ручкой.
	func _draw_dawn_toolcase(center: Vector2, w: float, h: float) -> void:
		var pr := parent_room
		var rect := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_rect(rect, Colors.INK_SOFT.darkened(0.10), true)
		draw_rect(rect, Colors.INK, false, max(0.8, pr._s(0.8)))
		# Ручка сверху.
		var handle_w: float = w * 0.30
		var handle_h: float = pr._s(3.0)
		var handle_rect := Rect2(center.x - handle_w * 0.5, rect.position.y - handle_h * 1.2, handle_w, handle_h)
		# Стилизация: 2 линии вместо rect — «дуга» ручки.
		draw_line(
			Vector2(handle_rect.position.x, handle_rect.end.y),
			Vector2(handle_rect.position.x + pr._s(2.0), handle_rect.position.y),
			Colors.INK, max(0.8, pr._s(1.0))
		)
		draw_line(
			Vector2(handle_rect.position.x + pr._s(2.0), handle_rect.position.y),
			Vector2(handle_rect.end.x - pr._s(2.0), handle_rect.position.y),
			Colors.INK, max(0.8, pr._s(1.0))
		)
		draw_line(
			Vector2(handle_rect.end.x - pr._s(2.0), handle_rect.position.y),
			Vector2(handle_rect.end.x, handle_rect.end.y),
			Colors.INK, max(0.8, pr._s(1.0))
		)
		# Защёлки — 2 жёлтые точки спереди.
		draw_circle(Vector2(rect.position.x + w * 0.25, rect.position.y + h * 0.55), max(0.8, pr._s(1.0)), Colors.MUSTARD)
		draw_circle(Vector2(rect.position.x + w * 0.75, rect.position.y + h * 0.55), max(0.8, pr._s(1.0)), Colors.MUSTARD)
		# Полоска между половинками.
		draw_line(Vector2(rect.position.x, rect.position.y + h * 0.50), Vector2(rect.end.x, rect.position.y + h * 0.50), Colors.INK, max(0.5, pr._s(0.5)))

	# Моток изоляционной ленты — концентрические круги (наружный диаметр r).
	func _draw_dawn_tape_roll(center: Vector2, r: float) -> void:
		# Внешний обод — magenta (как реальная изолента).
		draw_circle(center, r, Colors.MAGENTA_2)
		# Средний — темнее.
		draw_circle(center, r * 0.75, Colors.MAGENTA_2.lerp(Colors.INK, 0.40))
		# Сердцевина — белый.
		draw_circle(center, r * 0.38, Colors.PAPER_2)
		# Дырочка-середина.
		draw_circle(center, r * 0.18, Colors.INK_2)
		# Контур.
		draw_arc(center, r, 0, TAU, 24, Colors.INK, max(0.6, parent_room._s(0.6)), true)

	# «Толстый магистральный» кабель — bezier-curve, толще чем кабели Этапа 2.
	func _draw_dawn_thick_cable(start: Vector2, end: Vector2, pr: StudioRoom) -> void:
		var mid: Vector2 = start.lerp(end, 0.5) + Vector2(0, pr._s(8.0))
		var prev_pt: Vector2 = start
		var steps: int = 12
		for s in steps:
			var t: float = float(s + 1) / float(steps)
			var inv: float = 1.0 - t
			var p: Vector2 = inv * inv * start + 2.0 * inv * t * mid + t * t * end
			draw_line(prev_pt, p, Colors.INK_2, max(2.0, pr._s(2.4)))
			prev_pt = p

	# Эпоха «8-бит» (1983-1988): CRT-монитор + системник + стопка дискет 5.25".
	func _draw_8bit_desk(center: Vector2) -> void:
		# CRT: квадратный корпус с зеленоватым экраном.
		var crt_center: Vector2 = center + Vector2(0, -12)
		var crt_w: float = 22.0
		var crt_h: float = 18.0
		var crt_pts := PackedVector2Array([
			crt_center + Vector2(-crt_w * 0.5, -crt_h * 0.5),
			crt_center + Vector2(crt_w * 0.5, -crt_h * 0.5),
			crt_center + Vector2(crt_w * 0.5, crt_h * 0.5),
			crt_center + Vector2(-crt_w * 0.5, crt_h * 0.5),
		])
		draw_colored_polygon(crt_pts, Colors.PAPER_4)
		draw_polyline(PackedVector2Array([crt_pts[0], crt_pts[1], crt_pts[2], crt_pts[3], crt_pts[0]]), Colors.INK, 1.5)
		# Экран — фосфорная зеленцой подсветка.
		var screen_color: Color = Colors.LIME_TINT.lerp(Colors.LIME, 0.3)
		var screen_rect := Rect2(crt_center.x - crt_w * 0.35, crt_center.y - crt_h * 0.35, crt_w * 0.7, crt_h * 0.7)
		draw_rect(screen_rect, screen_color, true)
		# Текст-строки внутри экрана — 2 тонкие полоски.
		var line1 := Rect2(screen_rect.position.x + 1.5, screen_rect.position.y + 2.5, 7.0, 1.0)
		var line2 := Rect2(screen_rect.position.x + 1.5, screen_rect.position.y + 6.0, 5.0, 1.0)
		draw_rect(line1, Colors.LIME_2, true)
		draw_rect(line2, Colors.LIME_2, true)
		# Системник — под монитором, шире.
		var sys_center: Vector2 = center + Vector2(0, 0)
		var sys_w: float = 26.0
		var sys_h: float = 6.0
		var sys_pts := PackedVector2Array([
			sys_center + Vector2(-sys_w * 0.5, -sys_h * 0.5),
			sys_center + Vector2(sys_w * 0.5, -sys_h * 0.5),
			sys_center + Vector2(sys_w * 0.5, sys_h * 0.5),
			sys_center + Vector2(-sys_w * 0.5, sys_h * 0.5),
		])
		draw_colored_polygon(sys_pts, Colors.PAPER_3)
		draw_polyline(PackedVector2Array([sys_pts[0], sys_pts[1], sys_pts[2], sys_pts[3], sys_pts[0]]), Colors.INK, 1.5)
		# 3 LED-индикатора — гирлянда первых PC.
		draw_circle(sys_center + Vector2(-6, -1), 1.2, Colors.MAGENTA)
		draw_circle(sys_center + Vector2(0, -1), 1.2, Colors.LIME)
		draw_circle(sys_center + Vector2(6, -1), 1.2, Colors.MUSTARD)
		# Стопка дискет 5.25" — правый-передний угол.
		var disk_anchor: Vector2 = center + Vector2(sys_w * 0.45, 4)
		for i in 3:
			var dx: float = float(i) * 1.0
			var dy: float = float(i) * -1.0
			var r := Rect2(disk_anchor.x + dx - 3, disk_anchor.y + dy - 3, 6, 6)
			draw_rect(r, Colors.PAPER_3, true)
			draw_rect(r, Colors.INK, false, 1.0)
		# Верхняя дискета — magenta-полоска (label).
		var top_label := Rect2(disk_anchor.x + 2 - 2, disk_anchor.y - 2 - 1, 2, 1)
		draw_rect(top_label, Colors.MAGENTA, true)

	# Эпоха «16-бит» (1989-1995): цветной CRT + тонкий системник + дискета 3.5" + мышь.
	func _draw_16bit_desk(center: Vector2) -> void:
		# Цветной CRT — шире, тоньше рамкой.
		var crt_center: Vector2 = center + Vector2(0, -12)
		var crt_w: float = 26.0
		var crt_h: float = 18.0
		var crt_pts := PackedVector2Array([
			crt_center + Vector2(-crt_w * 0.5, -crt_h * 0.5),
			crt_center + Vector2(crt_w * 0.5, -crt_h * 0.5),
			crt_center + Vector2(crt_w * 0.5, crt_h * 0.5),
			crt_center + Vector2(-crt_w * 0.5, crt_h * 0.5),
		])
		draw_colored_polygon(crt_pts, Colors.PAPER_4.darkened(0.05))
		draw_polyline(PackedVector2Array([crt_pts[0], crt_pts[1], crt_pts[2], crt_pts[3], crt_pts[0]]), Colors.INK, 1.5)
		# Экран — больше, чем у 8-bit (рамка тоньше).
		var screen_rect := Rect2(crt_center.x - crt_w * 0.4, crt_center.y - crt_h * 0.4, crt_w * 0.8, crt_h * 0.8)
		draw_rect(screen_rect, Colors.INK_SOFT, true)
		# 4 цветных «спрайтовых» прямоугольника внутри экрана — stage-цвета вперемешку.
		var sp_origin: Vector2 = screen_rect.position + Vector2(1.5, 1.5)
		var sp_step: float = 4.0
		var sp_colors: Array[Color] = [Colors.BLUE, Colors.VIOLET, Colors.ORANGE, Colors.LIME]
		for i in 4:
			var px: float = sp_origin.x + float(i % 2) * (sp_step + 1.5)
			var py: float = sp_origin.y + float(i / 2) * (sp_step + 1.0)
			draw_rect(Rect2(px, py, sp_step, sp_step - 1.0), sp_colors[i], true)
		# Тонкий системник.
		var sys_center: Vector2 = center + Vector2(0, 0)
		var sys_w: float = 22.0
		var sys_h: float = 4.0
		var sys_pts := PackedVector2Array([
			sys_center + Vector2(-sys_w * 0.5, -sys_h * 0.5),
			sys_center + Vector2(sys_w * 0.5, -sys_h * 0.5),
			sys_center + Vector2(sys_w * 0.5, sys_h * 0.5),
			sys_center + Vector2(-sys_w * 0.5, sys_h * 0.5),
		])
		draw_colored_polygon(sys_pts, Colors.PAPER_3)
		draw_polyline(PackedVector2Array([sys_pts[0], sys_pts[1], sys_pts[2], sys_pts[3], sys_pts[0]]), Colors.INK, 1.5)
		# 1 LED — минимализм.
		draw_circle(sys_center + Vector2(-sys_w * 0.4, 0), 1.2, Colors.MAGENTA)
		# Дискета 3.5" — правый-передний угол. Один квадратик, темнее (плотный пластик).
		var disk_anchor: Vector2 = center + Vector2(sys_w * 0.4, 4)
		var disk_rect := Rect2(disk_anchor.x - 3.5, disk_anchor.y - 3.5, 7, 7)
		draw_rect(disk_rect, Colors.INK_SOFT, true)
		draw_rect(disk_rect, Colors.INK, false, 1.0)
		# Белая label-полоска на дискете.
		draw_rect(Rect2(disk_anchor.x - 2, disk_anchor.y - 1, 4, 2), Colors.PAPER_2, true)
		# Мышь — рядом с дискетой, маленький овал.
		var mouse_center: Vector2 = disk_anchor + Vector2(8, 1)
		var mouse_rect := Rect2(mouse_center.x - 3, mouse_center.y - 2, 6, 4)
		draw_rect(mouse_rect, Colors.PAPER_2, true)
		draw_rect(mouse_rect, Colors.INK, false, 1.0)


class _ProjectPoster extends Control:
	var _room: StudioRoom = null
	var _title_label: Label = null
	var _subtitle_label: Label = null
	var _stage_strip_color: Color = Colors.INK_SOFT
	var _strip_dirty: bool = true
	# P5 Задача 4: 4 мини-полоски прогресса (D/C/A/S) под title+meta.
	# Каждая bar — frame ColorRect + fill ColorRect внутри. Fill анимируется tween'ом
	# на size.x от 0 до 26 * progress при каждом _on_project_progressed.
	const MINI_BAR_W: float = 26.0
	const MINI_BAR_H: float = 6.0
	const MINI_BAR_SEP: float = 2.0
	const MINI_BAR_Y: float = 62.0
	const MINI_LABEL_Y: float = 70.0
	const STAGE_LETTERS: Dictionary = {
		"design": "Д",
		"code":   "К",
		"art":    "А",
		"sound":  "З",
	}
	var _stage_bar_fills: Dictionary = {}  # stage -> ColorRect (fill, его size.x tween'ится)
	var _stage_bar_frames: Dictionary = {} # stage -> ColorRect (frame, фон)

	func set_room(room: StudioRoom) -> void:
		_room = room

	func _ready() -> void:
		_build_text()
		_build_stage_bars()

	func _build_text() -> void:
		# Заголовок — название проекта.
		_title_label = Label.new()
		_title_label.theme_type_variation = "h3"
		_title_label.add_theme_color_override("font_color", Colors.INK)
		_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_title_label.text = ""
		_title_label.position = Vector2(8.0, 6.0)
		_title_label.size = Vector2(StudioRoom.POSTER_W - 16.0, 22.0)
		_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_title_label.clip_text = true
		add_child(_title_label)
		# Подзаголовок — жанр · платформа.
		_subtitle_label = Label.new()
		_subtitle_label.theme_type_variation = "small"
		_subtitle_label.add_theme_color_override("font_color", Colors.INK_SOFT)
		_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_subtitle_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_subtitle_label.text = ""
		_subtitle_label.position = Vector2(8.0, 30.0)
		_subtitle_label.size = Vector2(StudioRoom.POSTER_W - 16.0, 20.0)
		_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_subtitle_label.clip_text = true
		add_child(_subtitle_label)

	# P5 Задача 4: 4 vertical mini-bars (26×6) под title+meta.
	# Размещение: ширина 4×26 + 3×2 = 110 ≤ 120 (POSTER_W). Сентрируем.
	func _build_stage_bars() -> void:
		var total_w: float = float(Project.STAGES.size()) * MINI_BAR_W + float(Project.STAGES.size() - 1) * MINI_BAR_SEP
		var start_x: float = (StudioRoom.POSTER_W - total_w) / 2.0
		for i in Project.STAGES.size():
			var stage: String = Project.STAGES[i]
			var x: float = start_x + float(i) * (MINI_BAR_W + MINI_BAR_SEP)
			# Frame (фон полоски).
			var frame := ColorRect.new()
			frame.color = Colors.INK_SOFT
			frame.position = Vector2(x, MINI_BAR_Y)
			frame.size = Vector2(MINI_BAR_W, MINI_BAR_H)
			frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(frame)
			_stage_bar_frames[stage] = frame
			# Fill (растущая внутри полоска).
			var fill := ColorRect.new()
			fill.color = Colors.for_stage(stage)
			fill.position = Vector2(x, MINI_BAR_Y)
			fill.size = Vector2(0.0, MINI_BAR_H)
			fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(fill)
			_stage_bar_fills[stage] = fill
			# Letter под bar'ом.
			var letter := Label.new()
			letter.text = STAGE_LETTERS.get(stage, "?")
			letter.theme_type_variation = "xs"
			letter.add_theme_color_override("font_color", Colors.INK_SOFT)
			letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			letter.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			letter.position = Vector2(x - 2.0, MINI_LABEL_Y)
			letter.size = Vector2(MINI_BAR_W + 4.0, 10.0)
			letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(letter)

	# P5: Обновление progress'ов по 4 стадиям. stage_progresses: {stage: 0.0..1.0}.
	func set_stage_progress(stage_progresses: Dictionary) -> void:
		for stage in Project.STAGES:
			var fill: ColorRect = _stage_bar_fills.get(stage)
			if fill == null or not is_instance_valid(fill):
				continue
			var p: float = clampf(float(stage_progresses.get(stage, 0.0)), 0.0, 1.0)
			var target_w: float = MINI_BAR_W * p
			# Tween на size.x за MOTION_FAST. Старые tween'ы можно не убивать —
			# Godot Tween по тому же property continues smoothly если value меняется.
			# Чтобы избежать «накопления» — kill prev tween через meta.
			if fill.has_meta("active_tween"):
				var prev: Variant = fill.get_meta("active_tween")
				if prev != null and prev is Tween and (prev as Tween).is_valid():
					(prev as Tween).kill()
			var tw: Tween = create_tween()
			fill.set_meta("active_tween", tw)
			tw.tween_property(fill, "size:x", target_w, Spacing.MOTION_FAST)

	func _draw() -> void:
		# Sticker shadow.
		var shadow_rect := Rect2(Vector2(3, 3), size)
		draw_rect(shadow_rect, Color(0, 0, 0, 0.5), true)
		# Paper-фон.
		var bg_rect := Rect2(Vector2.ZERO, size)
		draw_rect(bg_rect, Colors.PAPER_2, true)
		# Ink-border 1.5px.
		draw_rect(bg_rect, Colors.INK, false, 1.5)
		# Stage-полоска внизу — 4px высотой, на всю ширину.
		var strip_rect := Rect2(Vector2(0, size.y - 4.0), Vector2(size.x, 4.0))
		draw_rect(strip_rect, _stage_strip_color, true)

	func refresh_from_state() -> void:
		if not GameState.has_active_project():
			return
		var project: Project = GameState.current_project
		_title_label.text = _truncate(project.title, 16)
		var genre_name: String = ContentLoader.get_genre(project.genre_id).get("name", project.genre_id)
		var console_name: String = ContentLoader.get_console(project.console_id).get("name", project.console_id)
		_subtitle_label.text = "%s · %s" % [_truncate(genre_name, 10), _truncate(console_name, 10)]
		refresh_stage_strip()
		# Сбрасываем прогресс-bars на старте (новый проект → все нули).
		var fresh_progresses: Dictionary = {}
		for stage in Project.STAGES:
			fresh_progresses[stage] = float(project.progress.get(stage, 0.0))
		set_stage_progress(fresh_progresses)

	func refresh_stage_strip() -> void:
		if not GameState.has_active_project():
			return
		var project: Project = GameState.current_project
		var stage: String = project.dominant_stage()
		var new_color: Color = Colors.for_stage(stage)
		if new_color != _stage_strip_color:
			_stage_strip_color = new_color
			queue_redraw()

	static func _truncate(s: String, max_len: int) -> String:
		if s.length() <= max_len:
			return s
		return s.substr(0, max_len - 1) + "…"


# --- Helper class: Circle drawer (inner) ---

class _CircleDraw extends Control:
	var diameter: int = 28
	var color: Color = Colors.MUSTARD

	func _draw() -> void:
		var r: float = float(diameter) / 2.0
		var center: Vector2 = Vector2(r, r)
		# Sticker shadow — solid offset 3×3.
		draw_circle(center + Vector2(3, 3), r, Color(0, 0, 0, 0.55))
		draw_circle(center, r, color)
		# Ink ring.
		draw_arc(center, r - 1.0, 0, TAU, 32, Colors.INK, 2.0, true)
