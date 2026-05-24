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

# P2: постоянные маркеры `!` над аватарами с unresolved life events.
# emp_id -> Control. Очищаются по life_event_resolved.
var _life_event_markers: Dictionary = {}

# P2: трекинг ID-ов команды для детекта найма/увольнения в _on_team_changed.
# Без него _rebuild_seats тупо пересоздаёт всех, и pop-in происходит у всех.
var _seen_emp_ids: Array[String] = []


func _ready() -> void:
	clip_contents = true
	# P1: поднимаем минимум высоты до 480, чтобы work-ticks rise space не обрезался
	# и комната дышала в центральной колонке (Артдир, P1 §«Передача Внуку» №1).
	custom_minimum_size = Vector2(560, 480)
	# Подписки.
	GameState.team_changed.connect(_on_team_changed)
	GameState.project_progressed.connect(_on_project_progressed)
	GameState.project_released.connect(_on_project_released)
	GameState.employee_left.connect(_on_employee_left)
	GameState.life_event_pending.connect(_on_life_event_pending)
	GameState.life_event_resolved.connect(_on_life_event_resolved)
	TimeManager.tick.connect(_on_week_tick)
	_rng.seed = 0xD0117EAA
	_rebuild_seats()
	# Заполняем _seen_emp_ids первичным составом.
	for emp in GameState.team:
		_seen_emp_ids.append(emp.id)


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
		ctrl.position = iso_pos - ctrl.size / 2.0 - Vector2(0, 16)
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
	_seen_emp_ids = current_ids
	queue_redraw()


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


func _on_project_progressed(_project) -> void:
	# Каждую неделю случайному сотруднику — work-tick.
	_spawn_random_tick()


func _on_project_released(_rg) -> void:
	# P2: celebration — все аватары jump + конфетти.
	_play_release_celebration()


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


func _on_week_tick(_week: int) -> void:
	# Перерисовка era-wall (цвет может меняться).
	queue_redraw()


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
		if (stage == "code" or stage == "art") and quality_code < 0.4:
			bug_chance = 0.12
		if _rng.randf() < bug_chance:
			# Debug если на code-stage и quality > 50.
			if stage == "code" and quality_code > 0.7:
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
