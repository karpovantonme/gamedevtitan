extends Node

# Realistic single-run headless simulation for balance calibration.
# Launch: Godot --headless --path . -- --sim  (see main.gd).
#
# Simulates a player who:
#   - starts a new project as soon as the previous one finishes;
#   - picks genre + theme by console bias and stage_weights;
#   - spends a portion of earnings on upgrades between releases;
#   - hires when cash allows;
#   - plays until END_YEAR.

# 10-year endgame window; finale is triggered by the player via request_finale.
const END_YEAR: int = 2005
const TICK_CAP: int = 10000

# Canonical enum access for finale layer checks.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

const TITLES_BY_GENRE: Dictionary = {
	"action": "Удар",
	"rpg": "Сказание",
	"strategy": "Поход",
	"puzzle": "Узел",
	"simulation": "Завод",
	"racing": "Скорость",
	"sports": "Стадион",
	"shooter": "Прорыв",
	"adventure": "Тропа",
	"platformer": "Прыжок",
}

var _rng := RandomNumberGenerator.new()
var _project_counter: int = 0
var _yearly_snapshots: Array = []
var _last_logged_year: int = 0
var _started: bool = false


func _ready() -> void:
	_rng.seed = 0xBADCAFE
	GameState.events_rng.seed = 0xBADCAFE ^ 0xACE1ACE1
	_run.call_deferred()


func _run() -> void:
	if _started:
		return
	_started = true
	_log("=== GameDevTitan headless run — realistic playthrough ===")
	_complete_prologue_safely()
	_seed_starting_team()
	_log("Start: year %d (%s). Cash: %.0f. Team payroll/week: %.0f" % [
		TimeManager.get_year(), EraManager.current_era().get("name", "?"),
		GameState.money, TeamManager.weekly_payroll(GameState.team),
	])
	_record_year_snapshot()
	_last_logged_year = TimeManager.get_year()

	var ticks: int = 0
	# Reads canonical enum finale_layer; legacy String mirror has been removed.
	# "completed" → ENDING_DONE; "in progress" → LAYER_0_BLEEDING..LAYER_3_META.
	while TimeManager.get_year() <= END_YEAR and ticks < TICK_CAP and GameState.finale_layer != FinaleStateConst.FinaleState.ENDING_DONE:
		_player_turn()
		TimeManager.advance(1)
		ticks += 1
		if TimeManager.get_year() != _last_logged_year:
			_record_year_snapshot()
			_last_logged_year = TimeManager.get_year()
	# If finale started but not finished, advance it to completion.
	while GameState.finale_layer >= FinaleStateConst.FinaleState.LAYER_0_BLEEDING and GameState.finale_layer <= FinaleStateConst.FinaleState.LAYER_3_META:
		var lvl: Dictionary = FinaleManager.current_level()
		if lvl.is_empty():
			break
		var opts: Array = lvl.get("options", [])
		if opts.is_empty():
			break
		FinaleManager.choose(String(opts[0].get("key", "")))

	_log("\n=== End of run (year %d) ===" % TimeManager.get_year())
	_log("Releases: %d, ticks: %d, cash: %.0f, team: %d" % [
		GameState.released_games.size(), ticks, GameState.money, GameState.team.size(),
	])
	_log_year_snapshots()
	_log_rating_distribution()
	_log_release_table()
	_log_life_events_summary()
	get_tree().quit(0)


# "Clean conscience" default path — minimises greed_score so balance reflects
# a normal playthrough rather than a greed-optimised one.
func _complete_prologue_safely() -> void:
	var safe_choices: Dictionary = {
		"morning": "observe",
		"idea": "soft",
		"witness": "deliver",
		"departure": "clean",
	}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		var scene_id: String = String(scene.get("id", ""))
		PrologueManager.choose(String(safe_choices.get(scene_id, "observe")))


func _player_turn() -> void:
	_resolve_pending_events()
	if GameState.has_active_project() and GameState.current_project.is_finished():
		_release_current_project()
		_player_invest_between()
	if not GameState.has_active_project():
		_start_new_project()
	# When in endgame with no consoles left (eras exhausted), request the finale.
	if GameState.endgame_active and not GameState.finale_offered:
		var consoles: Array[String] = EraManager.available_console_ids(TimeManager.get_year())
		if consoles.is_empty():
			FinaleManager.request_finale()


# "Average player" heuristic for life, retro, and director events.
func _resolve_pending_events() -> void:
	var queue: Array = GameState.pending_events.duplicate()
	for ev in queue:
		var choice: String = _resolve_choice(ev)
		EventsManager.resolve(int(ev.get("id", -1)), choice)


func _resolve_choice(ev: Dictionary) -> String:
	# Meta-finale has only one meaningful choice: enter.
	if String(ev.get("type", "")) == "meta_finale_started":
		return "enter"
	if String(ev.get("type", "")) == "campaign_complete":
		return "begin"
	match String(ev.get("type", "")):
		"burnout":
			return "rest" if GameState.money > EventsManager.COST_BURNOUT_REST * 3 else "talk"
		"parental_leave":
			return "full_pay" if GameState.money > EventsManager.COST_PARENTAL_FULL_PAY * 2 else "minimum"
		"quit_offer":
			return "retain" if GameState.money > EventsManager.QUIT_RETENTION_BONUS * 2 else "let_go"
		"retro_boom":
			return "remaster" if GameState.money > RetroManager.REMASTER_COST * 3 else "rerelease"
		"market_downturn":
			return "invest_marketing" if GameState.money > 50000.0 else "adapt"
		"lawsuit":
			return "settle" if GameState.money > 30000.0 else "fight"
		"talent_poach":
			return "retain" if GameState.money > 50000.0 else "let_go"
		"angel_investor":
			if GameState.money < 0.0:
				return "accept_big"
			elif GameState.money < 20000.0:
				return "small_loan"
			return "decline"
		"genre_hype_wave":
			return "ride"
		"expo_opportunity":
			return "accept" if GameState.has_active_project() and GameState.money > 10000.0 else "skip"
	return String(ev.get("default", ""))


func _start_new_project() -> void:
	var consoles: Array[String] = EraManager.available_console_ids(TimeManager.get_year())
	if consoles.is_empty():
		return
	var console_id: String = consoles[_rng.randi() % consoles.size()]
	var bias: Dictionary = ContentLoader.get_console(console_id).get("genre_bias", {})

	# 50% chance to pick a sequel when a suitable franchise exists (weight > 60).
	var parent_franchise_id: String = _pick_franchise_for_sequel(console_id)
	var genre_id: String
	if parent_franchise_id != "":
		genre_id = FranchiseManager.genre_for_franchise(parent_franchise_id)
	else:
		genre_id = _pick_genre_for_console(console_id, bias)
	var theme_id: String = _pick_theme_for_genre(genre_id)
	var focus: Dictionary = _focus_for_genre(genre_id)

	_project_counter += 1
	var title: String = "%s #%d" % [TITLES_BY_GENRE.get(genre_id, "Проект"), _project_counter]
	var project: Project = ProjectManager.start_project(title, genre_id, theme_id, console_id, focus, parent_franchise_id)
	if project == null:
		return


# Return a franchise id for a sequel when weight > 60 and console genre matches;
# 50% random skip so new IPs still appear. Returns "" when no sequel is chosen.
func _pick_franchise_for_sequel(console_id: String) -> String:
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	var good: Array = []
	var bias: Dictionary = ContentLoader.get_console(console_id).get("genre_bias", {})
	for s in summaries:
		if float(s.get("weight", 0.0)) >= 60.0 and float(bias.get(s.get("genre_id", ""), 1.0)) >= 1.0:
			good.append(s)
	if good.is_empty():
		return ""
	if _rng.randf() >= 0.5:
		return ""
	return String(good[_rng.randi() % good.size()].get("id", ""))


func _release_current_project() -> void:
	var project: Project = GameState.current_project
	if project == null or not ReleaseManager.can_release(project):
		return
	ReleaseManager.release(project)


func _player_invest_between() -> void:
	# Priority queue: 1) hire (faster team → faster projects → more cash),
	# 2) tech_level (speed gain, payroll savings), 3) unlocks (quality boost),
	# 4) train weak skills on starting employees.
	for _try in 3:
		var hired_someone: bool = false
		for candidate in HiringManager.candidates():
			var cost: float = HiringManager.hire_cost(candidate)
			if HiringManager.can_hire(candidate) and GameState.money > cost * 3 and GameState.team.size() < 6:
				HiringManager.hire(String(candidate.get("id", "")))
				hired_someone = true
				break
		if hired_someone:
			continue
		if UpgradesManager.can_upgrade_tech() and GameState.money > UpgradesManager.TECH_LEVEL_COST * 2:
			UpgradesManager.upgrade_tech()
			continue
		var bought_unlock: bool = false
		for unlock_id in UpgradesManager.unlocks_list():
			if UpgradesManager.can_buy_unlock(String(unlock_id)) and GameState.money > float(UpgradesManager.get_unlock(String(unlock_id)).get("cost", 0)) * 1.5:
				UpgradesManager.buy_unlock(String(unlock_id))
				bought_unlock = true
				break
		if bought_unlock:
			continue
		var trained: bool = false
		for emp in GameState.team:
			for stage in Project.STAGES:
				if UpgradesManager.can_train(emp.id, stage) and emp.skill_for(stage) < 0.7 and GameState.money > UpgradesManager.TRAIN_COST * 3:
					UpgradesManager.train(emp.id, stage)
					trained = true
					break
			if trained:
				break
		if not trained:
			break


func _pick_genre_for_console(_console_id: String, bias: Dictionary) -> String:
	var best_id: String = ""
	var best_value: float = -1.0
	for id in ContentLoader.genre_ids():
		var v: float = float(bias.get(id, 1.0))
		if v > best_value:
			best_value = v
			best_id = String(id)
	if best_id == "":
		var all_ids: Array = ContentLoader.genre_ids()
		return String(all_ids[_rng.randi() % all_ids.size()])
	return best_id


func _pick_theme_for_genre(genre_id: String) -> String:
	var best_id: String = ""
	var best_value: float = -1.0
	for id in ContentLoader.theme_ids():
		var fits: Dictionary = ContentLoader.get_theme(String(id)).get("genre_fit", {})
		var v: float = float(fits.get(genre_id, 1.0))
		if v > best_value:
			best_value = v
			best_id = String(id)
	if best_id == "":
		var all_ids: Array = ContentLoader.theme_ids()
		return String(all_ids[_rng.randi() % all_ids.size()])
	return best_id


# Normalise stage_weights from genre data into a focus allocation dict.
func _focus_for_genre(genre_id: String) -> Dictionary:
	var weights: Dictionary = ContentLoader.get_genre(genre_id).get("stage_weights", {})
	var out: Dictionary = {}
	var sum: float = 0.0
	for stage in Project.STAGES:
		var v: float = float(weights.get(stage, 1.0))
		out[stage] = v
		sum += v
	if sum > 0.0:
		for stage in Project.STAGES:
			out[stage] = float(out[stage]) / sum
	return out


func _seed_starting_team() -> void:
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)


func _record_year_snapshot() -> void:
	_yearly_snapshots.append({
		"year": TimeManager.get_year(),
		"week": TimeManager.current_week,
		"money": GameState.money,
		"releases": GameState.released_games.size(),
		"team": GameState.team.size(),
		"tech_level": GameState.tech_level,
		"unlocks": GameState.unlocks.size(),
		"era": EraManager.current_era().get("name", "?"),
	})


func _log_year_snapshots() -> void:
	_log("\nBy year:")
	_log("year | era      | money       | releases | team | tech | unlocks")
	for s in _yearly_snapshots:
		_log("%4d | %-8s | %11.0f | %8d | %4d | %.2f | %7d" % [
			s.year, s.era, s.money, s.releases, s.team, s.tech_level, s.unlocks,
		])


func _log_rating_distribution() -> void:
	if GameState.released_games.is_empty():
		return
	var sum: int = 0
	var min_r: int = 1000
	var max_r: int = -1
	var buckets: Dictionary = {"0-39": 0, "40-59": 0, "60-79": 0, "80-100": 0}
	for rg in GameState.released_games:
		sum += rg.rating
		if rg.rating < min_r: min_r = rg.rating
		if rg.rating > max_r: max_r = rg.rating
		if rg.rating < 40: buckets["0-39"] += 1
		elif rg.rating < 60: buckets["40-59"] += 1
		elif rg.rating < 80: buckets["60-79"] += 1
		else: buckets["80-100"] += 1
	_log("\nRatings: avg=%.1f min=%d max=%d" % [float(sum) / GameState.released_games.size(), min_r, max_r])
	_log("Distribution: %s" % str(buckets))


func _log_release_table() -> void:
	_log("\nLast 10 releases:")
	var games: Array = GameState.released_games
	var start: int = max(0, games.size() - 10)
	for i in range(start, games.size()):
		var rg: ReleasedGame = games[i]
		_log("%4d г.: «%s» (%s/%s/%s) rating=%d revenue=%.0f" % [
			TimeManager.START_YEAR + rg.week_released / TimeManager.WEEKS_PER_YEAR,
			rg.title, rg.genre_id, rg.theme_id, rg.console_id, rg.rating, rg.revenue,
		])


func _log_life_events_summary() -> void:
	var burnouts: int = 0
	var parental: int = 0
	var quits_let: int = 0
	var quits_retained: int = 0
	var departures: int = 0
	var director_events: Dictionary = {
		"market_downturn": 0, "lawsuit": 0, "talent_poach": 0,
		"angel_investor": 0, "genre_hype_wave": 0, "expo_opportunity": 0,
	}
	var director_ticks: int = 0
	var retro_events: Dictionary = {"remaster": 0, "rerelease": 0, "ignored": 0}
	for entry in GameState.event_log:
		var type_value: String = String(entry.get("type", ""))
		var ev_type: String = String(entry.get("event_type", ""))
		if type_value == "event_resolved":
			match ev_type:
				"burnout": burnouts += 1
				"parental_leave": parental += 1
				"quit_offer":
					if String(entry.get("choice", "")) == "retain": quits_retained += 1
					else: quits_let += 1
				_:
					if ev_type in director_events:
						director_events[ev_type] += 1
		elif type_value == "employee_left":
			departures += 1
		elif type_value == "director_tick":
			director_ticks += 1
		elif type_value == "retro_release":
			var kind: String = String(entry.get("kind", ""))
			if kind in retro_events: retro_events[kind] += 1
		elif type_value == "retro_ignored":
			retro_events["ignored"] += 1
	_log("\nLife events: burnout=%d, parental=%d, quit(let_go)=%d, quit(retained)=%d, departures=%d" % [
		burnouts, parental, quits_let, quits_retained, departures,
	])
	_log("Director (ticks=%d): %s" % [director_ticks, str(director_events)])
	_log("Retro: %s" % str(retro_events))
	_log_endgame_summary()


func _log_endgame_summary() -> void:
	if not GameState.endgame_active and not GameState.endgame_offered:
		_log("Endgame: not reached (campaign didn't run long enough).")
		return
	if not GameState.endgame_active:
		_log("Endgame: offered but not accepted.")
		return
	var goals_done: int = 0
	for id in EndgameManager.GOAL_IDS:
		if bool(GameState.endgame_goals.get(id, false)):
			goals_done += 1
	_log("Endgame: pressure %d/4, prestige=%d, goals done %d/%d" % [
		GameState.endgame_pressure, GameState.prestige_points,
		goals_done, EndgameManager.GOAL_IDS.size(),
	])
	for id in EndgameManager.GOAL_IDS:
		var done: bool = bool(GameState.endgame_goals.get(id, false))
		_log("  %s %s" % [("✓" if done else "·"), id])


func _log(msg: String) -> void:
	print(msg)
