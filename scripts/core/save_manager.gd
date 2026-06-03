extends Node

# Autoload "SaveManager". Serialises and restores a game run.
#
# Format: JSON at user://save.json. Root key "version" must match SAVE_VERSION;
# a mismatch rejects the load.
#
# State is split across two autoloads:
#   - GameState   — money, team, project, releases, reputation, campaign progress,
#                   tutorial flags, RNG seed, events, endgame/finale, prologue, etc.
#   - TimeManager — current_week, weeks_per_second.
# EraManager is derived from TimeManager.get_year(); it is not saved.
# All other managers are stateless; their runtime state lives in GameState.
#
# Save triggers:
#   - Autosave every 52 in-game weeks (one year). Subscribed to TimeManager.tick.
#   - Save on NOTIFICATION_WM_CLOSE_REQUEST (clean window close).
#   - Explicit save_to_file() call (e.g. from a Save menu item).
#
# Load trigger:
#   - "Continue" button in main_menu.gd (only active when has_valid_save()).
#     main.gd handles continue_pressed → SaveManager.load_from_file() → _start_ui().

signal save_completed(success: bool)
signal load_completed(success: bool)

const SAVE_PATH: String = "user://save.json"
const SAVE_VERSION: int = 1
const AUTOSAVE_INTERVAL_WEEKS: int = 52

# Not serialised — guards against double-autosave on the same week.
var _last_autosave_week: int = -1
# Suppresses autosave while load_from_file() is mutating TimeManager.current_week.
var _suppress_autosave: bool = false


func _ready() -> void:
	TimeManager.tick.connect(_on_week_tick)


func _notification(what: int) -> void:
	# Сохранение при штатном закрытии окна. headless --test не получает этого
	# уведомления (выход через get_tree().quit()) — но это нам и не нужно.
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		# In Layer 3 of the finale, the meta_layer intercepts the close event
		# (e.g. "are you sure?" prompt). Yield to it; it calls save itself if needed.
		if FinaleManager.is_finale_active() and FinaleManager.is_in_layer_3():
			return
		# Persist quit timestamp so the meta_layer can say "I waited N days" on next launch.
		GameState.last_quit_timestamp = int(Time.get_unix_time_from_system())
		if _should_save_on_exit():
			save_to_file()


func has_save() -> bool:
	# Content is not validated here; use has_valid_save() when that matters.
	return FileAccess.file_exists(SAVE_PATH)


func has_valid_save() -> bool:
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
	if not FileAccess.file_exists(SAVE_PATH):
		return true
	var err: int = DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	# remove_absolute via globalize_path is unreliable on some platforms; fall
	# back to DirAccess.remove when it fails.
	if err != OK:
		var dir := DirAccess.open("user://")
		if dir != null:
			err = dir.remove(SAVE_PATH.get_file())
	return err == OK


func save_to_file() -> bool:
	# Atomic write: write to .tmp first, then rename over the target.
	var payload: Dictionary = _build_payload()
	var text: String = JSON.stringify(payload, "\t")
	var tmp_path: String = SAVE_PATH + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("[SaveManager] cannot open %s for write (err=%d)" % [tmp_path, FileAccess.get_open_error()])
		save_completed.emit(false)
		return false
	f.store_string(text)
	f.close()
	var dir := DirAccess.open("user://")
	if dir == null:
		push_error("[SaveManager] cannot open user:// dir for rename")
		save_completed.emit(false)
		return false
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
	# Mark the loaded week as already autosaved to prevent an immediate autosave
	# on the very next tick after load.
	_last_autosave_week = TimeManager.current_week
	load_completed.emit(true)
	return true


func _on_week_tick(week: int) -> void:
	if _suppress_autosave:
		return
	# Autosave once per year. First autosave fires at week 52, not 0.
	if week <= 0:
		return
	if week % AUTOSAVE_INTERVAL_WEEKS != 0:
		return
	if _last_autosave_week == week:
		return
	_last_autosave_week = week
	save_to_file()


func _should_save_on_exit() -> bool:
	# Skip saving a blank state; nothing has been played yet.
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


# --- serialisation ---


func _build_payload() -> Dictionary:
	# Flat, human-readable keys make manual debugging and git diffs easier.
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
	var team_arr: Array = []
	for emp in GameState.team:
		team_arr.append((emp as Employee).to_dict())
	var released_arr: Array = []
	for rg in GameState.released_games:
		released_arr.append((rg as ReleasedGame).to_dict())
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
		"finale_level": GameState.finale_level,
		"finale_branch": GameState.finale_branch,
		"finale_offered": GameState.finale_offered,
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
		"cult_followers": GameState.cult_followers,
		# Runtime publication state of critics (not in critics.json).
		"critic_publication_state": CriticsManager.publication_state_to_dict(),
		"active_contracts": GameState.active_contracts.duplicate(true),
		"franchise_locked": GameState.franchise_locked.duplicate(true),
		"last_publisher_offer_week": GameState.last_publisher_offer_week,
		"next_publisher_offer_week": GameState.next_publisher_offer_week,
		"weekly_sales_history": SalesManager.weekly_sales_history_to_dict(),
		# Milestone ledger; persisted so "1M copies" stays celebrated across sessions.
		"studio_legacy": LegacyManager.to_dict(),
		# Engine Lab unlocks — ids of soft-tech nodes the studio has researched.
		"unlocked_engine_techs": _string_array_to_plain(GameState.unlocked_engine_techs),
	}


# Typed Array[float] does not survive JSON round-trip; downcast to plain Array.
func _floats_to_array(src: Array[float]) -> Array:
	var out: Array = []
	for v in src:
		out.append(float(v))
	return out


# Same as _floats_to_array, but for Array[String] — typed string arrays don't
# round-trip through JSON either.
func _string_array_to_plain(src: Array[String]) -> Array:
	var out: Array = []
	for v in src:
		out.append(String(v))
	return out


# --- deserialisation ---


func _apply_payload(payload: Dictionary) -> void:
	# Reset to defaults first so future fields not present in the save file
	# come from reset(), not from stale in-memory state.
	# reset() also fires PrologueManager.start() and various emits — that is
	# intentional; we overwrite them immediately below.
	GameState.reset()
	var time_data: Dictionary = payload.get("time", {})
	TimeManager.current_week = int(time_data.get("current_week", 0))
	# Always start paused after load so the UI has time to initialise before ticks fire.
	TimeManager.weeks_per_second = 0.0
	TimeManager._accumulator = 0.0
	TimeManager._modal_pause_count = 0
	var gs: Dictionary = payload.get("game_state", {})
	_apply_game_state(gs)


func _apply_game_state(d: Dictionary) -> void:
	GameState.studio_name = String(d.get("studio_name", "Студия игрока"))
	GameState.money = float(d.get("money", GameState.STARTING_MONEY))
	GameState.team.clear()
	for raw in d.get("team", []):
		if typeof(raw) == TYPE_DICTIONARY:
			GameState.team.append(Employee.from_dict(raw))
	GameState.released_games.clear()
	for raw in d.get("released_games", []):
		if typeof(raw) == TYPE_DICTIONARY:
			GameState.released_games.append(ReleasedGame.from_dict(raw))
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
	# Rebuild the typed Array[float] from plain JSON array.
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
	# Migration from legacy String `finale_state` to int `finale_layer`.
	# New saves always write finale_layer (int); old saves used finale_state (String).
	# "completed" → ENDING_DONE (6); anything else → NORMAL (0).
	# "in_progress" had no clean mapping to the new 7-layer model, so it resets
	# to NORMAL rather than leaving the run in an undefined finale state.
	if d.has("finale_layer"):
		GameState.finale_layer = int(d.get("finale_layer", 0))
	else:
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
	GameState.cult_followers = int(d.get("cult_followers", 0))
	var pub_state: Variant = d.get("critic_publication_state", {})
	if typeof(pub_state) == TYPE_DICTIONARY:
		CriticsManager.publication_state_from_dict(pub_state)
	var raw_contracts: Variant = d.get("active_contracts", [])
	if typeof(raw_contracts) == TYPE_ARRAY:
		GameState.active_contracts = Array(raw_contracts).duplicate(true)
	var raw_locked: Variant = d.get("franchise_locked", {})
	if typeof(raw_locked) == TYPE_DICTIONARY:
		GameState.franchise_locked = Dictionary(raw_locked).duplicate(true)
	GameState.last_publisher_offer_week = int(d.get("last_publisher_offer_week", -999))
	GameState.next_publisher_offer_week = int(d.get("next_publisher_offer_week", -1))
	var raw_sales_history: Variant = d.get("weekly_sales_history", {})
	if typeof(raw_sales_history) == TYPE_DICTIONARY:
		SalesManager.weekly_sales_history_from_dict(raw_sales_history)
	var raw_legacy: Variant = d.get("studio_legacy", {})
	if typeof(raw_legacy) == TYPE_DICTIONARY:
		LegacyManager.from_dict(raw_legacy)
	else:
		LegacyManager.reset()
	# Engine Lab unlocks — defaults to empty so old saves stay sweep-baseline.
	GameState.unlocked_engine_techs.clear()
	var raw_engine_techs: Variant = d.get("unlocked_engine_techs", [])
	if typeof(raw_engine_techs) == TYPE_ARRAY:
		for v in raw_engine_techs:
			GameState.unlocked_engine_techs.append(String(v))
	# Emit all changed signals so UI nodes update to the restored values.
	GameState.money_changed.emit(GameState.money)
	GameState.team_changed.emit()
	GameState.tech_level_changed.emit(GameState.tech_level)
	GameState.reputation_changed.emit(GameState.reputation, 0.0, "load")
	GameState.hype_changed.emit(GameState.hype, 0.0, "load")
	GameState.fanbase_changed.emit(GameState.fanbase, 0.0, "load")
	GameState.greed_changed.emit(GameState.greed_score, 0, "load")
	if GameState.current_project != null:
		GameState.project_started.emit(GameState.current_project)
