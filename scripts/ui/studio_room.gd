class_name StudioRoom
extends Control

# P20-A3: preload hiring drop zone для DnD.
const HiringDropZoneScript := preload("res://scripts/ui/hiring/hiring_drop_zone.gd")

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
const SEAT_POSITIONS_DEFAULT: Array[Vector2] = [
	Vector2(1, 1),
	Vector2(5, 1),
	Vector2(9, 1),
	Vector2(1, 4),
	Vector2(5, 4),
	Vector2(9, 4),
]
# Per-era seat layouts. The three live eras share the default for now; per-era
# layouts (matching L/P footprint presets) ship in a follow-up pass once Artdir
# nails down each era's room geometry. Legacy callers keep reading SEAT_POSITIONS
# directly; new logic should read _seat_positions() so per-era seats land cleanly.
# Static var rather than const because referencing another const array inside a
# const dictionary literal can trip Godot 4.6's GUI parser; static var sidesteps
# the issue while preserving the same shape.
static var _seat_positions_per_era: Dictionary = {}
# Source of truth for legacy direct callers (drawer / panels referencing
# StudioRoom.SEAT_POSITIONS). Always equals the default layout.
const SEAT_POSITIONS: Array[Vector2] = SEAT_POSITIONS_DEFAULT

# Per-era footprint masks (FLOOR_TILES_X * FLOOR_TILES_Y bytes, row-major,
# non-zero = tile is in the floor). Empty means "use the full 11x6 rectangle"
# — current behaviour for every live era. Future L/P shapes per era assign a
# non-empty PackedByteArray here. Stored as static var rather than const
# because PackedByteArray() is not a constant expression in Godot 4.6 (the
# GUI parser rejects it even though --check-only / --test let it slip).
static var _footprint_mask_per_era: Dictionary = {}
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

# P9 / Этапы 1+2: ambient animation variables.
# Один таймер _ambient_timer обновляет все мерцающие переменные раз в ~0.1с.
# Все значения используются в _draw — queue_redraw() вызывается там же.
# Не создаёт отдельные Timer'ы под каждый элемент.
var _ambient_time: float = 0.0          # глобальное время ambient (накапливается)
var _sun_flicker_alpha: float = 1.0     # alpha блика солнца в окне (0.85..1.0)
var _plant_sway_angle: float = 0.0      # угол качания растения (рад, ±0.035)
var _window_light_alpha: float = 0.0    # alpha дневного блика на полу (0.0..0.08)
var _monitor_flicker: float = 1.0       # modulate-множитель мониторов (0.95..1.05)

# Pass 24 / A — sharp ambient flicker (lamp/cloud blink). Drops _sun_flicker_alpha
# briefly every 8..15 seconds for 0.2s. Sits on top of the slow sin-based
# _sun_flicker_alpha breathing so the room feels less metronomic without adding a
# whole new lamp prop (those land via studio_props.gd manifest when Artdir ships).
const LAMP_FLICKER_MIN_GAP: float = 8.0
const LAMP_FLICKER_MAX_GAP: float = 15.0
const LAMP_FLICKER_DURATION: float = 0.20
const LAMP_FLICKER_DEPTH: float = 0.18  # multiplies sun_flicker_alpha during the dip
var _lamp_flicker_timer: float = 0.0
var _lamp_flicker_next_gap: float = 10.0
var _lamp_flicker_active_left: float = 0.0
var _lamp_flicker_multiplier: float = 1.0   # 1.0 = no flicker, dips to 1.0-DEPTH

# Pass 24 / A — coffee steam particles. CPUParticles2D spawned over the cup in
# the coffee corner (_draw_corner_coffee). Position is re-anchored in
# _relayout_seats so it tracks zoom / resize. GPUParticles2D is not used —
# project.godot runs the gl_compatibility renderer where GPU particles are
# unsupported (see ContextAnimations comment).
var _coffee_steam: CPUParticles2D = null

# Проход 13 / A3: TeamBubbles — speech overlay над персонажами.
# Источник: AntigravityContent.get_team_reply(trigger, era).
# _speech_bubbles: emp_id → Control (активный bubble). Макс 1 на сотрудника.
# _last_idle_week: неделя последнего idle-тригера (раз в 4 недели).
# _last_salary_bubble_week: неделя последнего salary_paid bubble.
var _speech_bubbles: Dictionary = {}
var _last_idle_week: int = -99
var _last_salary_bubble_week: int = -99

# P20-A3: Drop zone для drag-and-drop найма. Создаётся в _ready(), размещается
# в нижней части студии. Не задевает AnimationPlayer (A2).
var _hire_drop_zone: Control = null  # HiringDropZone instance

# Pass 27 / Agent-2 — focus-shaped development visuals (Section 3 "Development
# as experience" in EXPERIENCE-COMPASS):
#   * `_focus_glow_halos` is a per-employee Control that sits underneath the
#     stage badge and pulses ±10% alpha in the colour of the player's
#     dominant_focus stage. The colour follows ProjectManager.dominant_focus
#     (FOCUS-driven, not quality-driven) so moving the slider relights the
#     room within one tick — "my decision is visibly shaping the game".
#   * `_focus_prose_label` is a bottom-left ticker that reads the focus
#     profile in plain Russian ("движок в потоке, графика буксует"). It
#     refreshes every PROSE_REFRESH_TICKS ticks while a project is active.
#   * `_task_bubble_chance` is the per-fire roll used by `_fire_idle_chatter`
#     to swap a generic chatter line for a project-specific task line built
#     at runtime ("Бор пишет ИИ-боссов") — no JSON edits, no overlap with
#     Agent-1's team_replies work.
var _focus_glow_halos: Dictionary = {}     # emp_id → Control halo, lives next to _stage_badges
var _focus_prose_label: Label = null
var _focus_prose_tick_counter: int = 0
const PROSE_REFRESH_TICKS: int = 3
const FOCUS_GLOW_PULSE_PERIOD: float = 2.0  # seconds for one breath cycle
const FOCUS_GLOW_ALPHA_MIN: float = 0.32
const FOCUS_GLOW_ALPHA_MAX: float = 0.55
const FOCUS_GLOW_DIAMETER: int = 28         # circle drawn behind the 16px badge
const TASK_BUBBLE_CHANCE: float = 0.55      # roll inside _fire_idle_chatter when project is active

# P20-Hotfix-A: Зум комнаты. Пользователь меняет через Ctrl+=/−/0 и колесо мыши.
# _user_zoom умножается на результат _compute_scale() — весь iso-рендер масштабируется.
# Лимиты: 0.5x..2.5x. Шаг: 0.1x (клавиши), 0.15x (колесо).
const ZOOM_MIN: float = 0.5
const ZOOM_MAX: float = 2.5
const ZOOM_STEP_KEY: float = 0.1
const ZOOM_STEP_WHEEL: float = 0.15
var _user_zoom: float = 1.0
# Индикатор зума — Label в правом верхнем углу, появляется на 1.5 сек.
var _zoom_indicator: Label = null
var _zoom_indicator_tween: Tween = null
# Проход 20.2 / S4: дебаунс записи зума на диск.
# Каждый тик колеса/клавиши вызывает timer.start() (рестарт). Реальный
# SettingsManager.save_settings() происходит только через 0.5с после последнего
# изменения — устраняет десятки disk-writes при быстром скролле.
var _zoom_save_timer: Timer = null
const ZOOM_SAVE_DEBOUNCE: float = 0.5

# Проход 21 / A2 — Слой 0: анимация «кот поворачивает голову к игроку».
# Триггер: раз в 30-60 секунд при FinaleManager.LAYER_0_BLEEDING.
# Реализация: Tween rotation на процедурно нарисованном кот-Control'е.
# _cat_control — Control-заглушка (обёртка для rotation через pivot_offset).
# _cat_look_active — защита от повторного запуска пока анимация идёт.
const CAT_LOOK_MIN_INTERVAL: float = 30.0
const CAT_LOOK_MAX_INTERVAL: float = 60.0
const CAT_LOOK_DURATION: float = 2.5       # полный цикл: поворот + пауза + обратно
const CAT_LOOK_ANGLE: float = -0.4         # радианы (примерно 23°) поворот «к игроку»
# Pass 24 / A — casual "lived-in studio" cat glances. Outside the finale the cat
# also peeks at the camera, just rarer and shorter, so the room feels inhabited.
# Finale-mode (LAYER_0_BLEEDING) keeps the longer, slower beat from P21.
const CAT_LOOK_CASUAL_MIN_INTERVAL: float = 180.0  # 3 minutes
const CAT_LOOK_CASUAL_MAX_INTERVAL: float = 360.0  # 6 minutes
const CAT_LOOK_CASUAL_HOLD: float = 1.2            # short glance, then turns away
const CAT_LOOK_FINALE_HOLD: float = 3.0            # longer, ominous stare
var _cat_look_timer: float = 0.0           # сколько реального времени до следующего тика
var _cat_look_next_interval: float = 40.0  # интервал до следующей анимации
var _cat_look_active: bool = false         # идёт ли анимация прямо сейчас
var _cat_head_rotation: float = 0.0        # текущий угол поворота головы (для _draw)
var _cat_look_in_finale_mode: bool = false # set when LAYER_0_BLEEDING is active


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
	# P20-A2 / Слой 2: burnout / recover → desaturate + shake / fade back.
	if GameState.has_signal("burnout_started"):
		GameState.burnout_started.connect(_p20a2_on_burnout_started)
	if GameState.has_signal("employee_returned"):
		GameState.employee_returned.connect(_p20a2_on_employee_returned)
	# Проход 13 / A3: TeamBubbles — подписки на сигналы для speech bubbles.
	# Pass 26 / Agent-1 — release reaction now reads the verdict and routes to
	# `release_success` (rating >= 70) or `release_flop` (rating <= 40). The
	# salary_paid auto-bubble was removed: money is its own chatter category
	# (5% weight) and lives in the idle loop, so the studio no longer screams
	# about pay every payday.
	GameState.project_released.connect(_on_project_released_chatter)
	TimeManager.tick.connect(_on_week_tick)
	# Pass 26 / Agent-1 — idle chatter loop. Real-time timer (not tied to weeks)
	# fires every 25-40 seconds, rolls a category by P26 weights and pulls one
	# era-fitting line. Single bubble at a time is enforced by `_speech_bubbles`
	# inside `_trigger_team_bubble` already — we just skip when the studio is
	# already showing one.
	_setup_idle_chatter_timer()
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
	_mount_props_layer()
	_mount_atmosphere_layer()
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
	# P9 / Этап 2: ambient animation timer — один общий, раз в 0.1с обновляет все
	# мерцающие переменные (_sun_flicker_alpha, _plant_sway_angle, и т.д.).
	# Не плодит отдельные Timer'ы под каждый элемент сцены.
	var _ambient_tmr := Timer.new()
	_ambient_tmr.wait_time = 0.10
	_ambient_tmr.one_shot = false
	_ambient_tmr.timeout.connect(_on_ambient_tick)
	add_child(_ambient_tmr)
	_ambient_tmr.start()
	# P20-A3: HiringDropZone — зона для перетаскивания карточек кандидатов.
	# Размещается в нижнем-центральном углу StudiRoom.
	# Позиция финализируется в _relayout_drop_zone() через resized.
	_hire_drop_zone = HiringDropZoneScript.new()
	_hire_drop_zone.candidate_dropped.connect(_on_dnd_candidate_dropped)
	add_child(_hire_drop_zone)
	resized.connect(_relayout_drop_zone)
	call_deferred("_relayout_drop_zone")
	# P20-Hotfix-A: загружаем сохранённый zoom.
	_load_zoom_from_settings()
	# P20-Hotfix-A: zoom indicator — Label в правом верхнем углу.
	_zoom_indicator = Label.new()
	_zoom_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zoom_indicator.add_theme_color_override("font_color", Color("#2A2A2A"))
	_zoom_indicator.add_theme_font_size_override("font_size", 13)
	_zoom_indicator.modulate.a = 0.0
	_zoom_indicator.z_index = 10
	add_child(_zoom_indicator)
	_relayout_zoom_indicator()
	resized.connect(_relayout_zoom_indicator)
	# Проход 20.2 / S4: дебаунс-таймер записи зума.
	_zoom_save_timer = Timer.new()
	_zoom_save_timer.wait_time = ZOOM_SAVE_DEBOUNCE
	_zoom_save_timer.one_shot = true
	_zoom_save_timer.timeout.connect(_on_zoom_save_timeout)
	add_child(_zoom_save_timer)
	# Pass 24 / A — coffee steam particles. Position is finalised in
	# _relayout_coffee_steam (called from _relayout_seats).
	_setup_coffee_steam()
	# Pass 27 / Agent-2 — bottom-left prose ticker. Lives outside the project
	# poster (the poster is on the wall and reflects accumulated quality;
	# this label reflects the focus slider the player just moved).
	_setup_focus_prose_label()


func _notification(what: int) -> void:
	# Форсированный save зума при выходе — чтобы изменение не потерялось
	# если окно закрыли до истечения дебаунс-таймера.
	if what == NOTIFICATION_PREDELETE:
		if _zoom_save_timer != null and _zoom_save_timer.is_stopped() == false:
			_zoom_save_timer.stop()
			_flush_zoom_to_settings()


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
	# Проход 3 / Этап 3 (правка центрирования): подняли target с 0.96 до 0.98 —
	# справа комната не дотягивала до края панели «Студия» (фидбэк PO в плейтесте).
	# 0.98 даёт ~88% width fill — комната почти впритык к краям, 2% padding под рамку.
	var sx: float = (size.x * 0.98) / native_w
	var sy: float = (size.y * 0.98) / native_h
	return clampf(min(sx, sy), SCALE_MIN, SCALE_MAX)


func _refresh_iso_scale() -> void:
	# P20-Hotfix-A: _user_zoom применяется поверх автоподгонки (fit-to-panel).
	# Результат: 1.0x = "как вписался", 2.0x = вдвое крупнее, 0.5x = половина.
	var s: float = _compute_scale() * _user_zoom
	TILE_W = BASE_TILE_W * s
	TILE_D = BASE_TILE_D * s
	WALL_HEIGHT = BASE_WALL_HEIGHT * s


# =============================================================================
# P20-Hotfix-A: Зум комнаты — ввод, persistence, индикатор.
# =============================================================================

func _gui_input(event: InputEvent) -> void:
	# Колесо мыши — зум (только если Ctrl удержан или просто колесо в студии).
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_apply_zoom(_user_zoom + ZOOM_STEP_WHEEL)
				get_viewport().set_input_as_handled()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_apply_zoom(_user_zoom - ZOOM_STEP_WHEEL)
				get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	# Ctrl+= / Ctrl++ — zoom in; Ctrl+- — zoom out; Ctrl+0 — reset.
	# Обрабатываем только когда StudioRoom видима.
	if not is_visible_in_tree():
		return
	if not event is InputEventKey:
		return
	var ke: InputEventKey = event
	if not ke.pressed or ke.echo:
		return
	if ke.ctrl_pressed:
		match ke.keycode:
			KEY_EQUAL, KEY_KP_ADD:
				_apply_zoom(_user_zoom + ZOOM_STEP_KEY)
				get_viewport().set_input_as_handled()
			KEY_MINUS, KEY_KP_SUBTRACT:
				_apply_zoom(_user_zoom - ZOOM_STEP_KEY)
				get_viewport().set_input_as_handled()
			KEY_0, KEY_KP_0:
				_apply_zoom(1.0)
				get_viewport().set_input_as_handled()


func _apply_zoom(new_zoom: float) -> void:
	_user_zoom = clampf(new_zoom, ZOOM_MIN, ZOOM_MAX)
	queue_redraw()
	call_deferred("_relayout_seats")
	_save_zoom_to_settings()
	_show_zoom_indicator()


func _relayout_zoom_indicator() -> void:
	if _zoom_indicator == null or not is_instance_valid(_zoom_indicator):
		return
	# Правый верхний угол, небольшой отступ.
	_zoom_indicator.size = Vector2(72, 24)
	_zoom_indicator.position = Vector2(size.x - 80.0, 8.0)


func _show_zoom_indicator() -> void:
	if _zoom_indicator == null or not is_instance_valid(_zoom_indicator):
		return
	_zoom_indicator.text = "%d%%" % int(round(_user_zoom * 100.0))
	# Позиционируем снова (size может поменяться).
	_relayout_zoom_indicator()
	# Останавливаем предыдущий tween если был.
	if _zoom_indicator_tween != null and _zoom_indicator_tween.is_valid():
		_zoom_indicator_tween.kill()
	_zoom_indicator.modulate.a = 1.0
	_zoom_indicator_tween = create_tween()
	_zoom_indicator_tween.tween_interval(1.5)
	_zoom_indicator_tween.tween_property(_zoom_indicator, "modulate:a", 0.0, 0.4)


func _load_zoom_from_settings() -> void:
	var data: Dictionary = SettingsManager.load_settings()
	_user_zoom = clampf(float(data.get("studio_zoom_level", 1.0)), ZOOM_MIN, ZOOM_MAX)


func _save_zoom_to_settings() -> void:
	# Проход 20.2 / S4: вместо синхронного disk-write на каждый тик колеса —
	# рестартуем дебаунс-таймер. Реальная запись — в _on_zoom_save_timeout().
	if _zoom_save_timer != null:
		_zoom_save_timer.start()


func _on_zoom_save_timeout() -> void:
	_flush_zoom_to_settings()


func _flush_zoom_to_settings() -> void:
	var data: Dictionary = SettingsManager.load_settings()
	data["studio_zoom_level"] = _user_zoom
	SettingsManager.save_settings(data)


# =============================================================================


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
	# Проход 3 / Этап 3 (правка центрирования): iso-grid X-асимметричен относительно
	# _origin. iso(0, 6).x = -3·TILE_W (левый-передний угол), iso(11, 0).x = 5.5·TILE_W
	# (правый-задний). Полная ширина 8.5·TILE_W, но центр диапазона — +1.25·TILE_W
	# справа от origin. Простое size.x/2 → сцена едет влево, справа остаётся пустота
	# (PO в плейтесте: «справа комната не достаёт до края панели "Студия"»). Сдвигаем
	# origin влево на 1.25·TILE_W → центр iso-bbox совпадает с центром Control.
	var floor_depth: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * TILE_D * 0.5
	var content_h: float = floor_depth + WALL_HEIGHT
	var top_pad: float = max(12.0, (size.y - content_h) * 0.5)
	var iso_center_offset_x: float = (float(FLOOR_TILES_X) - float(FLOOR_TILES_Y)) * TILE_W * 0.25
	_origin = Vector2(size.x / 2.0 - iso_center_offset_x, WALL_HEIGHT + top_pad)
	_draw_floor()
	# Проход 3 / Этап 2: ковёр поверх пола, под стенами.
	_draw_floor_rug()
	_draw_floor_scuffs()
	# P9 / Этап 1: световой блик от окна (утреннее солнце на полу около окна,
	# диагональный полупрозрачный LIGHT_AMBER параллелограмм).
	_draw_window_light_patch()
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
	# Проход 21 / A2 — Слой 0: кот в правом ближнем углу (на стопке релизов).
	# Всегда рисуется (лежащий кот — ambient декор); голова поворачивается при L0.
	_draw_cat_layer0()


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
	# Pass 26 / Agent-1 — floor tiles now carry a faint era-specific tint on
	# top of the paper base so 8-bit and 16-bit no longer share the same
	# eggshell colour. The wash is small (lerp 0.08-0.14) — the room still
	# reads as warm paper, not as "purple floor", but the player picks up
	# the epoch even before noticing the wall posters.
	var era_id: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var floor_color: Color = Colors.PAPER_2
	var tile_dark: Color = Colors.PAPER_3
	match era_id:
		"era_dawn":
			# Warm amber — lamp light on linoleum.
			floor_color = Colors.PAPER_2.lerp(Colors.ORANGE_2, 0.08)
			tile_dark = Colors.PAPER_3.lerp(Colors.ORANGE_2, 0.10)
		"era_8bit":
			# Yellow-green carpeted office of the late 80s — Famitsu palette.
			floor_color = Colors.PAPER_2.lerp(Colors.MUSTARD, 0.10)
			tile_dark = Colors.PAPER_3.lerp(Colors.LIME_TINT, 0.14)
		"era_16bit":
			# Cooler, neon-tinted — early-90s mall vibe under fluorescent light.
			floor_color = Colors.PAPER_2.lerp(Colors.BLUE_TINT, 0.10)
			tile_dark = Colors.PAPER_3.lerp(Colors.VIOLET, 0.10)
	for ty in FLOOR_TILES_Y:
		for tx in FLOOR_TILES_X:
			if not _in_floor(tx, ty):
				continue
			var top: Vector2 = iso_point(Vector2(tx, ty))
			var right: Vector2 = iso_point(Vector2(tx + 1, ty))
			var bottom: Vector2 = iso_point(Vector2(tx + 1, ty + 1))
			var left: Vector2 = iso_point(Vector2(tx, ty + 1))
			var pts := PackedVector2Array([top, right, bottom, left])
			var fill: Color = floor_color if (tx + ty) % 2 == 0 else tile_dark
			draw_colored_polygon(pts, fill)
			draw_polyline(PackedVector2Array([top, right, bottom, left, top]), Colors.INK, 1.0)


# Per-era footprint mask gate. Empty mask => full 11x6 rectangle (current
# behaviour). Non-empty mask is row-major; zero bytes carve holes (L/P shapes
# Artdir prescribes later). Used by floor draw and props placement.
func _in_floor(tx: int, ty: int) -> bool:
	if tx < 0 or tx >= FLOOR_TILES_X or ty < 0 or ty >= FLOOR_TILES_Y:
		return false
	var era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var mask: PackedByteArray = _footprint_mask_for_era(era)
	if mask.is_empty():
		return true
	var idx: int = ty * FLOOR_TILES_X + tx
	if idx < 0 or idx >= mask.size():
		return false
	return mask[idx] != 0


# Lookup helper so external callers (studio_props) can ask "what shape is the
# room right now". Falls through to empty (full rectangle) when no entry exists.
func _footprint_mask_for_era(era_id: String) -> PackedByteArray:
	var entry: Variant = _footprint_mask_per_era.get(era_id, null)
	if entry == null:
		return PackedByteArray()
	return entry


# Per-era seat layout accessor. Live eras return the shared default array;
# Phase 2 eras fall through to the default. Callers wanting per-era layouts
# should read this instead of the legacy SEAT_POSITIONS constant.
func _seat_positions() -> Array:
	var era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var entry: Variant = _seat_positions_per_era.get(era, null)
	if entry == null:
		return SEAT_POSITIONS_DEFAULT
	return entry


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
	# Проход 7 / Этап 3 (Внук, полировка облика): добавлена «толщина» стола —
	# front-face и right-face (как у деревянного ящика в era-overlay). До правки
	# стол был плоским ромбом desk_d*0.7 высоты — выглядел как «тонкая лепёшка»,
	# человечки «висели» на ней. Теперь стол = box: ромб-верх + 2 боковые грани.
	# Высота вертикальной части ~ TILE_D × 0.65 (выглядит как «обеденный высоты»,
	# не «журнальный столик»).
	# Проход 13 / C#9 (Внук): era_dawn — гараж. Только занятые столы рисуются.
	# Для других эпох — все SEAT_POSITIONS.
	var dawn_mode: bool = (_drawn_era_id == "era_dawn")
	# Собираем множество занятых тайлов для era_dawn.
	var occupied_tiles: Array[Vector2] = []
	if dawn_mode:
		for ctrl in _avatars.values():
			if ctrl != null and is_instance_valid(ctrl) and ctrl.has_meta("tile"):
				var t: Vector2 = ctrl.get_meta("tile")
				if not occupied_tiles.has(t):
					occupied_tiles.append(t)
	for tile in SEAT_POSITIONS:
		# era_dawn: пропускаем пустые seats — гараж стартует с 1-2 столами.
		if dawn_mode and not occupied_tiles.has(tile):
			continue
		var center: Vector2 = iso_point(tile)
		var desk_w: float = TILE_W * 0.9
		var desk_d: float = TILE_D * 0.9
		var desk_thickness: float = TILE_D * 0.65
		# Верхняя плоскость стола — ромб.
		var top_n: Vector2 = center + Vector2(0, -desk_d * 0.4)        # дальний угол
		var top_e: Vector2 = center + Vector2(desk_w * 0.4, -desk_d * 0.05)  # правый
		var top_s: Vector2 = center + Vector2(0, desk_d * 0.3)         # передний
		var top_w: Vector2 = center + Vector2(-desk_w * 0.4, -desk_d * 0.05) # левый
		var top_pts := PackedVector2Array([top_n, top_e, top_s, top_w])
		# Передняя грань (front-face): trapezoid от передне-левого до передне-правого
		# вверху, и вниз на desk_thickness.
		var front_bl: Vector2 = top_w + Vector2(0, desk_thickness)
		var front_br: Vector2 = top_s + Vector2(0, desk_thickness)
		var front_pts := PackedVector2Array([top_w, top_s, front_br, front_bl])
		# Правая грань (right-face): trapezoid от top_s и top_e вверху, вниз.
		var right_br: Vector2 = top_e + Vector2(0, desk_thickness)
		var right_pts := PackedVector2Array([top_s, top_e, right_br, front_br])
		# P9 / Этап 1: полупрозрачная oval-тень под каждым столом.
		# Нарисовать ДО стола (на полу), чтобы стол перекрыл тень у основания.
		var sh_cx: float = center.x
		var sh_cy: float = center.y + desk_thickness * 0.9
		var sh_rx: float = TILE_W * 0.48
		var sh_ry: float = TILE_D * 0.30
		var sh_pts := PackedVector2Array()
		var sh_col: Color = Colors.INK
		sh_col.a = 0.15
		for si in 16:
			var ang: float = (float(si) / 16.0) * TAU
			sh_pts.append(Vector2(sh_cx + cos(ang) * sh_rx, sh_cy + sin(ang) * sh_ry))
		draw_colored_polygon(sh_pts, sh_col)
		# Рисуем грани сначала (под верхней плоскостью).
		draw_colored_polygon(front_pts, Colors.INK_SOFT.darkened(0.18))
		draw_polyline(PackedVector2Array([top_w, top_s, front_br, front_bl, top_w]), Colors.INK, 1.0)
		draw_colored_polygon(right_pts, Colors.INK_SOFT.darkened(0.30))
		draw_polyline(PackedVector2Array([top_s, top_e, right_br, front_br, top_s]), Colors.INK, 1.0)
		# Верхняя плоскость поверх.
		draw_colored_polygon(top_pts, Colors.INK_SOFT)
		draw_polyline(PackedVector2Array([top_n, top_e, top_s, top_w, top_n]), Colors.INK, 1.0)
		# P9 / Этап 1: блик верхней грани стола (CRT-бок) — тонкая светлая полоска вверху.
		var highlight_col: Color = Colors.PAPER_2
		highlight_col.a = 0.55
		draw_line(top_n + Vector2(0, max(1.0, _s(1.0))), top_e + Vector2(0, max(1.0, _s(1.0))), highlight_col, max(1.0, _s(1.2)))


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
	# P9 / Этап 1: добавлены 3 новые зоны прохода между рядами столов.
	var spots: Array[Vector2] = [
		Vector2(1.2, 4.3),  # под передним левым столом (X=1)
		Vector2(5.3, 4.4),  # под передним средним (X=5)
		Vector2(9.4, 4.3),  # под передним правым (X=9)
		Vector2(0.6, 5.4),  # перед кофе-уголком
		Vector2(3.0, 2.8),  # зона прохода по центру (между рядами Y=1 и Y=4)
		Vector2(7.2, 2.7),  # правая зона прохода
		Vector2(5.0, 5.2),  # перед диваном (часто ходят)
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


# P9 / Этап 1: мягкий жёлтый световой блик от окна на полу. Окно расположено
# на правой стене у tile x=3. Свет падает диагонально от стены внутрь комнаты,
# создавая трапецию MUSTARD_TINT на полу. alpha анимируется через _window_light_alpha.
func _draw_window_light_patch() -> void:
	# Основание трапеции — у правой стены, примерно tile (3..6, 0..2).
	var light_color: Color = Colors.MUSTARD_TINT
	light_color.a = _window_light_alpha
	var p0: Vector2 = iso_point(Vector2(3.5, 0.2))
	var p1: Vector2 = iso_point(Vector2(6.0, 0.2))
	var p2: Vector2 = iso_point(Vector2(7.5, 2.0))
	var p3: Vector2 = iso_point(Vector2(4.0, 2.0))
	draw_colored_polygon(PackedVector2Array([p0, p1, p2, p3]), light_color)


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
# Проход 7 / Этап 3 (Внук, полировка облика): постер на левой стене — параллелограмм
# по iso-плоскости (slope = -TILE_D/TILE_W). До правки рисовался axis-aligned Rect2
# поверх iso-параллелограмма стены — был «оторван» (урок CLAUDE.md #40). Все
# внутренние элементы (полоска, бары, треугольник) тоже сдвигаются вместе через
# helper-функцию _iso_pt_in_quad(quad, ux, uy) — преобразует (ux,uy) в [0..1]² к
# точке внутри параллелограмма-постера.
func _draw_wall_poster(anchor: Vector2, w: float, h: float, c1: Color, c2: Color) -> void:
	# Slope для левой стены: правый-верхний угол постера ВЫШЕ левого.
	var slope_y: float = -TILE_D / TILE_W
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
	var pts: PackedVector2Array = _iso_aligned_rect(left_anchor, w, h, slope_y)
	# pts = [tl, tr, br, bl]
	# Тень — сдвинутый параллелограмм.
	var sh_off: float = max(2.0, w * 0.04)
	var shadow_pts := PackedVector2Array()
	for p in pts:
		shadow_pts.append(p + Vector2(sh_off, sh_off))
	draw_colored_polygon(shadow_pts, Color(0, 0, 0, 0.25))
	# Бумага-фон + контур.
	draw_colored_polygon(pts, Colors.PAPER_2)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, max(1.5, w * 0.03))
	# Верхняя цветная полоса — тонкий параллелограмм в верхней части постера.
	var px_pad: float = 0.09  # доля ширины
	var stripe_top_y: float = 0.10  # доля высоты от верха
	var stripe_bot_y: float = stripe_top_y + max(0.07, 4.0 / h)
	draw_colored_polygon(PackedVector2Array([
		_iso_pt_in_quad(pts, px_pad, stripe_top_y),
		_iso_pt_in_quad(pts, 1.0 - px_pad, stripe_top_y),
		_iso_pt_in_quad(pts, 1.0 - px_pad, stripe_bot_y),
		_iso_pt_in_quad(pts, px_pad, stripe_bot_y),
	]), c1)
	# Большая буква (через ink-блоки — 3 тонких параллелограмма как «логотип»).
	for i in 3:
		var bar_y_top: float = 0.36 + float(i) * 0.10
		var bar_y_bot: float = bar_y_top + max(0.04, 2.0 / h)
		var bar_w_frac: float = 0.4 + float(i) * 0.15
		draw_colored_polygon(PackedVector2Array([
			_iso_pt_in_quad(pts, px_pad, bar_y_top),
			_iso_pt_in_quad(pts, px_pad + bar_w_frac * (1.0 - px_pad * 2.0), bar_y_top),
			_iso_pt_in_quad(pts, px_pad + bar_w_frac * (1.0 - px_pad * 2.0), bar_y_bot),
			_iso_pt_in_quad(pts, px_pad, bar_y_bot),
		]), Colors.INK_SOFT)
	# Нижний треугольник-«акцент».
	var tri := PackedVector2Array([
		_iso_pt_in_quad(pts, 0.14, 0.86),
		_iso_pt_in_quad(pts, 0.42, 0.86),
		_iso_pt_in_quad(pts, 0.28, 0.68),
	])
	draw_colored_polygon(tri, c2)


# Проход 7 / Этап 3 (Внук): билинейная интерполяция точки (ux, uy) ∈ [0..1]²
# внутри параллелограмма quad = [tl, tr, br, bl]. Используется чтобы рисовать
# внутренние элементы (полоски, треугольники, иконки) с тем же iso-наклоном, что
# и сам параллелограмм-постер.
func _iso_pt_in_quad(quad: PackedVector2Array, ux: float, uy: float) -> Vector2:
	var top: Vector2 = quad[0].lerp(quad[1], ux)
	var bot: Vector2 = quad[3].lerp(quad[2], ux)
	return top.lerp(bot, uy)


# Whiteboard: paper-фон + ink-border + 4 строки «текста» (тонкие линии).
# Проход 3 / Этап 2: внутренние оффсеты — доли от w/h.
# Проход 7 / Этап 3 (Внук, полировка): параллелограмм по плоскости левой стены
# (slope -TILE_D/TILE_W) — был axis-aligned, торчал прямоугольником на iso-стене.
func _draw_wall_whiteboard(anchor: Vector2, w: float, h: float) -> void:
	var slope_y: float = -TILE_D / TILE_W
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
	var pts: PackedVector2Array = _iso_aligned_rect(left_anchor, w, h, slope_y)
	# Рама-«доска» — тёмный параллелограмм чуть больше.
	var fr_pad: float = max(2.0, w * 0.035)
	var frame_pts: PackedVector2Array = _iso_aligned_rect(
		left_anchor + Vector2(-fr_pad, 0.0), w + fr_pad * 2.0, h + fr_pad * 2.0, slope_y)
	draw_colored_polygon(frame_pts, Colors.INK_SOFT)
	# Тело доски — paper × lime tint.
	draw_colored_polygon(pts, Colors.PAPER_2.lerp(Colors.LIME_TINT, 0.18))
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, max(1.2, w * 0.022))
	# 4 строки «маркером» — параллелограммы, каждая чуть короче следующей.
	var line_colors: Array[Color] = [Colors.BLUE_2, Colors.MAGENTA_2, Colors.VIOLET_2, Colors.MUSTARD_2]
	var line_step_uy: float = 0.18
	for i in 4:
		var ly_top: float = 0.13 + float(i) * line_step_uy
		var ly_bot: float = ly_top + max(0.035, 1.5 / h)
		var lw_frac: float = 0.7 - float(i) * 0.1
		draw_colored_polygon(PackedVector2Array([
			_iso_pt_in_quad(pts, 0.06, ly_top),
			_iso_pt_in_quad(pts, 0.06 + lw_frac, ly_top),
			_iso_pt_in_quad(pts, 0.06 + lw_frac, ly_bot),
			_iso_pt_in_quad(pts, 0.06, ly_bot),
		]), line_colors[i])
	# Маленький стикер-«post-it» снизу-справа.
	var stick_w_frac: float = max(0.20, 8.0 / w)
	var stick_h_frac: float = max(0.20, 8.0 / h)
	# Поскольку post-it маленький — приближённо как параллелограмм.
	var s_x0: float = 0.95 - stick_w_frac
	var s_y0: float = 0.90 - stick_h_frac
	draw_colored_polygon(PackedVector2Array([
		_iso_pt_in_quad(pts, s_x0, s_y0),
		_iso_pt_in_quad(pts, s_x0 + stick_w_frac, s_y0),
		_iso_pt_in_quad(pts, s_x0 + stick_w_frac, s_y0 + stick_h_frac),
		_iso_pt_in_quad(pts, s_x0, s_y0 + stick_h_frac),
	]), Colors.MUSTARD)
	draw_polyline(PackedVector2Array([
		_iso_pt_in_quad(pts, s_x0, s_y0),
		_iso_pt_in_quad(pts, s_x0 + stick_w_frac, s_y0),
		_iso_pt_in_quad(pts, s_x0 + stick_w_frac, s_y0 + stick_h_frac),
		_iso_pt_in_quad(pts, s_x0, s_y0 + stick_h_frac),
		_iso_pt_in_quad(pts, s_x0, s_y0),
	]), Colors.MUSTARD_2, max(0.8, w * 0.014))


# Проход 6 / Этап 4: helper — iso-aligned parallelogram для объектов на стенах.
# Возвращает 4 точки [tl, tr, br, bl] параллелограмма, вписанного в плоскость стены.
# anchor — левый-центральный край окна в screen-space.
# w, h — ширина и высота в screen pixels.
# wall_slope_y — насколько правый край ниже левого на единицу ширины.
#   Правая стена: TILE_D / TILE_W (≈0.5 при BASE_TILE_D=40, BASE_TILE_W=80).
#   Левая стена: -TILE_D / TILE_W (правый край ВЫШЕ — стена идёт влево-вниз).
func _iso_aligned_rect(anchor: Vector2, w: float, h: float, wall_slope_y: float) -> PackedVector2Array:
	var slope: float = w * wall_slope_y
	var tl: Vector2 = anchor + Vector2(0.0, -h * 0.5)
	var tr: Vector2 = anchor + Vector2(w,   -h * 0.5 + slope)
	var br: Vector2 = anchor + Vector2(w,    h * 0.5 + slope)
	var bl: Vector2 = anchor + Vector2(0.0,  h * 0.5)
	return PackedVector2Array([tl, tr, br, bl])


# Окно с видом: голубой фон + переплёт + силуэт дерева/неба.
# Проход 3 / Этап 2: рамка/переплёт/солнце — доли от w/h.
# Проход 6 / Этап 4: форма окна — параллелограмм по iso-плоскости правой стены,
# а не axis-aligned Rect. Anchor — левый-центральный край (сдвинут относительно
# прежнего «центра» на -w*0.5 — без изменения позиции в сцене).
func _draw_wall_window(anchor: Vector2, w: float, h: float) -> void:
	# Slope: правая стена идёт в направлении iso(1,0) = (TILE_W/2, TILE_D/2).
	# На единицу горизонтального пиксела — сдвиг вниз TILE_D/TILE_W.
	var slope_y: float = TILE_D / TILE_W
	# anchor передаётся как «центр», сдвигаем на левый край для _iso_aligned_rect.
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
	var pts: PackedVector2Array = _iso_aligned_rect(left_anchor, w, h, slope_y)
	# pts = [tl, tr, br, bl]
	var tl: Vector2 = pts[0]
	var tr: Vector2 = pts[1]
	var br: Vector2 = pts[2]
	var bl: Vector2 = pts[3]
	# Рама — параллелограмм с отступом fr_pad.
	var fr_pad: float = max(3.0, w * 0.045)
	var frame_pts: PackedVector2Array = _iso_aligned_rect(
		left_anchor + Vector2(-fr_pad, 0.0), w + fr_pad * 2.0, h + fr_pad * 2.0, slope_y)
	draw_colored_polygon(frame_pts, Colors.INK_SOFT)
	# Небо (внутри окна).
	draw_colored_polygon(pts, Colors.BLUE_TINT)
	# Дальние «холмы» — силуэт вдоль нижней части параллелограмма.
	var hill_pts := PackedVector2Array([
		tl.lerp(bl, 0.65),
		tl.lerp(tr, 0.30).lerp(bl.lerp(br, 0.30), 0.55),
		tl.lerp(tr, 0.55).lerp(bl.lerp(br, 0.55), 0.62),
		tl.lerp(tr, 0.80).lerp(bl.lerp(br, 0.80), 0.50),
		tr.lerp(br, 0.58),
		br,
		bl,
	])
	draw_colored_polygon(hill_pts, Colors.BLUE_2.lerp(Colors.INK, 0.3))
	# Солнце — верхняя правая зона окна.
	# P9 / Этап 2: alpha мерцает через _sun_flicker_alpha (0.85..1.0, period 5с).
	# Pass 24 / A: дополнительный sharp flicker через _lamp_flicker_multiplier
	# (короткие 0.2с просветы каждые 8-15с) поверх плавного дыхания.
	var sun_center: Vector2 = tl.lerp(tr, 0.78).lerp(bl.lerp(br, 0.78), 0.30)
	var sun_r: float = max(5.0, min(w, h) * 0.08)
	var sun_col: Color = Colors.MUSTARD
	sun_col.a = _sun_flicker_alpha * _lamp_flicker_multiplier
	draw_circle(sun_center, sun_r, sun_col)
	# Мягкий ореол вокруг солнца (большой круг с низким alpha).
	var halo_col: Color = Colors.MUSTARD_TINT
	halo_col.a = _sun_flicker_alpha * 0.30 * _lamp_flicker_multiplier
	draw_circle(sun_center, sun_r * 1.8, halo_col)
	# Переплёт — крест (vertical + horizontal) в iso-пространстве.
	var mull_w: float = max(2.5, w * 0.04)
	var mid_left: Vector2 = tl.lerp(bl, 0.5)
	var mid_right: Vector2 = tr.lerp(br, 0.5)
	var mid_top: Vector2 = tl.lerp(tr, 0.5)
	var mid_bot: Vector2 = bl.lerp(br, 0.5)
	draw_line(mid_top, mid_bot, Colors.INK_SOFT, mull_w)
	draw_line(mid_left, mid_right, Colors.INK_SOFT, mull_w)
	# Внешняя обводка.
	draw_colored_polygon(pts, Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.0))
	draw_polyline(PackedVector2Array([tl, tr, br, bl, tl]), Colors.INK, max(1.5, w * 0.025))


# Полка с книгами: горизонтальный INK_SOFT-«брус» + 5 разноцветных корешков.
# Проход 3 / Этап 2: размеры книг и pad — пропорционально h/w.
# Проход 7 / Этап 3 (Внук, полировка): «брус» полки — iso-параллелограмм по
# плоскости правой стены (slope +TILE_D/TILE_W). Книги-корешки тоже наклонены —
# стоят перпендикулярно полке (по экрану вертикально), но левый край каждой
# следующей книги ВЫШЕ предыдущей на slope×bw. Это «полка идёт вглубь», а не
# axis-aligned горизонтальная палка на iso-стене.
func _draw_wall_shelf(anchor: Vector2, w: float, h: float) -> void:
	var slope_y: float = TILE_D / TILE_W  # правая стена: правый край ниже
	var shelf_t: float = max(3.0, h * 0.18)
	# Брус полки — параллелограмм. anchor — центр верхнего ребра полки.
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, shelf_t * 0.5)
	var shelf_quad: PackedVector2Array = _iso_aligned_rect(left_anchor, w, shelf_t, slope_y)
	draw_colored_polygon(shelf_quad, Colors.INK_SOFT)
	draw_polyline(PackedVector2Array([shelf_quad[0], shelf_quad[1], shelf_quad[2], shelf_quad[3], shelf_quad[0]]), Colors.INK, max(0.6, w * 0.010))
	# P9 / Этап 1: «пыль/потёртость» — 3 мелкие тёмные точки на поверхности полки.
	# Располагаем в пустых местах между книгами (правый край полки).
	var dust_col: Color = Colors.INK
	dust_col.a = 0.28
	for di in 3:
		var dust_ux: float = 0.70 + float(di) * 0.09
		var dust_uy: float = 0.35
		var dp: Vector2 = _iso_pt_in_quad(shelf_quad, dust_ux, dust_uy)
		draw_circle(dp, max(0.8, w * 0.012), dust_col)
	# Книги — стоят корешками вверх. Каждый корешок — параллелограмм. По мере
	# движения вправо книги «уходят вглубь» = поднимаются по iso-плоскости.
	var book_colors: Array[Color] = [Colors.MAGENTA_2, Colors.BLUE_2, Colors.LIME_2, Colors.ORANGE_2, Colors.VIOLET_2]
	var book_base_w: float = w * 0.11
	var book_x: float = anchor.x - w * 0.5 + w * 0.06
	# Базовая Y верхнего края полки (откуда «растут» книги вверх).
	var shelf_top_y_at_left: float = anchor.y - shelf_t * 0.5
	for i in book_colors.size():
		var bh: float = h + float(i % 3) * (h * 0.10) - h * 0.05
		var bw: float = book_base_w + float(i % 2) * (w * 0.03)
		# Корешок наклонён вдоль iso-плоскости: левый край ниже на slope×(book_x - anchor_left).
		var dx_from_left: float = book_x - (anchor.x - w * 0.5)
		var y_at_book_x: float = shelf_top_y_at_left + dx_from_left * slope_y
		# Книга — параллелограмм со slope (верх и низ сдвинуты на slope×bw).
		var b_tl: Vector2 = Vector2(book_x, y_at_book_x - bh)
		var b_tr: Vector2 = Vector2(book_x + bw, y_at_book_x - bh + bw * slope_y)
		var b_br: Vector2 = Vector2(book_x + bw, y_at_book_x + bw * slope_y)
		var b_bl: Vector2 = Vector2(book_x, y_at_book_x)
		var book_quad := PackedVector2Array([b_tl, b_tr, b_br, b_bl])
		draw_colored_polygon(book_quad, book_colors[i])
		draw_polyline(PackedVector2Array([b_tl, b_tr, b_br, b_bl, b_tl]), Colors.INK, max(0.8, w * 0.013))
		# Маленькая «полоска» на корешке посередине высоты.
		var mid_uy: float = 0.5
		var stripe_x_pad: float = 0.12
		var stripe_h_frac: float = max(0.05, 1.0 / bh)
		draw_colored_polygon(PackedVector2Array([
			_iso_pt_in_quad(book_quad, stripe_x_pad, mid_uy),
			_iso_pt_in_quad(book_quad, 1.0 - stripe_x_pad, mid_uy),
			_iso_pt_in_quad(book_quad, 1.0 - stripe_x_pad, mid_uy + stripe_h_frac),
			_iso_pt_in_quad(book_quad, stripe_x_pad, mid_uy + stripe_h_frac),
		]), Colors.PAPER_2)
		book_x += bw + w * 0.025


# Mini-kanban — 3 колонки × 3 стикера, доска студии.
# Проход 3 / Этап 2: разделители/стикеры — доли от w/h.
# Проход 7 / Этап 3 (Внук, полировка): параллелограмм по плоскости правой стены
# (slope +TILE_D/TILE_W). Стикеры и разделители тоже сдвигаются вдоль iso-наклона
# через _iso_pt_in_quad — kanban больше не торчит axis-aligned поверх iso-стены.
func _draw_wall_kanban(anchor: Vector2, w: float, h: float) -> void:
	var slope_y: float = TILE_D / TILE_W
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
	var pts: PackedVector2Array = _iso_aligned_rect(left_anchor, w, h, slope_y)
	# Подложка-доска.
	draw_colored_polygon(pts, Colors.PAPER_3)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, max(1.0, w * 0.022))
	# Полоска заголовка наверху — параллелограмм 11% высоты.
	var hdr_h_frac: float = max(0.11, 4.0 / h)
	draw_colored_polygon(PackedVector2Array([
		_iso_pt_in_quad(pts, 0.0, 0.0),
		_iso_pt_in_quad(pts, 1.0, 0.0),
		_iso_pt_in_quad(pts, 1.0, hdr_h_frac),
		_iso_pt_in_quad(pts, 0.0, hdr_h_frac),
	]), Colors.INK_SOFT)
	# 3 вертикальных разделителя — границы колонок (наклонные линии вдоль iso).
	var sep_pad_uy: float = 0.10
	for i in range(1, 3):
		var ux: float = float(i) / 3.0
		draw_line(_iso_pt_in_quad(pts, ux, sep_pad_uy), _iso_pt_in_quad(pts, ux, 1.0 - sep_pad_uy), Colors.INK_SOFT, max(0.8, w * 0.015))
	# Стикеры — параллелограммы, 3 в каждой колонке.
	var col_colors: Array[Color] = [Colors.MUSTARD_TINT, Colors.BLUE_TINT, Colors.LIME_TINT]
	var col_borders: Array[Color] = [Colors.MUSTARD_2, Colors.BLUE_2, Colors.LIME_2]
	var col_w_frac: float = 1.0 / 3.0
	var sticker_h_frac: float = max(0.19, 7.0 / h)
	var sticker_gap_frac: float = max(0.06, 2.0 / h)
	var col_pad_frac: float = 0.08 / 3.0  # 8% от col_w
	for col in 3:
		var col_x_start: float = float(col) * col_w_frac
		# Сколько стикеров в колонке.
		var n: int = 3 - col
		for row in n:
			var sx0: float = col_x_start + col_pad_frac
			var sy0: float = 0.20 + float(row) * (sticker_h_frac + sticker_gap_frac)
			var sx1: float = col_x_start + col_w_frac - col_pad_frac
			var sy1: float = sy0 + sticker_h_frac
			var sticker_quad := PackedVector2Array([
				_iso_pt_in_quad(pts, sx0, sy0),
				_iso_pt_in_quad(pts, sx1, sy0),
				_iso_pt_in_quad(pts, sx1, sy1),
				_iso_pt_in_quad(pts, sx0, sy1),
			])
			draw_colored_polygon(sticker_quad, col_colors[col])
			draw_polyline(PackedVector2Array([sticker_quad[0], sticker_quad[1], sticker_quad[2], sticker_quad[3], sticker_quad[0]]), col_borders[col], max(0.6, w * 0.012))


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
# Проход «Заря / Антигравитация — Волна 1» (Senior-инженер, 2026-05-25): если
# plant_potted.png доступен — рисуем его вместо процедурного растения. PNG
# нейтральный (горшок + листья), подходит всем эпохам. Анимация качания через
# _plant_sway_angle для PNG не применяется (статичное растение), но статичный
# PNG читается чище процедуры.
func _draw_corner_plant() -> void:
	var base: Vector2 = iso_point(Vector2(0.3, 2.7)) + Vector2(_s(-8.0), _s(-2.0))
	# PNG-замена: plant_potted.png ~36×56 (центр выше base на 12px — растение
	# растёт вверх от пола, нижний край горшка примерно на уровне base.y).
	var plant_png_path: String = "res://assets/generated/office_dawn/plant_potted.png"
	if ResourceLoader.exists(plant_png_path):
		var tex: Texture2D = load(plant_png_path) as Texture2D
		if tex != null:
			var plant_w: float = _s(36.0)
			var plant_h: float = _s(56.0)
			var plant_center: Vector2 = base + Vector2(0, _s(-12.0))
			draw_texture_rect(tex, Rect2(plant_center.x - plant_w * 0.5, plant_center.y - plant_h * 0.5, plant_w, plant_h), false)
			return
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
	# P9 / Этап 2: листья качаются — применяем _plant_sway_angle через матрицу поворота.
	# Центр поворота — основание листьев (base.y). Угол из _ambient_time-синусоиды.
	var sway: float = _plant_sway_angle
	var cos_s: float = cos(sway)
	var sin_s: float = sin(sway)
	# Листья — 3 «капли» эллипсов разных оттенков LIME.
	var leaf_colors: Array[Color] = [Colors.LIME_2, Colors.LIME_2.darkened(0.10), Colors.LIME.lerp(Colors.INK, 0.15)]
	var leaf_offsets: Array[Vector2] = [Vector2(_s(-6.0), _s(-10.0)), Vector2(0, _s(-16.0)), Vector2(_s(7.0), _s(-8.0))]
	for i in 3:
		# Точка листа относительно основания горшка (pivot = base.y уровень).
		var raw_offset: Vector2 = leaf_offsets[i]
		# Вращаем offset вокруг (0,0) на sway угол.
		var swayed: Vector2 = Vector2(
			raw_offset.x * cos_s - raw_offset.y * sin_s,
			raw_offset.x * sin_s + raw_offset.y * cos_s
		)
		var lc: Vector2 = base + swayed
		var lpts := PackedVector2Array()
		var rx: float = _s(5.0 + float(i) * 0.5)
		var ry: float = _s(8.0 + float(i % 2) * 1.5)
		for j in 14:
			var ang: float = (float(j) / 14.0) * TAU
			# Также применяем лёгкий поворот оси ellipse для реалистичности.
			var ex: float = cos(ang) * rx
			var ey: float = sin(ang) * ry - ry * 0.2
			lpts.append(lc + Vector2(ex * cos_s - ey * sin_s, ex * sin_s + ey * cos_s))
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
	# P9 / Этап 1: швы дивана — тонкие ink-линии, имитирующие простроченные швы.
	var seam_col: Color = Colors.INK
	seam_col.a = 0.40
	# Центральный шов основания — горизонтальный по средней линии ромба.
	var seam_mid_l: Vector2 = seat_top + Vector2(-seat_w * 0.5, 0)
	var seam_mid_r: Vector2 = seat_top + Vector2(seat_w * 0.5, 0)
	draw_line(seam_mid_l, seam_mid_r, seam_col, max(0.8, _s(0.8)))
	# Шов спинки — горизонтальный по центру высоты.
	var back_mid_l: Vector2 = back_pts[0].lerp(back_pts[3], 0.5)
	var back_mid_r: Vector2 = back_pts[1].lerp(back_pts[2], 0.5)
	draw_line(back_mid_l, back_mid_r, seam_col, max(0.8, _s(0.8)))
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


# Проход 21 / A2 — Слой 0: кот спит в правом переднем углу (tile ~10, 5).
# Постоянный ambient-декор. В Layer 0 голова поворачивается к игроку (_cat_head_rotation != 0).
# Тело: эллипс «свернулся клубком». Голова: маленький круг, повёрнутый через draw_set_transform.
func _draw_cat_layer0() -> void:
	# Позиция: правый передний угол, чуть правее последнего сиденья.
	var cat_tile: Vector2 = Vector2(10.2, 5.3)
	var cat_center: Vector2 = iso_point(cat_tile)
	var cat_color: Color = Colors.INK_SOFT.lerp(Colors.PAPER_3, 0.5)
	var cat_outline: Color = Colors.INK
	# Тело — эллипс (свернулся клубком), вытянутый по горизонтали.
	var body_w: float = _s(16.0)
	var body_h: float = _s(9.0)
	draw_set_transform(cat_center)
	draw_ellipse_outline_or_fill(cat_center, body_w, body_h, cat_color, true)
	draw_ellipse_outline_or_fill(cat_center, body_w, body_h, cat_outline, false)
	draw_set_transform(Vector2.ZERO)
	# Хвост — дуга от тела вправо-вниз.
	var tail_start: Vector2 = cat_center + Vector2(_s(6.0), _s(2.0))
	var tail_ctrl: Vector2 = cat_center + Vector2(_s(13.0), _s(8.0))
	var tail_end: Vector2 = cat_center + Vector2(_s(8.0), _s(11.0))
	draw_bezier_curve_line(tail_start, tail_ctrl, tail_end, cat_outline, max(1.0, _s(1.2)))
	# Голова — маленький круг с поворотом _cat_head_rotation (Layer 0 анимация).
	var head_radius: float = _s(5.5)
	var head_offset: Vector2 = Vector2(-body_w * 0.55, -body_h * 0.6)  # левее-выше тела
	var head_base: Vector2 = cat_center + head_offset
	# Применяем поворот через draw_set_transform — pivot = центр головы.
	draw_set_transform(head_base, _cat_head_rotation, Vector2.ONE)
	draw_circle(Vector2.ZERO, head_radius, cat_color)
	draw_arc(Vector2.ZERO, head_radius, 0.0, TAU, 16, cat_outline, max(1.0, _s(1.0)))
	# Ушки — два маленьких треугольника.
	var ear_l := PackedVector2Array([
		Vector2(-head_radius * 0.5, -head_radius * 0.7),
		Vector2(-head_radius * 0.05, -head_radius * 1.3),
		Vector2(head_radius * 0.2, -head_radius * 0.6),
	])
	var ear_r := PackedVector2Array([
		Vector2(head_radius * 0.0, -head_radius * 0.7),
		Vector2(head_radius * 0.55, -head_radius * 1.3),
		Vector2(head_radius * 0.65, -head_radius * 0.5),
	])
	draw_colored_polygon(ear_l, cat_color)
	draw_polyline(PackedVector2Array([ear_l[0], ear_l[1], ear_l[2], ear_l[0]]), cat_outline, max(0.7, _s(0.7)))
	draw_colored_polygon(ear_r, cat_color)
	draw_polyline(PackedVector2Array([ear_r[0], ear_r[1], ear_r[2], ear_r[0]]), cat_outline, max(0.7, _s(0.7)))
	# Глаза — маленькие точки (закрыты когда не Layer 0, полуоткрыты в Layer 0).
	var eye_color: Color = cat_outline
	var eye_r: float = max(0.8, _s(1.0))
	if abs(_cat_head_rotation) > 0.05:
		# Layer 0 — кот смотрит: чуть больше глаза.
		eye_r = max(1.2, _s(1.6))
		eye_color = Colors.ORANGE
	draw_circle(Vector2(-head_radius * 0.35, -head_radius * 0.1), eye_r, eye_color)
	draw_circle(Vector2(head_radius * 0.35, -head_radius * 0.1), eye_r, eye_color)
	# Сбрасываем transform.
	draw_set_transform(Vector2.ZERO)


# Helper: рисовать эллипс через polygon (draw_ellipse не встроен в CanvasItem).
func draw_ellipse_outline_or_fill(center: Vector2, rx: float, ry: float, color: Color, filled: bool) -> void:
	var pts := PackedVector2Array()
	var steps: int = 24
	for i in steps:
		var a: float = float(i) / float(steps) * TAU
		pts.append(center + Vector2(cos(a) * rx * 0.5, sin(a) * ry * 0.5))
	if filled:
		draw_colored_polygon(pts, color)
	else:
		pts.append(pts[0])  # замкнуть
		draw_polyline(pts, color, max(1.0, _s(1.0)))


# Helper: Bezier кривая через 3 точки (start, ctrl, end) — имитация хвоста.
func draw_bezier_curve_line(start: Vector2, ctrl: Vector2, end: Vector2, color: Color, width: float) -> void:
	var steps: int = 12
	var prev: Vector2 = start
	for i in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var p: Vector2 = (1.0 - t) * (1.0 - t) * start + 2.0 * (1.0 - t) * t * ctrl + t * t * end
		draw_line(prev, p, color, width)
		prev = p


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
	# Проход 2 / Этап 1 (Артдир): size_px начинал с 48. SVG native — 96×96, поэтому
	# **обязательно** фиксируем wrap.size явно и НЕ ставим PRESET_FULL_RECT
	# у TextureRect — иначе TextureRect раздуется до родительского Button (а тот
	# через theme content_margin может уехать до 96px) и аватары наезжают на столы.
	# wrap.clip_contents=true — последний рубеж: даже если что-то перебило size,
	# не выйдет за size_px квадрат.
	#
	# Проход 7 / Этап 3 (Внук, полировка облика): размер увеличен до 56px (было 48).
	# SVG аватары имеют нижнюю треть = «майка» (плечи) — на 48px она терялась под
	# столом, читалось «голова на колёсах». 56px + offset -32 (был -28) показывают
	# плечи поверх стола. Аватар на 56px всё ещё помещается в 48-cell footprint
	# (TILE_W=80 при scale 1.0 даёт ~80px footprint, запас есть).
	# Проход 3 / Этап 4 (Внук, «человечки глубже»): wrap получает pivot=centre +
	# мы навешиваем _AvatarOverlay (моргание + детерминированный «шарф») поверх
	# SVG. Поза определяется в _update_avatar_pose(): working (наклон ~2°),
	# resting (прямо, дышит), low_morale (съёжен). Состояния переключаются
	# signals project_started/released, morale_changed, team_changed.
	var size_px: int = 56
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
	# offset -32 (сидит за столом, ноги скрыты столом; 57% от 56px).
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
	# Pass 23-ready: try the atlas-sheet path first. When Artdir delivers the
	# per-archetype 1024² sheets (3 eras × 3 poses), AtlasTexture carves out the
	# right cell on the fly and pose/era changes become a region swap. Until the
	# sheets exist, ResourceLoader.exists() returns false and we fall through to
	# the legacy single-portrait path below — keeping current behaviour intact.
	var arch: String = _archetype_for(emp)
	var era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var era_silhouette: String = String(ERA_ID_TO_SILHOUETTE.get(era, "early"))
	var initial_pose: String = wrap.get_meta("pose", "idle")
	if initial_pose == "":
		initial_pose = "idle"
	var atlas_path: String = _atlas_path_for_archetype(arch)
	if ResourceLoader.exists(atlas_path):
		var sheet: Texture2D = load(atlas_path)
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet
		atlas.region = _atlas_region_for(arch, era_silhouette, initial_pose)
		var tex := TextureRect.new()
		tex.texture = atlas
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.custom_minimum_size = Vector2(size_px, size_px)
		tex.size = Vector2(size_px, size_px)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(tex)
		wrap.set_meta("atlas_tex", atlas)   # cached for later region updates
		wrap.set_meta("archetype", arch)
	else:
		# Legacy single-portrait path: era-specific PNG for hire_* candidates,
		# SVG portraits for starters and custom employee ids.
		var svg_path: String
		if emp.id.begins_with("hire_"):
			svg_path = _avatar_png_for(emp)
		else:
			svg_path = _avatar_svg_for(emp.id)
		if ResourceLoader.exists(svg_path):
			var tex := TextureRect.new()
			tex.texture = load(svg_path)
			# For Antigravity PNG portraits (native 1024×1024) EXPAND_IGNORE_SIZE
			# prevents the TextureRect from inflating to texture size. For old SVG
			# portraits (96×96) behaviour is identical — STRETCH_KEEP_ASPECT_CENTERED
			# centres within the explicit 56×56 bounds.
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex.custom_minimum_size = Vector2(size_px, size_px)
			tex.size = Vector2(size_px, size_px)
			# TOP_LEFT anchor without PRESET_FULL_RECT — TextureRect stays exactly
			# size_px×size_px; content scales via STRETCH_KEEP_ASPECT_CENTERED.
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
	# P9 / Этап 1: передаём текущую эпоху — overlay учитывает «дух эпохи» в шарфе.
	overlay.era_id = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	wrap.add_child(overlay)
	wrap.set_meta("overlay", overlay)
	# Pass 26 / Agent-1 — visual mood pattern above the head. The glyph
	# (bulb / halo / droplet / cloud) replaces the "настроение 50" number that
	# used to live in the employee modal. Tooltip carries the prose so the
	# player can read it on hover without us putting numbers on screen.
	var mood := _MoodGlyph.new()
	mood.set_kind(_MoodGlyph.kind_from_morale(emp.morale))
	mood.position_above(Vector2(size_px, size_px))
	wrap.add_child(mood)
	wrap.set_meta("mood_glyph", mood)
	# Запустить blink-loop (раз в 3-5с короткое моргание).
	_start_blink_loop(overlay)
	# Установить начальную позу. Без активного проекта — resting (дышит).
	_update_avatar_pose_for_emp(emp)
	# Проход 7 / Этап 4a: hover-подсветка. Button уже даёт CURSOR_POINTING_HAND,
	# дополнительно подключаем scale/modulate tween.
	_install_hover_feedback(wrap, 1.05)
	# P20-A2 / Слой 3 — idle-анимация (sprite y ±1px, рандом-фаза). Применяется
	# к первому TextureRect/Label child'у wrap'а — без отдельного AnimationPlayer,
	# чистый Tween-loop. Рандом offset предотвращает синхронизацию всех аватаров.
	_p20a2_attach_idle(wrap)
	return wrap


func _avatar_svg_for(employee_id: String) -> String:
	# Проход «Заря / Антигравитация — Волна 1» (Senior-инженер, 2026-05-25):
	# Antigravity сгенерировал 13 PNG портретов в assets/generated/characters/.
	# Маппинг:
	# - starter_1 (Алекс, design 0.55 + code 0.45) → designer_m_01 (дизайнер).
	# - starter_2 (Бора, code 0.55 + art 0.55 + sound 0.40) → coder_m_01 (программист).
	# - остальные стартовые/командные emp.id → по hash из 7 PNG без _staff_ префикса.
	# - hire_* (кандидаты найма) → по hash из 6 _staff_ PNG.
	#
	# Fallback на старые SVG-плейсхолдеры (assets/characters/*.svg) если PNG не
	# найден (мера на случай если ассеты не импортированы Godot'ом). Каждая ветка
	# проверяется через ResourceLoader.exists, иначе следующая по приоритету.
	const STARTER_OVERRIDES: Dictionary = {
		"starter_1": "res://assets/generated/characters/avatar_designer_m_01.png",
		"starter_2": "res://assets/generated/characters/avatar_coder_m_01.png",
	}
	const TEAM_POOL: Array[String] = [
		"res://assets/generated/characters/avatar_artist_f_01.png",
		"res://assets/generated/characters/avatar_artist_m_01.png",
		"res://assets/generated/characters/avatar_coder_f_01.png",
		"res://assets/generated/characters/avatar_coder_m_01.png",
		"res://assets/generated/characters/avatar_designer_f_01.png",
		"res://assets/generated/characters/avatar_designer_m_01.png",
		"res://assets/generated/characters/avatar_sound_m_01.png",
	]
	const HIRE_POOL: Array[String] = [
		"res://assets/generated/characters/avatar_staff_artist_f_02.png",
		"res://assets/generated/characters/avatar_staff_coder_m_02.png",
		"res://assets/generated/characters/avatar_staff_designer_f_02.png",
		"res://assets/generated/characters/avatar_staff_junior_m_02.png",
		"res://assets/generated/characters/avatar_staff_sound_m_02.png",
		"res://assets/generated/characters/avatar_staff_writer_f_01.png",
	]
	const SVG_FALLBACK: Array[String] = [
		"res://assets/characters/alisa.svg",
		"res://assets/characters/anya.svg",
		"res://assets/characters/dima.svg",
		"res://assets/characters/igor.svg",
	]
	# 1) Override для стартовой команды.
	if STARTER_OVERRIDES.has(employee_id):
		var override_path: String = String(STARTER_OVERRIDES[employee_id])
		if ResourceLoader.exists(override_path):
			return override_path
	# Детерминированный hash по emp.id (тот же что был — сохраняет стабильность).
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	# 2) Кандидаты найма (id начинается с "hire_") → пул _staff_ портретов.
	if employee_id.begins_with("hire_"):
		for i in HIRE_POOL.size():
			var p: String = HIRE_POOL[(h + i) % HIRE_POOL.size()]
			if ResourceLoader.exists(p):
				return p
	# 3) Остальные (стартовые без override, кастомные id) → пул TEAM_POOL.
	for i in TEAM_POOL.size():
		var p: String = TEAM_POOL[(h + i) % TEAM_POOL.size()]
		if ResourceLoader.exists(p):
			return p
	# 4) Fallback на старые SVG-плейсхолдеры.
	return SVG_FALLBACK[h % SVG_FALLBACK.size()]


# Проход 13 / Поток B (2026-05-26): era-специфичные аватары для кандидатов найма.
#
# При смене эпохи пул кандидатов получает лица из evolution/avatars/:
#   avatar_<spec>_era<N>.png (24 PNG: 4 спеца × 6 эпох).
#
# Логика выбора:
#   1. Получаем era_id текущей эпохи через EraManager.current_era().
#   2. Маппим era_id → era_idx (1..6); если era_idx > 6 — fallback на era6.
#   3. Если era_idx == 0 (нет в маппинге) — fallback на legacy _avatar_svg_for.
#   4. Берём доминантный навык emp → spec ("artist"/"coder"/"designer"/"sound").
#   5. Путь: res://assets/generated/evolution/avatars/avatar_<spec>_era<N>.png.
#   6. ResourceLoader.exists проверяем перед return; на ошибку — _avatar_svg_for.
#
# STARTER_OVERRIDES (Алекс/Бора) не трогаем — вызывающий _build_seat_for вызывает
# _avatar_svg_for напрямую; _avatar_png_for вызывается только для hire_* через
# hiring UI при смене эпохи (см. P2-16 era candidates).

# ---------------------------------------------------------------------------
# Avatar atlas helpers — Pass 23 Artdir spec.
#
# Artdir ships ONE shared sheet `res://art/char_atlas.png` (1024x1024).
# Layout described in data/art/char_atlas.json:
#   - 6 archetypes (rows): creator / perfectionist / researcher / team / leader / crafter.
#   - 3 era silhouettes x 3 poses per archetype = 9 columns.
#   - Cell 108x162 px, margin 8, gutter 4. Region lookup by key
#     "<archetype>_<era_silhouette>_<pose>" -> {x, y, w, h}.
#
# Game eras (era_dawn/era_8bit/era_16bit) map 1:1 to silhouettes (early/mid/late);
# Phase 2 eras share the closest live silhouette via ERA_ID_TO_SILHOUETTE.
# ---------------------------------------------------------------------------

const CHAR_ATLAS_PATH: String = "res://art/char_atlas.png"
const CHAR_ATLAS_JSON: String = "res://data/art/char_atlas.json"

# Atlas archetype keys. Pass 22.1 used "explorer" and "craftsman" — those are
# remapped to the atlas naming ("researcher" / "crafter") at the boundary.
const ARCH_INDEX: Dictionary = {
	"creator":       0,
	"perfectionist": 1,
	"researcher":    2,
	"team":          3,
	"leader":        4,
	"crafter":       5,
}

# Game-era id -> Artdir export id (atmo_spec.json / props_manifest.json keys).
# Only the three live eras are mapped 1:1. Phase 2 eras fall back to the closest
# live entry until data/eras.json carries them; this keeps overlays graceful.
const ERA_ID_TO_ARTDIR: Dictionary = {
	"era_dawn":   "e1_dawn",
	"era_8bit":   "e2_8bit",
	"era_16bit":  "e3_16bit",
	"era_cd":     "e4_cd",
	"era_online": "e5_online",
	"era_hd":     "e6_hd",
	"era_modern": "e7_modern",
	"era_future": "e89_future",
}

# Game-era id -> silhouette key in char_atlas.json. Three live eras line up
# with the three atlas silhouettes 1:1. Phase 2 eras pick the closest match
# until Artdir ships per-era silhouettes for them.
const ERA_ID_TO_SILHOUETTE: Dictionary = {
	"era_dawn":   "early",
	"era_8bit":   "mid",
	"era_16bit":  "late",
	"era_cd":     "late",
	"era_online": "late",
	"era_hd":     "late",
	"era_modern": "late",
	"era_future": "late",
}

# Pose keys: in-engine pose -> atlas pose. The avatar pose machine uses
# "working"/"low_morale"/"resting"/"idle"/"happy"; the atlas only carries
# idle/work/happy so we collapse the in-engine variants when looking up.
const POSE_TO_ATLAS: Dictionary = {
	"idle":       "idle",
	"resting":    "idle",
	"low_morale": "idle",
	"working":    "work",
	"work":       "work",
	"happy":      "happy",
}

# Loaded lazily from CHAR_ATLAS_JSON. Empty until first lookup.
var _char_atlas_regions: Dictionary = {}


func _load_char_atlas_regions() -> void:
	if not _char_atlas_regions.is_empty():
		return
	if not FileAccess.file_exists(CHAR_ATLAS_JSON):
		push_warning("char_atlas.json missing at %s" % CHAR_ATLAS_JSON)
		return
	var f := FileAccess.open(CHAR_ATLAS_JSON, FileAccess.READ)
	if f == null:
		push_warning("char_atlas.json cannot be opened")
		return
	var raw_text: String = f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_warning("char_atlas.json malformed (root is not a Dictionary)")
		return
	var regions = parsed.get("regions", {})
	if regions is Dictionary:
		_char_atlas_regions = regions


func _atlas_region_for(arch: String, era_silhouette: String, pose: String) -> Rect2:
	# Pass 23 schema. Falls back to a safe Rect2(0,0,108,162) when a region is
	# missing — guarantees AtlasTexture has a valid region even if the JSON
	# ships incomplete.
	if _char_atlas_regions.is_empty():
		_load_char_atlas_regions()
	var pose_key: String = String(POSE_TO_ATLAS.get(pose, "idle"))
	var key: String = "%s_%s_%s" % [arch, era_silhouette, pose_key]
	var raw = _char_atlas_regions.get(key, null)
	if not (raw is Dictionary):
		return Rect2(0, 0, 108, 162)
	var r: Dictionary = raw
	return Rect2(
		float(r.get("x", 0)),
		float(r.get("y", 0)),
		float(r.get("w", 108)),
		float(r.get("h", 162)),
	)


func _atlas_path_for_archetype(_arch: String) -> String:
	# Single shared sheet for every archetype — see char_atlas.json meta.sheet.
	# ResourceLoader.exists() falls through to the legacy PNG path in
	# _make_seated_avatar while the painted sheet is still in the iterator
	# pipeline (H3 illustrator delivery).
	return CHAR_ATLAS_PATH


func _archetype_for(emp: Employee) -> String:
	# Pass 23 archetype hook. Once Employee model exposes a stable archetype
	# field, this returns it. Until then a deterministic hash from emp.id keeps
	# avatars stable across reloads but visually varied across archetypes.
	if emp.has_method("get_archetype"):
		var raw: String = String(emp.get_archetype())
		# Normalise legacy Pass 22.1 archetype names to the atlas vocabulary.
		match raw:
			"explorer":  return "researcher"
			"craftsman": return "crafter"
			_:           return raw
	var archetypes: Array = ARCH_INDEX.keys()
	var idx: int = abs(hash(emp.id)) % archetypes.size()
	return String(archetypes[idx])


func _dominant_spec(emp: Employee) -> String:
	# Возвращает "artist"/"coder"/"designer"/"sound" — маппинг skill-key → spec-name.
	# Skill keys: "art", "code", "design", "sound" (из hiring_manager.gd и employee.gd).
	var best_key: String = "art"
	var best_val: float = -1.0
	for k in ["art", "code", "design", "sound"]:
		var v: float = float(emp.skills.get(k, 0.0))
		if v > best_val:
			best_val = v
			best_key = k
	match best_key:
		"art":    return "artist"
		"code":   return "coder"
		"design": return "designer"
		"sound":  return "sound"
		_:        return "artist"


func _avatar_png_for(emp: Employee) -> String:
	# Проход 13 / Поток B: era-аватар для сотрудника.
	# Вызывается для hire_* кандидатов (при hiring UI, pool обновляется при смене эпохи).
	# Для стартёров (Алекс/Бора) — по-прежнему _avatar_svg_for (STARTER_OVERRIDES).
	#
	# Era маппинг: era_id → N (индекс 1..6).
	# Сейчас data/eras.json содержит era_dawn/8bit/16bit (N=1..3).
	# era_3d/online/modern — будущие эпохи, N=4..6, пути уже готовы.
	const ERA_IDX: Dictionary = {
		"era_dawn":   1,
		"era_8bit":   2,
		"era_16bit":  3,
		"era_3d":     4,
		"era_online": 5,
		"era_modern": 6,
	}
	# Получаем текущую эпоху (static через EraManager).
	var era_data: Dictionary = EraManager.current_era()
	var era_id: String = String(era_data.get("id", "era_dawn"))
	var era_n: int = int(ERA_IDX.get(era_id, 0))
	# era_n == 0 → неизвестная эпоха → legacy fallback.
	if era_n == 0:
		return _avatar_svg_for(emp.id)
	var spec: String = _dominant_spec(emp)
	# Прямой путь — avatar_<spec>_era<N>.png.
	var direct: String = "res://assets/generated/evolution/avatars/avatar_%s_era%d.png" % [spec, era_n]
	if ResourceLoader.exists(direct):
		return direct
	# Fallback 1: поперебирать все 4 спека для данной эпохи.
	for fallback_spec in ["artist", "coder", "designer", "sound"]:
		var p: String = "res://assets/generated/evolution/avatars/avatar_%s_era%d.png" % [fallback_spec, era_n]
		if ResourceLoader.exists(p):
			return p
	# Fallback 2: legacy characters/.
	return _avatar_svg_for(emp.id)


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
	# When an atlas sheet is active, update the region to the matching pose cell.
	# Pose names in _update_avatar_pose_for_emp use "working"/"low_morale"/"resting"
	# while the atlas grid uses "idle"/"working"/"happy". Map accordingly.
	var atlas: AtlasTexture = ctrl.get_meta("atlas_tex", null)
	if atlas != null:
		var atlas_pose: String
		match new_pose:
			"working":    atlas_pose = "working"
			"low_morale": atlas_pose = "idle"
			_:            atlas_pose = "idle"
		var atlas_era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
		var atlas_silhouette: String = String(ERA_ID_TO_SILHOUETTE.get(atlas_era, "early"))
		var atlas_arch: String = String(ctrl.get_meta("archetype", "creator"))
		atlas.region = _atlas_region_for(atlas_arch, atlas_silhouette, atlas_pose)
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
# P20-A3: позиционирование HiringDropZone в нижнем-центральном углу студии.
# Зона всегда видна; при малом окне — прижимается к низу без перекрытия аватаров.
func _relayout_drop_zone() -> void:
	if _hire_drop_zone == null or not is_instance_valid(_hire_drop_zone):
		return
	var zone_w: float = clampf(size.x * 0.45, 180.0, 320.0)
	var zone_h: float = 44.0
	var zone_x: float = (size.x - zone_w) * 0.5
	var zone_y: float = size.y - zone_h - 8.0
	_hire_drop_zone.position = Vector2(zone_x, zone_y)
	_hire_drop_zone.size = Vector2(zone_w, zone_h)


# P20-A3: callback когда кандидат успешно нанят через drop zone.
func _on_dnd_candidate_dropped(candidate_id: String) -> void:
	# Уведомляем hiring piles и фидбэк-слой.
	# HiringManager.hire() уже вызван внутри HiringDropZone.drop_data.
	# Здесь — только side-effect для визуала studio: анимируем появление аватара.
	# GameState.team_changed эмитится в GameState.add_employee → _on_team_changed ловит.
	push_warning("HiringDropZone: нанят %s через DnD" % candidate_id)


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
	# Проход 3 / Этап 3 (правка центрирования): тот же offset, что в _draw —
	# аватары должны сидеть на тех же столах, что нарисованы.
	var iso_center_offset_x: float = (float(FLOOR_TILES_X) - float(FLOOR_TILES_Y)) * TILE_W * 0.25
	_origin = Vector2(size.x / 2.0 - iso_center_offset_x, WALL_HEIGHT + top_pad)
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
		# Проход 2 / Этап 1 (Артдир): offset был -28 (60% от 48px). Проход 7 / Этап 3
		# (Внук, полировка): аватар поднят до 56px → offset -32 = 57% от 56px.
		# Аватар сидит **за** столом — голова + плечи (нижняя треть SVG) видны над
		# столом, ноги скрыты столом. iso_point(tile) даёт центр стола в screen-space.
		ctrl.position = iso_pos - ctrl.size / 2.0 - Vector2(0, 32)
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
	# Pass 27 / Agent-2 — focus-glow halos. Same anchor as badges but offset
	# inward by half the size diff so the halo sits centred behind the 16px
	# badge (FOCUS_GLOW_DIAMETER == 28 → 6px inset).
	for emp_id in _focus_glow_halos.keys():
		var halo: Control = _focus_glow_halos[emp_id]
		if halo == null or not is_instance_valid(halo):
			continue
		if not _avatars.has(emp_id):
			continue
		var av_h: Control = _avatars[emp_id]
		if av_h == null or not is_instance_valid(av_h):
			continue
		var center_offset_h: float = float(FOCUS_GLOW_DIAMETER - 16) * 0.5
		halo.position = av_h.position + Vector2(-12.0 - center_offset_h, -20.0 - center_offset_h)
	# P3-долг (Редактор P2.2): plaque-layout убран из _process. Теперь дёргается
	# только на resized signal (см. _ready) + один раз в _ensure_project_poster.
	# Pass 24 / A: re-anchor coffee steam over the corner cup. Constants mirror
	# _draw_corner_coffee — the cup centre is counter_top + (14, -3) where
	# counter_top = base + (8, -16) and base = iso_point(0, FLOOR_TILES_Y - 0.4).
	_relayout_coffee_steam()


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
			# Pass 27 / Agent-2 — new hire mid-project also gets the focus halo.
			_ensure_focus_glow_for(emp.id)
	_seen_emp_ids = current_ids
	queue_redraw()
	# P10-B1: relayout новых аватаров (раньше делалось в _process автоматически).
	_relayout_seats()


# P20-B2: bounce landing нового аватара + lime «+» glyph над головой.
# Заменяем прежний scale-pop на bounce_landing — аватар прилетает сверху-справа,
# «плюхается» на своё место с TRANS_BOUNCE EASE_OUT.
func _animate_new_avatar(avatar: Control) -> void:
	if avatar == null:
		return
	# Сохраняем финальную позицию до того как TweenHelpers её изменит.
	var final_pos: Vector2 = avatar.position
	# bounce_landing: сдвигает аватар за экран (старт +120,-100), scale 0.7, alpha 0,
	# затем анимирует в final_pos с bounce easing ~0.55s.
	TweenHelpers.bounce_landing(avatar, final_pos)
	# `+` lime over-head — спавним отдельный label через _spawn_overhead_glyph.
	_spawn_overhead_glyph(avatar, "+", Colors.LIME_2, 1.2)
	# Проход 13 / A3: hire bubble.
	_trigger_team_bubble("hire")


func _on_project_started(_project) -> void:
	# P3: плакат проекта на правой стене — fade-in 0.4с.
	_ensure_project_poster_visible()
	# Сразу спавним stage-бэйджи (если ещё не созданы) и обновляем dominant_stage.
	_ensure_stage_badges()
	# Проход 3 / Этап 4: переключаем всех в позу «работает» (лёгкий наклон).
	_update_all_avatar_poses()
	# Проход 6 / Этап 2 (Внук): hot-stage подсветку и pulse-line обновляем сразу
	# на старте, чтобы игрок видел «дыхание проекта» не дожидаясь первого тика.
	_pulse_line_tick_counter = PULSE_LINE_EVERY_TICKS - 1  # на следующем tick'е сразу обновится
	_refresh_poster_hot_stage()
	_refresh_poster_pulse_line()
	# Pass 27 / Agent-2 — Section 3 visuals come online at project start.
	# Halos sit underneath each badge in the dominant_focus colour; the prose
	# ticker reads the focus profile immediately so the corner isn't blank.
	_ensure_focus_glows_for_all()
	_focus_prose_tick_counter = PROSE_REFRESH_TICKS - 1
	_refresh_focus_prose_line()


func _on_project_progressed(_project) -> void:
	# Проход 6 / Этап 2 (Внук): не один tick случайному, а 2-3 tick'а с
	# окраской по «качеству этого тика» (LIME = эффективный, MUSTARD = средний,
	# MAGENTA = слабый). Скудный 1 tick/неделя был причиной «непонятно от чего
	# рейтинг» — расплодили и подсветили качество.
	_spawn_quality_ticks()
	# P3: проверяем смену dominant_stage — если изменилась, fade-перекраска бэйджей.
	_refresh_stage_badges()
	# Плакат — обновляем stage-полоску под текущую dominant_stage.
	_refresh_poster_stage_strip()
	# P5: обновляем 4 мини-полоски прогресса на плакате (анимированный fill).
	_refresh_poster_stage_bars()
	# Проход 6 / Этап 2: «дыхание проекта» — hot/cold подсветка горящей стадии +
	# смена словесной строки на плакате.
	_refresh_poster_hot_stage()
	_refresh_poster_pulse_line()
	# Pass 27 / Agent-2 — recolour halos in case the player moved the focus
	# slider between this progress tick and the previous one. Cheap loop:
	# touches only the halo nodes, not the whole tree.
	_refresh_all_focus_glows()


func _on_project_released(_rg) -> void:
	# P2: celebration — все аватары jump + конфетти.
	_play_release_celebration()
	# P3: бэйджи скрываем (проект окончен).
	_hide_all_stage_badges()
	# Плакат — fade-out через 1.5с после celebration (даём конфетти долететь).
	_hide_project_poster_delayed()
	# Pass 27 / Agent-2 — halos go with the badges; the prose ticker reverts
	# to its idle "Студия копит идеи" line.
	_hide_all_focus_glows()
	_refresh_focus_prose_line()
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
	# Pass 27 / Agent-2 — halo follows the badge. Fade together so the disc
	# doesn't outlive the stage indicator visually.
	if _focus_glow_halos.has(employee.id):
		var halo_left: Control = _focus_glow_halos[employee.id]
		if is_instance_valid(halo_left):
			if halo_left.has_meta("pulse_tween"):
				var prev_left: Variant = halo_left.get_meta("pulse_tween")
				if prev_left != null and prev_left is Tween and (prev_left as Tween).is_valid():
					(prev_left as Tween).kill()
			var htw: Tween = create_tween()
			htw.tween_property(halo_left, "modulate:a", 0.0, Spacing.MOTION_BASE)
			htw.tween_callback(func():
				if is_instance_valid(halo_left):
					halo_left.queue_free())
		_focus_glow_halos.erase(employee.id)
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
	# Проход 13 / A3: fire bubble — оставшиеся реагируют.
	_trigger_team_bubble("fire")


# Проход 3 / Этап 4: morale пересекла порог 30 → переключить позу аватара
# (low_morale ↔ resting/working). Сигнал из GameState — (employee, delta, reason).
# Pass 26 / Agent-1 — also refreshes the mood glyph above the avatar's head
# so the player reads the change without ever seeing a morale number.
func _on_morale_changed(employee: Employee, _delta: float, _reason: String) -> void:
	if employee == null:
		return
	_update_avatar_pose_for_emp(employee)
	if _avatars.has(employee.id):
		var wrap = _avatars[employee.id]
		if wrap != null and is_instance_valid(wrap):
			var glyph_v: Variant = (wrap as Control).get_meta("mood_glyph", null)
			if glyph_v != null and glyph_v is _MoodGlyph and is_instance_valid(glyph_v as Node):
				(glyph_v as _MoodGlyph).set_kind(_MoodGlyph.kind_from_morale(employee.morale))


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
	# Проход 13 / A3: crunch_start bubble при крантч/бёрнаут событиях.
	var ev_type: String = String(event.get("type", ""))
	if "crunch" in ev_type or "burnout" in ev_type or "overtime" in ev_type:
		_trigger_team_bubble("crunch_start")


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
	# Проход 13 / A3: crunch_end bubble при разрешении crunch/burnout события.
	var ev_type: String = String(event.get("type", ""))
	if "crunch" in ev_type or "burnout" in ev_type or "overtime" in ev_type:
		_trigger_team_bubble("crunch_end")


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


# =============================================================================
# Проход 13 / A3: TeamBubbles — speech overlay над персонажами.
# Источник: AntigravityContent.get_team_reply(trigger, era).
# Показывается над случайным аватаром у которого нет активного bubble.
# Макс 1 bubble на сотрудника. Lifetime 3-5с real-time. fade-in 0.2с, fade-out 0.4с.
# Стиль: paper-фон + INK-рамка + text INK. Era-подпись маленьким шрифтом.
#
# Pass 26 / Agent-1 — split into two paths:
#   * Event path (`_trigger_team_bubble`) keeps the trigger-driven flow for
#     release / crunch / hire / era_change — moments worth reacting to.
#   * Idle path (`_setup_idle_chatter_timer` → `_fire_idle_chatter`) is a
#     real-time 25-40s loop that pulls a CATEGORY-weighted line from the
#     antigravity pool. Categories: work 45% / life 20% / world 15% /
#     relationship 15% / money 5%. Money used to spam on every payday and
#     drowned out the studio voice; now it's just one twentieth of the chatter.
# =============================================================================

# Pass 26 / Agent-1.
const IDLE_CHATTER_MIN_SEC: float = 25.0
const IDLE_CHATTER_MAX_SEC: float = 40.0
# Warm-start the studio: the first bubble lands quickly so the player sees the
# room is alive within a few seconds, not after almost a minute of silence.
# After the first fire the timer switches to the regular idle cadence above.
const IDLE_CHATTER_WARM_MIN_SEC: float = 5.0
const IDLE_CHATTER_WARM_MAX_SEC: float = 12.0
var _idle_chatter_timer: Timer = null
var _idle_chatter_first_fired: bool = false


func _setup_idle_chatter_timer() -> void:
	if _idle_chatter_timer != null and is_instance_valid(_idle_chatter_timer):
		return
	_idle_chatter_timer = Timer.new()
	_idle_chatter_timer.one_shot = true
	_idle_chatter_timer.autostart = false
	add_child(_idle_chatter_timer)
	_idle_chatter_timer.timeout.connect(_fire_idle_chatter)
	# First fire uses the warm window so the room speaks within seconds.
	_idle_chatter_timer.start(_rng.randf_range(IDLE_CHATTER_WARM_MIN_SEC, IDLE_CHATTER_WARM_MAX_SEC))


func _fire_idle_chatter() -> void:
	# Skip cleanly when there's nobody home, when a bubble is already up
	# (max 1 on the studio at a time per PO directive), or when we're paused
	# in a modal. The timer keeps rescheduling itself so we recover naturally.
	if not _avatars.is_empty() and _speech_bubbles.is_empty():
		var era_id: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
		var text: String = ""
		# Pass 27 / Agent-2 — runtime task-bubble factory.
		# When a project is active and the roll wins, we substitute the next
		# chatter line with a project-specific task line built from the
		# dominant focus stage + era. This is intentionally a runtime override
		# (no team_replies.json edit) so Agent-1's category split stays clean
		# and the bubble feels load-bearing for the development experience —
		# the player sees "Бор пишет ИИ-боссов" because their slider says
		# code, not because the JSON happened to roll a code-flavoured line.
		if GameState.has_active_project() and _rng.randf() < TASK_BUBBLE_CHANCE:
			text = _build_focus_task_bubble_text(era_id)
		if text == "":
			text = AntigravityContent.pick_team_chatter(era_id)
		if text != "":
			_spawn_bubble_for_text(text)
	# Re-arm: warm-start is one-shot, every subsequent fire uses the regular cadence.
	_idle_chatter_first_fired = true
	if _idle_chatter_timer != null and is_instance_valid(_idle_chatter_timer):
		_idle_chatter_timer.start(_rng.randf_range(IDLE_CHATTER_MIN_SEC, IDLE_CHATTER_MAX_SEC))


# Pass 26 / Agent-1 — verdict-aware release reaction. Reads the released game
# rating and dispatches the right trigger. Falls back to the generic
# `project_released` pool when rating is in the "neutral" middle (40-70) so
# the studio still says something even without a strong hit/flop.
func _on_project_released_chatter(released_game) -> void:
	if released_game == null:
		return
	var rating: int = int(released_game.get("rating"))
	if rating >= 70:
		_trigger_team_bubble("release_success")
	elif rating <= 40:
		_trigger_team_bubble("release_flop")
	else:
		_trigger_team_bubble("project_released")


func _trigger_team_bubble(trigger: String) -> void:
	if _avatars.is_empty():
		return
	var era_id: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var text: String = AntigravityContent.get_team_reply(trigger, era_id)
	if text == "":
		return
	_spawn_bubble_for_text(text)


# Pass 26 / Agent-1 — extracted the bubble-spawn body so both the legacy
# trigger path and the new idle chatter path share one place that knows about
# positioning, "one bubble at a time" enforcement, and lifetime tweens.
func _spawn_bubble_for_text(text: String) -> void:
	if _avatars.is_empty() or text == "":
		return
	# PO directive: max one bubble on the studio at a time, full stop.
	if not _speech_bubbles.is_empty():
		return
	var candidates: Array = []
	for emp_id in _avatars.keys():
		if not _speech_bubbles.has(emp_id):
			candidates.append(emp_id)
	if candidates.is_empty():
		return
	var picked_id: String = String(candidates[_rng.randi() % candidates.size()])
	var avatar: Control = _avatars.get(picked_id)
	if avatar == null or not is_instance_valid(avatar):
		return
	var bubble := _make_speech_bubble(text)
	add_child(bubble)
	var bx: float = avatar.position.x + (avatar.size.x - bubble.size.x) * 0.5
	var by: float = avatar.position.y - bubble.size.y - 8.0
	bubble.position = Vector2(bx, by)
	bubble.position.x = clampf(bubble.position.x, 4.0, size.x - bubble.size.x - 4.0)
	bubble.position.y = clampf(bubble.position.y, 4.0, size.y - bubble.size.y - 4.0)
	bubble.modulate.a = 0.0
	var tw_in := create_tween()
	tw_in.tween_property(bubble, "modulate:a", 1.0, 0.20)
	_speech_bubbles[picked_id] = bubble
	var lifetime: float = _rng.randf_range(3.5, 4.5)
	var tw_out := create_tween()
	tw_out.tween_interval(lifetime)
	tw_out.tween_property(bubble, "modulate:a", 0.0, 0.40)
	tw_out.tween_callback(func() -> void:
		_speech_bubbles.erase(picked_id)
		if is_instance_valid(bubble):
			bubble.queue_free())


# P20-Hotfix-A: увеличили bubble до 240×80px (max-width 240, word-wrap до 3 строк).
# Шрифт 15px (было 10px), светлый фон, тёмный текст.
func _make_speech_bubble(text: String) -> Control:
	var panel := _SpeechBubblePanel.new()
	panel.bubble_text = text
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 240×80: вмещает длинные фразы в 2-3 строки при font_size=15.
	panel.custom_minimum_size = Vector2(240.0, 80.0)
	panel.size = Vector2(240.0, 80.0)
	return panel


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
		_trigger_team_bubble("era_change")
	# Проход 2 / Этап 1 (Артдир): idle-микроанимация — каждый ~3-й tick случайному
	# аватару body-bounce (modulate.a 1 → 0.92 → 1). Третий канал «время идёт»
	# даже когда проекта нет (без проекта work-ticks не спавнятся).
	if week % 3 == 0 and not _avatars.is_empty():
		_play_idle_microanim()
	# Pass 26 / Agent-1 — week-driven idle/low_morale bubble was retired. The
	# studio now chats on a real-time 25-40s timer (`_setup_idle_chatter_timer`)
	# that pulls a category-weighted line independent of the simulation week
	# rhythm. Only `deadline_close` keeps its week-tick gating because it's
	# meaningfully tied to the active project's ETA — a real cue, not chatter.
	if week - _last_idle_week >= 4 and GameState.has_active_project():
		var proj: Project = GameState.current_project
		var end_week_v: Variant = proj.get("estimated_end_week")
		if end_week_v != null:
			var weeks_left: int = max(0, int(end_week_v) - week)
			if weeks_left <= 3:
				_last_idle_week = week
				_trigger_team_bubble("deadline_close")
	# Pass 27 / Agent-2 — refresh the prose ticker every PROSE_REFRESH_TICKS
	# ticks. The counter is on the studio so other systems can't desync it,
	# and `_refresh_focus_prose_line` is cheap (one Label.text assign).
	_focus_prose_tick_counter += 1
	if _focus_prose_tick_counter >= PROSE_REFRESH_TICKS:
		_focus_prose_tick_counter = 0
		_refresh_focus_prose_line()


# P9 / Этап 2: ambient tick — обновляет все мерцающие переменные сцены.
# Вызывается раз в 0.1с (10 fps ambient) — не нагружает render-поток.
# Каждая переменная — медленный sin по своей частоте.
# queue_redraw() в конце — один вызов на весь набор изменений.
func _on_ambient_tick() -> void:
	_ambient_time += 0.10
	# Солнце в окне: alpha 0.85..1.0, period ≈5с (omega = TAU/5).
	_sun_flicker_alpha = 0.85 + 0.15 * (0.5 + 0.5 * sin(_ambient_time * TAU / 5.0))
	# Растение: угол ±0.035 рад, period ≈6с (медленное «покачивание на ветру»).
	_plant_sway_angle = 0.035 * sin(_ambient_time * TAU / 6.0)
	# Дневной блик на полу: alpha 0.0..0.08, period ≈8с (медленное плавание света).
	_window_light_alpha = 0.04 + 0.04 * sin(_ambient_time * TAU / 8.0)
	# Монитор: 0.95..1.05, period ≈4с.
	_monitor_flicker = 1.0 + 0.05 * sin(_ambient_time * TAU / 4.0)
	# Применяем flicker к furniture overlay через modulate.r/g/b (лёгкое мерцание экрана).
	# Защита от конфликта с crossfade: не трогаем modulate если идёт переход
	# (_furniture_overlay_next != null) — crossfade tween управляет modulate.a.
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay) and _furniture_overlay_next == null:
		var f: float = _monitor_flicker
		# Только r/g/b — не трогаем alpha (управляется crossfade).
		_furniture_overlay.modulate.r = f
		_furniture_overlay.modulate.g = f
		_furniture_overlay.modulate.b = f
	# Проход 21 / A2 — Слой 0: тик таймера анимации кота.
	_tick_cat_look_timer(0.10)
	# Pass 24 / A: lamp/cloud sharp flicker tick.
	_tick_lamp_flicker(0.10)
	queue_redraw()


# Pass 24 / A — sharp ambient flicker. State machine:
#   gap-counting -> active dip (0.2s) -> back to gap-counting with new random gap.
# Result is a brief, noticeable dim of the room key light every 8-15 seconds.
func _tick_lamp_flicker(delta: float) -> void:
	if _lamp_flicker_active_left > 0.0:
		_lamp_flicker_active_left -= delta
		if _lamp_flicker_active_left <= 0.0:
			_lamp_flicker_active_left = 0.0
			_lamp_flicker_multiplier = 1.0
		return
	_lamp_flicker_timer += delta
	if _lamp_flicker_timer >= _lamp_flicker_next_gap:
		_lamp_flicker_timer = 0.0
		_lamp_flicker_next_gap = _rng.randf_range(LAMP_FLICKER_MIN_GAP, LAMP_FLICKER_MAX_GAP)
		_lamp_flicker_active_left = LAMP_FLICKER_DURATION
		_lamp_flicker_multiplier = 1.0 - LAMP_FLICKER_DEPTH


# Проход 21 / A2 — Слой 0: тик таймера «кот поворачивает голову к игроку».
# Вызывается из _on_ambient_tick каждые 0.1с.
# Pass 24 / A: расширено — теперь работает всегда. В финале (LAYER_0_BLEEDING)
# интервал короткий (30-60с) и взгляд длится 3с; вне финала — 3-6 мин с
# коротким glance'ем (1.2с), достаточно чтобы студия казалась обитаемой,
# но не дёргать игрока. Finale-gating сохранено через _cat_look_in_finale_mode.
func _tick_cat_look_timer(delta: float) -> void:
	# finale_layer: int — слоёвая модель (A1). LAYER_0_BLEEDING = 1.
	var is_layer_0: bool = (GameState.finale_layer == 1)
	# Mode switch: re-roll the next interval when we cross the finale boundary,
	# so leaving/entering finale doesn't carry a stale "wait 4 minutes" budget.
	if is_layer_0 != _cat_look_in_finale_mode:
		_cat_look_in_finale_mode = is_layer_0
		_cat_look_timer = 0.0
		_cat_look_next_interval = _roll_next_cat_look_interval()
	if _cat_look_active:
		return

	_cat_look_timer += delta
	if _cat_look_timer >= _cat_look_next_interval:
		_cat_look_timer = 0.0
		_cat_look_next_interval = _roll_next_cat_look_interval()
		_play_cat_look_anim()


func _roll_next_cat_look_interval() -> float:
	if _cat_look_in_finale_mode:
		return _rng.randf_range(CAT_LOOK_MIN_INTERVAL, CAT_LOOK_MAX_INTERVAL)
	return _rng.randf_range(CAT_LOOK_CASUAL_MIN_INTERVAL, CAT_LOOK_CASUAL_MAX_INTERVAL)


# Анимация «кот поворачивает голову к игроку».
# Tween на _cat_head_rotation: 0 → CAT_LOOK_ANGLE → пауза (mode-зависимая) → обратно.
# _draw() рисует голову кота с этим углом через draw_set_transform.
func _play_cat_look_anim() -> void:
	if _cat_look_active:
		return
	_cat_look_active = true
	# Hold duration depends on mode — finale stare lasts longer, casual peek is brief.
	var hold: float = CAT_LOOK_FINALE_HOLD if _cat_look_in_finale_mode else CAT_LOOK_CASUAL_HOLD
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# Поворот к игроку.
	tw.tween_method(func(angle: float) -> void: _cat_head_rotation = angle; queue_redraw(),
		0.0, CAT_LOOK_ANGLE, 0.4)
	# Пауза (кот смотрит).
	tw.tween_interval(hold)
	# Поворот обратно.
	tw.tween_method(func(angle: float) -> void: _cat_head_rotation = angle; queue_redraw(),
		CAT_LOOK_ANGLE, 0.0, 0.6)
	# Сброс флага.
	tw.tween_callback(func() -> void: _cat_look_active = false)


# Body-bounce одного случайного аватара.
# P9 / Этап 2: расширено — учитывает позу (pose meta) и morale.
# resting:
#   - high_morale (>80): быстрый pep Y-пульс (±4px, period 1.2с)
#   - low_morale (<30): медленный тяжёлый пульс (±3px, period 2.8с)
#   - normal: обычный fade-дыхание (как раньше)
# working: проявляем «печатает» — Y-пульс ±2px + brief modulate dim.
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
	var pose: String = String(avatar.get_meta("pose", "resting"))
	var emp_id: String = String(avatar.get_meta("emp_id", ""))
	var morale: float = 50.0
	for emp in GameState.team:
		if emp.id == emp_id:
			morale = emp.morale
			break
	var base_y: float = avatar.position.y
	if pose == "working":
		# «Печатает»: быстрый лёгкий Y-пульс ±2px + dim + мерцание рук.
		var ov: Variant = avatar.get_meta("overlay", null)
		if ov != null and ov is _AvatarOverlay and is_instance_valid(ov as Node):
			var overlay_ref: _AvatarOverlay = ov as _AvatarOverlay
			overlay_ref.typing_hands = true
			overlay_ref.queue_redraw()
			# Сброс через ~1с (одно мерцание «руки»).
			var t_off := get_tree().create_timer(0.9)
			t_off.timeout.connect(func() -> void:
				if is_instance_valid(overlay_ref):
					overlay_ref.typing_hands = false
					overlay_ref.queue_redraw())
		var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.set_parallel(true)
		tw.tween_property(avatar, "position:y", base_y - 2.0, 0.18)
		tw.tween_property(avatar, "modulate:a", 0.94, 0.18)
		tw.chain().set_parallel(true)
		tw.tween_property(avatar, "position:y", base_y, 0.18)
		tw.tween_property(avatar, "modulate:a", 1.0, 0.18)
	elif morale < 30.0:
		# low_morale: медленный тяжёлый пульс (±3px, 2.8с period → duration 1.4с).
		var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(avatar, "position:y", base_y + 3.0, 1.4)
		tw.tween_property(avatar, "position:y", base_y, 1.4)
	elif morale > 80.0:
		# high_morale pep: быстрый лёгкий подпрыг ±4px, 1.2с period.
		var tw: Tween = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(avatar, "position:y", base_y - 4.0, 0.30)
		tw.tween_property(avatar, "position:y", base_y, 0.35)
	else:
		# Normal resting: обычный fade-дыхание (как раньше).
		var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(avatar, "modulate:a", 0.92, Spacing.MOTION_FAST)
		tw.tween_property(avatar, "modulate:a", 1.0, Spacing.MOTION_FAST)


# --- Work-ticks (HANDOFF §9.3 + P2 §«Расширение work-ticks») ---

# Проход 6 / Этап 2 (Внук) — плотные «дышащие» work-ticks с цветом качества.
# До: 1 случайный tick на случайного сотрудника в неделю → игрок не успевал
# увязать «фокус + команда → стадия». Антон в плейтесте: «непонятно, от чего
# зависят рейтинги». Эталон GDT — пузыри Дизайн/Технология над человечками
# (ekran-etalon-tycoon.md §5).
#
# Логика:
# 1. Каждую неделю спавним N тиков (2-3 в зависимости от размера команды).
# 2. Сотрудника выбираем со смещением к тем, кто СИЛЬНО тащит активную стадию
#    (skill_for(dominant_stage) > 0.5). Слабого иногда тоже — пусть видно, что
#    отстаёт.
# 3. Цвет тика берётся по «качеству тика» (employee skill × focus_share стадии,
#    относительно среднего по команде): LIME = выше среднего на 20%, MUSTARD =
#    в группе, MAGENTA = ниже среднего на 20%. Stage-цвет тика по-прежнему есть
#    через тип (Д/К/А/З), но круг получает «качественную окантовку».
# 4. Multiplier — sizing работает как раньше (skill_for × 4), но видна логика:
#    кто сильнее по стадии — ×3-×4, слабее — ×1.
func _spawn_quality_ticks() -> void:
	if GameState.team.is_empty() or not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	var team: Array[Employee] = GameState.team
	# Сколько спавнить: 2 при команде до 3, 3 при 4+. Не слишком — чтобы не «комариный рой».
	var burst: int = 2 if team.size() <= 3 else 3
	# Подсчитываем средний skill_for(dominant_stage) — отсюда оцениваем «качество тика».
	var dominant: String = project.dominant_stage()
	var skills_dom: Array[float] = []
	for emp in team:
		skills_dom.append(emp.skill_for(dominant))
	var avg_skill_dom: float = 0.0
	for v in skills_dom:
		avg_skill_dom += v
	if not skills_dom.is_empty():
		avg_skill_dom /= float(skills_dom.size())
	for i in burst:
		# Выбор сотрудника со смещением к «сильным по доминантной стадии».
		var emp_idx: int = _pick_weighted_employee_idx(team, dominant)
		var emp: Employee = team[emp_idx]
		if not emp.is_available():
			continue
		var emp_skill: float = emp.skill_for(dominant)
		# Тип тика — как в _spawn_random_tick: research/bug/debug/stage.
		var weeks_in_dev: int = project.weeks_in_dev(TimeManager.current_week)
		var quality_code: float = float(project.quality.get("code", 0.0))
		var tick_type: String = dominant
		# Random: на каждом тике этого burst — отдельный stage из 4, не только dominant.
		# Это создаёт ощущение «команда работает над всем сразу», как в фокус-модели.
		# При первом тике burst показываем dominant, при следующих — случайные.
		if i > 0:
			tick_type = Project.STAGES[_rng.randi() % Project.STAGES.size()] if Project.STAGES.size() > 0 else dominant
		var multiplier: int = max(1, int(emp_skill * 4.0))
		# Research priority (start phase) — на dominant_stage'е design.
		if weeks_in_dev < 2 and tick_type == "design":
			if _rng.randf() < 0.30:
				tick_type = "research"
				multiplier = 1
		elif _rng.randf() < 0.08 and weeks_in_dev < 2:
			tick_type = "research"
			multiplier = 1
		else:
			var bug_chance: float = 0.04
			if (tick_type == "code" or tick_type == "art") and quality_code < 30.0:
				bug_chance = 0.12
			if _rng.randf() < bug_chance:
				if tick_type == "code" and quality_code > 50.0:
					tick_type = "debug"
				else:
					tick_type = "bug"
				multiplier = 1
		# Quality label тика: «hot/warm/cold» для рамки.
		var quality_label: String = _tick_quality_label(emp_skill, avg_skill_dom, tick_type)
		_spawn_tick_with_quality(emp.id, tick_type, multiplier, quality_label)


# Выбираем сотрудника со смещением: чем больше skill_for(stage), тем выше вес.
# Минимальный вес 0.25 (даже слабый иногда «отметится»).
func _pick_weighted_employee_idx(team: Array[Employee], stage: String) -> int:
	if team.is_empty():
		return 0
	var weights: Array[float] = []
	var total: float = 0.0
	for emp in team:
		var w: float = max(0.25, emp.skill_for(stage))
		weights.append(w)
		total += w
	if total <= 0.0:
		return _rng.randi() % team.size()
	var r: float = _rng.randf() * total
	var acc: float = 0.0
	for i in weights.size():
		acc += weights[i]
		if r <= acc:
			return i
	return weights.size() - 1


# Quality label по skill сотрудника vs avg + тип тика.
# bug/debug — всегда тип-specific (рамка слабая), research — нейтральная.
# stage-тики: hot если skill ≥ avg × 1.20, cold если ≤ avg × 0.80, иначе warm.
func _tick_quality_label(emp_skill: float, avg_skill: float, tick_type: String) -> String:
	if tick_type == "bug":
		return "cold"  # bag всегда «слабо тащит»
	if tick_type == "debug":
		return "warm"  # debug — работа над качеством, ровно
	if tick_type == "research":
		return "warm"  # ресёрч — нейтрально
	if avg_skill <= 0.01:
		return "warm"
	var ratio: float = emp_skill / avg_skill
	if ratio >= 1.20:
		return "hot"
	if ratio <= 0.80:
		return "cold"
	return "warm"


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
	_spawn_tick_with_quality(employee_id, tick_type, multiplier, "warm")


# Проход 6 / Этап 2: версия с quality_label («hot|warm|cold»). Делает то же что
# _spawn_tick, но передаёт quality_label в _make_tick — рамка круга подсвечивается
# в LIME / MUSTARD / MAGENTA соответственно.
func _spawn_tick_with_quality(employee_id: String, tick_type: String, multiplier: int, quality_label: String) -> void:
	# Проход 13 / C#8 (Внук): при multiplier > 1 — спавним отдельные кружки поштучно
	# с интервалом 150ms. GameDev Tycoon style: каждый вклад виден отдельно.
	if multiplier > 1:
		_spawn_burst_ticks(employee_id, tick_type, multiplier, quality_label)
		return
	_spawn_single_tick(employee_id, tick_type, quality_label, 0.0)


# Проход 13 / C#8: multiplier отдельными кружками 150ms-stepped.
# Каждый круг — 26px (small), без «×N», одна буква стадии.
func _spawn_burst_ticks(employee_id: String, tick_type: String, count: int, quality_label: String) -> void:
	for k in count:
		var delay: float = float(k) * 0.15
		var timer := get_tree().create_timer(delay)
		timer.timeout.connect(func() -> void:
			if not is_instance_valid(self):
				return
			_spawn_single_tick(employee_id, tick_type, quality_label, 0.0, true))


# Один кружок-тик. solo=true → маленький (26px) без «×N» (burst-режим).
func _spawn_single_tick(employee_id: String, tick_type: String, quality_label: String, _delay: float, solo: bool = false) -> void:
	if not _avatars.has(employee_id):
		return
	var anchor: Control = _avatars[employee_id]
	# solo=true (burst-режим): один кружок без «×N», чуть меньше.
	var tick := _make_tick(tick_type, 1, quality_label, solo)
	add_child(tick)
	# Старт — над головой, случайный horizontal + vertical offset. До правки P6/S2
	# jitter был ±8px по X — при burst-режиме (2-3 тика подряд) они слипались
	# друг в друга. Расширили до ±16 X / 0..-10 Y — каждый ищет свою точку.
	var jitter: Vector2 = Vector2(_rng.randf_range(-16, 16), _rng.randf_range(-10, 0))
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


func _make_tick(tick_type: String, multiplier: int, quality_label: String = "warm", solo: bool = false) -> Control:
	var wrap := Control.new()
	# Проход 6 / Этап 2 (Внук): размер зависит от quality_label — hot увеличиваем
	# до 34px, cold уменьшаем до 24px. «Сильный» тик заметнее, «слабый» меньше.
	# Проход 13 / C#8: solo=true (burst-режим) → фиксированный маленький 26px без «×N».
	var diameter: int = 28
	if solo:
		diameter = 26
	elif quality_label == "hot":
		diameter = 34
	elif quality_label == "cold":
		diameter = 24
	# solo: круг без «×N» поле — размер только под круг.
	var tick_width: int = diameter if solo else diameter * 2
	wrap.custom_minimum_size = Vector2(tick_width, diameter)
	wrap.size = Vector2(tick_width, diameter)
	# P6 Этап 3a (фикс клика): work-tick декоративный, не должен блокировать клики
	# по аватарам под ним. Default Control.mouse_filter=STOP — это было root-cause
	# «никуда нажать нельзя» во время активного проекта.
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Цвет круга по типу (HANDOFF §9.3).
	var tick_color: Color = _tick_color(tick_type)
	# Тень + круг + глиф.
	var circle := _CircleDraw.new()
	circle.diameter = diameter
	circle.color = tick_color
	# Проход 6 / Этап 2: рамка круга подсвечивается по «качеству тика»:
	# LIME = «эффективная стадия», MUSTARD = «средне», MAGENTA = «слабо/баг».
	# Цвет рамки виден игроку (под глифом) — сразу читается «что-то идёт хорошо/плохо».
	circle.outline_color = _tick_outline_color(quality_label)
	circle.outline_width = 3.0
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
	# Множитель «×N» справа от круга — только в обычном (не solo) режиме.
	if not solo and multiplier > 1:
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


# Проход 6 / Этап 2 (Внук): цвет рамки work-tick по «качеству тика».
# hot   → LIME_2 (выше среднего: эффективная стадия + сильный сотрудник)
# warm  → INK    (в группе, нейтральная подача)
# cold  → MAGENTA_2 (ниже среднего: слабый сотрудник на стадии / bug)
func _tick_outline_color(quality_label: String) -> Color:
	match quality_label:
		"hot":  return Colors.LIME_2
		"cold": return Colors.MAGENTA_2
		_:      return Colors.INK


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
	# P9 / Этап 1: при смене эры обновляем era_id у всех avatar overlay'ев —
	# шарф меняет «дух эпохи» без пересоздания аватаров.
	_update_avatar_overlays_era(new_era_id)
	_refresh_props_layer(new_era_id)
	_refresh_atmosphere_layer(new_era_id)


# Atmosphere overlay (atmo_spec.json) lives ABOVE everything else inside the
# studio so light, vignette, grain and tone all blend over furniture and avatars.
# Mounting failure (script missing during a build) must not break the room — we
# null-guard and let the rest of the scene render in legacy mode.
var _atmosphere_layer: Control = null

func _mount_atmosphere_layer() -> void:
	var script: GDScript = load("res://scripts/ui/studio_atmosphere.gd")
	if script == null:
		return
	_atmosphere_layer = script.new()
	if _atmosphere_layer == null:
		return
	_atmosphere_layer.name = "Atmosphere"
	add_child(_atmosphere_layer)
	if _atmosphere_layer.has_method("apply_era"):
		_atmosphere_layer.call("apply_era", _drawn_era_id)

func _refresh_atmosphere_layer(era_id: String) -> void:
	if _atmosphere_layer != null and is_instance_valid(_atmosphere_layer) and _atmosphere_layer.has_method("apply_era"):
		_atmosphere_layer.call("apply_era", era_id)


# Props layer (props_manifest.json) sits between furniture overlay and avatars.
# Same null-guard story as atmosphere.
var _props_layer: Control = null

func _mount_props_layer() -> void:
	var script: GDScript = load("res://scripts/ui/studio_props.gd")
	if script == null:
		return
	_props_layer = script.new()
	if _props_layer == null:
		return
	_props_layer.name = "Props"
	add_child(_props_layer)
	# studio_props needs a back-reference to ask for iso_point and per-era
	# seats; without this _seat_positions() returns an empty array and every
	# on-desk prop falls through to an "out of seats" warning.
	_props_layer.set("parent_room", self)
	if _props_layer.has_method("populate_for_era"):
		_props_layer.call("populate_for_era", _drawn_era_id)

func _refresh_props_layer(era_id: String) -> void:
	if _props_layer != null and is_instance_valid(_props_layer) and _props_layer.has_method("populate_for_era"):
		_props_layer.call("populate_for_era", era_id)


# Pass 24 / A — coffee steam. Tiny upward-drifting wisps from the corner cup.
# CPUParticles2D (gl_compatibility renderer — see ContextAnimations note).
# Position is anchored in _relayout_coffee_steam against iso_point() so the
# steam tracks scene resize and zoom.
func _setup_coffee_steam() -> void:
	if _coffee_steam != null:
		return
	var p := CPUParticles2D.new()
	p.amount = 8
	p.lifetime = 1.6
	p.preprocess = 1.0       # avoid the cold-start empty puff at scene mount
	p.emitting = true
	p.one_shot = false
	p.explosiveness = 0.0
	p.randomness = 0.4
	p.direction = Vector2(0.0, -1.0)
	p.spread = 18.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 8.0
	p.initial_velocity_max = 14.0
	p.scale_amount_min = 1.0
	p.scale_amount_max = 1.6
	p.color = Color(1.0, 1.0, 1.0, 0.55)
	# Slow horizontal drift so the steam plume doesn't read as a straight line.
	p.angular_velocity_min = -10.0
	p.angular_velocity_max = 10.0
	# Fade through alpha gradient — wisps dissolve before they leave the cup zone.
	var grad := Gradient.new()
	grad.add_point(0.0, Color(1.0, 1.0, 1.0, 0.0))
	grad.add_point(0.25, Color(1.0, 1.0, 1.0, 0.55))
	grad.add_point(1.0, Color(1.0, 1.0, 1.0, 0.0))
	p.color_ramp = grad
	# 4x4 white square texture stand-in: omitting texture leaves CPUParticles2D
	# drawing 1px points, which read as noise. A small built-in PlaceholderTexture2D
	# gives consistent fluffy dots without bundling an asset.
	var tex := PlaceholderTexture2D.new()
	tex.size = Vector2(4, 4)
	p.texture = tex
	add_child(p)
	_coffee_steam = p


func _relayout_coffee_steam() -> void:
	if _coffee_steam == null or not is_instance_valid(_coffee_steam):
		return
	# Mirror the cup centre maths from _draw_corner_coffee:
	#   base       = iso_point(0, FLOOR_TILES_Y - 0.4)
	#   counter_top = base + (_s(8), _s(-16))
	#   cup_center = counter_top + (_s(14), _s(-3))
	var base: Vector2 = iso_point(Vector2(0.0, float(FLOOR_TILES_Y) - 0.4))
	var counter_top: Vector2 = base + Vector2(_s(8.0), _s(-16.0))
	var cup_center: Vector2 = counter_top + Vector2(_s(14.0), _s(-3.0))
	# Spawn just above the cup lip so wisps look like they're rising out.
	_coffee_steam.position = cup_center + Vector2(0.0, -max(2.0, _s(2.0)))


func _update_avatar_overlays_era(era_id: String) -> void:
	for emp_id in _avatars.keys():
		var avatar: Control = _avatars[emp_id]
		if avatar == null or not is_instance_valid(avatar):
			continue
		var ov: Variant = avatar.get_meta("overlay", null)
		if ov != null and ov is _AvatarOverlay and is_instance_valid(ov as Node):
			(ov as _AvatarOverlay).era_id = era_id
			(ov as _AvatarOverlay).queue_redraw()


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
# Проход 6 / Этап 2 (Внук): расширили высоту с 80 → 102, чтобы вместить
# pulse-line (динамическая словесная подсказка «Сильно идёт дизайн / Тонко с
# звуком / Команда в потоке») под mini-bars. До правки: stage_strip y=76 (size.y-4),
# места для текста под bars не было. После: pulse_line y=80, stage_strip y=98.
const POSTER_H: float = 102.0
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
	# P6 Этап 3a: стартует с IGNORE (невидим, modulate.a=0) — не блокирует клики
	# когда скрыт. Переключается в STOP при fade-in (_ensure_project_poster_visible).
	_project_poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_project_poster.gui_input.connect(_on_poster_gui_input)
	_project_poster.tooltip_text = "Подробности проекта (клик)"
	_project_poster.modulate.a = 0.0
	# Добавляем ПОСЛЕ furniture overlay, но позже его аватары/бэйджи родятся —
	# чтобы плакат остался на правой стене, под аватарами по визуальной глубине.
	# Z-order GUI: parent.add_child order = back→front. Plaque add_child СЕЙЧАС,
	# avatars и бэйджи добавляются после ready через _on_team_changed — они окажутся
	# выше. Это соответствует правилу #6 Артдира (plaque между desks и avatars).
	add_child(_project_poster)
	# Проход 7 / Этап 4a: hover-подсветка плаката + CURSOR_POINTING_HAND.
	_install_hover_feedback(_project_poster, 1.02)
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
	# P6 Этап 3a: восстанавливаем STOP чтобы плакат снова ловил клики когда видим.
	_project_poster.mouse_filter = Control.MOUSE_FILTER_STOP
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


# Проход 6 / Этап 2 (Внук): «горячая стадия» на плакате — рамка вокруг самой
# сильной mini-bar (та, что даёт больше всех quality_per_tick). Помогает игроку
# понять «вот эта стадия сейчас тянет», даже без открытия project_modal.
func _refresh_poster_hot_stage() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	var hot: String = DevelopmentSim.hottest_stage(GameState.current_project, GameState.team)
	(_project_poster as _ProjectPoster).set_hot_stage(hot)


# Проход 6 / Этап 2 (Внук): «пульс проекта» — динамическая словесная подсказка
# на плакате под mini-bars. Меняется каждые ~3 тика, чтобы игрок не упускал
# из виду «что сейчас происходит» (эталон GDT §5: «обратная связь на действия»).
# Тексты: «Дизайн в потоке», «Код буксует», «Команда выровнена», «Звук тянем»…
# Игнорируем сырые числа — только словесная пометка с цветом-проводником.
var _pulse_line_tick_counter: int = 0
const PULSE_LINE_EVERY_TICKS: int = 3


func _refresh_poster_pulse_line() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	_pulse_line_tick_counter += 1
	if _pulse_line_tick_counter < PULSE_LINE_EVERY_TICKS:
		return
	_pulse_line_tick_counter = 0
	var project: Project = GameState.current_project
	var team: Array[Employee] = GameState.team
	var health: Dictionary = DevelopmentSim.stage_health(project, team)
	# Считаем «диспропорцию» — сколько hot/cold.
	var hot_stages: Array[String] = []
	var cold_stages: Array[String] = []
	for stage in Project.STAGES:
		var label: String = String(health.get(stage, {}).get("label", "warm"))
		if label == "hot":
			hot_stages.append(stage)
		elif label == "cold":
			cold_stages.append(stage)
	# Формируем строку.
	var line_text: String = ""
	var line_color: Color = Colors.INK_SOFT
	if hot_stages.is_empty() and cold_stages.is_empty():
		# Команда выровнена — нет явных перекосов.
		var phrases: Array[String] = [
			"В потоке",
			"Идёт ровно",
			"Темп ровный",
		]
		line_text = phrases[_rng.randi() % phrases.size()]
		line_color = Colors.LIME_2
	elif hot_stages.size() >= 1 and cold_stages.is_empty():
		# Только сильные стадии — подсвечиваем самую горячую.
		var stage_label: String = _stage_label_ru(hot_stages[0])
		line_text = "↑ %s тащит" % stage_label
		line_color = Colors.LIME_2
	elif cold_stages.size() >= 1 and hot_stages.is_empty():
		# Только слабые стадии — игрок видит что подтянуть.
		var stage_label: String = _stage_label_ru(cold_stages[0])
		line_text = "↓ %s буксует" % stage_label
		line_color = Colors.MAGENTA_2
	else:
		# Смешанное: показываем «сильное + слабое». На плакате 120px места очень
		# мало — берём короткие формы с эмодзи-стрелками вместо длинного текста.
		var hot_label: String = _stage_label_ru(hot_stages[0])
		var cold_label: String = _stage_label_ru(cold_stages[0])
		line_text = "↑%s ↓%s" % [hot_label, cold_label]
		line_color = Colors.MUSTARD_2
	(_project_poster as _ProjectPoster).set_pulse_line(line_text, line_color)


func _stage_label_ru(stage: String) -> String:
	match stage:
		"design": return "Дизайн"
		"code":   return "Код"
		"art":    return "Арт"
		"sound":  return "Звук"
		_:        return stage


# =============================================================================
# Pass 27 / Agent-2 — Section 3 "Development as experience"
# -----------------------------------------------------------------------------
# Three visuals that tie the focus slider to what the player sees in the room
# (without opening any modal):
#   1. Hot-focus glow — pulsing halo behind each stage badge in the colour of
#      the dominant focus stage. The badge already shows the dominant *quality*
#      stage (P3); this halo shows the dominant *focus* stage (player's intent),
#      so when the player drags focus toward art, the room relights in orange
#      within a tick.
#   2. Reactive prose ticker — bottom-left Label that reads the focus profile
#      in plain Russian (e.g. "Графика в потоке, звук буксует").
#   3. Task-bubble factory — runtime swap inside the chatter loop. When a
#      project is active and the roll wins, the next idle bubble is a
#      project-specific task line built from a (focus stage, era) template
#      instead of a generic team_replies pull.
# =============================================================================

# Russian noun phrase for a stage id, used by the prose ticker and task
# bubbles. Different from `_stage_label_ru` because the ticker reads as
# sentence-flow prose ("движок в потоке"), not header-style chips ("Код").
func _stage_label_prose(stage: String) -> String:
	match stage:
		"design": return "механики"
		"code":   return "движок"
		"art":    return "графика"
		"sound":  return "звук"
		_:        return stage


# --- Part 1: Hot-focus glow ----------------------------------------------

# Create (or refresh) a halo Control for `emp_id`, painted in the colour of
# the project's current dominant_focus stage. The halo sits just behind the
# stage badge (same anchor offset as the badge, but slightly bigger so the
# colour rim peeks out). We piggy-back on `_relayout_seats` for positioning.
func _ensure_focus_glow_for(emp_id: String) -> void:
	if not GameState.has_active_project():
		return
	if not _avatars.has(emp_id):
		return
	if _focus_glow_halos.has(emp_id):
		return
	var halo := _make_focus_glow_circle()
	# Insert BEFORE the badge in the tree so it draws underneath.
	# `_stage_badges[emp_id]` may not exist yet on the very first frame —
	# we still create the halo and let `_refresh_focus_glow_color` paint it.
	add_child(halo)
	if _stage_badges.has(emp_id):
		var badge_ctrl: Control = _stage_badges[emp_id]
		if badge_ctrl != null and is_instance_valid(badge_ctrl):
			move_child(halo, badge_ctrl.get_index())
	_focus_glow_halos[emp_id] = halo
	_refresh_focus_glow_color(halo)
	# Position right now; `_relayout_seats` will keep it in sync on resize.
	var avatar: Control = _avatars[emp_id]
	if avatar != null and is_instance_valid(avatar):
		var center_offset: float = float(FOCUS_GLOW_DIAMETER - 16) * 0.5
		halo.position = avatar.position + Vector2(-12.0 - center_offset, -20.0 - center_offset)
	# Start the pulse — looped tween ±10% alpha around the midpoint.
	_start_focus_glow_pulse(halo)


func _make_focus_glow_circle() -> Control:
	var wrap := Control.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.size = Vector2(FOCUS_GLOW_DIAMETER, FOCUS_GLOW_DIAMETER)
	wrap.custom_minimum_size = wrap.size
	var circle := _CircleDraw.new()
	circle.diameter = FOCUS_GLOW_DIAMETER
	circle.color = Colors.MUSTARD  # placeholder, overwritten by _refresh_focus_glow_color
	circle.outline_color = Color(0, 0, 0, 0)  # halo: no outline ring
	circle.outline_width = 0.0
	circle.position = Vector2.ZERO
	circle.size = wrap.size
	circle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(circle)
	return wrap


# Repaint the halo with the current dominant_focus colour. Called on focus
# changes (project_started, _on_project_progressed) and on construction.
func _refresh_focus_glow_color(halo: Control) -> void:
	if halo == null or not is_instance_valid(halo):
		return
	if not GameState.has_active_project():
		return
	var stage: String = ProjectManager.dominant_focus(GameState.current_project)
	if stage == "":
		return
	var col: Color = Colors.for_stage(stage)
	col.a = 1.0  # alpha is animated separately via modulate
	for child in halo.get_children():
		if child is _CircleDraw:
			(child as _CircleDraw).color = col
			(child as _CircleDraw).queue_redraw()


# Looped breathing tween — alpha oscillates between MIN and MAX. Starts at
# midpoint so the appearance is gentle, not a sudden pop.
func _start_focus_glow_pulse(halo: Control) -> void:
	if halo == null or not is_instance_valid(halo):
		return
	if halo.has_meta("pulse_tween"):
		var prev: Variant = halo.get_meta("pulse_tween")
		if prev != null and prev is Tween and (prev as Tween).is_valid():
			(prev as Tween).kill()
	halo.modulate.a = (FOCUS_GLOW_ALPHA_MIN + FOCUS_GLOW_ALPHA_MAX) * 0.5
	var tw: Tween = create_tween().set_loops()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(halo, "modulate:a", FOCUS_GLOW_ALPHA_MAX, FOCUS_GLOW_PULSE_PERIOD * 0.5)
	tw.tween_property(halo, "modulate:a", FOCUS_GLOW_ALPHA_MIN, FOCUS_GLOW_PULSE_PERIOD * 0.5)
	halo.set_meta("pulse_tween", tw)


# Refresh every halo's colour at once. Called on tick when dominant_focus
# might have changed (player moved the slider).
func _refresh_all_focus_glows() -> void:
	if not GameState.has_active_project():
		return
	for emp_id in _focus_glow_halos.keys():
		var halo: Control = _focus_glow_halos[emp_id]
		_refresh_focus_glow_color(halo)


# Hide every halo (project released or none active). queue_free immediately
# so they don't linger as transparent ghosts.
func _hide_all_focus_glows() -> void:
	for emp_id in _focus_glow_halos.keys():
		var halo: Control = _focus_glow_halos[emp_id]
		if halo != null and is_instance_valid(halo):
			if halo.has_meta("pulse_tween"):
				var prev: Variant = halo.get_meta("pulse_tween")
				if prev != null and prev is Tween and (prev as Tween).is_valid():
					(prev as Tween).kill()
			halo.queue_free()
	_focus_glow_halos.clear()


# Spawn halos for everyone who has a badge but no halo yet — called from
# `_on_project_started` and `_on_team_changed` (new hire mid-project).
func _ensure_focus_glows_for_all() -> void:
	if not GameState.has_active_project():
		return
	for emp_id in _avatars.keys():
		_ensure_focus_glow_for(emp_id)


# --- Part 2: Reactive prose ticker --------------------------------------

func _setup_focus_prose_label() -> void:
	if _focus_prose_label != null and is_instance_valid(_focus_prose_label):
		return
	_focus_prose_label = Label.new()
	_focus_prose_label.theme_type_variation = "small"
	_focus_prose_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_focus_prose_label.text = ""
	_focus_prose_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_focus_prose_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_focus_prose_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# clip + size: panel-relative box pinned to bottom-left so resize keeps it
	# legible without overlapping the hire drop zone (bottom-centre).
	_focus_prose_label.custom_minimum_size = Vector2(360.0, 22.0)
	_focus_prose_label.size = Vector2(360.0, 22.0)
	_focus_prose_label.clip_text = true
	_focus_prose_label.z_index = 5  # above floor draw, below modal overlays
	add_child(_focus_prose_label)
	_relayout_focus_prose_label()
	resized.connect(_relayout_focus_prose_label)


func _relayout_focus_prose_label() -> void:
	if _focus_prose_label == null or not is_instance_valid(_focus_prose_label):
		return
	# Bottom-left corner with breathing room from the hire drop zone (centred).
	# Drop zone is ~ size.x * 0.5 wide at bottom; we sit to its left.
	_focus_prose_label.position = Vector2(12.0, size.y - 32.0)


# Refresh the prose ticker. Called from `_on_week_tick` every
# PROSE_REFRESH_TICKS ticks while a project is active. Idle state shows
# "Студия копит идеи" so the corner is never blank but never lies either.
func _refresh_focus_prose_line() -> void:
	if _focus_prose_label == null or not is_instance_valid(_focus_prose_label):
		return
	if not GameState.has_active_project():
		_focus_prose_label.text = "Студия копит идеи"
		_focus_prose_label.add_theme_color_override("font_color", Colors.INK_FAINT)
		return
	var project: Project = GameState.current_project
	var profile: Dictionary = ProjectManager.focus_profile_summary(project)
	var dominant: String = String(profile.get("dominant", ""))
	var weak: String = String(profile.get("weak", ""))
	var dom_pct: float = float(profile.get("dominant_pct", 0.0))
	var weak_pct: float = float(profile.get("weak_pct", 0.0))
	var dom_human: String = _stage_label_prose(dominant) if dominant != "" else ""
	var weak_human: String = _stage_label_prose(weak) if weak != "" else ""
	var line: String = ""
	# Strong dominant + starved weak → both halves of the sentence ("X в потоке, Y буксует").
	# Strong dominant only → single half ("Y выходит ровно").
	# Even profile → "команда копается ровно" (no one stage stands out).
	if dom_pct >= 0.40 and weak_pct > 0.0 and weak_pct <= 0.10 and dominant != weak:
		line = "%s в потоке, %s буксует" % [dom_human.capitalize(), weak_human]
	elif dom_pct >= 0.45:
		line = "%s выходит ровно" % dom_human.capitalize()
	elif weak_pct > 0.0 and weak_pct <= 0.10 and weak != "":
		line = "Команда копается в том, что %s отстаёт" % weak_human
	else:
		# Balanced focus — show neutral state without naming a stage.
		var balanced_lines: Array[String] = [
			"Темп ровный",
			"Команда выровнена",
			"Идёт без перекосов",
		]
		line = balanced_lines[_rng.randi() % balanced_lines.size()]
	# Tint matches the dominant focus colour so the ticker visually reinforces
	# the glow over the avatars (player reads room + ticker as one signal).
	var tint: Color = Colors.INK_SOFT
	if dominant != "":
		tint = Colors.for_stage(dominant)
	_focus_prose_label.add_theme_color_override("font_color", tint)
	_focus_prose_label.text = line


# --- Part 3: Task-bubble factory ----------------------------------------

# Build a project-specific work line ("Бор пишет ИИ-боссов") from the
# dominant focus stage + the current era. Returns "" when there is no
# active project or no avatar to attribute the line to — callers fall back
# to AntigravityContent.pick_team_chatter.
func _build_focus_task_bubble_text(era_id: String) -> String:
	if not GameState.has_active_project():
		return ""
	if _avatars.is_empty():
		return ""
	var project: Project = GameState.current_project
	var stage: String = ProjectManager.dominant_focus(project)
	if stage == "":
		return ""
	var name: String = _pick_employee_first_name()
	if name == "":
		return ""
	var templates: Array[String] = _focus_task_templates_for(stage, era_id)
	if templates.is_empty():
		return ""
	var template: String = templates[_rng.randi() % templates.size()]
	return template.replace("{name}", name)


# Era-aware templates per stage. Era lexicon is staggered:
#   * era_dawn  — text-only / paper-mock vocabulary (no sprites, no pixels)
#   * era_8bit  — early-pixel vocabulary (sprites, palettes, beeper sound)
#   * era_16bit — sample / parallax vocabulary
# Unknown era falls back to era_8bit (the safest middle ground).
func _focus_task_templates_for(stage: String, era_id: String) -> Array[String]:
	# Defensive: missing era_id → middle ground.
	var era: String = era_id if era_id != "" else "era_8bit"
	if era != "era_dawn" and era != "era_8bit" and era != "era_16bit":
		era = "era_16bit"
	match stage:
		"design":
			match era:
				"era_dawn":
					return ["{name} расписывает правила на бумаге", "{name} рисует схему боя карандашом", "{name} собирает идеи в тетради"]
				"era_8bit":
					return ["{name} раскладывает уровни на сетке", "{name} расписывает баланс боссов", "{name} вычитывает прогрессию"]
				_:
					return ["{name} расписывает баланс боссов", "{name} вычитывает прогрессию", "{name} собирает дерево способностей"]
		"code":
			match era:
				"era_dawn":
					return ["{name} крутит таблицу состояний", "{name} ловит сбой в логике хода", "{name} переписывает обсчёт очков"]
				"era_8bit":
					return ["{name} ловит баг в коллизиях", "{name} оптимизирует под кассету", "{name} переписывает скроллинг"]
				_:
					return ["{name} ловит баг в инвентаре", "{name} оптимизирует загрузку", "{name} переписывает физику прыжка"]
		"art":
			match era:
				"era_dawn":
					return ["{name} перебирает обложку", "{name} красит иллюстрацию для коробки", "{name} тянет шрифт для титульного"]
				"era_8bit":
					return ["{name} рисует спрайты врагов", "{name} перебирает палитру", "{name} тянет тайлсет для уровня"]
				_:
					return ["{name} рисует обложку", "{name} перебирает палитру", "{name} крутит анимацию атаки"]
		"sound":
			match era:
				"era_dawn":
					return ["{name} насвистывает мотив для титульного", "{name} расписывает партитуру вручную", "{name} ищет ритм для финала"]
				"era_8bit":
					return ["{name} крутит чип-тюн на канале 1", "{name} ищет звук удара в трёх тонах", "{name} собирает джингл для меню"]
				_:
					return ["{name} подкручивает динамики", "{name} ищет звук удара", "{name} сводит саундтрек уровня"]
		_:
			return []


# Pick a random employee first name (just the first word of `employee_name`).
# Short, fits inside a 240×80 bubble, doesn't shout the last name twice.
func _pick_employee_first_name() -> String:
	if GameState.team.is_empty():
		return ""
	var emp: Employee = GameState.team[_rng.randi() % GameState.team.size()]
	if emp == null:
		return ""
	var full: String = String(emp.employee_name)
	if full == "":
		return ""
	var parts: PackedStringArray = full.split(" ", false)
	if parts.is_empty():
		return ""
	return parts[0]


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
	# P6 Этап 3a: скрытый плакат не должен блокировать клики по другим объектам.
	tw.tween_callback(func():
		if _project_poster != null and is_instance_valid(_project_poster):
			_project_poster.mouse_filter = Control.MOUSE_FILTER_IGNORE)


# =============================================================================
# Проход 7 / Этап 4a: hover-подсветка интерактивных объектов сцены.
# Общий helper для аватаров, плаката и (при необходимости) будущих объектов.
# Подключает mouse_entered/exited → Tween scale + modulate, 0.15с EASE_OUT.
# Cursor POINTING_HAND выставляется явно — для Control'ов без Button.
# =============================================================================

func _install_hover_feedback(ctrl: Control, scale_to: float = 1.05) -> void:
	ctrl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# Запоминаем базовый pivot как центр (если ещё не выставлен).
	ctrl.pivot_offset = ctrl.size / 2.0
	var base_modulate: Color = ctrl.modulate
	ctrl.mouse_entered.connect(func():
		if not is_instance_valid(ctrl):
			return
		var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.set_parallel(true)
		tw.tween_property(ctrl, "scale", Vector2(scale_to, scale_to), 0.15)
		tw.tween_property(ctrl, "modulate:r", minf(ctrl.modulate.r * 1.12, 1.0), 0.15)
		tw.tween_property(ctrl, "modulate:g", minf(ctrl.modulate.g * 1.08, 1.0), 0.15)
		tw.tween_property(ctrl, "modulate:b", minf(ctrl.modulate.b * 0.96, 1.0), 0.15))
	ctrl.mouse_exited.connect(func():
		if not is_instance_valid(ctrl):
			return
		var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.set_parallel(true)
		tw.tween_property(ctrl, "scale", Vector2.ONE, 0.15)
		tw.tween_property(ctrl, "modulate:r", base_modulate.r, 0.15)
		tw.tween_property(ctrl, "modulate:g", base_modulate.g, 0.15)
		tw.tween_property(ctrl, "modulate:b", base_modulate.b, 0.15))


# =============================================================================
# P20-A2 / Слой 2-3 — idle/burnout helpers
# =============================================================================

# Прикрепляет к avatar wrap'у бесконечный Tween-loop ±1px по Y на TextureRect
# child. Рандом-фаза предотвращает синхронизацию всех аватаров. AnimationPlayer
# не используем — оверкилл для одного property + не конфликтует с pose-tween'ами
# которые двигают wrap.rotation/scale (idle двигает только child TextureRect.position).
func _p20a2_attach_idle(wrap: Control) -> void:
	if wrap == null or not wrap.is_inside_tree():
		return
	# Ищем первый TextureRect/Label child — на нём будет idle.
	var target: Control = null
	for child in wrap.get_children():
		if child is TextureRect or child is Label:
			target = child
			break
	if target == null:
		return
	# Skip если уже прикреплено (idempotent для _on_team_changed re-build'ов).
	if wrap.has_meta("p20a2_idle_attached"):
		return
	wrap.set_meta("p20a2_idle_attached", true)
	# Рандом-фаза: 0..2с offset через начальный delay в tween.
	var phase: float = _rng.randf_range(0.0, 2.0)
	var period: float = 2.0
	var tw: Tween = target.create_tween()
	tw.set_loops()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(phase)
	tw.tween_property(target, "position:y", -1.0, period * 0.5).from(0.0)
	tw.tween_property(target, "position:y", 0.0, period * 0.5)


# Burnout — desaturate + shake на конкретном аватаре.
func _p20a2_on_burnout_started(employee) -> void:
	if employee == null:
		return
	var emp_id: String = String(employee.id) if "id" in employee else ""
	if emp_id == "" or not _avatars.has(emp_id):
		return
	var avatar: Control = _avatars[emp_id]
	if avatar == null or not is_instance_valid(avatar):
		return
	ContextAnimations.play_burnout_desaturate(avatar)


# Recover — обратный fade.
func _p20a2_on_employee_returned(employee) -> void:
	if employee == null:
		return
	var emp_id: String = String(employee.id) if "id" in employee else ""
	if emp_id == "" or not _avatars.has(emp_id):
		return
	var avatar: Control = _avatars[emp_id]
	if avatar == null or not is_instance_valid(avatar):
		return
	ContextAnimations.play_burnout_recover(avatar)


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
	# P9 / Этап 1: era_id передаётся при создании аватара. Влияет на яркость шарфа:
	# era_dawn → приглушённый (saturation 0.6), era_8bit/16bit → яркий (saturation 1.0).
	var era_id: String = "era_dawn"
	# P9 / Этап 2: typing_hands — при working-позе рисуем короткие горизонтальные
	# штрихи «руки на клавиатуре» в нижней части аватара.
	var typing_hands: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
		queue_redraw()

	func _draw() -> void:
		# P9 / Этап 1: «дух эпохи» в шарфе — в 8-bit/16-bit шарф ярче.
		var draw_scarf: Color = scarf_color
		if era_id == "era_dawn":
			# Заря: приглушённый — уменьшаем насыщенность lerp к серому.
			draw_scarf = scarf_color.lerp(Color(0.55, 0.50, 0.45, 1.0), 0.35)
		elif era_id == "era_8bit":
			# 8-bit: ярче оригинала — подталкиваем к насыщенному.
			draw_scarf = scarf_color.lerp(Color.WHITE, 0.12)
		# era_16bit: оставляем scarf_color без изменений (уже насыщенный).
		# Шарф — заметная полоса под лицом, нижняя треть. До правки была 4px на 48 —
		# почти невидно; теперь ~7px с контуром 2px.
		var scarf_y: float = size.y * 0.62
		var scarf_h: float = max(4.0, size.y * 0.14)
		var scarf_x: float = size.x * 0.12
		var scarf_w: float = size.x * 0.76
		draw_rect(Rect2(scarf_x, scarf_y, scarf_w, scarf_h), draw_scarf, true)
		draw_rect(Rect2(scarf_x, scarf_y, scarf_w, scarf_h), Colors.INK, false, max(1.5, size.y * 0.04))
		# Узелок шарфа — маленький квадратик слева.
		var knot_size: float = max(3.0, size.y * 0.06)
		draw_rect(Rect2(scarf_x - knot_size * 0.4, scarf_y + scarf_h * 0.2, knot_size, knot_size * 1.3), draw_scarf.darkened(0.15), true)
		draw_rect(Rect2(scarf_x - knot_size * 0.4, scarf_y + scarf_h * 0.2, knot_size, knot_size * 1.3), Colors.INK, false, max(1.0, size.y * 0.03))
		# Моргание — чёрная полоска по eye-line, перекрывает глаза SVG на 80мс.
		if blinking:
			var eye_y: float = size.y * 0.40
			var eye_h: float = max(2.0, size.y * 0.06)
			draw_rect(Rect2(size.x * 0.28, eye_y, size.x * 0.44, eye_h), Colors.INK, true)
		# P9 / Этап 2: «руки на клавиатуре» при typing — 2 коротких горизонтальных
		# штриха в нижней части аватара (ниже шарфа). Мерцают раз в ~1с через
		# typing_hands bool, который переключается в _play_idle_microanim working-ветке.
		if typing_hands:
			var hands_y: float = size.y * 0.86
			var hands_col: Color = Colors.INK
			hands_col.a = 0.75
			var hw: float = size.x * 0.22
			draw_line(Vector2(size.x * 0.22, hands_y), Vector2(size.x * 0.22 + hw, hands_y), hands_col, max(1.5, size.y * 0.04))
			draw_line(Vector2(size.x * 0.55, hands_y), Vector2(size.x * 0.55 + hw, hands_y), hands_col, max(1.5, size.y * 0.04))


# Pass 26 / Agent-1 — mood as a visual pattern, not a number.
# Hovers a small icon just above the avatar's head. The icon kind is picked
# from the employee's `morale` (0..100):
#   inspired (>= 80)   — a glowing light-bulb (filled yellow circle + rays)
#   steady   (>= 60)   — soft halo (warm ring, no glyph) — "ровный свет"
#   tired    (>= 30)   — a hanging droplet (cool blue, oriented down) — "капля"
#   lost     (< 30)    — a small grey cloud — "облачко"
# The kind also drives the tooltip — short prose like "Сейчас он вдохновлён".
# `_draw()` is pure procedural Vector — no PNG. Sits in the avatar wrap so it
# follows the wrap on layout / zoom changes automatically.
class _MoodGlyph extends Control:
	enum Kind { INSPIRED, STEADY, TIRED, LOST }

	var kind: int = Kind.STEADY

	# Glyph footprint inside the avatar wrap (px). The wrap itself is 56×56
	# typically; we draw at the very top, centred horizontally.
	const GLYPH_SIZE: float = 16.0
	const GLYPH_MARGIN_TOP: float = -22.0  # negative = above the avatar wrap

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS  # let tooltip work
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		custom_minimum_size = Vector2(GLYPH_SIZE + 8.0, GLYPH_SIZE + 8.0)
		size = custom_minimum_size

	# Replace Godot's dark system tooltip with a paper+ink panel that matches the
	# warm-paper design language. Called automatically by the engine when a tooltip
	# is about to appear.
	func _make_custom_tooltip(for_text: String) -> Object:
		var box := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Colors.PAPER_3
		style.border_color = Colors.INK_FAINT
		style.set_border_width_all(1)
		style.corner_radius_top_left = 4
		style.corner_radius_top_right = 4
		style.corner_radius_bottom_left = 4
		style.corner_radius_bottom_right = 4
		style.content_margin_left = 8.0
		style.content_margin_right = 8.0
		style.content_margin_top = 4.0
		style.content_margin_bottom = 4.0
		box.add_theme_stylebox_override("panel", style)
		var lbl := Label.new()
		lbl.text = for_text
		lbl.add_theme_color_override("font_color", Colors.INK)
		lbl.add_theme_font_size_override("font_size", 13)
		box.add_child(lbl)
		return box

	func set_kind(new_kind: int) -> void:
		if kind == new_kind:
			return
		kind = new_kind
		tooltip_text = _tooltip_for_kind(kind)
		queue_redraw()

	# Position helper — call after the wrap is laid out so we sit cleanly
	# centred above the avatar.
	func position_above(wrap_size: Vector2) -> void:
		position = Vector2((wrap_size.x - size.x) * 0.5, GLYPH_MARGIN_TOP)

	func _tooltip_for_kind(k: int) -> String:
		match k:
			Kind.INSPIRED: return "Сейчас он вдохновлён — идеи сами идут."
			Kind.STEADY:   return "Спокойно работает — день идёт ровно."
			Kind.TIRED:    return "Выгорает понемногу. Не помешает передышка."
			Kind.LOST:     return "Совсем потерял огонь. Кажется, ему сейчас тяжело."
		return ""

	func _draw() -> void:
		var center: Vector2 = size * 0.5
		match kind:
			Kind.INSPIRED:
				_draw_bulb(center)
			Kind.STEADY:
				_draw_halo(center)
			Kind.TIRED:
				_draw_droplet(center)
			Kind.LOST:
				_draw_cloud(center)

	# Inspired — a tiny light-bulb with three rays. Filled MUSTARD on a dark
	# outline; rays push outwards in three directions for "иду с идеей".
	func _draw_bulb(center: Vector2) -> void:
		var r: float = GLYPH_SIZE * 0.32
		# Rays first so they sit behind the bulb.
		var ray_col: Color = Colors.MUSTARD
		ray_col.a = 0.75
		var ray_len: float = GLYPH_SIZE * 0.42
		for ang_deg in [-60, 0, 60]:
			var ang: float = deg_to_rad(float(ang_deg) - 90.0)
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(center + dir * (r + 2.0), center + dir * (r + ray_len), ray_col, 1.5)
		# Bulb body — filled circle with INK outline.
		draw_circle(center, r, Colors.MUSTARD)
		draw_arc(center, r, 0.0, TAU, 16, Colors.INK, 1.0, true)
		# Filament — small "T" hint below the bulb.
		var stem_y: float = center.y + r * 0.6
		draw_line(Vector2(center.x - r * 0.45, stem_y), Vector2(center.x + r * 0.45, stem_y), Colors.INK, 1.0)

	# Steady — a warm ring; the room is calm and the work happens.
	func _draw_halo(center: Vector2) -> void:
		var r: float = GLYPH_SIZE * 0.36
		var halo: Color = Colors.LIME
		halo.a = 0.85
		draw_arc(center, r, 0.0, TAU, 24, halo, 2.0, true)

	# Tired — a droplet pointing down. Cool BLUE colour, INK outline.
	func _draw_droplet(center: Vector2) -> void:
		var w: float = GLYPH_SIZE * 0.44
		var h: float = GLYPH_SIZE * 0.62
		var top := Vector2(center.x, center.y - h * 0.5)
		var pts := PackedVector2Array()
		var segments: int = 16
		# Build a droplet outline: a circle for the lower half, a triangle
		# tapering to `top`.
		for i in segments:
			var t: float = float(i) / float(segments) * PI
			# Lower half — semicircle.
			pts.append(Vector2(center.x + cos(PI - t) * w * 0.5, center.y + sin(PI - t) * w * 0.5 + h * 0.10))
		pts.append(top)
		var droplet_col: Color = Colors.BLUE
		droplet_col.a = 0.85
		draw_colored_polygon(pts, droplet_col)
		# Outline.
		var outline := PackedVector2Array(pts)
		outline.append(pts[0])
		draw_polyline(outline, Colors.INK, 1.0, true)

	# Lost — a small grey cloud (three bumps + flat bottom).
	func _draw_cloud(center: Vector2) -> void:
		var cloud_col: Color = Color(0.62, 0.62, 0.66, 0.95)
		var bump_r: float = GLYPH_SIZE * 0.22
		var y: float = center.y
		# Three slightly-overlapping bumps from left to right.
		draw_circle(Vector2(center.x - bump_r * 1.2, y), bump_r * 0.85, cloud_col)
		draw_circle(Vector2(center.x,              y - bump_r * 0.25), bump_r, cloud_col)
		draw_circle(Vector2(center.x + bump_r * 1.2, y), bump_r * 0.85, cloud_col)
		# Flat bottom — a rect to even out the silhouette.
		var bottom := Rect2(
			center.x - bump_r * 1.6, y,
			bump_r * 3.2, bump_r * 0.55
		)
		draw_rect(bottom, cloud_col)
		# Outline (lazy — just an arc over the bumps + the flat bottom).
		draw_line(Vector2(bottom.position.x, bottom.position.y + bottom.size.y),
				Vector2(bottom.position.x + bottom.size.x, bottom.position.y + bottom.size.y),
				Colors.INK, 1.0)

	static func kind_from_morale(morale: float) -> int:
		if morale >= 80.0: return Kind.INSPIRED
		if morale >= 60.0: return Kind.STEADY
		if morale >= 30.0: return Kind.TIRED
		return Kind.LOST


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

	# Проход 7 / Этап 3 (Внук, полировка облика): фон постера в плоскости левой
	# стены — параллелограмм со slope -TILE_D/TILE_W. Используется для всех era-
	# постеров (Pong, Invaders, Mario, DragonWarrior, Sega, Nintendo). Внутренний
	# контент остаётся axis-aligned (плейсхолдер-уровень), но контур + paper-фон
	# больше не торчат прямоугольником на iso-стене.
	# anchor — центр постера в screen-space.
	# w, h — axis-aligned «номинальные» ширина/высота (как у Rect2).
	# bg_color — цвет фона постера (paper / ink_2 / blue_tint / ...).
	func _draw_era_poster_iso_bg(anchor: Vector2, w: float, h: float, bg_color: Color) -> void:
		if parent_room == null:
			return
		var slope_y: float = -parent_room.TILE_D / parent_room.TILE_W
		var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
		var pts: PackedVector2Array = parent_room._iso_aligned_rect(left_anchor, w, h, slope_y)
		# Тень — сдвинутый параллелограмм.
		var sh_off: float = max(1.5, w * 0.04)
		var shadow_pts := PackedVector2Array()
		for p in pts:
			shadow_pts.append(p + Vector2(sh_off, sh_off))
		draw_colored_polygon(shadow_pts, Color(0, 0, 0, 0.30))
		# Фон постера.
		draw_colored_polygon(pts, bg_color)
		# Контур INK.
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, max(1.0, w * 0.04))

	# Проход «Заря / Антигравитация — Волна 1» (Senior-инженер, 2026-05-25): PNG-кэш
	# для era_dawn натюрморта. ResourceLoader.exists+load() через каждый _draw() ел
	# бы CPU — кэшируем Texture2D'ы один раз. Загрузка ленивая (при первом обращении).
	# Если файл не существует или загрузка не удалась — null (caller рисует процедурно).
	static var _png_cache: Dictionary = {}

	func _get_png(path: String) -> Texture2D:
		if _png_cache.has(path):
			return _png_cache[path] as Texture2D
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Texture2D:
				tex = res
		_png_cache[path] = tex
		return tex

	# Helper: рисует PNG по центру anchor с заданными w/h (центрирование +
	# proportional scale). Возвращает true если PNG нашёлся и нарисован, false —
	# если caller должен показать процедурный fallback.
	func _draw_centered_png(path: String, center: Vector2, w: float, h: float, mod: Color = Color.WHITE) -> bool:
		var tex: Texture2D = _get_png(path)
		if tex == null:
			return false
		var dest_rect := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		# draw_texture_rect масштабирует текстуру до dest_rect — для нашего use-case
		# (наложение поверх процедуры) точное соответствие границам важнее aspect.
		# При нужде можно перейти на _draw_centered_png_kar (keep aspect ratio).
		draw_texture_rect(tex, dest_rect, false, mod)
		return true

	func _draw() -> void:
		if parent_room == null:
			return
		# Проход 3 / Этап 3 (Внук): era-specific wash на стены — рисуется ПЕРВЫМ,
		# чтобы натюрморт столов и трофеи лежали поверх тонировки. Тонкая
		# тонировка поверх PAPER_3 walls (Этап 2 рисует базовый era_color через
		# _draw_walls(), мы дополняем характерным «настроением эпохи»).
		match era_id:
			"era_dawn":  _draw_dawn_wall_tint()
			"era_8bit":  _draw_8bit_wall_tint()
			"era_16bit": _draw_16bit_wall_tint()
		# Натюрморт на каждом столе. Индекс seat'а передаём — детерминированно
		# варьируем «вспомогательную мелочь» (один и тот же комплект, но трофеи
		# и атрибуты — на разных столах разные, чтобы 6 столов не были близнецами).
		# Проход 13 / C#9: era_dawn гараж — натюрморт только на занятых столах.
		var occupied_dawn: Array[Vector2] = []
		if era_id == "era_dawn":
			for ctrl in parent_room._avatars.values():
				if ctrl != null and is_instance_valid(ctrl as Node) and ctrl.has_meta("tile"):
					var t: Vector2 = ctrl.get_meta("tile")
					if not occupied_dawn.has(t):
						occupied_dawn.append(t)
		var seat_idx: int = 0
		for tile in StudioRoom.SEAT_POSITIONS:
			# era_dawn: пропускаем незанятые места.
			if era_id == "era_dawn" and not occupied_dawn.has(tile):
				seat_idx += 1
				continue
			var center: Vector2 = parent_room.iso_point(tile)
			match era_id:
				"era_dawn":  _draw_dawn_desk(center, seat_idx)
				"era_8bit":  _draw_8bit_desk(center, seat_idx)
				"era_16bit": _draw_16bit_desk(center, seat_idx)
				_:           _draw_dawn_desk(center, seat_idx)
			seat_idx += 1
		# Era-specific стенной декор и пол-props — поверх нейтрального декора Этапа 2.
		# Этап 2 рисует «STUDIO/GAME» постеры, окно, полку, kanban в коде самой
		# StudioRoom (Z-order: walls → wall_decor → corners → ...). Этот overlay
		# лежит ПОВЕРХ всего этого в children-цепочке — значит era-трофеи и доп-
		# постеры рисуются сверху и читаются как «эпоха пришла поверх обжитого офиса».
		match era_id:
			"era_dawn":
				_draw_dawn_wall_decor()
				_draw_dawn_floor_props()
				# Проход 13 / C#9: гараж-объекты — шкаф для дискет + паяльник на
				# незанятом столе. Рисуем поверх пол-пропсов для читаемости.
				_draw_dawn_garage_extras(occupied_dawn)
			"era_8bit":
				_draw_8bit_wall_decor()
				_draw_8bit_floor_props()
			"era_16bit":
				_draw_16bit_wall_decor()
				_draw_16bit_floor_props()

	# Эпоха «Заря» (1972-1982): телетайп с амбер-фосфором + перфокарты + бобинная
	# кассета + кружка + один из трофеев (Atari-картридж / паяльник) в зависимости
	# от seat_idx. Один общий комплект — узнаваемо, что эпоха одна на всех столах.
	# Проход 3 / Этап 3 (Внук): все pixel-сonstants — через _s(), масштабируется
	# вместе с iso-сценой. Старая версия 32×14 жёстко — тонула при scale 2.2.
	# Проход «Заря / Антигравитация — Волна 1» (Senior-инженер, 2026-05-25): если
	# доступен ассет desk_dawn_pc.png — рисуем его поверх центра стола (~80×80 в iso),
	# плюс chair_dawn.png рядом. Процедурный натюрморт остаётся как fallback.
	func _draw_dawn_desk(center: Vector2, seat_idx: int = 0) -> void:
		# --- PNG: desk_dawn_pc (полный стол с CRT) ---
		# desk_dawn_pc.png — комплектный стол из 1024×1024. Размер на сцене ~96×80
		# (footprint тайла + extension поверх "толщины" процедурного стола из
		# StudioRoom._draw_desks). Iso-смещение -8 вверх, чтобы центр PNG совпал с
		# центром столешницы. chair_dawn.png зарезервирован под отдельный декор-
		# объект (например, на пустом тайле углу комнаты), пока не используется
		# чтобы не дублировать «сиденье», уже подразумеваемое в PNG-столе.
		var desk_png_path: String = "res://assets/generated/office_dawn/desk_dawn_pc.png"
		var desk_anchor: Vector2 = center + Vector2(0, _s(-8.0))
		var desk_png_w: float = _s(96.0)
		var desk_png_h: float = _s(80.0)
		if _draw_centered_png(desk_png_path, desk_anchor, desk_png_w, desk_png_h):
			return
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
	# Проход «Заря / Антигравитация — Волна 1» (Senior-инженер, 2026-05-25): если
	# доступны poster_dawn_01.png/poster_dawn_02.png — рисуем их вместо процедурных
	# Pong/Invaders. Иначе fallback на процедурные.
	func _draw_dawn_left_wall_posters() -> void:
		var pr := parent_room
		# Pong-плакат: y=2.2 (между STUDIO y=1.2 и whiteboard y=3.0).
		var pong_anchor: Vector2 = pr.iso_point(Vector2(0.0, 2.2)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(50.0))
		if not _draw_centered_png("res://assets/generated/office_dawn/poster_dawn_01.png", pong_anchor, pr._s(30.0), pr._s(22.0)):
			_draw_dawn_pong_poster(pong_anchor, pr._s(30.0), pr._s(22.0))
		# Space Invaders плакат: y=3.9 (между whiteboard y=3.0 и GAME y=4.8).
		var si_anchor: Vector2 = pr.iso_point(Vector2(0.0, 3.9)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(56.0))
		if not _draw_centered_png("res://assets/generated/office_dawn/poster_dawn_02.png", si_anchor, pr._s(30.0), pr._s(36.0)):
			_draw_dawn_invaders_poster(si_anchor, pr._s(30.0), pr._s(36.0))

	# Pong-плакат: paper-фон, INK border, две вертикальные «ракетки» по краям +
	# маленький точечный «мяч» по центру. Узнаваемо за 1 секунду.
	# Проход 7 / Этап 3 (Внук, полировка): рамка + фон постера — параллелограмм по
	# плоскости левой стены, чтобы постер был «приклеен к стене». Внутренний
	# контент (ракетки/мяч) остаётся axis-aligned внутри bounding rect — приемлемый
	# компромисс на плейсхолдер-стадии (PO одобрил «не идеал, но не сломанный»).
	func _draw_dawn_pong_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.INK_2)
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
	# Проход 7 / Этап 3 (Внук, полировка): рамка iso-параллелограмм левой стены.
	func _draw_dawn_invaders_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.INK_2)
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
	# Проход «Заря / Антигравитация — Волна 1» (Senior-инженер, 2026-05-25): если
	# bookshelf_dawn.png доступен — рисуем его вместо процедурных трофеев. PNG уже
	# содержит и полку, и книги, и Atari-консоль (era-полное изображение).
	func _draw_dawn_right_wall_shelf_trophies() -> void:
		var pr := parent_room
		# Якорь полки — тот же что в _draw_wall_back_right_decor: tile x=6.5,
		# offset Y = -WALL_HEIGHT + _s(70).
		var shelf_anchor: Vector2 = pr.iso_point(Vector2(6.5, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(70.0))
		# PNG-замена: bookshelf_dawn.png ~56×42 (центр совпадает с shelf_anchor,
		# слегка приподнят, чтобы стоять «на полке» процедурной полки Этапа 2).
		if _draw_centered_png("res://assets/generated/office_dawn/bookshelf_dawn.png", shelf_anchor + Vector2(0, pr._s(-12.0)), pr._s(60.0), pr._s(44.0)):
			return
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
	# Проход «Заря / Антигравитация — Волна 1» (Senior-инженер, 2026-05-25): если
	# window_dawn.png доступен — рисуем его вместо процедурных гаражных штрихов.
	# PNG содержит финальное окно (стекло + рама + вид) — закрывает процедурное
	# окно из _draw_wall_window полностью.
	func _draw_dawn_right_wall_window_garage() -> void:
		var pr := parent_room
		# Якорь окна из _draw_wall_back_right_decor: tile x=3.0, offset Y =
		# -WALL_HEIGHT + _s(26).
		var win_anchor: Vector2 = pr.iso_point(Vector2(3.0, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(26.0))
		var w: float = pr._s(70.0)
		var h: float = pr._s(50.0)
		# PNG-замена: window_dawn.png 70×50 в той же позиции (поверх процедурного окна).
		if _draw_centered_png("res://assets/generated/office_dawn/window_dawn.png", win_anchor, w, h):
			return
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

	# Проход 13 / C#9: гараж-объекты era_dawn — шкаф для дискет у левой стены
	# + паяльник на незанятом столе (если есть пустое место). occupied_dawn —
	# список Vector2 занятых тайлов (от _avatars).
	func _draw_dawn_garage_extras(occupied_dawn: Array[Vector2]) -> void:
		var pr := parent_room
		if pr == null:
			return
		# --- Шкаф для дискет / магнитных лент — у задней левой стены ---
		# Позиция: между tile (0, 0) и tile (0, 1) у стены — iso_point(0.2, 0.4).
		var cabinet_center: Vector2 = pr.iso_point(Vector2(0.4, 0.5)) + Vector2(pr._s(4.0), -pr._s(20.0))
		_draw_dawn_floppy_cabinet(cabinet_center)
		# --- Паяльник на незанятом тайле (если есть) ---
		# Ищем первый свободный seat в SEAT_POSITIONS.
		for tile in StudioRoom.SEAT_POSITIONS:
			if occupied_dawn.has(tile):
				continue
			# Рисуем паяльник в центре этого тайла как «рабочее место гаражного инженера».
			var iron_center: Vector2 = pr.iso_point(tile) + Vector2(pr._s(-6.0), pr._s(-8.0))
			_draw_dawn_soldering_station(iron_center)
			break  # только один незанятый тайл

	# Шкаф для дискет/магнитных лент: вертикальный прямоугольник с выдвижными ящиками.
	func _draw_dawn_floppy_cabinet(center: Vector2) -> void:
		var pr := parent_room
		var cw: float = pr._s(18.0)
		var ch: float = pr._s(28.0)
		var rect := Rect2(center.x - cw * 0.5, center.y - ch, cw, ch)
		# Тень.
		draw_rect(Rect2(rect.position + Vector2(2, 2), rect.size), Color(0, 0, 0, 0.22), true)
		# Корпус — тёмный металлик.
		draw_rect(rect, Colors.INK_SOFT.darkened(0.20), true)
		draw_rect(rect, Colors.INK, false, max(0.8, pr._s(0.8)))
		# 4 «ящика» с ручками — горизонтальные полосы.
		var drawer_h: float = ch / 5.0
		for d in 4:
			var dy: float = rect.position.y + pr._s(2.0) + float(d) * (drawer_h + pr._s(0.5))
			var drw_rect := Rect2(rect.position.x + pr._s(1.0), dy, cw - pr._s(2.0), drawer_h * 0.85)
			draw_rect(drw_rect, Colors.INK_SOFT.darkened(0.08), true)
			draw_rect(drw_rect, Colors.INK, false, max(0.5, pr._s(0.5)))
			# Ручка — маленькая горизонтальная полоска по центру ящика.
			var handle_cx: float = drw_rect.position.x + drw_rect.size.x * 0.5
			var handle_y: float = drw_rect.position.y + drw_rect.size.y * 0.5
			draw_line(
				Vector2(handle_cx - pr._s(3.0), handle_y),
				Vector2(handle_cx + pr._s(3.0), handle_y),
				Colors.MUSTARD_2, max(1.0, pr._s(1.2))
			)
		# Верхняя полка — стопка дискет 5.25".
		var shelf_top: float = rect.position.y - pr._s(1.0)
		for k in 3:
			var floppy_rect := Rect2(
				rect.position.x + pr._s(1.0) + float(k) * pr._s(0.6),
				shelf_top - pr._s(3.0) - float(k) * pr._s(0.8),
				cw - pr._s(2.0),
				pr._s(3.0)
			)
			draw_rect(floppy_rect, Colors.PAPER_3.darkened(0.08), true)
			draw_rect(floppy_rect, Colors.INK_SOFT, false, max(0.4, pr._s(0.4)))
		# Лейбл — «FLOPPY» в виде тонкого прямоугольника-нашивки.
		draw_rect(
			Rect2(rect.position.x + pr._s(2.0), rect.position.y + pr._s(1.0), cw - pr._s(4.0), pr._s(3.5)),
			Colors.MUSTARD_TINT, true
		)

	# Паяльник-станция на незанятом тайле: ручка + жало + подставка + дымок.
	func _draw_dawn_soldering_station(center: Vector2) -> void:
		var pr := parent_room
		# Подставка — горизонтальный прямоугольник.
		var base_rect := Rect2(center.x - pr._s(10.0), center.y, pr._s(20.0), pr._s(4.0))
		draw_rect(base_rect, Colors.INK_SOFT.darkened(0.20), true)
		draw_rect(base_rect, Colors.INK, false, max(0.6, pr._s(0.6)))
		# Губка для очистки — зелёный кружок справа на подставке.
		draw_circle(
			Vector2(base_rect.end.x - pr._s(4.0), base_rect.position.y + pr._s(2.0)),
			max(1.5, pr._s(2.0)), Colors.LIME_2.darkened(0.30)
		)
		# Паяльник — ручка.
		var handle_start: Vector2 = center + Vector2(-pr._s(6.0), -pr._s(2.0))
		var handle_end: Vector2 = handle_start + Vector2(pr._s(11.0), pr._s(0.0))
		draw_line(handle_start, handle_end, Colors.MUSTARD_2.lerp(Colors.INK, 0.25), max(2.0, pr._s(2.5)))
		# Жало — тонкая линия, конец раскалён оранжевым.
		var tip_start: Vector2 = handle_end
		var tip_end: Vector2 = tip_start + Vector2(pr._s(7.0), -pr._s(1.5))
		draw_line(tip_start, tip_end, Colors.INK_SOFT, max(1.0, pr._s(1.2)))
		draw_circle(tip_end, max(0.8, pr._s(1.2)), Colors.ORANGE)
		# Дымок — 2 маленькие изогнутые линии над жалом.
		var smoke_base: Vector2 = tip_end + Vector2(0, -pr._s(3.0))
		draw_line(smoke_base, smoke_base + Vector2(-pr._s(1.5), -pr._s(5.0)), Colors.INK_SOFT.lerp(Colors.PAPER_2, 0.5), max(0.6, pr._s(0.8)))
		draw_line(smoke_base + Vector2(pr._s(2.0), -pr._s(1.0)), smoke_base + Vector2(pr._s(1.0), -pr._s(6.0)), Colors.INK_SOFT.lerp(Colors.PAPER_2, 0.5), max(0.6, pr._s(0.8)))

	# =========================================================================
	# Эпоха «8-бит» (1983-1988): «Второе пришествие из коробки». Восстание после
	# Краха 1983, водопроводчик-талисман, «знак качества» РСН, картриджи вместо
	# перфокарт. Дух: «возрождение и вера» — индустрия не мода, а навсегда.
	# Палитра — золото 8-bit (MUSTARD) + спрайтовый MAGENTA/BLUE/LIME (NES paletka).
	# =========================================================================

	# CRT-телевизор с **цветным 8-bit спрайтом** + NES-pad (плоский прямоугольник) +
	# картриджи. На отдельных столах — водопроводчик-фигурка (seat_idx=2) и «знак
	# качества» (seat_idx=4) как трофеи.
	# Проход 3 / Этап 3 (Внук): все pixel-сonstants через parent_room._s() —
	# натюрморт масштабируется с iso-сценой (как в _draw_dawn_desk).
	func _draw_8bit_desk(center: Vector2, seat_idx: int = 0) -> void:
		# --- Главное: цветной CRT-телевизор (NES-эстетика: бежевый корпус с
		# pixelated цветным экраном) ---
		var tv_anchor: Vector2 = center + Vector2(0, _s(-10.0))
		var tv_w: float = _s(32.0)
		var tv_h: float = _s(18.0)
		# Корпус — светло-серый «пластик» 80-х, чуть тёмнее по нижнему краю.
		var tv_pts := PackedVector2Array([
			tv_anchor + Vector2(-tv_w * 0.5, -tv_h * 0.5),
			tv_anchor + Vector2(tv_w * 0.5, -tv_h * 0.5),
			tv_anchor + Vector2(tv_w * 0.5, tv_h * 0.5),
			tv_anchor + Vector2(-tv_w * 0.5, tv_h * 0.5),
		])
		draw_colored_polygon(tv_pts, Colors.PAPER_3.lerp(Colors.INK_FAINT, 0.20))
		draw_polyline(PackedVector2Array([tv_pts[0], tv_pts[1], tv_pts[2], tv_pts[3], tv_pts[0]]), Colors.INK, max(1.0, _s(1.2)))
		# Тёмная полоска внизу корпуса — «решётка динамика».
		var grille := Rect2(tv_anchor.x - tv_w * 0.45, tv_anchor.y + tv_h * 0.30, tv_w * 0.90, _s(2.0))
		draw_rect(grille, Colors.INK_SOFT, true)
		# Экран — больше чем у Зари, рамка тоньше; цветная картинка (НЕ амбер-фосфор).
		var screen_rect := Rect2(
			tv_anchor.x - tv_w * 0.40,
			tv_anchor.y - tv_h * 0.40,
			tv_w * 0.80,
			tv_h * 0.55,
		)
		draw_rect(screen_rect, Colors.INK_2, true)
		# 8-bit «спрайт»: пиксельный паттерн на чёрном фоне. По seat_idx — разные
		# узнаваемые сцены, чтобы 6 столов не были близнецами.
		_draw_8bit_screen_sprite(screen_rect, seat_idx)
		# --- NES-pad: плоский горизонтальный прямоугольник перед TV ---
		# Характерные пропорции NES controller — длинный плоский 2:1, тёмно-серый,
		# 4 круглых кнопки + D-pad крестом.
		var pad_anchor: Vector2 = center + Vector2(0, _s(6.0))
		var pad_w: float = _s(20.0)
		var pad_h: float = _s(6.0)
		var pad_rect := Rect2(pad_anchor.x - pad_w * 0.5, pad_anchor.y - pad_h * 0.5, pad_w, pad_h)
		draw_rect(pad_rect, Colors.INK_SOFT.darkened(0.25), true)
		draw_rect(pad_rect, Colors.INK, false, max(0.6, _s(0.6)))
		# D-pad — крест из 4 микро-rect'ов слева.
		var dpad_c: Vector2 = pad_anchor + Vector2(-pad_w * 0.30, 0)
		var dp_s: float = max(1.0, _s(1.3))
		draw_rect(Rect2(dpad_c.x - dp_s * 1.5, dpad_c.y - dp_s * 0.5, dp_s * 3.0, dp_s), Colors.INK_2, true)
		draw_rect(Rect2(dpad_c.x - dp_s * 0.5, dpad_c.y - dp_s * 1.5, dp_s, dp_s * 3.0), Colors.INK_2, true)
		# Select/Start — 2 тонкие чёрточки по центру.
		draw_rect(Rect2(pad_anchor.x - _s(2.5), pad_anchor.y - _s(0.5), _s(2.0), _s(1.0)), Colors.PAPER_4, true)
		draw_rect(Rect2(pad_anchor.x + _s(0.5), pad_anchor.y - _s(0.5), _s(2.0), _s(1.0)), Colors.PAPER_4, true)
		# A/B — 2 круглые красные кнопки справа.
		draw_circle(pad_anchor + Vector2(pad_w * 0.22, 0), max(0.8, _s(1.2)), Colors.MAGENTA_2)
		draw_circle(pad_anchor + Vector2(pad_w * 0.36, 0), max(0.8, _s(1.2)), Colors.MAGENTA_2)
		# --- Картриджи возле стола (стопка 3 шт в левом-заднем углу) ---
		# Характерный NES-картридж: серый прямоугольник с цветным label сверху.
		var cart_anchor: Vector2 = center + Vector2(_s(-22.0), _s(-10.0))
		var cart_colors: Array[Color] = [Colors.MAGENTA, Colors.BLUE, Colors.LIME_2]
		for k in 3:
			var off: Vector2 = Vector2(float(k) * _s(0.7), float(k) * _s(-0.6))
			var crect := Rect2(cart_anchor + off, Vector2(_s(11.0), _s(5.0)))
			# Тело картриджа.
			draw_rect(crect, Colors.INK_FAINT.darkened(0.05), true)
			draw_rect(crect, Colors.INK, false, max(0.4, _s(0.5)))
			# Label-полоска на верхней половине.
			draw_rect(Rect2(crect.position.x + _s(1.0), crect.position.y + _s(0.6), crect.size.x - _s(2.0), _s(1.5)), cart_colors[k], true)
		# --- Стакан газировки на дальнем-правом углу стола (90-е ещё не наступили,
		# но cola-эстетика уже в офисах) ---
		var cup_center: Vector2 = center + Vector2(tv_w * 0.40, _s(2.0))
		var cup_w: float = _s(5.0)
		var cup_h: float = _s(8.0)
		var cup_rect := Rect2(cup_center.x - cup_w * 0.5, cup_center.y - cup_h * 0.5, cup_w, cup_h)
		draw_rect(cup_rect, Colors.PAPER_2, true)
		draw_rect(cup_rect, Colors.INK, false, max(0.5, _s(0.5)))
		# «Соломинка» — диагональная тонкая чёрточка.
		draw_line(cup_rect.position + Vector2(_s(1.0), _s(-1.0)), cup_rect.position + Vector2(_s(3.0), _s(-4.0)), Colors.INK, max(0.6, _s(0.6)))
		# --- Водопроводчик-фигурка (seat_idx=2) — трофей икона эпохи ---
		# Микро-силуэт: красная шапка + усы + синий комбинезон. Узнаваемо за 1 сек.
		if seat_idx == 2:
			var mario_anchor: Vector2 = center + Vector2(_s(-16.0), _s(6.0))
			var m_s: float = _s(1.6)  # «pixel size»
			# Шапка (3×1 пикселя).
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y, m_s * 3.0, m_s), Colors.MAGENTA_2, true)
			# Лицо (3×1, paper-tone).
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y + m_s, m_s * 3.0, m_s), Colors.MUSTARD_TINT, true)
			# Усы (3×1, тёмные).
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y + m_s * 2.0, m_s * 3.0, m_s * 0.5), Colors.INK, true)
			# Комбинезон (3×2, синий).
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y + m_s * 2.5, m_s * 3.0, m_s * 2.0), Colors.BLUE_2, true)
			# 2 точки-пуговицы (mustard).
			draw_rect(Rect2(mario_anchor.x + m_s * 0.4, mario_anchor.y + m_s * 3.0, m_s * 0.5, m_s * 0.5), Colors.MUSTARD, true)
			draw_rect(Rect2(mario_anchor.x + m_s * 2.1, mario_anchor.y + m_s * 3.0, m_s * 0.5, m_s * 0.5), Colors.MUSTARD, true)
			# Контур.
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y, m_s * 3.0, m_s * 4.5), Colors.INK, false, max(0.4, _s(0.4)))
		# --- «Знак качества» (seat_idx=4) — золотистая печать-кружок с буквой ---
		# Это знак-проверка РСН: золотая чеканка-кружок с микро-узором. После Краха
		# 1983 — гарантия что картридж лицензированный (отсылка лора).
		if seat_idx == 4:
			var seal_anchor: Vector2 = center + Vector2(_s(-12.0), _s(8.0))
			var seal_r: float = max(2.5, _s(4.0))
			# Внешний круг — золото.
			draw_circle(seal_anchor, seal_r, Colors.MUSTARD)
			draw_arc(seal_anchor, seal_r, 0, TAU, 24, Colors.MUSTARD_2, max(0.6, _s(0.8)), true)
			# Внутренний кружок — темнее.
			draw_circle(seal_anchor, seal_r * 0.65, Colors.MUSTARD_2)
			# «Звезда»/печать-крестик — 4 микро-линии.
			draw_line(seal_anchor + Vector2(-seal_r * 0.5, 0), seal_anchor + Vector2(seal_r * 0.5, 0), Colors.INK_2, max(0.5, _s(0.7)))
			draw_line(seal_anchor + Vector2(0, -seal_r * 0.5), seal_anchor + Vector2(0, seal_r * 0.5), Colors.INK_2, max(0.5, _s(0.7)))

	# Рисует пиксельный 8-bit «спрайт» внутри screen_rect (CRT-экран на столе).
	# По seat_idx — разные мини-сцены: водопроводчик-силуэт, dragon-warrior,
	# космо-корабль, pixel-герой, sprite-кирпич, dragon-flame. Это «игра идёт
	# на телевизоре» — не статичный паттерн, а узнаваемый кусок 8-bit графики.
	func _draw_8bit_screen_sprite(rect: Rect2, seat_idx: int) -> void:
		# 8×6 grid пиксельных «cell'ов» внутри экрана.
		var cols: int = 8
		var rows: int = 6
		var cell_w: float = rect.size.x / float(cols)
		var cell_h: float = rect.size.y / float(rows)
		# 6 паттернов по seat_idx (мод 6 — циклически).
		# 0 = водопроводчик (M-силуэт), 1 = dragon-warrior фигура, 2 = space invader,
		# 3 = brick row + герой, 4 = sprite-mushroom, 5 = pixel hero face.
		var patterns: Array = [
			# 0 — Mario-style: шапка+тело+ноги.
			[[0,0,0,1,1,0,0,0],
			 [0,0,1,1,1,1,0,0],
			 [0,0,2,2,3,2,0,0],
			 [0,0,1,4,1,4,0,0],
			 [0,1,1,1,1,1,1,0],
			 [0,0,5,5,5,5,0,0]],
			# 1 — Dragon Warrior knight: шлем+щит.
			[[0,0,0,4,4,0,0,0],
			 [0,0,2,2,2,2,0,0],
			 [0,2,2,3,3,2,2,0],
			 [0,2,2,2,2,2,2,0],
			 [0,0,2,5,5,2,0,0],
			 [0,0,2,5,5,2,0,0]],
			# 2 — Space Invader (8-bit cousin Зари, но цветной).
			[[0,0,3,0,0,3,0,0],
			 [0,0,0,3,3,0,0,0],
			 [0,3,3,3,3,3,3,0],
			 [3,3,0,3,3,0,3,3],
			 [3,3,3,3,3,3,3,3],
			 [0,3,0,0,0,0,3,0]],
			# 3 — Brick row + hero head: нижний ряд кирпич, выше фигура.
			[[0,0,0,4,4,0,0,0],
			 [0,0,4,4,4,4,0,0],
			 [0,0,1,3,1,3,0,0],
			 [0,0,1,1,1,1,0,0],
			 [5,5,5,5,5,5,5,5],
			 [5,5,5,5,5,5,5,5]],
			# 4 — Mushroom (грибок-power-up).
			[[0,0,4,4,4,4,0,0],
			 [0,3,3,3,3,3,3,0],
			 [3,3,3,2,2,3,3,3],
			 [3,2,2,3,3,2,2,3],
			 [0,2,2,2,2,2,2,0],
			 [0,0,2,2,2,2,0,0]],
			# 5 — Pixel hero face: шлем+глаза.
			[[0,0,4,4,4,4,0,0],
			 [0,4,4,4,4,4,4,0],
			 [0,2,3,2,2,3,2,0],
			 [0,2,2,2,2,2,2,0],
			 [0,0,2,1,1,2,0,0],
			 [0,0,2,2,2,2,0,0]],
		]
		# Цветовая палитра 8-bit (5 цветов + 0=прозрачный):
		# 1 = MUSTARD (шапка/золото), 2 = BLUE_2 (тело/комбинезон), 3 = MAGENTA_2 (
		# деталь/враг), 4 = LIME (грибок), 5 = ORANGE_2 (кирпич/пол).
		var palette: Array[Color] = [
			Color.TRANSPARENT,         # 0 — прозрачный (чёрный фон уже нарисован)
			Colors.MUSTARD,            # 1
			Colors.BLUE_2,             # 2
			Colors.MAGENTA_2,          # 3
			Colors.LIME,               # 4
			Colors.ORANGE_2,           # 5
		]
		var p_idx: int = seat_idx % patterns.size()
		var pattern: Array = patterns[p_idx]
		for row in pattern.size():
			var row_arr: Array = pattern[row] as Array
			for col in row_arr.size():
				var pi: int = int(row_arr[col])
				if pi <= 0:
					continue
				var px: float = rect.position.x + float(col) * cell_w
				var py: float = rect.position.y + float(row) * cell_h
				draw_rect(Rect2(px, py, cell_w, cell_h), palette[pi], true)

	# 8-bit wall tint: тёплый mustard-зелёный wash 10% поверх стен.
	# Стены передают «знак качества» — golden hour индустрии после Краха 1983.
	func _draw_8bit_wall_tint() -> void:
		var pr := parent_room
		if pr == null:
			return
		var tint: Color = Colors.MUSTARD.lerp(Colors.LIME_TINT, 0.30)
		tint.a = 0.12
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

	# 8-bit стенной декор — поверх нейтральных STUDIO/GAME постеров и Этапа 2:
	# на левой стене — постеры с pixel-водопроводчиком и dragon-warrior иконой
	# (sprite-art с лицами, не точки). На правой полке — NES-консоль, кассеты,
	# журнал Famitsu. В окне — многоэтажный двор + седан 80-х. На kanban —
	# пиксельные стикеры с 8-bit символами.
	func _draw_8bit_wall_decor() -> void:
		var pr := parent_room
		if pr == null:
			return
		_draw_8bit_left_wall_posters()
		_draw_8bit_right_wall_shelf_trophies()
		_draw_8bit_right_wall_window_yard()
		_draw_8bit_right_wall_kanban_pixels()

	# Левая стена: 2 постера в 8-bit стиле — водопроводчик-силуэт и dragon-warrior.
	# Лежат между нейтральными STUDIO/GAME постерами Этапа 2, узнаваемо за 1 сек.
	func _draw_8bit_left_wall_posters() -> void:
		var pr := parent_room
		# Водопроводчик-постер: y=2.2.
		var mario_anchor: Vector2 = pr.iso_point(Vector2(0.0, 2.2)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(50.0))
		_draw_8bit_mario_poster(mario_anchor, pr._s(30.0), pr._s(38.0))
		# Dragon-warrior постер: y=3.9.
		var dw_anchor: Vector2 = pr.iso_point(Vector2(0.0, 3.9)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(56.0))
		_draw_8bit_dragonwarrior_poster(dw_anchor, pr._s(30.0), pr._s(36.0))

	# Водопроводчик-постер: paper-фон, INK border, крупный pixel-mario (8×10 grid).
	# Проход 7 / Этап 3 (Внук, полировка): рамка iso-параллелограмм левой стены.
	func _draw_8bit_mario_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.BLUE_TINT)
		# Pixel-герой по центру. 8 ячеек ширины × 10 в высоту.
		var pad: float = w * 0.10
		var pcell: float = (w - pad * 2.0) / 8.0
		var px0: float = rect.position.x + pad
		var py0: float = rect.position.y + h * 0.20
		# Big-pixel pattern водопроводчика.
		var pattern: Array = [
			[0,0,1,1,1,1,0,0],
			[0,1,1,1,1,1,1,0],
			[0,2,2,3,3,2,0,0],
			[0,2,3,2,3,3,0,0],
			[0,2,2,3,3,3,3,0],
			[0,0,2,2,2,2,0,0],
			[0,4,4,2,2,4,4,0],
			[4,4,4,2,2,4,4,4],
			[5,5,2,0,0,2,5,5],
			[0,5,5,0,0,5,5,0],
		]
		var palette: Array[Color] = [
			Color.TRANSPARENT,
			Colors.MAGENTA_2,    # 1 — шапка
			Colors.MUSTARD_TINT, # 2 — кожа
			Colors.INK,          # 3 — глаза/усы
			Colors.BLUE_2,       # 4 — комбинезон
			Colors.MAGENTA,      # 5 — обувь
		]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				draw_rect(Rect2(px0 + float(col) * pcell, py0 + float(row) * pcell, pcell, pcell), palette[pi], true)
		# Низ — нижняя кирпичная полоса (ORANGE_2 микро-rect'ы).
		var brick_y: float = rect.end.y - h * 0.10
		for k in 6:
			var bx: float = rect.position.x + pad + float(k) * pcell
			draw_rect(Rect2(bx, brick_y, pcell - max(0.4, w * 0.005), pcell * 0.6), Colors.ORANGE_2, true)

	# Dragon-warrior постер: paper-фон + крупный pixel-knight + меч-молния.
	# Проход 7 / Этап 3 (Внук, полировка): рамка iso-параллелограмм левой стены.
	func _draw_8bit_dragonwarrior_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.VIOLET.lerp(Colors.INK_2, 0.45))
		# Pixel-knight в шлеме (8×8 grid).
		var pad: float = w * 0.10
		var pcell: float = (w - pad * 2.0) / 8.0
		var px0: float = rect.position.x + pad
		var py0: float = rect.position.y + h * 0.20
		var pattern: Array = [
			[0,0,1,1,1,1,0,0],
			[0,1,1,2,2,1,1,0],
			[1,1,3,1,1,3,1,1],
			[1,1,1,4,4,1,1,1],
			[0,5,5,5,5,5,5,0],
			[0,5,5,1,1,5,5,0],
			[0,0,5,1,1,5,0,0],
			[0,0,2,0,0,2,0,0],
		]
		var palette: Array[Color] = [
			Color.TRANSPARENT,
			Colors.MUSTARD,       # 1 — золотая броня
			Colors.MAGENTA_2,     # 2 — плюмаж
			Colors.INK_2,         # 3 — щель шлема
			Colors.LIME_2,        # 4 — глаза
			Colors.BLUE_2,        # 5 — плащ
		]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				draw_rect(Rect2(px0 + float(col) * pcell, py0 + float(row) * pcell, pcell, pcell), palette[pi], true)
		# Меч-молния справа от рыцаря — тонкая жёлтая диагональ.
		var sw_start: Vector2 = rect.position + Vector2(w * 0.78, h * 0.35)
		var sw_end: Vector2 = rect.position + Vector2(w * 0.92, h * 0.85)
		draw_line(sw_start, sw_end, Colors.MUSTARD, max(1.0, w * 0.03))
		# Title-полоска внизу — золотой sticker.
		var title_h: float = h * 0.10
		draw_rect(Rect2(rect.position.x + w * 0.10, rect.end.y - title_h * 1.4, w * 0.80, title_h), Colors.MUSTARD, true)
		draw_rect(Rect2(rect.position.x + w * 0.10, rect.end.y - title_h * 1.4, w * 0.80, title_h), Colors.INK, false, max(0.5, w * 0.012))

	# Полка эпохи 8-бит: NES-консоль (вместо Atari), пачка кассет с pixel-sprites,
	# журнал Famitsu (вместо Byte). Лежит поверх 5 нейтральных корешков Этапа 2.
	func _draw_8bit_right_wall_shelf_trophies() -> void:
		var pr := parent_room
		var shelf_anchor: Vector2 = pr.iso_point(Vector2(6.5, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(70.0))
		# Слева — журнал Famitsu (MAGENTA обложка с буквой "F").
		var fami_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-22.0), pr._s(-10.0))
		var fami_rect := Rect2(fami_anchor.x, fami_anchor.y, pr._s(8.0), pr._s(11.0))
		draw_rect(fami_rect, Colors.MAGENTA, true)
		draw_rect(fami_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		# Буква F — горизонтальный + 2 коротких.
		draw_rect(Rect2(fami_rect.position.x + pr._s(1.5), fami_rect.position.y + pr._s(1.8), pr._s(5.0), max(0.5, pr._s(0.8))), Colors.PAPER_2, true)
		draw_rect(Rect2(fami_rect.position.x + pr._s(1.5), fami_rect.position.y + pr._s(4.0), pr._s(3.5), max(0.5, pr._s(0.7))), Colors.PAPER_2, true)
		draw_rect(Rect2(fami_rect.position.x + pr._s(1.5), fami_rect.position.y + pr._s(1.8), max(0.5, pr._s(0.8)), pr._s(8.0)), Colors.PAPER_2, true)
		# Центр — стопка картриджных кассет с pixel-sprites (3 шт, разные labels).
		var deck_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-2.0), pr._s(-7.0))
		var cart_labels: Array[Color] = [Colors.MAGENTA_2, Colors.LIME_2, Colors.BLUE_2]
		for d in 3:
			var off: Vector2 = Vector2(float(d) * pr._s(0.6), float(d) * pr._s(-0.5))
			var crect := Rect2(deck_anchor + off, Vector2(pr._s(11.0), pr._s(6.0)))
			draw_rect(crect, Colors.INK_FAINT.darkened(0.05), true)
			draw_rect(crect, Colors.INK, false, max(0.4, pr._s(0.5)))
			# Label с микро-pixel-узором.
			var lrect := Rect2(crect.position.x + pr._s(1.0), crect.position.y + pr._s(0.5), crect.size.x - pr._s(2.0), pr._s(2.0))
			draw_rect(lrect, cart_labels[d], true)
			# 2 микро-«пикселя» внутри label (намёк на sprite).
			draw_rect(Rect2(lrect.position.x + pr._s(1.5), lrect.position.y + pr._s(0.5), max(0.4, pr._s(0.7)), max(0.4, pr._s(0.7))), Colors.PAPER_2, true)
			draw_rect(Rect2(lrect.position.x + pr._s(4.0), lrect.position.y + pr._s(0.5), max(0.4, pr._s(0.7)), max(0.4, pr._s(0.7))), Colors.PAPER_2, true)
		# Справа — NES-консоль (плоская, серая, фронтальный лоток для картриджа).
		# Силуэт: горизонтальный прямоугольник с углублённым лотком — спереди.
		var nes_anchor: Vector2 = shelf_anchor + Vector2(pr._s(18.0), pr._s(-8.0))
		var nes_rect := Rect2(nes_anchor.x, nes_anchor.y, pr._s(14.0), pr._s(8.0))
		# Корпус — светло-серый.
		draw_rect(nes_rect, Colors.PAPER_3.lerp(Colors.INK_FAINT, 0.10), true)
		draw_rect(nes_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		# Лоток картриджа — углубление в верхней половине.
		var tray := Rect2(nes_rect.position.x + pr._s(1.0), nes_rect.position.y + pr._s(1.0), nes_rect.size.x - pr._s(2.0), pr._s(3.0))
		draw_rect(tray, Colors.INK_SOFT, true)
		draw_rect(tray, Colors.INK, false, max(0.4, pr._s(0.4)))
		# 2 кнопки спереди (Power/Reset).
		draw_rect(Rect2(nes_rect.position.x + pr._s(2.0), nes_rect.end.y - pr._s(2.5), pr._s(1.5), pr._s(1.0)), Colors.MAGENTA_2, true)
		draw_rect(Rect2(nes_rect.position.x + pr._s(4.5), nes_rect.end.y - pr._s(2.5), pr._s(1.5), pr._s(1.0)), Colors.INK_SOFT.darkened(0.2), true)
		# Маленький LED-индикатор (красный).
		draw_circle(Vector2(nes_rect.position.x + pr._s(9.0), nes_rect.end.y - pr._s(2.0)), max(0.5, pr._s(0.6)), Colors.MAGENTA)

	# Окно эпохи 8-бит: вместо гаражного двора — вид на **многоэтажный двор**
	# (силуэты домов вдалеке) + припаркованный седан 80-х в нижней части стекла.
	func _draw_8bit_right_wall_window_yard() -> void:
		var pr := parent_room
		var win_anchor: Vector2 = pr.iso_point(Vector2(3.0, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(26.0))
		var w: float = pr._s(70.0)
		var h: float = pr._s(50.0)
		var rect := Rect2(win_anchor.x - w * 0.5, win_anchor.y - h * 0.5, w, h)
		# --- Небо позади зданий — закатно-розоватое (80-е mall sunset). Рисуем
		# ПЕРВЫМ, чтобы здания лежали поверх него.
		var sky_rect := Rect2(rect.position.x, rect.position.y, rect.size.x, h * 0.78)
		draw_rect(sky_rect, Colors.MAGENTA_TINT.lerp(Colors.BLUE_TINT, 0.40), true)
		# --- Многоэтажный двор: 4 силуэта разных высот, лежат над землёй (h*0.78) ---
		var bld_colors: Array[Color] = [
			Colors.INK.lerp(Colors.BLUE_2, 0.50),
			Colors.INK.lerp(Colors.VIOLET, 0.35),
			Colors.INK.lerp(Colors.MUSTARD_2, 0.25),
			Colors.INK.lerp(Colors.BLUE_2, 0.30),
		]
		var bld_xs: Array[float] = [w * 0.05, w * 0.25, w * 0.46, w * 0.68]
		var bld_widths: Array[float] = [w * 0.18, w * 0.20, w * 0.20, w * 0.24]
		var bld_heights: Array[float] = [h * 0.38, h * 0.55, h * 0.45, h * 0.62]
		for b in 4:
			var bx: float = rect.position.x + bld_xs[b]
			var by: float = rect.position.y + h * 0.78 - bld_heights[b]
			var bw: float = bld_widths[b]
			var bh: float = bld_heights[b]
			draw_rect(Rect2(bx, by, bw, bh), bld_colors[b], true)
			# Окошки многоэтажки — сетка мелких mustard квадратиков (свет).
			var rows: int = max(2, int(bh / pr._s(6.0)))
			var cols: int = max(2, int(bw / pr._s(5.0)))
			for r in rows:
				for cc in cols:
					if (r * cols + cc) % 3 != 0:  # ~33% окон светятся
						continue
					var wx: float = bx + pr._s(1.0) + float(cc) * pr._s(4.5)
					var wy: float = by + pr._s(2.0) + float(r) * pr._s(5.0)
					if wx + pr._s(1.8) > bx + bw or wy + pr._s(1.6) > by + bh - pr._s(1.0):
						continue
					draw_rect(Rect2(wx, wy, pr._s(1.8), pr._s(1.6)), Colors.MUSTARD_TINT, true)
		# --- Седан 80-х внизу окна (тёмный силуэт у нижнего края) ---
		var car_w: float = w * 0.44
		var car_h: float = h * 0.14
		var car_x: float = rect.position.x + w * 0.18
		var car_y: float = rect.position.y + h * 0.78
		var car_body := Rect2(car_x, car_y, car_w, car_h * 0.70)
		# Низкий «boxy» силуэт характерных седанов 80-х (Cadillac Brougham тип).
		draw_rect(car_body, Colors.INK.lerp(Colors.VIOLET_2, 0.25), true)
		# Крыша — узкая полоса вверху.
		var roof_w: float = car_w * 0.68
		var roof_x: float = car_x + (car_w - roof_w) * 0.5
		draw_rect(Rect2(roof_x, car_y - car_h * 0.40, roof_w, car_h * 0.45), Colors.INK.lerp(Colors.VIOLET_2, 0.25), true)
		# 3 окна — 3 синеватых rect'а в крыше.
		var wh: float = car_h * 0.30
		var ww: float = roof_w * 0.28
		for i in 3:
			draw_rect(Rect2(roof_x + roof_w * (0.05 + 0.32 * float(i)), car_y - car_h * 0.30, ww, wh), Colors.BLUE_TINT.darkened(0.30), true)
		# Колёса.
		var wheel_r: float = car_h * 0.30
		draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h * 0.78), wheel_r, Colors.INK)
		draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h * 0.78), wheel_r, Colors.INK)
		# «Колпаки» — chrome точки.
		draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h * 0.78), wheel_r * 0.40, Colors.PAPER_3)
		draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h * 0.78), wheel_r * 0.40, Colors.PAPER_3)
		# Рама окна — крест.
		var fr_pad: float = max(3.0, w * 0.045)
		var frame := Rect2(rect.position - Vector2(fr_pad, fr_pad), rect.size + Vector2(fr_pad * 2, fr_pad * 2))
		draw_rect(frame, Colors.INK_SOFT, false, max(1.0, pr._s(1.2)))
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
		draw_rect(rect, Colors.INK, false, max(1.5, w * 0.025))

	# Kanban эпохи 8-бит — поверх 6 нейтральных стикеров Этапа 2: pixel-art
	# 8-bit символы (mushroom, brick, coin) полу-прозрачные.
	func _draw_8bit_right_wall_kanban_pixels() -> void:
		var pr := parent_room
		var kb_anchor: Vector2 = pr.iso_point(Vector2(9.4, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(110.0))
		var w: float = pr._s(48.0)
		var h: float = pr._s(36.0)
		var rect := Rect2(kb_anchor.x - w * 0.5, kb_anchor.y - h * 0.5, w, h)
		# Сетка пикселей 12×9. Паттерн: грибок-power-up по центру.
		var cell_w: float = w / 12.0
		var cell_h: float = h / 9.0
		# 2 цвета — золото (MUSTARD) и magenta — узнаваемый дуэт NES.
		# alpha 0.55 — раньше 0.22 терялся поверх плотных стикеров Этапа 2;
		# 0.55 даёт «накладка эпохи» читаемой, но не закрывающей стикеры полностью.
		var color_a: Color = Colors.MUSTARD
		color_a.a = 0.55
		var color_b: Color = Colors.MAGENTA_2
		color_b.a = 0.55
		# Pattern: грибок (mushroom power-up).
		var pattern: Array = [
			[0,0,0,2,2,2,2,0,0,0,0,0],
			[0,0,2,2,2,2,2,2,0,0,0,0],
			[0,2,2,1,1,2,2,1,1,2,0,0],
			[2,2,1,1,1,1,1,1,1,1,2,0],
			[2,1,1,1,1,1,1,1,1,1,2,0],
			[0,1,1,1,1,1,1,1,1,1,0,0],
			[0,0,1,1,1,1,1,1,1,0,0,0],
			[0,0,0,1,1,1,1,1,0,0,0,0],
			[0,0,0,0,0,0,0,0,0,0,0,0],
		]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				var px: float = rect.position.x + float(col) * cell_w
				var py: float = rect.position.y + float(row) * cell_h
				var c: Color = color_a if pi == 1 else color_b
				draw_rect(Rect2(px, py, cell_w * 0.85, cell_h * 0.85), c, true)

	# Гаражные мелочи на полу 8-bit: моток ленты-картриджей, длинный
	# контроллер-кабель, коробки от игр (вместо чемоданов с инструментами).
	func _draw_8bit_floor_props() -> void:
		var pr := parent_room
		# --- 1. Коробка с играми у левой стены (вместо ящика инструментов Зари) ---
		var box_center: Vector2 = pr.iso_point(Vector2(0.3, 1.6))
		_draw_8bit_game_box(box_center, pr._s(22.0), pr._s(14.0))
		# --- 2. Вторая коробка возле правой стены ---
		var box2_center: Vector2 = pr.iso_point(Vector2(4.5, 0.6))
		_draw_8bit_game_box(box2_center, pr._s(20.0), pr._s(12.0))
		# --- 3. Моток ленты-картриджей (внешне как изолента, но цвет золото-magenta) ---
		var tape_center: Vector2 = pr.iso_point(Vector2(0.6, 2.3))
		_draw_8bit_cartridge_tape(tape_center, pr._s(5.0))
		# --- 4. Длинный контроллер-кабель — bezier от первой коробки к среднему seat'у ---
		_draw_8bit_controller_cable(box_center, pr.iso_point(Vector2(4.6, 0.9)), pr)

	# Коробка с играми — оранжево-magenta с pixel-логотипом на крышке.
	# Чуть «глянцевее» чем deревянный ящик Зари — это уже product-packaging эпохи.
	func _draw_8bit_game_box(center: Vector2, w: float, h: float) -> void:
		# Верх — ромб.
		var top_pts := PackedVector2Array([
			center + Vector2(0, -h * 0.40),
			center + Vector2(w * 0.50, -h * 0.10),
			center + Vector2(0, h * 0.20),
			center + Vector2(-w * 0.50, -h * 0.10),
		])
		draw_colored_polygon(top_pts, Colors.MAGENTA)
		draw_polyline(PackedVector2Array([top_pts[0], top_pts[1], top_pts[2], top_pts[3], top_pts[0]]), Colors.INK, max(1.0, parent_room._s(1.0)))
		# Pixel-логотип на крышке (3×3 квадрат)
		var pr := parent_room
		var px_s: float = max(1.0, pr._s(1.5))
		var lc: Vector2 = center + Vector2(0, -h * 0.10)
		for dy in 3:
			for dx in 3:
				if (dx + dy) % 2 == 0:
					draw_rect(Rect2(lc.x - px_s * 1.5 + float(dx) * px_s, lc.y - px_s * 1.5 + float(dy) * px_s, px_s, px_s), Colors.MUSTARD, true)
		# Фронт.
		var front_pts := PackedVector2Array([
			top_pts[2],
			top_pts[3],
			top_pts[3] + Vector2(0, h * 0.60),
			top_pts[2] + Vector2(0, h * 0.60),
		])
		draw_colored_polygon(front_pts, Colors.MAGENTA_2)
		draw_polyline(PackedVector2Array([front_pts[0], front_pts[1], front_pts[2], front_pts[3], front_pts[0]]), Colors.INK, max(1.0, pr._s(1.0)))
		# Pixel-«знак качества» на фронте — золотой кружок.
		draw_circle(front_pts[0] + Vector2(w * 0.30, h * 0.25), max(1.0, pr._s(1.5)), Colors.MUSTARD)
		# Бок.
		var side_pts := PackedVector2Array([
			top_pts[1],
			top_pts[2],
			top_pts[2] + Vector2(0, h * 0.60),
			top_pts[1] + Vector2(0, h * 0.60),
		])
		draw_colored_polygon(side_pts, Colors.MAGENTA_2.darkened(0.20))
		draw_polyline(PackedVector2Array([side_pts[0], side_pts[1], side_pts[2], side_pts[3], side_pts[0]]), Colors.INK, max(1.0, pr._s(1.0)))

	# Моток «картриджной ленты» — концентрические круги, золото + magenta вместо
	# magenta-изоленты Зари. Не «изолента», а «лента запасных картриджей».
	func _draw_8bit_cartridge_tape(center: Vector2, r: float) -> void:
		draw_circle(center, r, Colors.MUSTARD_2)
		draw_circle(center, r * 0.75, Colors.MUSTARD)
		draw_circle(center, r * 0.45, Colors.MAGENTA_2)
		draw_circle(center, r * 0.20, Colors.INK_2)
		draw_arc(center, r, 0, TAU, 24, Colors.INK, max(0.6, parent_room._s(0.6)), true)

	# Длинный контроллер-кабель — длиннее чем «толстый магистральный» Зари,
	# тоньше, и заворачивается петлёй (signature controller-cord 80-х).
	func _draw_8bit_controller_cable(start: Vector2, end: Vector2, pr: StudioRoom) -> void:
		# 4-point bezier через 2 mid'а с противоположными смещениями — даёт «S-петлю».
		var mid1: Vector2 = start.lerp(end, 0.30) + Vector2(0, pr._s(12.0))
		var mid2: Vector2 = start.lerp(end, 0.65) + Vector2(0, pr._s(-6.0))
		var prev_pt: Vector2 = start
		var steps: int = 16
		for s in steps:
			var t: float = float(s + 1) / float(steps)
			# Cubic bezier.
			var inv: float = 1.0 - t
			var p: Vector2 = (inv * inv * inv) * start \
				+ (3.0 * inv * inv * t) * mid1 \
				+ (3.0 * inv * t * t) * mid2 \
				+ (t * t * t) * end
			draw_line(prev_pt, p, Colors.INK_2, max(1.5, pr._s(1.8)))
			prev_pt = p
		# Маленький NES-pad в конце — узкий прямоугольник как на столе.
		var pad_rect := Rect2(end.x - pr._s(8.0), end.y - pr._s(2.0), pr._s(16.0), pr._s(4.0))
		draw_rect(pad_rect, Colors.INK_SOFT.darkened(0.25), true)
		draw_rect(pad_rect, Colors.INK, false, max(0.4, pr._s(0.4)))
		# 2 красные кнопки.
		draw_circle(end + Vector2(pr._s(5.0), 0), max(0.6, pr._s(0.8)), Colors.MAGENTA_2)
		draw_circle(end + Vector2(pr._s(7.0), 0), max(0.6, pr._s(0.8)), Colors.MAGENTA_2)

	# =========================================================================
	# Эпоха «16-бит» (1989-1995): «Шестнадцатибитные войны». Два лагеря,
	# логотипы на рюкзаках, маркетинг открыл «attitude». RPG приходит с Востока.
	# Дух: азарт, дворовое соперничество, самая тёплая улыбка свидетелей.
	# Палитра — бирюзово-фиолетовый (VIOLET + BLUE_2), 90-е неон mall sunset.
	# =========================================================================

	# Плотный цветной монитор + **2 контроллера соперничающих лагерей** (Sega vs
	# Nintendo контуры) + Sonic-ёж-фигурка (seat_idx=1) и Mario-ёж (seat_idx=3) +
	# «mode 7» постер между столов.
	func _draw_16bit_desk(center: Vector2, seat_idx: int = 0) -> void:
		# --- Плотный 16-bit монитор — выше и темнее, чем 8-bit TV ---
		# Характерные пропорции цветного монитора Sony Trinitron эпохи: чуть выше,
		# рамка тоньше, экран занимает почти весь корпус.
		var mon_anchor: Vector2 = center + Vector2(0, _s(-10.0))
		var mon_w: float = _s(30.0)
		var mon_h: float = _s(20.0)
		var mon_pts := PackedVector2Array([
			mon_anchor + Vector2(-mon_w * 0.5, -mon_h * 0.5),
			mon_anchor + Vector2(mon_w * 0.5, -mon_h * 0.5),
			mon_anchor + Vector2(mon_w * 0.5, mon_h * 0.5),
			mon_anchor + Vector2(-mon_w * 0.5, mon_h * 0.5),
		])
		draw_colored_polygon(mon_pts, Colors.INK_SOFT.darkened(0.15))
		draw_polyline(PackedVector2Array([mon_pts[0], mon_pts[1], mon_pts[2], mon_pts[3], mon_pts[0]]), Colors.INK, max(1.0, _s(1.2)))
		# Экран 16-bit: больше, цветнее, плавнее. Видны градиенты.
		var screen_rect := Rect2(
			mon_anchor.x - mon_w * 0.42,
			mon_anchor.y - mon_h * 0.42,
			mon_w * 0.84,
			mon_h * 0.70,
		)
		draw_rect(screen_rect, Colors.INK_2, true)
		# 16-bit «спрайт» с большим количеством цветов (12-16 палитра).
		_draw_16bit_screen_sprite(screen_rect, seat_idx)
		# Brand-logo внизу монитора — мелкая бирюзовая полоска.
		var logo := Rect2(mon_anchor.x - _s(4.0), mon_anchor.y + mon_h * 0.30, _s(8.0), _s(1.5))
		draw_rect(logo, Colors.BLUE.lerp(Colors.LIME, 0.40), true)
		# --- Два контроллера соперничающих лагерей перед монитором ---
		# Левый (seat_idx чётный) = Sega-style 3-button (тёмно-серый, скруглённый
		# овал, 3 кнопки в ряд + d-pad). Правый = SNES-style (4 кнопки в крест
		# справа + 2 shoulder сверху). Они оба на каждом столе — конфликт лагерей
		# даже на одном рабочем месте (это и есть «дворовое соперничество»).
		var pad_y: float = center.y + _s(5.0)
		# Sega-pad слева.
		_draw_sega_pad(Vector2(center.x - _s(11.0), pad_y))
		# Nintendo SNES-pad справа.
		_draw_snes_pad(Vector2(center.x + _s(11.0), pad_y))
		# --- Фигурки: ёж (seat_idx=1) или водопроводчик (seat_idx=3) ---
		if seat_idx == 1:
			# Sonic-ёж — синий профиль с шипами.
			_draw_16bit_sonic_figure(center + Vector2(_s(-19.0), _s(-2.0)))
		elif seat_idx == 3:
			# Mario-ёж — красная шапка + усы + комбинезон (с эволюцией 8-bit
			# к более «округлому» 16-bit стилю).
			_draw_16bit_mario_figure(center + Vector2(_s(-19.0), _s(-2.0)))
		# --- «Mode 7» постер между столов: маленький стилизованный «фактический»
		# мини-плакат справа от монитора (на ножке-стенд) — у seat_idx=2 и 5 ---
		if seat_idx == 2 or seat_idx == 5:
			var m7_anchor: Vector2 = center + Vector2(_s(19.0), _s(-6.0))
			var m7_w: float = _s(10.0)
			var m7_h: float = _s(8.0)
			var m7_rect := Rect2(m7_anchor.x - m7_w * 0.5, m7_anchor.y - m7_h * 0.5, m7_w, m7_h)
			# Фон — синий «полигональный пол» (трапеция в перспективе).
			var floor_pts := PackedVector2Array([
				m7_rect.position + Vector2(m7_w * 0.10, m7_h * 0.50),
				m7_rect.position + Vector2(m7_w * 0.90, m7_h * 0.50),
				m7_rect.position + Vector2(m7_w, m7_h),
				m7_rect.position + Vector2(0, m7_h),
			])
			draw_colored_polygon(floor_pts, Colors.BLUE_2)
			# Небо.
			var sky := Rect2(m7_rect.position, Vector2(m7_w, m7_h * 0.50))
			draw_rect(sky, Colors.MAGENTA_TINT.lerp(Colors.BLUE_TINT, 0.30), true)
			# 3 «линии перспективы» — характерный mode 7 grid.
			for k in 3:
				var ly: float = m7_rect.position.y + m7_h * (0.55 + float(k) * 0.13)
				draw_line(Vector2(m7_rect.position.x + m7_w * (0.10 - 0.06 * float(k)), ly), Vector2(m7_rect.end.x - m7_w * (0.10 - 0.06 * float(k)), ly), Colors.LIME_2, max(0.4, _s(0.5)))
			# Контур.
			draw_rect(m7_rect, Colors.INK, false, max(0.5, _s(0.5)))
		# --- Стопка CD/RPG-картриджей на углу стола ---
		var stack_anchor: Vector2 = center + Vector2(_s(18.0), _s(4.0))
		for k in 2:
			var cd_off: Vector2 = Vector2(float(k) * _s(0.5), float(k) * _s(-0.8))
			var cd_rect := Rect2(stack_anchor + cd_off, Vector2(_s(7.0), _s(2.0)))
			draw_rect(cd_rect, Colors.VIOLET.lerp(Colors.INK_2, 0.30), true)
			draw_rect(cd_rect, Colors.INK, false, max(0.4, _s(0.4)))
			# Бумажный label.
			draw_rect(Rect2(cd_rect.position.x + _s(1.0), cd_rect.position.y + _s(0.3), cd_rect.size.x - _s(2.0), _s(1.0)), Colors.PAPER_2, true)

	# 16-bit спрайт на экране: более насыщенная палитра (5-8 цветов на персонаж).
	# 6 паттернов — выбираются по seat_idx % 6.
	func _draw_16bit_screen_sprite(rect: Rect2, seat_idx: int) -> void:
		var cols: int = 10
		var rows: int = 7
		var cell_w: float = rect.size.x / float(cols)
		var cell_h: float = rect.size.y / float(rows)
		# 6 паттернов: Sonic-style ёж, RPG-character (Final Fantasy-style), pseudo-3D кар,
		# pixel-героиня, fighting-game silhouette, «Welcome to next level» logo.
		var patterns: Array = [
			# 0 — Sonic-style ёж: синий профиль с шипами.
			[[0,0,0,0,4,4,4,0,0,0],
			 [0,0,0,4,4,4,4,4,0,0],
			 [0,0,4,4,4,2,2,4,4,0],
			 [0,4,4,5,4,4,4,4,4,4],
			 [4,4,4,4,4,4,3,4,4,0],
			 [0,4,4,4,4,3,3,4,0,0],
			 [0,0,0,1,1,0,0,1,0,0]],
			# 1 — RPG-character (FF-style): красный плащ, шлем.
			[[0,0,0,2,2,2,0,0,0,0],
			 [0,0,2,2,2,2,2,0,0,0],
			 [0,2,3,2,2,3,2,0,0,0],
			 [0,2,2,4,4,2,2,0,0,0],
			 [0,5,5,5,5,5,5,0,0,0],
			 [0,5,5,1,1,5,5,0,0,0],
			 [0,0,1,1,1,1,0,0,0,0]],
			# 2 — Pseudo-3D car (F-Zero-style).
			[[0,0,0,0,5,5,0,0,0,0],
			 [0,0,0,5,5,5,5,0,0,0],
			 [0,0,5,3,3,3,3,5,0,0],
			 [0,5,5,5,5,5,5,5,5,0],
			 [5,5,2,2,5,5,2,2,5,5],
			 [4,5,5,5,5,5,5,5,5,4],
			 [4,4,0,4,4,4,4,0,4,4]],
			# 3 — Pixel heroine: длинные волосы, бирюзовое платье.
			[[0,0,0,1,1,1,0,0,0,0],
			 [0,0,1,1,4,4,1,1,0,0],
			 [0,1,1,2,2,2,2,1,1,0],
			 [0,1,1,4,3,3,4,1,1,0],
			 [0,0,6,6,6,6,6,6,0,0],
			 [0,6,6,6,6,6,6,6,6,0],
			 [0,6,5,6,0,0,6,5,6,0]],
			# 4 — Fighting-game silhouette: бой.
			[[0,0,2,2,0,0,0,2,2,0],
			 [0,2,2,2,0,0,2,2,2,0],
			 [0,4,4,4,4,4,4,4,4,0],
			 [4,4,5,5,4,4,5,5,4,4],
			 [0,4,4,4,4,4,4,4,4,0],
			 [0,0,1,1,0,0,1,1,0,0],
			 [0,0,1,0,0,0,0,1,0,0]],
			# 5 — «Logo block»: M-shape (mario stylised в новом стиле).
			[[2,2,0,0,0,0,0,0,2,2],
			 [2,2,2,0,0,0,0,2,2,2],
			 [2,2,2,2,0,0,2,2,2,2],
			 [2,2,3,2,2,2,2,3,2,2],
			 [2,4,4,4,4,4,4,4,4,2],
			 [0,5,5,5,5,5,5,5,5,0],
			 [0,0,5,0,0,0,0,5,0,0]],
		]
		# Палитра 16-bit (расширенная — 6 цветов).
		var palette: Array[Color] = [
			Color.TRANSPARENT,    # 0
			Colors.MUSTARD,       # 1
			Colors.MAGENTA_2,     # 2
			Colors.INK,           # 3
			Colors.BLUE_2,        # 4
			Colors.LIME,          # 5
			Colors.VIOLET,        # 6
		]
		var p_idx: int = seat_idx % patterns.size()
		var pattern: Array = patterns[p_idx]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				var px: float = rect.position.x + float(col) * cell_w
				var py: float = rect.position.y + float(row) * cell_h
				draw_rect(Rect2(px, py, cell_w, cell_h), palette[pi], true)

	# Sega-style pad: овальный тёмно-серый, 3 кнопки A/B/C справа, D-pad слева.
	# Этот pad-силуэт — Sega Genesis 3-button controller (1989).
	func _draw_sega_pad(center: Vector2) -> void:
		var w: float = _s(13.0)
		var h: float = _s(5.0)
		# Корпус — закруглённый прямоугольник (через rect + чуть «выступы» по бокам).
		var body := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_rect(body, Colors.INK_SOFT.darkened(0.30), true)
		draw_rect(body, Colors.INK, false, max(0.4, _s(0.4)))
		# «Закругления» — 2 микро-круга по краям (имитация овальной формы).
		draw_circle(Vector2(body.position.x, center.y), h * 0.50, Colors.INK_SOFT.darkened(0.30))
		draw_circle(Vector2(body.end.x, center.y), h * 0.50, Colors.INK_SOFT.darkened(0.30))
		# D-pad — крест слева.
		var dp_c: Vector2 = center + Vector2(-w * 0.30, 0)
		var dp_s: float = max(0.8, _s(1.1))
		draw_rect(Rect2(dp_c.x - dp_s * 1.5, dp_c.y - dp_s * 0.4, dp_s * 3.0, dp_s * 0.8), Colors.INK_2, true)
		draw_rect(Rect2(dp_c.x - dp_s * 0.4, dp_c.y - dp_s * 1.5, dp_s * 0.8, dp_s * 3.0), Colors.INK_2, true)
		# 3 кнопки A/B/C — в ряд справа, синие.
		for k in 3:
			draw_circle(center + Vector2(w * 0.05 + float(k) * w * 0.13, 0), max(0.6, _s(0.9)), Colors.BLUE)

	# SNES-style pad: 4 кнопки в крест (X/Y/A/B), 2 shoulder L/R, d-pad слева.
	# Силуэт — Super Nintendo controller (1990).
	func _draw_snes_pad(center: Vector2) -> void:
		var w: float = _s(13.0)
		var h: float = _s(6.0)
		# Корпус — закруглённый, серо-фиолетовый.
		var body := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_rect(body, Colors.VIOLET.lerp(Colors.INK_FAINT, 0.50).darkened(0.10), true)
		draw_rect(body, Colors.INK, false, max(0.4, _s(0.4)))
		# Закругления.
		draw_circle(Vector2(body.position.x, center.y), h * 0.45, Colors.VIOLET.lerp(Colors.INK_FAINT, 0.50).darkened(0.10))
		draw_circle(Vector2(body.end.x, center.y), h * 0.45, Colors.VIOLET.lerp(Colors.INK_FAINT, 0.50).darkened(0.10))
		# D-pad слева.
		var dp_c: Vector2 = center + Vector2(-w * 0.30, h * 0.05)
		var dp_s: float = max(0.8, _s(1.1))
		draw_rect(Rect2(dp_c.x - dp_s * 1.5, dp_c.y - dp_s * 0.4, dp_s * 3.0, dp_s * 0.8), Colors.INK_2, true)
		draw_rect(Rect2(dp_c.x - dp_s * 0.4, dp_c.y - dp_s * 1.5, dp_s * 0.8, dp_s * 3.0), Colors.INK_2, true)
		# 4 кнопки в крест: A (right, MAGENTA), B (bottom, MUSTARD), X (top, BLUE), Y (left, LIME).
		var btn_c: Vector2 = center + Vector2(w * 0.25, 0)
		var br: float = max(0.5, _s(0.8))
		draw_circle(btn_c + Vector2(br * 1.5, 0), br, Colors.MAGENTA_2)
		draw_circle(btn_c + Vector2(0, br * 1.5), br, Colors.MUSTARD)
		draw_circle(btn_c + Vector2(0, -br * 1.5), br, Colors.BLUE)
		draw_circle(btn_c + Vector2(-br * 1.5, 0), br, Colors.LIME_2)
		# 2 shoulder (L/R) — над корпусом.
		var sh_y: float = body.position.y - _s(0.8)
		draw_rect(Rect2(body.position.x + _s(1.0), sh_y, _s(2.5), _s(0.8)), Colors.INK_SOFT, true)
		draw_rect(Rect2(body.end.x - _s(3.5), sh_y, _s(2.5), _s(0.8)), Colors.INK_SOFT, true)

	# Sonic-ёж фигурка — синий профиль с шипами назад. Микро-силуэт на столе.
	func _draw_16bit_sonic_figure(anchor: Vector2) -> void:
		var s: float = max(0.8, _s(1.2))
		# Тело — круг.
		draw_circle(anchor, s * 2.5, Colors.BLUE_2)
		# Шипы — 3 треугольника назад.
		var spikes := PackedVector2Array([
			anchor + Vector2(-s * 2.0, -s * 0.5),
			anchor + Vector2(-s * 4.5, -s * 1.0),
			anchor + Vector2(-s * 2.0, s * 0.5),
		])
		draw_colored_polygon(spikes, Colors.BLUE_2)
		var spikes2 := PackedVector2Array([
			anchor + Vector2(-s * 2.0, s * 0.5),
			anchor + Vector2(-s * 4.0, s * 1.5),
			anchor + Vector2(-s * 1.0, s * 1.5),
		])
		draw_colored_polygon(spikes2, Colors.BLUE_2)
		# Морда — мордочка цвет paper, точка-глаз.
		draw_circle(anchor + Vector2(s * 1.2, 0), s * 1.0, Colors.MUSTARD_TINT)
		draw_circle(anchor + Vector2(s * 1.4, -s * 0.4), s * 0.30, Colors.INK)
		# Кеды красные — 2 микро-rect'а внизу.
		draw_rect(Rect2(anchor.x - s * 1.2, anchor.y + s * 2.0, s * 1.4, s * 0.6), Colors.MAGENTA_2, true)
		draw_rect(Rect2(anchor.x + s * 0.0, anchor.y + s * 2.0, s * 1.4, s * 0.6), Colors.MAGENTA_2, true)
		# Контур.
		draw_arc(anchor, s * 2.5, 0, TAU, 16, Colors.INK, max(0.4, _s(0.4)), true)

	# Mario-ёж 16-bit стиль — чуть округлее, чем 8-bit pixel-mario (это уже SNES era).
	func _draw_16bit_mario_figure(anchor: Vector2) -> void:
		var s: float = max(0.8, _s(1.2))
		# Шапка — красная полусфера (полу-круг).
		draw_circle(anchor + Vector2(0, -s * 1.0), s * 1.6, Colors.MAGENTA_2)
		# Лицо — кружок.
		draw_circle(anchor + Vector2(0, s * 0.3), s * 1.3, Colors.MUSTARD_TINT)
		# Усы — горизонтальная чёрная полоска.
		draw_rect(Rect2(anchor.x - s * 1.0, anchor.y + s * 0.5, s * 2.0, s * 0.4), Colors.INK, true)
		# Глаза — 2 точки.
		draw_rect(Rect2(anchor.x - s * 0.6, anchor.y + s * 0.05, s * 0.30, s * 0.30), Colors.INK, true)
		draw_rect(Rect2(anchor.x + s * 0.3, anchor.y + s * 0.05, s * 0.30, s * 0.30), Colors.INK, true)
		# Комбинезон — синий полу-овал (rect).
		draw_rect(Rect2(anchor.x - s * 1.4, anchor.y + s * 1.2, s * 2.8, s * 1.5), Colors.BLUE_2, true)
		# 2 пуговицы.
		draw_circle(anchor + Vector2(-s * 0.6, s * 1.7), s * 0.20, Colors.MUSTARD)
		draw_circle(anchor + Vector2(s * 0.6, s * 1.7), s * 0.20, Colors.MUSTARD)
		# Сапоги.
		draw_rect(Rect2(anchor.x - s * 1.4, anchor.y + s * 2.5, s * 1.3, s * 0.5), Colors.ORANGE_2, true)
		draw_rect(Rect2(anchor.x + s * 0.1, anchor.y + s * 2.5, s * 1.3, s * 0.5), Colors.ORANGE_2, true)
		# Контур шапки.
		draw_arc(anchor + Vector2(0, -s * 1.0), s * 1.6, PI, TAU, 12, Colors.INK, max(0.4, _s(0.4)), true)

	# 16-bit wall tint: бирюзово-фиолетовый wash 12% поверх стен.
	# Передаёт «mall sunset» — атмосферу 1990-х.
	func _draw_16bit_wall_tint() -> void:
		var pr := parent_room
		if pr == null:
			return
		var tint: Color = Colors.VIOLET.lerp(Colors.BLUE_TINT, 0.40)
		tint.a = 0.14
		var l_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var l_top_up: Vector2 = l_top + Vector2(0, -pr.WALL_HEIGHT)
		var l_bot: Vector2 = pr.iso_point(Vector2(0, pr.FLOOR_TILES_Y))
		var l_bot_up: Vector2 = l_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot]), tint)
		var r_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var r_top_up: Vector2 = r_top + Vector2(0, -pr.WALL_HEIGHT)
		var r_bot: Vector2 = pr.iso_point(Vector2(pr.FLOOR_TILES_X, 0))
		var r_bot_up: Vector2 = r_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot]), tint)

	# 16-bit стенной декор: на левой стене — постеры «войны платформ» (два
	# логотипа конкурентов + слоган-attitude). На полке — обе консоли рядом
	# (SNES + Genesis), стопка RPG-картриджей. В окне — молл с неоном/Sears
	# с очередью. Kanban — два цвета (бирюзовый/розовый).
	func _draw_16bit_wall_decor() -> void:
		var pr := parent_room
		if pr == null:
			return
		_draw_16bit_left_wall_posters()
		_draw_16bit_right_wall_shelf_trophies()
		_draw_16bit_right_wall_window_mall()
		_draw_16bit_right_wall_kanban_two_factions()

	# Левая стена 16-бит: 2 постера «войны платформ» — один синий «Sega»-style
	# (BLUE_2 + слоган attitude) и один magenta-mustard «Nintendo»-style.
	func _draw_16bit_left_wall_posters() -> void:
		var pr := parent_room
		# Sega-style постер: y=2.2.
		var sega_anchor: Vector2 = pr.iso_point(Vector2(0.0, 2.2)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(50.0))
		_draw_16bit_sega_poster(sega_anchor, pr._s(30.0), pr._s(38.0))
		# Nintendo-style постер: y=3.9.
		var nin_anchor: Vector2 = pr.iso_point(Vector2(0.0, 3.9)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(56.0))
		_draw_16bit_nintendo_poster(nin_anchor, pr._s(30.0), pr._s(36.0))

	# Sega-style постер: тёмно-синий фон, BLUE_2 «спираль»-логотип, «GENESIS»-style
	# stripe внизу, attitude слоган-полоска.
	# Проход 7 / Этап 3 (Внук, полировка): рамка iso-параллелограмм левой стены.
	func _draw_16bit_sega_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.BLUE_2.darkened(0.30))
		# Большой циан-«спираль» — центр (имитация Genesis logo).
		var spiral_c: Vector2 = rect.position + Vector2(w * 0.5, h * 0.35)
		var spiral_r: float = min(w, h) * 0.20
		# Внешний круг.
		draw_arc(spiral_c, spiral_r, 0, TAU, 32, Colors.LIME_2, max(1.2, w * 0.04), true)
		# Внутренний круг.
		draw_arc(spiral_c, spiral_r * 0.55, 0, TAU, 24, Colors.LIME_2, max(1.0, w * 0.03), true)
		# Точка центр.
		draw_circle(spiral_c, max(1.0, w * 0.02), Colors.LIME)
		# Slogan stripe внизу — белая полоса с magenta надписью.
		var slogan_h: float = h * 0.14
		var slogan_y: float = rect.position.y + h * 0.65
		var slogan_rect := Rect2(rect.position.x + w * 0.08, slogan_y, w * 0.84, slogan_h)
		draw_rect(slogan_rect, Colors.PAPER_2, true)
		draw_rect(slogan_rect, Colors.MAGENTA_2, false, max(0.6, w * 0.02))
		# 3 «attitude» магента-полосы внутри slogan (имитация буквы или скоса).
		for k in 3:
			var lx: float = slogan_rect.position.x + w * 0.06 + float(k) * w * 0.20
			draw_rect(Rect2(lx, slogan_y + slogan_h * 0.30, w * 0.10, slogan_h * 0.40), Colors.MAGENTA_2, true)
		# Lightning bolt в углу — символ «scream of attitude».
		var bolt := PackedVector2Array([
			rect.position + Vector2(w * 0.15, h * 0.15),
			rect.position + Vector2(w * 0.22, h * 0.30),
			rect.position + Vector2(w * 0.17, h * 0.30),
			rect.position + Vector2(w * 0.24, h * 0.50),
		])
		draw_polyline(bolt, Colors.MUSTARD, max(1.2, w * 0.04))

	# Nintendo-style постер: красный фон, mustard «N»-стиль логотип, нижняя
	# полоса «SUPER»-style.
	# Проход 7 / Этап 3 (Внук, полировка): рамка iso-параллелограмм левой стены.
	func _draw_16bit_nintendo_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.MAGENTA_2)
		# 4 разноцветных кнопки в крест — отсылка к 4-button SNES face buttons.
		var btn_c: Vector2 = rect.position + Vector2(w * 0.5, h * 0.32)
		var br: float = min(w, h) * 0.07
		draw_circle(btn_c + Vector2(br * 2.0, 0), br, Colors.MAGENTA)
		draw_circle(btn_c + Vector2(0, br * 2.0), br, Colors.MUSTARD)
		draw_circle(btn_c + Vector2(0, -br * 2.0), br, Colors.BLUE_2)
		draw_circle(btn_c + Vector2(-br * 2.0, 0), br, Colors.LIME_2)
		# Slogan stripe внизу — gold band «SUPER».
		var slogan_h: float = h * 0.12
		var slogan_y: float = rect.position.y + h * 0.62
		var slogan_rect := Rect2(rect.position.x + w * 0.10, slogan_y, w * 0.80, slogan_h)
		draw_rect(slogan_rect, Colors.MUSTARD, true)
		draw_rect(slogan_rect, Colors.INK, false, max(0.6, w * 0.02))
		# 4 микро-кубика в slogan — намёк на 16-bit pixel rendering.
		for k in 4:
			var lx: float = slogan_rect.position.x + w * 0.06 + float(k) * w * 0.17
			draw_rect(Rect2(lx, slogan_y + slogan_h * 0.30, w * 0.06, slogan_h * 0.50), Colors.INK, true)
		# Subtitle — нижняя bar.
		var sub_h: float = h * 0.08
		var sub_y: float = rect.end.y - sub_h * 1.5
		draw_rect(Rect2(rect.position.x + w * 0.20, sub_y, w * 0.60, sub_h), Colors.PAPER_2, true)
		draw_rect(Rect2(rect.position.x + w * 0.20, sub_y, w * 0.60, sub_h), Colors.INK, false, max(0.4, w * 0.015))
		# Mini-character pixel в углу (RPG-trope: nippon char + cape).
		var ch_x: float = rect.position.x + w * 0.10
		var ch_y: float = rect.position.y + h * 0.10
		var cp: float = max(0.6, w * 0.025)
		# Простой 3×4 pixel-pattern.
		var pattern: Array = [[1,1,1],[2,3,2],[2,2,2],[4,0,4]]
		var palette: Array[Color] = [Color.TRANSPARENT, Colors.MUSTARD, Colors.PAPER_2, Colors.MAGENTA, Colors.BLUE_2]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				draw_rect(Rect2(ch_x + float(col) * cp, ch_y + float(row) * cp, cp, cp), palette[pi], true)

	# Полка 16-бит: SNES + Genesis рядом (две консоли двух лагерей), стопка
	# RPG-картриджей с японскими иероглифическими намёками.
	func _draw_16bit_right_wall_shelf_trophies() -> void:
		var pr := parent_room
		var shelf_anchor: Vector2 = pr.iso_point(Vector2(6.5, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(70.0))
		# Слева — стопка RPG-картриджей (3 шт, разноцветные).
		var rpg_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-22.0), pr._s(-9.0))
		var rpg_colors: Array[Color] = [Colors.VIOLET, Colors.MAGENTA_2, Colors.LIME_2]
		for d in 3:
			var off: Vector2 = Vector2(float(d) * pr._s(0.7), float(d) * pr._s(-0.7))
			var rrect := Rect2(rpg_anchor + off, Vector2(pr._s(10.0), pr._s(8.0)))
			draw_rect(rrect, rpg_colors[d], true)
			draw_rect(rrect, Colors.INK, false, max(0.4, pr._s(0.5)))
			# Box-art: 2 «японских символа» — крест + кружок (намёк kanji).
			var kc: Vector2 = rrect.position + rrect.size * 0.30
			# Крест.
			draw_rect(Rect2(kc.x - pr._s(1.5), kc.y - pr._s(0.4), pr._s(3.0), pr._s(0.8)), Colors.PAPER_2, true)
			draw_rect(Rect2(kc.x - pr._s(0.4), kc.y - pr._s(1.5), pr._s(0.8), pr._s(3.0)), Colors.PAPER_2, true)
			# Кружок.
			draw_arc(kc + Vector2(pr._s(5.0), 0), pr._s(1.4), 0, TAU, 12, Colors.PAPER_2, max(0.4, pr._s(0.4)), true)
		# Центр — SNES консоль (бежево-фиолетовая).
		var snes_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-2.0), pr._s(-9.0))
		var snes_rect := Rect2(snes_anchor.x, snes_anchor.y, pr._s(14.0), pr._s(8.0))
		draw_rect(snes_rect, Colors.PAPER_3.lerp(Colors.VIOLET_TINT, 0.50), true)
		draw_rect(snes_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		# 2 круглых выступа сверху SNES (eject buttons).
		draw_circle(snes_rect.position + Vector2(pr._s(5.0), pr._s(1.5)), max(0.6, pr._s(0.8)), Colors.MAGENTA)
		draw_circle(snes_rect.position + Vector2(pr._s(10.0), pr._s(1.5)), max(0.6, pr._s(0.8)), Colors.BLUE)
		# 4 цветные точки A/B/X/Y на корпусе (характерная отметка SNES).
		var dots_y: float = snes_rect.end.y - pr._s(2.0)
		draw_circle(snes_rect.position + Vector2(pr._s(3.0), dots_y), max(0.4, pr._s(0.5)), Colors.MAGENTA)
		draw_circle(snes_rect.position + Vector2(pr._s(5.0), dots_y), max(0.4, pr._s(0.5)), Colors.MUSTARD)
		draw_circle(snes_rect.position + Vector2(pr._s(7.0), dots_y), max(0.4, pr._s(0.5)), Colors.BLUE)
		draw_circle(snes_rect.position + Vector2(pr._s(9.0), dots_y), max(0.4, pr._s(0.5)), Colors.LIME_2)
		# Справа — Genesis консоль (чёрная, прямоугольная).
		var gen_anchor: Vector2 = shelf_anchor + Vector2(pr._s(16.0), pr._s(-9.0))
		var gen_rect := Rect2(gen_anchor.x, gen_anchor.y, pr._s(14.0), pr._s(8.0))
		draw_rect(gen_rect, Colors.INK_SOFT.darkened(0.40), true)
		draw_rect(gen_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		# Genesis-logo — циан кружок с GREEN кружком внутри (имитация).
		var glogo_c: Vector2 = gen_rect.position + Vector2(pr._s(7.0), pr._s(3.0))
		draw_circle(glogo_c, max(1.2, pr._s(1.8)), Colors.BLUE)
		draw_arc(glogo_c, max(1.2, pr._s(1.8)), 0, TAU, 16, Colors.LIME, max(0.6, pr._s(0.8)), true)
		# 2 переключателя.
		draw_rect(Rect2(gen_rect.position.x + pr._s(2.0), gen_rect.end.y - pr._s(2.0), pr._s(2.0), pr._s(1.0)), Colors.PAPER_3, true)
		draw_rect(Rect2(gen_rect.position.x + pr._s(5.0), gen_rect.end.y - pr._s(2.0), pr._s(2.0), pr._s(1.0)), Colors.PAPER_3, true)

	# Окно эпохи 16-бит: молл с неоном — большой «MALL»-силуэт + неоновые
	# полосы + силуэт очереди людей перед видеоигровым отделом.
	func _draw_16bit_right_wall_window_mall() -> void:
		var pr := parent_room
		var win_anchor: Vector2 = pr.iso_point(Vector2(3.0, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(26.0))
		var w: float = pr._s(70.0)
		var h: float = pr._s(50.0)
		var rect := Rect2(win_anchor.x - w * 0.5, win_anchor.y - h * 0.5, w, h)
		# Закат розово-фиолетовый — sunset 90-х mall.
		draw_rect(rect, Colors.MAGENTA_TINT.lerp(Colors.VIOLET_TINT, 0.40), true)
		# --- Mall-силуэт по центру — большой плоский магазин с надписью «SALES» ---
		var mall_w: float = w * 0.70
		var mall_h: float = h * 0.40
		var mall_x: float = rect.position.x + (w - mall_w) * 0.5
		var mall_y: float = rect.position.y + h * 0.30
		draw_rect(Rect2(mall_x, mall_y, mall_w, mall_h), Colors.INK_2.lerp(Colors.VIOLET, 0.20), true)
		# Неоновая полоса под крышей — бирюзовая.
		var neon_y: float = mall_y + mall_h * 0.10
		draw_rect(Rect2(mall_x + mall_w * 0.05, neon_y, mall_w * 0.90, h * 0.025), Colors.LIME, true)
		# Неоновая полоса розовая под бирюзовой.
		draw_rect(Rect2(mall_x + mall_w * 0.05, neon_y + h * 0.05, mall_w * 0.90, h * 0.020), Colors.MAGENTA, true)
		# Витрины — 3 prostokątne «окна» внизу магазина с тёплым светом внутри.
		var win_h2: float = mall_h * 0.40
		var win_w2: float = mall_w * 0.25
		var win_y2: float = mall_y + mall_h * 0.55
		for i in 3:
			var wx: float = mall_x + mall_w * 0.05 + float(i) * (mall_w * 0.30)
			draw_rect(Rect2(wx, win_y2, win_w2, win_h2), Colors.MUSTARD_TINT, true)
			draw_rect(Rect2(wx, win_y2, win_w2, win_h2), Colors.INK, false, max(0.4, w * 0.012))
		# --- Очередь людей перед средней витриной (видеоигровый отдел) ---
		# 5 силуэтов — простые овалы голова + прямоугольник тело.
		var queue_y: float = mall_y + mall_h - h * 0.03
		for i in 5:
			var qx: float = mall_x + mall_w * 0.32 + float(i) * (mall_w * 0.07)
			# Голова.
			draw_circle(Vector2(qx, queue_y - h * 0.08), max(1.0, h * 0.022), Colors.INK)
			# Тело.
			draw_rect(Rect2(qx - w * 0.012, queue_y - h * 0.06, w * 0.024, h * 0.06), Colors.INK, true)
		# --- Полоса под молла — паркинг (силуэт 2 машин 90-х) ---
		var lot_y: float = rect.position.y + h * 0.80
		draw_rect(Rect2(rect.position.x, lot_y, rect.size.x, h * 0.20), Colors.INK_2.darkened(0.10), true)
		# 2 машины — boxy 90-х (subaru wagon-стиль).
		for i in 2:
			var car_x: float = rect.position.x + w * (0.15 + float(i) * 0.55)
			var car_y: float = lot_y + h * 0.025
			var car_w: float = w * 0.20
			var car_h: float = h * 0.08
			draw_rect(Rect2(car_x, car_y, car_w, car_h * 0.65), Colors.INK.lerp(Colors.BLUE_2, 0.30), true)
			# Крыша.
			draw_rect(Rect2(car_x + car_w * 0.18, car_y - car_h * 0.40, car_w * 0.64, car_h * 0.45), Colors.INK.lerp(Colors.BLUE_2, 0.30), true)
			# Окна.
			for k in 2:
				draw_rect(Rect2(car_x + car_w * 0.20 + float(k) * car_w * 0.30, car_y - car_h * 0.30, car_w * 0.20, car_h * 0.30), Colors.BLUE_TINT.darkened(0.20), true)
			# Колёса.
			var wheel_r: float = car_h * 0.30
			draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h * 0.65), wheel_r, Colors.INK)
			draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h * 0.65), wheel_r, Colors.INK)
		# Рама окна.
		var fr_pad: float = max(3.0, w * 0.045)
		var frame := Rect2(rect.position - Vector2(fr_pad, fr_pad), rect.size + Vector2(fr_pad * 2, fr_pad * 2))
		draw_rect(frame, Colors.INK_SOFT, false, max(1.0, pr._s(1.2)))
		# Переплёт — крест.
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
		draw_rect(rect, Colors.INK, false, max(1.5, w * 0.025))

	# Kanban 16-бит — 2 цвета (бирюзовый/розовый): «два лагеря» прямо на доске
	# студии. Полу-прозрачный паттерн поверх 6 нейтральных стикеров Этапа 2.
	func _draw_16bit_right_wall_kanban_two_factions() -> void:
		var pr := parent_room
		var kb_anchor: Vector2 = pr.iso_point(Vector2(9.4, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(110.0))
		var w: float = pr._s(48.0)
		var h: float = pr._s(36.0)
		var rect := Rect2(kb_anchor.x - w * 0.5, kb_anchor.y - h * 0.5, w, h)
		# Левая половина — бирюзовый (LIME) wash. alpha 0.45 — раньше 0.18
		# терялся поверх плотных стикеров; 0.45 даёт «два лагеря» читаемыми,
		# не закрывая нейтральные TODO/DOING/DONE Этапа 2.
		var teal: Color = Colors.LIME
		teal.a = 0.45
		draw_rect(Rect2(rect.position, Vector2(w * 0.5, h)), teal, true)
		# Правая — розовый (MAGENTA) wash.
		var pink: Color = Colors.MAGENTA
		pink.a = 0.45
		draw_rect(Rect2(rect.position + Vector2(w * 0.5, 0), Vector2(w * 0.5, h)), pink, true)
		# 4 микро-стикера с символами лагерей в углах.
		# Левый-верх: «S» (Sega).
		var sa: Vector2 = rect.position + Vector2(w * 0.12, h * 0.18)
		draw_rect(Rect2(sa.x - pr._s(2.5), sa.y - pr._s(2.5), pr._s(5.0), pr._s(5.0)), Colors.LIME_2, true)
		draw_rect(Rect2(sa.x - pr._s(1.5), sa.y - pr._s(1.5), pr._s(0.8), pr._s(1.5)), Colors.PAPER_2, true)
		draw_rect(Rect2(sa.x + pr._s(0.7), sa.y - pr._s(1.5), pr._s(0.8), pr._s(1.5)), Colors.PAPER_2, true)
		draw_rect(Rect2(sa.x - pr._s(1.5), sa.y, pr._s(3.0), pr._s(0.6)), Colors.PAPER_2, true)
		# Левый-низ: «G» (Genesis).
		var ga: Vector2 = rect.position + Vector2(w * 0.12, h * 0.78)
		draw_rect(Rect2(ga.x - pr._s(2.5), ga.y - pr._s(2.5), pr._s(5.0), pr._s(5.0)), Colors.LIME_2, true)
		draw_arc(ga, pr._s(1.5), PI * 0.5, PI * 1.7, 12, Colors.PAPER_2, max(0.4, pr._s(0.6)), true)
		# Правый-верх: «N» (Nintendo).
		var na: Vector2 = rect.position + Vector2(w * 0.88, h * 0.18)
		draw_rect(Rect2(na.x - pr._s(2.5), na.y - pr._s(2.5), pr._s(5.0), pr._s(5.0)), Colors.MAGENTA_2, true)
		draw_rect(Rect2(na.x - pr._s(1.5), na.y - pr._s(1.5), pr._s(0.8), pr._s(3.0)), Colors.PAPER_2, true)
		draw_rect(Rect2(na.x + pr._s(0.7), na.y - pr._s(1.5), pr._s(0.8), pr._s(3.0)), Colors.PAPER_2, true)
		draw_line(na + Vector2(-pr._s(1.0), -pr._s(1.0)), na + Vector2(pr._s(1.0), pr._s(1.0)), Colors.PAPER_2, max(0.4, pr._s(0.5)))
		# Правый-низ: «S» (SNES — но фиолетовая).
		var ssa: Vector2 = rect.position + Vector2(w * 0.88, h * 0.78)
		draw_rect(Rect2(ssa.x - pr._s(2.5), ssa.y - pr._s(2.5), pr._s(5.0), pr._s(5.0)), Colors.MAGENTA_2, true)
		# Цветной крест 4 кнопок — символ SNES face-buttons.
		draw_circle(ssa + Vector2(pr._s(1.0), 0), max(0.3, pr._s(0.5)), Colors.MAGENTA)
		draw_circle(ssa + Vector2(0, pr._s(1.0)), max(0.3, pr._s(0.5)), Colors.MUSTARD)
		draw_circle(ssa + Vector2(0, -pr._s(1.0)), max(0.3, pr._s(0.5)), Colors.BLUE)
		draw_circle(ssa + Vector2(-pr._s(1.0), 0), max(0.3, pr._s(0.5)), Colors.LIME_2)
		# Граница доски — тонкая полоса по диагонали (разделение лагерей).
		draw_line(rect.position + Vector2(w * 0.5, 0), rect.position + Vector2(w * 0.5, h), Colors.INK, max(0.6, pr._s(0.8)))

	# Пол 16-бит: дисковые блюда (CD), скейтборд, банка газировки 90-х tilted.
	func _draw_16bit_floor_props() -> void:
		var pr := parent_room
		# --- CD-блюда (стопка 3 шт у левой стены) ---
		var cd_center: Vector2 = pr.iso_point(Vector2(0.3, 1.6))
		_draw_16bit_cd_stack(cd_center)
		# --- Скейтборд между cd и углом ---
		var skate_center: Vector2 = pr.iso_point(Vector2(0.6, 2.4))
		_draw_16bit_skateboard(skate_center)
		# --- Банка газировки 90-х (tilted) у правой стены, на полу между окном и полкой ---
		var soda_center: Vector2 = pr.iso_point(Vector2(4.5, 0.6))
		_draw_16bit_soda_can(soda_center)
		# --- Дополнительная CD-блюдо одиночное (где была изолента Зари) ---
		var cd2_center: Vector2 = pr.iso_point(Vector2(2.0, 2.5))
		_draw_16bit_single_cd(cd2_center)

	# Стопка 3 CD-блюд — концентрические круги с зеркальным отливом.
	func _draw_16bit_cd_stack(center: Vector2) -> void:
		var pr := parent_room
		var r: float = pr._s(8.0)
		# 3 CD сдвинуты с offset.
		for k in 3:
			var off: Vector2 = Vector2(float(k) * pr._s(1.0), float(k) * pr._s(-1.0))
			var c: Vector2 = center + off
			# Тень.
			draw_circle(c + Vector2(0, pr._s(1.5)), r * 0.9, Color(0, 0, 0, 0.30))
			# Тело CD — бирюзово-фиолетовое.
			draw_circle(c, r, Colors.VIOLET.lerp(Colors.LIME_TINT, 0.40))
			draw_arc(c, r, 0, TAU, 24, Colors.INK, max(0.5, pr._s(0.6)), true)
			# Внутренний кружок — отверстие.
			draw_circle(c, r * 0.20, Colors.INK_2)
			# «Радужный» блик — тонкая дуга.
			draw_arc(c, r * 0.75, -PI * 0.3, PI * 0.3, 16, Colors.PAPER_2, max(0.4, pr._s(0.5)), true)

	# Одиночный CD на полу — лежит обложкой вверх.
	func _draw_16bit_single_cd(center: Vector2) -> void:
		var pr := parent_room
		var r: float = pr._s(6.0)
		draw_circle(center, r, Colors.MAGENTA.lerp(Colors.VIOLET_TINT, 0.40))
		draw_arc(center, r, 0, TAU, 20, Colors.INK, max(0.5, pr._s(0.6)), true)
		draw_circle(center, r * 0.20, Colors.INK_2)
		draw_arc(center, r * 0.70, PI * 0.2, PI * 0.8, 14, Colors.PAPER_2, max(0.4, pr._s(0.5)), true)

	# Скейтборд — горизонтальный овал-«дека» с 4 микро-колёсами.
	func _draw_16bit_skateboard(center: Vector2) -> void:
		var pr := parent_room
		var w: float = pr._s(28.0)
		var h: float = pr._s(7.0)
		# Дека — закруглённый прямоугольник через 2 rect + 2 круга.
		var body := Rect2(center.x - w * 0.5, center.y - h * 0.30, w, h * 0.60)
		draw_rect(body, Colors.MAGENTA_2, true)
		draw_circle(Vector2(body.position.x, center.y), h * 0.30, Colors.MAGENTA_2)
		draw_circle(Vector2(body.end.x, center.y), h * 0.30, Colors.MAGENTA_2)
		# Декор-полоска на деке — sprayed-graffiti style (тонкая бирюзовая полоса).
		draw_rect(Rect2(body.position.x + w * 0.10, center.y - h * 0.05, w * 0.80, h * 0.15), Colors.LIME, true)
		draw_rect(Rect2(body.position.x + w * 0.10, center.y - h * 0.05, w * 0.80, h * 0.15), Colors.INK, false, max(0.3, pr._s(0.3)))
		# 4 колеса.
		var wheel_r: float = max(1.0, pr._s(1.5))
		var wheel_y: float = center.y + h * 0.30
		draw_circle(Vector2(center.x - w * 0.40, wheel_y), wheel_r, Colors.INK)
		draw_circle(Vector2(center.x - w * 0.25, wheel_y), wheel_r, Colors.INK)
		draw_circle(Vector2(center.x + w * 0.25, wheel_y), wheel_r, Colors.INK)
		draw_circle(Vector2(center.x + w * 0.40, wheel_y), wheel_r, Colors.INK)
		# «Trucks» — серая ось.
		draw_line(Vector2(center.x - w * 0.40, wheel_y - h * 0.05), Vector2(center.x - w * 0.25, wheel_y - h * 0.05), Colors.INK_SOFT, max(0.5, pr._s(0.6)))
		draw_line(Vector2(center.x + w * 0.25, wheel_y - h * 0.05), Vector2(center.x + w * 0.40, wheel_y - h * 0.05), Colors.INK_SOFT, max(0.5, pr._s(0.6)))

	# Банка газировки 90-х — вертикальный овал с logo-tilt, чуть наклонена.
	func _draw_16bit_soda_can(center: Vector2) -> void:
		var pr := parent_room
		var w: float = pr._s(7.0)
		var h: float = pr._s(14.0)
		# Тело банки.
		var body := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_rect(body, Colors.MAGENTA_2, true)
		draw_rect(body, Colors.INK, false, max(0.5, pr._s(0.6)))
		# Серебристая верхняя крышка.
		draw_rect(Rect2(body.position.x, body.position.y - pr._s(0.5), w, pr._s(1.5)), Colors.PAPER_3, true)
		draw_rect(Rect2(body.position.x, body.position.y - pr._s(0.5), w, pr._s(1.5)), Colors.INK, false, max(0.4, pr._s(0.4)))
		# Открывалка-ушко.
		draw_circle(Vector2(center.x, body.position.y), max(0.5, pr._s(0.7)), Colors.INK_SOFT)
		# Логотип — наклонный белый прямоугольник с tilted письмом (90-е cola аесthetic).
		var logo := Rect2(body.position.x + pr._s(1.0), body.position.y + h * 0.35, body.size.x - pr._s(2.0), pr._s(4.0))
		draw_rect(logo, Colors.PAPER_2, true)
		# 3 диагональные tilted полоски — имитация tilted-logo (Coke/Pepsi 90s).
		for k in 3:
			var lx1: float = logo.position.x + pr._s(0.5) + float(k) * pr._s(1.8)
			var ly1: float = logo.position.y + pr._s(0.5)
			var lx2: float = lx1 + pr._s(1.0)
			var ly2: float = logo.end.y - pr._s(0.5)
			draw_line(Vector2(lx1, ly1), Vector2(lx2, ly2), Colors.MAGENTA_2, max(0.5, pr._s(0.7)))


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
	# Проход 6 / Этап 2 (Внук): pulse_line под mini-bars, динамический текст.
	const PULSE_LINE_Y: float = 82.0
	const STAGE_LETTERS: Dictionary = {
		"design": "Д",
		"code":   "К",
		"art":    "А",
		"sound":  "З",
	}
	var _stage_bar_fills: Dictionary = {}  # stage -> ColorRect (fill, его size.x tween'ится)
	var _stage_bar_frames: Dictionary = {} # stage -> ColorRect (frame, фон)
	# Проход 6 / Этап 2 (Внук): hot stage glow + pulse_line.
	var _pulse_line_label: Label = null
	var _hot_stage: String = ""

	func set_room(room: StudioRoom) -> void:
		_room = room

	func _ready() -> void:
		_build_text()
		_build_stage_bars()
		_build_pulse_line()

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

	# Проход 6 / Этап 2 (Внук): pulse-line (динамическая словесная подсказка) под
	# mini-bars. Раз в ~3 тика подменяется текстом «Сильно идёт дизайн / Тонко с
	# звуком / Команда в потоке» — игрок видит «дыхание проекта» прямо на плакате.
	func _build_pulse_line() -> void:
		_pulse_line_label = Label.new()
		_pulse_line_label.theme_type_variation = "xs"
		_pulse_line_label.add_theme_color_override("font_color", Colors.INK_SOFT)
		_pulse_line_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_pulse_line_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_pulse_line_label.text = ""
		_pulse_line_label.position = Vector2(4.0, PULSE_LINE_Y)
		_pulse_line_label.size = Vector2(StudioRoom.POSTER_W - 8.0, 12.0)
		_pulse_line_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pulse_line_label.clip_text = true
		add_child(_pulse_line_label)

	# Проход 6 / Этап 2 (Внук): подсветка «горячей стадии» — рамка вокруг mini-bar
	# той стадии, которая даёт больше всех quality_per_tick. queue_redraw() —
	# рамка рисуется в _draw поверх ColorRect'ов.
	func set_hot_stage(stage: String) -> void:
		if stage == _hot_stage:
			return
		_hot_stage = stage
		queue_redraw()

	# Проход 6 / Этап 2 (Внук): обновляет текст pulse-line с цветом. Игрок видит
	# «что сейчас тащит / буксует» прямо на плакате, не заходя в project_modal.
	# Fade'ом сглаживаем смену текста, чтобы не «мигало».
	func set_pulse_line(text: String, color: Color) -> void:
		if _pulse_line_label == null or not is_instance_valid(_pulse_line_label):
			return
		_pulse_line_label.add_theme_color_override("font_color", color)
		# Fade-out → text swap → fade-in.
		var tw: Tween = create_tween()
		tw.tween_property(_pulse_line_label, "modulate:a", 0.0, 0.15)
		tw.tween_callback(func():
			if is_instance_valid(_pulse_line_label):
				_pulse_line_label.text = text)
		tw.tween_property(_pulse_line_label, "modulate:a", 1.0, 0.15)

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
		# Проход 6 / Этап 2 (Внук): рамка вокруг «горячей» mini-bar.
		if _hot_stage != "":
			var frame: ColorRect = _stage_bar_frames.get(_hot_stage)
			if frame != null and is_instance_valid(frame):
				var hot_rect := Rect2(frame.position - Vector2(2, 2), frame.size + Vector2(4, 4))
				draw_rect(hot_rect, Colors.LIME_2, false, 2.0)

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
		# Проход 6 / Этап 2 (Внук): сброс «дыхания» проекта на старте.
		_hot_stage = ""
		if _pulse_line_label != null and is_instance_valid(_pulse_line_label):
			_pulse_line_label.text = ""
		queue_redraw()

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
	# Проход 6 / Этап 2 (Внук): кастомная рамка для work-ticks — окрашивается по
	# «качеству тика» (LIME = hot / INK = warm / MAGENTA_2 = cold). Default
	# Colors.INK + 2px — сохраняет вид всех существующих использований (badges,
	# life-event markers, project poster).
	var outline_color: Color = Colors.INK
	var outline_width: float = 2.0

	func _ready() -> void:
		# P6 Этап 3a: декоративный компонент — не блокирует клики.
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r: float = float(diameter) / 2.0
		var center: Vector2 = Vector2(r, r)
		# Sticker shadow — solid offset 3×3.
		draw_circle(center + Vector2(3, 3), r, Color(0, 0, 0, 0.55))
		draw_circle(center, r, color)
		# Outline ring — Проход 6 Этап 2: цвет/ширина настраиваемы для quality-подсветки.
		draw_arc(center, r - outline_width * 0.5, 0, TAU, 32, outline_color, outline_width, true)


# --- Проход 13 / A3: Speech bubble panel ---
# P20-Hotfix-A: светлый фон Color(1,1,1,0.92), border 1px #2A2A2A, текст #2A2A2A 15px,
# padding 12px, max-width 240px (задаётся снаружи), хвостик та же заливка.
# Размер задаётся снаружи (240×80). Текст wrap'ится по max_w.
class _SpeechBubblePanel extends Control:
	var bubble_text: String = ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func _draw() -> void:
		var w: float = size.x
		# Резервируем 10px снизу под хвостик-треугольник.
		var h: float = size.y - 10.0
		# P20-Hotfix-A: светлый полупрозрачный фон — лёгкая тень.
		var sh_rect := Rect2(Vector2(2, 2), Vector2(w, h))
		draw_rect(sh_rect, Color(0, 0, 0, 0.18), true)
		# Фон — светлый, почти белый (читаемость на тёмной комнате).
		var bg_rect := Rect2(Vector2.ZERO, Vector2(w, h))
		draw_rect(bg_rect, Color(1.0, 1.0, 1.0, 0.92), true)
		# Тёмная рамка 1px.
		draw_rect(bg_rect, Color("#2A2A2A"), false, 1.0)
		# Хвостик — треугольник по центру низа, та же светлая заливка.
		var tail_cx: float = w * 0.5
		var tail_pts := PackedVector2Array([
			Vector2(tail_cx - 8.0, h),
			Vector2(tail_cx + 8.0, h),
			Vector2(tail_cx, h + 10.0),
		])
		draw_colored_polygon(tail_pts, Color(1.0, 1.0, 1.0, 0.92))
		draw_polyline(PackedVector2Array([tail_pts[0], tail_pts[2], tail_pts[1]]), Color("#2A2A2A"), 1.0)
		# P20-Hotfix-A: шрифт 15px (было 10px), тёмный текст, padding 12px.
		if bubble_text == "":
			return
		var font: Font = get_theme_default_font()
		var font_size: int = 15
		var padding_x: float = 12.0
		var padding_y: float = 8.0
		var max_w: float = w - padding_x * 2.0
		# Разбиваем текст на строки вручную (wrap by max_w).
		var words: PackedStringArray = bubble_text.split(" ")
		var lines: PackedStringArray = PackedStringArray()
		var line: String = ""
		for word in words:
			var test_line: String = (line + " " + word).strip_edges() if line != "" else word
			if font.get_string_size(test_line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_w and line != "":
				lines.append(line)
				line = word
			else:
				line = test_line
		if line != "":
			lines.append(line)
		# Рисуем строки (макс 3). Тёмный текст.
		var line_h: float = float(font_size) + 4.0
		var total_lines: int = min(lines.size(), 3)
		var text_block_h: float = float(total_lines) * line_h
		var start_y: float = padding_y + (h - padding_y * 2.0 - text_block_h) * 0.5 + float(font_size)
		for i in total_lines:
			draw_string(font, Vector2(padding_x, start_y + float(i) * line_h), lines[i], HORIZONTAL_ALIGNMENT_LEFT, max_w, font_size, Color("#2A2A2A"))
