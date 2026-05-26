extends CanvasLayer

# FeedbackLayer — Проход 9 / Этап 3 (визуальный отклик).
# Autoload "Feedback". Добавляет пропущенные визуальные откликов которых не было
# в phase_0_ui: era-toast и morale-milestone-toast.
#
# НЕ дублирует:
#   - pulse chip + floating delta (реализованы в phase_0_ui._pulse_chip + _spawn_floating_delta)
#   - money/rep/hype/fan signal handlers (уже в phase_0_ui)
#   - unlock_acquired toast (уже в phase_0_ui._on_unlock_acquired)
#   - release sparkle (уже в studio_room._play_release_celebration)
#   - audio (уже в audio.gd P8-S2)
#   - onboarding toast'ы (уже в phase_0_ui P2-S5)
#
# Публичный API:
#   Feedback.toast(text, kind)        — показать toast. kind: "info"/"good"/"bad"/"era"
#   Feedback.set_chip_refs(refs)      — принять refs от phase_0_ui (для будущих cross-layer
#                                       интеграций; сейчас не используется — pulse уже в phase_0_ui)
#
# Регистрация сигналов в _ready:
#   TimeManager.tick         → _on_week_tick (era polling)
#   GameState.morale_changed → _on_morale_changed (high/low threshold toast'ы)

# --- Константы ---

# Toast-геометрия — та же позиция что и в phase_0_ui._build_toast_stack.
const TOAST_OFFSET_TOP:  float = 76.0   # сразу под HUD-баром
const TOAST_WIDTH:       float = 480.0  # немного шире phase_0_ui (480 vs 480) — те же 240 left+right
const TOAST_DURATION:    float = 3.0    # секунды до fade-out
const TOAST_MAX_STACK:   int   = 2      # max одновременных toast'ов (своих, не считая phase_0_ui)
const TOAST_DEBOUNCE_MS: int   = 500    # дебаунс на одинаковый текст

# Morale thresholds для milestone toast'ов.
const MORALE_HIGH_THRESHOLD: float = 90.0
const MORALE_LOW_THRESHOLD:  float = 20.0
# Cooldown между повторными milestone toast'ами для одного сотрудника (в неделях).
const MORALE_MILESTONE_COOLDOWN_WEEKS: int = 8

# --- Состояние ---

var _toast_stack: VBoxContainer
var _toasts: Array[Control] = []
var _last_toast_text: String = ""
var _last_toast_ms:   int   = 0

# Era tracking — детектируем смену эры для toast'а.
# phase_0_ui уже показывает EraWash + звук. Мы только добавляем текстовый toast.
var _last_era_id: String = ""

# Morale milestones: emp_id → {high_last_week, low_last_week}
# Предотвращает спам при каждом тике если мораль колеблется у порога.
var _morale_milestone_state: Dictionary = {}

# chip refs от phase_0_ui (сейчас не используются — pulse уже там)
var _chip_refs: Dictionary = {}

# Проход 13 / MediaTrends — последний показанный media event id (дедупликация).
var _last_media_event_id: String = ""


# ===========================================================================
# Autoload lifecycle
# ===========================================================================

func _ready() -> void:
	# CanvasLayer поверх всего UI — layer 10 (выше standard UI layer 0..5).
	layer = 10
	_build_toast_stack()

	# Подписки — через has_signal guard для безопасности при headless.
	if Engine.has_singleton("TimeManager") or TimeManager != null:
		TimeManager.tick.connect(_on_week_tick)
	if Engine.has_singleton("GameState") or GameState != null:
		GameState.morale_changed.connect(_on_morale_changed)

	# Проход 13 / MediaTrends — подписка на MediaMultipliers сигналы.
	# MediaMultipliers регистрируется как autoload после AntigravityContent.
	if Engine.has_singleton("MediaMultipliers") or MediaMultipliers != null:
		MediaMultipliers.media_event_started.connect(_on_media_event_started)
		MediaMultipliers.decade_trend_changed.connect(_on_decade_trend_changed)


# ===========================================================================
# Публичный API
# ===========================================================================

# Показать toast. kind: "info" / "good" / "bad" / "era".
func toast(text: String, kind: String = "info") -> void:
	_show_toast(text, kind)


# Принять chip refs от phase_0_ui. Сейчас pulse реализован внутри phase_0_ui,
# поэтому метод — no-op. Оставлен для будущей интеграции.
func set_chip_refs(refs: Dictionary) -> void:
	_chip_refs = refs


# ===========================================================================
# Signal handlers
# ===========================================================================

# Еженедельный тик — проверяем смену эры для toast'а.
# phase_0_ui делает то же самое (_on_week_tick → _play_era_wash) и показывает
# визуальный wash + звук. Мы добавляем текстовый toast «Новая эпоха: X».
func _on_week_tick(_week: int) -> void:
	var era: Dictionary = EraManager.current_era()
	var era_id: String  = String(era.get("id", ""))
	if era_id == "":
		return
	# Инициализация при первом тике — не показывать toast для стартовой эпохи.
	if _last_era_id == "":
		_last_era_id = era_id
		return
	if era_id != _last_era_id:
		var era_name: String = String(era.get("name", era_id))
		_show_toast("Новая эпоха: %s" % era_name, "era")
		_last_era_id = era_id


# Мораль сотрудника изменилась — проверяем milestone порог ≥90 / ≤20.
# phase_0_ui показывает pulse + toast только при absf(delta) >= 10.
# Мы дополняем: toast когда мораль ПЕРЕСЕКАЕТ порог (не при каждом тике).
func _on_morale_changed(employee: Employee, _delta: float, _reason: String) -> void:
	if employee == null:
		return
	var emp_id: String  = employee.id
	var morale: float   = employee.morale
	var cur_week: int   = TimeManager.current_week

	# Инициализация записи для нового сотрудника.
	if not _morale_milestone_state.has(emp_id):
		_morale_milestone_state[emp_id] = {"high_last_week": -999, "low_last_week": -999}

	var state: Dictionary = _morale_milestone_state[emp_id]

	# High morale milestone: мораль >= 90.
	if morale >= MORALE_HIGH_THRESHOLD:
		var last_high: int = int(state.get("high_last_week", -999))
		if (cur_week - last_high) >= MORALE_MILESTONE_COOLDOWN_WEEKS:
			_show_toast("%s — высокий боевой дух" % employee.employee_name, "good")
			state["high_last_week"] = cur_week
			_morale_milestone_state[emp_id] = state

	# Low morale milestone: мораль <= 20.
	if morale <= MORALE_LOW_THRESHOLD:
		var last_low: int = int(state.get("low_last_week", -999))
		if (cur_week - last_low) >= MORALE_MILESTONE_COOLDOWN_WEEKS:
			_show_toast("%s — мораль падает" % employee.employee_name, "bad")
			state["low_last_week"] = cur_week
			_morale_milestone_state[emp_id] = state


# ===========================================================================
# Проход 13 / MediaTrends signal handlers
# ===========================================================================

# Новое media event активировано — показываем «warning» toast.
# kind="warning" = оранжевая граница (между bad и era), ненавязчивый но заметный.
func _on_media_event_started(event_data: Dictionary) -> void:
	var event_id: String = str(event_data.get("id", ""))
	# Дедупликация — один toast на событие.
	if event_id != "" and event_id == _last_media_event_id:
		return
	_last_media_event_id = event_id

	var name_str: String = str(event_data.get("name", ""))
	if name_str.is_empty():
		return

	# Формируем список жанров для toast'а.
	var multipliers: Dictionary = event_data.get("multipliers", {})
	var genre_hint: String = ""
	if not multipliers.is_empty():
		var genres: Array = multipliers.keys()
		genre_hint = ", ".join(genres.slice(0, 2))  # max 2 жанра, не перегружать строку
		if multipliers.size() > 2:
			genre_hint += " и др."

	var text: String = "Культурный хит: «%s»" % name_str
	if genre_hint != "":
		text += " — %s в моде" % genre_hint

	_show_toast(text, "warning")


# Смена тренда десятилетия — низкоприоритетный «trend» toast (приглушённый).
func _on_decade_trend_changed(trend_data: Dictionary) -> void:
	var trend_text: String = str(trend_data.get("text", ""))
	if trend_text.is_empty():
		return
	# Обрезаем до первого предложения для toast'а — не перегружать.
	var dot_idx: int = trend_text.find(".")
	var short_text: String = trend_text.substr(0, dot_idx + 1) if dot_idx > 0 else trend_text.substr(0, 80)
	_show_toast("Тренд: " + short_text, "trend")


# ===========================================================================
# Toast — собственная реализация для CanvasLayer overlay
# ===========================================================================

func _build_toast_stack() -> void:
	_toast_stack = VBoxContainer.new()
	_toast_stack.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_toast_stack.anchor_left  = 0.5
	_toast_stack.anchor_right = 0.5
	_toast_stack.anchor_top   = 0.0
	_toast_stack.anchor_bottom = 0.0
	_toast_stack.offset_top   = TOAST_OFFSET_TOP + 36.0  # чуть ниже phase_0_ui stack
	_toast_stack.offset_left  = -TOAST_WIDTH / 2.0
	_toast_stack.offset_right = TOAST_WIDTH / 2.0
	_toast_stack.add_theme_constant_override("separation", Spacing.SPACE_2)
	_toast_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_stack.alignment    = BoxContainer.ALIGNMENT_CENTER
	add_child(_toast_stack)


func _show_toast(text: String, kind: String) -> void:
	if text.is_empty() or _toast_stack == null:
		return
	# Дебаунс одинаковых сообщений.
	var now_ms: int = Time.get_ticks_msec()
	if text == _last_toast_text and (now_ms - _last_toast_ms) < TOAST_DEBOUNCE_MS:
		return
	_last_toast_text = text
	_last_toast_ms   = now_ms

	# Максимум TOAST_MAX_STACK — убираем старый.
	if _toasts.size() >= TOAST_MAX_STACK:
		_fast_dismiss(_toasts[0])

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	# Stylebox из design-системы (warm-paper + цветная граница по kind).
	var sb := _make_toast_sb(kind)
	panel.add_theme_stylebox_override("panel", sb)

	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	lbl.add_theme_color_override("font_color", Colors.INK)
	lbl.add_theme_constant_override("outline_size", 0)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lbl)

	panel.modulate.a = 0.0
	panel.scale = Vector2(0.94, 0.94)
	_toast_stack.add_child(panel)
	_toasts.append(panel)

	# Pivot для scale.
	await get_tree().process_frame
	if not is_instance_valid(panel):
		return
	panel.pivot_offset = panel.size / 2.0

	var tw_in: Tween = create_tween().set_parallel(true)
	tw_in.tween_property(panel, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw_in.tween_property(panel, "scale",      Vector2.ONE, Spacing.MOTION_BASE)

	var tw_out: Tween = create_tween()
	tw_out.tween_interval(TOAST_DURATION)
	tw_out.tween_property(panel, "modulate:a", 0.0, Spacing.MOTION_SLOW)
	tw_out.parallel().tween_property(panel, "position:y", panel.position.y - 12.0, Spacing.MOTION_SLOW)
	tw_out.tween_callback(func(): _remove_toast(panel))
	panel.set_meta("dismiss_tween", tw_out)


func _fast_dismiss(panel: Control) -> void:
	if not is_instance_valid(panel):
		return
	if panel.has_meta("dismiss_tween"):
		var prev: Variant = panel.get_meta("dismiss_tween")
		if prev is Tween:
			(prev as Tween).kill()
	var tw: Tween = create_tween()
	tw.tween_property(panel, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_callback(func(): _remove_toast(panel))


func _remove_toast(panel: Control) -> void:
	_toasts.erase(panel)
	if is_instance_valid(panel):
		panel.queue_free()


# Stylebox для toast по kind. Warm-paper bg + цветная граница.
func _make_toast_sb(kind: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.corner_radius_top_left     = Spacing.R_MD
	sb.corner_radius_top_right    = Spacing.R_MD
	sb.corner_radius_bottom_left  = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.content_margin_left   = Spacing.SPACE_3
	sb.content_margin_right  = Spacing.SPACE_3
	sb.content_margin_top    = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	# Граница по kind.
	sb.border_width_left   = 2
	sb.border_width_right  = 2
	sb.border_width_top    = 2
	sb.border_width_bottom = 2
	match kind:
		"good":
			sb.border_color = Colors.LIME_2
		"bad":
			sb.border_color = Colors.MAGENTA_2
		"era":
			sb.border_color = Colors.MUSTARD_2
		"warning":
			# P10-S3: оранжевый — предупреждение (между bad-magenta и era-mustard).
			sb.border_color = Color(0.9, 0.55, 0.1)
		"trend":
			# Проход 13 / MediaTrends: приглушённый синевато-серый — фоновый контекст,
			# не срочность. Слабее "info", чтобы не конкурировать с era/good/bad.
			sb.border_color = Color(0.5, 0.6, 0.72)
			sb.bg_color = Color(Colors.PAPER_2.r, Colors.PAPER_2.g, Colors.PAPER_2.b, 0.85)
		_:  # "info"
			sb.border_color = Colors.INK_FAINT
	return sb
