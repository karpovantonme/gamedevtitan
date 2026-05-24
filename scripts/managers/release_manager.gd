class_name ReleaseManager
extends RefCounted

# Атом 4 карты механик: «Релиз».
# Вход: готовая игра, выбор платформы (уже сделан в Project), тайминг (Фаза 1+).
# Выход: запись ReleasedGame с рейтингом и доходом; событие GameState.project_released.
#
# В фокус-модели Фазы 1 рубеж 1: payroll уже списан еженедельно в GameState,
# поэтому доход релиза = gross revenue от SalesManager (без вычетов).
# Рубеж 2: успех/провал релиза бьёт по морали и отношениям команды
# (карта механик: «Мораль. Входы: ... успех/провал»).

const SUCCESS_RATING_THRESHOLD: int = 70
const FAILURE_RATING_THRESHOLD: int = 40
const SUCCESS_MORALE_BOOST: float = 5.0
const FAILURE_MORALE_PENALTY: float = 5.0
const SUCCESS_RELATIONSHIP_BOOST: float = 5.0
const FAILURE_RELATIONSHIP_PENALTY: float = 5.0


static func can_release(project: Project) -> bool:
	if project == null:
		return false
	if project.is_released:
		return false
	return project.is_finished()


static func release(project: Project) -> ReleasedGame:
	if not can_release(project):
		push_error("ReleaseManager.release: project не готов к релизу")
		return null
	var rating: int = PressRating.score(project)
	var was_bubble: bool = HypeManager.evaluate_bubble(rating)
	var revenue: float = SalesManager.compute_revenue(project, rating)
	var week: int = TimeManager.current_week
	project.is_released = true
	project.week_released = week
	var released := ReleasedGame.new(
		project.title,
		project.genre_id,
		project.theme_id,
		project.console_id,
		rating,
		revenue,
		week,
	)
	# P10-E1: единый источник истины для «проданных копий». Формула совпадает с
	# той, что показывает release_modal на экране ПРОДАНО (audience * rating_factor * hype_mult).
	# Tooltip миниатюры и release modal теперь читают одно и то же число.
	var sales_dict: Dictionary = SalesManager.breakdown(project, rating)
	var audience: float = float(sales_dict.get("audience", 0.0))
	var rating_factor: float = float(sales_dict.get("rating_factor", 0.0))
	var hype_mult: float = float(sales_dict.get("hype_mult", 1.0))
	released.sales_units = max(0, int(roundf(audience * rating_factor * hype_mult)))
	GameState.record_release(released)
	GameState.add_money(revenue)
	# Привязываем релиз к франшизе (рубеж 4): новый IP → создаём, сиквел → добавляем.
	var released_index: int = GameState.released_games.size() - 1
	if project.is_sequel():
		FranchiseManager.add_release(project.parent_franchise_id, released_index)
	else:
		FranchiseManager.create_for_release(released_index)
	_apply_human_layer_effects(rating)
	_apply_reception_effects(project, rating, was_bubble)
	# Эндгейм (рубеж 6): prestige за качественные релизы, проверка целей.
	EndgameManager.on_release(released_index)
	# Текущий проект «закрывается» — игрок может начать новый.
	GameState.current_project = null
	return released


# Эффекты релиза на слой репутации и приёма (рубеж 3):
#  - репутация — по дельтам для рейтинга, плюс штраф за пузырь;
#  - фанбаза — рост при успехе, потеря при провале и пузыре;
#  - критики — эхо в mood (для жанра-фаворита критика);
#  - хайп — сбрасывается в 0 после релиза.
static func _apply_reception_effects(project: Project, rating: int, was_bubble: bool) -> void:
	ReputationManager.apply_release_effect(rating, was_bubble)
	FanbaseManager.apply_release_effect(project, rating, was_bubble)
	CriticsManager.apply_release_echo(project, rating)
	if was_bubble:
		GameState.event_log.append({
			"week": TimeManager.current_week,
			"type": "hype_bubble",
			"project_title": project.title,
			"hype_at_release": GameState.hype,
			"actual_rating": rating,
			"reason": "хайп %.0f обогнал рейтинг %d более чем на %d" % [GameState.hype, rating, HypeManager.BUBBLE_DELTA],
		})
		MoralityTracker.record(MoralityTracker.WEIGHT_HYPE_BUBBLE, "хайп-пузырь: %s" % project.title)
	HypeManager.reset_after_release()


# Эффект релиза на слой людей (рубеж 2):
# успех (rating >= 70) — мораль и отношения растут; провал (≤ 40) — падают.
# В диапазоне 41-69 ничего не делаем — нейтральный итог.
static func _apply_human_layer_effects(rating: int) -> void:
	if rating >= SUCCESS_RATING_THRESHOLD:
		_apply_team_delta(SUCCESS_MORALE_BOOST, SUCCESS_RELATIONSHIP_BOOST, "успешный релиз")
	elif rating <= FAILURE_RATING_THRESHOLD:
		_apply_team_delta(-FAILURE_MORALE_PENALTY, -FAILURE_RELATIONSHIP_PENALTY, "провал релиза")


static func _apply_team_delta(morale_delta: float, relationship_delta: float, reason: String) -> void:
	for emp in GameState.team:
		MoraleManager.apply_change(emp, morale_delta, reason)
	for i in GameState.team.size():
		for j in range(i + 1, GameState.team.size()):
			RelationshipsManager.apply_change(GameState.team[i].id, GameState.team[j].id, relationship_delta, reason)
