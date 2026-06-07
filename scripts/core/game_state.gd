extends Node

# GameState — run-state autoload.
# Holds cash, team, active project, release history, and all per-run flags.
# Coordinates the weekly tick: subscribes to TimeManager.tick, charges payroll,
# and advances the active project via DevelopmentSim.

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
# Finale layer model (Stanley Parable-inspired).
# finale_layer_changed: new_layer — FinaleStateConst.FinaleState (int 0..6).
# finale_ending_chosen: ending — FinaleStateConst.Ending (int 0..5).
# phase_0_ui subscribes to finale_ending_chosen to swap in the ending scene.
# meta_layer / button_swap / narrator subscribe to finale_layer_changed.
signal finale_layer_changed(new_layer: int)
signal finale_ending_chosen(ending: int)
# "Reality" slider in settings_modal writes finale_reality_value.
# Setter emits this signal → MetaLayer._on_reality_changed updates the distortion shader.
signal finale_reality_changed(value: float)
# greed-chip in HUD subscribes here and updates reactively.
# Emitted by MoralityTracker.record().
signal greed_changed(new_value: int, delta: int, reason: String)
# cult_followers grow when a cult combination is triggered at release.
signal cult_followers_changed(new_value: int, delta: int, reason: String)
# Fired when a cult combination fires at release — UI shows the gold stamp.
signal cult_resonance_triggered(combination_data: Dictionary)
# Fired when a critic changes publication (Press Room timeline update).
signal critic_changed_publication(critic_id: String, old_pub: String, new_pub: String)
signal stress_changed(employee: Employee, new_stress: int)
signal burnout_started(employee: Employee)
signal employee_returned(employee: Employee)
# Fired by ReleaseManager when a game with bug_count > 30 ships.
# EraGlitchEffect subscribes and triggers the visual glitch.
signal release_glitch_triggered(era_id: String, severity: float)
# Publisher contract signals.
signal contract_accepted(contract: Dictionary)
signal contract_overdue(contract: Dictionary, weeks_overdue: int)
signal contract_completed(contract: Dictionary)
signal franchise_locked_signal(franchise_id: String)
# Tier 5 Hardware Lab endgame.
signal tier5_unlocked_signal()
# Emitted when the player launches console production.
# Listeners (Press Room, CriticsManager, etc.) can react to the launch.
signal console_launched(console_id: String, config: Dictionary)
# post_release_choice_required: emitted by ReleaseManager.release() right after
# ReleasedGame is created. phase_0_ui instantiates the overlay asynchronously.
# post_release_choice_made: emitted by the overlay when the player chooses.
signal post_release_choice_required(released_game: ReleasedGame)
signal post_release_choice_made(released_game: ReleasedGame, choice: String)
# Top-3 reviews for each release shown as a full-screen newspaper spread.
# Emitted by CriticsManager._emit_top3_reviews_for_project() after all reviews
# are collected. critic_id = id from CRITIC_IDS; score = this review's score.
signal fullscreen_review_requested(critic_id: String, project: Project, score: int, full_text: String)

# Dev-only signal for --skip-prologue: UI catches this and jumps straight to
# the main UI without showing the prologue recap scene.
# Not used in the normal production flow.
signal dev_skip_to_main_ui()

# Emitted when a pending port ships: the port was queued via ship-now-port-later
# and its release_week has arrived. UI listeners can show a toast notification.
signal port_shipped(target_platform: String, revenue: float, source_game_title: String)

# Starting cash raised from 50k to 75k after playtest showed 7/10 runs
# collapsing on the first or second project. 75k gives a buffer for a bad
# first release without losing the "garage startup" feel. Sweep confirmed
# >=3 releases before crisis improves from ~30% to 70%+ at this level.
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
var event_log: Array = []           # chronicle of morale/relationship/life events
var pending_events: Array = []      # life events awaiting player resolution
var events_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _events_counter: int = 0        # monotonically increasing event id
var reputation: float = ReputationManager.STARTING_REPUTATION  # 0..100, studio name weight
var hype: float = 0.0               # 0..100, accumulates before release then resets
var fanbase: float = 0.0            # loyal buyers (float for precision, conceptually integer)
var critics: Array = []             # 4 critic archetypes (created by CriticsManager)
var franchises: Dictionary = {}     # id → record (FranchiseManager.create_for_release)
var _franchise_counter: int = 0     # monotonic id for new franchises
var money_history: Array[float] = []  # rolling buffer for DirectorManager, recent weeks
var last_director_tick_week: int = 0  # last week DirectorManager ticked
var last_director_event_week: int = 0  # last event injected — for cooldown
var market_downturn_end_week: int = 0  # while current_week < this, audience × 0.7
# Dev-event pacing (in-project "filled middle" events).
# last_dev_event_week: cooldown of 4-6 weeks between injections.
# dev_events_spawned_for_project: resets at project_started (CAP_PER_PROJECT in DirectorEvents).
var last_dev_event_week: int = 0
var dev_events_spawned_for_project: int = 0
var endgame_active: bool = false           # player is in endgame mode
var endgame_offered: bool = false          # campaign_complete event already created
var endgame_pressure: int = 0              # 0..4, wealth → pressure axis
var endgame_last_pressure_check_week: int = 0  # for recalculation once every 26 weeks
var prestige_points: int = 0               # endgame progress counter
var endgame_goals: Dictionary = {}         # goal_id → bool (5 goals, see EndgameManager)
var prologue_state: String = "not_started"  # not_started / in_progress / completed
var prologue_scene_index: int = 0
var prologue_choices: Dictionary = {}      # scene_id → choice_key
var greed_score: int = 0                   # accumulated by MoralityTracker
# cult_followers: special audience segment that prizes the "right" genre+theme combos.
var cult_followers: int = 0
var finale_level: int = 0                  # LEGACY: index inside the 4-level maze (unused).
var finale_branch: String = ""             # LEGACY: default / negative (unused).
var finale_offered: bool = false
# Canonical layer model (FinaleStateConst.FinaleState).
# finale_layer: 0=NORMAL, 1=LAYER_0_BLEEDING, 2=LAYER_1_VOICE, 3=LAYER_2_BROKEN,
#               4=LAYER_3_META, 5=ENDING_PLAYING, 6=ENDING_DONE.
# Must be int — PO decision. Old saves with String finale_state are migrated on
# load (see save_manager.gd::_apply_game_state).
var finale_layer: int = 0 :  # FinaleStateConst.FinaleState.NORMAL
	set(v):
		finale_layer = v
		finale_layer_changed.emit(v)
# finale_ending: FinaleStateConst.Ending (0..5), or -1 when not yet determined.
var finale_ending: int = -1
# Idle accumulator in the finale — for the hidden TRANQUILITY ending (30 min idle).
# Updated in phase_0_ui._process; reset in _unhandled_input on any player action.
var finale_idle_seconds: float = 0.0
# "Reality" slider (0..100). Default 100 = reality on.
# Setter emits finale_reality_changed → MetaLayer updates the distortion shader.
var finale_reality_value: float = 100.0 :
	set(v):
		finale_reality_value = v
		finale_reality_changed.emit(v)
# broke_ui_count → BREAKER ending. Layer 2 increments when player interacts
# with "broken" UI elements (Reality slider, mock buttons).
var broke_ui_count: int = 0
# narrator_reactions_count: total Narrator reactions in LAYER_1_VOICE.
# Threshold 8 triggers transition to LAYER_2_BROKEN.
var narrator_reactions_count: int = 0
# ui_manipulations_count: total UI oddities played (button swaps, colour flips, etc.).
# Threshold 15 triggers transition LAYER_2 → LAYER_3.
var ui_manipulations_count: int = 0
# last_quit_timestamp: Time.get_unix_time_from_system() at game exit.
# meta_layer in Layer 3 reads: "I waited N days. Where were you?". Persisted.
var last_quit_timestamp: int = 0
# session_loaded_save: true while this Godot process was started by loading a
# save (Continue from main menu). Used by phase_0_ui to decide whether to show
# the recap-into-finale bridge (P37-B3). Not persisted — re-evaluated each
# session by main.gd when SaveManager.load_from_file() succeeds.
var session_loaded_save: bool = false
# team_high_burnout_count: burnout episodes per run; FinaleManager.choose_ending
# uses it for the BURNED ending (threshold >= 3).
var team_high_burnout_count: int = 0
# consecutive_weeks_in_red: weeks in a row with money < 0 after payroll.
# At CrisisManager.UNPAID_WAGES_THRESHOLD the most expensive employee quits.
# Resets when money >= 0 or on departure (gives the player breathing room).
var consecutive_weeks_in_red: int = 0
# crisis_endure_active: player chose "endure" during CRISIS. While set and money < 0,
# all employees lose morale each tick. Clears when money >= 0.
var crisis_endure_active: bool = false
var last_crisis_week: int = -999  # cooldown: 8 weeks between CRISIS events
# Onboarding progression flags (GDT-style narrow start + progressive unlock).
# All five are false at run start → restricted pickers and hidden cards.
# After 1st release: genres/themes/hiring/upgrades open (4 flags).
# After 3rd release: focus_custom. After 5th: unlocks via UpgradesManager.can_buy_unlock.
var tutorial_genres_open: bool = false        # all 10 genres (false → action/rpg/puzzle only)
var tutorial_themes_open: bool = false        # all 10 themes (false → sci_fi/fantasy/mystery)
var tutorial_hiring_open: bool = false        # Hire section in setup-drawer
var tutorial_upgrades_open: bool = false      # HUD "UPGRADES" button + drawer
var tutorial_custom_focus_open: bool = false  # "custom focus" toggle in focus section
# Game Report shown count — rule: show always for first 2; show on 2nd only if
# rating < 60; skip thereafter.
var game_reports_shown_count: int = 0

# World event cooldowns from AntigravityContent (events.json, ~600 entries).
# world_event_cooldowns: ev_id (String) → next_eligible_week (int).
# EventsManager.maybe_spawn_world_event() runs alongside life/dev/director pipelines.
var world_event_cooldowns: Dictionary = {}
var last_world_event_week: int = -999  # global min-gap between world events
# crunch_weeks_active: consecutive weeks with an active unfinished project.
# When > CRUNCH_THRESHOLD_WEEKS, stress += CRUNCH_STRESS_PER_WEEK each week.
# Without crunch, stress -= STRESS_RECOVERY_PER_WEEK (floor 0).
var crunch_weeks_active: int = 0

# active_contracts: publisher contract records. Each Dictionary:
#   advance          : float — advance amount
#   deadline_week    : int   — deadline week
#   penalty_per_week : float — penalty for overdue (advance × 0.1)
#   franchise_id     : String — bound franchise (sequel contracts only, else "")
#   required_rating  : int   — minimum rating (50); below this → franchise_locked
#   accepted_week    : int   — week accepted
#   completed        : bool  — shipped in time
#   overdue          : bool  — past deadline
var active_contracts: Array = []

# franchise_locked: franchise_id → bool.
# Set when a release under contract scores below required_rating.
var franchise_locked: Dictionary = {}

# Tier 5 Hardware Lab state.
# console_config keys: cpu, ram, gpu, sound, storage, cartridge_format, cooling, video_output.
# market_share: {"tiger_pro": float, "snes_pro": float, "genesis_ii": float}.
var tier5_unlocked: bool = false
var console_in_production: bool = false
var console_config: Dictionary = {}
var market_share: Dictionary = {"tiger_pro": 0.0, "snes_pro": 48.0, "genesis_ii": 32.0}
# Sum of all release revenues; used for the Tier 5 unlock revenue threshold check.
var cumulative_revenue: float = 0.0

# debug_mode: true → F12 overlay available. Enabled via --debug CLI flag or manually.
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

# Engine Lab (Pass 22.1 shaping / Flow A) — ids of soft-tech research nodes
# the studio has unlocked. Each id matches an entry in data/engine_techs.json.
# Spending money on an unlock grants a permanent, additive bonus on a facet
# (design/code/art/sound) or genre. Empty by default: a run with zero unlocks
# behaves identically to pre-shaping balance (sweep-safe).
var unlocked_engine_techs: Array[String] = []

# Проход 17 / A — спавн-трекинг для publisher_offer событий.
var last_publisher_offer_week: int = -999
# Интервал спавна: 8-26 недель (random). Хранит следующую неделю спавна.
var next_publisher_offer_week: int = -1


func _ready() -> void:
	reset()
	# tick signal is a class field; exists from autoload instantiation regardless
	# of _ready call order between autoloads.
	TimeManager.tick.connect(_on_week_tick)
	# Increment team_high_burnout_count for FinaleManager.choose_ending (BURNED
	# ending threshold >= 3 per run). burnout_started fires from _weekly_stress_pass
	# when an employee first crosses the burnout threshold.
	burnout_started.connect(_p21_on_burnout_started)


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
	events_rng.seed = 0  # deterministic default; sweep/sim override with their own seed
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
	finale_layer = 0  # FinaleStateConst.FinaleState.NORMAL — setter emits layer_changed(0)
	finale_ending = -1
	finale_idle_seconds = 0.0
	finale_reality_value = 100.0
	broke_ui_count = 0
	narrator_reactions_count = 0
	ui_manipulations_count = 0
	last_quit_timestamp = 0
	team_high_burnout_count = 0
	consecutive_weeks_in_red = 0
	crisis_endure_active = false
	last_crisis_week = -999
	# Onboarding flags: all false at run start (narrow initial state).
	tutorial_genres_open = false
	tutorial_themes_open = false
	tutorial_hiring_open = false
	tutorial_upgrades_open = false
	tutorial_custom_focus_open = false
	game_reports_shown_count = 0
	world_event_cooldowns.clear()
	last_world_event_week = -999
	crunch_weeks_active = 0
	cult_followers = 0
	active_contracts.clear()
	franchise_locked.clear()
	last_publisher_offer_week = -999
	next_publisher_offer_week = -1
	tier5_unlocked = false
	console_in_production = false
	console_config.clear()
	unlocked_engine_techs.clear()
	market_share = {"tiger_pro": 0.0, "snes_pro": 48.0, "genesis_ii": 32.0}
	cumulative_revenue = 0.0
	SalesManager.reset_history()
	# Wipe the milestone ledger so a fresh run does not inherit the previous studio's legacy hits.
	LegacyManager.reset()
	# Prologue starts automatically at the beginning of each new run.
	PrologueManager.start()
	money_changed.emit(money)
	team_changed.emit()
	tech_level_changed.emit(tech_level)
	reputation_changed.emit(reputation, 0.0, "reset")
	hype_changed.emit(hype, 0.0, "reset")
	fanbase_changed.emit(fanbase, 0.0, "reset")
	# Without this emit, after restarting a run the greed-chip would stay visible
	# with the previous value (handler hides it when new_value <= 0).
	greed_changed.emit(0, 0, "reset")


func add_money(amount: float) -> void:
	money += amount
	money_changed.emit(money)


func spend_money(amount: float) -> void:
	# Cash can go negative — that is the soft-bankruptcy mechanic. UI reacts via
	# money_changed: runway-chip appears, money chip breathes magenta, CrisisManager
	# spawns the "crisis" event at first crossing, and after 3 consecutive red weeks
	# the most expensive employee quits (unpaid_wages). No return value — unconditional.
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


# Studio shock on employee departure: active project loses progress across all
# stages (team distracted), and remaining employees lose morale.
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
			"reason": "departure of %s" % left.employee_name,
			"progress_loss": DEPARTURE_PROJECT_PROGRESS_LOSS,
		})
	for other in team:
		MoraleManager.apply_change(other, -DEPARTURE_TEAM_MORALE_PENALTY, "lost colleague (%s, %s)" % [left.employee_name, reason])


func find_employee(id: String) -> Employee:
	for e in team:
		if e.id == id:
			return e
	return null


func set_current_project(project: Project) -> void:
	current_project = project
	if project != null:
		# Reset dev-event counters so the first event can appear no sooner than
		# DEV_EVENT_MIN_GAP_IN_PROJECT weeks after project start.
		dev_events_spawned_for_project = 0
		last_dev_event_week = TimeManager.current_week
		project_started.emit(project)


func record_release(released_game: ReleasedGame) -> void:
	released_games.append(released_game)
	cumulative_revenue += released_game.revenue  # accumulated for Tier 5 unlock check
	project_released.emit(released_game)


func has_active_project() -> bool:
	return current_project != null and not current_project.is_released


func _on_week_tick(week: int) -> void:
	_charge_payroll(week)
	_weekly_morale_pass()
	if has_active_project() and not current_project.is_finished():
		DevelopmentSim.tick_project(current_project, team)
		HypeManager.weekly_accumulate()
	# project_progressed emits even on the tick when is_finished() first becomes true —
	# otherwise _maybe_auto_pop_project_modal in phase_0_ui never fires: the
	# (not is_finished()) guard blocked the emit on exactly that tick.
	if has_active_project():
		project_progressed.emit(current_project)
	# Annual events: critic mood drift + retro-boom check.
	if week % TimeManager.WEEKS_PER_YEAR == 0 and week > 0:
		CriticsManager.annual_mood_drift()
		RetroManager.annual_check()
	_track_money_history()
	DirectorManager.maybe_tick()
	# Dev-event pacing: spawns in-project branch events every 4-6 weeks.
	# Does not conflict with DirectorManager (quarterly, caps at pending < 3).
	# Uses dev_event:true flag in the event Dictionary.
	DirectorEvents.maybe_spawn_dev_event()
	# World events from AntigravityContent: runs alongside life/dev/director pipelines.
	# Respects WORLD_EVENT_MIN_GAP_WEEKS global gap and per-event cooldown_weeks.
	EventsManager.maybe_spawn_world_event()
	EndgameManager.maybe_trigger_endgame()
	if endgame_active:
		EndgameManager.maybe_recheck_pressure()
		EndgameManager.check_goals()
		FinaleManager.maybe_trigger_finale()
	# Ship any queued ports whose release_week has arrived.
	ReleaseManager.tick_pending_ports(week)
	# Layer 0 bleed: unnamed notifications every 2 weeks. Runs alongside other event pipelines.
	EventsManager.maybe_spawn_layer_0_notification()
	CrisisManager.maybe_spawn_crisis()
	_weekly_stress_pass()
	_tick_publisher_contracts(week)
	_maybe_spawn_publisher_offer(week)
	_record_post_release_sales(week)
	if not tier5_unlocked:
		_check_tier5_unlock()
	if console_in_production:
		_tick_market_share(week)


func _track_money_history() -> void:
	money_history.append(money)
	if money_history.size() > DirectorManager.MONEY_HISTORY_SIZE:
		money_history.pop_front()


# Weekly people layer:
#   1. Drift morale toward 50 for each employee.
#   2. Focus overload penalty (>50% on any stage) → −morale for all.
#   3. Gentle relationship drift toward 0 + morale penalty for active conflicts.
#   4. Life events: check triggers + apply default outcome for expired events.
func _weekly_morale_pass() -> void:
	for emp in team:
		MoraleManager.weekly_drift(emp)
	if has_active_project() and MoraleManager.is_focus_overloaded(current_project):
		for emp in team:
			MoraleManager.apply_change(emp, -MoraleManager.FOCUS_OVERLOAD_PENALTY, "focus overload")
	# While "endure" is chosen during CRISIS and money < 0, all employees lose
	# morale each tick — the harshest consequence of inaction.
	if crisis_endure_active and money < 0.0:
		for emp in team:
			MoraleManager.apply_change(emp, -CrisisManager.ENDURE_MORALE_PENALTY, "tolerating unpaid wages")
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
	# Track consecutive weeks in red after each payroll charge.
	# Resets when money >= 0 (breathing room after recovery).
	# At UNPAID_WAGES_THRESHOLD the most expensive employee quits.
	if money < 0.0:
		consecutive_weeks_in_red += 1
	else:
		consecutive_weeks_in_red = 0
		crisis_endure_active = false  # morale penalty stops when cash is positive again
	# Guard: last employee never leaves via unpaid_wages — no team means no income.
	# Soft-bankruptcy spec does not have a game-over; it removes the "star", not the studio.
	if consecutive_weeks_in_red >= CrisisManager.UNPAID_WAGES_THRESHOLD and team.size() >= 2:
		_trigger_unpaid_wages_departure()


# Most expensive employee quits first — they won't tolerate unpaid wages longest.
# The "unpaid_wages" reason triggers a special UI toast.
func _trigger_unpaid_wages_departure() -> void:
	if team.size() < 2:
		return  # Never clear the team entirely.
	var victim: Employee = TeamManager.most_expensive_employee(team)
	if victim == null:
		return
	# Reset counter to give the player UNPAID_WAGES_THRESHOLD weeks of breathing room.
	consecutive_weeks_in_red = 0
	remove_employee(victim.id, "unpaid_wages")


# Crunch-based stress model:
# - stress accumulates while an active project has been running > CRUNCH_THRESHOLD_WEEKS.
# - stress recovers when no crunch is active (floor 0).
# - at BURNOUT_THRESHOLD: burnout_active = true, sick-leave chance each week.
# - burnout clears only when stress reaches 0.
# Calibrated constants (sweep showed 0/10 runs reaching 3+ releases at tighter values):
#   CRUNCH_THRESHOLD_WEEKS: 5 — first game ~48 weeks, should not trigger crunch immediately.
#   CRUNCH_STRESS_PER_WEEK: 3 — gentler accumulation.
#   STRESS_RECOVERY_PER_WEEK: 30 — faster recovery between projects.
#   BURNOUT_ABSENT_CHANCE: 0.05 — 5%/week sick-leave chance instead of 10%.
const CRUNCH_THRESHOLD_WEEKS: int = 5
const CRUNCH_STRESS_PER_WEEK: int = 3
const STRESS_RECOVERY_PER_WEEK: int = 30
const BURNOUT_ABSENT_CHANCE: float = 0.05

func _weekly_stress_pass() -> void:
	if has_active_project() and not current_project.is_finished():
		crunch_weeks_active += 1
	else:
		crunch_weeks_active = 0
	var in_crunch: bool = crunch_weeks_active > CRUNCH_THRESHOLD_WEEKS

	for emp in team:
		var old_stress: int = emp.stress
		var old_burnout: bool = emp.burnout_active

		if in_crunch:
			emp.stress = min(Employee.STRESS_MAX, emp.stress + CRUNCH_STRESS_PER_WEEK)
		else:
			emp.stress = max(Employee.STRESS_MIN, emp.stress - STRESS_RECOVERY_PER_WEEK)

		if emp.stress != old_stress:
			stress_changed.emit(emp, emp.stress)

		if emp.stress >= Employee.BURNOUT_THRESHOLD and not emp.burnout_active:
			emp.burnout_active = true
			burnout_started.emit(emp)

		# Burnout clears only when stress fully recovers to 0.
		if emp.burnout_active and emp.stress == Employee.STRESS_MIN:
			emp.burnout_active = false

		if emp.burnout_active and not emp.is_on_sick_leave():
			if events_rng.randf() < BURNOUT_ABSENT_CHANCE:
				var absent_weeks: int = events_rng.randi_range(
					Employee.BURNOUT_ABSENT_MIN_WEEKS,
					Employee.BURNOUT_ABSENT_MAX_WEEKS
				)
				emp.absent_until_week = TimeManager.current_week + absent_weeks

		# Return from sick leave: is_on_sick_leave() already accounts for current_week.
		if old_burnout and emp.burnout_active and not emp.is_on_sick_leave() and emp.absent_until_week > 0:
			if emp.absent_until_week <= TimeManager.current_week:
				employee_returned.emit(emp)


# Publisher contracts. From era_online onward studios self-publish, so no offers.
const PUBLISHER_OFFER_ERAS: Array[String] = ["era_dawn", "era_8bit", "era_16bit", "era_cd"]
const PUBLISHER_OFFER_MIN_GAP: int = 8   # weeks between spawns (random in range)
const PUBLISHER_OFFER_MAX_GAP: int = 26
const PUBLISHER_DEADLINE_MIN: int = 4    # weeks to deliver
const PUBLISHER_DEADLINE_MAX: int = 12
const PUBLISHER_REQUIRED_RATING: int = 50  # below this → franchise_locked


func _maybe_spawn_publisher_offer(week: int) -> void:
	for ev in pending_events:
		if String(ev.get("type", "")) == "publisher_offer":
			return
	var era_id: String = String(EraManager.current_era().get("id", ""))
	if not PUBLISHER_OFFER_ERAS.has(era_id):
		return
	# Initialise next spawn week on first call.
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
	var base_advance: float = 20000.0
	match era_id:
		"era_8bit":  base_advance = 30000.0
		"era_16bit": base_advance = 50000.0
		"era_cd":    base_advance = 80000.0
	var rep_mult: float = 1.0 + (reputation / 100.0) * 0.5  # up to 1.5× at max reputation
	var advance: float = roundf(base_advance * rep_mult / 1000.0) * 1000.0
	var deadline_weeks: int = events_rng.randi_range(PUBLISHER_DEADLINE_MIN, PUBLISHER_DEADLINE_MAX)
	var penalty_per_week: float = roundf(advance * 0.1)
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
		"franchise_id": "",  # filled on accept when the active project is a sequel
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
	# Determine franchise_id for sequels when the event didn't include one.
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


# Tier 5 Hardware Lab unlock conditions:
#   - reputation >= 90
#   - cumulative_revenue >= $50M
#   - at least one franchise with 5+ games and avg_rating >= 80
#   - era >= era_16bit
const TIER5_REP_THRESHOLD: float = 90.0
const TIER5_REVENUE_THRESHOLD: float = 50_000_000.0
const TIER5_FRANCHISE_GAMES: int = 5
const TIER5_FRANCHISE_RATING: int = 80
# Era order for progression comparison (not raided from eras.json, intentionally minimal).
const TIER5_ERA_ORDER: Array[String] = ["era_dawn", "era_8bit", "era_16bit", "era_online", "era_hd", "era_modern", "era_future"]
const TIER5_MIN_ERA: String = "era_16bit"

func _check_tier5_unlock() -> void:
	if reputation < TIER5_REP_THRESHOLD:
		return
	if cumulative_revenue < TIER5_REVENUE_THRESHOLD:
		return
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
	var cur_era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	var cur_idx: int = TIER5_ERA_ORDER.find(cur_era_id)
	var min_idx: int = TIER5_ERA_ORDER.find(TIER5_MIN_ERA)
	if cur_idx < min_idx:
		return
	tier5_unlocked = true
	event_log.append({
		"week": TimeManager.current_week,
		"type": "tier5_unlocked",
		"reputation": reputation,
		"cumulative_revenue": cumulative_revenue,
	})
	tier5_unlocked_signal.emit()


# Weekly market-share tick for TIGER PRO after console launch.
# growth = base × (total_perf / 20.0) × marketing_factor; competitors lose proportionally.
const MARKET_SHARE_GROWTH_PER_WEEK_BASE: float = 0.005  # 0.5%/week at performance=5
const MARKET_SHARE_CAP: float = 45.0  # TIGER PRO ceiling

func _tick_market_share(_week: int) -> void:
	if console_config.is_empty():
		return
	var total_perf: int = _compute_console_performance()
	var marketing_factor: float = 0.5 + (reputation / 100.0)  # 0.5..1.5 based on studio reputation
	var growth: float = MARKET_SHARE_GROWTH_PER_WEEK_BASE * (float(total_perf) / 20.0) * marketing_factor
	growth = clampf(growth, 0.0, 1.0)
	var tiger_share: float = float(market_share.get("tiger_pro", 0.0))
	tiger_share = minf(tiger_share + growth, MARKET_SHARE_CAP)
	var competitor_total: float = float(market_share.get("snes_pro", 48.0)) + float(market_share.get("genesis_ii", 32.0))
	if competitor_total > 0.0:
		var snes_frac: float = float(market_share.get("snes_pro", 48.0)) / competitor_total
		var gen_frac: float = float(market_share.get("genesis_ii", 32.0)) / competitor_total
		var snes_new: float = maxf(0.0, float(market_share.get("snes_pro", 48.0)) - growth * snes_frac)
		var gen_new: float = maxf(0.0, float(market_share.get("genesis_ii", 32.0)) - growth * gen_frac)
		market_share["snes_pro"] = snes_new
		market_share["genesis_ii"] = gen_new
	market_share["tiger_pro"] = tiger_share


# Sum of performance points for the selected console configuration.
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


# Total manufacturing cost ($) for the selected console configuration.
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


# Load hardware_components.json without caching (file is small; read on demand).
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


# Jump game time to target_year without simulating N ticks.
# Intentional simplification for a dev tool: payroll for skipped weeks is not
# charged, dev-progress does not advance, life-events do not fire. If a "honest"
# fast-forward is needed it requires a separate implementation (~260 full pipeline
# ticks per 10-year jump — slow). One tick is emitted after the jump so
# EraManager, StudioRoom, and FeedbackLayer update for the new era.
func fast_forward_to_year(target_year: int) -> void:
	var target_week: int = (target_year - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	if target_week <= TimeManager.current_week:
		return  # dev tool only goes forward
	TimeManager.pause()
	TimeManager.current_week = target_week
	TimeManager.tick.emit(target_week)
