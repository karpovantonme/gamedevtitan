extends Control

# P20-A3: preload hiring pile для DnD-стопки карточек.
const HiringPileScript := preload("res://scripts/ui/hiring/hiring_pile.gd")
# P21 / A1: enum'ы финала (FinaleState / Ending). Preload вместо global
# class_name — стабильнее при горячей перезагрузке и параллельных pass'ах.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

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
# Проход 4 / Этап 2: максимальная длина названия игры (символов).
# 32 хватает для большинства реальных игровых названий и не рвёт kicker-strip
# в release_modal (720px при h1 + «РЕЛИЗ: «» 8 символов = 24 символа контента).
const MAX_TITLE_LENGTH: int = 32
const STAGE_LABEL: Dictionary = {
	"design": "Дизайн",
	"code": "Код",
	"art": "Арт",
	"sound": "Звук",
}

# Проход 2 / Этап 5 (Артдир): TIER 0 — узкий старт по модели GDT. До 1-го релиза
# picker'ы фильтруются этими whitelists. После 1-го релиза 4 флага открываются и
# фильтры снимаются (см. _on_release_modal_dismissed). Источник истины — спека
# `studio/phase-1-p2-stage5-artdir-onboarding.md`.
const TIER0_GENRES: Array[String] = ["action", "rpg", "puzzle"]
const TIER0_THEMES: Array[String] = ["sci_fi", "fantasy", "mystery"]
const TIER0_CONSOLES: Array[String] = ["home_pc"]

# P10-C2: var _status_label удалён (declared-but-unused).
var _log_text: TextEdit
# P5: speed-control state. 4 кнопки соответствуют SPEED_VALUES.
# Проход 2 / Этап 1 (Антон F5 фидбек): время на x1 (1 неделя в секунду)
# слишком быстро для начала игры — игрок не успевает прочитать события.
# Все скорости поделены на 2: x1 → x0.5 default, x2 → x1, x3 → x2.
# Если игрок захочет ещё быстрее — нажмёт ▶▶▶. Базовая скорость комфортная.
const SPEED_VALUES: Array[float] = [0.0, 0.5, 1.0, 2.0]
const SPEED_GLYPHS: Array[String] = ["⏸", "▶", "▶▶", "▶▶▶"]
const SPEED_TOOLTIPS: Array[String] = [
	"Пауза\nВремя стоит — игрок может всё прочитать.",
	"Спокойная скорость (×0.5)\n2 секунды на неделю. Дефолт после пролога.",
	"Обычная скорость (×1)\n1 секунда на неделю.",
	"Быстро (×2)\n0.5 секунды на неделю.",
]
# Проход 2 / Этап 1 (Артдир): caption под speed-кнопками — словесная подпись
# текущей скорости. Под кластером в HUD.
const SPEED_CAPTIONS: Array[String] = [
	"пауза",
	"×0.5",
	"×1",
	"×2",
]
var _saved_speed_idx: int = 1  # Проход 2 / Этап 1 (Антон F5 фидбек 2026-05-25):
								# дефолт = ×0.5 (▶), не pause. SPEED_VALUES[1]=0.5.
								# Бриф Артдира писал «x1», но F5 показал что x1 (1 нед/сек)
								# слишком быстро для начала игры — игрок не успевает
								# прочитать события. Поэтому ВСЕ скорости поделены на 2:
								# x1→×0.5 (default), x2→×1, x3→×2.
								# Pause доступна — но не дефолт. Анти-паттерн GDT.
# P5 Задача 2: полка выпущенных. Hbox внутри scrollcontainer между StudioRoom и caption.
var _studio_shelf: HBoxContainer
var _studio_shelf_scroll: ScrollContainer
# P5 Задача 6: onboarding-toast после первого релиза показывается один раз.
var _onboarding_first_release_shown: bool = false
var _onboarding_speed_shown: bool = false  # P5-ревью P1-1: показать «нажми ▶» раз после пролога
# Проход 2 / Этап 5 (Артдир): splash «это пролог» — single-shot за сессию (не за
# партию). Если игрок начнёт новую партию из меню (Phase 2) — splash покажется
# снова. Это намеренно: новая партия = новый игрок (даже если за компом тот же).
var _prologue_splash_shown: bool = false
# Проход 2 / Этап 5 (Артдир): tutorial-unlocks toast'ы — single-shot после 1-го
# релиза. Каскад 1.5/4/7/10 секунд из _on_release_modal_dismissed. Флаг —
# чтобы при restart'е партии не дёргался повторно если первый релиз уже был.
var _onboarding_tier1_unlocks_shown: bool = false
# Проход 2 / Этап 5 (Артдир): Game Report — обычная карточка в правой ленте
# между ЭНДГЕЙМ и СОБЫТИЯ. Не модал. Auto-dismiss через 3 week-tick'а или клик
# «Понял →». _game_report_dismiss_ticks_left == 0 — карточка не активна.
var _game_report_panel_card: PanelContainer
var _game_report_panel: VBoxContainer
var _game_report_dismiss_ticks_left: int = 0
# Проход 2 / Этап 1: пролог паузит время через TimeManager.push_modal_pause.
# Флаг чтобы не push'ить дважды при reentry в _show_prologue_mode и поп нуть
# в _finalize_prologue_to_main / _on_dev_skip_to_main_ui.
var _prologue_pause_pushed: bool = false
# P9 Задача 4 — этапы 2/3/4 онбординга. Single-shot флаги.
var _onboarding_setup_shown: bool = false                    # этап 2 — первое касание setup
var _onboarding_hire_hover_shown: bool = false               # этап 3 — первый hover/click на кандидата
var _onboarding_first_week_after_start_shown: bool = false   # этап 4 — первый week-tick после старта проекта
# Content containers — VBoxContainer внутри PanelContainer-обёртки.
var _setup_panel: VBoxContainer
var _dev_panel: VBoxContainer
# Card обёртки — для visible.
var _setup_panel_card: PanelContainer
var _dev_panel_card: PanelContainer
var _genre_pick: OptionButton
var _theme_pick: OptionButton
var _console_pick: OptionButton
# Проход 2 / Этап 3 (Артдир): цветовая маркировка picker'ов через fit-bias.
# _picker_anchor — последний явно изменённый picker (genre/theme/console).
# От него красятся два других по комбинации с его выбором.
# "" до первого выбора игроком, тогда красим всё относительно жанра-default.
var _picker_anchor: String = ""
var _picker_hint_label: Label  # словесная строка под picker'ами
var _ip_choice_button: OptionButton
var _ip_status_label: Label
# Проход 6 / Этап 3c: объяснение «почему жанр залочен» под picker'ом жанра.
# Виден только при выборе «Сиквел», скрыт при «Новый IP».
var _genre_lock_label: Label
var _focus_sliders: Dictionary = {}      # stage -> HSlider (4 STAGES — backend-state)
var _focus_value_labels: Dictionary = {} # stage -> Label
# P9 Задача 2: preset-кнопки фокуса (3 пресета) + collapsible «свой выбор».
# Содержит сами слайдеры — раскрывается по toggle.
var _focus_preset_buttons: Dictionary = {} # preset_id -> PanelContainer
var _focus_preset_active: String = "balanced"  # текущий активный пресет; "" = свой выбор
var _focus_custom_wrap: VBoxContainer    # обёртка-vbox со слайдерами и микро-подсказкой
var _focus_custom_toggle_btn: Button     # «⌃ свой выбор ▾» / «▴ скрыть»
var _focus_custom_visible: bool = false
var _focus_preset_internal_change: bool = false  # guard от deselect при programmatic-изменении слайдеров
# Pass 27 / Section 3 — era-aware focus UI.
# Заря показывает 3 слайдера (Геймплей/Графика/Звук), 16-bit+ — 5 (+Сюжет/Мир).
# Сам STAGES const в project.gd НЕ трогаем (это балансовое ядро). Здесь живёт
# только маппинг UI slot → один или несколько настоящих stages + shadow-weights.
#   - Заря: "Геймплей" → design+code (50/50), "Графика" → art, "Звук" → sound.
#   - 16-bit+: добавляются "Сюжет" → shadow boost ×(1 + 0.3*emphasis) к design,
#     "Мир" → shadow boost ×(1 + 0.3*emphasis) к art. Сами по себе они не дают
#     новых STAGES — это лёгкий байас, нормируется как часть пресета.
# Хранится отдельно от _focus_sliders (там HSlider'ы для 4 STAGES), чтобы старый
# код _collect_focus_weights мог продолжать читать backend-state.
var _focus_era_root: VBoxContainer        # обёртка era-aware focus-секции (rebuild при смене эпохи)
var _focus_era_current: String = ""       # последняя отрисованная эпоха
var _focus_ui_sliders: Dictionary = {}    # slot_id -> HSlider (видимые игроку)
var _focus_ui_value_labels: Dictionary = {} # slot_id -> Label
var _focus_ui_internal_change: bool = false  # guard при programmatic-set
var _focus_meta_story_emphasis: float = 0.0  # 0..1 — UI-shadow вес «Сюжет», влияет на design
var _focus_meta_world_emphasis: float = 0.0  # 0..1 — UI-shadow вес «Мир», влияет на art
# Pass 27 / Section «Вехи и наследие» — HUD Legacy Shelf.
# Кнопка в HUD, открывает modal-letter с летописью студии. Данные читаются
# из LegacyManager (Agent-3 владеет автолоадом). До его готовности — defensive
# fallback на «Здесь будут твои хиты».
var _hud_legacy_btn: Button
# Проход 4 / Этап 2: LineEdit для названия игры. Заполнен автогеном как placeholder.
var _title_input: LineEdit
var _start_button: Button
# Проход 2 / Этап 5 (Артдир): обёртка hire-section (title + scroll) — для
# visibility-toggle через tutorial_hiring_open. Скрывается в Tier 0.
var _hire_section_wrap: VBoxContainer
# Pass 26 / Section 6: тёплый заголовок и динамический счётчик кандидатов.
var _hire_title_label: Label
var _hire_count_label: Label
var _hire_list: VBoxContainer
# P20-A3: стопка-карточек HiringPile поверх flat-списка. Параллельная тактика.
var _hiring_pile: Control  # HiringPile instance (preloaded script)
var _stage_grid: GridContainer
var _stage_bars: Dictionary = {}             # stage -> ProgressBar
var _stage_quality_overlays: Dictionary = {} # stage -> ColorRect (thin quality overlay)
var _stage_bar_wraps: Dictionary = {}        # stage -> Control wrap (для tooltip + ширина overlay)
var _project_info_label: Label
# Проход 2 / Этап 3 (Артдир): фокус отдельной строкой — «Фокус: Сбалансированно»
# вместо «Фокус: Дизайн=0.25, Код=0.25, ...» в _project_info_label.
var _project_focus_label: Label
# Проход 10 / Этап 1: live-focus block в _dev_panel_card. 4 слайдера + value-label'ы,
# которые крутятся прямо в project_modal по ходу разработки. Drag → Project.set_focus
# → DevelopmentSim ловит свежие веса на следующем tick. Виден только когда есть
# current_project (управляется через _refresh_live_focus_sliders при показе модала
# и project_progressed). Отдельные имена («_live_*») чтобы не путать со setup-drawer'ом
# (там _focus_sliders/_focus_value_labels — UI старта проекта).
var _live_focus_block: VBoxContainer
var _live_focus_sliders: Dictionary = {}      # stage -> HSlider
var _live_focus_value_labels: Dictionary = {} # stage -> Label
# Guard: programmatic-обновление слайдеров (после set_focus pro-rata) не должно
# триггерить рекурсивный set_focus на «других» стадиях. true во время
# _sync_live_focus_sliders_from_project — все value_changed игнорируются как
# user-input.
var _live_focus_internal_change: bool = false
# Проход 4 / Этап 3 (прозрачность): блок «Что влияет на результат» в project_modal.
# 3 строки — фокус ↔ жанр / навыки команды / тренд платформы. Без сырых чисел.
# Обновляется в _refresh_project_factors при показе модала и project_progressed.
# Проход 6 / Этап 2 (Внук): добавлен _factor_progress_label — 4-я строка «По ходу
# разработки» с динамической пометкой какая стадия тащит, какая буксует. Меняется
# каждый tick (player чувствует «дыхание проекта», не только «фокус — на старте»).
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
# Pass 26 / Section 6: видимая глубина прокачки — лестница точек к потолку эпохи.
var _tech_steps_row: HBoxContainer
var _tech_subtitle_label: Label
var _unlocks_list: VBoxContainer
var _training_list: VBoxContainer
var _events_panel: VBoxContainer
var _events_panel_card: PanelContainer
var _events_list: VBoxContainer
# Проход 2 / Этап 2 (Артдир): empty-state ленты — caption «Сейчас всё спокойно»
# над пустым _events_list. Заменяет fallback Label «(нет ожидающих решений)»
# из Этапа 1, чтобы тишина была «сообщением» (GDT-стиль).
var _events_caption_label: Label
var _relationships_label: Label
var _marketing_button: Button
var _marketing_status_label: Label
# Проход 5 / Этап 1: контейнеры для маркетинга и разблокировок в drawer «Студия».
# В Tier 0 показывают заглушку «откроется после первого релиза» вместо content.
var _studio_marketing_wrap: VBoxContainer  # обёртка: либо mk_row, либо заглушка
var _studio_unlocks_wrap: VBoxContainer    # обёртка: либо unlocks list, либо заглушка
var _endgame_panel: VBoxContainer
var _endgame_panel_card: PanelContainer
# P8 Задача 1 — переделанная endgame-card. Старые labels (status/goals) удалены,
# вместо них — pressure-pill, prestige-row, greed-row (условная), 5 goal-rows.
var _endgame_pressure_pill_segments: Array[ColorRect] = []  # 4 сегмента (1..4)
var _endgame_pressure_value_label: Label                    # «2 / 4» подпись
var _endgame_prestige_label: Label                          # число престижа
var _endgame_prestige_icon: ColorRect                       # цветная точка
var _endgame_prestige_row: HBoxContainer
var _endgame_greed_row: HBoxContainer                       # visible если greed >= 25
var _endgame_greed_icon: ColorRect
var _endgame_greed_label: Label
var _endgame_goal_rows: Array[Dictionary] = []              # [{row, checkbox, header, sub}, ...]
# Last drawn pressure — для анимации смены сегмента в pulse.
var _endgame_last_drawn_pressure: int = -1
# Onboarding-toast после dismiss EndgameAnnouncementModal — single-shot.
var _onboarding_endgame_shown: bool = false
var _prologue_panel: VBoxContainer
var _prologue_panel_card: PanelContainer
var _prologue_panel_wrap: CenterContainer  # P6 Задача 5: max-width clamp via CenterContainer
var _prologue_title_label: Label
var _prologue_prompt_label: Label
var _prologue_options_list: VBoxContainer
# P6: tween-state для пролога. _prologue_busy блокирует повторные клики
# во время ack-паузы и fade-переходов между сценами.
var _prologue_busy: bool = false
var _prologue_typewriter_tween: Tween
# P6-ревью P0-1: для skip нужно kill'нуть и tw_buttons (delayed fade-in кнопок),
# чтобы они появились мгновенно. Раньше tw_buttons была локальной — kill невозможен.
var _prologue_buttons_tween: Tween
var _prologue_in_summary: bool = false
# P8-S3: pause overlay — открывается по ESC когда нет других активных модалов.
var _pause_overlay: PauseOverlay = null
# Проход 14 / Поток B: StudioRoomV3 fullscreen overlay. Открывается через
# _open_studio_room_v3() — Sonnet-P15-B зовёт от HUD кнопки «🏢 Студия».
var _studio_room_v3_overlay: StudioRoomV3 = null
var _finale_panel: VBoxContainer
var _finale_panel_card: PanelContainer
var _finale_panel_wrap: CenterContainer    # P6 Задача 5 (попутный fix)
var _finale_title_label: Label
var _finale_prompt_label: Label
var _finale_options_list: VBoxContainer
var _finale_request_button: Button
# Era-bar (HUD): пилюля с цветной точкой + название эпохи.
var _era_bar: PanelContainer
var _era_dot: ColorRect
var _era_label: Label
# Новая карточка «КОМАНДА» — компакт-список сотрудников (P1, правая колонка).
var _team_panel: VBoxContainer
var _team_panel_card: PanelContainer
var _team_list: VBoxContainer  # VBoxContainer внутри ScrollContainer'а
# Каркас P1: трёхколоночный лайаут + HUD-бар + speed-bar + drawer журнала.
var _main_frame: HBoxContainer        # выключается целиком в эксклюзивных режимах
var _hud_bar: PanelContainer
var _hud_money_label: Label
var _hud_time_label: Label
var _hud_rep_label: Label
var _hud_hype_label: Label
var _hud_fan_label: Label
var _hud_warning_label: Label         # скрывается, когда пусто
var _hud_warning_chip: PanelContainer # обёртка warning — скрываем целиком когда пусто
var _hud_endgame_label: Label         # скрывается вне эндгейма
var _hud_endgame_chip: PanelContainer # обёртка endgame — скрываем целиком вне эндгейма
# P6: greed-chip — скрыт пока greed_score == 0; точка цвета по диапазону.
# Между endgame chip и spacer'ом в HUD. Pulse + warning-toast только при
# пересечении порогов 25 и 50 (флаги ниже).
var _hud_greed_chip: PanelContainer
var _hud_greed_dot: ColorRect
var _hud_greed_label: Label
var _greed_warned_25: bool = false
var _greed_warned_50: bool = false
# P4: Runway chip — отдельный chip между Money и Time, скрыт когда runway > 4.
var _hud_runway_label: Label
var _hud_runway_chip: PanelContainer
var _hud_runway_dot: ColorRect        # цветная точка слева
# Toast пороги: дебаунс «прошёл порог X» — N недель.
var _last_runway_threshold_crossed: int = 99      # последний triggered threshold
var _last_runway_toast_week: int = -999
# P4: budget card (БЮДЖЕТ) — отдельная карточка в левой колонке, под СТАРТ ПРОЕКТА.
var _budget_panel: VBoxContainer
var _budget_panel_card: PanelContainer
var _budget_payroll_label: Label
var _budget_cash_label: Label
var _budget_forecast_label: Label
var _budget_revenue_label: Label  # P9 Задача 5a: «Ожидаемый доход ~$ low – high»
var _budget_start_cost_label: Label
var _budget_status_label: Label
var _budget_hint_label: Label
# Debounce пересчёта прогноза при ползунках — 200ms.
# P10-C4: `_budget_dirty` удалён — set без read, debounce обеспечивает timer.
var _budget_refresh_timer: Timer
# P4: money chip state — для restore base stylebox + остановки breathing.
var _money_chip_state: String = "normal"  # "normal" / "low_runway" / "zero"
var _money_chip_breathing_tween: Tween    # бесконечный slow breathing при zero
# P20-B3: crisis pulse tween (modulate.r мигалка при money<0 или runway<4).
var _money_chip_crisis_tween: Tween
var _money_chip_in_crisis: bool = false
# P9 Этап 4 — UX-вылизывание: tween'ы для плавного fade-in/out drawer'ов (0.22с EASE_OUT).
var _setup_drawer_tween: Tween
var _team_drawer_tween: Tween
var _upgrades_drawer_tween: Tween
var _log_drawer_tween: Tween
var _shelf_modal_tween: Tween
# Проход 2 / Этап 2 — _speed_bar удалена. Speed-control живёт в HUD-cluster.
var _speed_buttons: Array[Button] = []
var _speed_status_label: Label
var _speed_hint_label: Label          # под тосты P2
# Проход 2 / Этап 1 (Артдир): подпись словом текущей скорости в speed-cluster.
var _speed_caption_label: Label
var _right_column_scroll: ScrollContainer
var _right_column_vbox: VBoxContainer
var _center_column: VBoxContainer
# Проход 2 / Этап 2: невидимый Container держит cards (ПРОЕКТ, СТАРТ, БЮДЖЕТ),
# которые в Этапе 1 жили в _left_column_vbox. Теперь они вызываются из drawer'ов
# / popup'ов / project-modal'ов — но _flash_card / morale-update / refresh-функции
# должны находить их в дереве. _hidden_storage решает обе задачи.
var _hidden_storage: Control
var _studio_caption_label: Label      # «Студия · неделя N · YYYY г.» под комнатой
var _log_drawer: PanelContainer       # выдвижная панель журнала
var _log_drawer_visible: bool = false
# Проход 2 / Этап 2: drawer'ы (Артдир правило 3). Каждый — left- или right-anchored,
# visible=false по умолчанию, переключается через HUD-кнопку.
var _setup_drawer: PanelContainer
var _setup_drawer_visible: bool = false
var _team_drawer: PanelContainer           # Проход 5 / Этап 1: drawer «Команда»
var _team_drawer_visible: bool = false
var _upgrades_drawer: PanelContainer
var _upgrades_drawer_visible: bool = false
# Проход 2 / Этап 2: budget-popup (Артдир правило 4) — открывается кликом по
# HUD-chip'у бюджета. Кликабельный chip + popup-window-like Control.
var _budget_chip: Button
var _budget_chip_label: Label
var _budget_popup: PanelContainer
var _budget_popup_visible: bool = false
# Проход 5 / Этап 1: три HUD-кнопки сущностей вместо двух загадок-иконок.
var _hud_new_project_btn: Button   # «📋 Новый проект» — только старт проекта
var _hud_team_btn: Button          # «👥 Команда» — штат + найм
var _hud_upgrades_btn: Button      # «🏢 Студия» — tech/маркетинг/разблокировки
# _hud_release_btn удалена (Проход 5 / Этап 2): кнопка «Выпустить игру» перенесена
# исключительно в project_modal — один путь к релизу.
var _hud_log_btn: Button           # «📜 журнал»
# P15-B: кнопка «📰 Пресса» — открывает Press Room экран.
var _hud_press_btn: Button
# P17-B: кнопка «Индустрия» — открывает Games Browser (каталог всех игр).
var _hud_industry_btn: Button
# Проход 18 / A: кнопка «Hardware Lab» — открывает конструктор консолей (Tier 5).
# Скрыта пока tier5_unlocked = false.
var _hud_hardware_btn: Button
# Проход 2 / Этап 2: project-modal (Артдир правило 8) — открывается кликом по плакату.
var _project_modal: Control
var _project_modal_visible: bool = false
# Проход 5 / Этап 4: модал «Все выпущенные игры» — клик по миниатюре полки.
# Inline Control по паттерну project_modal (scrim + card).
var _shelf_modal: Control
var _shelf_modal_visible: bool = false
# Проход 4 / Этап 1: auto-pop project_modal когда проект достиг 100%.
# Сбрасывается на _on_project_started — single-shot per project. Без флага
# модал бы поднимался каждый tick после готовности.
var _project_finished_modal_shown: bool = false
var _root_vbox: VBoxContainer         # видимость гасится в эксклюзивных режимах
# P2: видимая обратная связь — переменные слоёв.
var _toast_stack: VBoxContainer       # overlay-контейнер top-center для toast'ов (Слой 2)
var _toasts: Array[PanelContainer] = []  # активные toast'ы (FIFO, до TOAST_MAX_STACK)
var _last_toast_text: String = ""     # для debounce 0.5с одинаковых toast'ов
var _last_toast_time_ms: int = 0      # timestamp последнего toast'а (debounce)
var _last_bubble_warning_time_ms: int = -10000  # debounce 5с warning'а пузыря
var _hud_money_chip: PanelContainer   # обёртки chip'ов — для pulse
var _hud_rep_chip: PanelContainer
var _hud_hype_chip: PanelContainer
var _hud_fan_chip: PanelContainer
var _team_morale_chips: Dictionary = {}  # emp_id -> PanelContainer (morale chip в строке)
# P10-C1: declared-but-unused `_hud_overlay` удалён. Floating delta использует
# `_hud_bar` как parent (`_pulse_chip`), не `_hud_overlay`. Поле было мёртвым.
# Журнальный badge непрочитанного.
var _log_button: Button               # кнопка журнала — для wobble + badge
var _log_button_wrap: HBoxContainer   # обёртка под badge сбоку
var _log_badge: Label                 # цифра непрочитанных
var _log_unread_count: int = 0
var _log_wobble_timer: Timer
# Кэш для chip pulse — paper-2 (или ChipHUD bg) дефолт цвет.
const CHIP_BASE_BG_COLOR: Color = Color("#FFF5E1")  # = Colors.PAPER_2; зеркало для tween reset
# Toast константы.
const TOAST_MAX_STACK: int = 3
const TOAST_DWELL_INFO: float = 3.0
const TOAST_DWELL_SUCCESS: float = 3.0
const TOAST_DWELL_WARNING: float = 4.5
const TOAST_DEBOUNCE_S: float = 0.5
const BUBBLE_WARNING_DEBOUNCE_S: float = 5.0
# Pulse параметры.
const PULSE_SCALE_PEAK: float = 1.08
const FLOATING_DELTA_RISE: float = 60.0
const FLOATING_DELTA_LIFETIME: float = 0.8
# Старые контейнеры списков найма / тренировок / unlocks / событий теперь живут
# внутри ScrollContainer'ов (P1 §«ScrollContainer policy»). Сами VBoxContainer'ы
# (_hire_list, _training_list, _unlocks_list, _events_list) — не меняются,
# меняется только их родитель.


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
	# Проход 21 / A1 — концовка выбрана: загружаем сцену концовки из scenes/finale/endings/.
	if GameState.has_signal("finale_ending_chosen"):
		GameState.finale_ending_chosen.connect(_p21_on_finale_ending_chosen)
	# Включаем _process для idle accumulator финала (Слой TRANQUILITY ending).
	set_process(true)
	# P6: greed-chip обновляется реактивно из MoralityTracker.record.
	GameState.greed_changed.connect(_on_greed_changed)
	# P16-D: эпохальный glitch — подключаем EraGlitchEffect к сигналу релиза.
	_init_era_glitch_effect()
	# P20-A2 / Слой 2: slide-in уведомление при релизе конкурента.
	if CompetitorReleasesJournal != null and CompetitorReleasesJournal.has_signal("competitor_released"):
		CompetitorReleasesJournal.competitor_released.connect(_p20a2_on_competitor_released)
	# P20-A5: полноэкранный газетный разворот топ-3 рецензий.
	GameState.fullscreen_review_requested.connect(_on_fullscreen_review_requested)
	# P20-A6: экран выбора дистрибуции после релиза.
	GameState.post_release_choice_required.connect(_on_post_release_choice_required)
	TimeManager.tick.connect(_on_week_tick)
	# Pass 27 / Section 3: пересобирать era-aware focus UI при смене года —
	# era_bump может произойти в фоне, пока setup-drawer закрыт. Если он открыт
	# в момент перехода — игрок увидит 3↔5 ползунков без перезахода.
	if TimeManager.has_signal("year_changed"):
		TimeManager.year_changed.connect(_on_year_changed_for_focus)
	# P20-A3: регистрируем себя в группе «hiring_modals» чтобы HiringDropZone
	# мог уведомить об успешном DnD-найме через call_group.
	add_to_group("hiring_modals")

	_start_button.pressed.connect(_on_start_pressed)
	_release_button.pressed.connect(_on_release_pressed)
	# P5 Задача 3: подключаем speed-control кнопки.
	for i in _speed_buttons.size():
		var btn: Button = _speed_buttons[i]
		btn.pressed.connect(_on_speed_pressed.bind(i))
	# Стартовое состояние — pause (idx 0).
	TimeManager.set_speed(SPEED_VALUES[_saved_speed_idx])
	_refresh_speed_buttons_state()

	_rebuild_hire_list()
	_rebuild_upgrades()
	_rebuild_events_panel()
	_rebuild_team_panel()
	_refresh_modes()
	_update_status()
	# P2: инициализация трекинга money и team-кэша для delta-вычислений.
	_last_money = GameState.money
	_last_team_ids.clear()
	for emp in GameState.team:
		_last_team_ids.append(emp.id)
	_update_studio_caption()
	_log("Старт. Команда: %s. Недельный payroll: %.0f$" % [_team_names(), TeamManager.weekly_payroll(GameState.team)])
	# P20-A2 / Слой 4 — hover/click feedback на всех Button в дереве (HUD + панели).
	# call_deferred — даём layout закончиться, чтобы pivot_offset считался от
	# финального size. Idempotent — повторный вызов skip'ит уже привязанные.
	call_deferred("_p20a2_attach_button_animators")


# P20-A2 / Слой 4 helper. Прикрепляет ButtonAnimator ко всем Button в дереве.
func _p20a2_attach_button_animators() -> void:
	ButtonAnimator.attach_to_buttons_in(self, true)


# Эксклюзивные панели «ПРОЛОГ» / «ФИНАЛ» — пока in_progress, основная игра скрыта.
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
	# Гасим весь основной каркас (HUD / колонки / speed-bar) — пролог это сцена.
	_root_vbox.visible = false
	_finale_panel_wrap.visible = false
	_log_drawer.visible = false
	# Проход 2 / Этап 1 (Антон F5 фидбек): время идёт пока игрок читает пролог —
	# на фоне капает payroll, неделя тает, может прилететь КРИЗИС. Жёстко.
	# Паузим время через modal-pause counter (тот же механизм что у event_modal).
	# Pop'нется в `_finalize_prologue_to_main` / `_on_dev_skip_to_main_ui`.
	if not _prologue_pause_pushed:
		TimeManager.push_modal_pause()
		_prologue_pause_pushed = true
	# P6: гарантируем чистый state при входе в пролог (флаги от прошлой партии).
	_prologue_busy = false
	_prologue_in_summary = false
	# P6: greed-chip warn-флаги — сбрасываем на старте партии. Иначе после
	# restart'а партия с пройденным порогом 50 не дёрнет повторный warning-toast.
	_greed_warned_25 = false
	_greed_warned_50 = false
	# Greed-chip уже скрыт через visible=false, но gut-check при reset.
	if _hud_greed_chip != null:
		_hud_greed_chip.visible = false
	_prologue_panel_wrap.visible = true
	# P6-ревью P1-3 sequel: после прошлой партии card.modulate.a = 0 (был выфейжен в
	# _on_prologue_summary_close_pressed). Возвращаем 1 чтобы новая партия видела card.
	_prologue_panel_card.modulate.a = 1.0
	# P6-ревью P0-3 sequel: если после прошлой партии _show_prologue_summary обнулил
	# три member-refs (title/prompt/options_list) — пересоздаём их сейчас. Без этого
	# _rebuild_prologue_options упадёт на null.text = ...
	if _prologue_title_label == null or _prologue_prompt_label == null or _prologue_options_list == null:
		_recreate_prologue_panel_children()
	# Проход 2 / Этап 5 (Артдир): splash «ЭТО ПРОЛОГ» — отдельная paper-card перед
	# первой сценой. Закрывает P6 ревью P0-2 («игрок не понимает что сидит в прологе»).
	# Single-shot за СЕССИЮ (не за партию): локальный флаг `_prologue_splash_shown`.
	# Skip-prologue dev flag — splash пропускается (он сам по себе скип, обработка в
	# _on_dev_skip_to_main_ui).
	if not _prologue_splash_shown:
		_show_prologue_splash()
		return
	_animate_prologue_scene(false)


# Проход 2 / Этап 5 (Артдир): splash «ЭТО ПРОЛОГ» — одна paper-card с заголовком
# + body + кнопкой «Начать →». При клике — card удаляется, _prologue_splash_shown
# выставляется true, далее обычный поток _animate_prologue_scene.
func _show_prologue_splash() -> void:
	# Скрываем основной prologue-card и показываем splash в той же обёртке-CenterContainer.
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
	# Кнопка «Начать» в центре снизу.
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(btn_row)
	var begin_btn := Button.new()
	begin_btn.text = "Начать →"
	begin_btn.theme_type_variation = "h3"
	begin_btn.focus_mode = Control.FOCUS_NONE
	begin_btn.pressed.connect(_on_prologue_splash_begin.bind(splash))
	btn_row.add_child(begin_btn)
	# Fade-in splash (был alpha=1 по умолчанию, но делаем эффектно).
	splash.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(splash, "modulate:a", 1.0, Spacing.MOTION_SLOW)


func _on_prologue_splash_begin(splash: PanelContainer) -> void:
	_prologue_splash_shown = true
	# Фейдим splash и показываем основной prologue-card.
	var tw: Tween = create_tween()
	tw.tween_property(splash, "modulate:a", 0.0, Spacing.MOTION_BASE)
	tw.tween_callback(func():
		if is_instance_valid(splash):
			splash.queue_free()
		_prologue_panel_card.visible = true
		_animate_prologue_scene(false))


# P6-ревью P0-3 sequel: пересоздаёт три член-Label/VBox внутри _prologue_panel
# после того как _show_prologue_summary очистил panel и обнулил refs. Также чистит
# panel от summary-children (recap/divider/start_btn), которые могли остаться.
func _recreate_prologue_panel_children() -> void:
	# Чистим panel от summary-content (recap/divider/etc.) — он был добавлен через
	# _show_prologue_summary и больше не нужен.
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
	# P8 Задача 2 — финал как театр. Темы переключаются мгновенно, bg-rect
	# tween от текущего (PAPER в основной игре) к FIN_BG/FIN_NEG_BG за 1.2с.
	# Card-stylebox уже в финал-палитре через theme; bg плавно смыкается с card.
	var branch: String = GameState.finale_branch
	theme = UIThemeBuilder.build_finale(branch)
	var target_bg: Color = Colors.FIN_NEG_BG if branch == "negative" else Colors.FIN_BG
	# Bg-tween — «занавес поднимается». 1.2с — Spacing.MOTION_ERA, special-case.
	var tw_bg: Tween = create_tween()
	tw_bg.tween_property(_bg_rect, "color", target_bg, Spacing.MOTION_ERA).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	_root_vbox.visible = false
	_prologue_panel_wrap.visible = false
	_log_drawer.visible = false
	_finale_panel_wrap.visible = true
	# Сама card финала fade-in после bg-tween — но не блокирующе.
	# Sequenced reveal на level 0 (stats screen) — внутри _render_finale_level_0.
	_finale_panel_card.modulate.a = 0.0
	var tw_card: Tween = create_tween()
	tw_card.tween_interval(Spacing.MOTION_BASE)  # стартуем после bg начала движения
	tw_card.tween_property(_finale_panel_card, "modulate:a", 1.0, Spacing.MOTION_SLOW)
	_rebuild_finale_options()


# P6: оставлено для совместимости — старый «мгновенный rebuild» теперь зовётся
# из _animate_prologue_scene (после fade-out), но без визуальных анимаций.
# Реализует только swap содержимого (title/prompt/options) — анимации поверх.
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
		# P6-ревью P1-2: focus_mode=NONE — после трансформации в ack-карточку
		# disabled Button оставлял focus_rect-индикатор, ломая paper-эстетику.
		btn.focus_mode = Control.FOCUS_NONE
		btn.text = String(opt.get("label", opt.get("key", "?")))
		btn.pressed.connect(_on_prologue_choice_pressed.bind(btn, String(opt.get("key", ""))))
		_prologue_options_list.add_child(btn)


# P6 Задача 3: атмосферный темп. Показывает текущую сцену с typewriter'ом prompt'а
# и delayed-appearance кнопок. Если `with_fade=true` — content уезжает в alpha=0
# в начале и плавно проявляется (fade-in transition между сценами). Если false —
# мгновенный показ (старт пролога, после _show_prologue_mode).
#
# Структура времени:
#   0.00s        — content visible (modulate.a=1), prompt visible_chars=0
#   0..t_text    — typewriter 0 → length × 0.035s/char
#   t_text+0.40s — кнопки fade-in (modulate.a 0→1)
# Где t_text зависит от длины prompt'а.
func _animate_prologue_scene(with_fade: bool) -> void:
	var scene: Dictionary = PrologueManager.current_scene()
	if scene.is_empty():
		return
	# Killим прежний typewriter, если был.
	if _prologue_typewriter_tween != null and _prologue_typewriter_tween.is_valid():
		_prologue_typewriter_tween.kill()
	_prologue_typewriter_tween = null
	# P6-ревью P0-1: и прежний buttons tween — иначе при rapid скипе/перезапуске
	# старый delayed-callback мог enable'нуть кнопки уже после нового rebuild'а.
	if _prologue_buttons_tween != null and _prologue_buttons_tween.is_valid():
		_prologue_buttons_tween.kill()
	_prologue_buttons_tween = null
	# Сначала ставим содержимое (используем старый rebuild — он чистый и проверенный).
	_rebuild_prologue_options()
	# При with_fade panel.modulate.a уже выставлен в 0 caller'ом (см. _on_prologue_scene_progressed).
	# Иначе — гарантируем что panel виден сразу (старт пролога из _show_prologue_mode).
	if not with_fade:
		_prologue_panel.modulate.a = 1.0
	# Prompt — visible_characters=0 на старте; tween типографики.
	var prompt_text: String = _prologue_prompt_label.text
	_prologue_prompt_label.visible_characters = 0
	# Кнопки появятся через delay — стартуем со скрытым modulate.a = 0.
	_prologue_options_list.modulate.a = 0.0
	# Дизейблим кнопки пока typewriter не закончен — нельзя кликнуть невидимое.
	for child in _prologue_options_list.get_children():
		if child is Button:
			(child as Button).disabled = true
	# Typewriter: linear, ~35ms/char. Минимум 0.5с для очень коротких текстов.
	var char_count: int = prompt_text.length()
	var typewriter_duration: float = max(0.5, float(char_count) * 0.035)
	_prologue_typewriter_tween = create_tween()
	_prologue_typewriter_tween.tween_property(_prologue_prompt_label, "visible_characters", char_count, typewriter_duration).set_trans(Tween.TRANS_LINEAR)
	# После typewriter — задержка 0.4с, потом fade-in кнопок (+ enable).
	# P6-ревью P0-1: сохраняем в member-переменную для kill при skip.
	_prologue_buttons_tween = create_tween()
	_prologue_buttons_tween.tween_interval(typewriter_duration + 0.4)
	_prologue_buttons_tween.tween_callback(_enable_prologue_buttons)
	_prologue_buttons_tween.tween_property(_prologue_options_list, "modulate:a", 1.0, Spacing.MOTION_BASE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)


# Включает кнопки выбора (после конца typewriter + 0.4с задержки).
# Отдельной функцией, чтобы tween_callback мог её вызвать без замыкания.
func _enable_prologue_buttons() -> void:
	if _prologue_options_list == null:
		return
	for child in _prologue_options_list.get_children():
		if child is Button:
			(child as Button).disabled = false


# P6-ревью P0-1: skip-typewriter — ESC или клик ЛКМ во время typewriter.
# Допускается ТОЛЬКО когда:
#   - мы в prologue mode (panel_wrap.visible) и НЕ в summary,
#   - typewriter tween всё ещё активен (is_valid).
# После skip — content мгновенно показан полностью, buttons enabled.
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
	# Kill typewriter — иначе он продолжит инкрементить visible_characters до целевого.
	_prologue_typewriter_tween.kill()
	_prologue_typewriter_tween = null
	# Мгновенно — полный текст.
	if _prologue_prompt_label != null:
		_prologue_prompt_label.visible_characters = _prologue_prompt_label.text.length()
	# Kill buttons tween (delayed fade-in + enable callback) — заменяем мгновенным.
	if _prologue_buttons_tween != null and _prologue_buttons_tween.is_valid():
		_prologue_buttons_tween.kill()
	_prologue_buttons_tween = null
	if _prologue_options_list != null:
		_prologue_options_list.modulate.a = 1.0
		_enable_prologue_buttons()


func _process(delta: float) -> void:
	# Проход 21 / A1 — idle accumulator финала. Только когда финал активен;
	# обычная игра процессор не тратит. Сброс — в _unhandled_input ниже при
	# любом действии игрока.
	if FinaleManager.is_finale_active():
		GameState.finale_idle_seconds += delta


func _unhandled_input(event: InputEvent) -> void:
	# Проход 21 / A1 — сброс idle accumulator финала при любом действии игрока.
	# Используется FinaleManager.choose_ending для скрытой концовки TRANQUILITY
	# (триггер — 30 минут idle в финале). Любой keypress / mouse_button / touch
	# обнуляет накопленное время.
	if FinaleManager.is_finale_active():
		if event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch:
			GameState.finale_idle_seconds = 0.0

	# Проход 4 / Этап 1: правило ESC для project_modal. ESC закрывает project_modal
	# если он видим. Project_modal — Control inline в phase_0_ui (не отдельный
	# класс), поэтому ESC ловим на уровне корневого UI. ModalBase-наследники
	# (employee/event/release/endgame/finale) сами обрабатывают ESC через свой
	# _unhandled_input — событие до сюда не доходит когда они активны.
	if event is InputEventKey and event.pressed and not event.echo:
		var key: InputEventKey = event
		if key.keycode == KEY_ESCAPE and _project_modal_visible:
			_close_project_modal()
			get_viewport().set_input_as_handled()
			return
		# Проход 5 / Этап 4: ESC закрывает shelf_modal.
		if key.keycode == KEY_ESCAPE and _shelf_modal_visible:
			_close_shelf_modal()
			get_viewport().set_input_as_handled()
			return
		# P9 Этап 4: ESC закрывает открытый drawer (любой один за раз).
		if key.keycode == KEY_ESCAPE and (_setup_drawer_visible or _team_drawer_visible or _upgrades_drawer_visible):
			if _setup_drawer_visible:
				_on_setup_drawer_toggle()
			elif _team_drawer_visible:
				_on_team_drawer_toggle()
			elif _upgrades_drawer_visible:
				_on_upgrades_drawer_toggle()
			get_viewport().set_input_as_handled()
			return
		# P8-S3: ESC открывает pause-overlay когда нет других модалов и
		# игра уже запущена (пролог завершён). Если overlay уже открыт —
		# PauseOverlay.handle_escape сам его закроет; до нас не дойдёт.
		if key.keycode == KEY_ESCAPE and GameState.prologue_state == "completed":
			if _pause_overlay == null and not TimeManager.is_paused_by_modal():
				_open_pause_overlay()
				get_viewport().set_input_as_handled()
				return
	# Skip typewriter on ESC/Space/Enter or LMB-click. Только в prologue + typewriter активен.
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


# P6-ревью P0-1: click по panel-card во время typewriter — skip. Disabled-buttons
# consume'ят клик и до _unhandled_input он не доходит; gui_input на самой card
# срабатывает раньше (event-propagation Godot 4: gui_input от target вверх к
# parent'ам, потом _unhandled_input на корневом Control).
# P8-S3: создаём и показываем pause-overlay.
func _open_pause_overlay() -> void:
	if _pause_overlay != null:
		return
	TimeManager.push_modal_pause()
	_pause_overlay = PauseOverlay.new()
	add_child(_pause_overlay)
	_pause_overlay.appear()
	# «В главное меню» — перезапускаем через перезагрузку сцены (main.gd делает меню).
	_pause_overlay.to_main_menu.connect(_on_pause_to_main_menu)
	_pause_overlay.tree_exited.connect(_on_pause_overlay_closed)


func _on_pause_overlay_closed() -> void:
	_pause_overlay = null


func _on_pause_to_main_menu() -> void:
	# Перезагружаем главную сцену — main.gd снова запустит _start_main_menu().
	get_tree().reload_current_scene()


# Проход 14 / Поток B: открыть StudioRoomV3 fullscreen overlay.
# Вызывается из HUD кнопки «🏢 Студия» (Sonnet-P15-B координирует).
# Idempotent: повторный вызов закроет overlay (toggle-семантика).
func _open_studio_room_v3() -> void:
	if _studio_room_v3_overlay != null and is_instance_valid(_studio_room_v3_overlay):
		# Toggle: уже открыт → закрыть.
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


func _rebuild_finale_options() -> void:
	var level: Dictionary = FinaleManager.current_level()
	if level.is_empty():
		return
	# P8 Задача 2 — layout зависит от finale_level.
	#   level 0 — stats screen «биография студии» (расширенный)
	#   level 1-2 — простой театральный (vertical-stacked options)
	#   level 3 — развязка (одна опция «Закрыть игру»)
	# Полностью пересоздаём содержимое _finale_panel под нужный layout.
	# Title и prompt label'ы из _build_layout УДАЛЯЮТСЯ (queue_free всего panel).
	for child in _finale_panel.get_children():
		child.queue_free()
	# refs на старые labels больше не валидны — пересоздаём.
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


# Общий helper — кнопка опции (vertical-stacked для финала).
# Серифный шрифт берётся из theme автоматически (build_finale).
func _make_finale_option_button(opt: Dictionary) -> Button:
	var btn := Button.new()
	btn.text = String(opt.get("label", opt.get("key", "?")))
	btn.theme_type_variation = "h3"
	btn.custom_minimum_size = Vector2(240, 0)
	btn.pressed.connect(_on_finale_choice_pressed.bind(String(opt.get("key", ""))))
	return btn


# Divider для финал-card. 1px FIN_BG_3 / FIN_NEG_BG_3 — авто-выбор по branch.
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


# Level 0 — stats screen «биография студии». P8 Задача 2.
#   КОНЕЦ (title display)
#   prompt-параграф из P7
#   ──────
#   СТУДИЯ В ЦИФРАХ — 6 строк биографии
#   ──────
#   ДОСТИЖЕНИЯ — 5 целей с ✓ / ·
#   ──────
#   outro prompt
#   [Выйти] [Остаться] (vertical stacked)
func _render_finale_level_0_stats(level: Dictionary) -> void:
	var branch: String = GameState.finale_branch
	# 1. Title.
	var title := Label.new()
	title.text = String(level.get("title", "Конец"))
	title.theme_type_variation = "h1"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(title)
	# 2. Prompt (P7 наполнил level_data).
	var prompt := Label.new()
	prompt.text = String(level.get("prompt", ""))
	prompt.theme_type_variation = "body"
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(prompt)
	# 3. Divider.
	_finale_panel.add_child(_make_finale_divider())
	# 4. «СТУДИЯ В ЦИФРАХ» — биография.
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
	# 6. «ДОСТИЖЕНИЯ» — 5 целей с ✓/·.
	var ach_header := Label.new()
	ach_header.text = "ДОСТИЖЕНИЯ"
	ach_header.theme_type_variation = "caps"
	ach_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(ach_header)
	var ach_rows: Array[Control] = []
	for goal_id in EndgameManager.GOAL_IDS:
		var ach_row: Control = _make_finale_achievement_row(goal_id, branch)
		ach_row.modulate.a = 0.0  # sequenced reveal ниже
		_finale_panel.add_child(ach_row)
		ach_rows.append(ach_row)
	# Greed line — итог морального счёта на финал.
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
	# Sequenced reveal — фейдим достижения по одному.
	# Negative ветка: stagger 0.5 (медленнее) + мигание у greed-line.
	# Default: 0.3 на row.
	_animate_finale_level_0_reveal(ach_rows, greed_lbl, branch)


# Sequenced reveal для level 0 stats screen.
# Default: 0.3с/row. Negative: 0.5с/row + greed_lbl мигает (0→1→0.7→1).
func _animate_finale_level_0_reveal(ach_rows: Array[Control], greed_lbl: Label, branch: String) -> void:
	var step: float = 0.5 if branch == "negative" else 0.3
	var start_offset: float = Spacing.MOTION_SLOW
	for i in ach_rows.size():
		var row: Control = ach_rows[i]
		var delay: float = start_offset + float(i) * step
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(row, "modulate:a", 1.0, Spacing.MOTION_BASE)
	# Greed-line — после последнего ach-row.
	var greed_delay: float = start_offset + float(ach_rows.size()) * step
	var tw_greed := create_tween()
	tw_greed.tween_interval(greed_delay)
	if branch == "negative":
		# Negative: мигание 0 → 1 → 0.7 → 1.
		tw_greed.tween_property(greed_lbl, "modulate:a", 1.0, Spacing.MOTION_BASE)
		tw_greed.tween_property(greed_lbl, "modulate:a", 0.7, Spacing.MOTION_BASE * 0.4)
		tw_greed.tween_property(greed_lbl, "modulate:a", 1.0, Spacing.MOTION_BASE * 0.4)
	else:
		tw_greed.tween_property(greed_lbl, "modulate:a", 1.0, Spacing.MOTION_BASE)


# Biography stats — Dictionary с 6 полями.
func _collect_studio_biography() -> Dictionary:
	var years_active: int = max(0, int((TimeManager.current_week - 1) / TimeManager.WEEKS_PER_YEAR))
	var releases: int = GameState.released_games.size()
	# Сотрудников «через» — текущая команда + employee_left записи.
	var ever_employed: int = GameState.team.size()
	for entry in GameState.event_log:
		if String(entry.get("type", "")) == "employee_left":
			ever_employed += 1
	# Лучший рейтинг.
	var best_rating: int = 0
	var total_revenue: float = 0.0
	for rg in GameState.released_games:
		if rg.rating > best_rating:
			best_rating = rg.rating
		total_revenue += rg.revenue
	# Главная франшиза — макс по weight + parts.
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
	var title := Label.new()
	title.text = String(level.get("title", "?"))
	title.theme_type_variation = "h2"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(title)
	# Spacer.
	var spacer1 := Control.new()
	spacer1.custom_minimum_size = Vector2(0, Spacing.SPACE_3)
	_finale_panel.add_child(spacer1)
	var prompt := Label.new()
	prompt.text = String(level.get("prompt", ""))
	prompt.theme_type_variation = "body"
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finale_panel.add_child(prompt)
	# Spacer перед опциями.
	var spacer2 := Control.new()
	spacer2.custom_minimum_size = Vector2(0, Spacing.SPACE_5)
	_finale_panel.add_child(spacer2)
	# Options — vertical stack.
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


# P6 Задача 1: ack-карточка вместо кнопки + пауза 1.6с до следующей сцены.
# Сигнатура обновлена — кнопка передаёт себя через bind. Без этого мы бы не
# знали, какую именно Button трансформировать в ack.
func _on_prologue_choice_pressed(btn: Button, option_key: String) -> void:
	# Guard: повторные клики во время ack-паузы или summary не должны влиять.
	if _prologue_busy or _prologue_in_summary:
		return
	if btn == null or not is_instance_valid(btn):
		return
	# Капчуруем scene_id ДО PrologueManager.choose — он инкрементит индекс.
	var scene: Dictionary = PrologueManager.current_scene()
	if scene.is_empty():
		return
	var scene_id: String = String(scene.get("id", ""))
	_prologue_busy = true
	# Дизейблим все кнопки сразу (нельзя выбрать второй вариант).
	for child in _prologue_options_list.get_children():
		if child is Button:
			(child as Button).disabled = true
	# Транформируем нажатую кнопку в ack-карточку, скрываем остальные.
	_transform_button_to_ack(btn, scene_id, option_key)
	# Через 1.6с — вызываем choose(). Эмиссия prologue_scene_progressed /
	# prologue_completed подключена к _on_prologue_scene_progressed /
	# _on_prologue_completed, они и сделают переход.
	get_tree().create_timer(1.6).timeout.connect(func():
		PrologueManager.choose(option_key))


# Двусторонняя анимация:
#  1) Другие кнопки — fade-out modulate.a 1→0 и схлопывание custom_minimum_size.y → 0.
#  2) Нажатая — fade-out содержимого (текста) → swap content на ack → fade-in.
# По спеке Артдира: «без queue_free, чтобы layout не прыгал» — используем
# fade modulate + custom_minimum_size=0 (Godot 4 при VBox `mouse_filter=IGNORE`
# не выкидывает invisible child из layout, поэтому занимает 0 высоты).
func _transform_button_to_ack(clicked_btn: Button, scene_id: String, option_key: String) -> void:
	# Шаг 1: схлопываем не-выбранные кнопки.
	for child in _prologue_options_list.get_children():
		if child == clicked_btn:
			continue
		if child is Button:
			var other_btn: Button = child as Button
			# Сохраняем текущую высоту → потом анимируем до 0.
			var initial_h: float = other_btn.size.y
			var tw_other: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			tw_other.tween_property(other_btn, "modulate:a", 0.0, Spacing.MOTION_BASE)
			tw_other.tween_property(other_btn, "custom_minimum_size:y", 0.0, Spacing.MOTION_BASE)
			# По завершении — hide, чтобы освободить мыши.
			tw_other.chain().tween_callback(func():
				if is_instance_valid(other_btn):
					other_btn.visible = false)
			# Сохраняем для отладки.
			other_btn.set_meta("p6_initial_h", initial_h)
	# Шаг 2: нажатую кнопку трансформируем в ack-карточку.
	# Тeкст fade-out → swap content (Label кнопки → VBox с ack) → fade-in.
	var ack_data: Dictionary = _prologue_ack_data(scene_id, option_key)
	# Фаза А — текст кнопки исчезает.
	var tw_fade_out: Tween = create_tween()
	tw_fade_out.tween_property(clicked_btn, "modulate:a", 0.0, Spacing.MOTION_BASE * 0.5)
	tw_fade_out.tween_callback(func():
		_swap_button_to_ack_content(clicked_btn, ack_data))
	# Фаза Б — карточка ack возвращается из alpha=0 в 1.
	tw_fade_out.tween_property(clicked_btn, "modulate:a", 1.0, Spacing.MOTION_BASE * 0.5)


# Меняет содержимое Button на ack-VBox + переключает её stylebox на «карточный».
# Button удобен тем, что у него ровно тот же layout-rect, нет глюка с пере-добавлением.
func _swap_button_to_ack_content(btn: Button, ack_data: Dictionary) -> void:
	if not is_instance_valid(btn):
		return
	# Очищаем текст кнопки — она перестаёт быть кнопкой визуально.
	btn.text = ""
	btn.disabled = true
	# Минимальная высота — чтобы ack не «схлопнулась» под content на первом кадре.
	# Реальная высота вырастет под VBox с echo+main+sub строк.
	btn.custom_minimum_size = Vector2(0, 72)
	# Прицепляем ack-карточный stylebox (paper-3/PRO_BG_3 bg + 2px border).
	var ack_sb: StyleBoxFlat = _make_prologue_ack_stylebox()
	btn.add_theme_stylebox_override("normal", ack_sb)
	btn.add_theme_stylebox_override("hover", ack_sb)
	btn.add_theme_stylebox_override("pressed", ack_sb)
	btn.add_theme_stylebox_override("disabled", ack_sb)
	btn.add_theme_stylebox_override("focus", ack_sb)
	# Добавляем VBox-content как child кнопки. У Button есть icon_alignment и
	# expand, но удобнее воткнуть отдельный Control. Используем MarginContainer
	# чтобы дать padding, и VBox внутри.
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
	# Эхо-заголовок.
	var echo_label := Label.new()
	echo_label.theme_type_variation = "small"
	echo_label.text = "ЭХО"
	echo_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(echo_label)
	# Главная строка (с иконкой-точкой).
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
	# Под-строка (если есть).
	var sub_text: String = String(ack_data.get("sub", ""))
	if sub_text != "":
		var sub_label := Label.new()
		sub_label.theme_type_variation = "small"
		sub_label.text = sub_text
		sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(sub_label)


# Stylebox для ack-карточки внутри Button (заменяет button stylebox).
# Параметры — как у paper-card в prologue-теме, но без shadow_size=0 (это уже
# inline в кнопке, не отдельный card).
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
	# Лёгкий sticker-shadow — карточка «лежит на странице».
	# P6-ревью P1-1: shadow_size возвращён к 2 (sticker-эстетика спеки Артдира).
	sb.shadow_color = Colors.PRO_BG
	sb.shadow_size = 2
	sb.shadow_offset = Spacing.SHADOW_OFFSET_SM
	sb.content_margin_left = Spacing.SPACE_4
	sb.content_margin_right = Spacing.SPACE_4
	sb.content_margin_top = Spacing.SPACE_3
	sb.content_margin_bottom = Spacing.SPACE_3
	return sb


# Жёсткая таблица 12 строк ack-карточек (Артдир P6 §Задача 1, таблица).
# Возвращает {main, sub, dot_color}. Если match не находит — fallback на
# нейтральный «выбор сделан» (защита от P7 если опции изменятся).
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


# Заголовок сцены для recap-сводки. Зеркалит prologue_manager._scene_data,
# но без обращения к private static. Если P7 переименует сцены — поправить тут.
func _prologue_scene_title(scene_id: String) -> String:
	match scene_id:
		"morning": return "Утро у Ловчего"
		"idea": return "Идея"
		"witness": return "Свидетель"
		"departure": return "Уход"
	return scene_id


func _on_finale_choice_pressed(option_key: String) -> void:
	# Запоминаем уровень ДО choose — он инкрементнётся.
	var level_before: int = GameState.finale_level
	if FinaleManager.choose(option_key):
		_refresh_modes()
		# P8 рекомендация Артдира: на level 3 «Закрыть игру» — реальный exit.
		# Headless-compat: тесты дёргают FinaleManager.choose напрямую, минуя UI.
		# Здесь — только UI-обработка.
		if level_before == FinaleManager.FINALE_LEVELS - 1 and option_key == "close":
			# Небольшая пауза чтобы _finale_completed signal обработался.
			get_tree().create_timer(0.4).timeout.connect(func():
				get_tree().quit())


# P6 Задача 3: fade-out + swap + fade-in между сценами.
# В этот момент _prologue_busy=true (был выставлен в _on_prologue_choice_pressed),
# ack-карточка уже стояла 1.6с, PrologueManager.choose() инкрементнул индекс.
# Текущий content (title/prompt/ack-кнопки) уезжает в alpha=0, потом swap, потом
# новая сцена fade-in + typewriter (через _animate_prologue_scene(true)).
func _on_prologue_scene_progressed(_scene: Dictionary) -> void:
	# Fade-out текущего содержимого panel'а (заголовок/prompt/options),
	# НЕ всей _prologue_panel_card — card-обёртка остаётся видимой.
	var tw_out: Tween = create_tween()
	tw_out.tween_property(_prologue_panel, "modulate:a", 0.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw_out.tween_callback(func():
		# Swap: новый content + reset modulate.a панели = 0 (visible_characters=0 уже внутри _animate_prologue_scene).
		_prologue_panel.modulate.a = 0.0
		_animate_prologue_scene(true))
	tw_out.tween_property(_prologue_panel, "modulate:a", 1.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw_out.tween_callback(func():
		_prologue_busy = false)  # снимаем guard когда новая сцена видима


# P6 Задача 2: вместо мгновенного `_refresh_modes()` показываем сцену-сводку
# (recap 4 выборов + greed-total + кнопка «Начать →»). Card-обёртка та же,
# меняется содержимое _prologue_panel.
func _on_prologue_completed(choices: Dictionary) -> void:
	_log("=== ПРОЛОГ ЗАВЕРШЁН ===")
	_log("Выборы: %s" % str(choices))
	# Fade-out текущей сцены (4-й ack-карточки), потом показ summary.
	_prologue_in_summary = true
	var tw_out: Tween = create_tween()
	tw_out.tween_property(_prologue_panel, "modulate:a", 0.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw_out.tween_callback(func():
		_prologue_panel.modulate.a = 0.0
		_show_prologue_summary(choices))
	tw_out.tween_property(_prologue_panel, "modulate:a", 1.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)


# Рендерит recap-сводку внутри _prologue_panel. Использует тот же контейнер.
# Структура:
#   ПРОЛОГ ЗАВЕРШЁН (caps)
#   Четыре решения позади. (body)
#   ──────
#   ● Утро у Ловчего      (recap-строка 1 — main ack)
#   ● Идея                (recap-строка 2)
#   ● Свидетель           (recap-строка 3)
#   ● Уход                (recap-строка 4)
#   ──────
#   Эхо в основную игру:
#     Жадность N / 50
#     Стартовая репутация: ... (если был departure choice ≠ argue)
#     Мораль команды: ... (если был idea choice ≠ silent)
#                                          [ Начать → ]
func _show_prologue_summary(choices: Dictionary) -> void:
	# Чистим panel.
	for child in _prologue_panel.get_children():
		child.queue_free()
	# P6-ревью P0-3: после queue_free всех children — три member-Label'а становятся
	# zombie references (title/prompt/options_list жили внутри panel'а). Обнуляем
	# refs — если в будущем кто-то попробует их прочесть, упадёт на чистый null-check,
	# а не на freed-pointer use-after-free.
	_prologue_title_label = null
	_prologue_prompt_label = null
	_prologue_options_list = null
	# Заголовок «ПРОЛОГ ЗАВЕРШЁН» (caps).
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
	# Recap 4 сцен.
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
	# Reputation line — если был выбор departure ≠ argue.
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
	# Morale line — если был выбор idea ≠ silent.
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
	# Close button — выровнен по правому-нижнему углу.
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


# Divider helper — горизонтальная линия PRO_INK_2 высотой 1px с padding.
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


# Один recap-row — точка + scene title + main ack-string.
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


# Кнопка «Начать →» — fade-out summary + tween _bg_rect.color PRO_BG → PAPER,
# потом _refresh_modes(). Длительность fade'а bg — 0.8с (занавес поднимается),
# по спеке Артдира.
func _on_prologue_summary_close_pressed() -> void:
	# Tween содержимого пролога — alpha 1→0 за MOTION_SLOW.
	var tw_content: Tween = create_tween()
	tw_content.tween_property(_prologue_panel, "modulate:a", 0.0, Spacing.MOTION_SLOW).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	# P6-ревью P1-3: card-обёртку фейдим синхронно с bg за 0.8с — иначе игрок
	# видит ~0.4с пустую card на полу-светлеющем фоне (bg-tween 0.8с > MOTION_SLOW).
	var tw_card: Tween = create_tween()
	tw_card.tween_property(_prologue_panel_card, "modulate:a", 0.0, 0.8).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	# Параллельно — bg фейдится из PRO_BG в PAPER за 0.8с (занавес).
	var tw_bg: Tween = create_tween()
	tw_bg.tween_property(_bg_rect, "color", Colors.PAPER, 0.8).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	# По завершении — refresh modes (переключение theme + main UI).
	tw_bg.tween_callback(_finalize_prologue_to_main)


# Проход 2 / Этап 1 — handler для GameState.dev_skip_to_main_ui сигнала
# (--skip-prologue dev flag). Минует recap-сцену + bg fade-tween,
# сразу финализирует в main UI.
func _on_dev_skip_to_main_ui() -> void:
	_prologue_in_summary = false
	_prologue_busy = false
	_bg_rect.color = Colors.PAPER
	# Проход 2 / Этап 5 (Артдир): skip-prologue это сам по себе скип — splash
	# тоже считается «показанным» (для повторного входа в prologue mode).
	_prologue_splash_shown = true
	# Проход 2 / Этап 1 (Артдир): после `--skip-prologue` стартуем со скоростью x0.5.
	# Игрок видит что время идёт сразу, без отдельного клика по ▶.
	_saved_speed_idx = 1
	TimeManager.set_speed(SPEED_VALUES[1])
	_refresh_speed_buttons_state()
	_finalize_prologue_to_main()


# Финализация после fade-summary'а. Здесь вызываем `_refresh_modes()` и
# показываем onboarding-toast (если ещё не показан). Логика взята из старого
# `_on_prologue_completed` без изменения.
func _finalize_prologue_to_main() -> void:
	_prologue_in_summary = false
	_prologue_busy = false
	# Проход 2 / Этап 1 (Антон F5): pop pause которую поставил _show_prologue_mode.
	# Без этого main UI запустится в паузе.
	if _prologue_pause_pushed:
		TimeManager.pop_modal_pause()
		_prologue_pause_pushed = false
	_refresh_modes()
	# Проход 2 / Этап 1 (Артдир): после пролога время идёт со спокойной скоростью
	# x0.5 (после фидбека Антона - вдвое медленнее чем было).
	# Pause — не дефолт основной игры. Игрок видит ход времени с первого кадра.
	if TimeManager.weeks_per_second <= 0.0:
		_saved_speed_idx = 1
		TimeManager.set_speed(SPEED_VALUES[1])
		_refresh_speed_buttons_state()
	# P6-ревью P0-4: deferred pop-in greed-chip. Во время пролога _on_greed_changed
	# ранний return'ил при _root_vbox.visible == false — теперь, когда HUD виден,
	# дёргаем pop-in вручную чтобы игрок увидел момент появления.
	if GameState.greed_score > 0:
		_on_greed_changed(GameState.greed_score, GameState.greed_score, "deferred_first_appearance")
	# Проход 2 / Этап 5 (Артдир): «Нажми ▶ — время пойдёт» убран — время УЖЕ идёт
	# на дефолтной скорости ×0.5 после пролога (см. блок выше). Прежний toast
	# обманывал игрока. Заменён на честную инструкцию про паузу.
	if not _onboarding_speed_shown:
		_onboarding_speed_shown = true
		get_tree().create_timer(0.6).timeout.connect(func():
			_show_toast("Время идёт ×0.5. ⏸ — пауза, если хочешь подумать.", "info"))


# P6 Задача 2: реактивное обновление greed-chip в HUD.
# Скрыт когда greed_score == 0. Цвет точки по диапазону.
# Pulse + warning-toast — только при пересечении порогов 25 и 50 (флаги
# `_greed_warned_25` / `_greed_warned_50`). Между порогами — обновляется молча.
func _on_greed_changed(new_value: int, delta: int, _reason: String) -> void:
	if _hud_greed_chip == null or _hud_greed_label == null or _hud_greed_dot == null:
		return
	if new_value <= 0:
		_hud_greed_chip.visible = false
		return
	# Цвет точки по диапазону (спека Артдира).
	var dot_color: Color = Colors.INK_FAINT  # 1-24
	if new_value >= MoralityTracker.TOTAL_NEGATIVE_THRESHOLD:
		dot_color = Colors.MAGENTA
	elif new_value >= 25:
		dot_color = Colors.MUSTARD  # 25-49 — yellow-warning в main theme
	_hud_greed_dot.color = dot_color
	_hud_greed_label.text = "Жадн %d" % new_value
	# P6-ревью P0-4: guard pop-in во время пролога. _root_vbox скрыт когда мы в
	# prologue-режиме — HUD-chip не виден, pop-in/pulse визуально теряются.
	# Данные уже обновлены (label + dot color), а сам visual deferred до
	# _finalize_prologue_to_main, который дёрнет _on_greed_changed повторно.
	if not _root_vbox.visible:
		return
	# Первое появление (0 → 1+) — pop-in.
	var first_appearance: bool = not _hud_greed_chip.visible
	_hud_greed_chip.visible = true
	if first_appearance:
		_hud_greed_chip.modulate.a = 0.0
		_hud_greed_chip.scale = Vector2(0.94, 0.94)
		_hud_greed_chip.pivot_offset = _hud_greed_chip.size / 2.0
		var tw_in: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw_in.tween_property(_hud_greed_chip, "modulate:a", 1.0, Spacing.MOTION_BASE)
		tw_in.tween_property(_hud_greed_chip, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	# Порог 25 — предупреждение «скользкая дорожка».
	if delta > 0 and new_value >= 25 and not _greed_warned_25:
		_greed_warned_25 = true
		_pulse_chip(_hud_greed_chip, _hud_greed_label, float(delta), false)
		_show_toast("Жадность %d/%d — скользкая дорожка" % [new_value, MoralityTracker.TOTAL_NEGATIVE_THRESHOLD], "warning")
	# Порог 50 — negative branch достигнут.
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


# Проход 21 / A1 — концовка выбрана: подгружаем сцену из scenes/finale/endings/<name>.tscn
# (создают A6 и A7). Имена в FinaleStateConst.ENDING_NAMES.
# Если файл сцены не существует — логируем и оставляем UI как есть. Это
# нормально пока A6/A7 не закоммитили свои сцены; integration check
# доложит как known issue.
func _p21_on_finale_ending_chosen(ending: int) -> void:
	if ending < 0 or ending >= FinaleStateConst.ENDING_NAMES.size():
		push_warning("[P21/A1] _p21_on_finale_ending_chosen invalid ending=%d" % ending)
		return
	var name: String = FinaleStateConst.ENDING_NAMES[ending]
	var scene_path: String = "res://scenes/finale/endings/%s.tscn" % name
	_log("=== КОНЦОВКА: %s ===" % name)
	if not ResourceLoader.exists(scene_path):
		push_warning("[P21/A1] scene not found: %s (A6/A7 ещё не закоммитили)" % scene_path)
		return
	var scene: PackedScene = load(scene_path)
	if scene == null:
		push_warning("[P21/A1] failed to load %s" % scene_path)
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
var _studio_room: StudioRoom


func _build_layout() -> void:
	# P1: трёхколоночный каркас по Артдира (Вариант A).
	#   self
	#   ├── _bg_rect (PAPER, PRESET_FULL_RECT)
	#   ├── root_vbox (PRESET_FULL_RECT с paddings SPACE_4) -> HUD / _main_frame / speed_bar
	#   ├── _prologue_panel_card  (PRESET_CENTER, ~640px, скрыт)
	#   ├── _finale_panel_card    (PRESET_CENTER, ~640px, скрыт)
	#   └── _log_drawer           (PRESET_BOTTOM_WIDE overlay, 280px, скрыт)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_theme_main = UIThemeBuilder.build_main()
	_theme_prologue = UIThemeBuilder.build_prologue()
	theme = _theme_main
	# Paper-background — заполняет весь экран.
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

	# === HUD-бар (56px, SHRINK_BEGIN) ============================================
	_build_hud_bar()
	root_vbox.add_child(_hud_bar)

	# === Главный каркас — две зоны: ЦЕНТР (67%) + ПРАВАЯ ЛЕНТА (280px) ===========
	# Проход 2 / Этап 2 (Артдир): композиция 33/33/33 → 67/0/15. Левая колонка
	# целиком убрана из постоянного layout — СТАРТ/НАЙМ/БЮДЖЕТ/РАЗВИТИЕ перешли
	# в drawer'ы и HUD-chip. Центральная колонка занимает всё свободное место.
	# Правая лента — фиксированные 280px под СОБЫТИЯ + ЭНДГЕЙМ (выше). При
	# 1920px viewport — центр получает ~1612px (~67%), при 1280px — ~968px.
	_main_frame = HBoxContainer.new()
	_main_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_frame.add_theme_constant_override("separation", Spacing.SPACE_3)
	root_vbox.add_child(_main_frame)

	# Центральная колонка — EXPAND_FILL без stretch_ratio (одна растущая зона).
	_center_column = VBoxContainer.new()
	_center_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_center_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_center_column.add_theme_constant_override("separation", Spacing.SPACE_2)
	_main_frame.add_child(_center_column)

	# Правая лента — фиксированные 280px (clamp min 240 на 1280-окне).
	# SHRINK_END чтобы не растягивалась. ScrollContainer чтобы СОБЫТИЯ могли
	# вертикально scroll'иться при > 5 карточек.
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

	# === Скрытые карточки — ПРОЕКТ / НОВЫЙ ПРОЕКТ / БЮДЖЕТ =======================
	# Проход 2 / Этап 2: эти карточки НЕ в видимом layout. Их contents
	# вызываются из drawer'ов / popup'ов / project-modal'а через _build_*_panel().
	# Hidden_storage — невидимый Container, держит cards живыми в дереве.
	_hidden_storage = Control.new()
	_hidden_storage.visible = false
	_hidden_storage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hidden_storage)

	# ПРОЕКТ — переезжает в project-modal (клик по плакату).
	_dev_panel = _make_panel("ПРОЕКТ")
	_dev_panel_card = _card_of(_dev_panel)
	_dev_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_dev_panel_card)
	_build_dev_panel(_dev_panel)

	# НОВЫЙ ПРОЕКТ — переезжает в setup-drawer «Новый проект» (слева). Найм убран.
	_setup_panel = _make_panel("НОВЫЙ ПРОЕКТ")
	_setup_panel_card = _card_of(_setup_panel)
	_setup_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_setup_panel_card)
	_build_setup_panel(_setup_panel)

	# БЮДЖЕТ — переезжает в HUD-chip + popup.
	_budget_panel = _make_panel("БЮДЖЕТ")
	_budget_panel_card = _card_of(_budget_panel)
	_budget_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_budget_panel_card)
	_build_budget_panel(_budget_panel)
	# Debounce timer для пересчёта при движении слайдеров.
	_budget_refresh_timer = Timer.new()
	_budget_refresh_timer.wait_time = 0.2
	_budget_refresh_timer.one_shot = true
	_budget_refresh_timer.timeout.connect(_refresh_budget_panel)
	add_child(_budget_refresh_timer)

	# === Центр — СТУДИЯ (StudioRoom) + caption ===================================
	_studio_panel = _make_panel("СТУДИЯ")
	_studio_panel_card = _card_of(_studio_panel)
	_studio_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_studio_panel_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_studio_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Проход 2 / Этап 1 ревью (P0-1): аватары торчали за границы карточки на
	# 1280-окне. StudioRoom уже clip_contents=true, но PanelContainer-обёртка
	# (card) и VBox-content (panel) — нет. Двойной clip на родителях = аватар
	# никогда не вылезет за визуальную границу карточки «СТУДИЯ».
	_studio_panel_card.clip_contents = true
	_studio_panel.clip_contents = true
	_center_column.add_child(_studio_panel_card)
	_studio_room = StudioRoom.new()
	_studio_room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_studio_room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_studio_room.employee_clicked.connect(_on_studio_employee_clicked)
	# Проход 2 / Этап 2 (Артдир правило 8): клик по плакату → project-modal.
	_studio_room.project_poster_clicked.connect(_on_project_poster_clicked)
	_studio_panel.add_child(_studio_room)
	# P5 Задача 2: полка выпущенных под StudioRoom (над caption).
	# ScrollContainer auto-горизонтальный для случая 15+ релизов.
	_studio_shelf_scroll = ScrollContainer.new()
	# Проход 7 / Этап 1: подняли высоту полки с 44 до 60 — миниатюры стали обложками
	# 36×48 + 4px стрип-зазор + 8px на padding/тень.
	_studio_shelf_scroll.custom_minimum_size = Vector2(0, 60)
	_studio_shelf_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_studio_shelf_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_studio_shelf_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_studio_shelf_scroll.visible = false  # появится после первого релиза
	_center_column.add_child(_studio_shelf_scroll)
	_studio_shelf = HBoxContainer.new()
	_studio_shelf.add_theme_constant_override("separation", Spacing.SPACE_2)
	_studio_shelf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_studio_shelf_scroll.add_child(_studio_shelf)
	# Caption под комнатой — «Студия · неделя N · YYYY г.»
	_studio_caption_label = Label.new()
	_studio_caption_label.theme_type_variation = "small"
	_studio_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_studio_caption_label.text = ""
	_center_column.add_child(_studio_caption_label)

	# === Правая лента — ЭНДГЕЙМ (выше) + СОБЫТИЯ (главный контент) ===============
	# Проход 2 / Этап 2 (Артдир): КОМАНДА удалена из правой колонки —
	# читается в комнате через аватары + клик. РАЗВИТИЕ переехала в drawer.
	# Эндгейм остаётся выше событий, видимый только во время эндгейма.
	_endgame_panel = _make_panel("ЭНДГЕЙМ")
	_endgame_panel_card = _card_of(_endgame_panel)
	_endgame_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_column_vbox.add_child(_endgame_panel_card)
	_build_endgame_panel_contents(_endgame_panel)
	_endgame_panel_card.visible = false  # видна только в эндгейме

	# Caption «Сейчас всё спокойно» — empty state ленты событий.
	# P9 Этап 4: добавлен tooltip, em-dash для «тишина — сообщение» GDT-стиль.
	_events_caption_label = Label.new()
	_events_caption_label.theme_type_variation = "small"
	_events_caption_label.text = "— Сейчас всё спокойно —"
	_events_caption_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_events_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_events_caption_label.tooltip_text = "Нет активных событий. Работа идёт без помех."
	_events_caption_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_events_caption_label.visible = false  # включается из _rebuild_events_panel когда лента пуста
	_right_column_vbox.add_child(_events_caption_label)

	# Лента событий — главный контент правой колонки.
	# Высота тянется на всё свободное место правой ленты.
	_events_panel = _make_panel("СОБЫТИЯ")
	_events_panel_card = _card_of(_events_panel)
	_events_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_events_panel_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_events_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_column_vbox.add_child(_events_panel_card)
	# Список карточек (без внешнего scroll — внешний ScrollContainer правой ленты
	# уже умеет scroll, не дублируем).
	_events_list = VBoxContainer.new()
	_events_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_events_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_events_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	_events_panel.add_child(_events_list)

	# КОМАНДА — невидимая card в hidden_storage (см. блок _hidden_storage выше).
	# Поля _team_panel / _team_panel_card / _team_list нужны для _rebuild_team_panel,
	# _flash_card, _update_team_panel_morale (incremental обновления).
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

	# РАЗВИТИЕ — в drawer (см. _build_upgrades_drawer). _upgrades_panel создаётся
	# и собирается через _build_upgrades_panel — а парент задаёт drawer.
	_upgrades_panel = _make_panel("РАЗВИТИЕ СТУДИИ")
	_upgrades_panel_card = _card_of(_upgrades_panel)
	_upgrades_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hidden_storage.add_child(_upgrades_panel_card)
	_build_upgrades_panel(_upgrades_panel)

	# === Speed-bar 48px удалён в Этапе 2 (Артдир) ================================
	# Содержимое переехало:
	#   - speed-control: уже в HUD (Этап 1, speed-cluster)
	#   - «нед — · — г.»: уже в HUD time-chip + caption под комнатой
	#   - «📜 журнал»: переехала в HUD-bar (см. _build_hud_bar)
	#   - toast slot: overlay top-center (_toast_stack)
	#   - «Выпустить игру»: переедет в project-modal (Блок 6)
	# Заглушки на _speed_status_label / _speed_hint_label / _release_button —
	# создаются «free-floating» (не в layout) чтобы старый код не упал на null.
	_build_speed_bar_offscreen()

	# === Эксклюзивные сцены — поверх root_vbox =================================
	# P6 Задача 5: panel'и пролога/финала живут внутри CenterContainer-обёртки,
	# которая занимает PRESET_FULL_RECT и центрирует child'а на доступной площади.
	# Без обёртки custom_minimum_size=(640,0) — это **минимум**, не максимум, и
	# panel уплывала на широких окнах. С CenterContainer + SHRINK_CENTER — panel
	# держит ~640px и центрирована и горизонтально, и вертикально.
	# mouse_filter=IGNORE у обёртки — клики «промахом» проходят сквозь неё.

	# Пролог.
	_prologue_panel_wrap = CenterContainer.new()
	_prologue_panel_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_prologue_panel_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prologue_panel_wrap.visible = false  # gate на уровне обёртки (вместо card)
	add_child(_prologue_panel_wrap)
	_prologue_panel = _make_panel("ПРОЛОГ")
	_prologue_panel_card = _card_of(_prologue_panel)
	_prologue_panel_card.custom_minimum_size = Vector2(640, 400)
	_prologue_panel_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prologue_panel_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# P6-ревью P0-1: click по card во время typewriter — skip. Disabled-buttons
	# consume'ят клик, но клик мимо них или по самой card-обёртке поднимется через
	# gui_input. Альтернатива (только _unhandled_input через ESC/Space) — тоже
	# работает, но UX-хуже: «как мне скипнуть мышью?» — теперь любым кликом.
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

	# Мета-финал.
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

	# === Drawer журнала — overlay снизу (PRESET_BOTTOM_WIDE) ====================
	_build_log_drawer()
	add_child(_log_drawer)

	# === Проход 5 / Этап 1: drawer'ы «Новый проект» / «Команда» / «Студия» + БЮДЖЕТ
	_build_setup_drawer()
	add_child(_setup_drawer)
	_build_team_drawer()
	add_child(_team_drawer)
	_build_upgrades_drawer()
	add_child(_upgrades_drawer)
	_build_budget_popup()
	add_child(_budget_popup)
	# Перемещаем hire-секцию из _setup_panel в team-drawer (после обоих build'ов).
	_relocate_hire_section()

	# === P2: Toast stack — overlay top-center, поверх HUD ========================
	_build_toast_stack()
	add_child(_toast_stack)

	# P10-C2: declared-but-unused `_status_label` удалён.
	# Был оставлен для совместимости с Phase 0 — но _update_status его не читает,
	# числа идут только в HUD chip'ы. Поле было мёртвым.


# Внутренняя — собирает HUD-бар (56px) с era-pill, chip'ами money/time/rep/hype/fan,
# warning/endgame slot'ами и speed-control (4 кнопки + статус) справа.
func _build_hud_bar() -> void:
	_hud_bar = PanelContainer.new()
	_hud_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_hud_bar.custom_minimum_size = Vector2(0, 56)
	var hud_inner := HBoxContainer.new()
	hud_inner.add_theme_constant_override("separation", Spacing.SPACE_3)
	_hud_bar.add_child(hud_inner)

	_era_bar = _make_era_bar()
	# P9 Задача 7: tooltip для era-pill — расшифровка «эпоха разработки».
	_era_bar.tooltip_text = "Текущая эпоха разработки игр.\nЭпохи меняются автоматически с годами.\nКаждая эпоха открывает новые консоли и потолок tech-level."
	hud_inner.add_child(_era_bar)

	# Money chip (mustard mono). P2: сохраняем chip-обёртку для pulse.
	# Pass 26 / HUD hygiene: кошелёк крупнее (FS_H2 вместо темового),
	# Antoну в плейтесте «деньги мелкие, не считываются с одного взгляда».
	_hud_money_label = Label.new()
	_hud_money_label.theme_type_variation = "money"
	_hud_money_label.text = "$ 0"
	_hud_money_label.add_theme_font_size_override("font_size", Spacing.FS_H2)
	_hud_money_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	_hud_money_chip = _make_chip(_hud_money_label)
	_hud_money_chip.tooltip_text = "Деньги в кассе студии.\nСписываются каждую неделю: payroll команде.\nЗарабатываются на релизах игр.\n\nКогда касса упадёт ниже 5 недель работы —\nпоявится chip «До банкротства» рядом с этим."
	hud_inner.add_child(_hud_money_chip)

	# P4: Runway chip — между Money и Time. Видим только когда runway ≤ 4.
	# Точка слева + Label «До банкротства: N нед» (или «БАНКРОТСТВО» при 0).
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
	# P9 Задача 7: tooltip на runway chip.
	_hud_runway_chip.tooltip_text = "До банкротства — сколько недель кассы хватит при текущем payroll.\nКогда runway 0 — money < 0 — придёт КРИЗИС."
	hud_inner.add_child(_hud_runway_chip)

	# Time chip (caps small) — БЕЗ pulse: молчаливо обновляется по tick'у.
	_hud_time_label = Label.new()
	_hud_time_label.theme_type_variation = "small"
	_hud_time_label.text = "нед — · — г."
	var time_chip: PanelContainer = _make_chip(_hud_time_label)
	# P9 Задача 7: tooltip на time chip.
	time_chip.tooltip_text = "Текущая неделя и год.\nВремя идёт автоматически — управляй скоростью ⏸▶▶▶▶ справа.\n1 год = 52 недели."
	hud_inner.add_child(time_chip)

	# Stats triplet: Реп / Хайп / Фан. P2: сохраняем chip-обёртки для pulse.
	_hud_rep_label = Label.new()
	_hud_rep_label.theme_type_variation = "h3"
	_hud_rep_label.text = "Реп 0"
	_hud_rep_chip = _make_chip(_hud_rep_label)
	# P9 Задача 7: tooltip на Реп chip.
	_hud_rep_chip.tooltip_text = "Репутация студии.\nРастёт от хороших релизов и решений в life-событиях.\nПадает от провалов, увольнений и кризисов.\n\nВлияет на: хайп новых проектов,\nкачество приходящих кандидатов."
	hud_inner.add_child(_hud_rep_chip)

	_hud_hype_label = Label.new()
	_hud_hype_label.theme_type_variation = "h3"
	_hud_hype_label.text = "Хайп 0"
	_hud_hype_chip = _make_chip(_hud_hype_label)
	# P9 Задача 7: tooltip на Хайп chip.
	_hud_hype_chip.tooltip_text = "Ожидание игроков от твоего активного проекта.\nРастёт от маркетинговых кампаний и анонсов.\nСбрасывается до 0 после релиза.\n\nПерегретый хайп (выше ожидаемого рейтинга) →\n«хайп-пузырь» при релизе → удар по репутации."
	hud_inner.add_child(_hud_hype_chip)

	_hud_fan_label = Label.new()
	_hud_fan_label.theme_type_variation = "h3"
	_hud_fan_label.text = "Фан 0"
	_hud_fan_chip = _make_chip(_hud_fan_label)
	# P9 Задача 7: tooltip на Фан chip.
	_hud_fan_chip.tooltip_text = "Фанбаза студии — лояльные игроки.\nНакапливается от хороших релизов.\nКаждые 1000 фанов = +1000 проданных копий следующей игры.\n\nПостоянная аудитория, которая верит в студию."
	hud_inner.add_child(_hud_fan_chip)

	# Warning slot (видим только при пузыре / mass_layoff / критическом балансе).
	_hud_warning_label = Label.new()
	_hud_warning_label.theme_type_variation = "h3"
	_hud_warning_label.add_theme_color_override("font_color", Colors.MAGENTA)
	_hud_warning_label.text = ""
	_hud_warning_chip = _make_chip(_hud_warning_label)
	_hud_warning_chip.visible = false
	hud_inner.add_child(_hud_warning_chip)

	# Endgame slot (видим только в эндгейме).
	_hud_endgame_label = Label.new()
	_hud_endgame_label.theme_type_variation = "h3"
	_hud_endgame_label.add_theme_color_override("font_color", Colors.ORANGE)
	_hud_endgame_label.text = ""
	_hud_endgame_chip = _make_chip(_hud_endgame_label)
	_hud_endgame_chip.visible = false
	# P9 Задача 7: tooltip на endgame chip.
	_hud_endgame_chip.tooltip_text = "Эндгейм-режим — пост-кампанийная фаза.\nДавление 0-4 показывает «жёсткость» эндгейма.\nPrestige накапливается от больших успехов.\n\n5 целей — путь к мета-финалу."
	hud_inner.add_child(_hud_endgame_chip)

	# P6 Задача 2: greed-chip — между endgame и spacer'ом. Скрыт пока greed == 0,
	# точка слева цвета по диапазону. Tooltip объясняет «прозрачную связь» с
	# мета-финалом. Pulse + warning-toast — только при пересечении порогов
	# 25 и 50 (флаги _greed_warned_*).
	_hud_greed_chip = PanelContainer.new()
	_hud_greed_chip.theme_type_variation = "ChipHUD"
	_hud_greed_chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hud_greed_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var greed_box := HBoxContainer.new()
	greed_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	_hud_greed_chip.add_child(greed_box)
	_hud_greed_dot = ColorRect.new()
	_hud_greed_dot.custom_minimum_size = Vector2(8, 8)
	_hud_greed_dot.color = Colors.INK_FAINT  # placeholder; обновляется в _on_greed_changed
	greed_box.add_child(_hud_greed_dot)
	_hud_greed_label = Label.new()
	_hud_greed_label.theme_type_variation = "small"
	_hud_greed_label.text = "Жадн 0"
	greed_box.add_child(_hud_greed_label)
	_hud_greed_chip.tooltip_text = "Жадность — твой счёт «жёстких» решений.\nНакапливается из выборов в прологе и в основной игре.\n\nПорог негативного финала: 50."
	_hud_greed_chip.visible = false
	hud_inner.add_child(_hud_greed_chip)

	# Spacer — отталкивает все правые элементы (budget-chip, drawer-кнопки,
	# release-кнопку, журнал, speed-cluster) к правому краю HUD.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_inner.add_child(spacer)

	# Проход 2 / Этап 2 (Артдир правило 4): budget-chip — кликабельный, показывает
	# «💼 −N/нед» (текущий payroll). Клик → popup с полным расширением.
	_build_budget_chip(hud_inner)

	# Проход 5 / Этап 1: три кнопки сущностей вместо двух иконок-загадок.
	# «Новый проект» / «Команда» / «Студия» — ясные слова, не emoji-загадки.
	# Pass 26 / HUD hygiene: tone down — пастельная paper-подложка + spacing,
	# чтобы кнопки не «кричали» поверх живой комнаты.
	_hud_new_project_btn = Button.new()
	_hud_new_project_btn.text = "📋 Новый проект"
	_hud_new_project_btn.tooltip_text = "Начать новую игру: тип, жанр, тема, консоль, фокус, название.\nАктивна только когда нет активного проекта.\n\nEsc — закрыть."
	_hud_new_project_btn.focus_mode = Control.FOCUS_NONE
	_hud_new_project_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_new_project_btn.pressed.connect(_on_setup_drawer_toggle)
	_apply_calm_hud_button_style(_hud_new_project_btn)
	hud_inner.add_child(_hud_new_project_btn)

	_hud_team_btn = Button.new()
	_hud_team_btn.text = "👥 Команда"
	_hud_team_btn.tooltip_text = "Вся команда: список сотрудников, мораль.\nЗдесь же — найм новых кандидатов.\n\nEsc — закрыть."
	_hud_team_btn.focus_mode = Control.FOCUS_NONE
	_hud_team_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_team_btn.pressed.connect(_on_team_drawer_toggle)
	_apply_calm_hud_button_style(_hud_team_btn)
	hud_inner.add_child(_hud_team_btn)

	_hud_upgrades_btn = Button.new()
	_hud_upgrades_btn.text = "🏢 Студия"
	_hud_upgrades_btn.tooltip_text = "Развитие студии: tech-апгрейды, маркетинг, разблокировки.\nНедоступные разделы откроются после первого релиза.\n\nEsc — закрыть."
	_hud_upgrades_btn.focus_mode = Control.FOCUS_NONE
	_hud_upgrades_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_upgrades_btn.pressed.connect(_on_upgrades_drawer_toggle)
	_apply_calm_hud_button_style(_hud_upgrades_btn)
	hud_inner.add_child(_hud_upgrades_btn)

	# Кнопка «Выпустить игру» удалена из HUD (Проход 5 / Этап 2 — один путь к релизу).
	# Релиз доступен только через project_modal (клик по плакату или авто-всплытие).

	# P15-B: кнопка «Пресса» — открывает Press Room экран.
	_hud_press_btn = Button.new()
	_hud_press_btn.text = "📰 Пресса"
	_hud_press_btn.tooltip_text = "Пресс-комната: все издания, критики и их обзоры твоих игр.\n\nEsc — закрыть."
	_hud_press_btn.focus_mode = Control.FOCUS_NONE
	_hud_press_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_press_btn.pressed.connect(_on_press_room_toggle)
	_apply_calm_hud_button_style(_hud_press_btn)
	hud_inner.add_child(_hud_press_btn)

	# P17-B: кнопка «Индустрия» — Games Browser (каталог всех игр индустрии).
	_hud_industry_btn = Button.new()
	_hud_industry_btn.text = "📊 Индустрия"
	_hud_industry_btn.tooltip_text = "Каталог всех игр индустрии: конкуренты + твои релизы.\nФильтры по жанру, эпохе, году. Сортировка по оценке/году/тиражу.\n\nEsc — закрыть."
	_hud_industry_btn.focus_mode = Control.FOCUS_NONE
	_hud_industry_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_industry_btn.pressed.connect(_on_industry_browser_toggle)
	_apply_calm_hud_button_style(_hud_industry_btn)
	hud_inner.add_child(_hud_industry_btn)

	# Проход 18 / A — Hardware Lab (Tier 5). Скрыта до tier5_unlocked.
	_hud_hardware_btn = Button.new()
	_hud_hardware_btn.text = "⚙ Железо"
	_hud_hardware_btn.tooltip_text = "Лаборатория железа: собери собственную консоль TIGER PRO.\nДоступно после достижения Tier 5.\n\nEsc — закрыть."
	_hud_hardware_btn.focus_mode = Control.FOCUS_NONE
	_hud_hardware_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_hardware_btn.pressed.connect(_on_hardware_lab_toggle)
	_hud_hardware_btn.visible = GameState.tier5_unlocked
	_apply_calm_hud_button_style(_hud_hardware_btn)
	hud_inner.add_child(_hud_hardware_btn)
	# Подписываемся на сигнал разблокировки.
	GameState.tier5_unlocked_signal.connect(_on_tier5_unlocked)

	# Pass 27 / «Вехи и наследие» — кнопка «Наследие» открывает летопись студии.
	# Defensive: даже если LegacyManager autoload пока не подключён, кнопка видна,
	# а modal-letter показывает заглушку «Здесь будут твои хиты». При первом
	# релизе игроку доступно ощущение «студия копит наследие».
	_hud_legacy_btn = Button.new()
	_hud_legacy_btn.text = "🏆 Наследие"
	_hud_legacy_btn.tooltip_text = "Летопись студии: пройденные вехи, топ-хиты, легенды.\n\nEsc — закрыть."
	_hud_legacy_btn.focus_mode = Control.FOCUS_NONE
	_hud_legacy_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hud_legacy_btn.pressed.connect(_on_legacy_shelf_toggle)
	_apply_calm_hud_button_style(_hud_legacy_btn)
	hud_inner.add_child(_hud_legacy_btn)

	# Журнал-кнопка — переехала из speed-bar. Со старой логикой badge + wobble.
	_log_button_wrap = HBoxContainer.new()
	_log_button_wrap.add_theme_constant_override("separation", Spacing.SPACE_1)
	hud_inner.add_child(_log_button_wrap)
	_log_button = Button.new()
	_log_button.text = "📜 Журнал"
	_log_button.tooltip_text = "Журнал событий — что происходит в студии."
	_log_button.focus_mode = Control.FOCUS_NONE
	_log_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_log_button.pressed.connect(_on_log_drawer_toggle)
	_apply_calm_hud_button_style(_log_button)
	_log_button_wrap.add_child(_log_button)
	_log_badge = Label.new()
	_log_badge.theme_type_variation = "xs"
	_log_badge.add_theme_color_override("font_color", Colors.MAGENTA_2)
	_log_badge.text = ""
	_log_badge.visible = false
	_log_button_wrap.add_child(_log_badge)
	_hud_log_btn = _log_button  # alias

	# Проход 2 / Этап 1 (Артдир): speed-control вынесен в отдельный pill-кластер
	# с SHRINK_END. Даже когда spacer.EXPAND_FILL ужмётся в 0, кластер останется
	# в правой части HUD и **не обрежется** ни при каком 1280-минимуме.
	_build_speed_cluster(hud_inner)


# Проход 2 / Этап 1 (Артдир): speed-cluster — pill-карточка с 4 кнопками + Label
# «×N» под ними. PAPER_2 bg, INK border 2px, R_PILL corner.
# SHRINK_END — всегда в правом конце HUD.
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
	# Caption «×1» / «×2» / «×3» / «пауза» — словесная подпись под глифами.
	_speed_caption_label = Label.new()
	_speed_caption_label.theme_type_variation = "xs"
	_speed_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_caption_label.text = SPEED_CAPTIONS[_saved_speed_idx]
	_speed_caption_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	inner_vbox.add_child(_speed_caption_label)
	parent.add_child(cluster)
	# P2 #7: сразу подсвечиваем активную кнопку — не ждём _ready.
	# Без этого первый кадр рендерится без MUSTARD-рамки (все кнопки flat).
	_refresh_speed_buttons_state()


# Проход 2 / Этап 2 (Артдир правило 4): budget-chip — кликабельный chip
# в HUD, показывает компактно «💼 −N/нед». Клик → popup с расширенной инфой.
func _build_budget_chip(parent: Container) -> void:
	_budget_chip = Button.new()
	_budget_chip.theme_type_variation = "ChipHUD"
	_budget_chip.focus_mode = Control.FOCUS_NONE
	_budget_chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_budget_chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_budget_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_budget_chip.tooltip_text = "Бюджет студии. Клик — раскрыть подробно."
	_budget_chip.pressed.connect(_on_budget_chip_pressed)
	_budget_chip_label = Label.new()
	_budget_chip_label.theme_type_variation = "small"
	_budget_chip_label.text = "💼 $ —/нед"
	_budget_chip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_budget_chip.add_child(_budget_chip_label)
	# Button — не PanelContainer; чтобы chip выглядел как chip, нет необходимости
	# делать дополнительный stylebox: theme_type_variation "ChipHUD" применяется
	# к Button-стилю в UIThemeBuilder (если переменная определена). Если нет —
	# fallback на нормальный Button-стиль, тоже читаемо.
	parent.add_child(_budget_chip)


# Проход 5 / Этап 1: «Новый проект» — drawer только со стартом проекта.
# Найм убран — переехал в drawer «Команда» (_build_team_drawer).
# Активна только когда нет активного проекта (disabled + tooltip при наличии).
func _build_setup_drawer() -> void:
	_setup_drawer = PanelContainer.new()
	# LEFT_WIDE: top/bottom anchored, width fixed by offset_right.
	_setup_drawer.anchor_left = 0.0
	_setup_drawer.anchor_right = 0.0
	_setup_drawer.anchor_top = 0.0
	_setup_drawer.anchor_bottom = 1.0
	_setup_drawer.offset_left = float(Spacing.SPACE_4)
	_setup_drawer.offset_right = float(Spacing.SPACE_4) + 480.0
	_setup_drawer.offset_top = 56.0 + float(Spacing.SPACE_4) * 2  # под HUD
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
	# Перемещаем _setup_panel_card из hidden_storage в drawer.
	if _setup_panel_card != null and _setup_panel_card.get_parent() != null:
		_setup_panel_card.get_parent().remove_child(_setup_panel_card)
	# Scroll вокруг setup-card — форма длинная (тип/жанр/тема/консоль/фокус/название/старт).
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	inner.add_child(scroll)
	_setup_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_setup_panel_card)
	_setup_panel_card.visible = true


# Проход 5 / Этап 1: «Студия» — drawer развития справа, 480px.
# Видна с самого начала (Tier 0). Недоступные разделы (маркетинг, разблокировки)
# показывают заглушку «откроется после первого релиза» внутри _build_upgrades_panel.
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
	# Перемещаем _upgrades_panel_card в drawer.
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


# Проход 5 / Этап 1: «Команда» — drawer слева (под «Новый проект»), 480px.
# Сверху — список всех сотрудников (оживлённый _team_panel_card).
# Снизу — секция найма кандидатов (_hire_section_wrap, переехала из _setup_panel).
# Активна всегда. Клик по строке → EmployeeModal (через _on_studio_employee_clicked).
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
	var title := Label.new()
	title.text = "КОМАНДА"
	title.theme_type_variation = "caps"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.tooltip_text = "Закрыть (Esc)"
	close_btn.pressed.connect(_on_team_drawer_toggle)
	header.add_child(close_btn)
	# Scroll общий — оба блока (команда + найм) внутри одного скролла.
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
	# Блок «Сотрудники» — оживлённый _team_panel_card из hidden_storage.
	if _team_panel_card != null and _team_panel_card.get_parent() != null:
		_team_panel_card.get_parent().remove_child(_team_panel_card)
	_team_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_team_panel_card)
	_team_panel_card.visible = true
	# Блок «Найм» — _hire_section_wrap переехал из _setup_panel.
	# Если секция ещё не построена — она будет добавлена в _build_setup_panel
	# и потом перемещена сюда через _relocate_hire_section().
	# Перемещение происходит в _relocate_hire_section (вызов после обоих build'ов).


# Проход 2 / Этап 2: budget-popup — компактный popup-окно справа сверху, рядом с HUD.
# Открывается кликом на budget-chip. Внутри — полный _budget_panel.
func _build_budget_popup() -> void:
	_budget_popup = PanelContainer.new()
	# Anchored к правому верхнему углу под HUD, слева от правой ленты событий (280px).
	# Ширина 320px, отступ 16px справа + 280px правой ленты = 596px от правого края.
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
	close_btn.pressed.connect(_on_budget_chip_pressed)  # тот же toggle
	header.add_child(close_btn)
	# Перемещаем _budget_panel_card в popup.
	if _budget_panel_card != null and _budget_panel_card.get_parent() != null:
		_budget_panel_card.get_parent().remove_child(_budget_panel_card)
	_budget_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_child(_budget_panel_card)
	_budget_panel_card.visible = true


# P9 Этап 4 — UX-вылизывание: fade in/out для drawer/popup.
# show=true → visible+α0→1 (0.22с EASE_OUT); show=false → α1→0 (0.18с) → hidden.
func _drawer_fade(node: CanvasItem, show: bool, tween_ref: Tween) -> Tween:
	if node == null:
		return tween_ref
	const FADE_IN: float = Spacing.MOTION_BASE      # 0.22с
	const FADE_OUT: float = Spacing.MOTION_FAST + 0.06  # 0.18с — быстрее убирается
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
	# Проход 5 / Этап 1: disabled когда есть активный проект.
	if not _setup_drawer_visible and GameState.has_active_project():
		_show_toast("Активный проект уже есть. Завершите его перед стартом нового.", "info")
		return
	_setup_drawer_visible = not _setup_drawer_visible
	if _setup_drawer != null:
		_setup_drawer_tween = _drawer_fade(_setup_drawer, _setup_drawer_visible, _setup_drawer_tween)
	# При открытии — закрываем другие drawer'ы (single-drawer-at-a-time policy).
	if _setup_drawer_visible:
		_close_other_drawers("setup")
	# Обновляем disabled-состояние HUD-кнопки.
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


# Pass 27 / «Вехи и наследие» — открывает modal-letter «Наследие студии».
# Читает LegacyManager.studio_legacy_summary() (Agent-3 владеет). Если
# autoload не готов — показывает «Здесь будут твои хиты» (defensive).
func _on_legacy_shelf_toggle() -> void:
	# Не открываем второй раз если уже видим.
	for child in get_children():
		if child is Control and child.has_meta("legacy_shelf_modal"):
			return
	var modal: Control = _build_legacy_shelf_modal()
	add_child(modal)


func _build_legacy_shelf_modal() -> Control:
	# Фон-блокер.
	var blocker := Control.new()
	blocker.set_meta("legacy_shelf_modal", true)
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	# Полупрозрачная подложка.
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
	# Заголовок и close.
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
	# Контент летописи.
	_legacy_shelf_fill_content(content)
	# Esc / клик по dim — закрытие.
	blocker.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventKey and ev.pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
			if is_instance_valid(blocker):
				blocker.queue_free())
	dim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			if is_instance_valid(blocker):
				blocker.queue_free())
	return blocker


# Pass 27 / «Вехи и наследие» — заполняет letter content. Использует
# LegacyManager defensively. Если данных нет — «Здесь будут твои хиты».
func _legacy_shelf_fill_content(parent: VBoxContainer) -> void:
	var summary: Dictionary = _legacy_fetch_summary()
	var total: int = int(summary.get("total_milestones", 0))
	var legendary: int = int(summary.get("legendary_count", 0))
	var top_hits: Array = summary.get("top_hits", [])
	# Заголовок прозой.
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
	# Разделитель.
	var sep := HSeparator.new()
	parent.add_child(sep)
	# Топ-3 хитов.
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


# Строка топ-хита: кружок-mustard + название + строка «N тысяч копий · веха».
# LegacyManager.studio_legacy_summary возвращает hits как
#   {"title": String, "sales_units": int, "milestone": int}
# milestone idx ≥ 3 — это «легендарный» (5M+ продаж).
func _make_legacy_hit_row(hit: Variant) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	var data: Dictionary = {}
	if hit is Dictionary:
		data = hit
	# Кружок — mustard (по умолчанию, genre tint мы сейчас не подсасываем).
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(16, 16)
	dot.color = Colors.MUSTARD
	row.add_child(dot)
	# Название + метa-строка.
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
	# Формируем словесную строку: «3 млн копий · феномен эпохи».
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
	# Ярлык «легенда» — milestone idx >= 3 (5M+).
	if milestone_idx >= 3:
		var legend_lbl := Label.new()
		legend_lbl.text = "★ ЛЕГЕНДА"
		legend_lbl.theme_type_variation = "small"
		legend_lbl.add_theme_color_override("font_color", Colors.MUSTARD_2)
		row.add_child(legend_lbl)
	return row


# Pass 27 / «Вехи и наследие» — словесная фраза о тираже без сырых чисел.
# 1.2M → «1,2 млн копий»; 350k → «350 тыс. копий».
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


# Defensive fetch — LegacyManager — это static class из scripts/managers,
# не autoload (Engine.has_singleton не сработает). Доступ напрямую через
# class_name, ClassDB позволяет проверить наличие.
# Fallback: пустой summary, виджет показывает «Здесь будут твои хиты».
func _legacy_fetch_summary() -> Dictionary:
	if ClassDB.class_has_method("LegacyManager", "studio_legacy_summary"):
		var result: Variant = LegacyManager.studio_legacy_summary()
		if result is Dictionary:
			return result
	return {"total_milestones": 0, "legendary_count": 0, "top_hits": []}


# P15-B: Press Room — открывается как fullscreen overlay поверх игры.
func _on_press_room_toggle() -> void:
	# Если уже открыт — не открываем второй раз.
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


# P17-B: Games Browser — открывается как fullscreen overlay поверх игры.
# Используем load() вместо прямого class_name из-за позднего парсинга GDScript.
const _BROWSER_SCRIPT: String = "res://scripts/ui/games_browser.gd"
func _on_industry_browser_toggle() -> void:
	# Если уже открыт — не открываем второй раз.
	for child in get_children():
		if child.get_script() != null and child.get_script().resource_path == _BROWSER_SCRIPT:
			return
	var browser_script: GDScript = load(_BROWSER_SCRIPT)
	var browser: Control = browser_script.new() as Control
	if browser == null:
		push_warning("GamesBrowser: не удалось создать из %s" % _BROWSER_SCRIPT)
		return
	add_child(browser)
	browser.connect("dismissed", func():
		if _hud_industry_btn != null:
			_hud_industry_btn.button_pressed = false
	)
	browser.call("appear")


# Проход 18 / A — Hardware Lab toggle.
const _HARDWARE_LAB_SCRIPT: String = "res://scripts/ui/hardware_lab.gd"
func _on_hardware_lab_toggle() -> void:
	if not GameState.tier5_unlocked:
		return
	# Если уже открыт — не открываем второй раз.
	for child in get_children():
		if child.get_script() != null and child.get_script().resource_path == _HARDWARE_LAB_SCRIPT:
			return
	var lab_script: GDScript = load(_HARDWARE_LAB_SCRIPT)
	var lab: Control = lab_script.new() as Control
	if lab == null:
		push_warning("HardwareLab: не удалось создать из %s" % _HARDWARE_LAB_SCRIPT)
		return
	add_child(lab)
	lab.connect("dismissed", func():
		if _hud_hardware_btn != null:
			_hud_hardware_btn.button_pressed = false
	)


# Tier 5 разблокирован — показываем кнопку и toast.
func _on_tier5_unlocked() -> void:
	if _hud_hardware_btn != null:
		_hud_hardware_btn.visible = true
	_show_toast("Вы можете построить свою консоль! Нажмите ⚙ Железо в HUD.", "success")


func _on_budget_chip_pressed() -> void:
	_budget_popup_visible = not _budget_popup_visible
	if _budget_popup != null:
		_budget_popup.visible = _budget_popup_visible
	if _budget_popup_visible:
		# Обновляем content перед показом.
		_refresh_budget_panel()


# Проход 5 / Этап 1: обновляет disabled-состояние кнопки «Новый проект» в HUD.
# Disabled + tooltip когда есть активный проект.
func _refresh_new_project_btn_state() -> void:
	if _hud_new_project_btn == null:
		return
	var has_project: bool = GameState.has_active_project()
	_hud_new_project_btn.disabled = has_project
	# P9 Этап 4: явный визуальный disabled — снижаем opacity до 0.45 для disabled.
	_hud_new_project_btn.modulate.a = 0.45 if has_project else 1.0
	if has_project:
		_hud_new_project_btn.tooltip_text = "Активный проект уже есть.\nЗавершите его перед стартом нового."
	else:
		_hud_new_project_btn.tooltip_text = "Начать новую игру: тип, жанр, тема, консоль, фокус, название.\n\nEsc — закрыть."


# Проход 8 / Этап 4: обновляет disabled-состояние кнопки «Команда» в HUD.
# Disabled в Tier 0 (до первого релиза), когда найм ещё не открыт и штат пуст.
# После первого релиза tutorial_hiring_open = true → кнопка всегда активна.
func _refresh_team_btn_state() -> void:
	if _hud_team_btn == null:
		return
	# Pass 26 / Section 6: кнопка «Команда» enabled с первого дня. Внутри —
	# и текущий штат, и доступные кандидаты. Игрок видит «моя студия живая»,
	# может нанять второго сразу после старта.
	_hud_team_btn.disabled = false
	_hud_team_btn.modulate.a = 1.0
	_hud_team_btn.tooltip_text = "Команда студии: кто сейчас работает + доступные кандидаты.\nНанять можно в любой момент — если есть деньги.\n\nEsc — закрыть."


# Проход 5 / Этап 1: перемещает _hire_section_wrap из _setup_panel в team-drawer.
# Вызывается после _build_setup_drawer + _build_team_drawer.
# _hire_section_wrap создаётся в _build_setup_panel → добавляется как child в _setup_panel
# → здесь мы его забираем и кладём в content-vbox team_drawer.
func _relocate_hire_section() -> void:
	if _hire_section_wrap == null or _team_drawer == null:
		return
	# Находим content VBoxContainer в team_drawer (3-й child: VBoxContainer → ScrollContainer → VBoxContainer).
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
	# Разделитель между командой и наймом.
	var sep := HSeparator.new()
	content.add_child(sep)
	# Переносим _hire_section_wrap.
	if _hire_section_wrap.get_parent() != null:
		_hire_section_wrap.get_parent().remove_child(_hire_section_wrap)
	_hire_section_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_hire_section_wrap)


# Закрывает все drawer'ы кроме указанного (по name).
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


# Проход 2 / Этап 2: speed-bar удалён, _release_button / _speed_status_label /
# _speed_hint_label создаются как free-floating (не в visible layout). Существующий
# код обращается к ним по member-name — null-checks не везде, поэтому держим
# инстансы живыми. _release_button добавим в project-modal в Блоке 6.
# Wobble timer + log_button_wrap создаются для будущего HUD-журнал-кнопки.
func _build_speed_bar_offscreen() -> void:
	_speed_status_label = Label.new()
	_speed_status_label.theme_type_variation = "small"
	_speed_status_label.text = ""
	_hidden_storage.add_child(_speed_status_label)

	_speed_hint_label = Label.new()
	_speed_hint_label.theme_type_variation = "small"
	_speed_hint_label.text = ""
	_hidden_storage.add_child(_speed_hint_label)

	# Wobble timer для будущей HUD-журнал-кнопки.
	_log_wobble_timer = Timer.new()
	_log_wobble_timer.wait_time = 4.0
	_log_wobble_timer.one_shot = false
	_log_wobble_timer.autostart = false
	_log_wobble_timer.timeout.connect(_on_log_wobble_tick)
	add_child(_log_wobble_timer)

	# _release_button создаётся, но не добавляется — добавит project-modal в Блоке 6.
	# Сейчас storage'им в _hidden_storage чтобы _release_button.pressed.connect
	# в _ready не упал.
	_release_button = Button.new()
	_release_button.text = "Выпустить игру"
	_release_button.disabled = true
	_hidden_storage.add_child(_release_button)


# Drawer журнала — overlay снизу, PRESET_BOTTOM_WIDE, по умолчанию скрыт.
# При toggle — выезжает поверх speed-bar / основной зоны, не раздвигая каркас.
func _build_log_drawer() -> void:
	_log_drawer = PanelContainer.new()
	_log_drawer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_log_drawer.offset_top = -300.0
	# Проход 2 / Этап 2: speed-bar 48px удалена, drawer может выезжать до самого
	# низа экрана с минимальным padding.
	_log_drawer.offset_bottom = -float(Spacing.SPACE_4)
	_log_drawer.offset_left = float(Spacing.SPACE_4)
	_log_drawer.offset_right = -float(Spacing.SPACE_4)
	_log_drawer.visible = false
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_2)
	_log_drawer.add_child(inner)
	# Pass 26 / Section 6 + HUD hygiene: журнал был «нечитаем — тёмный текст на
	# тёмном». Header стал row'ом «ЖУРНАЛ … ✕», TextEdit получил явный paper bg +
	# ink текст + ink selection. Дизайн-система paper+ink.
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
	# Контраст: светлая бумага + тёмные чернила. Без override TextEdit берёт
	# системный тёмный фон, и текст становится нечитаемым.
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


# Pass 26 / HUD hygiene: «спокойная» подложка для HUD-кнопок. Антон сказал
# «кнопки яркие, перегружают». Кнопки в HUD должны быть «тенью комнаты» —
# заметные, но не агрессивные. Paper_3 fill + ink_soft border (тонкий) +
# hover/pressed чуть теплее (paper_2 fill, mustard border). Без заливки-крика.
func _apply_calm_hud_button_style(btn: Button) -> void:
	var make_sb := func(bg: Color, border: Color, border_w: int = 1) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(border_w)
		sb.corner_radius_top_left = Spacing.R_MD
		sb.corner_radius_top_right = Spacing.R_MD
		sb.corner_radius_bottom_left = Spacing.R_MD
		sb.corner_radius_bottom_right = Spacing.R_MD
		sb.content_margin_left = Spacing.SPACE_3
		sb.content_margin_right = Spacing.SPACE_3
		sb.content_margin_top = Spacing.SPACE_1
		sb.content_margin_bottom = Spacing.SPACE_1
		return sb
	btn.add_theme_stylebox_override("normal", make_sb.call(Colors.PAPER_3, Colors.INK_FAINT, 1))
	btn.add_theme_stylebox_override("hover", make_sb.call(Colors.PAPER_2, Colors.MUSTARD_2, 1))
	btn.add_theme_stylebox_override("pressed", make_sb.call(Colors.PAPER_4, Colors.INK_SOFT, 2))
	btn.add_theme_stylebox_override("focus", make_sb.call(Colors.PAPER_2, Colors.MUSTARD_2, 2))
	btn.add_theme_stylebox_override("disabled", make_sb.call(Colors.PAPER_4, Colors.PAPER_4, 1))
	btn.add_theme_color_override("font_color", Colors.INK)
	btn.add_theme_color_override("font_hover_color", Colors.INK)
	btn.add_theme_color_override("font_pressed_color", Colors.INK_PRESS)
	btn.add_theme_color_override("font_disabled_color", Colors.INK_FAINT)
	btn.add_theme_font_size_override("font_size", Spacing.FS_BODY)


# Создаёт chip — PanelContainer-обёртку с Label внутри.
# P2: chip теперь использует "ChipHUD" theme_type_variation — тонкий stylebox
# без sticker-shadow и с R_SM corner. См. UIThemeBuilder._make_chip_stylebox.
func _make_chip(content: Control) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.theme_type_variation = "ChipHUD"
	chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_child(content)
	return chip


# P5 Задача 3: speed-control. При нажатии — set_speed + обновление подсветки.
# _saved_speed_idx — игрок мог выбрать ⏸ и держится — после закрытия модалов
# время не пойдёт само, нужно нажать ▶.
func _on_speed_pressed(idx: int) -> void:
	if idx < 0 or idx >= SPEED_VALUES.size():
		return
	_saved_speed_idx = idx
	TimeManager.set_speed(SPEED_VALUES[idx])
	_refresh_speed_buttons_state()


# Подсветка активной кнопки скорости (MUSTARD_TINT bg + MUSTARD_2 border 2px).
# Неактивные — flat default. Override через stylebox для всех состояний.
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
	# Проход 2 / Этап 1 (Артдир): caption «×N» / «пауза» под кнопками.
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


# Toggle для drawer'а журнала.
func _on_log_drawer_toggle() -> void:
	_log_drawer_visible = not _log_drawer_visible
	_log_drawer_tween = _drawer_fade(_log_drawer, _log_drawer_visible, _log_drawer_tween)
	# P2: открытие drawer'а сбрасывает счётчик непрочитанных + badge скрыт.
	if _log_drawer_visible:
		_log_unread_count = 0
		_refresh_log_badge()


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
	# Pass 26 / Section 2: «Что задумываешь?» вместо «Тип проекта:» — это вопрос
	# к автору, не строка анкеты. Игрок отвечает на вопрос, а не заполняет форму.
	var ip_row := HBoxContainer.new()
	panel.add_child(ip_row)
	var ip_label := Label.new()
	ip_label.text = "Что задумываешь?"
	ip_row.add_child(ip_label)
	_ip_choice_button = OptionButton.new()
	ip_row.add_child(_ip_choice_button)
	_ip_status_label = Label.new()
	_ip_status_label.text = ""
	# Проход 2 / Этап 1 (Артдир): min 400 → 200 + autowrap. Иначе label жёстко
	# тянет _left_column min до 400+ и перебивает stretch_ratio 3:5:3.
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
	# Проход 2 / Этап 3 (Артдир): item_selected → пересчёт цветовой маркировки
	# двух других picker'ов от выбранного как anchor'а.
	_genre_pick.item_selected.connect(_on_picker_item_selected.bind("genre"))
	_theme_pick.item_selected.connect(_on_picker_item_selected.bind("theme"))
	_console_pick.item_selected.connect(_on_picker_item_selected.bind("console"))

	# Проход 2 / Этап 3 (Артдир): hint-label под picker'ами — словесная оценка
	# сочетания (без процентов и чисел). Серый INK_SOFT, мелким шрифтом.
	_picker_hint_label = Label.new()
	_picker_hint_label.theme_type_variation = "small"
	_picker_hint_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_picker_hint_label.text = ""
	_picker_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_picker_hint_label)
	# Проход 6 / Этап 3c: label-объяснение «почему жанр залочен» под picker-блоком.
	# При «Новый IP» — скрыт. При «Сиквел» — показывает имя франшизы и жанр.
	# Даёт ответ на «почему я не могу поменять жанр».
	_genre_lock_label = Label.new()
	_genre_lock_label.theme_type_variation = "small"
	_genre_lock_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_genre_lock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_genre_lock_label.visible = false
	panel.add_child(_genre_lock_label)

	# Pass 27 / Section 3: era-aware focus UI. Заря показывает 3 ползунка
	# (Геймплей/Графика/Звук), 16-бит+ — 5 (+ Сюжет/Мир). Пресеты тоже эпохо-
	# зависимые: 3 в Заре («Аркадный экшн / Мирный паззл / Минимализм»), 5+
	# в 16-бит+ («Аккуратное равновесие / Сильная механика / Богатая презентация
	# / Сюжетная RPG / Большой мир»). Backend-state — старые 4 HSlider'а в
	# _focus_sliders[stage] — создаются в hidden_storage и пишутся
	# программно из era-aware UI через _push_focus_to_backend.
	var focus_title := Label.new()
	focus_title.text = "Куда положим силы команды?"
	focus_title.theme_type_variation = "caps"
	panel.add_child(focus_title)
	_focus_era_root = VBoxContainer.new()
	_focus_era_root.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(_focus_era_root)
	# Backend-state: 4 HSlider'а, не видимые игроку. Хранятся в hidden_storage
	# и используются как single source of truth для _collect_focus_weights и
	# _apply_focus_preset (programmatic-запись из era-aware UI).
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
	# Первая отрисовка era-aware блока — пресеты + слайдеры под текущую эпоху.
	_rebuild_focus_section_for_era()

	# Проход 4 / Этап 2: поле названия игры. Дефолт — автоген «Проект #N» как
	# placeholder_text. Если игрок не вводил ничего — text == "" → берём автоген.
	# max_length = MAX_TITLE_LENGTH (32) чтобы не рвало kicker-strip.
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
	# Проход 4 / Этап 4: стилизация LineEdit под design-систему (paper+ink).
	# Дефолтный системный вид LineEdit не вписывается в warm-paper фон drawer'а.
	# PAPER_2 фон + INK_FAINT border 1px + R_MD corner — согласован с card-стилем panel.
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
	# Проход 6 / Этап 3b: введённый текст — полный INK (было INK_FAINT/default — не читалось).
	# Плейтест Антона: «шрифт не видно нифига». Размер 18px (FS_H3) — ввод должен
	# читаться крупнее hint-текстов.
	_title_input.add_theme_color_override("font_color", Colors.INK)
	_title_input.add_theme_font_size_override("font_size", Spacing.FS_H3)
	title_row.add_child(_title_input)
	panel.add_child(title_row)

	_start_button = Button.new()
	_start_button.text = "Начать проект ($ %d)" % int(ProjectManager.PROJECT_START_COST)
	# P4: tooltip объясняет что это за деньги.
	_start_button.tooltip_text = "Стартовый взнос покрывает первичные расходы:\nдизайн-концепт, прототип, пейпер-работы.\n\nОсновная стоимость проекта — payroll команды\nза время разработки (см. карточку БЮДЖЕТ)."
	panel.add_child(_start_button)

	# Проход 2 / Этап 5 (Артдир): НАЙМ-секция в отдельной обёртке.
	# Tier 0 — visibility=false (только TYPE/GENRE/THEME/CONSOLE/FOCUS/START_BTN).
	# Tier 1 (после 1-го релиза) — открывается через `_refresh_tutorial_unlocks`.
	_hire_section_wrap = VBoxContainer.new()
	_hire_section_wrap.add_theme_constant_override("separation", Spacing.SPACE_2)
	_hire_section_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(_hire_section_wrap)
	# Pass 26 / Section 6: hire-title — тёплый заголовок «Кандидаты ждут»,
	# с динамическим counter'ом «N желающих». Игрок видит «свободных слотов
	# не один — много», и не думает что найм залочен.
	_hire_title_label = Label.new()
	_hire_title_label.text = "Кандидаты ждут"
	_hire_title_label.theme_type_variation = "caps"
	_hire_section_wrap.add_child(_hire_title_label)
	_hire_count_label = Label.new()
	_hire_count_label.theme_type_variation = "small"
	_hire_count_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_hire_count_label.text = ""
	_hire_section_wrap.add_child(_hire_count_label)
	# P20-A3: HiringPile — тактильная стопка карточек поверх flat-списка.
	# Карточки можно перетаскивать в студию И нажимать «Нанять».
	_hiring_pile = HiringPileScript.new()
	_hiring_pile.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hiring_pile.candidate_hired.connect(_on_pile_candidate_hired)
	_hire_section_wrap.add_child(_hiring_pile)
	# Разделитель между pile и flat-списком.
	var sep_lbl := Label.new()
	sep_lbl.text = "— или из списка ниже —"
	sep_lbl.add_theme_font_size_override("font_size", 9)
	sep_lbl.add_theme_color_override("font_color", Color(0.55, 0.50, 0.40))
	sep_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hire_section_wrap.add_child(sep_lbl)
	# Внутренний скролл — листает только список (P1 §«ScrollContainer policy»).
	# P12 #3: увеличен min_height 240→360 и добавлен SIZE_EXPAND_FILL vertical
	# чтобы кандидаты в нижней части списка были кликабельны (скролл докручивался).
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
# P9 Задача 2: preset-карточки фокуса (балансированно/геймплей-фокус/картинка и звук)
# + collapsible «свой выбор» для тонкого контроля через слайдеры.
# =============================================================================

# Точные веса пресетов (нормированы — сумма 1.0).
const _FOCUS_PRESETS: Dictionary = {
	"balanced": {"design": 0.25, "code": 0.25, "art": 0.25, "sound": 0.25},
	"gameplay": {"design": 0.40, "code": 0.40, "art": 0.10, "sound": 0.10},
	"art_sound": {"design": 0.10, "code": 0.10, "art": 0.40, "sound": 0.40},
}


# PanelContainer-карточка пресета: title (caps) + subtitle (xs, INK_SOFT).
# Активный = MUSTARD_TINT bg + MUSTARD_2 2px border (стиль speed-active).
func _make_focus_preset_card(preset_id: String, title: String, subtitle: String) -> PanelContainer:
	var card := PanelContainer.new()
	# Проход 2 / Этап 1 (Артдир): min ширина 160 → 80. Три карточки в HBox с
	# separation давали фиксированный пол ~500 для левой колонки и ломали
	# stretch_ratio. 80px позволяет колонке сжаться, а EXPAND_FILL — расти на
	# широком окне. Текст autowrap — читаемо даже при 100-120px ширины.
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
	# Сам PanelContainer не ловит pressed; ставим прозрачную кнопку поверх.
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


# Обновляет стайлбоксы 3-х preset-карточек. Активный — mustard, остальные — paper.
# `_focus_preset_active == ""` означает «свой выбор» — все 3 в paper.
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


# Клик preset-карточки: применяет веса к слайдерам, помечает активным.
# Pass 27 / Section 3: руководствуемся era-aware `_FOCUS_PRESETS_RUNTIME`,
# чтобы новые эпохи-зависимые пресеты («Сюжетная RPG», «Большой мир»)
# применяли и meta-поля (story/world emphasis).
func _on_focus_preset_pressed(preset_id: String) -> void:
	if not _FOCUS_PRESETS_RUNTIME.has(preset_id) and not _FOCUS_PRESETS.has(preset_id):
		return
	_focus_preset_active = preset_id
	_apply_focus_preset(preset_id)
	_refresh_focus_preset_styles()


# Programmatic-применение весов к слайдерам. Использует guard
# `_focus_preset_internal_change`, чтобы `_on_focus_changed` не сбросил подсветку.
# Pass 27 / Section 3: для era-aware пресетов читаем из _FOCUS_PRESETS_RUNTIME
# (включает meta — story/world emphasis для нарратив-эпох).
func _apply_focus_preset(preset_id: String) -> void:
	var weights: Dictionary = {}
	var meta: Dictionary = {}
	if _FOCUS_PRESETS_RUNTIME.has(preset_id):
		var rt: Dictionary = _FOCUS_PRESETS_RUNTIME[preset_id]
		weights = Dictionary(rt.get("weights", {}))
		meta = Dictionary(rt.get("meta", {}))
	elif _FOCUS_PRESETS.has(preset_id):
		# Fallback на legacy const (если когда-то вызовут pre-rebuild).
		weights = Dictionary(_FOCUS_PRESETS.get(preset_id, {}))
	_focus_preset_internal_change = true
	for stage in STAGES:
		var slider: HSlider = _focus_sliders.get(stage)
		if slider != null:
			slider.value = float(weights.get(stage, 0.25))
		var lbl: Label = _focus_value_labels.get(stage)
		if lbl != null:
			lbl.text = "%.2f" % float(weights.get(stage, 0.25))
	# Применяем meta — story/world emphasis (для нарратив-эпох).
	_focus_meta_story_emphasis = float(meta.get("story", 0.0))
	_focus_meta_world_emphasis = float(meta.get("world", 0.0))
	_focus_preset_internal_change = false
	# Подгоняем era-aware UI-слайдеры под новые backend-значения.
	_sync_focus_ui_from_backend()
	# Бюджет-карточка должна пересчитать прогноз.
	_mark_budget_dirty()


# Toggle: показать/скрыть «свой выбор» (era-aware sliders block).
# Pass 27 / Section 3: блок слайдеров теперь рисуется внутри era-aware root —
# toggle переключает visibility внутреннего VBox `_focus_era_sliders_wrap`.
func _on_focus_custom_toggle_pressed() -> void:
	_focus_custom_visible = not _focus_custom_visible
	var wrap_node: Node = _focus_era_root.find_child("EraSlidersWrap", false, false) if _focus_era_root != null else null
	if wrap_node is Control:
		(wrap_node as Control).visible = _focus_custom_visible
	if _focus_custom_toggle_btn != null:
		_focus_custom_toggle_btn.text = "▴ скрыть" if _focus_custom_visible else "⌃ свой выбор ▾"


# Pass 27 / Section 3 — era-aware focus slots.
# Возвращает список UI-слотов для текущей эпохи. Каждый slot:
#   id: уникальный идентификатор слота (для _focus_ui_sliders dict)
#   label: подпись игроку
#   stage: настоящий STAGE из project.gd (для слотов-маршрутов)
#   meta: имя UI-shadow поля ("story" / "world") для слотов «Сюжет» / «Мир»
#   share: доля от объединённого слота (для «Геймплей»: design = 0.5, code = 0.5)
# Заря: 3 видимых ползунка. «Геймплей» — объединение design+code 50/50.
# 16-bit+: 5 видимых. Добавляются «Сюжет» (shadow ×design) и «Мир» (shadow ×art).
func _focus_slots_for_era(era_id: String) -> Array:
	var slots: Array = []
	# Слот «Геймплей» (design + code равно 50/50).
	slots.append({"id": "gameplay", "label": "Геймплей", "stage": "design", "share": 0.5, "co_stage": "code", "co_share": 0.5})
	# Слот «Графика».
	slots.append({"id": "graphics", "label": "Графика", "stage": "art", "share": 1.0})
	# Слот «Звук».
	slots.append({"id": "sound", "label": "Звук", "stage": "sound", "share": 1.0})
	if era_id != "era_dawn" and era_id != "era_8bit":
		# С 16-бит — добавляются нарратив-слоты (UI-shadow weights, не настоящие STAGES).
		slots.append({"id": "story", "label": "Сюжет", "meta": "story"})
		slots.append({"id": "world", "label": "Мир", "meta": "world"})
	return slots


# Pass 27 / Section 3 — пресеты по эпохам.
# Заря: 3 пресета с тонами эпохи (аркадный экшн, мирный паззл, минимализм).
# 8-бит: те же 3 что в Заре — переход.
# 16-бит+: 5 пресетов — стандартные 3 + Сюжетная RPG + Большой мир.
# Каждый preset → {"weights": {stage:val for 4 STAGES}, "meta": {story:?, world:?}}
func _focus_presets_for_era(era_id: String) -> Array:
	var presets: Array = []
	if era_id == "era_dawn":
		# Заря — аркадные имена эпохи.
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
		# 8-бит — переходный сет (те же три, но другие имена).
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
		# 16-бит и далее — пять пресетов (с нарративом).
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


# Пересоздаёт содержимое _focus_era_root для текущей эпохи. Вызывается:
#   • один раз из _build_setup_panel (первый рендер)
#   • из _show_setup_panel при открытии drawer'а (если эпоха сменилась)
#   • из _on_year_changed_for_focus (era_bump в фоне)
func _rebuild_focus_section_for_era() -> void:
	if _focus_era_root == null:
		return
	var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	if era_id == _focus_era_current and _focus_era_root.get_child_count() > 0:
		return
	_focus_era_current = era_id
	# Очищаем предыдущий рендер.
	for child in _focus_era_root.get_children():
		child.queue_free()
	_focus_preset_buttons.clear()
	_focus_ui_sliders.clear()
	_focus_ui_value_labels.clear()
	# 1. Preset row — era-зависимый набор карточек.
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
	# 2. Toggle «свой выбор».
	_focus_custom_toggle_btn = Button.new()
	_focus_custom_toggle_btn.text = "⌃ свой выбор ▾" if not _focus_custom_visible else "▴ скрыть"
	_focus_custom_toggle_btn.flat = true
	_focus_custom_toggle_btn.focus_mode = Control.FOCUS_NONE
	_focus_custom_toggle_btn.pressed.connect(_on_focus_custom_toggle_pressed)
	_focus_era_root.add_child(_focus_custom_toggle_btn)
	# 3. Era-aware слайдеры (3 в Заре, 5 в 16-бит+).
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
	# Заметка для 16-бит+ — нарративные ползунки объясняем словами.
	if era_id != "era_dawn" and era_id != "era_8bit":
		var note := Label.new()
		note.text = "«Сюжет» и «Мир» — нарративный акцент: добавляют веса дизайну и арту, но не отбирают у Звука и Графики."
		note.theme_type_variation = "small"
		note.add_theme_color_override("font_color", Colors.INK_SOFT)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sliders_wrap.add_child(note)
	# Подсветка активного пресета.
	if _focus_preset_active != "" and not _focus_preset_buttons.has(_focus_preset_active):
		# Активный пресет из предыдущей эпохи отсутствует — сбросим на первый.
		if presets.size() > 0:
			_focus_preset_active = String(presets[0].get("id", ""))
		else:
			_focus_preset_active = ""
	# Применяем активный пресет если он есть — для сохранения консистентности.
	if _focus_preset_active != "" and _FOCUS_PRESETS_RUNTIME.has(_focus_preset_active):
		_apply_focus_preset(_focus_preset_active)
	else:
		_sync_focus_ui_from_backend()
	_refresh_focus_preset_styles()


# Дефолтное значение UI-слайдера для слота. Для backend-stage'ей берём из
# `_focus_sliders[stage]`. Для meta-слотов («story», «world») — из локального
# поля `_focus_meta_*`.
func _focus_ui_default_for_slot(slot: Dictionary) -> float:
	if slot.has("meta"):
		var meta: String = String(slot.get("meta", ""))
		if meta == "story":
			return _focus_meta_story_emphasis
		if meta == "world":
			return _focus_meta_world_emphasis
		return 0.0
	# Объединённый слот «Геймплей» — берём design (он лидирующий).
	var stage: String = String(slot.get("stage", ""))
	var slider: HSlider = _focus_sliders.get(stage)
	if slider == null:
		return 0.25
	# Если есть co_stage (для геймплей-слота — code), складываем.
	if slot.has("co_stage"):
		var co: String = String(slot.get("co_stage", ""))
		var co_sl: HSlider = _focus_sliders.get(co)
		if co_sl != null:
			return clamp(slider.value + co_sl.value, 0.0, 1.0)
	return slider.value


# Pass 27 / Section 3 — pushes preset weights → 4-stage backend slot + meta.
# Сохраняем активный preset в runtime-map, чтобы при ребилде эпохи мы могли
# восстановить актуальные веса.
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


# Pass 27 / Section 3 — реакция на пользовательский drag era-aware слайдера.
# Для stage-слотов — пишем в backend HSlider'ы (с нормализацией среди других).
# Для meta-слотов — обновляем _focus_meta_story_emphasis / _world.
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
	# Обновляем подпись.
	var val_lbl: Label = _focus_ui_value_labels.get(slot_id)
	if val_lbl != null:
		val_lbl.text = "%.0f%%" % (value * 100.0)
	# Meta-слоты («Сюжет»/«Мир») — записываются как UI-shadow weights.
	if slot.has("meta"):
		var meta: String = String(slot.get("meta", ""))
		if meta == "story":
			_focus_meta_story_emphasis = value
		elif meta == "world":
			_focus_meta_world_emphasis = value
		_focus_preset_active = ""
		_refresh_focus_preset_styles()
		return
	# Stage-слоты — пишем в backend через _focus_sliders.value напрямую.
	# Для «Геймплей»: значение делим 50/50 между design и code.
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
	# Нормализация суммой 1.0 — изменения нормируются по всем 4 STAGES.
	_normalize_backend_focus_sliders()
	_focus_preset_internal_change = false
	# Сброс активного пресета — игрок ушёл в «свой расклад».
	_focus_preset_active = ""
	_refresh_focus_preset_styles()
	# Подгоняем все UI-слайдеры под новые backend-значения (без рекурсии).
	_sync_focus_ui_from_backend()
	_mark_budget_dirty()


# Нормализует _focus_sliders к сумме 1.0. Простая равномерная нормализация.
func _normalize_backend_focus_sliders() -> void:
	var total: float = 0.0
	for stage in STAGES:
		var sl: HSlider = _focus_sliders.get(stage)
		if sl != null:
			total += sl.value
	if total <= 0.001:
		# Деление на ноль — расставим всё поровну.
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


# Синхронизирует era-aware UI-слайдеры из backend-state _focus_sliders.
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
	# Tech level — «Технологии студии» с видимой глубиной.
	# Pass 26 / Section 6: прокачка перестаёт быть «безликие $10k без эффекта».
	# Игрок видит сколько шагов сделано, сколько до потолка эпохи (паттерн
	# из лестницы), и каждый шаг вызывает glow + toast в _on_tech_upgrade_pressed.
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
	# Лестница шагов до потолка эпохи — точки/звёзды вместо чисел.
	_tech_steps_row = HBoxContainer.new()
	_tech_steps_row.add_theme_constant_override("separation", Spacing.SPACE_1)
	_tech_steps_row.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tech_block.add_child(_tech_steps_row)
	# Подсказка прозой под лестницей.
	_tech_subtitle_label = Label.new()
	_tech_subtitle_label.theme_type_variation = "small"
	_tech_subtitle_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_tech_subtitle_label.text = ""
	_tech_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tech_block.add_child(_tech_subtitle_label)
	_refresh_tech_steps()

	# Маркетинговая кампания — обёртка-wrap; в Tier 0 заглушка, после релиза — content.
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
	# Заглушка Tier 0 для маркетинга — Label с пометкой. Видна когда upgrades не открыты.
	var mk_notice := Label.new()
	mk_notice.text = "Маркетинговые кампании откроются после первого релиза."
	mk_notice.theme_type_variation = "small"
	mk_notice.add_theme_color_override("font_color", Colors.INK_SOFT)
	mk_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mk_notice.name = "Tier0Notice"
	_studio_marketing_wrap.add_child(mk_notice)

	# Разблокировки — обёртка-wrap; в Tier 0 заглушка.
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
	# Заглушка Tier 0 для разблокировок.
	var unlocks_notice := Label.new()
	unlocks_notice.text = "Разблокировки откроются после первого релиза."
	unlocks_notice.theme_type_variation = "small"
	unlocks_notice.add_theme_color_override("font_color", Colors.INK_SOFT)
	unlocks_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	unlocks_notice.name = "Tier0Notice"
	_studio_unlocks_wrap.add_child(unlocks_notice)

	# Проход 5 / Этап 3: тренировочная секция убрана — дубль.
	# Тренировка живёт только в EmployeeModal (клик по человечку в комнате).
	# _training_list остаётся null; refresh-функции защищены null-guard'ом.

	# Отношения (компактно)
	_relationships_label = Label.new()
	_relationships_label.text = ""
	_relationships_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_relationships_label)


# P4: карточка БЮДЖЕТ. 5 строк фактов + статус + подсказка. Артдир P4/P9 §«Задача 1/5».
func _build_budget_panel(panel: VBoxContainer) -> void:
	# Строка «Payroll».
	_budget_payroll_label = _make_budget_row(panel, Colors.MAGENTA_2, "Payroll", "$ 0/нед")
	# Строка «Сейчас в кассе».
	_budget_cash_label = _make_budget_row(panel, Colors.MUSTARD, "Сейчас в кассе", "$ 0")
	# Строка «Прогноз стоимости».
	_budget_forecast_label = _make_budget_row(panel, Colors.INK_SOFT, "Прогноз стоимости", "~ $ 0")
	# P9 Задача 5a: строка «Ожидаемый доход» — позитивный баланс к расходам.
	_budget_revenue_label = _make_budget_row(panel, Colors.LIME_2, "Ожидаемый доход", "—")
	# Строка «Стартовый взнос».
	_budget_start_cost_label = _make_budget_row(panel, Colors.INK_SOFT, "Стартовый взнос", "$ %d" % int(ProjectManager.PROJECT_START_COST))
	# Divider.
	panel.add_child(HSeparator.new())
	# Статус-строка — главное по cash_ratio.
	_budget_status_label = Label.new()
	_budget_status_label.theme_type_variation = "body"
	_budget_status_label.text = ""
	_budget_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# P9 Задача 5b: tooltip-объяснение точности прогноза. Hover-only, не визибл.
	_budget_status_label.tooltip_text = "Прогноз грубый — ±20%.\nУчтены: payroll, скиллы команды, фокус, tech-level.\nНе учтены: мораль команды, life-события, маркетинг.\n\nФактическая стоимость может вырасти,\nесли кто-то выгорит или потребует прибавки."
	# Mouse filter — иначе Label не ловит hover для tooltip (Godot 4 default).
	_budget_status_label.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_budget_status_label)
	# Подсказка — мелким.
	_budget_hint_label = Label.new()
	_budget_hint_label.theme_type_variation = "small"
	_budget_hint_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_budget_hint_label.text = ""
	_budget_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_budget_hint_label)


# Хелпер для строки БЮДЖЕТ-карточки: цветная точка слева + label + value-mono справа.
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
	# Проход 2 / Этап 3 (Артдир): фокус — отдельной строкой, без сырых чисел.
	_project_focus_label = Label.new()
	_project_focus_label.theme_type_variation = "small"
	_project_focus_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_project_focus_label.text = ""
	panel.add_child(_project_focus_label)

	# Проход 10 / Этап 1 (вовлечённость разработки, 2026-05-25):
	# Live-focus block — 4 слайдера прямо в project_modal. Игрок крутит фокус
	# ПО ХОДУ, DevelopmentSim читает свежие веса каждый тик. До этого фокус
	# задавался один раз в setup-drawer и не менялся — теперь это череда решений.
	_live_focus_block = VBoxContainer.new()
	_live_focus_block.add_theme_constant_override("separation", Spacing.SPACE_1)
	_live_focus_block.visible = false  # видим только когда есть active project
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
	# Проход 2 / Этап 3 (Артдир): columns 4 → 2 (name | bar_wrap).
	# Quality показывается как тонкая полоса под основным баром в bar_wrap.
	# Focus_share колонку удалили — игроку bесполезна (share=1.60 ни о чём).
	_stage_grid.columns = 2
	panel.add_child(_stage_grid)
	for stage in STAGES:
		var name_label := Label.new()
		name_label.text = STAGE_LABEL.get(stage, stage)
		name_label.custom_minimum_size = Vector2(100, 0)
		_stage_grid.add_child(name_label)
		# bar_wrap — Control 280×20, внутри:
		#   - основной ProgressBar 280×14 в верхней части
		#   - тонкая полоса quality 0..N × 3 (на opacity 0.4) под progress'ом
		var bar_wrap := Control.new()
		bar_wrap.custom_minimum_size = Vector2(280, 20)
		bar_wrap.mouse_filter = Control.MOUSE_FILTER_STOP
		bar_wrap.tooltip_text = ""  # обновляется в _refresh_stage_bars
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
		# Per-stage fill — цветной stylebox по дизайн-системе (HANDOFF §3.3).
		bar.add_theme_stylebox_override("fill", UIThemeBuilder.stage_fill(stage))
		bar_wrap.add_child(bar)
		_stage_bars[stage] = bar
		# Quality overlay — ColorRect 0..280 × 3, под основным баром.
		# Тот же per-stage цвет (Colors.for_stage), opacity 0.4 — мягкий вторичный.
		# Ширина выставляется в _refresh_stage_bars пропорционально quality/100.
		var stage_color: Color = Colors.for_stage(stage)
		var quality_rect := ColorRect.new()
		quality_rect.color = Color(stage_color.r, stage_color.g, stage_color.b, 0.4)
		quality_rect.size = Vector2(0, 3)
		quality_rect.position = Vector2(0, 16)
		quality_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_wrap.add_child(quality_rect)
		_stage_quality_overlays[stage] = quality_rect

	# Проход 4 / Этап 3 (прозрачность): блок «Что влияет на результат» — 3 строки
	# словесных подсказок под прогресс-барами стадий. Видимый только когда есть
	# активный проект — управляется через _refresh_project_factors (text=""). Без
	# сырых чисел: фокус ↔ жанр / сильные-слабые стадии команды / тренд платформы.
	# Источник истины: focus_weights vs genre.stage_weights (LIME если согласованы),
	# TeamManager.team_skill_sum по 4 стадиям (сильные / слабые относительно среднего),
	# ContentLoader.get_console.genre_bias (1.10 — «в моде», 0.95 — «редок»).
	# Сам блок — отдельный VBox под stage_grid, появляется в project-modal вместе с _dev_panel.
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
	# Проход 6 / Этап 2 (Внук): «По ходу разработки» — единственный реактивный фактор.
	# Остальные три меняются от состава/фокуса; этот пульсирует на каждом tick от
	# текущего effective × stage_weight × morale_mult — игрок видит «куда несёт».
	_factor_progress_label = Label.new()
	_factor_progress_label.theme_type_variation = "small"
	_factor_progress_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_factor_progress_label.text = ""
	panel.add_child(_factor_progress_label)

	# Кнопки «Следующая неделя» / «Выпустить игру» переехали в speed-bar.


var _last_era_id: String = ""


func _fill_choices() -> void:
	# Проход 2 / Этап 5 (Артдир): TIER 0 фильтр — до 1-го релиза показываем только
	# 3 жанра и 3 темы. После 1-го релиза `tutorial_*_open == true` и фильтр
	# снимается (все 10 жанров/тем). Источник истины — TIER0_GENRES / TIER0_THEMES.
	var genre_ids: Array = _visible_genre_ids()
	var theme_ids: Array = _visible_theme_ids()
	# Pass 30.1 — IconAtlas paints genre icons next to the labels so the picker
	# is read by silhouette as well as by name. Theme has no atlas slot yet,
	# so it stays text-only; the helper accepts a missing icon_fn cleanly.
	var icon_style: int = IconAtlas.style_for_era(String(EraManager.current_era().get("id", "")))
	_fill_option_button(_genre_pick, genre_ids,
		func(id): return ContentLoader.get_genre(id).get("name", id),
		func(id): return IconAtlas.icon_for_genre(String(id), icon_style))
	_fill_option_button(_theme_pick, theme_ids, func(id): return ContentLoader.get_theme(id).get("name", id))
	_refill_consoles()
	_refill_ip_choices()
	# Проход 2 / Этап 3 (Артдир): после заполнения picker'ов — раскрасить items
	# fit-bias точками и обновить hint-label.
	_refresh_picker_colors()


# Pass 26 / Section 2 (Замысел игры): Tier 0 фильтр снят с UI слоя — игрок
# с первого проекта чувствует творческий выбор. Жанры/темы/консоли доступны
# сразу (соответствующие эре через EraManager). Флаги tutorial_*_open
# остаются как save-state контракт, но больше не глушат выбор.
func _visible_genre_ids() -> Array:
	return ContentLoader.genre_ids()


func _visible_theme_ids() -> Array:
	return ContentLoader.theme_ids()


# Все консоли, доступные в текущей эре. EraManager уже фильтрует по году.
func _visible_console_ids() -> Array[String]:
	return EraManager.available_console_ids(TimeManager.get_year())


func _refill_ip_choices() -> void:
	_ip_choice_button.clear()
	_ip_choice_button.add_item("Новый IP", -1)
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	# Стабильный порядок: по id (counter монотонный).
	summaries.sort_custom(func(a, b): return String(a.get("id", "")) < String(b.get("id", "")))
	for i in summaries.size():
		var s: Dictionary = summaries[i]
		# Pass 26 / Section 2: dropdown — тёплая формулировка «Продолжение» вместо
		# «Сиквел: ... вес N». Игрок выбирает «дать имя серии», а не строку матрицы.
		var label: String = "Продолжение: %s (часть %s)" % [
			s.get("name", "?"),
			_roman_numeral(int(s.get("release_count", 0)) + 1),
		]
		_ip_choice_button.add_item(label, i)
	# P12 #10: явно выставляем «Новый IP» (index 0) как дефолт при каждом rebuild.
	# До этого после релиза OptionButton мог удерживать выбор index 1 (первая
	# франшиза) → _on_ip_choice_changed получал id=0 (франшиза) → жанр залочен
	# даже если игрок хотел Новый IP. select(0) гарантирует чистый старт.
	_ip_choice_button.select(0)
	_on_ip_choice_changed(_ip_choice_button.get_selected_id())


func _on_ip_choice_changed(_id: int) -> void:
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	summaries.sort_custom(func(a, b): return String(a.get("id", "")) < String(b.get("id", "")))
	var idx: int = _ip_choice_button.get_selected_id()
	if idx < 0:
		_genre_pick.disabled = false
		# Pass 26 / Section 2: тёплый статус для «Новый IP» — это творческий
		# замысел, а не строка таблицы. Подчёркиваем «моё детище».
		_ip_status_label.text = "Новый IP — твой замысел с чистого листа."
		if _genre_lock_label != null:
			_genre_lock_label.visible = false
		# Title placeholder: для нового IP подсказываем «дай имя своему проекту».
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
	# Подсветим жанр серии в picker'е, чтобы было видно.
	var ids: Array = ContentLoader.genre_ids()
	var genre_name: String = ""
	for i in ids.size():
		if String(ids[i]) == String(s.get("genre_id", "")):
			_genre_pick.select(i)
			genre_name = ContentLoader.get_genre(ids[i]).get("name", String(ids[i]))
			break
	var weight: float = float(s.get("weight", 0.0))
	var bonus: float = clampf((weight - 50.0) * 0.5, 0.0, 100.0)
	# Pass 26 / Section 2: тёплая фраза вместо «жанр зафиксирован. Бонус хайпа +N».
	_ip_status_label.text = "Продолжение «%s» — жанр серии. Фанаты уже ждут (+%.0f к хайпу)." % [s.get("name", "?"), bonus]
	# Title placeholder: для сиквела показываем будущее название серии.
	if _title_input != null and _title_input.text.strip_edges() == "":
		var franchise_id: String = String(s.get("id", ""))
		if franchise_id != "":
			_title_input.placeholder_text = FranchiseManager.next_sequel_title(franchise_id)
		else:
			_title_input.placeholder_text = "%s %s" % [s.get("name", "?"), _roman_numeral(int(s.get("release_count", 0)) + 1)]
	# Проход 6 / Этап 3c: показать объяснение блокировки под picker'ом жанра.
	# Игрок должен понять: (а) жанр залочен, (б) почему, (в) как разлочить.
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
	# Проход 2 / Этап 5 (Артдир): Tier 0 — только home_pc.
	var available: Array[String] = _visible_console_ids()
	# Pass 30.1 — paint a console icon (platform form factor) next to the name.
	var console_icon_style: int = IconAtlas.style_for_era(String(EraManager.current_era().get("id", "")))
	_fill_option_button(_console_pick, available,
		func(id): return ContentLoader.get_console(id).get("name", id),
		func(id): return IconAtlas.icon_for_console(String(id), console_icon_style))
	# Проход 2 / Этап 3 (Артдир): после era-wash refill console — переcчитать color-dots.
	if _picker_hint_label != null:
		_refresh_picker_colors()


# =============================================================================
# Проход 2 / Этап 3 (Артдир): цветовая маркировка комбинаций genre × theme × console.
# Источник bias'ов: themes.json (genre_fit), consoles.json (genre_bias).
# Хелпер Colors.for_fit маппит multiplier → LIME_2 / INK_FAINT / MUSTARD_2.
# =============================================================================

# Фабрика мини-иконки для item'а OptionButton — ColorRect 10×10 → ImageTexture.
func _make_fit_icon(color: Color) -> ImageTexture:
	var img: Image = Image.create(10, 10, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


# Bias для жанра в комбинации с темой / консолью.
# Если bias не определён в данных — возвращаем 1.0 (нейтрально).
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


# Текущий выбор каждого picker'а — id, либо "" если не выбран / out of range.
func _current_genre_id() -> String:
	return _selected_id(_genre_pick, _visible_genre_ids())


func _current_theme_id() -> String:
	return _selected_id(_theme_pick, _visible_theme_ids())


func _current_console_id() -> String:
	return _selected_id(_console_pick, _visible_console_ids())


# Callback из OptionButton.item_selected — обновляет anchor и пересчитывает
# color-dots двух других picker'ов.
func _on_picker_item_selected(_idx: int, picker_kind: String) -> void:
	_picker_anchor = picker_kind
	_refresh_picker_colors()
	# Перетекание в БЮДЖЕТ — выбор повлияет на прогноз.
	_mark_budget_dirty()


# Главный пересчёт color-dots всех 3 picker'ов по anchor'у. Anchor = тот,
# который игрок изменил последним. Если anchor пуст — anchor = genre по
# дефолту (item 0 picker'а уже выбран после _fill_option_button).
func _refresh_picker_colors() -> void:
	if _genre_pick == null or _theme_pick == null or _console_pick == null:
		return
	var genre_id: String = _current_genre_id()
	var theme_id: String = _current_theme_id()
	var console_id: String = _current_console_id()
	# Anchor decision tree:
	# - genre — красим themes (по theme×genre) и consoles (по console×genre).
	# - theme — красим genres (по theme×genre) и consoles (по console×genre, тема не повлияет).
	# - console — красим genres (по console×genre); темы оставляем серыми.
	# - "" (старт) — anchor = genre по дефолту.
	var anchor: String = _picker_anchor if _picker_anchor != "" else "genre"
	# --- Genres ---
	# Проход 2 / Этап 5 (Артдир): item-индексы в OptionButton — это отфильтрованный
	# Tier 0 список. Iterate по той же выборке что и в _fill_choices, иначе
	# set_item_icon уйдёт за границы и упадёт.
	var genre_ids: Array = _visible_genre_ids()
	for i in genre_ids.size():
		var gid: String = String(genre_ids[i])
		var bias: float = 1.0
		match anchor:
			"theme":
				bias = _theme_genre_bias(theme_id, gid)
			"console":
				bias = _console_genre_bias(console_id, gid)
			_: # genre — сам себя не красим, нейтрально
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
			_: # theme — нейтрально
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
	# Hint-label обновляется после раскраски.
	_update_picker_hint()


# Словесная подсказка под picker'ами — без чисел и процентов.
# Тон — инструкция, не упрёк («Выберите …»), и без слова «плохо» — в данных
# отрицательных bias'ов нет, серый = нейтрально, не «плохо».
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


# Проход 5 / Этап 1: применяет tutorial-флаги к visibility'и UI-узлов.
# «Студия» (кнопка) — видна всегда с Tier 0; внутри drawer'а недоступные разделы
# показывают заглушку «откроется после первого релиза».
# Найм в «Команде» открывается через tutorial_hiring_open — секция visible/hidden.
# Вызывается из _show_setup_panel и после release-unlock каскада.
func _refresh_tutorial_unlocks() -> void:
	# Pass 26 / Section 6: найм видим с первого дня — Антон в плейтесте увидел
	# регресс «нанять не дают, команда=1». Идея «моя студия растёт» требует
	# видимого канала найма с самого начала, не после первого релиза.
	if _hire_section_wrap != null:
		_hire_section_wrap.visible = true
	# 2. HUD-кнопка «Студия» — видна всегда (Проход 5 Этап 1: не прячем, недоступные
	#    разделы показываем с пометкой внутри drawer'а).
	if _hud_upgrades_btn != null:
		_hud_upgrades_btn.visible = true
	# 3. Кнопка «Новый проект» — disabled/enabled по наличию активного проекта.
	_refresh_new_project_btn_state()
	# 3b. Кнопка «Команда» — disabled в Tier 0, enabled после первого релиза.
	_refresh_team_btn_state()
	# Pass 26 / Section 2: все пресеты фокуса видны с первого проекта —
	# игрок чувствует выбор, не форму. Custom toggle тоже открыт сразу,
	# даёт тонкий контроль для тех, кто хочет.
	# Pass 27 / Section 3: пресеты теперь era-aware (3 в Заре / 5 с 16-бит).
	# Раньше unconditionally показывали "gameplay" / "art_sound" — в Заре их
	# нет, проверяем по факту наличия в _focus_preset_buttons.
	for preset_id in _focus_preset_buttons.keys():
		var card: PanelContainer = _focus_preset_buttons[preset_id]
		if card != null:
			card.visible = true
	if _focus_custom_toggle_btn != null:
		_focus_custom_toggle_btn.visible = true
	# 6. Студия: заглушки Tier 0 для маркетинга и разблокировок.
	_refresh_studio_tier0_notices()


# Проход 5 / Этап 1: показывает/скрывает заглушки «откроется после первого релиза»
# в drawer «Студия» для маркетинга и разблокировок.
func _refresh_studio_tier0_notices() -> void:
	var upgrades_open: bool = GameState.tutorial_upgrades_open
	if _studio_marketing_wrap != null:
		var notice: Node = _studio_marketing_wrap.find_child("Tier0Notice", false, false)
		if notice != null:
			notice.visible = not upgrades_open
		# mk_row — 2-й child (index 1); показываем только когда upgrades открыты.
		if _studio_marketing_wrap.get_child_count() > 1:
			var mk_row: Node = _studio_marketing_wrap.get_child(1)
			if mk_row != null:
				mk_row.visible = upgrades_open
	if _studio_unlocks_wrap != null:
		var notice: Node = _studio_unlocks_wrap.find_child("Tier0Notice", false, false)
		if notice != null:
			notice.visible = not upgrades_open
		# unlocks_scroll — 2-й child (index 1).
		if _studio_unlocks_wrap.get_child_count() > 1:
			var unlocks_scroll: Node = _studio_unlocks_wrap.get_child(1)
			if unlocks_scroll != null:
				unlocks_scroll.visible = upgrades_open


# --- панели ---

func _show_setup_panel() -> void:
	# Возврат на главную тему (если приходим из пролога/финала).
	theme = _theme_main
	_bg_rect.color = Colors.PAPER
	_root_vbox.visible = true
	if _prologue_panel_wrap != null: _prologue_panel_wrap.visible = false
	if _finale_panel_wrap != null: _finale_panel_wrap.visible = false
	# P2-ревью Редактора: сбрасываем счётчик непрочитанных в журнале при первом
	# показе основного UI. Иначе игрок видит badge `5+` от системных _log() и
	# логов пролога ещё до того как сделал хоть одно действие.
	_log_unread_count = 0
	_refresh_log_badge()
	# Проход 2 / Этап 2: cards в hidden_storage / drawer'ах — visibility
	# контролируется через drawer.visible, а не card.visible. Карточки остаются
	# visible=true для refresh-функций. Events-card — в правой ленте.
	_setup_panel_card.visible = true
	_dev_panel_card.visible = true   # внутри project-modal
	_events_panel_card.visible = true
	_team_panel_card.visible = true
	_upgrades_panel_card.visible = true
	if _studio_panel_card != null: _studio_panel_card.visible = true
	# Проход 2 / Этап 5 (Артдир): полный rebuild picker'ов через _fill_choices,
	# а не только _refill_consoles. _fill_choices учитывает все 3 фильтра (genres,
	# themes, console) — после релиза снимет TIER 0 целиком одним вызовом.
	_fill_choices()
	_refill_ip_choices()
	_rebuild_hire_list()
	_rebuild_upgrades()
	_rebuild_team_panel()
	# Pass 27 / Section 3: проверяем что era-aware focus UI соответствует текущей
	# эпохе. При первом релизе или auto-bump эры — пересоберём блок (3↔5 слайдеров).
	_rebuild_focus_section_for_era()
	# Проход 2 / Этап 5 (Артдир): применить tutorial-visibility ко всем секциям.
	_refresh_tutorial_unlocks()
	# P9 Задача 4 этап 2: первое касание setup-формы после пролога — onboarding hint.
	# Задержка 5с — после этапа 1 (`Нажми ▶ — время пойдёт`) даём пройти.
	# Single-shot. Не показывается если игрок дошёл сюда не через пролог (но тогда
	# и сам setup редко первый).
	if not _onboarding_setup_shown and _root_vbox.visible:
		_onboarding_setup_shown = true
		get_tree().create_timer(5.0).timeout.connect(func():
			_show_toast("Реп 30 в HUD — нажми «📋 Новый проект» в HUD сверху.", "info"))


func _show_dev_panel() -> void:
	_root_vbox.visible = true
	# Проход 2 / Этап 2: setup и dev cards живут в drawer / modal, не в layout.
	# Visible=true чтобы refresh-функции работали. Открытие — через HUD-кнопку.
	_setup_panel_card.visible = true
	_dev_panel_card.visible = true
	_events_panel_card.visible = true
	_team_panel_card.visible = true
	_upgrades_panel_card.visible = true
	if _studio_panel_card != null: _studio_panel_card.visible = true
	_refresh_stage_bars()
	# Проход 4 / Этап 3: обновляем факторы влияния «за что» — фокус ↔ жанр,
	# навыки команды, тренд платформы. Видно в project_modal вместе со стадиями.
	_refresh_project_factors()
	# Проход 10 / Этап 1: подтягиваем live-focus слайдеры под текущий проект и
	# показываем сам блок. При повторных открытиях project_modal — слайдеры
	# отражают актуальные focus_weights (включая последние правки игрока).
	_refresh_live_focus_sliders()
	# P12 #14: кнопка адаптируется под состояние проекта.
	# Готов → «Выпустить игру», enabled. Не готов → «Применить и закрыть», enabled.
	# Убираем disabled-состояние — крестик единственный exit воспринимался как «отмена».
	var _proj: Project = GameState.current_project
	if _proj != null and _proj.is_finished() and not _proj.is_released:
		_release_button.text = "Выпустить игру"
		_release_button.disabled = false
	else:
		_release_button.text = "Применить и закрыть"
		_release_button.disabled = false


# --- старт проекта ---

func _on_focus_changed(_value: float, stage: String) -> void:
	# P12 #13: нормализация — сумма 4 слайдеров = 1.0.
	# При ручном изменении пересчитываем остальные 3 пропорционально их текущим значениям.
	# Guard _focus_preset_internal_change исключает рекурсию при programmatic-записи.
	if not _focus_preset_internal_change:
		_normalize_focus_sliders(stage)
	var label: Label = _focus_value_labels.get(stage)
	if label != null:
		label.text = "%.2f" % _focus_sliders[stage].value
	# P9 Задача 2: ручное двигание слайдера → deselect активного пресета.
	# Programmatic-изменения (через _apply_focus_preset) исключаем guard'ом.
	if not _focus_preset_internal_change and _focus_preset_active != "":
		_focus_preset_active = ""
		_refresh_focus_preset_styles()
	# P4: пересчёт прогноза БЮДЖЕТ — через debounce 200ms.
	_mark_budget_dirty()


# P12 #13: нормализация setup-drawer фокус-слайдеров — сумма = 1.0.
# changed_stage — стадия которую тащил игрок; её значение не меняем.
# Остальные 3 пересчитываем пропорционально их текущим значениям.
# Если sum_others == 0 — делим оставшееся поровну.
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


# Проход 10 / Этап 1 (вовлечённость разработки, 2026-05-25):
# Live-focus слайдер в project_modal — игрок тянет долю стадии по ходу разработки.
# Не путать со setup-drawer'овским _on_focus_changed (тот для старта проекта).
#
# Поток:
#   user drag → value_changed → этот метод → Project.set_focus(stage, value)
#   → set_focus pro-rata пересчитывает остальные 3 веса → emit focus_changed
#   → _on_project_focus_changed синхронизирует слайдеры остальных стадий + labels
#   + обновляет _project_focus_label и _refresh_project_factors.
#
# Guard _live_focus_internal_change: когда set_focus pro-rata перетягивает
# «другие» слайдеры через _sync_live_focus_sliders_from_project, их value_changed
# не должен снова вызвать set_focus (это сломало бы pro-rata математику).
func _on_live_focus_changed(value: float, stage: String) -> void:
	if _live_focus_internal_change:
		return
	var project: Project = GameState.current_project
	if project == null or project.is_released:
		return
	project.set_focus(stage, value)


# Проход 10 / Этап 1: подтягиваем UI-слайдеры под актуальные focus_weights проекта.
# Вызывается:
#   • при показе _dev_panel (через _refresh_live_focus_sliders)
#   • из _on_project_focus_changed (когда set_focus pro-rata изменил остальные веса)
#   • при старте нового проекта (_on_project_started — _show_dev_panel зовёт)
#
# Guard _live_focus_internal_change блокирует _on_live_focus_changed на время
# programmatic-обновления — иначе set_focus(art, 0.166) → pro-rata пересчёт →
# set_focus(design, ...) и цепочка ломается.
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
		# Подписка идемпотентна — повторное открытие модала не плодит коннект.
		if not project.focus_changed.is_connected(_on_project_focus_changed):
			project.focus_changed.connect(_on_project_focus_changed)
		_sync_live_focus_sliders_from_project()


func _collect_focus_weights() -> Dictionary:
	var out: Dictionary = {}
	for stage in STAGES:
		out[stage] = _focus_sliders[stage].value
	# Pass 27 / Section 3 — UI-shadow weights от слотов «Сюжет» и «Мир»
	# (доступны только с 16-бит). Лёгкий байас, нормируется внутри
	# Project._normalize_focus → не ломает балансовое ядро.
	#   Сюжет → design ×(1 + 0.3 × emphasis)
	#   Мир   → art    ×(1 + 0.3 × emphasis)
	if _focus_meta_story_emphasis > 0.0:
		out["design"] = float(out.get("design", 0.0)) * (1.0 + 0.3 * _focus_meta_story_emphasis)
	if _focus_meta_world_emphasis > 0.0:
		out["art"] = float(out.get("art", 0.0)) * (1.0 + 0.3 * _focus_meta_world_emphasis)
	return out


func _on_start_pressed() -> void:
	# Проход 2 / Этап 5 (Артдир): index'ы _genre_pick/_theme_pick/_console_pick
	# соотносятся с _visible_* списками (Tier 0 фильтр), не с полным ContentLoader.
	var genre_id: String = _selected_id(_genre_pick, _visible_genre_ids())
	var theme_id: String = _selected_id(_theme_pick, _visible_theme_ids())
	var available_consoles: Array[String] = _visible_console_ids()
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
	# Проход 4 / Этап 2: читаем название из поля ввода; fallback на автоген если пусто.
	# Сиквелы именуются через FranchiseManager.next_sequel_title — title здесь
	# передаётся как «base», но start_project его заменяет через effective_title.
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


# --- разработка ---

# P15-B: трекер проектов, для которых промо уже распределено.
var _promo_distributed_projects: Array[String] = []

func _on_release_pressed() -> void:
	var project: Project = GameState.current_project
	# P12 #14: кнопка в режиме «Применить и закрыть» когда проект не готов.
	if project == null or not project.is_finished() or project.is_released:
		_close_project_modal()
		return
	if not ReleaseManager.can_release(project):
		return
	# P15-B: если промо ещё не распределено для этого проекта — показываем модал.
	var proj_key: String = project.title
	if not _promo_distributed_projects.has(proj_key):
		# Не показываем дубль.
		for child in get_children():
			if child is PressDistributionModal:
				return
		var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
		# P19-B Разрыв 2: передаём franchise_id для goodwill при confirm.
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
			# Сохраняем recipients в GameState (поле promo_recipients на project или глобально).
			if GameState.has_method("set_promo_recipients"):
				GameState.set_promo_recipients(recipients)
			else:
				# Просто записываем в project metadata.
				if GameState.current_project != null:
					GameState.current_project.set_meta("promo_recipients", recipients)
			# P17-C: после distribution → editions modal.
			_open_editions_modal(project)
		)
		return
	# P17-C: прямо к editions modal (promo уже распределено).
	_open_editions_modal(project)


# P17-C: трекер проектов, для которых editions уже выбраны.
var _editions_selected_projects: Array[String] = []
# P17-C: preload чтобы EditionsModal был доступен без editor-scan кеша.
const _EditionsModalScript = preload("res://scripts/ui/editions_modal.gd")


# P17-C: открыть EditionsModal между distribution и release.
# Если editions уже выбраны для этого проекта — сразу релиз.
func _open_editions_modal(project: Project) -> void:
	if project == null or project.is_released:
		return
	var proj_key: String = project.title
	if _editions_selected_projects.has(proj_key):
		_do_release(project)
		return
	# Не показываем дубль.
	for child in get_children():
		if child.get_script() == _EditionsModalScript:
			return
	var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	# Проверяем активный контракт издателя (P17-A — publisher_trolls).
	# Если поле не существует ещё — graceful fallback.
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
		# Записываем выбор в project.editions.
		if GameState.current_project != null:
			GameState.current_project.editions = editions.duplicate()
		elif project != null:
			project.editions = editions.duplicate()
		_do_release(project)
	)


# Фактический релиз — вынесен из _on_release_pressed для вызова после distribution modal.
func _do_release(project: Project) -> void:
	if project == null or project.is_released:
		return
	var rating_breakdown: Dictionary = PressRating.breakdown(project)
	# P18-C: собираем breakdown критиков ДО вызова ReleaseManager.release(),
	# т.к. release() вызывает CriticsManager.clear_promo_for() и промо-данные исчезнут.
	var cinematic_critics: Array = CriticsManager.evaluate_with_breakdown(project)
	# P5: snapshot статов ДО релиза — потом считаем delta для модала.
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
	# Проход 4 / Этап 1: правило auto-close-after-action. После нажатия «Выпустить
	# игру» закрываем project_modal перед тем как открыть release_modal. Раньше
	# project_modal оставался поверх release_modal'а (жалоба Антона — «окно не
	# закрылось, только крестик»).
	if _project_modal_visible:
		_close_project_modal()
	# P5 Задача 1: открываем release-modal с собранными эффектами.
	var effects: Dictionary = {
		"rep_delta": GameState.reputation - rep_before,
		"fan_delta": GameState.fanbase - fan_before,
		"hype_at_release": hype_at_release,
		"prestige_delta": GameState.prestige_points - prestige_before,
	}
	# P18-C: cinematic press review — показываем если есть критики с промо-копией.
	# Фильтруем: только had_promo == true. Settings проверяет порог score.
	var promo_critics: Array = []
	for entry in cinematic_critics:
		if bool(entry.get("had_promo", false)):
			promo_critics.append(entry)
	if not promo_critics.is_empty() and SettingsManager.cinematic_enabled_for_score(released.rating):
		_show_cinematic_sequence(promo_critics, project, released, effects)
	else:
		_show_release_modal(released, project, effects)
	_show_setup_panel()


# P18-C: последовательный показ cinematic-рецензий (один критик за раз).
# После всех — открывает release_modal.
func _show_cinematic_sequence(critics_queue: Array, project: Project, released: ReleasedGame, effects: Dictionary) -> void:
	if critics_queue.is_empty():
		_show_release_modal(released, project, effects)
		return
	var entry: Dictionary = critics_queue[0]
	var remaining: Array = critics_queue.slice(1)
	# Не показываем дубль.
	for child in get_children():
		if child is CinematicReview:
			return
	var cin := CinematicReview.new()
	add_child(cin)
	cin.populate(entry, project)
	cin.appear()
	# finished → следующий критик через короткую паузу.
	cin.finished.connect(func():
		get_tree().create_timer(0.3).timeout.connect(func():
			_show_cinematic_sequence(remaining, project, released, effects)))
	# skipped → пропустить всю очередь, сразу к release_modal.
	cin.skipped.connect(func():
		_show_release_modal(released, project, effects))


# P20-A5: обработчик сигнала fullscreen_review_requested.
# Показывает полноэкранный газетный разворот для топ-3 рецензий релиза.
# Запускается из CriticsManager после накопления 3 рецензий (или по fallback-таймеру).
func _on_fullscreen_review_requested(critic_id: String, project: Project, score: int, full_text: String) -> void:
	# Ограничение: не открываем более 3 разворотов одновременно.
	var active_count: int = 0
	for child in get_children():
		if child is FullscreenReview:
			active_count += 1
	if active_count >= 3:
		return
	var scene: PackedScene = load("res://scenes/ui/press/fullscreen_review.tscn")
	if scene == null:
		push_error("P20-A5: не удалось загрузить fullscreen_review.tscn")
		return
	var instance: FullscreenReview = scene.instantiate() as FullscreenReview
	if instance == null:
		return
	add_child(instance)
	# Получаем данные критика.
	var critic_data: Dictionary = {}
	for c in GameState.critics:
		if String(c.get("id", "")) == critic_id:
			critic_data = c.duplicate()
			break
	# Добавляем publication_name.
	var pub_id: String = CriticsManager.get_publication_id(critic_id)
	critic_data["publication_name"] = _pub_display_name_for_fullscreen(pub_id)
	instance.populate(critic_data, project, score, full_text)
	instance.appear()


# Читаемое имя публикации (helper для fullscreen handler).
func _pub_display_name_for_fullscreen(pub_id: String) -> String:
	if pub_id == "" or pub_id == "unknown":
		return "Редакция"
	if ContentLoader.has_method("get_publication"):
		var pub_data: Dictionary = ContentLoader.call("get_publication", pub_id)
		var n: String = String(pub_data.get("name", ""))
		if n != "":
			return n
	return pub_id.replace("pub_", "").capitalize()


# --- найм ---

func _on_hire_pressed(candidate_id: String) -> void:
	# P9 Задача 4 этап 3 fallback: если игрок кликнул «Нанять» не наводя курсор,
	# onboarding hint всё равно должен сработать — иначе он пропустится навсегда.
	if not _onboarding_hire_hover_shown:
		_on_hire_row_first_hover()
	var hired: Employee = HiringManager.hire(candidate_id)
	if hired == null:
		_log("Найм %s не удался (нет денег или уже в команде)" % candidate_id)
		return
	_log("Нанят: %s (ЗП %.0f/нед)" % [hired.employee_name, hired.salary_per_week])
	_rebuild_hire_list()


# P20-A3: callback из HiringPile.candidate_hired — кнопка «Нанять» в карточке.
# HiringPile уже вызвал HiringManager.hire() внутри себя.
func _on_pile_candidate_hired(candidate_id: String) -> void:
	_log("Нанят через карточку-стопку: %s" % candidate_id)
	# Пересобрать плоский список — кандидат исчез из пула.
	_rebuild_hire_list()


# P20-A3: callback из HiringDropZone через group «hiring_modals».
# Вызывается когда drag-and-drop нанял кандидата — обновить UI.
func on_candidate_hired_dnd(candidate_id: String) -> void:
	_log("Нанят через drag-and-drop: %s" % candidate_id)
	_rebuild_hire_list()


func _rebuild_hire_list() -> void:
	if _hire_list == null:
		return
	# P20-A3: синхронизировать стопку-карточек с актуальным состоянием пула.
	if _hiring_pile != null and is_instance_valid(_hiring_pile):
		_hiring_pile.refresh()
	for child in _hire_list.get_children():
		child.queue_free()
	# Pass 26 / Section 6: счётчик «кандидаты ждут» — видимо, что вакансий
	# не «одна закрытая», а живой поток людей.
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
	for candidate in HiringManager.candidates():
		var id_value: String = String(candidate.get("id", ""))
		if HiringManager.is_already_hired(id_value):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", Spacing.SPACE_3)
		row.custom_minimum_size = Vector2(0, 56)
		# Аватар-портрет.
		var avatar := _make_avatar(id_value, String(candidate.get("name", "?")), 48, "")
		row.add_child(avatar)
		# P9 Задача 1: вместо сырой формулы — VBox с именем+ролью и 4 полосками D/К/А/З.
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
		# Проход 2 / Этап 1 (Артдир): autowrap, иначе name_lbl + button диктовали
		# row min ширину ~430 → левая колонка распухала до 700+.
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
		# P4/P9: tooltip — 3-абзацный (стоимость + payroll-эффект + skills/доминанта).
		# Артдир P4 Задача 2 + P9 Задача 1 §«полный tooltip».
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
		# P9 Задача 4 (этап 3): первый hover на любую row → onboarding-toast.
		if not _onboarding_hire_hover_shown:
			row.mouse_entered.connect(_on_hire_row_first_hover)
		# Метим row meta candidate_id чтобы потом обновлять кнопку без перестройки.
		row.set_meta("candidate_id", id_value)
		row.set_meta("hire_button", btn)
		_hire_list.add_child(row)
	# P3-долг: фиксируем data-hash чтобы избежать пересоздания при следующем
	# _on_money_changed если набор кандидатов не изменился.
	_hire_last_data_hash = _compute_hire_data_hash()


# P3-долг: лёгкий обход списка кандидатов для расчёта hash. Учитываем только
# id+salary (то, что определяет content row). cost зависит от salary константно
# в HiringManager.hire_cost — если salary не меняется, и cost тот же.
func _compute_hire_data_hash() -> int:
	var sig: String = ""
	for candidate in HiringManager.candidates():
		var id_v: String = String(candidate.get("id", ""))
		if HiringManager.is_already_hired(id_v):
			continue
		sig += "%s|%.2f;" % [id_v, float(candidate.get("salary", 0.0))]
	return hash(sig)


# P9 Задача 4 этап 3: первый hover на любую row кандидата → onboarding-toast.
# Single-shot: после показа _onboarding_hire_hover_shown=true и больше не дёргается.
# Также вызывается при первом клике «Нанять» (через _on_hire_pressed), чтобы
# fallback на игрока, который не hover'ил, а сразу кликнул.
func _on_hire_row_first_hover() -> void:
	if _onboarding_hire_hover_shown:
		return
	_onboarding_hire_hover_shown = true
	_show_toast("4 кандидата — твоя стартовая команда. Полоски Д/К/А/З — навыки по стадиям.", "info")


# P3-долг: лёгкий refresh кнопок «Нанять» — disabled-state по текущим деньгам,
# без пересоздания строк (сохраняет hover/focus/анимации, тяжёлые avatar
# textures не дёргаются).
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
		# Достаём актуального кандидата (могло измениться, хотя hash совпал).
		var candidate: Dictionary = {}
		for c in HiringManager.candidates():
			if String(c.get("id", "")) == cid:
				candidate = c
				break
		if candidate.is_empty():
			continue
		btn.disabled = not HiringManager.can_hire(candidate)


# --- обновление прогресса ---

func _refresh_stage_bars() -> void:
	var project: Project = GameState.current_project
	if project == null:
		return
	# Проход 2 / Этап 3 (Артдир): _project_info_label — только название и сочетание,
	# без сырого фокуса. Фокус — в _project_focus_label отдельной строкой как
	# имя пресета («Сбалансированно», «Геймплей-фокус», «свой расклад»).
	_project_info_label.text = "«%s» · %s / %s / %s" % [
		project.title,
		ContentLoader.get_genre(project.genre_id).get("name", project.genre_id),
		ContentLoader.get_theme(project.theme_id).get("name", project.theme_id),
		ContentLoader.get_console(project.console_id).get("name", project.console_id),
	]
	if _project_focus_label != null:
		_project_focus_label.text = "Фокус: %s" % _format_focus_preset_label(project.focus_weights)
	# Stage rows — основной progress + тонкий quality overlay.
	for i in STAGES.size():
		var stage: String = STAGES[i]
		var bar: ProgressBar = _stage_bars.get(stage)
		if bar != null:
			bar.value = float(project.progress.get(stage, 0.0))
		# Quality overlay — ширина пропорциональна quality/100. Шкала quality
		# 0..~100 (QUALITY_PER_SKILL=9.0 × stage_weight × N тиков). Clamp 0..1.
		var q_rect: ColorRect = _stage_quality_overlays.get(stage)
		if q_rect != null:
			var quality_ratio: float = clampf(float(project.quality.get(stage, 0.0)) / 100.0, 0.0, 1.0)
			q_rect.size = Vector2(280.0 * quality_ratio, 3)
		# Tooltip на bar_wrap — человеческая фраза, не цифра.
		var wrap: Control = _stage_bar_wraps.get(stage)
		if wrap != null:
			var prog_pct: int = int(float(project.progress.get(stage, 0.0)) * 100.0)
			var q_phrase: String = _quality_phrase(float(project.quality.get(stage, 0.0)))
			wrap.tooltip_text = "%s\nПрогресс: %d%%\nКачество: %s" % [
				STAGE_LABEL.get(stage, stage), prog_pct, q_phrase,
			]


# Словесная оценка quality 0..N → «слабо/средне/хорошо/отлично».
# Шкала quality в этом проекте: 0..~100 (QUALITY_PER_SKILL × stage_weight × ticks).
func _quality_phrase(q: float) -> String:
	if q >= 75.0:
		return "отлично"
	if q >= 50.0:
		return "хорошо"
	if q >= 25.0:
		return "средне"
	return "слабо"


# Проход 4 / Этап 3 (прозрачность): обновляет 3 строки «Что влияет на результат»
# в project_modal. Без сырых чисел — словесные пометки + цвет (LIME / MUSTARD).
# Вызывается из _show_dev_panel и _on_project_progressed. Если current_project null —
# чистит строки (модал скрыт всё равно).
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
	# P2: pulse money chip с floating delta. Payroll отдельно (_on_payroll_charged) —
	# здесь делаем pulse только для НЕ-payroll изменений. payroll_charged.emit идёт
	# СРАЗУ после money_changed.emit, и payroll-pulse выполняется тоже magenta —
	# поэтому ловим payroll: если delta < 0 и совпадает с текущим weekly_payroll —
	# pulse делается там, здесь пропускаем (один pulse на payroll, не два).
	var delta: float = value - _last_money
	_last_money = value
	_update_status()
	# P4: пересчёт runway/money state/budget при каждом изменении денег.
	_refresh_economy_ui()
	# Проход 5 / Этап 1: hire переехал в team_drawer; upgrades — в upgrades_drawer.
	# Incremental update только когда соответствующий drawer открыт.
	if _team_drawer_visible:
		# P3-долг: incremental update найм-секции.
		var new_hire_hash: int = _compute_hire_data_hash()
		if new_hire_hash == _hire_last_data_hash:
			_refresh_hire_button_states()
		else:
			_rebuild_hire_list()  # обновит _hire_last_data_hash внутри
	if _upgrades_drawer_visible:
		var new_upg_hash: int = _compute_upgrades_data_hash()
		if new_upg_hash == _upgrades_last_data_hash:
			_refresh_upgrades_button_states()
		else:
			_rebuild_upgrades()  # обновит _upgrades_last_data_hash внутри
	if absf(delta) < 1.0:
		return
	# Если delta = -weekly_payroll(team) → это payroll, отдадим pulse handler'у payroll.
	if delta < 0.0 and not GameState.team.is_empty():
		var payroll: float = TeamManager.weekly_payroll(GameState.team)
		if payroll > 0.0 and is_equal_approx(delta, -payroll):
			return
	_pulse_chip(_hud_money_chip, _hud_money_label, delta, true)


func _on_project_started(project: Project) -> void:
	_show_dev_panel()
	# Проход 10 / Этап 1: подписываемся на live-focus_changed нового проекта.
	# RefCounted Project пересоздаётся на каждом старте, так что подписка одноразовая
	# на инстанс. Disconnect перед reconnect не нужен — старый Project уже не
	# существует к этому моменту (GameState.current_project перезаписан).
	if project != null and not project.focus_changed.is_connected(_on_project_focus_changed):
		project.focus_changed.connect(_on_project_focus_changed)
	# Проход 5 / Этап 1: проект начат — кнопка «Новый проект» становится disabled.
	_refresh_new_project_btn_state()
	# Закрываем drawer «Новый проект» если он открыт.
	if _setup_drawer_visible:
		_setup_drawer_visible = false
		if _setup_drawer != null:
			_setup_drawer.visible = false
	# P2: toast info + flash ПРОЕКТ + reset milestone-кэш + caption.
	var genre_name: String = ContentLoader.get_genre(project.genre_id).get("name", project.genre_id)
	var theme_name: String = ContentLoader.get_theme(project.theme_id).get("name", project.theme_id)
	var console_name: String = ContentLoader.get_console(project.console_id).get("name", project.console_id)
	_show_toast("Старт: %s (%s/%s/%s)" % [project.title, genre_name, theme_name, console_name], "info")
	_flash_card(_dev_panel_card, false)
	_last_progress_milestone = 0.0
	_last_hype_risk = ""
	# Проход 4 / Этап 1: сброс single-shot флага auto-pop project_modal на новый проект.
	_project_finished_modal_shown = false
	# Проход 4 / Этап 2: сбрасываем поле названия и обновляем placeholder под
	# следующий номер проекта (GameState.released_games ещё не обновлён на этот,
	# но released_games.size() + 1 уже = номер следующего).
	if _title_input != null:
		_title_input.text = ""
		_title_input.placeholder_text = "Проект #%d" % (GameState.released_games.size() + 1)
	_update_studio_caption()
	# P4 Задача 4: явный toast про стартовый взнос — «прозрачная связь $1000 → $30k».
	var forecast: Dictionary = EconomyForecast.predict_remaining(project, GameState.team)
	var total_est: int = int(forecast.get("remaining_cost", 0)) + int(ProjectManager.PROJECT_START_COST)
	_show_toast("Стартовый взнос $ %d — оплачен. Полный бюджет ~$ %s" % [
		int(ProjectManager.PROJECT_START_COST), _format_money(total_est)
	], "info")


func _on_project_progressed(project: Project) -> void:
	_refresh_stage_bars()
	# Проход 4 / Этап 3: «за что» — пересчёт каждый tick: команда могла поменяться,
	# фокус игрок мог переключить пресет, тренд платформы стабилен но кнопка
	# к нему привязана. Тяжёлой работы нет — 3 dict-чтения и 4 cycle по стадиям.
	_refresh_project_factors()
	_update_status()
	# P2: milestone flash на 25%/50%/75%/100%. Считаем средний progress.
	if project != null:
		var total_progress: float = 0.0
		for stage in STAGES:
			total_progress += float(project.progress.get(stage, 0.0))
		var avg_progress: float = total_progress / float(STAGES.size())
		var milestones: Array[float] = [0.25, 0.5, 0.75, 1.0]
		for m in milestones:
			if avg_progress >= m and _last_progress_milestone < m:
				# Flash + bg-pulse на 100% (это «готов к релизу»).
				_flash_card(_dev_panel_card, m >= 1.0)
				_last_progress_milestone = m
				break
		# P5 Задача 3: enable release button когда проект готов.
		# Раньше включалось из _on_next_week_pressed — теперь автоматически
		# каждый tick (release-кнопка слышит готовность).
		# P12 #2: guard is_released — ReleaseManager.release() может эмитить
		# project_progressed ещё раз до обнуления current_project, тогда
		# _maybe_auto_pop_project_modal открыл бы project_modal поверх release_modal.
		if project.is_finished() and not project.is_released:
			# P12 #14: синхронизируем текст кнопки при смене состояния.
			_release_button.text = "Выпустить игру"
			_release_button.disabled = false
			# Проход 4 / Этап 1: значимый модал всплывает сам. Проект готов к релизу
			# (все 4 стадии >= 1.0) — поднимаем project_modal автоматически. Игра
			# подсказывает момент релиза, а не ждёт пока игрок догадается кликать
			# по плакату («режиссёр темпа» из p2-produmka-opyta).
			_maybe_auto_pop_project_modal()
	_update_studio_caption()


# Проход 4 / Этап 1: ловит момент готовности проекта и автоподнимает project_modal.
# Гарды:
#   • _project_finished_modal_shown — single-shot за партию проекта (сбрасывается
#     в _on_project_started). Если игрок закрыл модал — не лезем повторно.
#   • уже открытый project_modal — повторно не открываем.
#   • открыт другой полноэкранный модал (event/release/endgame/finale) — не
#     перебиваем его, ждём пока он закроется (release не происходит когда такие
#     модалы открыты — у них modal-pause, project_progressed не эмитится; но
#     EmployeeModal не паузит время, его перебивать тоже не стоит).
func _maybe_auto_pop_project_modal() -> void:
	if _project_finished_modal_shown:
		return
	if _project_modal != null and is_instance_valid(_project_modal) and _project_modal.visible:
		_project_finished_modal_shown = true
		return
	for child in get_children():
		if child is EmployeeModal or child is EventModal or child is ReleaseModal \
				or child is EndgameAnnouncementModal or child is FinaleCurtainModal:
			# Откладываем — подключимся когда тот закроется. Возвращаемся без
			# выставления флага, чтобы следующий tick попробовал снова. (В реальной
			# игре project_progressed эмитится только в tick'е, а модалы с pause
			# tick'и блокируют — значит другой модал быстро закроется и проект
			# вернётся в _on_project_progressed уже без перебивки.)
			return
	_project_finished_modal_shown = true
	_show_project_modal()
	# Поясняющий toast — игрок сразу понимает «почему окно само открылось».
	_show_toast("Проект готов. Выпускай.", "success")


func _on_project_released(rg: ReleasedGame) -> void:
	_update_status()
	# Проход 5 / Этап 1: игра выпущена — проекта нет, кнопка «Новый проект» снова активна.
	_refresh_new_project_btn_state()
	# P5 §«Передача Внуку»: success toast убран — релиз-модал теперь сам несёт
	# отрисованный момент-выплату (rating + sales + effects + плакат → полка
	# + купюры). Flash на ПРОЕКТ остаётся как «закрыли карточку».
	# Pulse статов прилетит сам через прилетающие money_changed/
	# reputation_changed/fanbase_changed signals — отдельный код не нужен.
	if rg != null:
		_flash_card(_dev_panel_card, true)
		# P20-A2 / Слой 2 — confetti на релизе. Палитра: accent от рейтинга.
		var p20a2_accent: Color = Colors.MUSTARD
		if rg != null and "rating" in rg:
			p20a2_accent = Colors.for_rating(int(rg.rating))
		ContextAnimations.play_release_celebration(self, p20a2_accent)
	_last_progress_milestone = 0.0
	_last_hype_risk = ""
	# Проход 10 / Этап 1: после релиза live-focus бесполезен (проект больше не
	# тикает) — скрываем блок. Setup-drawer на следующий проект использует свой
	# отдельный _focus_sliders/_focus_preset_buttons (не связаны с live-блоком).
	if _live_focus_block != null:
		_live_focus_block.visible = false
	_update_studio_caption()


func _on_team_changed() -> void:
	_update_status()
	if _dev_panel_card.visible:
		_refresh_stage_bars()
		# Проход 4 / Этап 3: смена состава команды меняет «сильные/слабые стороны».
		_refresh_project_factors()
	if _upgrades_panel_card != null and _upgrades_panel_card.visible:
		_rebuild_upgrades()
	_rebuild_team_panel()
	# P4: payroll меняется при найме/уходе → пересчёт runway и БЮДЖЕТА.
	_refresh_economy_ui()
	# P2: детект нового сотрудника (через сравнение с _last_team_ids).
	var current_ids: Array[String] = []
	for emp in GameState.team:
		current_ids.append(emp.id)
	# Найти добавленных (есть в current, нет в last).
	var added: Array[String] = []
	for id in current_ids:
		if not _last_team_ids.has(id):
			added.append(id)
	# Toast про найм + flash card. Реакция в studio_room происходит через свой
	# обработчик team_changed (там — pop-in аватара).
	for id in added:
		var emp: Employee = GameState.find_employee(id)
		if emp != null:
			# Подбираем «роль» по доминирующему скиллу.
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
# P9 Задача 1: визуальный паттерн D/К/А/З вместо сырых формул
# `d=0.30 c=0.30 a=0.30 s=0.30 (ЗП 850)` в кандидатах и training-list.
# =============================================================================

# Возвращает доминирующую стадию по словарю skills (для роли + tooltip).
func _dominant_stage_for_skills(skills: Dictionary) -> String:
	var best_stage: String = "design"
	var best_value: float = -1.0
	for stage in STAGES:
		var v: float = float(skills.get(stage, 0.0))
		if v > best_value:
			best_value = v
			best_stage = stage
	return best_stage


# Словесная роль по словарю skills (универсал / дизайнер / программист / художник / звуковик).
# Та же логика что у `_role_hint_for_employee`, но работает с Dictionary (для кандидатов).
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


# Полоска D/К/А/З: 4 mini-bar (28×4 px каждая) + подпись-глиф под каждой.
# Длина fill = skill × 28 пикс (округление к int), цвет fill = Colors.for_stage.
# bg track — Colors.PAPER_3. Возвращает HBoxContainer для вставки в row.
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
		# Bar: фиксированный размер 28×4px. Track + fill (left-aligned).
		var bar_wrap := Control.new()
		bar_wrap.custom_minimum_size = Vector2(_SKILL_BAR_WIDTH, _SKILL_BAR_HEIGHT)
		bar_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Track — серый фон полоски.
		var track := ColorRect.new()
		track.color = Colors.PAPER_3
		track.size = Vector2(_SKILL_BAR_WIDTH, _SKILL_BAR_HEIGHT)
		track.set_anchors_preset(Control.PRESET_FULL_RECT)
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_wrap.add_child(track)
		# Fill — цветной отрезок шириной skill × 28.
		var skill_value: float = clampf(float(skills.get(stage, 0.0)), 0.0, 1.0)
		var fill_width: int = int(round(skill_value * float(_SKILL_BAR_WIDTH)))
		if skill_value > 0.0 and fill_width < 1:
			fill_width = 1  # минимум 1px — микро-навык всё ещё виден
		if fill_width > 0:
			var fill := ColorRect.new()
			fill.color = Colors.for_stage(stage)
			fill.size = Vector2(fill_width, _SKILL_BAR_HEIGHT)
			fill.position = Vector2.ZERO
			fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar_wrap.add_child(fill)
		pair.add_child(bar_wrap)
		# Глиф «Д20» / «К50» / «А30» / «З40» под полоской — буква + число (skill×100).
		# P12 #6: число рядом с буквой — кандидаты перестают быть «одинаковыми на глаз».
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


# Inline-форматирование скиллов для tooltip найма:
# "дизайн 0.80 / код 0.40 / арт 0.30 / звук 0.20".
func _format_skills_inline(skills: Dictionary) -> String:
	var parts: Array[String] = []
	for stage in STAGES:
		var name_l: String = String(STAGE_LABEL.get(stage, stage)).to_lower()
		parts.append("%s %.2f" % [name_l, float(skills.get(stage, 0.0))])
	return " / ".join(parts)


# Словесная характеристика силы кандидата по доминанте — для tooltip.
func _strength_phrase(skills: Dictionary, dominant: String) -> String:
	var v: float = float(skills.get(dominant, 0.0))
	if v >= 0.75:
		return "Сильная карта"
	if v >= 0.55:
		return "Средняя карта"
	return "Универсал, но без явной сильной стороны"


func _on_payroll_charged(amount: float, week: int) -> void:
	_log("Неделя %d: payroll −%.0f$" % [week, amount])
	# P2-ревью Редактора: payroll НЕ пульсирует — это ожидаемый еженедельный расход,
	# не «событие». Иначе HUD ловит magenta каждую неделю и игрок учится игнорировать
	# его. Money chip обновится молча через `_on_money_changed` от GameState.spend_money.


func _on_morale_changed(employee: Employee, delta: float, reason: String) -> void:
	if absf(delta) >= 1.0:
		_log("Мораль %s: %+.1f (%s) → %.0f" % [employee.employee_name, delta, reason, employee.morale])
	# При смене морали обновляем строки сотрудников.
	if _upgrades_panel_card != null and _upgrades_panel_card.visible:
		_rebuild_upgrades()
	# P10-B2: incremental update вместо полного rebuild. Раньше каждое morale_changed
	# дёргало queue_free + recreate всех 6 строк. Теперь — только morale_lbl этого emp.
	_update_team_panel_morale(employee.id)
	# P2: на pулсе морали — flash КОМАНДА (border) + pulse строки сотрудника.
	if absf(delta) >= 1.0:
		_flash_card(_team_panel_card, false)
		# Pulse morale chip конкретного сотрудника (теперь chip сохраняется, не пересоздаётся).
		var chip: PanelContainer = _team_morale_chips.get(employee.id)
		if chip != null and is_instance_valid(chip):
			# P10-B2: morale_lbl теперь стабильный (chip не пересоздаётся),
			# берём через meta — не зависит от первого child.
			var lbl_morale: Label = chip.get_meta("morale_lbl") if chip.has_meta("morale_lbl") else (chip.get_child(0) as Label)
			_pulse_chip(chip, lbl_morale, delta, false)
		# Большое падение/рост — toast.
		if absf(delta) >= 10.0:
			var kind: String = "success" if delta > 0.0 else "warning"
			_show_toast("Мораль %s: %+.0f" % [employee.employee_name, delta], kind)


func _on_life_event_pending(event: Dictionary) -> void:
	_log("СОБЫТИЕ: %s" % event.get("summary", ""))
	_rebuild_events_panel()
	# Проход 2 / Этап 2 (Артдир правило 7): автоматический полноэкранный модал —
	# только для 3 типов: crisis (мягкое банкротство), campaign_complete
	# (вход в эндгейм через EndgameAnnouncementModal), meta_finale_started
	# (вход в финал через FinaleCurtainModal). Все остальные — только в ленту.
	# Игрок кликает «Открыть →» сам когда готов.
	var event_type: String = String(event.get("type", ""))
	if event_type == "crisis" or event_type == "campaign_complete" or event_type == "meta_finale_started":
		_show_event_modal(event)
	else:
		# Лёгкий toast «новое событие в ленте» — чтобы игрок узнал что справа что-то появилось.
		_show_toast("Новое событие в ленте справа", "info")
	# P2: flash СОБЫТИЯ (с bg-pulse — важное событие).
	_flash_card(_events_panel_card, true)
	_update_studio_caption()


func _show_event_modal(event: Dictionary) -> void:
	# Не дублируем модал — только один активный одновременно.
	# P8: эндгейм-вход и pre-финал — отдельные специализированные модалы.
	# campaign_complete → EndgameAnnouncementModal («звон эпохи», ~5с).
	# meta_finale_started → FinaleCurtainModal (театральный занавес).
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
	# P5 Задача 3: модал паузит время через counter в TimeManager.
	TimeManager.push_modal_pause()
	modal.dismissed.connect(_on_event_modal_dismissed)
	modal.appear()


# P8 Задача 1 — «звон эпохи». EndgameAnnouncementModal сам управляет
# modal-pause через TimeManager.push/pop. На choice_selected — resolve через
# EventsManager (тот же pipeline что у обычного event_modal); endgame_started
# signal придёт из EndgameManager.apply_campaign_complete.
func _show_endgame_announcement(event: Dictionary) -> void:
	var modal := EndgameAnnouncementModal.new()
	add_child(modal)
	# Берём короткие имена целей из таблицы UI (P7 в EndgameManager хранит длинный
	# нарратив через _complete_goal summary — не подходит для preview-list).
	var goal_labels: Array = []
	for goal_id in EndgameManager.GOAL_IDS:
		goal_labels.append(_endgame_goal_short_label(goal_id))
	modal.populate(event, goal_labels)
	modal.choice_selected.connect(_on_modal_choice_selected)
	modal.dismissed.connect(_on_endgame_announcement_dismissed)
	modal.appear()


# P8 Задача 2 — «занавес перед финалом». FinaleCurtainModal — промежуточный
# момент перед entry в финал. Card в paper-2 (ещё в основной игре), bg-tween
# на финал-палитру случится в _show_finale_mode после resolve.
func _show_finale_curtain(event: Dictionary) -> void:
	var modal := FinaleCurtainModal.new()
	add_child(modal)
	modal.populate(event)
	modal.choice_selected.connect(_on_modal_choice_selected)
	modal.dismissed.connect(_on_finale_curtain_dismissed)
	modal.appear()


func _on_event_modal_dismissed() -> void:
	TimeManager.pop_modal_pause()


# Onboarding-toast после dismiss EndgameAnnouncementModal. Single-shot.
# Через 1с после dismiss — first toast, через 4с — second (опционально).
func _on_endgame_announcement_dismissed() -> void:
	if _onboarding_endgame_shown:
		return
	_onboarding_endgame_shown = true
	get_tree().create_timer(1.0).timeout.connect(func():
		_show_toast("Эндгейм — финал кампании. Цели сами выполнятся со временем; следи за прогрессом справа.", "info"))
	get_tree().create_timer(4.0).timeout.connect(func():
		_show_toast("Можно завершить партию досрочно через кнопку внизу карточки эндгейма.", "info"))


# После curtain — модал dismissed, EventsManager.resolve дёрнут choice_selected
# (uses _on_modal_choice_selected), FinaleManager.apply_choice выставит state и
# эмитнет finale_triggered → _on_finale_triggered → _show_finale_mode.
# Здесь чисто placeholder — pause/pop уже выполняет сам модал.
func _on_finale_curtain_dismissed() -> void:
	pass


func _on_modal_choice_selected(event_id: int, choice_key: String) -> void:
	# P4: для КРИЗИС.layoff — открываем sub-modal выбора сотрудника. Сам
	# EventsManager.resolve вызовется внутри picker'а после выбора игрока.
	if choice_key == "layoff":
		# Проверим что это именно crisis-событие (другие события не используют layoff).
		for ev in GameState.pending_events:
			if int(ev.get("id", -1)) == event_id and String(ev.get("type", "")) == "crisis":
				_show_layoff_picker(event_id)
				return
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
	# Проход 20.2 / S5 — Задача 13: fire_pressed → GameState.remove_employee.
	modal.fire_pressed.connect(_on_employee_modal_fire)
	# P5 Задача 3: модал паузит время через counter в TimeManager.
	TimeManager.push_modal_pause()
	modal.dismissed.connect(_on_employee_modal_dismissed)
	modal.appear()


func _on_employee_modal_dismissed() -> void:
	TimeManager.pop_modal_pause()


# Проход 20.2 / S5 — Задача 13: увольнение через EmployeeModal.
# dismissed уже вызван внутри _on_fire_pressed модала (→ pop_modal_pause).
func _on_employee_modal_fire(employee_id: String) -> void:
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return
	GameState.remove_employee(employee_id, "уволен игроком")
	_show_toast("Уволен: %s" % emp.employee_name, "warning")


# Проход 2 / Этап 2 (Артдир правило 8): клик по плакату → project-modal.
# Модал содержит _dev_panel_card (info + stage_grid + release-button).
func _on_project_poster_clicked() -> void:
	if not GameState.has_active_project():
		return
	if _project_modal != null and is_instance_valid(_project_modal) and _project_modal.visible:
		return
	_show_project_modal()


func _show_project_modal() -> void:
	# Лениво создаём model, переиспользуем при повторных открытиях.
	if _project_modal == null or not is_instance_valid(_project_modal):
		_build_project_modal()
	_project_modal_visible = true
	# P9 Этап 4: плавный fade-in (0.22с).
	_drawer_fade(_project_modal, true, null)
	_refresh_stage_bars()
	# Проход 4 / Этап 3 (прозрачность): обновляем факторы при каждом показе модала.
	# Игрок открыл модал — увидел сразу, ЗА ЧТО будет результат, до релиза.
	_refresh_project_factors()
	TimeManager.push_modal_pause()


func _build_project_modal() -> void:
	# Полноэкранный scrim + центральная card с _dev_panel_card внутри.
	_project_modal = Control.new()
	_project_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_project_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_project_modal.visible = false
	# Scrim.
	var scrim := ColorRect.new()
	scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.4)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	# Клик по scrim'у — закрывает.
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
	# Проход 7 / Этап 1: обложка разрабатываемой игры рядом с заголовком —
	# даёт «лицо» проекту ДО релиза. 48×64 хватает чтобы прочесть мотив и эпоху,
	# не распирая модал.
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
	# Перемещаем _dev_panel_card сюда. Это переиспользует существующий контент:
	# _project_info_label + _stage_grid + _release_button.
	if _dev_panel_card != null and _dev_panel_card.get_parent() != null:
		_dev_panel_card.get_parent().remove_child(_dev_panel_card)
	if _dev_panel_card != null:
		_dev_panel_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inner.add_child(_dev_panel_card)
		_dev_panel_card.visible = true
	# Перемещаем _release_button из _hidden_storage в модал (если ещё не там).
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
	# P9 Этап 4: fade-out (0.18с) → скрыть.
	_drawer_fade(_project_modal, false, null)


# =============================================================================
# P5 Задача 1+2+5+6: Release-modal + полка + купюры + onboarding.
# Артдир P5 §«Передача Внуку» правила 1-8. Оркестрация post-release:
#   t=0.0    dismissed signal от modal'а
#   t=0.0    bills flight стартует (1.28с от старта до последней)
#   t=0.0    poster→shelf flight стартует (1.0с)
#   t=1.3    в shelf проявляется новая миниатюра, time возобновляется
#   t=1.5    onboarding-toast если это первый релиз
# Всё через create_timer().timeout.connect — НЕ через await.
# =============================================================================

func _show_release_modal(rg: ReleasedGame, project: Project, effects: Dictionary) -> void:
	# Не дублируем модал.
	for child in get_children():
		if child is ReleaseModal:
			return
	var modal := ReleaseModal.new()
	add_child(modal)
	modal.populate(rg, project, effects)
	# Лямбда захватывает данные нужные для оркестрации (modal_center сделаем
	# до queue_free через get_modal_center(), плакат уже доступен сейчас).
	modal.dismissed.connect(_on_release_modal_dismissed.bind(rg))
	modal.appear()
	# Сохраним ссылку на modal для capture screen center в момент dismissed.
	modal.set_meta("rg_ref", rg)


func _on_release_modal_dismissed(rg: ReleasedGame) -> void:
	# Захватим modal_center ДО free — найдём ещё живой ReleaseModal, если есть.
	# (modal уже в fade-out внутри _dismiss; queue_free отложен до конца tween'а.)
	var modal_center: Vector2 = _hud_money_chip.get_global_rect().get_center() if _hud_money_chip != null else Vector2.ZERO
	for child in get_children():
		if child is ReleaseModal:
			var mc: Vector2 = (child as ReleaseModal).get_modal_center()
			if mc != Vector2.ZERO:
				modal_center = mc
			break
	# P5 Задача 2: запустить polёт плаката → полка.
	_animate_poster_to_shelf(rg)
	# P5 Задача 5: купюры от modal_center к money chip.
	_animate_money_flight(modal_center)
	# Проход 2 / Этап 5 (Артдир): каскад tutorial-unlocks toast'ов после 1-го
	# релиза. Поднимаем 4 флага и растягиваем поясняющие toast'ы по времени
	# (1.5/4.0/7.0/10.0с) — toast-стек 3 не переполняется, каждое сообщение
	# читается отдельно. Старый «БЮДЖЕТ слева» убран как неактуальный (БЮДЖЕТ
	# теперь chip $ в HUD, не панель в левой колонке).
	var releases: int = GameState.released_games.size()
	# Проход 4 / Этап 2: обновляем placeholder под следующий проект (#N+1).
	if _title_input != null and _title_input.text.strip_edges() == "":
		_title_input.placeholder_text = "Проект #%d" % (releases + 1)
	if not _onboarding_tier1_unlocks_shown and releases == 1 and not GameState.tutorial_genres_open:
		_onboarding_tier1_unlocks_shown = true
		# Pass 26 / Section 2: флаги обновляются как save/load контракт. Но
		# тосты теперь говорят о маркетинге/разблокировках — то, что РЕАЛЬНО
		# открывается после релиза, не «жанры открыты» (они с самого начала).
		GameState.tutorial_genres_open = true
		GameState.tutorial_themes_open = true
		GameState.tutorial_hiring_open = true
		GameState.tutorial_upgrades_open = true
		_refresh_tutorial_unlocks()
		get_tree().create_timer(1.5).timeout.connect(func():
			_show_toast("Твой первый релиз — теперь у студии есть имя.", "info"))
		get_tree().create_timer(4.0).timeout.connect(func():
			_show_toast("🏢 Студия — открылись маркетинг и разблокировки.", "info"))
	# Проход 2 / Этап 5 (Артдир): после 3-го релиза — Tier 2, открывается toggle
	# «свой выбор». Без toast'а — тихое раскрытие, опытный игрок сам заметит.
	if releases == 3 and not GameState.tutorial_custom_focus_open:
		GameState.tutorial_custom_focus_open = true
		_refresh_tutorial_unlocks()
	# Проход 2 / Этап 5 (Артдир): Game Report после релиза. Не модал — обычная
	# карточка в правой ленте. Решение «показывать ли» — по game_reports_shown_count.
	# 1-й релиз: всегда. 2-й релиз: всегда. 3-й: только если rating < 60. 4+: нет.
	var should_show_report: bool = false
	if GameState.game_reports_shown_count < 2:
		should_show_report = true
	elif GameState.game_reports_shown_count == 2 and rg != null and rg.rating < 60:
		should_show_report = true
	if should_show_report and rg != null:
		get_tree().create_timer(2.0).timeout.connect(func():
			_show_game_report(rg))


# =============================================================================
# Проход 2 / Этап 5 (Артдир): Game Report — обычная карточка в правой ленте между
# ЭНДГЕЙМ и СОБЫТИЯ. НЕ модал — не перехватывает экран, не push_modal_pause.
# Структура:
#   GAME REPORT: «<title>»  (caps, INK)
#   ──────  (MUSTARD rule)
#   Сработало:  (если есть точки)
#    · ... (LIME_2 точка)
#    · ...
#   Что попробовать:  (если есть точки)
#    · ... (MUSTARD точка)
#    · ...
#   [Понял →]  (мелкая кнопка в углу)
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


# P5 Задача 2: клон плаката летит к новой миниатюре полки. Полка переcobирается
# в конце анимации (миниатюра «приземляется» как fade-in).
func _animate_poster_to_shelf(rg: ReleasedGame) -> void:
	if _studio_shelf == null or _studio_shelf_scroll == null:
		return
	# Пересоздаём полку с новой миниатюрой (последняя в released_games).
	_rebuild_studio_shelf()
	# Сделать полку видимой если это первый релиз.
	if not _studio_shelf_scroll.visible:
		_studio_shelf_scroll.visible = true
		_studio_shelf_scroll.modulate.a = 0.0
		var tw_show := create_tween()
		tw_show.tween_property(_studio_shelf_scroll, "modulate:a", 1.0, 0.3)
	# Сразу прячем новую миниатюру (она появится в конце полёта).
	var minis: Array = _studio_shelf.get_children()
	if minis.is_empty():
		return
	var new_mini: Control = minis[minis.size() - 1] as Control
	new_mini.modulate.a = 0.0
	# Берём source — текущий project_poster внутри StudioRoom.
	var poster: Control = _studio_room.get_project_poster() if _studio_room != null else null
	if poster == null or not is_instance_valid(poster):
		# Без source — просто проявляем миниатюру.
		var tw_in := create_tween()
		tw_in.tween_interval(0.8)
		tw_in.tween_property(new_mini, "modulate:a", 1.0, 0.3)
		return
	# Клонируем poster через duplicate(). Используем DUPLICATE_USE_INSTANTIATION
	# флаг (Node.DuplicateFlags) — он сохраняет inner scenes/scripts корректно.
	var clone: Control = poster.duplicate(Node.DUPLICATE_USE_INSTANTIATION) as Control
	if clone == null:
		clone = poster.duplicate() as Control
	if clone == null:
		return
	add_child(clone)
	# Стартовая позиция — глобальная позиция плаката (через get_global_rect).
	var start_global: Vector2 = poster.get_global_rect().position
	clone.position = start_global - global_position
	clone.size = poster.size
	clone.pivot_offset = Vector2.ZERO
	clone.modulate = poster.modulate
	# P5-ревью Редактора (P0-1): форсируем alpha=1.0 на клоне, иначе P3
	# `_hide_project_poster_delayed` (timer 1.5с в studio_room) к моменту
	# dismiss'а модала (минимум 2.6с reveal + чтение игрока) успел фейднуть
	# оригинал до 0, и клон летит невидимым — ключевой кадр P5 «работа стала
	# плакатом, плакат прилетел на полку» не виден игроку.
	clone.modulate.a = 1.0
	clone.scale = Vector2.ONE
	# Цель — позиция новой миниатюры (после layout next frame).
	# Использовать call_deferred чтобы layout успел рассчитать позиции миниатюр.
	call_deferred("_finish_poster_flight", clone, new_mini)


func _finish_poster_flight(clone: Control, mini: Control) -> void:
	if clone == null or not is_instance_valid(clone) or mini == null or not is_instance_valid(mini):
		return
	var target_global: Vector2 = mini.get_global_rect().position
	var target_local: Vector2 = target_global - global_position
	# Tween position + scale + modulate, 0.8с.
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(clone, "position", target_local, 0.8)
	tw.tween_property(clone, "scale", Vector2(0.33, 0.33), 0.8)
	tw.tween_property(clone, "modulate:a", 0.6, 0.8)
	# В конце — fade clone до 0 + appear миниатюру.
	tw.chain().tween_callback(func():
		var tw_fade := create_tween()
		tw_fade.tween_property(clone, "modulate:a", 0.0, 0.2)
		tw_fade.tween_callback(clone.queue_free)
		var tw_mini := create_tween()
		tw_mini.tween_property(mini, "modulate:a", 1.0, 0.3))


# P5 Задача 2: пересборка полки (всегда после релиза, потому что нужна последняя
# миниатюра). Уничтожаем все children и регенерируем по released_games.
func _rebuild_studio_shelf() -> void:
	if _studio_shelf == null:
		return
	for child in _studio_shelf.get_children():
		child.queue_free()
	for i in GameState.released_games.size():
		var rg: ReleasedGame = GameState.released_games[i]
		var mini: Control = _make_shelf_miniature(rg, i)
		_studio_shelf.add_child(mini)


# P5 Задача 2 (Проход 7 / Этап 1): миниатюра — процедурная обложка GameCover 36×48.
# Раньше была paper-плашка 40×30 с «#N» и rating-strip — безликая. Теперь у каждой
# выпущенной игры на полке своё лицо (тема + жанр + эпоха через консоль).
# Rating-strip 4px сверху сохранён как индикатор «зелёный/жёлтый/красный релиз».
func _make_shelf_miniature(rg: ReleasedGame, index: int) -> Control:
	var btn := Button.new()
	btn.flat = true
	# Размер 40×52 — обложка 36×48 + 4px стрип сверху + 4px sticker-shadow space.
	btn.custom_minimum_size = Vector2(40, 52)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	# Прозрачный stylebox — кнопка лишь как hit-target, видимое = обложка.
	var sb := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_stylebox_override("focus", sb)
	# Sticker shadow — лёгкая тень под обложкой.
	var shadow := ColorRect.new()
	shadow.color = Color(0, 0, 0, 0.30)
	shadow.size = Vector2(36, 48)
	shadow.position = Vector2(2, 6)
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(shadow)
	# Процедурная обложка 36×48.
	var cover := GameCover.new()
	cover.custom_minimum_size = Vector2(36, 48)
	cover.size = Vector2(36, 48)
	cover.position = Vector2(0, 4)
	cover.populate(rg.title, rg.genre_id, rg.theme_id, rg.console_id)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(cover)
	# Rating-strip 36×3 сверху — цвет по rating. Узкая полоса как «оценка прессы».
	var strip := ColorRect.new()
	strip.color = Colors.for_rating(rg.rating)
	strip.size = Vector2(36, 3)
	strip.position = Vector2(0, 0)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(strip)
	# Tooltip — 4 строки данных релиза.
	var genre_name: String = String(ContentLoader.get_genre(rg.genre_id).get("name", rg.genre_id))
	var console_name: String = String(ContentLoader.get_console(rg.console_id).get("name", rg.console_id))
	var year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	# P10-E1: единый источник истины — rg.sales_units (выставляется в ReleaseManager
	# по той же формуле что в release_modal: audience * rating_factor * hype_mult).
	# Fallback на revenue / price для старых save'ов без sales_units (загрузка legacy).
	var copies: int = rg.sales_units if rg.sales_units > 0 else int(rg.revenue / SalesManager.PRICE_PER_COPY)
	btn.tooltip_text = "%s (%d г.)\n%s · %s\nРейтинг: %d/100\nПродано ≈%s · доход $ %s" % [
		rg.title, year, genre_name, console_name, rg.rating,
		_group_thousands(copies), _group_thousands(int(rg.revenue)),
	]
	# Hover — scale 1.08.
	btn.pivot_offset = Vector2(20, 26)
	btn.mouse_entered.connect(func():
		var tw := create_tween()
		tw.tween_property(btn, "scale", Vector2(1.08, 1.08), Spacing.MOTION_FAST))
	btn.mouse_exited.connect(func():
		var tw := create_tween()
		tw.tween_property(btn, "scale", Vector2.ONE, Spacing.MOTION_FAST))
	# Проход 5 / Этап 4 (Priority 3): клик → модал «Все выпущенные игры».
	# Открывает список релизов; index — порядковый номер кликнутой миниатюры
	# (прокрутка внутри модала к нему не реализована — список короткий).
	btn.pressed.connect(func(): _show_shelf_modal(index))
	return btn


# =============================================================================
# Проход 5 / Этап 4: «Выпущенные игры» — модал клика по миниатюре полки.
# Паттерн: inline Control с scrim + centered card, как project_modal.
# Список всех релизов; при каждом открытии пересоздаётся (released_games растёт).
# =============================================================================

func _show_shelf_modal(focus_index: int = -1) -> void:
	# Если уже открыт — закрываем и возвращаем (toggle).
	if _shelf_modal != null and is_instance_valid(_shelf_modal) and _shelf_modal_visible:
		_close_shelf_modal()
		return
	# Пересоздаём каждый раз — список мог пополниться новым релизом.
	if _shelf_modal != null and is_instance_valid(_shelf_modal):
		_shelf_modal.queue_free()
		_shelf_modal = null
	_build_shelf_modal()
	_shelf_modal_visible = true
	# P9 Этап 4: плавный fade-in модала (0.22с EASE_OUT).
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
	# Заголовок + кнопка закрытия.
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
	# Список релизов — ScrollContainer для большого количества.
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
	# Проход 7 / Этап 1: обложка-лицо слева (32×42). Шире текста — игрок видит
	# не только название, но и узнаёт игру визуально (тема/жанр/эпоха).
	var cover := GameCover.new()
	cover.custom_minimum_size = Vector2(32, 42)
	cover.size = Vector2(32, 42)
	cover.populate(rg.title, rg.genre_id, rg.theme_id, rg.console_id)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(cover)
	# Номер + рейтинг.
	var num_lbl := Label.new()
	num_lbl.text = "#%d" % (index + 1)
	num_lbl.theme_type_variation = "small"
	num_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	num_lbl.custom_minimum_size = Vector2(28, 0)
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hbox.add_child(num_lbl)
	# Название + год.
	var genre_name: String = String(ContentLoader.get_genre(rg.genre_id).get("name", rg.genre_id))
	var console_name: String = String(ContentLoader.get_console(rg.console_id).get("name", rg.console_id))
	var year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var main_lbl := Label.new()
	main_lbl.text = "%s (%d г.) · %s · %s" % [rg.title, year, genre_name, console_name]
	main_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(main_lbl)
	# Рейтинг.
	var rating_lbl := Label.new()
	rating_lbl.text = "%d/100" % rg.rating
	rating_lbl.add_theme_color_override("font_color", Colors.for_rating(rg.rating))
	rating_lbl.custom_minimum_size = Vector2(52, 0)
	rating_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hbox.add_child(rating_lbl)
	# Доход.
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
	# P9 Этап 4: fade-out (0.18с) → затем скрыть.
	_shelf_modal_tween = _drawer_fade(_shelf_modal, false, _shelf_modal_tween)


# P5 Задача 5: 5-7 «купюр» летят от modal_center к money chip по bezier-дуге.
# Каждая купюра — Control 16×10 (paper-2 bg + MUSTARD_TINT с символом $).
# Delay 80ms между купюрами, длительность полёта 0.8с (0.4 phase1 + 0.4 phase2).
# Финальный pulse на money chip при попадании (без floating delta).
func _animate_money_flight(start_global: Vector2) -> void:
	if _hud_money_chip == null or not is_instance_valid(_hud_money_chip):
		return
	# Сколько купюр — зависит от revenue последнего релиза.
	var count: int = 6
	if not GameState.released_games.is_empty():
		var last_rg: ReleasedGame = GameState.released_games[GameState.released_games.size() - 1]
		if last_rg.revenue < 5000.0:
			count = 4
		elif last_rg.revenue < 15000.0:
			count = 5
		else:
			count = 7
	# Target — центр money chip в local coords (относительно self).
	var target_global: Vector2 = _hud_money_chip.get_global_rect().get_center()
	var start_local: Vector2 = start_global - global_position
	var target_local: Vector2 = target_global - global_position
	# RandomNumberGenerator для rotation.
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
		# Pop-in alpha (быстрый, 0.15с).
		var tw_alpha := create_tween()
		tw_alpha.tween_interval(delay)
		tw_alpha.tween_property(bill, "modulate:a", 1.0, 0.15)
		# Position — sequential: phase1 (start→midpoint 0.4с) → phase2 (midpoint→end 0.4с).
		var tw_pos := create_tween().set_trans(Tween.TRANS_QUART)
		tw_pos.tween_interval(delay)
		tw_pos.tween_property(bill, "position", midpoint - bill.size / 2.0, 0.4).set_ease(Tween.EASE_OUT)
		tw_pos.tween_property(bill, "position", target_local - bill.size / 2.0, 0.4).set_ease(Tween.EASE_IN)
		# Финал — pulse money chip + queue_free bill (по завершении phase2).
		var chip_ref: WeakRef = weakref(_hud_money_chip)
		var label_ref: WeakRef = weakref(_hud_money_label)
		tw_pos.tween_callback(func():
			var c: Variant = chip_ref.get_ref()
			var l: Variant = label_ref.get_ref()
			if c != null and l != null:
				_pulse_chip(c as PanelContainer, l as Label, 0.0, true)
			if is_instance_valid(bill):
				bill.queue_free())
		# Scale — независимый sequential: 0.5 → 1.0 (phase1) → 0.7 (phase2).
		var tw_scale := create_tween()
		tw_scale.tween_interval(delay)
		tw_scale.tween_property(bill, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw_scale.tween_property(bill, "scale", Vector2(0.7, 0.7), 0.4)
		# Rotation — параллельно с полётом, лёгкая «бумажная» болтанка.
		var rotation_target: float = rng.randf_range(-0.6, 0.6)
		var tw_rot := create_tween()
		tw_rot.tween_interval(delay)
		tw_rot.tween_property(bill, "rotation", rotation_target, 0.8)


func _make_money_bill() -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(16, 10)
	wrap.size = Vector2(16, 10)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Фон — MUSTARD_TINT (бумажно-жёлтый).
	var bg := ColorRect.new()
	bg.color = Colors.MUSTARD_TINT
	bg.size = Vector2(16, 10)
	bg.position = Vector2.ZERO
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(bg)
	# Тонкий border (4 ColorRect полоски).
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
	# Символ $ — центрирован.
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
	# P2: toast info с кратким итогом + flash СОБЫТИЯ (без bg-pulse).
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
	# P4 Задача 6: специальный warning для unpaid_wages — «ушёл из-за зарплаты».
	# Также для layoff_crisis — отдельный info-окрас (это решение игрока, не уход).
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
	# Studio reaction (fade-out аватара) реагирует через свой обработчик в StudioRoom.
	_update_studio_caption()


func _on_reputation_changed(value: float, delta: float, reason: String) -> void:
	if absf(delta) >= 1.0:
		_log("Репутация: %+.0f (%s) → %.0f" % [delta, reason, value])
	# P2: pulse Реп chip (lime/magenta по знаку, floating delta).
	if absf(delta) >= 0.5:
		_pulse_chip(_hud_rep_chip, _hud_rep_label, delta, false)


func _on_hype_changed(_value: float, delta: float, _reason: String) -> void:
	_update_status()  # маркер пузыря может появиться/исчезнуть
	# P2: pulse Хайп chip.
	if absf(delta) >= 0.5:
		_pulse_chip(_hud_hype_chip, _hud_hype_label, delta, false)
	# Bubble warning toast — debounce 5с. Срабатывает когда risk_level
	# переходит в "bubble" (раньше был не bubble).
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
	# P2: pulse Фан chip.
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
	# Проход 2 / Этап 2 (Артдир правило 6): empty-state — «Сейчас всё спокойно»
	# (caption над пустой лентой), а не fallback Label «(нет ожидающих)».
	if GameState.pending_events.is_empty():
		if _events_caption_label != null:
			_events_caption_label.visible = true
		return
	if _events_caption_label != null:
		_events_caption_label.visible = false
	# Карточки — color-strip 4px слева, header «нед N · тип», подзаголовок
	# «♥ имя» или summary, deadline-label, кнопка «Открыть →».
	# Правый клик по карточке = dismiss (EventsManager.resolve default).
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


# Pass 27 / Section 3 — реакция на смену года. Если эпоха auto-bump'нула —
# era-aware focus UI пересобирается (3↔5 слайдеров, разный набор пресетов).
func _on_year_changed_for_focus(_year: int) -> void:
	if _focus_era_root == null:
		return
	var new_era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	if new_era_id != _focus_era_current:
		_rebuild_focus_section_for_era()


func _on_tech_level_changed(new_level: float) -> void:
	_log("Tech level: %.2f" % new_level)
	_rebuild_upgrades()
	# Pass 26: лестница шагов перестраивается на каждый сигнал — потолок может
	# поменяться от era_bump (EraManager поднимает tech_baseline).
	_refresh_tech_steps()
	# P2-ревью Редактора: НЕТ toast/flash на этот сигнал — tech_level меняется и
	# auto-bump'ом эры, не только покупкой апгрейда. Toast «как с потолка» при смене
	# эры конкурирует с era-wash. Отклик на ручную покупку tech идёт через
	# `_on_unlock_acquired` (для unlocks) или из обработчика кнопки апгрейда напрямую.


func _on_unlock_acquired(unlock_id: String) -> void:
	var spec: Dictionary = UpgradesManager.get_unlock(unlock_id)
	_log("Куплена разблокировка: «%s» (%s)" % [spec.get("name", unlock_id), spec.get("description", "")])
	_rebuild_upgrades()
	# P2: toast + flash РАЗВИТИЕ (с bg-pulse, потому что это «открыто новое»).
	_show_toast("Открыто: %s" % spec.get("name", unlock_id), "info")
	_flash_card(_upgrades_panel_card, true)


func _on_tech_upgrade_pressed() -> void:
	# Pass 26 / Section 6: видимый эффект на прокачку — тост + glow карточки.
	# Раньше нажатие $10k проходило без видимого ответа.
	if not UpgradesManager.upgrade_tech():
		if UpgradesManager.tech_level_cap() - GameState.tech_level <= 0.0001:
			_show_toast("Уровень мастерства эпохи достигнут — нужна новая эра", "info")
		else:
			_show_toast("Не хватает денег на следующий шаг технологий", "warning")
		_log("Не удалось прокачать tech_level (нет денег или упёрлись в потолок эпохи)")
		return
	# Успех: видимый отклик.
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
	# Прозрачность: если уже в риске пузыря — варнинг до покупки.
	if GameState.has_active_project():
		var risk: String = HypeManager.risk_level(GameState.current_project)
		if risk == "warning" or risk == "bubble":
			_log("⚠ Хайп уже в зоне %s. Покупка маркетинга усугубит риск пузыря." % risk)
	if not HypeManager.buy_marketing():
		_log("Не удалось купить маркетинг (нет денег, хайп на потолке или нет активного проекта)")
		return
	# P2: toast info + flash РАЗВИТИЕ.
	_show_toast("Маркетинг: +%.0f хайпа" % HypeManager.MARKETING_HYPE_BOOST, "info")
	_flash_card(_upgrades_panel_card, false)


func _on_unlock_pressed(unlock_id: String) -> void:
	if not UpgradesManager.buy_unlock(unlock_id):
		_log("Не удалось купить разблокировку %s" % unlock_id)


func _on_train_pressed(employee_id: String, stage: String) -> void:
	if not UpgradesManager.train(employee_id, stage):
		_log("Не удалось тренировать %s по %s" % [employee_id, stage])
		return
	# P2: toast info + flash КОМАНДА + studio room ★ (studio_room слушает свой
	# сигнал? нет — training не имеет signal'а. Вызываем напрямую).
	var emp: Employee = GameState.find_employee(employee_id)
	if emp != null:
		_show_toast("%s: +%.2f %s" % [emp.employee_name, UpgradesManager.TRAIN_SKILL_STEP, STAGE_LABEL.get(stage, stage)], "success")
	_flash_card(_team_panel_card, false)
	# Studio room — звезда над аватаром.
	if _studio_room != null and _studio_room.has_method("on_employee_trained"):
		_studio_room.on_employee_trained(employee_id, stage)
	# Также triggered toast/PR from training через _on_employee_modal_train.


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
	# Проход 2 / Этап 3 (Артдир): убрана сырая математика «Tech level: 1.00 / 1.20
	# (стоимость: 10000$)». Словесная фраза + стоимость на кнопке.
	_tech_label.text = _tech_phrase()
	if _tech_button != null:
		_tech_button.text = _tech_button_text()
		if UpgradesManager.tech_level_cap() - GameState.tech_level <= 0.0001:
			_tech_button.tooltip_text = "Уровень мастерства эпохи достигнут — новая ступень откроется со сменой эры."
		else:
			_tech_button.tooltip_text = "Один шаг вверх по технологиям.\nУскоряет разработку всех стадий.\nПотолок зависит от эпохи."
	_tech_button.disabled = not UpgradesManager.can_upgrade_tech()
	# Pass 26: лестница шагов прокачки — видимый прогресс к потолку эпохи.
	_refresh_tech_steps()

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
		# Проход 2 / Этап 1 (Артдир): min 420 → 160 + autowrap. Иначе unlocks
		# тянут правую колонку до 500+.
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

	# Проход 5 / Этап 3: тренировочный список убран из drawer'а «Студия».
	# _training_list == null → весь блок пропускается.
	if _training_list != null:
		for child in _training_list.get_children():
			child.queue_free()
		for emp in GameState.team:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", Spacing.SPACE_3)
			row.custom_minimum_size = Vector2(0, 56)
			# Аватар (с stage-точкой если есть активный проект).
			var stage_dot: String = ""
			if GameState.has_active_project():
				stage_dot = GameState.current_project.dominant_stage()
			row.add_child(_make_avatar(emp.id, emp.employee_name, 48, stage_dot))
			# P9 Задача 1 + 3a: имя + ♥ морали + статус в первой строке, полоски Д/К/А/З во второй.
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
	# P3-долг: фиксируем data-hash для upgrades.
	_upgrades_last_data_hash = _compute_upgrades_data_hash()


# P3-долг: hash апгрейдов — учитываем unlocks_list + ids владения + team-ids +
# наличие активного проекта (на нём зависит marketing-button). Деньги НЕ
# включаем — это цель refresh-only.
func _compute_upgrades_data_hash() -> int:
	var sig: String = ""
	for unlock_id in UpgradesManager.unlocks_list():
		var owned: bool = UpgradesManager.is_unlocked(String(unlock_id))
		sig += "%s|%s;" % [String(unlock_id), str(owned)]
	for emp in GameState.team:
		sig += "T:%s;" % emp.id
	sig += "P:%s;" % str(GameState.has_active_project())
	return hash(sig)


# P3-долг: лёгкий refresh кнопок (tech / marketing / unlock-кнопки / train-кнопки).
# Не пересоздаём строки — только обновляем disabled-state по новым money/hype.
func _refresh_upgrades_button_states() -> void:
	if _tech_button != null:
		_tech_label.text = _tech_phrase()
		_tech_button.text = _tech_button_text()
		if UpgradesManager.tech_level_cap() - GameState.tech_level <= 0.0001:
			_tech_button.tooltip_text = "Уровень мастерства эпохи достигнут — новая ступень откроется со сменой эры."
		else:
			_tech_button.tooltip_text = "Один шаг вверх по технологиям.\nУскоряет разработку всех стадий.\nПотолок зависит от эпохи."
		_tech_button.disabled = not UpgradesManager.can_upgrade_tech()
		# Pass 26: лестница шагов всегда в актуальном состоянии.
		_refresh_tech_steps()
	if _marketing_button != null:
		_marketing_button.disabled = not HypeManager.can_buy_marketing()
	# unlock-кнопки: row → последняя Button child. Порядок строк совпадает с
	# UpgradesManager.unlocks_list() (так _rebuild_upgrades их и создаёт).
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
	# train-кнопки: каждая row → 4 Button-stage в конце.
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
			# Последние 4 Buttons — train кнопки по STAGES.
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
	# P2: пересоздание строк инвалидирует morale chip-ссылки.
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
		# P10-B2: помечаем row через meta для incremental updates по emp_id.
		row.set_meta("emp_id", emp.id)
		row.pressed.connect(_on_studio_employee_clicked.bind(emp.id))
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", Spacing.SPACE_2)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(hb)
		# Компактный аватар 32px (Артдир: «32 вместо 48, иначе не влезает»).
		hb.add_child(_make_avatar(emp.id, emp.employee_name, 32, ""))
		var name_lbl := Label.new()
		name_lbl.text = emp.employee_name
		name_lbl.theme_type_variation = "body"
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(name_lbl)
		# Морали chip — цвет по диапазону. P9 Задача 3a: «♥ N» вместо голого числа.
		var morale_lbl := Label.new()
		morale_lbl.text = "♥ %d" % int(emp.morale)
		morale_lbl.theme_type_variation = "small"
		morale_lbl.add_theme_color_override("font_color", _morale_color(emp.morale))
		morale_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# P10-B2: метим chip → можем найти morale_lbl без полного teardown.
		var morale_chip: PanelContainer = _make_chip(morale_lbl)
		morale_chip.set_meta("morale_lbl", morale_lbl)
		_team_morale_chips[emp.id] = morale_chip
		hb.add_child(morale_chip)
		_team_list.add_child(row)


# P10-B2: incremental update строки сотрудника по emp_id вместо полного rebuild.
# Раньше _on_morale_changed → _rebuild_team_panel пересоздавал ВСЕ row'ы
# (queue_free + recreate) на каждое изменение морали (2-5 раз/неделя).
# Теперь обновляем только morale_lbl.text + цвет конкретного сотрудника.
# Если row отсутствует (например emp ещё не был в panel) — fallback на _rebuild_team_panel.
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


# P8 Задача 1 — переделанная endgame-card.
# Структура контейнера (paper-визуализация):
#   ┌ ЭНДГЕЙМ ───────────────────────────┐  ← caps title (в _make_panel)
#   │  Давление: [▓▓··] 2/4              │  ← 4-сегментная пилюля + подпись
#   │  Престиж:  ⓟ 12                   │
#   │  Жадность: ⓖ 47/50 (порог ...)    │  ← visible если greed >= 25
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


# Короткое имя цели для header'а row'а (НЕ debug ID).
# P7 в EndgameManager._complete_goal даёт длинный нарратив через summary —
# не подходит как header. Это таблица коротких имён, согласованная с спекой
# Артдира P8 §«5 paper-чек-боксов с прогрессом».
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
	# P3-долг (Артдир ревью P2): success toast «Престиж +1 · уровень 2/5».
	var completed: int = 0
	for id in EndgameManager.GOAL_IDS:
		if bool(GameState.endgame_goals.get(id, false)):
			completed += 1
	var total: int = EndgameManager.GOAL_IDS.size()
	_show_toast("Престиж +1 · %s · уровень %d/%d" % [summary, completed, total], "success")


func _on_week_tick(_week: int) -> void:
	# P4: weekly tick — еженедельный пересчёт runway/budget.
	_refresh_economy_ui()
	# Проход 2 / Этап 5 (Артдир): Game Report auto-dismiss через 3 week-tick'а.
	if _game_report_panel_card != null and is_instance_valid(_game_report_panel_card):
		_game_report_dismiss_ticks_left -= 1
		if _game_report_dismiss_ticks_left <= 0:
			_dismiss_game_report()
	# P9 Задача 4 этап 4: первый week-tick после старта проекта — onboarding hint.
	# Single-shot. Условие — есть активный проект, прогресс минимальный (<5%),
	# флаг ещё не сработал. Цель — объяснить связь «время идёт → payroll списывается».
	if not _onboarding_first_week_after_start_shown and GameState.has_active_project():
		if _last_progress_milestone < 0.05:
			_onboarding_first_week_after_start_shown = true
			# Проход 2 / Этап 5 (Артдир): chip 💼 в HUD, не «БЮДЖЕТ слева» —
			# карточка переехала в popup ещё в Этапе 2.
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
		# P2 #16: кандидаты обновляются при смене эпохи.
		# HiringManager.candidates() возвращает CANDIDATES_POOL — пул фиксированный,
		# но rebuild обновляет состояние кнопок (is_already_hired + can_hire) и
		# готовит UI к тому что Sonnet-B подключит era-специфичные аватары.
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
	# P10 lesson: оставлено для journal log'а ("Фокус: ..."), не для UI.
	# Игроку на экране показываем _format_focus_preset_label вместо этого.
	var parts: Array[String] = []
	for stage in STAGES:
		parts.append("%s=%.2f" % [STAGE_LABEL.get(stage, stage), float(focus.get(stage, 0.0))])
	return ", ".join(parts)


# Проход 2 / Этап 3 (Артдир): словесное описание tech level вместо «1.00 / 1.20».
# Шкала current/cap. < 0.55 — молодые, 0.55..0.84 — средние, 0.85..0.99 — близко
# к потолку, == cap — на потолке эпохи.
# Pass 27 / Section 6 — прогрессирующая цена прокачки.
# Agent-3 реализует tech_cost_for_level(level) в UpgradesManager. Здесь —
# defensive read: если API не подгружен — fallback на старую TECH_LEVEL_COST.
# Также показываем «ступень» прозой: «3-я ступень», «5-я ступень».
#
# Защита от парс-ошибки: static-методы RefCounted нельзя проверить через
# `has_method()` на классе. Используем ClassDB.class_has_method, которое
# регистрирует static-методы в Godot 4.6 reflection.
func _tech_current_cost() -> float:
	if ClassDB.class_has_method("UpgradesManager", "tech_cost_for_level"):
		return float(UpgradesManager.tech_cost_for_level(GameState.tech_level))
	return UpgradesManager.TECH_LEVEL_COST


# Текущая «ступень» прокачки — сколько шагов уже сделано от TECH_LEVEL_MIN.
# 0 = «1-я ступень» (стартовая), N = «(N+1)-я ступень».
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
	# Следующая ступень — на которую жмёт игрок.
	var next_step: int = step_now + 1
	# У потолка эпохи — кнопка disabled, показываем «потолок».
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


# Pass 26 / Section 6: видимая лестница шагов прокачки от базового уровня
# к потолку эпохи. Заливает точки за уже пройденные шаги, оставляет faint
# точки на будущее. Под лестницей — подсказка прозой («ещё 3 шага до потолка»).
# Это даёт игроку «вижу прогресс» вместо безликого «$10k → ничего не изменилось».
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


# Проход 2 / Этап 3 (Артдир): обратное соответствие weights → preset_id. Если
# веса (приближённо) совпадают с balanced/gameplay/art_sound — возвращаем имя
# пресета по-русски. Иначе — «свой расклад».
func _format_focus_preset_label(weights: Dictionary) -> String:
	# Расстояние L1 между weights и каждым пресетом — если < 0.05 (5%), считаем
	# weights совпадающими с пресетом. Иначе — кастом.
	# Pass 27 / Section 3: era-aware runtime preset map имеет приоритет —
	# чтобы «Сюжетная RPG» / «Большой мир» / «Аркадный экшн» именовались по-человечески.
	const EPS: float = 0.05
	const NAMES_LEGACY: Dictionary = {
		"balanced": "Аккуратное равновесие",
		"gameplay": "Сильная механика",
		"art_sound": "Богатая презентация",
	}
	# Сначала пробуем era-aware runtime presets.
	for preset_id in _FOCUS_PRESETS_RUNTIME.keys():
		var rt: Dictionary = _FOCUS_PRESETS_RUNTIME[preset_id]
		var preset: Dictionary = Dictionary(rt.get("weights", {}))
		var dist: float = 0.0
		for stage in STAGES:
			dist += abs(float(weights.get(stage, 0.0)) - float(preset.get(stage, 0.0)))
		if dist <= EPS:
			return _focus_preset_pretty_name(preset_id)
	# Fallback на legacy const (если runtime пусто).
	for preset_id in _FOCUS_PRESETS.keys():
		var preset: Dictionary = _FOCUS_PRESETS[preset_id]
		var dist: float = 0.0
		for stage in STAGES:
			dist += abs(float(weights.get(stage, 0.0)) - float(preset.get(stage, 0.0)))
		if dist <= EPS:
			return NAMES_LEGACY.get(preset_id, preset_id)
	return "свой расклад"


# Pass 27 / Section 3 — словесное имя пресета для отображения в project_modal.
# Подсасывает заголовок из runtime-map (если есть), fallback на статичные имена.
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
		# Pass 30.1 — optional icon column. icon_fn returns an AtlasTexture or
		# null; the picker silently skips icons when the helper isn't supplied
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
	# P2: каждый _log → инкремент непрочитанных (если drawer закрыт).
	if not _log_drawer_visible:
		_log_unread_count += 1
		_refresh_log_badge()


# =============================================================================
# P2: видимая обратная связь — 4 слоя + badge + caption.
# Артдир, P2 §«Передача Внуку»: единые helpers для pulse/toast/flash; все
# tween'ы отменяемые через set_meta("active_tween"); только Spacing.MOTION_*
# и Colors.* константы.
# =============================================================================


# --- Слой 1: HUD-chip pulse + floating delta -----------------------------------
# `_pulse_chip` — общий helper для всех HUD chip'ов и morale chip'ов в КОМАНДЕ.
# label — Label внутри chip'а (используется как anchor floating delta).
# chip — PanelContainer обёртка (на ней tween scale + override stylebox tint).
# delta — величина изменения (для floating; знак определяет цвет).
# is_money — true для money chip (специальный formatter «$ +24 500»).
# Всё через parallel-tween, без await. Старый tween на этом chip'е убивается.
func _pulse_chip(chip: PanelContainer, label: Label, delta: float, is_money: bool = false) -> void:
	if chip == null or label == null:
		return
	# Цвет по знаку delta. P2 §«Цвета»:
	#   рост   → LIME_TINT bg + LIME_2 text для floating
	#   паден. → MAGENTA_TINT bg + MAGENTA_2 text
	var positive: bool = delta >= 0.0
	var tint_color: Color = Colors.LIME_TINT if positive else Colors.MAGENTA_TINT
	var delta_color: Color = Colors.LIME_2 if positive else Colors.MAGENTA_2
	# Отмена старого tween — kill через сохранённую meta.
	if chip.has_meta("active_tween"):
		var prev_tween: Variant = chip.get_meta("active_tween")
		if prev_tween != null and prev_tween is Tween:
			(prev_tween as Tween).kill()
	# Clone stylebox через add_theme_stylebox_override (как делает _flash_card).
	# bg_color → tint → обратно к PAPER_2.
	var base_sb: StyleBoxFlat = chip.get_theme_stylebox("panel") as StyleBoxFlat
	var sb_clone: StyleBoxFlat = base_sb.duplicate() if base_sb != null else _fallback_chip_sb()
	sb_clone.bg_color = tint_color
	chip.add_theme_stylebox_override("panel", sb_clone)
	# Pivot для scale-pulse.
	chip.pivot_offset = chip.size / 2.0
	# Tween: bg → tint → PAPER_2, scale 1.0 → PULSE_SCALE_PEAK → 1.0.
	var tw: Tween = create_tween().set_parallel(true)
	chip.set_meta("active_tween", tw)
	# Scale-pulse через двойной step (manual sequencer внутри parallel).
	tw.tween_property(chip, "scale", Vector2(PULSE_SCALE_PEAK, PULSE_SCALE_PEAK), Spacing.MOTION_BASE)
	tw.chain().tween_property(chip, "scale", Vector2.ONE, Spacing.MOTION_FAST)
	# Bg tween: peak → fade обратно. Используем второй tween для stylebox bg_color,
	# параллельно с scale.
	var tw_bg: Tween = create_tween()
	tw_bg.tween_property(sb_clone, "bg_color", tint_color, Spacing.MOTION_FAST)
	tw_bg.tween_property(sb_clone, "bg_color", CHIP_BASE_BG_COLOR, Spacing.MOTION_BASE)
	# weakref чтобы lambda не держала chip живым и не дёргала get_meta после free.
	var chip_ref: WeakRef = weakref(chip)
	tw_bg.tween_callback(func():
		var c: Variant = chip_ref.get_ref()
		if c != null:
			(c as PanelContainer).remove_theme_stylebox_override("panel"))
	# Floating delta (рисуем поверх HUD-bar — overlay).
	_spawn_floating_delta(chip, delta, delta_color, is_money)


# Floating delta Label — спавним как child HUD-bar'а (overlay), не chip'а
# (чтобы clip_contents в chip'е не обрезал). Position рассчитываем динамически.
func _spawn_floating_delta(chip: PanelContainer, delta: float, color: Color, is_money: bool) -> void:
	if _hud_bar == null or not is_instance_valid(chip):
		return
	# Формат delta: для денег — «+24 500», для остальных — «+12» / «−5».
	var text: String = ""
	if is_money:
		var sign_prefix: String = "+" if delta >= 0.0 else "−"
		var abs_amount: int = int(absf(delta))
		text = "%s%s" % [sign_prefix, _group_thousands(abs_amount)]
	else:
		text = "%+d" % int(round(delta))
	# Если delta слишком мелкая для целых — округление даёт «+0», что бесполезно.
	if text == "+0" or text == "−0" or text == "-0":
		return
	var lbl := Label.new()
	lbl.theme_type_variation = "h3"
	lbl.add_theme_color_override("font_color", color)
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_bar.add_child(lbl)
	# Позиционируем под chip'ом.
	# Координаты chip'а — относительно его родителя hud_inner. Преобразуем
	# к координатам _hud_bar через chip.global_position - _hud_bar.global_position.
	var chip_global: Vector2 = chip.global_position
	var hud_global: Vector2 = _hud_bar.global_position
	var local_pos: Vector2 = chip_global - hud_global
	# Под chip'ом — y = bottom + 4px.
	lbl.position = local_pos + Vector2(chip.size.x / 2.0, chip.size.y + 4.0)
	# Центрируем label по горизонтали (через размер после _ready).
	await get_tree().process_frame
	if not is_instance_valid(lbl):
		return
	lbl.position.x -= lbl.size.x / 2.0
	# Tween: position.y -= 60 + alpha 1 → 0 за FLOATING_DELTA_LIFETIME.
	var start_y: float = lbl.position.y
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "position:y", start_y - FLOATING_DELTA_RISE, FLOATING_DELTA_LIFETIME)
	tw.tween_property(lbl, "modulate:a", 0.0, FLOATING_DELTA_LIFETIME)
	tw.chain().tween_callback(lbl.queue_free)


# Если по какой-то причине base stylebox у chip'а недоступен — собираем fallback
# на лету, чтобы tween не упал.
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


# Группировка тысяч (пробел) — для floating delta денег.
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


# --- Слой 2: Toast стек ------------------------------------------------------

func _build_toast_stack() -> void:
	_toast_stack = VBoxContainer.new()
	_toast_stack.set_anchors_preset(Control.PRESET_TOP_WIDE)
	# anchor top center: вручную позиционируем через offset/anchor.
	_toast_stack.anchor_left = 0.5
	_toast_stack.anchor_right = 0.5
	_toast_stack.anchor_top = 0.0
	_toast_stack.anchor_bottom = 0.0
	_toast_stack.offset_top = 76.0  # сразу под HUD-баром (56) + padding
	# offset_left/right устанавливается дальше под текущую ширину контента.
	_toast_stack.offset_left = -240.0
	_toast_stack.offset_right = 240.0
	_toast_stack.add_theme_constant_override("separation", Spacing.SPACE_2)
	_toast_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_stack.alignment = BoxContainer.ALIGNMENT_CENTER


# Главный helper. kind: "info" | "success" | "warning".
# Управляет стеком (до 3), debounce (одинаковый текст < 0.5с подавлен),
# приоритетом warning (выпихивает старый info), pop-in / dwell / fade-out.
func _show_toast(text: String, kind: String = "info") -> void:
	if text.is_empty() or _toast_stack == null:
		return
	# Debounce одинакового текста + type.
	var key: String = "%s|%s" % [kind, text]
	var now_ms: int = Time.get_ticks_msec()
	if key == _last_toast_text and (now_ms - _last_toast_time_ms) < int(TOAST_DEBOUNCE_S * 1000.0):
		return
	_last_toast_text = key
	_last_toast_time_ms = now_ms
	# Если стек полон и приходит warning — выпихиваем старый info.
	# Если стек полон и приходит обычный — ускоряем fade самого старого.
	if _toasts.size() >= TOAST_MAX_STACK:
		var oldest: PanelContainer = _toasts[0]
		_fast_dismiss_toast(oldest)
	# Создаём toast.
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
	# Контент — Label с текстом, autowrap для длинных.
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
	# Warning имеет приоритет — встаёт сверху стека, остальные — снизу.
	if kind == "warning":
		_toast_stack.add_child(toast)
		_toast_stack.move_child(toast, 0)
		_toasts.insert(0, toast)
	else:
		_toast_stack.add_child(toast)
		_toasts.append(toast)
	# Pivot после _ready — отложенно.
	await get_tree().process_frame
	if not is_instance_valid(toast):
		return
	toast.pivot_offset = toast.size / 2.0
	var tw_in: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw_in.tween_property(toast, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw_in.tween_property(toast, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	# P12 #12: dwell через real-time timer — игнорирует TimeManager.speed (×3 не мелькает).
	# get_tree().create_timer(dwell, true) → process_always=true → не зависит от пауз.
	# Fade-out tween стартует из callback'а таймера, а не через tween_interval.
	var fade_start_y: float = toast.position.y
	var dismiss_timer: SceneTreeTimer = get_tree().create_timer(dwell, true)
	dismiss_timer.timeout.connect(func():
		# Guard: если _fast_dismiss_toast успел убрать meta — toast уже уходит, не дублируем.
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


# Ускоренный dismiss — для случая «стек полон, приходит новый».
# P12 #12: убиваем и tween (если уже идёт fade) и dismiss_tween (если он сохранён).
func _fast_dismiss_toast(toast: PanelContainer) -> void:
	if not is_instance_valid(toast):
		return
	if toast.has_meta("dismiss_tween"):
		var prev: Variant = toast.get_meta("dismiss_tween")
		if prev != null and prev is Tween:
			(prev as Tween).kill()
	# Таймер нельзя cancel напрямую — просто убираем meta чтобы callback не дёрнулся.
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


# --- Слой 3: подсветка карточек ----------------------------------------------
# Border-flash через duplicate stylebox + override на конкретном card.
# Не вмешиваемся в base theme stylebox — только override-копия.
# Если drawer открыт — flash отключён (журнал и так выезжает, доп. шум не нужен).
func _flash_card(card: PanelContainer, with_bg_pulse: bool = false) -> void:
	if card == null or _log_drawer_visible:
		return
	if not is_instance_valid(card) or not card.visible:
		return
	# Отмена старого flash на этой же карточке.
	if card.has_meta("flash_tween"):
		var prev: Variant = card.get_meta("flash_tween")
		if prev != null and prev is Tween:
			(prev as Tween).kill()
		card.remove_theme_stylebox_override("panel")
	# Клонируем base stylebox и применяем override.
	var base_sb: StyleBoxFlat = card.get_theme_stylebox("panel") as StyleBoxFlat
	if base_sb == null:
		return
	var sb_clone: StyleBoxFlat = base_sb.duplicate()
	card.add_theme_stylebox_override("panel", sb_clone)
	# P3-долг: двухфазный TRANS_SINE EASE_IN_OUT — вдох (INK→MUSTARD, 2→3),
	# peak держится, выдох (MUSTARD→INK, 3→2). Артдир: «карточка вдохнула —
	# выдохнула», не «мигнула — выдохнула». Стартовое состояние = base stylebox.
	var orig_bg: Color = sb_clone.bg_color
	var base_border_w: int = int(sb_clone.border_width_top)
	var phase: float = Spacing.MOTION_BASE * 0.5
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	card.set_meta("flash_tween", tw)
	# Фаза 1 — ВДОХ: border_color INK→MUSTARD, width 2→3, opt bg → MUSTARD_TINT.
	tw.tween_property(sb_clone, "border_color", Colors.MUSTARD, phase)
	tw.parallel().tween_property(sb_clone, "border_width_left", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_right", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_top", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_bottom", 3, phase)
	if with_bg_pulse:
		tw.parallel().tween_property(sb_clone, "bg_color", Colors.MUSTARD_TINT, phase)
	# Peak hold — короткая задержка чтобы пик «отпечатался».
	tw.chain().tween_interval(phase)
	# Фаза 2 — ВЫДОХ: возврат к base.
	tw.chain().tween_property(sb_clone, "border_color", Colors.INK, phase)
	tw.parallel().tween_property(sb_clone, "border_width_left", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_right", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_top", base_border_w, phase)
	tw.parallel().tween_property(sb_clone, "border_width_bottom", base_border_w, phase)
	if with_bg_pulse:
		tw.parallel().tween_property(sb_clone, "bg_color", orig_bg, phase)
	# Capture card в weakref чтобы avoid lambda-freed warning.
	var card_ref: WeakRef = weakref(card)
	tw.chain().tween_callback(func():
		var c: Variant = card_ref.get_ref()
		if c != null:
			(c as PanelContainer).remove_theme_stylebox_override("panel"))


# Border-flash в magenta-варианте — для warning событий (увольнение).
# Тот же механизм, но peak-цвет MAGENTA и bg MAGENTA_TINT.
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
	# P3-долг: двухфазный warning-flash — вдох (INK→MAGENTA + bg→MAGENTA_TINT + 2→3),
	# peak hold, выдох (MAGENTA→INK + bg→orig + 3→2). Та же логика что _flash_card,
	# но peak цвет MAGENTA вместо MUSTARD.
	var orig_bg: Color = sb_clone.bg_color
	var base_border_w: int = int(sb_clone.border_width_top)
	var phase: float = Spacing.MOTION_BASE * 0.5
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	card.set_meta("flash_tween", tw)
	# Вдох.
	tw.tween_property(sb_clone, "border_color", Colors.MAGENTA, phase)
	tw.parallel().tween_property(sb_clone, "border_width_left", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_right", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_top", 3, phase)
	tw.parallel().tween_property(sb_clone, "border_width_bottom", 3, phase)
	tw.parallel().tween_property(sb_clone, "bg_color", Colors.MAGENTA_TINT, phase)
	# Peak hold.
	tw.chain().tween_interval(phase)
	# Выдох.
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


# --- Caption под комнатой → микро-нарратив ------------------------------------
# Артдир P2 §«Caption под комнатой»: приоритет 5 состояний.
func _update_studio_caption() -> void:
	if _studio_caption_label == null:
		return
	var text: String = _compose_studio_caption()
	if _studio_caption_label.text == text:
		return
	# Мини-fade при смене текста.
	var tw: Tween = create_tween().set_trans(Tween.TRANS_LINEAR)
	tw.tween_property(_studio_caption_label, "modulate:a", 0.3, 0.15)
	tw.tween_callback(func():
		if is_instance_valid(_studio_caption_label):
			_studio_caption_label.text = text)
	tw.tween_property(_studio_caption_label, "modulate:a", 1.0, 0.15)


func _compose_studio_caption() -> String:
	# 1. Unresolved life event на сотруднике.
	for ev in GameState.pending_events:
		var emp_id: String = String(ev.get("employee_id", ""))
		if emp_id == "":
			continue
		var emp: Employee = GameState.find_employee(emp_id)
		if emp != null:
			return "%s переживает событие" % emp.employee_name
	# Проход 2 / Этап 1 (Артдир): добавляем «нед N · YYYY г.» к caption как
	# второй канал хода времени (помимо HUD time chip). Также — суффикс
	# «· пауза» когда TimeManager не тикает (явная индикация остановки).
	var time_tag: String = "нед %d · %d г." % [TimeManager.current_week, TimeManager.get_year()]
	if TimeManager.weeks_per_second <= 0.0:
		time_tag += " · пауза"
	# 2. Тренировка — пропускаем, у нас нет state «is_training». UpgradesManager.train()
	#    одношаговый: списали деньги, скилл вырос, изменение в state не остаётся.
	#    Без явного training-state caption логику оставляем на «команда работает».
	# 3. Идёт проект.
	if GameState.has_active_project():
		var project: Project = GameState.current_project
		var stage: String = project.dominant_stage()
		return "%s · «%s» — стадия %s" % [time_tag, project.title, STAGE_LABEL.get(stage, stage)]
	# 4. Команда пуста.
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


# --- Helpers для интеграции с обработчиками ----------------------------------

# Кэш для определения «новый эмп» в _on_team_changed.
var _last_team_ids: Array[String] = []
# Кэш стадий проекта для milestone-flash.
var _last_progress_milestone: float = 0.0
# Кэш hype risk для debounce пузыря.
var _last_hype_risk: String = ""
# P2: трекинг money для расчёта delta (signal шлёт new_value без delta).
# Pulse в _on_money_changed: если delta = -weekly_payroll(team), это payroll —
# pulse делается из _on_payroll_charged (один pulse magenta, не два).
var _last_money: float = 0.0
# P3-долг: incremental rebuild_hire_list / _rebuild_upgrades. Pre-payroll каждую
# неделю дёргает _on_money_changed → если данные не изменились (тот же набор
# кандидатов / тот же набор апгрейдов) — пересоздавать строки не надо. Только
# обновлять disable/enable кнопок по новому GameState.money. Артдир P3 ТЗ.
var _hire_last_data_hash: int = 0
var _upgrades_last_data_hash: int = 0


# =============================================================================
# P4: прозрачная экономика — runway chip + budget card + money chip states +
# crisis layoff sub-modal handler. Артдир P4 Задачи 1-3, 5, 6.
# =============================================================================

# Раз в неделю + при money/team changed: пересчитываем runway, обновляем
# runway-chip, money chip state, budget card.
func _refresh_economy_ui() -> void:
	_refresh_runway_chip()
	_refresh_money_chip_state()
	_refresh_budget_panel()
	# Кнопка «Начать проект» — disabled если money < PROJECT_START_COST.
	# P9 Этап 4: явный visual-disabled — opacity 0.45 когда disabled.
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


# 3 состояния money chip: normal / low_runway / zero.
# Постоянное состояние через override stylebox + бесконечный slow breathing
# при zero. Pulse от _pulse_chip отдельно — он добавляется поверх.
# P20-B3: при crisis state (money<0 или runway<4) дополнительно запускается
# crisis_pulse (modulate.r мигалка через TweenHelpers.crisis_pulse_loop).
# Breathing и crisis_pulse взаимоисключают: при crisis breathing останавливается.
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
	# P20-B3: crisis = money < 0 или runway < 4.
	var is_crisis: bool = (money < 0.0 or runway_weeks < 4)
	_check_crisis_transition(is_crisis)
	if new_state == _money_chip_state:
		return  # уже в этом состоянии
	_money_chip_state = new_state
	# Кильнём breathing-tween если был.
	if _money_chip_breathing_tween != null and is_instance_valid(_money_chip_breathing_tween):
		_money_chip_breathing_tween.kill()
		_money_chip_breathing_tween = null
	_hud_money_chip.modulate.a = 1.0
	# Override stylebox по состоянию.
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
			# Slow breathing только если НЕ в crisis (crisis_pulse заменяет breathing).
			if not _money_chip_in_crisis:
				_money_chip_breathing_tween = create_tween().set_loops()
				_money_chip_breathing_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
				_money_chip_breathing_tween.tween_property(_hud_money_chip, "modulate:a", 0.7, 1.0)
				_money_chip_breathing_tween.tween_property(_hud_money_chip, "modulate:a", 1.0, 1.0)


# P20-B3: переключение crisis_pulse ↔ breathing. Вызывается из _refresh_money_chip_state.
func _check_crisis_transition(is_crisis: bool) -> void:
	if is_crisis == _money_chip_in_crisis:
		return
	_money_chip_in_crisis = is_crisis
	if is_crisis:
		_enter_crisis_state()
	else:
		_exit_crisis_state()


# P20-B3: войти в crisis — остановить breathing, запустить crisis_pulse.
func _enter_crisis_state() -> void:
	if _hud_money_chip == null:
		return
	# Остановить breathing.
	if _money_chip_breathing_tween != null and is_instance_valid(_money_chip_breathing_tween):
		_money_chip_breathing_tween.kill()
		_money_chip_breathing_tween = null
	_hud_money_chip.modulate.a = 1.0
	# Запустить crisis_pulse (modulate.r 1.0 → 0.3 → 1.0, loop, 0.5s цикл).
	if _money_chip_crisis_tween != null and is_instance_valid(_money_chip_crisis_tween):
		_money_chip_crisis_tween.kill()
	_money_chip_crisis_tween = TweenHelpers.crisis_pulse_loop(_hud_money_chip)


# P20-B3: выйти из crisis — остановить crisis_pulse, восстановить breathing (если zero-state).
func _exit_crisis_state() -> void:
	if _money_chip_crisis_tween != null and is_instance_valid(_money_chip_crisis_tween):
		_money_chip_crisis_tween.kill()
		_money_chip_crisis_tween = null
	if _hud_money_chip != null:
		_hud_money_chip.modulate = Color.WHITE
	# Если всё ещё в zero-state (money <= 0) — перезапустить breathing.
	if _money_chip_state == "zero" and _hud_money_chip != null:
		_money_chip_breathing_tween = create_tween().set_loops()
		_money_chip_breathing_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_money_chip_breathing_tween.tween_property(_hud_money_chip, "modulate:a", 0.7, 1.0)
		_money_chip_breathing_tween.tween_property(_hud_money_chip, "modulate:a", 1.0, 1.0)


# Обновление карточки БЮДЖЕТ. Артдир P4 §«Состав»:
# - setup-режим: payroll + cash + прогноз + start_cost + статус.
# - dev-режим: payroll + cash + «уже потрачено / прогноз» + runway-статус.
func _refresh_budget_panel() -> void:
	if _budget_panel == null or _budget_payroll_label == null:
		return
	# P10-C4: _budget_dirty флаг удалён — debounce даёт timer.
	var payroll: float = TeamManager.weekly_payroll(GameState.team)
	_budget_payroll_label.text = "$ %s/нед" % _format_money(payroll)
	_budget_cash_label.text = "$ %s" % _format_money(GameState.money)
	if GameState.has_active_project():
		# Dev-режим.
		var rem: Dictionary = EconomyForecast.predict_remaining(GameState.current_project, GameState.team)
		var spent_so_far: int = int(payroll * float(rem.get("weeks_in_dev", 0)))
		var total_cost_est: int = spent_so_far + int(rem.get("remaining_cost", 0)) + int(ProjectManager.PROJECT_START_COST)
		_budget_forecast_label.text = "$ %s / ~ $ %s" % [_format_money(spent_so_far), _format_money(total_cost_est)]
		_budget_start_cost_label.get_parent().visible = false
		# P9 Задача 5a: revenue range — по текущему проекту.
		var rev_range_dev: Dictionary = EconomyForecast.predict_revenue_range(
			GameState.current_project.console_id, GameState.current_project.genre_id)
		if rev_range_dev.is_empty():
			_budget_revenue_label.text = "—"
			_budget_revenue_label.get_parent().visible = false
		else:
			_budget_revenue_label.get_parent().visible = true
			_budget_revenue_label.text = _format_revenue_range(rev_range_dev)
		# Статус — runway.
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
		# Setup-режим: прогноз будущего проекта.
		_budget_start_cost_label.get_parent().visible = true
		var focus: Dictionary = _collect_focus_weights()
		var genre_id: String = _selected_id(_genre_pick, ContentLoader.genre_ids())
		# P9 Задача 5a: revenue range — нужны и genre и console.
		var console_id_sel: String = _selected_id(_console_pick, ContentLoader.console_ids())
		var rev_range: Dictionary = EconomyForecast.predict_revenue_range(console_id_sel, genre_id)
		if rev_range.is_empty():
			_budget_revenue_label.text = "—"
		else:
			_budget_revenue_label.text = _format_revenue_range(rev_range)
		_budget_revenue_label.get_parent().visible = true
		if genre_id == "" or GameState.team.is_empty():
			# Нет данных для прогноза.
			_budget_forecast_label.text = "~ выберите параметры"
			_budget_status_label.text = ""
			_budget_hint_label.text = ""
			return
		var forecast: Dictionary = EconomyForecast.predict_project(GameState.team, focus, genre_id)
		var weeks: int = int(forecast.get("weeks", 0))
		_budget_forecast_label.text = "~ $ %s" % _format_money(float(forecast.get("cost", 0)))
		# Статус по affordability.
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


# Форматирует диапазон дохода: «~$ 12k – 22k» или «~$ 15k» если low ≈ high.
func _format_revenue_range(rev: Dictionary) -> String:
	var low: int = int(rev.get("low", 0))
	var high: int = int(rev.get("high", 0))
	var mid: int = int(rev.get("mid", 0))
	# «Узкий» диапазон — если low/high различаются < 15% от mid.
	if mid > 0 and abs(high - low) <= int(0.15 * float(mid)):
		return "~ $ %s" % _format_money(float(mid))
	return "~ $ %s – %s" % [_format_money(float(low)), _format_money(float(high))]


# P4: помечаем budget dirty, чтобы пересчёт пошёл через debounce.
func _mark_budget_dirty() -> void:
	# P10-C4: debounce через timer достаточен, флаг _budget_dirty был мёртвый.
	if _budget_refresh_timer != null:
		_budget_refresh_timer.stop()
		_budget_refresh_timer.start()


# P4: КРИЗИС layoff sub-modal — игрок выбирает кого уволить.
# Открываем второй EventModal в виде списка сотрудников с salary.
# Тут используем простую реализацию через временный VBox-popup.
func _show_layoff_picker(event_id: int) -> void:
	# Простой modal: PanelContainer центром экрана со списком сотрудников.
	# Проход 2 / Этап 1: CenterContainer-обёртка вместо PRESET_CENTER
	# (баг центрирования: переписывает абсолютную координату).
	var modal_wrap := CenterContainer.new()
	modal_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(modal_wrap)
	var modal := PanelContainer.new()
	modal.custom_minimum_size = Vector2(420, 0)
	modal_wrap.add_child(modal)
	# P5 Задача 3: layoff picker тоже паузит время. tree_exited снимает паузу.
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
		# P10-E2: <= 2 (не <= 1) — нельзя оставить себя с 1 челом, иначе пустая
		# команда на 4 стадии = катастрофа без game over.
		btn.disabled = GameState.team.size() <= 2
		var emp_id: String = emp.id
		btn.pressed.connect(func():
			# Применяем layoff и закрываем sub-modal + основное событие.
			CrisisManager.apply_layoff(emp_id)
			EventsManager.resolve(event_id, "layoff")
			if is_instance_valid(modal):
				modal.queue_free())
		row.add_child(btn)
		vbox.add_child(row)
	# Кнопка «Отмена» → возврат на endure (default).
	var cancel := Button.new()
	cancel.text = "Отмена (терпеть)"
	cancel.pressed.connect(func():
		EventsManager.resolve(event_id, "endure")
		if is_instance_valid(modal):
			modal.queue_free())
	vbox.add_child(cancel)


# --- P16-D: Era Glitch Effect ---

# Инициализировать EraGlitchEffect и подключить к сигналу GameState.release_glitch_triggered.
func _init_era_glitch_effect() -> void:
	var glitch_effect := EraGlitchEffect.new()
	glitch_effect.name = "EraGlitchEffect"
	# CanvasLayer добавляем к родителю этого Control (scene root), а не к self.
	# Это гарантирует layer поверх всего UI.
	var parent: Node = get_parent()
	if parent == null:
		parent = self
	parent.add_child(glitch_effect)
	# Подписываем на сигнал релиза.
	GameState.release_glitch_triggered.connect(glitch_effect.trigger)


# =============================================================================
# P20-A6: Экран выбора дистрибуции после релиза
# =============================================================================

# Инстанцирует PostReleaseChoice overlay поверх основного UI.
# Вызывается при сигнале GameState.post_release_choice_required.
# Не блокирует поток — overlay появляется асинхронно, время продолжает идти.
func _on_post_release_choice_required(released_game: ReleasedGame) -> void:
	# Не дублируем overlay — если уже есть, не открываем второй.
	for child in get_children():
		if child is PostReleaseChoice:
			return
	var scene = load("res://scenes/ui/post_release_choice.tscn")
	if scene == null:
		push_error("phase_0_ui: не удалось загрузить post_release_choice.tscn")
		return
	var instance := scene.instantiate() as PostReleaseChoice
	if instance == null:
		push_error("phase_0_ui: post_release_choice.tscn не является PostReleaseChoice")
		return
	add_child(instance)
	instance.populate(released_game)
	instance.appear()
	instance.choice_made.connect(_on_post_release_choice_made.bind(released_game))


# Обработчик выбора дистрибуции. Применяет эффект на released_game и
# эмитит GameState.post_release_choice_made для других слушателей.
func _on_post_release_choice_made(choice: String, params: Dictionary, released_game: ReleasedGame) -> void:
	# Эффект издателя на revenue уже применён внутри PostReleaseChoice._on_publisher_selected.
	# Здесь только финальный toast + сигнал.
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
			pass  # Тихий пропуск — нет toast.


# P20-A2 / Слой 2 — релиз конкурента: slide-in карточка справа. Карточка
# placeholder, Артдир заменит концептом. Создаётся через
# ContextAnimations.play_competitor_slide — авто-удаляется через 5 секунд.
func _p20a2_on_competitor_released(release_data: Dictionary) -> void:
	if release_data == null:
		return
	# Headless / pre-build guard: при инжекции событий до построения UI
	# self.get_viewport() есть, но карточка может появиться поверх pause-overlay.
	# Не блокируем — overlay сам рисуется поверх и закроет.
	ContextAnimations.play_competitor_slide(self, release_data)
