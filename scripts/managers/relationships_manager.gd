class_name RelationshipsManager
extends RefCounted

# Атом «Отношения и конфликты» из слоя людей (карта механик, раздел 5.6).
# Pair-wise оценка отношений двух сотрудников, шкала −100..+100. Старт 0.
#
# По решению PO (рубеж 2, вопрос E): отношения двигают **прежде всего события**
# (релиз вместе, перегрузка фокуса, уход коллеги). Случайный еженедельный
# дрейф — очень слабый, к 0 (нейтральная), чтобы старые связи постепенно угасали,
# а не блуждали случайно. Цель — конфликт это «заработанная история», не шум.
#
# Конфликт = score < CONFLICT_THRESHOLD. Срабатывает в GameState._weekly_morale_pass:
# обоим участникам конфликта снимается CONFLICT_MORALE_PENALTY морали в неделю.
#
# Хранилище — GameState.relationships: Dictionary{ pair_key -> float }, где pair_key
# собирается из id'шников канонически (см. _pair_key) — порядок неважен.

const SCORE_MIN: float = -100.0
const SCORE_MAX: float = 100.0
const DEFAULT_SCORE: float = 0.0
const CONFLICT_THRESHOLD: float = -50.0
const CONFLICT_MORALE_PENALTY: float = 2.0
const WEEKLY_DRIFT_TO_ZERO: float = 0.05  # очень слабое возвращение к нейтральной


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


# Изменение от события. Пишется в event_log.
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


# Очень слабый drift к 0 для всех пар. Запускается раз в неделю из GameState.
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


# Список пар в активном конфликте (score < CONFLICT_THRESHOLD). Каждая пара — [id_a, id_b, score].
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


# Каждый сотрудник, замешанный хотя бы в одном конфликте — снимаем CONFLICT_MORALE_PENALTY.
# Возвращает количество затронутых.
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


# Снимок для UI/логов.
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
