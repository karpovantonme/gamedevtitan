class_name HiringManager
extends RefCounted

# Hiring. Spends studio money to add an employee to GameState.team. Cost is a
# signing bonus of HIRE_COST_WEEKS × weekly salary. The candidate pool is fixed
# (procedural generation is a later phase) so headless runs stay reproducible.
#
# Each candidate carries an era_id that gates availability — the roster grows
# with the studio as new eras unlock (10 from dawn, 11 in 8bit, ... 18 in
# modern). Skills/salary follow existing role templates: designer 0.70 design /
# 950 salary, coder 0.75 code / 1000 salary, sound 0.80 sound / 850 salary.

const HIRE_COST_WEEKS: int = 4
# Onboarding: a new hire spends 2 weeks getting up to speed (payroll still
# accrues). Makes "hire now vs wait until shipping" a real tradeoff.
const ONBOARDING_WEEKS: int = 2

# Era progression — kept local so the filter below doesn't need to import
# anything that isn't already required.
const ERA_ORDER: Array = [
	"era_dawn",
	"era_8bit",
	"era_16bit",
	"era_cd",
	"era_online",
	"era_modern",
	"era_future",
]

const CANDIDATES_POOL: Array = [
	# Juniors — cheap and weak. The safety net for an early-game studio with no cash.
	{
		"id": "hire_junior_a",
		"name": "Поля Сантьяго (джуниор)",
		"canon_id": "polya",
		"era_id": "era_dawn",
		"skills": {"design": 0.30, "code": 0.30, "art": 0.30, "sound": 0.30},
		"salary": 500.0,
	},
	{
		"id": "hire_junior_b",
		"name": "Ким Свифт (джуниор)",
		"canon_id": "kim",
		"era_id": "era_dawn",
		"skills": {"design": 0.25, "code": 0.40, "art": 0.30, "sound": 0.25},
		"salary": 520.0,
	},
	# Specialists — strong in one stage.
	{
		"id": "hire_designer_a",
		"name": "Марк Райт (дизайнер)",
		"canon_id": "mark",
		"era_id": "era_dawn",
		"skills": {"design": 0.70, "code": 0.30, "art": 0.40, "sound": 0.20},
		"salary": 950.0,
	},
	{
		"id": "hire_coder_a",
		"name": "Глеб Ньюэлл (программист)",
		"canon_id": "gleb",
		"era_id": "era_dawn",
		"skills": {"design": 0.30, "code": 0.75, "art": 0.20, "sound": 0.30},
		"salary": 1000.0,
	},
	{
		"id": "hire_artist_a",
		"name": "Нина Кодама (художница)",
		"canon_id": "nina",
		"era_id": "era_dawn",
		"skills": {"design": 0.40, "code": 0.20, "art": 0.75, "sound": 0.45},
		"salary": 900.0,
	},
	{
		"id": "hire_sound_a",
		"name": "Дина Шимомура (звукорежиссёр)",
		"canon_id": "dina",
		"era_id": "era_dawn",
		"skills": {"design": 0.30, "code": 0.30, "art": 0.45, "sound": 0.80},
		"salary": 850.0,
	},
	# Generalist — solid all-rounder.
	{
		"id": "hire_generalist_a",
		"name": "Рекс Ромеро (универсал)",
		"canon_id": "rex",
		"era_id": "era_dawn",
		"skills": {"design": 0.50, "code": 0.50, "art": 0.50, "sound": 0.50},
		"salary": 1100.0,
	},
	# Seniors — expensive but elite at their stage. Reachable once the studio matures.
	{
		"id": "hire_senior_design",
		"name": "Аня Хённиг (ведущий дизайнер)",
		"canon_id": "anya",
		"era_id": "era_dawn",
		"skills": {"design": 0.90, "code": 0.40, "art": 0.50, "sound": 0.30},
		"salary": 1800.0,
	},
	{
		"id": "hire_senior_code",
		"name": "Феликс Молинё (тимлид-программист)",
		"canon_id": "felix",
		"era_id": "era_dawn",
		"skills": {"design": 0.40, "code": 0.90, "art": 0.30, "sound": 0.40},
		"salary": 1900.0,
	},
	# Canon legends. Each appears in their own era and stays after — the roster
	# grows with the studio. Skills/salary mirror the role templates above so
	# sweep balance stays identical (names + pool size change, not numbers).
	{
		"id": "hire_designer_alisa",
		"name": "Алиса Уильямс (дизайнер)",
		"canon_id": "alisa",
		"era_id": "era_dawn",
		"skills": {"design": 0.70, "code": 0.30, "art": 0.40, "sound": 0.20},
		"salary": 950.0,
	},
	{
		"id": "hire_coder_oleg",
		"name": "Олег Ивата (программист)",
		"canon_id": "oleg",
		"era_id": "era_8bit",
		"skills": {"design": 0.30, "code": 0.75, "art": 0.20, "sound": 0.30},
		"salary": 1000.0,
	},
	{
		"id": "hire_designer_borya",
		"name": "Боря Мейер (дизайнер)",
		"canon_id": "borya",
		"era_id": "era_16bit",
		"skills": {"design": 0.70, "code": 0.30, "art": 0.40, "sound": 0.20},
		"salary": 950.0,
	},
	{
		"id": "hire_coder_vera",
		"name": "Вера Бунтен (программист)",
		"canon_id": "vera",
		"era_id": "era_16bit",
		"skills": {"design": 0.30, "code": 0.75, "art": 0.20, "sound": 0.30},
		"salary": 1000.0,
	},
	{
		"id": "hire_designer_archimag",
		"name": "Архимаг Гэрриот (дизайнер)",
		"canon_id": "archimag",
		"era_id": "era_cd",
		"skills": {"design": 0.70, "code": 0.30, "art": 0.40, "sound": 0.20},
		"salary": 950.0,
	},
	{
		"id": "hire_designer_dima",
		"name": "Дима Кодзи (дизайнер)",
		"canon_id": "dima",
		"era_id": "era_cd",
		"skills": {"design": 0.70, "code": 0.30, "art": 0.40, "sound": 0.20},
		"salary": 950.0,
	},
	{
		"id": "hire_sound_yuji",
		"name": "Юдзи Уэмацу (звукорежиссёр)",
		"canon_id": "yuji",
		"era_id": "era_cd",
		"skills": {"design": 0.30, "code": 0.30, "art": 0.45, "sound": 0.80},
		"salary": 850.0,
	},
	{
		"id": "hire_designer_lena",
		"name": "Лена Реймон (дизайнер)",
		"canon_id": "lena",
		"era_id": "era_online",
		"skills": {"design": 0.70, "code": 0.30, "art": 0.40, "sound": 0.20},
		"salary": 950.0,
	},
	{
		"id": "hire_coder_zara",
		"name": "Зара Лаки (программист)",
		"canon_id": "zara",
		"era_id": "era_modern",
		"skills": {"design": 0.30, "code": 0.75, "art": 0.20, "sound": 0.30},
		"salary": 1000.0,
	},
]


# Returns candidates available in the current era — a hire's era_id is the
# *earliest* era they can be hired in; they remain on the roster after.
# era_dawn: 10 (9 starters + alisa); era_8bit: 11 (+oleg); era_16bit: 13
# (+borya, vera); era_cd: 16 (+archimag, dima, yuji); era_online: 17 (+lena);
# era_modern: 18 (+zara); era_future: 18.
static func candidates() -> Array:
	var current_era: String = String(EraManager.current_era().get("id", ""))
	var cur_idx: int = ERA_ORDER.find(current_era)
	if cur_idx < 0:
		cur_idx = 0
	var out: Array = []
	for c in CANDIDATES_POOL:
		var c_era: String = String(c.get("era_id", "era_dawn"))
		var c_idx: int = ERA_ORDER.find(c_era)
		if c_idx < 0:
			c_idx = 0
		if cur_idx >= c_idx:
			out.append(c)
	return out


static func hire_cost(candidate: Dictionary) -> float:
	var base_cost: float = float(candidate.get("salary", 0.0)) * float(HIRE_COST_WEEKS)
	# Reputation discount: rep<=50 gives no discount, rep=100 gives 20% off.
	# Linear gradient: rep=50 -> ×1.0, rep=75 -> ×0.90, rep=100 -> ×0.80.
	var rep: float = float(GameState.reputation)
	var discount_factor: float = clampf((rep - 50.0) / 100.0, 0.0, 0.5)
	var final_cost: float = base_cost * (1.0 - discount_factor * 0.4)
	return final_cost


static func is_already_hired(candidate_id: String) -> bool:
	return GameState.find_employee(candidate_id) != null


static func can_hire(candidate: Dictionary) -> bool:
	if candidate.is_empty():
		return false
	var id_value: String = String(candidate.get("id", ""))
	if id_value == "" or is_already_hired(id_value):
		return false
	return GameState.money >= hire_cost(candidate)


static func hire(candidate_id: String) -> Employee:
	var candidate: Dictionary = _find_candidate(candidate_id)
	if candidate.is_empty():
		push_warning("HiringManager.hire: candidate '%s' не найден" % candidate_id)
		return null
	if not can_hire(candidate):
		return null
	GameState.spend_money(hire_cost(candidate))
	var employee := Employee.new(
		String(candidate.get("id", "")),
		String(candidate.get("name", "Без имени")),
		candidate.get("skills", {}) as Dictionary,
		float(candidate.get("salary", 0.0)),
	)
	# Canon roster pointer (polya, mark, gleb, …) — empty when candidate has no entry.
	employee.canon_id = String(candidate.get("canon_id", ""))
	# Onboarding window — first ONBOARDING_WEEKS weeks no contribution to the project.
	employee.unavailable_until_week = TimeManager.current_week + ONBOARDING_WEEKS
	# Random psychotype on hire via the weighted pool; uses events_rng so headless
	# and sweep stay deterministic.
	employee.psychotype = TeamManager.random_psychotype(GameState.events_rng)
	# Stamp the era this hire belongs to. AgeOverlay derives tenure from this
	# field — eras survived between hire and "now" drive the aging stage.
	# Fallback to era_dawn if EraManager can't resolve (should not happen in
	# real play, but keeps headless and broken-content paths safe).
	var era_id: String = String(EraManager.current_era().get("id", ""))
	if era_id.is_empty():
		era_id = "era_dawn"
	employee.hired_era_id = era_id
	GameState.add_employee(employee)
	# Narrator voice reacts when the player hires during the finale. react()
	# self-gates by layer/cooldown, regular play is unaffected. Narrator is an
	# autoload but headless tests with a pruned tree may not have it — guard via
	# node lookup.
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null and tree.root.has_node("/root/Narrator"):
		(tree.root.get_node("/root/Narrator") as Node).call("react", "hire_in_finale")
	return employee


static func _find_candidate(candidate_id: String) -> Dictionary:
	for c in CANDIDATES_POOL:
		if String(c.get("id", "")) == candidate_id:
			return c
	return {}
