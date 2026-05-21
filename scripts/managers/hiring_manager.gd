class_name HiringManager
extends RefCounted

# Атом 7 карты механик: «Найм».
# Вход: деньги студии. Выход: новый сотрудник в команду GameState.team.
# Стоимость найма = HIRE_COST_WEEKS × недельная ЗП кандидата («подъёмные»).
# Это и есть замыкание цикла: после релиза игрок может потратить доход на найм.
#
# Фаза 0: пул кандидатов фиксирован — для воспроизводимости headless-тестов.
# Процедурная генерация и Фаза 1+.

const HIRE_COST_WEEKS: int = 4

const CANDIDATES_POOL: Array = [
	{
		"id": "hire_designer_a",
		"name": "Влад",
		"skills": {"design": 0.70, "code": 0.30, "art": 0.40, "sound": 0.20},
		"salary": 950.0,
	},
	{
		"id": "hire_coder_a",
		"name": "Гена",
		"skills": {"design": 0.30, "code": 0.75, "art": 0.20, "sound": 0.30},
		"salary": 1000.0,
	},
	{
		"id": "hire_artist_a",
		"name": "Дина",
		"skills": {"design": 0.40, "code": 0.20, "art": 0.75, "sound": 0.45},
		"salary": 900.0,
	},
	{
		"id": "hire_sound_a",
		"name": "Ева",
		"skills": {"design": 0.30, "code": 0.30, "art": 0.45, "sound": 0.80},
		"salary": 850.0,
	},
	{
		"id": "hire_generalist_a",
		"name": "Жора",
		"skills": {"design": 0.50, "code": 0.50, "art": 0.50, "sound": 0.50},
		"salary": 1100.0,
	},
]


static func candidates() -> Array:
	return CANDIDATES_POOL


static func hire_cost(candidate: Dictionary) -> float:
	return float(candidate.get("salary", 0.0)) * float(HIRE_COST_WEEKS)


static func is_already_hired(candidate_id: String) -> bool:
	return GameState.find_employee(candidate_id) != null


static func can_hire(candidate: Dictionary) -> bool:
	if candidate.is_empty():
		return false
	var id_value: String = String(candidate.get("id", ""))
	if id_value == "" or is_already_hired(id_value):
		return false
	return GameState.money >= hire_cost(candidate)


static func hire(candidate_id: String) -> Employee:
	var candidate: Dictionary = _find_candidate(candidate_id)
	if candidate.is_empty():
		push_warning("HiringManager.hire: candidate '%s' не найден" % candidate_id)
		return null
	if not can_hire(candidate):
		return null
	if not GameState.spend_money(hire_cost(candidate)):
		return null
	var employee := Employee.new(
		String(candidate.get("id", "")),
		String(candidate.get("name", "Без имени")),
		candidate.get("skills", {}) as Dictionary,
		float(candidate.get("salary", 0.0)),
	)
	GameState.add_employee(employee)
	return employee


static func _find_candidate(candidate_id: String) -> Dictionary:
	for c in CANDIDATES_POOL:
		if String(c.get("id", "")) == candidate_id:
			return c
	return {}
