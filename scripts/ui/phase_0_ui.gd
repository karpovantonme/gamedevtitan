extends Control

# UI-заглушка Фазы 1 рубежа 1. Прямоугольники, подписи, минимум сцен.
# Весь интерфейс собирается программно.
#
# Что показывает:
#   - выбор жанра/темы/консоли + ползунки фокуса;
#   - параллельный прогресс 4 стадий и их quality;
#   - кнопка «следующая неделя» (двигает TimeManager — GameState сам тикает
#     симуляцию и списывает payroll);
#   - кандидаты на найм с понятным эффектом;
#   - журнал с breakdown'ами рейтинга и продаж, и историей релизов.

const STAGES: Array[String] = ["design", "code", "art", "sound"]
const STAGE_LABEL: Dictionary = {
	"design": "Дизайн",
	"code": "Код",
	"art": "Арт",
	"sound": "Звук",
}

var _status_label: Label
var _log_text: TextEdit
# Content containers — VBoxContainer внутри PanelContainer-обёртки.
var _setup_panel: VBoxContainer
var _dev_panel: VBoxContainer
# Card обёртки — для visible.
var _setup_panel_card: PanelContainer
var _dev_panel_card: PanelContainer
var _genre_pick: OptionButton
var _theme_pick: OptionButton
var _console_pick: OptionButton
var _ip_choice_button: OptionButton
var _ip_status_label: Label
var _focus_sliders: Dictionary = {}      # stage -> HSlider
var _focus_value_labels: Dictionary = {} # stage -> Label
var _start_button: Button
var _hire_list: VBoxContainer
var _stage_grid: GridContainer
var _stage_bars: Dictionary = {}             # stage -> ProgressBar
var _stage_quality_labels: Dictionary = {}   # stage -> Label
var _project_info_label: Label
var _next_week_button: Button
var _release_button: Button
var _upgrades_panel: VBoxContainer
var _upgrades_panel_card: PanelContainer
var _tech_button: Button
var _tech_label: Label
var _unlocks_list: VBoxContainer
var _training_list: VBoxContainer
var _events_panel: VBoxContainer
var _events_panel_card: PanelContainer
var _events_list: VBoxContainer
var _relationships_label: Label
var _marketing_button: Button
var _marketing_status_label: Label
var _endgame_panel: VBoxContainer
var _endgame_panel_card: PanelContainer
var _endgame_status_label: Label
var _endgame_goals_label: Label
var _prologue_panel: VBoxContainer
var _prologue_panel_card: PanelContainer
var _prologue_title_label: Label
var _prologue_prompt_label: Label
var _prologue_options_list: VBoxContainer
var _finale_panel: VBoxContainer
var _finale_panel_card: PanelContainer
var _finale_title_label: Label
var _finale_prompt_label: Label
var _finale_options_list: VBoxContainer
var _finale_request_button: Button
# Era-bar (HUD): пилюля с цветной точкой + название эпохи.
var _era_bar: PanelContainer
var _era_dot: ColorRect
var _era_label: Label


func _ready() -> void:
	_build_layout()
	_seed_team_if_empty()
	_fill_choices()

	GameState.money_changed.connect(_on_money_changed)
	GameState.project_started.connect(_on_project_started)
	GameState.project_progressed.connect(_on_project_progressed)
	GameState.project_released.connect(_on_project_released)
	GameState.team_changed.connect(_on_team_changed)
	GameState.payroll_charged.connect(_on_payroll_charged)
	GameState.tech_level_changed.connect(_on_tech_level_changed)
	GameState.unlock_acquired.connect(_on_unlock_acquired)
	GameState.morale_changed.connect(_on_morale_changed)
	GameState.life_event_pending.connect(_on_life_event_pending)
	GameState.life_event_resolved.connect(_on_life_event_resolved)
	GameState.employee_left.connect(_on_employee_left)
	GameState.reputation_changed.connect(_on_reputation_changed)
	GameState.hype_changed.connect(_on_hype_changed)
	GameState.fanbase_changed.connect(_on_fanbase_changed)
	GameState.endgame_started.connect(_on_endgame_started)
	GameState.endgame_goal_completed.connect(_on_endgame_goal_completed)
	GameState.prologue_scene_progressed.connect(_on_prologue_scene_progressed)
	GameState.prologue_completed.connect(_on_prologue_completed)
	GameState.finale_triggered.connect(_on_finale_triggered)
	GameState.finale_completed.connect(_on_finale_completed)
	TimeManager.tick.connect(_on_week_tick)

	_start_button.pressed.connect(_on_start_pressed)
	_next_week_button.pressed.connect(_on_next_week_pressed)
	_release_button.pressed.connect(_on_release_pressed)

	_rebuild_hire_list()
	_rebuild_upgrades()
	_rebuild_events_panel()
	_refresh_modes()
	_update_status()
	_log("Старт. Команда: %s. Недельный payroll: %.0f$" % [_team_names(), TeamManager.weekly_payroll(GameState.team)])


# Эксклюзивные панели «ПРОЛОГ» / «ФИНАЛ» — пока in_progress, основная игра скрыта.
func _refresh_modes() -> void:
	if GameState.prologue_state == "in_progress":
		_show_prologue_mode()
		return
	if GameState.finale_state == "in_progress":
		_show_finale_mode()
		return
	_show_setup_panel()


func _show_prologue_mode() -> void:
	# Prologue theme + dark background (HANDOFF §7).
	theme = _theme_prologue
	_bg_rect.color = Colors.PRO_BG
	_setup_panel_card.visible = false
	_upgrades_panel_card.visible = false
	_dev_panel_card.visible = false
	_endgame_panel_card.visible = false
	_finale_panel_card.visible = false
	_events_panel_card.visible = false
	if _studio_panel_card != null: _studio_panel_card.visible = false
	_prologue_panel_card.visible = true
	_rebuild_prologue_options()


func _show_finale_mode() -> void:
	_setup_panel_card.visible = false
	_upgrades_panel_card.visible = false
	_dev_panel_card.visible = false
	_endgame_panel_card.visible = false
	_events_panel_card.visible = false
	if _studio_panel_card != null: _studio_panel_card.visible = false
	_prologue_panel_card.visible = false
	_finale_panel_card.visible = true
	_rebuild_finale_options()


func _rebuild_prologue_options() -> void:
	var scene: Dictionary = PrologueManager.current_scene()
	if scene.is_empty():
		return
	_prologue_title_label.text = String(scene.get("title", "?"))
	_prologue_prompt_label.text = String(scene.get("prompt", ""))
	for child in _prologue_options_list.get_children():
		child.queue_free()
	for opt in scene.get("options", []):
		var btn := Button.new()
		btn.text = String(opt.get("label", opt.get("key", "?")))
		btn.pressed.connect(_on_prologue_choice_pressed.bind(String(opt.get("key", ""))))
		_prologue_options_list.add_child(btn)


func _rebuild_finale_options() -> void:
	var level: Dictionary = FinaleManager.current_level()
	if level.is_empty():
		return
	_finale_title_label.text = String(level.get("title", "?"))
	_finale_prompt_label.text = String(level.get("prompt", ""))
	for child in _finale_options_list.get_children():
		child.queue_free()
	for opt in level.get("options", []):
		var btn := Button.new()
		btn.text = String(opt.get("label", opt.get("key", "?")))
		btn.pressed.connect(_on_finale_choice_pressed.bind(String(opt.get("key", ""))))
		_finale_options_list.add_child(btn)


func _on_prologue_choice_pressed(option_key: String) -> void:
	if PrologueManager.choose(option_key):
		_refresh_modes()


func _on_finale_choice_pressed(option_key: String) -> void:
	if FinaleManager.choose(option_key):
		_refresh_modes()


func _on_prologue_scene_progressed(_scene: Dictionary) -> void:
	_rebuild_prologue_options()


func _on_prologue_completed(choices: Dictionary) -> void:
	_log("=== ПРОЛОГ ЗАВЕРШЁН ===")
	_log("Выборы: %s" % str(choices))
	_refresh_modes()


func _on_finale_triggered(branch: String) -> void:
	_log("=== МЕТА-ФИНАЛ === ветка: %s (greed_score=%d)" % [branch, GameState.greed_score])
	_refresh_modes()


func _on_finale_completed(branch: String) -> void:
	_log("=== ФИНАЛ ЗАВЕРШЁН ===")
	_log("Ветка: %s. Greed score: %d. Партия завершена." % [branch, GameState.greed_score])
	_refresh_modes()


func _on_finale_request_pressed() -> void:
	if not FinaleManager.request_finale():
		_log("Финал уже предложен или эндгейм неактивен")


# --- сборка layout ---

var _bg_rect: ColorRect
var _theme_main: Theme
var _theme_prologue: Theme
var _studio_panel: VBoxContainer
var _studio_panel_card: PanelContainer
var _studio_room: StudioRoom


func _build_layout() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Применяем дизайн-систему: Theme собирается через UIThemeBuilder.
	_theme_main = UIThemeBuilder.build_main()
	_theme_prologue = UIThemeBuilder.build_prologue()
	theme = _theme_main
	# Paper-background — заполняет весь экран (HANDOFF §9 «Base reset»).
	_bg_rect = ColorRect.new()
	_bg_rect.color = Colors.PAPER
	_bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg_rect)
	var root := VBoxContainer.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	root.offset_left = float(Spacing.SPACE_4)
	root.offset_top = float(Spacing.SPACE_4)
	root.offset_right = -float(Spacing.SPACE_4)
	root.offset_bottom = -float(Spacing.SPACE_4)
	root.add_theme_constant_override("separation", Spacing.SPACE_3)
	add_child(root)

	# Status HUD — отдельная карточка вверху (HANDOFF §10b: paper card с sticker shadow).
	var hud_card := PanelContainer.new()
	hud_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hud_inner := HBoxContainer.new()
	hud_inner.add_theme_constant_override("separation", Spacing.SPACE_4)
	_era_bar = _make_era_bar()
	hud_inner.add_child(_era_bar)
	_status_label = Label.new()
	_status_label.text = "..."
	_status_label.theme_type_variation = "mono"
	hud_inner.add_child(_status_label)
	hud_card.add_child(hud_inner)
	root.add_child(hud_card)

	_events_panel = _make_panel("СОБЫТИЯ")
	_events_panel_card = _card_of(_events_panel)
	root.add_child(_events_panel_card)
	_events_list = VBoxContainer.new()
	_events_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	_events_panel.add_child(_events_list)

	_setup_panel = _make_panel("СТАРТ ПРОЕКТА / НАЙМ")
	_setup_panel_card = _card_of(_setup_panel)
	root.add_child(_setup_panel_card)
	_build_setup_panel(_setup_panel)

	_upgrades_panel = _make_panel("РАЗВИТИЕ СТУДИИ")
	_upgrades_panel_card = _card_of(_upgrades_panel)
	root.add_child(_upgrades_panel_card)
	_build_upgrades_panel(_upgrades_panel)

	_dev_panel = _make_panel("В РАЗРАБОТКЕ")
	_dev_panel_card = _card_of(_dev_panel)
	root.add_child(_dev_panel_card)
	_build_dev_panel(_dev_panel)

	# Studio Room — изометрическая комната (D8 HANDOFF §9).
	_studio_panel = _make_panel("СТУДИЯ")
	_studio_panel_card = _card_of(_studio_panel)
	root.add_child(_studio_panel_card)
	_studio_room = StudioRoom.new()
	_studio_room.employee_clicked.connect(_on_studio_employee_clicked)
	_studio_panel.add_child(_studio_room)

	_endgame_panel = _make_panel("ЭНДГЕЙМ")
	_endgame_panel_card = _card_of(_endgame_panel)
	root.add_child(_endgame_panel_card)
	_endgame_status_label = Label.new()
	_endgame_status_label.text = ""
	_endgame_panel.add_child(_endgame_status_label)
	_endgame_goals_label = Label.new()
	_endgame_goals_label.text = ""
	_endgame_goals_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_endgame_panel.add_child(_endgame_goals_label)
	_finale_request_button = Button.new()
	_finale_request_button.text = "Закончить партию (войти в финал)"
	_finale_request_button.pressed.connect(_on_finale_request_pressed)
	_endgame_panel.add_child(_finale_request_button)
	_endgame_panel_card.visible = false  # видна только в эндгейм-режиме

	# Пролог — эксклюзивная панель.
	_prologue_panel = _make_panel("ПРОЛОГ")
	_prologue_panel_card = _card_of(_prologue_panel)
	root.add_child(_prologue_panel_card)
	_prologue_title_label = Label.new()
	_prologue_title_label.theme_type_variation = "h2"
	_prologue_panel.add_child(_prologue_title_label)
	_prologue_prompt_label = Label.new()
	_prologue_prompt_label.theme_type_variation = "body"
	_prologue_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prologue_panel.add_child(_prologue_prompt_label)
	_prologue_options_list = VBoxContainer.new()
	_prologue_options_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	_prologue_panel.add_child(_prologue_options_list)
	_prologue_panel_card.visible = false

	# Мета-финал — эксклюзивная панель.
	_finale_panel = _make_panel("ФИНАЛ")
	_finale_panel_card = _card_of(_finale_panel)
	root.add_child(_finale_panel_card)
	_finale_title_label = Label.new()
	_finale_title_label.theme_type_variation = "h2"
	_finale_panel.add_child(_finale_title_label)
	_finale_prompt_label = Label.new()
	_finale_prompt_label.theme_type_variation = "body"
	_finale_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_finale_panel.add_child(_finale_prompt_label)
	_finale_options_list = VBoxContainer.new()
	_finale_options_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	_finale_panel.add_child(_finale_options_list)
	_finale_panel_card.visible = false

	var log_label := Label.new()
	log_label.text = "Журнал:"
	root.add_child(log_label)
	_log_text = TextEdit.new()
	_log_text.editable = false
	_log_text.scroll_fit_content_height = false
	_log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_text.custom_minimum_size = Vector2(0, 160)
	root.add_child(_log_text)


# Создаёт panel-card по дизайн-системе и возвращает VBoxContainer (контент).
# PanelContainer-обёртка доступна через `.get_meta("card")`. Заголовок —
# `theme_type_variation = "caps"` (ALL-CAPS, Unbounded-стиль).
func _make_panel(title: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_3)
	var title_label := Label.new()
	title_label.text = title
	title_label.theme_type_variation = "caps"
	inner.add_child(title_label)
	card.add_child(inner)
	inner.set_meta("card", card)
	return inner


# Получить card-обёртку для visible/positioning.
func _card_of(content_panel: VBoxContainer) -> PanelContainer:
	return content_panel.get_meta("card")


# Аватар сотрудника: круглый портрет (TextureRect с PortraitSvg) + stage-точка.
# Если SVG нет — fallback на цветной круг с первой буквой имени.
const AVATAR_SVGS: Array[String] = [
	"res://assets/characters/alisa.svg",
	"res://assets/characters/anya.svg",
	"res://assets/characters/dima.svg",
	"res://assets/characters/igor.svg",
]

func _avatar_svg_for(employee_id: String) -> String:
	# Стабильный выбор аватара по hash от id.
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return AVATAR_SVGS[h % AVATAR_SVGS.size()]


func _make_avatar(employee_id: String, employee_name: String, size: int = 48, stage_dot: String = "") -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(size, size)
	# Подложка — paper-3 круг под аватаром.
	var bg := ColorRect.new()
	bg.color = Colors.PAPER_3
	bg.size = Vector2(size, size)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(bg)
	# SVG-портрет (если есть). Иначе — буква имени.
	var svg_path: String = _avatar_svg_for(employee_id)
	if ResourceLoader.exists(svg_path):
		var tex := TextureRect.new()
		tex.texture = load(svg_path)
		tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.size = Vector2(size, size)
		tex.set_anchors_preset(Control.PRESET_FULL_RECT)
		wrap.add_child(tex)
	else:
		var lbl := Label.new()
		lbl.theme_type_variation = "h3"
		lbl.text = employee_name.substr(0, 1).to_upper() if not employee_name.is_empty() else "?"
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		wrap.add_child(lbl)
	# Ink border — обычный border через ColorRect не сделаешь, используем _draw в Control.
	# Простой подход: PanelContainer с круглым стайлбоксом-обводкой.
	# Для D4 достаточно SVG + paper подложка; обводку добавим в D8 как часть карточки.
	# Stage-точка (правый нижний угол).
	if stage_dot != "":
		var dot_size: int = max(10, int(float(size) / 4.0))
		var dot := ColorRect.new()
		dot.color = Colors.for_stage(stage_dot)
		dot.size = Vector2(dot_size, dot_size)
		dot.position = Vector2(size - dot_size, size - dot_size)
		wrap.add_child(dot)
	return wrap


# Era-bar (HUD): pill с цветной точкой + название эпохи.
func _make_era_bar() -> PanelContainer:
	var pill := PanelContainer.new()
	var pill_box := HBoxContainer.new()
	pill_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	# Цветная точка — ColorRect 10×10 с border'ом ink.
	_era_dot = ColorRect.new()
	_era_dot.custom_minimum_size = Vector2(10, 10)
	_era_dot.color = Colors.MUSTARD
	pill_box.add_child(_era_dot)
	_era_label = Label.new()
	_era_label.theme_type_variation = "caps"
	_era_label.text = "—"
	pill_box.add_child(_era_label)
	pill.add_child(pill_box)
	# Pill stylebox — отдельный для era-bar (паpper + pill радиус).
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_PILL
	sb.corner_radius_top_right = Spacing.R_PILL
	sb.corner_radius_bottom_left = Spacing.R_PILL
	sb.corner_radius_bottom_right = Spacing.R_PILL
	sb.shadow_color = Colors.INK
	sb.shadow_size = 0
	sb.shadow_offset = Spacing.SHADOW_OFFSET_SM
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	pill.add_theme_stylebox_override("panel", sb)
	return pill


func _build_setup_panel(panel: VBoxContainer) -> void:
	# Выбор «Новый IP / Сиквел» — рубеж 4.
	var ip_row := HBoxContainer.new()
	panel.add_child(ip_row)
	var ip_label := Label.new()
	ip_label.text = "Тип проекта:"
	ip_row.add_child(ip_label)
	_ip_choice_button = OptionButton.new()
	ip_row.add_child(_ip_choice_button)
	_ip_status_label = Label.new()
	_ip_status_label.text = ""
	_ip_status_label.custom_minimum_size = Vector2(400, 0)
	ip_row.add_child(_ip_status_label)
	_ip_choice_button.item_selected.connect(_on_ip_choice_changed)

	var choices := HBoxContainer.new()
	panel.add_child(choices)
	_genre_pick = _add_labeled_picker(choices, "Жанр:")
	_theme_pick = _add_labeled_picker(choices, "Тема:")
	_console_pick = _add_labeled_picker(choices, "Консоль:")

	var focus_title := Label.new()
	focus_title.text = "Фокус разработки (сумма нормируется):"
	panel.add_child(focus_title)
	var focus_grid := GridContainer.new()
	focus_grid.columns = 3
	panel.add_child(focus_grid)
	for stage in STAGES:
		var name_label := Label.new()
		name_label.text = STAGE_LABEL.get(stage, stage)
		name_label.custom_minimum_size = Vector2(100, 0)
		focus_grid.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.05
		slider.value = 0.25
		slider.custom_minimum_size = Vector2(280, 0)
		focus_grid.add_child(slider)
		_focus_sliders[stage] = slider
		var value_label := Label.new()
		value_label.text = "0.25"
		value_label.custom_minimum_size = Vector2(60, 0)
		focus_grid.add_child(value_label)
		_focus_value_labels[stage] = value_label
		slider.value_changed.connect(_on_focus_changed.bind(stage))

	_start_button = Button.new()
	_start_button.text = "Начать проект"
	panel.add_child(_start_button)

	var hire_title := Label.new()
	hire_title.text = "Кандидаты на найм:"
	panel.add_child(hire_title)
	_hire_list = VBoxContainer.new()
	panel.add_child(_hire_list)


func _add_labeled_picker(parent: Container, text: String) -> OptionButton:
	var lbl := Label.new()
	lbl.text = text
	parent.add_child(lbl)
	var picker := OptionButton.new()
	parent.add_child(picker)
	return picker


func _build_upgrades_panel(panel: VBoxContainer) -> void:
	# Tech level
	var tech_row := HBoxContainer.new()
	panel.add_child(tech_row)
	_tech_label = Label.new()
	_tech_label.text = ""
	_tech_label.custom_minimum_size = Vector2(360, 0)
	tech_row.add_child(_tech_label)
	_tech_button = Button.new()
	_tech_button.text = "Прокачать tech_level (+%.2f)" % UpgradesManager.TECH_LEVEL_STEP
	_tech_button.pressed.connect(_on_tech_upgrade_pressed)
	tech_row.add_child(_tech_button)

	# Маркетинговая кампания (рубеж 3): доступна только во время активного проекта.
	var mk_row := HBoxContainer.new()
	panel.add_child(mk_row)
	_marketing_status_label = Label.new()
	_marketing_status_label.text = ""
	_marketing_status_label.custom_minimum_size = Vector2(360, 0)
	mk_row.add_child(_marketing_status_label)
	_marketing_button = Button.new()
	_marketing_button.text = "Маркетинг (+%.0f хайпа за %.0f$)" % [HypeManager.MARKETING_HYPE_BOOST, HypeManager.MARKETING_COST]
	_marketing_button.pressed.connect(_on_marketing_pressed)
	mk_row.add_child(_marketing_button)

	# Разблокировки
	var unlocks_title := Label.new()
	unlocks_title.text = "Разблокировки:"
	panel.add_child(unlocks_title)
	_unlocks_list = VBoxContainer.new()
	panel.add_child(_unlocks_list)

	# Тренировки и мораль
	var training_title := Label.new()
	training_title.text = "Сотрудники — мораль, тренировки (%.0f$/шаг, +%.2f к скиллу):" % [
		UpgradesManager.TRAIN_COST, UpgradesManager.TRAIN_SKILL_STEP,
	]
	panel.add_child(training_title)
	_training_list = VBoxContainer.new()
	panel.add_child(_training_list)

	# Отношения (компактно)
	_relationships_label = Label.new()
	_relationships_label.text = ""
	_relationships_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_relationships_label)


func _build_dev_panel(panel: VBoxContainer) -> void:
	_project_info_label = Label.new()
	_project_info_label.text = ""
	panel.add_child(_project_info_label)

	var stage_title := Label.new()
	stage_title.text = "Прогресс по стадиям (параллельно):"
	panel.add_child(stage_title)
	_stage_grid = GridContainer.new()
	_stage_grid.columns = 4  # name | bar | quality | focus_share
	panel.add_child(_stage_grid)
	for stage in STAGES:
		var name_label := Label.new()
		name_label.text = STAGE_LABEL.get(stage, stage)
		name_label.custom_minimum_size = Vector2(100, 0)
		_stage_grid.add_child(name_label)
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.01
		bar.custom_minimum_size = Vector2(280, 14)
		# Per-stage fill — цветной stylebox по дизайн-системе (HANDOFF §3.3).
		bar.add_theme_stylebox_override("fill", UIThemeBuilder.stage_fill(stage))
		_stage_grid.add_child(bar)
		_stage_bars[stage] = bar
		var quality_label := Label.new()
		quality_label.text = "q=0"
		quality_label.custom_minimum_size = Vector2(80, 0)
		_stage_grid.add_child(quality_label)
		_stage_quality_labels[stage] = quality_label
		var focus_label := Label.new()
		focus_label.text = ""
		focus_label.custom_minimum_size = Vector2(110, 0)
		_stage_grid.add_child(focus_label)
		# focus_label не нужен по signal-ам — обновляется в _refresh_stage_bars

	var buttons := HBoxContainer.new()
	panel.add_child(buttons)
	_next_week_button = Button.new()
	_next_week_button.text = "Следующая неделя"
	buttons.add_child(_next_week_button)
	_release_button = Button.new()
	_release_button.text = "Выпустить игру"
	_release_button.disabled = true
	buttons.add_child(_release_button)


var _last_era_id: String = ""


func _fill_choices() -> void:
	_fill_option_button(_genre_pick, ContentLoader.genre_ids(), func(id): return ContentLoader.get_genre(id).get("name", id))
	_fill_option_button(_theme_pick, ContentLoader.theme_ids(), func(id): return ContentLoader.get_theme(id).get("name", id))
	_refill_consoles()
	_refill_ip_choices()


func _refill_ip_choices() -> void:
	_ip_choice_button.clear()
	_ip_choice_button.add_item("Новый IP", -1)
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	# Стабильный порядок: по id (counter монотонный).
	summaries.sort_custom(func(a, b): return String(a.get("id", "")) < String(b.get("id", "")))
	for i in summaries.size():
		var s: Dictionary = summaries[i]
		var label: String = "Сиквел: %s (часть %d → %s, вес %.0f)" % [
			s.get("name", "?"),
			int(s.get("release_count", 0)),
			_roman_numeral(int(s.get("release_count", 0)) + 1),
			float(s.get("weight", 0.0)),
		]
		_ip_choice_button.add_item(label, i)
	_on_ip_choice_changed(_ip_choice_button.get_selected_id())


func _on_ip_choice_changed(_id: int) -> void:
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	summaries.sort_custom(func(a, b): return String(a.get("id", "")) < String(b.get("id", "")))
	var idx: int = _ip_choice_button.get_selected_id()
	if idx < 0:
		_genre_pick.disabled = false
		_ip_status_label.text = "Новый IP — жанр на выбор."
		return
	if idx >= summaries.size():
		_genre_pick.disabled = false
		_ip_status_label.text = "—"
		return
	var s: Dictionary = summaries[idx]
	_genre_pick.disabled = true
	# Подсветим жанр серии в picker'е, чтобы было видно.
	var ids: Array = ContentLoader.genre_ids()
	for i in ids.size():
		if String(ids[i]) == String(s.get("genre_id", "")):
			_genre_pick.select(i)
			break
	var weight: float = float(s.get("weight", 0.0))
	var bonus: float = clampf((weight - 50.0) * 0.5, 0.0, 100.0)
	_ip_status_label.text = "Сиквел: %s. Жанр зафиксирован. Бонус хайпа: +%.0f" % [s.get("name", "?"), bonus]


func _roman_numeral(n: int) -> String:
	const ROMANS: Array[String] = ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X",
		"XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII", "XVIII", "XIX", "XX"]
	if n >= 0 and n < ROMANS.size():
		return ROMANS[n]
	return str(n)


func _refill_consoles() -> void:
	var available: Array[String] = EraManager.available_console_ids(TimeManager.get_year())
	_fill_option_button(_console_pick, available, func(id): return ContentLoader.get_console(id).get("name", id))


func _seed_team_if_empty() -> void:
	if GameState.team.is_empty():
		for emp in TeamManager.create_starting_team():
			GameState.add_employee(emp)


# --- панели ---

func _show_setup_panel() -> void:
	# Возврат на главную тему (если приходим из пролога/финала).
	theme = _theme_main
	_bg_rect.color = Colors.PAPER
	if _prologue_panel_card != null: _prologue_panel_card.visible = false
	if _finale_panel_card != null: _finale_panel_card.visible = false
	_events_panel_card.visible = true
	_setup_panel_card.visible = true
	_upgrades_panel_card.visible = true
	_dev_panel_card.visible = false
	if _studio_panel_card != null: _studio_panel_card.visible = true
	_refill_consoles()
	_refill_ip_choices()
	_rebuild_hire_list()
	_rebuild_upgrades()


func _show_dev_panel() -> void:
	_setup_panel_card.visible = false
	_upgrades_panel_card.visible = false
	_dev_panel_card.visible = true
	_refresh_stage_bars()
	_release_button.disabled = true
	_next_week_button.disabled = false


# --- старт проекта ---

func _on_focus_changed(_value: float, stage: String) -> void:
	var label: Label = _focus_value_labels.get(stage)
	if label != null:
		label.text = "%.2f" % _focus_sliders[stage].value


func _collect_focus_weights() -> Dictionary:
	var out: Dictionary = {}
	for stage in STAGES:
		out[stage] = _focus_sliders[stage].value
	return out


func _on_start_pressed() -> void:
	var genre_id: String = _selected_id(_genre_pick, ContentLoader.genre_ids())
	var theme_id: String = _selected_id(_theme_pick, ContentLoader.theme_ids())
	var available_consoles: Array[String] = EraManager.available_console_ids(TimeManager.get_year())
	var console_id: String = _selected_id(_console_pick, available_consoles)
	# Определяем тип проекта: новый IP или сиквел.
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	summaries.sort_custom(func(a, b): return String(a.get("id", "")) < String(b.get("id", "")))
	var ip_idx: int = _ip_choice_button.get_selected_id()
	var parent_franchise_id: String = ""
	if ip_idx >= 0 and ip_idx < summaries.size():
		parent_franchise_id = String(summaries[ip_idx].get("id", ""))
	if theme_id == "" or console_id == "":
		_log("Выбор не полный")
		return
	if parent_franchise_id == "" and genre_id == "":
		_log("Выбор не полный")
		return
	var focus: Dictionary = _collect_focus_weights()
	var title: String = "Проект #%d" % (GameState.released_games.size() + 1)
	var project: Project = ProjectManager.start_project(title, genre_id, theme_id, console_id, focus, parent_franchise_id)
	if project == null:
		_log("Не удалось начать проект (%s/%s/%s)" % [genre_id, theme_id, console_id])
		return
	if project.is_sequel():
		_log("Старт сиквела: «%s» — %s / %s / %s" % [
			project.title,
			ContentLoader.get_genre(project.genre_id).get("name", project.genre_id),
			ContentLoader.get_theme(theme_id).get("name", theme_id),
			ContentLoader.get_console(console_id).get("name", console_id),
		])
	else:
		_log("Старт: «%s» — %s / %s / %s" % [
			title,
			ContentLoader.get_genre(genre_id).get("name", genre_id),
			ContentLoader.get_theme(theme_id).get("name", theme_id),
			ContentLoader.get_console(console_id).get("name", console_id),
		])
	_log("Фокус: %s" % _format_focus(project.focus_weights))


# --- разработка ---

func _on_next_week_pressed() -> void:
	# Время двигаем — GameState сам тикает симуляцию и списывает payroll.
	TimeManager.advance(1)
	if GameState.has_active_project() and GameState.current_project.is_finished():
		_log("Все стадии закрыты — можно релизить.")
		_release_button.disabled = false
		_next_week_button.disabled = true


func _on_release_pressed() -> void:
	var project: Project = GameState.current_project
	if project == null:
		return
	if not ReleaseManager.can_release(project):
		return
	var rating_breakdown: Dictionary = PressRating.breakdown(project)
	# Захватим hype до релиза для отчёта (release сбросит его в 0).
	var hype_at_release: float = GameState.hype
	var predicted_at_release: int = HypeManager.predicted_rating(project)
	var released: ReleasedGame = ReleaseManager.release(project)
	if released == null:
		_log("Релиз провалился")
		return
	var sales: Dictionary = SalesManager.breakdown(project, released.rating)
	_log("Релиз «%s» (%s/%s/%s): rating=%d (baseline=%.1f)" % [
		released.title,
		ContentLoader.get_genre(released.genre_id).get("name", released.genre_id),
		ContentLoader.get_theme(released.theme_id).get("name", released.theme_id),
		ContentLoader.get_console(released.console_id).get("name", released.console_id),
		released.rating,
		rating_breakdown.get("baseline", 0.0),
	])
	if released.franchise_id != "":
		var franchise_name: String = String(GameState.franchises.get(released.franchise_id, {}).get("name", released.franchise_id))
		var new_weight: float = FranchiseManager.compute_weight(released.franchise_id)
		_log("Серия: %s, часть %d, вес стал %.0f" % [franchise_name, released.sequel_number, new_weight])
	for c in rating_breakdown.get("critics", []):
		_log("  %s: %d (genre_bias=%.2f, mood=%.0f, severity=%.2f)" % [
			c.get("name", "?"), int(c.get("score", 0)),
			float(c.get("genre_bias", 1.0)), float(c.get("mood", 50.0)), float(c.get("severity", 1.0))
		])
	var hype_gap: float = hype_at_release - float(released.rating)
	if hype_gap > float(HypeManager.BUBBLE_DELTA):
		_log("⚠ ХАЙП-ПУЗЫРЬ: хайп %.0f обогнал rating %d на %.0f → удар по репутации и фанбазе" % [
			hype_at_release, released.rating, hype_gap,
		])
	_log("Доход: %.0f$ (база=%.0f × хайп×%.2f + фанбаза=%.0f). %d недель в разработке." % [
		sales.get("revenue", 0.0),
		sales.get("base_revenue", 0.0),
		sales.get("hype_mult", 1.0),
		sales.get("fanbase_revenue", 0.0),
		sales.get("weeks_in_dev", 0),
	])
	_show_setup_panel()


# --- найм ---

func _on_hire_pressed(candidate_id: String) -> void:
	var hired: Employee = HiringManager.hire(candidate_id)
	if hired == null:
		_log("Найм %s не удался (нет денег или уже в команде)" % candidate_id)
		return
	_log("Нанят: %s (ЗП %.0f/нед)" % [hired.employee_name, hired.salary_per_week])
	_rebuild_hire_list()


func _rebuild_hire_list() -> void:
	if _hire_list == null:
		return
	for child in _hire_list.get_children():
		child.queue_free()
	for candidate in HiringManager.candidates():
		var id_value: String = String(candidate.get("id", ""))
		if HiringManager.is_already_hired(id_value):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", Spacing.SPACE_3)
		# Аватар-портрет.
		var avatar := _make_avatar(id_value, String(candidate.get("name", "?")), 48, "")
		row.add_child(avatar)
		var label := Label.new()
		var skills: Dictionary = candidate.get("skills", {})
		label.text = "%s — d=%.2f c=%.2f a=%.2f s=%.2f (ЗП %.0f)" % [
			candidate.get("name", "?"),
			float(skills.get("design", 0.0)),
			float(skills.get("code", 0.0)),
			float(skills.get("art", 0.0)),
			float(skills.get("sound", 0.0)),
			candidate.get("salary", 0.0),
		]
		label.custom_minimum_size = Vector2(380, 0)
		row.add_child(label)
		var btn := Button.new()
		btn.text = "Нанять (%.0f$)" % HiringManager.hire_cost(candidate)
		btn.disabled = not HiringManager.can_hire(candidate)
		btn.pressed.connect(_on_hire_pressed.bind(id_value))
		row.add_child(btn)
		_hire_list.add_child(row)


# --- обновление прогресса ---

func _refresh_stage_bars() -> void:
	var project: Project = GameState.current_project
	if project == null:
		return
	_project_info_label.text = "Проект: «%s» — %s / %s / %s | Фокус: %s" % [
		project.title,
		ContentLoader.get_genre(project.genre_id).get("name", project.genre_id),
		ContentLoader.get_theme(project.theme_id).get("name", project.theme_id),
		ContentLoader.get_console(project.console_id).get("name", project.console_id),
		_format_focus(project.focus_weights),
	]
	# Перебираем строки grid: 4 виджета на стадию.
	var children: Array = _stage_grid.get_children()
	var bd: Dictionary = DevelopmentSim.tick_breakdown(project, GameState.team)
	for i in STAGES.size():
		var stage: String = STAGES[i]
		var bar: ProgressBar = _stage_bars.get(stage)
		if bar != null:
			bar.value = float(project.progress.get(stage, 0.0))
		var ql: Label = _stage_quality_labels.get(stage)
		if ql != null:
			ql.text = "q=%.0f" % float(project.quality.get(stage, 0.0))
		# 4-й виджет в ряду — focus_share-ярлык
		var focus_widget_index: int = i * 4 + 3
		if focus_widget_index < children.size():
			var focus_label: Label = children[focus_widget_index]
			var bd_stage: Dictionary = bd.get(stage, {})
			focus_label.text = "share=%.2f" % float(bd_stage.get("focus_share", 1.0))


# --- signals ---

func _on_money_changed(_value: float) -> void:
	_update_status()
	if _setup_panel_card.visible:
		_rebuild_hire_list()
		_rebuild_upgrades()


func _on_project_started(_project: Project) -> void:
	_show_dev_panel()


func _on_project_progressed(_project: Project) -> void:
	_refresh_stage_bars()
	_update_status()


func _on_project_released(_rg: ReleasedGame) -> void:
	_update_status()


func _on_team_changed() -> void:
	_update_status()
	if _dev_panel_card.visible:
		_refresh_stage_bars()
	if _upgrades_panel_card != null and _upgrades_panel_card.visible:
		_rebuild_upgrades()


func _on_payroll_charged(amount: float, week: int) -> void:
	_log("Неделя %d: payroll −%.0f$" % [week, amount])


func _on_morale_changed(employee: Employee, delta: float, reason: String) -> void:
	if absf(delta) >= 1.0:
		_log("Мораль %s: %+.1f (%s) → %.0f" % [employee.employee_name, delta, reason, employee.morale])
	# При смене морали обновляем строки сотрудников.
	if _upgrades_panel_card != null and _upgrades_panel_card.visible:
		_rebuild_upgrades()


func _on_life_event_pending(event: Dictionary) -> void:
	_log("СОБЫТИЕ: %s" % event.get("summary", ""))
	_rebuild_events_panel()
	# Полноэкранный модал поверх UI (HANDOFF §5).
	_show_event_modal(event)


func _show_event_modal(event: Dictionary) -> void:
	# Не дублируем модал — только один активный одновременно.
	for child in get_children():
		if child is EventModal:
			return
	var modal := EventModal.new()
	add_child(modal)
	modal.populate(event)
	modal.choice_selected.connect(_on_modal_choice_selected)
	modal.appear()


func _on_modal_choice_selected(event_id: int, choice_key: String) -> void:
	EventsManager.resolve(event_id, choice_key)


func _on_studio_employee_clicked(employee_id: String) -> void:
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return
	# Не дублируем модал.
	for child in get_children():
		if child is EmployeeModal:
			return
	var modal := EmployeeModal.new()
	add_child(modal)
	modal.populate(emp)
	modal.train_pressed.connect(_on_employee_modal_train)
	modal.appear()


func _on_employee_modal_train(employee_id: String, stage: String) -> void:
	UpgradesManager.train(employee_id, stage)


func _on_life_event_resolved(event: Dictionary, choice_key: String) -> void:
	_log("Решение [%s/%s]: %s" % [event.get("type", ""), choice_key, _resolved_summary(event, choice_key)])
	_rebuild_events_panel()


func _on_employee_left(employee: Employee, reason: String) -> void:
	_log("Уход: %s (%s)" % [employee.employee_name, reason])


func _on_reputation_changed(value: float, delta: float, reason: String) -> void:
	if absf(delta) >= 1.0:
		_log("Репутация: %+.0f (%s) → %.0f" % [delta, reason, value])


func _on_hype_changed(_value: float, _delta: float, _reason: String) -> void:
	_update_status()  # маркер пузыря может появиться/исчезнуть


func _on_fanbase_changed(value: float, delta: float, reason: String) -> void:
	if absf(delta) >= 1.0:
		_log("Фанбаза: %+.0f (%s) → %.0f" % [delta, reason, value])


func _resolved_summary(event: Dictionary, choice_key: String) -> String:
	for opt in event.get("options", []):
		if String(opt.get("key", "")) == choice_key:
			return String(opt.get("summary", ""))
	return choice_key


func _on_event_choice_pressed(event_id: int, choice_key: String) -> void:
	EventsManager.resolve(event_id, choice_key)


func _rebuild_events_panel() -> void:
	if _events_list == null:
		return
	for child in _events_list.get_children():
		child.queue_free()
	if GameState.pending_events.is_empty():
		var empty := Label.new()
		empty.text = "(нет ожидающих решений)"
		_events_list.add_child(empty)
		return
	for ev in GameState.pending_events:
		var row := VBoxContainer.new()
		var title := Label.new()
		title.text = "[#%d] %s" % [ev.get("id", 0), ev.get("summary", "")]
		row.add_child(title)
		var buttons := HBoxContainer.new()
		for opt in ev.get("options", []):
			var btn := Button.new()
			btn.text = String(opt.get("label", opt.get("key", "?")))
			btn.pressed.connect(_on_event_choice_pressed.bind(int(ev.id), String(opt.get("key", ""))))
			buttons.add_child(btn)
		row.add_child(buttons)
		_events_list.add_child(row)
		_events_list.add_child(HSeparator.new())


func _on_tech_level_changed(new_level: float) -> void:
	_log("Tech level: %.2f" % new_level)
	_rebuild_upgrades()


func _on_unlock_acquired(unlock_id: String) -> void:
	var spec: Dictionary = UpgradesManager.get_unlock(unlock_id)
	_log("Куплена разблокировка: «%s» (%s)" % [spec.get("name", unlock_id), spec.get("description", "")])
	_rebuild_upgrades()


func _on_tech_upgrade_pressed() -> void:
	if not UpgradesManager.upgrade_tech():
		_log("Не удалось прокачать tech_level (нет денег или упёрлись в потолок эпохи)")


func _on_marketing_pressed() -> void:
	# Прозрачность: если уже в риске пузыря — варнинг до покупки.
	if GameState.has_active_project():
		var risk: String = HypeManager.risk_level(GameState.current_project)
		if risk == "warning" or risk == "bubble":
			_log("⚠ Хайп уже в зоне %s. Покупка маркетинга усугубит риск пузыря." % risk)
	if not HypeManager.buy_marketing():
		_log("Не удалось купить маркетинг (нет денег, хайп на потолке или нет активного проекта)")


func _on_unlock_pressed(unlock_id: String) -> void:
	if not UpgradesManager.buy_unlock(unlock_id):
		_log("Не удалось купить разблокировку %s" % unlock_id)


func _on_train_pressed(employee_id: String, stage: String) -> void:
	if not UpgradesManager.train(employee_id, stage):
		_log("Не удалось тренировать %s по %s" % [employee_id, stage])


func _rebuild_upgrades() -> void:
	if _tech_label == null:
		return
	_tech_label.text = "Tech level: %.2f / потолок эпохи: %.2f (стоимость: %.0f$)" % [
		GameState.tech_level, UpgradesManager.tech_level_cap(), UpgradesManager.TECH_LEVEL_COST,
	]
	_tech_button.disabled = not UpgradesManager.can_upgrade_tech()

	# Маркетинг — показываем риск пузыря для прозрачности (уточнение PO к рубежу 3).
	if _marketing_button != null:
		_marketing_button.disabled = not HypeManager.can_buy_marketing()
		if GameState.has_active_project():
			var predicted: int = HypeManager.predicted_rating(GameState.current_project)
			var risk: String = HypeManager.risk_level(GameState.current_project)
			var risk_label: String = ""
			match risk:
				"warning": risk_label = " ⚠ хайп приближается к зоне риска"
				"bubble": risk_label = " ⚠⚠ ПУЗЫРЬ ВЕРОЯТЕН"
			_marketing_status_label.text = "Хайп: %.0f / прогноз рейтинга: %d%s" % [GameState.hype, predicted, risk_label]
		else:
			_marketing_status_label.text = "Маркетинг — только во время активного проекта."

	for child in _unlocks_list.get_children():
		child.queue_free()
	for unlock_id in UpgradesManager.unlocks_list():
		var spec: Dictionary = UpgradesManager.get_unlock(String(unlock_id))
		var row := HBoxContainer.new()
		var lbl := Label.new()
		var owned: bool = UpgradesManager.is_unlocked(String(unlock_id))
		lbl.text = "%s%s — %s" % [
			"✓ " if owned else "",
			spec.get("name", unlock_id),
			spec.get("description", ""),
		]
		lbl.custom_minimum_size = Vector2(420, 0)
		row.add_child(lbl)
		var btn := Button.new()
		btn.text = "Куплено" if owned else "Купить (%.0f$)" % float(spec.get("cost", 0.0))
		btn.disabled = owned or not UpgradesManager.can_buy_unlock(String(unlock_id))
		if not owned:
			btn.pressed.connect(_on_unlock_pressed.bind(String(unlock_id)))
		row.add_child(btn)
		_unlocks_list.add_child(row)

	for child in _training_list.get_children():
		child.queue_free()
	for emp in GameState.team:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", Spacing.SPACE_3)
		# Аватар (с stage-точкой если есть активный проект).
		var stage_dot: String = ""
		if GameState.has_active_project():
			stage_dot = GameState.current_project.dominant_stage()
		row.add_child(_make_avatar(emp.id, emp.employee_name, 48, stage_dot))
		var lbl := Label.new()
		var availability: String = "доступен" if emp.is_available() else "вне работы до недели %d" % emp.unavailable_until_week
		lbl.text = "%s (мораль %.0f, %s): d=%.2f c=%.2f a=%.2f s=%.2f" % [
			emp.employee_name, emp.morale, availability,
			emp.skill_for("design"), emp.skill_for("code"),
			emp.skill_for("art"), emp.skill_for("sound"),
		]
		lbl.custom_minimum_size = Vector2(400, 0)
		row.add_child(lbl)
		for stage in STAGES:
			var btn := Button.new()
			btn.text = "+%s" % STAGE_LABEL.get(stage, stage)
			btn.disabled = not UpgradesManager.can_train(emp.id, stage)
			btn.pressed.connect(_on_train_pressed.bind(emp.id, stage))
			row.add_child(btn)
		_training_list.add_child(row)
	_refresh_relationships_label()


func _refresh_relationships_label() -> void:
	if _relationships_label == null:
		return
	var pairs: Array = RelationshipsManager.breakdown(GameState.team)
	if pairs.is_empty():
		_relationships_label.text = "Отношения: команда из одного — пар нет."
		return
	var parts: Array[String] = []
	for p in pairs:
		var marker: String = " ⚠конфликт" if bool(p.get("conflict", false)) else ""
		parts.append("%s↔%s = %+.0f%s" % [p.get("a", "?"), p.get("b", "?"), float(p.get("score", 0.0)), marker])
	_relationships_label.text = "Отношения: " + ", ".join(parts)


# --- helpers ---

func _update_status() -> void:
	var era: Dictionary = EraManager.current_era()
	# Era-bar — pill с цветной точкой эпохи + название caps.
	if _era_label != null:
		_era_label.text = String(era.get("name", "—"))
	if _era_dot != null:
		_era_dot.color = Colors.for_era(String(era.get("id", "")))
	var hype_marker: String = ""
	if GameState.has_active_project():
		match HypeManager.risk_level(GameState.current_project):
			"bubble": hype_marker = " ⚠ПУЗЫРЬ"
			"warning": hype_marker = " ⚠риск"
	var endgame_suffix: String = ""
	if GameState.endgame_active:
		endgame_suffix = " | ЭНДГЕЙМ | Prestige: %d | Давление: %d/4" % [GameState.prestige_points, GameState.endgame_pressure]
	_status_label.text = "%.0f$ | %d г. | нед %d | Команда: %d | Релизов: %d | Реп: %.0f | Хайп: %.0f%s | Фан: %.0f%s" % [
		GameState.money,
		TimeManager.get_year(),
		TimeManager.current_week,
		GameState.team.size(),
		GameState.released_games.size(),
		GameState.reputation,
		GameState.hype,
		hype_marker,
		GameState.fanbase,
		endgame_suffix,
	]
	_refresh_endgame_panel()


func _refresh_endgame_panel() -> void:
	if _endgame_panel == null:
		return
	_endgame_panel_card.visible = GameState.endgame_active
	if not GameState.endgame_active:
		return
	_endgame_status_label.text = "Prestige: %d | Давление: %d/4" % [GameState.prestige_points, GameState.endgame_pressure]
	var parts: Array[String] = []
	for id in EndgameManager.GOAL_IDS:
		var done: bool = bool(GameState.endgame_goals.get(id, false))
		parts.append("%s %s" % [("✓" if done else "·"), id])
	_endgame_goals_label.text = "Цели: " + " | ".join(parts)


func _on_endgame_started(initial_pressure: int) -> void:
	_log("=== РЕЖИМ ЭНДГЕЙМА ===")
	_log("Начальное давление: %d/4. Студия вступает в пост-кампанийный режим повышенных ставок." % initial_pressure)
	_refresh_endgame_panel()
	_update_status()


func _on_endgame_goal_completed(goal_id: String, summary: String) -> void:
	_log("ЦЕЛЬ ЭНДГЕЙМА: %s — %s" % [goal_id, summary])
	_refresh_endgame_panel()


func _on_week_tick(_week: int) -> void:
	var era: Dictionary = EraManager.current_era()
	var era_id: String = String(era.get("id", ""))
	if _last_era_id != "" and era_id != _last_era_id:
		_log("Эпоха сменилась: %s → %s. Год %d." % [
			ContentLoader.get_era(_last_era_id).get("name", _last_era_id),
			era.get("name", era_id),
			TimeManager.get_year(),
		])
		# Era-transition wash (HANDOFF §6.5 — единственное «большое» движение).
		_play_era_wash(era_id)
		if _setup_panel_card.visible:
			_refill_consoles()
	_last_era_id = era_id
	_update_status()


func _play_era_wash(era_id: String) -> void:
	var wash: EraWash = EraWash.new()
	add_child(wash)
	wash.play(era_id)
	wash.wash_midpoint.connect(_refill_consoles)
	# CanvasLayer cleanup происходит автоматически когда wash.queue_free после анимации.


func _team_names() -> String:
	var names: Array[String] = []
	for emp in GameState.team:
		names.append(emp.employee_name)
	return ", ".join(names)


func _format_focus(focus: Dictionary) -> String:
	var parts: Array[String] = []
	for stage in STAGES:
		parts.append("%s=%.2f" % [STAGE_LABEL.get(stage, stage), float(focus.get(stage, 0.0))])
	return ", ".join(parts)


func _fill_option_button(btn: OptionButton, ids: Array, name_fn: Callable) -> void:
	btn.clear()
	for i in ids.size():
		btn.add_item(str(name_fn.call(ids[i])), i)


func _selected_id(btn: OptionButton, ids: Array) -> String:
	var idx: int = btn.get_selected_id()
	if idx < 0 or idx >= ids.size():
		return ""
	return ids[idx]


func _log(msg: String) -> void:
	_log_text.text += msg + "\n"
	_log_text.scroll_vertical = _log_text.get_line_count()
