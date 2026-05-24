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

const TILE_W: float = 80.0
const TILE_D: float = 40.0
const FLOOR_TILES_X: int = 7
const FLOOR_TILES_Y: int = 5
const WALL_HEIGHT: float = 180.0
const SEAT_POSITIONS: Array[Vector2] = [
	Vector2(1, 1),
	Vector2(3, 1),
	Vector2(5, 1),
	Vector2(1, 3),
	Vector2(3, 3),
	Vector2(5, 3),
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


func _ready() -> void:
	clip_contents = true
	# P1: поднимаем минимум высоты до 480, чтобы work-ticks rise space не обрезался
	# и комната дышала в центральной колонке (Артдир, P1 §«Передача Внуку» №1).
	custom_minimum_size = Vector2(560, 480)
	# Подписки.
	GameState.team_changed.connect(_on_team_changed)
	GameState.project_progressed.connect(_on_project_progressed)
	TimeManager.tick.connect(_on_week_tick)
	_rng.seed = 0xD0117EAA
	_rebuild_seats()


func _draw() -> void:
	# Origin — центр верха области.
	_origin = Vector2(size.x / 2.0, 40.0)
	_draw_floor()
	_draw_walls()
	_draw_desks()


# Изометрические утилиты.
func iso(tx: float, ty: float) -> Vector2:
	return Vector2((tx - ty) * TILE_W * 0.5, (tx + ty) * TILE_D * 0.5)


func iso_point(tile: Vector2) -> Vector2:
	return _origin + iso(tile.x, tile.y)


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


# --- Сотрудники как Control'ы (аватары) ---

func _rebuild_seats() -> void:
	for c in _avatars.values():
		(c as Node).queue_free()
	_avatars.clear()
	queue_redraw()
	for i in min(GameState.team.size(), SEAT_POSITIONS.size()):
		var emp: Employee = GameState.team[i]
		var seat: Vector2 = SEAT_POSITIONS[i]
		var avatar := _make_seated_avatar(emp, seat)
		add_child(avatar)
		_avatars[emp.id] = avatar


func _make_seated_avatar(emp: Employee, tile: Vector2) -> Control:
	var size_px: int = 56
	var wrap := Button.new()
	wrap.flat = true
	wrap.focus_mode = Control.FOCUS_NONE
	wrap.custom_minimum_size = Vector2(size_px, size_px)
	# Позиционирование: центр над столом, чуть выше.
	# `position` выставим в _process после draw — _origin зависит от size.
	wrap.set_meta("tile", tile)
	wrap.set_meta("emp_id", emp.id)
	wrap.pressed.connect(_on_seat_pressed.bind(emp.id))
	# Аватар-изображение — переиспользуем глобальный helper из родительского UI
	# (но StudioRoom самостоятелен, поэтому создаём здесь).
	var svg_path: String = _avatar_svg_for(emp.id)
	if ResourceLoader.exists(svg_path):
		var tex := TextureRect.new()
		tex.texture = load(svg_path)
		tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.size = Vector2(size_px, size_px)
		tex.set_anchors_preset(Control.PRESET_FULL_RECT)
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


func _process(_delta: float) -> void:
	# Сидушки позиционируем после первого draw (когда _origin корректен).
	for emp_id in _avatars.keys():
		var ctrl: Control = _avatars[emp_id]
		var tile: Vector2 = ctrl.get_meta("tile")
		var iso_pos: Vector2 = iso_point(tile)
		ctrl.position = iso_pos - ctrl.size / 2.0 - Vector2(0, 16)


func _on_seat_pressed(employee_id: String) -> void:
	employee_clicked.emit(employee_id)


# --- Signals ---

func _on_team_changed() -> void:
	_rebuild_seats()


func _on_project_progressed(_project) -> void:
	# Каждую неделю случайному сотруднику — work-tick.
	_spawn_random_tick()


func _on_week_tick(_week: int) -> void:
	# Перерисовка era-wall (цвет может меняться).
	queue_redraw()


# --- Work-ticks (HANDOFF §9.3) ---

func _spawn_random_tick() -> void:
	if GameState.team.is_empty():
		return
	if not GameState.has_active_project():
		return
	var emp_idx: int = _rng.randi() % min(GameState.team.size(), SEAT_POSITIONS.size())
	var emp: Employee = GameState.team[emp_idx]
	if not emp.is_available():
		return
	# Тип тика — текущая dominant stage проекта.
	var stage: String = GameState.current_project.dominant_stage()
	var multiplier: int = max(1, int(emp.skill_for(stage) * 4.0))
	_spawn_tick(emp.id, stage, multiplier)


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
	fade.tween_callback(tick.queue_free)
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
		"research": return "?"
		_:        return "✦"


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
