class_name Project
extends RefCounted

# Модель проекта (атом 1 карты механик).
# RefCounted — не Node: модели не плодят узлы (дисциплина узлов из CLAUDE.md).

const STAGES: Array[String] = ["design", "code", "art", "sound"]

var title: String
var genre_id: String
var theme_id: String
var console_id: String

var current_stage_index: int = 0
var progress: Dictionary = {}      # stage -> 0.0..1.0
var quality: Dictionary = {}       # stage -> накопленное качество стадии (≈0..100)
var assignment: Dictionary = {}    # stage -> Array[String] (employee ids)

var is_released: bool = false
var week_started: int = 0
var week_released: int = 0


func _init(p_title: String, p_genre: String, p_theme: String, p_console: String, p_week_started: int = 0) -> void:
	title = p_title
	genre_id = p_genre
	theme_id = p_theme
	console_id = p_console
	week_started = p_week_started
	for stage in STAGES:
		progress[stage] = 0.0
		quality[stage] = 0.0
		assignment[stage] = []


func current_stage() -> String:
	if current_stage_index < 0 or current_stage_index >= STAGES.size():
		return ""
	return STAGES[current_stage_index]


func is_finished() -> bool:
	return current_stage_index >= STAGES.size()


func overall_quality() -> float:
	var sum: float = 0.0
	for stage in STAGES:
		sum += float(quality.get(stage, 0.0))
	return sum / float(STAGES.size())
