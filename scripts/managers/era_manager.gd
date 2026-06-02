class_name EraManager
extends RefCounted

# Read-only helper over the era data: given a year, return the matching era and
# the consoles available in it. Eras do not overlap; out-of-range years clamp to
# the first or last era.


static func era_at_year(year: int) -> Dictionary:
	# Pick boundary eras by actual years, not dictionary key order, so reordering
	# eras.json doesn't break the lookup.
	var first_era: Dictionary = {}    # lowest start_year
	var last_era: Dictionary = {}     # highest end_year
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


# A console is selectable when release_year <= year <= obsolete_year.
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


# Era-bound ceiling for studio tech_level, consumed by the upgrades layer.
static func tech_baseline_now() -> float:
	var era: Dictionary = current_era()
	return float(era.get("tech_baseline", 1.0))


# Era transition observer. This is a pure static helper, so it can't hold state
# across ticks. Callers (e.g. EventsManager) pass in the current year and the
# remembered era id; the helper reports whether the era flipped and the caller
# stores the new id. The full new_era dict is returned so the caller can build
# event copy without a second lookup.
# Returns: {changed: bool, new_era_id: String, new_era: Dictionary, prev_era_id: String}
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
