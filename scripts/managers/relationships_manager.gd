class_name RelationshipsManager
extends RefCounted

# Pairwise employee relationships, range −100..+100, start at 0. Events do the
# heavy lifting (shipping together, focus overload, a colleague quitting); the
# weekly drift is tiny and pulls toward 0 so old ties fade rather than wander
# randomly. A conflict is a score below CONFLICT_THRESHOLD; GameState's weekly
# morale pass docks both employees by CONFLICT_MORALE_PENALTY.
#
# Storage: GameState.relationships maps a canonical pair_key (see _pair_key,
# id order doesn't matter) -> float score.

const SCORE_MIN: float = -100.0
const SCORE_MAX: float = 100.0
const DEFAULT_SCORE: float = 0.0
const CONFLICT_THRESHOLD: float = -50.0
const CONFLICT_MORALE_PENALTY: float = 2.0
const WEEKLY_DRIFT_TO_ZERO: float = 0.05  # very gentle pull toward neutral


static func _pair_key(id_a: String, id_b: String) -> String:
	if id_a == id_b:
		return ""
	if id_a < id_b:
		return "%s|%s" % [id_a, id_b]
	return "%s|%s" % [id_b, id_a]


static func get_score(id_a: String, id_b: String) -> float:
	var key: String = _pair_key(id_a, id_b)
	if key == "":
		return SCORE_MAX
	return float(GameState.relationships.get(key, DEFAULT_SCORE))


# Event-driven change, logged in event_log.
static func apply_change(id_a: String, id_b: String, delta: float, reason: String) -> void:
	var key: String = _pair_key(id_a, id_b)
	if key == "":
		return
	var before: float = float(GameState.relationships.get(key, DEFAULT_SCORE))
	var after: float = clampf(before + delta, SCORE_MIN, SCORE_MAX)
	GameState.relationships[key] = after
	if is_equal_approx(before, after):
		return
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "relationship_change",
		"pair": [id_a, id_b],
		"delta": after - before,
		"score_before": before,
		"score_after": after,
		"reason": reason,
	})
	GameState.relationship_changed.emit(id_a, id_b, after - before, reason)


# Tiny weekly drift toward 0 for every pair. Invoked once per week from GameState.
static func weekly_drift(team: Array[Employee]) -> void:
	if team.size() < 2:
		return
	for i in team.size():
		for j in range(i + 1, team.size()):
			var key: String = _pair_key(team[i].id, team[j].id)
			if not GameState.relationships.has(key):
				continue
			var v: float = float(GameState.relationships[key])
			if is_equal_approx(v, 0.0):
				continue
			if v > 0.0:
				GameState.relationships[key] = max(0.0, v - WEEKLY_DRIFT_TO_ZERO)
			else:
				GameState.relationships[key] = min(0.0, v + WEEKLY_DRIFT_TO_ZERO)


# Pairs in active conflict (score < CONFLICT_THRESHOLD). Each entry is [id_a, id_b, score].
static func active_conflicts(team: Array[Employee]) -> Array:
	var out: Array = []
	if team.size() < 2:
		return out
	for i in team.size():
		for j in range(i + 1, team.size()):
			var score: float = get_score(team[i].id, team[j].id)
			if score < CONFLICT_THRESHOLD:
				out.append([team[i].id, team[j].id, score])
	return out


# Dock CONFLICT_MORALE_PENALTY from every employee involved in at least one
# active conflict. Returns the affected count.
static func apply_conflict_morale_penalty(team: Array[Employee]) -> int:
	var conflicts: Array = active_conflicts(team)
	if conflicts.is_empty():
		return 0
	var affected: Dictionary = {}
	for c in conflicts:
		affected[c[0]] = true
		affected[c[1]] = true
	for emp in team:
		if affected.get(emp.id, false):
			MoraleManager.apply_change(emp, -CONFLICT_MORALE_PENALTY, "конфликт с коллегой")
	return affected.size()


# Snapshot for UI/logs.
static func breakdown(team: Array[Employee]) -> Array:
	var out: Array = []
	if team.size() < 2:
		return out
	for i in team.size():
		for j in range(i + 1, team.size()):
			var score: float = get_score(team[i].id, team[j].id)
			out.append({
				"a": team[i].employee_name,
				"b": team[j].employee_name,
				"score": score,
				"conflict": score < CONFLICT_THRESHOLD,
			})
	return out
