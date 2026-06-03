class_name DevelopmentSim
extends RefCounted

# Focus-model development simulation.
#   Input:  project (with focus_weights), team, time (TimeManager tick).
#   Output: simultaneous progress over all 4 stages + accumulated quality.
#
# The whole team works on the project together; the distribution across stages
# is driven by the player's focus. Even a zero-focus stage still moves at
# MIN_FOCUS_FRACTION — no full stalls.
#
# Transparent formulas:
#   focus_share        = max(MIN_FOCUS_FRACTION, focus_weights[stage] * STAGES_COUNT)
#                        (equal weights of 0.25 across 4 stages -> focus_share = 1.0)
#   team_skill         = sum(emp.skill_for(stage) for emp in team)
#   effective          = team_skill * focus_share
#   tech_speed         = GameState.tech_level (capped by era)
#   unlock_q_mult      = product of unlock multipliers that hit this stage
#   morale_mult        = average team morale_mult — applied to quality only
#   progress_per_tick  = (BASE_RATE + effective * RATE_PER_SKILL) * tech_speed
#   quality_per_tick   = effective * QUALITY_PER_SKILL * stage_weight_genre
#                        * unlock_q_mult * morale_mult
#
# is_finished() once progress[stage] >= 1.0 on every stage. TimeManager drives
# time; GameState subscribes to TimeManager.tick and forwards to tick_project.

const STAGES: Array[String] = ["design", "code", "art", "sound"]
const STAGES_COUNT: int = 4

# Garage-era development rate — tuned so the first game ships "tight but doable"
# on the $50k starting cash (see team_manager.gd for the matching reduced salaries).
const BASE_RATE: float = 0.012
const RATE_PER_SKILL: float = 0.013
const QUALITY_PER_SKILL: float = 9.0
const MIN_FOCUS_FRACTION: float = 0.2  # effort floor on a "forgotten" stage

# Engine Lab bonus cap. Per-facet and per-genre bonuses from unlocked engine
# techs are summed and clamped at this ceiling so stacking 3-4 nodes that touch
# the same axis can't snowball into a rating-inflating multiplier. With zero
# unlocks both helpers return 0.0 → multiplier is exactly 1.0 (baseline).
const ENGINE_TECH_BONUS_CAP: float = 0.30

# Era-aware development time multiplier. Reality: an Atari 1972 game shipped
# in weeks by a single dev; a PS5 AAA title takes years from a team. Without
# scaling, dev rate is flat across 54 in-game years and the player ships ~373
# titles — grind, not a standout career arc. The multiplier divides effective
# rate, so the same team takes multiplier-times longer in later eras.
# balance_sweep verifies that a typical run lands near ~50 releases.
const ERA_DEV_TIME_MULTIPLIER: Dictionary = {
	"era_dawn":   1.0,
	"era_8bit":   1.5,
	"era_16bit":  2.0,
	"era_cd":     3.5,
	"era_online": 5.0,
	"era_modern": 8.0,
	"era_future": 10.0,
}


# Lookup with safe default — unknown era_id falls back to 1.0 (dawn pace).
static func era_dev_multiplier(era_id: String) -> float:
	return float(ERA_DEV_TIME_MULTIPLIER.get(era_id, 1.0))


# Current era multiplier from EraManager — single source of truth for tick & forecast.
static func current_era_dev_multiplier() -> float:
	var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	return era_dev_multiplier(era_id)


# One simulation tick for the active project. Integrates a synergy_mult from
# team psychotypes: synergy_mult = clamp(1.0 + team_synergy_sum * 0.1, 0.7, 1.3).
# Minimal impact — doesn't break the sweep but makes team composition matter.
# Employees on sick leave (is_on_sick_leave) contribute nothing this tick.
static func tick_project(project: Project, team: Array[Employee]) -> void:
	if project == null or project.is_released or project.is_finished():
		return
	var tech_speed: float = UpgradesManager.tech_speed_mult()
	var morale_mult: float = MoraleManager.team_morale_mult(team)
	# Psychotype synergy multiplier across the team.
	var synergy_sum: float = TeamManager.team_synergy_sum(team)
	var synergy_mult: float = clampf(1.0 + synergy_sum * 0.1, 0.7, 1.3)
	# Era pace scaling — divides rate so later eras take longer. Applied here
	# once; tick_breakdown mirrors it for UI transparency and economy_forecast
	# uses the same divisor.
	var era_mult: float = current_era_dev_multiplier()
	# Engine Lab genre bonus — applied once per tick (genre is fixed per project).
	# Returns 0.0 when no unlocked tech targets this genre, so a baseline run
	# with empty GameState.unlocked_engine_techs keeps multiplier exactly 1.0.
	var genre_bonus: float = _engine_tech_genre_bonus(project.genre_id)
	var genre_mult: float = 1.0 + minf(ENGINE_TECH_BONUS_CAP, genre_bonus)
	for stage in STAGES:
		var focus_share: float = _focus_share(project, stage)
		# Burnout-absent — sick employees don't contribute this tick.
		var team_skill: float = _team_skill_sum_no_absent(team, stage)
		var effective: float = team_skill * focus_share
		var stage_weight: float = _stage_weight_for_genre(project.genre_id, stage)
		var unlock_q_mult: float = UpgradesManager.unlock_quality_mult(stage)
		# Engine Lab facet (per-stage) bonus. Same zero-by-default property as
		# genre_bonus — keeps the baseline sweep arithmetically untouched.
		var facet_mult: float = 1.0 + minf(ENGINE_TECH_BONUS_CAP, _engine_tech_facet_bonus(stage))

		var rate: float = (BASE_RATE + effective * RATE_PER_SKILL) * tech_speed * synergy_mult / era_mult
		project.progress[stage] = min(1.0, float(project.progress.get(stage, 0.0)) + rate)
		project.quality[stage] = float(project.quality.get(stage, 0.0)) + effective * QUALITY_PER_SKILL * stage_weight * unlock_q_mult * morale_mult * synergy_mult * facet_mult * genre_mult


# Per-stage breakdown for UI/logs — shows how focus, team, unlocks and morale
# combine into the tick's motion.
static func tick_breakdown(project: Project, team: Array[Employee]) -> Dictionary:
	var out: Dictionary = {}
	var tech_speed: float = UpgradesManager.tech_speed_mult()
	var morale_mult: float = MoraleManager.team_morale_mult(team)
	# Mirror tick_project's era divisor so breakdown displays real, era-scaled pace.
	var era_mult: float = current_era_dev_multiplier()
	# Mirror Engine Lab multipliers for the breakdown — kept zero when no techs
	# are unlocked, so UI showing per-stage quality stays identical to baseline.
	var genre_bonus: float = _engine_tech_genre_bonus(project.genre_id)
	var genre_mult: float = 1.0 + minf(ENGINE_TECH_BONUS_CAP, genre_bonus)
	for stage in STAGES:
		var focus_share: float = _focus_share(project, stage)
		var team_skill: float = TeamManager.team_skill_sum(team, stage)
		var effective: float = team_skill * focus_share
		var stage_weight: float = _stage_weight_for_genre(project.genre_id, stage)
		var unlock_q_mult: float = UpgradesManager.unlock_quality_mult(stage)
		var facet_mult: float = 1.0 + minf(ENGINE_TECH_BONUS_CAP, _engine_tech_facet_bonus(stage))
		out[stage] = {
			"focus_weight": float(project.focus_weights.get(stage, 0.25)),
			"focus_share": focus_share,
			"team_skill": team_skill,
			"effective": effective,
			"stage_weight_genre": stage_weight,
			"tech_speed_mult": tech_speed,
			"unlock_quality_mult": unlock_q_mult,
			"team_morale_mult": morale_mult,
			"era_dev_multiplier": era_mult,
			"engine_tech_facet_mult": facet_mult,
			"engine_tech_genre_mult": genre_mult,
			"rate_per_tick": (BASE_RATE + effective * RATE_PER_SKILL) * tech_speed / era_mult,
			"quality_per_tick": effective * QUALITY_PER_SKILL * stage_weight * unlock_q_mult * morale_mult * facet_mult * genre_mult,
		}
	return out


# Same as team_skill_sum but also honours burnout absent_until_week. A sick
# employee contributes nothing; a burnt-out one (without leave) contributes
# at a reduced rate.
static func _team_skill_sum_no_absent(team: Array[Employee], stage: String) -> float:
	var total: float = 0.0
	for emp in team:
		if not emp.is_available():
			continue
		if emp.is_on_sick_leave():
			continue
		var skill: float = emp.skill_for(stage)
		# Burnout penalty — calibrated to 0.7 (was 0.5) so the combined
		# burnout × synergy_clamp × media_mult doesn't kill the loop on the
		# first or second project.
		if emp.burnout_active:
			skill *= 0.7
		total += skill
	return total


static func _focus_share(project: Project, stage: String) -> float:
	var weight: float = float(project.focus_weights.get(stage, 1.0 / float(STAGES_COUNT)))
	return max(MIN_FOCUS_FRACTION, weight * float(STAGES_COUNT))


static func _stage_weight_for_genre(genre_id: String, stage: String) -> float:
	var genre: Dictionary = ContentLoader.get_genre(genre_id)
	if genre.is_empty():
		return 1.0
	var weights: Dictionary = genre.get("stage_weights", {})
	return float(weights.get(stage, 1.0))


# Engine Lab bridge — DevelopmentSim is a RefCounted static helper, so it can
# only reach the EngineTechManager autoload Node through the SceneTree. The
# helper returns 0.0 when the node is not yet ready (early _ready edge cases,
# headless boots before the autoload registers, etc.) — exactly the same
# "no contribution" baseline as a run with no unlocks. Keeps the sweep stable.
static func _engine_tech_node() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.root.get_node_or_null("/root/EngineTechManager")


static func _engine_tech_facet_bonus(facet: String) -> float:
	# Fast path: zero unlocks → zero contribution → multiplier == 1.0 → baseline.
	if GameState.unlocked_engine_techs.is_empty():
		return 0.0
	var node: Node = _engine_tech_node()
	if node == null:
		return 0.0
	return float(node.call("facet_bonus", facet))


static func _engine_tech_genre_bonus(genre_id: String) -> float:
	if GameState.unlocked_engine_techs.is_empty():
		return 0.0
	var node: Node = _engine_tech_node()
	if node == null:
		return 0.0
	return float(node.call("genre_bonus", genre_id))


# Per-stage health snapshot used by the UI for hot/cold poster highlight and
# project_modal copy. Raw numbers stay here; the UI consumes "hot", "warm" or
# "cold" labels (no scalar values shown to the player).
#
# Score is quality_per_tick(stage) / average(quality_per_tick across stages):
#   >= 1.20 -> "hot"   (carrying noticeably more than average)
#   <= 0.80 -> "cold"  (lagging behind)
#   else    -> "warm"
# When the average is 0 (no team / no project) every stage is "warm".
# Returns {stage: {"label": String, "score": float, "quality_per_tick": float}}.
static func stage_health(project: Project, team: Array[Employee]) -> Dictionary:
	var out: Dictionary = {}
	if project == null or team.is_empty():
		for stage in STAGES:
			out[stage] = {"label": "warm", "score": 1.0, "quality_per_tick": 0.0}
		return out
	var breakdown: Dictionary = tick_breakdown(project, team)
	var quals: Dictionary = {}
	var sum_q: float = 0.0
	for stage in STAGES:
		var stage_data: Dictionary = breakdown.get(stage, {})
		var q: float = float(stage_data.get("quality_per_tick", 0.0))
		quals[stage] = q
		sum_q += q
	var avg_q: float = sum_q / float(STAGES_COUNT)
	for stage in STAGES:
		var q: float = float(quals.get(stage, 0.0))
		var score: float = 1.0
		var label: String = "warm"
		if avg_q > 0.001:
			score = q / avg_q
			if score >= 1.20:
				label = "hot"
			elif score <= 0.80:
				label = "cold"
			else:
				label = "warm"
		out[stage] = {"label": label, "score": score, "quality_per_tick": q}
	return out


# The single hottest stage — for the framed poster highlight. Returns the
# stage_id with the highest quality_per_tick. Ties are broken by STAGES order
# so the highlight doesn't flicker.
static func hottest_stage(project: Project, team: Array[Employee]) -> String:
	if project == null or team.is_empty():
		return ""
	var breakdown: Dictionary = tick_breakdown(project, team)
	var best_stage: String = ""
	var best_q: float = -1.0
	for stage in STAGES:
		var q: float = float(breakdown.get(stage, {}).get("quality_per_tick", 0.0))
		if q > best_q + 0.001:
			best_q = q
			best_stage = stage
	return best_stage


# The single coldest stage — gives the player a "what to pull up" hint.
static func coldest_stage(project: Project, team: Array[Employee]) -> String:
	if project == null or team.is_empty():
		return ""
	var breakdown: Dictionary = tick_breakdown(project, team)
	var worst_stage: String = ""
	var worst_q: float = 1e30
	for stage in STAGES:
		var q: float = float(breakdown.get(stage, {}).get("quality_per_tick", 0.0))
		if q < worst_q - 0.001:
			worst_q = q
			worst_stage = stage
	return worst_stage
