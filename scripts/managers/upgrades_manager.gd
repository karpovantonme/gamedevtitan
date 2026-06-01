class_name UpgradesManager
extends RefCounted

# Атом 7 карты механик (часть «обучение, технологии»): развитие студии.
# Найм — отдельный HiringManager (атом 7 другая ветка).
#
# Три инструмента развития:
#   1. Tech level студии — числовой множитель скорости разработки.
#      Стоит денег, ограничен сверху tech_baseline текущей эпохи
#      (см. EraManager.tech_baseline_now): нельзя «перерасти» эпоху.
#   2. Именованные разблокировки — флаги в GameState.unlocks. Каждый
#      даёт фиксированный множитель quality на конкретную стадию.
#   3. Тренировки сотрудников — повышение skill_for(stage) на TRAIN_SKILL_STEP
#      за TRAIN_COST. Кэп — TRAIN_SKILL_CAP («бог-разработчиков» не делаем).
#
# Цены и шаги — placeholder для блока 4 рубежа 1, балансируются плейтестами.

# --- Tech level ---
const TECH_LEVEL_STEP: float = 0.1
# Pass 27 — progressive tech upgrade cost. The first rung is intentionally the
# same $10k it used to be at, so the first purchase feels familiar and so the
# legacy phase_0_ui button copy ("Прокачать — $10 000") still reads honestly
# before the player crosses tier 1. Later rungs ramp so the cap of the era
# costs real money and feels like a final goal, not a $10k spam fest. See
# tech_cost_for_level() for the lookup; balance sweep should re-run after any
# change here (PO directive — balance layer).
const TIER_COSTS: Array[float] = [10000.0, 25000.0, 50000.0, 100000.0, 200000.0]
const TECH_LEVEL_COST: float = 10000.0  # Legacy alias — first rung; kept for back-compat.
const TECH_LEVEL_MIN: float = 1.0  # стартовое значение
# Tech tier resolution — every TECH_LEVEL_STEP × TIER_STRIDE steps above the
# baseline counts as one tier up the cost ladder. At STEP=0.1 and STRIDE=2,
# that means tier 0 covers +0.0..+0.2 above baseline, tier 1 covers +0.2..+0.4,
# and so on, lining up neatly with the 5 entries in TIER_COSTS.
const TECH_TIER_STRIDE: int = 2

# --- Тренировки ---
const TRAIN_SKILL_STEP: float = 0.05
const TRAIN_SKILL_CAP: float = 0.95
const TRAIN_COST: float = 2500.0
# Проход 10 / Этап 4 — решения с ценой (2026-05-25).
# Тренировка стоит денег (было) + времени (добавлено): сотрудник 2 недели
# «учится» и не вносит вклад в текущий проект. Это делает выбор «тренировать
# сейчас vs ждать окончания разработки» реальным компромиссом.
const TRAIN_UNAVAILABILITY_WEEKS: int = 2

# --- Разблокировки ---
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


# Progressive tech cost. Tier is keyed off absolute progress from the starting
# tech_level so the ladder reads as "the more you've already upgraded, the
# steeper the next rung" — independent of which era the studio currently
# inhabits. STARTING_TECH_LEVEL = 1.0 is tier 0 ($10k); each
# TECH_TIER_STRIDE × TECH_LEVEL_STEP further along bumps to the next tier.
# Clamped to the final TIER_COSTS entry so we never index off the end.
# The era baseline still gates whether an upgrade is allowed at all (see
# can_upgrade_tech) — the cost ladder is orthogonal to the era cap.
static func tech_cost_for_level(tech_level: float) -> float:
	var delta: float = maxf(0.0, tech_level - GameState.STARTING_TECH_LEVEL)
	var step: float = TECH_LEVEL_STEP * float(TECH_TIER_STRIDE)
	var tier: int = int(floor(delta / maxf(step, 0.0001)))
	tier = clampi(tier, 0, TIER_COSTS.size() - 1)
	return TIER_COSTS[tier]


# Has the studio reached the era's tech cap?
# Convenience helper for HUD widgets that want to show "максимум для эпохи"
# instead of a greyed-out "Прокачать" button — keeps the UI from looking dead
# when the player has simply outgrown the current era's headroom.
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
	# Spend whatever the current rung costs — not the legacy flat TECH_LEVEL_COST.
	GameState.spend_money(tech_cost_for_level(GameState.tech_level))
	GameState.tech_level += TECH_LEVEL_STEP
	GameState.tech_level_changed.emit(GameState.tech_level)
	return true


# Множитель скорости разработки от tech_level. Применяется к rate в DevelopmentSim.
static func tech_speed_mult() -> float:
	return GameState.tech_level


# --- Разблокировки ---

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


# Сводный множитель quality для конкретной стадии, с учётом всех unlocks.
static func unlock_quality_mult(stage: String) -> float:
	var mult: float = 1.0
	for unlock_id in UNLOCKS.keys():
		if not is_unlocked(String(unlock_id)):
			continue
		var spec: Dictionary = UNLOCKS[unlock_id]
		if String(spec.get("stage", "")) == stage:
			mult *= float(spec.get("quality_mult", 1.0))
	return mult


# --- Тренировки ---

static func can_train(employee_id: String, stage: String) -> bool:
	if GameState.money < TRAIN_COST:
		return false
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return false
	# Уже в тренировке или на больничном — нельзя послать снова.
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
	# Проход 10 / Этап 4: цена во времени — 2 недели недоступности.
	# Сотрудник «учится» и не вносит вклад в текущий проект.
	emp.unavailable_until_week = TimeManager.current_week + TRAIN_UNAVAILABILITY_WEEKS
	GameState.team_changed.emit()
	return true
