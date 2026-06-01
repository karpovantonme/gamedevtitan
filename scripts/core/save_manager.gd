extends Node

# SaveManager — сохранение и загрузка партии (P8-S1).
#
# Save format: JSON, путь user://save.json (платформенно-нейтральный user data).
# Версионирование: ключ "version" в корне. При несовпадении — отказ загрузки.
#
# State хранится в двух autoload'ах:
#   - GameState  — деньги, команда, проект, релизы, репутация, прогресс кампании,
#                  tutorial-флаги, RNG seed, события, эндгейм/финал, пролог, и т.д.
#   - TimeManager — current_week, weeks_per_second (speed).
# EraManager — derived из year (TimeManager.get_year()), не сохраняем.
# Managers (CrisisManager, HypeManager, ...) — static, держат state в GameState.
#
# Триггеры сохранения:
#   - Автосохранение раз в 52 игровых недели (год). Подписка на TimeManager.tick.
#   - Сохранение при выходе из игры (NOTIFICATION_WM_CLOSE_REQUEST).
#   - Явный save_to_file() (например, из меню «Сохранить»).
#
# Триггеры загрузки:
#   - Кнопка «Продолжить» в главном меню (main_menu.gd) — активна, если есть
#     валидный save. main.gd обрабатывает continue_pressed → SaveManager.load_from_file()
#     → _start_ui() с уже восстановленным state.

signal save_completed(success: bool)
signal load_completed(success: bool)

const SAVE_PATH: String = "user://save.json"
const SAVE_VERSION: int = 1
const AUTOSAVE_INTERVAL_WEEKS: int = 52

# Последняя неделя, в которую делали автосохранение. Не сериализуем — это
# runtime-флаг, защищает от двойного autosave в одну и ту же неделю.
var _last_autosave_week: int = -1
# Внутренний флаг — отключает автосохранение во время процесса loadFromFile
# (мы дёргаем TimeManager.current_week, чтобы избежать спама).
var _suppress_autosave: bool = false


func _ready() -> void:
	# Подписываемся на тик. Каждые AUTOSAVE_INTERVAL_WEEKS делаем автосохранение.
	TimeManager.tick.connect(_on_week_tick)


func _notification(what: int) -> void:
	# Сохранение при штатном закрытии окна. headless --test не получает этого
	# уведомления (выход через get_tree().quit()) — но это нам и не нужно.
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		# Проход 21 / A1 — решение PO #3 (АДДЕНДУМ 2026-05-29).
		# В Слое 3 финала закрытие окна должно перехватывать meta_layer (A5),
		# а не автосейв. Уступаем — meta_layer сам решит что делать (perehvat
		# первой/второй/третьей попытки выхода, сценарий «уверен?» из A5 #4).
		if FinaleManager.is_finale_active() and FinaleManager.is_in_layer_3():
			return
		# Запоминаем timestamp выхода — A5 (meta_layer) использует для мета-реплик
		# «Я ждал тебя N дней» при следующем запуске.
		GameState.last_quit_timestamp = int(Time.get_unix_time_from_system())
		# Сохраняем только если есть смысл (есть прогресс — пролог завершён
		# или хотя бы один тик уже был). Иначе остаётся «свежее меню».
		if _should_save_on_exit():
			save_to_file()


# --- API ---


func has_save() -> bool:
	# Файл существует. Не валидируем содержимое — это делает has_valid_save().
	return FileAccess.file_exists(SAVE_PATH)


func has_valid_save() -> bool:
	# Файл существует И парсится как JSON с нужной версией.
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	return int(parsed.get("version", -1)) == SAVE_VERSION


func clear_save() -> bool:
	# Удалить save-файл. Используется когда «Новая игра» поверх старого save
	# не должна сохранить старое состояние при первом autosave-тике (на самом
	# деле новая игра пишет поверх и так — но симметричный API не помешает).
	if not FileAccess.file_exists(SAVE_PATH):
		return true
	var err: int = DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	# В Godot 4 для user:// нужен абсолютный путь, но remove_absolute не всегда
	# работает на стандартных платформах через globalize_path — пробуем DirAccess.
	if err != OK:
		var dir := DirAccess.open("user://")
		if dir != null:
			err = dir.remove(SAVE_PATH.get_file())
	return err == OK


func save_to_file() -> bool:
	# Собираем dict, сериализуем в JSON, пишем в файл атомарно (через .tmp + rename).
	var payload: Dictionary = _build_payload()
	var text: String = JSON.stringify(payload, "\t")
	# Атомарность: пишем во временный, потом переименовываем.
	var tmp_path: String = SAVE_PATH + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("[SaveManager] cannot open %s for write (err=%d)" % [tmp_path, FileAccess.get_open_error()])
		save_completed.emit(false)
		return false
	f.store_string(text)
	f.close()
	# Rename через DirAccess: безопаснее, чем перезаписывать целевой файл напрямую.
	var dir := DirAccess.open("user://")
	if dir == null:
		push_error("[SaveManager] cannot open user:// dir for rename")
		save_completed.emit(false)
		return false
	# Удалим целевой (если есть) и переименуем tmp → save.
	if FileAccess.file_exists(SAVE_PATH):
		dir.remove(SAVE_PATH.get_file())
	var rename_err: int = dir.rename(tmp_path.get_file(), SAVE_PATH.get_file())
	if rename_err != OK:
		push_error("[SaveManager] rename failed (err=%d)" % rename_err)
		save_completed.emit(false)
		return false
	save_completed.emit(true)
	return true


func load_from_file() -> bool:
	# Прочитать save.json, проверить версию, применить к GameState/TimeManager.
	if not FileAccess.file_exists(SAVE_PATH):
		push_warning("[SaveManager] no save file at %s" % SAVE_PATH)
		load_completed.emit(false)
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		push_error("[SaveManager] cannot open %s for read" % SAVE_PATH)
		load_completed.emit(false)
		return false
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("[SaveManager] save file is not a JSON object")
		load_completed.emit(false)
		return false
	var payload: Dictionary = parsed
	var version: int = int(payload.get("version", -1))
	if version != SAVE_VERSION:
		push_error("[SaveManager] save version mismatch: file=%d expected=%d" % [version, SAVE_VERSION])
		load_completed.emit(false)
		return false
	_suppress_autosave = true
	_apply_payload(payload)
	_suppress_autosave = false
	# После применения отмечаем «уже автосохранялись на этой неделе», чтобы
	# свежая загрузка не триггерила автосейв на следующем же тике.
	_last_autosave_week = TimeManager.current_week
	load_completed.emit(true)
	return true


# --- internals ---


func _on_week_tick(week: int) -> void:
	if _suppress_autosave:
		return
	# Автосохранение раз в год. Условие: week > 0, week % 52 == 0, и мы ещё
	# не сохраняли на эту неделю. Первый автосейв — на week=52, не на 0.
	if week <= 0:
		return
	if week % AUTOSAVE_INTERVAL_WEEKS != 0:
		return
	if _last_autosave_week == week:
		return
	_last_autosave_week = week
	save_to_file()


func _should_save_on_exit() -> bool:
	# Не сохраняем «пустое» состояние: если игрок в пролог-меню и ничего не
	# тикнуло — нет смысла писать пустоту поверх старого save.
	if TimeManager.current_week > 0:
		return true
	# Или если уже что-то нажали (есть команда, выбран первый проект и т.д.).
	if GameState.released_games.size() > 0:
		return true
	if GameState.current_project != null:
		return true
	if GameState.prologue_state == "completed":
		return true
	return false


# --- сериализация ---


func _build_payload() -> Dictionary:
	# Финальная структура save.json. Имена ключей плоские, читаемые — это
	# облегчает диффы и ручные правки при отладке.
	return {
		"version": SAVE_VERSION,
		"saved_at_week": TimeManager.current_week,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"time": _serialize_time(),
		"game_state": _serialize_game_state(),
	}


func _serialize_time() -> Dictionary:
	return {
		"current_week": TimeManager.current_week,
		"weeks_per_second": TimeManager.weeks_per_second,
	}


func _serialize_game_state() -> Dictionary:
	# Team: массив сериализованных Employee.
	var team_arr: Array = []
	for emp in GameState.team:
		team_arr.append((emp as Employee).to_dict())
	# Released games.
	var released_arr: Array = []
	for rg in GameState.released_games:
		released_arr.append((rg as ReleasedGame).to_dict())
	# Current project: nullable.
	var current_project_data: Variant = null
	if GameState.current_project != null:
		current_project_data = (GameState.current_project as Project).to_dict()
	return {
		"studio_name": GameState.studio_name,
		"money": GameState.money,
		"team": team_arr,
		"released_games": released_arr,
		"current_project": current_project_data,
		"tech_level": GameState.tech_level,
		"unlocks": GameState.unlocks.duplicate(true),
		"relationships": GameState.relationships.duplicate(true),
		"event_log": GameState.event_log.duplicate(true),
		"pending_events": GameState.pending_events.duplicate(true),
		"events_rng_seed": int(GameState.events_rng.seed),
		"_events_counter": GameState._events_counter,
		"reputation": GameState.reputation,
		"hype": GameState.hype,
		"fanbase": GameState.fanbase,
		"critics": GameState.critics.duplicate(true),
		"franchises": GameState.franchises.duplicate(true),
		"_franchise_counter": GameState._franchise_counter,
		"money_history": _floats_to_array(GameState.money_history),
		"last_director_tick_week": GameState.last_director_tick_week,
		"last_director_event_week": GameState.last_director_event_week,
		"market_downturn_end_week": GameState.market_downturn_end_week,
		"endgame_active": GameState.endgame_active,
		"endgame_offered": GameState.endgame_offered,
		"endgame_pressure": GameState.endgame_pressure,
		"endgame_last_pressure_check_week": GameState.endgame_last_pressure_check_week,
		"prestige_points": GameState.prestige_points,
		"endgame_goals": GameState.endgame_goals.duplicate(true),
		"prologue_state": GameState.prologue_state,
		"prologue_scene_index": GameState.prologue_scene_index,
		"prologue_choices": GameState.prologue_choices.duplicate(true),
		"greed_score": GameState.greed_score,
		# Legacy `finale_state` String is no longer written to new saves; old
		# saves still load via the migration block in _apply_game_state below.
		"finale_level": GameState.finale_level,
		"finale_branch": GameState.finale_branch,
		"finale_offered": GameState.finale_offered,
		# Проход 21 / A1 — слоёвая модель (решение PO #2).
		"finale_layer": GameState.finale_layer,
		"finale_ending": GameState.finale_ending,
		"finale_idle_seconds": GameState.finale_idle_seconds,
		"broke_ui_count": GameState.broke_ui_count,
		"narrator_reactions_count": GameState.narrator_reactions_count,
		"ui_manipulations_count": GameState.ui_manipulations_count,
		"last_quit_timestamp": GameState.last_quit_timestamp,
		"team_high_burnout_count": GameState.team_high_burnout_count,
		"consecutive_weeks_in_red": GameState.consecutive_weeks_in_red,
		"crisis_endure_active": GameState.crisis_endure_active,
		"last_crisis_week": GameState.last_crisis_week,
		"tutorial_genres_open": GameState.tutorial_genres_open,
		"tutorial_themes_open": GameState.tutorial_themes_open,
		"tutorial_hiring_open": GameState.tutorial_hiring_open,
		"tutorial_upgrades_open": GameState.tutorial_upgrades_open,
		"tutorial_custom_focus_open": GameState.tutorial_custom_focus_open,
		"game_reports_shown_count": GameState.game_reports_shown_count,
		# P15-A #5: cult_followers.
		"cult_followers": GameState.cult_followers,
		# P15-A §3: критики — publication state (runtime, не в critics.json).
		"critic_publication_state": CriticsManager.publication_state_to_dict(),
		# Проход 17 / A #17 — контракты издателей и заблокированные франшизы.
		"active_contracts": GameState.active_contracts.duplicate(true),
		"franchise_locked": GameState.franchise_locked.duplicate(true),
		"last_publisher_offer_week": GameState.last_publisher_offer_week,
		"next_publisher_offer_week": GameState.next_publisher_offer_week,
		# Проход 17 / A — sparkline история продаж.
		"weekly_sales_history": SalesManager.weekly_sales_history_to_dict(),
		# Pass 28 / Stream A0 — milestone ledger persistence. Studio legacy
		# survives save/load so "1M copies" stays celebrated across sessions.
		"studio_legacy": LegacyManager.to_dict(),
	}


# Array[float] напрямую в JSON не идёт типизированно — нормальный Array.
func _floats_to_array(src: Array[float]) -> Array:
	var out: Array = []
	for v in src:
		out.append(float(v))
	return out


# --- десериализация ---


func _apply_payload(payload: Dictionary) -> void:
	# Сбрасываем GameState в дефолт (это правильнее, чем доверять save'у заполнить
	# все поля — будущие поля по умолчанию приедут из reset()). Затем накатываем.
	# ВАЖНО: reset() триггерит PrologueManager.start() и кучу emit'ов — это OK,
	# дальше мы перепишем поля сверху.
	GameState.reset()
	# Time.
	var time_data: Dictionary = payload.get("time", {})
	TimeManager.current_week = int(time_data.get("current_week", 0))
	# weeks_per_second в обычной игре после загрузки ставим в 0 (пауза) — игрок
	# сам решит когда стартовать. Если в save был ×1/×2 — это полевая прихоть,
	# но безопаснее на загрузке держать паузу, чтобы UI успел построиться.
	TimeManager.weeks_per_second = 0.0
	TimeManager._accumulator = 0.0
	TimeManager._modal_pause_count = 0
	# GameState — поле за полем.
	var gs: Dictionary = payload.get("game_state", {})
	_apply_game_state(gs)


func _apply_game_state(d: Dictionary) -> void:
	GameState.studio_name = String(d.get("studio_name", "Студия игрока"))
	GameState.money = float(d.get("money", GameState.STARTING_MONEY))
	# Team — пересоздать Employee.from_dict.
	GameState.team.clear()
	for raw in d.get("team", []):
		if typeof(raw) == TYPE_DICTIONARY:
			GameState.team.append(Employee.from_dict(raw))
	# Released games.
	GameState.released_games.clear()
	for raw in d.get("released_games", []):
		if typeof(raw) == TYPE_DICTIONARY:
			GameState.released_games.append(ReleasedGame.from_dict(raw))
	# Current project (nullable).
	var cp_data: Variant = d.get("current_project", null)
	if typeof(cp_data) == TYPE_DICTIONARY:
		GameState.current_project = Project.from_dict(cp_data)
	else:
		GameState.current_project = null
	GameState.tech_level = float(d.get("tech_level", GameState.STARTING_TECH_LEVEL))
	GameState.unlocks = Dictionary(d.get("unlocks", {})).duplicate(true)
	GameState.relationships = Dictionary(d.get("relationships", {})).duplicate(true)
	GameState.event_log = Array(d.get("event_log", [])).duplicate(true)
	GameState.pending_events = Array(d.get("pending_events", [])).duplicate(true)
	GameState.events_rng.seed = int(d.get("events_rng_seed", 0))
	GameState._events_counter = int(d.get("_events_counter", 0))
	GameState.reputation = float(d.get("reputation", ReputationManager.STARTING_REPUTATION))
	GameState.hype = float(d.get("hype", 0.0))
	GameState.fanbase = float(d.get("fanbase", 0.0))
	GameState.critics = Array(d.get("critics", [])).duplicate(true)
	GameState.franchises = Dictionary(d.get("franchises", {})).duplicate(true)
	GameState._franchise_counter = int(d.get("_franchise_counter", 0))
	# money_history: разворачиваем обратно в Array[float].
	GameState.money_history.clear()
	for v in d.get("money_history", []):
		GameState.money_history.append(float(v))
	GameState.last_director_tick_week = int(d.get("last_director_tick_week", 0))
	GameState.last_director_event_week = int(d.get("last_director_event_week", 0))
	GameState.market_downturn_end_week = int(d.get("market_downturn_end_week", 0))
	GameState.endgame_active = bool(d.get("endgame_active", false))
	GameState.endgame_offered = bool(d.get("endgame_offered", false))
	GameState.endgame_pressure = int(d.get("endgame_pressure", 0))
	GameState.endgame_last_pressure_check_week = int(d.get("endgame_last_pressure_check_week", 0))
	GameState.prestige_points = int(d.get("prestige_points", 0))
	GameState.endgame_goals = Dictionary(d.get("endgame_goals", {})).duplicate(true)
	GameState.prologue_state = String(d.get("prologue_state", "not_started"))
	GameState.prologue_scene_index = int(d.get("prologue_scene_index", 0))
	GameState.prologue_choices = Dictionary(d.get("prologue_choices", {})).duplicate(true)
	GameState.greed_score = int(d.get("greed_score", 0))
	GameState.finale_level = int(d.get("finale_level", 0))
	GameState.finale_branch = String(d.get("finale_branch", ""))
	GameState.finale_offered = bool(d.get("finale_offered", false))
	# Проход 21 / A1 — миграция слоёвой модели (решение PO #2 АДДЕНДУМ 2026-05-29).
	# Если save содержит новое поле finale_layer (int) — берём как есть.
	# Если только legacy finale_state (String) — маппим:
	#   "completed" → ENDING_DONE (6)
	#   всё прочее ("not_started", "in_progress") → NORMAL (0).
	# Логика «in_progress → NORMAL»: старая модель «in_progress» соответствовала
	# 4-уровневому лабиринту в середине прохождения. В новой 7-слоёвой модели
	# нет способа корректно восстановить промежуточный слой → возвращаем в NORMAL,
	# чтобы старая партия не зависла в неопределённом состоянии финала.
	if d.has("finale_layer"):
		GameState.finale_layer = int(d.get("finale_layer", 0))
	else:
		# Миграция из legacy строки.
		var legacy_str: String = String(d.get("finale_state", "not_started"))
		if legacy_str == "completed":
			GameState.finale_layer = 6  # FinaleStateConst.FinaleState.ENDING_DONE
		else:
			GameState.finale_layer = 0  # NORMAL
	GameState.finale_ending = int(d.get("finale_ending", -1))
	GameState.finale_idle_seconds = float(d.get("finale_idle_seconds", 0.0))
	GameState.broke_ui_count = int(d.get("broke_ui_count", 0))
	GameState.narrator_reactions_count = int(d.get("narrator_reactions_count", 0))
	GameState.ui_manipulations_count = int(d.get("ui_manipulations_count", 0))
	GameState.last_quit_timestamp = int(d.get("last_quit_timestamp", 0))
	GameState.team_high_burnout_count = int(d.get("team_high_burnout_count", 0))
	GameState.consecutive_weeks_in_red = int(d.get("consecutive_weeks_in_red", 0))
	GameState.crisis_endure_active = bool(d.get("crisis_endure_active", false))
	GameState.last_crisis_week = int(d.get("last_crisis_week", -999))
	GameState.tutorial_genres_open = bool(d.get("tutorial_genres_open", false))
	GameState.tutorial_themes_open = bool(d.get("tutorial_themes_open", false))
	GameState.tutorial_hiring_open = bool(d.get("tutorial_hiring_open", false))
	GameState.tutorial_upgrades_open = bool(d.get("tutorial_upgrades_open", false))
	GameState.tutorial_custom_focus_open = bool(d.get("tutorial_custom_focus_open", false))
	GameState.game_reports_shown_count = int(d.get("game_reports_shown_count", 0))
	# P15-A #5: cult_followers.
	GameState.cult_followers = int(d.get("cult_followers", 0))
	# P15-A §3: publication state критиков.
	var pub_state: Variant = d.get("critic_publication_state", {})
	if typeof(pub_state) == TYPE_DICTIONARY:
		CriticsManager.publication_state_from_dict(pub_state)
	# Проход 17 / A #17 — контракты издателей и заблокированные франшизы.
	var raw_contracts: Variant = d.get("active_contracts", [])
	if typeof(raw_contracts) == TYPE_ARRAY:
		GameState.active_contracts = Array(raw_contracts).duplicate(true)
	var raw_locked: Variant = d.get("franchise_locked", {})
	if typeof(raw_locked) == TYPE_DICTIONARY:
		GameState.franchise_locked = Dictionary(raw_locked).duplicate(true)
	GameState.last_publisher_offer_week = int(d.get("last_publisher_offer_week", -999))
	GameState.next_publisher_offer_week = int(d.get("next_publisher_offer_week", -1))
	# Проход 17 / A — sparkline история продаж.
	var raw_sales_history: Variant = d.get("weekly_sales_history", {})
	if typeof(raw_sales_history) == TYPE_DICTIONARY:
		SalesManager.weekly_sales_history_from_dict(raw_sales_history)
	# Pass 28 / Stream A0 — milestone ledger restore.
	var raw_legacy: Variant = d.get("studio_legacy", {})
	if typeof(raw_legacy) == TYPE_DICTIONARY:
		LegacyManager.from_dict(raw_legacy)
	else:
		LegacyManager.reset()
	# Финальные emit'ы — чтобы UI подхватил восстановленные значения.
	GameState.money_changed.emit(GameState.money)
	GameState.team_changed.emit()
	GameState.tech_level_changed.emit(GameState.tech_level)
	GameState.reputation_changed.emit(GameState.reputation, 0.0, "load")
	GameState.hype_changed.emit(GameState.hype, 0.0, "load")
	GameState.fanbase_changed.emit(GameState.fanbase, 0.0, "load")
	GameState.greed_changed.emit(GameState.greed_score, 0, "load")
	if GameState.current_project != null:
		GameState.project_started.emit(GameState.current_project)
