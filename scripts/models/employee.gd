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
#   - psychotype — устойчивая черта характера (Проход 14 / A, задача #13).
#     Значения: loner / talker / pessimist / optimist / perfectionist / sprinter.
#   - stress 0..100, burnout_active, absent_until_week — выгорание (задача #14).
#     stress >= 100 → burnout_active = true (эффект ×0.5 скорость, ×2 баги).
#     С 10%/нед — absent_until_week устанавливается на 5-10 нед вперёд.
#     Снятие: stress = 0 → burnout_active = false.

const STARTING_MORALE: float = 70.0
const MORALE_MIN: float = 0.0
const MORALE_MAX: float = 100.0
const LOW_MORALE_THRESHOLD: float = 20.0

# Проход 14 / A — психотипы + выгорание.
const STRESS_MIN: int = 0
const STRESS_MAX: int = 100
const BURNOUT_THRESHOLD: int = 100
const BURNOUT_ABSENT_MIN_WEEKS: int = 5
const BURNOUT_ABSENT_MAX_WEEKS: int = 10
# Константа восстановления стресса за неделю — зеркало GameState.STRESS_RECOVERY_PER_WEEK.
# Тесты ссылаются на Employee.STRESS_RECOVERY_PER_WEEK; GameState тоже хранит копию.
# Проход 14+15 / балансовая калибровка (2026-05-25): 20 → 30. Sweep после Волны 1
# P14+P15 показал 0/10 партий ≥3 релизов; burnout+sick leave косят команду на
# 1-2 проекте. Ускоряем recovery — стресс сходит за 4 нед вместо 5-6 нед.
const STRESS_RECOVERY_PER_WEEK: int = 30

var id: String
var employee_name: String
var skills: Dictionary = {}  # stage -> 0.0..1.0
var salary_per_week: float = 0.0
var morale: float = STARTING_MORALE
var unavailable_until_week: int = 0  # 0 = доступен; > 0 = вернётся на этой неделе
var low_morale_streak: int = 0
# P14-A: психотип
var psychotype: String = ""
# P14-A: стресс и выгорание
var stress: int = 0
var burnout_active: bool = false
var absent_until_week: int = 0  # 0 = не на больничном; > 0 = вернётся на этой неделе


func _init(p_id: String, p_name: String, p_skills: Dictionary, p_salary: float) -> void:
	id = p_id
	employee_name = p_name
	skills = p_skills.duplicate()
	salary_per_week = p_salary
	morale = STARTING_MORALE


# P8-S1: сериализация сотрудника для save.json. skills копируем (Dictionary
# содержит примитивы — stage→float). Float'ы пишутся как есть, JSON сам поймёт.
# P14-A: добавлены psychotype, stress, burnout_active, absent_until_week.
func to_dict() -> Dictionary:
	return {
		"id": id,
		"employee_name": employee_name,
		"skills": skills.duplicate(),
		"salary_per_week": salary_per_week,
		"morale": morale,
		"unavailable_until_week": unavailable_until_week,
		"low_morale_streak": low_morale_streak,
		"psychotype": psychotype,
		"stress": stress,
		"burnout_active": burnout_active,
		"absent_until_week": absent_until_week,
	}


# P8-S1: восстановление сотрудника из dict. Возвращает RefCounted-инстанс.
# Skills копируем через duplicate(), чтобы не делить ссылку с JSON-Dictionary.
# P14-A: восстанавливаем psychotype, stress, burnout_active, absent_until_week.
static func from_dict(d: Dictionary) -> Employee:
	var emp := Employee.new(
		String(d.get("id", "")),
		String(d.get("employee_name", "")),
		Dictionary(d.get("skills", {})).duplicate(),
		float(d.get("salary_per_week", 0.0))
	)
	emp.morale = float(d.get("morale", STARTING_MORALE))
	emp.unavailable_until_week = int(d.get("unavailable_until_week", 0))
	emp.low_morale_streak = int(d.get("low_morale_streak", 0))
	emp.psychotype = String(d.get("psychotype", ""))
	emp.stress = int(d.get("stress", 0))
	emp.burnout_active = bool(d.get("burnout_active", false))
	emp.absent_until_week = int(d.get("absent_until_week", 0))
	return emp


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


# P14-A: на больничном по выгоранию (absent_until_week > current_week).
# Payroll всё равно идёт (аналогично unavailable_until_week по дизайну).
func is_on_sick_leave() -> bool:
	return absent_until_week > TimeManager.current_week
