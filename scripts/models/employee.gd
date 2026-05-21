class_name Employee
extends RefCounted

# Модель сотрудника. RefCounted — не Node (дисциплина узлов).
# Поля:
#   - id, имя, навыки по 4 стадиям, недельная ЗП — структура (Фаза 0+).
#   - morale 0..100 — живой параметр (рубеж 2 Фазы 1). Влияет на quality
#     через morale_mult: 0.5..1.5 (см. MoraleManager).
#   - unavailable_until_week — пока < этой недели, сотрудник не вносит вклад
#     (выгорание/декрет). Payroll платится, морали drift идёт.
#   - low_morale_streak — счётчик недель подряд с моралью < 20. Триггер выгорания.

const STARTING_MORALE: float = 70.0
const MORALE_MIN: float = 0.0
const MORALE_MAX: float = 100.0
const LOW_MORALE_THRESHOLD: float = 20.0

var id: String
var employee_name: String
var skills: Dictionary = {}  # stage -> 0.0..1.0
var salary_per_week: float = 0.0
var morale: float = STARTING_MORALE
var unavailable_until_week: int = 0  # 0 = доступен; > 0 = вернётся на этой неделе
var low_morale_streak: int = 0


func _init(p_id: String, p_name: String, p_skills: Dictionary, p_salary: float) -> void:
	id = p_id
	employee_name = p_name
	skills = p_skills.duplicate()
	salary_per_week = p_salary
	morale = STARTING_MORALE


func skill_for(stage: String) -> float:
	return float(skills.get(stage, 0.0))


# Множитель quality от индивидуальной морали: 0.5 при 0, 1.0 при 50, 1.5 при 100.
# Линеен — игроку прозрачно. Применяется в DevSim только к quality (по решению PO).
func morale_mult() -> float:
	return 0.5 + clampf(morale, MORALE_MIN, MORALE_MAX) / 100.0


# Доступен ли для вклада в проект сейчас. Payroll всё равно идёт — это явно
# по дизайну (декрет, оплачиваемый отпуск).
func is_available() -> bool:
	return unavailable_until_week <= TimeManager.current_week
