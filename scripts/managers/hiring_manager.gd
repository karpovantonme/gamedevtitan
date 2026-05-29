class_name HiringManager
extends RefCounted

# Атом 7 карты механик: «Найм».
# Вход: деньги студии. Выход: новый сотрудник в команду GameState.team.
# Стоимость найма = HIRE_COST_WEEKS × недельная ЗП кандидата («подъёмные»).
# Это и есть замыкание цикла: после релиза игрок может потратить доход на найм.
#
# Пул кандидатов фиксирован — для воспроизводимости headless-тестов.
# Процедурная генерация и Фаза 1+.

const HIRE_COST_WEEKS: int = 4
# Проход 10 / Этап 4 — решения с ценой (2026-05-25).
# Новый сотрудник 2 недели «онбординг» — знакомится с командой, проектом,
# инструментами. Не вносит вклад в разработку (payroll всё равно идёт).
# Делает выбор «нанять сейчас vs подождать конца проекта» реальным.
const ONBOARDING_WEEKS: int = 2

const CANDIDATES_POOL: Array = [
	# Юниоры — дешёвые, но слабые. Запас под раннюю студию с минимумом денег.
	{
		"id": "hire_junior_a",
		"name": "Зиновий (джуниор)",
		"skills": {"design": 0.30, "code": 0.30, "art": 0.30, "sound": 0.30},
		"salary": 500.0,
	},
	{
		"id": "hire_junior_b",
		"name": "Ия (джуниор)",
		"skills": {"design": 0.25, "code": 0.40, "art": 0.30, "sound": 0.25},
		"salary": 520.0,
	},
	# Профильные специалисты — сильны в одной стадии.
	{
		"id": "hire_designer_a",
		"name": "Влад (дизайнер)",
		"skills": {"design": 0.70, "code": 0.30, "art": 0.40, "sound": 0.20},
		"salary": 950.0,
	},
	{
		"id": "hire_coder_a",
		"name": "Гена (программист)",
		"skills": {"design": 0.30, "code": 0.75, "art": 0.20, "sound": 0.30},
		"salary": 1000.0,
	},
	{
		"id": "hire_artist_a",
		"name": "Дина (художница)",
		"skills": {"design": 0.40, "code": 0.20, "art": 0.75, "sound": 0.45},
		"salary": 900.0,
	},
	{
		"id": "hire_sound_a",
		"name": "Ева (звукорежиссёр)",
		"skills": {"design": 0.30, "code": 0.30, "art": 0.45, "sound": 0.80},
		"salary": 850.0,
	},
	# Универсал — крепкий середняк.
	{
		"id": "hire_generalist_a",
		"name": "Жора (универсал)",
		"skills": {"design": 0.50, "code": 0.50, "art": 0.50, "sound": 0.50},
		"salary": 1100.0,
	},
	# Сеньоры — дорого, но мастер своей стадии. Доступ для зрелой студии.
	{
		"id": "hire_senior_design",
		"name": "Кира (ведущий дизайнер)",
		"skills": {"design": 0.90, "code": 0.40, "art": 0.50, "sound": 0.30},
		"salary": 1800.0,
	},
	{
		"id": "hire_senior_code",
		"name": "Лев (тимлид-программист)",
		"skills": {"design": 0.40, "code": 0.90, "art": 0.30, "sound": 0.40},
		"salary": 1900.0,
	},
]


static func candidates() -> Array:
	return CANDIDATES_POOL


static func hire_cost(candidate: Dictionary) -> float:
	var base_cost: float = float(candidate.get("salary", 0.0)) * float(HIRE_COST_WEEKS)
	# P19-B Разрыв 4: скидка от репутации студии.
	# rep <= 50 → 0 скидки. rep = 100 → 0.5 × 0.4 = 20% скидки.
	# Формула: discount_factor = clamp((rep - 50) / 100, 0, 0.5)
	# Итоговое: base_cost × (1 - discount_factor × 0.4) → скидка до 20% при rep=100.
	# Линейный градиент: при rep=50 → ×1.0, при rep=75 → ×0.90, при rep=100 → ×0.80.
	var rep: float = float(GameState.reputation)
	var discount_factor: float = clampf((rep - 50.0) / 100.0, 0.0, 0.5)
	var final_cost: float = base_cost * (1.0 - discount_factor * 0.4)
	return final_cost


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
	GameState.spend_money(hire_cost(candidate))
	var employee := Employee.new(
		String(candidate.get("id", "")),
		String(candidate.get("name", "Без имени")),
		candidate.get("skills", {}) as Dictionary,
		float(candidate.get("salary", 0.0)),
	)
	# Проход 10 / Этап 4: онбординг — 2 недели не работает над проектом.
	employee.unavailable_until_week = TimeManager.current_week + ONBOARDING_WEEKS
	# Проход 14 / A: рандомный психотип при найме через взвешенный пул.
	# Используем events_rng GameState для детерминизма в headless / sweep.
	employee.psychotype = TeamManager.random_psychotype(GameState.events_rng)
	GameState.add_employee(employee)
	# Проход 21 / A3 — голос Рассказчика реагирует на найм в финале.
	# react() сам отсекает по слою/cooldown; обычная игра не задета.
	# Narrator — autoload, доступен глобально по имени. Headless-тесты с
	# pruned tree могут не поднимать autoload — guard через node lookup.
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null and tree.root.has_node("/root/Narrator"):
		(tree.root.get_node("/root/Narrator") as Node).call("react", "hire_in_finale")
	return employee


static func _find_candidate(candidate_id: String) -> Dictionary:
	for c in CANDIDATES_POOL:
		if String(c.get("id", "")) == candidate_id:
			return c
	return {}
