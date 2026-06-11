extends Node

# Runs N games with different RNG seeds and prints an aggregate table.
# Ensures the risk+growth curve holds across seeds, not just one lucky run.
#
# Launch: Godot --headless --path . -- --sweep

# END_YEAR is one past the finale trigger (2026) so seeds that reach 2026
# have room for the finale tick and post-finale layer drain.
const END_YEAR: int = 2027
const TICK_CAP: int = 10000

# Canonical enum access for finale layer checks.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

const SEEDS: Array[int] = [
	0xBADCAFE, 0xC0FFEE, 0xDEADBEEF, 0xFEEDFACE, 0x1234567,
	0xABCDEF0, 0x55AA55A, 0x13579BD, 0x2468ACE, 0x9ABCDEF,
]

var _rng := RandomNumberGenerator.new()
var _project_counter: int = 0
var _results: Array = []
var _started: bool = false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if _started:
		return
	_started = true
	print("=== Balance sweep: %d runs to year %d ===" % [SEEDS.size(), END_YEAR])
	for seed_value in SEEDS:
		var summary: Dictionary = _run_one(seed_value)
		_results.append(summary)
		print("seed=0x%X | money=%d | rel=%d | team=%d | avg=%.1f | endg=%s | rel_before_collapse=%d | min_money=%d" % [
			seed_value, summary.money, summary.releases, summary.team, summary.avg_rating,
			"yes" if summary.endgame else "no",
			summary.releases_before_collapse, summary.min_money,
		])
	_print_aggregate()
	get_tree().quit(0)


# Single run: reset state, simulate, collect metrics.
# avg money skews high due to endgame; short-loop metrics reveal whether the
# core loop is survivable (see releases_before_collapse, ge3_collapse).
func _run_one(seed_value: int) -> Dictionary:
	GameState.reset()
	TimeManager.reset()
	_rng.seed = seed_value
	GameState.events_rng.seed = seed_value ^ 0xACE1ACE1  # separate seed for life events
	_project_counter = 0
	_complete_prologue_safely()
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)
	var ticks: int = 0
	# Early-bankruptcy metrics: track cash floor and first "critical red" event.
	var min_money: float = GameState.money
	var min_team_size: int = GameState.team.size()
	var releases_at_min_team: int = 0          # releases count when team first hit 0
	var releases_before_first_red: int = -1    # releases count before first money < -10k
	var bankrupt_event_week: int = -1          # week of first money < -10k crossing
	var released_seen: int = 0
	# --journal: per-week money trace for the first seed only. Two sweep runs
	# diffed on this trace pinpoint the exact week the money nondeterminism
	# first appears (the sweep watch from the polishing pass).
	var journal: bool = "--journal" in OS.get_cmdline_user_args() and seed_value == SEEDS[0]
	# Reads canonical enum finale_layer; legacy String mirror has been removed.
	while TimeManager.get_year() <= END_YEAR and ticks < TICK_CAP and GameState.finale_layer != FinaleStateConst.FinaleState.ENDING_DONE:
		_player_turn()
		TimeManager.advance(1)
		ticks += 1
		if journal:
			print("[J] w=%d m=%d" % [TimeManager.current_week, int(GameState.money)])
		# Track run-health floor values each tick.
		if GameState.money < min_money:
			min_money = GameState.money
		if GameState.team.size() < min_team_size:
			min_team_size = GameState.team.size()
			if min_team_size == 0:
				releases_at_min_team = GameState.released_games.size()
		# Record first moment cash drops below -10k and how many releases the run
		# had by then — "how far did the loop carry the player before first crisis".
		if bankrupt_event_week < 0 and GameState.money < -10000.0:
			bankrupt_event_week = TimeManager.current_week
			releases_before_first_red = GameState.released_games.size()
		released_seen = GameState.released_games.size()
	while GameState.finale_layer >= FinaleStateConst.FinaleState.LAYER_0_BLEEDING and GameState.finale_layer <= FinaleStateConst.FinaleState.LAYER_3_META:
		var lvl: Dictionary = FinaleManager.current_level()
		if lvl.is_empty():
			break
		var opts: Array = lvl.get("options", [])
		if opts.is_empty():
			break
		FinaleManager.choose(String(opts[0].get("key", "")))
	# Any in-progress project at loop exit is discarded (counts as "didn't ship").
	var rating_sum: int = 0
	var rating_max: int = 0
	for rg in GameState.released_games:
		rating_sum += rg.rating
		if rg.rating > rating_max: rating_max = rg.rating
	var avg: float = 0.0 if GameState.released_games.is_empty() else float(rating_sum) / GameState.released_games.size()
	var goals_done: int = 0
	for id in EndgameManager.GOAL_IDS:
		if bool(GameState.endgame_goals.get(id, false)):
			goals_done += 1
	# Releases before first crisis; if no crisis occurred, use total releases.
	var releases_before_collapse: int = releases_before_first_red if releases_before_first_red >= 0 else released_seen
	# Pass 29 — finale-arc metrics:
	# reached_finale = true once the finale layer ever fired in this run (any
	# non-NORMAL state). Bankruptcy short-circuits to a failure ending and
	# still counts as "reached" because the player saw a finale; runs that
	# simply timed out at 2027 with no finale layer return false.
	var reached_finale: bool = GameState.finale_layer != FinaleStateConst.FinaleState.NORMAL
	var final_year: int = TimeManager.START_YEAR + int(TimeManager.current_week / TimeManager.WEEKS_PER_YEAR)
	return {
		"seed": seed_value,
		"money": int(GameState.money),
		"releases": GameState.released_games.size(),
		"team": GameState.team.size(),
		"avg_rating": avg,
		"max_rating": rating_max,
		"tech_level": GameState.tech_level,
		"unlocks": GameState.unlocks.size(),
		"endgame": GameState.endgame_active,
		"pressure": GameState.endgame_pressure,
		"prestige": GameState.prestige_points,
		"goals": goals_done,
		"min_money": int(min_money),
		"min_team_size": min_team_size,
		"releases_at_min_team": releases_at_min_team,
		"releases_before_collapse": releases_before_collapse,
		"bankrupt_event_week": bankrupt_event_week,
		"reached_finale": reached_finale,
		"final_year": final_year,
	}


func _player_turn() -> void:
	_resolve_pending_events()
	if GameState.has_active_project() and GameState.current_project.is_finished():
		ReleaseManager.release(GameState.current_project)
		_player_invest_between()
	if not GameState.has_active_project():
		_start_new_project()
	if GameState.endgame_active and not GameState.finale_offered:
		var consoles: Array[String] = EraManager.available_console_ids(TimeManager.get_year())
		if consoles.is_empty():
			FinaleManager.request_finale()


func _resolve_pending_events() -> void:
	var queue: Array = GameState.pending_events.duplicate()
	for ev in queue:
		var choice: String = _resolve_choice(ev)
		EventsManager.resolve(int(ev.get("id", -1)), choice)


func _resolve_choice(ev: Dictionary) -> String:
	if String(ev.get("type", "")) == "meta_finale_started":
		return "enter"
	if String(ev.get("type", "")) == "campaign_complete":
		return "begin"
	# For dev-events: take "quality" options when affordable and project not near done.
	if bool(ev.get("dev_event", false)):
		return _resolve_dev_event_choice(ev)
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
		"crisis":
			# Take investor when an active project needs finishing (release can't
			# close without a team). Endure only when team is at minimum (1 person)
			# or no project is running — simulates a typical player who doesn't
			# sacrifice the team over a short cash dip.
			if GameState.team.size() <= 1:
				return "endure"
			if GameState.has_active_project():
				return "investor"
			if GameState.money < -10000.0:
				return "investor"
			return "endure"
	return String(ev.get("default", ""))


# Sweep AI dev-event resolver: take "quality" when cash buffer allows and project
# is not near 100%. publisher_preview is always accepted (cash + hype, net-positive).
func _resolve_dev_event_choice(ev: Dictionary) -> String:
	var t: String = String(ev.get("type", ""))
	var options: Array = ev.get("options", [])
	if options.is_empty():
		return String(ev.get("default", ""))
	match t:
		"publisher_preview":
			# Always accept — $4-5k bonus plus hype, unconditionally net-positive.
			return "accept"
		"bug_wave":
			# Refactor when cash buffer allows (>= $20k), otherwise ship_buggy.
			return "refactor" if GameState.money >= 20000.0 else "ship_buggy"
		"team_idea":
			# Accept with a healthy buffer (>= $25k), otherwise decline.
			return "accept" if GameState.money >= 25000.0 else "decline"
		"tech_pivot":
			# Expensive: 2-week delay. Only take with a large cash buffer.
			if GameState.money >= 40000.0:
				return "migrate" if options.size() > 0 and String(options[0].get("key", "")) == "migrate" else "integrate"
			return "stay" if options.size() > 0 and String(options[options.size()-1].get("key", "")) == "stay" else "decline"
		"polish_dilemma":
			# Late-stage: polish when cash allows, otherwise ship.
			return "polish" if GameState.money >= 15000.0 else "ship"
	# Generic fallback — первый вариант.
	return String(options[0].get("key", ev.get("default", "")))


func _complete_prologue_safely() -> void:
	var safe: Dictionary = {"morning": "observe", "idea": "soft", "witness": "deliver", "departure": "clean"}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))


func _start_new_project() -> void:
	var consoles: Array[String] = EraManager.available_console_ids(TimeManager.get_year())
	if consoles.is_empty():
		return
	# Retry the random console×genre×theme pick until ProjectManager accepts it
	# (era window, finale gate, money floor, etc.). Keeps QA logs clean without
	# touching baseline metrics — RNG stays deterministic per seed because every
	# attempt consumes the same number of randi() draws as a single pick used to.
	var console_id: String = ""
	var bias: Dictionary = {}
	var parent_franchise_id: String = ""
	var genre_id: String = ""
	var theme_id: String = ""
	for retry in 8:
		console_id = consoles[_rng.randi() % consoles.size()]
		bias = ContentLoader.get_console(console_id).get("genre_bias", {})
		parent_franchise_id = _pick_franchise_for_sequel(console_id, bias)
		if parent_franchise_id != "":
			genre_id = FranchiseManager.genre_for_franchise(parent_franchise_id)
		else:
			genre_id = _pick_genre_for_console(bias)
		theme_id = _pick_theme_for_genre(genre_id)
		if ProjectManager.can_start(genre_id, theme_id, console_id):
			break
	# If retries are exhausted, skip the start instead of triggering a noisy
	# push_error inside ProjectManager. The sweep loop will try again on the
	# next tick once the blocking gate (money floor, finale state, etc.) clears.
	if not ProjectManager.can_start(genre_id, theme_id, console_id):
		return
	var focus: Dictionary = _focus_for_genre(genre_id)
	_project_counter += 1
	ProjectManager.start_project("Проект #%d" % _project_counter, genre_id, theme_id, console_id, focus, parent_franchise_id)
	# Apply only editions available in the current era — prevents sweep from
	# claiming the digital ×1.80 multiplier that a real Phase-1 player cannot use.
	_setup_available_editions_for_current_project()


# Set selected_editions to all editions available in the current era, keeping
# sweep in sync with the live UI (editions_modal also gates by EDITION_MIN_ERA).
func _setup_available_editions_for_current_project() -> void:
	if not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	var current_era: Dictionary = EraManager.current_era()
	var current_era_id: String = String(current_era.get("id", ""))
	if current_era_id == "":
		return
	var available: Array = EditionsManager.available_editions_for_era(current_era_id)
	var ids: Array = []
	for ed in available:
		ids.append(String(ed.get("id", "")))
	if ids.is_empty():
		ids = ["standard"]
	project.selected_editions = ids
	project.edition_components = {}


func _pick_franchise_for_sequel(_console_id: String, bias: Dictionary) -> String:
	var summaries: Array = FranchiseManager.owned_franchises_summary()
	var good: Array = []
	for s in summaries:
		if float(s.get("weight", 0.0)) >= 60.0 and float(bias.get(s.get("genre_id", ""), 1.0)) >= 1.0:
			good.append(s)
	if good.is_empty():
		return ""
	if _rng.randf() >= 0.5:
		return ""
	return String(good[_rng.randi() % good.size()].get("id", ""))


func _player_invest_between() -> void:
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


func _pick_genre_for_console(bias: Dictionary) -> String:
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


func _print_aggregate() -> void:
	if _results.is_empty():
		return
	var money_sum: float = 0.0
	var money_min: float = INF
	var money_max: float = -INF
	var rating_sum: float = 0.0
	var releases_sum: int = 0
	var positive: int = 0
	var releases_list: Array[int] = []
	var collapse_list: Array[int] = []
	var ge3_collapse: int = 0
	var ge4_collapse: int = 0
	var no_collapse_at_all: int = 0
	var min_money_sum: float = 0.0
	for r in _results:
		money_sum += float(r.money)
		if float(r.money) < money_min: money_min = float(r.money)
		if float(r.money) > money_max: money_max = float(r.money)
		rating_sum += float(r.avg_rating)
		releases_sum += int(r.releases)
		if int(r.money) > 0: positive += 1
		releases_list.append(int(r.releases))
		var rbc: int = int(r.get("releases_before_collapse", 0))
		collapse_list.append(rbc)
		if rbc >= 3: ge3_collapse += 1
		if rbc >= 4: ge4_collapse += 1
		if int(r.get("bankrupt_event_week", -1)) < 0: no_collapse_at_all += 1
		min_money_sum += float(r.get("min_money", 0))
	var n: int = _results.size()
	releases_list.sort()
	collapse_list.sort()
	var median_releases: int = releases_list[n / 2]
	var median_collapse: int = collapse_list[n / 2]
	print("\n=== Aggregate ===")
	print("Final cash:    avg=%.0f  min=%.0f  max=%.0f" % [money_sum / n, money_min, money_max])
	print("Avg rating:    %.1f" % (rating_sum / n))
	print("Releases/run:  avg=%.1f  median=%d" % [float(releases_sum) / n, median_releases])
	print("Runs in profit: %d / %d" % [positive, n])
	# Key loop-health metric: "survived to 3-4 releases" measures loop durability,
	# not endgame reach. Counted as releases before first money < -10k crisis.
	print("Releases before first crisis: avg=%.1f median=%d" % [_avg(collapse_list), median_collapse])
	print("Reached >=3 releases before crisis: %d / %d  (%.0f%%)" % [ge3_collapse, n, 100.0 * ge3_collapse / n])
	print("Reached >=4 releases before crisis: %d / %d  (%.0f%%)" % [ge4_collapse, n, 100.0 * ge4_collapse / n])
	print("No crisis at all: %d / %d" % [no_collapse_at_all, n])
	print("Min cash floor (avg): %.0f" % (min_money_sum / n))
	# Pass 29 — share of runs that actually reached the finale arc (any layer
	# beyond NORMAL) and the average finish year so we can see whether the
	# typical playthrough lives to 2026 or stalls earlier.
	var reached: int = 0
	var year_sum: int = 0
	for r in _results:
		if bool(r.get("reached_finale", false)):
			reached += 1
		year_sum += int(r.get("final_year", 0))
	print("Reached finale-2026: %d / %d  (%.0f%%)" % [reached, n, 100.0 * reached / n])
	print("Average finish year: %.1f" % (float(year_sum) / n))


static func _avg(arr: Array[int]) -> float:
	if arr.is_empty():
		return 0.0
	var s: float = 0.0
	for v in arr: s += float(v)
	return s / float(arr.size())

