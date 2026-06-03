class_name ReleaseManager
extends RefCounted

# Release pipeline.
#   Input:  finished game, platform choice (already set on the Project).
#   Output: a ReleasedGame record with rating and revenue, plus the
#           GameState.project_released signal.
#
# Payroll was already deducted weekly by GameState, so release revenue is
# SalesManager's gross output without further deductions. Success/failure of
# a release affects team morale and relationships. On release we also check
# the "cult resonance" combination of genre/theme/era.

const SUCCESS_RATING_THRESHOLD: int = 70
const FAILURE_RATING_THRESHOLD: int = 40
const SUCCESS_MORALE_BOOST: float = 5.0
const FAILURE_MORALE_PENALTY: float = 5.0
const SUCCESS_RELATIONSHIP_BOOST: float = 5.0
const FAILURE_RELATIONSHIP_PENALTY: float = 5.0

# EDITION_RATING_BONUS — pre-release press rating bonus per edition
# (deluxe -> +5, collectors -> +10). Live effect, not a duplicate of the
# revenue path (which lives in EditionsManager.EDITION_AUDIENCE_BONUS).
const EDITION_RATING_BONUS: Dictionary = {
	"standard":   0,
	"deluxe":     5,
	"collectors": 10,
	"digital":    0,
}

# Lazy-loaded cult_combinations.json cache.
static var _cult_combinations: Array = []
static var _cult_loaded: bool = false

# Deferred revenue payout. "Release as a moment" — money doesn't appear before
# the on-screen first-sales beat. When release() is called with defer_revenue=true
# (UI path), the revenue is parked here keyed by the ReleasedGame instance. The
# UI calls commit_revenue(rg) once Beat 2 "first sales" starts on screen.
# Headless paths default to immediate payout so test_loop / sweep are unaffected.
static var _deferred_revenue: Dictionary = {}  # ReleasedGame -> float


static func can_release(project: Project) -> bool:
	if project == null:
		return false
	if project.is_released:
		return false
	return project.is_finished()


static func release(project: Project, defer_revenue: bool = false) -> ReleasedGame:
	if not can_release(project):
		push_error("ReleaseManager.release: project не готов к релизу")
		return null
	# Ensure the platform list is populated. Legacy projects with no
	# selected_platforms default to the project's primary console so the rest of
	# the pipeline always has at least one entry to work with.
	_ensure_platforms(project)
	# Marketing campaign — applied before the press scores anything so the hype
	# the picker promised feeds straight into PressRating + SalesManager. Cost
	# is taken via the canonical money path. Level "none" (default for sweep,
	# headless and any flow that bypasses the picker) is a no-op on both sides,
	# preserving the baseline economy.
	_apply_marketing_campaign(project)
	# Edition rating bonus (deluxe / collectors) is applied BEFORE PressRating.score.
	# Aggregated here, passed as a separate argument.
	var edition_rating_bonus: int = _compute_edition_rating_bonus(project)
	var rating: int = PressRating.score(project) + edition_rating_bonus
	var was_bubble: bool = HypeManager.evaluate_bubble(rating)
	# Single revenue path via selected_editions. The legacy _compute_editions_revenue
	# double-counted (added full base_revenue on top of per-edition revenue when
	# project.editions lacked "standard"). When selected_editions is empty but the
	# legacy project.editions is filled, migrate the contents over and go through
	# the single path (SalesManager -> audience_mult).
	if project.selected_editions.is_empty() and not project.editions.is_empty():
		project.selected_editions = project.editions.duplicate()
	var revenue: float = SalesManager.compute_revenue(project, rating)
	# Collectors-edition side-effect (+10 reputation). Kept for back-compat; also
	# fires for the new system when "collectors" is in selected_editions.
	_apply_p20_editions_side_effects(project)
	var week: int = TimeManager.current_week
	project.is_released = true
	project.week_released = week
	var released := ReleasedGame.new(
		project.title,
		project.genre_id,
		project.theme_id,
		project.console_id,
		rating,
		revenue,
		week,
	)
	# Single source of truth for "copies sold". Matches the formula the
	# release_modal SOLD screen shows: audience × rating_factor × hype_mult ×
	# audience_mult. Audience_mult from editions is included so sales_units and
	# revenue agree.
	var sales_dict: Dictionary = SalesManager.breakdown(project, rating)
	var audience: float = float(sales_dict.get("audience", 0.0))
	var rating_factor: float = float(sales_dict.get("rating_factor", 0.0))
	var hype_mult: float = float(sales_dict.get("hype_mult", 1.0))
	var audience_mult: float = 1.0
	if not project.selected_editions.is_empty():
		audience_mult = EditionsManager.compute_total_audience_multiplier(project.selected_editions)
	released.sales_units = max(0, int(roundf(audience * rating_factor * hype_mult * audience_mult)))
	GameState.record_release(released)
	# Defer revenue if the UI scene drives the moment. Money lands when the
	# on-screen "first sales" beat fires (Beat 2 in release_modal). Headless
	# and sweep keep the immediate payout to preserve existing assertions.
	if defer_revenue:
		_deferred_revenue[released] = revenue
	else:
		GameState.add_money(revenue)
	# Bind the release to its franchise: new IP -> create, sequel -> append.
	var released_index: int = GameState.released_games.size() - 1
	if project.is_sequel():
		FranchiseManager.add_release(project.parent_franchise_id, released_index)
	else:
		FranchiseManager.create_for_release(released_index)
	_apply_human_layer_effects(rating)
	_apply_reception_effects(project, rating, was_bubble)
	# Cult resonance — after the main effects so it can compound.
	_check_cult_resonance(project)
	# Clear promo data — the release is done.
	CriticsManager.clear_promo_for(project)
	# Endgame: prestige for quality releases, goal checks.
	EndgameManager.on_release(released_index)
	# Finalize any active publisher contracts that fire on release.
	GameState.complete_publisher_contract_for_release(rating)
	# Active project closes — the player can start a new one.
	GameState.current_project = null
	# Era glitch — fires when bug_count > 30 (bug_count ~ 100 - rating).
	_maybe_emit_glitch(released)
	# Trigger the distribution-choice overlay. Non-blocking — the UI layer
	# instances the overlay asynchronously on this signal.
	GameState.post_release_choice_required.emit(released)
	return released


# Spend the marketing budget and route the hype boost through GameState.hype.
# Goes through MarketingManager (autoload) so the level → cost / bonus mapping
# stays in one place. Quality cap reuses HypeManager.predicted_rating, the same
# number the picker quoted to the player.
#
# No-op when:
#   - MarketingManager autoload isn't reachable (defensive fallback)
#   - project.marketing_level == "none" (default — preserves sweep baseline)
#   - bonus rounds to zero (low-quality game, taper kicked in)
#
# Hype is bumped multiplicatively via HypeManager.apply_franchise_bonus, the
# same channel sequels use. Reusing it keeps logging consistent and avoids a
# parallel hype mutation path.
static func _apply_marketing_campaign(project: Project) -> void:
	if project == null:
		return
	# Default project.marketing_level is "none" — this is the baseline path
	# that sweep / headless / legacy saves take. Bail before touching anything
	# so the economy stays bit-identical to the pre-marketing build.
	var level: String = String(project.marketing_level)
	if level == "" or level == "none":
		return
	# Autoload reference — typed Node lookup so this file doesn't hard-depend
	# on MarketingManager at parse time. Autoloads live on the scene tree root.
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var mm: Node = null
	if tree != null and tree.root != null:
		mm = tree.root.get_node_or_null("MarketingManager")
	if mm == null:
		return
	if not bool(mm.call("is_known_level", level)):
		return
	# Cost — taken from the snapshot recorded at project start so the player
	# pays exactly the picker price, not a moving target.
	var dev_cost: float = float(project.dev_cost_estimate)
	var cost: float = float(mm.call("cost_for", level, dev_cost))
	if cost > 0.0:
		GameState.spend_money(cost)
		GameState.event_log.append({
			"week": TimeManager.current_week,
			"type": "marketing_spend",
			"project_title": project.title,
			"level": level,
			"amount": cost,
		})
	# Hype bonus — capped by predicted quality so promoting a weak game tapers
	# to zero. Routed through HypeManager.apply_franchise_bonus (additive on
	# GameState.hype, logs the reason, emits hype_changed).
	var predicted: float = float(HypeManager.predicted_rating(project))
	var q_norm: float = clampf(predicted / 100.0, 0.0, 1.0)
	var bonus_fraction: float = float(mm.call("hype_bonus_for", level, q_norm))
	if bonus_fraction <= 0.0:
		return
	# Translate the multiplicative bonus_fraction into an additive hype delta.
	# At hype=50 with bonus=0.30 the player gets +15 hype; the higher the
	# pre-release hype, the more amplification — matches the "marketing
	# amplifies what you already have" intuition. A modest floor keeps the
	# campaign visible even when passive hype hasn't accumulated yet.
	var hype_floor: float = 20.0
	var hype_basis: float = max(GameState.hype, hype_floor)
	var hype_delta: float = hype_basis * bonus_fraction
	if hype_delta > 0.0:
		HypeManager.apply_franchise_bonus(hype_delta, "marketing:%s" % level, 0.0)


# Compute bug_count = 100 - rating; emit release_glitch_triggered when above 30.
# severity = clamp((bug_count - 30) / 70, 0, 1).
static func _maybe_emit_glitch(rg: ReleasedGame) -> void:
	if rg == null:
		return
	var bug_count: int = clampi(100 - rg.rating, 0, 100)
	if bug_count <= 30:
		return
	# Resolve era_id at the time of release (same pattern as _check_cult_resonance).
	var rel_year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_dict: Dictionary = EraManager.era_at_year(rel_year)
	var era_id: String = String(era_dict.get("id", ""))
	if era_id == "":
		era_id = String(EraManager.current_era().get("id", "era_8bit"))
	var severity: float = clampf(float(bug_count - 30) / 70.0, 0.0, 1.0)
	GameState.release_glitch_triggered.emit(era_id, severity)


# Reception-layer effects of a release:
#  - reputation: deltas keyed off rating, plus a bubble penalty
#  - fanbase: growth on success, loss on failure / bubble
#  - critics: mood echo for the critic's favourite genre
#  - hype: reset to 0
static func _apply_reception_effects(project: Project, rating: int, was_bubble: bool) -> void:
	ReputationManager.apply_release_effect(rating, was_bubble)
	FanbaseManager.apply_release_effect(project, rating, was_bubble)
	CriticsManager.apply_release_echo(project, rating)
	if was_bubble:
		GameState.event_log.append({
			"week": TimeManager.current_week,
			"type": "hype_bubble",
			"project_title": project.title,
			"hype_at_release": GameState.hype,
			"actual_rating": rating,
			"reason": "хайп %.0f обогнал рейтинг %d более чем на %d" % [GameState.hype, rating, HypeManager.BUBBLE_DELTA],
		})
		MoralityTracker.record(MoralityTracker.WEIGHT_HYPE_BUBBLE, "хайп-пузырь: %s" % project.title)
	HypeManager.reset_after_release()


# Human-layer effect of a release. Success (rating >= 70) lifts morale and
# relationships; failure (<= 40) drops them. 41..69 is neutral.
static func _apply_human_layer_effects(rating: int) -> void:
	if rating >= SUCCESS_RATING_THRESHOLD:
		_apply_team_delta(SUCCESS_MORALE_BOOST, SUCCESS_RELATIONSHIP_BOOST, "успешный релиз")
	elif rating <= FAILURE_RATING_THRESHOLD:
		_apply_team_delta(-FAILURE_MORALE_PENALTY, -FAILURE_RELATIONSHIP_PENALTY, "провал релиза")


static func _apply_team_delta(morale_delta: float, relationship_delta: float, reason: String) -> void:
	for emp in GameState.team:
		MoraleManager.apply_change(emp, morale_delta, reason)
	for i in GameState.team.size():
		for j in range(i + 1, GameState.team.size()):
			RelationshipsManager.apply_change(GameState.team[i].id, GameState.team[j].id, relationship_delta, reason)


# --- Cult resonance ---

# Lazy-load cult_combinations.json once per session.
static func _ensure_cult_loaded() -> void:
	if _cult_loaded:
		return
	_cult_loaded = true
	var path: String = "res://data/cult_combinations.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var arr: Variant = parsed.get("combinations", [])
	if typeof(arr) == TYPE_ARRAY:
		_cult_combinations = arr


# Check cult resonance for the released project. If genre+theme+era match a
# combination, apply the bonuses and emit the signal.
static func _check_cult_resonance(project: Project) -> void:
	if project == null:
		return
	_ensure_cult_loaded()
	if _cult_combinations.is_empty():
		return
	# Resolve era_id at the time of release.
	var rel_year: int = TimeManager.START_YEAR + int(project.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_id: String = String(EraManager.era_at_year(rel_year).get("id", ""))
	if era_id == "":
		era_id = String(EraManager.current_era().get("id", ""))
	# Look up a matching cult combination.
	for combo in _cult_combinations:
		if typeof(combo) != TYPE_DICTIONARY:
			continue
		var cg: String = String(combo.get("genre_id", ""))
		var ct: String = String(combo.get("theme_id", ""))
		var ce: String = String(combo.get("era_id", ""))
		if cg != project.genre_id or ct != project.theme_id or ce != era_id:
			continue
		# Match — apply bonuses.
		var bonus_rep: int = int(combo.get("bonus_reputation", 0))
		var bonus_cult: int = int(combo.get("bonus_cult_followers", 0))
		if bonus_rep > 0:
			ReputationManager.apply_change(float(bonus_rep), "культовый резонанс: %s" % String(combo.get("resonance_name", "")))
		if bonus_cult > 0:
			var old_val: int = GameState.cult_followers
			GameState.cult_followers += bonus_cult
			GameState.cult_followers_changed.emit(GameState.cult_followers, bonus_cult, "культовый резонанс: %s" % String(combo.get("resonance_name", "")))
			GameState.event_log.append({
				"week": TimeManager.current_week,
				"type": "cult_resonance",
				"project_title": project.title,
				"combination_id": String(combo.get("id", "")),
				"resonance_name": String(combo.get("resonance_name", "")),
				"bonus_reputation": bonus_rep,
				"bonus_cult_followers": bonus_cult,
				"cult_followers_before": old_val,
				"cult_followers_after": GameState.cult_followers,
			})
		# UI signal — release_modal shows the gold seal.
		GameState.cult_resonance_triggered.emit(combo.duplicate(true))
		# Only one match per release — first hit wins.
		return


# --- Editions ---

# Sum rating bonuses across all selected editions. Prefers selected_editions
# when non-empty; falls back to legacy `editions`.
static func _compute_edition_rating_bonus(project: Project) -> int:
	if project == null:
		return 0
	var source: Array = project.selected_editions if not project.selected_editions.is_empty() else project.editions
	var total: int = 0
	for ed_id in source:
		total += int(EDITION_RATING_BONUS.get(String(ed_id), 0))
	return total


# Side effects of the editions system. The only one today is
# collectors -> +10 reputation. Add new ones here when needed.
static func _apply_p20_editions_side_effects(project: Project) -> void:
	if project == null:
		return
	for ed_id in project.selected_editions:
		if String(ed_id) == "collectors":
			ReputationManager.apply_change(10.0, "коллекционное издание: %s" % project.title)


# --- Pending ports consumer ---

# Advance the port queue by one week. Entries whose release_week has arrived are
# shipped immediately; the rest are kept for future ticks.
# Called from GameState._on_week_tick every week.
static func tick_pending_ports(week: int) -> void:
	var still_pending: Array = []
	for entry in GameState.pending_ports:
		if not (entry is Dictionary):
			continue
		var rel_week: int = int(entry.get("release_week", -1))
		if rel_week > week:
			still_pending.append(entry)
			continue
		_ship_port(entry)
	GameState.pending_ports = still_pending


# Execute a single port delivery: compute revenue, credit the player, log the event.
static func _ship_port(entry: Dictionary) -> void:
	var target_platform: String = String(entry.get("target_platform", ""))
	if target_platform == "":
		return
	# game_title is the key written by release_modal; fall back to source_game_title
	# for entries that may carry an alternate field name.
	var source_game_title: String = String(entry.get("game_title", entry.get("source_game_title", "")))
	# Retrieve the original release rating so port revenue scales with game quality.
	# Fall back to a neutral 60 if the released_games list doesn't have a match yet
	# (e.g. entry was created in the same week as the release in a headless test).
	var rating: float = 60.0
	for rg in GameState.released_games:
		if rg is ReleasedGame and String(rg.title) == source_game_title:
			rating = float(rg.rating)
			break
	var revenue: float = SalesManager.compute_port_revenue(target_platform, rating)
	GameState.money += revenue
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "port_shipped",
		"platform": target_platform,
		"revenue": revenue,
		"source_game": source_game_title,
	})
	if GameState.has_signal("port_shipped"):
		GameState.port_shipped.emit(target_platform, revenue, source_game_title)


# --- Platform helpers ---

# Default platform for projects created before the UI gives the player an
# explicit pick (sim, headless, test_loop). Rule: shipping on the own console
# must hit baseline economy — defaulting to a licensed platform would charge
# royalties and collapse the sweep. Own console = 0% royalty, primary
# contribution = 1.0, restoring baseline. Hardware Lab unlock state doesn't
# matter here; this is the self-publish lane for paths that bypass project setup.
static func _ensure_platforms(project: Project) -> void:
	if project == null:
		return
	if not project.selected_platforms.is_empty():
		return
	project.selected_platforms = [PlatformsManager.OWN_CONSOLE_ID]
	project.is_exclusive = true


# --- Deferred revenue commit ---

# Credit the previously deferred revenue for a release. Called by the on-screen
# release modal when Beat 2 (first sales) starts so the player feels the cash
# arrive together with the event, not before it. Returns the credited amount;
# zero if nothing was pending for this release (already credited or headless path).
static func commit_revenue(rg: ReleasedGame) -> float:
	if rg == null:
		return 0.0
	if not _deferred_revenue.has(rg):
		return 0.0
	var amount: float = float(_deferred_revenue[rg])
	_deferred_revenue.erase(rg)
	if amount > 0.0:
		GameState.add_money(amount)
	return amount


# Inspect a pending payout without committing it. Used by debug/inspector code.
static func pending_revenue_for(rg: ReleasedGame) -> float:
	if rg == null or not _deferred_revenue.has(rg):
		return 0.0
	return float(_deferred_revenue[rg])
