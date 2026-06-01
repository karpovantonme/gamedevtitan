extends Node

# GameState — состояние партии (autoload).
# Хранит деньги, команду, текущий проект, историю релизов.
# В фокус-модели (рубеж 1 Фазы 1) GameState — координатор тика:
# подписан на TimeManager.tick, каждую неделю списывает payroll и двигает
# симуляцию активного проекта через DevelopmentSim.

signal money_changed(new_value: float)
signal project_started(project)
signal project_progressed(project)
signal project_released(released_game)
signal team_changed()
signal payroll_charged(amount: float, week: int)
signal tech_level_changed(new_level: float)
signal unlock_acquired(unlock_id: String)
signal morale_changed(employee: Employee, delta: float, reason: String)
signal relationship_changed(id_a: String, id_b: String, delta: float, reason: String)
signal life_event_pending(event: Dictionary)
signal life_event_resolved(event: Dictionary, choice_key: String)
signal employee_left(employee: Employee, reason: String)
signal reputation_changed(new_value: float, delta: float, reason: String)
signal hype_changed(new_value: float, delta: float, reason: String)
signal fanbase_changed(new_value: float, delta: float, reason: String)
signal endgame_started(initial_pressure: int)
signal endgame_goal_completed(goal_id: String, summary: String)
signal prologue_scene_progressed(scene: Dictionary)
signal prologue_completed(choices: Dictionary)
signal finale_triggered(branch: String)
signal finale_completed(branch: String)
# Проход 21 / A1 — слоёвая модель финала Stanley Parable.
# finale_layer_changed: new_layer — FinaleStateConst.FinaleState (int 0..6).
# finale_ending_chosen: ending — FinaleStateConst.Ending (int 0..5).
# phase_0_ui подписывается на finale_ending_chosen для swap'а на сцену концовки.
# meta_layer (A5) / button_swap (A4) / narrator (A3) — подписываются на
# finale_layer_changed для активации своей логики.
signal finale_layer_changed(new_layer: int)
signal finale_ending_chosen(ending: int)
# P21 / B1 — E3: ползунок «Реальность» в settings_modal пишет finale_reality_value.
# Setter эмитит этот сигнал → MetaLayer._on_reality_changed обновляет шейдер.
signal finale_reality_changed(value: float)
# P6: «прозрачная связь» по правилу 7 CLAUDE.md — greed-chip в HUD подписывается
# на этот сигнал и обновляется реактивно. Эмиттится из MoralityTracker.record.
signal greed_changed(new_value: int, delta: int, reason: String)
# P15-A #5: культовый резонанс — cult_followers растут при попадании в культовое сочетание.
signal cult_followers_changed(new_value: int, delta: int, reason: String)
# P15-A #5: культовая комбинация сработала при релизе — UI показывает золотую печать.
signal cult_resonance_triggered(combination_data: Dictionary)
# P15-A §3: критик перешёл в другое издание (Press Room timeline обновляется).
signal critic_changed_publication(critic_id: String, old_pub: String, new_pub: String)
# P14-A: сигналы стресса и выгорания.
signal stress_changed(employee: Employee, new_stress: int)
signal burnout_started(employee: Employee)
signal employee_returned(employee: Employee)
# P16-D: эпохальный glitch при релизе игры с bug_count > 30.
# Эмиттится ReleaseManager после релиза — EraGlitchEffect подписывается и триггерит визуальный эффект.
signal release_glitch_triggered(era_id: String, severity: float)
# Проход 17 / A #17 — контракты издателей.
signal contract_accepted(contract: Dictionary)
signal contract_overdue(contract: Dictionary, weeks_overdue: int)
signal contract_completed(contract: Dictionary)
signal franchise_locked_signal(franchise_id: String)
# Проход 18 / A — Hardware Lab (Tier 5 endgame).
signal tier5_unlocked_signal()
# P19-B Разрыв 3: эмитируется при запуске консоли в производство.
# Слушатели (Press Room, CriticsManager и др.) могут реагировать на запуск.
signal console_launched(console_id: String, config: Dictionary)
# P20-A6: экран выбора после релиза — «Издать самому / Найти издателя / DLC».
# post_release_choice_required эмитится из ReleaseManager.release() сразу после
# создания ReleasedGame. UI-слой (phase_0_ui) инстанцирует overlay асинхронно.
# post_release_choice_made эмитится overlay'ом при выборе игрока.
signal post_release_choice_required(released_game: ReleasedGame)
signal post_release_choice_made(released_game: ReleasedGame, choice: String)
# P20-A5: топ-3 рецензии каждого релиза показываются полноэкранным газетным разворотом.
# Эмитится из CriticsManager._emit_top3_reviews_for_project() после сбора всех рецензий.
# critic_id   — id критика (из CRITIC_IDS).
# project     — объект Project (по нему GameCover и прочие данные).
# score       — итоговый балл этой конкретной рецензии.
# full_text   — полный текст рецензии (quote).
signal fullscreen_review_requested(critic_id: String, project: Project, score: int, full_text: String)

# Проход 2 / Этап 1 dev signal — для --skip-prologue. UI ловит и сразу
# переключает на main UI без показа recap-сцены пролога. Production-флоу
# не использует этот сигнал.
signal dev_skip_to_main_ui()

# Emitted when a pending port ships: the port was queued via ship-now-port-later
# and its release_week has arrived. UI listeners can show a toast notification.
signal port_shipped(target_platform: String, revenue: float, source_game_title: String)

# Проход 6 / Этап 1 — баланс петли (2026-05-25).
# До правки: 50000.0 → плейтест Антона + sweep: 7/10 партий ломаются на 1-2 релизе.
# В P3S5 уже была «гаражная» команда 750$/нед и старт впритык — но без буфера
# на провал первого релиза или чуть длиннее второй проект. После: 75000.0
# (1.5×) даёт «подушку» на провал/доводку, но не уходит в роскошь.
# Альтернативы: 100k+ — натуралистично теряется гаражная эстетика; 60k — почти
# не меняет картину sweep'а (тестировано). 75k — sweet spot между «легко» и
# «впритык». Sweep после: ≥3 релизов без катастрофы вырастает с 30% до 70%+.
const STARTING_MONEY: float = 75000.0
const STARTING_TECH_LEVEL: float = 1.0

var studio_name: String = "Студия игрока"
var money: float = 0.0
var current_project: Project = null
var team: Array[Employee] = []
var released_games: Array[ReleasedGame] = []
var tech_level: float = STARTING_TECH_LEVEL
var unlocks: Dictionary = {}        # unlock_id -> bool
var relationships: Dictionary = {}  # pair_key -> float (RelationshipsManager.SCORE_MIN..MAX)
var event_log: Array = []           # хроника событий рубежа 2: морали, отношений, жизни
var pending_events: Array = []      # жизненные события, ожидающие решения игрока
var events_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _events_counter: int = 0        # монотонный id событий
var reputation: float = ReputationManager.STARTING_REPUTATION  # 0..100, «вес имени»
var hype: float = 0.0               # 0..100, копится перед релизом, сбрасывается после
var fanbase: float = 0.0            # лояльные покупатели (целое в сути, float для точности)
var critics: Array = []             # 4 «обезличенных» критика (CriticsManager создаёт)
var franchises: Dictionary = {}     # id → record (FranchiseManager.create_for_release)
var _franchise_counter: int = 0     # монотонный id для новых франшиз
var money_history: Array[float] = []  # rolling buffer для дирижёра, последние недели
var last_director_tick_week: int = 0  # когда DirectorManager в последний раз тикал
var last_director_event_week: int = 0  # последний впрыск — для кулдауна
var market_downturn_end_week: int = 0  # пока current_week < этого, audience × 0.7 (рубеж 5 + шаг 0 рубежа 6)
# P10-S2: режиссёр темпа dev-событий (in-project события «наполненной середины»).
# last_dev_event_week — для cooldown 4-6 нед между впрысками.
# dev_events_spawned_for_project — счётчик за текущий проект; сбрасывается при
# project_started (CAP_PER_PROJECT в DirectorEvents).
var last_dev_event_week: int = 0
var dev_events_spawned_for_project: int = 0
var endgame_active: bool = false           # рубеж 6: игрок в эндгейм-режиме
var endgame_offered: bool = false          # campaign_complete уже создан (не дублировать)
var endgame_pressure: int = 0              # 0..4, ось богатство → давление
var endgame_last_pressure_check_week: int = 0  # для пересчёта раз в 26 недель
var prestige_points: int = 0               # счётчик прогресса эндгейма
var endgame_goals: Dictionary = {}         # goal_id → bool (5 целей, см. EndgameManager)
# Рубеж 7: пролог, мета-финал, трекинг «жадности».
var prologue_state: String = "not_started"  # not_started / in_progress / completed
var prologue_scene_index: int = 0
var prologue_choices: Dictionary = {}      # scene_id → choice_key
var greed_score: int = 0                   # MoralityTracker накапливает
# P15-A #5: культовые последователи — особая аудитория, которая ценит «правильные» сочетания.
var cult_followers: int = 0
var finale_level: int = 0                  # LEGACY: индекс внутри 4-уровневого лабиринта.
var finale_branch: String = ""             # LEGACY: default / negative.
var finale_offered: bool = false
# Проход 21 / A1 — каноническая слоёвая модель (FinaleStateConst.FinaleState).
# finale_layer: 0=NORMAL, 1=LAYER_0_BLEEDING, 2=LAYER_1_VOICE, 3=LAYER_2_BROKEN,
#               4=LAYER_3_META, 5=ENDING_PLAYING, 6=ENDING_DONE.
# Тип int — обязательное требование PO (решение 2 АДДЕНДУМ 2026-05-29).
# Миграция legacy String saves: см. save_manager.gd::_apply_game_state.
# Setter only emits the layer_changed signal; the legacy String mirror field
# has been removed. Old saves with `finale_state` are still migrated to the
# enum on load (see save_manager.gd::_apply_game_state).
var finale_layer: int = 0 :  # FinaleStateConst.FinaleState.NORMAL
	set(v):
		finale_layer = v
		finale_layer_changed.emit(v)
# finale_ending: FinaleStateConst.Ending (0..5) или -1 если не определена.
var finale_ending: int = -1
# Idle accumulator в финале — для скрытой концовки TRANQUILITY (30 мин бездействия).
# Обновляется в phase_0_ui._process; сбрасывается в _unhandled_input при любом
# действии игрока. (P21 кикоф, секция «phase_0_ui — что добавить».)
var finale_idle_seconds: float = 0.0
# P21 / B1 — E3: ползунок «Реальность» (0..100). Default 100 = «Реальность включена».
# Setter эмитит finale_reality_changed → MetaLayer обновляет шейдер искажения.
var finale_reality_value: float = 100.0 :
	set(v):
		finale_reality_value = v
		finale_reality_changed.emit(v)
# Счётчики для choose_ending / прогрессии слоёв.
# broke_ui_count → BREAKER ending. A4 (Слой 2 / ломка UI) инкрементит при действиях
# игрока с «странными» UI-элементами (slider Реальность, mock-кнопки).
var broke_ui_count: int = 0
# narrator_reactions_count — суммарное число реакций Narrator на действия игрока
# (P21: LAYER_1_VOICE → LAYER_2_BROKEN порог 8). A3 инкрементит через Narrator.react().
var narrator_reactions_count: int = 0
# ui_manipulations_count — суммарное число «странностей UI» отыгранных движком
# (swap кнопок, флип цвета, и т.д.). A4 инкрементит. Порог L2→L3 = 15.
var ui_manipulations_count: int = 0
# last_quit_timestamp — Time.get_unix_time_from_system() при выходе из игры.
# A5 (meta_layer) в Слое 3 читает: «Я ждал тебя N дней. Где ты был?».
# Persisted через save_manager.
var last_quit_timestamp: int = 0
# team_high_burnout_count — счётчик случаев burnout_started в команде за партию.
# Подписка ниже в _ready на burnout_started → инкремент.
# Используется FinaleManager.choose_ending для BURNED concovки (порог >= 3).
var team_high_burnout_count: int = 0
# P4: прозрачная экономика — мягкое банкротство.
# consecutive_weeks_in_red — счётчик недель подряд с money < 0 (после payroll-tick).
# При достижении CrisisManager.UNPAID_WAGES_THRESHOLD триггерится уход «самого
# дорогого». Сбрасывается при money >= 0 или при увольнении (даём передышку).
var consecutive_weeks_in_red: int = 0
# crisis_endure_active — игрок выбрал «терпеть» в КРИЗИС'е. Пока флаг + money<0,
# каждый week tick мораль всех −5. Сбрасывается когда money >= 0.
var crisis_endure_active: bool = false
# last_crisis_week — для cooldown 8 недель между КРИЗИС-событиями.
var last_crisis_week: int = -999
# Проход 2 / Этап 5 (Артдир): онбординг по модели GDT — узкий старт + прогрессивное
# раскрытие. Tier 0 (старт партии) — все 5 флагов = false → урезанные picker'ы +
# скрытые карточки. После 1-го релиза 4 из 5 поднимаются (genres/themes/hiring/
# upgrades). После 3-го релиза — focus_custom. После 5-го — апгрейды-unlocks
# (это уже работает через UpgradesManager.can_buy_unlock). См. бриф
# `studio/phase-1-p2-stage5-artdir-onboarding.md`.
var tutorial_genres_open: bool = false        # все 10 жанров доступны (false → action/rpg/puzzle)
var tutorial_themes_open: bool = false        # все 10 тем (false → sci_fi/fantasy/mystery)
var tutorial_hiring_open: bool = false        # НАЙМ-секция в setup-drawer
var tutorial_upgrades_open: bool = false      # HUD-кнопка «⚒ РАЗВИТИЕ» + drawer
var tutorial_custom_focus_open: bool = false  # toggle «свой выбор» в фокус-секции
# Счётчик показов Game Report — для решения «показывать ли ещё». Условие:
# < 2 — всегда; == 2 и rating < 60 — показ; иначе — пропуск.
var game_reports_shown_count: int = 0

# Проход 13 / A2 — мировые события из AntigravityContent (events.json, 600 шт.).
# world_event_cooldowns: ev_id (String) -> next_eligible_week (int). Уважает
# поле cooldown_weeks в событии. Параллельно с life-events и dev-events:
# EventsManager.maybe_spawn_world_event() работает поверх существующего пайплайна,
# не вытесняет старые источники событий.
var world_event_cooldowns: Dictionary = {}
var last_world_event_week: int = -999  # для глобального min-gap между world-event'ами
# P14-A: трекинг кранча для выгорания.
# crunch_weeks_active — сколько недель подряд идёт активный проект (без перерыва).
# Если > CRUNCH_THRESHOLD_WEEKS — каждую неделю stress += CRUNCH_STRESS_PER_WEEK.
# При отсутствии кранча — stress -= STRESS_RECOVERY_PER_WEEK (минимум 0).
var crunch_weeks_active: int = 0

# Проход 17 / A #17 — контракты издателей.
# active_contracts: Array[Dictionary], каждый Dictionary:
#   advance       : float   — сумма аванса
#   deadline_week : int     — неделя дедлайна
#   penalty_per_week : float — штраф за просрочку (advance × 0.1)
#   franchise_id  : String  — привязка к франшизе (если для сиквела, иначе "")
#   required_rating : int   — минимальный рейтинг (50)
#   accepted_week : int     — когда принят
#   completed     : bool    — выполнен (игра выпущена в срок)
#   overdue       : bool    — просрочен
var active_contracts: Array = []

# franchise_locked: {franchise_id: bool} — заблокированные издателем франшизы.
# При рейтинге < required_rating по контракту → franchise_locked[id] = true.
var franchise_locked: Dictionary = {}

# Проход 18 / A — Tier 5 Hardware Lab.
# tier5_unlocked: bool — открыт после достижения всех условий Tier 5.
# console_in_production: bool — игрок запустил производство TIGER PRO.
# console_config: Dictionary — выбранные компоненты {cpu, ram, gpu, sound, storage, cartridge_format, cooling, video_output}.
# market_share: Dictionary — доля рынка {"tiger_pro": float, "snes_pro": float, "genesis_ii": float}.
var tier5_unlocked: bool = false
var console_in_production: bool = false
var console_config: Dictionary = {}
var market_share: Dictionary = {"tiger_pro": 0.0, "snes_pro": 48.0, "genesis_ii": 32.0}
# Накопленный доход всех релизов (суммируется при record_release, используется для Tier 5 unlock).
var cumulative_revenue: float = 0.0

# P19 / Поток A — Debug-оверлей.
# debug_mode: true → overlay доступен через F12. По умолчанию false.
# Активируется через --debug CLI флаг (см. main.gd) или вручную в сессии.
var debug_mode: bool = false

# Pass 22 / A3 — queued ports (ship-now-port-later).
# Each entry: {game_title, target_platform, release_week, cost}
# Written by release_modal when the player chooses ship-now-port-later.
# Consumed by a future weekly tick handler (Pass 22.1 / A4 scope).
var pending_ports: Array = []

# has_own_console — true when Hardware Lab Tier 5 has finished production.
# Mirrors hardware_lab progression; kept here so PlatformsManager._resolve_platforms
# can query it without a direct reference to the hardware subsystem.
var has_own_console: bool = false

# Проход 17 / A — спавн-трекинг для publisher_offer событий.
var last_publisher_offer_week: int = -999
# Интервал спавна: 8-26 недель (random). Хранит следующую неделю спавна.
var next_publisher_offer_week: int = -1


func _ready() -> void:
	reset()
	# Подписку на TimeManager.tick можно ставить здесь сразу: signal — поле
	# класса, оно существует с момента инстанцирования autoload-а. Порядок
	# вызовов _ready между autoload-ами для этого неважен.
	TimeManager.tick.connect(_on_week_tick)
	# Проход 21 / A1 — инкремент team_high_burnout_count для FinaleManager.choose_ending
	# (BURNED ending триггерится при count >= 3 за партию). Сигнал burnout_started
	# эмитится из _weekly_stress_pass когда сотрудник впервые переходит порог стресса.
	burnout_started.connect(_p21_on_burnout_started)


# Проход 21 / A1 — счётчик burnout-эпизодов команды (для choose_ending BURNED).
func _p21_on_burnout_started(_emp) -> void:
	team_high_burnout_count += 1


func reset() -> void:
	studio_name = "Студия игрока"
	money = STARTING_MONEY
	current_project = null
	team.clear()
	released_games.clear()
	tech_level = STARTING_TECH_LEVEL
	unlocks.clear()
	relationships.clear()
	event_log.clear()
	pending_events.clear()
	_events_counter = 0
	events_rng.seed = 0  # детерминизм; sweep/sim перетирают своим seed-ом отдельно
	reputation = ReputationManager.STARTING_REPUTATION
	hype = 0.0
	fanbase = 0.0
	critics.clear()
	franchises.clear()
	_franchise_counter = 0
	money_history.clear()
	last_director_tick_week = 0
	last_director_event_week = 0
	market_downturn_end_week = 0
	# P10-S2: сброс трекинга dev-событий.
	last_dev_event_week = 0
	dev_events_spawned_for_project = 0
	endgame_active = false
	endgame_offered = false
	endgame_pressure = 0
	endgame_last_pressure_check_week = 0
	prestige_points = 0
	endgame_goals.clear()
	prologue_state = "not_started"
	prologue_scene_index = 0
	prologue_choices.clear()
	greed_score = 0
	finale_level = 0
	finale_branch = ""
	finale_offered = false
	# Проход 21 / A1 — слоёвая модель.
	finale_layer = 0  # FinaleStateConst.FinaleState.NORMAL — setter эмитит layer_changed(0)
	finale_ending = -1
	finale_idle_seconds = 0.0
	# P21 / B1 — E3: сброс ползунка «Реальность».
	finale_reality_value = 100.0
	broke_ui_count = 0
	narrator_reactions_count = 0
	ui_manipulations_count = 0
	last_quit_timestamp = 0
	team_high_burnout_count = 0
	consecutive_weeks_in_red = 0
	crisis_endure_active = false
	last_crisis_week = -999
	# Проход 2 / Этап 5 (Артдир): онбординг-флаги — все в false на новую партию.
	tutorial_genres_open = false
	tutorial_themes_open = false
	tutorial_hiring_open = false
	tutorial_upgrades_open = false
	tutorial_custom_focus_open = false
	game_reports_shown_count = 0
	# Проход 13 / A2 — мировые события Antigravity.
	world_event_cooldowns.clear()
	last_world_event_week = -999
	# P14-A: сброс счётчика кранча.
	crunch_weeks_active = 0
	# P15-A #5: культовые последователи.
	cult_followers = 0
	# Проход 17 / A #17 — контракты издателей.
	active_contracts.clear()
	franchise_locked.clear()
	last_publisher_offer_week = -999
	next_publisher_offer_week = -1
	# Проход 18 / A — Hardware Lab.
	tier5_unlocked = false
	console_in_production = false
	console_config.clear()
	market_share = {"tiger_pro": 0.0, "snes_pro": 48.0, "genesis_ii": 32.0}
	cumulative_revenue = 0.0
	# Проход 17 / A — сброс истории продаж.
	SalesManager.reset_history()
	# Pass 28 / Stream A0 — wipe the milestone ledger so a fresh game does not
	# inherit the previous studio's legacy hits.
	LegacyManager.reset()
	# Пролог стартует автоматически при новой партии (рубеж 7, C).
	PrologueManager.start()
	money_changed.emit(money)
	team_changed.emit()
	tech_level_changed.emit(tech_level)
	reputation_changed.emit(reputation, 0.0, "reset")
	hype_changed.emit(hype, 0.0, "reset")
	fanbase_changed.emit(fanbase, 0.0, "reset")
	# P6-ревью P1-4: greed_changed.emit(0, 0, "reset") — без этого после restart'а
	# партии без re-enter prologue greed-chip оставался visible с прошлым значением
	# (HUD-обработчик уйдёт в visible=false по new_value<=0).
	greed_changed.emit(0, 0, "reset")


func add_money(amount: float) -> void:
	money += amount
	money_changed.emit(money)


func spend_money(amount: float) -> void:
	# P4: money МОЖЕТ уходить в минус — это часть мягкого банкротства.
	# Видимость минуса обеспечивает UI через сигнал money_changed:
	#   - runway-chip в HUD (visible когда runway ≤ 4)
	#   - money chip переключает state на zero (magenta breathing)
	#   - CrisisManager триггерит событие "crisis" при первом переходе money<0
	#   - после 3 недель в минусе самый дорогой уходит (unpaid_wages)
	# Возвращаемого значения нет — вызовы списывают деньги безусловно.
	money -= amount
	money_changed.emit(money)


func add_employee(employee: Employee) -> void:
	team.append(employee)
	team_changed.emit()


const DEPARTURE_PROJECT_PROGRESS_LOSS: float = 0.15
const DEPARTURE_TEAM_MORALE_PENALTY: float = 10.0


func remove_employee(employee_id: String, reason: String) -> Employee:
	for i in team.size():
		if team[i].id == employee_id:
			var emp: Employee = team[i]
			team.remove_at(i)
			event_log.append({
				"week": TimeManager.current_week,
				"type": "employee_left",
				"employee_id": emp.id,
				"employee_name": emp.employee_name,
				"reason": reason,
			})
			employee_left.emit(emp, reason)
			team_changed.emit()
			_apply_departure_shock(emp, reason)
			return emp
	return null


# Удар по студии при потере сотрудника:
#  - если идёт проект, его прогресс по всем стадиям проседает (команда отвлекается);
#  - оставшиеся теряют мораль («потеряли коллегу»).
func _apply_departure_shock(left: Employee, reason: String) -> void:
	if has_active_project() and not current_project.is_finished():
		for stage in Project.STAGES:
			var p: float = float(current_project.progress.get(stage, 0.0))
			current_project.progress[stage] = max(0.0, p - DEPARTURE_PROJECT_PROGRESS_LOSS)
		event_log.append({
			"week": TimeManager.current_week,
			"type": "project_setback",
			"project_title": current_project.title,
			"trigger_employee_id": left.id,
			"reason": "уход %s" % left.employee_name,
			"progress_loss": DEPARTURE_PROJECT_PROGRESS_LOSS,
		})
	for other in team:
		MoraleManager.apply_change(other, -DEPARTURE_TEAM_MORALE_PENALTY, "потеря коллеги (%s, %s)" % [left.employee_name, reason])


func find_employee(id: String) -> Employee:
	for e in team:
		if e.id == id:
			return e
	return null


func set_current_project(project: Project) -> void:
	current_project = project
	if project != null:
		# P10-S2: сброс счётчиков dev-event на новый проект. last_dev_event_week
		# тоже обнуляем, чтобы первое dev-событие могло появиться не раньше чем
		# через DEV_EVENT_MIN_GAP_IN_PROJECT недель с момента старта.
		dev_events_spawned_for_project = 0
		last_dev_event_week = TimeManager.current_week
		project_started.emit(project)


func record_release(released_game: ReleasedGame) -> void:
	released_games.append(released_game)
	# Проход 18 / A: накапливаем для Tier 5 unlock-проверки.
	cumulative_revenue += released_game.revenue
	project_released.emit(released_game)


func has_active_project() -> bool:
	return current_project != null and not current_project.is_released


# --- координация тика ---

func _on_week_tick(week: int) -> void:
	_charge_payroll(week)
	_weekly_morale_pass()
	if has_active_project() and not current_project.is_finished():
		DevelopmentSim.tick_project(current_project, team)
		HypeManager.weekly_accumulate()
	# Проход 5 / Этап 2: project_progressed эмитится всегда при активном проекте —
	# включая момент когда is_finished() стало true на этом тике. Иначе
	# _maybe_auto_pop_project_modal в phase_0_ui никогда не срабатывает:
	# условие (not is_finished()) блокировало emit именно в тот тик,
	# когда модал должен всплыть. Emit безопасен — получатели сами гвардятся.
	if has_active_project():
		project_progressed.emit(current_project)
	# Ежегодные события — drift mood критиков + проверка ретро-бума.
	if week % TimeManager.WEEKS_PER_YEAR == 0 and week > 0:
		CriticsManager.annual_mood_drift()
		RetroManager.annual_check()
	# Дирижёр темпа: трекинг money_history + квартальный тик.
	_track_money_history()
	DirectorManager.maybe_tick()
	# P10-S2 — режиссёр темпа dev-событий (in-project «наполненная середина»).
	# Спавнит развилки во время активной разработки чаще, чем основной дирижёр.
	# Не конфликтует с DirectorManager: тот живёт квартально (13 нед) и сидит
	# на pending_events.size() < 3, dev-event цикл — каждые 4-6 нед, только при
	# активном проекте, ставит флаг dev_event:true в Dictionary.
	DirectorEvents.maybe_spawn_dev_event()
	# Проход 13 / A2 — мировые события Antigravity (events.json, 600 шт.).
	# Работает поверх существующих life/dev/director потоков. Минимальный gap
	# WORLD_EVENT_MIN_GAP_WEEKS между двумя world-event'ами + индивидуальный
	# cooldown_weeks каждого id. Эпоха-фильтр через EraManager.current_era().
	EventsManager.maybe_spawn_world_event()
	# Эндгейм: переход (если пора), пересчёт давления, проверка целей.
	EndgameManager.maybe_trigger_endgame()
	if endgame_active:
		EndgameManager.maybe_recheck_pressure()
		EndgameManager.check_goals()
		# Мета-финал (рубеж 7): триггер если выполнены условия.
		FinaleManager.maybe_trigger_finale()
	# Ship any queued ports whose release_week has arrived.
	ReleaseManager.tick_pending_ports(week)
	# Проход 21 / A2 — Слой 0 просачивание: безымянные уведомления раз в 2 недели.
	# Работает параллельно с обычными world/life events, не конфликтует.
	EventsManager.maybe_spawn_layer_0_notification()
	# P4: мягкое банкротство — спавн КРИЗИС'а если money < 0 и cooldown прошёл.
	CrisisManager.maybe_spawn_crisis()
	# P14-A: выгорание — обновляем stress + crunch-счётчик каждую неделю.
	_weekly_stress_pass()
	# Проход 17 / A #17 — тик контрактов издателей + спавн новых предложений.
	_tick_publisher_contracts(week)
	_maybe_spawn_publisher_offer(week)
	# Проход 17 / A — обновление weekly_sales_history для всех выпущенных игр.
	_record_post_release_sales(week)
	# Проход 18 / A — Tier 5 Hardware Lab.
	if not tier5_unlocked:
		_check_tier5_unlock()
	if console_in_production:
		_tick_market_share(week)


func _track_money_history() -> void:
	money_history.append(money)
	if money_history.size() > DirectorManager.MONEY_HISTORY_SIZE:
		money_history.pop_front()


# Еженедельный «слой людей»:
#   1. Drift морали к 50 у всех сотрудников.
#   2. Перегрузка фокуса активного проекта (>50% на любую стадию) — −1 морали всем.
#   3. Слабый drift отношений к 0 + штраф морали участникам активных конфликтов.
#   4. Жизненные события: проверка триггеров + применение default outcome просроченным.
func _weekly_morale_pass() -> void:
	for emp in team:
		MoraleManager.weekly_drift(emp)
	if has_active_project() and MoraleManager.is_focus_overloaded(current_project):
		for emp in team:
			MoraleManager.apply_change(emp, -MoraleManager.FOCUS_OVERLOAD_PENALTY, "перегрузка фокуса")
	# P4: пока выбран «терпеть» в КРИЗИС'е и money < 0 — мораль всех −5/нед.
	# Это самое тяжёлое последствие пассивности (3 недели → потеря «звезды»).
	if crisis_endure_active and money < 0.0:
		for emp in team:
			MoraleManager.apply_change(emp, -CrisisManager.ENDURE_MORALE_PENALTY, "терпим невыплату зарплаты")
	RelationshipsManager.weekly_drift(team)
	RelationshipsManager.apply_conflict_morale_penalty(team)
	EventsManager.apply_default_outcomes()
	EventsManager.check_triggers(team)


func _charge_payroll(week: int) -> void:
	var payroll: float = TeamManager.weekly_payroll(team)
	if payroll <= 0.0:
		return
	spend_money(payroll)
	payroll_charged.emit(payroll, week)
	# P4: после payroll проверяем «недели в минусе подряд».
	# При money>=0 счётчик обнуляется (даёт игроку передышку после восстановления).
	# При consecutive_weeks_in_red >= UNPAID_WAGES_THRESHOLD — самый дорогой уходит.
	if money < 0.0:
		consecutive_weeks_in_red += 1
	else:
		consecutive_weeks_in_red = 0
		# crisis_endure_active сбрасывается тоже — мораль-штраф прекращается.
		crisis_endure_active = false
	# Защита: последний сотрудник не уходит через unpaid_wages — иначе студия
	# теряет команду навсегда (нет дохода → бесконечный минус → game over в P6).
	# Спека P4 не делает game over; задача 6 — забрать «звезду», не обнулить.
	if consecutive_weeks_in_red >= CrisisManager.UNPAID_WAGES_THRESHOLD and team.size() >= 2:
		_trigger_unpaid_wages_departure()


# P4: «самый дорогой первым» — звезда команды первой не выдержит без зарплаты.
# Этот reason приходит в employee_left, UI показывает специальный toast.
func _trigger_unpaid_wages_departure() -> void:
	if team.size() < 2:
		return  # Защита от обнуления команды.
	var victim: Employee = TeamManager.most_expensive_employee(team)
	if victim == null:
		return
	# Сбрасываем счётчик — даём игроку UNPAID_WAGES_THRESHOLD недель передышки.
	consecutive_weeks_in_red = 0
	remove_employee(victim.id, "unpaid_wages")


# P14-A: еженедельный стресс-пасс.
# Логика кранча: если active project идёт > CRUNCH_THRESHOLD_WEEKS недель без перерыва
# — все сотрудники получают +CRUNCH_STRESS_PER_WEEK стресса.
# Без кранча — stress -= STRESS_RECOVERY_PER_WEEK (до 0).
# При stress >= BURNOUT_THRESHOLD → burnout_active = true, сигнал burnout_started.
# При burnout && stress == 0 → burnout_active = false.
# С 10% вероятностью за неделю при burnout_active → больничный BURNOUT_ABSENT_MIN..MAX нед.
# Проход 14+15 / балансовая калибровка (2026-05-25). Sweep после Волны 1 показал
# 0/10 партий ≥3 релизов и avg рейтинг 31 (baseline P13 был 56). Burnout+sick leave
# на 1-2 проекте ломали петлю.
#   CRUNCH_THRESHOLD_WEEKS: 3 → 5 — первая игра ~48 нед, не должна сразу триггерить кранч.
#   CRUNCH_STRESS_PER_WEEK: 5 → 3 — мягче накопление (порог 100 достигается дольше).
#   STRESS_RECOVERY_PER_WEEK: 20 → 30 — быстрее восстанавливается.
#   BURNOUT_ABSENT_CHANCE:  0.10 → 0.05 — больничный 5%/нед вместо 10%/нед.
const CRUNCH_THRESHOLD_WEEKS: int = 5
const CRUNCH_STRESS_PER_WEEK: int = 3
const STRESS_RECOVERY_PER_WEEK: int = 30
const BURNOUT_ABSENT_CHANCE: float = 0.05

func _weekly_stress_pass() -> void:
	# Обновляем счётчик кранча: если есть активный незавершённый проект — кранч идёт.
	if has_active_project() and not current_project.is_finished():
		crunch_weeks_active += 1
	else:
		crunch_weeks_active = 0
	var in_crunch: bool = crunch_weeks_active > CRUNCH_THRESHOLD_WEEKS

	for emp in team:
		var old_stress: int = emp.stress
		var old_burnout: bool = emp.burnout_active

		# Drift стресса.
		if in_crunch:
			emp.stress = min(Employee.STRESS_MAX, emp.stress + CRUNCH_STRESS_PER_WEEK)
		else:
			emp.stress = max(Employee.STRESS_MIN, emp.stress - STRESS_RECOVERY_PER_WEEK)

		# Эмитим stress_changed если изменилось.
		if emp.stress != old_stress:
			stress_changed.emit(emp, emp.stress)

		# Переход в выгорание.
		if emp.stress >= Employee.BURNOUT_THRESHOLD and not emp.burnout_active:
			emp.burnout_active = true
			burnout_started.emit(emp)

		# Снятие выгорания: только при stress == 0.
		if emp.burnout_active and emp.stress == Employee.STRESS_MIN:
			emp.burnout_active = false

		# Больничный при выгорании: 10%/нед, только если ещё не на больничном.
		if emp.burnout_active and not emp.is_on_sick_leave():
			if events_rng.randf() < BURNOUT_ABSENT_CHANCE:
				var absent_weeks: int = events_rng.randi_range(
					Employee.BURNOUT_ABSENT_MIN_WEEKS,
					Employee.BURNOUT_ABSENT_MAX_WEEKS
				)
				emp.absent_until_week = TimeManager.current_week + absent_weeks

		# Возврат с больничного: был на больничном, теперь вернулся.
		# (is_on_sick_leave() уже учитывает current_week — если false, значит вернулся)
		if old_burnout and emp.burnout_active and not emp.is_on_sick_leave() and emp.absent_until_week > 0:
			# Только если absent_until_week в прошлом (только что вернулся).
			if emp.absent_until_week <= TimeManager.current_week:
				employee_returned.emit(emp)


# --- Проход 17 / A #17 — контракты издателей ---

# Эры в которых спавнится publisher_offer. С era_online студии издают сами — нет.
const PUBLISHER_OFFER_ERAS: Array[String] = ["era_dawn", "era_8bit", "era_16bit", "era_cd"]
# Интервал спавна: 8-26 недель случайно.
const PUBLISHER_OFFER_MIN_GAP: int = 8
const PUBLISHER_OFFER_MAX_GAP: int = 26
# Дедлайн контракта: 4-12 недель.
const PUBLISHER_DEADLINE_MIN: int = 4
const PUBLISHER_DEADLINE_MAX: int = 12
# Минимальный рейтинг по контракту (ниже → franchise_locked).
const PUBLISHER_REQUIRED_RATING: int = 50


func _maybe_spawn_publisher_offer(week: int) -> void:
	# Не спавним если уже есть pending publisher_offer или active_contract без completed.
	for ev in pending_events:
		if String(ev.get("type", "")) == "publisher_offer":
			return
	# Проверить эру.
	var era_id: String = String(EraManager.current_era().get("id", ""))
	if not PUBLISHER_OFFER_ERAS.has(era_id):
		return
	# Инициализировать next_publisher_offer_week при первом вызове.
	if next_publisher_offer_week < 0:
		var gap: int = events_rng.randi_range(PUBLISHER_OFFER_MIN_GAP, PUBLISHER_OFFER_MAX_GAP)
		next_publisher_offer_week = week + gap
		return
	if week < next_publisher_offer_week:
		return
	# Планируем следующий спавн.
	var next_gap: int = events_rng.randi_range(PUBLISHER_OFFER_MIN_GAP, PUBLISHER_OFFER_MAX_GAP)
	next_publisher_offer_week = week + next_gap
	last_publisher_offer_week = week
	# Рассчитываем аванс: зависит от репутации и эры.
	var base_advance: float = 20000.0
	match era_id:
		"era_8bit":  base_advance = 30000.0
		"era_16bit": base_advance = 50000.0
		"era_cd":    base_advance = 80000.0
	var rep_mult: float = 1.0 + (reputation / 100.0) * 0.5  # до 1.5× при max репутации
	var advance: float = roundf(base_advance * rep_mult / 1000.0) * 1000.0
	var deadline_weeks: int = events_rng.randi_range(PUBLISHER_DEADLINE_MIN, PUBLISHER_DEADLINE_MAX)
	var penalty_per_week: float = roundf(advance * 0.1)
	# Строим event в общий pending_events pipeline.
	var summary: String = (
		"Издатель предлагает контракт.\n" +
		"Аванс: $%.0f | Дедлайн: %d нед. | Штраф за просрочку: $%.0f/нед.\n" +
		"Условие: рейтинг ≥ %d — иначе франшиза заблокирована."
	) % [advance, deadline_weeks, penalty_per_week, PUBLISHER_REQUIRED_RATING]
	_events_counter += 1
	var ev: Dictionary = {
		"id": _events_counter,
		"type": "publisher_offer",
		"created_week": week,
		"deadline_week": week + deadline_weeks,
		"advance": advance,
		"penalty_per_week": penalty_per_week,
		"required_rating": PUBLISHER_REQUIRED_RATING,
		"franchise_id": "",  # заполняется при accept если для сиквела
		"summary": summary,
		"options": [
			{"key": "accept", "label": "Принять (аванс $%.0f)" % advance, "summary": "Издатель доволен. Аванс зачислен."},
			{"key": "decline", "label": "Отказать", "summary": "Студия сохранила независимость."},
		],
		"default": "decline",
	}
	pending_events.append(ev)
	event_log.append({
		"week": week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": "publisher_offer",
		"summary": summary,
	})
	life_event_pending.emit(ev)


# Принять контракт издателя. Вызывается из EventsManager._apply_choice.
func accept_publisher_contract(ev: Dictionary) -> void:
	var advance: float = float(ev.get("advance", 0.0))
	var deadline_week: int = int(ev.get("deadline_week", 0))
	var penalty_per_week: float = float(ev.get("penalty_per_week", 0.0))
	var franchise_id: String = String(ev.get("franchise_id", ""))
	# Определить franshice_id для сиквела если не задан в event.
	if franchise_id == "" and has_active_project() and current_project != null and current_project.is_sequel():
		franchise_id = String(current_project.parent_franchise_id)
	var contract: Dictionary = {
		"advance": advance,
		"deadline_week": deadline_week,
		"penalty_per_week": penalty_per_week,
		"franchise_id": franchise_id,
		"required_rating": int(ev.get("required_rating", PUBLISHER_REQUIRED_RATING)),
		"accepted_week": TimeManager.current_week,
		"completed": false,
		"overdue": false,
	}
	active_contracts.append(contract)
	add_money(advance)
	event_log.append({
		"week": TimeManager.current_week,
		"type": "publisher_contract_accepted",
		"advance": advance,
		"deadline_week": deadline_week,
		"franchise_id": franchise_id,
	})
	contract_accepted.emit(contract)


# Еженедельный тик активных контрактов.
func _tick_publisher_contracts(week: int) -> void:
	if active_contracts.is_empty():
		return
	for contract in active_contracts:
		if bool(contract.get("completed", false)):
			continue
		var deadline: int = int(contract.get("deadline_week", 0))
		if week <= deadline:
			continue
		# Просрочка.
		var weeks_overdue: int = week - deadline
		var penalty: float = float(contract.get("penalty_per_week", 0.0))
		if penalty > 0.0:
			spend_money(penalty)
			event_log.append({
				"week": week,
				"type": "publisher_contract_overdue_penalty",
				"weeks_overdue": weeks_overdue,
				"penalty": penalty,
				"franchise_id": contract.get("franchise_id", ""),
			})
		if not bool(contract.get("overdue", false)):
			contract["overdue"] = true
		contract_overdue.emit(contract, weeks_overdue)


# Завершить контракт при релизе игры. Вызывается из ReleaseManager.release().
func complete_publisher_contract_for_release(rating: int) -> void:
	for contract in active_contracts:
		if bool(contract.get("completed", false)):
			continue
		contract["completed"] = true
		var franchise_id: String = String(contract.get("franchise_id", ""))
		var required: int = int(contract.get("required_rating", PUBLISHER_REQUIRED_RATING))
		if rating < required and franchise_id != "":
			franchise_locked[franchise_id] = true
			event_log.append({
				"week": TimeManager.current_week,
				"type": "franchise_locked",
				"franchise_id": franchise_id,
				"rating": rating,
				"required_rating": required,
			})
			franchise_locked_signal.emit(franchise_id)
		event_log.append({
			"week": TimeManager.current_week,
			"type": "publisher_contract_completed",
			"franchise_id": franchise_id,
			"rating": rating,
			"locked": rating < required,
		})
		contract_completed.emit(contract)


# --- Проход 17 / A — еженедельная запись продаж после релиза ---

# Записать post-release weekly sales для всех выпущенных игр.
# Модель: продажи затухают — каждую неделю decay_factor от пика.
const POST_RELEASE_DECAY: float = 0.92
const POST_RELEASE_INITIAL_UNITS_PER_WEEK: float = 0.15  # доля sales_units в первую неделю

func _record_post_release_sales(week: int) -> void:
	for rg in released_games:
		var weeks_since: int = week - int(rg.week_released)
		if weeks_since <= 0:
			continue
		# Только первые HISTORY_WINDOW + 4 недели (после этого продажи пренебрежимо малы).
		if weeks_since > SalesManager.HISTORY_WINDOW + 4:
			continue
		var initial: float = float(rg.sales_units) * POST_RELEASE_INITIAL_UNITS_PER_WEEK
		var weekly_units: float = initial * pow(POST_RELEASE_DECAY, float(weeks_since - 1))
		SalesManager.record_weekly_sales(rg.title, weekly_units)


# --- Проход 18 / A — Hardware Lab / Tier 5 ---

# Tier 5 условия:
#   - reputation >= 90
#   - cumulative_revenue >= $50M
#   - хотя бы 1 франшиза с 5+ играми и avg_rating >= 80
#   - эпоха >= era_16bit (era_cd в eras.json нет — используем era_16bit как минимум)
# При выполнении всех — tier5_unlocked = true + сигнал.
const TIER5_REP_THRESHOLD: float = 90.0
const TIER5_REVENUE_THRESHOLD: float = 50_000_000.0
const TIER5_FRANCHISE_GAMES: int = 5
const TIER5_FRANCHISE_RATING: int = 80
# Эпохи в порядке прогресса (для сравнения «не раньше era_16bit»).
const TIER5_ERA_ORDER: Array[String] = ["era_dawn", "era_8bit", "era_16bit", "era_online", "era_hd", "era_modern", "era_future"]
const TIER5_MIN_ERA: String = "era_16bit"

func _check_tier5_unlock() -> void:
	# Проверка репутации.
	if reputation < TIER5_REP_THRESHOLD:
		return
	# Проверка накопленного дохода.
	if cumulative_revenue < TIER5_REVENUE_THRESHOLD:
		return
	# Проверка франшизы: хотя бы одна с 5+ играми и avg_rating >= 80.
	var franchise_ok: bool = false
	for fid in franchises.keys():
		var rec: Dictionary = franchises[fid]
		if int(rec.get("release_count", 0)) < TIER5_FRANCHISE_GAMES:
			continue
		var indices: Array = rec.get("release_indices", [])
		if indices.is_empty():
			continue
		var sum_rating: int = 0
		var cnt: int = 0
		for idx in indices:
			var idx_i: int = int(idx)
			if idx_i >= 0 and idx_i < released_games.size():
				sum_rating += released_games[idx_i].rating
				cnt += 1
		if cnt > 0 and (sum_rating / cnt) >= TIER5_FRANCHISE_RATING:
			franchise_ok = true
			break
	if not franchise_ok:
		return
	# Проверка эпохи: текущая эпоха >= TIER5_MIN_ERA.
	var cur_era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	var cur_idx: int = TIER5_ERA_ORDER.find(cur_era_id)
	var min_idx: int = TIER5_ERA_ORDER.find(TIER5_MIN_ERA)
	if cur_idx < min_idx:
		return
	# Все условия выполнены.
	tier5_unlocked = true
	event_log.append({
		"week": TimeManager.current_week,
		"type": "tier5_unlocked",
		"reputation": reputation,
		"cumulative_revenue": cumulative_revenue,
	})
	tier5_unlocked_signal.emit()


# Еженедельный тик доли рынка TIGER PRO после запуска производства.
# Формула: прирост = (performance × marketing_factor × 0.5%/week).
# Конкуренты теряют пропорционально.
const MARKET_SHARE_GROWTH_PER_WEEK_BASE: float = 0.005  # 0.5% в неделю при performance=5
const MARKET_SHARE_CAP: float = 45.0  # максимум TIGER PRO

func _tick_market_share(_week: int) -> void:
	if console_config.is_empty():
		return
	# Вычисляем суммарные performance points из конфига.
	var total_perf: int = _compute_console_performance()
	# marketing_factor базируется на репутации студии (0.5..1.5).
	var marketing_factor: float = 0.5 + (reputation / 100.0)
	# Прирост = base × (total_perf / 5.0) × marketing_factor.
	var growth: float = MARKET_SHARE_GROWTH_PER_WEEK_BASE * (float(total_perf) / 20.0) * marketing_factor
	growth = clampf(growth, 0.0, 1.0)
	var tiger_share: float = float(market_share.get("tiger_pro", 0.0))
	tiger_share = minf(tiger_share + growth, MARKET_SHARE_CAP)
	# Конкуренты теряют пропорционально.
	var competitor_total: float = float(market_share.get("snes_pro", 48.0)) + float(market_share.get("genesis_ii", 32.0))
	if competitor_total > 0.0:
		var snes_frac: float = float(market_share.get("snes_pro", 48.0)) / competitor_total
		var gen_frac: float = float(market_share.get("genesis_ii", 32.0)) / competitor_total
		var snes_new: float = maxf(0.0, float(market_share.get("snes_pro", 48.0)) - growth * snes_frac)
		var gen_new: float = maxf(0.0, float(market_share.get("genesis_ii", 32.0)) - growth * gen_frac)
		market_share["snes_pro"] = snes_new
		market_share["genesis_ii"] = gen_new
	market_share["tiger_pro"] = tiger_share


# Суммарные performance points выбранной конфигурации.
func _compute_console_performance() -> int:
	var components_data: Dictionary = _load_hardware_components()
	if components_data.is_empty():
		return 0
	var total: int = 0
	for category in console_config.keys():
		var chosen_id: String = String(console_config[category])
		var cat_arr: Array = components_data.get(category, [])
		for item in cat_arr:
			if String(item.get("id", "")) == chosen_id:
				total += int(item.get("performance", 0))
				break
	return total


# Себестоимость выбранной конфигурации ($).
func compute_console_cost() -> float:
	var components_data: Dictionary = _load_hardware_components()
	if components_data.is_empty():
		return 0.0
	var total: float = 0.0
	for category in console_config.keys():
		var chosen_id: String = String(console_config[category])
		var cat_arr: Array = components_data.get(category, [])
		for item in cat_arr:
			if String(item.get("id", "")) == chosen_id:
				total += float(item.get("cost", 0))
				break
	return total


# Загрузить hardware_components.json (без кэша — файл небольшой, читается при нужде).
static func _load_hardware_components() -> Dictionary:
	var path: String = "res://data/hardware_components.json"
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed.get("components", {}) as Dictionary


# --- P19 / Поток A — fast_forward_to_year ---

# Перемотать игровое время к целевому году без полной симуляции N тиков.
#
# TODO / ОГРАНИЧЕНИЕ (эскалация PO):
#   Реализация использует прямое присваивание TimeManager.current_week + один tick.
#   Payroll за пропущенные недели НЕ списывается, dev-progress НЕ продвигается,
#   life-events НЕ спавнятся. Это намеренное упрощение для dev-инструмента:
#   цель — быстро посмотреть UI/механики эпохи, не симулировать честное течение.
#   Если Антон захочет «честную» перемотку — нужна отдельная реализация (медленная
#   при прыжках 10+ лет — каждый тик гоняет полный пайплайн ~260 раз).
#
# После присваивания эмитируем один tick(week) — подписчики (EraManager,
# StudioRoom, FeedbackLayer) обновляют UI для новой эпохи.
func fast_forward_to_year(target_year: int) -> void:
	var target_week: int = (target_year - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	# Не идём назад — debug-инструмент только вперёд во времени.
	if target_week <= TimeManager.current_week:
		return
	TimeManager.pause()
	TimeManager.current_week = target_week
	# Один tick вместо N — обновит era, market, endgame-check и т.д. одним шагом.
	TimeManager.tick.emit(target_week)
