extends Node

# GameState — состояние партии (autoload).
# Хранит деньги, команду, текущий проект, историю релизов.
# В фокус-модели (рубеж 1 Фазы 1) GameState — координатор тика:
# подписан на TimeManager.tick, каждую неделю списывает payroll и двигает
# симуляцию активного проекта через DevelopmentSim.

signal money_changed(new_value: float)
signal project_started(project)
signal project_progressed(project)
signal project_released(released_game)
signal team_changed()
signal payroll_charged(amount: float, week: int)
signal tech_level_changed(new_level: float)
signal unlock_acquired(unlock_id: String)

const STARTING_MONEY: float = 50000.0
const STARTING_TECH_LEVEL: float = 1.0

var studio_name: String = "Студия игрока"
var money: float = 0.0
var current_project: Project = null
var team: Array[Employee] = []
var released_games: Array[ReleasedGame] = []
var tech_level: float = STARTING_TECH_LEVEL
var unlocks: Dictionary = {}  # unlock_id -> bool


func _ready() -> void:
	reset()
	# Подписку на TimeManager.tick можно ставить здесь сразу: signal — поле
	# класса, оно существует с момента инстанцирования autoload-а. Порядок
	# вызовов _ready между autoload-ами для этого неважен.
	TimeManager.tick.connect(_on_week_tick)


func reset() -> void:
	studio_name = "Студия игрока"
	money = STARTING_MONEY
	current_project = null
	team.clear()
	released_games.clear()
	tech_level = STARTING_TECH_LEVEL
	unlocks.clear()
	money_changed.emit(money)
	team_changed.emit()
	tech_level_changed.emit(tech_level)


func add_money(amount: float) -> void:
	money += amount
	money_changed.emit(money)


func spend_money(amount: float) -> void:
	# Банкротства пока нет — деньги могут уходить в минус. Когда добавим
	# банкротство (следующие рубежи), здесь появится проверка и решение
	# (отказ + сигнал, или фолбэк). Возвращаемого значения нет — нечего
	# проверять; вызовы списывают деньги безусловно.
	money -= amount
	money_changed.emit(money)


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


# --- координация тика ---

func _on_week_tick(week: int) -> void:
	_charge_payroll(week)
	if has_active_project() and not current_project.is_finished():
		DevelopmentSim.tick_project(current_project, team)
		project_progressed.emit(current_project)


func _charge_payroll(week: int) -> void:
	var payroll: float = TeamManager.weekly_payroll(team)
	if payroll <= 0.0:
		return
	spend_money(payroll)
	payroll_charged.emit(payroll, week)
