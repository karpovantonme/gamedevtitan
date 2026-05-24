extends Node

# Balance sweep: запускает партию N раз с разными RNG-seed'ами и собирает
# сводную таблицу. Цель — убедиться, что баланс не «случайно сошёлся» на одном
# seed'е, а кривая «риск + подъём» держится поперёк прогонов.
#
# Запуск: Godot --headless --path . -- --sweep

const END_YEAR: int = 2005
const TICK_CAP: int = 10000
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
	print("=== Balance sweep: %d прогонов до %d г. ===" % [SEEDS.size(), END_YEAR])
	for seed_value in SEEDS:
		var summary: Dictionary = _run_one(seed_value)
		_results.append(summary)
		print("seed=0x%X | money=%d | releases=%d | team=%d | avg=%.1f | reach_endgame=%s | press=%d | prestige=%d | goals=%d" % [
			seed_value, summary.money, summary.releases, summary.team, summary.avg_rating,
			"yes" if summary.endgame else "no",
			summary.pressure, summary.prestige, summary.goals,
		])
	_print_aggregate()
	get_tree().quit(0)


# Одна партия: сброс state + полный run + сбор метрик.
func _run_one(seed_value: int) -> Dictionary:
	GameState.reset()
	TimeManager.reset()
	_rng.seed = seed_value
	GameState.events_rng.seed = seed_value ^ 0xACE1ACE1  # отдельный seed для жизненных событий
	_project_counter = 0
	_complete_prologue_safely()
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)
	var ticks: int = 0
	while TimeManager.get_year() <= END_YEAR and ticks < TICK_CAP and GameState.finale_state != "completed":
		_player_turn()
		TimeManager.advance(1)
		ticks += 1
	while GameState.finale_state == "in_progress":
		var lvl: Dictionary = FinaleManager.current_level()
		if lvl.is_empty():
			break
		var opts: Array = lvl.get("options", [])
		if opts.is_empty():
			break
		FinaleManager.choose(String(opts[0].get("key", "")))
	# Финализируем недоделанный проект — игнорируем (как «не успели»).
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
			# P4: AI sweep'а — берёт инвестора если идёт активный проект и
			# хочет его доделать (релиз без команды не закроется). Endure только
			# когда команда минимальна (1 чел) или нет проекта.
			# Это симулирует «обычного» игрока, который не теряет команду из-за
			# нескольких недель просадки.
			if GameState.team.size() <= 1:
				return "endure"
			if GameState.has_active_project():
				return "investor"
			if GameState.money < -10000.0:
				return "investor"
			return "endure"
	return String(ev.get("default", ""))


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
	var console_id: String = consoles[_rng.randi() % consoles.size()]
	var bias: Dictionary = ContentLoader.get_console(console_id).get("genre_bias", {})
	var parent_franchise_id: String = _pick_franchise_for_sequel(console_id, bias)
	var genre_id: String
	if parent_franchise_id != "":
		genre_id = FranchiseManager.genre_for_franchise(parent_franchise_id)
	else:
		genre_id = _pick_genre_for_console(bias)
	var theme_id: String = _pick_theme_for_genre(genre_id)
	var focus: Dictionary = _focus_for_genre(genre_id)
	_project_counter += 1
	ProjectManager.start_project("Проект #%d" % _project_counter, genre_id, theme_id, console_id, focus, parent_franchise_id)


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
	for r in _results:
		money_sum += float(r.money)
		if float(r.money) < money_min: money_min = float(r.money)
		if float(r.money) > money_max: money_max = float(r.money)
		rating_sum += float(r.avg_rating)
		releases_sum += int(r.releases)
		if int(r.money) > 0: positive += 1
	var n: int = _results.size()
	print("\n=== Сводка ===")
	print("Финал деньги:  avg=%.0f  min=%.0f  max=%.0f" % [money_sum / n, money_min, money_max])
	print("Рейтинг avg:   %.1f" % (rating_sum / n))
	print("Релизов/прогон: avg=%.1f" % (float(releases_sum) / n))
	print("Прогонов в плюс: %d / %d" % [positive, n])
