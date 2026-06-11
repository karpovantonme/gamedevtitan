extends Control

# Preload hiring pile for the DnD card stack.
const HiringPileScript := preload("res://scripts/ui/hiring/hiring_pile.gd")
# Finale enums (FinaleState / Ending). preload is more stable than global
# class_name when hot-reloading and running parallel passes.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")
# First-run onboarding tour overlay (Weak Windows 1). Drives a 4-step paper
# bubble guide through Studio → Setup → Development → Release on new game.
const OnboardingTourScript := preload("res://scripts/ui/onboarding_tour.gd")

# Main Phase-1 UI. Rectangles, captions, minimum scenes — the whole interface
# is built programmatically.
#
# Surfaces:
#   - Genre/theme/console pickers + focus sliders.
#   - Parallel progress + quality of the four stages.
#   - "Next week" button (advances TimeManager — GameState ticks the sim and
#     pays payroll).
#   - Hire candidates with a readable effect line.
#   - Log with rating/sales breakdowns and the history of releases.

const STAGES: Array[String] = ["design", "code", "art", "sound"]
# Max game-title length in characters. 32 fits real-world titles without
# breaking the release_modal kicker (720px width).
const MAX_TITLE_LENGTH: int = 32
const STAGE_LABEL: Dictionary = {
	"design": "Дизайн",
	"code": "Код",
	"art": "Арт",
	"sound": "Звук",
}

# TIER 0 — narrow GDT-style onboarding. Until the first release the pickers
# are filtered by these whitelists. After the first release four flags open
# up and the filters are removed (see _on_release_modal_dismissed).
const TIER0_GENRES: Array[String] = ["action", "rpg", "puzzle"]
const TIER0_THEMES: Array[String] = ["sci_fi", "fantasy", "mystery"]
const TIER0_CONSOLES: Array[String] = ["home_pc"]

var _log_text: TextEdit
# Speed-control state. Four buttons map to SPEED_VALUES.
# All speeds are halved relative to the spec: x1 became x0.5 default, x2
# became x1, x3 became x2. The original cadence ran a week per real second,
# which felt too fast for new players to read events.
const SPEED_VALUES: Array[float] = [0.0, 0.5, 1.0, 2.0]
const SPEED_GLYPHS: Array[String] = ["⏸", "▶", "▶▶", "▶▶▶"]
const SPEED_TOOLTIPS: Array[String] = [
	"Пауза\nВремя стоит — игрок может всё прочитать.",
	"Спокойная скорость (×0.5)\n2 секунды на неделю. Дефолт после пролога.",
	"Обычная скорость (×1)\n1 секунда на неделю.",
	"Быстро (×2)\n0.5 секунды на неделю.",
]
# Caption under the speed buttons — a verbal label for the current speed,
# rendered under the HUD cluster.
const SPEED_CAPTIONS: Array[String] = [
	"пауза",
	"×0.5",
	"×1",
	"×2",
]
var _saved_speed_idx: int = 1  # Default = x0.5 (▶), not pause. SPEED_VALUES[1] = 0.5.
								# Pause is available but not the default — that
								# would be a GDT anti-pattern.
# Released-games shelf — HBox inside a ScrollContainer between StudioRoom
# and the caption.
var _studio_shelf: HBoxContainer
var _studio_shelf_scroll: ScrollContainer
# Onboarding toast shown once after the first release.
var _onboarding_first_release_shown: bool = false
var _onboarding_speed_shown: bool = false  # one-shot "press ▶" after the prologue
# Live reference to the onboarding tour while it walks the player through
# the four key surfaces. Used to suppress chrome toasts (speed hint, etc.)
# that would otherwise stack on top of the tour bubble. Cleared via the
# tour_finished signal whether the player walks through or skips early.
var _active_tour: Node = null
# "Это пролог" splash — single-shot per session (not per run). Starting a new
# run from the menu shows it again, on purpose: a new run is a fresh player.
var _prologue_splash_shown: bool = false
# Tier-1 unlock toasts — single-shot after the first release. Cascade of
# 1.5/4/7/10 seconds from _on_release_modal_dismissed.
var _onboarding_tier1_unlocks_shown: bool = false
# Game Report card in the right-hand feed — not a modal. Auto-dismisses after
# three week ticks or when the player clicks "Понял →". Inactive while
# _game_report_dismiss_ticks_left == 0.
var _game_report_panel_card: PanelContainer
var _game_report_panel: VBoxContainer
var _game_report_dismiss_ticks_left: int = 0
# Prologue pauses time via TimeManager.push_modal_pause; this flag prevents
# double-pushing on reentry into _show_prologue_mode and double-popping in
# _finalize_prologue_to_main / _on_dev_skip_to_main_ui.
var _prologue_pause_pushed: bool = false
# Onboarding stages 2/3/4 — single-shot flags.
var _onboarding_setup_shown: bool = false                    # first touch of setup
var _onboarding_hire_hover_shown: bool = false               # first hover/click on a candidate
var _onboarding_first_week_after_start_shown: bool = false   # first week tick after a project starts
# Content containers — VBoxContainer inside a PanelContainer wrapper.
var _setup_panel: VBoxContainer
var _dev_panel: VBoxContainer
# Card обёртки — для visible.
var _setup_panel_card: PanelContainer
var _dev_panel_card: PanelContainer
var _genre_pick: OptionButton
var _theme_pick: OptionButton
var _console_pick: OptionButton
# Picker fit-bias colour marking. _picker_anchor is the last picker the
# player explicitly changed (genre/theme/console); the other two are then
# tinted based on how well they match the anchor. Empty string before any
# explicit choice — then everything is coloured relative to the default genre.
var _picker_anchor: String = ""
var _picker_hint_label: Label  # word-form hint under the pickers
var _ip_choice_button: OptionButton
var _ip_status_label: Label
# "Why the genre is locked" hint under the genre picker.
# Visible only when "Sequel" is chosen, hidden for "New IP".
var _genre_lock_label: Label
var _focus_sliders: Dictionary = {}      # stage -> HSlider (4 STAGES — backend state)
var _focus_value_labels: Dictionary = {} # stage -> Label
# Focus preset buttons (3 presets) + collapsible "custom" sliders.
var _focus_preset_buttons: Dictionary = {} # preset_id -> PanelContainer
var _focus_preset_active: String = "balanced"  # current preset; "" = custom choice
var _focus_custom_wrap: VBoxContainer    # vbox wrapper for sliders + micro hint
var _focus_custom_toggle_btn: Button     # toggle button for the custom block
var _focus_custom_visible: bool = false
var _focus_preset_internal_change: bool = false  # guard against deselect on programmatic slider change
# Era-aware focus UI.
# Dawn era shows 3 sliders (Gameplay/Graphics/Sound); 16-bit+ shows 5 (+Story/World).
# The STAGES const in project.gd is left untouched (balance core). The mapping
# here is purely UI slot → one or more real stages + shadow weights:
#   - Dawn: "Gameplay" → design+code (50/50), "Graphics" → art, "Sound" → sound.
#   - 16-bit+: "Story" adds shadow boost ×(1 + 0.3*emphasis) to design,
#     "World" adds shadow boost ×(1 + 0.3*emphasis) to art. These slots don't
#     introduce new STAGES — they're a soft bias normalised into the preset.
# Kept separate from _focus_sliders (HSliders for the 4 STAGES) so existing
# _collect_focus_weights code keeps reading the backend state directly.
var _focus_era_root: VBoxContainer        # wrapper for the era-aware focus section (rebuilt on era change)
var _focus_era_current: String = ""       # last era drawn
var _focus_ui_sliders: Dictionary = {}    # slot_id -> HSlider (player-facing)
var _focus_ui_value_labels: Dictionary = {} # slot_id -> Label
var _focus_ui_internal_change: bool = false  # guard for programmatic set
var _focus_meta_story_emphasis: float = 0.0  # 0..1 — UI-shadow weight for "Story", biases design
var _focus_meta_world_emphasis: float = 0.0  # 0..1 — UI-shadow weight for "World", biases art
# HUD Legacy Shelf button — opens a modal letter with the studio chronicle.
# Data comes from LegacyManager; while it warms up we keep a defensive
# fallback ("Your hits will live here").
var _hud_legacy_btn: Button
# LineEdit for the project title. Pre-filled with an autogenerated placeholder.
var _title_input: LineEdit
var _start_button: Button
# Hire-section wrapper (title + scroll) — visibility-toggled by
# tutorial_hiring_open. Hidden in Tier 0.
var _hire_section_wrap: VBoxContainer
# Warm title + dynamic candidate counter for the hire section.
var _hire_title_label: Label
var _hire_count_label: Label
var _hire_list: VBoxContainer
# HiringPile card stack on top of the flat list (parallel hiring affordance).
var _hiring_pile: Control  # HiringPile instance (preloaded script)
var _stage_grid: GridContainer
var _stage_bars: Dictionary = {}             # stage -> ProgressBar
var _stage_quality_overlays: Dictionary = {} # stage -> ColorRect (thin quality overlay)
var _stage_bar_wraps: Dictionary = {}        # stage -> Control wrap (для tooltip + ширина overlay)
var _project_info_label: Label
# Focus shown as a word ("Focus: Balanced") on its own line instead of
# raw weights baked into _project_info_label.
var _project_focus_label: Label
# Live focus block inside _dev_panel_card. 4 sliders + value labels that
# stay editable during development. Drag → Project.set_focus → DevelopmentSim
# picks up fresh weights on the next tick. Visible only while a current_project
# exists (managed via _refresh_live_focus_sliders on modal show and on
# project_progressed). The "_live_*" prefix avoids clashing with the setup-
# drawer sliders in _focus_sliders/_focus_value_labels (those drive project start).
var _live_focus_block: VBoxContainer
var _live_focus_sliders: Dictionary = {}      # stage -> HSlider
var _live_focus_value_labels: Dictionary = {} # stage -> Label
# Guard: programmatic slider updates (after pro-rata set_focus) must not
# trigger recursive set_focus on the other stages. True while
# _sync_live_focus_sliders_from_project runs; value_changed is then ignored
# as if it were user input.
var _live_focus_internal_change: bool = false
# "What influences the outcome" block in project_modal. Four rows —
# focus vs genre / team skills / platform trend / live progress.
# Strictly word-form, no raw numbers. Refreshed in _refresh_project_factors
# on modal show and on project_progressed. _factor_progress_label flips
# every tick to highlight which stage carries vs which lags, so the player
# feels the project breathing — not just the initial focus.
var _factors_title_label: Label
var _factor_focus_label: Label
var _factor_team_label: Label
var _factor_market_label: Label
var _factor_progress_label: Label
var _release_button: Button
var _upgrades_panel: VBoxContainer
var _upgrades_panel_card: PanelContainer
var _tech_button: Button
var _tech_label: Label
# Visible depth-of-progress: ladder of dots toward the era ceiling.
var _tech_steps_row: HBoxContainer
var _tech_subtitle_label: Label
var _unlocks_list: VBoxContainer
var _training_list: VBoxContainer
var _events_panel: VBoxContainer
var _events_panel_card: PanelContainer
var _events_list: VBoxContainer
# Empty-state caption above the events feed ("Quiet for now"). Used instead
# of a fallback "(no pending decisions)" label so silence reads as a message.
var _events_caption_label: Label
var _relationships_label: Label
var _marketing_button: Button
var _marketing_status_label: Label
# Marketing and unlocks containers inside the Studio drawer. In Tier 0 they
# show a "will open after the first release" placeholder instead of content.
var _studio_marketing_wrap: VBoxContainer  # wrapper: either mk_row or the placeholder
var _studio_unlocks_wrap: VBoxContainer    # wrapper: either unlocks list or the placeholder
var _endgame_panel: VBoxContainer
var _endgame_panel_card: PanelContainer
# Redesigned endgame card — pressure pill, prestige row, conditional greed row,
# and 5 goal rows. Old status/goals labels were removed.
var _endgame_pressure_pill_segments: Array[ColorRect] = []  # 4 segments (1..4)
var _endgame_pressure_value_label: Label                    # "2 / 4" caption
var _endgame_prestige_label: Label                          # prestige value
var _endgame_prestige_icon: ColorRect                       # coloured dot
var _endgame_prestige_row: HBoxContainer
var _endgame_greed_row: HBoxContainer                       # visible only when greed >= 25
var _endgame_greed_icon: ColorRect
var _endgame_greed_label: Label
var _endgame_goal_rows: Array[Dictionary] = []              # [{row, checkbox, header, sub}, ...]
# Last drawn pressure — used to animate the segment change on pulse.
var _endgame_last_drawn_pressure: int = -1
# Single-shot onboarding toast after EndgameAnnouncementModal dismiss.
var _onboarding_endgame_shown: bool = false
var _prologue_panel: VBoxContainer
var _prologue_panel_card: PanelContainer
var _prologue_panel_wrap: CenterContainer  # max-width clamp via CenterContainer
var _prologue_title_label: Label
var _prologue_prompt_label: Label
var _prologue_options_list: VBoxContainer
# Tween state for the prologue. _prologue_busy blocks repeated clicks during
# the ack pause and fade transitions between scenes.
var _prologue_busy: bool = false
var _prologue_typewriter_tween: Tween
# Skip must also kill tw_buttons (delayed fade-in of the buttons) so they
# appear instantly. Held as a member so it can be killed from anywhere.
var _prologue_buttons_tween: Tween
var _prologue_in_summary: bool = false
# Pause overlay — opens on ESC when no other modal is active.
var _pause_overlay: PauseOverlay = null
# StudioRoomV3 fullscreen overlay. Opened via _open_studio_room_v3() from the
# HUD "Studio" button.
var _studio_room_v3_overlay: StudioRoomV3 = null
var _finale_panel: VBoxContainer
var _finale_panel_card: PanelContainer
var _finale_panel_wrap: CenterContainer    # max-width clamp via CenterContainer
# Full-rect dim overlay behind the finale card. Renders a 0.6-alpha ink wash
# over the studio so the theatre lands instead of "modal floats over UI".
# Built once, reused on every layer transition. P37-B2.
var _finale_dim_overlay: ColorRect
# Typewriter state for the finale prompt. _finale_typewriter_tween is the
# active Tween (kept so a new prompt can cancel a still-running fill);
# _finale_typewriter_full holds the target string so a click-to-skip can
# snap to the end without re-typing.
var _finale_typewriter_tween: Tween = null
var _finale_typewriter_full_text: String = ""
# Recap-on-load (B3). Set to true once the bridge card has been shown so a
# subsequent _show_finale_mode (re-entry on layer transitions) skips it.
# Not persisted — one bridge per session is enough; on the next launch the
# player is "fresh" again.
var _finale_recap_shown: bool = false
var _finale_title_label: Label
var _finale_prompt_label: Label
var _finale_options_list: VBoxContainer
var _finale_request_button: Button
# P38-A: diegetic finale beats. Legacy maze levels 1 ("Странное чувство") and
# 2 ("Игра знает, что это лабиринт") used to render a paired choice modal.
# The pass replaces those buttons with an action-driven scene: dim + voice +
# typewriter, then the modal autocloses and the player decides through what
# they DO (close the window → "search/really_exit", click the studio room →
# "look_around", do nothing for ~60 s → "accept/look_around" idle branch).
# _finale_diegetic_active = currently inside a diegetic beat (level 1 or 2).
# _finale_diegetic_level   = legacy finale_level captured on entry — guards
#                            against stale callbacks after a progression.
# _finale_diegetic_elapsed = real-time seconds since the autoclose started;
#                            crosses _FINALE_DIEGETIC_IDLE_SEC -> idle branch.
# _finale_diegetic_idle_key / _finale_diegetic_exit_key = option keys to feed
#                            into FinaleManager.choose() for each branch.
# _finale_diegetic_autoclose_tween = handle so a re-entry can kill it.
var _finale_diegetic_active: bool = false
var _finale_diegetic_level: int = -1
var _finale_diegetic_elapsed: float = 0.0
var _finale_diegetic_idle_key: String = ""
var _finale_diegetic_exit_key: String = ""
var _finale_diegetic_autoclose_tween: Tween = null
const _FINALE_DIEGETIC_AUTOCLOSE_SEC: float = 4.5
const _FINALE_DIEGETIC_IDLE_SEC: float = 60.0
# Era-bar (HUD): пилюля с цветной точкой + название эпохи.
var _era_bar: PanelContainer
var _era_dot: ColorRect
var _era_label: Label
# "TEAM" card — compact employee list in the right column.
var _team_panel: VBoxContainer
var _team_panel_card: PanelContainer
var _team_list: VBoxContainer  # VBoxContainer inside a ScrollContainer
# Frame: three-column layout + HUD bar + speed bar + log drawer.
var _main_frame: HBoxContainer        # toggled off entirely in exclusive modes
var _hud_bar: PanelContainer
var _hud_money_label: Label
var _hud_time_label: Label
var _hud_rep_label: Label
var _hud_hype_label: Label
var _hud_fan_label: Label
var _hud_warning_label: Label         # hidden when empty
var _hud_warning_chip: PanelContainer # wrapper — hidden entirely when empty
var _hud_endgame_label: Label         # hidden outside the endgame
var _hud_endgame_chip: PanelContainer # wrapper — hidden entirely outside the endgame
# Greed chip — hidden while greed_score == 0; dot colour follows the band.
# Sits between the endgame chip and the spacer in the HUD. Pulse + warning
# toast fire only on crossing the 25 / 50 thresholds (flags below).
var _hud_greed_chip: PanelContainer
var _hud_greed_dot: ColorRect
var _hud_greed_label: Label
var _greed_warned_25: bool = false
var _greed_warned_50: bool = false
# Runway chip between Money and Time, hidden when runway > 4.
var _hud_runway_label: Label
var _hud_runway_chip: PanelContainer
var _hud_runway_dot: ColorRect        # coloured dot on the left
# Toast threshold debounce — "crossed threshold X" cooldown in weeks.
var _last_runway_threshold_crossed: int = 99      # last triggered threshold
var _last_runway_toast_week: int = -999
# Budget card under "START PROJECT" in the left column.
var _budget_panel: VBoxContainer
var _budget_panel_card: PanelContainer
var _budget_payroll_label: Label
var _budget_cash_label: Label
var _budget_forecast_label: Label
var _budget_revenue_label: Label  # "Expected revenue ~$low – high"
var _budget_start_cost_label: Label
var _budget_status_label: Label
var _budget_hint_label: Label
# 200ms debounce timer for the forecast recompute on slider drag.
var _budget_refresh_timer: Timer
# Money chip state — used to restore the base stylebox and stop breathing.
var _money_chip_state: String = "normal"  # "normal" / "low_runway" / "zero"
var _money_chip_breathing_tween: Tween    # endless slow breathing at zero
# Crisis pulse tween (modulate.r flicker when money < 0 or runway < 4).
var _money_chip_crisis_tween: Tween
var _money_chip_in_crisis: bool = false
# Smooth fade-in/out tweens for the drawers (0.22s EASE_OUT).
var _setup_drawer_tween: Tween
var _team_drawer_tween: Tween
var _upgrades_drawer_tween: Tween
var _log_drawer_tween: Tween
var _shelf_modal_tween: Tween
# Speed bar was removed; speed control lives in the HUD cluster now.
var _speed_buttons: Array[Button] = []
var _speed_status_label: Label
var _speed_hint_label: Label          # toast slot under the speed cluster
# Word-form caption of the current speed under the speed cluster.
var _speed_caption_label: Label
var _right_column_scroll: ScrollContainer
var _right_column_vbox: VBoxContainer
var _center_column: VBoxContainer
# Invisible container that holds cards (PROJECT, START, BUDGET) which used to
# live in _left_column_vbox. They are now invoked from drawers / popups /
# project_modal, but _flash_card / morale-update / refresh-functions still
# need to find them in the tree. _hidden_storage solves both.
var _hidden_storage: Control
var _studio_caption_label: Label      # "Studio · week N · YYYY" under the room
var _log_drawer: PanelContainer       # slide-out log panel
var _log_drawer_visible: bool = false
# Drawers — each one is left- or right-anchored, visible = false by default,
# toggled from a HUD button.
var _setup_drawer: PanelContainer
var _setup_drawer_visible: bool = false
var _team_drawer: PanelContainer           # Team drawer
var _team_drawer_visible: bool = false
var _upgrades_drawer: PanelContainer
var _upgrades_drawer_visible: bool = false
# Budget popup — opens on click of the HUD budget chip. Clickable chip +
# popup-window-like Control.
var _budget_chip: Button
var _budget_chip_label: Label
var _budget_popup: PanelContainer
var _budget_popup_visible: bool = false
# Three HUD entity buttons instead of the old two riddle icons.
var _hud_new_project_btn: Button   # "New project" — project start only
var _hud_team_btn: Button          # "Team" — roster + hire
var _hud_upgrades_btn: Button      # "Studio" — tech / marketing / unlocks
# _hud_release_btn was removed: "Release game" lives only inside project_modal —
# one path to a release.
var _hud_log_btn: Button           # "Log"
# "Press" button — opens the Press Room screen.
var _hud_press_btn: Button
# "Industry" button — opens the Games Browser (catalogue of all games).
var _hud_industry_btn: Button
# "Hardware Lab" button — opens the console constructor (Tier 5).
# Hidden until tier5_unlocked is true.
var _hud_hardware_btn: Button
# "Engine Lab" button — opens the soft-tech research modal (Pass 22.1 / Flow A).
# Hidden during era_dawn (no nodes yet); revealed from era_8bit onward, when
# the first research catalogue entries become available.
var _hud_engine_btn: Button
# Project modal — opens on click of the project poster.
var _project_modal: Control
var _project_modal_visible: bool = false
# "All released games" modal — opens on click of a shelf thumbnail.
# Inline Control following the project_modal pattern (scrim + card).
var _shelf_modal: Control
var _shelf_modal_visible: bool = false
# Auto-pop project_modal when the project hits 100%. Reset in
# _on_project_started — single-shot per project. Without the flag the modal
# would pop every tick after readiness.
var _project_finished_modal_shown: bool = false
var _root_vbox: VBoxContainer         # visibility is killed in exclusive modes
# Visible feedback layer variables.
var _toast_stack: VBoxContainer       # top-center overlay container for toasts (Layer 2)
var _toasts: Array[PanelContainer] = []  # active toasts (FIFO, up to TOAST_MAX_STACK)
var _last_toast_text: String = ""     # for 0.5s debounce of identical toasts
var _last_toast_time_ms: int = 0      # timestamp of the last toast (debounce)
var _last_bubble_warning_time_ms: int = -10000  # 5s debounce for bubble warnings
var _hud_money_chip: PanelContainer   # chip wrappers — used for pulse
var _hud_rep_chip: PanelContainer
var _hud_hype_chip: PanelContainer
var _hud_fan_chip: PanelContainer
var _team_morale_chips: Dictionary = {}  # emp_id -> PanelContainer (morale chip in the row)
# Log unread badge.
var _log_button: Button               # log button — used for wobble + badge
var _log_button_wrap: HBoxContainer   # wrapper holding the badge on the side
var _log_badge: Label                 # unread count digit
var _log_unread_count: int = 0
var _log_wobble_timer: Timer
# Chip-pulse cache — paper-2 (or ChipHUD bg) default colour. Mirror for tween reset.
const CHIP_BASE_BG_COLOR: Color = Color("#FFF5E1")  # = Colors.PAPER_2
# Toast constants.
const TOAST_MAX_STACK: int = 3
const TOAST_DWELL_INFO: float = 3.0
const TOAST_DWELL_SUCCESS: float = 3.0
const TOAST_DWELL_WARNING: float = 4.5
const TOAST_DEBOUNCE_S: float = 0.5
const BUBBLE_WARNING_DEBOUNCE_S: float = 5.0
# Pulse parameters.
const PULSE_SCALE_PEAK: float = 1.08
const FLOATING_DELTA_RISE: float = 60.0
const FLOATING_DELTA_LIFETIME: float = 0.8
# The hire / training / unlocks / events list containers now live inside
# ScrollContainers (see ScrollContainer policy). The VBoxContainers
# (_hire_list, _training_list, _unlocks_list, _events_list) are unchanged —
# only their parent does.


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
	GameState.dev_skip_to_main_ui.connect(_on_dev_skip_to_main_ui)
	GameState.finale_triggered.connect(_on_finale_triggered)
	GameState.finale_completed.connect(_on_finale_completed)
	# Finale ending chosen: load the matching scene from scenes/finale/endings/.
	if GameState.has_signal("finale_ending_chosen"):
		GameState.finale_ending_chosen.connect(_p21_on_finale_ending_chosen)
	# Enable _process for the finale idle accumulator (TRANQUILITY ending layer).
	set_process(true)
	# Greed chip is reactive — bumped from MoralityTracker.record.
	GameState.greed_changed.connect(_on_greed_changed)
	# Era glitch effect on release.
	_init_era_glitch_effect()
	# Slide-in notification when a competitor releases a game.
	if CompetitorReleasesJournal != null and CompetitorReleasesJournal.has_signal("competitor_released"):
		CompetitorReleasesJournal.competitor_released.connect(_p20a2_on_competitor_released)
	# Fullscreen newspaper spread of the top 3 reviews.
	GameState.fullscreen_review_requested.connect(_on_fullscreen_review_requested)
	# Distribution choice screen after a release.
	GameState.post_release_choice_required.connect(_on_post_release_choice_required)
	# C3: clicks on "Открыть →" inside Feedback toasts are routed here so we
	# can pop the relevant modal (era banner, release sheet, journal, …).
	if Feedback != null and Feedback.has_signal("open_requested"):
		Feedback.open_requested.connect(_on_feedback_open_requested)
	TimeManager.tick.connect(_on_week_tick)
	# Rebuild the era-aware focus UI on year change — an era_bump can happen
	# in the background while the setup drawer is closed. If it is open during
	# the transition the player sees the 3↔5 slider switch without reopening.
	if TimeManager.has_signal("year_changed"):
		TimeManager.year_changed.connect(_on_year_changed_for_focus)
	# Register in the "hiring_modals" group so HiringDropZone can notify
	# successful DnD hires via call_group.
	add_to_group("hiring_modals")
	# NotificationInjector / dev-flag callers look up the live phase_0_ui via
	# this group (see scripts/finale/notification_injector.gd typewriter
	# helper, scripts/main.gd dev-flag injectors). Joining once on _ready.
	add_to_group("phase_ui")

	_start_button.pressed.connect(_on_start_pressed)
	_release_button.pressed.connect(_on_release_pressed)
	# Wire up the speed-control buttons.
	for i in _speed_buttons.size():
		var btn: Button = _speed_buttons[i]
		btn.pressed.connect(_on_speed_pressed.bind(i))
	# Initial state — pause (idx 0).
	TimeManager.set_speed(SPEED_VALUES[_saved_speed_idx])
	_refresh_speed_buttons_state()

	_rebuild_hire_list()
	_rebuild_upgrades()
	_rebuild_events_panel()
	_rebuild_team_panel()
	_refresh_modes()
	_update_status()
	# Seed money tracker and team-id cache for delta calculations.
	_last_money = GameState.money
	_last_team_ids.clear()
	for emp in GameState.team:
		_last_team_ids.append(emp.id)
	_update_studio_caption()
	_log("Старт. Команда: %s. Недельный payroll: %.0f$" % [_team_names(), TeamManager.weekly_payroll(GameState.team)])
	# Hover/click feedback on all Buttons in the tree (HUD + panels).
	# call_deferred lets layout settle so pivot_offset is taken from the final
	# size. Idempotent — a second call skips already-attached buttons.
	call_deferred("_p20a2_attach_button_animators")


# Attaches ButtonAnimator to all Buttons in the tree.
func _p20a2_attach_button_animators() -> void:
	ButtonAnimator.attach_to_buttons_in(self, true)


# Exclusive panels PROLOGUE / FINALE — while in_progress, the main game is hidden.
func _refresh_modes() -> void:
	if GameState.prologue_state == "in_progress":
		_show_prologue_mode()
		return
	# Legacy String finale_state is gone; use the canonical enum predicate.
	if FinaleManager.is_finale_active():
		_show_finale_mode()
		return
	_show_setup_panel()


func _show_prologue_mode() -> void:
	# Prologue theme + dark background (HANDOFF §7).
	theme = _theme_prologue
	_bg_rect.color = Colors.PRO_BG
	# Hide the whole main frame (HUD / columns / speed bar) — the prologue is a scene.
	_root_vbox.visible = false
	_finale_panel_wrap.visible = false
	if _finale_dim_overlay != null: _finale_dim_overlay.visible = false
	_log_drawer.visible = false
	# Time keeps ticking while the player reads the prologue — payroll drains,
	# weeks pass, a crisis could fire. We must pause it explicitly via the
	# modal-pause counter (same mechanism as event_modal). It is popped from
	# _finalize_prologue_to_main / _on_dev_skip_to_main_ui.
	if not _prologue_pause_pushed:
		TimeManager.push_modal_pause()
		_prologue_pause_pushed = true
	# Guarantee a clean state on prologue entry (flags from a previous run).
	_prologue_busy = false
	_prologue_in_summary = false
	# Reset greed-chip warn flags on run start — otherwise after a restart a run
	# that already crossed threshold 50 would not retrigger the warning toast.
	_greed_warned_25 = false
	_greed_warned_50 = false
	# Greed chip is already hidden via visible=false, but gut-check on reset.
	if _hud_greed_chip != null:
		_hud_greed_chip.visible = false
	_prologue_panel_wrap.visible = true
	# After a previous run, card.modulate.a was faded to 0 in
	# _on_prologue_summary_close_pressed. Reset to 1 so the new run sees the card.
	_prologue_panel_card.modulate.a = 1.0
	# If a previous run's _show_prologue_summary cleared the three member refs
	# (title/prompt/options_list), recreate them now — otherwise
	# _rebuild_prologue_options would crash on null.text = ...
	if _prologue_title_label == null or _prologue_prompt_label == null or _prologue_options_list == null:
		_recreate_prologue_panel_children()
	# "THIS IS THE PROLOGUE" splash — a separate paper card before the first
	# scene. Single-shot per SESSION (not per run) via _prologue_splash_shown.
	# The dev skip flag bypasses the splash (it is its own skip path, handled
	# in _on_dev_skip_to_main_ui).
	if not _prologue_splash_shown:
		_show_prologue_splash()
		return
	_animate_prologue_scene(false)


# "THIS IS THE PROLOGUE" splash — a single paper card with title + body +
# "Begin →" button. On click the card is removed, _prologue_splash_shown is
# set to true, and the regular _animate_prologue_scene flow continues.
func _show_prologue_splash() -> void:
	# Hide the main prologue card and show the splash in the same CenterContainer wrapper.
	_prologue_panel_card.visible = false
	var splash := PanelContainer.new()
	splash.custom_minimum_size = Vector2(480, 280)
	splash.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	splash.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_prologue_panel_wrap.add_child(splash)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", Spacing.SPACE_5)
	splash.add_child(vb)
	var title := Label.new()
	title.text = "ЭТО ПРОЛОГ"
	title.theme_type_variation = "h2"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var body := Label.new()
	body.text = "4 решения определят, какой станет твоя студия.\nВремя остановлено, деньги не списываются. Думай."
	body.theme_type_variation = "body"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.custom_minimum_size = Vector2(400, 0)
	vb.add_child(body)
	# "Begin" button centred at the bottom.
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(btn_row)
	var begin_btn := Button.new()
	begin_btn.text = "Начать →"
	begin_btn.theme_type_variation = "h3"
	begin_btn.focus_mode = Control.FOCUS_NONE
	begin_btn.pressed.connect(_on_prologue_splash_begin.bind(splash))
	btn_row.add_child(begin_btn)
	# Fade-in splash (alpha was 1 by default, but we do it deliberately).
	splash.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(splash, "modulate:a", 1.0, Spacing.MOTION_SLOW)


func _on_prologue_splash_begin(splash: PanelContainer) -> void:
	_prologue_splash_shown = true
	# Fade the splash out and show the main prologue card.
	var tw: Tween = create_tween()
	tw.tween_property(splash, "modulate:a", 0.0, Spacing.MOTION_BASE)
	tw.tween_callback(func():
		if is_instance_valid(splash):
			splash.queue_free()
		_prologue_panel_card.visible = true
		_animate_prologue_scene(false))


# Recreate the three member Label/VBox children inside _prologue_panel after
# _show_prologue_summary cleared the panel and nulled the refs. Also clears
# any leftover summary children (recap/divider/start_btn).
func _recreate_prologue_panel_children() -> void:
	# Clear out summary content (recap/divider/etc.) added by
	# _show_prologue_summary and no longer needed.
	for child in _prologue_panel.get_children():
		child.queue_free()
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


func _show_finale_mode() -> void:
	# Finale as theatre. Themes switch instantly; bg_rect tweens from the
	# current (PAPER in main game) to FIN_BG/FIN_NEG_BG over 1.2s. The card
	# stylebox is already in the finale palette via theme; the bg closes in
	# smoothly under the card.
	var branch: String = GameState.finale_branch
	theme = UIThemeBuilder.build_finale(branch)
	var target_bg: Color = Colors.FIN_NEG_BG if branch == "negative" else Colors.FIN_BG
	# Bg tween — "curtain rises". 1.2s = Spacing.MOTION_ERA, used here as a special case.
	var tw_bg: Tween = create_tween()
	tw_bg.tween_property(_bg_rect, "color", target_bg, Spacing.MOTION_ERA).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	_root_vbox.visible = false
	_prologue_panel_wrap.visible = false
	_log_drawer.visible = false
	# Dim overlay: ink wash over the (now-hidden) studio behind the modal.
	# Fade-in so the studio doesn't snap to black on first frame. Negative
	# branch tints slightly toward magenta — same family as FIN_NEG palette.
	if _finale_dim_overlay != null:
		var dim_color: Color = Color(Colors.FIN_NEG_INK.r, Colors.FIN_NEG_INK.g, Colors.FIN_NEG_INK.b, 0.62) if branch == "negative" else Color(Colors.FIN_INK.r, Colors.FIN_INK.g, Colors.FIN_INK.b, 0.6)
		_finale_dim_overlay.color = Color(dim_color.r, dim_color.g, dim_color.b, 0.0)
		_finale_dim_overlay.visible = true
		var tw_dim: Tween = create_tween()
		tw_dim.tween_property(_finale_dim_overlay, "color:a", dim_color.a, Spacing.MOTION_ERA).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	# Recap-on-load: if the player F5'd straight into a save that's already
	# in the finale, weave a single short paper card before the maze so it
	# doesn't slam into them. The recap closes itself and re-runs the rest
	# of this function — guard against re-entry via _finale_recap_shown.
	if not _finale_recap_shown and _is_loaded_into_finale():
		_finale_recap_shown = true
		_show_finale_loadgame_recap()
		return
	_finale_panel_wrap.visible = true
	# The finale card itself fades in after the bg tween starts — non-blocking.
	# Sequenced reveal at level 0 (stats screen) — see _render_finale_level_0.
	_finale_panel_card.modulate.a = 0.0
	var tw_card: Tween = create_tween()
	tw_card.tween_interval(Spacing.MOTION_BASE)  # start after the bg starts moving
	tw_card.tween_property(_finale_panel_card, "modulate:a", 1.0, Spacing.MOTION_SLOW)
	_rebuild_finale_options()


# Compatibility shim — the old "instant rebuild" is now called from
# _animate_prologue_scene (after the fade-out) without its own animations.
# Only swaps content (title/prompt/options); animations live above it.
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
		# focus_mode = NONE — after the ack-card transform a disabled Button
		# would otherwise keep a focus_rect indicator and break the paper look.
		btn.focus_mode = Control.FOCUS_NONE
		btn.text = String(opt.get("label", opt.get("key", "?")))
		btn.pressed.connect(_on_prologue_choice_pressed.bind(btn, String(opt.get("key", ""))))
		_prologue_options_list.add_child(btn)


# Atmospheric pacing: render the current scene with a prompt typewriter and
# delayed button appearance. If `with_fade` is true, content starts at alpha=0
# and smoothly appears (fade-in transition between scenes). If false — instant
# show (prologue start, right after _show_prologue_mode).
#
# Timeline:
#   0.00s        — content visible (modulate.a=1), prompt visible_chars=0
#   0..t_text    — typewriter 0 → length × 0.035s/char
#   t_text+0.40s — buttons fade-in (modulate.a 0→1)
# t_text scales with the prompt length.
func _animate_prologue_scene(with_fade: bool) -> void:
	var scene: Dictionary = PrologueManager.current_scene()
	if scene.is_empty():
		return
	# Kill any previous typewriter.
	if _prologue_typewriter_tween != null and _prologue_typewriter_tween.is_valid():
		_prologue_typewriter_tween.kill()
	_prologue_typewriter_tween = null
	# Kill the previous buttons tween too — otherwise on a rapid skip/restart
	# a stale delayed callback could re-enable buttons after a new rebuild.
	if _prologue_buttons_tween != null and _prologue_buttons_tween.is_valid():
		_prologue_buttons_tween.kill()
	_prologue_buttons_tween = null
	# Swap content first (reusing the proven rebuild path).
	_rebuild_prologue_options()
	# With with_fade, panel.modulate.a was already set to 0 by the caller
	# (see _on_prologue_scene_progressed). Without — guarantee visible
	# immediately (prologue start from _show_prologue_mode).
	if not with_fade:
		_prologue_panel.modulate.a = 1.0
	# Prompt — visible_characters=0 at start; typography tween follows.
	var prompt_text: String = _prologue_prompt_label.text
	_prologue_prompt_label.visible_characters = 0
	# Buttons appear after a delay — start hidden at modulate.a = 0.
	_prologue_options_list.modulate.a = 0.0
	# Disable buttons until the typewriter completes — can't click what isn't visible.
	for child in _prologue_options_list.get_children():
		if child is Button:
			(child as Button).disabled = true
	# Typewriter: linear, ~35ms/char. Minimum 0.5s for very short texts.
	var char_count: int = prompt_text.length()
	var typewriter_duration: float = max(0.5, float(char_count) * 0.035)
	_prologue_typewriter_tween = create_tween()
	_prologue_typewriter_tween.tween_property(_prologue_prompt_label, "visible_characters", char_count, typewriter_duration).set_trans(Tween.TRANS_LINEAR)
	# After the typewriter: 0.4s pause, then buttons fade-in (+ enable).
	# Stored in a member so skip can kill it.
	_prologue_buttons_tween = create_tween()
	_prologue_buttons_tween.tween_interval(typewriter_duration + 0.4)
	_prologue_buttons_tween.tween_callback(_enable_prologue_buttons)
	_prologue_buttons_tween.tween_property(_prologue_options_list, "modulate:a", 1.0, Spacing.MOTION_BASE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)


# Enable the choice buttons (after the typewriter + 0.4s delay).
# Kept as a free function so tween_callback can invoke it without a closure.
func _enable_prologue_buttons() -> void:
	if _prologue_options_list == null:
		return
	for child in _prologue_options_list.get_children():
		if child is Button:
			(child as Button).disabled = false


# Skip-typewriter — ESC or LMB while the typewriter is running. Allowed only when:
#   - we are in prologue mode (panel_wrap.visible) and NOT in summary,
#   - the typewriter tween is still active (is_valid).
# After skip — content is instantly shown in full, buttons enabled.
func _can_skip_prologue_typewriter() -> bool:
	if _prologue_panel_wrap == null or not _prologue_panel_wrap.visible:
		return false
	if _prologue_in_summary:
		return false
	if _prologue_typewriter_tween == null or not _prologue_typewriter_tween.is_valid():
		return false
	return true


func _skip_prologue_typewriter() -> void:
	if not _can_skip_prologue_typewriter():
		return
	# Kill the typewriter — otherwise it keeps incrementing visible_characters.
	_prologue_typewriter_tween.kill()
	_prologue_typewriter_tween = null
	# Show full text instantly.
	if _prologue_prompt_label != null:
		_prologue_prompt_label.visible_characters = _prologue_prompt_label.text.length()
	# Kill the buttons tween (delayed fade-in + enable callback) — replace with instant.
	if _prologue_buttons_tween != null and _prologue_buttons_tween.is_valid():
		_prologue_buttons_tween.kill()
	_prologue_buttons_tween = null
	if _prologue_options_list != null:
		_prologue_options_list.modulate.a = 1.0
		_enable_prologue_buttons()


func _process(delta: float) -> void:
	# Finale idle accumulator. Only ticks while the finale is active; outside
	# the finale we don't burn CPU. Reset happens in _unhandled_input below
	# on any player action.
	if FinaleManager.is_finale_active():
		GameState.finale_idle_seconds += delta
	# P38-A: diegetic beat idle branch. _finale_diegetic_elapsed counts real
	# seconds since the autoclose started; if the player neither clicks nor
	# attempts to close the window within _FINALE_DIEGETIC_IDLE_SEC, the maze
	# advances on the "idle" key (look_around for level 1, accept for level 2).
	# Reset on input lives in _unhandled_input.
	if _finale_diegetic_active:
		_finale_diegetic_elapsed += delta
		if _finale_diegetic_elapsed >= _FINALE_DIEGETIC_IDLE_SEC and _finale_diegetic_idle_key != "":
			var key: String = _finale_diegetic_idle_key
			# Fire an idle reaction (Narrator gates by layer & cooldown) so the
			# branch lands with voice, not silence. react() is safe — unknown
			# keys or wrong-layer calls are no-ops.
			if Narrator != null and Narrator.has_method("react"):
				Narrator.call("react", "idle_short")
			_finale_diegetic_progress(key)


func _unhandled_input(event: InputEvent) -> void:
	# Reset finale idle accumulator on any player action. Used by
	# FinaleManager.choose_ending for the hidden TRANQUILITY ending (trigger:
	# 30 minutes idle in finale). Any keypress / mouse_button / touch resets it.
	if FinaleManager.is_finale_active():
		if event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch:
			GameState.finale_idle_seconds = 0.0

	# ESC rule for project_modal. ESC closes project_modal when visible.
	# project_modal is an inline Control in phase_0_ui (not a separate class),
	# so ESC is caught at the root UI level. ModalBase descendants
	# (employee/event/release/endgame/finale) handle ESC in their own
	# _unhandled_input — the event never reaches here when they are active.
	if event is InputEventKey and event.pressed and not event.echo:
		var key: InputEventKey = event
		if key.keycode == KEY_ESCAPE and _project_modal_visible:
			_close_project_modal()
			get_viewport().set_input_as_handled()
			return
		# ESC closes the shelf modal.
		if key.keycode == KEY_ESCAPE and _shelf_modal_visible:
			_close_shelf_modal()
			get_viewport().set_input_as_handled()
			return
		# ESC closes whichever drawer is open (at most one at a time).
		if key.keycode == KEY_ESCAPE and (_setup_drawer_visible or _team_drawer_visible or _upgrades_drawer_visible):
			if _setup_drawer_visible:
				_on_setup_drawer_toggle()
			elif _team_drawer_visible:
				_on_team_drawer_toggle()
			elif _upgrades_drawer_visible:
				_on_upgrades_drawer_toggle()
			get_viewport().set_input_as_handled()
			return
		# ESC opens the pause overlay when no other modals are active and the
		# game has actually started (prologue completed). If the overlay is
		# already open, PauseOverlay.handle_escape closes it — never reaches here.
		if key.keycode == KEY_ESCAPE and GameState.prologue_state == "completed":
			if _pause_overlay == null and not TimeManager.is_paused_by_modal():
				_open_pause_overlay()
				get_viewport().set_input_as_handled()
				return
	# Skip typewriter on ESC/Space/Enter or LMB click — only while in prologue with an active typewriter.
	if not _can_skip_prologue_typewriter():
		return
	var should_skip: bool = false
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event: InputEventKey = event
		if key_event.keycode == KEY_ESCAPE or key_event.keycode == KEY_SPACE or key_event.keycode == KEY_ENTER:
			should_skip = true
	elif event is InputEventMouseButton and event.pressed:
		var mb_event: InputEventMouseButton = event
		if mb_event.button_index == MOUSE_BUTTON_LEFT:
			should_skip = true
	if should_skip:
		_skip_prologue_typewriter()
		get_viewport().set_input_as_handled()


# A click on the panel-card during the typewriter triggers a skip. Disabled
# buttons consume the click so it doesn't reach _unhandled_input; gui_input on
# the card fires earlier (Godot 4 event propagation: gui_input from target up
# to parents, then _unhandled_input on the root Control).
# Create and show the pause overlay.
func _open_pause_overlay() -> void:
	if _pause_overlay != null:
		return
	TimeManager.push_modal_pause()
	_pause_overlay = PauseOverlay.new()
	add_child(_pause_overlay)
	_pause_overlay.appear()
	# "Back to main menu" — restart via scene reload (main.gd shows the menu again).
	_pause_overlay.to_main_menu.connect(_on_pause_to_main_menu)
	_pause_overlay.tree_exited.connect(_on_pause_overlay_closed)


func _on_pause_overlay_closed() -> void:
	_pause_overlay = null


func _on_pause_to_main_menu() -> void:
	# Reload the main scene — main.gd re-enters _start_main_menu().
	get_tree().reload_current_scene()


# Open the StudioRoomV3 fullscreen overlay. Invoked from the HUD "Studio"
# button. Idempotent: a repeat call closes the overlay (toggle semantics).
func _open_studio_room_v3() -> void:
	if _studio_room_v3_overlay != null and is_instance_valid(_studio_room_v3_overlay):
		# Toggle: already open → close.
		_close_studio_room_v3()
		return
	_studio_room_v3_overlay = StudioRoomV3.new()
	add_child(_studio_room_v3_overlay)
	_studio_room_v3_overlay.dismissed.connect(_on_studio_room_v3_dismissed)
	_studio_room_v3_overlay.employee_clicked.connect(_on_studio_employee_clicked)


func _close_studio_room_v3() -> void:
	if _studio_room_v3_overlay != null and is_instance_valid(_studio_room_v3_overlay):
		_studio_room_v3_overlay.queue_free()
	_studio_room_v3_overlay = null


func _on_studio_room_v3_dismissed() -> void:
	_studio_room_v3_overlay = null


func _on_prologue_panel_gui_input(event: InputEvent) -> void:
	if not _can_skip_prologue_typewriter():
		return
	if event is InputEventMouseButton and event.pressed:
		var mb_event: InputEventMouseButton = event
		if mb_event.button_index == MOUSE_BUTTON_LEFT:
			_skip_prologue_typewriter()
			get_viewport().set_input_as_handled()


# Typewriter reveal inside the finale prompt label (P37-B2).
# Called by NotificationInjector.inject_with_typewriter via the "phase_ui"
# group. Uses Label.visible_characters so the layout doesn't shift mid-fill.
# Cancels any in-flight tween so consecutive beats don't stack typers.
func finale_typewriter_to_prompt(text: String, speed: float) -> void:
	if _finale_prompt_label == null or not is_instance_valid(_finale_prompt_label):
		return
	if _finale_typewriter_tween != null and _finale_typewriter_tween.is_valid():
		_finale_typewriter_tween.kill()
	_finale_typewriter_full_text = text
	_finale_prompt_label.text = text
	_finale_prompt_label.visible_characters = 0
	var total_chars: int = text.length()
	if total_chars <= 0:
		_finale_prompt_label.visible_characters = -1
		return
	var duration: float = max(0.01, float(total_chars) * speed)
	_finale_typewriter_tween = create_tween()
	_finale_typewriter_tween.tween_property(_finale_prompt_label, "visible_characters", total_chars, duration)


# B3 — Recap-on-load bridge. Detects the case where the player F5'd straight
# into a save that was already mid-finale. Returns false if the player walked
# into the finale during this session (i.e. saw it built up), true only when
# we entered _show_finale_mode from a freshly-loaded save.
func _is_loaded_into_finale() -> bool:
	if _finale_recap_shown:
		return false
	# Heuristic: the studio main UI was never shown in this session. After a
	# legitimate in-session finale entry, _show_setup_panel has run at least
	# once and _root_vbox.visible was true beforehand. After a load-into-finale,
	# _root_vbox has been hidden by _show_finale_mode from the very first
	# _refresh_modes call without ever being visible.
	# We approximate with _last_money == 0.0 sentinel — phase_0_ui sets
	# _last_money in _ready after _refresh_modes. If we get here from _ready
	# the money has just been seeded, but the player has had no chance to act.
	# Cheaper proxy: SaveManager triggered a load this session.
	if SaveManager == null:
		return false
	# session_loaded_save is set by main.gd when the menu's Continue path is
	# taken. Falls through to false if the field is absent (older saves /
	# fresh runs).
	if "session_loaded_save" in GameState:
		return bool(GameState.session_loaded_save)
	return false


# Single paper-card bridge before the maze. Fades over the dim overlay, plays
# one short narrator-tone line, then drops itself and resumes _show_finale_mode
# from where it paused.
func _show_finale_loadgame_recap() -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(520, 240)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Paper stylebox so it reads as a calm narrator interlude, not a finale modal.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK_FAINT
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = Spacing.R_MD
	sb.corner_radius_top_right = Spacing.R_MD
	sb.corner_radius_bottom_left = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.content_margin_left = Spacing.SPACE_5
	sb.content_margin_right = Spacing.SPACE_5
	sb.content_margin_top = Spacing.SPACE_5
	sb.content_margin_bottom = Spacing.SPACE_5
	card.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", Spacing.SPACE_4)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vb)
	var body := Label.new()
	body.text = "Ты стоял у финала.\nЭпохи прошли. Дай ей закончиться."
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_theme_color_override("font_color", Colors.INK)
	body.add_theme_font_size_override("font_size", Spacing.FS_H3)
	vb.add_child(body)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(btn_row)
	var continue_btn := Button.new()
	continue_btn.text = "Дальше"
	continue_btn.focus_mode = Control.FOCUS_NONE
	continue_btn.custom_minimum_size = Vector2(180, 0)
	btn_row.add_child(continue_btn)
	# Host in the finale wrap so it inherits the centred layout + dim backdrop.
	_finale_panel_wrap.visible = true
	_finale_panel_card.visible = false  # show the bridge instead of the maze card
	_finale_panel_wrap.add_child(card)
	card.modulate.a = 0.0
	var tw_in: Tween = create_tween()
	tw_in.tween_property(card, "modulate:a", 1.0, Spacing.MOTION_SLOW)
	continue_btn.pressed.connect(func():
		var tw_out: Tween = create_tween()
		tw_out.tween_property(card, "modulate:a", 0.0, Spacing.MOTION_BASE)
		tw_out.tween_callback(func():
			if is_instance_valid(card):
				_finale_panel_wrap.remove_child(card)
				card.queue_free()
			_finale_panel_card.visible = true
			# Resume the maze build now that the bridge has cleared.
			_finale_panel_card.modulate.a = 0.0
			var tw_card: Tween = create_tween()
			tw_card.tween_property(_finale_panel_card, "modulate:a", 1.0, Spacing.MOTION_SLOW)
			_rebuild_finale_options()))


func _rebuild_finale_options() -> void:
	var level: Dictionary = FinaleManager.current_level()
	if level.is_empty():
		return
	# Layout depends on finale_level:
	#   level 0   — stats screen "studio biography" (extended)
	#   level 1-2 — simple theatrical (vertical-stacked options)
	#   level 3   — denouement (single "Close game" option)
	# Fully rebuild _finale_panel content for the chosen layout. The title and
	# prompt labels from _build_layout are removed (queue_free of the whole panel).
	for child in _finale_panel.get_children():
		child.queue_free()
	# Stale label refs are no longer valid — recreated below.
	_finale_title_label = null
	_finale_prompt_label = null
	for child in _finale_options_list.get_children():
		child.queue_free()
	_finale_options_list = null
	var level_idx: int = int(level.get("level", 0))
	match level_idx:
		0: _render_finale_level_0_stats(level)
		3: _render_finale_level_3_outro(level)
		_: _render_finale_simple_layout(level)


# Shared helper — option button (vertical-stacked for the finale).
# Serif font is inherited from the theme automatically (build_finale).
# P37-B2 — visual hierarchy. The finale's maze levels offer pairs like
# accept/search and exit/stay. Marking the "real" choice (search / stay /
# really_exit / close) primary and the resignation (accept / exit) ghost
# stops the layout from reading as a fake choice where both buttons look
# equally inviting. Visual weight does not change gameplay effect — both
# choices still advance the maze, but the option that fits the player's
# spirit gets the loudest paint.
const _FINALE_GHOST_KEYS: Array[String] = ["accept", "exit"]


func _make_finale_option_button(opt: Dictionary) -> Button:
	var btn := Button.new()
	var key: String = String(opt.get("key", ""))
	btn.text = String(opt.get("label", key if key != "" else "?"))
	btn.theme_type_variation = "h3"
	btn.custom_minimum_size = Vector2(240, 0)
	btn.focus_mode = Control.FOCUS_NONE
	var is_ghost: bool = key in _FINALE_GHOST_KEYS
	_apply_finale_button_style(btn, is_ghost)
	btn.pressed.connect(_on_finale_choice_pressed.bind(key))
	return btn


# Two-tier styling for the maze button pairs.
#   primary (search / stay / really_exit / close) — filled paper-2 with a 2px
#     ink border + sticker shadow. Reads as the loudest option in the modal.
#   ghost   (accept / exit) — transparent with a 1px ink border. Still
#     clickable, still does the gameplay thing, but visually quieter.
func _apply_finale_button_style(btn: Button, is_ghost: bool) -> void:
	var branch: String = GameState.finale_branch
	var ink: Color = Colors.FIN_NEG_INK if branch == "negative" else Colors.FIN_INK
	var paper: Color = Colors.FIN_NEG_BG_2 if branch == "negative" else Colors.FIN_BG_2
	var accent: Color = Colors.FIN_NEG_ACCENT if branch == "negative" else Colors.FIN_ACCENT
	var sb_normal: StyleBoxFlat = StyleBoxFlat.new()
	if is_ghost:
		sb_normal.bg_color = Color(0, 0, 0, 0)
		sb_normal.border_width_left = 1
		sb_normal.border_width_right = 1
		sb_normal.border_width_top = 1
		sb_normal.border_width_bottom = 1
	else:
		sb_normal.bg_color = paper
		sb_normal.border_width_left = 2
		sb_normal.border_width_right = 2
		sb_normal.border_width_top = 2
		sb_normal.border_width_bottom = 2
		sb_normal.shadow_color = Color(ink.r, ink.g, ink.b, 0.18)
		sb_normal.shadow_size = 2
		sb_normal.shadow_offset = Vector2(0, 2)
	sb_normal.border_color = ink
	sb_normal.corner_radius_top_left = Spacing.R_MD
	sb_normal.corner_radius_top_right = Spacing.R_MD
	sb_normal.corner_radius_bottom_left = Spacing.R_MD
	sb_normal.corner_radius_bottom_right = Spacing.R_MD
	sb_normal.content_margin_left = Spacing.SPACE_4
	sb_normal.content_margin_right = Spacing.SPACE_4
	sb_normal.content_margin_top = Spacing.SPACE_3
	sb_normal.content_margin_bottom = Spacing.SPACE_3
	# Hover — lift the ghost to a faint paper fill so the player knows it's clickable.
	var sb_hover: StyleBoxFlat = sb_normal.duplicate() as StyleBoxFlat
	if is_ghost:
		sb_hover.bg_color = Color(paper.r, paper.g, paper.b, 0.35)
	else:
		sb_hover.border_color = accent
	var sb_pressed: StyleBoxFlat = sb_normal.duplicate() as StyleBoxFlat
	sb_pressed.bg_color = Color(paper.r, paper.g, paper.b, 1.0)
	btn.add_theme_stylebox_override("normal", sb_normal)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_pressed)
	btn.add_theme_stylebox_override("focus", sb_normal)
	# Text colour — slightly muted for ghost so the contrast difference shows.
	if is_ghost:
		btn.add_theme_color_override("font_color", Color(ink.r, ink.g, ink.b, 0.7))
	else:
		btn.add_theme_color_override("font_color", ink)


# Divider for the finale card. 1px FIN_BG_3 / FIN_NEG_BG_3, selected by branch.
func _make_finale_divider() -> Control:
	var branch: String = GameState.finale_branch
	var line_color: Color = Colors.FIN_NEG_BG_3 if branch == "negative" else Colors.FIN_BG_3
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, Spacing.SPACE_3)
	var line := ColorRect.new()
	line.color = line_color
	line.custom_minimum_size = Vector2(0, 1)
	line.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	line.offset_top = float(Spacing.SPACE_2)
	line.offset_bottom = line.offset_top + 1.0
	wrap.add_child(line)
	return wrap


# Level 0 — "studio biography" stats screen.
#   END (title display)
#   prompt paragraph
#   ──────
#   STUDIO IN NUMBERS — 6 biography rows
#   ──────
#   ACHIEVEMENTS — 5 goals with ✓ / ·
#   ──────
#   outro prompt
#   [Exit] [Stay] (vertical stacked)
func _render_finale_level_0_stats(level: Dictionary) -> void:
	var branch: String = GameState.finale_branch
	# 1. Title.
	var title := Label.new()
	title.text = String(level.get("title", "Конец"))
	title.theme_type_variation = "h1"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(title)
	# 2. Prompt (level_data carries it).
	var prompt := Label.new()
	prompt.text = String(level.get("prompt", ""))
	prompt.theme_type_variation = "body"
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(prompt)
	# 3. Divider.
	_finale_panel.add_child(_make_finale_divider())
	# 4. "STUDIO IN NUMBERS" — biography.
	var stats_header := Label.new()
	stats_header.text = "СТУДИЯ В ЦИФРАХ"
	stats_header.theme_type_variation = "caps"
	stats_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(stats_header)
	var bio: Dictionary = _collect_studio_biography()
	var stats_grid := _make_finale_stats_grid(bio)
	_finale_panel.add_child(stats_grid)
	# 5. Divider.
	_finale_panel.add_child(_make_finale_divider())
	# 6. "ACHIEVEMENTS" — 5 goals with ✓ / ·.
	var ach_header := Label.new()
	ach_header.text = "ДОСТИЖЕНИЯ"
	ach_header.theme_type_variation = "caps"
	ach_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(ach_header)
	var ach_rows: Array[Control] = []
	for goal_id in EndgameManager.GOAL_IDS:
		var ach_row: Control = _make_finale_achievement_row(goal_id, branch)
		ach_row.modulate.a = 0.0  # sequenced reveal below
		_finale_panel.add_child(ach_row)
		ach_rows.append(ach_row)
	# Greed line — moral score summary at finale.
	var greed_lbl := Label.new()
	greed_lbl.theme_type_variation = "body"
	greed_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var greed_text: String = ""
	var greed: int = GameState.greed_score
	var threshold: int = MoralityTracker.TOTAL_NEGATIVE_THRESHOLD
	if branch == "negative":
		greed_text = "Жадность: %d / %d — порог пройден." % [greed, threshold]
	else:
		greed_text = "Жадность: %d / %d — совестливая партия." % [greed, threshold]
	greed_lbl.text = greed_text
	greed_lbl.modulate.a = 0.0
	_finale_panel.add_child(greed_lbl)
	# 7. Divider.
	_finale_panel.add_child(_make_finale_divider())
	# 8. Options — vertical-stacked.
	var options_box := VBoxContainer.new()
	options_box.alignment = BoxContainer.ALIGNMENT_CENTER
	options_box.add_theme_constant_override("separation", Spacing.SPACE_3)
	_finale_panel.add_child(options_box)
	_finale_options_list = options_box
	for opt in level.get("options", []):
		var btn_row := HBoxContainer.new()
		btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
		btn_row.add_child(_make_finale_option_button(opt))
		options_box.add_child(btn_row)
	# Sequenced reveal — fade achievements in one by one.
	# Negative branch: 0.5s stagger + flicker on the greed line.
	# Default: 0.3s per row.
	_animate_finale_level_0_reveal(ach_rows, greed_lbl, branch)


# Sequenced reveal for the level 0 stats screen.
# Default: 0.3s/row. Negative: 0.5s/row + greed_lbl flicker (0→1→0.7→1).
func _animate_finale_level_0_reveal(ach_rows: Array[Control], greed_lbl: Label, branch: String) -> void:
	var step: float = 0.5 if branch == "negative" else 0.3
	var start_offset: float = Spacing.MOTION_SLOW
	for i in ach_rows.size():
		var row: Control = ach_rows[i]
		var delay: float = start_offset + float(i) * step
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(row, "modulate:a", 1.0, Spacing.MOTION_BASE)
	# Greed line — after the last achievement row.
	var greed_delay: float = start_offset + float(ach_rows.size()) * step
	var tw_greed := create_tween()
	tw_greed.tween_interval(greed_delay)
	if branch == "negative":
		# Negative: flicker 0 → 1 → 0.7 → 1.
		tw_greed.tween_property(greed_lbl, "modulate:a", 1.0, Spacing.MOTION_BASE)
		tw_greed.tween_property(greed_lbl, "modulate:a", 0.7, Spacing.MOTION_BASE * 0.4)
		tw_greed.tween_property(greed_lbl, "modulate:a", 1.0, Spacing.MOTION_BASE * 0.4)
	else:
		tw_greed.tween_property(greed_lbl, "modulate:a", 1.0, Spacing.MOTION_BASE)


# Biography stats — Dictionary with 6 fields.
func _collect_studio_biography() -> Dictionary:
	var years_active: int = max(0, int((TimeManager.current_week - 1) / TimeManager.WEEKS_PER_YEAR))
	var releases: int = GameState.released_games.size()
	# "Ever employed" = current team + every recorded employee_left.
	var ever_employed: int = GameState.team.size()
	for entry in GameState.event_log:
		if String(entry.get("type", "")) == "employee_left":
			ever_employed += 1
	# Best rating across all releases.
	var best_rating: int = 0
	var total_revenue: float = 0.0
	for rg in GameState.released_games:
		if rg.rating > best_rating:
			best_rating = rg.rating
		total_revenue += rg.revenue
	# Flagship franchise — highest weight (with parts as tiebreaker).
	var top_franchise_name: String = ""
	var top_franchise_parts: int = 0
	var top_weight: float = -1.0
	for id in GameState.franchises.keys():
		var record: Dictionary = GameState.franchises[id]
		var w: float = FranchiseManager.compute_weight(String(id))
		if w > top_weight:
			top_weight = w
			top_franchise_name = String(record.get("name", id))
			top_franchise_parts = int(record.get("release_count", 0))
	return {
		"years_active": years_active,
		"releases": releases,
		"ever_employed": ever_employed,
		"best_rating": best_rating,
		"total_revenue": total_revenue,
		"top_franchise_name": top_franchise_name,
		"top_franchise_parts": top_franchise_parts,
	}


func _make_finale_stats_grid(bio: Dictionary) -> Control:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", Spacing.SPACE_4)
	grid.add_theme_constant_override("v_separation", Spacing.SPACE_1)
	var rows: Array = [
		["Лет работы:", str(int(bio.get("years_active", 0)))],
		["Релизов:", str(int(bio.get("releases", 0)))],
		["Сотрудников через:", str(int(bio.get("ever_employed", 0)))],
		["Лучшая оценка:", str(int(bio.get("best_rating", 0)))],
		["Всего заработано:", "$ %s" % _format_money(float(bio.get("total_revenue", 0.0)))],
	]
	var fr_name: String = String(bio.get("top_franchise_name", ""))
	if not fr_name.is_empty():
		rows.append(["Главная франшиза:", "«%s» (%d част.)" % [fr_name, int(bio.get("top_franchise_parts", 0))]])
	else:
		rows.append(["Главная франшиза:", "—"])
	for r in rows:
		var key_lbl := Label.new()
		key_lbl.text = String(r[0])
		key_lbl.theme_type_variation = "body"
		key_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(key_lbl)
		var val_lbl := Label.new()
		val_lbl.text = String(r[1])
		val_lbl.theme_type_variation = "body"
		grid.add_child(val_lbl)
	# Обёртка через HBox для центрирования.
	var wrap := HBoxContainer.new()
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_child(grid)
	return wrap


# Достижение-row для финального level 0 — ✓ Зал славы / · Знамение эпохи —
# не достигнуто. Использует короткие имена из _endgame_goal_short_label.
func _make_finale_achievement_row(goal_id: String, branch: String) -> Control:
	var completed: bool = bool(GameState.endgame_goals.get(goal_id, false))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	# Marker — ✓ или ·.
	var marker := Label.new()
	marker.text = "✓" if completed else "·"
	marker.theme_type_variation = "h3"
	if completed:
		marker.add_theme_color_override(
			"font_color",
			Colors.FIN_NEG_ACCENT if branch == "negative" else Colors.FIN_ACCENT,
		)
	else:
		marker.add_theme_color_override(
			"font_color",
			Colors.FIN_NEG_INK_2 if branch == "negative" else Colors.FIN_INK_2,
		)
	row.add_child(marker)
	var lbl := Label.new()
	var label_text: String = _endgame_goal_short_label(goal_id)
	if not completed:
		label_text = "%s — не достигнуто" % label_text.split(" — ")[0]
	lbl.text = label_text
	lbl.theme_type_variation = "body"
	if completed:
		lbl.add_theme_color_override(
			"font_color",
			Colors.FIN_NEG_ACCENT if branch == "negative" else Colors.FIN_ACCENT,
		)
	else:
		lbl.add_theme_color_override(
			"font_color",
			Colors.FIN_NEG_INK_2 if branch == "negative" else Colors.FIN_INK_2,
		)
	row.add_child(lbl)
	return row


# Level 1-2 — простой театральный layout. Title + prompt + vertical-stacked options.
func _render_finale_simple_layout(level: Dictionary) -> void:
	# P38-A: levels 1 and 2 of the legacy maze used to render a paired button
	# choice ("Попробовать выйти ещё раз / Оглядеться" and "Принять, что финал
	# такой / Искать настоящий финал"). Both beats now run as voice-driven
	# scenes: the title is shown, the prompt prints character-by-character via
	# the P37-B typewriter, an entry narrator beat plays via _apply_layer_entry_hooks,
	# and the card autocloses after ~4.5 s. From that point the player drives
	# the legacy maze through actions, not button clicks — see _process for the
	# idle branch, _unhandled_input for the studio-click branch, and
	# _notification for the window-close branch.
	var title := Label.new()
	title.text = String(level.get("title", "?"))
	title.theme_type_variation = "h2"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(title)
	_finale_title_label = title
	# Spacer.
	var spacer1 := Control.new()
	spacer1.custom_minimum_size = Vector2(0, Spacing.SPACE_3)
	_finale_panel.add_child(spacer1)
	# Prompt — rendered through the P37-B typewriter so the line lands as a
	# narrator beat, not as a static modal text. The label is mounted empty;
	# finale_typewriter_to_prompt fills it.
	var prompt := Label.new()
	prompt.theme_type_variation = "body"
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(prompt)
	_finale_prompt_label = prompt
	# Trailing spacer keeps the card from snapping to a single line of text.
	var spacer2 := Control.new()
	spacer2.custom_minimum_size = Vector2(0, Spacing.SPACE_5)
	_finale_panel.add_child(spacer2)
	# Options list is intentionally empty — choices are now expressed through
	# player actions, not button clicks. Kept as a member for downstream
	# code that expects the reference to exist (queue_free path in
	# _rebuild_finale_options).
	var options_box := VBoxContainer.new()
	options_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_finale_panel.add_child(options_box)
	_finale_options_list = options_box
	# Wire the diegetic mode for this level and start the typewriter+autoclose
	# choreography. _enter_finale_diegetic_mode handles its own guards (level
	# data sanity, headless-safe Narrator/Injector lookup).
	_enter_finale_diegetic_mode(level)


# P38-A: drives the level 1 / level 2 diegetic beats. Sets up the action
# routing tables, kicks off the typewriter through NotificationInjector
# (the same channel the rest of the finale uses) and schedules the modal
# autoclose ~4.5 s after the typewriter completes. The narrator's voice
# entry beat is fired by FinaleManager._apply_layer_entry_hooks on layer
# change — we do NOT duplicate it here.
func _enter_finale_diegetic_mode(level: Dictionary) -> void:
	var level_idx: int = int(level.get("level", -1))
	# Routing table: which legacy option_key each player action maps to.
	# level 1 "Странное чувство" — close window -> really_exit, click / idle
	#   -> look_around (the team "ждала вас" — looking around is the same as
	#   acknowledging them).
	# level 2 "Игра знает, что это лабиринт" — close window -> search (still
	#   looking for the "real" finale), idle -> accept (the player sat with
	#   it and let it land).
	match level_idx:
		1:
			_finale_diegetic_exit_key = "really_exit"
			_finale_diegetic_idle_key = "look_around"
		2:
			_finale_diegetic_exit_key = "search"
			_finale_diegetic_idle_key = "accept"
		_:
			# Unknown level — stay in the legacy modal form. Defensive guard.
			return
	_finale_diegetic_active = true
	_finale_diegetic_level = level_idx
	_finale_diegetic_elapsed = 0.0
	# Reset the idle timer baseline — choose_ending's TRANQUILITY trigger reads
	# the same counter, so we shouldn't immediately fire it on entry just
	# because the player was reading the previous beat.
	GameState.finale_idle_seconds = 0.0
	# Print the prompt through the same typewriter path the rest of the
	# finale uses (P37-B). Headless / pre-finale tests fall through to a
	# narrator toast inside inject_with_typewriter.
	var prompt_text: String = String(level.get("prompt", ""))
	if NotificationInjector != null and NotificationInjector.has_method("inject_with_typewriter"):
		NotificationInjector.inject_with_typewriter(prompt_text, "", 0.035)
	elif _finale_prompt_label != null:
		_finale_prompt_label.text = prompt_text
	# Autoclose: typewriter duration (~35 ms / char) plus the autoclose tail.
	# Fades the finale card so the studio reads through the dim overlay —
	# from that frame on the player drives the maze through actions.
	var char_count: int = prompt_text.length()
	var typewriter_duration: float = max(0.5, float(char_count) * 0.035)
	var delay: float = typewriter_duration + _FINALE_DIEGETIC_AUTOCLOSE_SEC
	if _finale_diegetic_autoclose_tween != null and _finale_diegetic_autoclose_tween.is_valid():
		_finale_diegetic_autoclose_tween.kill()
	_finale_diegetic_autoclose_tween = create_tween()
	_finale_diegetic_autoclose_tween.tween_interval(delay)
	_finale_diegetic_autoclose_tween.tween_property(_finale_panel_card, "modulate:a", 0.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	_finale_diegetic_autoclose_tween.tween_callback(_on_finale_diegetic_autoclose_done)


# After the autoclose fade the card becomes click-through. The dim overlay
# stays — the studio is still framed by the finale theatre — and the player
# is now expected to act (close window / click studio / wait).
func _on_finale_diegetic_autoclose_done() -> void:
	if _finale_panel_card != null:
		_finale_panel_card.visible = false


# Advances the legacy maze on a player action. option_key matches one of the
# keys defined in FinaleManager._level_data for the current level. The dim
# overlay is left visible — _refresh_modes will rebuild it for the next beat
# or hide it on _show_setup_panel.
func _finale_diegetic_progress(option_key: String) -> void:
	if not _finale_diegetic_active:
		return
	# Defensive — abort if the legacy level has already advanced through some
	# other path (debug overlay, headless test) while we were waiting.
	if GameState.finale_level != _finale_diegetic_level:
		_finale_diegetic_clear()
		return
	# Restore the card visibility before the next render so _rebuild_finale_options
	# paints into a card the player can actually see.
	if _finale_panel_card != null:
		_finale_panel_card.visible = true
		_finale_panel_card.modulate.a = 1.0
	_finale_diegetic_clear()
	_on_finale_choice_pressed(option_key)


# Tears down the diegetic state without progressing the maze. Used when the
# finale exits (refresh_modes saw a non-finale state) or when an out-of-band
# progression already moved the legacy level.
func _finale_diegetic_clear() -> void:
	if _finale_diegetic_autoclose_tween != null and _finale_diegetic_autoclose_tween.is_valid():
		_finale_diegetic_autoclose_tween.kill()
	_finale_diegetic_autoclose_tween = null
	_finale_diegetic_active = false
	_finale_diegetic_level = -1
	_finale_diegetic_elapsed = 0.0
	_finale_diegetic_idle_key = ""
	_finale_diegetic_exit_key = ""


# Level 3 — развязка. Title + prompt + outro stats + одна кнопка.
func _render_finale_level_3_outro(level: Dictionary) -> void:
	var title := Label.new()
	title.text = String(level.get("title", "?"))
	title.theme_type_variation = "h2"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(title)
	var spacer1 := Control.new()
	spacer1.custom_minimum_size = Vector2(0, Spacing.SPACE_3)
	_finale_panel.add_child(spacer1)
	var prompt := Label.new()
	prompt.text = String(level.get("prompt", ""))
	prompt.theme_type_variation = "body"
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(prompt)
	_finale_panel.add_child(_make_finale_divider())
	# Outro stats — 1-2 финальные строки.
	var bio: Dictionary = _collect_studio_biography()
	var outro_lbl := Label.new()
	outro_lbl.text = "Закончена партия за %d лет." % int(bio.get("years_active", 0))
	outro_lbl.theme_type_variation = "body"
	outro_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(outro_lbl)
	var outro2 := Label.new()
	outro2.text = "%d релизов, $ %s дохода." % [
		int(bio.get("releases", 0)),
		_format_money(float(bio.get("total_revenue", 0.0))),
	]
	outro2.theme_type_variation = "body"
	outro2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(outro2)
	# Spacer.
	var spacer2 := Control.new()
	spacer2.custom_minimum_size = Vector2(0, Spacing.SPACE_5)
	_finale_panel.add_child(spacer2)
	# Опция «Закрыть игру» — vertical.
	var options_box := VBoxContainer.new()
	options_box.alignment = BoxContainer.ALIGNMENT_CENTER
	options_box.add_theme_constant_override("separation", Spacing.SPACE_3)
	_finale_panel.add_child(options_box)
	_finale_options_list = options_box
	for opt in level.get("options", []):
		var btn_row := HBoxContainer.new()
		btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
		btn_row.add_child(_make_finale_option_button(opt))
		options_box.add_child(btn_row)


# Ack-card replaces the clicked button + 1.6s pause before the next scene.
# Signature passes the Button via bind so we know which one to transform.
func _on_prologue_choice_pressed(btn: Button, option_key: String) -> void:
	# Guard: re-clicks during the ack pause or summary must be ignored.
	if _prologue_busy or _prologue_in_summary:
		return
	if btn == null or not is_instance_valid(btn):
		return
	# Capture scene_id BEFORE PrologueManager.choose — it advances the index.
	var scene: Dictionary = PrologueManager.current_scene()
	if scene.is_empty():
		return
	var scene_id: String = String(scene.get("id", ""))
	_prologue_busy = true
	# Disable all buttons immediately (no second pick).
	for child in _prologue_options_list.get_children():
		if child is Button:
			(child as Button).disabled = true
	# Transform the clicked button into the ack card; hide the others.
	_transform_button_to_ack(btn, scene_id, option_key)
	# After 1.6s — call choose(). Emissions of prologue_scene_progressed /
	# prologue_completed are wired to _on_prologue_scene_progressed /
	# _on_prologue_completed, which drive the transition.
	get_tree().create_timer(1.6).timeout.connect(func():
		PrologueManager.choose(option_key))


# Two-sided animation:
#  1) Other buttons — fade-out modulate.a 1→0 and collapse custom_minimum_size.y → 0.
#  2) The clicked one — fade out the text content, swap to ack, fade back in.
# We deliberately avoid queue_free so the layout doesn't jump — fade modulate
# + custom_minimum_size = 0 (Godot 4 VBox with mouse_filter=IGNORE keeps invisible
# children in layout but at 0 height).
func _transform_button_to_ack(clicked_btn: Button, scene_id: String, option_key: String) -> void:
	# Step 1: collapse the non-selected buttons.
	for child in _prologue_options_list.get_children():
		if child == clicked_btn:
			continue
		if child is Button:
			var other_btn: Button = child as Button
			# Save current height → animate to 0.
			var initial_h: float = other_btn.size.y
			var tw_other: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			tw_other.tween_property(other_btn, "modulate:a", 0.0, Spacing.MOTION_BASE)
			tw_other.tween_property(other_btn, "custom_minimum_size:y", 0.0, Spacing.MOTION_BASE)
			# When done — hide to release mouse capture.
			tw_other.chain().tween_callback(func():
				if is_instance_valid(other_btn):
					other_btn.visible = false)
			# Kept for debugging.
			other_btn.set_meta("p6_initial_h", initial_h)
	# Step 2: transform the clicked button into the ack card.
	# Text fades out → swap content (Button label → VBox with ack) → fade in.
	var ack_data: Dictionary = _prologue_ack_data(scene_id, option_key)
	# Phase A — button text disappears.
	var tw_fade_out: Tween = create_tween()
	tw_fade_out.tween_property(clicked_btn, "modulate:a", 0.0, Spacing.MOTION_BASE * 0.5)
	tw_fade_out.tween_callback(func():
		_swap_button_to_ack_content(clicked_btn, ack_data))
	# Phase B — ack card fades back from alpha=0 to 1.
	tw_fade_out.tween_property(clicked_btn, "modulate:a", 1.0, Spacing.MOTION_BASE * 0.5)


# Replaces Button content with an ack VBox and switches its stylebox to "card".
# Button is convenient — exactly the same layout rect, no glitch on re-add.
func _swap_button_to_ack_content(btn: Button, ack_data: Dictionary) -> void:
	if not is_instance_valid(btn):
		return
	# Clear button text — visually it stops being a button.
	btn.text = ""
	btn.disabled = true
	# Minimum height so the ack doesn't collapse under its content on the
	# first frame; real height grows once the VBox lays out echo+main+sub rows.
	btn.custom_minimum_size = Vector2(0, 72)
	# Attach the ack-card stylebox (paper-3/PRO_BG_3 bg + 2px border).
	var ack_sb: StyleBoxFlat = _make_prologue_ack_stylebox()
	btn.add_theme_stylebox_override("normal", ack_sb)
	btn.add_theme_stylebox_override("hover", ack_sb)
	btn.add_theme_stylebox_override("pressed", ack_sb)
	btn.add_theme_stylebox_override("disabled", ack_sb)
	btn.add_theme_stylebox_override("focus", ack_sb)
	# Add the VBox content as a child of the button. Button has icon_alignment
	# and expand, but a separate Control is cleaner. A MarginContainer gives
	# us padding, with the VBox inside.
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", Spacing.SPACE_4)
	pad.add_theme_constant_override("margin_right", Spacing.SPACE_4)
	pad.add_theme_constant_override("margin_top", Spacing.SPACE_3)
	pad.add_theme_constant_override("margin_bottom", Spacing.SPACE_3)
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vbox)
	# Echo caption.
	var echo_label := Label.new()
	echo_label.theme_type_variation = "small"
	echo_label.text = "ЭХО"
	echo_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(echo_label)
	# Main row (dot icon + text).
	var main_row := HBoxContainer.new()
	main_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	main_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(main_row)
	var dot := ColorRect.new()
	dot.color = ack_data.get("dot_color", Colors.PRO_INK_2)
	dot.custom_minimum_size = Vector2(12, 12)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	main_row.add_child(dot)
	var main_label := Label.new()
	main_label.theme_type_variation = "h3"
	main_label.text = String(ack_data.get("main", "—"))
	main_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_row.add_child(main_label)
	# Sub-line (if any).
	var sub_text: String = String(ack_data.get("sub", ""))
	if sub_text != "":
		var sub_label := Label.new()
		sub_label.theme_type_variation = "small"
		sub_label.text = sub_text
		sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(sub_label)


# Stylebox for the ack card inside a Button (replaces the button stylebox).
# Same parameters as the paper-card in the prologue theme, but with a small
# sticker shadow — this is inline in the button, not a standalone card.
func _make_prologue_ack_stylebox() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PRO_BG_2
	sb.border_color = Colors.PRO_INK_2
	sb.border_width_left = Spacing.BORDER_W
	sb.border_width_right = Spacing.BORDER_W
	sb.border_width_top = Spacing.BORDER_W
	sb.border_width_bottom = Spacing.BORDER_W
	sb.corner_radius_top_left = Spacing.R_LG
	sb.corner_radius_top_right = Spacing.R_LG
	sb.corner_radius_bottom_left = Spacing.R_LG
	sb.corner_radius_bottom_right = Spacing.R_LG
	# Light sticker shadow — the card "lies on the page".
	sb.shadow_color = Colors.PRO_BG
	sb.shadow_size = 2
	sb.shadow_offset = Spacing.SHADOW_OFFSET_SM
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = Spacing.SPACE_3
	sb.content_margin_bottom = Spacing.SPACE_3
	return sb


# Hardcoded 12-row table of ack cards. Returns {main, sub, dot_color}.
# Falls back to a neutral "choice made" if a match isn't found — defensive
# against any future option-key changes.
func _prologue_ack_data(scene_id: String, option_key: String) -> Dictionary:
	var key: String = "%s/%s" % [scene_id, option_key]
	match key:
		"morning/observe": return {"main": "Промолчал и наблюдаешь.", "sub": "Команда тебя пока не знает.", "dot_color": Colors.PRO_INK_2}
		"morning/introduce": return {"main": "Представился оживлённо.", "sub": "Команда заметила тебя.", "dot_color": Colors.PRO_ACCENT}
		"morning/exit_thoughts": return {"main": "Думаешь, как уйти.", "sub": "Сегодня — первый день.", "dot_color": Colors.MAGENTA_TINT.lerp(Colors.PRO_BG, 0.4)}
		"idea/push": return {"main": "Жадность +3", "sub": "Команда насторожена — это они почувствуют потом.", "dot_color": Colors.MAGENTA}
		"idea/soft": return {"main": "Команда: мораль +5", "sub": "Это вспомнится когда будешь набирать своих.", "dot_color": Colors.LIME}
		"idea/silent": return {"main": "Промолчал на летучке.", "sub": "Идея растворилась.", "dot_color": Colors.PRO_INK_2}
		"witness/help": return {"main": "Помог коллеге.", "sub": "Безвозмездно — но запомнится.", "dot_color": Colors.PRO_ACCENT}
		"witness/deliver": return {"main": "Довёл задачу молча.", "sub": "", "dot_color": Colors.PRO_INK_2}
		"witness/cut_corners": return {"main": "Жадность +5", "sub": "Никто не заметил. Пока.", "dot_color": Colors.MAGENTA}
		"departure/clean": return {"main": "Репутация +5", "sub": "Уйти красиво — стартуешь с чистым именем.", "dot_color": Colors.LIME}
		"departure/argue": return {"main": "Хлопнул дверью.", "sub": "Никто за тобой не вышел.", "dot_color": Colors.PRO_INK_2}
		"departure/with_prototype": return {"main": "Жадность +10, репутация −5", "sub": "Ты унёс чужое. Это начало другой истории.", "dot_color": Colors.MAGENTA}
	return {"main": "Выбор сделан.", "sub": "", "dot_color": Colors.PRO_INK_2}


# Scene title for the recap summary. Mirrors prologue_manager._scene_data
# without touching the private static. If scene ids are renamed, update here.
func _prologue_scene_title(scene_id: String) -> String:
	match scene_id:
		"morning": return "Утро у Ловчего"
		"idea": return "Идея"
		"witness": return "Свидетель"
		"departure": return "Уход"
	return scene_id


func _on_finale_choice_pressed(option_key: String) -> void:
	# Capture the level BEFORE choose — it will increment.
	var level_before: int = GameState.finale_level
	if FinaleManager.choose(option_key):
		_refresh_modes()
		# At level 3 "Close game" really exits the process.
		# Headless tests call FinaleManager.choose directly and skip the UI;
		# this branch is purely UI-side.
		if level_before == FinaleManager.FINALE_LEVELS - 1 and option_key == "close":
			# Small pause so the _finale_completed signal can finish processing.
			get_tree().create_timer(0.4).timeout.connect(func():
				get_tree().quit())


# Fade-out + swap + fade-in between prologue scenes.
# _prologue_busy=true was set by _on_prologue_choice_pressed; the ack card
# has stood for 1.6s; PrologueManager.choose() has advanced the index.
# Current content (title/prompt/ack buttons) goes to alpha=0, then swap, then
# the new scene fades in + typewriter (via _animate_prologue_scene(true)).
func _on_prologue_scene_progressed(_scene: Dictionary) -> void:
	# Fade out the panel content (title/prompt/options), NOT the whole
	# _prologue_panel_card — the card wrapper stays visible.
	var tw_out: Tween = create_tween()
	tw_out.tween_property(_prologue_panel, "modulate:a", 0.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw_out.tween_callback(func():
		# Swap: new content + reset panel modulate.a = 0 (visible_characters=0 set inside _animate_prologue_scene).
		_prologue_panel.modulate.a = 0.0
		_animate_prologue_scene(true))
	tw_out.tween_property(_prologue_panel, "modulate:a", 1.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw_out.tween_callback(func():
		_prologue_busy = false)  # drop the guard once the new scene is visible


# Instead of an instant `_refresh_modes()` we show a summary scene: recap of
# all 4 choices + greed total + "Begin →" button. Same card wrapper —
# _prologue_panel content swaps.
func _on_prologue_completed(choices: Dictionary) -> void:
	_log("=== ПРОЛОГ ЗАВЕРШЁН ===")
	_log("Выборы: %s" % str(choices))
	# Fade out the current scene (the 4th ack card), then show the summary.
	_prologue_in_summary = true
	var tw_out: Tween = create_tween()
	tw_out.tween_property(_prologue_panel, "modulate:a", 0.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw_out.tween_callback(func():
		_prologue_panel.modulate.a = 0.0
		_show_prologue_summary(choices))
	tw_out.tween_property(_prologue_panel, "modulate:a", 1.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)


# Renders the recap inside _prologue_panel using the same container.
# Layout:
#   PROLOGUE COMPLETED (caps)
#   Four decisions behind you. (body)
#   ──────
#   ● Morning at the boss's    (recap row 1 — main ack)
#   ● Idea                     (recap row 2)
#   ● Witness                  (recap row 3)
#   ● Departure                (recap row 4)
#   ──────
#   Echo into the main game:
#     Greed N / 50
#     Starting reputation: ... (if departure choice ≠ argue)
#     Team morale: ... (if idea choice ≠ silent)
#                                          [ Begin → ]
func _show_prologue_summary(choices: Dictionary) -> void:
	# Clear panel.
	for child in _prologue_panel.get_children():
		child.queue_free()
	# After queue_free of all children the three member Labels become zombie
	# references (title/prompt/options_list lived inside panel). Null them out
	# so any future read hits a clean null check rather than a freed-pointer
	# use-after-free.
	_prologue_title_label = null
	_prologue_prompt_label = null
	_prologue_options_list = null
	# Header "PROLOGUE COMPLETED" (caps).
	var title := Label.new()
	title.theme_type_variation = "caps"
	title.text = "ПРОЛОГ ЗАВЕРШЁН"
	_prologue_panel.add_child(title)
	# Intro paragraph.
	var intro := Label.new()
	intro.theme_type_variation = "body"
	intro.text = "Четыре решения позади."
	_prologue_panel.add_child(intro)
	# Divider 1.
	_prologue_panel.add_child(_make_prologue_divider())
	# Recap of 4 scenes.
	var recap_vbox := VBoxContainer.new()
	recap_vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	_prologue_panel.add_child(recap_vbox)
	for scene_id in PrologueManager.SCENE_IDS:
		var option_key: String = String(choices.get(scene_id, ""))
		if option_key == "":
			continue
		var ack: Dictionary = _prologue_ack_data(scene_id, option_key)
		recap_vbox.add_child(_make_prologue_recap_row(
			_prologue_scene_title(scene_id),
			String(ack.get("main", "—")),
			ack.get("dot_color", Colors.PRO_INK_2)))
	# Divider 2.
	_prologue_panel.add_child(_make_prologue_divider())
	# Summary block.
	var summary_vbox := VBoxContainer.new()
	summary_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	_prologue_panel.add_child(summary_vbox)
	var summary_header := Label.new()
	summary_header.theme_type_variation = "small"
	summary_header.text = "Эхо в основную игру:"
	summary_vbox.add_child(summary_header)
	# Greed line — всегда. С цветом по диапазону и хинтом.
	var greed_score: int = GameState.greed_score
	var greed_color: Color = Colors.PRO_INK
	var greed_hint: String = ""
	if greed_score >= MoralityTracker.TOTAL_NEGATIVE_THRESHOLD:
		greed_color = Colors.MAGENTA
		greed_hint = "  (порог пройден — финал изменится)"
	elif greed_score >= 25:
		greed_color = Colors.PRO_ACCENT
		greed_hint = "  (скользкая дорожка)"
	var greed_line := Label.new()
	greed_line.theme_type_variation = "body"
	greed_line.text = "  Жадность %d / %d%s" % [greed_score, MoralityTracker.TOTAL_NEGATIVE_THRESHOLD, greed_hint]
	greed_line.add_theme_color_override("font_color", greed_color)
	summary_vbox.add_child(greed_line)
	# Reputation line — only when departure choice ≠ argue.
	var dep_choice: String = String(choices.get("departure", ""))
	if dep_choice == "clean":
		var rep_line := Label.new()
		rep_line.theme_type_variation = "body"
		rep_line.text = "  Стартовая репутация: %.0f (+%.0f за уход)" % [GameState.reputation, PrologueManager.ECHO_REPUTATION_DELTA_CLEAN]
		summary_vbox.add_child(rep_line)
	elif dep_choice == "with_prototype":
		var rep_line := Label.new()
		rep_line.theme_type_variation = "body"
		rep_line.text = "  Стартовая репутация: %.0f (%.0f за уход)" % [GameState.reputation, PrologueManager.ECHO_REPUTATION_DELTA_PROTOTYPE]
		summary_vbox.add_child(rep_line)
	# Morale line — only when idea choice ≠ silent.
	var idea_choice: String = String(choices.get("idea", ""))
	if idea_choice == "push":
		var morale_line := Label.new()
		morale_line.theme_type_variation = "body"
		morale_line.text = "  Мораль команды: %d (эффект на старте)" % PrologueManager.ECHO_MORALE_DELTA_PUSHY
		summary_vbox.add_child(morale_line)
	elif idea_choice == "soft":
		var morale_line := Label.new()
		morale_line.theme_type_variation = "body"
		morale_line.text = "  Мораль команды: +%d (эффект на старте)" % PrologueManager.ECHO_MORALE_DELTA_SOFT
		summary_vbox.add_child(morale_line)
	# Close button — aligned to the bottom-right.
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	_prologue_panel.add_child(btn_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(spacer)
	var start_btn := Button.new()
	start_btn.text = "  Начать →  "
	start_btn.theme_type_variation = "h3"
	start_btn.pressed.connect(_on_prologue_summary_close_pressed)
	btn_row.add_child(start_btn)


# Divider helper — horizontal PRO_INK_2 line, 1px tall, with padding.
func _make_prologue_divider() -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, Spacing.SPACE_3)
	var line := ColorRect.new()
	line.color = Colors.PRO_INK_2
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	line.offset_top = float(Spacing.SPACE_2)
	line.offset_bottom = line.offset_top + 1.0
	wrap.add_child(line)
	return wrap


# A single recap row — dot + scene title + main ack string.
func _make_prologue_recap_row(scene_title: String, ack_main: String, dot_color: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	var dot := ColorRect.new()
	dot.color = dot_color
	dot.custom_minimum_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var title_lbl := Label.new()
	title_lbl.theme_type_variation = "body"
	title_lbl.text = scene_title
	col.add_child(title_lbl)
	var sub_lbl := Label.new()
	sub_lbl.theme_type_variation = "small"
	sub_lbl.text = ack_main
	col.add_child(sub_lbl)
	return row


# "Begin →" button — fade out the summary, tween _bg_rect.color PRO_BG →
# PAPER, then _refresh_modes(). Bg fade lasts 0.8s (curtain rising).
func _on_prologue_summary_close_pressed() -> void:
	# Tween the prologue content — alpha 1→0 over MOTION_SLOW.
	var tw_content: Tween = create_tween()
	tw_content.tween_property(_prologue_panel, "modulate:a", 0.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	# Fade the card wrapper in sync with the bg over 0.8s — otherwise the
	# player sees ~0.4s of an empty card over a partially lit background
	# (bg tween 0.8s > MOTION_SLOW).
	var tw_card: Tween = create_tween()
	tw_card.tween_property(_prologue_panel_card, "modulate:a", 0.0, 0.8).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	# In parallel — bg fades from PRO_BG to PAPER over 0.8s (the curtain).
	var tw_bg: Tween = create_tween()
	tw_bg.tween_property(_bg_rect, "color", Colors.PAPER, 0.8).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	# On completion — refresh modes (theme + main UI swap).
	tw_bg.tween_callback(_finalize_prologue_to_main)


# Handler for the GameState.dev_skip_to_main_ui signal (--skip-prologue dev
# flag). Skips the recap scene + bg fade tween, jumping straight into the
# main UI.
func _on_dev_skip_to_main_ui() -> void:
	_prologue_in_summary = false
	_prologue_busy = false
	_bg_rect.color = Colors.PAPER
	# Dev skip implies the splash is "shown" too (so any re-entry into
	# prologue mode doesn't show it again).
	_prologue_splash_shown = true
	# After --skip-prologue we start at speed x0.5 — the player should see
	# time flowing immediately without having to press ▶.
	_saved_speed_idx = 1
	TimeManager.set_speed(SPEED_VALUES[1])
	_refresh_speed_buttons_state()
	_finalize_prologue_to_main()


# Finalisation after the summary fade. Calls `_refresh_modes()` and shows the
# onboarding toast (if not shown yet). Logic carried over from the original
# `_on_prologue_completed` without changes.
func _finalize_prologue_to_main() -> void:
	_prologue_in_summary = false
	_prologue_busy = false
	# Pop the modal pause pushed by _show_prologue_mode — otherwise the
	# main UI would start in pause.
	if _prologue_pause_pushed:
		TimeManager.pop_modal_pause()
		_prologue_pause_pushed = false
	_refresh_modes()
	# After the prologue, time runs at calm speed x0.5. Pause is never the
	# default for the main game — the player must see time moving on the
	# first frame.
	if TimeManager.weeks_per_second <= 0.0:
		_saved_speed_idx = 1
		TimeManager.set_speed(SPEED_VALUES[1])
		_refresh_speed_buttons_state()
	# Deferred pop-in of the greed chip. During the prologue _on_greed_changed
	# early-returned while _root_vbox.visible == false — now that the HUD is
	# visible, we drive the pop-in manually so the player sees the moment.
	if GameState.greed_score > 0:
		_on_greed_changed(GameState.greed_score, GameState.greed_score, "deferred_first_appearance")
	# "Press ▶ — time will start" was removed — time is already running at the
	# default ×0.5 speed (see block above). The old toast was a lie. Replaced
	# with an honest hint about the pause button.
	if not _onboarding_speed_shown:
		# Flip the flag even when we suppress, so the toast stays gone for the
		# rest of the session (e.g. tour skipped early — no late pop-in).
		_onboarding_speed_shown = true
		# Tour fires at +0.45s, toast at +0.6s — at trigger time `_active_tour`
		# is still null (the tour is spawned just below). Predict the overlap
		# via the persisted tutorial_seen flag: if the first-run tour is about
		# to appear, swallow the toast to keep the bubble alone on screen.
		var tour_will_start: bool = not SettingsManager.is_tutorial_seen()
		if not tour_will_start:
			get_tree().create_timer(0.6).timeout.connect(func():
				# Defensive re-check at fire time — covers the (unlikely) case
				# of the tour being launched from elsewhere during the delay.
				if _active_tour != null and is_instance_valid(_active_tour):
					return
				_show_toast("Время идёт ×0.5. ⏸ — пауза, если хочешь подумать.", "info"))
	# Weak Windows 1 — first-run onboarding tour. Soft overlay walks the player
	# through 4 key surfaces. Persisted via SettingsManager.tutorial_seen, so
	# repeat runs start straight into the studio.
	_maybe_start_onboarding_tour()


# Launches the first-run tour after the prologue if it has not been completed
# yet. Soft overlay: bubble + frame highlight, the game continues underneath.
# Targets are resolved at launch time — fallback rects keep the tour alive even
# when a control is hidden (e.g. release lives inside project_modal).
func _maybe_start_onboarding_tour() -> void:
	if SettingsManager.is_tutorial_seen():
		return
	# Small delay lets the room and HUD fade-in finish so the highlight frames
	# land on settled rects, not on PRESET_FULL_RECT-resolving 0x0 controls.
	get_tree().create_timer(0.45).timeout.connect(_start_onboarding_tour)


func _start_onboarding_tour() -> void:
	# Defensive double-check — the player may have toggled the setting from
	# the menu during the delay window.
	if SettingsManager.is_tutorial_seen():
		return
	var tour: CanvasLayer = OnboardingTourScript.new()
	add_child(tour)
	# Track the tour so the speed-hint toast can step aside while the bubble
	# walk is on screen. Cleared on tour_finished (covers both natural end
	# and early skip — see onboarding_tour.gd:_finish).
	_active_tour = tour
	tour.tour_finished.connect(_on_onboarding_tour_finished)
	# Early-era vocabulary (Заря): "игровой процесс" not "геймплей",
	# "выпуск/отзывы" not "релиз/ревью". Matches data/eras.json lexicon.
	var steps: Array = [
		{
			"target": _studio_panel_card,
			"fallback_anchor": "center",
			"title": "Студия",
			"text": "Здесь твоя команда и комната. Они взрослеют вместе с эпохой — мебель, плакаты и сами человечки меняются год за годом.",
		},
		{
			"target": _hud_new_project_btn,
			"fallback_anchor": "top",
			"title": "Подача проекта",
			"text": "Жанр, тема, консоль — и ползунки фокуса. Чем выше фокус на грани, тем сильнее она станет в игре.",
		},
		{
			"target": _studio_panel_card,
			"fallback_anchor": "center",
			"title": "Игровой процесс идёт",
			"text": "Когда проект запущен — стадии текут параллельно: замысел, код, арт, звук. По ходу прилетают события: одни помогают, другие мешают.",
		},
		{
			"target": _studio_panel_card,
			"fallback_anchor": "center",
			"title": "Выпуск",
			"text": "Когда игра готова — кликни по плакату в студии и выпусти её. Дальше — пресса, отзывы, продажи и веха в летописи студии.",
		},
	]
	tour.call("start", steps)


# Tour-side hook. Drops our reference so future toasts (none planned here, but
# kept defensive) and any code checking `_active_tour != null` see the tour as
# gone. Fires both on "Готово" and on "Пропустить тур" / ESC — see
# onboarding_tour.gd:_finish where tour_finished is emitted unconditionally.
func _on_onboarding_tour_finished() -> void:
	_active_tour = null


# Reactive HUD greed-chip update. Hidden while greed_score == 0; dot colour
# follows the band. Pulse + warning toast fire only on crossing the 25/50
# thresholds (`_greed_warned_25` / `_greed_warned_50`); between them the chip
# updates silently.
func _on_greed_changed(new_value: int, delta: int, _reason: String) -> void:
	if _hud_greed_chip == null or _hud_greed_label == null or _hud_greed_dot == null:
		return
	if new_value <= 0:
		_hud_greed_chip.visible = false
		return
	# Dot colour by band.
	var dot_color: Color = Colors.INK_FAINT  # 1-24
	if new_value >= MoralityTracker.TOTAL_NEGATIVE_THRESHOLD:
		dot_color = Colors.MAGENTA
	elif new_value >= 25:
		dot_color = Colors.MUSTARD  # 25-49 — yellow warning in main theme
	_hud_greed_dot.color = dot_color
	_hud_greed_label.text = "Жадн %d" % new_value
	# Guard the pop-in during the prologue. _root_vbox is hidden while in
	# prologue mode — the HUD chip is not visible, so the pop-in/pulse
	# would be lost. Data is already updated (label + dot colour); the
	# visual is deferred to _finalize_prologue_to_main, which retriggers
	# _on_greed_changed.
	if not _root_vbox.visible:
		return
	# First appearance (0 → 1+) — pop-in.
	var first_appearance: bool = not _hud_greed_chip.visible
	_hud_greed_chip.visible = true
	if first_appearance:
		_hud_greed_chip.modulate.a = 0.0
		_hud_greed_chip.scale = Vector2(0.94, 0.94)
		_hud_greed_chip.pivot_offset = _hud_greed_chip.size / 2.0
		var tw_in: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw_in.tween_property(_hud_greed_chip, "modulate:a", 1.0, Spacing.MOTION_BASE)
		tw_in.tween_property(_hud_greed_chip, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	# Threshold 25 — "slippery slope" warning.
	if delta > 0 and new_value >= 25 and not _greed_warned_25:
		_greed_warned_25 = true
		_pulse_chip(_hud_greed_chip, _hud_greed_label, float(delta), false)
		_show_toast("Жадность %d/%d — скользкая дорожка" % [new_value, MoralityTracker.TOTAL_NEGATIVE_THRESHOLD], "warning")
	# Threshold 50 — negative branch reached.
	if delta > 0 and new_value >= MoralityTracker.TOTAL_NEGATIVE_THRESHOLD and not _greed_warned_50:
		_greed_warned_50 = true
		_pulse_chip(_hud_greed_chip, _hud_greed_label, float(delta), false)
		_show_toast("Жадность %d/%d — финал теперь будет иным" % [new_value, MoralityTracker.TOTAL_NEGATIVE_THRESHOLD], "warning")


func _on_finale_triggered(branch: String) -> void:
	_log("=== МЕТА-ФИНАЛ === ветка: %s (greed_score=%d)" % [branch, GameState.greed_score])
	_refresh_modes()


func _on_finale_completed(branch: String) -> void:
	_log("=== ФИНАЛ ЗАВЕРШЁН ===")
	_log("Ветка: %s. Greed score: %d. Партия завершена." % [branch, GameState.greed_score])
	_refresh_modes()


# Ending chosen: load the matching scene from scenes/finale/endings/<name>.tscn.
# Names come from FinaleStateConst.ENDING_NAMES. If the scene file does not
# exist, we log and leave the UI as is — this is fine while ending scenes
# are still in flight.
func _p21_on_finale_ending_chosen(ending: int) -> void:
	if ending < 0 or ending >= FinaleStateConst.ENDING_NAMES.size():
		push_warning("[finale] _p21_on_finale_ending_chosen invalid ending=%d" % ending)
		return
	# complete_ending() re-emits this signal with the layer already at
	# ENDING_DONE — that is a completion notification, not a play request.
	# Instantiating here would restart the ending on top of its final frame
	# (heard live on the P39 run: end_architect_1 fired again at layer 6).
	if int(GameState.finale_layer) != FinaleStateConst.FinaleState.ENDING_PLAYING:
		return
	var name: String = FinaleStateConst.ENDING_NAMES[ending]
	var scene_path: String = "res://scenes/finale/endings/%s.tscn" % name
	_log("=== КОНЦОВКА: %s ===" % name)
	if not ResourceLoader.exists(scene_path):
		push_warning("[finale] scene not found: %s" % scene_path)
		return
	var scene: PackedScene = load(scene_path)
	if scene == null:
		push_warning("[finale] failed to load %s" % scene_path)
		return
	var node: Node = scene.instantiate()
	add_child(node)


func _on_finale_request_pressed() -> void:
	if not FinaleManager.request_finale():
		_log("Финал уже предложен или эндгейм неактивен")


# --- сборка layout ---

var _bg_rect: ColorRect
var _theme_main: Theme
var _theme_prologue: Theme
var _studio_panel: VBoxContainer
var _studio_panel_card: PanelContainer
# StudioRoom (legacy) or StudioScene (registry rebuild) — see StudioRoomFactory.
# Untyped: both classes implement the same two-signal/two-method contract.
var _studio_room: Control


func _build_layout() -> void:
	# Three-column frame:
	#   self
	#   ├── _bg_rect (PAPER, PRESET_FULL_RECT)
	#   ├── root_vbox (PRESET_FULL_RECT with SPACE_4 paddings) → HUD / _main_frame / speed bar
	#   ├── _prologue_panel_card  (PRESET_CENTER, ~640px, hidden by default)
	#   ├── _finale_panel_card    (PRESET_CENTER, ~640px, hidden by default)
	#   └── _log_drawer           (PRESET_BOTTOM_WIDE overlay, 280px, hidden)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_theme_main = UIThemeBuilder.build_main()
	_theme_prologue = UIThemeBuilder.build_prologue()
	theme = _theme_main
	# Paper background — fills the entire screen.
	_bg_rect = ColorRect.new()
	_bg_rect.color = Colors.PAPER
	_bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg_rect)

	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_vbox.offset_left = float(Spacing.SPACE_4)
	root_vbox.offset_top = float(Spacing.SPACE_4)
	root_vbox.offset_right = -float(Spacing.SPACE_4)
	root_vbox.offset_bottom = -float(Spacing.SPACE_4)
	root_vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	add_child(root_vbox)
	_root_vbox = root_vbox

	# === HUD bar (56px, SHRINK_BEGIN) ============================================
	_build_hud_bar()
	root_vbox.add_child(_hud_bar)

	# === Main frame — two zones: CENTRE (67%) + RIGHT RAIL (280px) ===============
	# Composition is 67/0/15: the left column was pulled out of the permanent
	# layout — START/HIRE/BUDGET/STUDIO live in drawers and the HUD chip. The
	# centre column takes the rest. The right rail is a fixed 280px holding
	# EVENTS + ENDGAME (above). At 1920px viewport the centre is ~1612px
	# (~67%); at 1280px — ~968px.
	_main_frame = HBoxContainer.new()
	_main_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_frame.add_theme_constant_override("separation", Spacing.SPACE_3)
	root_vbox.add_child(_main_frame)

	# Centre column — EXPAND_FILL without stretch_ratio (single growing zone).
	_center_column = VBoxContainer.new()
	_center_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_center_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_center_column.add_theme_constant_override("separation", Spacing.SPACE_2)
	_main_frame.add_child(_center_column)

	# Right rail — fixed 280px (clamp min 240 on a 1280 window). SHRINK_END so
	# it doesn't stretch. ScrollContainer so EVENTS can scroll vertically
	# when there are more than 5 cards.
	_right_column_scroll = ScrollContainer.new()
	_right_column_scroll.custom_minimum_size = Vector2(280, 0)
	_right_column_scroll.size_flags_horizontal = Control.SIZE_SHRINK_END
	_right_column_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_column_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_right_column_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_right_column_scroll.clip_contents = true
	_main_frame.add_child(_right_column_scroll)
	_right_column_vbox = VBoxContainer.new()
	_right_column_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_column_vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	_right_column_scroll.add_child(_right_column_vbox)

	# === Hidden cards — PROJECT / NEW PROJECT / BUDGET ===========================
	# These cards are NOT in the visible layout. Their contents are summoned
	# from drawers / popups / project_modal via _build_*_panel().
	# hidden_storage — invisible Container that keeps cards alive in the tree.
	_hidden_storage = Control.new()
	_hidden_storage.visible = false
	_hidden_storage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hidden_storage)

	# PROJECT — relocated into project_modal (opened by poster click).
	_dev_panel = _make_panel("ПРОЕКТ")
	_dev_panel_card = _card_of(_dev_panel)
	_dev_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_dev_panel_card)
	_build_dev_panel(_dev_panel)

	# NEW PROJECT — relocated into the "New project" setup drawer (left). Hiring removed.
	_setup_panel = _make_panel("НОВЫЙ ПРОЕКТ")
	_setup_panel_card = _card_of(_setup_panel)
	_setup_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_setup_panel_card)
	_build_setup_panel(_setup_panel)

	# BUDGET — relocated to HUD chip + popup.
	_budget_panel = _make_panel("БЮДЖЕТ")
	_budget_panel_card = _card_of(_budget_panel)
	_budget_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_budget_panel_card)
	_build_budget_panel(_budget_panel)
	# Debounce timer for the recompute on slider drag.
	_budget_refresh_timer = Timer.new()
	_budget_refresh_timer.wait_time = 0.2
	_budget_refresh_timer.one_shot = true
	_budget_refresh_timer.timeout.connect(_refresh_budget_panel)
	add_child(_budget_refresh_timer)

	# === Centre — STUDIO (StudioRoom) + caption ==================================
	_studio_panel = _make_panel("СТУДИЯ")
	_studio_panel_card = _card_of(_studio_panel)
	_studio_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_studio_panel_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_studio_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Avatars used to clip outside the card on a 1280 window. StudioRoom has
	# clip_contents=true, but the PanelContainer wrapper (card) and VBox-
	# content (panel) do not. Double clip on the parents = avatars never
	# escape the STUDIO card boundary.
	_studio_panel_card.clip_contents = true
	_studio_panel.clip_contents = true
	_center_column.add_child(_studio_panel_card)
	_studio_room = StudioRoomFactory.make_room()
	_studio_room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_studio_room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_studio_room.employee_clicked.connect(_on_studio_employee_clicked)
	# Click on the poster → project_modal.
	_studio_room.project_poster_clicked.connect(_on_project_poster_clicked)
	_studio_panel.add_child(_studio_room)
	# Released-games shelf under the StudioRoom (above the caption). Auto
	# horizontal ScrollContainer handles 15+ releases.
	_studio_shelf_scroll = ScrollContainer.new()
	# Shelf height = 60: 36×48 thumbnails + 4px strip gap + 8px padding/shadow.
	_studio_shelf_scroll.custom_minimum_size = Vector2(0, 60)
	_studio_shelf_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_studio_shelf_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_studio_shelf_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_studio_shelf_scroll.visible = false  # appears after the first release
	_center_column.add_child(_studio_shelf_scroll)
	_studio_shelf = HBoxContainer.new()
	_studio_shelf.add_theme_constant_override("separation", Spacing.SPACE_2)
	_studio_shelf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_studio_shelf_scroll.add_child(_studio_shelf)
	# Caption under the room — "Studio · week N · YYYY".
	_studio_caption_label = Label.new()
	_studio_caption_label.theme_type_variation = "small"
	_studio_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_studio_caption_label.text = ""
	_center_column.add_child(_studio_caption_label)

	# === Right rail — ENDGAME (top) + EVENTS (main content) ======================
	# TEAM was removed from the right column — read it in the room via
	# avatars + click. STUDIO moved into a drawer. ENDGAME stays above
	# EVENTS, visible only during the endgame.
	_endgame_panel = _make_panel("ЭНДГЕЙМ")
	_endgame_panel_card = _card_of(_endgame_panel)
	_endgame_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_column_vbox.add_child(_endgame_panel_card)
	_build_endgame_panel_contents(_endgame_panel)
	_endgame_panel_card.visible = false  # visible only during the endgame

	# "Quiet for now" caption — empty state for the events feed.
	# Tooltip + em-dashes treat silence as a message (GDT style).
	_events_caption_label = Label.new()
	_events_caption_label.theme_type_variation = "small"
	_events_caption_label.text = "— Сейчас всё спокойно —"
	_events_caption_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_events_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_events_caption_label.tooltip_text = "Нет активных событий. Работа идёт без помех."
	_events_caption_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_events_caption_label.visible = false  # toggled on by _rebuild_events_panel when the feed is empty
	_right_column_vbox.add_child(_events_caption_label)

	# Events feed — main content of the right column.
	# Height stretches to fill the rest of the right rail.
	_events_panel = _make_panel("СОБЫТИЯ")
	_events_panel_card = _card_of(_events_panel)
	_events_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_events_panel_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_events_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_column_vbox.add_child(_events_panel_card)
	# Cards list (no inner scroll — the outer right-rail ScrollContainer
	# already scrolls; don't duplicate).
	_events_list = VBoxContainer.new()
	_events_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_events_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_events_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	_events_panel.add_child(_events_list)

	# TEAM — invisible card in hidden_storage (see _hidden_storage block above).
	# _team_panel / _team_panel_card / _team_list are needed by
	# _rebuild_team_panel, _flash_card, _update_team_panel_morale.
	_team_panel = _make_panel("КОМАНДА")
	_team_panel_card = _card_of(_team_panel)
	_team_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_team_panel_card)
	var team_scroll := ScrollContainer.new()
	team_scroll.custom_minimum_size = Vector2(0, 200)
	team_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	team_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_team_panel.add_child(team_scroll)
	_team_list = VBoxContainer.new()
	_team_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_team_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	team_scroll.add_child(_team_list)

	# STUDIO — lives in a drawer (see _build_upgrades_drawer). _upgrades_panel
	# is created and populated by _build_upgrades_panel; the drawer is its parent.
	_upgrades_panel = _make_panel("РАЗВИТИЕ СТУДИИ")
	_upgrades_panel_card = _card_of(_upgrades_panel)
	_upgrades_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_upgrades_panel_card)
	_build_upgrades_panel(_upgrades_panel)

	# === Speed bar 48px removed; contents migrated ===============================
	#   - speed control: now in the HUD (speed cluster)
	#   - "week — · — yr": HUD time chip + caption under the room
	#   - "Log": HUD bar (see _build_hud_bar)
	#   - toast slot: top-center overlay (_toast_stack)
	#   - "Release game": project_modal
	# Stubs for _speed_status_label / _speed_hint_label / _release_button are
	# created free-floating (not in layout) so older code doesn't crash on null.
	_build_speed_bar_offscreen()

	# === Exclusive scenes — on top of root_vbox ==================================
	# Prologue/finale panels live inside a CenterContainer wrapper that takes
	# PRESET_FULL_RECT and centres the child on the available area. Without
	# the wrapper, custom_minimum_size=(640,0) is a MINIMUM not a max, and
	# the panel drifted on wide windows. With CenterContainer + SHRINK_CENTER
	# the panel holds at ~640px and stays centred horizontally and vertically.
	# mouse_filter=IGNORE on the wrapper lets miss-clicks fall through.

	# Prologue.
	_prologue_panel_wrap = CenterContainer.new()
	_prologue_panel_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_prologue_panel_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prologue_panel_wrap.visible = false  # gating at the wrapper level (instead of the card)
	add_child(_prologue_panel_wrap)
	_prologue_panel = _make_panel("ПРОЛОГ")
	_prologue_panel_card = _card_of(_prologue_panel)
	_prologue_panel_card.custom_minimum_size = Vector2(640, 400)
	_prologue_panel_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prologue_panel_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Click on the card during the typewriter triggers a skip. Disabled buttons
	# consume the click, but a click outside them or on the card wrapper bubbles
	# through gui_input. ESC/Space alone would work, but mouse skip is better UX.
	_prologue_panel_card.gui_input.connect(_on_prologue_panel_gui_input)
	_prologue_panel_wrap.add_child(_prologue_panel_card)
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

	# Meta-finale.
	# Dim overlay first — gets stacked under the wrap so the finale card paints
	# over a darkened studio. mouse_filter STOP so wayward gameplay clicks don't
	# leak through into the (now-hidden) main UI. Hidden by default; shown in
	# _show_finale_mode and dismissed in _hide_finale_chrome.
	_finale_dim_overlay = ColorRect.new()
	_finale_dim_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Color set in _show_finale_mode (depends on finale branch palette).
	_finale_dim_overlay.color = Color(0, 0, 0, 0.6)
	_finale_dim_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_finale_dim_overlay.visible = false
	add_child(_finale_dim_overlay)
	_finale_panel_wrap = CenterContainer.new()
	_finale_panel_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_finale_panel_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_finale_panel_wrap.visible = false
	add_child(_finale_panel_wrap)
	_finale_panel = _make_panel("ФИНАЛ")
	_finale_panel_card = _card_of(_finale_panel)
	_finale_panel_card.custom_minimum_size = Vector2(640, 400)
	_finale_panel_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_finale_panel_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_finale_panel_wrap.add_child(_finale_panel_card)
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

	# === Log drawer — bottom overlay (PRESET_BOTTOM_WIDE) ========================
	_build_log_drawer()
	add_child(_log_drawer)

	# === "New project" / "Team" / "Studio" drawers + BUDGET ======================
	_build_setup_drawer()
	add_child(_setup_drawer)
	_build_team_drawer()
	add_child(_team_drawer)
	_build_upgrades_drawer()
	add_child(_upgrades_drawer)
	_build_budget_popup()
	add_child(_budget_popup)
	# Move the hire section from _setup_panel into the team drawer (after both builds).
	_relocate_hire_section()

	# === Toast stack — top-center overlay over the HUD ===========================
	_build_toast_stack()
	add_child(_toast_stack)


# Builds the HUD bar (56px) with the era pill, money/time/rep/hype/fan chips,
# warning/endgame slots and the speed control cluster on the right.
func _build_hud_bar() -> void:
	_hud_bar = PanelContainer.new()
	_hud_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_hud_bar.custom_minimum_size = Vector2(0, 56)
	var hud_inner := HBoxContainer.new()
	hud_inner.add_theme_constant_override("separation", Spacing.SPACE_3)
	_hud_bar.add_child(hud_inner)

	_era_bar = _make_era_bar()
	# Era pill tooltip — human prose, no raw mechanics.
	_era_bar.tooltip_text = "Эпоха, в которой сейчас живёт ваша студия.\nЭпохи сменяют друг друга со временем — каждая приносит свои консоли, свою публику и свой потолок мастерства."
	hud_inner.add_child(_era_bar)

	# Money chip (mustard mono). Chip wrapper is kept for pulse animation.
	# Money font is enlarged (FS_H2) so it is readable at a glance.
	_hud_money_label = Label.new()
	_hud_money_label.theme_type_variation = "money"
	_hud_money_label.text = "$ 0"
	_hud_money_label.add_theme_font_size_override("font_size", Spacing.FS_H2)
	_hud_money_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	_hud_money_chip = _make_chip(_hud_money_label)
	_hud_money_chip.tooltip_text = "Касса студии.\nКаждую неделю с неё уходят зарплаты команде, а возвращается она доходом от изданных игр.\nКогда касса начнёт подходить к опасной черте — рядом проступит метка «До банкротства»."
	hud_inner.add_child(_hud_money_chip)

	# Runway chip — between Money and Time. Visible only when runway ≤ 4.
	# Dot on the left + Label "До банкротства: N нед" (or "БАНКРОТСТВО" at 0).
	_hud_runway_chip = PanelContainer.new()
	_hud_runway_chip.theme_type_variation = "ChipHUD"
	_hud_runway_chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hud_runway_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var runway_box := HBoxContainer.new()
	runway_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	_hud_runway_chip.add_child(runway_box)
	_hud_runway_dot = ColorRect.new()
	_hud_runway_dot.custom_minimum_size = Vector2(8, 8)
	_hud_runway_dot.color = Colors.MUSTARD
	runway_box.add_child(_hud_runway_dot)
	_hud_runway_label = Label.new()
	_hud_runway_label.theme_type_variation = "body"
	_hud_runway_label.text = ""
	runway_box.add_child(_hud_runway_label)
	_hud_runway_chip.visible = false
	# Runway chip tooltip — human prose, no formulas.
	_hud_runway_chip.tooltip_text = "Тревога: запас прочности студии тает.\nЕсли касса не пополнится — придётся идти на жёсткие меры, чтобы спасти команду."
	hud_inner.add_child(_hud_runway_chip)

	# Time chip (caps small) — no pulse: silently updates on every tick.
	_hud_time_label = Label.new()
	_hud_time_label.theme_type_variation = "small"
	_hud_time_label.text = "нед — · — г."
	var time_chip: PanelContainer = _make_chip(_hud_time_label)
	# Time chip tooltip — human prose, no symbols.
	time_chip.tooltip_text = "Текущая неделя и год в жизни студии.\nВремя идёт само — скоростью можно управлять справа: остановить, замедлить, разогнать."
	hud_inner.add_child(time_chip)

	# Stats triplet: Rep / Hype / Fan. Chip wrappers kept for pulse animation.
	_hud_rep_label = Label.new()
	_hud_rep_label.theme_type_variation = "h3"
	_hud_rep_label.text = "Реп 0"
	_hud_rep_chip = _make_chip(_hud_rep_label)
	# Reputation chip tooltip — human prose, no formulas.
	_hud_rep_chip.tooltip_text = "Уважение публики к вашей студии.\nРастёт от удачных релизов и яркой работы в эпохе. Падает от провалов, скандалов и слабых решений.\nК студии с именем охотнее приходят сильные люди, и её следующие игры ждут заранее."
	hud_inner.add_child(_hud_rep_chip)

	_hud_hype_label = Label.new()
	_hud_hype_label.theme_type_variation = "h3"
	_hud_hype_label.text = "Хайп 0"
	_hud_hype_chip = _make_chip(_hud_hype_label)
	# Hype chip tooltip — human prose, no thresholds.
	_hud_hype_chip.tooltip_text = "Накопившееся ожидание следующей игры.\nКампании и громкие анонсы разогревают публику. После релиза хайп уходит и копится заново.\nТёплый старт продаж — там, где хайпа в меру; раздутый — обернётся разочарованием и ударом по имени."
	hud_inner.add_child(_hud_hype_chip)

	_hud_fan_label = Label.new()
	_hud_fan_label.theme_type_variation = "h3"
	_hud_fan_label.text = "Фан 0"
	_hud_fan_chip = _make_chip(_hud_fan_label)
	# Fanbase chip tooltip — human prose, no formulas.
	_hud_fan_chip.tooltip_text = "Преданная аудитория студии.\nНакапливается от хороших релизов и тёплых отзывов. Эти люди покупают вашу следующую игру быстро и охотно рассказывают о ней друзьям."
	hud_inner.add_child(_hud_fan_chip)

	# Warning slot (visible only on hype bubble / mass_layoff / critical balance).
	_hud_warning_label = Label.new()
	_hud_warning_label.theme_type_variation = "h3"
	_hud_warning_label.add_theme_color_override("font_color", Colors.MAGENTA)
	_hud_warning_label.text = ""
	_hud_warning_chip = _make_chip(_hud_warning_label)
	_hud_warning_chip.visible = false
	hud_inner.add_child(_hud_warning_chip)

	# Endgame slot (visible only during the endgame).
	_hud_endgame_label = Label.new()
	_hud_endgame_label.theme_type_variation = "h3"
	_hud_endgame_label.add_theme_color_override("font_color", Colors.ORANGE)
	_hud_endgame_label.text = ""
	_hud_endgame_chip = _make_chip(_hud_endgame_label)
	_hud_endgame_chip.visible = false
	# Endgame chip tooltip — human prose, no numbers.
	_hud_endgame_chip.tooltip_text = "Поздняя глава вашей студии.\nИндустрия давит сильнее, ставки выше, ошибки заметнее. Большие победы складываются в наследие — и оно ведёт к собственному финалу."
	hud_inner.add_child(_hud_endgame_chip)

	# Greed chip — sits between endgame and the spacer. Hidden while
	# greed == 0; dot colour follows the band. Tooltip surfaces the
	# "transparent link" to the meta-finale. Pulse + warning toast fire only
	# on threshold crossings at 25 and 50 (flags _greed_warned_*).
	_hud_greed_chip = PanelContainer.new()
	_hud_greed_chip.theme_type_variation = "ChipHUD"
	_hud_greed_chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hud_greed_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var greed_box := HBoxContainer.new()
	greed_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	_hud_greed_chip.add_child(greed_box)
	_hud_greed_dot = ColorRect.new()
	_hud_greed_dot.custom_minimum_size = Vector2(8, 8)
	_hud_greed_dot.color = Colors.INK_FAINT  # placeholder; updated in _on_greed_changed
	greed_box.add_child(_hud_greed_dot)
	_hud_greed_label = Label.new()
	_hud_greed_label.theme_type_variation = "small"
	_hud_greed_label.text = "Жадн 0"
	greed_box.add_child(_hud_greed_label)
	_hud_greed_chip.tooltip_text = "След жёстких решений за плечами студии.\nРешения, которые ставили выгоду выше людей, оставляют отпечаток. Чем он плотнее — тем мрачнее тон, в котором будет звучать финал вашей истории."
	_hud_greed_chip.visible = false
	hud_inner.add_child(_hud_greed_chip)

	# Spacer pushes all right-side elements (budget chip, drawer buttons,
	# release button, log, speed cluster) to the right edge of the HUD.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_inner.add_child(spacer)

	# Clickable budget chip showing "💼 −N/wk" (current payroll). Click →
	# expanded popup.
	_build_budget_chip(hud_inner)

	# Three entity buttons in place of the old two riddle icons.
	# "New project" / "Team" / "Studio" — explicit words, not emoji puzzles.
	# Toned down via the "Calm" theme variation so they don't shout over the room.
	_hud_new_project_btn = Button.new()
	_hud_new_project_btn.text = "Новый проект"
	_hud_new_project_btn.tooltip_text = "Начать новую игру: тип, жанр, тема, консоль, фокус, название.\nАктивна только когда нет активного проекта.\n\nEsc — закрыть."
	_hud_new_project_btn.focus_mode = Control.FOCUS_NONE
	_hud_new_project_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_new_project_btn.pressed.connect(_on_setup_drawer_toggle)
	_hud_new_project_btn.theme_type_variation = "Calm"
	hud_inner.add_child(_hud_new_project_btn)

	_hud_team_btn = Button.new()
	_hud_team_btn.text = "👥 Команда"
	_hud_team_btn.tooltip_text = "Вся команда: список сотрудников, мораль.\nЗдесь же — найм новых кандидатов.\n\nEsc — закрыть."
	_hud_team_btn.focus_mode = Control.FOCUS_NONE
	_hud_team_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_team_btn.pressed.connect(_on_team_drawer_toggle)
	_hud_team_btn.theme_type_variation = "Calm"
	hud_inner.add_child(_hud_team_btn)

	_hud_upgrades_btn = Button.new()
	_hud_upgrades_btn.text = "🏢 Студия"
	_hud_upgrades_btn.tooltip_text = "Развитие студии: tech-апгрейды, маркетинг, разблокировки.\nНедоступные разделы откроются после первого релиза.\n\nEsc — закрыть."
	_hud_upgrades_btn.focus_mode = Control.FOCUS_NONE
	_hud_upgrades_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_upgrades_btn.pressed.connect(_on_upgrades_drawer_toggle)
	_hud_upgrades_btn.theme_type_variation = "Calm"
	hud_inner.add_child(_hud_upgrades_btn)

	# "Release game" was removed from the HUD — release lives only inside
	# project_modal (poster click or auto-pop).

	# "Press" button — opens the Press Room screen.
	_hud_press_btn = Button.new()
	_hud_press_btn.text = "📰 Пресса"
	_hud_press_btn.tooltip_text = "Пресс-комната: все издания, критики и их обзоры твоих игр.\n\nEsc — закрыть."
	_hud_press_btn.focus_mode = Control.FOCUS_NONE
	_hud_press_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_press_btn.pressed.connect(_on_press_room_toggle)
	_hud_press_btn.theme_type_variation = "Calm"
	hud_inner.add_child(_hud_press_btn)

	# "Industry" button — Games Browser (catalogue of all industry games).
	_hud_industry_btn = Button.new()
	_hud_industry_btn.text = "📊 Индустрия"
	_hud_industry_btn.tooltip_text = "Каталог всех игр индустрии: конкуренты + твои релизы.\nФильтры по жанру, эпохе, году. Сортировка по оценке/году/тиражу.\n\nEsc — закрыть."
	_hud_industry_btn.focus_mode = Control.FOCUS_NONE
	_hud_industry_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_industry_btn.pressed.connect(_on_industry_browser_toggle)
	_hud_industry_btn.theme_type_variation = "Calm"
	hud_inner.add_child(_hud_industry_btn)

	# Hardware Lab button (Tier 5). Hidden until tier5_unlocked.
	_hud_hardware_btn = Button.new()
	_hud_hardware_btn.text = "⚙ Железо"
	_hud_hardware_btn.tooltip_text = "Лаборатория железа: собери собственную консоль TIGER PRO.\nДоступно после достижения Tier 5.\n\nEsc — закрыть."
	_hud_hardware_btn.focus_mode = Control.FOCUS_NONE
	_hud_hardware_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_hardware_btn.pressed.connect(_on_hardware_lab_toggle)
	_hud_hardware_btn.visible = GameState.tier5_unlocked
	_hud_hardware_btn.theme_type_variation = "Calm"
	hud_inner.add_child(_hud_hardware_btn)
	# Subscribe to the unlock signal.
	GameState.tier5_unlocked_signal.connect(_on_tier5_unlocked)

	# Engine Lab button — soft-tech research. Hidden during era_dawn (no
	# techs yet), revealed from era_8bit onward. Wording shifts era-aware in
	# the modal itself (Исследования → Лаборатория движка); the HUD label
	# stays neutral so it works across the whole timeline.
	_hud_engine_btn = Button.new()
	_hud_engine_btn.text = "Технологии"
	_hud_engine_btn.tooltip_text = "Технологии движка: исследуйте техники, которые дают постоянные бонусы качеству.\nОпционально — кто не тратит, играет как раньше.\n\nEsc — закрыть."
	_hud_engine_btn.focus_mode = Control.FOCUS_NONE
	_hud_engine_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_engine_btn.pressed.connect(_on_engine_lab_toggle)
	_hud_engine_btn.visible = _engine_lab_should_be_visible()
	_hud_engine_btn.theme_type_variation = "Calm"
	hud_inner.add_child(_hud_engine_btn)

	# "Legacy" button — opens the studio chronicle modal-letter. Defensive:
	# even before LegacyManager autoload warms up the button is visible and
	# the modal letter shows "Your hits will live here".
	_hud_legacy_btn = Button.new()
	_hud_legacy_btn.text = "🏆 Наследие"
	_hud_legacy_btn.tooltip_text = "Летопись студии: пройденные вехи, топ-хиты, легенды.\n\nEsc — закрыть."
	_hud_legacy_btn.focus_mode = Control.FOCUS_NONE
	_hud_legacy_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_legacy_btn.pressed.connect(_on_legacy_shelf_toggle)
	_hud_legacy_btn.theme_type_variation = "Calm"
	hud_inner.add_child(_hud_legacy_btn)

	# Log button — moved here from the speed bar. Same badge + wobble logic.
	_log_button_wrap = HBoxContainer.new()
	_log_button_wrap.add_theme_constant_override("separation", Spacing.SPACE_1)
	hud_inner.add_child(_log_button_wrap)
	_log_button = Button.new()
	_log_button.text = "📜 Журнал"
	_log_button.tooltip_text = "Журнал событий — что происходит в студии."
	_log_button.focus_mode = Control.FOCUS_NONE
	_log_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_log_button.pressed.connect(_on_log_drawer_toggle)
	_log_button.theme_type_variation = "Calm"
	_log_button_wrap.add_child(_log_button)
	_log_badge = Label.new()
	_log_badge.theme_type_variation = "xs"
	_log_badge.add_theme_color_override("font_color", Colors.MAGENTA_2)
	_log_badge.text = ""
	_log_badge.visible = false
	_log_button_wrap.add_child(_log_badge)
	_hud_log_btn = _log_button  # alias

	# Speed control lives in its own pill-cluster with SHRINK_END. Even when
	# spacer.EXPAND_FILL collapses to 0 the cluster stays on the right of the
	# HUD and never clips at the 1280 minimum.
	_build_speed_cluster(hud_inner)


# Speed cluster — pill card with 4 buttons + an "×N" label below.
# PAPER_2 bg, INK border 2px, R_PILL corner. SHRINK_END pins it to the
# right end of the HUD.
func _build_speed_cluster(parent: Container) -> void:
	var cluster := PanelContainer.new()
	cluster.size_flags_horizontal = Control.SIZE_SHRINK_END
	cluster.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = Spacing.R_PILL
	sb.corner_radius_top_right = Spacing.R_PILL
	sb.corner_radius_bottom_left = Spacing.R_PILL
	sb.corner_radius_bottom_right = Spacing.R_PILL
	sb.content_margin_left = Spacing.SPACE_2
	sb.content_margin_right = Spacing.SPACE_2
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	cluster.add_theme_stylebox_override("panel", sb)
	var inner_vbox := VBoxContainer.new()
	inner_vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	cluster.add_child(inner_vbox)
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", Spacing.SPACE_1)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	inner_vbox.add_child(btn_row)
	for i in SPEED_GLYPHS.size():
		var btn := Button.new()
		btn.text = SPEED_GLYPHS[i]
		btn.custom_minimum_size = Vector2(32, 28)
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.tooltip_text = SPEED_TOOLTIPS[i]
		_speed_buttons.append(btn)
		btn_row.add_child(btn)
	# "×1" / "×2" / "×3" / "pause" word caption under the glyphs.
	_speed_caption_label = Label.new()
	_speed_caption_label.theme_type_variation = "xs"
	_speed_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_caption_label.text = SPEED_CAPTIONS[_saved_speed_idx]
	_speed_caption_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	inner_vbox.add_child(_speed_caption_label)
	parent.add_child(cluster)
	# Highlight the active button immediately — don't wait for _ready.
	# Without this the first frame renders without the MUSTARD ring.
	_refresh_speed_buttons_state()


# Budget chip — clickable HUD button sized to match "Новый проект" so it stops
# reading as a tiny crumb next to it (E). Carries the current cash amount in
# the same body text — text-only, no emoji.
func _build_budget_chip(parent: Container) -> void:
	_budget_chip = Button.new()
	# Match _hud_new_project_btn: "Calm" variation, plain Button (no inner Label).
	_budget_chip.theme_type_variation = "Calm"
	_budget_chip.focus_mode = Control.FOCUS_NONE
	_budget_chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_budget_chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_budget_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_budget_chip.tooltip_text = "Бюджет студии. Клик — раскрыть подробно."
	_budget_chip.pressed.connect(_on_budget_chip_pressed)
	_budget_chip.text = "$ — Бюджет"
	# Kept for backward compatibility — _budget_chip_label used to be an inner
	# Label; it's now the same Button reused so older code paths that set
	# `_budget_chip_label.text` still update the visible amount.
	_budget_chip_label = null
	# Initial sync — fills the text with the current cash on first frame.
	_refresh_budget_chip_text()
	parent.add_child(_budget_chip)


# Sync the HUD budget button text with the current cash. Called from
# _on_money_changed and after the first build.
func _refresh_budget_chip_text() -> void:
	if _budget_chip == null:
		return
	# Pull money via GameState (autoload). Tests prune the tree — guard the
	# attribute lookup so we don't crash in headless smoke runs.
	var amount_str: String = "—"
	if GameState != null and "money" in GameState:
		amount_str = _format_money(float(GameState.money))
	_budget_chip.text = "$ %s · Бюджет" % amount_str


# "New project" drawer — project start only. Hiring moved into the team
# drawer (_build_team_drawer). The HUD entry button is disabled when an
# active project exists (with explanatory tooltip).
func _build_setup_drawer() -> void:
	_setup_drawer = PanelContainer.new()
	# LEFT_WIDE: top/bottom anchored, width fixed by offset_right.
	_setup_drawer.anchor_left = 0.0
	_setup_drawer.anchor_right = 0.0
	_setup_drawer.anchor_top = 0.0
	_setup_drawer.anchor_bottom = 1.0
	_setup_drawer.offset_left = float(Spacing.SPACE_4)
	_setup_drawer.offset_right = float(Spacing.SPACE_4) + 480.0
	_setup_drawer.offset_top = 56.0 + float(Spacing.SPACE_4) * 2  # below the HUD
	_setup_drawer.offset_bottom = -float(Spacing.SPACE_4)
	_setup_drawer.visible = false
	# Inner — header + scroll(setup-card).
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_2)
	_setup_drawer.add_child(inner)
	var header := HBoxContainer.new()
	inner.add_child(header)
	var title := Label.new()
	title.text = "НОВЫЙ ПРОЕКТ"
	title.theme_type_variation = "caps"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.tooltip_text = "Закрыть (Esc)"
	close_btn.pressed.connect(_on_setup_drawer_toggle)
	header.add_child(close_btn)
	# Move _setup_panel_card from hidden_storage into the drawer.
	if _setup_panel_card != null and _setup_panel_card.get_parent() != null:
		_setup_panel_card.get_parent().remove_child(_setup_panel_card)
	# Scroll around the setup card — the form is tall (type/genre/theme/console/focus/title/start).
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	inner.add_child(scroll)
	_setup_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_setup_panel_card)
	_setup_panel_card.visible = true


# "Studio" drawer — development panel on the right, 480px wide.
# Visible from the start (Tier 0). Sections that are not yet available
# (marketing, unlocks) show a "opens after the first release" placeholder
# from _build_upgrades_panel.
func _build_upgrades_drawer() -> void:
	_upgrades_drawer = PanelContainer.new()
	_upgrades_drawer.anchor_left = 1.0
	_upgrades_drawer.anchor_right = 1.0
	_upgrades_drawer.anchor_top = 0.0
	_upgrades_drawer.anchor_bottom = 1.0
	_upgrades_drawer.offset_left = -float(Spacing.SPACE_4) - 480.0
	_upgrades_drawer.offset_right = -float(Spacing.SPACE_4)
	_upgrades_drawer.offset_top = 56.0 + float(Spacing.SPACE_4) * 2
	_upgrades_drawer.offset_bottom = -float(Spacing.SPACE_4)
	_upgrades_drawer.visible = false
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_2)
	_upgrades_drawer.add_child(inner)
	var header := HBoxContainer.new()
	inner.add_child(header)
	var title := Label.new()
	title.text = "СТУДИЯ"
	title.theme_type_variation = "caps"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.tooltip_text = "Закрыть (Esc)"
	close_btn.pressed.connect(_on_upgrades_drawer_toggle)
	header.add_child(close_btn)
	# Move _upgrades_panel_card into the drawer.
	if _upgrades_panel_card != null and _upgrades_panel_card.get_parent() != null:
		_upgrades_panel_card.get_parent().remove_child(_upgrades_panel_card)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	inner.add_child(scroll)
	_upgrades_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_upgrades_panel_card)
	_upgrades_panel_card.visible = true


# "Team" drawer — left side (under "New project"), 480px wide.
# Top: full employee list (the resurrected _team_panel_card).
# Bottom: hire candidates section (_hire_section_wrap, moved from _setup_panel).
# Always available. Row click → EmployeeModal (via _on_studio_employee_clicked).
func _build_team_drawer() -> void:
	_team_drawer = PanelContainer.new()
	_team_drawer.anchor_left = 0.0
	_team_drawer.anchor_right = 0.0
	_team_drawer.anchor_top = 0.0
	_team_drawer.anchor_bottom = 1.0
	_team_drawer.offset_left = float(Spacing.SPACE_4)
	_team_drawer.offset_right = float(Spacing.SPACE_4) + 480.0
	_team_drawer.offset_top = 56.0 + float(Spacing.SPACE_4) * 2
	_team_drawer.offset_bottom = -float(Spacing.SPACE_4)
	_team_drawer.visible = false
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_2)
	_team_drawer.add_child(inner)
	var header := HBoxContainer.new()
	inner.add_child(header)
	# D3: a single "КОМАНДА" header lives inside _team_panel_card (built by
	# _make_panel). The drawer header used to duplicate it — now it only
	# carries the spacer + close button.
	var header_spacer := Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(header_spacer)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.tooltip_text = "Закрыть (Esc)"
	close_btn.pressed.connect(_on_team_drawer_toggle)
	header.add_child(close_btn)
	# Single scroll — both blocks (team + hire) share one scroll viewport.
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	inner.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", Spacing.SPACE_3)
	scroll.add_child(content)
	# "Employees" block — the resurrected _team_panel_card from hidden_storage.
	if _team_panel_card != null and _team_panel_card.get_parent() != null:
		_team_panel_card.get_parent().remove_child(_team_panel_card)
	_team_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_team_panel_card)
	_team_panel_card.visible = true
	# "Hiring" block — _hire_section_wrap moved from _setup_panel. If the
	# section isn't built yet, it's added in _build_setup_panel and relocated
	# here via _relocate_hire_section() (called after both builds).


# Budget popup — compact popup window in the top-right, next to the HUD.
# Opens via the budget chip click. Contains the full _budget_panel.
func _build_budget_popup() -> void:
	_budget_popup = PanelContainer.new()
	# Anchored to the top-right corner under the HUD, to the left of the
	# 280px right events rail. Width 320px, 16px right gap + 280px right
	# rail = 596px from the right edge.
	_budget_popup.anchor_left = 1.0
	_budget_popup.anchor_right = 1.0
	_budget_popup.anchor_top = 0.0
	_budget_popup.anchor_bottom = 0.0
	_budget_popup.offset_left = -float(Spacing.SPACE_4) - 280.0 - float(Spacing.SPACE_3) - 320.0
	_budget_popup.offset_right = -float(Spacing.SPACE_4) - 280.0 - float(Spacing.SPACE_3)
	_budget_popup.offset_top = 56.0 + float(Spacing.SPACE_4) * 2
	_budget_popup.offset_bottom = _budget_popup.offset_top + 320.0
	_budget_popup.visible = false
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_2)
	_budget_popup.add_child(inner)
	var header := HBoxContainer.new()
	inner.add_child(header)
	var title := Label.new()
	title.text = "БЮДЖЕТ"
	title.theme_type_variation = "caps"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.tooltip_text = "Закрыть (Esc)"
	close_btn.pressed.connect(_on_budget_chip_pressed)  # same toggle
	header.add_child(close_btn)
	# Move _budget_panel_card into the popup.
	if _budget_panel_card != null and _budget_panel_card.get_parent() != null:
		_budget_panel_card.get_parent().remove_child(_budget_panel_card)
	_budget_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_child(_budget_panel_card)
	_budget_panel_card.visible = true


# Fade in/out for drawer/popup.
# show=true → visible+α0→1 (0.22s EASE_OUT); show=false → α1→0 (0.18s) → hidden.
func _drawer_fade(node: CanvasItem, show: bool, tween_ref: Tween) -> Tween:
	if node == null:
		return tween_ref
	const FADE_IN: float = Spacing.MOTION_BASE      # 0.22s
	const FADE_OUT: float = Spacing.MOTION_FAST + 0.06  # 0.18s — faster on dismiss
	if tween_ref != null and tween_ref.is_valid():
		tween_ref.kill()
	var tw: Tween = create_tween()
	tw.set_ease(Tween.EASE_OUT)
	tw.set_trans(Tween.TRANS_QUART)
	if show:
		node.modulate.a = 0.0
		node.visible = true
		tw.tween_property(node, "modulate:a", 1.0, FADE_IN)
	else:
		node.modulate.a = 1.0
		tw.tween_property(node, "modulate:a", 0.0, FADE_OUT)
		tw.tween_callback(func(): node.visible = false)
	return tw


func _on_setup_drawer_toggle() -> void:
	# Disabled while an active project exists.
	if not _setup_drawer_visible and GameState.has_active_project():
		_show_toast("Активный проект уже есть. Завершите его перед стартом нового.", "info")
		return
	_setup_drawer_visible = not _setup_drawer_visible
	if _setup_drawer != null:
		_setup_drawer_tween = _drawer_fade(_setup_drawer, _setup_drawer_visible, _setup_drawer_tween)
	# On open — close the other drawers (single-drawer-at-a-time policy).
	if _setup_drawer_visible:
		_close_other_drawers("setup")
	# Refresh the HUD button's disabled state.
	_refresh_new_project_btn_state()


func _on_team_drawer_toggle() -> void:
	_team_drawer_visible = not _team_drawer_visible
	if _team_drawer != null:
		_team_drawer_tween = _drawer_fade(_team_drawer, _team_drawer_visible, _team_drawer_tween)
	if _team_drawer_visible:
		_close_other_drawers("team")
		_rebuild_team_panel()
		_rebuild_hire_list()


func _on_upgrades_drawer_toggle() -> void:
	_upgrades_drawer_visible = not _upgrades_drawer_visible
	if _upgrades_drawer != null:
		_upgrades_drawer_tween = _drawer_fade(_upgrades_drawer, _upgrades_drawer_visible, _upgrades_drawer_tween)
	if _upgrades_drawer_visible:
		_close_other_drawers("upgrades")


# Opens the "Studio Legacy" modal-letter. Reads
# LegacyManager.studio_legacy_summary() defensively — if the autoload isn't
# ready, shows the "Your hits will live here" placeholder.
func _on_legacy_shelf_toggle() -> void:
	# Don't open twice if already visible.
	for child in get_children():
		if child is Control and child.has_meta("legacy_shelf_modal"):
			return
	var modal: Control = _build_legacy_shelf_modal()
	add_child(modal)


func _build_legacy_shelf_modal() -> Control:
	# Background blocker.
	var blocker := Control.new()
	blocker.set_meta("legacy_shelf_modal", true)
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	# Semi-transparent dim layer.
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	blocker.add_child(dim)
	# Centered letter-card (paper+ink).
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 480)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER
	sb.border_color = Colors.INK
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(Spacing.R_MD)
	sb.content_margin_left = Spacing.SPACE_5
	sb.content_margin_right = Spacing.SPACE_5
	sb.content_margin_top = Spacing.SPACE_4
	sb.content_margin_bottom = Spacing.SPACE_4
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(content)
	# Title and close button.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", Spacing.SPACE_3)
	content.add_child(header)
	var title := Label.new()
	title.text = "ЛЕТОПИСЬ СТУДИИ"
	title.theme_type_variation = "caps"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.tooltip_text = "Закрыть (Esc)"
	close_btn.pressed.connect(func():
		if is_instance_valid(blocker):
			blocker.queue_free())
	header.add_child(close_btn)
	# Chronicle content.
	_legacy_shelf_fill_content(content)
	# Esc / click on dim — close.
	blocker.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventKey and ev.pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
			if is_instance_valid(blocker):
				blocker.queue_free())
	dim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			if is_instance_valid(blocker):
				blocker.queue_free())
	return blocker


# Fills the letter content. Uses LegacyManager defensively — empty data shows
# the "Your hits will live here" placeholder.
func _legacy_shelf_fill_content(parent: VBoxContainer) -> void:
	var summary: Dictionary = _legacy_fetch_summary()
	var total: int = int(summary.get("total_milestones", 0))
	var legendary: int = int(summary.get("legendary_count", 0))
	var top_hits: Array = summary.get("top_hits", [])
	# Prose header.
	var summary_lbl := Label.new()
	if total == 0 and top_hits.is_empty():
		summary_lbl.text = "Здесь будут твои хиты — пока студия только начинает путь.\nПервый релиз положит первый камень в летопись."
	elif legendary > 0:
		summary_lbl.text = "Студия легендарна — %d из твоих игр стали феноменами эпохи. Всего вех пройдено: %d." % [legendary, total]
	elif total > 0:
		summary_lbl.text = "Наследие копится: %d вех пройдено, %d хитов в кармане." % [total, top_hits.size()]
	else:
		summary_lbl.text = "Студия в работе — первые вехи скоро."
	summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary_lbl.add_theme_color_override("font_color", Colors.INK)
	parent.add_child(summary_lbl)
	# Separator.
	var sep := HSeparator.new()
	parent.add_child(sep)
	# Top 3 hits.
	if top_hits.is_empty():
		var empty_note := Label.new()
		empty_note.text = "После релиза твои самые сильные игры появятся здесь."
		empty_note.add_theme_color_override("font_color", Colors.INK_SOFT)
		empty_note.theme_type_variation = "small"
		empty_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		parent.add_child(empty_note)
	else:
		var hits_title := Label.new()
		hits_title.text = "ХИТЫ СТУДИИ"
		hits_title.theme_type_variation = "caps"
		hits_title.add_theme_color_override("font_color", Colors.INK_SOFT)
		parent.add_child(hits_title)
		var n: int = min(3, top_hits.size())
		for i in n:
			parent.add_child(_make_legacy_hit_row(top_hits[i]))


# Top-hit row: mustard dot + title + meta string "N thousand copies · milestone".
# LegacyManager.studio_legacy_summary returns hits as
#   {"title": String, "sales_units": int, "milestone": int}
# milestone idx ≥ 3 is "legendary" (5M+ sales).
func _make_legacy_hit_row(hit: Variant) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	var data: Dictionary = {}
	if hit is Dictionary:
		data = hit
	# Dot — mustard by default (we don't pull genre tint here yet).
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(16, 16)
	dot.color = Colors.MUSTARD
	row.add_child(dot)
	# Title + meta line.
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var title_lbl := Label.new()
	title_lbl.text = String(data.get("title", "—"))
	title_lbl.theme_type_variation = "body"
	info.add_child(title_lbl)
	var meta_lbl := Label.new()
	var sales_units: int = int(data.get("sales_units", 0))
	var milestone_idx: int = int(data.get("milestone", -1))
	var milestone_label: String = ""
	if milestone_idx >= 0 and ClassDB.class_has_method("LegacyManager", "label_for"):
		milestone_label = String(LegacyManager.label_for(milestone_idx))
	# Compose the word-form line "3M copies · phenomenon of the era".
	var sales_phrase: String = _format_sales_phrase(sales_units)
	if sales_phrase != "" and milestone_label != "":
		meta_lbl.text = "%s · %s" % [sales_phrase, milestone_label]
	elif sales_phrase != "":
		meta_lbl.text = sales_phrase
	elif milestone_label != "":
		meta_lbl.text = milestone_label
	else:
		meta_lbl.text = ""
	meta_lbl.theme_type_variation = "small"
	meta_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	info.add_child(meta_lbl)
	# "Legend" badge — milestone idx >= 3 (5M+).
	if milestone_idx >= 3:
		var legend_lbl := Label.new()
		legend_lbl.text = "★ ЛЕГЕНДА"
		legend_lbl.theme_type_variation = "small"
		legend_lbl.add_theme_color_override("font_color", Colors.MUSTARD_2)
		row.add_child(legend_lbl)
	return row


# Word-form sales phrase without raw numbers.
# 1.2M → "1.2 млн копий"; 350k → "350 тыс. копий".
func _format_sales_phrase(sales_units: int) -> String:
	if sales_units <= 0:
		return ""
	if sales_units >= 1_000_000:
		var millions: float = float(sales_units) / 1_000_000.0
		return "%.1f млн копий" % millions
	if sales_units >= 1_000:
		var thousands: int = int(round(float(sales_units) / 1_000.0))
		return "%d тыс. копий" % thousands
	return "%d копий" % sales_units


# Defensive fetch — LegacyManager is a static class from scripts/managers,
# not an autoload (Engine.has_singleton won't work). Access goes through
# class_name; ClassDB.class_has_method gates the call.
# Fallback: empty summary so the widget shows "Your hits will live here".
func _legacy_fetch_summary() -> Dictionary:
	if ClassDB.class_has_method("LegacyManager", "studio_legacy_summary"):
		var result: Variant = LegacyManager.studio_legacy_summary()
		if result is Dictionary:
			return result
	return {"total_milestones": 0, "legendary_count": 0, "top_hits": []}


# Press Room — opens as a fullscreen overlay over the game.
func _on_press_room_toggle() -> void:
	# Don't open twice if already visible.
	for child in get_children():
		if child is PressRoom:
			return
	var press_room := PressRoom.new()
	add_child(press_room)
	press_room.dismissed.connect(func():
		if _hud_press_btn != null:
			_hud_press_btn.button_pressed = false
	)
	press_room.appear()


# Games Browser — opens as a fullscreen overlay over the game.
# Loaded via load() rather than class_name because GDScript parses it lazily.
const _BROWSER_SCRIPT: String = "res://scripts/ui/games_browser.gd"
func _on_industry_browser_toggle() -> void:
	# Don't open twice if already visible.
	for child in get_children():
		if child.get_script() != null and child.get_script().resource_path == _BROWSER_SCRIPT:
			return
	var browser_script: GDScript = load(_BROWSER_SCRIPT)
	var browser: Control = browser_script.new() as Control
	if browser == null:
		push_warning("GamesBrowser: failed to instantiate from %s" % _BROWSER_SCRIPT)
		return
	add_child(browser)
	browser.connect("dismissed", func():
		if _hud_industry_btn != null:
			_hud_industry_btn.button_pressed = false
	)
	browser.call("appear")


# Hardware Lab toggle.
const _HARDWARE_LAB_SCRIPT: String = "res://scripts/ui/hardware_lab.gd"
func _on_hardware_lab_toggle() -> void:
	if not GameState.tier5_unlocked:
		return
	# Don't open twice if already visible.
	for child in get_children():
		if child.get_script() != null and child.get_script().resource_path == _HARDWARE_LAB_SCRIPT:
			return
	var lab_script: GDScript = load(_HARDWARE_LAB_SCRIPT)
	var lab: Control = lab_script.new() as Control
	if lab == null:
		push_warning("HardwareLab: failed to instantiate from %s" % _HARDWARE_LAB_SCRIPT)
		return
	add_child(lab)
	lab.connect("dismissed", func():
		if _hud_hardware_btn != null:
			_hud_hardware_btn.button_pressed = false
	)


# Tier 5 unlocked — reveal the button and show a toast.
func _on_tier5_unlocked() -> void:
	if _hud_hardware_btn != null:
		_hud_hardware_btn.visible = true
	_show_toast("Вы можете построить свою консоль! Нажмите ⚙ Железо в HUD.", "success")


# Engine Lab toggle — soft-tech research modal (Pass 22.1 / Flow A).
const _ENGINE_LAB_SCRIPT: String = "res://scripts/ui/engine_lab_modal.gd"
func _on_engine_lab_toggle() -> void:
	if not _engine_lab_should_be_visible():
		return
	# Don't open twice if already on stage.
	for child in get_children():
		if child.get_script() != null and child.get_script().resource_path == _ENGINE_LAB_SCRIPT:
			return
	var lab_script: GDScript = load(_ENGINE_LAB_SCRIPT)
	var lab: Control = lab_script.new() as Control
	if lab == null:
		push_warning("EngineLabModal: failed to instantiate from %s" % _ENGINE_LAB_SCRIPT)
		return
	add_child(lab)
	lab.connect("dismissed", func():
		if _hud_engine_btn != null:
			_hud_engine_btn.button_pressed = false
	)


# Engine Lab is gated to era_8bit and onward — era_dawn has no nodes, so the
# button would just open an empty modal. Kept as a tiny helper because the
# era list will likely grow.
func _engine_lab_should_be_visible() -> bool:
	var era_id: String = String(EraManager.current_era().get("id", ""))
	return era_id != "era_dawn"


func _on_budget_chip_pressed() -> void:
	_budget_popup_visible = not _budget_popup_visible
	if _budget_popup != null:
		_budget_popup.visible = _budget_popup_visible
	if _budget_popup_visible:
		# Refresh content before showing.
		_refresh_budget_panel()


# Updates the disabled state of the HUD "New project" button.
# Disabled + tooltip when an active project exists.
func _refresh_new_project_btn_state() -> void:
	if _hud_new_project_btn == null:
		return
	var has_project: bool = GameState.has_active_project()
	_hud_new_project_btn.disabled = has_project
	# Explicit visual disabled — drop opacity to 0.45 when disabled.
	_hud_new_project_btn.modulate.a = 0.45 if has_project else 1.0
	if has_project:
		_hud_new_project_btn.tooltip_text = "Активный проект уже есть.\nЗавершите его перед стартом нового."
	else:
		_hud_new_project_btn.tooltip_text = "Начать новую игру: тип, жанр, тема, консоль, фокус, название.\n\nEsc — закрыть."


# Updates the disabled state of the HUD "Team" button.
# Always enabled — the drawer contains both the current roster and the
# candidate list, so the player can see "the studio is alive" from day one
# and hire a second person right after the start.
func _refresh_team_btn_state() -> void:
	if _hud_team_btn == null:
		return
	_hud_team_btn.disabled = false
	_hud_team_btn.modulate.a = 1.0
	_hud_team_btn.tooltip_text = "Команда студии: кто сейчас работает + доступные кандидаты.\nНанять можно в любой момент — если есть деньги.\n\nEsc — закрыть."


# Move _hire_section_wrap from _setup_panel into the team drawer.
# Called after _build_setup_drawer + _build_team_drawer.
# _hire_section_wrap is created in _build_setup_panel and parented to
# _setup_panel; here we lift it into the team drawer's content VBox.
func _relocate_hire_section() -> void:
	if _hire_section_wrap == null or _team_drawer == null:
		return
	# Find the content VBoxContainer in team_drawer (3rd child: VBoxContainer → ScrollContainer → VBoxContainer).
	var scroll: ScrollContainer = null
	for child in _team_drawer.get_children():
		if child is VBoxContainer:
			for sub in child.get_children():
				if sub is ScrollContainer:
					scroll = sub
					break
	if scroll == null:
		return
	var content: VBoxContainer = null
	for child in scroll.get_children():
		if child is VBoxContainer:
			content = child
			break
	if content == null:
		return
	# Separator between the roster and the hire section.
	var sep := HSeparator.new()
	content.add_child(sep)
	# Re-parent _hire_section_wrap.
	if _hire_section_wrap.get_parent() != null:
		_hire_section_wrap.get_parent().remove_child(_hire_section_wrap)
	_hire_section_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_hire_section_wrap)


# Closes every drawer except the named one.
func _close_other_drawers(except_name: String) -> void:
	if except_name != "setup" and _setup_drawer_visible:
		_setup_drawer_visible = false
		_setup_drawer_tween = _drawer_fade(_setup_drawer, false, _setup_drawer_tween)
	if except_name != "team" and _team_drawer_visible:
		_team_drawer_visible = false
		_team_drawer_tween = _drawer_fade(_team_drawer, false, _team_drawer_tween)
	if except_name != "upgrades" and _upgrades_drawer_visible:
		_upgrades_drawer_visible = false
		_upgrades_drawer_tween = _drawer_fade(_upgrades_drawer, false, _upgrades_drawer_tween)
	if except_name != "budget" and _budget_popup_visible:
		_budget_popup_visible = false
		if _budget_popup != null:
			_budget_popup.visible = false


# Speed bar was removed; _release_button / _speed_status_label /
# _speed_hint_label are created free-floating (not in the visible layout).
# Existing code accesses them by member name without uniform null checks,
# so we keep instances alive. _release_button is later added to project_modal.
# The wobble timer is set up for the HUD log button.
func _build_speed_bar_offscreen() -> void:
	_speed_status_label = Label.new()
	_speed_status_label.theme_type_variation = "small"
	_speed_status_label.text = ""
	_hidden_storage.add_child(_speed_status_label)

	_speed_hint_label = Label.new()
	_speed_hint_label.theme_type_variation = "small"
	_speed_hint_label.text = ""
	_hidden_storage.add_child(_speed_hint_label)

	# Wobble timer for the HUD log button.
	_log_wobble_timer = Timer.new()
	_log_wobble_timer.wait_time = 4.0
	_log_wobble_timer.one_shot = false
	_log_wobble_timer.autostart = false
	_log_wobble_timer.timeout.connect(_on_log_wobble_tick)
	add_child(_log_wobble_timer)

	# _release_button is created but not parented here — project_modal adds it
	# later. We store it in _hidden_storage so _release_button.pressed.connect
	# in _ready doesn't blow up on null.
	_release_button = Button.new()
	_release_button.text = "Выпустить игру"
	_release_button.disabled = true
	_hidden_storage.add_child(_release_button)


# Log drawer — bottom overlay, PRESET_BOTTOM_WIDE, hidden by default.
# Toggle slides it over the main zone without resizing the frame.
func _build_log_drawer() -> void:
	_log_drawer = PanelContainer.new()
	_log_drawer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_log_drawer.offset_top = -300.0
	# The speed bar is gone, so the drawer can extend almost to the bottom
	# of the screen with minimal padding.
	_log_drawer.offset_bottom = -float(Spacing.SPACE_4)
	_log_drawer.offset_left = float(Spacing.SPACE_4)
	_log_drawer.offset_right = -float(Spacing.SPACE_4)
	_log_drawer.visible = false
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_2)
	_log_drawer.add_child(inner)
	# The log used to be unreadable (dark text on dark background). Header is
	# now a row "LOG … ✕", and TextEdit has an explicit paper bg + ink text +
	# ink selection. Paper+ink design system enforced.
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	inner.add_child(header_row)
	var header := Label.new()
	header.text = "ЖУРНАЛ"
	header.theme_type_variation = "caps"
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(header)
	var log_close_btn := Button.new()
	log_close_btn.text = "✕"
	log_close_btn.focus_mode = Control.FOCUS_NONE
	log_close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	log_close_btn.tooltip_text = "Закрыть журнал (Esc или повторное нажатие кнопки в HUD)"
	log_close_btn.pressed.connect(_on_log_drawer_toggle)
	header_row.add_child(log_close_btn)
	_log_text = TextEdit.new()
	_log_text.editable = false
	_log_text.scroll_fit_content_height = false
	_log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_text.custom_minimum_size = Vector2(0, 220)
	# Contrast: pale paper + dark ink. Without overrides TextEdit inherits the
	# system dark background and text becomes unreadable.
	var log_bg := StyleBoxFlat.new()
	log_bg.bg_color = Colors.PAPER_2
	log_bg.set_border_width_all(1)
	log_bg.border_color = Colors.INK_FAINT
	log_bg.corner_radius_top_left = Spacing.R_SM
	log_bg.corner_radius_top_right = Spacing.R_SM
	log_bg.corner_radius_bottom_left = Spacing.R_SM
	log_bg.corner_radius_bottom_right = Spacing.R_SM
	log_bg.content_margin_left = Spacing.SPACE_3
	log_bg.content_margin_right = Spacing.SPACE_3
	log_bg.content_margin_top = Spacing.SPACE_2
	log_bg.content_margin_bottom = Spacing.SPACE_2
	_log_text.add_theme_stylebox_override("normal", log_bg)
	_log_text.add_theme_stylebox_override("focus", log_bg)
	_log_text.add_theme_stylebox_override("read_only", log_bg)
	_log_text.add_theme_color_override("font_color", Colors.INK)
	_log_text.add_theme_color_override("font_readonly_color", Colors.INK)
	_log_text.add_theme_color_override("font_selected_color", Colors.PAPER)
	_log_text.add_theme_color_override("selection_color", Colors.INK_SOFT)
	_log_text.add_theme_color_override("caret_color", Colors.INK)
	_log_text.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	inner.add_child(_log_text)


# Calm HUD button style migrated to the "Calm" theme variation. The wrapper
# stays as a thin shim so any leftover call sites keep working — they simply
# set the variation. If the theme has no "Calm" variation defined, Godot
# silently falls back to the base Button style.
func _apply_calm_hud_button_style(btn: Button) -> void:
	btn.theme_type_variation = "Calm"


# Builds a chip — PanelContainer wrapper around a Label.
# Uses the "ChipHUD" theme_type_variation — thin stylebox without sticker
# shadow and with R_SM corners. See UIThemeBuilder._make_chip_stylebox.
func _make_chip(content: Control) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.theme_type_variation = "ChipHUD"
	chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_child(content)
	return chip


# Speed control button handler. Sets speed + refreshes the highlighted state.
# _saved_speed_idx remembers the chosen index — if the player picked ⏸ and
# kept it, time will not resume on its own after modals close.
func _on_speed_pressed(idx: int) -> void:
	if idx < 0 or idx >= SPEED_VALUES.size():
		return
	_saved_speed_idx = idx
	TimeManager.set_speed(SPEED_VALUES[idx])
	_refresh_speed_buttons_state()


# Highlight the active speed button (MUSTARD_TINT bg + MUSTARD_2 border 2px).
# Inactive buttons fall back to the flat default. Stylebox override applies
# to all visual states.
func _refresh_speed_buttons_state() -> void:
	for i in _speed_buttons.size():
		var btn: Button = _speed_buttons[i]
		var is_active: bool = (i == _saved_speed_idx)
		if is_active:
			var sb := _make_speed_active_stylebox()
			btn.add_theme_stylebox_override("normal", sb)
			btn.add_theme_stylebox_override("hover", sb)
			btn.add_theme_stylebox_override("pressed", sb)
			btn.add_theme_stylebox_override("focus", sb)
			btn.add_theme_color_override("font_color", Colors.INK)
		else:
			btn.remove_theme_stylebox_override("normal")
			btn.remove_theme_stylebox_override("hover")
			btn.remove_theme_stylebox_override("pressed")
			btn.remove_theme_stylebox_override("focus")
			btn.remove_theme_color_override("font_color")
	# Caption "×N" / "pause" below the speed buttons.
	if _speed_caption_label != null and _saved_speed_idx >= 0 and _saved_speed_idx < SPEED_CAPTIONS.size():
		_speed_caption_label.text = SPEED_CAPTIONS[_saved_speed_idx]


func _make_speed_active_stylebox() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.MUSTARD_TINT
	sb.border_color = Colors.MUSTARD_2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	sb.content_margin_left = Spacing.SPACE_2
	sb.content_margin_right = Spacing.SPACE_2
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	return sb


# Toggle the log drawer.
func _on_log_drawer_toggle() -> void:
	_log_drawer_visible = not _log_drawer_visible
	_log_drawer_tween = _drawer_fade(_log_drawer, _log_drawer_visible, _log_drawer_tween)
	# Opening the drawer resets the unread counter and hides the badge.
	if _log_drawer_visible:
		_log_unread_count = 0
		_refresh_log_badge()


# C3: routes a Feedback.toast affordance click to the appropriate UI panel.
# We deliberately keep the routing table small — only ids we actually emit
# from feedback_layer.gd or that have an obvious destination.
func _on_feedback_open_requested(open_id: String) -> void:
	match open_id:
		"era":
			# No dedicated era panel — surface the era ribbon by re-firing the
			# wash with the current era id (cheap, same animation the wash
			# itself uses on era change).
			var era_id: String = String(EraManager.current_era().get("id", ""))
			if era_id != "":
				_play_era_wash(era_id)
		"feed_journal":
			# The collapsed folder asks for the full log — reuse the log drawer.
			if not _log_drawer_visible:
				_on_log_drawer_toggle()
		"team":
			if not _team_drawer_visible:
				_on_team_drawer_toggle()
		_:
			# Unknown id — fall back to opening the log so the player gets
			# something instead of nothing.
			if not _log_drawer_visible:
				_on_log_drawer_toggle()


# Builds a design-system panel card and returns the inner VBoxContainer.
# The PanelContainer wrapper is reachable via `.get_meta("card")`. The
# title uses `theme_type_variation = "caps"` (ALL-CAPS, Unbounded style).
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


# Returns the card wrapper for visibility/positioning.
func _card_of(content_panel: VBoxContainer) -> PanelContainer:
	return content_panel.get_meta("card")


# Employee avatar: round portrait (TextureRect with PortraitSvg) + stage dot.
# If the SVG is missing — fallback to a coloured circle with the first letter of the name.
const AVATAR_SVGS: Array[String] = [
	"res://assets/characters/alisa.svg",
	"res://assets/characters/anya.svg",
	"res://assets/characters/dima.svg",
	"res://assets/characters/igor.svg",
]

func _avatar_svg_for(employee_id: String) -> String:
	# Stable avatar choice via id hash.
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return AVATAR_SVGS[h % AVATAR_SVGS.size()]


func _make_avatar(employee_id: String, employee_name: String, size: int = 48, stage_dot: String = "") -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(size, size)
	# Background — paper-3 disc behind the avatar.
	var bg := ColorRect.new()
	bg.color = Colors.PAPER_3
	bg.size = Vector2(size, size)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(bg)
	# Current era resolved once per row — used by both the shader pass and
	# the (optional) aging overlay for team members.
	var current_era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	# DS15: per-era canon portrait wins over the legacy SVG + ERA_TREAT path.
	# canon_id is resolved from the live team first, then the hiring pool —
	# hiring cards still get era-correct portraits before the candidate is hired.
	var canon_id: String = _canon_id_for(employee_id)
	var canon_tex: Texture2D = null
	if canon_id != "":
		canon_tex = EraPortrait.texture_for(canon_id, current_era_id)
	if canon_tex != null:
		var tex := TextureRect.new()
		tex.texture = canon_tex
		if EraPortrait.is_pixel_era(current_era_id):
			tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.size = Vector2(size, size)
		tex.set_anchors_preset(Control.PRESET_FULL_RECT)
		wrap.add_child(tex)
	else:
		# Legacy SVG portrait; otherwise — first letter of the name.
		var svg_path: String = _avatar_svg_for(employee_id)
		if ResourceLoader.exists(svg_path):
			var tex := TextureRect.new()
			tex.texture = load(svg_path)
			tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex.size = Vector2(size, size)
			tex.set_anchors_preset(Control.PRESET_FULL_RECT)
			wrap.add_child(tex)
			# P35 era treatment — applies to candidates and team members alike, so
			# the hiring panel previews how the face will read in the current era.
			EraAvatarTreat.apply_to(tex, current_era_id)
		else:
			var lbl := Label.new()
			lbl.theme_type_variation = "h3"
			lbl.text = employee_name.substr(0, 1).to_upper() if not employee_name.is_empty() else "?"
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
			wrap.add_child(lbl)
	# P35 — aging overlay only for actual team members (candidates have no
	# hired_era_id yet, so attach_age_overlay would skip anyway, but the team
	# lookup avoids even constructing the parameters).
	var team_emp: Employee = _find_team_member_by_id(employee_id)
	if team_emp != null:
		EraAvatarTreat.attach_age_overlay(wrap, team_emp, current_era_id, size)
	# Ink border isn't easily done through ColorRect; would need a custom _draw
	# on the Control or a PanelContainer with a round stylebox border. For
	# now SVG + paper background is enough; the border lives on the card.
	# Stage dot (bottom-right corner).
	if stage_dot != "":
		var dot_size: int = max(10, int(float(size) / 4.0))
		var dot := ColorRect.new()
		dot.color = Colors.for_stage(stage_dot)
		dot.size = Vector2(dot_size, dot_size)
		dot.position = Vector2(size - dot_size, size - dot_size)
		wrap.add_child(dot)
	return wrap


# P35 helper — linear scan over GameState.team. Used by _make_avatar to decide
# whether to attach the aging overlay (candidates have no hired_era_id). Team
# arrays in this game stay tiny (<= ~10), so a scan is cheaper than a map.
func _find_team_member_by_id(emp_id: String) -> Employee:
	if emp_id == "":
		return null
	for emp in GameState.team:
		if emp != null and emp.id == emp_id:
			return emp
	return null


# DS15 helper — resolves canon_id for both hired team members and live hiring
# candidates. Hired employees keep canon_id on the Employee instance; raw
# candidates live as Dictionaries in HiringManager.candidates(). Returns ""
# when neither lookup finds the id (legacy saves, dynamic hires, etc.) so the
# caller can fall back to the SVG + ERA_TREAT path.
func _canon_id_for(employee_id: String) -> String:
	if employee_id == "":
		return ""
	var team_emp: Employee = _find_team_member_by_id(employee_id)
	if team_emp != null and "canon_id" in team_emp:
		return String(team_emp.canon_id)
	for c in HiringManager.candidates():
		if typeof(c) != TYPE_DICTIONARY:
			continue
		if String(c.get("id", "")) == employee_id:
			return String(c.get("canon_id", ""))
	return ""


# Era bar (HUD): pill with a coloured dot + era name.
func _make_era_bar() -> PanelContainer:
	var pill := PanelContainer.new()
	var pill_box := HBoxContainer.new()
	pill_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	# Coloured dot — ColorRect 10×10 with an ink border.
	_era_dot = ColorRect.new()
	_era_dot.custom_minimum_size = Vector2(10, 10)
	_era_dot.color = Colors.MUSTARD
	pill_box.add_child(_era_dot)
	_era_label = Label.new()
	_era_label.theme_type_variation = "caps"
	_era_label.text = "—"
	pill_box.add_child(_era_label)
	pill.add_child(pill_box)
	# Pill stylebox — specific to the era bar (paper + pill radius).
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
	# "New IP / Sequel" choice.
	# Phrased as a question ("What are you cooking up?") rather than a form
	# label ("Project type"). The player answers, doesn't fill a form.
	var ip_row := HBoxContainer.new()
	panel.add_child(ip_row)
	var ip_label := Label.new()
	ip_label.text = "Что задумываешь?"
	ip_row.add_child(ip_label)
	_ip_choice_button = OptionButton.new()
	ip_row.add_child(_ip_choice_button)
	_ip_status_label = Label.new()
	_ip_status_label.text = ""
	# Min 200 + autowrap. Without this the label drags _left_column min to
	# 400+ and overrides the 3:5:3 stretch_ratio.
	_ip_status_label.custom_minimum_size = Vector2(200, 0)
	_ip_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ip_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_row.add_child(_ip_status_label)
	_ip_choice_button.item_selected.connect(_on_ip_choice_changed)

	var choices := HBoxContainer.new()
	panel.add_child(choices)
	_genre_pick = _add_labeled_picker(choices, "Жанр:")
	_theme_pick = _add_labeled_picker(choices, "Тема:")
	_console_pick = _add_labeled_picker(choices, "Консоль:")
	# item_selected → recompute colour marks on the two other pickers
	# treating the just-changed picker as the anchor.
	_genre_pick.item_selected.connect(_on_picker_item_selected.bind("genre"))
	_theme_pick.item_selected.connect(_on_picker_item_selected.bind("theme"))
	_console_pick.item_selected.connect(_on_picker_item_selected.bind("console"))

	# Hint label below the pickers — word-form fit (no percentages or numbers).
	# Grey INK_SOFT, small font.
	_picker_hint_label = Label.new()
	_picker_hint_label.theme_type_variation = "small"
	_picker_hint_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_picker_hint_label.text = ""
	_picker_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_picker_hint_label)
	# "Why the genre is locked" hint label below the picker block.
	# Hidden for "New IP"; for "Sequel" shows the franchise name and genre.
	# Answers the player's question "why can't I change the genre".
	_genre_lock_label = Label.new()
	_genre_lock_label.theme_type_variation = "small"
	_genre_lock_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_genre_lock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_genre_lock_label.visible = false
	panel.add_child(_genre_lock_label)

	# Era-aware focus UI. The Dawn era shows 3 sliders (Gameplay/Graphics/Sound);
	# 16-bit+ shows 5 (+Story/World). Presets are also era-dependent: 3 in
	# Dawn ("Arcade action / Calm puzzle / Minimalism"), 5+ in 16-bit+
	# ("Careful balance / Strong mechanic / Rich presentation / Story-driven
	# RPG / Big world"). Backend state — the original 4 HSliders in
	# _focus_sliders[stage] — lives in hidden_storage and is written
	# programmatically from the era-aware UI via _push_focus_to_backend.
	var focus_title := Label.new()
	focus_title.text = "Куда положим силы команды?"
	focus_title.theme_type_variation = "caps"
	panel.add_child(focus_title)
	_focus_era_root = VBoxContainer.new()
	_focus_era_root.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(_focus_era_root)
	# Backend state: 4 HSliders, not shown to the player. Lives in
	# hidden_storage and serves as the single source of truth for
	# _collect_focus_weights and _apply_focus_preset (programmatic writes
	# from the era-aware UI).
	_focus_custom_wrap = VBoxContainer.new()
	_focus_custom_wrap.visible = false
	panel.add_child(_focus_custom_wrap)
	var focus_grid := GridContainer.new()
	focus_grid.columns = 3
	_focus_custom_wrap.add_child(focus_grid)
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
	# Initial era-aware render — presets + sliders for the current era.
	_rebuild_focus_section_for_era()

	# Project title input. Default — autogenerated "Project #N" as
	# placeholder_text. If the player typed nothing — text == "" → fall back
	# to the autogen. max_length = MAX_TITLE_LENGTH (32) to keep the kicker
	# strip from tearing.
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	var title_lbl := Label.new()
	title_lbl.text = "Название:"
	title_lbl.theme_type_variation = "body"
	title_lbl.custom_minimum_size = Vector2(80, 0)
	title_row.add_child(title_lbl)
	_title_input = LineEdit.new()
	_title_input.max_length = MAX_TITLE_LENGTH
	_title_input.placeholder_text = "Проект #%d" % (GameState.released_games.size() + 1)
	_title_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_input.tooltip_text = "Название вашей игры. Оставьте пустым — подставится автоматически."
	# LineEdit styled to the paper+ink design system. The default system
	# LineEdit doesn't blend into the warm-paper drawer background.
	# PAPER_2 bg + INK_FAINT border 1px + R_MD corner matches the panel card.
	var le_normal := StyleBoxFlat.new()
	le_normal.bg_color = Colors.PAPER_2
	le_normal.border_color = Colors.INK_FAINT
	le_normal.set_border_width_all(1)
	le_normal.set_corner_radius_all(Spacing.R_MD)
	le_normal.content_margin_left = float(Spacing.SPACE_2)
	le_normal.content_margin_right = float(Spacing.SPACE_2)
	le_normal.content_margin_top = float(Spacing.SPACE_1)
	le_normal.content_margin_bottom = float(Spacing.SPACE_1)
	_title_input.add_theme_stylebox_override("normal", le_normal)
	var le_focus := StyleBoxFlat.new()
	le_focus.bg_color = Colors.PAPER_2
	le_focus.border_color = Colors.MUSTARD
	le_focus.set_border_width_all(2)
	le_focus.set_corner_radius_all(Spacing.R_MD)
	le_focus.content_margin_left = float(Spacing.SPACE_2)
	le_focus.content_margin_right = float(Spacing.SPACE_2)
	le_focus.content_margin_top = float(Spacing.SPACE_1)
	le_focus.content_margin_bottom = float(Spacing.SPACE_1)
	_title_input.add_theme_stylebox_override("focus", le_focus)
	_title_input.add_theme_color_override("font_placeholder_color", Colors.INK_SOFT)
	# Typed text uses full INK (defaults were INK_FAINT — unreadable on
	# the paper background). Size 18px (FS_H3) so input reads bigger than
	# the hint texts.
	_title_input.add_theme_color_override("font_color", Colors.INK)
	_title_input.add_theme_font_size_override("font_size", Spacing.FS_H3)
	title_row.add_child(_title_input)
	panel.add_child(title_row)

	_start_button = Button.new()
	_start_button.text = "Начать проект ($ %d)" % int(ProjectManager.PROJECT_START_COST)
	# Tooltip explains what the up-front fee covers.
	_start_button.tooltip_text = "Стартовый взнос покрывает первичные расходы:\nдизайн-концепт, прототип, пейпер-работы.\n\nОсновная стоимость проекта — payroll команды\nза время разработки (см. карточку БЮДЖЕТ)."
	panel.add_child(_start_button)

	# Hire section in its own wrapper. In Tier 0 — visibility=false (only
	# TYPE/GENRE/THEME/CONSOLE/FOCUS/START_BTN are shown). After the first
	# release `_refresh_tutorial_unlocks` reveals it.
	_hire_section_wrap = VBoxContainer.new()
	_hire_section_wrap.add_theme_constant_override("separation", Spacing.SPACE_2)
	_hire_section_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(_hire_section_wrap)
	# Hire title — warm "Кандидаты ждут" + dynamic "N желающих" counter.
	# The player sees there are many open slots and doesn't assume hiring
	# is locked.
	_hire_title_label = Label.new()
	_hire_title_label.text = "Кандидаты ждут"
	_hire_title_label.theme_type_variation = "caps"
	_hire_section_wrap.add_child(_hire_title_label)
	_hire_count_label = Label.new()
	_hire_count_label.theme_type_variation = "small"
	_hire_count_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_hire_count_label.text = ""
	_hire_section_wrap.add_child(_hire_count_label)
	# HiringPile — tactile card stack on top of the flat list. Cards are
	# draggable into the studio AND have a "Hire" button.
	_hiring_pile = HiringPileScript.new()
	_hiring_pile.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hiring_pile.candidate_hired.connect(_on_pile_candidate_hired)
	_hire_section_wrap.add_child(_hiring_pile)
	# Separator between pile and the flat list.
	var sep_lbl := Label.new()
	sep_lbl.text = "— или из списка ниже —"
	sep_lbl.add_theme_font_size_override("font_size", 9)
	sep_lbl.add_theme_color_override("font_color", Color(0.55, 0.50, 0.40))
	sep_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hire_section_wrap.add_child(sep_lbl)
	# Inner scroll — paginates only the list (ScrollContainer policy).
	# min_height = 360 + SIZE_EXPAND_FILL vertical so candidates at the
	# bottom remain clickable (the scroll can reach them).
	var hire_scroll := ScrollContainer.new()
	hire_scroll.custom_minimum_size = Vector2(0, 260)
	hire_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hire_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	hire_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_hire_section_wrap.add_child(hire_scroll)
	_hire_list = VBoxContainer.new()
	_hire_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hire_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hire_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	hire_scroll.add_child(_hire_list)


func _add_labeled_picker(parent: Container, text: String) -> OptionButton:
	var lbl := Label.new()
	lbl.text = text
	parent.add_child(lbl)
	var picker := OptionButton.new()
	parent.add_child(picker)
	return picker


# =============================================================================
# Focus preset cards (balanced / gameplay-focus / art-and-sound)
# + a collapsible "custom" block with sliders for fine control.
# =============================================================================

# Exact preset weights (normalised to 1.0).
const _FOCUS_PRESETS: Dictionary = {
	"balanced": {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25},
	"gameplay": {"design": 0.40, "code": 0.40, "art": 0.10, "sound": 0.10},
	"art_sound": {"design": 0.10, "code": 0.10, "art": 0.40, "sound": 0.40},
}


# Preset card — PanelContainer with title (caps) + subtitle (xs, INK_SOFT).
# Active card = MUSTARD_TINT bg + MUSTARD_2 2px border (speed-active style).
func _make_focus_preset_card(preset_id: String, title: String, subtitle: String) -> PanelContainer:
	var card := PanelContainer.new()
	# Min width 80, not 160. Three cards in an HBox with separation forced
	# a hard ~500 floor on the left column and broke stretch_ratio. 80px
	# lets the column compress; EXPAND_FILL lets it grow on wide windows.
	# Text autowraps — readable even at 100-120px width.
	card.custom_minimum_size = Vector2(80, 60)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _make_focus_preset_normal_stylebox())
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(vbox)
	var title_lbl := Label.new()
	title_lbl.text = title
	title_lbl.theme_type_variation = "caps"
	title_lbl.add_theme_color_override("font_color", Colors.INK)
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(title_lbl)
	var sub_lbl := Label.new()
	sub_lbl.text = subtitle
	sub_lbl.theme_type_variation = "xs"
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sub_lbl)
	# PanelContainer doesn't fire pressed; lay a transparent button over it.
	var click_btn := Button.new()
	click_btn.flat = true
	click_btn.focus_mode = Control.FOCUS_NONE
	click_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	click_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	click_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	click_btn.pressed.connect(_on_focus_preset_pressed.bind(preset_id))
	card.add_child(click_btn)
	_focus_preset_buttons[preset_id] = card
	return card


func _make_focus_preset_normal_stylebox() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	return sb


func _make_focus_preset_active_stylebox() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.MUSTARD_TINT
	sb.border_color = Colors.MUSTARD_2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	return sb


# Refreshes styleboxes for the 3 preset cards. Active — mustard; others — paper.
# `_focus_preset_active == ""` means "custom choice" — all 3 stay paper.
func _refresh_focus_preset_styles() -> void:
	for preset_id in _focus_preset_buttons.keys():
		var card: PanelContainer = _focus_preset_buttons[preset_id]
		if card == null:
			continue
		var sb: StyleBoxFlat
		if preset_id == _focus_preset_active:
			sb = _make_focus_preset_active_stylebox()
		else:
			sb = _make_focus_preset_normal_stylebox()
		card.add_theme_stylebox_override("panel", sb)


# Preset card click — apply weights to sliders, mark active.
# Reads from the era-aware `_FOCUS_PRESETS_RUNTIME` so era-specific presets
# ("Story RPG", "Big World") also apply the meta fields (story/world emphasis).
func _on_focus_preset_pressed(preset_id: String) -> void:
	if not _FOCUS_PRESETS_RUNTIME.has(preset_id) and not _FOCUS_PRESETS.has(preset_id):
		return
	_focus_preset_active = preset_id
	_apply_focus_preset(preset_id)
	_refresh_focus_preset_styles()


# Programmatically applies preset weights to the sliders. Uses the
# `_focus_preset_internal_change` guard so `_on_focus_changed` doesn't reset
# the highlight. Era-aware presets are read from _FOCUS_PRESETS_RUNTIME
# (which includes the story/world emphasis meta for narrative eras).
func _apply_focus_preset(preset_id: String) -> void:
	var weights: Dictionary = {}
	var meta: Dictionary = {}
	if _FOCUS_PRESETS_RUNTIME.has(preset_id):
		var rt: Dictionary = _FOCUS_PRESETS_RUNTIME[preset_id]
		weights = Dictionary(rt.get("weights", {}))
		meta = Dictionary(rt.get("meta", {}))
	elif _FOCUS_PRESETS.has(preset_id):
		# Fallback to the legacy const (in case this is invoked pre-rebuild).
		weights = Dictionary(_FOCUS_PRESETS.get(preset_id, {}))
	_focus_preset_internal_change = true
	for stage in STAGES:
		var slider: HSlider = _focus_sliders.get(stage)
		if slider != null:
			slider.value = float(weights.get(stage, 0.25))
		var lbl: Label = _focus_value_labels.get(stage)
		if lbl != null:
			lbl.text = "%.2f" % float(weights.get(stage, 0.25))
	# Apply meta — story/world emphasis (for narrative eras).
	_focus_meta_story_emphasis = float(meta.get("story", 0.0))
	_focus_meta_world_emphasis = float(meta.get("world", 0.0))
	_focus_preset_internal_change = false
	# Sync the era-aware UI sliders to the new backend values.
	_sync_focus_ui_from_backend()
	# Budget card needs to recompute the forecast.
	_mark_budget_dirty()


# Toggle: show/hide the "custom" block (era-aware sliders).
# The slider block now lives inside the era-aware root — toggle flips
# the visibility of the inner VBox `_focus_era_sliders_wrap`.
func _on_focus_custom_toggle_pressed() -> void:
	_focus_custom_visible = not _focus_custom_visible
	var wrap_node: Node = _focus_era_root.find_child("EraSlidersWrap", false, false) if _focus_era_root != null else null
	if wrap_node is Control:
		(wrap_node as Control).visible = _focus_custom_visible
	if _focus_custom_toggle_btn != null:
		_focus_custom_toggle_btn.text = "▴ скрыть" if _focus_custom_visible else "⌃ свой выбор ▾"


# Era-aware focus slots.
# Returns the list of UI slots for the current era. Each slot:
#   id: unique slot identifier (key into _focus_ui_sliders)
#   label: caption shown to the player
#   stage: the real STAGE from project.gd (for direct-route slots)
#   meta: UI-shadow field name ("story" / "world") for the "Story" / "World" slots
#   share: fraction of the merged slot (for "Gameplay": design = 0.5, code = 0.5)
# Dawn: 3 visible sliders. "Gameplay" merges design+code 50/50.
# 16-bit+: 5 visible. "Story" (shadow ×design) and "World" (shadow ×art) are added.
func _focus_slots_for_era(era_id: String) -> Array:
	var slots: Array = []
	# "Gameplay" slot (design + code at 50/50).
	slots.append({"id": "gameplay", "label": "Геймплей", "stage": "design", "share": 0.5, "co_stage": "code", "co_share": 0.5})
	# "Graphics" slot.
	slots.append({"id": "graphics", "label": "Графика", "stage": "art", "share": 1.0})
	# "Sound" slot.
	slots.append({"id": "sound", "label": "Звук", "stage": "sound", "share": 1.0})
	if era_id != "era_dawn" and era_id != "era_8bit":
		# From 16-bit on — narrative slots are added (UI-shadow weights, not real STAGES).
		slots.append({"id": "story", "label": "Сюжет", "meta": "story"})
		slots.append({"id": "world", "label": "Мир", "meta": "world"})
	return slots


# Era-specific presets.
# Dawn: 3 presets tinted to the era (arcade action, calm puzzle, minimalism).
# 8-bit: same 3 as Dawn — transition era.
# 16-bit+: 5 presets — the standard 3 plus Story RPG and Big World.
# Each preset → {"weights": {stage:val for 4 STAGES}, "meta": {story:?, world:?}}
func _focus_presets_for_era(era_id: String) -> Array:
	var presets: Array = []
	if era_id == "era_dawn":
		# Dawn — arcade names.
		presets.append({
			"id": "arcade",
			"title": "Аркадный экшн",
			"subtitle": "Быстро бегаем, ярко стреляем.\nКод и арт — приоритет.",
			"weights": {"design": 0.20, "code": 0.40, "art": 0.30, "sound": 0.10},
		})
		presets.append({
			"id": "puzzle",
			"title": "Мирный паззл",
			"subtitle": "Тихая логика и сетка.\nДизайн рулит, звука почти нет.",
			"weights": {"design": 0.50, "code": 0.30, "art": 0.15, "sound": 0.05},
		})
		presets.append({
			"id": "minimal",
			"title": "Минимализм",
			"subtitle": "Всё поровну — гаражный почерк.\nНикого не подведёшь.",
			"weights": {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25},
		})
	elif era_id == "era_8bit":
		# 8-bit — transition set (same three, different names).
		presets.append({
			"id": "arcade",
			"title": "Аркадный экшн",
			"subtitle": "Картриджи, спрайты, тёплый чиптюн.\nКод и арт впереди.",
			"weights": {"design": 0.20, "code": 0.40, "art": 0.30, "sound": 0.10},
		})
		presets.append({
			"id": "puzzle",
			"title": "Головоломка-долгожитель",
			"subtitle": "Простой принцип, тысяча уровней.\nДизайн и код тащат.",
			"weights": {"design": 0.40, "code": 0.40, "art": 0.10, "sound": 0.10},
		})
		presets.append({
			"id": "balanced",
			"title": "Аккуратное равновесие",
			"subtitle": "Команда поровну тратится на всё.\nБезопасный почерк.",
			"weights": {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25},
		})
	else:
		# 16-bit and beyond — five presets (with narrative).
		presets.append({
			"id": "balanced",
			"title": "Аккуратное равновесие",
			"subtitle": "Команда поровну тратится на всё.\nБезопасный почерк.",
			"weights": {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25},
			"meta": {"story": 0.0, "world": 0.0},
		})
		presets.append({
			"id": "gameplay",
			"title": "Сильная механика",
			"subtitle": "Дизайн и код — приоритет.\nДля игроков, что любят «играется».",
			"weights": {"design": 0.40, "code": 0.40, "art": 0.10, "sound": 0.10},
			"meta": {"story": 0.0, "world": 0.0},
		})
		presets.append({
			"id": "art_sound",
			"title": "Богатая презентация",
			"subtitle": "Картинка и звук — впереди.\nЗапомнят взглядом и слухом.",
			"weights": {"design": 0.10, "code": 0.10, "art": 0.40, "sound": 0.40},
			"meta": {"story": 0.0, "world": 0.0},
		})
		presets.append({
			"id": "story_rpg",
			"title": "Сюжетная RPG",
			"subtitle": "Сюжет ведёт игру.\nДизайн + сильный нарратив.",
			"weights": {"design": 0.35, "code": 0.25, "art": 0.25, "sound": 0.15},
			"meta": {"story": 0.85, "world": 0.30},
		})
		presets.append({
			"id": "big_world",
			"title": "Большой мир",
			"subtitle": "Простор и атмосфера.\nАрт правит, мир дышит.",
			"weights": {"design": 0.15, "code": 0.15, "art": 0.45, "sound": 0.25},
			"meta": {"story": 0.30, "world": 0.85},
		})
	return presets


# Rebuilds _focus_era_root contents for the current era. Called:
#   * once from _build_setup_panel (initial render)
#   * from _show_setup_panel on drawer open (if the era changed)
#   * from _on_year_changed_for_focus (era_bump in the background)
func _rebuild_focus_section_for_era() -> void:
	if _focus_era_root == null:
		return
	var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	if era_id == _focus_era_current and _focus_era_root.get_child_count() > 0:
		return
	_focus_era_current = era_id
	# Clear previous render.
	for child in _focus_era_root.get_children():
		child.queue_free()
	_focus_preset_buttons.clear()
	_focus_ui_sliders.clear()
	_focus_ui_value_labels.clear()
	# 1. Preset row — era-specific card set.
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	_focus_era_root.add_child(preset_row)
	var presets: Array = _focus_presets_for_era(era_id)
	for p in presets:
		preset_row.add_child(_make_focus_preset_card(
			String(p.get("id", "")),
			String(p.get("title", "")),
			String(p.get("subtitle", "")),
		))
	_FOCUS_PRESETS_RUNTIME = _build_runtime_preset_map(presets)
	# 2. "Custom choice" toggle.
	_focus_custom_toggle_btn = Button.new()
	_focus_custom_toggle_btn.text = "⌃ свой выбор ▾" if not _focus_custom_visible else "▴ скрыть"
	_focus_custom_toggle_btn.flat = true
	_focus_custom_toggle_btn.focus_mode = Control.FOCUS_NONE
	_focus_custom_toggle_btn.pressed.connect(_on_focus_custom_toggle_pressed)
	_focus_era_root.add_child(_focus_custom_toggle_btn)
	# 3. Era-aware sliders (3 in Dawn, 5 in 16-bit+).
	var sliders_wrap := VBoxContainer.new()
	sliders_wrap.name = "EraSlidersWrap"
	sliders_wrap.add_theme_constant_override("separation", Spacing.SPACE_2)
	sliders_wrap.visible = _focus_custom_visible
	_focus_era_root.add_child(sliders_wrap)
	var era_grid := GridContainer.new()
	era_grid.columns = 3
	era_grid.add_theme_constant_override("h_separation", Spacing.SPACE_2)
	era_grid.add_theme_constant_override("v_separation", Spacing.SPACE_1)
	sliders_wrap.add_child(era_grid)
	var slots: Array = _focus_slots_for_era(era_id)
	for slot in slots:
		var slot_id: String = String(slot.get("id", ""))
		var name_lbl := Label.new()
		name_lbl.text = String(slot.get("label", slot_id))
		name_lbl.custom_minimum_size = Vector2(100, 0)
		era_grid.add_child(name_lbl)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.05
		slider.value = _focus_ui_default_for_slot(slot)
		slider.custom_minimum_size = Vector2(260, 0)
		era_grid.add_child(slider)
		_focus_ui_sliders[slot_id] = slider
		var val_lbl := Label.new()
		val_lbl.text = "%.0f%%" % (slider.value * 100.0)
		val_lbl.custom_minimum_size = Vector2(48, 0)
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		era_grid.add_child(val_lbl)
		_focus_ui_value_labels[slot_id] = val_lbl
		slider.value_changed.connect(_on_focus_ui_slider_changed.bind(slot_id))
	# Note for 16-bit+ — explain narrative sliders in words.
	if era_id != "era_dawn" and era_id != "era_8bit":
		var note := Label.new()
		note.text = "«Сюжет» и «Мир» — нарративный акцент: добавляют веса дизайну и арту, но не отбирают у Звука и Графики."
		note.theme_type_variation = "small"
		note.add_theme_color_override("font_color", Colors.INK_SOFT)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sliders_wrap.add_child(note)
	# Highlight the active preset.
	if _focus_preset_active != "" and not _focus_preset_buttons.has(_focus_preset_active):
		# The active preset from the previous era is missing — fall back to the first one.
		if presets.size() > 0:
			_focus_preset_active = String(presets[0].get("id", ""))
		else:
			_focus_preset_active = ""
	# Re-apply the active preset (if any) to keep things consistent.
	if _focus_preset_active != "" and _FOCUS_PRESETS_RUNTIME.has(_focus_preset_active):
		_apply_focus_preset(_focus_preset_active)
	else:
		_sync_focus_ui_from_backend()
	_refresh_focus_preset_styles()


# Default UI-slider value for a slot. Backend-stage slots pull from
# `_focus_sliders[stage]`. Meta slots ("story", "world") pull from the
# local `_focus_meta_*` fields.
func _focus_ui_default_for_slot(slot: Dictionary) -> float:
	if slot.has("meta"):
		var meta: String = String(slot.get("meta", ""))
		if meta == "story":
			return _focus_meta_story_emphasis
		if meta == "world":
			return _focus_meta_world_emphasis
		return 0.0
	# Merged slot "Gameplay" — start from the design-stage value.
	var stage: String = String(slot.get("stage", ""))
	var slider: HSlider = _focus_sliders.get(stage)
	if slider == null:
		return 0.25
	# If there's a co_stage (for the gameplay slot — code), add it.
	if slot.has("co_stage"):
		var co: String = String(slot.get("co_stage", ""))
		var co_sl: HSlider = _focus_sliders.get(co)
		if co_sl != null:
			return clamp(slider.value + co_sl.value, 0.0, 1.0)
	return slider.value


# Pushes preset weights → 4-stage backend slot + meta.
# We save the active preset in a runtime map so era rebuilds can restore
# the right weights.
var _FOCUS_PRESETS_RUNTIME: Dictionary = {}


func _build_runtime_preset_map(presets: Array) -> Dictionary:
	var out: Dictionary = {}
	for p in presets:
		var pid: String = String(p.get("id", ""))
		if pid == "":
			continue
		out[pid] = {
			"weights": Dictionary(p.get("weights", {})),
			"meta": Dictionary(p.get("meta", {})),
		}
	return out


# Reaction to a player drag on the era-aware slider.
# Stage slots write into the backend HSliders (normalising across the others).
# Meta slots update _focus_meta_story_emphasis / _world.
func _on_focus_ui_slider_changed(value: float, slot_id: String) -> void:
	if _focus_ui_internal_change:
		return
	var era_id: String = _focus_era_current if _focus_era_current != "" else String(EraManager.current_era().get("id", "era_dawn"))
	var slots: Array = _focus_slots_for_era(era_id)
	var slot: Dictionary = {}
	for s in slots:
		if String(s.get("id", "")) == slot_id:
			slot = s
			break
	if slot.is_empty():
		return
	# Update the caption.
	var val_lbl: Label = _focus_ui_value_labels.get(slot_id)
	if val_lbl != null:
		val_lbl.text = "%.0f%%" % (value * 100.0)
	# Meta slots ("Story"/"World") write into UI-shadow weights.
	if slot.has("meta"):
		var meta: String = String(slot.get("meta", ""))
		if meta == "story":
			_focus_meta_story_emphasis = value
		elif meta == "world":
			_focus_meta_world_emphasis = value
		_focus_preset_active = ""
		_refresh_focus_preset_styles()
		return
	# Stage slots — write into the backend via _focus_sliders.value.
	# For "Gameplay" the value is split 50/50 between design and code.
	_focus_preset_internal_change = true
	if slot.has("co_stage"):
		var primary: String = String(slot.get("stage", "design"))
		var co: String = String(slot.get("co_stage", "code"))
		var primary_share: float = float(slot.get("share", 0.5))
		var co_share: float = float(slot.get("co_share", 0.5))
		var p_sl: HSlider = _focus_sliders.get(primary)
		var c_sl: HSlider = _focus_sliders.get(co)
		if p_sl != null:
			p_sl.value = value * primary_share
		if c_sl != null:
			c_sl.value = value * co_share
	else:
		var stage: String = String(slot.get("stage", ""))
		var sl: HSlider = _focus_sliders.get(stage)
		if sl != null:
			sl.value = value
	# Normalise to sum 1.0 across all 4 STAGES.
	_normalize_backend_focus_sliders()
	_focus_preset_internal_change = false
	# Reset the active preset — the player went into "custom layout".
	_focus_preset_active = ""
	_refresh_focus_preset_styles()
	# Resync all UI sliders to the new backend values (without recursion).
	_sync_focus_ui_from_backend()
	_mark_budget_dirty()


# Normalises _focus_sliders to sum 1.0. Plain uniform normalisation.
func _normalize_backend_focus_sliders() -> void:
	var total: float = 0.0
	for stage in STAGES:
		var sl: HSlider = _focus_sliders.get(stage)
		if sl != null:
			total += sl.value
	if total <= 0.001:
		# Division by zero — distribute evenly.
		for stage in STAGES:
			var sl: HSlider = _focus_sliders.get(stage)
			if sl != null:
				sl.value = 1.0 / float(STAGES.size())
		return
	for stage in STAGES:
		var sl: HSlider = _focus_sliders.get(stage)
		if sl != null:
			sl.value = sl.value / total
		var lbl: Label = _focus_value_labels.get(stage)
		if lbl != null and sl != null:
			lbl.text = "%.2f" % sl.value


# Syncs the era-aware UI sliders from the backend state in _focus_sliders.
func _sync_focus_ui_from_backend() -> void:
	if _focus_ui_sliders.is_empty():
		return
	var era_id: String = _focus_era_current if _focus_era_current != "" else String(EraManager.current_era().get("id", "era_dawn"))
	var slots: Array = _focus_slots_for_era(era_id)
	_focus_ui_internal_change = true
	for slot in slots:
		var slot_id: String = String(slot.get("id", ""))
		var slider: HSlider = _focus_ui_sliders.get(slot_id)
		if slider == null:
			continue
		var new_val: float = _focus_ui_default_for_slot(slot)
		slider.value = new_val
		var val_lbl: Label = _focus_ui_value_labels.get(slot_id)
		if val_lbl != null:
			val_lbl.text = "%.0f%%" % (new_val * 100.0)
	_focus_ui_internal_change = false


func _build_upgrades_panel(panel: VBoxContainer) -> void:
	# Tech level — "Studio technology" with visible depth-of-progress.
	# Upgrading stopped being "anonymous $10k with no effect": the player
	# sees how many steps are done and how many are left to the era ceiling
	# (ladder pattern), and each step triggers a glow + toast inside
	# _on_tech_upgrade_pressed.
	var tech_block := VBoxContainer.new()
	tech_block.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(tech_block)
	var tech_row := HBoxContainer.new()
	tech_block.add_child(tech_row)
	_tech_label = Label.new()
	_tech_label.text = ""
	_tech_label.custom_minimum_size = Vector2(160, 0)
	_tech_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tech_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tech_row.add_child(_tech_label)
	_tech_button = Button.new()
	_tech_button.text = _tech_button_text()
	_tech_button.tooltip_text = "Один шаг вверх по технологиям.\nУскоряет разработку всех стадий.\nПотолок зависит от эпохи."
	_tech_button.pressed.connect(_on_tech_upgrade_pressed)
	tech_row.add_child(_tech_button)
	# Ladder of steps to the era ceiling — dots/stars instead of numbers.
	_tech_steps_row = HBoxContainer.new()
	_tech_steps_row.add_theme_constant_override("separation", Spacing.SPACE_1)
	_tech_steps_row.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tech_block.add_child(_tech_steps_row)
	# Prose hint under the ladder.
	_tech_subtitle_label = Label.new()
	_tech_subtitle_label.theme_type_variation = "small"
	_tech_subtitle_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_tech_subtitle_label.text = ""
	_tech_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tech_block.add_child(_tech_subtitle_label)
	_refresh_tech_steps()

	# Marketing campaign — wrapper VBox; placeholder in Tier 0, real content after release.
	_studio_marketing_wrap = VBoxContainer.new()
	_studio_marketing_wrap.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(_studio_marketing_wrap)
	var mk_title_lbl := Label.new()
	mk_title_lbl.text = "МАРКЕТИНГ"
	mk_title_lbl.theme_type_variation = "caps"
	_studio_marketing_wrap.add_child(mk_title_lbl)
	var mk_row := HBoxContainer.new()
	_studio_marketing_wrap.add_child(mk_row)
	_marketing_status_label = Label.new()
	_marketing_status_label.text = ""
	_marketing_status_label.custom_minimum_size = Vector2(160, 0)
	_marketing_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_marketing_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mk_row.add_child(_marketing_status_label)
	_marketing_button = Button.new()
	_marketing_button.text = "Маркетинг (+%.0f хайпа за %.0f$)" % [HypeManager.MARKETING_HYPE_BOOST, HypeManager.MARKETING_COST]
	_marketing_button.pressed.connect(_on_marketing_pressed)
	mk_row.add_child(_marketing_button)
	# Tier 0 placeholder for marketing — note label. Visible while upgrades aren't unlocked.
	var mk_notice := Label.new()
	mk_notice.text = "Маркетинговые кампании откроются после первого релиза."
	mk_notice.theme_type_variation = "small"
	mk_notice.add_theme_color_override("font_color", Colors.INK_SOFT)
	mk_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mk_notice.name = "Tier0Notice"
	_studio_marketing_wrap.add_child(mk_notice)

	# Unlocks — wrapper VBox; Tier 0 placeholder.
	_studio_unlocks_wrap = VBoxContainer.new()
	_studio_unlocks_wrap.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(_studio_unlocks_wrap)
	var unlocks_title := Label.new()
	unlocks_title.text = "РАЗБЛОКИРОВКИ"
	unlocks_title.theme_type_variation = "caps"
	_studio_unlocks_wrap.add_child(unlocks_title)
	var unlocks_scroll := ScrollContainer.new()
	unlocks_scroll.custom_minimum_size = Vector2(0, 160)
	unlocks_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	unlocks_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_studio_unlocks_wrap.add_child(unlocks_scroll)
	_unlocks_list = VBoxContainer.new()
	_unlocks_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_unlocks_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	unlocks_scroll.add_child(_unlocks_list)
	# Tier 0 placeholder for unlocks.
	var unlocks_notice := Label.new()
	unlocks_notice.text = "Разблокировки откроются после первого релиза."
	unlocks_notice.theme_type_variation = "small"
	unlocks_notice.add_theme_color_override("font_color", Colors.INK_SOFT)
	unlocks_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	unlocks_notice.name = "Tier0Notice"
	_studio_unlocks_wrap.add_child(unlocks_notice)

	# Training section removed — it duplicated EmployeeModal. Training lives
	# only in EmployeeModal (click on a person in the room). _training_list
	# stays null; refresh helpers are guarded against it.

	# Relationships (compact).
	_relationships_label = Label.new()
	_relationships_label.text = ""
	_relationships_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_relationships_label)


# Budget card. 5 fact rows + status + hint.
func _build_budget_panel(panel: VBoxContainer) -> void:
	# "Payroll" row.
	_budget_payroll_label = _make_budget_row(panel, Colors.MAGENTA_2, "Payroll", "$ 0/нед")
	# "Cash on hand" row.
	_budget_cash_label = _make_budget_row(panel, Colors.MUSTARD, "Сейчас в кассе", "$ 0")
	# "Cost forecast" row.
	_budget_forecast_label = _make_budget_row(panel, Colors.INK_SOFT, "Прогноз стоимости", "~ $ 0")
	# "Expected revenue" — positive offset against costs.
	_budget_revenue_label = _make_budget_row(panel, Colors.LIME_2, "Ожидаемый доход", "—")
	# "Up-front fee" row.
	_budget_start_cost_label = _make_budget_row(panel, Colors.INK_SOFT, "Стартовый взнос", "$ %d" % int(ProjectManager.PROJECT_START_COST))
	# Divider.
	panel.add_child(HSeparator.new())
	# Status row — driven by cash_ratio.
	_budget_status_label = Label.new()
	_budget_status_label.theme_type_variation = "body"
	_budget_status_label.text = ""
	_budget_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Hover-only tooltip explaining the forecast precision.
	_budget_status_label.tooltip_text = "Прогноз грубый — ±20%.\nУчтены: payroll, скиллы команды, фокус, tech-level.\nНе учтены: мораль команды, life-события, маркетинг.\n\nФактическая стоимость может вырасти,\nесли кто-то выгорит или потребует прибавки."
	# Mouse filter — otherwise Label doesn't fire hover for the tooltip.
	_budget_status_label.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_budget_status_label)
	# Hint — small font.
	_budget_hint_label = Label.new()
	_budget_hint_label.theme_type_variation = "small"
	_budget_hint_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_budget_hint_label.text = ""
	_budget_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_budget_hint_label)


# Helper for a BUDGET card row: coloured dot on the left + label + value-mono on the right.
func _make_budget_row(parent: Container, dot_color: Color, label_text: String, initial_value: String) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	parent.add_child(row)
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(8, 8)
	dot.color = dot_color
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	var lbl := Label.new()
	lbl.theme_type_variation = "small"
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var value := Label.new()
	value.theme_type_variation = "money"
	value.text = initial_value
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	return value


func _build_dev_panel(panel: VBoxContainer) -> void:
	_project_info_label = Label.new()
	_project_info_label.text = ""
	_project_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_project_info_label)
	# Focus shown on its own line, without raw numbers.
	_project_focus_label = Label.new()
	_project_focus_label.theme_type_variation = "small"
	_project_focus_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_project_focus_label.text = ""
	panel.add_child(_project_focus_label)

	# Live-focus block — 4 sliders right inside project_modal. The player
	# can shift focus mid-development; DevelopmentSim picks up fresh weights
	# every tick. Originally focus was fixed at setup-drawer time and never
	# changed — now it's an ongoing series of decisions.
	_live_focus_block = VBoxContainer.new()
	_live_focus_block.add_theme_constant_override("separation", Spacing.SPACE_1)
	_live_focus_block.visible = false  # visible only while an active project exists
	panel.add_child(_live_focus_block)
	var live_focus_title := Label.new()
	live_focus_title.text = "ФОКУС РАЗРАБОТКИ (можно менять по ходу):"
	live_focus_title.theme_type_variation = "caps"
	live_focus_title.add_theme_color_override("font_color", Colors.INK)
	_live_focus_block.add_child(live_focus_title)
	var live_focus_hint := Label.new()
	live_focus_hint.text = "перетяни долю стадии — остальные подстроятся"
	live_focus_hint.theme_type_variation = "small"
	live_focus_hint.add_theme_color_override("font_color", Colors.INK_SOFT)
	_live_focus_block.add_child(live_focus_hint)
	var live_grid := GridContainer.new()
	live_grid.columns = 3
	live_grid.add_theme_constant_override("h_separation", Spacing.SPACE_2)
	live_grid.add_theme_constant_override("v_separation", Spacing.SPACE_1)
	_live_focus_block.add_child(live_grid)
	for stage in STAGES:
		var name_label := Label.new()
		name_label.text = STAGE_LABEL.get(stage, stage)
		name_label.custom_minimum_size = Vector2(80, 0)
		live_grid.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.01
		slider.value = 0.25
		slider.custom_minimum_size = Vector2(220, 0)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.focus_mode = Control.FOCUS_NONE
		live_grid.add_child(slider)
		_live_focus_sliders[stage] = slider
		var value_label := Label.new()
		value_label.text = "25%"
		value_label.theme_type_variation = "small"
		value_label.custom_minimum_size = Vector2(48, 0)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		live_grid.add_child(value_label)
		_live_focus_value_labels[stage] = value_label
		slider.value_changed.connect(_on_live_focus_changed.bind(stage))

	var stage_title := Label.new()
	stage_title.text = "Прогресс по стадиям (параллельно):"
	panel.add_child(stage_title)
	_stage_grid = GridContainer.new()
	# columns 4 → 2 (name | bar_wrap). Quality shows as a thin strip below
	# the main bar inside bar_wrap. The focus_share column was removed —
	# raw shares are meaningless to the player.
	_stage_grid.columns = 2
	panel.add_child(_stage_grid)
	for stage in STAGES:
		var name_label := Label.new()
		name_label.text = STAGE_LABEL.get(stage, stage)
		name_label.custom_minimum_size = Vector2(100, 0)
		_stage_grid.add_child(name_label)
		# bar_wrap — Control 280×20, contains:
		#   - main ProgressBar 280×14 at the top
		#   - thin quality strip 0..N × 3 (opacity 0.4) under the main bar
		var bar_wrap := Control.new()
		bar_wrap.custom_minimum_size = Vector2(280, 20)
		bar_wrap.mouse_filter = Control.MOUSE_FILTER_STOP
		bar_wrap.tooltip_text = ""  # updated in _refresh_stage_bars
		_stage_grid.add_child(bar_wrap)
		_stage_bar_wraps[stage] = bar_wrap
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.01
		bar.custom_minimum_size = Vector2(280, 14)
		bar.size = Vector2(280, 14)
		bar.position = Vector2.ZERO
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Per-stage fill — coloured stylebox from the design system (HANDOFF §3.3).
		bar.add_theme_stylebox_override("fill", UIThemeBuilder.stage_fill(stage))
		bar_wrap.add_child(bar)
		_stage_bars[stage] = bar
		# Quality overlay — ColorRect 0..280 × 3, under the main bar.
		# Same per-stage colour (Colors.for_stage), opacity 0.4 — soft secondary.
		# Width is set in _refresh_stage_bars proportional to quality/100.
		var stage_color: Color = Colors.for_stage(stage)
		var quality_rect := ColorRect.new()
		quality_rect.color = Color(stage_color.r, stage_color.g, stage_color.b, 0.4)
		quality_rect.size = Vector2(0, 3)
		quality_rect.position = Vector2(0, 16)
		quality_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_wrap.add_child(quality_rect)
		_stage_quality_overlays[stage] = quality_rect

	# "What influences the outcome" block — three word-form hint lines under
	# the stage progress bars. Visible only while an active project exists,
	# driven by _refresh_project_factors (text=""). No raw numbers: focus ↔
	# genre / team strengths / platform trend.
	# Sources of truth: focus_weights vs genre.stage_weights (LIME when aligned),
	# TeamManager.team_skill_sum across the 4 stages (strong / weak vs average),
	# ContentLoader.get_console.genre_bias (1.10 — in vogue, 0.95 — rare).
	# Lives as its own VBox under stage_grid, appears together with _dev_panel.
	var factors_separator := HSeparator.new()
	factors_separator.add_theme_constant_override("separation", 1)
	panel.add_child(factors_separator)
	_factors_title_label = Label.new()
	_factors_title_label.text = "Что влияет на результат"
	_factors_title_label.theme_type_variation = "caps"
	_factors_title_label.add_theme_color_override("font_color", Colors.INK)
	panel.add_child(_factors_title_label)
	_factor_focus_label = Label.new()
	_factor_focus_label.theme_type_variation = "small"
	_factor_focus_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_factor_focus_label.text = ""
	panel.add_child(_factor_focus_label)
	_factor_team_label = Label.new()
	_factor_team_label.theme_type_variation = "small"
	_factor_team_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_factor_team_label.text = ""
	panel.add_child(_factor_team_label)
	_factor_market_label = Label.new()
	_factor_market_label.theme_type_variation = "small"
	_factor_market_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_factor_market_label.text = ""
	panel.add_child(_factor_market_label)
	# "Live progress" — the only reactive factor of the four. The others
	# change with team composition / focus; this one pulses every tick
	# from current effective × stage_weight × morale_mult — the player
	# sees which way the project is drifting.
	_factor_progress_label = Label.new()
	_factor_progress_label.theme_type_variation = "small"
	_factor_progress_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_factor_progress_label.text = ""
	panel.add_child(_factor_progress_label)

	# "Next week" / "Release game" buttons moved out into the HUD-cluster.


var _last_era_id: String = ""


func _fill_choices() -> void:
	# Visible genres/themes follow the current era; the Tier 0 filter that
	# used to cap them was lifted (see _visible_genre_ids / _visible_theme_ids).
	var genre_ids: Array = _visible_genre_ids()
	var theme_ids: Array = _visible_theme_ids()
	# IconAtlas paints genre icons next to the labels so the picker is read
	# by silhouette as well as by name. Theme has no atlas slot yet, so it
	# stays text-only; the helper accepts a missing icon_fn cleanly.
	var icon_style: int = IconAtlas.style_for_era(String(EraManager.current_era().get("id", "")))
	_fill_option_button(_genre_pick, genre_ids,
		func(id): return ContentLoader.get_genre(id).get("name", id),
		func(id): return IconAtlas.icon_for_genre(String(id), icon_style))
	_fill_option_button(_theme_pick, theme_ids, func(id): return ContentLoader.get_theme(id).get("name", id))
	_refill_consoles()
	_refill_ip_choices()
	# After populating the pickers, colour the items with fit-bias dots
	# and refresh the hint label.
	_refresh_picker_colors()


# Tier 0 filter was lifted from the UI layer — from the very first project
# the player feels a creative choice. Genres/themes/consoles are gated only
# by the current era (via EraManager). The tutorial_*_open flags stay as a
# save-state contract but no longer suppress choices.
func _visible_genre_ids() -> Array:
	return ContentLoader.genre_ids()


func _visible_theme_ids() -> Array:
	return ContentLoader.theme_ids()


# All consoles available in the current era. EraManager already filters by year.
func _visible_console_ids() -> Array[String]:
	return EraManager.available_console_ids(TimeManager.get_year())


func _refill_ip_choices() -> void:
	_ip_choice_button.clear()
	_ip_choice_button.add_item("Новый IP", -1)
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	# Stable order: by id (counter is monotonic).
	summaries.sort_custom(func(a, b): return String(a.get("id", "")) < String(b.get("id", "")))
	for i in summaries.size():
		var s: Dictionary = summaries[i]
		# Warm wording "Продолжение" instead of "Сиквел: … вес N" — the
		# player chooses "name the series", not a matrix row.
		var label: String = "Продолжение: %s (часть %s)" % [
			s.get("name", "?"),
			_roman_numeral(int(s.get("release_count", 0)) + 1),
		]
		_ip_choice_button.add_item(label, i)
	# Force "Новый IP" (index 0) as the default on every rebuild. Otherwise
	# the OptionButton might keep its previous index 1 (the first franchise)
	# after a release → _on_ip_choice_changed gets id=0 (franchise) and the
	# genre stays locked even if the player wanted a new IP. select(0)
	# guarantees a clean start.
	_ip_choice_button.select(0)
	_on_ip_choice_changed(_ip_choice_button.get_selected_id())


func _on_ip_choice_changed(_id: int) -> void:
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	summaries.sort_custom(func(a, b): return String(a.get("id", "")) < String(b.get("id", "")))
	var idx: int = _ip_choice_button.get_selected_id()
	if idx < 0:
		_genre_pick.disabled = false
		# Warm status for "New IP" — a creative concept, not a table row.
		# We underline "my creation".
		_ip_status_label.text = "Новый IP — твой замысел с чистого листа."
		if _genre_lock_label != null:
			_genre_lock_label.visible = false
		# Title placeholder: for a new IP, suggest "name your project".
		if _title_input != null and _title_input.text.strip_edges() == "":
			_title_input.placeholder_text = "Название проекта (твоё или оставь как есть)"
		return
	if idx >= summaries.size():
		_genre_pick.disabled = false
		_ip_status_label.text = "—"
		if _genre_lock_label != null:
			_genre_lock_label.visible = false
		return
	var s: Dictionary = summaries[idx]
	_genre_pick.disabled = true
	# Highlight the series genre in the picker so it's visible.
	var ids: Array = ContentLoader.genre_ids()
	var genre_name: String = ""
	for i in ids.size():
		if String(ids[i]) == String(s.get("genre_id", "")):
			_genre_pick.select(i)
			genre_name = ContentLoader.get_genre(ids[i]).get("name", String(ids[i]))
			break
	var weight: float = float(s.get("weight", 0.0))
	var bonus: float = clampf((weight - 50.0) * 0.5, 0.0, 100.0)
	# Warm phrasing in place of "Жанр зафиксирован. Бонус хайпа +N".
	_ip_status_label.text = "Продолжение «%s» — жанр серии. Фанаты уже ждут (+%.0f к хайпу)." % [s.get("name", "?"), bonus]
	# Title placeholder: for a sequel, show the next series title.
	if _title_input != null and _title_input.text.strip_edges() == "":
		var franchise_id: String = String(s.get("id", ""))
		if franchise_id != "":
			_title_input.placeholder_text = FranchiseManager.next_sequel_title(franchise_id)
		else:
			_title_input.placeholder_text = "%s %s" % [s.get("name", "?"), _roman_numeral(int(s.get("release_count", 0)) + 1)]
	# Show the "why is the genre locked" hint under the genre picker.
	# The player must understand: (a) the genre is locked, (b) why,
	# (c) how to unlock it.
	if _genre_lock_label != null:
		var franchise_name: String = s.get("name", "?")
		var display_genre: String = genre_name if genre_name != "" else String(s.get("genre_id", "?"))
		_genre_lock_label.text = "Жанр унаследован от серии «%s» (%s). Чтобы выбрать другой — переключись на «Новый IP»." % [franchise_name, display_genre]
		_genre_lock_label.visible = true


func _roman_numeral(n: int) -> String:
	const ROMANS: Array[String] = ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X",
		"XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII", "XVIII", "XIX", "XX"]
	if n >= 0 and n < ROMANS.size():
		return ROMANS[n]
	return str(n)


func _refill_consoles() -> void:
	var available: Array[String] = _visible_console_ids()
	# Paint a console icon (platform form factor) next to the name.
	var console_icon_style: int = IconAtlas.style_for_era(String(EraManager.current_era().get("id", "")))
	_fill_option_button(_console_pick, available,
		func(id): return ContentLoader.get_console(id).get("name", id),
		func(id): return IconAtlas.icon_for_console(String(id), console_icon_style))
	# After an era-wash refill of the console list — recompute the colour dots.
	if _picker_hint_label != null:
		_refresh_picker_colors()


# =============================================================================
# Colour marking of genre × theme × console combinations.
# Bias sources: themes.json (genre_fit), consoles.json (genre_bias).
# Helper Colors.for_fit maps multiplier → LIME_2 / INK_FAINT / MUSTARD_2.
# =============================================================================

# Mini-icon factory for an OptionButton item — ColorRect 10×10 → ImageTexture.
func _make_fit_icon(color: Color) -> ImageTexture:
	var img: Image = Image.create(10, 10, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


# Bias for the genre × theme / console combination.
# If the bias is not defined in data — returns 1.0 (neutral).
func _theme_genre_bias(theme_id: String, genre_id: String) -> float:
	if theme_id == "" or genre_id == "":
		return 1.0
	var theme_data: Dictionary = ContentLoader.get_theme(theme_id)
	var fit: Dictionary = theme_data.get("genre_fit", {})
	return float(fit.get(genre_id, 1.0))


func _console_genre_bias(console_id: String, genre_id: String) -> float:
	if console_id == "" or genre_id == "":
		return 1.0
	var console_data: Dictionary = ContentLoader.get_console(console_id)
	var bias: Dictionary = console_data.get("genre_bias", {})
	return float(bias.get(genre_id, 1.0))


# Current selection from each picker — id, or "" if unselected / out of range.
func _current_genre_id() -> String:
	return _selected_id(_genre_pick, _visible_genre_ids())


func _current_theme_id() -> String:
	return _selected_id(_theme_pick, _visible_theme_ids())


func _current_console_id() -> String:
	return _selected_id(_console_pick, _visible_console_ids())


# OptionButton.item_selected callback — updates the anchor and recomputes
# colour dots on the two other pickers.
func _on_picker_item_selected(_idx: int, picker_kind: String) -> void:
	_picker_anchor = picker_kind
	_refresh_picker_colors()
	# Budget will be affected by the choice — mark dirty.
	_mark_budget_dirty()


# Main recompute of the colour dots across all 3 pickers driven by the
# anchor. Anchor = the picker the player changed last. If empty — anchor
# defaults to genre (item 0 is already selected after _fill_option_button).
func _refresh_picker_colors() -> void:
	if _genre_pick == null or _theme_pick == null or _console_pick == null:
		return
	var genre_id: String = _current_genre_id()
	var theme_id: String = _current_theme_id()
	var console_id: String = _current_console_id()
	# Anchor decision tree:
	# - genre   — colour themes (theme × genre) and consoles (console × genre).
	# - theme   — colour genres (theme × genre) and consoles (console × genre, theme has no effect).
	# - console — colour genres (console × genre); leave themes neutral.
	# - "" (start) — anchor defaults to genre.
	var anchor: String = _picker_anchor if _picker_anchor != "" else "genre"
	# --- Genres ---
	# OptionButton item indices follow the visible-id list. Iterate over the
	# same selection used by _fill_choices, otherwise set_item_icon would go
	# out of bounds and crash.
	var genre_ids: Array = _visible_genre_ids()
	for i in genre_ids.size():
		var gid: String = String(genre_ids[i])
		var bias: float = 1.0
		match anchor:
			"theme":
				bias = _theme_genre_bias(theme_id, gid)
			"console":
				bias = _console_genre_bias(console_id, gid)
			_: # genre — don't colour itself, keep neutral
				bias = 1.0
		_genre_pick.set_item_icon(i, _make_fit_icon(Colors.for_fit(bias)))
	# --- Themes ---
	var theme_ids: Array = _visible_theme_ids()
	for i in theme_ids.size():
		var tid: String = String(theme_ids[i])
		var bias: float = 1.0
		match anchor:
			"genre", "console":
				bias = _theme_genre_bias(tid, genre_id)
			_: # theme — neutral
				bias = 1.0
		_theme_pick.set_item_icon(i, _make_fit_icon(Colors.for_fit(bias)))
	# --- Consoles ---
	var available_consoles: Array[String] = _visible_console_ids()
	for i in available_consoles.size():
		var cid: String = String(available_consoles[i])
		var bias: float = 1.0
		match anchor:
			"genre", "theme":
				bias = _console_genre_bias(cid, genre_id)
			_:
				bias = 1.0
		_console_pick.set_item_icon(i, _make_fit_icon(Colors.for_fit(bias)))
	# Hint label is refreshed after colouring.
	_update_picker_hint()


# Word-form hint under the pickers — no numbers, no percentages.
# Tone: instruction, not judgement ("Выберите …"), and never the word
# "плохо" — there are no negative biases in the data, so grey = neutral,
# not "bad".
func _update_picker_hint() -> void:
	if _picker_hint_label == null:
		return
	var genre_id: String = _current_genre_id()
	var theme_id: String = _current_theme_id()
	var console_id: String = _current_console_id()
	if genre_id == "" or theme_id == "" or console_id == "":
		_picker_hint_label.text = "Выбери жанр, тему и платформу — точки рядом подскажут, как сочетание ляжет."
		return
	var theme_bias: float = _theme_genre_bias(theme_id, genre_id)
	var console_bias: float = _console_genre_bias(console_id, genre_id)
	var theme_good: bool = theme_bias >= 1.10
	var console_good: bool = console_bias >= 1.10
	if theme_good and console_good:
		_picker_hint_label.text = "Жанр, тема и платформа — в моду эпохи."
	elif theme_good:
		_picker_hint_label.text = "Жанр и тема работают вместе. Платформа — нейтрально."
	elif console_good:
		_picker_hint_label.text = "Жанр и платформа сильны. Тема — нейтрально."
	else:
		_picker_hint_label.text = "Сочетание нейтральное."


func _seed_team_if_empty() -> void:
	if GameState.team.is_empty():
		for emp in TeamManager.create_starting_team():
			GameState.add_employee(emp)


# Applies tutorial flags to UI node visibility.
# "Studio" button is visible from Tier 0; sections inside the drawer that
# are not yet available show a "will open after the first release" placeholder.
# Hiring inside "Team" is gated by tutorial_hiring_open. Called from
# _show_setup_panel and the release-unlock cascade.
func _refresh_tutorial_unlocks() -> void:
	# Hiring is visible from day one — playtest exposed the regression
	# "no hiring, team=1". "My studio grows" requires a visible hiring
	# channel from the start, not after the first release.
	if _hire_section_wrap != null:
		_hire_section_wrap.visible = true
	# HUD "Studio" button is always visible (unavailable sections inside
	# the drawer carry an explanatory placeholder).
	if _hud_upgrades_btn != null:
		_hud_upgrades_btn.visible = true
	# "New project" button — disabled/enabled by active-project presence.
	_refresh_new_project_btn_state()
	# "Team" button — disabled in Tier 0, enabled after the first release.
	_refresh_team_btn_state()
	# All focus presets are visible from the first project — the player
	# feels a choice, not a form. The custom toggle is open immediately too,
	# offering fine control to those who want it.
	# Presets are era-aware (3 in Dawn / 5 from 16-bit). Earlier this code
	# unconditionally showed "gameplay" / "art_sound" — those don't exist in
	# Dawn, so we iterate by actual presence in _focus_preset_buttons.
	for preset_id in _focus_preset_buttons.keys():
		var card: PanelContainer = _focus_preset_buttons[preset_id]
		if card != null:
			card.visible = true
	if _focus_custom_toggle_btn != null:
		_focus_custom_toggle_btn.visible = true
	# Studio: Tier 0 placeholders for marketing and unlocks.
	_refresh_studio_tier0_notices()


# Shows/hides the "opens after the first release" placeholder inside the
# "Studio" drawer for marketing and unlocks.
func _refresh_studio_tier0_notices() -> void:
	var upgrades_open: bool = GameState.tutorial_upgrades_open
	if _studio_marketing_wrap != null:
		var notice: Node = _studio_marketing_wrap.find_child("Tier0Notice", false, false)
		if notice != null:
			notice.visible = not upgrades_open
		# mk_row — 2nd child (index 1); shown only when upgrades are open.
		if _studio_marketing_wrap.get_child_count() > 1:
			var mk_row: Node = _studio_marketing_wrap.get_child(1)
			if mk_row != null:
				mk_row.visible = upgrades_open
	if _studio_unlocks_wrap != null:
		var notice: Node = _studio_unlocks_wrap.find_child("Tier0Notice", false, false)
		if notice != null:
			notice.visible = not upgrades_open
		# unlocks_scroll — 2nd child (index 1).
		if _studio_unlocks_wrap.get_child_count() > 1:
			var unlocks_scroll: Node = _studio_unlocks_wrap.get_child(1)
			if unlocks_scroll != null:
				unlocks_scroll.visible = upgrades_open


# --- panels ---

func _show_setup_panel() -> void:
	# Return to the main theme (if coming from prologue/finale).
	theme = _theme_main
	_bg_rect.color = Colors.PAPER
	_root_vbox.visible = true
	if _prologue_panel_wrap != null: _prologue_panel_wrap.visible = false
	if _finale_panel_wrap != null: _finale_panel_wrap.visible = false
	# Dim overlay belongs to the finale; drop it when we return to setup.
	if _finale_dim_overlay != null: _finale_dim_overlay.visible = false
	# Reset the unread counter for the log on the first show of the main UI.
	# Otherwise the player sees a `5+` badge from system _log() and prologue
	# logs before doing anything.
	_log_unread_count = 0
	_refresh_log_badge()
	# Cards in hidden_storage / drawers — visibility is controlled by
	# drawer.visible, not card.visible. The cards stay visible=true for
	# refresh helpers. Events-card lives in the right rail.
	_setup_panel_card.visible = true
	_dev_panel_card.visible = true   # inside project_modal
	_events_panel_card.visible = true
	_team_panel_card.visible = true
	_upgrades_panel_card.visible = true
	if _studio_panel_card != null: _studio_panel_card.visible = true
	# Full picker rebuild via _fill_choices (not just _refill_consoles). It
	# accounts for all three lists (genres, themes, consoles) — and lifting
	# Tier 0 happens in one call.
	_fill_choices()
	_refill_ip_choices()
	_rebuild_hire_list()
	_rebuild_upgrades()
	_rebuild_team_panel()
	# Make sure the era-aware focus UI matches the current era. On the first
	# release or an auto-bump, rebuild the block (3↔5 sliders).
	_rebuild_focus_section_for_era()
	# Apply tutorial-visibility across all sections.
	_refresh_tutorial_unlocks()
	# First-touch onboarding hint after the prologue. Single-shot.
	if not _onboarding_setup_shown and _root_vbox.visible:
		_onboarding_setup_shown = true
		get_tree().create_timer(5.0).timeout.connect(func():
			_show_toast("Реп 30 в HUD — нажми «Новый проект» в HUD сверху.", "info"))


func _show_dev_panel() -> void:
	_root_vbox.visible = true
	# Setup and dev cards live in a drawer / modal, not in layout.
	# visible=true so refresh helpers work; open via the HUD button.
	_setup_panel_card.visible = true
	_dev_panel_card.visible = true
	_events_panel_card.visible = true
	_team_panel_card.visible = true
	_upgrades_panel_card.visible = true
	if _studio_panel_card != null: _studio_panel_card.visible = true
	_refresh_stage_bars()
	# Update the "what influences the result" factors — focus ↔ genre,
	# team skills, platform trend. Shown inside project_modal alongside stages.
	_refresh_project_factors()
	# Pull live-focus sliders to match the current project and show the block.
	# Repeated project_modal opens reflect the latest focus_weights (including
	# the player's recent edits).
	_refresh_live_focus_sliders()
	# Button label adapts to the project state:
	#   ready → "Release game", enabled.
	#   not ready → "Apply and close", enabled.
	# We avoid the disabled state — players read the lone "✕" as "Cancel".
	var _proj: Project = GameState.current_project
	if _proj != null and _proj.is_finished() and not _proj.is_released:
		_release_button.text = "Выпустить игру"
		_release_button.disabled = false
	else:
		_release_button.text = "Применить и закрыть"
		_release_button.disabled = false


# --- project start ---

func _on_focus_changed(_value: float, stage: String) -> void:
	# Normalise — sum of 4 sliders = 1.0. On a manual change, redistribute the
	# other three proportionally to their current values. The guard
	# _focus_preset_internal_change prevents recursion on programmatic writes.
	if not _focus_preset_internal_change:
		_normalize_focus_sliders(stage)
	var label: Label = _focus_value_labels.get(stage)
	if label != null:
		label.text = "%.2f" % _focus_sliders[stage].value
	# Manual slider drag deselects the active preset. Programmatic writes
	# (_apply_focus_preset) are filtered by the guard.
	if not _focus_preset_internal_change and _focus_preset_active != "":
		_focus_preset_active = ""
		_refresh_focus_preset_styles()
	# Recompute the BUDGET forecast — debounced 200ms.
	_mark_budget_dirty()


# Normalises setup-drawer focus sliders so they sum to 1.0.
# changed_stage — the slider the player dragged; its value is preserved.
# The other three are redistributed proportional to their current values.
# If sum_others == 0 — split the remainder evenly.
func _normalize_focus_sliders(changed_stage: String) -> void:
	var changed_slider: HSlider = _focus_sliders.get(changed_stage)
	if changed_slider == null:
		return
	var changed_val: float = clampf(float(changed_slider.value), 0.0, 1.0)
	var remaining: float = clampf(1.0 - changed_val, 0.0, 1.0)
	var other_stages: Array[String] = []
	for s in STAGES:
		if s != changed_stage:
			other_stages.append(s)
	var sum_others: float = 0.0
	for s in other_stages:
		var sl: HSlider = _focus_sliders.get(s)
		if sl != null:
			sum_others += clampf(float(sl.value), 0.0, 1.0)
	_focus_preset_internal_change = true
	for s in other_stages:
		var slider: HSlider = _focus_sliders.get(s)
		var lbl: Label = _focus_value_labels.get(s)
		if slider == null:
			continue
		var new_val: float
		if sum_others > 0.001:
			new_val = clampf(float(slider.value) / sum_others * remaining, 0.0, 1.0)
		else:
			new_val = remaining / float(other_stages.size())
		slider.value = new_val
		if lbl != null:
			lbl.text = "%.2f" % new_val
	_focus_preset_internal_change = false


# Live-focus slider inside project_modal — the player pulls a stage share
# during development. Not to be confused with the setup-drawer
# _on_focus_changed handler (which is for project start).
#
# Flow:
#   user drag → value_changed → this method → Project.set_focus(stage, value)
#   → set_focus pro-rata reweights the other 3 → emit focus_changed
#   → _on_project_focus_changed syncs the other sliders + labels
#   + updates _project_focus_label and _refresh_project_factors.
#
# Guard _live_focus_internal_change: when set_focus pro-rata reweights
# the "other" sliders via _sync_live_focus_sliders_from_project, their
# value_changed must not re-call set_focus (that would break the pro-rata math).
func _on_live_focus_changed(value: float, stage: String) -> void:
	if _live_focus_internal_change:
		return
	var project: Project = GameState.current_project
	if project == null or project.is_released:
		return
	project.set_focus(stage, value)


# Pulls UI sliders into sync with the project's current focus_weights.
# Called:
#   * when _dev_panel is shown (via _refresh_live_focus_sliders)
#   * from _on_project_focus_changed (when set_focus pro-rata changed weights)
#   * on a new project start (_on_project_started → _show_dev_panel)
#
# Guard _live_focus_internal_change blocks _on_live_focus_changed during a
# programmatic update — otherwise set_focus(art, 0.166) → pro-rata recompute
# → set_focus(design, …) would form a recursive chain.
func _sync_live_focus_sliders_from_project() -> void:
	var project: Project = GameState.current_project
	if project == null:
		return
	_live_focus_internal_change = true
	for stage in STAGES:
		var slider: HSlider = _live_focus_sliders.get(stage)
		var lbl: Label = _live_focus_value_labels.get(stage)
		var w: float = float(project.focus_weights.get(stage, 0.25))
		if slider != null:
			slider.value = w
		if lbl != null:
			lbl.text = "%d%%" % roundi(w * 100.0)
	_live_focus_internal_change = false


# Сигнал project.focus_changed → подтянуть слайдеры остальных стадий +
# обновить факторы влияния (новая фокус-раскладка ↔ жанр).
func _on_project_focus_changed() -> void:
	_sync_live_focus_sliders_from_project()
	# Обновляем «Что влияет на результат» — фокус ↔ жанр изменился.
	_refresh_project_factors()
	# И верхнюю строку «Фокус: ...» в info-карточке (preset-label или «свой расклад»).
	var project: Project = GameState.current_project
	if project != null and _project_focus_label != null:
		_project_focus_label.text = "Фокус: %s" % _format_focus_preset_label(project.focus_weights)


# Показать live-focus block в project_modal и засинкать слайдеры с проектом.
# Сам блок может быть скрыт (нет проекта / released) — управляется здесь.
# Также idempotent-подписка на project.focus_changed — нужна для save/load пути
# (save_manager.gd:323 присваивает GameState.current_project = Project.from_dict
# без emit project_started, поэтому _on_project_started в этот путь не попадает).
func _refresh_live_focus_sliders() -> void:
	if _live_focus_block == null:
		return
	var project: Project = GameState.current_project
	var should_show: bool = project != null and not project.is_released
	_live_focus_block.visible = should_show
	if should_show:
		# Subscription is idempotent — reopening the modal doesn't double-connect.
		if not project.focus_changed.is_connected(_on_project_focus_changed):
			project.focus_changed.connect(_on_project_focus_changed)
		_sync_live_focus_sliders_from_project()


func _collect_focus_weights() -> Dictionary:
	var out: Dictionary = {}
	for stage in STAGES:
		out[stage] = _focus_sliders[stage].value
	# UI-shadow weights from the "Story" and "World" slots (only available
	# from 16-bit on). A light bias, normalised inside Project._normalize_focus
	# so it doesn't break the balance core.
	#   Story → design ×(1 + 0.3 × emphasis)
	#   World → art    ×(1 + 0.3 × emphasis)
	if _focus_meta_story_emphasis > 0.0:
		out["design"] = float(out.get("design", 0.0)) * (1.0 + 0.3 * _focus_meta_story_emphasis)
	if _focus_meta_world_emphasis > 0.0:
		out["art"] = float(out.get("art", 0.0)) * (1.0 + 0.3 * _focus_meta_world_emphasis)
	return out


func _on_start_pressed() -> void:
	# OptionButton indices map to the visible lists (era filter), not the
	# full ContentLoader catalogue.
	var genre_id: String = _selected_id(_genre_pick, _visible_genre_ids())
	var theme_id: String = _selected_id(_theme_pick, _visible_theme_ids())
	var available_consoles: Array[String] = _visible_console_ids()
	var console_id: String = _selected_id(_console_pick, available_consoles)
	# Determine project type: new IP vs sequel.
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
	# Read the title from the input; fallback to the autogen if empty.
	# Sequels are named via FranchiseManager.next_sequel_title — title here
	# is passed as the "base", and start_project replaces it via effective_title.
	var autogen_title: String = "Проект #%d" % (GameState.released_games.size() + 1)
	var title: String = autogen_title
	if _title_input != null:
		var typed: String = _title_input.text.strip_edges()
		if typed.length() > 0:
			title = typed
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


# --- development ---

# Tracker of projects whose press promo has already been distributed.
var _promo_distributed_projects: Array[String] = []

func _on_release_pressed() -> void:
	var project: Project = GameState.current_project
	# Button is in "Apply and close" mode when the project isn't ready.
	if project == null or not project.is_finished() or project.is_released:
		_close_project_modal()
		return
	if not ReleaseManager.can_release(project):
		return
	# If promo hasn't been distributed for this project yet — show the modal.
	var proj_key: String = project.title
	if not _promo_distributed_projects.has(proj_key):
		# Don't show duplicate.
		for child in get_children():
			if child is PressDistributionModal:
				return
		var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
		# Pass the franchise_id for goodwill at confirm time.
		var promo_franchise_id: String = ""
		if project.is_sequel():
			promo_franchise_id = String(project.parent_franchise_id)
		elif project.get("franchise_id") != null and String(project.get("franchise_id")) != "":
			promo_franchise_id = String(project.get("franchise_id"))
		var dist_modal := PressDistributionModal.new()
		add_child(dist_modal)
		dist_modal.populate(era_id, promo_franchise_id)
		dist_modal.appear()
		dist_modal.confirmed.connect(func(recipients: Array):
			_promo_distributed_projects.append(proj_key)
			# Save recipients into GameState (promo_recipients on project or global).
			if GameState.has_method("set_promo_recipients"):
				GameState.set_promo_recipients(recipients)
			else:
				# Otherwise store on project metadata.
				if GameState.current_project != null:
					GameState.current_project.set_meta("promo_recipients", recipients)
			# After distribution → editions modal.
			_open_editions_modal(project)
		)
		return
	# Straight to the editions modal (promo already distributed).
	_open_editions_modal(project)


# Tracker of projects whose editions have already been chosen.
var _editions_selected_projects: Array[String] = []
# Preload so EditionsModal is available without the editor scan cache.
const _EditionsModalScript = preload("res://scripts/ui/editions_modal.gd")
# Marketing picker — same preload pattern as EditionsModal.
const _MarketingPickerScript = preload("res://scripts/ui/marketing_picker_modal.gd")

# Tracker of projects whose marketing campaign has already been chosen.
# Same role as _editions_selected_projects: keeps the picker from re-opening
# on save reload mid-release or a repeated "release" press after the player
# already confirmed.
var _marketing_selected_projects: Array[String] = []


# Open the EditionsModal between distribution and release.
# If editions have already been chosen for this project — go straight to release.
func _open_editions_modal(project: Project) -> void:
	if project == null or project.is_released:
		return
	var proj_key: String = project.title
	if _editions_selected_projects.has(proj_key):
		_do_release(project)
		return
	# Don't show duplicate.
	for child in get_children():
		if child.get_script() == _EditionsModalScript:
			return
	var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	# Check the active publisher contract. If the field doesn't exist yet —
	# graceful fallback.
	var has_contract: bool = false
	if GameState.has_method("has_active_publisher_contract"):
		has_contract = GameState.has_active_publisher_contract()
	elif GameState.get("active_contracts") != null:
		has_contract = not (GameState.active_contracts as Array).is_empty()
	var ed_modal: Control = _EditionsModalScript.new()
	add_child(ed_modal)
	(ed_modal as Object).call("populate", era_id, has_contract)
	(ed_modal as Object).call("appear")
	(ed_modal as Object).connect("confirmed", func(editions: Array):
		_editions_selected_projects.append(proj_key)
		# Save the choice into project.editions.
		if GameState.current_project != null:
			GameState.current_project.editions = editions.duplicate()
		elif project != null:
			project.editions = editions.duplicate()
		_open_marketing_picker(project)
	)


# Marketing picker — runs between EditionsModal.confirmed and the actual
# ReleaseManager.release() call. Picker writes the chosen level into
# project.marketing_level; ReleaseManager reads it at the very top of release()
# so the hype boost lands before press scoring and SalesManager run. ESC/scrim
# fall through to "none" (default project value), preserving baseline economy.
func _open_marketing_picker(project: Project) -> void:
	if project == null or project.is_released:
		return
	var proj_key: String = project.title
	# Already chosen (save reload, double-press) — skip straight to release.
	if _marketing_selected_projects.has(proj_key):
		_do_release(project)
		return
	# Don't show duplicate.
	for child in get_children():
		if child.get_script() == _MarketingPickerScript:
			return
	var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	var picker: Control = _MarketingPickerScript.new()
	add_child(picker)
	(picker as Object).call("populate", project, era_id)
	(picker as Object).call("appear")
	(picker as Object).connect("confirmed", func(level: String):
		_marketing_selected_projects.append(proj_key)
		var target: Project = GameState.current_project if GameState.current_project != null else project
		if target != null:
			target.marketing_level = String(level)
		_do_release(project)
	)


# Actual release — extracted from _on_release_pressed so it can be called
# after the distribution modal.
func _do_release(project: Project) -> void:
	if project == null or project.is_released:
		return
	var rating_breakdown: Dictionary = PressRating.breakdown(project)
	# Collect the critics breakdown BEFORE ReleaseManager.release() runs,
	# because release() calls CriticsManager.clear_promo_for() and the
	# promo data will be gone after that.
	var cinematic_critics: Array = CriticsManager.evaluate_with_breakdown(project)
	# Snapshot stats BEFORE the release — used to compute deltas for the modal.
	var hype_at_release: float = GameState.hype
	var rep_before: float = GameState.reputation
	var fan_before: float = GameState.fanbase
	var prestige_before: int = GameState.prestige_points
	# Defer revenue payout until Beat 2 ("First sales") of the release modal
	# scene. ReleaseManager parks the revenue; release_modal calls
	# commit_revenue() when Beat 2 starts so the wallet only moves after the
	# moment of first sales lands. Without this flag the money lands at release
	# return — the modal still plays correctly but the HUD spoils Beat 1.
	var released: ReleasedGame = ReleaseManager.release(project, true)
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
	# Auto-close-after-action rule: after "Release game" is pressed, close
	# project_modal before opening release_modal. Earlier, project_modal
	# stayed on top of release_modal and players had to dismiss it manually.
	if _project_modal_visible:
		_close_project_modal()
	# Open the release modal with collected effects.
	var effects: Dictionary = {
		"rep_delta": GameState.reputation - rep_before,
		"fan_delta": GameState.fanbase - fan_before,
		"hype_at_release": hype_at_release,
		"prestige_delta": GameState.prestige_points - prestige_before,
	}
	# Cinematic press review — shown when there are critics with a promo copy.
	# Filter to had_promo == true. Settings checks the score threshold.
	var promo_critics: Array = []
	for entry in cinematic_critics:
		if bool(entry.get("had_promo", false)):
			promo_critics.append(entry)
	if not promo_critics.is_empty() and SettingsManager.cinematic_enabled_for_score(released.rating):
		_show_cinematic_sequence(promo_critics, project, released, effects)
	else:
		_show_release_modal(released, project, effects)
	_show_setup_panel()


# Sequential display of cinematic reviews (one critic at a time).
# After the queue drains — open release_modal.
func _show_cinematic_sequence(critics_queue: Array, project: Project, released: ReleasedGame, effects: Dictionary) -> void:
	if critics_queue.is_empty():
		_show_release_modal(released, project, effects)
		return
	var entry: Dictionary = critics_queue[0]
	var remaining: Array = critics_queue.slice(1)
	# Don't show duplicate.
	for child in get_children():
		if child is CinematicReview:
			return
	var cin := CinematicReview.new()
	add_child(cin)
	cin.populate(entry, project)
	cin.appear()
	# finished → next critic after a short pause.
	cin.finished.connect(func():
		get_tree().create_timer(0.3).timeout.connect(func():
			_show_cinematic_sequence(remaining, project, released, effects)))
	# skipped → bypass the rest of the queue, go straight to release_modal.
	cin.skipped.connect(func():
		_show_release_modal(released, project, effects))


# Handler for the fullscreen_review_requested signal.
# Shows the newspaper spread for the release's top-3 reviews. Fires from
# CriticsManager after 3 reviews accumulate (or by a fallback timer).
func _on_fullscreen_review_requested(critic_id: String, project: Project, score: int, full_text: String) -> void:
	# Cap: don't open more than 3 spreads at once.
	var active_count: int = 0
	for child in get_children():
		if child is FullscreenReview:
			active_count += 1
	if active_count >= 3:
		return
	var scene: PackedScene = load("res://scenes/ui/press/fullscreen_review.tscn")
	if scene == null:
		push_error("[fullscreen review] failed to load fullscreen_review.tscn")
		return
	var instance: FullscreenReview = scene.instantiate() as FullscreenReview
	if instance == null:
		return
	add_child(instance)
	# Look up critic data.
	var critic_data: Dictionary = {}
	for c in GameState.critics:
		if String(c.get("id", "")) == critic_id:
			critic_data = c.duplicate()
			break
	# Add publication_name.
	var pub_id: String = CriticsManager.get_publication_id(critic_id)
	critic_data["publication_name"] = _pub_display_name_for_fullscreen(pub_id)
	instance.populate(critic_data, project, score, full_text)
	instance.appear()


# Readable publication name (helper for the fullscreen handler).
func _pub_display_name_for_fullscreen(pub_id: String) -> String:
	if pub_id == "" or pub_id == "unknown":
		return "Редакция"
	if ContentLoader.has_method("get_publication"):
		var pub_data: Dictionary = ContentLoader.call("get_publication", pub_id)
		var n: String = String(pub_data.get("name", ""))
		if n != "":
			return n
	return pub_id.replace("pub_", "").capitalize()


# --- hiring ---

func _on_hire_pressed(candidate_id: String) -> void:
	# Fallback: if the player clicked "Hire" without hovering, the onboarding
	# hint must still trigger — otherwise it would skip forever.
	if not _onboarding_hire_hover_shown:
		_on_hire_row_first_hover()
	var hired: Employee = HiringManager.hire(candidate_id)
	if hired == null:
		_log("Найм %s не удался (нет денег или уже в команде)" % candidate_id)
		return
	_log("Нанят: %s (ЗП %.0f/нед)" % [hired.employee_name, hired.salary_per_week])
	_rebuild_hire_list()


# Callback from HiringPile.candidate_hired — "Hire" button on a card.
# HiringPile has already called HiringManager.hire() internally.
func _on_pile_candidate_hired(candidate_id: String) -> void:
	_log("Нанят через карточку-стопку: %s" % candidate_id)
	# Rebuild the flat list — the candidate is gone from the pool.
	_rebuild_hire_list()


# Callback from HiringDropZone via the "hiring_modals" group. Invoked when a
# drag-and-drop hire succeeds — refresh the UI.
func on_candidate_hired_dnd(candidate_id: String) -> void:
	_log("Нанят через drag-and-drop: %s" % candidate_id)
	_rebuild_hire_list()


func _rebuild_hire_list() -> void:
	if _hire_list == null:
		return
	# Sync the card stack to the current pool state.
	if _hiring_pile != null and is_instance_valid(_hiring_pile):
		_hiring_pile.refresh()
	for child in _hire_list.get_children():
		child.queue_free()
	# "Candidates waiting" counter — surfaces that openings aren't "one
	# closed slot" but a live stream of people.
	var available_count: int = 0
	for cand in HiringManager.candidates():
		if not HiringManager.is_already_hired(String(cand.get("id", ""))):
			available_count += 1
	if _hire_count_label != null:
		if available_count == 0:
			_hire_count_label.text = "Пока никого нет — заглядывай позже."
		elif available_count == 1:
			_hire_count_label.text = "Один кандидат хочет к тебе в студию."
		else:
			_hire_count_label.text = "%d человек готовы прийти к тебе. Открой 2 вакансии — наймёшь сразу двух." % available_count
	# D1 + D2: each candidate gets its own row with its own "Hire" button.
	# Clicking anywhere on the row (outside the button) selects the candidate
	# in the HiringPile showcase. HSeparators sit between rows.
	var first_row: bool = true
	for candidate in HiringManager.candidates():
		var id_value: String = String(candidate.get("id", ""))
		if HiringManager.is_already_hired(id_value):
			continue
		if not first_row:
			var sep_line := HSeparator.new()
			sep_line.add_theme_color_override("color", Colors.INK_FAINT)
			_hire_list.add_child(sep_line)
		first_row = false
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", Spacing.SPACE_3)
		# D1: min height 80, clip avatars/labels so nothing bleeds onto the
		# next row (paper+ink visual contract).
		row.custom_minimum_size = Vector2(0, 80)
		row.clip_contents = true
		# Row swallows clicks on empty areas to drive _on_hire_row_clicked;
		# the inner "Hire" Button handles its own click before bubbling up.
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		row.gui_input.connect(_on_hire_row_input.bind(id_value))
		# Portrait avatar.
		var avatar := _make_avatar(id_value, String(candidate.get("name", "?")), 48, "")
		row.add_child(avatar)
		# Instead of a raw formula — VBox with name+role and 4 D/K/A/S bars.
		var skills: Dictionary = candidate.get("skills", {})
		var role_text: String = _role_hint_for_skills(skills)
		var info_col := VBoxContainer.new()
		info_col.add_theme_constant_override("separation", Spacing.SPACE_1)
		info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name_lbl := Label.new()
		name_lbl.text = "%s · %s" % [String(candidate.get("name", "?")), role_text]
		name_lbl.theme_type_variation = "body"
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Autowrap — otherwise name_lbl + button would set the row min width
		# to ~430 and inflate the left column to 700+.
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_lbl.custom_minimum_size = Vector2(120, 0)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.add_child(name_lbl)
		info_col.add_child(_build_employee_skill_strip(skills))
		row.add_child(info_col)
		var btn := Button.new()
		btn.text = "Нанять (%.0f$)" % HiringManager.hire_cost(candidate)
		btn.disabled = not HiringManager.can_hire(candidate)
		btn.pressed.connect(_on_hire_pressed.bind(id_value))
		# Tooltip — 3 paragraphs (cost + payroll effect + skills/dominant).
		var effect: Dictionary = EconomyForecast.predict_hire_effect(candidate, GameState.team)
		var dominant_stage: String = _dominant_stage_for_skills(skills)
		var dominant_label: String = String(STAGE_LABEL.get(dominant_stage, dominant_stage))
		var strength: String = _strength_phrase(skills, dominant_stage)
		btn.tooltip_text = "Стоимость найма — %d недели ЗП авансом.\n$ %s/нед × %d нед = $ %s\n\nПосле найма payroll: $ %s/нед → $ %s/нед\n%s\n\n%s: %s\nДоминанта — %s. %s." % [
			HiringManager.HIRE_COST_WEEKS,
			_format_money(float(candidate.get("salary", 0))),
			HiringManager.HIRE_COST_WEEKS,
			_format_money(float(effect.get("hire_cost", 0))),
			_format_money(float(effect.get("payroll_before", 0))),
			_format_money(float(effect.get("payroll_after", 0))),
			String(effect.get("growth_phrase", "")),
			String(candidate.get("name", "?")),
			_format_skills_inline(skills),
			dominant_label,
			strength,
		]
		# First hover on any row → onboarding toast.
		if not _onboarding_hire_hover_shown:
			row.mouse_entered.connect(_on_hire_row_first_hover)
		# Tag row meta with candidate_id so we can update the button without rebuilding.
		row.set_meta("candidate_id", id_value)
		row.set_meta("hire_button", btn)
		_hire_list.add_child(row)
	# Cache the data hash so the next _on_money_changed doesn't rebuild the
	# list when the candidate set hasn't changed.
	_hire_last_data_hash = _compute_hire_data_hash()


# Lightweight pass over candidates to compute the hash. Considers only
# id + salary (the bits that determine the row content). hire_cost depends
# on salary constantly, so identical salary means identical cost.
func _compute_hire_data_hash() -> int:
	var sig: String = ""
	for candidate in HiringManager.candidates():
		var id_v: String = String(candidate.get("id", ""))
		if HiringManager.is_already_hired(id_v):
			continue
		sig += "%s|%.2f;" % [id_v, float(candidate.get("salary", 0.0))]
	return hash(sig)


# First hover on any candidate row → onboarding toast.
# Single-shot: after _onboarding_hire_hover_shown=true it never fires again.
# Also called from the first "Hire" click (via _on_hire_pressed) so the
# fallback works for players who clicked without hovering.
func _on_hire_row_first_hover() -> void:
	if _onboarding_hire_hover_shown:
		return
	_onboarding_hire_hover_shown = true
	_show_toast("4 кандидата — твоя стартовая команда. Полоски Д/К/А/З — навыки по стадиям.", "info")


# D2: click a candidate row → HiringPile shows that candidate as the
# showcase preview. The inner "Hire" button still handles its own clicks
# (Godot dispatches mouse events to focused children first), so this only
# fires on empty areas of the row.
func _on_hire_row_input(event: InputEvent, candidate_id: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	if _hiring_pile != null and is_instance_valid(_hiring_pile):
		_hiring_pile.set_selected_candidate(candidate_id)


# Lightweight refresh of "Hire" buttons — disabled state by current money,
# no row recreation (preserves hover/focus/animation and avoids re-uploading
# heavy avatar textures).
func _refresh_hire_button_states() -> void:
	if _hire_list == null:
		return
	for row in _hire_list.get_children():
		if not (row is HBoxContainer):
			continue
		var hb := row as HBoxContainer
		if not hb.has_meta("candidate_id") or not hb.has_meta("hire_button"):
			continue
		var cid: String = String(hb.get_meta("candidate_id"))
		var btn_v: Variant = hb.get_meta("hire_button")
		if btn_v == null or not (btn_v is Button):
			continue
		var btn := btn_v as Button
		# Fetch the current candidate (could have changed even with matching hash).
		var candidate: Dictionary = {}
		for c in HiringManager.candidates():
			if String(c.get("id", "")) == cid:
				candidate = c
				break
		if candidate.is_empty():
			continue
		btn.disabled = not HiringManager.can_hire(candidate)


# --- progress updates ---

func _refresh_stage_bars() -> void:
	var project: Project = GameState.current_project
	if project == null:
		return
	# _project_info_label — title and combination only, no raw focus values.
	# Focus is shown on its own line in _project_focus_label by preset name
	# ("Сбалансированно", "Геймплей-фокус", "свой расклад").
	_project_info_label.text = "«%s» · %s / %s / %s" % [
		project.title,
		ContentLoader.get_genre(project.genre_id).get("name", project.genre_id),
		ContentLoader.get_theme(project.theme_id).get("name", project.theme_id),
		ContentLoader.get_console(project.console_id).get("name", project.console_id),
	]
	if _project_focus_label != null:
		_project_focus_label.text = "Фокус: %s" % _format_focus_preset_label(project.focus_weights)
	# Stage rows — main progress + thin quality overlay.
	for i in STAGES.size():
		var stage: String = STAGES[i]
		var bar: ProgressBar = _stage_bars.get(stage)
		if bar != null:
			bar.value = float(project.progress.get(stage, 0.0))
		# Quality overlay — width proportional to quality/100. Quality range
		# is 0..~100 (QUALITY_PER_SKILL=9.0 × stage_weight × N ticks). Clamp 0..1.
		var q_rect: ColorRect = _stage_quality_overlays.get(stage)
		if q_rect != null:
			var quality_ratio: float = clampf(float(project.quality.get(stage, 0.0)) / 100.0, 0.0, 1.0)
			q_rect.size = Vector2(280.0 * quality_ratio, 3)
		# Tooltip on bar_wrap — human phrase, not a number.
		var wrap: Control = _stage_bar_wraps.get(stage)
		if wrap != null:
			var prog_pct: int = int(float(project.progress.get(stage, 0.0)) * 100.0)
			var q_phrase: String = _quality_phrase(float(project.quality.get(stage, 0.0)))
			wrap.tooltip_text = "%s\nПрогресс: %d%%\nКачество: %s" % [
				STAGE_LABEL.get(stage, stage), prog_pct, q_phrase,
			]


# Word-form quality assessment 0..N → "слабо/средне/хорошо/отлично".
# Quality range in this project: 0..~100 (QUALITY_PER_SKILL × stage_weight × ticks).
func _quality_phrase(q: float) -> String:
	if q >= 75.0:
		return "отлично"
	if q >= 50.0:
		return "хорошо"
	if q >= 25.0:
		return "средне"
	return "слабо"


# Updates the three "What influences the result" lines inside project_modal.
# No raw numbers — word-form notes + colour (LIME / MUSTARD).
# Called from _show_dev_panel and _on_project_progressed. If current_project
# is null — clears the lines (the modal is hidden anyway).
func _refresh_project_factors() -> void:
	if _factor_focus_label == null or _factor_team_label == null or _factor_market_label == null:
		return
	var project: Project = GameState.current_project
	if project == null:
		_factor_focus_label.text = ""
		_factor_team_label.text = ""
		_factor_market_label.text = ""
		if _factor_progress_label != null:
			_factor_progress_label.text = ""
		return
	# --- 1. Фокус ↔ жанр ----------------------------------------------------
	# Логика: смотрим какая стадия у жанра самая «требовательная» (max stage_weight)
	# и какая стадия у игрока в фокусе (max focus_weights). Если они совпадают
	# или близки по «сильным двум» — фокус подходит. Иначе — нет.
	var genre_data: Dictionary = ContentLoader.get_genre(project.genre_id)
	var stage_weights: Dictionary = genre_data.get("stage_weights", {})
	var focus: Dictionary = project.focus_weights
	var genre_top_stage: String = ""
	var genre_top_value: float = -1.0
	for stage in STAGES:
		var w: float = float(stage_weights.get(stage, 1.0))
		if w > genre_top_value:
			genre_top_value = w
			genre_top_stage = stage
	var focus_top_stage: String = ""
	var focus_top_value: float = -1.0
	for stage in STAGES:
		var w: float = float(focus.get(stage, 0.25))
		if w > focus_top_value:
			focus_top_value = w
			focus_top_stage = stage
	# focus considered «aligned» если max focus попадает в верхнюю половину stage_weights
	# (т.е. focus идёт на стадию, которая важна жанру).
	var focus_stage_genre_weight: float = float(stage_weights.get(focus_top_stage, 1.0))
	var focus_aligned: bool = focus_stage_genre_weight >= 1.05  # жанр явно требует этой стадии
	# Сбалансированный preset (все по 0.25) считаем «нейтрально-подходящим» если у жанра
	# нет явной доминанты (max < 1.15). Иначе — несовпадение есть.
	var focus_is_balanced: bool = absf(focus_top_value - 0.25) < 0.05
	if focus_is_balanced and genre_top_value < 1.15:
		_factor_focus_label.text = "✓ Сбалансированный фокус хорошо ложится на этот жанр"
		_factor_focus_label.add_theme_color_override("font_color", Colors.LIME_2)
	elif focus_aligned:
		_factor_focus_label.text = "✓ Фокус подходит жанру — упор на %s" % String(STAGE_LABEL.get(focus_top_stage, focus_top_stage)).to_lower()
		_factor_focus_label.add_theme_color_override("font_color", Colors.LIME_2)
	else:
		# Фокус смещён в сторону, неважную жанру. Подсказываем какую стадию жанр любит.
		var genre_label: String = String(genre_data.get("name", project.genre_id))
		var top_label: String = String(STAGE_LABEL.get(genre_top_stage, genre_top_stage)).to_lower()
		_factor_focus_label.text = "⚠ Фокус не попадает в жанр — %s важнее всего для «%s»" % [top_label, genre_label]
		_factor_focus_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	# --- 2. Навыки команды --------------------------------------------------
	# Считаем team_skill_sum по 4 стадиям. Среднее → сравниваем каждую стадию.
	# Сильные = выше среднего × 1.15; слабые = ниже среднего × 0.85.
	var team_sums: Dictionary = {}
	var avg_sum: float = 0.0
	for stage in STAGES:
		var s: float = TeamManager.team_skill_sum(GameState.team, stage)
		team_sums[stage] = s
		avg_sum += s
	avg_sum /= float(STAGES.size())
	var strong: Array[String] = []
	var weak: Array[String] = []
	for stage in STAGES:
		var s: float = float(team_sums.get(stage, 0.0))
		var label_l: String = String(STAGE_LABEL.get(stage, stage)).to_lower()
		if avg_sum > 0.01 and s >= avg_sum * 1.15:
			strong.append(label_l)
		elif avg_sum > 0.01 and s <= avg_sum * 0.85:
			weak.append(label_l)
	if strong.is_empty() and weak.is_empty():
		_factor_team_label.text = "Команда: ровная, без явных сильных и слабых сторон"
		_factor_team_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	elif weak.is_empty():
		_factor_team_label.text = "Команда: сильно вытянет %s" % ", ".join(strong)
		_factor_team_label.add_theme_color_override("font_color", Colors.LIME_2)
	elif strong.is_empty():
		_factor_team_label.text = "Команда: слабо подтянет %s" % ", ".join(weak)
		_factor_team_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	else:
		_factor_team_label.text = "Команда: сильна в %s, слаба в %s" % [", ".join(strong), ", ".join(weak)]
		_factor_team_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	# --- 3. Тренд платформы (genre_bias консоли) ----------------------------
	# Используем consoles[console_id].genre_bias[genre_id]. 1.10+ — «в моде»,
	# 0.95- — «редок». Иначе — нейтрально.
	var console_data: Dictionary = ContentLoader.get_console(project.console_id)
	var console_bias_map: Dictionary = console_data.get("genre_bias", {})
	var console_bias: float = float(console_bias_map.get(project.genre_id, 1.0))
	var genre_name_lc: String = String(genre_data.get("name", project.genre_id)).to_lower()
	var console_name: String = String(console_data.get("name", project.console_id))
	if console_bias >= 1.10:
		_factor_market_label.text = "Жанр «%s» сейчас в моде на этой платформе" % genre_name_lc
		_factor_market_label.add_theme_color_override("font_color", Colors.LIME_2)
	elif console_bias < 0.95:
		_factor_market_label.text = "Жанр «%s» редок на этой платформе" % genre_name_lc
		_factor_market_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	else:
		_factor_market_label.text = "Тренд платформы «%s» к жанру — нейтральный" % console_name
		_factor_market_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	# --- 4. По ходу разработки (Проход 6 / Этап 2) ---
	# Реактивная строка — обновляется каждый tick. Источник истины:
	# DevelopmentSim.stage_health() — относительное quality_per_tick по стадиям.
	# hot/cold/warm — игрок видит «что сейчас тащит», «что отстаёт». Иконка 🔥 / ❄
	# + словесная пометка. Никаких сырых чисел.
	if _factor_progress_label != null:
		var health: Dictionary = DevelopmentSim.stage_health(project, GameState.team)
		var hot_stages: Array[String] = []
		var cold_stages: Array[String] = []
		for stage in STAGES:
			var label: String = String(health.get(stage, {}).get("label", "warm"))
			if label == "hot":
				hot_stages.append(stage)
			elif label == "cold":
				cold_stages.append(stage)
		if hot_stages.is_empty() and cold_stages.is_empty():
			_factor_progress_label.text = "Идёт: команда тянет всё ровно"
			_factor_progress_label.add_theme_color_override("font_color", Colors.LIME_2)
		elif hot_stages.size() >= 1 and cold_stages.is_empty():
			var hot_labels: Array[String] = []
			for s in hot_stages:
				hot_labels.append(String(STAGE_LABEL.get(s, s)).to_lower())
			_factor_progress_label.text = "Идёт: сильно тащит %s" % ", ".join(hot_labels)
			_factor_progress_label.add_theme_color_override("font_color", Colors.LIME_2)
		elif cold_stages.size() >= 1 and hot_stages.is_empty():
			var cold_labels: Array[String] = []
			for s in cold_stages:
				cold_labels.append(String(STAGE_LABEL.get(s, s)).to_lower())
			_factor_progress_label.text = "Идёт: %s буксует — подтяни" % ", ".join(cold_labels)
			_factor_progress_label.add_theme_color_override("font_color", Colors.MAGENTA_2)
		else:
			var hot_label: String = String(STAGE_LABEL.get(hot_stages[0], hot_stages[0])).to_lower()
			var cold_label: String = String(STAGE_LABEL.get(cold_stages[0], cold_stages[0])).to_lower()
			_factor_progress_label.text = "Идёт: %s в потоке, %s буксует" % [hot_label, cold_label]
			_factor_progress_label.add_theme_color_override("font_color", Colors.MUSTARD_2)


# --- signals ---

func _on_money_changed(value: float) -> void:
	# Pulse the money chip with a floating delta. Payroll is handled
	# separately in _on_payroll_charged, so here we only pulse for
	# non-payroll changes. payroll_charged.emit fires RIGHT AFTER
	# money_changed.emit, and the payroll pulse is also magenta — so we
	# detect payroll: if delta < 0 and equals weekly_payroll, we skip here
	# (one pulse per payroll, not two).
	var delta: float = value - _last_money
	_last_money = value
	_update_status()
	# Recompute runway / money state / budget on every money change.
	_refresh_economy_ui()
	# E: HUD budget button text follows the cash on every change.
	_refresh_budget_chip_text()
	# Hire lives in team_drawer; upgrades — in upgrades_drawer. Incremental
	# update only when the relevant drawer is open.
	if _team_drawer_visible:
		# Incremental update of the hire section.
		var new_hire_hash: int = _compute_hire_data_hash()
		if new_hire_hash == _hire_last_data_hash:
			_refresh_hire_button_states()
		else:
			_rebuild_hire_list()  # updates _hire_last_data_hash inside
	if _upgrades_drawer_visible:
		var new_upg_hash: int = _compute_upgrades_data_hash()
		if new_upg_hash == _upgrades_last_data_hash:
			_refresh_upgrades_button_states()
		else:
			_rebuild_upgrades()  # updates _upgrades_last_data_hash inside
	if absf(delta) < 1.0:
		return
	# If delta = -weekly_payroll(team) → this is payroll, leave it to the payroll pulse handler.
	if delta < 0.0 and not GameState.team.is_empty():
		var payroll: float = TeamManager.weekly_payroll(GameState.team)
		if payroll > 0.0 and is_equal_approx(delta, -payroll):
			return
	_pulse_chip(_hud_money_chip, _hud_money_label, delta, true)


func _on_project_started(project: Project) -> void:
	_show_dev_panel()
	# Subscribe to the new project's focus_changed signal. RefCounted Project
	# is recreated on every start, so the subscription is one-off per
	# instance. No disconnect needed — the previous Project no longer exists
	# (GameState.current_project has been overwritten).
	if project != null and not project.focus_changed.is_connected(_on_project_focus_changed):
		project.focus_changed.connect(_on_project_focus_changed)
	# Project started — the "New project" button becomes disabled.
	_refresh_new_project_btn_state()
	# Close the "New project" drawer if it was open.
	if _setup_drawer_visible:
		_setup_drawer_visible = false
		if _setup_drawer != null:
			_setup_drawer.visible = false
	# Toast info + flash PROJECT + reset milestone cache + caption.
	var genre_name: String = ContentLoader.get_genre(project.genre_id).get("name", project.genre_id)
	var theme_name: String = ContentLoader.get_theme(project.theme_id).get("name", project.theme_id)
	var console_name: String = ContentLoader.get_console(project.console_id).get("name", project.console_id)
	_show_toast("Старт: %s (%s/%s/%s)" % [project.title, genre_name, theme_name, console_name], "info")
	_flash_card(_dev_panel_card, false)
	_last_progress_milestone = 0.0
	_last_hype_risk = ""
	# Reset the single-shot auto-pop flag for the new project.
	_project_finished_modal_shown = false
	# Reset the title input and update the placeholder for the next project
	# number (GameState.released_games doesn't include the current one yet,
	# but released_games.size() + 1 already equals the next number).
	if _title_input != null:
		_title_input.text = ""
		_title_input.placeholder_text = "Проект #%d" % (GameState.released_games.size() + 1)
	_update_studio_caption()
	# Explicit toast about the up-front fee — "transparent link $1000 → $30k".
	var forecast: Dictionary = EconomyForecast.predict_remaining(project, GameState.team)
	var total_est: int = int(forecast.get("remaining_cost", 0)) + int(ProjectManager.PROJECT_START_COST)
	_show_toast("Стартовый взнос $ %d — оплачен. Полный бюджет ~$ %s" % [
		int(ProjectManager.PROJECT_START_COST), _format_money(total_est)
	], "info")


func _on_project_progressed(project: Project) -> void:
	_refresh_stage_bars()
	# "Why" factors — recomputed every tick: the team may have changed, the
	# focus preset may have been toggled, the platform trend is stable but
	# the button is bound to it. No heavy work — 3 dict reads and 4 stage
	# loops.
	_refresh_project_factors()
	_update_status()
	# Milestone flash at 25%/50%/75%/100%. Computed from average progress.
	if project != null:
		var total_progress: float = 0.0
		for stage in STAGES:
			total_progress += float(project.progress.get(stage, 0.0))
		var avg_progress: float = total_progress / float(STAGES.size())
		var milestones: Array[float] = [0.25, 0.5, 0.75, 1.0]
		for m in milestones:
			if avg_progress >= m and _last_progress_milestone < m:
				# Flash + bg-pulse at 100% ("ready for release").
				_flash_card(_dev_panel_card, m >= 1.0)
				_last_progress_milestone = m
				break
		# Enable the release button when the project is ready. Used to be
		# driven from _on_next_week_pressed — now automatic every tick.
		# Guard against is_released — ReleaseManager.release() can re-emit
		# project_progressed before current_project is cleared, in which
		# case _maybe_auto_pop_project_modal would put project_modal back
		# on top of release_modal.
		if project.is_finished() and not project.is_released:
			# Sync button text to the state change.
			_release_button.text = "Выпустить игру"
			_release_button.disabled = false
			# A significant modal pops on its own. Project is ready for
			# release (all 4 stages >= 1.0) — auto-raise project_modal. The
			# game flags the release moment rather than waiting for the
			# player to guess to click the poster.
			_maybe_auto_pop_project_modal()
	_update_studio_caption()


# Detects the moment a project becomes ready and auto-pops project_modal.
# Guards:
#   * _project_finished_modal_shown — single-shot per project run (reset in
#     _on_project_started). If the player closed the modal, we don't reopen.
#   * project_modal already open — don't reopen.
#   * a different fullscreen modal is open (event/release/endgame/finale)
#     — don't override it; wait until it closes. (Release won't trigger
#     while those modals are open — they apply modal-pause and
#     project_progressed isn't emitted; but EmployeeModal does not pause
#     time, so it shouldn't be overridden either.)
func _maybe_auto_pop_project_modal() -> void:
	if _project_finished_modal_shown:
		return
	if _project_modal != null and is_instance_valid(_project_modal) and _project_modal.visible:
		_project_finished_modal_shown = true
		return
	for child in get_children():
		if child is EmployeeModal or child is EventModal or child is ReleaseModal \
				or child is EndgameAnnouncementModal or child is FinaleCurtainModal:
			# Defer — wait for that modal to close. Return without setting
			# the flag so the next tick retries. (In practice
			# project_progressed only fires on a tick, and pause-modals
			# block ticks — so the other modal closes quickly and the
			# project returns to _on_project_progressed unobstructed.)
			return
	_project_finished_modal_shown = true
	_show_project_modal()
	# Explanatory toast — the player understands "why the window opened by itself".
	_show_toast("Проект готов. Выпускай.", "success")


func _on_project_released(rg: ReleasedGame) -> void:
	_update_status()
	# Game released — no project, the "New project" button is enabled again.
	_refresh_new_project_btn_state()
	# Success toast removed — the release modal now carries the rendered
	# payout moment (rating + sales + effects + poster → shelf + bills).
	# Flash on PROJECT stays as a "card closed" cue.
	# Stat pulse arrives via incoming money_changed / reputation_changed /
	# fanbase_changed signals — no extra code needed.
	if rg != null:
		_flash_card(_dev_panel_card, true)
		# Confetti on release. Palette: accent by rating.
		var p20a2_accent: Color = Colors.MUSTARD
		if rg != null and "rating" in rg:
			p20a2_accent = Colors.for_rating(int(rg.rating))
		ContextAnimations.play_release_celebration(self, p20a2_accent)
	_last_progress_milestone = 0.0
	_last_hype_risk = ""
	# After release the live-focus is useless (the project no longer ticks)
	# — hide the block. The setup drawer for the next project uses its own
	# _focus_sliders/_focus_preset_buttons (unrelated to the live block).
	if _live_focus_block != null:
		_live_focus_block.visible = false
	_update_studio_caption()


func _on_team_changed() -> void:
	_update_status()
	if _dev_panel_card.visible:
		_refresh_stage_bars()
		# Changing the team composition shifts the "strong/weak sides" factor.
		_refresh_project_factors()
	if _upgrades_panel_card != null and _upgrades_panel_card.visible:
		_rebuild_upgrades()
	_rebuild_team_panel()
	# Payroll changes on hire/departure → recompute runway and BUDGET.
	_refresh_economy_ui()
	# Detect new employee (by comparing to _last_team_ids).
	var current_ids: Array[String] = []
	for emp in GameState.team:
		current_ids.append(emp.id)
	# Find added (present in current, missing from last).
	var added: Array[String] = []
	for id in current_ids:
		if not _last_team_ids.has(id):
			added.append(id)
	# Toast on hire + flash card. The studio_room reaction lives in its own
	# team_changed handler (avatar pop-in).
	for id in added:
		var emp: Employee = GameState.find_employee(id)
		if emp != null:
			# Pick a "role" by dominant skill.
			var role: String = _role_hint_for_employee(emp)
			_show_toast("Нанят %s — %s" % [emp.employee_name, role], "info")
	if not added.is_empty():
		_flash_card(_team_panel_card, false)
	_last_team_ids = current_ids
	_update_studio_caption()


# Роль по доминирующему скиллу — для toast'а найма.
func _role_hint_for_employee(emp: Employee) -> String:
	var best_stage: String = ""
	var best_value: float = -1.0
	for stage in STAGES:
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


# =============================================================================
# Visual D/K/A/S pattern in place of raw formulas
# (e.g. d=0.30 c=0.30 a=0.30 s=0.30) in candidate rows and training list.
# =============================================================================

# Returns the dominant stage from a skills dictionary (used for role + tooltip).
func _dominant_stage_for_skills(skills: Dictionary) -> String:
	var best_stage: String = "design"
	var best_value: float = -1.0
	for stage in STAGES:
		var v: float = float(skills.get(stage, 0.0))
		if v > best_value:
			best_value = v
			best_stage = stage
	return best_stage


# Word-form role from a skills dictionary (универсал / дизайнер / программист / художник / звуковик).
# Same logic as `_role_hint_for_employee`, but takes a Dictionary (for candidates).
func _role_hint_for_skills(skills: Dictionary) -> String:
	var best_stage: String = ""
	var best_value: float = -1.0
	for stage in STAGES:
		var v: float = float(skills.get(stage, 0.0))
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


# D/K/A/S strip: 4 mini-bars (28×4 px each) + a glyph caption under each.
# Fill length = skill × 28 px (int-rounded), fill colour = Colors.for_stage.
# Background track is Colors.PAPER_3. Returns an HBoxContainer to drop into a row.
const _SKILL_BAR_WIDTH: int = 28
const _SKILL_BAR_HEIGHT: int = 4
const _STAGE_GLYPHS: Dictionary = {
	"design": "Д",
	"code":   "К",
	"art":    "А",
	"sound":  "З",
}

func _build_employee_skill_strip(skills: Dictionary) -> HBoxContainer:
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", Spacing.SPACE_2)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for stage in STAGES:
		var pair := VBoxContainer.new()
		pair.add_theme_constant_override("separation", 2)
		pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Bar: fixed 28×4px size. Track + fill (left-aligned).
		var bar_wrap := Control.new()
		bar_wrap.custom_minimum_size = Vector2(_SKILL_BAR_WIDTH, _SKILL_BAR_HEIGHT)
		bar_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Track — grey background strip.
		var track := ColorRect.new()
		track.color = Colors.PAPER_3
		track.size = Vector2(_SKILL_BAR_WIDTH, _SKILL_BAR_HEIGHT)
		track.set_anchors_preset(Control.PRESET_FULL_RECT)
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_wrap.add_child(track)
		# Fill — coloured segment, width = skill × 28.
		var skill_value: float = clampf(float(skills.get(stage, 0.0)), 0.0, 1.0)
		var fill_width: int = int(round(skill_value * float(_SKILL_BAR_WIDTH)))
		if skill_value > 0.0 and fill_width < 1:
			fill_width = 1  # at least 1px so a micro-skill stays visible
		if fill_width > 0:
			var fill := ColorRect.new()
			fill.color = Colors.for_stage(stage)
			fill.size = Vector2(fill_width, _SKILL_BAR_HEIGHT)
			fill.position = Vector2.ZERO
			fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar_wrap.add_child(fill)
		pair.add_child(bar_wrap)
		# Glyph "Д20" / "К50" / "А30" / "З40" under the bar — letter + value (skill×100).
		# Having the number next to the letter keeps candidates from looking identical at a glance.
		var skill_val_for_label: float = clampf(float(skills.get(stage, 0.0)), 0.0, 1.0)
		var skill_num: int = int(round(skill_val_for_label * 100.0))
		var glyph := Label.new()
		glyph.text = "%s%d" % [String(_STAGE_GLYPHS.get(stage, "?")), skill_num]
		glyph.theme_type_variation = "xs"
		glyph.add_theme_color_override("font_color", Colors.INK_SOFT)
		glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		glyph.custom_minimum_size = Vector2(_SKILL_BAR_WIDTH, 0)
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pair.add_child(glyph)
		strip.add_child(pair)
	return strip


# Inline skill formatting for the hire tooltip:
# "дизайн 0.80 / код 0.40 / арт 0.30 / звук 0.20".
func _format_skills_inline(skills: Dictionary) -> String:
	var parts: Array[String] = []
	for stage in STAGES:
		var name_l: String = String(STAGE_LABEL.get(stage, stage)).to_lower()
		parts.append("%s %.2f" % [name_l, float(skills.get(stage, 0.0))])
	return " / ".join(parts)


# Word-form strength assessment by dominant stage — used in the tooltip.
func _strength_phrase(skills: Dictionary, dominant: String) -> String:
	var v: float = float(skills.get(dominant, 0.0))
	if v >= 0.75:
		return "Сильная карта"
	if v >= 0.55:
		return "Средняя карта"
	return "Универсал, но без явной сильной стороны"


func _on_payroll_charged(amount: float, week: int) -> void:
	_log("Неделя %d: payroll −%.0f$" % [week, amount])
	# Payroll does NOT pulse — it's an expected weekly cost, not an "event".
	# Otherwise the HUD flashes magenta every week and the player learns to
	# ignore it. The money chip updates silently via _on_money_changed from
	# GameState.spend_money.


func _on_morale_changed(employee: Employee, delta: float, reason: String) -> void:
	if absf(delta) >= 1.0:
		_log("Мораль %s: %+.1f (%s) → %.0f" % [employee.employee_name, delta, reason, employee.morale])
	# Refresh employee rows on morale change.
	if _upgrades_panel_card != null and _upgrades_panel_card.visible:
		_rebuild_upgrades()
	# Incremental update instead of a full rebuild. Previously every
	# morale_changed triggered queue_free + recreate of all 6 rows. Now —
	# only this emp's morale_lbl.
	_update_team_panel_morale(employee.id)
	# On a morale pulse — flash TEAM (border) + pulse the employee row.
	if absf(delta) >= 1.0:
		_flash_card(_team_panel_card, false)
		# Pulse the morale chip of this specific employee (chip is now stable).
		var chip: PanelContainer = _team_morale_chips.get(employee.id)
		if chip != null and is_instance_valid(chip):
			# morale_lbl is stable now (the chip isn't recreated); read it
			# via meta to avoid depending on the first child position.
			var lbl_morale: Label = chip.get_meta("morale_lbl") if chip.has_meta("morale_lbl") else (chip.get_child(0) as Label)
			_pulse_chip(chip, lbl_morale, delta, false)
		# Large drop/rise — toast.
		if absf(delta) >= 10.0:
			var kind: String = "success" if delta > 0.0 else "warning"
			_show_toast("Мораль %s: %+.0f" % [employee.employee_name, delta], kind)


func _on_life_event_pending(event: Dictionary) -> void:
	_log("СОБЫТИЕ: %s" % event.get("summary", ""))
	_rebuild_events_panel()
	# Auto fullscreen modal only fires for 3 types: crisis (soft bankruptcy),
	# campaign_complete (endgame entry via EndgameAnnouncementModal), and
	# meta_finale_started (finale entry via FinaleCurtainModal). Everything
	# else just goes into the feed — the player clicks "Открыть →" themselves.
	var event_type: String = String(event.get("type", ""))
	if event_type == "crisis" or event_type == "campaign_complete" or event_type == "meta_finale_started":
		_show_event_modal(event)
	else:
		# Light toast "new event in the feed" so the player notices something on the right.
		_show_toast("Новое событие в ленте справа", "info")
	# Flash EVENTS (with bg-pulse — important event).
	_flash_card(_events_panel_card, true)
	_update_studio_caption()


func _show_event_modal(event: Dictionary) -> void:
	# Don't duplicate the modal — only one active at a time.
	# Endgame entry and pre-finale are separate specialised modals.
	# campaign_complete → EndgameAnnouncementModal ("era chime", ~5s).
	# meta_finale_started → FinaleCurtainModal (theatrical curtain).
	for child in get_children():
		if child is EventModal or child is EndgameAnnouncementModal or child is FinaleCurtainModal:
			return
	var event_type: String = String(event.get("type", ""))
	if event_type == "campaign_complete":
		_show_endgame_announcement(event)
		return
	if event_type == "meta_finale_started":
		_show_finale_curtain(event)
		return
	var modal := EventModal.new()
	add_child(modal)
	modal.populate(event)
	modal.choice_selected.connect(_on_modal_choice_selected)
	# Modal pauses time via the TimeManager counter.
	TimeManager.push_modal_pause()
	modal.dismissed.connect(_on_event_modal_dismissed)
	modal.appear()


# "Era chime". EndgameAnnouncementModal manages modal-pause via
# TimeManager.push/pop. On choice_selected — resolve through EventsManager
# (same pipeline as a regular event modal); endgame_started signal arrives
# from EndgameManager.apply_campaign_complete.
func _show_endgame_announcement(event: Dictionary) -> void:
	var modal := EndgameAnnouncementModal.new()
	add_child(modal)
	# Pull short goal names from the UI table (EndgameManager stores the long
	# narrative through _complete_goal summary — not suitable for a preview list).
	var goal_labels: Array = []
	for goal_id in EndgameManager.GOAL_IDS:
		goal_labels.append(_endgame_goal_short_label(goal_id))
	modal.populate(event, goal_labels)
	modal.choice_selected.connect(_on_modal_choice_selected)
	modal.dismissed.connect(_on_endgame_announcement_dismissed)
	modal.appear()


# "Curtain before the finale". FinaleCurtainModal is the moment between the
# main game and the finale. The card uses paper-2 (we're still in the main
# game); the bg-tween to the finale palette happens in _show_finale_mode
# after resolve.
func _show_finale_curtain(event: Dictionary) -> void:
	var modal := FinaleCurtainModal.new()
	add_child(modal)
	modal.populate(event)
	modal.choice_selected.connect(_on_modal_choice_selected)
	modal.dismissed.connect(_on_finale_curtain_dismissed)
	modal.appear()


func _on_event_modal_dismissed() -> void:
	TimeManager.pop_modal_pause()


# Onboarding toast after EndgameAnnouncementModal dismiss. Single-shot.
# First toast 1s after dismiss; second 4s later (optional).
func _on_endgame_announcement_dismissed() -> void:
	if _onboarding_endgame_shown:
		return
	_onboarding_endgame_shown = true
	get_tree().create_timer(1.0).timeout.connect(func():
		_show_toast("Эндгейм — финал кампании. Цели сами выполнятся со временем; следи за прогрессом справа.", "info"))
	get_tree().create_timer(4.0).timeout.connect(func():
		_show_toast("Можно завершить партию досрочно через кнопку внизу карточки эндгейма.", "info"))


# After the curtain — modal dismissed, EventsManager.resolve will fire
# choice_selected (handled by _on_modal_choice_selected), FinaleManager.apply_choice
# sets state and emits finale_triggered → _on_finale_triggered → _show_finale_mode.
# Pure placeholder here — pause/pop is handled by the modal itself.
func _on_finale_curtain_dismissed() -> void:
	pass


func _on_modal_choice_selected(event_id: int, choice_key: String) -> void:
	# For CRISIS.layoff — open the employee picker sub-modal. EventsManager.resolve
	# will be called from inside the picker after the player chooses.
	if choice_key == "layoff":
		# Make sure it's a crisis event (other events don't use layoff).
		for ev in GameState.pending_events:
			if int(ev.get("id", -1)) == event_id and String(ev.get("type", "")) == "crisis":
				_show_layoff_picker(event_id)
				return
	EventsManager.resolve(event_id, choice_key)


func _on_studio_employee_clicked(employee_id: String) -> void:
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return
	# Don't duplicate the modal.
	for child in get_children():
		if child is EmployeeModal:
			return
	var modal := EmployeeModal.new()
	add_child(modal)
	modal.populate(emp)
	modal.train_pressed.connect(_on_employee_modal_train)
	# fire_pressed → GameState.remove_employee.
	modal.fire_pressed.connect(_on_employee_modal_fire)
	# Modal pauses time via the TimeManager counter.
	TimeManager.push_modal_pause()
	modal.dismissed.connect(_on_employee_modal_dismissed)
	modal.appear()


func _on_employee_modal_dismissed() -> void:
	TimeManager.pop_modal_pause()


# Firing through EmployeeModal. dismissed is already called inside the
# modal's _on_fire_pressed (→ pop_modal_pause).
func _on_employee_modal_fire(employee_id: String) -> void:
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return
	GameState.remove_employee(employee_id, "уволен игроком")
	_show_toast("Уволен: %s" % emp.employee_name, "warning")


# Click on the poster → project_modal. The modal contains _dev_panel_card
# (info + stage_grid + release-button).
func _on_project_poster_clicked() -> void:
	if not GameState.has_active_project():
		return
	if _project_modal != null and is_instance_valid(_project_modal) and _project_modal.visible:
		return
	_show_project_modal()


func _show_project_modal() -> void:
	# Lazily build the modal; reuse on subsequent opens.
	if _project_modal == null or not is_instance_valid(_project_modal):
		_build_project_modal()
	_project_modal_visible = true
	# Smooth fade-in (0.22s).
	_drawer_fade(_project_modal, true, null)
	_refresh_stage_bars()
	# Refresh factors on every modal show. The player sees what drives the
	# outcome the moment they open the modal — before release.
	_refresh_project_factors()
	TimeManager.push_modal_pause()


func _build_project_modal() -> void:
	# Fullscreen scrim + centered card with _dev_panel_card inside.
	_project_modal = Control.new()
	_project_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_project_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_project_modal.visible = false
	# Scrim.
	var scrim := ColorRect.new()
	scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.4)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	# Click on the scrim closes.
	scrim.gui_input.connect(_on_project_modal_scrim_input)
	_project_modal.add_child(scrim)
	# Centered card.
	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_project_modal.add_child(wrap)
	var card := PanelContainer.new()
	card.theme_type_variation = "CardLg"
	card.custom_minimum_size = Vector2(640, 0)
	wrap.add_child(card)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(inner)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", Spacing.SPACE_3)
	inner.add_child(header)
	# Cover of the in-development game next to the title — gives the project
	# a "face" BEFORE release. 48×64 is enough to read motif and era without
	# inflating the modal.
	if GameState.current_project != null:
		var cover := GameCover.new()
		cover.custom_minimum_size = Vector2(48, 64)
		cover.size = Vector2(48, 64)
		cover.populate(
			GameState.current_project.title,
			GameState.current_project.genre_id,
			GameState.current_project.theme_id,
			GameState.current_project.console_id
		)
		cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(cover)
	var title := Label.new()
	title.text = "ПРОЕКТ — ПОДРОБНОСТИ"
	title.theme_type_variation = "caps"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.tooltip_text = "Закрыть (Esc или клик вне карточки)"
	close_btn.pressed.connect(_close_project_modal)
	header.add_child(close_btn)
	# Move _dev_panel_card here. Reuses the existing content:
	# _project_info_label + _stage_grid + _release_button.
	if _dev_panel_card != null and _dev_panel_card.get_parent() != null:
		_dev_panel_card.get_parent().remove_child(_dev_panel_card)
	if _dev_panel_card != null:
		_dev_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inner.add_child(_dev_panel_card)
		_dev_panel_card.visible = true
	# Move _release_button from _hidden_storage into the modal (if not already).
	if _release_button != null and _release_button.get_parent() != null and not _release_button.is_inside_tree() or (_release_button.get_parent() != _dev_panel.get_parent() and _release_button.get_parent() == _hidden_storage):
		_release_button.get_parent().remove_child(_release_button)
		inner.add_child(_release_button)
	add_child(_project_modal)


func _on_project_modal_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_close_project_modal()


func _close_project_modal() -> void:
	if _project_modal == null or not is_instance_valid(_project_modal):
		return
	_project_modal_visible = false
	TimeManager.pop_modal_pause()
	# Fade-out (0.18s) → hide.
	_drawer_fade(_project_modal, false, null)


# =============================================================================
# Release modal + shelf + bills + onboarding.
# Post-release orchestration:
#   t=0.0    dismissed signal from the modal
#   t=0.0    bills flight starts (1.28s from start to last)
#   t=0.0    poster → shelf flight starts (1.0s)
#   t=1.3    new shelf thumbnail appears, time resumes
#   t=1.5    onboarding toast if this was the first release
# Everything through create_timer().timeout.connect — NEVER await.
# =============================================================================

func _show_release_modal(rg: ReleasedGame, project: Project, effects: Dictionary) -> void:
	# Don't duplicate the modal.
	for child in get_children():
		if child is ReleaseModal:
			return
	var modal := ReleaseModal.new()
	add_child(modal)
	modal.populate(rg, project, effects)
	# The lambda captures data needed for orchestration (modal_center is
	# read via get_modal_center() before queue_free; the poster is already
	# available now).
	modal.dismissed.connect(_on_release_modal_dismissed.bind(rg))
	modal.appear()
	# Keep a meta reference for capturing screen center at dismissed time.
	modal.set_meta("rg_ref", rg)


func _on_release_modal_dismissed(rg: ReleasedGame) -> void:
	# Capture modal_center BEFORE free — find the still-live ReleaseModal if any.
	# (Modal is in fade-out from _dismiss; queue_free is deferred until the tween ends.)
	var modal_center: Vector2 = _hud_money_chip.get_global_rect().get_center() if _hud_money_chip != null else Vector2.ZERO
	for child in get_children():
		if child is ReleaseModal:
			var mc: Vector2 = (child as ReleaseModal).get_modal_center()
			if mc != Vector2.ZERO:
				modal_center = mc
			break
	# Launch poster → shelf flight.
	_animate_poster_to_shelf(rg)
	# Bills from modal_center to the money chip.
	_animate_money_flight(modal_center)
	# Cascade of tutorial-unlock toasts after the 1st release. Raise 4 flags
	# and stagger the explanatory toasts over time (1.5/4.0/7.0/10.0s) — the
	# 3-slot toast stack doesn't overflow and each message is read separately.
	# The old "BUDGET on the left" toast was dropped — BUDGET now lives in the
	# HUD chip, not as a left-column panel.
	var releases: int = GameState.released_games.size()
	# Update the placeholder for the next project (#N+1).
	if _title_input != null and _title_input.text.strip_edges() == "":
		_title_input.placeholder_text = "Проект #%d" % (releases + 1)
	if not _onboarding_tier1_unlocks_shown and releases == 1 and not GameState.tutorial_genres_open:
		_onboarding_tier1_unlocks_shown = true
		# Flags update as a save/load contract. But the toasts now talk about
		# marketing/unlocks — what ACTUALLY opens after the first release —
		# not "genres opened" (those have been open from the start).
		GameState.tutorial_genres_open = true
		GameState.tutorial_themes_open = true
		GameState.tutorial_hiring_open = true
		GameState.tutorial_upgrades_open = true
		_refresh_tutorial_unlocks()
		get_tree().create_timer(1.5).timeout.connect(func():
			_show_toast("Твой первый релиз — теперь у студии есть имя.", "info"))
		get_tree().create_timer(4.0).timeout.connect(func():
			_show_toast("🏢 Студия — открылись маркетинг и разблокировки.", "info"))
	# After the 3rd release — Tier 2, the "custom" toggle opens. No toast —
	# quiet unlock; experienced players will notice on their own.
	if releases == 3 and not GameState.tutorial_custom_focus_open:
		GameState.tutorial_custom_focus_open = true
		_refresh_tutorial_unlocks()
	# Game Report after release. Not a modal — a regular card in the right rail.
	# Show-or-not decision uses game_reports_shown_count.
	# 1st release: always. 2nd release: always. 3rd: only if rating < 60. 4+: no.
	var should_show_report: bool = false
	if GameState.game_reports_shown_count < 2:
		should_show_report = true
	elif GameState.game_reports_shown_count == 2 and rg != null and rg.rating < 60:
		should_show_report = true
	if should_show_report and rg != null:
		get_tree().create_timer(2.0).timeout.connect(func():
			_show_game_report(rg))


# =============================================================================
# Game Report — a regular card in the right rail between ENDGAME and EVENTS.
# Not a modal — doesn't take over the screen, no push_modal_pause.
# Layout:
#   GAME REPORT: "<title>"  (caps, INK)
#   ──────  (MUSTARD rule)
#   Worked:  (if dots present)
#    · ... (LIME_2 dot)
#    · ...
#   Try next:  (if dots present)
#    · ... (MUSTARD dot)
#    · ...
#   [Got it →]  (small button in the corner)
# Auto-dismiss через 3 week-tick'а ИЛИ клик «Понял →».
# =============================================================================

func _show_game_report(rg: ReleasedGame) -> void:
	if rg == null:
		return
	# Если уже есть открытый Game Report — закрываем перед показом нового.
	if _game_report_panel_card != null and is_instance_valid(_game_report_panel_card):
		_dismiss_game_report()
	# Собираем содержание.
	var what_worked: Array[String] = _collect_what_worked(rg)
	var what_to_try: Array[String] = _collect_what_to_try(rg)
	# Если совсем нечего сказать — карточку не показываем (защита от пустой).
	if what_worked.is_empty() and what_to_try.is_empty():
		return
	# Создаём карточку. Заголовок собираем вручную (нужен autowrap т.к. правая
	# лента 280px и длинный title режется).
	_game_report_panel = _make_panel("GAME REPORT")
	_game_report_panel_card = _card_of(_game_report_panel)
	_game_report_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Subtitle с title игры — отдельной строкой, autowrap.
	var subtitle := Label.new()
	subtitle.text = "«%s»" % rg.title
	subtitle.theme_type_variation = "h3"
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_game_report_panel.add_child(subtitle)
	# Mustard rule под заголовком (1px MUSTARD ColorRect).
	var rule := ColorRect.new()
	rule.color = Colors.MUSTARD
	rule.custom_minimum_size = Vector2(0, 1)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_game_report_panel.add_child(rule)
	# Раздел «Сработало:».
	if not what_worked.is_empty():
		var worked_h := Label.new()
		worked_h.text = "Сработало:"
		worked_h.theme_type_variation = "body"
		_game_report_panel.add_child(worked_h)
		for line in what_worked:
			_game_report_panel.add_child(_make_game_report_bullet(line, Colors.LIME_2))
	# Раздел «Что попробовать:».
	if not what_to_try.is_empty():
		var try_h := Label.new()
		try_h.text = "Что попробовать:"
		try_h.theme_type_variation = "body"
		_game_report_panel.add_child(try_h)
		for line in what_to_try:
			_game_report_panel.add_child(_make_game_report_bullet(line, Colors.MUSTARD))
	# Кнопка «Понял →» в правом углу.
	var btn_row := HBoxContainer.new()
	btn_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_game_report_panel.add_child(btn_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(spacer)
	var dismiss_btn := Button.new()
	dismiss_btn.text = "Понял →"
	dismiss_btn.flat = true
	dismiss_btn.focus_mode = Control.FOCUS_NONE
	dismiss_btn.add_theme_color_override("font_color", Colors.INK_SOFT)
	dismiss_btn.pressed.connect(_dismiss_game_report)
	btn_row.add_child(dismiss_btn)
	# Вставляем между ЭНДГЕЙМ и СОБЫТИЯ.
	# По умолчанию children в _right_column_vbox: [endgame_card, events_caption,
	# events_card, ...]. Вставляем _game_report_card сразу после endgame_card.
	# Иначе add_child — в конец, но move_child вернёт в нужное место.
	_right_column_vbox.add_child(_game_report_panel_card)
	var endgame_idx: int = _endgame_panel_card.get_index() if _endgame_panel_card != null else -1
	if endgame_idx >= 0:
		_right_column_vbox.move_child(_game_report_panel_card, endgame_idx + 1)
	# Fade-in карточки.
	_game_report_panel_card.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(_game_report_panel_card, "modulate:a", 1.0, Spacing.MOTION_SLOW)
	# Auto-dismiss таймер по week-tick'ам: 3 тика после появления.
	_game_report_dismiss_ticks_left = 3
	# Учёт показа — для решения «показывать ли следующий».
	GameState.game_reports_shown_count += 1


func _dismiss_game_report() -> void:
	if _game_report_panel_card == null:
		_game_report_dismiss_ticks_left = 0
		return
	if not is_instance_valid(_game_report_panel_card):
		_game_report_panel_card = null
		_game_report_panel = null
		_game_report_dismiss_ticks_left = 0
		return
	var card: PanelContainer = _game_report_panel_card
	_game_report_panel_card = null
	_game_report_panel = null
	_game_report_dismiss_ticks_left = 0
	var tw: Tween = create_tween()
	tw.tween_property(card, "modulate:a", 0.0, Spacing.MOTION_SLOW)
	tw.tween_callback(card.queue_free)


# Строка-bullet для Game Report: цветная точка 8×8 + Label autowrap.
func _make_game_report_bullet(text: String, dot_color: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(8, 8)
	dot.color = dot_color
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	var lbl := Label.new()
	lbl.text = text
	lbl.theme_type_variation = "small"
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	return row


# «Сработало» — словесно (без чисел), 0-2 пункта по приоритету. Источники
# (см. спеку Артдира):
#   1. жанр-тема fit (themes.json[theme].genre_fit[genre] > 1.0)
#   2. фокус совпал — preset gameplay/art_sound и stage_weights жанра подтверждают
#   3. хайп без пузыря (hype_at_release <= rating + 5)
# Если ничего не сработало (rating < 30) — возвращаем пустой массив.
func _collect_what_worked(rg: ReleasedGame) -> Array[String]:
	var out: Array[String] = []
	if rg == null:
		return out
	if rg.rating < 30:
		return out
	var genre_data: Dictionary = ContentLoader.get_genre(rg.genre_id)
	var theme_data: Dictionary = ContentLoader.get_theme(rg.theme_id)
	# 1. fit жанр×тема.
	var fit_map: Dictionary = theme_data.get("genre_fit", {})
	var theme_fit: float = float(fit_map.get(rg.genre_id, 1.0))
	if theme_fit > 1.0:
		out.append("Связка «%s» + «%s» — сильная." % [
			String(theme_data.get("name", rg.theme_id)),
			String(genre_data.get("name", rg.genre_id)),
		])
	# 2. console-bias жанра (как «правильное железо для жанра»).
	var console_data: Dictionary = ContentLoader.get_console(rg.console_id)
	var console_bias_map: Dictionary = console_data.get("genre_bias", {})
	var console_bias: float = float(console_bias_map.get(rg.genre_id, 1.0))
	if console_bias > 1.0 and out.size() < 2:
		out.append("Платформа «%s» подходит этому жанру." % String(console_data.get("name", rg.console_id)))
	# 3. высокий рейтинг сам по себе.
	if out.size() < 2 and rg.rating >= 75:
		out.append("Команда сильна там где важно для жанра.")
	return out


# «Что попробовать» — словесно, 0-2 пункта. Источники:
#   1. rating < 70 и тема не fit'овала: «Попробуй <suggested_theme>».
#   2. жанр с явной stage_weights доминантой и baseline-фокус → намёк на фокус.
#   3. слабый рейтинг (<50) — общий намёк.
func _collect_what_to_try(rg: ReleasedGame) -> Array[String]:
	var out: Array[String] = []
	if rg == null:
		return out
	# Триумф (≥85) и нечего советовать — пропускаем (Артдир: «триумф не нужен совет»).
	if rg.rating >= 85:
		return out
	var genre_data: Dictionary = ContentLoader.get_genre(rg.genre_id)
	var theme_data: Dictionary = ContentLoader.get_theme(rg.theme_id)
	# 1. если тема не fit'овала — предложить ту, где fit выше.
	var fit_map: Dictionary = theme_data.get("genre_fit", {})
	var theme_fit: float = float(fit_map.get(rg.genre_id, 1.0))
	if rg.rating < 70 and theme_fit < 1.05:
		var best_theme_id: String = _find_best_theme_for_genre(rg.genre_id, rg.theme_id)
		if best_theme_id != "":
			var best_theme_name: String = String(ContentLoader.get_theme(best_theme_id).get("name", best_theme_id))
			out.append("Тема «%s» не идеально к жанру «%s». В следующий раз попробуй «%s»." % [
				String(theme_data.get("name", rg.theme_id)),
				String(genre_data.get("name", rg.genre_id)),
				best_theme_name,
			])
	# 2. жанр с явной stage_weights доминантой → намёк на фокус.
	var stage_weights: Dictionary = genre_data.get("stage_weights", {})
	var dominant_stage: String = ""
	var dom_weight: float = 0.0
	var min_weight: float = 999.0
	for stage in STAGES:
		var w: float = float(stage_weights.get(stage, 1.0))
		if w > dom_weight:
			dom_weight = w
			dominant_stage = stage
		if w < min_weight:
			min_weight = w
	if out.size() < 2 and dominant_stage != "" and (dom_weight - min_weight) > 0.3:
		var dom_label: String = String(STAGE_LABEL.get(dominant_stage, dominant_stage))
		out.append("Жанр «%s» любит когда «%s» в приоритете. Попробуй соответствующий фокус." % [
			String(genre_data.get("name", rg.genre_id)),
			dom_label,
		])
	# 3. провал — общий намёк.
	if out.size() < 2 and rg.rating < 40:
		out.append("Команде нужно расти — апгрейды и тренировки в «РАЗВИТИИ».")
	return out


# Лучшая тема для жанра по genre_fit. Возвращает "" если ничего лучше нет.
func _find_best_theme_for_genre(genre_id: String, exclude_theme_id: String) -> String:
	var best_id: String = ""
	var best_fit: float = 1.0
	for tid in ContentLoader.theme_ids():
		var tid_s: String = String(tid)
		if tid_s == exclude_theme_id:
			continue
		var fit: float = float(ContentLoader.get_theme(tid_s).get("genre_fit", {}).get(genre_id, 1.0))
		if fit > best_fit:
			best_fit = fit
			best_id = tid_s
	return best_id


# A clone of the poster flies into the new shelf thumbnail. The shelf is
# rebuilt at the end of the animation (the thumbnail "lands" as a fade-in).
func _animate_poster_to_shelf(rg: ReleasedGame) -> void:
	if _studio_shelf == null or _studio_shelf_scroll == null:
		return
	# Rebuild the shelf with the new thumbnail (last in released_games).
	_rebuild_studio_shelf()
	# Reveal the shelf if this was the first release.
	if not _studio_shelf_scroll.visible:
		_studio_shelf_scroll.visible = true
		_studio_shelf_scroll.modulate.a = 0.0
		var tw_show := create_tween()
		tw_show.tween_property(_studio_shelf_scroll, "modulate:a", 1.0, 0.3)
	# Hide the new thumbnail immediately (it appears at the end of the flight).
	var minis: Array = _studio_shelf.get_children()
	if minis.is_empty():
		return
	var new_mini: Control = minis[minis.size() - 1] as Control
	new_mini.modulate.a = 0.0
	# Source — current project_poster inside StudioRoom.
	var poster: Control = _studio_room.get_project_poster() if _studio_room != null else null
	if poster == null or not is_instance_valid(poster):
		# No source — just reveal the thumbnail.
		var tw_in := create_tween()
		tw_in.tween_interval(0.8)
		tw_in.tween_property(new_mini, "modulate:a", 1.0, 0.3)
		return
	# Clone the poster via duplicate(). DUPLICATE_USE_INSTANTIATION
	# (Node.DuplicateFlags) preserves inner scenes/scripts correctly.
	var clone: Control = poster.duplicate(Node.DUPLICATE_USE_INSTANTIATION) as Control
	if clone == null:
		clone = poster.duplicate() as Control
	if clone == null:
		return
	add_child(clone)
	# Start position — the poster's global position (via get_global_rect).
	var start_global: Vector2 = poster.get_global_rect().position
	clone.position = start_global - global_position
	clone.size = poster.size
	clone.pivot_offset = Vector2.ZERO
	clone.modulate = poster.modulate
	# Force alpha=1.0 on the clone — otherwise `_hide_project_poster_delayed`
	# (a 1.5s timer in studio_room) would have faded the original to 0 by
	# the time the modal dismissed (at least 2.6s reveal + player read),
	# and the clone would fly invisible — losing the key "work became a
	# poster, poster landed on the shelf" frame.
	clone.modulate.a = 1.0
	clone.scale = Vector2.ONE
	# Target — the new thumbnail's position (after layout on the next frame).
	# Use call_deferred so layout has time to compute thumbnail positions.
	call_deferred("_finish_poster_flight", clone, new_mini)


func _finish_poster_flight(clone: Control, mini: Control) -> void:
	if clone == null or not is_instance_valid(clone) or mini == null or not is_instance_valid(mini):
		return
	var target_global: Vector2 = mini.get_global_rect().position
	var target_local: Vector2 = target_global - global_position
	# Tween position + scale + modulate, 0.8s.
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(clone, "position", target_local, 0.8)
	tw.tween_property(clone, "scale", Vector2(0.33, 0.33), 0.8)
	tw.tween_property(clone, "modulate:a", 0.6, 0.8)
	# At the end — fade clone to 0 + reveal the thumbnail.
	tw.chain().tween_callback(func():
		var tw_fade := create_tween()
		tw_fade.tween_property(clone, "modulate:a", 0.0, 0.2)
		tw_fade.tween_callback(clone.queue_free)
		var tw_mini := create_tween()
		tw_mini.tween_property(mini, "modulate:a", 1.0, 0.3))


# Rebuilds the shelf (always after a release, because we need the latest
# thumbnail). Destroys all children and regenerates them from released_games.
func _rebuild_studio_shelf() -> void:
	if _studio_shelf == null:
		return
	for child in _studio_shelf.get_children():
		child.queue_free()
	for i in GameState.released_games.size():
		var rg: ReleasedGame = GameState.released_games[i]
		var mini: Control = _make_shelf_miniature(rg, i)
		_studio_shelf.add_child(mini)


# Thumbnail — procedural GameCover 36×48. Earlier this was a faceless 40×30
# paper plate with "#N" and a rating strip. Now every released game on the
# shelf has its own face (theme + genre + era via console). The 4px rating
# strip at the top is kept as a "green/yellow/red release" indicator.
func _make_shelf_miniature(rg: ReleasedGame, index: int) -> Control:
	var btn := Button.new()
	btn.flat = true
	# Размер 40×52 — обложка 36×48 + 4px стрип сверху + 4px sticker-shadow space.
	btn.custom_minimum_size = Vector2(40, 52)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	# Transparent stylebox — the button is just a hit target, the visible part is the cover.
	var sb := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_stylebox_override("focus", sb)
	# Sticker shadow — soft shadow under the cover.
	var shadow := ColorRect.new()
	shadow.color = Color(0, 0, 0, 0.30)
	shadow.size = Vector2(36, 48)
	shadow.position = Vector2(2, 6)
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(shadow)
	# Procedural cover 36×48.
	var cover := GameCover.new()
	cover.custom_minimum_size = Vector2(36, 48)
	cover.size = Vector2(36, 48)
	cover.position = Vector2(0, 4)
	cover.populate(rg.title, rg.genre_id, rg.theme_id, rg.console_id)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(cover)
	# Rating strip 36×3 on top — colour by rating. Thin band as "press score".
	var strip := ColorRect.new()
	strip.color = Colors.for_rating(rg.rating)
	strip.size = Vector2(36, 3)
	strip.position = Vector2(0, 0)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(strip)
	# Tooltip — 4 release data lines.
	var genre_name: String = String(ContentLoader.get_genre(rg.genre_id).get("name", rg.genre_id))
	var console_name: String = String(ContentLoader.get_console(rg.console_id).get("name", rg.console_id))
	var year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	# Single source of truth — rg.sales_units (set in ReleaseManager via the
	# same formula as in release_modal: audience * rating_factor * hype_mult).
	# Fallback to revenue / price for old saves without sales_units (legacy load).
	var copies: int = rg.sales_units if rg.sales_units > 0 else int(rg.revenue / SalesManager.PRICE_PER_COPY)
	btn.tooltip_text = "%s (%d г.)\n%s · %s\nРейтинг: %d/100\nПродано ≈%s · доход $ %s" % [
		rg.title, year, genre_name, console_name, rg.rating,
		_group_thousands(copies), _group_thousands(int(rg.revenue)),
	]
	# Hover — scale 1.08.
	btn.pivot_offset = Vector2(20, 26)
	# Click → "All released games" modal. Opens the release list; the index
	# is the ordinal of the clicked thumbnail (scrolling to it inside the
	# modal isn't implemented — the list is short).
	btn.mouse_entered.connect(func():
		var tw := create_tween()
		tw.tween_property(btn, "scale", Vector2(1.08, 1.08), Spacing.MOTION_FAST))
	btn.mouse_exited.connect(func():
		var tw := create_tween()
		tw.tween_property(btn, "scale", Vector2.ONE, Spacing.MOTION_FAST))
	btn.pressed.connect(func(): _show_shelf_modal(index))
	return btn


# =============================================================================
# "Released games" — modal opened by clicking a shelf thumbnail.
# Pattern: inline Control with scrim + centered card, like project_modal.
# Lists all releases; rebuilt on every open (released_games can grow).
# =============================================================================

func _show_shelf_modal(focus_index: int = -1) -> void:
	# If already open — close and return (toggle).
	if _shelf_modal != null and is_instance_valid(_shelf_modal) and _shelf_modal_visible:
		_close_shelf_modal()
		return
	# Rebuild every time — the list may have grown.
	if _shelf_modal != null and is_instance_valid(_shelf_modal):
		_shelf_modal.queue_free()
		_shelf_modal = null
	_build_shelf_modal()
	_shelf_modal_visible = true
	# Smooth fade-in (0.22s EASE_OUT).
	_shelf_modal_tween = _drawer_fade(_shelf_modal, true, _shelf_modal_tween)
	TimeManager.push_modal_pause()


func _build_shelf_modal() -> void:
	_shelf_modal = Control.new()
	_shelf_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shelf_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_shelf_modal.visible = false
	# Scrim.
	var scrim := ColorRect.new()
	scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.4)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(_on_shelf_modal_scrim_input)
	_shelf_modal.add_child(scrim)
	# Centered card.
	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shelf_modal.add_child(wrap)
	var card := PanelContainer.new()
	card.theme_type_variation = "CardLg"
	card.custom_minimum_size = Vector2(560, 0)
	wrap.add_child(card)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(inner)
	# Title + close button.
	var header := HBoxContainer.new()
	inner.add_child(header)
	var title_lbl := Label.new()
	title_lbl.text = "ВЫПУЩЕННЫЕ ИГРЫ"
	title_lbl.theme_type_variation = "caps"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_lbl)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.tooltip_text = "Закрыть (Esc или клик вне карточки)"
	close_btn.pressed.connect(_close_shelf_modal)
	header.add_child(close_btn)
	# Release list — ScrollContainer for a large count.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 200)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", Spacing.SPACE_2)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	if GameState.released_games.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Ещё нет выпущенных игр."
		empty_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
		list.add_child(empty_lbl)
	else:
		for i in GameState.released_games.size():
			var rg: ReleasedGame = GameState.released_games[i]
			var row := _make_shelf_modal_row(rg, i)
			list.add_child(row)
	add_child(_shelf_modal)


func _make_shelf_modal_row(rg: ReleasedGame, index: int) -> Control:
	var row := PanelContainer.new()
	var row_sb := StyleBoxFlat.new()
	row_sb.bg_color = Colors.PAPER_2
	row_sb.border_color = Colors.for_rating(rg.rating)
	row_sb.border_width_left = 3
	row_sb.set_corner_radius_all(Spacing.R_SM)
	row.add_theme_stylebox_override("panel", row_sb)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	row.add_child(hbox)
	# Cover face on the left (32×42). Wider than the text so the player
	# doesn't just read the title but visually recognises the game
	# (theme/genre/era).
	var cover := GameCover.new()
	cover.custom_minimum_size = Vector2(32, 42)
	cover.size = Vector2(32, 42)
	cover.populate(rg.title, rg.genre_id, rg.theme_id, rg.console_id)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(cover)
	# Number + rating.
	var num_lbl := Label.new()
	num_lbl.text = "#%d" % (index + 1)
	num_lbl.theme_type_variation = "small"
	num_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	num_lbl.custom_minimum_size = Vector2(28, 0)
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hbox.add_child(num_lbl)
	# Title + year.
	var genre_name: String = String(ContentLoader.get_genre(rg.genre_id).get("name", rg.genre_id))
	var console_name: String = String(ContentLoader.get_console(rg.console_id).get("name", rg.console_id))
	var year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var main_lbl := Label.new()
	main_lbl.text = "%s (%d г.) · %s · %s" % [rg.title, year, genre_name, console_name]
	main_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(main_lbl)
	# Rating.
	var rating_lbl := Label.new()
	rating_lbl.text = "%d/100" % rg.rating
	rating_lbl.add_theme_color_override("font_color", Colors.for_rating(rg.rating))
	rating_lbl.custom_minimum_size = Vector2(52, 0)
	rating_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hbox.add_child(rating_lbl)
	# Revenue.
	var copies: int = rg.sales_units if rg.sales_units > 0 else int(rg.revenue / SalesManager.PRICE_PER_COPY)
	var rev_lbl := Label.new()
	rev_lbl.text = "$ %s" % _group_thousands(int(rg.revenue))
	rev_lbl.theme_type_variation = "small"
	rev_lbl.add_theme_color_override("font_color", Colors.INK_2)
	rev_lbl.custom_minimum_size = Vector2(80, 0)
	rev_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hbox.add_child(rev_lbl)
	return row


func _on_shelf_modal_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_close_shelf_modal()


func _close_shelf_modal() -> void:
	if _shelf_modal == null or not is_instance_valid(_shelf_modal):
		return
	_shelf_modal_visible = false
	TimeManager.pop_modal_pause()
	# Fade-out (0.18s) → hide.
	_shelf_modal_tween = _drawer_fade(_shelf_modal, false, _shelf_modal_tween)


# 5-7 "bills" fly from modal_center to the money chip along a bezier arc.
# Each bill is a 16×10 Control (paper-2 bg + MUSTARD_TINT $ symbol). 80ms
# delay between bills, 0.8s total flight time (0.4 phase1 + 0.4 phase2).
# Final pulse on the money chip at impact (no floating delta).
func _animate_money_flight(start_global: Vector2) -> void:
	if _hud_money_chip == null or not is_instance_valid(_hud_money_chip):
		return
	# Bill count — scales with the latest release revenue.
	var count: int = 6
	if not GameState.released_games.is_empty():
		var last_rg: ReleasedGame = GameState.released_games[GameState.released_games.size() - 1]
		if last_rg.revenue < 5000.0:
			count = 4
		elif last_rg.revenue < 15000.0:
			count = 5
		else:
			count = 7
	# Target — money chip center in local coords (relative to self).
	var target_global: Vector2 = _hud_money_chip.get_global_rect().get_center()
	var start_local: Vector2 = start_global - global_position
	var target_local: Vector2 = target_global - global_position
	# RandomNumberGenerator for rotation.
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in count:
		var bill: Control = _make_money_bill()
		add_child(bill)
		bill.position = start_local - bill.size / 2.0
		bill.modulate.a = 0.0
		bill.scale = Vector2(0.5, 0.5)
		bill.pivot_offset = bill.size / 2.0
		var delay: float = float(i) * 0.08
		var midpoint: Vector2 = (start_local + target_local) / 2.0 - Vector2(0, 80)
		# Pop-in alpha (fast, 0.15s).
		var tw_alpha := create_tween()
		tw_alpha.tween_interval(delay)
		tw_alpha.tween_property(bill, "modulate:a", 1.0, 0.15)
		# Position — sequential: phase1 (start → midpoint 0.4s) → phase2 (midpoint → end 0.4s).
		var tw_pos := create_tween().set_trans(Tween.TRANS_QUART)
		tw_pos.tween_interval(delay)
		tw_pos.tween_property(bill, "position", midpoint - bill.size / 2.0, 0.4).set_ease(Tween.EASE_OUT)
		tw_pos.tween_property(bill, "position", target_local - bill.size / 2.0, 0.4).set_ease(Tween.EASE_IN)
		# Final — pulse money chip + queue_free bill (after phase2 ends).
		var chip_ref: WeakRef = weakref(_hud_money_chip)
		var label_ref: WeakRef = weakref(_hud_money_label)
		tw_pos.tween_callback(func():
			var c: Variant = chip_ref.get_ref()
			var l: Variant = label_ref.get_ref()
			if c != null and l != null:
				_pulse_chip(c as PanelContainer, l as Label, 0.0, true)
			if is_instance_valid(bill):
				bill.queue_free())
		# Scale — independent sequential: 0.5 → 1.0 (phase1) → 0.7 (phase2).
		var tw_scale := create_tween()
		tw_scale.tween_interval(delay)
		tw_scale.tween_property(bill, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw_scale.tween_property(bill, "scale", Vector2(0.7, 0.7), 0.4)
		# Rotation — alongside the flight, light "paper" wobble.
		var rotation_target: float = rng.randf_range(-0.6, 0.6)
		var tw_rot := create_tween()
		tw_rot.tween_interval(delay)
		tw_rot.tween_property(bill, "rotation", rotation_target, 0.8)


func _make_money_bill() -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(16, 10)
	wrap.size = Vector2(16, 10)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Background — MUSTARD_TINT (paper yellow).
	var bg := ColorRect.new()
	bg.color = Colors.MUSTARD_TINT
	bg.size = Vector2(16, 10)
	bg.position = Vector2.ZERO
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(bg)
	# Thin border (4 ColorRect strips).
	var top := ColorRect.new()
	top.color = Colors.MUSTARD_2
	top.size = Vector2(16, 1)
	top.position = Vector2.ZERO
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(top)
	var bot := ColorRect.new()
	bot.color = Colors.MUSTARD_2
	bot.size = Vector2(16, 1)
	bot.position = Vector2(0, 9)
	bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(bot)
	var lef := ColorRect.new()
	lef.color = Colors.MUSTARD_2
	lef.size = Vector2(1, 10)
	lef.position = Vector2.ZERO
	lef.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(lef)
	var rig := ColorRect.new()
	rig.color = Colors.MUSTARD_2
	rig.size = Vector2(1, 10)
	rig.position = Vector2(15, 0)
	rig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(rig)
	# $ symbol — centered.
	var lbl := Label.new()
	lbl.text = "$"
	lbl.theme_type_variation = "xs"
	lbl.add_theme_color_override("font_color", Colors.MUSTARD_2)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size = Vector2(16, 10)
	lbl.position = Vector2.ZERO
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(lbl)
	return wrap


func _on_life_event_resolved(event: Dictionary, choice_key: String) -> void:
	_log("Решение [%s/%s]: %s" % [event.get("type", ""), choice_key, _resolved_summary(event, choice_key)])
	_rebuild_events_panel()
	# Toast info with the short summary + flash EVENTS (no bg-pulse).
	var emp_id: String = String(event.get("employee_id", ""))
	var summary: String = _resolved_summary(event, choice_key)
	if emp_id != "":
		var emp: Employee = GameState.find_employee(emp_id)
		var name: String = emp.employee_name if emp != null else emp_id
		_show_toast("%s: %s" % [name, summary], "info")
	else:
		_show_toast("Решение: %s" % summary, "info")
	_flash_card(_events_panel_card, false)
	_update_studio_caption()


func _on_employee_left(employee: Employee, reason: String) -> void:
	_log("Уход: %s (%s)" % [employee.employee_name, reason])
	# Special warning for unpaid_wages — "left because of unpaid wages".
	# layoff_crisis gets info-colour (the player's choice, not a walkout).
	var text: String
	var kind: String = "warning"
	match reason:
		"unpaid_wages":
			text = "%s ушёл: вы не платили зарплату %d недель" % [employee.employee_name, CrisisManager.UNPAID_WAGES_THRESHOLD]
		"layoff_crisis":
			text = "Уволен %s · команда выжила" % employee.employee_name
			kind = "info"
		"burnout_full", "ignore":
			text = "%s выгорел полностью — выпал из работы" % employee.employee_name
		"уволился", "let_go":
			text = "Уволился %s · −1 в команде" % employee.employee_name
		_:
			text = "Ушёл %s: %s" % [employee.employee_name, reason]
	_show_toast(text, kind)
	_flash_card_warning(_team_panel_card)
	# Studio reaction (avatar fade-out) is handled by StudioRoom's own listener.
	_update_studio_caption()


func _on_reputation_changed(value: float, delta: float, reason: String) -> void:
	if absf(delta) >= 1.0:
		_log("Репутация: %+.0f (%s) → %.0f" % [delta, reason, value])
	# Pulse the Rep chip (lime/magenta by sign, floating delta).
	if absf(delta) >= 0.5:
		_pulse_chip(_hud_rep_chip, _hud_rep_label, delta, false)


func _on_hype_changed(_value: float, delta: float, _reason: String) -> void:
	_update_status()  # the bubble marker may appear/disappear
	# Pulse the Hype chip.
	if absf(delta) >= 0.5:
		_pulse_chip(_hud_hype_chip, _hud_hype_label, delta, false)
	# Bubble warning toast — 5s debounce. Fires when risk_level transitions
	# into "bubble" (previously not bubble).
	if GameState.has_active_project():
		var risk: String = HypeManager.risk_level(GameState.current_project)
		if risk == "bubble" and _last_hype_risk != "bubble":
			var now_ms: int = Time.get_ticks_msec()
			if (now_ms - _last_bubble_warning_time_ms) >= int(BUBBLE_WARNING_DEBOUNCE_S * 1000.0):
				_show_toast("⚠ Проект в зоне пузыря", "warning")
				_flash_card(_dev_panel_card, true)
				_last_bubble_warning_time_ms = now_ms
		_last_hype_risk = risk


func _on_fanbase_changed(value: float, delta: float, reason: String) -> void:
	if absf(delta) >= 1.0:
		_log("Фанбаза: %+.0f (%s) → %.0f" % [delta, reason, value])
	# Pulse the Fan chip.
	if absf(delta) >= 0.5:
		_pulse_chip(_hud_fan_chip, _hud_fan_label, delta, false)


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
	# Empty-state — "Тихо в студии" caption above the empty feed instead of
	# a fallback Label "(no pending events)".
	if GameState.pending_events.is_empty():
		if _events_caption_label != null:
			_events_caption_label.visible = true
		return
	if _events_caption_label != null:
		_events_caption_label.visible = false
	# Cards — 4px color strip on the left, header "week N · type", subtitle
	# "♥ name" or summary, deadline label, "Open →" button.
	# Right-click on the card = dismiss (EventsManager.resolve default).
	for ev in GameState.pending_events:
		var card: PanelContainer = _build_event_card(ev)
		_events_list.add_child(card)


# Создаёт карточку события для правой ленты. ~260×100, color-strip по типу.
func _build_event_card(ev: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = "CardSm"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 100)
	# gui_input для правого клика = dismiss.
	card.gui_input.connect(_on_event_card_gui_input.bind(ev))
	# HBox: color-strip (4px) + content VBox.
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", Spacing.SPACE_2)
	hb.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(hb)
	# Color-strip — цвет по типу события.
	var strip := ColorRect.new()
	strip.custom_minimum_size = Vector2(4, 0)
	strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	strip.color = _event_color(String(ev.get("type", "")))
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(strip)
	# Content
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 2)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	hb.add_child(content)
	# Header row: иконка 24×24 (если есть PNG) + «нед N · тип».
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(header_row)
	var icon_path: String = _event_icon_path(String(ev.get("type", "")))
	if icon_path != "" and ResourceLoader.exists(icon_path):
		var icon_rect := TextureRect.new()
		icon_rect.texture = load(icon_path)
		icon_rect.custom_minimum_size = Vector2(24, 24)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header_row.add_child(icon_rect)
	var header_lbl := Label.new()
	header_lbl.theme_type_variation = "xs"
	header_lbl.text = "нед %d · %s" % [TimeManager.current_week, _event_type_label(String(ev.get("type", "")))]
	header_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	header_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(header_lbl)
	# Подзаголовок — имя сотрудника (если есть) или summary первые 60 chars
	var emp_id: String = String(ev.get("employee_id", ""))
	var sub_text: String = ""
	if emp_id != "":
		var emp: Employee = GameState.find_employee(emp_id)
		if emp != null:
			sub_text = "♥ %s" % emp.employee_name
	if sub_text == "":
		var sum: String = String(ev.get("summary", ""))
		if sum.length() > 60:
			sub_text = sum.substr(0, 57) + "..."
		else:
			sub_text = sum
	var sub_lbl := Label.new()
	sub_lbl.theme_type_variation = "body"
	sub_lbl.text = sub_text
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(sub_lbl)
	# Deadline + «Открыть →»
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", Spacing.SPACE_2)
	bottom.mouse_filter = Control.MOUSE_FILTER_PASS
	content.add_child(bottom)
	var deadline_lbl := Label.new()
	deadline_lbl.theme_type_variation = "xs"
	deadline_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deadline_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var deadline_week: int = int(ev.get("deadline_week", TimeManager.current_week + 99))
	var weeks_left: int = max(0, deadline_week - TimeManager.current_week)
	if weeks_left == 0:
		deadline_lbl.text = "осталось 0 нед — последняя"
		deadline_lbl.add_theme_color_override("font_color", Colors.MAGENTA)
	elif weeks_left <= 2:
		deadline_lbl.text = "осталось %d нед" % weeks_left
		deadline_lbl.add_theme_color_override("font_color", Colors.MUSTARD_2)
	else:
		deadline_lbl.text = "осталось %d нед" % weeks_left
		deadline_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	bottom.add_child(deadline_lbl)
	var open_btn := Button.new()
	open_btn.text = "Открыть →"
	open_btn.focus_mode = Control.FOCUS_NONE
	open_btn.pressed.connect(_on_event_card_open_pressed.bind(ev))
	bottom.add_child(open_btn)
	return card


# Маппинг типа события на PNG-иконку 24×24 (assets/generated/events/).
# Типы без соответствия → "" → иконка не показывается (текущее поведение).
func _event_icon_path(event_type: String) -> String:
	match event_type:
		"burnout":                    return "res://assets/generated/events/event_burnout.png"
		"bug_wave":                   return "res://assets/generated/events/event_bug_wave.png"
		"era_change", "era_changed":  return "res://assets/generated/events/event_era_change.png"
		"talent_poach":               return "res://assets/generated/events/event_hire_offer.png"
		"press_acclaim":              return "res://assets/generated/events/event_press_acclaim.png"
		"press_pan":                  return "res://assets/generated/events/event_press_pan.png"
		_:                            return ""


# Цвет color-strip по типу события (Артдир §«События в боковую ленту»).
func _event_color(event_type: String) -> Color:
	match event_type:
		"burnout", "quit_offer":
			return Colors.MAGENTA
		"parental_leave":
			return Colors.MUSTARD
		"crisis":
			return Colors.MAGENTA
		"angel_investor", "genre_hype_wave":
			return Colors.LIME_2
		"campaign_complete", "meta_finale_started":
			return Colors.MUSTARD_2
		"retro_boom":
			return Colors.LIME_2
		"market_downturn", "lawsuit", "talent_poach":
			return Colors.MAGENTA_2
		"expo_opportunity":
			return Colors.MUSTARD_2
		_:
			return Colors.INK_SOFT


# Человеческое название типа события (короткое, для header'а карточки).
func _event_type_label(event_type: String) -> String:
	match event_type:
		"burnout":            return "ВЫГОРАНИЕ"
		"parental_leave":     return "ДЕКРЕТ"
		"quit_offer":         return "ПРЕДЛОЖЕНИЕ"
		"crisis":             return "КРИЗИС"
		"angel_investor":     return "ИНВЕСТОР"
		"genre_hype_wave":    return "ХАЙП ЖАНРА"
		"campaign_complete":  return "ЭНДГЕЙМ"
		"meta_finale_started":return "ФИНАЛ"
		"retro_boom":         return "РЕТРО-БУМ"
		"market_downturn":    return "СПАД РЫНКА"
		"lawsuit":            return "ИСК"
		"talent_poach":       return "ХЕДХАНТЕРЫ"
		"expo_opportunity":   return "ВЫСТАВКА"
		_:                    return event_type.to_upper()


# Клик «Открыть →» — модал.
func _on_event_card_open_pressed(ev: Dictionary) -> void:
	_show_event_modal(ev)


# Gui input на самой карточке — правый клик = dismiss через default.
func _on_event_card_gui_input(event: InputEvent, ev: Dictionary) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			var default_key: String = String(ev.get("default", ""))
			if default_key != "":
				EventsManager.resolve(int(ev.get("id", -1)), default_key)
				get_viewport().set_input_as_handled()


# Reaction to a year change. If the era auto-bumped, the era-aware focus UI
# is rebuilt (3↔5 sliders, different preset set).
func _on_year_changed_for_focus(_year: int) -> void:
	# Engine Lab button: era_dawn → hidden; era_8bit and beyond → visible.
	# Cheap to re-check every year; pattern matches the Hardware Lab path.
	if _hud_engine_btn != null:
		_hud_engine_btn.visible = _engine_lab_should_be_visible()
	if _focus_era_root == null:
		return
	var new_era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	if new_era_id != _focus_era_current:
		_rebuild_focus_section_for_era()


func _on_tech_level_changed(new_level: float) -> void:
	_log("Tech level: %.2f" % new_level)
	_rebuild_upgrades()
	# Ladder of steps is rebuilt on every signal — the ceiling can shift
	# from an era_bump (EraManager raises tech_baseline).
	_refresh_tech_steps()
	# NO toast/flash for this signal — tech_level also changes via era
	# auto-bump, not only by buying an upgrade. A "from-the-ceiling" toast
	# would clash with the era-wash. Manual tech-buy feedback goes through
	# _on_unlock_acquired (for unlocks) or directly from the upgrade button.


func _on_unlock_acquired(unlock_id: String) -> void:
	var spec: Dictionary = UpgradesManager.get_unlock(unlock_id)
	_log("Куплена разблокировка: «%s» (%s)" % [spec.get("name", unlock_id), spec.get("description", "")])
	_rebuild_upgrades()
	# Toast + flash STUDIO (with bg-pulse, because "something new opened").
	_show_toast("Открыто: %s" % spec.get("name", unlock_id), "info")
	_flash_card(_upgrades_panel_card, true)


func _on_tech_upgrade_pressed() -> void:
	# Visible feedback on upgrading — toast + card glow. Previously a $10k
	# press happened with no visible reply.
	if not UpgradesManager.upgrade_tech():
		if UpgradesManager.tech_level_cap() - GameState.tech_level <= 0.0001:
			_show_toast("Уровень мастерства эпохи достигнут — нужна новая эра", "info")
		else:
			_show_toast("Не хватает денег на следующий шаг технологий", "warning")
		_log("Не удалось прокачать tech_level (нет денег или упёрлись в потолок эпохи)")
		return
	# Success — visible reply.
	var level_now: float = GameState.tech_level
	var cap_now: float = UpgradesManager.tech_level_cap()
	if cap_now - level_now <= 0.0001:
		_show_toast("Технологии студии — на потолке эпохи. Жди новую эру.", "success")
	else:
		_show_toast("Технологии студии шагнули вверх", "success")
	if _upgrades_panel_card != null:
		_flash_card(_upgrades_panel_card, false)
	_refresh_tech_steps()


func _on_marketing_pressed() -> void:
	# Transparency: if hype is already in bubble-risk territory, warn before purchase.
	if GameState.has_active_project():
		var risk: String = HypeManager.risk_level(GameState.current_project)
		if risk == "warning" or risk == "bubble":
			_log("⚠ Хайп уже в зоне %s. Покупка маркетинга усугубит риск пузыря." % risk)
	if not HypeManager.buy_marketing():
		_log("Не удалось купить маркетинг (нет денег, хайп на потолке или нет активного проекта)")
		return
	# Toast info + flash STUDIO.
	_show_toast("Маркетинг: +%.0f хайпа" % HypeManager.MARKETING_HYPE_BOOST, "info")
	_flash_card(_upgrades_panel_card, false)


func _on_unlock_pressed(unlock_id: String) -> void:
	if not UpgradesManager.buy_unlock(unlock_id):
		_log("Не удалось купить разблокировку %s" % unlock_id)


func _on_train_pressed(employee_id: String, stage: String) -> void:
	if not UpgradesManager.train(employee_id, stage):
		_log("Не удалось тренировать %s по %s" % [employee_id, stage])
		return
	# Toast info + flash TEAM + studio room ★. Training has no signal, so
	# we call StudioRoom directly.
	var emp: Employee = GameState.find_employee(employee_id)
	if emp != null:
		_show_toast("%s: +%.2f %s" % [emp.employee_name, UpgradesManager.TRAIN_SKILL_STEP, STAGE_LABEL.get(stage, stage)], "success")
	_flash_card(_team_panel_card, false)
	# Studio room — star over the avatar.
	if _studio_room != null and _studio_room.has_method("on_employee_trained"):
		_studio_room.on_employee_trained(employee_id, stage)
	# A separate toast/PR from training comes through _on_employee_modal_train.


func _on_employee_modal_train(employee_id: String, stage: String) -> void:
	if not UpgradesManager.train(employee_id, stage):
		return
	var emp: Employee = GameState.find_employee(employee_id)
	if emp != null:
		_show_toast("%s: +%.2f %s" % [emp.employee_name, UpgradesManager.TRAIN_SKILL_STEP, STAGE_LABEL.get(stage, stage)], "success")
	_flash_card(_team_panel_card, false)
	if _studio_room != null and _studio_room.has_method("on_employee_trained"):
		_studio_room.on_employee_trained(employee_id, stage)


func _rebuild_upgrades() -> void:
	if _tech_label == null:
		return
	# Raw math "Tech level: 1.00 / 1.20 (cost: 10000$)" was removed.
	# Now: word-form phrase + cost on the button.
	_tech_label.text = _tech_phrase()
	if _tech_button != null:
		_tech_button.text = _tech_button_text()
		if UpgradesManager.tech_level_cap() - GameState.tech_level <= 0.0001:
			_tech_button.tooltip_text = "Уровень мастерства эпохи достигнут — новая ступень откроется со сменой эры."
		else:
			_tech_button.tooltip_text = "Один шаг вверх по технологиям.\nУскоряет разработку всех стадий.\nПотолок зависит от эпохи."
	_tech_button.disabled = not UpgradesManager.can_upgrade_tech()
	# Upgrade ladder — visible progress toward the era ceiling.
	_refresh_tech_steps()

	# Marketing — surface bubble risk for transparency.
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
		# min 160 + autowrap. Otherwise unlocks pull the right column to 500+.
		lbl.custom_minimum_size = Vector2(160, 0)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var btn := Button.new()
		btn.text = "Куплено" if owned else "Купить (%.0f$)" % float(spec.get("cost", 0.0))
		btn.disabled = owned or not UpgradesManager.can_buy_unlock(String(unlock_id))
		if not owned:
			btn.pressed.connect(_on_unlock_pressed.bind(String(unlock_id)))
		row.add_child(btn)
		_unlocks_list.add_child(row)

	# Training list was removed from the "Studio" drawer. _training_list
	# is null → the whole block is skipped.
	if _training_list != null:
		for child in _training_list.get_children():
			child.queue_free()
		for emp in GameState.team:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", Spacing.SPACE_3)
			row.custom_minimum_size = Vector2(0, 56)
			# Avatar (with stage dot if there's an active project).
			var stage_dot: String = ""
			if GameState.has_active_project():
				stage_dot = GameState.current_project.dominant_stage()
			row.add_child(_make_avatar(emp.id, emp.employee_name, 48, stage_dot))
			# Name + ♥ morale + status on the first line, D/K/A/S strips on the second.
			var skills: Dictionary = {
				"design": emp.skill_for("design"),
				"code":   emp.skill_for("code"),
				"art":    emp.skill_for("art"),
				"sound":  emp.skill_for("sound"),
			}
			var availability: String = "доступен" if emp.is_available() else "вне работы до недели %d" % emp.unavailable_until_week
			var info_col := VBoxContainer.new()
			info_col.add_theme_constant_override("separation", Spacing.SPACE_1)
			info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			info_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var name_lbl := Label.new()
			name_lbl.text = "%s · ♥ %d · %s" % [emp.employee_name, int(emp.morale), availability]
			name_lbl.theme_type_variation = "body"
			name_lbl.add_theme_color_override("font_color", _morale_color(emp.morale))
			name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			info_col.add_child(name_lbl)
			info_col.add_child(_build_employee_skill_strip(skills))
			row.add_child(info_col)
			for stage in STAGES:
				var btn := Button.new()
				btn.text = "+%s" % STAGE_LABEL.get(stage, stage)
				btn.disabled = not UpgradesManager.can_train(emp.id, stage)
				btn.pressed.connect(_on_train_pressed.bind(emp.id, stage))
				row.add_child(btn)
			_training_list.add_child(row)
	_refresh_relationships_label()
	# Cache the data hash for upgrades.
	_upgrades_last_data_hash = _compute_upgrades_data_hash()


# Upgrades hash — considers unlocks_list + ownership ids + team ids + active
# project flag (the marketing button depends on it). Money is NOT included
# — that's the point of the refresh-only path.
func _compute_upgrades_data_hash() -> int:
	var sig: String = ""
	for unlock_id in UpgradesManager.unlocks_list():
		var owned: bool = UpgradesManager.is_unlocked(String(unlock_id))
		sig += "%s|%s;" % [String(unlock_id), str(owned)]
	for emp in GameState.team:
		sig += "T:%s;" % emp.id
	sig += "P:%s;" % str(GameState.has_active_project())
	return hash(sig)


# Lightweight button refresh (tech / marketing / unlock buttons / train buttons).
# No row recreation — only update disabled state from current money/hype.
func _refresh_upgrades_button_states() -> void:
	if _tech_button != null:
		_tech_label.text = _tech_phrase()
		_tech_button.text = _tech_button_text()
		if UpgradesManager.tech_level_cap() - GameState.tech_level <= 0.0001:
			_tech_button.tooltip_text = "Уровень мастерства эпохи достигнут — новая ступень откроется со сменой эры."
		else:
			_tech_button.tooltip_text = "Один шаг вверх по технологиям.\nУскоряет разработку всех стадий.\nПотолок зависит от эпохи."
		_tech_button.disabled = not UpgradesManager.can_upgrade_tech()
		# Keep the upgrade ladder in sync.
		_refresh_tech_steps()
	if _marketing_button != null:
		_marketing_button.disabled = not HypeManager.can_buy_marketing()
	# Unlock buttons: row → last Button child. Row order matches
	# UpgradesManager.unlocks_list() (that's how _rebuild_upgrades builds them).
	if _unlocks_list != null:
		var unlock_ids: Array = UpgradesManager.unlocks_list()
		var rows: Array = _unlocks_list.get_children()
		var n: int = min(unlock_ids.size(), rows.size())
		for i in n:
			var row_v: Variant = rows[i]
			if not (row_v is HBoxContainer):
				continue
			var hb := row_v as HBoxContainer
			var ul_id: String = String(unlock_ids[i])
			var owned_now: bool = UpgradesManager.is_unlocked(ul_id)
			for c in hb.get_children():
				if c is Button:
					var btn := c as Button
					btn.disabled = owned_now or not UpgradesManager.can_buy_unlock(ul_id)
					break
	# Train buttons: each row → 4 stage Buttons at the end.
	if _training_list != null:
		var team_ids: Array[String] = []
		for emp in GameState.team:
			team_ids.append(emp.id)
		var rows2: Array = _training_list.get_children()
		var n2: int = min(team_ids.size(), rows2.size())
		for i in n2:
			var row_v: Variant = rows2[i]
			if not (row_v is HBoxContainer):
				continue
			var hb := row_v as HBoxContainer
			var emp_id: String = team_ids[i]
			# The last 4 Buttons are the train buttons across STAGES.
			var btns: Array[Button] = []
			for c in hb.get_children():
				if c is Button:
					btns.append(c as Button)
			var stages_count: int = STAGES.size()
			var start: int = max(0, btns.size() - stages_count)
			for j in stages_count:
				if start + j >= btns.size():
					continue
				btns[start + j].disabled = not UpgradesManager.can_train(emp_id, STAGES[j])


func _rebuild_team_panel() -> void:
	if _team_list == null:
		return
	for child in _team_list.get_children():
		child.queue_free()
	# Recreating rows invalidates morale chip references.
	_team_morale_chips.clear()
	if GameState.team.is_empty():
		var empty := Label.new()
		empty.text = "(команда пуста)"
		empty.theme_type_variation = "small"
		_team_list.add_child(empty)
		return
	for emp in GameState.team:
		var row := Button.new()
		row.flat = true
		row.focus_mode = Control.FOCUS_NONE
		row.custom_minimum_size = Vector2(0, 40)
		# Tag the row via meta for incremental updates by emp_id.
		row.set_meta("emp_id", emp.id)
		row.pressed.connect(_on_studio_employee_clicked.bind(emp.id))
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", Spacing.SPACE_2)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(hb)
		# Compact avatar 32px (32 instead of 48 — otherwise it doesn't fit).
		hb.add_child(_make_avatar(emp.id, emp.employee_name, 32, ""))
		var name_lbl := Label.new()
		name_lbl.text = emp.employee_name
		name_lbl.theme_type_variation = "body"
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(name_lbl)
		# Morale chip — colour by band. "♥ N" rather than a bare number.
		var morale_lbl := Label.new()
		morale_lbl.text = "♥ %d" % int(emp.morale)
		morale_lbl.theme_type_variation = "small"
		morale_lbl.add_theme_color_override("font_color", _morale_color(emp.morale))
		morale_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Tag the chip via meta so morale_lbl can be found without a full teardown.
		var morale_chip: PanelContainer = _make_chip(morale_lbl)
		morale_chip.set_meta("morale_lbl", morale_lbl)
		_team_morale_chips[emp.id] = morale_chip
		hb.add_child(morale_chip)
		_team_list.add_child(row)


# Incremental update of an employee row by emp_id instead of a full rebuild.
# Previously _on_morale_changed → _rebuild_team_panel recreated ALL rows
# (queue_free + recreate) on every morale change (2-5x per week).
# Now only this employee's morale_lbl.text and colour are updated.
# If the row is missing (e.g. emp not yet in the panel) — fall back to
# _rebuild_team_panel.
func _update_team_panel_morale(emp_id: String) -> void:
	if _team_list == null:
		_rebuild_team_panel()
		return
	var emp: Employee = GameState.find_employee(emp_id)
	if emp == null:
		_rebuild_team_panel()
		return
	var chip: PanelContainer = _team_morale_chips.get(emp_id)
	if chip == null or not is_instance_valid(chip):
		_rebuild_team_panel()
		return
	var morale_lbl: Label = chip.get_meta("morale_lbl") if chip.has_meta("morale_lbl") else null
	if morale_lbl == null or not is_instance_valid(morale_lbl):
		_rebuild_team_panel()
		return
	morale_lbl.text = "♥ %d" % int(emp.morale)
	morale_lbl.add_theme_color_override("font_color", _morale_color(emp.morale))


# Цвет морали по значению (0..100): красно-зелёная шкала через семантические тинты.
func _morale_color(morale: float) -> Color:
	if morale < 30.0:
		return Colors.MAGENTA
	if morale < 60.0:
		return Colors.MUSTARD
	return Colors.LIME_2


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
	# HUD chip'ы — каждый числовой канал считывается отдельно (Артдир §«HUD-бар»).
	if _hud_money_label != null:
		_hud_money_label.text = "$ %s" % _format_money(GameState.money)
	if _hud_time_label != null:
		_hud_time_label.text = "нед %d · %d г." % [TimeManager.current_week, TimeManager.get_year()]
	if _hud_rep_label != null:
		_hud_rep_label.text = "Реп %d" % int(GameState.reputation)
	if _hud_hype_label != null:
		_hud_hype_label.text = "Хайп %d" % int(GameState.hype)
	if _hud_fan_label != null:
		_hud_fan_label.text = "Фан %d" % int(GameState.fanbase)
	# Warning slot — пузырь хайпа. Прячем обёртку chip целиком, не только Label,
	# чтобы пустая paper-card не висела как «мёртвый» прямоугольник в HUD.
	if _hud_warning_label != null and _hud_warning_chip != null:
		var hype_marker: String = ""
		if GameState.has_active_project():
			match HypeManager.risk_level(GameState.current_project):
				"bubble":  hype_marker = "⚠ ПУЗЫРЬ"
				"warning": hype_marker = "⚠ риск"
		_hud_warning_label.text = hype_marker
		_hud_warning_chip.visible = hype_marker != ""
	# Endgame slot.
	if _hud_endgame_label != null and _hud_endgame_chip != null:
		if GameState.endgame_active:
			_hud_endgame_label.text = "ЭНДГЕЙМ · Prestige %d · Давление %d/4" % [
				GameState.prestige_points, GameState.endgame_pressure,
			]
			_hud_endgame_chip.visible = true
		else:
			_hud_endgame_chip.visible = false
	# Speed-bar статус (дубль из HUD-time, как «компас» внизу экрана).
	if _speed_status_label != null:
		_speed_status_label.text = "нед %d · %d г." % [TimeManager.current_week, TimeManager.get_year()]
	# Caption под комнатой — через _update_studio_caption (полная логика
	# приоритетов + пульс на смену + Проход 2: «нед N · YYYY г.» + «пауза»).
	_update_studio_caption()
	_refresh_endgame_panel()


# Money formatter с разделителем тысяч (пробел). «$ 12 400» вместо «12400$».
func _format_money(amount: float) -> String:
	var sign_prefix: String = "−" if amount < 0.0 else ""
	var absolute: int = int(absf(amount))
	var raw: String = str(absolute)
	# Группируем по 3 справа.
	var out: String = ""
	var i: int = raw.length() - 1
	var counter: int = 0
	while i >= 0:
		if counter == 3:
			out = " " + out
			counter = 0
		out = raw[i] + out
		i -= 1
		counter += 1
	return sign_prefix + out


# Redesigned endgame card.
# Container layout (paper visualisation):
#   ┌ ЭНДГЕЙМ ───────────────────────────┐  ← caps title (from _make_panel)
#   │  Давление: [▓▓··] 2/4              │  ← 4-segment pill + caption
#   │  Престиж:  ⓟ 12                   │
#   │  Жадность: ⓖ 47/50 (порог ...)    │  ← visible when greed >= 25
#   │  ──────────────────────────────    │
#   │  ВЕРШИНЫ ЭНДГЕЙМА:                 │
#   │  ✓ Зал славы — 5 игр выше 90       │
#   │    Пять релизов от студии. ...     │
#   │  □ Серия как имя — франшиза ...    │
#   │    Сейчас: 3/5 частей, вес 65/80   │
#   │  ... (всего 5 goal-rows)           │
#   │  ────────────                      │
#   │  [ Закончить партию ]              │
#   └────────────────────────────────────┘
# Тексты целей берутся из GOAL_LABELS_HEADER ниже (русские, не латинские IDs).
# Прогресс-строки — _endgame_goal_progress() по каждому ID, читает GameState.
func _build_endgame_panel_contents(panel: VBoxContainer) -> void:
	# Pressure row — Label «Давление:» + сегментированная пилюля + «N/4».
	var pressure_row := HBoxContainer.new()
	pressure_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	pressure_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(pressure_row)
	var pressure_caption := Label.new()
	pressure_caption.text = "Давление:"
	pressure_caption.theme_type_variation = "small"
	pressure_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pressure_row.add_child(pressure_caption)
	var pressure_pill_wrap := PanelContainer.new()
	pressure_pill_wrap.theme_type_variation = "ChipHUD"
	var pill_box := HBoxContainer.new()
	pill_box.add_theme_constant_override("separation", 2)
	pressure_pill_wrap.add_child(pill_box)
	_endgame_pressure_pill_segments.clear()
	for i in 4:
		var seg := ColorRect.new()
		seg.color = Colors.PAPER_3
		seg.custom_minimum_size = Vector2(20, 12)
		pill_box.add_child(seg)
		_endgame_pressure_pill_segments.append(seg)
	pressure_row.add_child(pressure_pill_wrap)
	_endgame_pressure_value_label = Label.new()
	_endgame_pressure_value_label.text = "0 / 4"
	_endgame_pressure_value_label.theme_type_variation = "body"
	_endgame_pressure_value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pressure_row.add_child(_endgame_pressure_value_label)
	# Prestige row — paper-копилка с иконкой + число.
	_endgame_prestige_row = HBoxContainer.new()
	_endgame_prestige_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(_endgame_prestige_row)
	var prestige_caption := Label.new()
	prestige_caption.text = "Престиж:"
	prestige_caption.theme_type_variation = "small"
	prestige_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_endgame_prestige_row.add_child(prestige_caption)
	_endgame_prestige_icon = ColorRect.new()
	_endgame_prestige_icon.color = Colors.MUSTARD
	_endgame_prestige_icon.custom_minimum_size = Vector2(14, 14)
	_endgame_prestige_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_endgame_prestige_row.add_child(_endgame_prestige_icon)
	_endgame_prestige_label = Label.new()
	_endgame_prestige_label.text = "0"
	_endgame_prestige_label.theme_type_variation = "h3"
	_endgame_prestige_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	_endgame_prestige_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_endgame_prestige_row.add_child(_endgame_prestige_label)
	# Greed row — скрытый по умолчанию.
	_endgame_greed_row = HBoxContainer.new()
	_endgame_greed_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	_endgame_greed_row.visible = false
	panel.add_child(_endgame_greed_row)
	var greed_caption := Label.new()
	greed_caption.text = "Жадность:"
	greed_caption.theme_type_variation = "small"
	greed_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_endgame_greed_row.add_child(greed_caption)
	_endgame_greed_icon = ColorRect.new()
	_endgame_greed_icon.color = Colors.PRO_ACCENT
	_endgame_greed_icon.custom_minimum_size = Vector2(12, 12)
	_endgame_greed_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_endgame_greed_row.add_child(_endgame_greed_icon)
	_endgame_greed_label = Label.new()
	_endgame_greed_label.text = ""
	_endgame_greed_label.theme_type_variation = "body"
	_endgame_greed_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_endgame_greed_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_endgame_greed_label.tooltip_text = "При жадности 50+ финал партии пройдёт по тёмной ветке."
	_endgame_greed_row.add_child(_endgame_greed_label)
	# Divider.
	panel.add_child(_make_endgame_divider())
	# Goals subtitle.
	var goals_subtitle := Label.new()
	goals_subtitle.text = "ВЕРШИНЫ ЭНДГЕЙМА:"
	goals_subtitle.theme_type_variation = "caps"
	panel.add_child(goals_subtitle)
	# 5 goal rows — по EndgameManager.GOAL_IDS.
	_endgame_goal_rows.clear()
	for goal_id in EndgameManager.GOAL_IDS:
		var row_data: Dictionary = _make_endgame_goal_row(goal_id)
		panel.add_child(row_data["row"])
		_endgame_goal_rows.append(row_data)
	# Divider.
	panel.add_child(_make_endgame_divider())
	# Кнопка «Закончить партию».
	_finale_request_button = Button.new()
	_finale_request_button.text = "Закончить партию (войти в финал)"
	_finale_request_button.pressed.connect(_on_finale_request_pressed)
	panel.add_child(_finale_request_button)


# Divider 1px INK_SOFT с padding — для endgame-card.
func _make_endgame_divider() -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, Spacing.SPACE_2)
	var line := ColorRect.new()
	line.color = Colors.INK_SOFT
	line.custom_minimum_size = Vector2(0, 1)
	line.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	line.offset_top = float(Spacing.SPACE_1)
	line.offset_bottom = line.offset_top + 1.0
	wrap.add_child(line)
	return wrap


# Goal row для endgame-card. Возвращает {row, checkbox, header, sub} — храним
# refs, чтобы обновлять прогресс и анимировать «✓» при complete.
# Header — короткое имя (P7 в EndgameManager.summary это длинная нарратив-строка,
# здесь используем короткое имя через GOAL_LABELS_HEADER ниже).
func _make_endgame_goal_row(goal_id: String) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	# Checkbox 14×14 — нарисуем через 4 ColorRect-полоски (border).
	var checkbox := Control.new()
	checkbox.custom_minimum_size = Vector2(14, 14)
	checkbox.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	checkbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for edge in ["top", "bottom", "left", "right"]:
		var bar := ColorRect.new()
		bar.color = Colors.INK_SOFT  # empty state — soft border
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		match edge:
			"top":
				bar.size = Vector2(14, 2); bar.position = Vector2.ZERO
			"bottom":
				bar.size = Vector2(14, 2); bar.position = Vector2(0, 12)
			"left":
				bar.size = Vector2(2, 14); bar.position = Vector2.ZERO
			"right":
				bar.size = Vector2(2, 14); bar.position = Vector2(12, 0)
		checkbox.add_child(bar)
	# Tick layer внутри checkbox — рисуем 2 линии диагональной галки.
	var tick_layer := Control.new()
	tick_layer.size = Vector2(14, 14)
	tick_layer.position = Vector2.ZERO
	tick_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tick_layer.visible = false
	# Линия 1: (3,7) → (6,10)
	var t1 := ColorRect.new()
	t1.color = Colors.LIME_2
	t1.size = Vector2(2, 5)
	t1.position = Vector2(4, 6)
	t1.rotation = deg_to_rad(-45.0)
	t1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tick_layer.add_child(t1)
	# Линия 2: (6,10) → (11,4)
	var t2 := ColorRect.new()
	t2.color = Colors.LIME_2
	t2.size = Vector2(2, 8)
	t2.position = Vector2(9, 1)
	t2.rotation = deg_to_rad(45.0)
	t2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tick_layer.add_child(t2)
	checkbox.add_child(tick_layer)
	row.add_child(checkbox)
	# Text VBox: header + sub.
	var text_col := VBoxContainer.new()
	text_col.add_theme_constant_override("separation", 2)
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text_col)
	var header_lbl := Label.new()
	header_lbl.text = _endgame_goal_short_label(goal_id)
	header_lbl.theme_type_variation = "body"
	header_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(header_lbl)
	var sub_lbl := Label.new()
	sub_lbl.text = ""
	sub_lbl.theme_type_variation = "small"
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(sub_lbl)
	return {
		"goal_id": goal_id,
		"row": row,
		"checkbox": checkbox,
		"tick_layer": tick_layer,
		"header": header_lbl,
		"sub": sub_lbl,
	}


# Short goal name for the row header (NOT a debug ID).
# EndgameManager._complete_goal carries a long narrative via summary — not
# suitable as a header. This is a fixed table of short names matching the
# "5 paper checkboxes with progress" UI spec.
func _endgame_goal_short_label(goal_id: String) -> String:
	match goal_id:
		"hall_of_fame":     return "Зал славы — 5 игр выше 90"
		"franchise_grand":  return "Серия как имя — франшиза из 5 частей"
		"tycoon":           return "Магнат — 5 миллионов в кассе"
		"cult":             return "Культ — 2000 фанатов"
		"epochal_remaster": return "Знамение эпохи — ремастер ≥ 90"
	return goal_id


# Прогресс-строка для каждой цели. После complete показывает финальную фразу
# (P7-наполнение из EndgameManager._complete_goal через event_log summary, если
# доступно; иначе короткий fallback).
func _endgame_goal_progress(goal_id: String, completed: bool) -> String:
	if completed:
		return _endgame_goal_completed_text(goal_id)
	match goal_id:
		"hall_of_fame":
			var n_hits: int = _count_releases_rating_ge(EndgameManager.GOAL_HALL_OF_FAME_RATING)
			return "Сейчас: %d/%d игр выше %d" % [n_hits, EndgameManager.GOAL_HALL_OF_FAME_COUNT, EndgameManager.GOAL_HALL_OF_FAME_RATING]
		"franchise_grand":
			var best: Dictionary = _best_franchise_progress()
			if best.is_empty():
				return "У вас пока нет франшиз."
			return "Сейчас: %d/%d частей, вес %d / %d" % [
				int(best.get("parts", 0)),
				EndgameManager.GOAL_FRANCHISE_PARTS,
				int(best.get("weight", 0)),
				int(EndgameManager.GOAL_FRANCHISE_WEIGHT),
			]
		"tycoon":
			var money_pct: int = int(clampf(GameState.money / EndgameManager.GOAL_TYCOON_MONEY * 100.0, 0.0, 100.0))
			return "Сейчас: $ %s / $ %s  (%d%%)" % [
				_format_money(GameState.money),
				_format_money(EndgameManager.GOAL_TYCOON_MONEY),
				money_pct,
			]
		"cult":
			var fan_pct: int = int(clampf(GameState.fanbase / EndgameManager.GOAL_CULT_FANBASE * 100.0, 0.0, 100.0))
			return "Сейчас: %d / %d  (%d%%)" % [
				int(GameState.fanbase),
				int(EndgameManager.GOAL_CULT_FANBASE),
				fan_pct,
			]
		"epochal_remaster":
			var best_rating: int = _best_remaster_rating()
			if best_rating < 0:
				return "Пока ни один ремастер не выпущен."
			return "Лучший ремастер: %d / %d" % [best_rating, EndgameManager.GOAL_REMASTER_RATING]
	return ""


# Короткий «после complete» текст для sub-строки. Не дублирует header.
# Зеркалит тон P7 (EndgameManager._complete_goal summary), но короче.
func _endgame_goal_completed_text(goal_id: String) -> String:
	match goal_id:
		"hall_of_fame":     return "Пять релизов от студии. Каждая выше девяноста."
		"franchise_grand":  return "Серия как имя. Пять игр одного мира."
		"tycoon":           return "Пять миллионов в кассе. Деньги работают сами."
		"cult":             return "Две тысячи фанатов. Они правы."
		"epochal_remaster": return "Старая игра вернулась — и оказалась лучше новых."
	return ""


# Helpers для прогресс-строк (не трогают managers).
func _count_releases_rating_ge(threshold: int) -> int:
	var n: int = 0
	for rg in GameState.released_games:
		if rg.rating >= threshold:
			n += 1
	return n


func _best_franchise_progress() -> Dictionary:
	# Возвращает {parts: int, weight: int} для франшизы с максимальным parts+weight.
	# Если франшиз нет — {}.
	var best_parts: int = 0
	var best_weight: float = 0.0
	var found: bool = false
	for id in GameState.franchises.keys():
		var record: Dictionary = GameState.franchises[id]
		var parts: int = int(record.get("release_count", 0))
		var weight: float = FranchiseManager.compute_weight(String(id))
		# Приоритет — максимум parts, при равных частях — максимум weight.
		if parts > best_parts or (parts == best_parts and weight > best_weight):
			best_parts = parts
			best_weight = weight
			found = true
	if not found:
		return {}
	return {"parts": best_parts, "weight": int(best_weight)}


# Поиск лучшего ремастера. Возвращает rating или -1 если ремастеров нет.
# Зеркалит логику EndgameManager._has_epochal_remaster, но возвращает значение.
func _best_remaster_rating() -> int:
	var best: int = -1
	for entry in GameState.event_log:
		if String(entry.get("type", "")) != "retro_release":
			continue
		if String(entry.get("kind", "")) != "remaster":
			continue
		var idx: int = int(entry.get("released_index", -1))
		if idx < 0 or idx >= GameState.released_games.size():
			continue
		var r: int = GameState.released_games[idx].rating
		if r > best:
			best = r
	return best


func _refresh_endgame_panel() -> void:
	if _endgame_panel == null:
		return
	_endgame_panel_card.visible = GameState.endgame_active
	if not GameState.endgame_active:
		return
	# Pressure pill — 4 сегмента по endgame_pressure.
	_refresh_pressure_pill(GameState.endgame_pressure)
	# Prestige.
	if _endgame_prestige_label != null:
		_endgame_prestige_label.text = str(GameState.prestige_points)
	# Greed row — visible если greed >= 25.
	_refresh_endgame_greed_row()
	# Goals — обновление header цвета + tick visible + sub-строка прогресса.
	for row_data in _endgame_goal_rows:
		_refresh_endgame_goal_row(row_data)


func _refresh_pressure_pill(pressure: int) -> void:
	var p: int = clampi(pressure, 0, 4)
	# Цвета сегментов 1-4 — по спеке Артдира P8: lime → mustard → magenta → magenta_2.
	var seg_colors: Array[Color] = [
		Colors.LIME_2,
		Colors.MUSTARD,
		Colors.MAGENTA,
		Colors.MAGENTA_2,
	]
	for i in _endgame_pressure_pill_segments.size():
		var seg: ColorRect = _endgame_pressure_pill_segments[i]
		if i < p:
			seg.color = seg_colors[i]
		else:
			seg.color = Colors.PAPER_3
	if _endgame_pressure_value_label != null:
		_endgame_pressure_value_label.text = "%d / 4" % p
	# Анимация смены — если pressure вырос, pulse последнего закрашенного сегмента.
	if _endgame_last_drawn_pressure >= 0 and p > _endgame_last_drawn_pressure:
		var new_seg_idx: int = p - 1
		if new_seg_idx >= 0 and new_seg_idx < _endgame_pressure_pill_segments.size():
			var seg: ColorRect = _endgame_pressure_pill_segments[new_seg_idx]
			seg.modulate.a = 0.0
			seg.scale = Vector2(0.7, 0.7)
			seg.pivot_offset = seg.size / 2.0
			var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(seg, "modulate:a", 1.0, Spacing.MOTION_BASE)
			tw.tween_property(seg, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	_endgame_last_drawn_pressure = p


# Greed row — заменяет дебаг-вывод из старого _endgame_status_label.
# Visible только в эндгейме и при greed >= 25. Цвет — PRO_ACCENT (25-49) или
# MAGENTA_2 (≥50). Tooltip — «При жадности 50+ финал будет иным».
func _refresh_endgame_greed_row() -> void:
	if _endgame_greed_row == null or _endgame_greed_label == null or _endgame_greed_icon == null:
		return
	var greed: int = GameState.greed_score
	if greed < 25:
		_endgame_greed_row.visible = false
		return
	_endgame_greed_row.visible = true
	var threshold: int = MoralityTracker.TOTAL_NEGATIVE_THRESHOLD
	var hint: String = ""
	if greed >= threshold:
		_endgame_greed_icon.color = Colors.MAGENTA_2
		hint = "  (порог пройден — финал темнеет)"
	else:
		_endgame_greed_icon.color = Colors.PRO_ACCENT
		hint = "  (порог negative финала — близко)"
	_endgame_greed_label.text = "%d / %d%s" % [greed, threshold, hint]
	_endgame_greed_label.add_theme_color_override(
		"font_color",
		Colors.MAGENTA_2 if greed >= threshold else Colors.PRO_ACCENT_2,
	)


func _refresh_endgame_goal_row(row_data: Dictionary) -> void:
	var goal_id: String = String(row_data.get("goal_id", ""))
	var completed: bool = bool(GameState.endgame_goals.get(goal_id, false))
	var header_lbl: Label = row_data.get("header")
	var sub_lbl: Label = row_data.get("sub")
	var tick_layer: Control = row_data.get("tick_layer")
	if header_lbl != null:
		header_lbl.add_theme_color_override(
			"font_color",
			Colors.LIME_2 if completed else Colors.INK,
		)
	if sub_lbl != null:
		sub_lbl.text = _endgame_goal_progress(goal_id, completed)
		sub_lbl.add_theme_color_override(
			"font_color",
			Colors.INK_SOFT if not completed else Colors.LIME_2,
		)
	if tick_layer != null:
		tick_layer.visible = completed
	# Update checkbox border color: INK (completed) vs INK_SOFT (empty).
	var checkbox: Control = row_data.get("checkbox")
	if checkbox != null:
		var border_color: Color = Colors.INK if completed else Colors.INK_SOFT
		for child in checkbox.get_children():
			if child is ColorRect:
				(child as ColorRect).color = border_color


# Pulse конкретной goal-row после endgame_goal_completed. Tick fade-in +
# scale-pulse на checkbox.
func _pulse_endgame_goal_row(goal_id: String) -> void:
	for row_data in _endgame_goal_rows:
		if String(row_data.get("goal_id", "")) != goal_id:
			continue
		var checkbox: Control = row_data.get("checkbox")
		var tick_layer: Control = row_data.get("tick_layer")
		if tick_layer != null and is_instance_valid(tick_layer):
			tick_layer.modulate.a = 0.0
			var tw_tick := create_tween()
			tw_tick.tween_property(tick_layer, "modulate:a", 1.0, Spacing.MOTION_BASE)
		if checkbox != null and is_instance_valid(checkbox):
			checkbox.pivot_offset = checkbox.size / 2.0
			checkbox.scale = Vector2.ONE
			var tw_scale := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw_scale.tween_property(checkbox, "scale", Vector2(1.18, 1.18), Spacing.MOTION_BASE * 0.5)
			tw_scale.tween_property(checkbox, "scale", Vector2.ONE, Spacing.MOTION_BASE * 0.5)
		break


# Pulse prestige number — scale 1.0→1.12→1.0. Зовётся из _on_endgame_goal_completed
# (тогда у prestige +15) или _on_prestige_award (если был бы — пока зовём общий).
func _pulse_endgame_prestige() -> void:
	if _endgame_prestige_label == null or not is_instance_valid(_endgame_prestige_label):
		return
	_endgame_prestige_label.pivot_offset = _endgame_prestige_label.size / 2.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_endgame_prestige_label, "scale", Vector2(1.12, 1.12), Spacing.MOTION_BASE * 0.5)
	tw.tween_property(_endgame_prestige_label, "scale", Vector2.ONE, Spacing.MOTION_BASE * 0.5)


func _on_endgame_started(initial_pressure: int) -> void:
	_log("=== РЕЖИМ ЭНДГЕЙМА ===")
	_log("Начальное давление: %d/4. Студия вступает в пост-кампанийный режим повышенных ставок." % initial_pressure)
	_refresh_endgame_panel()
	_update_status()
	# Endgame-card fade-in + flash — она только что появилась.
	if _endgame_panel_card != null:
		_endgame_panel_card.modulate.a = 0.0
		var tw_in := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw_in.tween_property(_endgame_panel_card, "modulate:a", 1.0, Spacing.MOTION_SLOW)
	_flash_card(_endgame_panel_card, true)
	# Warning-toast уже не нужен — EndgameAnnouncementModal сделал «момент эпохи».


func _on_endgame_goal_completed(goal_id: String, summary: String) -> void:
	_log("ЦЕЛЬ ЭНДГЕЙМА: %s — %s" % [goal_id, summary])
	_refresh_endgame_panel()
	_pulse_endgame_goal_row(goal_id)
	_pulse_endgame_prestige()
	# Success toast "Prestige +1 · level 2/5".
	var completed: int = 0
	for id in EndgameManager.GOAL_IDS:
		if bool(GameState.endgame_goals.get(id, false)):
			completed += 1
	var total: int = EndgameManager.GOAL_IDS.size()
	_show_toast("Престиж +1 · %s · уровень %d/%d" % [summary, completed, total], "success")


func _on_week_tick(_week: int) -> void:
	# Weekly tick — recompute runway/budget.
	_refresh_economy_ui()
	# Game Report auto-dismisses after 3 week-ticks.
	if _game_report_panel_card != null and is_instance_valid(_game_report_panel_card):
		_game_report_dismiss_ticks_left -= 1
		if _game_report_dismiss_ticks_left <= 0:
			_dismiss_game_report()
	# First week-tick after project start — onboarding hint. Single-shot.
	# Conditions: active project, minimal progress (<5%), flag not yet
	# triggered. Goal: surface the "time passes → payroll is charged" link.
	if not _onboarding_first_week_after_start_shown and GameState.has_active_project():
		if _last_progress_milestone < 0.05:
			_onboarding_first_week_after_start_shown = true
			# The 💼 chip is in the HUD now, not "BUDGET on the left" —
			# the card moved into a popup earlier.
			_show_toast("Каждая неделя — payroll списывается. Нажми 💼 в HUD для прогноза бюджета.", "info")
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
		# Candidates refresh on era change. HiringManager.candidates()
		# returns a fixed CANDIDATES_POOL, but rebuild updates button state
		# (is_already_hired + can_hire) and primes the UI for era-specific
		# avatars to land later.
		_rebuild_hire_list()
	_last_era_id = era_id
	_update_status()
	_update_studio_caption()


func _play_era_wash(era_id: String) -> void:
	var wash: EraWash = EraWash.new()
	add_child(wash)
	wash.play(era_id)
	wash.wash_midpoint.connect(_refill_consoles)
	wash.wash_midpoint.connect(func(): Audio.play_sfx("era_change"))
	# CanvasLayer cleanup происходит автоматически когда wash.queue_free после анимации.


func _team_names() -> String:
	var names: Array[String] = []
	for emp in GameState.team:
		names.append(emp.employee_name)
	return ", ".join(names)


func _format_focus(focus: Dictionary) -> String:
	# Kept for the journal log ("Фокус: …"), not for UI. The on-screen
	# version uses _format_focus_preset_label instead.
	var parts: Array[String] = []
	for stage in STAGES:
		parts.append("%s=%.2f" % [STAGE_LABEL.get(stage, stage), float(focus.get(stage, 0.0))])
	return ", ".join(parts)


# Word-form description of tech level instead of "1.00 / 1.20".
# Scale current/cap. < 0.55 — young, 0.55..0.84 — middling, 0.85..0.99 —
# close to the ceiling, == cap — at the era ceiling.
# Progressive upgrade cost is read from UpgradesManager.tech_cost_for_level
# defensively; if the API isn't loaded we fall back to TECH_LEVEL_COST.
# The "step" is shown in prose: "3-я ступень", "5-я ступень".
#
# Parse-safety: static methods on RefCounted can't be checked via
# `has_method()` on the class. ClassDB.class_has_method registers static
# methods in Godot 4.6 reflection and works here.
func _tech_current_cost() -> float:
	if ClassDB.class_has_method("UpgradesManager", "tech_cost_for_level"):
		return float(UpgradesManager.tech_cost_for_level(GameState.tech_level))
	return UpgradesManager.TECH_LEVEL_COST


# Current upgrade step — how many steps already taken from TECH_LEVEL_MIN.
# 0 = "1-я ступень" (starting), N = "(N+1)-я ступень".
func _tech_current_step() -> int:
	var step: float = UpgradesManager.TECH_LEVEL_STEP
	var done: int = int(round((GameState.tech_level - UpgradesManager.TECH_LEVEL_MIN) / step))
	return done + 1


# Word-form для номера ступени (1-я, 2-я, 3-я, 10-я).
func _step_ordinal(n: int) -> String:
	return "%d-я" % n


func _tech_button_text() -> String:
	var cost: float = _tech_current_cost()
	var step_now: int = _tech_current_step()
	# Next step — the one the player is about to buy.
	var next_step: int = step_now + 1
	# At the era ceiling — button is disabled, show "ceiling".
	if UpgradesManager.tech_level_cap() - GameState.tech_level <= 0.0001:
		return "Прокачать — потолок эпохи"
	return "Прокачать — $ %s (%s ступень)" % [_format_money(int(cost)), _step_ordinal(next_step)]


func _tech_phrase() -> String:
	var current: float = GameState.tech_level
	var cap: float = UpgradesManager.tech_level_cap()
	var ratio: float = current / cap if cap > 0.0 else 1.0
	if ratio >= 0.999:
		return "Технологии: на потолке эпохи"
	if ratio >= 0.85:
		return "Технологии: подбираемся к потолку"
	if ratio >= 0.55:
		return "Технологии: средние, есть запас"
	return "Технологии: молодые, расти и расти"


# Visible upgrade ladder from base level to era ceiling. Fills dots for
# completed steps and leaves faint dots for the future. Under the ladder
# — a prose hint ("3 steps to ceiling"). This gives the player visible
# progress instead of the faceless "$10k → nothing changed".
func _refresh_tech_steps() -> void:
	if _tech_steps_row == null:
		return
	for child in _tech_steps_row.get_children():
		child.queue_free()
	var step_size: float = UpgradesManager.TECH_LEVEL_STEP
	var current: float = GameState.tech_level
	var cap: float = UpgradesManager.tech_level_cap()
	var total_steps: int = int(round((cap - UpgradesManager.TECH_LEVEL_MIN) / step_size))
	var done_steps: int = int(round((current - UpgradesManager.TECH_LEVEL_MIN) / step_size))
	done_steps = clampi(done_steps, 0, total_steps)
	if total_steps <= 0:
		return
	for i in total_steps:
		var dot := PanelContainer.new()
		dot.custom_minimum_size = Vector2(14, 14)
		var sb := StyleBoxFlat.new()
		sb.corner_radius_top_left = Spacing.R_PILL
		sb.corner_radius_top_right = Spacing.R_PILL
		sb.corner_radius_bottom_left = Spacing.R_PILL
		sb.corner_radius_bottom_right = Spacing.R_PILL
		if i < done_steps:
			sb.bg_color = Colors.MUSTARD
			sb.border_color = Colors.MUSTARD_2
		else:
			sb.bg_color = Colors.PAPER_3
			sb.border_color = Colors.INK_FAINT
		sb.set_border_width_all(1)
		dot.add_theme_stylebox_override("panel", sb)
		_tech_steps_row.add_child(dot)
	if _tech_subtitle_label != null:
		var remaining: int = total_steps - done_steps
		if remaining <= 0:
			_tech_subtitle_label.text = "Студия упёрлась в потолок эпохи — следующая ступень откроется со сменой времени."
		elif remaining == 1:
			_tech_subtitle_label.text = "Один последний шаг до потолка эпохи."
		else:
			_tech_subtitle_label.text = "Ещё %d шагов до потолка эпохи." % remaining


# Reverse mapping weights → preset_id. If the weights (approximately) match
# balanced/gameplay/art_sound — return the Russian preset name. Otherwise
# — "свой расклад".
func _format_focus_preset_label(weights: Dictionary) -> String:
	# L1 distance between weights and each preset; if < 0.05 (5%), treat
	# them as matching. Otherwise — custom.
	# Era-aware runtime preset map has priority so era-specific names
	# ("Сюжетная RPG" / "Большой мир" / "Аркадный экшн") read in human form.
	const EPS: float = 0.05
	const NAMES_LEGACY: Dictionary = {
		"balanced": "Аккуратное равновесие",
		"gameplay": "Сильная механика",
		"art_sound": "Богатая презентация",
	}
	# Try era-aware runtime presets first.
	for preset_id in _FOCUS_PRESETS_RUNTIME.keys():
		var rt: Dictionary = _FOCUS_PRESETS_RUNTIME[preset_id]
		var preset: Dictionary = Dictionary(rt.get("weights", {}))
		var dist: float = 0.0
		for stage in STAGES:
			dist += abs(float(weights.get(stage, 0.0)) - float(preset.get(stage, 0.0)))
		if dist <= EPS:
			return _focus_preset_pretty_name(preset_id)
	# Fallback to legacy const (if runtime is empty).
	for preset_id in _FOCUS_PRESETS.keys():
		var preset: Dictionary = _FOCUS_PRESETS[preset_id]
		var dist: float = 0.0
		for stage in STAGES:
			dist += abs(float(weights.get(stage, 0.0)) - float(preset.get(stage, 0.0)))
		if dist <= EPS:
			return NAMES_LEGACY.get(preset_id, preset_id)
	return "свой расклад"


# Word-form preset name for display inside project_modal.
# Pulls the title from the runtime map if present; falls back to static names.
func _focus_preset_pretty_name(preset_id: String) -> String:
	const NAMES_ERA_DAWN: Dictionary = {
		"arcade": "Аркадный экшн",
		"puzzle": "Мирный паззл",
		"minimal": "Минимализм",
	}
	const NAMES_ERA_8BIT: Dictionary = {
		"arcade": "Аркадный экшн",
		"puzzle": "Головоломка-долгожитель",
		"balanced": "Аккуратное равновесие",
	}
	const NAMES_ERA_16BIT: Dictionary = {
		"balanced": "Аккуратное равновесие",
		"gameplay": "Сильная механика",
		"art_sound": "Богатая презентация",
		"story_rpg": "Сюжетная RPG",
		"big_world": "Большой мир",
	}
	if NAMES_ERA_16BIT.has(preset_id):
		return NAMES_ERA_16BIT[preset_id]
	if NAMES_ERA_DAWN.has(preset_id):
		return NAMES_ERA_DAWN[preset_id]
	if NAMES_ERA_8BIT.has(preset_id):
		return NAMES_ERA_8BIT[preset_id]
	return preset_id


func _fill_option_button(btn: OptionButton, ids: Array, name_fn: Callable, icon_fn: Callable = Callable()) -> void:
	btn.clear()
	for i in ids.size():
		var label: String = str(name_fn.call(ids[i]))
		btn.add_item(label, i)
		# Optional icon column. icon_fn returns an AtlasTexture or null;
		# the picker silently skips icons when the helper isn't supplied
		# (legacy callers and pickers that have no matching atlas region).
		if icon_fn.is_valid():
			var icon = icon_fn.call(ids[i])
			if icon != null:
				btn.set_item_icon(i, icon)


func _selected_id(btn: OptionButton, ids: Array) -> String:
	var idx: int = btn.get_selected_id()
	if idx < 0 or idx >= ids.size():
		return ""
	return ids[idx]


func _log(msg: String) -> void:
	_log_text.text += msg + "\n"
	_log_text.scroll_vertical = _log_text.get_line_count()
	# Each _log increments unread (when the drawer is closed).
	if not _log_drawer_visible:
		_log_unread_count += 1
		_refresh_log_badge()


# =============================================================================
# Visible feedback — 4 layers + badge + caption.
# Shared helpers for pulse / toast / flash; all tweens are cancellable via
# set_meta("active_tween"); only Spacing.MOTION_* and Colors.* constants.
# =============================================================================


# --- Layer 1: HUD chip pulse + floating delta ---------------------------------
# `_pulse_chip` — shared helper for all HUD chips and TEAM morale chips.
# label — Label inside the chip (used as the floating-delta anchor).
# chip — PanelContainer wrapper (tween scale + stylebox tint override land here).
# delta — change magnitude (drives the floating sign and colour).
# is_money — true for the money chip (uses the "$ +24 500" formatter).
# Everything is parallel tween, no await. Previous tween on this chip is killed.
func _pulse_chip(chip: PanelContainer, label: Label, delta: float, is_money: bool = false) -> void:
	if chip == null or label == null:
		return
	# Colour by delta sign:
	#   positive → LIME_TINT bg + LIME_2 text for floating
	#   negative → MAGENTA_TINT bg + MAGENTA_2 text
	var positive: bool = delta >= 0.0
	var tint_color: Color = Colors.LIME_TINT if positive else Colors.MAGENTA_TINT
	var delta_color: Color = Colors.LIME_2 if positive else Colors.MAGENTA_2
	# Cancel previous tween — kill via stored meta.
	if chip.has_meta("active_tween"):
		var prev_tween: Variant = chip.get_meta("active_tween")
		if prev_tween != null and prev_tween is Tween:
			(prev_tween as Tween).kill()
	# Clone stylebox via add_theme_stylebox_override (the same trick _flash_card uses).
	# bg_color → tint → back to PAPER_2.
	var base_sb: StyleBoxFlat = chip.get_theme_stylebox("panel") as StyleBoxFlat
	var sb_clone: StyleBoxFlat = base_sb.duplicate() if base_sb != null else _fallback_chip_sb()
	sb_clone.bg_color = tint_color
	chip.add_theme_stylebox_override("panel", sb_clone)
	# Pivot for the scale-pulse.
	chip.pivot_offset = chip.size / 2.0
	# Tween: bg → tint → PAPER_2, scale 1.0 → PULSE_SCALE_PEAK → 1.0.
	var tw: Tween = create_tween().set_parallel(true)
	chip.set_meta("active_tween", tw)
	# Scale-pulse via a 2-step manual sequencer inside parallel.
	tw.tween_property(chip, "scale", Vector2(PULSE_SCALE_PEAK, PULSE_SCALE_PEAK), Spacing.MOTION_BASE)
	tw.chain().tween_property(chip, "scale", Vector2.ONE, Spacing.MOTION_FAST)
	# Bg tween: peak → fade back. We use a second tween for stylebox bg_color
	# in parallel with scale.
	var tw_bg: Tween = create_tween()
	tw_bg.tween_property(sb_clone, "bg_color", tint_color, Spacing.MOTION_FAST)
	tw_bg.tween_property(sb_clone, "bg_color", CHIP_BASE_BG_COLOR, Spacing.MOTION_BASE)
	# weakref so the lambda doesn't keep the chip alive and doesn't call get_meta after free.
	var chip_ref: WeakRef = weakref(chip)
	tw_bg.tween_callback(func():
		var c: Variant = chip_ref.get_ref()
		if c != null:
			(c as PanelContainer).remove_theme_stylebox_override("panel"))
	# Floating delta (drawn over the HUD bar — overlay).
	_spawn_floating_delta(chip, delta, delta_color, is_money)


# Floating delta Label — spawned as a child of HUD-bar (overlay), not of the
# chip (so chip clip_contents doesn't clip it). Position is computed dynamically.
func _spawn_floating_delta(chip: PanelContainer, delta: float, color: Color, is_money: bool) -> void:
	if _hud_bar == null or not is_instance_valid(chip):
		return
	# Delta format: money — "+24 500"; others — "+12" / "−5".
	var text: String = ""
	if is_money:
		var sign_prefix: String = "+" if delta >= 0.0 else "−"
		var abs_amount: int = int(absf(delta))
		text = "%s%s" % [sign_prefix, _group_thousands(abs_amount)]
	else:
		text = "%+d" % int(round(delta))
	# If delta is too small for integer rounding — we'd get "+0", useless.
	if text == "+0" or text == "−0" or text == "-0":
		return
	var lbl := Label.new()
	lbl.theme_type_variation = "h3"
	lbl.add_theme_color_override("font_color", color)
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_bar.add_child(lbl)
	# Position under the chip.
	# Chip coords are relative to its parent hud_inner. Translate to _hud_bar
	# coords via chip.global_position - _hud_bar.global_position.
	var chip_global: Vector2 = chip.global_position
	var hud_global: Vector2 = _hud_bar.global_position
	var local_pos: Vector2 = chip_global - hud_global
	# Below the chip — y = bottom + 4px.
	lbl.position = local_pos + Vector2(chip.size.x / 2.0, chip.size.y + 4.0)
	# Center the label horizontally (via size after _ready).
	await get_tree().process_frame
	if not is_instance_valid(lbl):
		return
	lbl.position.x -= lbl.size.x / 2.0
	# Tween: position.y -= 60 + alpha 1 → 0 over FLOATING_DELTA_LIFETIME.
	var start_y: float = lbl.position.y
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "position:y", start_y - FLOATING_DELTA_RISE, FLOATING_DELTA_LIFETIME)
	tw.tween_property(lbl, "modulate:a", 0.0, FLOATING_DELTA_LIFETIME)
	tw.chain().tween_callback(lbl.queue_free)


# If the chip's base stylebox is unavailable for some reason — build a
# fallback on the fly so the tween doesn't crash.
func _fallback_chip_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	return sb


# Thousands grouping (space) — used for the money floating delta.
func _group_thousands(amount: int) -> String:
	var raw: String = str(absi(amount))
	var out: String = ""
	var i: int = raw.length() - 1
	var counter: int = 0
	while i >= 0:
		if counter == 3:
			out = " " + out
			counter = 0
		out = raw[i] + out
		i -= 1
		counter += 1
	return out


# --- Layer 2: Toast stack ----------------------------------------------------

func _build_toast_stack() -> void:
	_toast_stack = VBoxContainer.new()
	_toast_stack.set_anchors_preset(Control.PRESET_TOP_WIDE)
	# Anchor top-center: positioned manually via offset/anchor.
	_toast_stack.anchor_left = 0.5
	_toast_stack.anchor_right = 0.5
	_toast_stack.anchor_top = 0.0
	_toast_stack.anchor_bottom = 0.0
	_toast_stack.offset_top = 76.0  # right under the HUD bar (56) + padding
	# offset_left/right are tuned below to the current content width.
	_toast_stack.offset_left = -240.0
	_toast_stack.offset_right = 240.0
	_toast_stack.add_theme_constant_override("separation", Spacing.SPACE_2)
	_toast_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_stack.alignment = BoxContainer.ALIGNMENT_CENTER


# Main helper. kind: "info" | "success" | "warning".
# Manages the stack (up to 3), debounce (identical text < 0.5s is suppressed),
# warning priority (evicts old info), pop-in / dwell / fade-out.
func _show_toast(text: String, kind: String = "info") -> void:
	if text.is_empty() or _toast_stack == null:
		return
	# Finale presentation gate (P37-B). Gameplay toasts route through this
	# helper; while the layered finale is active they silently drop so they
	# don't bleed over the narrator's modal theatre. Narrator-kind toasts go
	# through FeedbackLayer.toast, which has its own gate-bypass for them.
	if kind != "narrator" and FinaleManager.is_finale_active():
		return
	# Debounce identical text + type.
	var key: String = "%s|%s" % [kind, text]
	var now_ms: int = Time.get_ticks_msec()
	if key == _last_toast_text and (now_ms - _last_toast_time_ms) < int(TOAST_DEBOUNCE_S * 1000.0):
		return
	_last_toast_text = key
	_last_toast_time_ms = now_ms
	# If the stack is full and a warning arrives — evict the oldest info.
	# If full and a non-warning arrives — fast-fade the oldest.
	if _toasts.size() >= TOAST_MAX_STACK:
		var oldest: PanelContainer = _toasts[0]
		_fast_dismiss_toast(oldest)
	# Build the toast.
	var toast := PanelContainer.new()
	var variation: String = "ToastInfo"
	var dwell: float = TOAST_DWELL_INFO
	match kind:
		"success":
			variation = "ToastSuccess"
			dwell = TOAST_DWELL_SUCCESS
		"warning":
			variation = "ToastWarning"
			dwell = TOAST_DWELL_WARNING
	toast.theme_type_variation = variation
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Content — Label with text, autowrap for long messages.
	var lbl := Label.new()
	lbl.text = text
	lbl.theme_type_variation = ("h3" if kind == "warning" else "body")
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.custom_minimum_size = Vector2(240, 0)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.add_child(lbl)
	# Pop-in: TRANS_BACK EASE_OUT, scale 0.94 → 1.0, alpha 0 → 1.
	toast.modulate.a = 0.0
	toast.scale = Vector2(0.94, 0.94)
	# Warning has priority — appears at the top; others go to the bottom.
	if kind == "warning":
		_toast_stack.add_child(toast)
		_toast_stack.move_child(toast, 0)
		_toasts.insert(0, toast)
	else:
		_toast_stack.add_child(toast)
		_toasts.append(toast)
	# Pivot after _ready — deferred.
	await get_tree().process_frame
	if not is_instance_valid(toast):
		return
	toast.pivot_offset = toast.size / 2.0
	var tw_in: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw_in.tween_property(toast, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw_in.tween_property(toast, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	# Dwell via real-time timer — ignores TimeManager.speed (×3 doesn't flicker).
	# get_tree().create_timer(dwell, true) → process_always=true → unaffected by pauses.
	# Fade-out tween starts from the timer callback, not from tween_interval.
	var fade_start_y: float = toast.position.y
	var dismiss_timer: SceneTreeTimer = get_tree().create_timer(dwell, true)
	dismiss_timer.timeout.connect(func():
		# Guard: if _fast_dismiss_toast already removed the meta — the toast is on its way out; don't duplicate.
		if not is_instance_valid(toast) or not toast.has_meta("dismiss_timer"):
			return
		toast.remove_meta("dismiss_timer")
		var tw_out: Tween = create_tween()
		tw_out.tween_property(toast, "modulate:a", 0.0, Spacing.MOTION_SLOW)
		tw_out.parallel().tween_property(toast, "position:y", fade_start_y - 12.0, Spacing.MOTION_SLOW)
		tw_out.tween_callback(func():
			_remove_toast(toast))
		toast.set_meta("dismiss_tween", tw_out))
	toast.set_meta("dismiss_timer", dismiss_timer)


# Accelerated dismiss — for the "stack full, new toast arrives" case.
# Kills both the tween (if already in fade) and the dismiss_tween (if stored).
func _fast_dismiss_toast(toast: PanelContainer) -> void:
	if not is_instance_valid(toast):
		return
	if toast.has_meta("dismiss_tween"):
		var prev: Variant = toast.get_meta("dismiss_tween")
		if prev != null and prev is Tween:
			(prev as Tween).kill()
	# Timer can't be cancelled directly — just clear meta so the callback short-circuits.
	if toast.has_meta("dismiss_timer"):
		toast.remove_meta("dismiss_timer")
	var tw: Tween = create_tween()
	tw.tween_property(toast, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_callback(func():
		_remove_toast(toast))


func _remove_toast(toast: PanelContainer) -> void:
	if toast == null:
		return
	_toasts.erase(toast)
	if is_instance_valid(toast):
		toast.queue_free()


# --- Layer 3: card highlight -------------------------------------------------
# Border-flash via a duplicated stylebox + override on the specific card.
# We never touch the base theme stylebox — only the override copy.
# If the log drawer is open — flash is disabled (the journal slide-out is
# already moving, adding more noise would be too much).
func _flash_card(card: PanelContainer, with_bg_pulse: bool = false) -> void:
	if card == null or _log_drawer_visible:
		return
	if not is_instance_valid(card) or not card.visible:
		return
	# Cancel a previous flash on the same card.
	if card.has_meta("flash_tween"):
		var prev: Variant = card.get_meta("flash_tween")
		if prev != null and prev is Tween:
			(prev as Tween).kill()
		card.remove_theme_stylebox_override("panel")
	# Clone the base stylebox and apply as override.
	var base_sb: StyleBoxFlat = card.get_theme_stylebox("panel") as StyleBoxFlat
	if base_sb == null:
		return
	var sb_clone: StyleBoxFlat = base_sb.duplicate()
	card.add_theme_stylebox_override("panel", sb_clone)
	# Two-phase TRANS_SINE EASE_IN_OUT — inhale (INK→MUSTARD, 2→3),
	# peak holds, exhale (MUSTARD→INK, 3→2). The card breathes; it doesn't
	# flicker. Start state = base stylebox.
	var orig_bg: Color = sb_clone.bg_color
	var base_border_w: int = int(sb_clone.border_width_top)
	var phase: float = Spacing.MOTION_BASE * 0.5
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	card.set_meta("flash_tween", tw)
	# Phase 1 — INHALE: border_color INK→MUSTARD, width 2→3, opt bg → MUSTARD_TINT.
	tw.tween_property(sb_clone, "border_color", Colors.MUSTARD, phase)
	tw.parallel().tween_property(sb_clone, "border_width_left", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_right", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_top", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_bottom", 3, phase)
	if with_bg_pulse:
		tw.parallel().tween_property(sb_clone, "bg_color", Colors.MUSTARD_TINT, phase)
	# Peak hold — short delay so the peak "registers".
	tw.chain().tween_interval(phase)
	# Phase 2 — EXHALE: return to base.
	tw.chain().tween_property(sb_clone, "border_color", Colors.INK, phase)
	tw.parallel().tween_property(sb_clone, "border_width_left", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_right", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_top", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_bottom", base_border_w, phase)
	if with_bg_pulse:
		tw.parallel().tween_property(sb_clone, "bg_color", orig_bg, phase)
	# Capture card in a weakref to avoid the lambda-freed warning.
	var card_ref: WeakRef = weakref(card)
	tw.chain().tween_callback(func():
		var c: Variant = card_ref.get_ref()
		if c != null:
			(c as PanelContainer).remove_theme_stylebox_override("panel"))


# Magenta border-flash — for warning events (firing/layoff).
# Same mechanism, but peak colour MAGENTA and bg MAGENTA_TINT.
func _flash_card_warning(card: PanelContainer) -> void:
	if card == null or _log_drawer_visible:
		return
	if not is_instance_valid(card) or not card.visible:
		return
	if card.has_meta("flash_tween"):
		var prev: Variant = card.get_meta("flash_tween")
		if prev != null and prev is Tween:
			(prev as Tween).kill()
		card.remove_theme_stylebox_override("panel")
	var base_sb: StyleBoxFlat = card.get_theme_stylebox("panel") as StyleBoxFlat
	if base_sb == null:
		return
	var sb_clone: StyleBoxFlat = base_sb.duplicate()
	card.add_theme_stylebox_override("panel", sb_clone)
	# Two-phase warning-flash — inhale (INK→MAGENTA + bg→MAGENTA_TINT + 2→3),
	# peak hold, exhale (MAGENTA→INK + bg→orig + 3→2). Same logic as
	# _flash_card, but peak colour MAGENTA instead of MUSTARD.
	var orig_bg: Color = sb_clone.bg_color
	var base_border_w: int = int(sb_clone.border_width_top)
	var phase: float = Spacing.MOTION_BASE * 0.5
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	card.set_meta("flash_tween", tw)
	# Inhale.
	tw.tween_property(sb_clone, "border_color", Colors.MAGENTA, phase)
	tw.parallel().tween_property(sb_clone, "border_width_left", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_right", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_top", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_bottom", 3, phase)
	tw.parallel().tween_property(sb_clone, "bg_color", Colors.MAGENTA_TINT, phase)
	# Peak hold.
	tw.chain().tween_interval(phase)
	# Exhale.
	tw.chain().tween_property(sb_clone, "border_color", Colors.INK, phase)
	tw.parallel().tween_property(sb_clone, "border_width_left", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_right", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_top", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_bottom", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "bg_color", orig_bg, phase)
	var card_ref: WeakRef = weakref(card)
	tw.chain().tween_callback(func():
		var c: Variant = card_ref.get_ref()
		if c != null:
			(c as PanelContainer).remove_theme_stylebox_override("panel"))


# --- Caption under the room → micro-narrative -------------------------------
# Priority of 5 states.
func _update_studio_caption() -> void:
	if _studio_caption_label == null:
		return
	var text: String = _compose_studio_caption()
	if _studio_caption_label.text == text:
		return
	# Mini fade on text change.
	var tw: Tween = create_tween().set_trans(Tween.TRANS_LINEAR)
	tw.tween_property(_studio_caption_label, "modulate:a", 0.3, 0.15)
	tw.tween_callback(func():
		if is_instance_valid(_studio_caption_label):
			_studio_caption_label.text = text)
	tw.tween_property(_studio_caption_label, "modulate:a", 1.0, 0.15)


func _compose_studio_caption() -> String:
	# 1. Unresolved life event on an employee.
	for ev in GameState.pending_events:
		var emp_id: String = String(ev.get("employee_id", ""))
		if emp_id == "":
			continue
		var emp: Employee = GameState.find_employee(emp_id)
		if emp != null:
			return "%s переживает событие" % emp.employee_name
	# Add "week N · YYYY" to the caption as a second time channel (alongside
	# the HUD time chip). Also append "· pause" when TimeManager isn't
	# ticking — an explicit stop indicator.
	var time_tag: String = "нед %d · %d г." % [TimeManager.current_week, TimeManager.get_year()]
	if TimeManager.weeks_per_second <= 0.0:
		time_tag += " · пауза"
	# 2. Training — skipped; there's no "is_training" state. UpgradesManager.train()
	#    is single-step: spend money, skill grows, no lingering state. Without
	#    an explicit training-state we let the caption logic fall through.
	# 3. Project in progress.
	if GameState.has_active_project():
		var project: Project = GameState.current_project
		var stage: String = project.dominant_stage()
		return "%s · «%s» — стадия %s" % [time_tag, project.title, STAGE_LABEL.get(stage, stage)]
	# 4. Empty team.
	if GameState.team.is_empty():
		return "%s · студия пуста" % time_tag
	# 5. Idle.
	return "%s · команда отдыхает" % time_tag


# --- Journal badge -----------------------------------------------------------

func _refresh_log_badge() -> void:
	if _log_badge == null or _log_button == null:
		return
	var visible_badge: bool = _log_unread_count > 0 and not _log_drawer_visible
	_log_badge.visible = visible_badge
	if visible_badge:
		_log_badge.text = "9+" if _log_unread_count > 9 else "%d" % _log_unread_count
		if _log_wobble_timer != null and _log_wobble_timer.is_stopped():
			_log_wobble_timer.start()
	else:
		if _log_wobble_timer != null and not _log_wobble_timer.is_stopped():
			_log_wobble_timer.stop()


func _on_log_wobble_tick() -> void:
	if _log_button == null or _log_unread_count == 0 or _log_drawer_visible:
		return
	_log_button.pivot_offset = _log_button.size / 2.0
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(_log_button, "rotation", 0.05, 0.1)
	tw.tween_property(_log_button, "rotation", -0.05, 0.1)
	tw.tween_property(_log_button, "rotation", 0.0, 0.1)


# --- Helpers for handler integration -----------------------------------------

# Cache to detect "new employee" inside _on_team_changed.
var _last_team_ids: Array[String] = []
# Cache of project milestones for milestone-flash.
var _last_progress_milestone: float = 0.0
# Cache of hype risk for the bubble debounce.
var _last_hype_risk: String = ""
# Money tracker for delta computation (the signal sends new_value, not delta).
# Pulse in _on_money_changed: if delta = -weekly_payroll(team), it's payroll —
# the pulse is then driven from _on_payroll_charged (one magenta pulse, not two).
var _last_money: float = 0.0
# Incremental rebuild_hire_list / _rebuild_upgrades. Pre-payroll triggers
# _on_money_changed every week — if data is unchanged (same candidate set /
# same upgrade set), rows don't need to be recreated, only disable/enable
# state of buttons updates from the new GameState.money.
var _hire_last_data_hash: int = 0
var _upgrades_last_data_hash: int = 0


# =============================================================================
# Transparent economy — runway chip + budget card + money chip states +
# crisis layoff sub-modal handler.
# =============================================================================

# Once a week + on money/team changed: recompute runway, update runway-chip,
# money chip state, budget card.
func _refresh_economy_ui() -> void:
	_refresh_runway_chip()
	_refresh_money_chip_state()
	_refresh_budget_panel()
	# "Start project" button — disabled if money < PROJECT_START_COST.
	# Explicit visual-disabled — opacity 0.45 when disabled.
	if _start_button != null:
		var not_enough: bool = GameState.money < ProjectManager.PROJECT_START_COST
		_start_button.disabled = not_enough
		_start_button.modulate.a = 0.45 if not_enough else 1.0


# Runway = money / weekly_payroll (в неделях, целое). См. EconomyForecast.runway.
func _compute_runway_weeks() -> int:
	var payroll: float = TeamManager.weekly_payroll(GameState.team)
	return EconomyForecast.runway(GameState.money, payroll)


# Обновление runway chip'а: visible когда runway ≤ 4, цвет по уровню.
# Toast при пересечении порогов (с debounce 5 нед).
func _refresh_runway_chip() -> void:
	if _hud_runway_chip == null:
		return
	var runway_weeks: int = _compute_runway_weeks()
	if runway_weeks > 4:
		# Восстановление — toast «касса восстановилась», скрываем chip.
		if _hud_runway_chip.visible:
			_maybe_runway_toast(runway_weeks, _last_runway_threshold_crossed)
			_hud_runway_chip.visible = false
			_last_runway_threshold_crossed = 99
		return
	# Видимый chip.
	_hud_runway_chip.visible = true
	# Текст.
	if runway_weeks <= 0:
		_hud_runway_label.text = "БАНКРОТСТВО"
		_hud_runway_label.theme_type_variation = "h3"
	else:
		_hud_runway_label.text = "До банкротства: %d нед" % runway_weeks
		_hud_runway_label.theme_type_variation = "body"
	# Цвет точки + border (через override stylebox).
	var dot_color: Color
	var border_color: Color
	var bg_color: Color
	if runway_weeks >= 4:
		dot_color = Colors.MUSTARD
		border_color = Colors.MUSTARD_2
		bg_color = Colors.PAPER_2
	elif runway_weeks >= 3:
		dot_color = Colors.MUSTARD
		border_color = Colors.MUSTARD_2
		bg_color = Colors.MUSTARD_TINT
	else:
		dot_color = Colors.MAGENTA
		border_color = Colors.MAGENTA_2
		bg_color = Colors.MAGENTA_TINT
	_hud_runway_dot.color = dot_color
	# Override stylebox.
	var base_sb: StyleBoxFlat = _hud_runway_chip.get_theme_stylebox("panel") as StyleBoxFlat
	var sb: StyleBoxFlat = base_sb.duplicate() if base_sb != null else _fallback_chip_sb()
	sb.border_color = border_color
	sb.bg_color = bg_color
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	_hud_runway_chip.add_theme_stylebox_override("panel", sb)
	# Toast при первом пересечении порога.
	_maybe_runway_toast(runway_weeks, _last_runway_threshold_crossed)
	_last_runway_threshold_crossed = runway_weeks


func _maybe_runway_toast(new_runway: int, prev_threshold: int) -> void:
	var now_week: int = TimeManager.current_week
	# Debounce 5 недель между warning'ами одного типа.
	if now_week - _last_runway_toast_week < 5:
		return
	# Восстановление: было ≤4, стало >4.
	if prev_threshold <= 4 and new_runway > 4:
		_show_toast("Касса восстановилась", "success")
		_last_runway_toast_week = now_week
		return
	# Спад: первый раз ≤4 (был >4, теперь ≤4).
	if prev_threshold > 4 and new_runway <= 4 and new_runway >= 3:
		_show_toast("Касса тает — до банкротства 4 недели", "warning")
		_last_runway_toast_week = now_week
		return
	# Спад: 3 → 2 или ниже.
	if prev_threshold > 2 and new_runway <= 2 and new_runway > 0:
		_show_toast("До банкротства %d недели — нужны деньги" % new_runway, "warning")
		_last_runway_toast_week = now_week
		return
	# Банкротство.
	if prev_threshold > 0 and new_runway <= 0:
		_show_toast("БАНКРОТСТВО · студия в минусе", "warning")
		_last_runway_toast_week = now_week
		return


# Three money-chip states: normal / low_runway / zero.
# State persists via override stylebox + infinite slow breathing at zero.
# Pulse from _pulse_chip is separate — it overlays the state.
# At crisis state (money<0 or runway<4) crisis_pulse (modulate.r flicker via
# TweenHelpers.crisis_pulse_loop) is run instead. Breathing and crisis_pulse
# are mutually exclusive: when crisis fires, breathing is killed.
func _refresh_money_chip_state() -> void:
	if _hud_money_chip == null:
		return
	var runway_weeks: int = _compute_runway_weeks()
	var money: float = GameState.money
	var new_state: String
	if money <= 0.0:
		new_state = "zero"
	elif runway_weeks <= 4:
		new_state = "low_runway"
	else:
		new_state = "normal"
	# Crisis = money < 0 or runway < 4.
	var is_crisis: bool = (money < 0.0 or runway_weeks < 4)
	_check_crisis_transition(is_crisis)
	if new_state == _money_chip_state:
		return  # already in this state
	_money_chip_state = new_state
	# Kill the breathing tween if there was one.
	if _money_chip_breathing_tween != null and is_instance_valid(_money_chip_breathing_tween):
		_money_chip_breathing_tween.kill()
		_money_chip_breathing_tween = null
	_hud_money_chip.modulate.a = 1.0
	# Override stylebox by state.
	var base_sb: StyleBoxFlat = _hud_money_chip.get_theme_stylebox("panel") as StyleBoxFlat
	if base_sb == null:
		return
	match new_state:
		"normal":
			_hud_money_chip.remove_theme_stylebox_override("panel")
		"low_runway":
			var sb: StyleBoxFlat = base_sb.duplicate()
			sb.border_color = Colors.MUSTARD_2
			sb.border_width_left = 2
			sb.border_width_right = 2
			sb.border_width_top = 2
			sb.border_width_bottom = 2
			_hud_money_chip.add_theme_stylebox_override("panel", sb)
		"zero":
			var sb_z: StyleBoxFlat = base_sb.duplicate()
			sb_z.border_color = Colors.MAGENTA_2
			sb_z.bg_color = Colors.MAGENTA_TINT
			sb_z.border_width_left = 2
			sb_z.border_width_right = 2
			sb_z.border_width_top = 2
			sb_z.border_width_bottom = 2
			_hud_money_chip.add_theme_stylebox_override("panel", sb_z)
			# Slow breathing only when NOT in crisis (crisis_pulse replaces breathing).
			if not _money_chip_in_crisis:
				_money_chip_breathing_tween = create_tween().set_loops()
				_money_chip_breathing_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
				_money_chip_breathing_tween.tween_property(_hud_money_chip, "modulate:a", 0.7, 1.0)
				_money_chip_breathing_tween.tween_property(_hud_money_chip, "modulate:a", 1.0, 1.0)


# Toggle between crisis_pulse and breathing. Called from _refresh_money_chip_state.
func _check_crisis_transition(is_crisis: bool) -> void:
	if is_crisis == _money_chip_in_crisis:
		return
	_money_chip_in_crisis = is_crisis
	if is_crisis:
		_enter_crisis_state()
	else:
		_exit_crisis_state()


# Enter crisis — stop breathing, start crisis_pulse.
func _enter_crisis_state() -> void:
	if _hud_money_chip == null:
		return
	# Stop breathing.
	if _money_chip_breathing_tween != null and is_instance_valid(_money_chip_breathing_tween):
		_money_chip_breathing_tween.kill()
		_money_chip_breathing_tween = null
	_hud_money_chip.modulate.a = 1.0
	# Start crisis_pulse (modulate.r 1.0 → 0.3 → 1.0, loop, 0.5s cycle).
	if _money_chip_crisis_tween != null and is_instance_valid(_money_chip_crisis_tween):
		_money_chip_crisis_tween.kill()
	_money_chip_crisis_tween = TweenHelpers.crisis_pulse_loop(_hud_money_chip)


# Exit crisis — stop crisis_pulse, restore breathing (if still in zero state).
func _exit_crisis_state() -> void:
	if _money_chip_crisis_tween != null and is_instance_valid(_money_chip_crisis_tween):
		_money_chip_crisis_tween.kill()
		_money_chip_crisis_tween = null
	if _hud_money_chip != null:
		_hud_money_chip.modulate = Color.WHITE
	# If still in zero state (money <= 0) — restart breathing.
	if _money_chip_state == "zero" and _hud_money_chip != null:
		_money_chip_breathing_tween = create_tween().set_loops()
		_money_chip_breathing_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_money_chip_breathing_tween.tween_property(_hud_money_chip, "modulate:a", 0.7, 1.0)
		_money_chip_breathing_tween.tween_property(_hud_money_chip, "modulate:a", 1.0, 1.0)


# Updates the BUDGET card:
# - setup mode: payroll + cash + forecast + start_cost + status.
# - dev mode:   payroll + cash + "spent so far / forecast" + runway status.
func _refresh_budget_panel() -> void:
	if _budget_panel == null or _budget_payroll_label == null:
		return
	# Debounce is handled by the timer; no dirty flag.
	var payroll: float = TeamManager.weekly_payroll(GameState.team)
	_budget_payroll_label.text = "$ %s/нед" % _format_money(payroll)
	_budget_cash_label.text = "$ %s" % _format_money(GameState.money)
	if GameState.has_active_project():
		# Dev mode.
		var rem: Dictionary = EconomyForecast.predict_remaining(GameState.current_project, GameState.team)
		var spent_so_far: int = int(payroll * float(rem.get("weeks_in_dev", 0)))
		var total_cost_est: int = spent_so_far + int(rem.get("remaining_cost", 0)) + int(ProjectManager.PROJECT_START_COST)
		_budget_forecast_label.text = "$ %s / ~ $ %s" % [_format_money(spent_so_far), _format_money(total_cost_est)]
		_budget_start_cost_label.get_parent().visible = false
		# Revenue range — for the current project.
		var rev_range_dev: Dictionary = EconomyForecast.predict_revenue_range(
			GameState.current_project.console_id, GameState.current_project.genre_id)
		if rev_range_dev.is_empty():
			_budget_revenue_label.text = "—"
			_budget_revenue_label.get_parent().visible = false
		else:
			_budget_revenue_label.get_parent().visible = true
			_budget_revenue_label.text = _format_revenue_range(rev_range_dev)
		# Status — runway.
		var runway_weeks: int = _compute_runway_weeks()
		if runway_weeks > 8:
			_budget_status_label.text = "✓ Хватит на ~%d нед работы" % runway_weeks
			_budget_status_label.add_theme_color_override("font_color", Colors.LIME_2)
		elif runway_weeks > 4:
			_budget_status_label.text = "⚠ Хватит на ~%d нед — впритык" % runway_weeks
			_budget_status_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
		else:
			_budget_status_label.text = "✗ Касса тает — до банкротства %d нед" % runway_weeks
			_budget_status_label.add_theme_color_override("font_color", Colors.MAGENTA_2)
		_budget_hint_label.text = "Осталось ~%d нед разработки" % int(rem.get("remaining_weeks", 0))
	else:
		# Setup mode: forecast of the next project.
		_budget_start_cost_label.get_parent().visible = true
		var focus: Dictionary = _collect_focus_weights()
		var genre_id: String = _selected_id(_genre_pick, ContentLoader.genre_ids())
		# Revenue range — needs both genre and console.
		var console_id_sel: String = _selected_id(_console_pick, ContentLoader.console_ids())
		var rev_range: Dictionary = EconomyForecast.predict_revenue_range(console_id_sel, genre_id)
		if rev_range.is_empty():
			_budget_revenue_label.text = "—"
		else:
			_budget_revenue_label.text = _format_revenue_range(rev_range)
		_budget_revenue_label.get_parent().visible = true
		if genre_id == "" or GameState.team.is_empty():
			# Not enough data to forecast.
			_budget_forecast_label.text = "~ выберите параметры"
			_budget_status_label.text = ""
			_budget_hint_label.text = ""
			return
		var forecast: Dictionary = EconomyForecast.predict_project(GameState.team, focus, genre_id)
		var weeks: int = int(forecast.get("weeks", 0))
		_budget_forecast_label.text = "~ $ %s" % _format_money(float(forecast.get("cost", 0)))
		# Status by affordability.
		var status: String = String(forecast.get("status", "safe"))
		var cash_ratio: float = float(forecast.get("cash_ratio", 1.0))
		var missing: int = int(forecast.get("missing", 0))
		match status:
			"safe":
				_budget_status_label.text = "✓ Хватит на ~%d нед работы" % weeks
				_budget_status_label.add_theme_color_override("font_color", Colors.LIME_2)
			"tight":
				_budget_status_label.text = "⚠ Хватит на ~%d нед — впритык" % weeks
				_budget_status_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
			"shortfall":
				_budget_status_label.text = "✗ Не хватит — нужно ещё ~$ %s" % _format_money(missing)
				_budget_status_label.add_theme_color_override("font_color", Colors.MAGENTA_2)
		_budget_hint_label.text = "Проект ~%d нед — норма" % weeks


# Formats a revenue range: "~$ 12k – 22k", or "~$ 15k" when low ≈ high.
func _format_revenue_range(rev: Dictionary) -> String:
	var low: int = int(rev.get("low", 0))
	var high: int = int(rev.get("high", 0))
	var mid: int = int(rev.get("mid", 0))
	# Narrow range — when low/high differ by < 15% of mid.
	if mid > 0 and abs(high - low) <= int(0.15 * float(mid)):
		return "~ $ %s" % _format_money(float(mid))
	return "~ $ %s – %s" % [_format_money(float(low)), _format_money(float(high))]


# Marks the budget dirty so the recompute is debounced via the timer.
func _mark_budget_dirty() -> void:
	# Timer-based debounce is enough; the old _budget_dirty flag was dead.
	if _budget_refresh_timer != null:
		_budget_refresh_timer.stop()
		_budget_refresh_timer.start()


# CRISIS layoff sub-modal — the player picks whom to fire.
# We open a second EventModal as a list of employees with salaries.
# Тут используем простую реализацию через временный VBox-popup.
func _show_layoff_picker(event_id: int) -> void:
	# Simple modal: a centered PanelContainer with an employee list.
	# CenterContainer wrapper instead of PRESET_CENTER — the latter has a
	# centering bug that rewrites absolute coordinates.
	var modal_wrap := CenterContainer.new()
	modal_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(modal_wrap)
	var modal := PanelContainer.new()
	modal.custom_minimum_size = Vector2(420, 0)
	modal_wrap.add_child(modal)
	# Layoff picker also pauses time; tree_exited pops the pause.
	TimeManager.push_modal_pause()
	modal.tree_exited.connect(func(): TimeManager.pop_modal_pause())
	# Stylebox warning.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.MAGENTA_2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = Spacing.R_LG
	sb.corner_radius_top_right = Spacing.R_LG
	sb.corner_radius_bottom_left = Spacing.R_LG
	sb.corner_radius_bottom_right = Spacing.R_LG
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = Spacing.SPACE_4
	sb.content_margin_bottom = Spacing.SPACE_4
	modal.add_theme_stylebox_override("panel", sb)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	modal.add_child(vbox)
	var title := Label.new()
	title.text = "КОГО УВОЛИТЬ?"
	title.theme_type_variation = "h2"
	vbox.add_child(title)
	var hint := Label.new()
	hint.theme_type_variation = "small"
	hint.text = "Проект просядет на 15%, payroll упадёт"
	vbox.add_child(hint)
	for emp in GameState.team:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", Spacing.SPACE_3)
		row.add_child(_make_avatar(emp.id, emp.employee_name, 32, ""))
		var name_lbl := Label.new()
		name_lbl.text = "%s · $ %s/нед" % [emp.employee_name, _format_money(emp.salary_per_week)]
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_lbl)
		var btn := Button.new()
		btn.text = "Уволить"
		# <= 2 (not <= 1) — can't leave yourself with a single person,
		# otherwise an empty team across 4 stages = catastrophe without a
		# game-over path.
		btn.disabled = GameState.team.size() <= 2
		var emp_id: String = emp.id
		btn.pressed.connect(func():
			# Apply layoff and close the sub-modal + main event.
			CrisisManager.apply_layoff(emp_id)
			EventsManager.resolve(event_id, "layoff")
			if is_instance_valid(modal):
				modal.queue_free())
		row.add_child(btn)
		vbox.add_child(row)
	# "Cancel" button → fall back to endure (default).
	var cancel := Button.new()
	cancel.text = "Отмена (терпеть)"
	cancel.pressed.connect(func():
		EventsManager.resolve(event_id, "endure")
		if is_instance_valid(modal):
			modal.queue_free())
	vbox.add_child(cancel)


# --- Era Glitch Effect ---

# Initialises EraGlitchEffect and wires it to GameState.release_glitch_triggered.
func _init_era_glitch_effect() -> void:
	var glitch_effect := EraGlitchEffect.new()
	glitch_effect.name = "EraGlitchEffect"
	# Adding the CanvasLayer to the parent of this Control (scene root)
	# rather than to self guarantees the layer sits above the entire UI.
	var parent: Node = get_parent()
	if parent == null:
		parent = self
	parent.add_child(glitch_effect)
	# Subscribe to the release signal.
	GameState.release_glitch_triggered.connect(glitch_effect.trigger)


# =============================================================================
# Post-release distribution choice screen.
# =============================================================================

# Instantiates the PostReleaseChoice overlay over the main UI.
# Called on the GameState.post_release_choice_required signal.
# Non-blocking — the overlay appears asynchronously, time keeps flowing.
func _on_post_release_choice_required(released_game: ReleasedGame) -> void:
	# Don't duplicate the overlay.
	for child in get_children():
		if child is PostReleaseChoice:
			return
	var scene = load("res://scenes/ui/post_release_choice.tscn")
	if scene == null:
		push_error("phase_0_ui: failed to load post_release_choice.tscn")
		return
	var instance := scene.instantiate() as PostReleaseChoice
	if instance == null:
		push_error("phase_0_ui: post_release_choice.tscn is not a PostReleaseChoice")
		return
	add_child(instance)
	instance.populate(released_game)
	instance.appear()
	instance.choice_made.connect(_on_post_release_choice_made.bind(released_game))


# Distribution-choice handler. Applies the effect on released_game and
# emits GameState.post_release_choice_made for other listeners.
func _on_post_release_choice_made(choice: String, params: Dictionary, released_game: ReleasedGame) -> void:
	# Publisher effect on revenue was already applied inside
	# PostReleaseChoice._on_publisher_selected. Here we only fire the final
	# toast and signal.
	GameState.post_release_choice_made.emit(released_game, choice)
	match choice:
		"self_publish":
			_show_toast("Издаём самостоятельно. 100% выручки — наши.", "success")
		"publisher":
			var pub_id: String = String(params.get("publisher_id", ""))
			var pub_name: String = pub_id
			if ContentLoader.publications.has(pub_id):
				pub_name = String(ContentLoader.publications[pub_id].get("name", pub_id))
			_show_toast("Издатель найден: %s. −40%% выручки, +30%% буст." % pub_name, "info")
		"skipped", _:
			pass  # Silent skip — no toast.


# Competitor release — slide-in card on the right. Currently a placeholder
# card pending a polished design. Built through
# ContextAnimations.play_competitor_slide — auto-removed after 5 seconds.
func _p20a2_on_competitor_released(release_data: Dictionary) -> void:
	if release_data == null:
		return
	# Headless / pre-build guard: when events are injected before the UI is
	# built, self.get_viewport() exists, but the card might appear above a
	# pause-overlay. We don't block — the overlay draws above and closes itself.
	ContextAnimations.play_competitor_slide(self, release_data)
