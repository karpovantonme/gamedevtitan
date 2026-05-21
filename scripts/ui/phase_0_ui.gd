extends Control

# UI-заглушка Фазы 0. Прямоугольники, подписи, минимум сцен.
# Весь интерфейс собирается программно — сцена .tscn просто Control + этот скрипт.
# Принцип: не «красиво», а «руками пройти полный цикл», чтобы видеть, что 7 атомов сцеплены.

const STAGES: Array[String] = ["design", "code", "art", "sound"]
const STAGE_LABEL: Dictionary = {
	"design": "Дизайн",
	"code": "Код",
	"art": "Арт",
	"sound": "Звук",
}

var _status_label: Label
var _log_text: TextEdit
var _setup_panel: VBoxContainer
var _dev_panel: VBoxContainer
var _genre_pick: OptionButton
var _theme_pick: OptionButton
var _console_pick: OptionButton
var _start_button: Button
var _hire_list: VBoxContainer
var _stage_grid: GridContainer
var _assignment_grid: GridContainer
var _next_week_button: Button
var _release_button: Button

var _stage_bars: Dictionary = {}            # stage -> ProgressBar
var _stage_quality_labels: Dictionary = {}  # stage -> Label
var _assignment_picks: Dictionary = {}      # employee_id -> OptionButton


func _ready() -> void:
	_build_layout()
	_seed_team_if_empty()
	_fill_choices()

	GameState.money_changed.connect(_on_money_changed)
	GameState.project_started.connect(_on_project_started)
	GameState.project_released.connect(_on_project_released)
	GameState.team_changed.connect(_on_team_changed)

	_start_button.pressed.connect(_on_start_pressed)
	_next_week_button.pressed.connect(_on_next_week_pressed)
	_release_button.pressed.connect(_on_release_pressed)

	_rebuild_hire_list()
	_show_setup_panel()
	_update_status()
	_log("Старт. Команда: %s" % _team_names())


# --- сборка layout ---

func _build_layout() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	root.offset_left = 12.0
	root.offset_top = 12.0
	root.offset_right = -12.0
	root.offset_bottom = -12.0
	add_child(root)

	_status_label = Label.new()
	_status_label.text = "..."
	root.add_child(_status_label)

	_setup_panel = _make_panel("СТАРТ ПРОЕКТА / НАЙМ")
	root.add_child(_setup_panel)
	_build_setup_panel(_setup_panel)

	_dev_panel = _make_panel("В РАЗРАБОТКЕ")
	root.add_child(_dev_panel)
	_build_dev_panel(_dev_panel)

	var log_label := Label.new()
	log_label.text = "Журнал:"
	root.add_child(log_label)
	_log_text = TextEdit.new()
	_log_text.editable = false
	_log_text.scroll_fit_content_height = false
	_log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_text.custom_minimum_size = Vector2(0, 160)
	root.add_child(_log_text)


func _make_panel(title: String) -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation", 6)
	var title_label := Label.new()
	title_label.text = title
	panel.add_child(title_label)
	var sep := HSeparator.new()
	panel.add_child(sep)
	return panel


func _build_setup_panel(panel: VBoxContainer) -> void:
	var choices := HBoxContainer.new()
	panel.add_child(choices)

	_genre_pick = OptionButton.new()
	_theme_pick = OptionButton.new()
	_console_pick = OptionButton.new()
	for label_text in ["Жанр:", "Тема:", "Консоль:"]:
		var l := Label.new()
		l.text = label_text
		choices.add_child(l)
		match label_text:
			"Жанр:":  choices.add_child(_genre_pick)
			"Тема:":  choices.add_child(_theme_pick)
			"Консоль:":  choices.add_child(_console_pick)

	_start_button = Button.new()
	_start_button.text = "Начать проект"
	panel.add_child(_start_button)

	var hire_title := Label.new()
	hire_title.text = "Кандидаты на найм:"
	panel.add_child(hire_title)
	_hire_list = VBoxContainer.new()
	panel.add_child(_hire_list)


func _build_dev_panel(panel: VBoxContainer) -> void:
	var stage_title := Label.new()
	stage_title.text = "Стадии разработки:"
	panel.add_child(stage_title)
	_stage_grid = GridContainer.new()
	_stage_grid.columns = 3
	panel.add_child(_stage_grid)
	for stage in STAGES:
		var name_label := Label.new()
		name_label.text = STAGE_LABEL.get(stage, stage)
		name_label.custom_minimum_size = Vector2(120, 0)
		_stage_grid.add_child(name_label)
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.01
		bar.custom_minimum_size = Vector2(280, 0)
		_stage_grid.add_child(bar)
		_stage_bars[stage] = bar
		var quality_label := Label.new()
		quality_label.text = "q=0"
		quality_label.custom_minimum_size = Vector2(80, 0)
		_stage_grid.add_child(quality_label)
		_stage_quality_labels[stage] = quality_label

	var asg_title := Label.new()
	asg_title.text = "Назначения команды:"
	panel.add_child(asg_title)
	_assignment_grid = GridContainer.new()
	_assignment_grid.columns = 2
	panel.add_child(_assignment_grid)

	var buttons := HBoxContainer.new()
	panel.add_child(buttons)
	_next_week_button = Button.new()
	_next_week_button.text = "Следующая неделя"
	buttons.add_child(_next_week_button)
	_release_button = Button.new()
	_release_button.text = "Выпустить игру"
	_release_button.disabled = true
	buttons.add_child(_release_button)


func _fill_choices() -> void:
	_fill_option_button(_genre_pick, ContentLoader.genre_ids(), func(id): return ContentLoader.get_genre(id).get("name", id))
	_fill_option_button(_theme_pick, ContentLoader.theme_ids(), func(id): return ContentLoader.get_theme(id).get("name", id))
	_fill_option_button(_console_pick, ContentLoader.console_ids(), func(id): return ContentLoader.get_console(id).get("name", id))


func _seed_team_if_empty() -> void:
	if GameState.team.is_empty():
		for emp in TeamManager.create_starting_team():
			GameState.add_employee(emp)


# --- панели ---

func _show_setup_panel() -> void:
	_setup_panel.visible = true
	_dev_panel.visible = false
	_rebuild_hire_list()


func _show_dev_panel() -> void:
	_setup_panel.visible = false
	_dev_panel.visible = true
	_rebuild_assignment_grid()
	_refresh_stage_bars()
	_release_button.disabled = true
	_next_week_button.disabled = false


# --- старт проекта ---

func _on_start_pressed() -> void:
	var genre_id: String = _selected_id(_genre_pick, ContentLoader.genre_ids())
	var theme_id: String = _selected_id(_theme_pick, ContentLoader.theme_ids())
	var console_id: String = _selected_id(_console_pick, ContentLoader.console_ids())
	if genre_id == "" or theme_id == "" or console_id == "":
		_log("Выбор не полный")
		return
	var title: String = "Проект #%d" % (GameState.released_games.size() + 1)
	var project: Project = ProjectManager.start_project(title, genre_id, theme_id, console_id)
	if project == null:
		_log("Не удалось начать проект (%s/%s/%s)" % [genre_id, theme_id, console_id])
		return
	_log("Старт: «%s» — %s / %s / %s" % [
		title,
		ContentLoader.get_genre(genre_id).get("name", genre_id),
		ContentLoader.get_theme(theme_id).get("name", theme_id),
		ContentLoader.get_console(console_id).get("name", console_id),
	])


# --- разработка ---

func _on_next_week_pressed() -> void:
	var project: Project = GameState.current_project
	if project == null:
		return
	TimeManager.advance(1)
	DevelopmentSim.tick_project(project, GameState.team)
	_refresh_stage_bars()
	_update_status()
	if project.is_finished():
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
	var released: ReleasedGame = ReleaseManager.release(project)
	if released == null:
		_log("Релиз провалился")
		return
	var sales: Dictionary = SalesManager.breakdown(project, released.rating)
	_log("Релиз «%s»: rating=%d (raw_q=%.1f × тема %.2f × консоль %.2f × power %.2f)" % [
		released.title, released.rating,
		rating_breakdown.get("raw_quality", 0.0),
		rating_breakdown.get("theme_genre_mult", 1.0),
		rating_breakdown.get("console_genre_mult", 1.0),
		rating_breakdown.get("power_mult", 1.0),
	])
	_log("Доход: gross=%.0f − payroll=%.0f = net=%.0f (за %d недель)" % [
		sales.get("gross_revenue", 0.0),
		sales.get("payroll_cost", 0.0),
		sales.get("net_revenue", 0.0),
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
		label.custom_minimum_size = Vector2(420, 0)
		row.add_child(label)
		var btn := Button.new()
		btn.text = "Нанять (%.0f$)" % HiringManager.hire_cost(candidate)
		btn.disabled = not HiringManager.can_hire(candidate)
		btn.pressed.connect(_on_hire_pressed.bind(id_value))
		row.add_child(btn)
		_hire_list.add_child(row)


# --- назначения ---

func _rebuild_assignment_grid() -> void:
	for child in _assignment_grid.get_children():
		child.queue_free()
	_assignment_picks.clear()
	for emp in GameState.team:
		var name_label := Label.new()
		name_label.text = "%s (d=%.2f c=%.2f a=%.2f s=%.2f)" % [
			emp.employee_name,
			emp.skill_for("design"), emp.skill_for("code"),
			emp.skill_for("art"), emp.skill_for("sound"),
		]
		name_label.custom_minimum_size = Vector2(360, 0)
		_assignment_grid.add_child(name_label)
		var pick := OptionButton.new()
		pick.add_item("— нет —", -1)
		for i in STAGES.size():
			pick.add_item(STAGE_LABEL.get(STAGES[i], STAGES[i]), i)
		pick.item_selected.connect(_on_assignment_changed.bind(emp.id))
		_assignment_grid.add_child(pick)
		_assignment_picks[emp.id] = pick


func _on_assignment_changed(_index: int, employee_id: String) -> void:
	var project: Project = GameState.current_project
	if project == null:
		return
	var pick: OptionButton = _assignment_picks.get(employee_id, null)
	if pick == null:
		return
	var stage_idx: int = pick.get_selected_id()
	for s in STAGES:
		var arr: Array = project.assignment.get(s, [])
		if employee_id in arr:
			arr.erase(employee_id)
			project.assignment[s] = arr
	if stage_idx >= 0 and stage_idx < STAGES.size():
		TeamManager.assign(project, employee_id, STAGES[stage_idx])


func _refresh_stage_bars() -> void:
	var project: Project = GameState.current_project
	if project == null:
		return
	for stage in STAGES:
		var bar: ProgressBar = _stage_bars.get(stage)
		if bar != null:
			bar.value = float(project.progress.get(stage, 0.0))
		var ql: Label = _stage_quality_labels.get(stage)
		if ql != null:
			ql.text = "q=%.0f" % float(project.quality.get(stage, 0.0))


# --- signals ---

func _on_money_changed(_value: float) -> void:
	_update_status()
	if _setup_panel.visible:
		_rebuild_hire_list()


func _on_project_started(_project: Project) -> void:
	_show_dev_panel()


func _on_project_released(_rg: ReleasedGame) -> void:
	_update_status()


func _on_team_changed() -> void:
	_update_status()


# --- helpers ---

func _update_status() -> void:
	_status_label.text = "Студия: %s | Деньги: %.0f$ | Неделя: %d | Команда: %d | Релизов: %d" % [
		GameState.studio_name,
		GameState.money,
		TimeManager.current_week,
		GameState.team.size(),
		GameState.released_games.size(),
	]


func _team_names() -> String:
	var names: Array[String] = []
	for emp in GameState.team:
		names.append(emp.employee_name)
	return ", ".join(names)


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
