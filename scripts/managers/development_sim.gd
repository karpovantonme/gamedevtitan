class_name DevelopmentSim
extends RefCounted

# Атом 3 карты механик: «Симуляция разработки».
# Вход: проект, команда, время (тики TimeManager).
# Выход: прогресс проекта по стадиям + накопленное качество стадий.
#
# Формула (прозрачная — требование «прозрачности связей» из CLAUDE.md):
#   contribution = sum(skill_for_stage)
#   progress_per_tick = BASE_RATE + contribution * RATE_PER_SKILL
#                       (минимум MIN_RATE, чтобы стадия не вставала намертво)
#   quality_per_tick  = contribution * QUALITY_PER_SKILL * stage_weight(genre)
# Когда progress[stage] >= 1.0 — стадия закрывается, current_stage_index++.
# Когда все 4 стадии закрыты — is_finished() = true → готов к релизу.

const BASE_RATE: float = 0.06
const MIN_RATE: float = 0.05
const RATE_PER_SKILL: float = 0.05
const QUALITY_PER_SKILL: float = 9.0


# Один тик симуляции для активного проекта.
static func tick_project(project: Project, team: Array[Employee]) -> void:
	if project == null or project.is_released or project.is_finished():
		return
	var stage: String = project.current_stage()
	if stage == "":
		return
	var contribution: float = TeamManager.skill_sum_for_stage(project, team, stage)
	var rate: float = max(MIN_RATE, BASE_RATE + contribution * RATE_PER_SKILL)
	project.progress[stage] = min(1.0, float(project.progress.get(stage, 0.0)) + rate)
	var stage_weight: float = _stage_weight_for_genre(project.genre_id, stage)
	project.quality[stage] = float(project.quality.get(stage, 0.0)) + contribution * QUALITY_PER_SKILL * stage_weight
	if project.progress[stage] >= 1.0:
		project.current_stage_index += 1


# Прогон симуляции до завершения проекта или до cap-а тиков (страховка от
# бесконечного цикла, если игрок никого не назначил и BASE_RATE мала).
# Возвращает количество прошедших тиков.
static func run_until_finished(project: Project, team: Array[Employee], tick_cap: int = 500) -> int:
	var ticks: int = 0
	while not project.is_finished() and ticks < tick_cap:
		tick_project(project, team)
		ticks += 1
	return ticks


static func _stage_weight_for_genre(genre_id: String, stage: String) -> float:
	var genre: Dictionary = ContentLoader.get_genre(genre_id)
	if genre.is_empty():
		return 1.0
	var weights: Dictionary = genre.get("stage_weights", {})
	return float(weights.get(stage, 1.0))
