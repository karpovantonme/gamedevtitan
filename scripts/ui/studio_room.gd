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
	var size_px: int = 48
	var wrap := Button.new()
	wrap.flat = true
	wrap.focus_mode = Control.FOCUS_NONE
	wrap.custom_minimum_size = Vector2(size_px, size_px)
	wrap.size = Vector2(size_px, size_px)
	wrap.clip_contents = true
	# Позиционирование: центр над столом, чуть выше. _relayout_seats применит
	# offset = -(0.6 × size) = -28 (сидит за столом, ноги скрыты столом).
	wrap.set_meta("tile", tile)
	wrap.set_meta("emp_id", emp.id)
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
	_origin = Vector2(size.x / 2.0, 40.0)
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

class _FurnitureOverlay extends Control:
	var era_id: String = "era_dawn"
	var parent_room: StudioRoom = null

	func _draw() -> void:
		if parent_room == null:
			return
		for tile in StudioRoom.SEAT_POSITIONS:
			var center: Vector2 = parent_room.iso_point(tile)
			match era_id:
				"era_dawn":  _draw_dawn_desk(center)
				"era_8bit":  _draw_8bit_desk(center)
				"era_16bit": _draw_16bit_desk(center)
				_:           _draw_dawn_desk(center)

	# Эпоха «Заря» (1972-1982): телетайп + лампа + кружка. Тёплая палитра только.
	func _draw_dawn_desk(center: Vector2) -> void:
		# Телетайп: параллелограмм-«коробка» 32×18, чуть смещён к задней стороне стола.
		var tt_anchor: Vector2 = center + Vector2(0, -10)
		var tt_w: float = 32.0
		var tt_h: float = 14.0
		var tt_pts := PackedVector2Array([
			tt_anchor + Vector2(-tt_w * 0.5, -tt_h * 0.5),
			tt_anchor + Vector2(tt_w * 0.5, -tt_h * 0.5),
			tt_anchor + Vector2(tt_w * 0.5, tt_h * 0.5),
			tt_anchor + Vector2(-tt_w * 0.5, tt_h * 0.5),
		])
		draw_colored_polygon(tt_pts, Colors.PAPER_3)
		draw_polyline(PackedVector2Array([tt_pts[0], tt_pts[1], tt_pts[2], tt_pts[3], tt_pts[0]]), Colors.INK, 1.5)
		# Клавиатура — 3 горизонтальные полоски внутри корпуса (нижняя половина).
		for i in 3:
			var ky: float = tt_anchor.y + 1.0 + float(i) * 2.5
			var key_rect := Rect2(tt_anchor.x - tt_w * 0.4, ky, tt_w * 0.8, 1.0)
			draw_rect(key_rect, Colors.INK_SOFT, true)
		# Лента бумаги: вертикальная полоска свешивается с переднего края.
		# P3-долг (Редактор P2.1): контраст ленты подняли с 0.15 → 0.35
		# (середина диапазона 0.3-0.4) — на тёплом paper-фоне читается с
		# расстояния, не «звенит» как чистый INK.
		var paper_color: Color = Colors.PAPER_2.lerp(Colors.INK_SOFT, 0.35)
		var paper_top: Vector2 = tt_anchor + Vector2(tt_w * 0.3, tt_h * 0.5)
		draw_line(paper_top, paper_top + Vector2(1.0, 18.0), paper_color, 2.5)
		# Лампа в левом-заднем углу: палка + абажур (трапеция).
		var lamp_base: Vector2 = center + Vector2(-tt_w * 0.5 - 4, -2)
		var lamp_top: Vector2 = lamp_base + Vector2(0, -12)
		draw_line(lamp_base, lamp_top, Colors.INK_SOFT, 1.5)
		var shade_pts := PackedVector2Array([
			lamp_top + Vector2(-3, 0),
			lamp_top + Vector2(3, 0),
			lamp_top + Vector2(6, 6),
			lamp_top + Vector2(-6, 6),
		])
		draw_colored_polygon(shade_pts, Colors.MUSTARD_TINT)
		draw_polyline(PackedVector2Array([shade_pts[0], shade_pts[1], shade_pts[2], shade_pts[3], shade_pts[0]]), Colors.MUSTARD_2, 1.0)
		# Кружка кофе — правый-передний угол.
		var mug_center: Vector2 = center + Vector2(tt_w * 0.45, 4)
		draw_circle(mug_center, 3.0, Colors.ORANGE_2)
		draw_arc(mug_center, 3.0, 0, TAU, 16, Colors.INK, 1.0, true)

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
