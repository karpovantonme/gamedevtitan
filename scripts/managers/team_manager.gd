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

# Проход 14 / A — психотипы (задача #13).
# Психотип — устойчивая черта характера сотрудника. Влияет на синергию пар
# и опосредованно на скорость разработки (через DevelopmentSim.tick_project).
#
# Таблица синергии пар (ключ: "type_a|type_b", сортировка по алфавиту):
#   loner   ↔ talker       = -0.15  (кодер-одиночка vs звуковик-бунтарь — раздражают)
#   loner   ↔ loner        = +0.05  (понимают друг друга без лишних слов)
#   loner   ↔ pessimist    =  0.00  (нейтральная пара — оба интроверты)
#   loner   ↔ optimist     = +0.05  (оптимист подбадривает без навязчивости)
#   loner   ↔ perfectionist=  0.00  (нейтральная — разные методы, но конфликта нет)
#   loner   ↔ sprinter     = -0.05  (спринтер мешает сосредоточиться)
#   talker  ↔ talker       =  0.00  (два балабола — нейтрально, болтовня нейтрализует)
#   talker  ↔ pessimist    = -0.10  (оптимизм разрушается о пессимизм)
#   talker  ↔ optimist     = +0.15  (нашли пару — взаимно усиливаются)
#   talker  ↔ perfectionist= -0.05  (перфекционист отвлекается от болтовни)
#   talker  ↔ sprinter     = +0.05  (спринтер заряжается от разговоров)
#   pessimist ↔ pessimist  = -0.10  (усиливают уныние друг друга)
#   pessimist ↔ optimist   = +0.10  (баланс: пессимист держит на земле, оптимист поднимает)
#   pessimist ↔ perfectionist= +0.05 (оба внимательны к деталям)
#   pessimist ↔ sprinter   = -0.05  (спринтер раздражает педантизмом пессимиста)
#   optimist  ↔ optimist   = +0.05  (взаимная поддержка, хотя бывает эхо-камера)
#   optimist  ↔ perfectionist= +0.05 (universal — optimist buffs any)
#   optimist  ↔ sprinter   = +0.05  (universal)
#   perfectionist ↔ sprinter = -0.15 (стили диаметрально противоположны)
#   perfectionist ↔ perfectionist = +0.05 (уважают требовательность)
#   sprinter  ↔ sprinter   =  0.00  (оба быстро выдыхаются — нейтрально)
const SYNERGY_TABLE: Dictionary = {
	"loner|talker":          -0.15,
	"loner|loner":           +0.05,
	"loner|pessimist":        0.00,
	"loner|optimist":        +0.05,
	"loner|perfectionist":    0.00,
	"loner|sprinter":        -0.05,
	"talker|talker":          0.00,
	"pessimist|talker":      -0.10,
	"optimist|talker":       +0.15,
	"perfectionist|talker":  -0.05,
	"sprinter|talker":       +0.05,
	"pessimist|pessimist":   -0.10,
	"optimist|pessimist":    +0.10,
	"perfectionist|pessimist": +0.05,
	"pessimist|sprinter":    -0.05,
	"optimist|optimist":     +0.05,
	"optimist|perfectionist": +0.05,
	"optimist|sprinter":     +0.05,
	"perfectionist|sprinter": -0.15,
	"perfectionist|perfectionist": +0.05,
	"sprinter|sprinter":      0.00,
}

# Веса психотипов при найме. Можно расширять под специализацию.
# Сейчас — единые веса для всех кандидатов (не зависит от role).
const PSYCHOTYPE_POOL: Array = [
	["loner",        20],
	["talker",       15],
	["pessimist",    12],
	["optimist",     18],
	["perfectionist",15],
	["sprinter",     20],
]

# Проход 3 / Этап 5 — экономика первой игры (2026-05-25).
# До правки: Алекс 800$/нед + Бора 750$/нед = 1550$ payroll → стартовый прогноз
# ~105k cost при бюджете 50k. Не на что сделать первую игру.
# После: 400 + 350 = 750$ payroll. Это «гаражная зарплата» 1977 — Алекс и Бора
# идут «за идею + плошку еды», как в реальной paint-pong-era. На стартовых 50k
# первая игра становится «впритык-проходимой» (tight по EconomyForecast).
# По мере найма новых сотрудников и роста студии payroll растёт обычным темпом —
# это «гаражная скидка» только для двух стартовых.
const STARTER_EMPLOYEES: Array = [
	{
		"id": "starter_1",
		"name": "Алекс",
		"skills": {"design": 0.55, "code": 0.45, "art": 0.30, "sound": 0.25},
		"salary": 400.0,
		# P14-A: loner — кодер-одиночка, замкнутый, сосредоточенный.
		"psychotype": "loner",
	},
	{
		"id": "starter_2",
		"name": "Бора",
		"skills": {"design": 0.30, "code": 0.55, "art": 0.55, "sound": 0.40},
		"salary": 350.0,
		# P14-A: optimist — артист-весельчак. Контраст с loner Алексом.
		# Пара loner+optimist = +0.05 синергия (умеренно позитивная стартовая студия).
		"psychotype": "optimist",
	},
]


static func create_starting_team() -> Array[Employee]:
	var team: Array[Employee] = []
	for spec in STARTER_EMPLOYEES:
		team.append(_make_employee(spec))
	return team


static func _make_employee(spec: Dictionary) -> Employee:
	var emp := Employee.new(
		String(spec.get("id", "")),
		String(spec.get("name", "Без имени")),
		spec.get("skills", {}) as Dictionary,
		float(spec.get("salary", 500.0)),
	)
	# P14-A: психотип из спеки, если задан.
	if spec.has("psychotype"):
		emp.psychotype = String(spec["psychotype"])
	return emp


# P14-A: синергия пары сотрудников по их психотипам.
# Возвращает float в диапазоне [-0.15, +0.15].
# Ключ в SYNERGY_TABLE — всегда лексикографически отсортированная пара через "|".
# 0.0 если один из психотипов не задан или пара не в таблице.
static func synergy_modifier(emp_a: Employee, emp_b: Employee) -> float:
	if emp_a.psychotype == "" or emp_b.psychotype == "":
		return 0.0
	# Сортируем для единого ключа независимо от порядка аргументов.
	var types: Array = [emp_a.psychotype, emp_b.psychotype]
	types.sort()
	var key: String = "%s|%s" % [types[0], types[1]]
	return float(SYNERGY_TABLE.get(key, 0.0))


# P14-A: суммарный синергетический modifier всей текущей команды.
# Считаем попарно всех доступных (не на больничном, не на онбординге).
# Сумма применяется в DevelopmentSim: synergy_mult = 1.0 + sum * 0.1,
# кап [0.7, 1.3] — не ломает sweep.
static func team_synergy_sum(team: Array[Employee]) -> float:
	var total: float = 0.0
	var available: Array[Employee] = []
	for emp in team:
		if emp.is_available() and not emp.is_on_sick_leave():
			available.append(emp)
	# Все уникальные пары (i < j).
	for i in available.size():
		for j in range(i + 1, available.size()):
			total += synergy_modifier(available[i], available[j])
	return total


# P14-A: случайный психотип по весам PSYCHOTYPE_POOL.
# Используется в HiringManager при генерации кандидатов.
static func random_psychotype(rng: RandomNumberGenerator) -> String:
	var total_weight: int = 0
	for entry in PSYCHOTYPE_POOL:
		total_weight += int(entry[1])
	var roll: int = rng.randi_range(0, total_weight - 1)
	var cumulative: int = 0
	for entry in PSYCHOTYPE_POOL:
		cumulative += int(entry[1])
		if roll < cumulative:
			return String(entry[0])
	return "optimist"  # fallback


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
