class_name UpgradesManager
extends RefCounted

# Studio progression — tech, unlocks, training. Hiring lives in HiringManager.
#
# Three tools:
#   1. tech_level — numeric multiplier on development speed. Costs money and
#      can't exceed the current era's baseline (EraManager.tech_baseline_now).
#   2. Named unlocks — boolean flags in GameState.unlocks; each grants a fixed
#      quality multiplier on a specific stage.
#   3. Employee training — bumps skill_for(stage) by TRAIN_SKILL_STEP for
#      TRAIN_COST, capped at TRAIN_SKILL_CAP (no god-developers).

# --- Tech level ---
const TECH_LEVEL_STEP: float = 0.1
# Progressive tech upgrade cost. The first rung stays at $10k so the initial
# purchase feels familiar; later rungs ramp so the era cap feels like a real
# goal instead of a $10k spam fest. tech_cost_for_level() does the lookup; the
# balance sweep should re-run on any change here.
const TIER_COSTS: Array[float] = [10000.0, 25000.0, 50000.0, 100000.0, 200000.0]
const TECH_LEVEL_COST: float = 10000.0  # Legacy alias — first rung; kept for back-compat.
const TECH_LEVEL_MIN: float = 1.0  # initial value
# Every TECH_LEVEL_STEP × TIER_STRIDE steps above the baseline is one tier up
# the cost ladder. With STEP=0.1 and STRIDE=2, tier 0 covers +0.0..+0.2 above
# baseline, tier 1 covers +0.2..+0.4, etc. — matching the 5 entries in TIER_COSTS.
const TECH_TIER_STRIDE: int = 2

# --- Training ---
const TRAIN_SKILL_STEP: float = 0.05
const TRAIN_SKILL_CAP: float = 0.95
const TRAIN_COST: float = 2500.0
# Training costs money AND time — the employee is unavailable for two weeks
# while learning, making "train now vs wait for shipping" a real tradeoff.
const TRAIN_UNAVAILABILITY_WEEKS: int = 2

# --- Unlocks ---
const UNLOCKS: Dictionary = {
	"unlock_2d_engine": {
		"name": "Улучшенный 2D-движок",
		"description": "+15% к качеству стадии art",
		"cost": 15000.0,
		"stage": "art",
		"quality_mult": 1.15,
	},
	"unlock_sound_toolchain": {
		"name": "Звуковой тулчейн",
		"description": "+20% к качеству стадии sound",
		"cost": 12000.0,
		"stage": "sound",
		"quality_mult": 1.20,
	},
	"unlock_design_workshop": {
		"name": "Дизайн-воркшоп",
		"description": "+15% к качеству стадии design",
		"cost": 18000.0,
		"stage": "design",
		"quality_mult": 1.15,
	},
}


# --- Tech level ---

static func tech_level_cap() -> float:
	return EraManager.tech_baseline_now()


# Progressive tech cost. The tier reflects absolute progress from the starting
# tech_level so the ladder reads "the more you've upgraded, the steeper the
# next rung" — independent of which era the studio currently inhabits.
# STARTING_TECH_LEVEL = 1.0 is tier 0 ($10k); each TECH_TIER_STRIDE ×
# TECH_LEVEL_STEP bumps to the next tier. Clamped to the last TIER_COSTS entry
# so we never index off the end. The era baseline gates whether the upgrade is
# allowed at all (see can_upgrade_tech); the cost ladder is orthogonal.
static func tech_cost_for_level(tech_level: float) -> float:
	var delta: float = maxf(0.0, tech_level - GameState.STARTING_TECH_LEVEL)
	var step: float = TECH_LEVEL_STEP * float(TECH_TIER_STRIDE)
	var tier: int = int(floor(delta / maxf(step, 0.0001)))
	tier = clampi(tier, 0, TIER_COSTS.size() - 1)
	return TIER_COSTS[tier]


# Has the studio reached the era's tech cap? Lets HUD widgets distinguish
# "era maxed out" from "can't afford" so the upgrade button doesn't look dead
# once the player has outgrown the era's headroom.
static func is_at_era_cap(tech_level: float = NAN) -> bool:
	var level: float = tech_level
	if is_nan(level):
		level = GameState.tech_level
	return level + TECH_LEVEL_STEP > tech_level_cap() + 0.0001


static func can_upgrade_tech() -> bool:
	if GameState.money < tech_cost_for_level(GameState.tech_level):
		return false
	return GameState.tech_level + TECH_LEVEL_STEP <= tech_level_cap() + 0.0001


static func upgrade_tech() -> bool:
	if not can_upgrade_tech():
		return false
	# Spend whatever the current rung costs, not the legacy flat TECH_LEVEL_COST.
	GameState.spend_money(tech_cost_for_level(GameState.tech_level))
	GameState.tech_level += TECH_LEVEL_STEP
	GameState.tech_level_changed.emit(GameState.tech_level)
	return true


# Tech-level multiplier on development speed, applied to rate in DevelopmentSim.
static func tech_speed_mult() -> float:
	return GameState.tech_level


# --- Unlocks ---

static func unlocks_list() -> Array:
	return UNLOCKS.keys()


static func get_unlock(unlock_id: String) -> Dictionary:
	return UNLOCKS.get(unlock_id, {})


static func is_unlocked(unlock_id: String) -> bool:
	return bool(GameState.unlocks.get(unlock_id, false))


static func can_buy_unlock(unlock_id: String) -> bool:
	var spec: Dictionary = get_unlock(unlock_id)
	if spec.is_empty():
		return false
	if is_unlocked(unlock_id):
		return false
	return GameState.money >= float(spec.get("cost", 0.0))


static func buy_unlock(unlock_id: String) -> bool:
	if not can_buy_unlock(unlock_id):
		return false
	var spec: Dictionary = get_unlock(unlock_id)
	GameState.spend_money(float(spec.get("cost", 0.0)))
	GameState.unlocks[unlock_id] = true
	GameState.unlock_acquired.emit(unlock_id)
	return true


# Combined quality multiplier for a stage across all owned unlocks.
static func unlock_quality_mult(stage: String) -> float:
	var mult: float = 1.0
	for unlock_id in UNLOCKS.keys():
		if not is_unlocked(String(unlock_id)):
			continue
		var spec: Dictionary = UNLOCKS[unlock_id]
		if String(spec.get("stage", "")) == stage:
			mult *= float(spec.get("quality_mult", 1.0))
	return mult


# --- Training ---

static func can_train(employee_id: String, stage: String) -> bool:
	if GameState.money < TRAIN_COST:
		return false
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return false
	# Already training or on leave — can't be sent again.
	if not emp.is_available():
		return false
	if not stage in ["design", "code", "art", "sound"]:
		return false
	return emp.skill_for(stage) + TRAIN_SKILL_STEP <= TRAIN_SKILL_CAP + 0.0001


static func train(employee_id: String, stage: String) -> bool:
	if not can_train(employee_id, stage):
		return false
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return false
	GameState.spend_money(TRAIN_COST)
	var current: float = emp.skill_for(stage)
	emp.skills[stage] = min(TRAIN_SKILL_CAP, current + TRAIN_SKILL_STEP)
	# Time cost — two weeks of unavailability while the employee is learning.
	emp.unavailable_until_week = TimeManager.current_week + TRAIN_UNAVAILABILITY_WEEKS
	GameState.team_changed.emit()
	return true
