class_name DevelopmentSim
extends RefCounted

# Атом 3 карты механик: «Симуляция разработки» (фокус-модель Фазы 1 рубежа 1).
# Вход: проект (с focus_weights), команда, время (тик TimeManager).
# Выход: одновременный прогресс по всем 4 стадиям + накопленное качество.
#
# Принцип фокус-модели: команда работает над проектом целиком; распределение
# усилий по стадиям задаётся фокусом игрока. Простоев нет: стадия с нулевым
# фокусом всё равно продвигается по MIN_FOCUS_FRACTION (см. константу).
#
# Формула (прозрачная — требование «прозрачности связей» из CLAUDE.md):
#   focus_share        = max(MIN_FOCUS_FRACTION, focus_weights[stage] * STAGES_COUNT)
#                        (при равных весах 0.25 для 4 стадий → focus_share = 1.0)
#   team_skill         = sum( emp.skill_for(stage) for emp in team )
#   effective          = team_skill * focus_share
#   tech_speed         = GameState.tech_level (блок 3 рубежа 1, кэп = эпоха)
#   unlock_q_mult      = произведение mult'ов разблокировок, бьющих по стадии
#   morale_mult        = средний morale_mult команды (рубеж 2 Фазы 1) — только на quality
#   progress_per_tick  = (BASE_RATE + effective * RATE_PER_SKILL) * tech_speed
#   quality_per_tick   = effective * QUALITY_PER_SKILL * stage_weight_genre
#                        * unlock_q_mult * morale_mult
#
# is_finished когда progress[stage] >= 1.0 на всех 4 стадиях.
# Время двигает TimeManager; GameState подписан на TimeManager.tick и зовёт сюда.

const STAGES: Array[String] = ["design", "code", "art", "sound"]
const STAGES_COUNT: int = 4

# Проход 3 / Этап 5 — экономика первой игры (2026-05-25).
# До правки: BASE_RATE=0.008 + RATE_PER_SKILL=0.010 → стартовый прогноз ~68 нед,
# cost ~105k при бюджете 50k → status=shortfall, первую игру не на что сделать.
# После: гаражный темп +50% / +30% по навыкам — стартовый прогноз ~48 нед,
# cost ~37k при тех же 50k → tight (впритык, но проходимо). См. также
# уменьшенные salary стартовой команды в team_manager.gd. Совокупно — гаражная
# студия 1977 года, а не корпоративная зарплата (B-вариант по брифу Антона).
const BASE_RATE: float = 0.012
const RATE_PER_SKILL: float = 0.013
const QUALITY_PER_SKILL: float = 9.0
const MIN_FOCUS_FRACTION: float = 0.2  # доля усилий на «забытую» фокусом стадию

# Era-aware development time multiplier (Pass 30 / Stream B).
# Reality: an Atari 1972 game shipped in weeks by a single dev; a PS5 AAA
# title takes years from a team. Without scaling, dev rate is constant
# across 54 in-game years and the player ships ~373 titles — grind, not
# a standout career arc.
# The multiplier divides effective rate, so the same team takes
# multiplier-times longer in later eras. Numbers come from PO proposal;
# balance_sweep verifies whether the typical run lands near ~50 releases.
const ERA_DEV_TIME_MULTIPLIER: Dictionary = {
	"era_dawn":   1.0,
	"era_8bit":   1.5,
	"era_16bit":  2.0,
	"era_cd":     3.5,
	"era_online": 5.0,
	"era_modern": 8.0,
	"era_future": 10.0,
}


# Lookup with safe default — unknown era_id falls back to 1.0 (dawn pace).
static func era_dev_multiplier(era_id: String) -> float:
	return float(ERA_DEV_TIME_MULTIPLIER.get(era_id, 1.0))


# Current era multiplier from EraManager — single source of truth for tick & forecast.
static func current_era_dev_multiplier() -> float:
	var era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	return era_dev_multiplier(era_id)


# Один тик симуляции для активного проекта.
# P14-A: интегрируется synergy_mult от психотипов команды.
#   synergy_mult = clamp(1.0 + team_synergy_sum * 0.1, 0.7, 1.3)
# Это минимальный impact — не ломает sweep, но делает подбор команды значимым.
# Также: сотрудники на больничном (is_on_sick_leave) пропускают вклад в тик
# (team_skill_sum уже учитывает is_available, burnout-absent тоже через absent check).
static func tick_project(project: Project, team: Array[Employee]) -> void:
	if project == null or project.is_released or project.is_finished():
		return
	var tech_speed: float = UpgradesManager.tech_speed_mult()
	var morale_mult: float = MoraleManager.team_morale_mult(team)
	# P14-A: синергетический множитель по психотипам команды.
	var synergy_sum: float = TeamManager.team_synergy_sum(team)
	var synergy_mult: float = clampf(1.0 + synergy_sum * 0.1, 0.7, 1.3)
	# Pass 30 / Stream B: era pace scaling — divides rate so later eras take longer.
	# Applied here ONCE at the bottom; tick_breakdown mirrors for UI transparency,
	# economy_forecast applies the same divisor in its own rate calculation.
	var era_mult: float = current_era_dev_multiplier()
	for stage in STAGES:
		var focus_share: float = _focus_share(project, stage)
		# P14-A: burnout absent — исключаем сотрудников на больничном из вклада.
		var team_skill: float = _team_skill_sum_no_absent(team, stage)
		var effective: float = team_skill * focus_share
		var stage_weight: float = _stage_weight_for_genre(project.genre_id, stage)
		var unlock_q_mult: float = UpgradesManager.unlock_quality_mult(stage)

		var rate: float = (BASE_RATE + effective * RATE_PER_SKILL) * tech_speed * synergy_mult / era_mult
		project.progress[stage] = min(1.0, float(project.progress.get(stage, 0.0)) + rate)
		project.quality[stage] = float(project.quality.get(stage, 0.0)) + effective * QUALITY_PER_SKILL * stage_weight * unlock_q_mult * morale_mult * synergy_mult


# Раскладка для UI/логов: видно, как фокус, команда, апгрейды и мораль формируют движение.
static func tick_breakdown(project: Project, team: Array[Employee]) -> Dictionary:
	var out: Dictionary = {}
	var tech_speed: float = UpgradesManager.tech_speed_mult()
	var morale_mult: float = MoraleManager.team_morale_mult(team)
	# Mirror tick_project's era divisor so breakdown displays real, era-scaled pace.
	var era_mult: float = current_era_dev_multiplier()
	for stage in STAGES:
		var focus_share: float = _focus_share(project, stage)
		var team_skill: float = TeamManager.team_skill_sum(team, stage)
		var effective: float = team_skill * focus_share
		var stage_weight: float = _stage_weight_for_genre(project.genre_id, stage)
		var unlock_q_mult: float = UpgradesManager.unlock_quality_mult(stage)
		out[stage] = {
			"focus_weight": float(project.focus_weights.get(stage, 0.25)),
			"focus_share": focus_share,
			"team_skill": team_skill,
			"effective": effective,
			"stage_weight_genre": stage_weight,
			"tech_speed_mult": tech_speed,
			"unlock_quality_mult": unlock_q_mult,
			"team_morale_mult": morale_mult,
			"era_dev_multiplier": era_mult,
			"rate_per_tick": (BASE_RATE + effective * RATE_PER_SKILL) * tech_speed / era_mult,
			"quality_per_tick": effective * QUALITY_PER_SKILL * stage_weight * unlock_q_mult * morale_mult,
		}
	return out


# P14-A: team_skill_sum с учётом burnout absent_until_week (помимо is_available).
# Сотрудник на больничном (is_on_sick_leave) не вносит вклад в тик.
# Burnout без больничного — вклад × 0.5 (через burnout_active).
static func _team_skill_sum_no_absent(team: Array[Employee], stage: String) -> float:
	var total: float = 0.0
	for emp in team:
		if not emp.is_available():
			continue
		if emp.is_on_sick_leave():
			continue
		var skill: float = emp.skill_for(stage)
		# P14-A: выгоревший сотрудник работает медленнее.
		# Проход 14+15 / балансовая калибровка: 0.5 → 0.7 (мягче). Sweep после Волны 1
		# показал, что комбинация burnout × synergy_clamp × media_mult ломает петлю
		# на 1-2 проекте. Penalty 0.5 в комбинации был слишком агрессивен.
		if emp.burnout_active:
			skill *= 0.7
		total += skill
	return total


static func _focus_share(project: Project, stage: String) -> float:
	var weight: float = float(project.focus_weights.get(stage, 1.0 / float(STAGES_COUNT)))
	return max(MIN_FOCUS_FRACTION, weight * float(STAGES_COUNT))


static func _stage_weight_for_genre(genre_id: String, stage: String) -> float:
	var genre: Dictionary = ContentLoader.get_genre(genre_id)
	if genre.is_empty():
		return 1.0
	var weights: Dictionary = genre.get("stage_weights", {})
	return float(weights.get(stage, 1.0))


# Проход 6 / Этап 2 (Внук) — глубина и прозрачность разработки.
# Возвращает «здоровье каждой стадии» по ходу разработки: насколько эта стадия
# тащит сильнее/слабее среднего. Игроку показывается как hot/cold подсветка
# на плакате + словесная подсказка в project_modal. Никаких сырых чисел в UI:
# health приводится к {"hot", "warm", "cold"} в UI-слое (см. studio_room
# _refresh_poster_stage_strip + phase_0_ui _refresh_project_factors).
#
# Формула: для каждой стадии берём quality_per_tick из tick_breakdown (это
# effective × QUALITY_PER_SKILL × stage_weight_genre × unlock_q_mult × morale_mult).
# Считаем среднее по 4 стадиям, относительный score = stage_q / avg_q.
#   >= 1.20 → "hot"   (тянет сильно, выше среднего на 20%+)
#   <= 0.80 → "cold"  (отстаёт, ниже среднего на 20%+)
#   иначе   → "warm"  (нормально, в группе)
# Если средняя стадия = 0 (нет команды/проекта) — все "warm".
# Возвращает {stage: {"label": String, "score": float, "quality_per_tick": float}}.
static func stage_health(project: Project, team: Array[Employee]) -> Dictionary:
	var out: Dictionary = {}
	if project == null or team.is_empty():
		for stage in STAGES:
			out[stage] = {"label": "warm", "score": 1.0, "quality_per_tick": 0.0}
		return out
	var breakdown: Dictionary = tick_breakdown(project, team)
	var quals: Dictionary = {}
	var sum_q: float = 0.0
	for stage in STAGES:
		var stage_data: Dictionary = breakdown.get(stage, {})
		var q: float = float(stage_data.get("quality_per_tick", 0.0))
		quals[stage] = q
		sum_q += q
	var avg_q: float = sum_q / float(STAGES_COUNT)
	for stage in STAGES:
		var q: float = float(quals.get(stage, 0.0))
		var score: float = 1.0
		var label: String = "warm"
		if avg_q > 0.001:
			score = q / avg_q
			if score >= 1.20:
				label = "hot"
			elif score <= 0.80:
				label = "cold"
			else:
				label = "warm"
		out[stage] = {"label": label, "score": score, "quality_per_tick": q}
	return out


# Сама «горячая» стадия — для подсветки рамкой на плакате.
# Возвращает stage_id с максимальным quality_per_tick. Если несколько равны — берём
# первую по порядку STAGES (стабильно, без миганий).
static func hottest_stage(project: Project, team: Array[Employee]) -> String:
	if project == null or team.is_empty():
		return ""
	var breakdown: Dictionary = tick_breakdown(project, team)
	var best_stage: String = ""
	var best_q: float = -1.0
	for stage in STAGES:
		var q: float = float(breakdown.get(stage, {}).get("quality_per_tick", 0.0))
		if q > best_q + 0.001:
			best_q = q
			best_stage = stage
	return best_stage


# Та же логика для самой «холодной» стадии — игрок видит «что подтянуть».
static func coldest_stage(project: Project, team: Array[Employee]) -> String:
	if project == null or team.is_empty():
		return ""
	var breakdown: Dictionary = tick_breakdown(project, team)
	var worst_stage: String = ""
	var worst_q: float = 1e30
	for stage in STAGES:
		var q: float = float(breakdown.get(stage, {}).get("quality_per_tick", 0.0))
		if q < worst_q - 0.001:
			worst_q = q
			worst_stage = stage
	return worst_stage
