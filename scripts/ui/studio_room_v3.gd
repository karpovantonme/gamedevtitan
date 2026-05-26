class_name StudioRoomV3
extends Control

# Проход 14 / Поток B — Studio Room v3 fullscreen.
#
# Концепт-источник: design/artdir-v2-handoff/preview/studio-room-v3.html.
# Open: phase_0_ui создаёт StudioRoomV3, add_child, show() — стандартный паттерн
# fullscreen-overlay (как PressRoom, P15-B).
# Close: ESC / клик по scrim / кнопка ✕ → dismissed.emit() → phase_0_ui убирает.
#
# Layout (3-column grid поверх scrim):
#   ┌── Header (title «Студия · комнатка» + close ✕) ────────────┐
#   ├── 360px ──┬── 1fr (scene) ──┬── 380px ──────────────────┤
#   │ дόсье    │ StudioRoom        │ Прогресс + Отношения        │
#   │ сотруд.  │ (compact instance) │                            │
#   └──────────┴───────────────────┴────────────────────────────┘
#
# Левая колонка — person-cards:
#   avatar | имя | psychotype-badge | скиллы Д/К/А/З | мораль bar | stress bar
#   + флажок «На больничном» при is_on_sick_leave.
#
# Центр — embedded StudioRoom (новый экземпляр, compact mode = текущий код).
# Все speech bubbles / work-ticks / era-overlays переиспользуются как есть.
#
# Правая колонка — две карточки:
#   1) В работе: 4 stage-bars + неделя X/Y
#   2) Отношения: попарные значения synergy + флаг конфликта (active_conflicts)
#
# Backward-compat:
# - Старый studio_room.gd в центре main UI не трогается — он работает в compact mode.
# - V3 = ОТДЕЛЬНЫЙ instance StudioRoom в центральной панели.
# - При закрытии V3 — instance уничтожается, основной studio_room в main UI остаётся.

signal dismissed()

const LEFT_COL_W: int = 360
const RIGHT_COL_W: int = 380
const HEADER_H: int = 90
const STAGES: Array[String] = ["design", "code", "art", "sound"]
const STAGE_LABELS: Dictionary = {
	"design": "Дизайн",
	"code":   "Код",
	"art":    "Арт",
	"sound":  "Звук",
}

# P14-A: маппинг psychotype → отображаемая метка (вне default Dictionary).
const PSYCHOTYPE_LABELS: Dictionary = {
	"loner":         "одиночка",
	"talker":        "говорун",
	"pessimist":     "пессимист",
	"optimist":      "оптимист",
	"perfectionist": "перфекционист",
	"sprinter":      "спринтер",
}

# Stress индикация:
# < 50  → LIME (норма)
# 50..89 → MUSTARD (предупреждение)
# >= 90 → MAGENTA (красный + пульсация — обработана отдельным tween'ом)
const STRESS_WARN_THRESHOLD: int = 50
const STRESS_DANGER_THRESHOLD: int = 90

var _scrim: ColorRect
var _header_panel: PanelContainer
var _left_scroll: ScrollContainer
var _left_box: VBoxContainer
var _center_panel: PanelContainer
var _right_box: VBoxContainer
var _embedded_room: StudioRoom

# Per-employee card refs (для refresh без полного rebuild).
# emp_id → Dictionary { card, mood_bar, stress_bar, stress_label, sick_pill, stats_line }
var _person_cards: Dictionary = {}

# Right column cached labels (для тиков).
var _project_title_label: Label
var _project_meta_label: Label
var _stage_bar_fills: Dictionary = {}  # stage → ColorRect (заполнение в bar)
var _stage_pct_labels: Dictionary = {} # stage → Label
var _relations_box: VBoxContainer
var _no_project_label: Label
# Synergy summary row («Синергия команды: +0.3» и т.п.).
var _synergy_summary_label: Label

# P14-A pulsing tween for stress >= 90.
var _stress_pulse_tween: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Полное растягивание по родителю (phase_0_ui).
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_layout()
	_refresh_all()
	# Подписки — обновляем UI на сигналах от GameState/TimeManager.
	GameState.team_changed.connect(_on_team_changed)
	GameState.project_started.connect(_on_project_event)
	GameState.project_progressed.connect(_on_project_event)
	GameState.project_released.connect(_on_project_event_no_arg)
	GameState.morale_changed.connect(_on_morale_changed)
	TimeManager.tick.connect(_on_week_tick)
	# Запускаем pulsing для stress >= 90 (если есть кого-то).
	_start_stress_pulse_if_needed()


func _exit_tree() -> void:
	if _stress_pulse_tween != null and _stress_pulse_tween.is_running():
		_stress_pulse_tween.kill()


# ESC закрывает overlay. Не trapим Space / Enter — пусть проходят дальше.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
			_dismiss()
			get_viewport().set_input_as_handled()


func _build_layout() -> void:
	# Scrim — paper фон поверх HUD. Не прозрачный (как требует fullscreen v3).
	_scrim = ColorRect.new()
	_scrim.color = Colors.PAPER  # paper не ink — v3 это **fullscreen**, не модал
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)

	# Top-margin контейнер для всего layout (отступы от краёв экрана).
	var outer_margin := MarginContainer.new()
	outer_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	outer_margin.add_theme_constant_override("margin_top",    Spacing.SPACE_6)
	outer_margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_6)
	outer_margin.add_theme_constant_override("margin_left",   Spacing.SPACE_6)
	outer_margin.add_theme_constant_override("margin_right",  Spacing.SPACE_6)
	outer_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(outer_margin)

	# Главный VBox: header сверху, body снизу.
	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", Spacing.SPACE_5)
	root_vbox.mouse_filter = Control.MOUSE_FILTER_PASS
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer_margin.add_child(root_vbox)

	# === HEADER ==============================================================
	_header_panel = _make_card_panel()
	_header_panel.custom_minimum_size = Vector2(0, HEADER_H)
	_header_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(_header_panel)
	var hdr_margin := MarginContainer.new()
	hdr_margin.add_theme_constant_override("margin_top",    Spacing.SPACE_3)
	hdr_margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_3)
	hdr_margin.add_theme_constant_override("margin_left",   Spacing.SPACE_6)
	hdr_margin.add_theme_constant_override("margin_right",  Spacing.SPACE_6)
	_header_panel.add_child(hdr_margin)
	var hdr_hbox := HBoxContainer.new()
	hdr_hbox.add_theme_constant_override("separation", Spacing.SPACE_4)
	hdr_margin.add_child(hdr_hbox)
	# Title-блок (имя + sub).
	var hdr_titles := VBoxContainer.new()
	hdr_titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_titles.add_theme_constant_override("separation", 2)
	hdr_hbox.add_child(hdr_titles)
	var title_lbl := Label.new()
	title_lbl.text = "Студия · комнатка"
	title_lbl.add_theme_font_size_override("font_size", Spacing.FS_H2)
	title_lbl.add_theme_color_override("font_color", Colors.INK)
	hdr_titles.add_child(title_lbl)
	var sub_lbl := Label.new()
	sub_lbl.text = _build_sub_text()
	sub_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	sub_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	sub_lbl.name = "SubLabel"
	hdr_titles.add_child(sub_lbl)
	# Close ✕ — справа.
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.add_theme_font_size_override("font_size", Spacing.FS_H2)
	close_btn.custom_minimum_size = Vector2(48, 48)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(_dismiss)
	close_btn.tooltip_text = "Закрыть (Esc)"
	hdr_hbox.add_child(close_btn)

	# === BODY (3 columns) ====================================================
	var body_hbox := HBoxContainer.new()
	body_hbox.add_theme_constant_override("separation", Spacing.SPACE_4)
	body_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(body_hbox)

	# --- LEFT — досье (vertical scroll) -----------------------------
	_left_scroll = ScrollContainer.new()
	_left_scroll.custom_minimum_size = Vector2(LEFT_COL_W, 0)
	_left_scroll.size_flags_horizontal = Control.SIZE_FILL
	_left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	body_hbox.add_child(_left_scroll)
	_left_box = VBoxContainer.new()
	_left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_box.add_theme_constant_override("separation", Spacing.SPACE_3)
	_left_scroll.add_child(_left_box)

	# --- CENTER — embedded StudioRoom -----------------------------------
	_center_panel = _make_card_panel()
	_center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_center_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_center_panel.clip_contents = true
	body_hbox.add_child(_center_panel)
	_embedded_room = StudioRoom.new()
	_embedded_room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_embedded_room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Embedded room эмиттит свой employee_clicked — пробрасываем дальше.
	_embedded_room.employee_clicked.connect(_on_embedded_employee_clicked)
	_center_panel.add_child(_embedded_room)

	# --- RIGHT — прогресс + отношения ----------------------------------
	_right_box = VBoxContainer.new()
	_right_box.custom_minimum_size = Vector2(RIGHT_COL_W, 0)
	_right_box.size_flags_horizontal = Control.SIZE_FILL
	_right_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_box.add_theme_constant_override("separation", Spacing.SPACE_3)
	body_hbox.add_child(_right_box)
	_build_right_column()


# --- Сборка карточек ---------------------------------------------------------

func _make_card_panel() -> PanelContainer:
	# Paper card в стиле Артдира v3: PAPER_2 bg, INK border 2.5px, тень.
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Colors.PAPER_2
	style.border_color = Colors.INK
	style.set_border_width_all(Spacing.BORDER_W)
	style.corner_radius_top_left     = Spacing.R_LG
	style.corner_radius_top_right    = Spacing.R_LG
	style.corner_radius_bottom_left  = Spacing.R_LG
	style.corner_radius_bottom_right = Spacing.R_LG
	style.shadow_color = Colors.INK
	style.shadow_offset = Spacing.SHADOW_OFFSET
	style.shadow_size = 0
	card.add_theme_stylebox_override("panel", style)
	return card


func _build_sub_text() -> String:
	var era_label: String = ""
	var era: Dictionary = EraManager.current_era()
	era_label = String(era.get("name", "Заря"))
	var year: int = TimeManager.get_year()
	var week_in_year: int = (TimeManager.current_week % TimeManager.WEEKS_PER_YEAR) + 1
	return "live view · v3 · %s · %d г., нед %d" % [era_label, year, week_in_year]


# --- Left column (досье сотрудников) -----------------------------------------

func _rebuild_left_column() -> void:
	# Cleanup
	for child in _left_box.get_children():
		(child as Node).queue_free()
	_person_cards.clear()
	for emp in GameState.team:
		var card: Dictionary = _make_person_card(emp)
		_left_box.add_child(card["card"] as Control)
		_person_cards[emp.id] = card


func _make_person_card(emp: Employee) -> Dictionary:
	var card := _make_card_panel()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top",    Spacing.SPACE_4)
	margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_4)
	margin.add_theme_constant_override("margin_left",   Spacing.SPACE_4)
	margin.add_theme_constant_override("margin_right",  Spacing.SPACE_4)
	card.add_child(margin)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_4)
	margin.add_child(hbox)

	# --- Avatar 80×80 (как в концепте Артдира) --------------------------------
	var avatar_wrap := PanelContainer.new()
	avatar_wrap.custom_minimum_size = Vector2(80, 80)
	var av_style := StyleBoxFlat.new()
	av_style.bg_color = Colors.PAPER_3
	av_style.border_color = Colors.INK
	av_style.set_border_width_all(Spacing.BORDER_W)
	av_style.corner_radius_top_left     = 40
	av_style.corner_radius_top_right    = 40
	av_style.corner_radius_bottom_left  = 40
	av_style.corner_radius_bottom_right = 40
	avatar_wrap.add_theme_stylebox_override("panel", av_style)
	hbox.add_child(avatar_wrap)
	var av_path: String = _avatar_path_for(emp)
	if av_path != "" and ResourceLoader.exists(av_path):
		var tex := TextureRect.new()
		tex.texture = load(av_path)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.custom_minimum_size = Vector2(76, 76)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		avatar_wrap.add_child(tex)
	else:
		var lbl := Label.new()
		lbl.text = emp.employee_name.substr(0, 1).to_upper()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", Spacing.FS_H3)
		avatar_wrap.add_child(lbl)

	# --- Info column ----------------------------------------------------------
	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", 4)
	hbox.add_child(info_vbox)

	# Имя + psychotype-pill в одной строке.
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	info_vbox.add_child(name_row)
	var name_lbl := Label.new()
	name_lbl.text = emp.employee_name
	name_lbl.add_theme_font_size_override("font_size", Spacing.FS_H3)
	name_lbl.add_theme_color_override("font_color", Colors.INK)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_lbl)
	# Psychotype pill (если есть).
	if emp.psychotype != "":
		var pill := _make_psycho_pill(emp.psychotype)
		name_row.add_child(pill)

	# Скиллы Д/К/А/З.
	var stats_line := _make_stats_line(emp)
	info_vbox.add_child(stats_line)

	# Мораль bar.
	var mood_label_row := HBoxContainer.new()
	mood_label_row.add_theme_constant_override("separation", Spacing.SPACE_1)
	info_vbox.add_child(mood_label_row)
	var mood_tag := Label.new()
	mood_tag.text = "мораль"
	mood_tag.add_theme_font_size_override("font_size", Spacing.FS_XS)
	mood_tag.add_theme_color_override("font_color", Colors.INK_FAINT)
	mood_tag.custom_minimum_size = Vector2(50, 0)
	mood_label_row.add_child(mood_tag)
	var mood_bar := _make_progress_bar(int(emp.morale), Colors.LIME, Colors.LIME_2)
	mood_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mood_label_row.add_child(mood_bar)
	var mood_val := Label.new()
	mood_val.text = "%d" % int(emp.morale)
	mood_val.add_theme_font_size_override("font_size", Spacing.FS_XS)
	mood_val.add_theme_color_override("font_color", Colors.INK_SOFT)
	mood_val.custom_minimum_size = Vector2(28, 0)
	mood_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mood_label_row.add_child(mood_val)

	# Stress bar (P14-A).
	var stress_label_row := HBoxContainer.new()
	stress_label_row.add_theme_constant_override("separation", Spacing.SPACE_1)
	info_vbox.add_child(stress_label_row)
	var stress_tag := Label.new()
	stress_tag.text = "стресс"
	stress_tag.add_theme_font_size_override("font_size", Spacing.FS_XS)
	stress_tag.add_theme_color_override("font_color", Colors.INK_FAINT)
	stress_tag.custom_minimum_size = Vector2(50, 0)
	stress_label_row.add_child(stress_tag)
	var stress_color: Color = _stress_color_for(emp.stress)
	var stress_color_dark: Color = _stress_color_dark_for(emp.stress)
	var stress_bar := _make_progress_bar(emp.stress, stress_color, stress_color_dark)
	stress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stress_bar.name = "StressBar"  # для refresh
	stress_label_row.add_child(stress_bar)
	var stress_val := Label.new()
	stress_val.text = "%d" % emp.stress
	stress_val.add_theme_font_size_override("font_size", Spacing.FS_XS)
	stress_val.add_theme_color_override("font_color", Colors.INK_SOFT)
	stress_val.custom_minimum_size = Vector2(28, 0)
	stress_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stress_label_row.add_child(stress_val)

	# Sick-leave flag (P14-A).
	var sick_pill: Label = null
	if emp.is_on_sick_leave():
		sick_pill = _make_sick_pill(emp)
		info_vbox.add_child(sick_pill)

	return {
		"card": card,
		"name_label": name_lbl,
		"stats_line": stats_line,
		"mood_bar": mood_bar,
		"mood_value_label": mood_val,
		"stress_bar": stress_bar,
		"stress_value_label": stress_val,
		"sick_pill": sick_pill,
		"info_vbox": info_vbox,
	}


func _make_psycho_pill(psychotype: String) -> PanelContainer:
	var pill := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Colors.VIOLET_TINT
	style.border_color = Colors.VIOLET_2
	style.set_border_width_all(1)
	style.corner_radius_top_left     = Spacing.R_PILL
	style.corner_radius_top_right    = Spacing.R_PILL
	style.corner_radius_bottom_left  = Spacing.R_PILL
	style.corner_radius_bottom_right = Spacing.R_PILL
	style.content_margin_left   = 8
	style.content_margin_right  = 8
	style.content_margin_top    = 2
	style.content_margin_bottom = 2
	pill.add_theme_stylebox_override("panel", style)
	var label_text: String = String(PSYCHOTYPE_LABELS.get(psychotype, psychotype))
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", Spacing.FS_XS)
	lbl.add_theme_color_override("font_color", Colors.VIOLET_2)
	pill.add_child(lbl)
	return pill


func _make_sick_pill(emp: Employee) -> Label:
	var lbl := Label.new()
	lbl.text = "🏥 На больничном до недели %d" % emp.absent_until_week
	lbl.add_theme_font_size_override("font_size", Spacing.FS_XS)
	lbl.add_theme_color_override("font_color", Colors.MAGENTA_2)
	lbl.name = "SickPill"
	return lbl


func _make_stats_line(emp: Employee) -> HBoxContainer:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	hbox.name = "StatsLine"
	for stage in STAGES:
		var pill := _make_skill_pill(stage, emp.skill_for(stage))
		hbox.add_child(pill)
	return hbox


func _make_skill_pill(stage: String, value: float) -> PanelContainer:
	var pill := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Colors.PAPER_3
	style.border_color = Colors.for_stage(stage)
	style.set_border_width_all(1)
	style.corner_radius_top_left     = Spacing.R_SM
	style.corner_radius_top_right    = Spacing.R_SM
	style.corner_radius_bottom_left  = Spacing.R_SM
	style.corner_radius_bottom_right = Spacing.R_SM
	style.content_margin_left   = 6
	style.content_margin_right  = 6
	style.content_margin_top    = 2
	style.content_margin_bottom = 2
	pill.add_theme_stylebox_override("panel", style)
	var lbl := Label.new()
	lbl.text = "%s %d" % [_stage_glyph(stage), int(round(value * 100.0))]
	lbl.add_theme_font_size_override("font_size", Spacing.FS_XS)
	lbl.add_theme_color_override("font_color", Colors.INK)
	pill.add_child(lbl)
	return pill


func _stage_glyph(stage: String) -> String:
	match stage:
		"design": return "Д"
		"code":   return "К"
		"art":    return "А"
		"sound":  return "З"
		_:        return "·"


# Прогресс-полоска (max=100), как mini-bar. value уже в 0..100 шкале.
func _make_progress_bar(value: int, fill_color: Color, _fill_dark: Color) -> Control:
	# Используем PanelContainer + ColorRect внутри MarginContainer.
	# Не используем ProgressBar — нет fine-control над color/border.
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, 8)
	# Background.
	var bg := ColorRect.new()
	bg.color = Colors.PAPER_3
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(bg)
	# Border.
	var border := _BorderRect.new()
	border.set_anchors_preset(Control.PRESET_FULL_RECT)
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(border)
	# Fill — отдельный ColorRect, прямоугольник пропорциональной ширины.
	var fill := ColorRect.new()
	fill.color = fill_color
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.name = "Fill"
	# Set fill via deferred size update on parent resize:
	fill.set_meta("fill_value", clamp(value, 0, 100))
	wrap.add_child(fill)
	# resize hook
	wrap.resized.connect(func() -> void: _update_bar_fill(wrap))
	# Initial sizing — call deferred (после первого layout).
	call_deferred("_update_bar_fill", wrap)
	return wrap


func _update_bar_fill(wrap: Control) -> void:
	if wrap == null or not is_instance_valid(wrap):
		return
	var fill: ColorRect = wrap.get_node_or_null("Fill") as ColorRect
	if fill == null:
		return
	var v: int = int(wrap.get_node_or_null("Fill").get_meta("fill_value", 0))
	fill.size = Vector2(wrap.size.x * float(v) / 100.0, wrap.size.y)
	fill.position = Vector2.ZERO


func _stress_color_for(stress: int) -> Color:
	if stress >= STRESS_DANGER_THRESHOLD:
		return Colors.MAGENTA
	if stress >= STRESS_WARN_THRESHOLD:
		return Colors.MUSTARD
	return Colors.LIME


func _stress_color_dark_for(stress: int) -> Color:
	if stress >= STRESS_DANGER_THRESHOLD:
		return Colors.MAGENTA_2
	if stress >= STRESS_WARN_THRESHOLD:
		return Colors.MUSTARD_2
	return Colors.LIME_2


# Avatar path — используем helper из StudioRoom (он уже public-ish, оба классы
# понимают одинаковый ассет-маппинг). Мы вызываем через _embedded_room — это
# instance StudioRoom, но методы _avatar_svg_for / _avatar_png_for приватные.
# Дублируем минимальную копию здесь, чтобы не зависеть от приватного API.
func _avatar_path_for(emp: Employee) -> String:
	# Сначала пробуем era-PNG (если hire_*).
	if emp.id.begins_with("hire_"):
		var era_data: Dictionary = EraManager.current_era()
		var era_id: String = String(era_data.get("id", "era_dawn"))
		var era_n: int = _era_idx(era_id)
		if era_n > 0:
			var spec: String = _dominant_spec(emp)
			var direct: String = "res://assets/generated/evolution/avatars/avatar_%s_era%d.png" % [spec, era_n]
			if ResourceLoader.exists(direct):
				return direct
	# Стартёры — фиксированные.
	const STARTER_OVERRIDES: Dictionary = {
		"starter_1": "res://assets/generated/characters/avatar_designer_m_01.png",
		"starter_2": "res://assets/generated/characters/avatar_coder_m_01.png",
	}
	if STARTER_OVERRIDES.has(emp.id):
		var p: String = String(STARTER_OVERRIDES[emp.id])
		if ResourceLoader.exists(p):
			return p
	# Fallback: SVG в assets/characters.
	const SVG_FALLBACK: Array[String] = [
		"res://assets/characters/alisa.svg",
		"res://assets/characters/anya.svg",
		"res://assets/characters/dima.svg",
		"res://assets/characters/igor.svg",
	]
	var h: int = 0
	for c in emp.id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return SVG_FALLBACK[h % SVG_FALLBACK.size()]


func _era_idx(era_id: String) -> int:
	const ERA_IDX: Dictionary = {
		"era_dawn":   1,
		"era_8bit":   2,
		"era_16bit":  3,
		"era_3d":     4,
		"era_online": 5,
		"era_modern": 6,
	}
	return int(ERA_IDX.get(era_id, 0))


func _dominant_spec(emp: Employee) -> String:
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


# --- Right column (прогресс + отношения) -------------------------------------

func _build_right_column() -> void:
	# 1) Card «В работе» (проект + 4 stage-bars).
	var proj_card := _make_card_panel()
	proj_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_box.add_child(proj_card)
	var proj_margin := MarginContainer.new()
	proj_margin.add_theme_constant_override("margin_top",    Spacing.SPACE_4)
	proj_margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_4)
	proj_margin.add_theme_constant_override("margin_left",   Spacing.SPACE_5)
	proj_margin.add_theme_constant_override("margin_right",  Spacing.SPACE_5)
	proj_card.add_child(proj_margin)
	var proj_vbox := VBoxContainer.new()
	proj_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	proj_margin.add_child(proj_vbox)
	var hdr_lbl := Label.new()
	hdr_lbl.text = "В РАБОТЕ"
	hdr_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	hdr_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	proj_vbox.add_child(hdr_lbl)

	_project_title_label = Label.new()
	_project_title_label.text = "—"
	_project_title_label.add_theme_font_size_override("font_size", Spacing.FS_H2)
	_project_title_label.add_theme_color_override("font_color", Colors.INK)
	proj_vbox.add_child(_project_title_label)
	_project_meta_label = Label.new()
	_project_meta_label.text = ""
	_project_meta_label.add_theme_font_size_override("font_size", Spacing.FS_SM)
	_project_meta_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	proj_vbox.add_child(_project_meta_label)

	# Stage bars.
	var stage_bars_vbox := VBoxContainer.new()
	stage_bars_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	proj_vbox.add_child(stage_bars_vbox)
	for stage in STAGES:
		var row: HBoxContainer = _make_stage_bar_row(stage)
		stage_bars_vbox.add_child(row)

	# 2) Card «Отношения».
	var rel_card := _make_card_panel()
	rel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_box.add_child(rel_card)
	var rel_margin := MarginContainer.new()
	rel_margin.add_theme_constant_override("margin_top",    Spacing.SPACE_4)
	rel_margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_4)
	rel_margin.add_theme_constant_override("margin_left",   Spacing.SPACE_5)
	rel_margin.add_theme_constant_override("margin_right",  Spacing.SPACE_5)
	rel_card.add_child(rel_margin)
	var rel_vbox := VBoxContainer.new()
	rel_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	rel_margin.add_child(rel_vbox)
	var rel_hdr := Label.new()
	rel_hdr.text = "ОТНОШЕНИЯ"
	rel_hdr.add_theme_font_size_override("font_size", Spacing.FS_SM)
	rel_hdr.add_theme_color_override("font_color", Colors.INK_FAINT)
	rel_vbox.add_child(rel_hdr)
	_synergy_summary_label = Label.new()
	_synergy_summary_label.text = ""
	_synergy_summary_label.add_theme_font_size_override("font_size", Spacing.FS_SM)
	_synergy_summary_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	rel_vbox.add_child(_synergy_summary_label)
	_relations_box = VBoxContainer.new()
	_relations_box.add_theme_constant_override("separation", 4)
	rel_vbox.add_child(_relations_box)

	# Spacer внизу — растягивает обе карточки наверх.
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_box.add_child(spacer)


func _make_stage_bar_row(stage: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	var lbl := Label.new()
	lbl.text = String(STAGE_LABELS.get(stage, stage))
	lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	lbl.add_theme_color_override("font_color", Colors.INK)
	lbl.custom_minimum_size = Vector2(70, 0)
	row.add_child(lbl)
	var bar := _make_progress_bar(0, Colors.for_stage(stage), Colors.for_stage_dark(stage))
	bar.custom_minimum_size = Vector2(0, 12)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(bar)
	var pct := Label.new()
	pct.text = "0%"
	pct.add_theme_font_size_override("font_size", Spacing.FS_SM)
	pct.add_theme_color_override("font_color", Colors.INK_SOFT)
	pct.custom_minimum_size = Vector2(40, 0)
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pct)
	_stage_bar_fills[stage] = bar
	_stage_pct_labels[stage] = pct
	return row


# --- Refresh helpers ---------------------------------------------------------

func _refresh_all() -> void:
	_rebuild_left_column()
	_refresh_right_column()
	_refresh_sub_label()


func _refresh_sub_label() -> void:
	var sub_lbl: Label = _header_panel.get_node_or_null("MarginContainer/HBoxContainer/VBoxContainer/SubLabel") as Label
	if sub_lbl == null:
		# Fallback: пробежать по дереву.
		for c in _header_panel.get_children():
			sub_lbl = _find_label_by_name(c, "SubLabel")
			if sub_lbl != null:
				break
	if sub_lbl != null:
		sub_lbl.text = _build_sub_text()


func _find_label_by_name(node: Node, name_match: String) -> Label:
	if node is Label and (node as Label).name == name_match:
		return node as Label
	for c in node.get_children():
		var found: Label = _find_label_by_name(c, name_match)
		if found != null:
			return found
	return null


func _refresh_person_card(emp: Employee) -> void:
	if not _person_cards.has(emp.id):
		# Новый сотрудник — пересобираем колонку.
		_rebuild_left_column()
		return
	var card: Dictionary = _person_cards[emp.id]
	# Мораль.
	var mood_bar: Control = card.get("mood_bar", null) as Control
	if mood_bar != null and is_instance_valid(mood_bar):
		var fill: ColorRect = mood_bar.get_node_or_null("Fill") as ColorRect
		if fill != null:
			fill.set_meta("fill_value", int(emp.morale))
			_update_bar_fill(mood_bar)
	var mood_val: Label = card.get("mood_value_label", null) as Label
	if mood_val != null and is_instance_valid(mood_val):
		mood_val.text = "%d" % int(emp.morale)
	# Stress.
	var stress_bar: Control = card.get("stress_bar", null) as Control
	if stress_bar != null and is_instance_valid(stress_bar):
		var fill2: ColorRect = stress_bar.get_node_or_null("Fill") as ColorRect
		if fill2 != null:
			fill2.color = _stress_color_for(emp.stress)
			fill2.set_meta("fill_value", emp.stress)
			_update_bar_fill(stress_bar)
	var stress_val: Label = card.get("stress_value_label", null) as Label
	if stress_val != null and is_instance_valid(stress_val):
		stress_val.text = "%d" % emp.stress
	# Sick-leave flag.
	var existing_sick: Label = card.get("sick_pill", null) as Label
	if emp.is_on_sick_leave():
		if existing_sick == null or not is_instance_valid(existing_sick):
			var info_vbox: VBoxContainer = card.get("info_vbox", null) as VBoxContainer
			if info_vbox != null and is_instance_valid(info_vbox):
				var new_pill := _make_sick_pill(emp)
				info_vbox.add_child(new_pill)
				card["sick_pill"] = new_pill
		else:
			existing_sick.text = "🏥 На больничном до недели %d" % emp.absent_until_week
	else:
		if existing_sick != null and is_instance_valid(existing_sick):
			existing_sick.queue_free()
			card["sick_pill"] = null


func _refresh_right_column() -> void:
	# Проект.
	if GameState.has_active_project():
		var project: Project = GameState.current_project
		_project_title_label.text = String(project.title) if project.title != "" else "—"
		# Meta — genre · era · console · нед N
		var meta_parts: Array[String] = []
		if project.genre_id != "":
			var g: Dictionary = ContentLoader.get_genre(project.genre_id)
			meta_parts.append(String(g.get("name", project.genre_id)))
		if project.theme_id != "":
			var t: Dictionary = ContentLoader.get_theme(project.theme_id)
			meta_parts.append(String(t.get("name", project.theme_id)))
		var weeks_in: int = TimeManager.current_week - project.week_started
		meta_parts.append("нед %d" % max(0, weeks_in))
		_project_meta_label.text = " · ".join(meta_parts)
		# Stage bars.
		for stage in STAGES:
			var pct: float = float(project.progress.get(stage, 0.0)) * 100.0
			var bar: Control = _stage_bar_fills.get(stage, null) as Control
			if bar != null and is_instance_valid(bar):
				var fill: ColorRect = bar.get_node_or_null("Fill") as ColorRect
				if fill != null:
					fill.set_meta("fill_value", int(round(pct)))
					_update_bar_fill(bar)
			var lbl: Label = _stage_pct_labels.get(stage, null) as Label
			if lbl != null and is_instance_valid(lbl):
				lbl.text = "%d%%" % int(round(pct))
	else:
		_project_title_label.text = "(нет проекта)"
		_project_meta_label.text = "команда отдыхает"
		for stage in STAGES:
			var bar: Control = _stage_bar_fills.get(stage, null) as Control
			if bar != null and is_instance_valid(bar):
				var fill: ColorRect = bar.get_node_or_null("Fill") as ColorRect
				if fill != null:
					fill.set_meta("fill_value", 0)
					_update_bar_fill(bar)
			var lbl: Label = _stage_pct_labels.get(stage, null) as Label
			if lbl != null and is_instance_valid(lbl):
				lbl.text = "0%"

	# Отношения.
	_refresh_relations()


func _refresh_relations() -> void:
	# Cleanup.
	for c in _relations_box.get_children():
		(c as Node).queue_free()
	# Synergy summary.
	var team: Array[Employee] = GameState.team
	var synergy_sum: float = TeamManager.team_synergy_sum(team)
	var sign_text: String = "+" if synergy_sum >= 0.0 else ""
	var synergy_color: Color = Colors.LIME_2 if synergy_sum > 0.01 else (Colors.MAGENTA_2 if synergy_sum < -0.01 else Colors.INK_FAINT)
	_synergy_summary_label.text = "синергия команды: %s%.2f" % [sign_text, synergy_sum]
	_synergy_summary_label.add_theme_color_override("font_color", synergy_color)

	# Активные конфликты (relationships < CONFLICT_THRESHOLD) — RelationshipsManager.
	var conflicts: Array = RelationshipsManager.active_conflicts(team)
	var conflict_pairs: Dictionary = {}  # key "id_a|id_b" sorted → score
	for c in conflicts:
		var id_a: String = String(c[0])
		var id_b: String = String(c[1])
		var s: float = float(c[2])
		var key: String = "%s|%s" % [id_a, id_b] if id_a < id_b else "%s|%s" % [id_b, id_a]
		conflict_pairs[key] = s

	# Все пары — выводим synergy_modifier для каждой пары.
	if team.size() < 2:
		var empty := Label.new()
		empty.text = "Пара нужна, чтобы появились отношения."
		empty.add_theme_font_size_override("font_size", Spacing.FS_SM)
		empty.add_theme_color_override("font_color", Colors.INK_FAINT)
		_relations_box.add_child(empty)
		return

	for i in team.size():
		for j in range(i + 1, team.size()):
			var emp_a: Employee = team[i]
			var emp_b: Employee = team[j]
			var synergy_mod: float = TeamManager.synergy_modifier(emp_a, emp_b)
			var rel_key: String = "%s|%s" % [emp_a.id, emp_b.id] if emp_a.id < emp_b.id else "%s|%s" % [emp_b.id, emp_a.id]
			var is_conflict: bool = conflict_pairs.has(rel_key)
			var rel_score: float = float(conflict_pairs.get(rel_key, 0.0))
			var row := _make_relation_row(emp_a, emp_b, synergy_mod, is_conflict, rel_score)
			_relations_box.add_child(row)


func _make_relation_row(emp_a: Employee, emp_b: Employee, synergy_mod: float, is_conflict: bool, rel_score: float) -> PanelContainer:
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	if is_conflict:
		style.bg_color = Colors.MAGENTA_TINT
		style.border_color = Colors.MAGENTA_2
		style.set_border_width_all(1)
	else:
		style.bg_color = Colors.PAPER
		style.border_color = Colors.PAPER_3
		style.set_border_width_all(0)
	style.corner_radius_top_left     = Spacing.R_SM
	style.corner_radius_top_right    = Spacing.R_SM
	style.corner_radius_bottom_left  = Spacing.R_SM
	style.corner_radius_bottom_right = Spacing.R_SM
	style.content_margin_left   = 8
	style.content_margin_right  = 8
	style.content_margin_top    = 4
	style.content_margin_bottom = 4
	card.add_theme_stylebox_override("panel", style)
	var hbox := HBoxContainer.new()
	card.add_child(hbox)
	var pair_lbl := Label.new()
	if is_conflict:
		pair_lbl.text = "%s ↔ %s   ⚠ конфликт" % [emp_a.employee_name, emp_b.employee_name]
	else:
		pair_lbl.text = "%s ↔ %s" % [emp_a.employee_name, emp_b.employee_name]
	pair_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	pair_lbl.add_theme_color_override("font_color", Colors.INK)
	pair_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(pair_lbl)
	var val_lbl := Label.new()
	if is_conflict:
		val_lbl.text = "%+d" % int(round(rel_score))
		val_lbl.add_theme_color_override("font_color", Colors.MAGENTA_2)
	else:
		var sign_text: String = "+" if synergy_mod >= 0.0 else ""
		val_lbl.text = "%s%.2f" % [sign_text, synergy_mod]
		if synergy_mod > 0.01:
			val_lbl.add_theme_color_override("font_color", Colors.LIME_2)
		elif synergy_mod < -0.01:
			val_lbl.add_theme_color_override("font_color", Colors.MAGENTA_2)
		else:
			val_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	val_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	hbox.add_child(val_lbl)
	return card


# Stress >= 90 → pulsing tween (P14-A визуал). Сохраняем один tween для всех
# карточек с danger-уровнем — modulate.a от 1.0 до 0.6 и обратно.
func _start_stress_pulse_if_needed() -> void:
	if _stress_pulse_tween != null and _stress_pulse_tween.is_running():
		return
	var has_danger: bool = false
	for emp in GameState.team:
		if emp.stress >= STRESS_DANGER_THRESHOLD:
			has_danger = true
			break
	if not has_danger:
		return
	_stress_pulse_tween = create_tween().set_loops()
	_stress_pulse_tween.tween_method(_apply_danger_pulse, 1.0, 0.55, 0.7)
	_stress_pulse_tween.tween_method(_apply_danger_pulse, 0.55, 1.0, 0.7)


func _apply_danger_pulse(alpha: float) -> void:
	for emp_id in _person_cards.keys():
		var card: Dictionary = _person_cards[emp_id]
		var emp: Employee = GameState.find_employee(emp_id)
		if emp == null:
			continue
		if emp.stress < STRESS_DANGER_THRESHOLD:
			continue
		var stress_bar: Control = card.get("stress_bar", null) as Control
		if stress_bar == null or not is_instance_valid(stress_bar):
			continue
		stress_bar.modulate.a = alpha


# --- Signal handlers ---------------------------------------------------------

func _on_team_changed() -> void:
	_rebuild_left_column()
	_refresh_relations()
	_start_stress_pulse_if_needed()


func _on_project_event(_p) -> void:
	_refresh_right_column()


func _on_project_event_no_arg(_rg = null) -> void:
	_refresh_right_column()


func _on_morale_changed(emp: Employee, _delta: float, _reason: String) -> void:
	if emp == null:
		return
	_refresh_person_card(emp)


func _on_week_tick(_week: int) -> void:
	# Раз в тик: подобновим stress + sub-label (week/year).
	_refresh_sub_label()
	for emp in GameState.team:
		_refresh_person_card(emp)
	_refresh_right_column()
	_start_stress_pulse_if_needed()


func _on_embedded_employee_clicked(employee_id: String) -> void:
	# Пробрасываем во внешний мир — phase_0_ui подписан на dismissed + employee_clicked.
	# Для простоты — заворачиваем в общий dismissed flow: открыть employee modal
	# в существующем UI потребует доступа к phase_0_ui, но клик через embedded
	# уже эмиттит сигнал. Здесь просто закрываем v3 и тригерим employee modal
	# через GameState-event? Нет — GameState не имеет такого сигнала.
	# Минимально: добавляем external signal employee_clicked.
	employee_clicked.emit(employee_id)


signal employee_clicked(employee_id: String)


# --- Dismiss -----------------------------------------------------------------

func _dismiss() -> void:
	dismissed.emit()
	queue_free()


# --- Inner classes -----------------------------------------------------------

# Простая обводка-rect через _draw — для рамки progress-bar'а.
class _BorderRect extends Control:
	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Colors.INK, false, 1.0)
