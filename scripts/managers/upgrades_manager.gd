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
const TECH_LEVEL_COST: float = 10000.0
const TECH_LEVEL_MIN: float = 1.0  # стартовое значение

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


static func can_upgrade_tech() -> bool:
	if GameState.money < TECH_LEVEL_COST:
		return false
	return GameState.tech_level + TECH_LEVEL_STEP <= tech_level_cap() + 0.0001


static func upgrade_tech() -> bool:
	if not can_upgrade_tech():
		return false
	GameState.spend_money(TECH_LEVEL_COST)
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
