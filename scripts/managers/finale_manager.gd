class_name FinaleManager
extends RefCounted

# Preload gives us FinaleState / Ending enums without depending on the global
# class_name registry (which sometimes lags on hot reload).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")
# Preloaded layer-0 publication helper — fires once when the finale enters
# LAYER_0_BLEEDING. Kept as a preload (not lazy-load) so the editor catches
# parse errors in this manager rather than at runtime.
const Layer0PublicationConst = preload("res://scripts/finale/layer_0_publication.gd")

# Meta-finale.
#
# Two layers coexist for historical reasons:
#
# 1. Legacy 4-level maze (current_level / choose / apply_choice / FINALE_LEVELS /
#    _level_data / _level_3_data). Fed by test_loop, sweep, headless_run and
#    phase_0_ui level-0/3 renders. Now backed by the canonical int field
#    GameState.finale_layer: "in progress" = LAYER_0_BLEEDING..LAYER_3_META,
#    "completed" = ENDING_DONE.
#
# 2. Layered Stanley Parable model — new int field GameState.finale_layer
#    (FinaleStateConst.FinaleState). Six endings (FinaleStateConst.Ending):
#    ARCHITECT / GREEDY / SLEEPY / BURNED / BREAKER / TRANQUILITY. API below
#    under "=== New API ===".
#
# Legacy texts in _level_data(0..2) and _level_3_data() are exposed to the new
# layered systems via get_legacy_layer_narrative and get_legacy_level_3_for_branch.
# Legacy branch (default vs negative) is driven by MoralityTracker.is_negative_branch().
#
# Legacy trigger conditions:
#   - All five endgame goals complete, OR
#   - game year >= FINALE_TRIGGER_YEAR, OR
#   - explicit request_finale() from the player UI.

# Finale anchors to summer 2026 (end of era_modern). Earlier achievement-based
# triggers (Tier 5 endgame goals, rep + cult release) used to fire mid-arc and
# clip the modern / future spectrum; they're removed. Tier 5 stays as a
# gameplay peak inside endgame but no longer ends the run. Bankruptcy still
# leads to a Greedy ending through CrisisManager — that path is intentional.
const FINALE_TRIGGER_YEAR: int = 2026
const FINALE_LEVELS: int = 4  # legacy 4-level maze; do not change
const PROLOGUE_GREED_LIMIT: int = 50

# === New layered-model thresholds ===

# "Cult path" trigger threshold (rep >= this + has_cult_release).
const FINALE_REP_TRIGGER: float = 95.0

# Layer progression gates.
const LAYER_0_TO_1_WEEKS: int = 5
const LAYER_1_TO_2_REACTIONS: int = 8
const LAYER_2_TO_3_MANIPULATIONS: int = 15
const TRANQUILITY_IDLE_SECONDS: float = 30.0 * 60.0  # 30 idle minutes -> hidden ending
const BREAKER_BROKE_UI_THRESHOLD: int = 5
const BURNED_HIGH_BURNOUT_COUNT: int = 3
const ARCHITECT_FRANCHISE_GAMES: int = 5
const ARCHITECT_AVG_RATING: int = 80


# Layer-change and ending-chosen signals live on GameState
# (finale_layer_changed / finale_ending_chosen) because a RefCounted can't own
# signals. Layer systems and phase_0_ui both subscribe there.


# === Legacy API ===

# Called weekly during the endgame from GameState._on_week_tick.
static func maybe_trigger_finale() -> void:
	if not GameState.endgame_active:
		return
	if GameState.finale_offered:
		return
	if not _trigger_condition_met():
		return
	_spawn_finale_event("автоматический триггер")


# Player-initiated request from the "End game" UI button.
static func request_finale() -> bool:
	if not GameState.endgame_active or GameState.finale_offered:
		return false
	_spawn_finale_event("игрок выбрал завершить партию")
	return true


# Legacy: maze level as a Dictionary (level 0..3). Consumed by phase_0_ui
# level-0/3 renders, test_loop, headless_run, sweep. "In progress" is read
# from the enum finale_layer (NORMAL and ENDING_DONE are treated as "not in
# the maze").
static func current_level() -> Dictionary:
	if not _legacy_maze_active():
		return {}
	if GameState.finale_level < 0 or GameState.finale_level >= FINALE_LEVELS:
		return {}
	return _level_data(GameState.finale_level)


# Legacy: apply the player's choice at the current maze level.
static func choose(option_key: String) -> bool:
	if not _legacy_maze_active():
		return false
	var level: Dictionary = current_level()
	if level.is_empty():
		return false
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_choice",
		"level": GameState.finale_level,
		"choice": option_key,
	})
	GameState.finale_level += 1
	if GameState.finale_level >= FINALE_LEVELS:
		_complete_finale()
	return true


# Entry from EventsManager. Switches finale_layer to LAYER_0_BLEEDING and emits
# layer_changed via the GameState setter.
static func apply_choice(_ev: Dictionary, _choice_key: String) -> void:
	GameState.finale_level = 0
	GameState.finale_branch = "negative" if MoralityTracker.is_negative_branch() else "default"
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_triggered",
		"branch": GameState.finale_branch,
		"greed_score": GameState.greed_score,
	})
	GameState.finale_triggered.emit(GameState.finale_branch)
	# Enter the layered model on Layer 0 ("bleeding").
	_set_layer(FinaleStateConst.FinaleState.LAYER_0_BLEEDING)


# === New API ===

# Is the finale active (any of the "in combat" layers)? Used by
# SaveManager.WM_CLOSE guard and the layer-system managers.
static func is_finale_active() -> bool:
	var s: int = GameState.finale_layer
	return s >= FinaleStateConst.FinaleState.LAYER_0_BLEEDING and s <= FinaleStateConst.FinaleState.ENDING_PLAYING


# Match a specific layer.
static func is_in_layer(layer: int) -> bool:
	return GameState.finale_layer == layer


# Player is in Layer 3 (meta). SaveManager's WM_CLOSE guard uses this: in
# Layer 3 the finale intercepts window-close rather than autosaving.
static func is_in_layer_3() -> bool:
	return GameState.finale_layer == FinaleStateConst.FinaleState.LAYER_3_META


# Current layer (FinaleStateConst.FinaleState).
static func current_layer() -> int:
	return GameState.finale_layer


# Current ending (FinaleStateConst.Ending), or -1 if not yet decided.
static func current_ending() -> int:
	return GameState.finale_ending


# Transition to next_layer, validated. Returns false when the transition isn't
# allowed; otherwise switches the layer and emits the signal.
static func progress_to_layer(next_layer: int) -> bool:
	if not _can_progress(GameState.finale_layer, next_layer):
		return false
	_set_layer(next_layer)
	return true


# Pick an ending from the player's profile. Priority order (first match wins):
#   1. idle_seconds_in_finale >= 30 min -> TRANQUILITY (hidden)
#   2. broke_ui_count >= 5 -> BREAKER
#   3. team_high_burnout_count >= 3 -> BURNED
#   4. has_franchise_5_plus AND avg_rating >= 80 -> ARCHITECT
#   5. money < 0 OR has_bankruptcy_history -> GREEDY
#   6. default -> SLEEPY
# Returns a FinaleStateConst.Ending value. Pure function — state is written
# by play_ending().
static func choose_ending() -> int:
	if GameState.finale_idle_seconds >= TRANQUILITY_IDLE_SECONDS:
		return FinaleStateConst.Ending.TRANQUILITY
	if GameState.broke_ui_count >= BREAKER_BROKE_UI_THRESHOLD:
		return FinaleStateConst.Ending.BREAKER
	if GameState.team_high_burnout_count >= BURNED_HIGH_BURNOUT_COUNT:
		return FinaleStateConst.Ending.BURNED
	if _has_franchise_5_plus_with_avg_rating(ARCHITECT_AVG_RATING):
		return FinaleStateConst.Ending.ARCHITECT
	if GameState.money < 0.0 or _has_bankruptcy_history():
		return FinaleStateConst.Ending.GREEDY
	return FinaleStateConst.Ending.SLEEPY


# Register the chosen ending: switch layer to ENDING_PLAYING and emit
# ending_chosen so phase_0_ui can swap to the ending scene.
static func play_ending(ending_id: int) -> void:
	if ending_id < 0 or ending_id >= FinaleStateConst.ENDING_NAMES.size():
		push_warning("[FinaleManager] play_ending invalid id=%d" % ending_id)
		return
	GameState.finale_ending = ending_id
	_set_layer(FinaleStateConst.FinaleState.ENDING_PLAYING)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_ending_chosen",
		"ending": FinaleStateConst.ENDING_NAMES[ending_id],
	})
	if GameState.has_signal("finale_ending_chosen"):
		GameState.finale_ending_chosen.emit(ending_id)


# Reset the finale to NORMAL (debug overlay "Reset finale").
static func reset_finale() -> void:
	GameState.finale_level = 0
	GameState.finale_branch = ""
	GameState.finale_offered = false
	GameState.finale_layer = FinaleStateConst.FinaleState.NORMAL  # setter emits
	GameState.finale_ending = -1
	GameState.finale_idle_seconds = 0.0
	GameState.broke_ui_count = 0
	GameState.narrator_reactions_count = 0
	GameState.ui_manipulations_count = 0


# === complete_ending() ===

# Thin wrapper for ending scripts (endings/*.gd) — sets the ending + ENDING_DONE
# state via the GameState setter (auto-syncs legacy + emits the signal).
# Use this instead of writing GameState.finale_layer = 6 directly.
static func complete_ending(ending: int) -> void:
	GameState.finale_ending = ending
	GameState.finale_layer = FinaleStateConst.FinaleState.ENDING_DONE  # setter syncs + emits
	# play_ending() also emits finale_ending_chosen; we emit here only for paths
	# that go straight from gameplay into complete_ending without play_ending.
	if GameState.has_signal("finale_ending_chosen"):
		GameState.finale_ending_chosen.emit(ending)


# === Legacy text bridges for the new layered model ===

# Surface legacy _level_data(0..2) text to the layered transitions.
# Returns {title, prompt} or {} when the layer has no legacy analog.
static func get_legacy_layer_narrative(layer: int) -> Dictionary:
	# Layer to legacy-level mapping:
	#   LAYER_0_BLEEDING -> level 0 "Конец"
	#   LAYER_1_VOICE    -> level 1 "Странное чувство"
	#   LAYER_2_BROKEN   -> level 2 "Игра знает, что это лабиринт"
	# Layer 3 (meta) has no legacy analog — that scene is owned by A5.
	var legacy_idx: int = -1
	match layer:
		FinaleStateConst.FinaleState.LAYER_0_BLEEDING: legacy_idx = 0
		FinaleStateConst.FinaleState.LAYER_1_VOICE:    legacy_idx = 1
		FinaleStateConst.FinaleState.LAYER_2_BROKEN:   legacy_idx = 2
		_: return {}
	var lvl: Dictionary = _level_data(legacy_idx)
	if lvl.is_empty():
		return {}
	return {
		"title": lvl.get("title", ""),
		"prompt": lvl.get("prompt", ""),
	}


# Surface legacy _level_3_data text for the ending scenes (ARCHITECT/SLEEPY/GREEDY).
# branch_name: "default_legend" (5 goals) / "default_decent" (3-4) /
# "default_modest" (0-2) / "negative".
static func get_legacy_level_3_for_branch(branch_name: String) -> String:
	var saved_branch: String = GameState.finale_branch
	var saved_goals: Dictionary = GameState.endgame_goals.duplicate(true)
	# Temporarily stub GameState so _level_3_data returns the variant we want,
	# then restore.
	match branch_name:
		"negative":
			GameState.finale_branch = "negative"
		"default_legend":
			GameState.finale_branch = "default"
			GameState.endgame_goals = {}
			for gid in EndgameManager.GOAL_IDS:
				GameState.endgame_goals[gid] = true
		"default_decent":
			GameState.finale_branch = "default"
			GameState.endgame_goals = {}
			for i in range(3):
				if i < EndgameManager.GOAL_IDS.size():
					GameState.endgame_goals[EndgameManager.GOAL_IDS[i]] = true
		"default_modest", _:
			GameState.finale_branch = "default"
			GameState.endgame_goals = {}
	var lvl: Dictionary = _level_3_data()
	GameState.finale_branch = saved_branch
	GameState.endgame_goals = saved_goals
	return String(lvl.get("prompt", ""))


# === internals ===

# Layer transition validity. Progress is strictly forward; reverse requires
# reset_finale(). Debug overlay can jump to any layer — progress_to_layer
# doesn't enforce the hard rules; layer systems do.
static func _can_progress(current: int, next: int) -> bool:
	if next <= current:
		return false
	if next > FinaleStateConst.FinaleState.ENDING_DONE:
		return false
	return true


# Set the layer; the GameState setter emits finale_layer_changed automatically.
static func _set_layer(new_layer: int) -> void:
	if GameState.finale_layer == new_layer:
		return
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_layer_changed",
		"new_layer": new_layer,
	})
	GameState.finale_layer = new_layer  # setter emits finale_layer_changed
	# Side-effects on layer entry. Kept inside _set_layer so any path that
	# changes the layer (legacy maze, new layered model, debug overlay) fires
	# the same hooks once and only once.
	_apply_layer_entry_hooks(new_layer)


# Layer-entry hooks: ambient audio shifts + Layer 0 publication render +
# narrator entry beats (P37-B4). Each layer summons the narrator voice on
# entry so the finale actually sounds, not just renders. Without this hook
# the maze layers played silently and Anton's playtest never heard the
# voice (his playtest verdict: "финал херовый, голоса не было").
#
# Reaction key per layer:
#   LAYER_0_BLEEDING — bleeding_1 (whisper opener)
#   LAYER_1_VOICE    — read_meta_text ("ты это читаешь, ты не должен был")
#   LAYER_2_BROKEN   — noticed_swap ("заметил, что кнопки переехали?")
#   LAYER_3_META     — handled by meta_layer.gd (_activate_layer_3_systems)
#
# force=true bypasses the global cooldown so the entry beat always plays,
# regardless of what the player triggered immediately before.
static func _apply_layer_entry_hooks(new_layer: int) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var injector: Node = tree.root.get_node_or_null("NotificationInjector")
	if injector != null and injector.has_method("set_cat_ambient_layer0"):
		injector.call("set_cat_ambient_layer0", new_layer == FinaleStateConst.FinaleState.LAYER_0_BLEEDING)
	if new_layer == FinaleStateConst.FinaleState.LAYER_0_BLEEDING:
		# Publication helper handles its own missing-file / missing-injector
		# guards; never blocks the layer transition.
		Layer0PublicationConst.load_and_show()
	# Narrator entry beat — fire after the publication so the whisper opener
	# lands first. Slight delay via a 0.8 s timer keeps the publication toast
	# and the narrator line from colliding on the same frame.
	var entry_key: String = _narrator_entry_key_for_layer(new_layer)
	if entry_key != "":
		var narrator: Node = tree.root.get_node_or_null("Narrator")
		if narrator != null and narrator.has_method("react"):
			var delay: float = 0.8 if new_layer == FinaleStateConst.FinaleState.LAYER_0_BLEEDING else 0.0
			if delay > 0.0:
				var t: SceneTreeTimer = tree.create_timer(delay)
				t.timeout.connect(func(): narrator.call("react", entry_key, true))
			else:
				narrator.call("react", entry_key, true)


# Entry reaction key per finale layer. Returns "" for layers that don't own a
# narrator entry beat (NORMAL, ENDING_PLAYING, ENDING_DONE — those are handled
# by the ending scenes themselves and shouldn't trigger a maze beat).
static func _narrator_entry_key_for_layer(layer: int) -> String:
	match layer:
		FinaleStateConst.FinaleState.LAYER_0_BLEEDING: return "bleeding_1"
		FinaleStateConst.FinaleState.LAYER_1_VOICE:    return "read_meta_text"
		FinaleStateConst.FinaleState.LAYER_2_BROKEN:   return "noticed_swap"
		# LAYER_3_META is owned by meta_layer.gd._activate_layer_3_systems;
		# it fires meta_returned (one-shot) and the periodic timer.
		_: return ""


# === choose_ending helpers ===

# has_franchise_5_plus AND avg_rating >= N. Walks GameState.franchises (written
# by FranchiseManager.create_for_release) for any series with release_count >= 5
# and a mean release rating at or above the threshold.
static func _has_franchise_5_plus_with_avg_rating(rating_threshold: int) -> bool:
	for fid in GameState.franchises.keys():
		var rec: Dictionary = GameState.franchises[fid]
		if int(rec.get("release_count", 0)) < ARCHITECT_FRANCHISE_GAMES:
			continue
		var indices: Array = rec.get("release_indices", [])
		if indices.is_empty():
			continue
		var sum_rating: int = 0
		var cnt: int = 0
		for idx in indices:
			var idx_i: int = int(idx)
			if idx_i >= 0 and idx_i < GameState.released_games.size():
				sum_rating += int(GameState.released_games[idx_i].rating)
				cnt += 1
		if cnt > 0 and (sum_rating / cnt) >= rating_threshold:
			return true
	return false


# has_bankruptcy_history. Looks for crisis_*, publisher_contract_overdue_penalty
# or unpaid_wages entries in event_log; also returns true once
# GameState.last_crisis_week has been touched.
# TODO: promote this to an explicit GameState.bankruptcy_history flag.
static func _has_bankruptcy_history() -> bool:
	if GameState.last_crisis_week > -999:
		return true
	for entry in GameState.event_log:
		var t: String = String(entry.get("type", ""))
		if t.begins_with("crisis"):
			return true
		if t == "unpaid_wages" or t == "employee_left":
			if String(entry.get("reason", "")) == "unpaid_wages":
				return true
	return false


# Finale trigger — single anchor on year 2026. Only the year condition remains;
# Tier 5 goals and rep + cult release were earlier triggers that fired mid-arc
# and cut the modern / future spectrum short. The crisis / bankruptcy path
# (Greedy ending) is handled elsewhere and still fires early when the studio
# actually fails.
static func _trigger_condition_met() -> bool:
	return TimeManager.get_year() >= FINALE_TRIGGER_YEAR


# Has the studio shipped a cult release? cult_followers only accrue from
# cult_combination matches, so a positive count is a sufficient proxy.
static func _has_cult_release() -> bool:
	return GameState.cult_followers > 0


static func _spawn_finale_event(reason: String) -> void:
	GameState._events_counter += 1
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "meta_finale_started",
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + 12,
		"summary": "Студия дошла до своего финала. Что-то стучит изнутри игры — это или ваша первая игра, или ваша последняя.",
		"options": [
			{"key": "enter", "label": "Открыть дверь", "summary": "Студия принимает свой финал."},
		],
		"default": "enter",
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": "meta_finale_started",
		"reason": reason,
	})
	GameState.life_event_pending.emit(ev)
	GameState.finale_offered = true


# "Legacy maze in progress" predicate, used by current_level/choose. True when
# finale_layer is in the in-progress band (LAYER_0_BLEEDING..LAYER_3_META) and
# false on NORMAL / ENDING_PLAYING / ENDING_DONE.
static func _legacy_maze_active() -> bool:
	var s: int = GameState.finale_layer
	return s >= FinaleStateConst.FinaleState.LAYER_0_BLEEDING and s <= FinaleStateConst.FinaleState.LAYER_3_META


static func _complete_finale() -> void:
	# Legacy path: choose() walked all 4 maze levels. The terminal state is now
	# ENDING_DONE on the canonical enum; the finale_layer setter emits the
	# change signal automatically.
	GameState.finale_layer = FinaleStateConst.FinaleState.ENDING_DONE
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_completed",
		"branch": GameState.finale_branch,
		"greed_score": GameState.greed_score,
	})
	GameState.finale_completed.emit(GameState.finale_branch)


# Legacy narrative: a 4-level maze where "exit" on one level leads to the next
# with a meta observation. Level 3 resolves either to the negative branch
# (greed_score >= 50) or to one of three default variants by completed-goal count.
static func _level_data(level: int) -> Dictionary:
	match level:
		0:
			return {
				"level": 0,
				"title": "Конец",
				"prompt": "По экрану ползут титры. Имена сотрудников, которых вы когда-то наняли. Имена тех, кто ушёл. Год выпуска первой игры. Год выпуска последней. Курсор моргает над кнопкой «Выйти».",
				"options": [
					{"key": "exit", "label": "Выйти"},
					{"key": "stay", "label": "Остаться ещё на минуту"},
				],
			}
		1:
			return {
				"level": 1,
				"title": "Странное чувство",
				"prompt": "Кнопка «Выйти» сработала, но игра не закрылась. Студия снова перед вами. Кошка спит на стопке релизов. Кто-то заварил кофе. Команда смотрит так, как будто ждала вас.",
				"options": [
					{"key": "really_exit", "label": "Попробовать выйти ещё раз"},
					{"key": "look_around", "label": "Оглядеться"},
				],
			}
		2:
			return {
				"level": 2,
				"title": "Игра знает, что это лабиринт",
				"prompt": "Можно закрыть окно. Можно нажать «Выйти» — оно не сработает. Можно просто сидеть. Игра уже всё показала. Лабиринт — это не злая шутка. Это признание в любви: с играми трудно расставаться, и игра это знает.",
				"options": [
					{"key": "accept", "label": "Принять, что финал такой"},
					{"key": "search", "label": "Искать настоящий финал"},
				],
			}
		3:
			return _level_3_data()
	return {}


# Legacy level 3 — branch-specific outro text.
static func _level_3_data() -> Dictionary:
	if GameState.finale_branch == "negative":
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Студия достигла всех высот. К 2030 году индустрия регрессировала — игры опять считают на счётах, фанаты ушли в книги. Где-то это ваша заслуга: каждый раз, когда был выбор, вы выбирали деньги. И вы их получили. Они в вас сейчас, как тёплый чай в холодный вечер. И вы сидите один.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	var completed: int = _count_completed_goals()
	if completed >= 5:
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Игра, которую вы сделали тридцать лет назад, до сих пор перевыпускается. Имя студии произносят шёпотом — не потому что её боятся, а потому что она стала именем. У кого-то на стене висит постер вашей первой игры, и этот кто-то — ребёнок, который теперь сам делает игры.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	if completed >= 3:
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Не каждый релиз был великим, но каждый был сделан. Тридцать лет — это много для студии и достаточно для пары имён, которые будут помнить. Вы выходите из офиса, закрываете дверь, и эта дверь больше не открывается.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	return {
		"level": 3,
		"title": "Студия дошла",
		"prompt": "Студия дошла. Не громко, но дошла. Где-то на ретро-форуме раз в год вспоминают одну из ваших игр — там было что-то особенное в музыке. Этого достаточно. Это даже много.",
		"options": [
			{"key": "close", "label": "Закрыть игру"},
		],
	}


# Legacy: count completed endgame goals for the level 3 branch selection.
static func _count_completed_goals() -> int:
	var n: int = 0
	for goal_id in EndgameManager.GOAL_IDS:
		if bool(GameState.endgame_goals.get(goal_id, false)):
			n += 1
	return n
