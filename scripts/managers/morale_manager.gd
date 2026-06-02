class_name MoraleManager
extends RefCounted

# Per-employee morale (0..100). Events apply discrete changes; a weekly drift
# pulls morale back toward TARGET_DRIFT (50) so extremes don't stick once the
# cause is gone. A focus skew above FOCUS_OVERLOAD_THRESHOLD on any stage costs
# −1 morale/week to everyone on the active project — labelled "focus overload"
# in UI/logs (not "crunch", which is a different mechanic).
#
# Every change is recorded in GameState.event_log with a reason.

const TARGET_DRIFT: float = 50.0
const DRIFT_PER_WEEK: float = 1.0
const FOCUS_OVERLOAD_THRESHOLD: float = 0.5
const FOCUS_OVERLOAD_PENALTY: float = 1.0


# Apply a morale change to one employee; the journal entry is created automatically.
static func apply_change(emp: Employee, delta: float, reason: String) -> void:
	if emp == null:
		return
	var before: float = emp.morale
	emp.morale = clampf(emp.morale + delta, Employee.MORALE_MIN, Employee.MORALE_MAX)
	_log_change(emp, before, emp.morale, reason)


# One drift step toward 50, capped so it never overshoots.
static func weekly_drift(emp: Employee) -> void:
	if emp == null:
		return
	if is_equal_approx(emp.morale, TARGET_DRIFT):
		return
	if emp.morale > TARGET_DRIFT:
		emp.morale = max(TARGET_DRIFT, emp.morale - DRIFT_PER_WEEK)
	else:
		emp.morale = min(TARGET_DRIFT, emp.morale + DRIFT_PER_WEEK)


# Mean morale multiplier across available teammates, applied to quality in
# DevSim. Average 70 -> ~1.2x quality boost. Unavailable employees (leave) are
# excluded.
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


# A project is in "focus overload" if any stage weight exceeds the threshold.
static func is_focus_overloaded(project: Project) -> bool:
	if project == null:
		return false
	for stage in Project.STAGES:
		if float(project.focus_weights.get(stage, 0.0)) > FOCUS_OVERLOAD_THRESHOLD:
			return true
	return false


# Team morale snapshot for UI and logs.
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
