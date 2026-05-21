class_name Employee
extends RefCounted

# Модель сотрудника. RefCounted — не Node (дисциплина узлов).
# В Фазе 0: минимум — id, имя, навыки по 4 стадиям, недельная ЗП.

var id: String
var employee_name: String
var skills: Dictionary = {}  # stage -> 0.0..1.0
var salary_per_week: float = 0.0


func _init(p_id: String, p_name: String, p_skills: Dictionary, p_salary: float) -> void:
	id = p_id
	employee_name = p_name
	skills = p_skills.duplicate()
	salary_per_week = p_salary


func skill_for(stage: String) -> float:
	return float(skills.get(stage, 0.0))
