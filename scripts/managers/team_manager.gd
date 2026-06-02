class_name TeamManager
extends RefCounted

# Team helpers — contributions to project stages from employee skills.
# Lives in memory (RefCounted), no nodes.
#
# In the focus model the whole team works on a project together; the distribution
# across stages is driven by Project.focus_weights, not explicit assignments.

const STAGES: Array[String] = ["design", "code", "art", "sound"]

# Psychotype synergy table. Psychotype is a persistent personality trait that
# affects pair synergy and, indirectly, dev speed (via DevelopmentSim.tick_project).
# Each key is the sorted pair "type_a|type_b" mapping to a synergy modifier in
# [-0.15, +0.15]. See SYNERGY_TABLE below for the exact relationships.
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

# Hire-time psychotype weights. Currently uniform across roles.
const PSYCHOTYPE_POOL: Array = [
	["loner",        20],
	["talker",       15],
	["pessimist",    12],
	["optimist",     18],
	["perfectionist",15],
	["sprinter",     20],
]

# Garage-era salaries for the two starting employees so the first game is
# "tight but doable" on the $50k starting cash. New hires later use full
# market salaries — the discount is only for the founders.
const STARTER_EMPLOYEES: Array = [
	{
		"id": "starter_1",
		"name": "Игорь Кармак",
		"canon_id": "igor",
		"skills": {"design": 0.55, "code": 0.45, "art": 0.30, "sound": 0.25},
		"salary": 400.0,
		# Loner — quiet, focused coder.
		"psychotype": "loner",
	},
	{
		"id": "starter_2",
		"name": "Костя Барон",
		"canon_id": "kostya",
		"skills": {"design": 0.30, "code": 0.55, "art": 0.55, "sound": 0.40},
		"salary": 350.0,
		# Optimist — cheerful artist. Contrast with the loner founder; the
		# loner+optimist pair gives +0.05 synergy, a mildly positive opening.
		"psychotype": "optimist",
	},
]


static func create_starting_team() -> Array[Employee]:
	var team: Array[Employee] = []
	for spec in STARTER_EMPLOYEES:
		var emp: Employee = _make_employee(spec)
		# Founders joined at the Dawn era by design — anchor for AgeOverlay tenure.
		emp.hired_era_id = "era_dawn"
		team.append(emp)
	return team


static func _make_employee(spec: Dictionary) -> Employee:
	var emp := Employee.new(
		String(spec.get("id", "")),
		String(spec.get("name", "Без имени")),
		spec.get("skills", {}) as Dictionary,
		float(spec.get("salary", 500.0)),
	)
	# Pick up psychotype from spec when provided.
	if spec.has("psychotype"):
		emp.psychotype = String(spec["psychotype"])
	# Canon roster pointer (igor, kostya, …) — empty when spec has no entry.
	emp.canon_id = String(spec.get("canon_id", ""))
	return emp


# Pair synergy by psychotype. Returns a float in [-0.15, +0.15]. The
# SYNERGY_TABLE key is always the lexicographically sorted pair joined by "|".
# Returns 0.0 when either psychotype is empty or the pair isn't in the table.
static func synergy_modifier(emp_a: Employee, emp_b: Employee) -> float:
	if emp_a.psychotype == "" or emp_b.psychotype == "":
		return 0.0
	# Sort so the key is canonical regardless of argument order.
	var types: Array = [emp_a.psychotype, emp_b.psychotype]
	types.sort()
	var key: String = "%s|%s" % [types[0], types[1]]
	return float(SYNERGY_TABLE.get(key, 0.0))


# Sum of pairwise synergy across all available teammates (no sick leave, no
# onboarding). DevelopmentSim folds it as synergy_mult = 1.0 + sum * 0.1,
# clamped to [0.7, 1.3] to keep balance sane.
static func team_synergy_sum(team: Array[Employee]) -> float:
	var total: float = 0.0
	var available: Array[Employee] = []
	for emp in team:
		if emp.is_available() and not emp.is_on_sick_leave():
			available.append(emp)
	# All unique pairs (i < j).
	for i in available.size():
		for j in range(i + 1, available.size()):
			total += synergy_modifier(available[i], available[j])
	return total


# Weighted random psychotype from PSYCHOTYPE_POOL. Used by HiringManager when
# generating new candidates.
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


# Sum of skills across the available team for one stage. Unavailable members
# (sick leave, maternity) are excluded. In the focus model the contribution to
# a stage is sum × focus_factor.
static func team_skill_sum(team: Array[Employee], stage: String) -> float:
	var total: float = 0.0
	for emp in team:
		if not emp.is_available():
			continue
		total += emp.skill_for(stage)
	return total


# Total weekly payroll for the whole team.
static func weekly_payroll(team: Array[Employee]) -> float:
	var total: float = 0.0
	for emp in team:
		total += emp.salary_per_week
	return total


# "Most expensive first" — used to pick who leaves when payroll can't be paid.
# Deterministic: compares by salary_per_week, ties broken by lowest id for a
# stable order. Returns null on an empty team.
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
