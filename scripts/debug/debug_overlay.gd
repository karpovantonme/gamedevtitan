extends Control

# P21 / A1: enum'ы финала (FinaleState / Ending).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Dev overlay for playtesting. Activated via F12 or the --debug CLI flag.
# Excluded from release builds — gated by GameState.debug_mode.
#
# Sections:
#   1. Time       — fast-forward + era jump
#   2. Resources  — money, reputation, tech_level, platform unlocks
#   3. Triggers   — endgame / prologue / cinematic / finale state
#   4. Simulation — manual event injection (competitor, media-event, burnout, ...)
#   5. Status     — read-only diagnostics, updated every 0.5s
#
# Known limitations (escalate to PO before changing):
#   - fast_forward_to_year: direct week assignment + one tick, not a full simulation.
#     Payroll, dev-progress, and events are skipped over the jump.
#   - No settings-screen integration (no dedicated Settings scene exists yet).

const LABELS: Dictionary = {
	"title":          "[P19/P21] Dev Overlay",
	"section_time":   "ВРЕМЯ",
	"section_res":    "РЕСУРСЫ СТУДИИ",
	"section_trg":    "ТРИГГЕРЫ ЭНДГЕЙМА",
	"section_sim":    "СИМУЛЯЦИЯ СОБЫТИЙ",
	"section_finale": "ФИНАЛ (P21)",
	"section_status": "СОСТОЯНИЕ СИСТЕМ",
	"btn_week":       "+1 неделя",
	"btn_month":      "+1 месяц",
	"btn_year":       "+1 год",
	"btn_5y":         "+5 лет",
	"btn_10y":        "+10 лет",
	"btn_era_go":     "Перейти к эпохе",
	"btn_apply":      "Применить",
	"btn_unlock":     "Открыть Hardware Lab",
	"btn_prologue":   "Перезапустить Prologue",
	"btn_cinematic":  "Cinematic Press Review",
	"btn_finale":     "Достичь финал-состояния",
	"btn_competitor": "Конкурент выпустил игру",
	"btn_media":      "Запустить media-event",
	"btn_burnout":    "Загнать сотрудника в выгорание",
	"btn_critic":     "Триггер нового критика",
	"btn_press_year": "Промотать год прессы",
	"lbl_rep":        "Репутация",
	"lbl_money":      "Деньги ($)",
	"lbl_tech":       "Очки исследований (tech_level)",
	"lbl_consoles":   "Платформы",
	"btn_collapse":   "▼ Свернуть",
	"btn_expand":     "▶ Развернуть",
}

# Era start years for the era-jump dropdown.
const ERA_YEARS: Array = [
	{"label": "Заря 1971",    "year": 1971},
	{"label": "8-бит 1980",   "year": 1980},
	{"label": "16-бит 1985",  "year": 1985},
	{"label": "32-бит 1990",  "year": 1990},
	{"label": "CD-эпоха 1995","year": 1995},
	{"label": "3D-эпоха 2000","year": 2000},
	{"label": "Online 2005",  "year": 2005},
	{"label": "Mobile 2010",  "year": 2010},
	{"label": "Modern 2015",  "year": 2015},
	{"label": "NextGen 2020", "year": 2020},
]

const FAKE_COMPETITORS: Array = [
	{"genre": "action",   "studio": "Konami Clone"},
	{"genre": "rpg",      "studio": "SquareSoft Jr."},
	{"genre": "puzzle",   "studio": "Alexey Games"},
	{"genre": "strategy", "studio": "Blizzard Lite"},
	{"genre": "sport",    "studio": "EA Sports Jr."},
]

const STATUS_UPDATE_INTERVAL: float = 0.5
const SIGNAL_LOG_CAP: int = 10
const FINALE_MONEY: float = 100_000_000.0
const FINALE_REP:   float = 100.0
const FINALE_FRANCHISES: int = 5

var _collapsed: bool = false
var _status_timer: float = 0.0
var _signal_log: Array = []  # ring buffer of the last SIGNAL_LOG_CAP signal events

var _status_label: RichTextLabel
var _time_label: Label
var _rep_spin: SpinBox
var _money_spin: SpinBox
var _tech_spin: SpinBox
var _console_boxes: Dictionary = {}   # console_id → CheckBox
var _competitor_option: OptionButton
var _media_option: OptionButton
var _burnout_option: OptionButton
var _critic_option: OptionButton
var _section_containers: Array = []   # one VBox per section; toggled by collapse
var _collapse_btn: Button
var _scroll: ScrollContainer
var _main_vbox: VBoxContainer

func _ready() -> void:
	_build_ui()
	_subscribe_signals()
	visible = true
	set_process(true)


func _process(delta: float) -> void:
	_status_timer += delta
	if _status_timer >= STATUS_UPDATE_INTERVAL:
		_status_timer = 0.0
		_refresh_status()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F12:
			visible = !visible
			get_viewport().set_input_as_handled()


func _build_ui() -> void:
	# Right-side panel, full height, 380px wide, on top of everything.
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 1.0
	offset_left = -380.0
	offset_right = 0.0
	offset_top = 0.0
	offset_bottom = 0.0
	custom_minimum_size = Vector2(380, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var bg := PanelContainer.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.10, 0.92)
	style.border_width_left = 2
	style.border_color = Color(0.3, 0.3, 0.5, 1.0)
	style.set_corner_radius_all(4)
	bg.add_theme_stylebox_override("panel", style)

	var outer := VBoxContainer.new()
	outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 0)
	bg.add_child(outer)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	outer.add_child(header)
	var title_lbl := Label.new()
	title_lbl.text = LABELS.title
	title_lbl.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_lbl)
	_collapse_btn = Button.new()
	_collapse_btn.text = LABELS.btn_collapse
	_collapse_btn.flat = true
	_collapse_btn.pressed.connect(_on_toggle_collapse)
	header.add_child(_collapse_btn)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_scroll)

	_main_vbox = VBoxContainer.new()
	_main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_vbox.add_theme_constant_override("separation", 4)
	_scroll.add_child(_main_vbox)

	_build_section_time()
	_build_section_resources()
	_build_section_triggers()
	_build_section_simulation()
	_build_section_finale()
	_build_section_status()


func _build_section_time() -> void:
	var vbox := _make_section(LABELS.section_time)
	_section_containers.append(vbox)

	_time_label = Label.new()
	_time_label.text = _get_time_text()
	_time_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
	vbox.add_child(_time_label)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 4)
	vbox.add_child(btns)
	for item in [
		{"t": LABELS.btn_week,  "w": 1},
		{"t": LABELS.btn_month, "w": 4},
		{"t": LABELS.btn_year,  "w": 52},
		{"t": LABELS.btn_5y,    "w": 260},
		{"t": LABELS.btn_10y,   "w": 520},
	]:
		var btn := Button.new()
		btn.text = String(item["t"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_advance_weeks.bind(int(item["w"])))
		btns.add_child(btn)

	var era_row := HBoxContainer.new()
	era_row.add_theme_constant_override("separation", 4)
	vbox.add_child(era_row)
	var era_label := Label.new()
	era_label.text = LABELS.btn_era_go + ":"
	era_row.add_child(era_label)
	var era_opt := OptionButton.new()
	era_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for era in ERA_YEARS:
		era_opt.add_item(era.label)
	era_row.add_child(era_opt)
	var era_go := Button.new()
	era_go.text = "▶"
	era_go.pressed.connect(_on_era_jump.bind(era_opt))
	era_row.add_child(era_go)


func _build_section_resources() -> void:
	var vbox := _make_section(LABELS.section_res)
	_section_containers.append(vbox)

	_rep_spin = _add_spin_row(vbox, LABELS.lbl_rep, 0.0, 100.0, GameState.reputation)
	_rep_spin.get_parent().get_child(-1).pressed.connect(_on_apply_rep)

	_money_spin = _add_spin_row(vbox, LABELS.lbl_money, -1_000_000.0, 100_000_000.0, GameState.money)
	_money_spin.get_parent().get_child(-1).pressed.connect(_on_apply_money)

	_tech_spin = _add_spin_row(vbox, LABELS.lbl_tech, 0.0, 1000.0, GameState.tech_level)
	_tech_spin.get_parent().get_child(-1).pressed.connect(_on_apply_tech)

	var console_lbl := Label.new()
	console_lbl.text = LABELS.lbl_consoles
	vbox.add_child(console_lbl)
	var console_grid := GridContainer.new()
	console_grid.columns = 2
	vbox.add_child(console_grid)
	for cid in ContentLoader.console_ids():
		var cb := CheckBox.new()
		cb.text = str(ContentLoader.get_console(cid).get("name", cid))
		cb.button_pressed = bool(GameState.unlocks.get(cid, false))
		cb.toggled.connect(_on_console_toggled.bind(cid))
		console_grid.add_child(cb)
		_console_boxes[cid] = cb


func _build_section_triggers() -> void:
	var vbox := _make_section(LABELS.section_trg)
	_section_containers.append(vbox)

	for item in [
		{"t": LABELS.btn_unlock,    "fn": _on_trigger_hardware_lab},
		{"t": LABELS.btn_prologue,  "fn": _on_trigger_prologue_restart},
		{"t": LABELS.btn_cinematic, "fn": _on_trigger_cinematic},
		{"t": LABELS.btn_finale,    "fn": _on_trigger_finale_state},
	]:
		var btn := Button.new()
		btn.text = String(item["t"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(item["fn"])
		vbox.add_child(btn)


func _build_section_simulation() -> void:
	var vbox := _make_section(LABELS.section_sim)
	_section_containers.append(vbox)

	_competitor_option = _add_option_row(vbox, LABELS.btn_competitor, [], _on_sim_competitor)
	for comp in FAKE_COMPETITORS:
		_competitor_option.add_item("%s / %s" % [comp.genre, comp.studio])

	_media_option = _add_option_row(vbox, LABELS.btn_media, [], _on_sim_media)
	_media_option.add_item("Бум RPG (rpg ×1.5, 26 нед)")
	_media_option.add_item("Кризис action (action ×0.7, 13 нед)")
	_media_option.add_item("Тренд puzzle (puzzle ×1.3, 26 нед)")
	_media_option.add_item("Бум strategy (strategy ×1.4, 26 нед)")

	_burnout_option = _add_option_row(vbox, LABELS.btn_burnout, [], _on_sim_burnout)
	# Populated dynamically on each status refresh.

	_critic_option = _add_option_row(vbox, LABELS.btn_critic, [], _on_sim_add_critic)
	for cid in CriticsManager.CRITIC_IDS:
		_critic_option.add_item(cid)

	var press_btn := Button.new()
	press_btn.text = LABELS.btn_press_year
	press_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	press_btn.pressed.connect(_on_sim_press_year)
	vbox.add_child(press_btn)


func _build_section_finale() -> void:
	var vbox := _make_section(LABELS.section_finale)
	_section_containers.append(vbox)

	var layer_lbl := Label.new()
	layer_lbl.text = "Force layer:"
	vbox.add_child(layer_lbl)
	var layers_row := HBoxContainer.new()
	layers_row.add_theme_constant_override("separation", 4)
	vbox.add_child(layers_row)
	for item in [
		{"t": "LAYER_0", "v": FinaleStateConst.FinaleState.LAYER_0_BLEEDING},
		{"t": "LAYER_1", "v": FinaleStateConst.FinaleState.LAYER_1_VOICE},
		{"t": "LAYER_2", "v": FinaleStateConst.FinaleState.LAYER_2_BROKEN},
		{"t": "LAYER_3", "v": FinaleStateConst.FinaleState.LAYER_3_META},
	]:
		var btn := Button.new()
		btn.text = String(item["t"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_force_layer.bind(int(item["v"])))
		layers_row.add_child(btn)

	var ending_lbl := Label.new()
	ending_lbl.text = "Play ending:"
	vbox.add_child(ending_lbl)
	var endings_grid := GridContainer.new()
	endings_grid.columns = 2
	vbox.add_child(endings_grid)
	var ending_specs: Array = [
		{"t": "ARCHITECT", "v": FinaleStateConst.Ending.ARCHITECT},
		{"t": "GREEDY",    "v": FinaleStateConst.Ending.GREEDY},
		{"t": "SLEEPY",    "v": FinaleStateConst.Ending.SLEEPY},
		{"t": "BURNED",    "v": FinaleStateConst.Ending.BURNED},
		{"t": "BREAKER",   "v": FinaleStateConst.Ending.BREAKER},
		{"t": "TRANQUILITY", "v": FinaleStateConst.Ending.TRANQUILITY},
	]
	for item in ending_specs:
		var btn := Button.new()
		btn.text = String(item["t"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_play_ending.bind(int(item["v"])))
		endings_grid.add_child(btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset finale → NORMAL"
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.pressed.connect(_on_reset_finale)
	vbox.add_child(reset_btn)


func _build_section_status() -> void:
	var vbox := _make_section(LABELS.section_status)
	_section_containers.append(vbox)
	_status_label = RichTextLabel.new()
	_status_label.bbcode_enabled = true
	_status_label.fit_content = true
	_status_label.custom_minimum_size = Vector2(0, 120)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(_status_label)
	_refresh_status()


func _make_section(title: String) -> VBoxContainer:
	var sep := HSeparator.new()
	_main_vbox.add_child(sep)
	var hdr := Label.new()
	hdr.text = "  " + title
	hdr.add_theme_color_override("font_color", Color(0.5, 0.7, 0.5))
	_main_vbox.add_child(hdr)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_vbox.add_child(vbox)
	return vbox


func _add_spin_row(parent: Control, label_text: String, min_val: float, max_val: float, current: float) -> SpinBox:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var spin := SpinBox.new()
	spin.min_value = min_val
	spin.max_value = max_val
	spin.step = 1.0 if max_val <= 100.0 else 1000.0
	spin.value = current
	spin.custom_minimum_size = Vector2(100, 0)
	row.add_child(spin)
	var btn := Button.new()
	btn.text = LABELS.btn_apply
	row.add_child(btn)
	return spin


func _add_option_row(parent: Control, btn_label: String, _items: Array, callback: Callable) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(opt)
	var btn := Button.new()
	btn.text = btn_label
	btn.pressed.connect(callback)
	row.add_child(btn)
	return opt


func _subscribe_signals() -> void:
	GameState.money_changed.connect(_on_gs_signal.bind("money_changed"))
	GameState.reputation_changed.connect(_on_gs_signal_rep)
	GameState.tech_level_changed.connect(_on_gs_signal.bind("tech_level_changed"))
	GameState.team_changed.connect(_on_team_changed)
	GameState.project_released.connect(_on_gs_signal.bind("project_released"))
	GameState.burnout_started.connect(_on_gs_signal.bind("burnout_started"))
	GameState.endgame_started.connect(_on_gs_signal.bind("endgame_started"))
	GameState.tier5_unlocked_signal.connect(_on_gs_signal.bind("tier5_unlocked"))
	CompetitorReleasesJournal.competitor_released.connect(_on_gs_signal.bind("competitor_released"))
	MediaMultipliers.media_event_started.connect(_on_gs_signal.bind("media_event_started"))


func _on_gs_signal(tag: String) -> void:
	_push_signal_log(tag)


func _on_gs_signal_rep(new_val: float, _delta: float, reason: String) -> void:
	_push_signal_log("reputation_changed → %.1f (%s)" % [new_val, reason])


func _on_team_changed() -> void:
	_push_signal_log("team_changed")
	_rebuild_burnout_option()


func _push_signal_log(text: String) -> void:
	var entry: String = "[%d] %s" % [TimeManager.current_week, text]
	_signal_log.append(entry)
	if _signal_log.size() > SIGNAL_LOG_CAP:
		_signal_log.pop_front()


func _on_advance_weeks(count: int) -> void:
	TimeManager.pause()
	for i in count:
		TimeManager.advance(1)
	_refresh_time_label()


func _on_era_jump(opt: OptionButton) -> void:
	var idx: int = opt.selected
	if idx < 0 or idx >= ERA_YEARS.size():
		return
	var target_year: int = ERA_YEARS[idx].year
	GameState.fast_forward_to_year(target_year)
	_refresh_time_label()


func _refresh_time_label() -> void:
	if _time_label != null:
		_time_label.text = _get_time_text()


func _get_time_text() -> String:
	var week: int = TimeManager.current_week
	var year: int = TimeManager.get_year()
	var era: Dictionary = EraManager.current_era()
	var era_name: String = str(era.get("name", "?"))
	return "Нед.%d  |  %d  |  %s" % [week, year, era_name]


func _on_apply_rep() -> void:
	GameState.reputation = clampf(_rep_spin.value, 0.0, 100.0)
	GameState.reputation_changed.emit(GameState.reputation, 0.0, "debug_overlay")


func _on_apply_money() -> void:
	var delta: float = _money_spin.value - GameState.money
	if delta >= 0.0:
		GameState.add_money(delta)
	else:
		GameState.spend_money(-delta)


func _on_apply_tech() -> void:
	GameState.tech_level = clampf(_tech_spin.value, 0.0, 1000.0)
	GameState.tech_level_changed.emit(GameState.tech_level)


func _on_console_toggled(enabled: bool, console_id: String) -> void:
	GameState.unlocks[console_id] = enabled
	GameState.unlock_acquired.emit(console_id)


func _on_trigger_hardware_lab() -> void:
	if not GameState.tier5_unlocked:
		GameState.tier5_unlocked = true
		GameState.tier5_unlocked_signal.emit()
		_push_signal_log("debug: tier5 force-unlocked")
	else:
		_push_signal_log("debug: tier5 already unlocked")


func _on_trigger_prologue_restart() -> void:
	GameState.prologue_state = "not_started"
	GameState.prologue_scene_index = 0
	var prologue_scene: PackedScene = load("res://scenes/screens/prologue.tscn")
	if prologue_scene == null:
		_push_signal_log("debug: prologue.tscn не найдена")
		return
	var prologue_node: Node = prologue_scene.instantiate()
	get_tree().current_scene.add_child(prologue_node)
	_push_signal_log("debug: prologue restarted")


func _on_trigger_cinematic() -> void:
	CriticsManager.ensure_generated()
	var fake_entry: Dictionary = {
		"id": "critic_a",
		"name": str(CriticsManager.CRITIC_NAMES[0]) if not GameState.critics.is_empty() else "Критик А",
		"score": 74,
		"archetype": "строгий объективист",
		"mood": 60.0,
		"severity": 1.1,
		"had_promo": false,
		"affinity_mod": 0,
		"goodwill": 5,
		"publication_id": "pub_igrotechnika",
		"quote": "Игра демонстрирует внимательность к деталям. Разработчики понимают свою аудиторию.",
		"modifier_breakdown": [
			{"label": "Debug: fake review", "value": 0, "color": "green"},
		],
	}
	var fake_project: Project = GameState.current_project
	if fake_project == null and not GameState.released_games.is_empty():
		fake_project = null
	var cin_script: GDScript = load("res://scripts/ui/cinematic_review.gd")
	if cin_script == null:
		_push_signal_log("debug: cinematic_review.gd не найден")
		return
	var cin: Control = cin_script.new() as Control
	if cin == null:
		_push_signal_log("debug: cinematic_review создать не удалось")
		return
	get_tree().current_scene.add_child(cin)
	cin.call("populate", fake_entry, fake_project)
	cin.call("appear")
	_push_signal_log("debug: cinematic review запущен")


func _on_trigger_finale_state() -> void:
	GameState.reputation = FINALE_REP
	GameState.reputation_changed.emit(FINALE_REP, FINALE_REP - GameState.reputation, "debug_finale")
	var delta: float = FINALE_MONEY - GameState.money
	if delta > 0.0:
		GameState.add_money(delta)
	var fi: int = 0
	while GameState.franchises.size() < FINALE_FRANCHISES:
		var fake_id: String = "debug_franchise_%d" % fi
		if not GameState.franchises.has(fake_id):
			GameState.franchises[fake_id] = {
				"title": "Debug Game %d" % fi,
				"release_count": 5,
				"release_indices": [],
			}
		fi += 1
	if _rep_spin != null:
		_rep_spin.value = GameState.reputation
	if _money_spin != null:
		_money_spin.value = GameState.money
	_push_signal_log("debug: финал-состояние выставлено")


func _on_sim_competitor() -> void:
	var idx: int = _competitor_option.selected
	if idx < 0 or idx >= FAKE_COMPETITORS.size():
		return
	var comp: Dictionary = FAKE_COMPETITORS[idx]
	var entry: Dictionary = {
		"id": "debug_competitor_%d_%d" % [idx, TimeManager.current_week],
		"title": "Debug: %s %s" % [comp.studio, comp.genre],
		"genre": comp.genre,
		"studio": comp.studio,
		"era": str(EraManager.current_era().get("id", "era_dawn")),
		"year": TimeManager.get_year(),
		"rating": 70,
		"_added_week": TimeManager.current_week,
		"_added_year": TimeManager.get_year(),
		"etalon": "",
	}
	CompetitorReleasesJournal.journal.append(entry)
	CompetitorReleasesJournal.competitor_released.emit(entry)
	_push_signal_log("debug: competitor_released [%s]" % comp.genre)


func _on_sim_media() -> void:
	var idx: int = _media_option.selected
	var fake_events: Array = [
		{"id": "dbg_rpg_boom",    "multipliers": {"rpg": 1.5},      "duration_weeks": 26},
		{"id": "dbg_action_cr",   "multipliers": {"action": 0.7},   "duration_weeks": 13},
		{"id": "dbg_puzzle_tr",   "multipliers": {"puzzle": 1.3},   "duration_weeks": 26},
		{"id": "dbg_strategy_bm", "multipliers": {"strategy": 1.4}, "duration_weeks": 26},
	]
	if idx < 0 or idx >= fake_events.size():
		return
	MediaMultipliers._inject_event(fake_events[idx], TimeManager.current_week)
	_push_signal_log("debug: media_event [%s]" % fake_events[idx].id)


func _on_sim_burnout() -> void:
	var idx: int = _burnout_option.selected
	if idx < 0 or idx >= GameState.team.size():
		return
	var emp: Employee = GameState.team[idx]
	emp.stress = Employee.STRESS_MAX
	emp.burnout_active = true
	GameState.stress_changed.emit(emp, emp.stress)
	GameState.burnout_started.emit(emp)
	_push_signal_log("debug: burnout → %s" % emp.employee_name)


func _on_sim_add_critic() -> void:
	var idx: int = _critic_option.selected
	if idx < 0 or idx >= CriticsManager.CRITIC_IDS.size():
		return
	var cid: String = CriticsManager.CRITIC_IDS[idx]
	for c in GameState.critics:
		if str(c.get("id", "")) == cid:
			_push_signal_log("debug: критик %s уже в пуле" % cid)
			return
	var rng := RandomNumberGenerator.new()
	rng.seed = randi()
	var new_critic: Dictionary = {
		"id": cid,
		"name": CriticsManager.CRITIC_NAMES[idx],
		"genre_bias": {},
		"severity": rng.randf_range(CriticsManager.SEVERITY_MIN, CriticsManager.SEVERITY_MAX),
		"mood": CriticsManager.STARTING_MOOD,
	}
	for gid in ContentLoader.genre_ids():
		new_critic.genre_bias[gid] = rng.randf_range(
			CriticsManager.GENRE_BIAS_MIN, CriticsManager.GENRE_BIAS_MAX
		)
	GameState.critics.append(new_critic)
	_push_signal_log("debug: добавлен критик %s" % cid)


func _on_sim_press_year() -> void:
	CriticsManager.annual_mood_drift()
	_push_signal_log("debug: annual_mood_drift() вызван")


func _on_force_layer(layer: int) -> void:
	# Bypasses _can_progress guards intentionally — this is a debug tool.
	# The setter on finale_layer emits finale_layer_changed automatically.
	GameState.finale_layer = layer
	_push_signal_log("debug: финал → layer=%d" % layer)


func _on_play_ending(ending: int) -> void:
	# Production requires LAYER_3 before playing an ending; force it here.
	if GameState.finale_layer < FinaleStateConst.FinaleState.LAYER_3_META:
		_on_force_layer(FinaleStateConst.FinaleState.LAYER_3_META)
	FinaleManager.play_ending(ending)
	_push_signal_log("debug: ending=%d (%s)" % [ending, FinaleStateConst.ENDING_NAMES[ending]])


func _on_reset_finale() -> void:
	FinaleManager.reset_finale()
	_push_signal_log("debug: финал сброшен → NORMAL")


func _on_toggle_collapse() -> void:
	_collapsed = !_collapsed
	_scroll.visible = !_collapsed
	_collapse_btn.text = LABELS.btn_expand if _collapsed else LABELS.btn_collapse


func _rebuild_burnout_option() -> void:
	if _burnout_option == null:
		return
	_burnout_option.clear()
	for emp in GameState.team:
		_burnout_option.add_item(emp.employee_name)


func _refresh_status() -> void:
	if _status_label == null:
		return
	_refresh_time_label()
	_rebuild_burnout_option()

	var lines: Array = []

	lines.append("[color=cyan]Сигналы:[/color]")
	var log_slice: Array = _signal_log.slice(max(0, _signal_log.size() - 5), _signal_log.size())
	for entry in log_slice:
		lines.append("  " + str(entry))
	if log_slice.is_empty():
		lines.append("  (нет)")

	lines.append("[color=cyan]Media-events:[/color]")
	var active_events: Array = MediaMultipliers.list_active_events()
	if active_events.is_empty():
		lines.append("  (нет)")
	else:
		for ev in active_events.slice(0, 5):
			var event_data: Dictionary = ev.get("event_data", {})
			lines.append("  %s ×%.2f (до нед.%d)" % [
				str(ev.get("genre_id", "?")),
				float(ev.get("multiplier", 1.0)),
				int(ev.get("expire_week", 0))
			])

	lines.append("[color=cyan]Dev-events:[/color]")
	lines.append("  spawned=%d" % GameState.dev_events_spawned_for_project)

	lines.append("[color=cyan]Критики:[/color]")
	for c in GameState.critics:
		lines.append("  %s mood=%.0f" % [str(c.get("name", "?")), float(c.get("mood", 50.0))])

	lines.append("[color=cyan]Market share:[/color]")
	for console_id in GameState.market_share.keys():
		lines.append("  %s: %.1f%%" % [str(console_id), float(GameState.market_share[console_id])])

	lines.append("[color=cyan]Релизы (свои):[/color]")
	var own := GameState.released_games
	var own_slice: Array = own.slice(max(0, own.size() - 5), own.size())
	for rg in own_slice:
		lines.append("  %s — %d" % [str(rg.title), int(rg.rating)])
	if own_slice.is_empty():
		lines.append("  (нет)")

	lines.append("[color=cyan]Релизы (конкуренты):[/color]")
	var comp_j: Array = CompetitorReleasesJournal.journal
	var comp_slice: Array = comp_j.slice(max(0, comp_j.size() - 5), comp_j.size())
	for r in comp_slice:
		lines.append("  %s [%s]" % [str(r.get("title", "?")), str(r.get("genre", "?"))])
	if comp_slice.is_empty():
		lines.append("  (нет)")

	_status_label.text = "\n".join(lines)
