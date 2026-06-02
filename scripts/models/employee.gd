class_name Employee
extends RefCounted

# Employee model. RefCounted — not Node (node-discipline).
# Fields:
#   - id, name, per-stage skills, weekly salary — core structure.
#   - morale 0..100 — live parameter affecting quality via morale_mult: 0.5..1.5.
#     See MoraleManager.
#   - unavailable_until_week — while < this week the employee contributes nothing
#     (burnout / parental leave). Payroll continues; morale drift continues.
#   - low_morale_streak — consecutive weeks below morale 20; triggers burnout.
#   - psychotype — stable personality trait.
#     Values: loner / talker / pessimist / optimist / perfectionist / sprinter.
#   - stress 0..100, burnout_active, absent_until_week — burnout mechanics.
#     stress >= 100 → burnout_active = true (×0.5 speed, ×2 bugs).
#     10 % chance / week → absent_until_week set 5-10 weeks ahead.
#     Recovery: stress = 0 → burnout_active = false.

const STARTING_MORALE: float = 70.0
const MORALE_MIN: float = 0.0
const MORALE_MAX: float = 100.0
const LOW_MORALE_THRESHOLD: float = 20.0

const STRESS_MIN: int = 0
const STRESS_MAX: int = 100
const BURNOUT_THRESHOLD: int = 100
const BURNOUT_ABSENT_MIN_WEEKS: int = 5
const BURNOUT_ABSENT_MAX_WEEKS: int = 10
# Mirrors GameState.STRESS_RECOVERY_PER_WEEK. Both sites must stay in sync.
# Calibrated so stress drains in ~4 weeks (previously 5-6 weeks at 20).
const STRESS_RECOVERY_PER_WEEK: int = 30

var id: String
var employee_name: String
var skills: Dictionary = {}  # stage -> 0.0..1.0
var salary_per_week: float = 0.0
var morale: float = STARTING_MORALE
var unavailable_until_week: int = 0  # 0 = available; > 0 = returns this week
var low_morale_streak: int = 0
var psychotype: String = ""
var stress: int = 0
var burnout_active: bool = false
var absent_until_week: int = 0  # 0 = not on sick leave; > 0 = returns this week
# Era id at which this employee joined the studio. Used by AgeOverlay to derive
# tenure (eras survived → veteran aging marks). Empty on legacy saves; readers
# must treat that as "unknown era" → age stage 0.
var hired_era_id: String = ""
# Canon roster id (igor, kim, polya, …) — pointer into assets/characters/<id>
# used by EraPortrait lookup. Empty on legacy saves; readers fall back to
# placeholder portrait.
var canon_id: String = ""


func _init(p_id: String, p_name: String, p_skills: Dictionary, p_salary: float) -> void:
	id = p_id
	employee_name = p_name
	skills = p_skills.duplicate()
	salary_per_week = p_salary
	morale = STARTING_MORALE


# Serialises employee for save.json. skills duplicated because Dictionary
# contains primitives (stage → float) — JSON handles floats natively.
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
		"hired_era_id": hired_era_id,
		"canon_id": canon_id,
	}


# Restores employee from dict. Returns a RefCounted instance.
# Skills duplicated to avoid sharing a reference with the JSON Dictionary.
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
	# Legacy saves predate the tenure field — fall back to "" (no aging).
	emp.hired_era_id = String(d.get("hired_era_id", ""))
	# Legacy saves predate the canon roster pointer — fall back to "".
	emp.canon_id = String(d.get("canon_id", ""))
	return emp


func skill_for(stage: String) -> float:
	return float(skills.get(stage, 0.0))


# Quality multiplier from individual morale: 0.5 at 0, 1.0 at 50, 1.5 at 100.
# Linear — transparent to the player. Applied only to quality in DevSim.
func morale_mult() -> float:
	return 0.5 + clampf(morale, MORALE_MIN, MORALE_MAX) / 100.0


# Whether the employee can contribute to a project right now. Payroll still runs
# by design (parental leave, paid absence).
func is_available() -> bool:
	return unavailable_until_week <= TimeManager.current_week


# On burnout sick leave (absent_until_week > current_week).
# Payroll still runs — same invariant as unavailable_until_week.
func is_on_sick_leave() -> bool:
	return absent_until_week > TimeManager.current_week
