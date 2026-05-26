class_name DistributedStudio
extends Control

# Dollhouse view для Era 9 (era_future_distributed).
# P16-C: замена studio_room при переходе в Era 9.
#
# Layout: grid 3-5 ячеек, каждая ~300×200 px — мини-комната одного сотрудника.
# Каждая ячейка рисует:
#   - фоновое окно (вид из квартиры: небо + горизонт)
#   - пол (тёплые деревянные плашки)
#   - рабочий стол (ноутбук-прямоугольник + чашка)
#   - растение в горшке (Sims-style)
#   - аватар сотрудника (PNG из assets/generated/characters/)
#   - online-индикатор (зелёный круг) или busy (янтарный)
#   - имя + роль (снизу)
#
# Процедурная отрисовка через _draw() — без новых ассетов.
# Аватары: assets/generated/characters/*.png (Wave 1 P-Antigravity).
#
# При Era ≠ era_future_distributed — скрываем (hide), показываем studio_room.
# Переключатель живёт в studio_room.gd (или phase_0_ui.gd).


signal employee_clicked(employee_id: String)

# Размер одной ячейки.
const CELL_W: float = 300.0
const CELL_H: float = 200.0
const CELL_GAP: float = 16.0
const MAX_COLS: int = 3   # максимум 3 ячейки в ряд

# Цвета «distributed» темы (warm paper + remote-work accents).
const BG_WALL      := Color("#F5EDD8")    # тёплая стена
const BG_FLOOR     := Color("#C9A87A")    # паркет — тёплый коричневый
const BG_FLOOR_2   := Color("#B89460")    # тёмная полоса паркета
const SKY_TOP      := Color("#7EC8E3")    # небо вверху окна
const SKY_BOT      := Color("#C9E8F4")    # небо внизу (светлее)
const HORIZON      := Color("#D4E8B0")    # горизонт / крыши
const WIN_FRAME    := Color("#8B6B45")    # рама окна
const DESK_COLOR   := Color("#D4B896")    # стол (светлое дерево)
const DESK_SHADOW  := Color("#A0826A")
const LAPTOP_BODY  := Color("#E8E8E8")    # ноутбук (корпус)
const LAPTOP_SCREEN := Color("#A0C8E0")   # экран ноутбука (синеватый)
const CUP_COLOR    := Color("#D4583A")    # кружка (красная)
const PLANT_POT    := Color("#A05030")    # горшок
const PLANT_LEAF   := Color("#4A9A50")    # листья
const PLANT_LEAF_2 := Color("#2E7A38")
const ONLINE_COLOR := Color("#22C55E")    # online (зелёный)
const BUSY_COLOR   := Color("#F59E0B")    # busy (янтарный)
const OFFLINE_COLOR := Color("#6B7280")   # offline (серый)
const NAME_BG      := Color(0.18, 0.14, 0.10, 0.75)  # полупрозрачный тёмный
const NAME_INK     := Color("#FFF5E1")

# Данные о сотрудниках — загружается в refresh().
var _cells: Array[Dictionary] = []  # [{emp_id, name, role, avatar_tex, status}, ...]

# Кэш загруженных текстур аватаров.
var _avatar_cache: Dictionary = {}

# Clickable rects для детекции кликов.
var _click_rects: Array[Dictionary] = []  # [{rect, emp_id}]

# RNG для стабильных seed-based вариаций (вид из окна, положение растения).
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Загружаем текущую команду.
	refresh()
	# Подписка на сигналы команды.
	if GameState.has_signal("team_changed"):
		GameState.team_changed.connect(_on_team_changed)


func refresh() -> void:
	_cells.clear()
	_click_rects.clear()
	var team: Array = GameState.employees if GameState.has("employees") else []
	var idx: int = 0
	for emp in team:
		var emp_id: String = emp.get("id", str(idx))
		var cell: Dictionary = {
			"emp_id":   emp_id,
			"name":     emp.get("name", "?"),
			"role":     emp.get("role", ""),
			"status":   emp.get("status", "online"),   # online / busy / offline
			"avatar_tex": _load_avatar(emp_id),
			"seed":     emp_id.hash() & 0x7FFFFFFF,    # детерминированный seed для вариаций
		}
		_cells.append(cell)
		idx += 1
	_update_layout()
	queue_redraw()


func _update_layout() -> void:
	# Рассчитываем минимальный размер под количество ячеек.
	var n: int = _cells.size()
	if n == 0:
		custom_minimum_size = Vector2(CELL_W, CELL_H)
		return
	var cols: int = min(n, MAX_COLS)
	var rows: int = ceili(float(n) / float(cols))
	var w: float = cols * CELL_W + (cols - 1) * CELL_GAP + CELL_GAP * 2
	var h: float = rows * CELL_H + (rows - 1) * CELL_GAP + CELL_GAP * 2
	custom_minimum_size = Vector2(w, h)


func _draw() -> void:
	var n: int = _cells.size()
	if n == 0:
		_draw_empty_placeholder()
		return
	_click_rects.clear()
	var cols: int = min(n, MAX_COLS)
	for i in range(n):
		var col: int = i % cols
		var row: int = i / cols
		var cell_x: float = CELL_GAP + col * (CELL_W + CELL_GAP)
		var cell_y: float = CELL_GAP + row * (CELL_H + CELL_GAP)
		var cell_rect := Rect2(cell_x, cell_y, CELL_W, CELL_H)
		_draw_cell(cell_rect, _cells[i])
		_click_rects.append({"rect": cell_rect, "emp_id": _cells[i]["emp_id"]})


func _draw_cell(rect: Rect2, cell: Dictionary) -> void:
	var seed_val: int = cell.get("seed", 0)
	_rng.seed = seed_val

	# --- Тень ячейки ---
	var shadow_rect := Rect2(rect.position + Vector2(4, 4), rect.size)
	draw_rect(shadow_rect, Color(0, 0, 0, 0.18), true, 0.0)

	# --- Фоновая стена ---
	draw_rect(rect, BG_WALL, true, 0.0)
	# Слабый border карточки
	draw_rect(rect, Color(WIN_FRAME.r, WIN_FRAME.g, WIN_FRAME.b, 0.5), false, 1.5)

	# --- Окно (левая или правая треть, seed-based) ---
	var win_on_right: bool = (seed_val % 2) == 0
	_draw_window(rect, win_on_right, seed_val)

	# --- Пол (нижние 30% ячейки) ---
	_draw_floor(rect)

	# --- Стол с ноутбуком ---
	_draw_desk(rect, seed_val)

	# --- Растение ---
	_draw_plant(rect, win_on_right, seed_val)

	# --- Аватар ---
	_draw_avatar(rect, cell)

	# --- Online-индикатор ---
	_draw_status_dot(rect, cell.get("status", "online"))

	# --- Имя + роль ---
	_draw_name_tag(rect, cell)


func _draw_window(rect: Rect2, on_right: bool, seed_val: int) -> void:
	# Окно занимает 30% ширины и 40% высоты ячейки, верхняя треть.
	var win_w: float = rect.size.x * 0.28
	var win_h: float = rect.size.y * 0.42
	var win_x: float = rect.position.x + (rect.size.x * 0.65 if on_right else rect.size.x * 0.06)
	var win_y: float = rect.position.y + rect.size.y * 0.06
	var win_rect := Rect2(win_x, win_y, win_w, win_h)

	# Небо (градиент через два прямоугольника)
	var sky_top_h: float = win_h * 0.6
	draw_rect(Rect2(win_rect.position, Vector2(win_w, sky_top_h)), SKY_TOP, true, 0.0)
	draw_rect(Rect2(win_rect.position + Vector2(0, sky_top_h), Vector2(win_w, win_h - sky_top_h)),
			SKY_BOT, true, 0.0)

	# Горизонт (здания / деревья — простые прямоугольники)
	var hor_y: float = win_rect.position.y + win_h * 0.55
	var bld_count: int = 2 + (seed_val % 3)
	var bld_w: float = win_w / float(bld_count + 1)
	for b in range(bld_count):
		var bx: float = win_rect.position.x + b * bld_w + (seed_val * 7 % 8)
		var bh: float = win_h * (0.18 + float((seed_val + b * 13) % 10) * 0.02)
		var by: float = hor_y - bh
		draw_rect(Rect2(bx, by, bld_w * 0.7, bh), HORIZON, true, 0.0)

	# Рама окна (border)
	draw_rect(win_rect, WIN_FRAME, false, 2.5)
	# Горизонтальная перекладина (импост)
	var mid_y: float = win_rect.position.y + win_h * 0.5
	draw_line(Vector2(win_rect.position.x, mid_y), Vector2(win_rect.end.x, mid_y), WIN_FRAME, 1.5)
	# Вертикальная перекладина
	var mid_x: float = win_rect.position.x + win_w * 0.5
	draw_line(Vector2(mid_x, win_rect.position.y), Vector2(mid_x, win_rect.end.y), WIN_FRAME, 1.5)


func _draw_floor(rect: Rect2) -> void:
	var floor_h: float = rect.size.y * 0.28
	var floor_y: float = rect.end.y - floor_h
	var floor_rect := Rect2(rect.position.x, floor_y, rect.size.x, floor_h)
	draw_rect(floor_rect, BG_FLOOR, true, 0.0)
	# Полосы паркета
	var plank_h: float = floor_h / 4.0
	for p in range(4):
		if p % 2 == 0:
			var py: float = floor_y + p * plank_h
			draw_rect(Rect2(rect.position.x, py, rect.size.x, plank_h), BG_FLOOR_2, true, 0.0)


func _draw_desk(rect: Rect2, seed_val: int) -> void:
	# Стол посередине ячейки, на пол-уровне.
	var desk_w: float = rect.size.x * 0.52
	var desk_h: float = 18.0
	var floor_y: float = rect.end.y - rect.size.y * 0.28
	var desk_x: float = rect.position.x + (rect.size.x - desk_w) * 0.5
	var desk_y: float = floor_y - desk_h - 30.0  # немного над полом

	# Столешница
	var desk_rect := Rect2(desk_x, desk_y, desk_w, desk_h)
	draw_rect(desk_rect, DESK_COLOR, true, 0.0)
	draw_rect(Rect2(desk_x, desk_y + desk_h - 4, desk_w, 4), DESK_SHADOW, true, 0.0)
	# Ножки стола
	draw_rect(Rect2(desk_x + 8, desk_y + desk_h, 6, 18), DESK_SHADOW, true, 0.0)
	draw_rect(Rect2(desk_x + desk_w - 14, desk_y + desk_h, 6, 18), DESK_SHADOW, true, 0.0)

	# Ноутбук
	var lap_w: float = 60.0
	var lap_h: float = 38.0
	var lap_x: float = desk_x + desk_w * 0.30
	var lap_y: float = desk_y - lap_h - 2
	# Экран (откинутый назад)
	var screen_pts := PackedVector2Array([
		Vector2(lap_x + 6, lap_y),
		Vector2(lap_x + lap_w - 4, lap_y),
		Vector2(lap_x + lap_w - 4, lap_y + lap_h * 0.6),
		Vector2(lap_x + 6, lap_y + lap_h * 0.6),
	])
	draw_colored_polygon(screen_pts, LAPTOP_BODY)
	# Экран внутри (синеватый)
	var inner_pts := PackedVector2Array([
		Vector2(lap_x + 10, lap_y + 4),
		Vector2(lap_x + lap_w - 8, lap_y + 4),
		Vector2(lap_x + lap_w - 8, lap_y + lap_h * 0.6 - 4),
		Vector2(lap_x + 10, lap_y + lap_h * 0.6 - 4),
	])
	draw_colored_polygon(inner_pts, LAPTOP_SCREEN)
	# База ноутбука
	draw_rect(Rect2(lap_x, lap_y + lap_h * 0.6, lap_w, 8), LAPTOP_BODY, true, 0.0)
	draw_rect(Rect2(lap_x, lap_y + lap_h * 0.6, lap_w, 2), DESK_SHADOW, true, 0.0)

	# Чашка (справа от ноутбука)
	var cup_x: float = desk_x + desk_w * 0.68
	var cup_y: float = desk_y - 22
	draw_rect(Rect2(cup_x, cup_y + 8, 14, 14), CUP_COLOR, true, 0.0)
	draw_rect(Rect2(cup_x + 1, cup_y + 8, 12, 3), CUP_COLOR.lightened(0.3), true, 0.0)
	# Ручка чашки
	draw_arc(Vector2(cup_x + 16, cup_y + 14), 5.0, -PI * 0.5, PI * 0.5, 8, CUP_COLOR, 2.0)


func _draw_plant(rect: Rect2, win_on_right: bool, seed_val: int) -> void:
	# Растение ставим у окна (но на противоположной от рабочего стола стороне).
	var floor_y: float = rect.end.y - rect.size.y * 0.28
	var plant_x: float
	if win_on_right:
		plant_x = rect.position.x + rect.size.x * 0.72
	else:
		plant_x = rect.position.x + rect.size.x * 0.08
	var plant_y: float = floor_y

	# Горшок (трапеция)
	var pot_pts := PackedVector2Array([
		Vector2(plant_x - 8, plant_y),
		Vector2(plant_x + 8, plant_y),
		Vector2(plant_x + 6, plant_y - 18),
		Vector2(plant_x - 6, plant_y - 18),
	])
	draw_colored_polygon(pot_pts, PLANT_POT)

	# Листья (3 дуги/овала)
	var leaf_variants: int = 2 + (seed_val % 2)
	for l in range(leaf_variants + 1):
		var angle: float = (float(l) / float(leaf_variants + 1)) * PI - PI * 0.5
		var leaf_len: float = 22.0 + float((seed_val + l * 7) % 8) * 2.0
		var lx: float = plant_x + cos(angle) * leaf_len * 0.5
		var ly: float = plant_y - 18 - sin(abs(angle)) * leaf_len
		draw_line(Vector2(plant_x, plant_y - 18), Vector2(lx, ly),
				PLANT_LEAF if l % 2 == 0 else PLANT_LEAF_2, 4.0)
		# Кончик листа
		draw_circle(Vector2(lx, ly), 5.0, PLANT_LEAF if l % 2 == 0 else PLANT_LEAF_2)


func _draw_avatar(rect: Rect2, cell: Dictionary) -> void:
	# Аватар — круг с PNG-текстурой или цветной заглушкой.
	var av_size: float = 40.0
	var av_x: float = rect.position.x + rect.size.x * 0.5 - av_size * 0.5
	# Чуть выше рабочей зоны — «сотрудник за столом»
	var floor_y: float = rect.end.y - rect.size.y * 0.28
	var av_y: float = floor_y - 95.0

	# Фоновый круг (border)
	var center := Vector2(av_x + av_size * 0.5, av_y + av_size * 0.5)
	draw_circle(center, av_size * 0.5 + 2, Color("#D4C5A0"))

	var tex: Texture2D = cell.get("avatar_tex", null)
	if tex != null:
		# Рисуем аватар PNG в квадрате (Godot draw_texture_rect не клиппирует в круг,
		# но на практике PNG-аватары уже круглые или с прозрачностью).
		draw_texture_rect(tex, Rect2(av_x, av_y, av_size, av_size), false)
	else:
		# Заглушка — цветной круг с инициалом.
		var seed_val: int = cell.get("seed", 0)
		var hue: float = float(seed_val % 360) / 360.0
		var av_color := Color.from_hsv(hue, 0.45, 0.75)
		draw_circle(center, av_size * 0.5, av_color)
		# Инициал
		var name_str: String = cell.get("name", "?")
		var initial: String = name_str.substr(0, 1).to_upper() if name_str.length() > 0 else "?"
		var font: Font = ThemeDB.get_project_theme().default_font if ThemeDB.get_project_theme() != null else SystemFont.new()
		draw_string(font, center - Vector2(6, -5), initial, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)


func _draw_status_dot(rect: Rect2, status: String) -> void:
	# Маленький кружок статуса в правом нижнем углу аватара.
	var av_size: float = 40.0
	var floor_y: float = rect.end.y - rect.size.y * 0.28
	var av_y: float = floor_y - 95.0
	var av_cx: float = rect.position.x + rect.size.x * 0.5
	var dot_x: float = av_cx + av_size * 0.5 - 5
	var dot_y: float = av_y + av_size - 5
	var dot_color: Color = ONLINE_COLOR
	match status:
		"busy":    dot_color = BUSY_COLOR
		"offline": dot_color = OFFLINE_COLOR
	draw_circle(Vector2(dot_x, dot_y), 6.0, Color.WHITE)
	draw_circle(Vector2(dot_x, dot_y), 5.0, dot_color)


func _draw_name_tag(rect: Rect2, cell: Dictionary) -> void:
	# Нижняя плашка с именем и ролью.
	var tag_h: float = 32.0
	var tag_rect := Rect2(rect.position.x, rect.end.y - tag_h,
			rect.size.x, tag_h)
	draw_rect(tag_rect, NAME_BG, true, 0.0)

	var name_str: String = cell.get("name", "?")
	var role_str: String = cell.get("role", "")
	var display_str: String = name_str
	if role_str.length() > 0:
		display_str = name_str + " · " + role_str

	var font: Font = ThemeDB.get_project_theme().default_font if ThemeDB.get_project_theme() != null else SystemFont.new()
	draw_string(font, Vector2(tag_rect.position.x + 8, tag_rect.position.y + 20),
			display_str, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16, 11, NAME_INK)


func _draw_empty_placeholder() -> void:
	# Когда команда пуста — показываем одну пустую комнату.
	var ph_rect := Rect2(CELL_GAP, CELL_GAP, CELL_W, CELL_H)
	draw_rect(ph_rect, BG_WALL, true, 0.0)
	draw_rect(ph_rect, Color(WIN_FRAME.r, WIN_FRAME.g, WIN_FRAME.b, 0.4), false, 1.5)
	var font: Font = ThemeDB.get_project_theme().default_font if ThemeDB.get_project_theme() != null else SystemFont.new()
	draw_string(font,
			Vector2(ph_rect.position.x + CELL_W * 0.5 - 40, ph_rect.position.y + CELL_H * 0.5),
			"Remote team...",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIST_INK_FAINT)


# ================================================================
#  СОБЫТИЯ
# ================================================================

func _on_team_changed() -> void:
	refresh()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var local_pos: Vector2 = event.position
		for cr in _click_rects:
			if (cr["rect"] as Rect2).has_point(local_pos):
				employee_clicked.emit(cr["emp_id"])
				break


# ================================================================
#  ЗАГРУЗКА АВАТАРОВ
# ================================================================

func _load_avatar(emp_id: String) -> Texture2D:
	if _avatar_cache.has(emp_id):
		return _avatar_cache[emp_id]
	# Конвенция имён из P-Antigravity Wave 1: assets/generated/characters/<emp_id>.png
	var paths: Array[String] = [
		"res://assets/generated/characters/%s.png" % emp_id,
		"res://assets/characters/%s.png" % emp_id,
	]
	for path in paths:
		if ResourceLoader.exists(path):
			var tex: Texture2D = load(path) as Texture2D
			if tex != null:
				_avatar_cache[emp_id] = tex
				return tex
	_avatar_cache[emp_id] = null
	return null


# Цвета для заглушки — нужны в _draw_avatar вне палитры EraThemes5.
const DIST_INK_FAINT := Color("#9A8866")


# ================================================================
#  PREVIEW / DEV-ФЛАГ --p16c-distributed
# ================================================================

# Вызывается из main.gd при флаге --p16c-distributed.
func capture_preview(output_path: String) -> void:
	# Инжектируем тестовые данные, рисуем и сохраняем.
	_cells = _make_demo_cells()
	_update_layout()
	queue_redraw()
	# Подождать кадр — redraw применится.
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(output_path)
	print("[DistributedStudio] preview saved: ", output_path)


func _make_demo_cells() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var names := ["Алиса", "Борис", "Вера", "Глеб", "Дина"]
	var roles := ["Арт", "Код", "Дизайн", "Звук", "Менедж"]
	var statuses := ["online", "busy", "online", "offline", "online"]
	for i in range(5):
		result.append({
			"emp_id":    "demo_%d" % i,
			"name":      names[i],
			"role":      roles[i],
			"status":    statuses[i],
			"avatar_tex": null,
			"seed":      (i * 12345 + 67890) & 0x7FFFFFFF,
		})
	return result
