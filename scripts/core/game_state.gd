extends Node

# GameState — состояние партии (autoload).
# Хранит деньги, команду, текущий проект, историю релизов.
# Логика создания/найма/симуляции живёт в менеджерах, не здесь.

signal money_changed(new_value: float)
signal project_started(project)
signal project_released(released_game)
signal team_changed()

const STARTING_MONEY: float = 50000.0

var studio_name: String = "Студия игрока"
var money: float = 0.0
var current_project: Project = null
var team: Array[Employee] = []
var released_games: Array[ReleasedGame] = []


func _ready() -> void:
	reset()


func reset() -> void:
	studio_name = "Студия игрока"
	money = STARTING_MONEY
	current_project = null
	team.clear()
	released_games.clear()
	money_changed.emit(money)
	team_changed.emit()


func add_money(amount: float) -> void:
	money += amount
	money_changed.emit(money)


func spend_money(amount: float) -> bool:
	if amount > money:
		return false
	money -= amount
	money_changed.emit(money)
	return true


func add_employee(employee: Employee) -> void:
	team.append(employee)
	team_changed.emit()


func find_employee(id: String) -> Employee:
	for e in team:
		if e.id == id:
			return e
	return null


func set_current_project(project: Project) -> void:
	current_project = project
	if project != null:
		project_started.emit(project)


func record_release(released_game: ReleasedGame) -> void:
	released_games.append(released_game)
	project_released.emit(released_game)


func has_active_project() -> bool:
	return current_project != null and not current_project.is_released
