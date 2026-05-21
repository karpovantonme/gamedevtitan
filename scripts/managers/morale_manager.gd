class_name MoraleManager
extends RefCounted

# Атом «Мораль» из слоя людей (карта механик, раздел 5.6).
# Вход: события (релизы, перегрузка фокуса, отношения, жизнь).
# Выход: morale[0..100] у каждого сотрудника → quality через Employee.morale_mult.
#
# Принципы:
#   - Дискретные сдвиги от событий (apply_change с причиной — для event_log).
#   - Еженедельный drift к TARGET_DRIFT (50). Экстремумы не закрепляются навсегда —
#     если перестали бить, мораль возвращается к нейтральной.
#   - «Перегрузка фокуса» (фокус-перекос > FOCUS_OVERLOAD_THRESHOLD на любую стадию)
#     даёт −1 морали в неделю всем сотрудникам активного проекта. По решению PO
#     в UI/логах это «перегрузка фокуса», не «кранч» (кранч — переработки, иное).
#
# Прозрачность: каждое изменение оставляет запись в GameState.event_log.

const TARGET_DRIFT: float = 50.0
const DRIFT_PER_WEEK: float = 1.0
const FOCUS_OVERLOAD_THRESHOLD: float = 0.5
const FOCUS_OVERLOAD_PENALTY: float = 1.0


# Изменить мораль конкретному сотруднику. Запись пойдёт в журнал.
static func apply_change(emp: Employee, delta: float, reason: String) -> void:
	if emp == null:
		return
	var before: float = emp.morale
	emp.morale = clampf(emp.morale + delta, Employee.MORALE_MIN, Employee.MORALE_MAX)
	_log_change(emp, before, emp.morale, reason)


# Один шаг drift к 50 на 1. Не пересекает 50 — если рядом, останавливается.
static func weekly_drift(emp: Employee) -> void:
	if emp == null:
		return
	if is_equal_approx(emp.morale, TARGET_DRIFT):
		return
	if emp.morale > TARGET_DRIFT:
		emp.morale = max(TARGET_DRIFT, emp.morale - DRIFT_PER_WEEK)
	else:
		emp.morale = min(TARGET_DRIFT, emp.morale + DRIFT_PER_WEEK)


# Усреднённый множитель морали по команде — применяется к quality в DevSim.
# Это «настроение коллектива в среднем»: средняя 70 → mult 1.2 (буст качества).
# Считаются только доступные сотрудники (не в отпуске/декрете).
static func team_morale_mult(team: Array[Employee]) -> float:
	var sum: float = 0.0
	var n: int = 0
	for emp in team:
		if not emp.is_available():
			continue
		sum += emp.morale_mult()
		n += 1
	if n == 0:
		return 1.0
	return sum / float(n)


# Проверка «перегрузки фокуса»: если хоть один stage в focus_weights выше порога,
# фокус перегружен.
static func is_focus_overloaded(project: Project) -> bool:
	if project == null:
		return false
	for stage in Project.STAGES:
		if float(project.focus_weights.get(stage, 0.0)) > FOCUS_OVERLOAD_THRESHOLD:
			return true
	return false


# Снимок морали команды — для UI и логов.
static func team_morale_breakdown(team: Array[Employee]) -> Array:
	var out: Array = []
	for emp in team:
		out.append({
			"id": emp.id,
			"name": emp.employee_name,
			"morale": emp.morale,
			"morale_mult": emp.morale_mult(),
		})
	return out


# --- internals ---

static func _log_change(emp: Employee, before: float, after: float, reason: String) -> void:
	if is_equal_approx(before, after):
		return
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "morale_change",
		"employee_id": emp.id,
		"employee_name": emp.employee_name,
		"delta": after - before,
		"morale_before": before,
		"morale_after": after,
		"reason": reason,
	})
	GameState.morale_changed.emit(emp, after - before, reason)
