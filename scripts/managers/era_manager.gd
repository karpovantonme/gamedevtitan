class_name EraManager
extends RefCounted

# Слой мира (рубеж 1 Фазы 1): «Временная линия / эпохи».
# Эпоха — слой данных (см. карту механик, раздел 6).
# Этот менеджер — про чтение: какой год → какая эпоха → какие консоли доступны.
#
# Эпохи не пересекаются: проверка идёт по start_year/end_year (включительно).
# Если год за пределами всех эпох — возвращаются последняя/первая (граница).


static func era_at_year(year: int) -> Dictionary:
	# Граничные эпохи берём по реальным датам, не по порядку ключей словаря —
	# чтобы перестановки в eras.json не ломали логику.
	var first_era: Dictionary = {}    # минимальный start_year
	var last_era: Dictionary = {}     # максимальный end_year
	for era_id in ContentLoader.era_ids():
		var era: Dictionary = ContentLoader.get_era(era_id)
		if int(era.get("start_year", 0)) <= year and year <= int(era.get("end_year", 0)):
			return era
		if first_era.is_empty() or int(era.get("start_year", 0)) < int(first_era.get("start_year", 0)):
			first_era = era
		if last_era.is_empty() or int(era.get("end_year", 0)) > int(last_era.get("end_year", 0)):
			last_era = era
	if year < int(first_era.get("start_year", 0)):
		return first_era
	return last_era


static func current_era() -> Dictionary:
	return era_at_year(TimeManager.get_year())


# Консоль доступна для нового проекта, если текущий год ≥ release_year и ≤ obsolete_year.
static func is_console_available(console_id: String, year: int) -> bool:
	var c: Dictionary = ContentLoader.get_console(console_id)
	if c.is_empty():
		return false
	var rel: int = int(c.get("release_year", 0))
	var obs: int = int(c.get("obsolete_year", 9999))
	return rel <= year and year <= obs


static func available_console_ids(year: int) -> Array[String]:
	var out: Array[String] = []
	for id in ContentLoader.console_ids():
		if is_console_available(String(id), year):
			out.append(String(id))
	return out


# Потолок tech_level студии — задаётся эпохой. Используется в блоке 3 (апгрейды).
static func tech_baseline_now() -> float:
	var era: Dictionary = current_era()
	return float(era.get("tech_baseline", 1.0))


# Pass 30 / Stream A — era transition observer.
# EraManager is a pure static helper (RefCounted), so it can't own state across
# ticks. Callers (e.g. EventsManager) feed it the current year and a "remembered"
# era id; the helper reports whether the era flipped. The caller stores the new id.
# Returns: {changed: bool, new_era_id: String, new_era: Dictionary, prev_era_id: String}
# new_era is the full Dictionary (with name + tagline) so the caller can build event
# copy without a second lookup.
static func observe_era_transition(year: int, prev_era_id: String) -> Dictionary:
	var era: Dictionary = era_at_year(year)
	var new_id: String = String(era.get("id", ""))
	var changed: bool = (new_id != "" and new_id != prev_era_id)
	return {
		"changed": changed,
		"new_era_id": new_id,
		"new_era": era,
		"prev_era_id": prev_era_id,
	}
