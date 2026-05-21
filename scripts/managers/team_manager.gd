class_name TeamManager
extends RefCounted

# Атом 2 карты механик: «Команда и распределение сил».
# Входы: сотрудники, их навыки, решение игрока. Выходы: качество стадий → Проект.
# Не Node — менеджер живёт в памяти, не плодит узлы.

const STAGES: Array[String] = ["design", "code", "art", "sound"]

const STARTER_EMPLOYEES: Array = [
	{
		"id": "starter_1",
		"name": "Алекс",
		"skills": {"design": 0.55, "code": 0.45, "art": 0.30, "sound": 0.25},
		"salary": 800.0
	},
	{
		"id": "starter_2",
		"name": "Бора",
		"skills": {"design": 0.30, "code": 0.55, "art": 0.55, "sound": 0.40},
		"salary": 750.0
	}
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
		float(spec.get("salary", 500.0))
	)


# Назначение сотрудника на стадию проекта.
# Один сотрудник может быть назначен максимум на одну стадию текущего проекта
# (упрощение Фазы 0 — без частичной занятости).
static func assign(project: Project, employee_id: String, stage: String) -> bool:
	if project == null:
		return false
	if not stage in STAGES:
		push_warning("TeamManager.assign: unknown stage '%s'" % stage)
		return false
	# Снимем сотрудника с любых других стадий этого проекта
	for s in STAGES:
		var arr: Array = project.assignment.get(s, [])
		if employee_id in arr:
			arr.erase(employee_id)
			project.assignment[s] = arr
	# Назначим на новую стадию
	var target_arr: Array = project.assignment.get(stage, [])
	if not (employee_id in target_arr):
		target_arr.append(employee_id)
	project.assignment[stage] = target_arr
	return true


# Сумма скиллов команды по конкретной стадии (учитывая только назначенных).
static func skill_sum_for_stage(project: Project, team: Array[Employee], stage: String) -> float:
	if project == null:
		return 0.0
	var assigned_ids: Array = project.assignment.get(stage, [])
	var total: float = 0.0
	for emp in team:
		if emp.id in assigned_ids:
			total += emp.skill_for(stage)
	return total


# Сумма недельных зарплат всей команды (платится за каждый тик симуляции).
static func weekly_payroll(team: Array[Employee]) -> float:
	var total: float = 0.0
	for emp in team:
		total += emp.salary_per_week
	return total
