class_name TeamManager
extends RefCounted

# Атом 2 карты механик: «Команда».
# Входы: сотрудники, их навыки. Выходы: вклад в стадии проекта.
# Не Node — менеджер живёт в памяти, не плодит узлы.
#
# В фокус-модели (рубеж 1 Фазы 1) команда работает над проектом целиком,
# распределение усилий по стадиям задаёт фокус игрока (Project.focus_weights),
# а не явное назначение людей на стадии.

const STAGES: Array[String] = ["design", "code", "art", "sound"]

const STARTER_EMPLOYEES: Array = [
	{
		"id": "starter_1",
		"name": "Алекс",
		"skills": {"design": 0.55, "code": 0.45, "art": 0.30, "sound": 0.25},
		"salary": 800.0,
	},
	{
		"id": "starter_2",
		"name": "Бора",
		"skills": {"design": 0.30, "code": 0.55, "art": 0.55, "sound": 0.40},
		"salary": 750.0,
	},
]


static func create_starting_team() -> Array[Employee]:
	var team: Array[Employee] = []
	for spec in STARTER_EMPLOYEES:
		team.append(_make_employee(spec))
	return team


static func _make_employee(spec: Dictionary) -> Employee:
	return Employee.new(
		String(spec.get("id", "")),
		String(spec.get("name", "Без имени")),
		spec.get("skills", {}) as Dictionary,
		float(spec.get("salary", 500.0)),
	)


# Сумма скиллов всей команды по конкретной стадии — учитываются только доступные
# (не на больничном/в декрете). В фокус-модели вклад на стадию = sum × focus_factor.
static func team_skill_sum(team: Array[Employee], stage: String) -> float:
	var total: float = 0.0
	for emp in team:
		if not emp.is_available():
			continue
		total += emp.skill_for(stage)
	return total


# Сумма недельных зарплат всей команды.
static func weekly_payroll(team: Array[Employee]) -> float:
	var total: float = 0.0
	for emp in team:
		total += emp.salary_per_week
	return total


# P4: «самый дорогой первый» уход при недоплате зарплаты.
# Выбор детерминированный — сравнение по salary_per_week, при равенстве
# выигрывает первый по id (стабильный порядок). Возвращает null если
# команда пуста.
static func most_expensive_employee(team: Array[Employee]) -> Employee:
	var best: Employee = null
	for emp in team:
		if best == null:
			best = emp
			continue
		if emp.salary_per_week > best.salary_per_week:
			best = emp
		elif is_equal_approx(emp.salary_per_week, best.salary_per_week) and emp.id < best.id:
			best = emp
	return best
