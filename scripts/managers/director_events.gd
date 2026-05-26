class_name DirectorEvents
extends RefCounted

# Палитра дирижёрских событий (рубеж 5 Фазы 1).
# 3 кризиса (для коастящих) + 3 шанса (для тонущих). Эффекты масштабируются
# через escalation_multiplier — late-game ставки выше.
#
# Все события приходят через тот же GameState.pending_events механизм,
# что и жизненные (рубеж 2) и ретро-бум (рубеж 4). Игрок не отличает их
# от «органичных» — F-решение PO о невидимом дирижёре.

# --- Кризисы ---
const MARKET_DOWNTURN_AUDIENCE_FACTOR: float = 0.7
const MARKET_DOWNTURN_DURATION_WEEKS: int = 26
const MARKET_DOWNTURN_INVEST_COST: float = 10000.0

const LAWSUIT_SETTLE_COST: float = 12000.0
const LAWSUIT_FIGHT_COST: float = 30000.0
const LAWSUIT_SETTLE_REPUTATION: float = -5.0

const TALENT_POACH_RETAIN_COST: float = 20000.0
const TALENT_POACH_RETAIN_MORALE: float = 30.0

# --- Шансы ---
const ANGEL_BIG_MONEY: float = 75000.0
const ANGEL_BIG_REPUTATION_PENALTY: float = -5.0
const ANGEL_SMALL_LOAN: float = 30000.0

const HYPE_WAVE_BOOST: float = 25.0
const HYPE_WAVE_REPUTATION_FALLBACK: float = 15.0

const EXPO_COST: float = 5000.0
const EXPO_HYPE_BOOST: float = 15.0

const DECISION_DEADLINE_WEEKS: int = 4


# Множитель эффектов от escalation на момент спавна. Сохраняется в ev["escalation"]
# и используется в apply — игрок видит на кнопке то же число, что списывается
# при выборе (исправление из ревью рубежа 5).
static func _escalation_mult(escalation: int) -> float:
	return 1.0 + float(escalation) * 0.5


# Спавн события заданного типа. Эффекты числами уже учитывают escalation.
static func spawn(event_type: String, escalation: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ 0xD17EC7 ^ TimeManager.current_week
	var ev: Dictionary
	match event_type:
		"market_downturn": ev = _spawn_market_downturn(escalation)
		"lawsuit": ev = _spawn_lawsuit(escalation)
		"talent_poach": ev = _spawn_talent_poach(escalation)
		"angel_investor": ev = _spawn_angel_investor(escalation)
		"genre_hype_wave": ev = _spawn_genre_hype_wave(rng, escalation)
		"expo_opportunity": ev = _spawn_expo_opportunity(escalation)
		_:
			return
	if ev.is_empty():
		return
	GameState._events_counter += 1
	ev["id"] = GameState._events_counter
	ev["director"] = true  # маркер «дирижёрское» для логов/AI/тестов
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": event_type,
		"director": true,
		"summary": ev.get("summary", ""),
	})
	GameState.life_event_pending.emit(ev)


# Диспатч в EventsManager._apply_choice — конкретные case для дирижёра.
static func apply_choice(ev: Dictionary, choice_key: String) -> void:
	match String(ev.get("type", "")):
		"market_downturn": _apply_market_downturn(ev, choice_key)
		"lawsuit": _apply_lawsuit(ev, choice_key)
		"talent_poach": _apply_talent_poach(ev, choice_key)
		"angel_investor": _apply_angel_investor(ev, choice_key)
		"genre_hype_wave": _apply_genre_hype_wave(ev, choice_key)
		"expo_opportunity": _apply_expo_opportunity(ev, choice_key)


# --- P10-S2 — события «наполненной середины» (in-project dev events) ---
# Идея: GameDevTycoon-like развилки во время разработки. Спавнятся, только пока
# идёт активный проект и progress попадает в applicable_when. Эффекты применяются
# к Project.quality (стадия), GameState.money / hype / reputation / morale.
# Режиссёр темпа: каждые 4-6 недель если идёт проект (cooldown через
# GameState.last_dev_event_week). Cap: максимум 3 на средний проект (~24 нед).

const DEV_EVENT_MIN_GAP_IN_PROJECT: int = 4
const DEV_EVENT_MAX_GAP_IN_PROJECT: int = 6
const DEV_EVENT_BASE_RATE: float = 0.55   # на тике после MIN_GAP — шанс впрыска
const DEV_EVENT_CAP_PER_PROJECT: int = 3  # больше 3 dev-event'ов на один проект — нет
const DEV_EVENT_DEADLINE_WEEKS: int = 3   # игроку — 3 недели на решение (короче чем дирижёрское)


# Главный вход для GameState._on_week_tick. Решает: пора ли впрыснуть dev-event
# в активный проект. Не делает ничего если проекта нет или режиссёр уже
# впрыснул что-то этим тиком (PENDING-cap, project_cap, cooldown).
static func maybe_spawn_dev_event() -> void:
	if not GameState.has_active_project():
		return
	if GameState.current_project.is_finished():
		return
	# Не дублируем — пока есть pending dev-event, новый не спавним. Игрок должен
	# увидеть последствия предыдущего решения, иначе модал-спам.
	for ev in GameState.pending_events:
		if bool(ev.get("dev_event", false)):
			return
	# Cap на проект: не больше DEV_EVENT_CAP_PER_PROJECT.
	if GameState.dev_events_spawned_for_project >= DEV_EVENT_CAP_PER_PROJECT:
		return
	# Cooldown от последнего dev-event.
	var weeks_since: int = TimeManager.current_week - GameState.last_dev_event_week
	if weeks_since < DEV_EVENT_MIN_GAP_IN_PROJECT:
		return
	# После MIN_GAP — бросок по base_rate. На MAX_GAP — гарантированный впрыск
	# (rate возрастает до 1.0 линейно).
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ 0xDEFE17 ^ TimeManager.current_week
	var t: float = clampf(
		float(weeks_since - DEV_EVENT_MIN_GAP_IN_PROJECT) / float(maxi(1, DEV_EVENT_MAX_GAP_IN_PROJECT - DEV_EVENT_MIN_GAP_IN_PROJECT)),
		0.0, 1.0,
	)
	var threshold: float = lerpf(DEV_EVENT_BASE_RATE, 1.0, t)
	if rng.randf() >= threshold:
		return
	# Выбираем применимый тип события (фильтр applicable_when по progress).
	var event_type: String = _pick_applicable_dev_event(rng)
	if event_type == "":
		return
	# Спавним.
	_spawn_dev_event(event_type, rng)
	GameState.last_dev_event_week = TimeManager.current_week
	GameState.dev_events_spawned_for_project += 1


# Применение dev-event choice (диспатч из EventsManager._apply_choice).
static func apply_dev_choice(ev: Dictionary, choice_key: String) -> void:
	var options: Array = ev.get("options", [])
	var picked: Dictionary = {}
	for opt in options:
		if String(opt.get("key", "")) == choice_key:
			picked = opt
			break
	if picked.is_empty():
		# Fallback — берём default-вариант. Если не нашёлся — ничего не делаем.
		var default_key: String = String(ev.get("default", ""))
		if default_key != "" and default_key != choice_key:
			for opt in options:
				if String(opt.get("key", "")) == default_key:
					picked = opt
					break
		if picked.is_empty():
			return
	var effects: Dictionary = picked.get("effects", {})
	if effects.is_empty():
		return
	_apply_dev_effects(effects, ev)


# --- внутренние: спавн dev-event ---

static func _pick_applicable_dev_event(rng: RandomNumberGenerator) -> String:
	var all_types: Array = ContentLoader.dev_event_types()
	if all_types.is_empty():
		return ""
	var project: Project = GameState.current_project
	var progress_avg: float = _project_progress_avg(project)
	var candidates: Array = []
	for t in all_types:
		var spec: Dictionary = ContentLoader.get_dev_event(String(t))
		if spec.is_empty():
			continue
		if not _is_dev_event_applicable(spec, progress_avg):
			continue
		candidates.append(String(t))
	if candidates.is_empty():
		return ""
	return String(candidates[rng.randi() % candidates.size()])


static func _is_dev_event_applicable(spec: Dictionary, progress_avg: float) -> bool:
	# applicable_when — строка "project_min_progress:X project_max_progress:Y".
	var rule: String = String(spec.get("applicable_when", ""))
	if rule == "":
		return true
	var min_p: float = 0.0
	var max_p: float = 1.0
	for token in rule.split(" "):
		var t: String = String(token)
		if t.begins_with("project_min_progress:"):
			min_p = float(t.substr("project_min_progress:".length()))
		elif t.begins_with("project_max_progress:"):
			max_p = float(t.substr("project_max_progress:".length()))
	return progress_avg >= min_p and progress_avg <= max_p


static func _project_progress_avg(project: Project) -> float:
	if project == null:
		return 0.0
	var sum: float = 0.0
	for stage in Project.STAGES:
		sum += float(project.progress.get(stage, 0.0))
	return sum / float(Project.STAGES.size())


static func _spawn_dev_event(event_type: String, rng: RandomNumberGenerator) -> void:
	var spec: Dictionary = ContentLoader.get_dev_event(event_type)
	if spec.is_empty():
		return
	var variations: Array = spec.get("variations", [])
	if variations.is_empty():
		return
	var picked: Dictionary = variations[rng.randi() % variations.size()]
	# Подстановка плейсхолдеров.
	var project: Project = GameState.current_project
	var project_title: String = project.title if project != null else ""
	var employee_name: String = _pick_employee_for_event(rng)
	var genre_name: String = ""
	if project != null:
		genre_name = String(ContentLoader.get_genre(project.genre_id).get("name", project.genre_id))
	var n_bugs: int = rng.randi_range(3, 9)
	var summary: String = String(picked.get("summary", ""))
	summary = _substitute_placeholders(summary, project_title, employee_name, genre_name, n_bugs)
	var options_out: Array = []
	for opt in picked.get("options", []):
		var key: String = String(opt.get("key", ""))
		var label: String = String(opt.get("label_pattern", opt.get("label", key)))
		var opt_summary: String = String(opt.get("summary", ""))
		label = _substitute_placeholders(label, project_title, employee_name, genre_name, n_bugs)
		opt_summary = _substitute_placeholders(opt_summary, project_title, employee_name, genre_name, n_bugs)
		options_out.append({
			"key": key,
			"label": label,
			"summary": opt_summary,
			"effects": opt.get("effects", {}),
		})
	# Default — последний вариант (обычно «не делать»).
	var default_key: String = ""
	if not options_out.is_empty():
		default_key = String(options_out[options_out.size() - 1].get("key", ""))
	var ev: Dictionary = {
		"type": event_type,
		"dev_event": true,
		"project_title": project_title,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DEV_EVENT_DEADLINE_WEEKS,
		"summary": summary,
		"options": options_out,
		"default": default_key,
	}
	GameState._events_counter += 1
	ev["id"] = GameState._events_counter
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": event_type,
		"dev_event": true,
		"summary": summary,
	})
	GameState.life_event_pending.emit(ev)


static func _pick_employee_for_event(rng: RandomNumberGenerator) -> String:
	# Выбираем случайного доступного сотрудника. Не критично — это
	# nominally плейсхолдер; если команда пуста, возвращаем «команда».
	var available: Array = []
	for emp in GameState.team:
		if emp.is_available():
			available.append(emp)
	if available.is_empty():
		return "команда"
	var e: Employee = available[rng.randi() % available.size()]
	return e.employee_name


static func _substitute_placeholders(text: String, project_title: String, employee_name: String, genre_name: String, n_bugs: int) -> String:
	var out: String = text
	out = out.replace("{project}", project_title)
	out = out.replace("{employee}", employee_name)
	out = out.replace("{genre}", genre_name)
	out = out.replace("{n_bugs}", str(n_bugs))
	return out


# --- внутренние: применение effects к Project / GameState ---

static func _apply_dev_effects(effects: Dictionary, ev: Dictionary) -> void:
	# weeks_delay — отброс прогресса по всем стадиям на эквивалент N недель.
	# По текущему DevSim ~ 0.02-0.04 progress/нед на стадию. Берём 0.025/нед
	# равномерно: 1 неделя = -0.025 от прогресса каждой стадии (стадия не уходит
	# в отрицательное). Это «команда отвлеклась на рефакторинг/полировку».
	var weeks_delay: int = int(effects.get("weeks_delay", 0))
	if weeks_delay > 0 and GameState.has_active_project():
		var project: Project = GameState.current_project
		var per_stage_loss: float = 0.025 * float(weeks_delay)
		for stage in Project.STAGES:
			var p: float = float(project.progress.get(stage, 0.0))
			project.progress[stage] = max(0.0, p - per_stage_loss)
	# quality_delta — модификатор накопленного качества стадии.
	var q_delta: Dictionary = effects.get("quality_delta", {})
	if not q_delta.is_empty() and GameState.has_active_project():
		var project2: Project = GameState.current_project
		for stage in Project.STAGES:
			if q_delta.has(stage):
				var d: float = float(q_delta[stage])
				project2.quality[stage] = max(0.0, float(project2.quality.get(stage, 0.0)) + d)
	# progress_delta — прямой сдвиг прогресса (редко используется, на случай).
	var p_delta: Dictionary = effects.get("progress_delta", {})
	if not p_delta.is_empty() and GameState.has_active_project():
		var project3: Project = GameState.current_project
		for stage in Project.STAGES:
			if p_delta.has(stage):
				var d2: float = float(p_delta[stage])
				project3.progress[stage] = clampf(float(project3.progress.get(stage, 0.0)) + d2, 0.0, 1.0)
	# money — добавляет (бонус) или списывает (cost).
	if effects.has("money"):
		var m: float = float(effects["money"])
		if m >= 0.0:
			GameState.add_money(m)
		else:
			GameState.spend_money(-m)
	# morale_team — изменение морали всех доступных сотрудников.
	if effects.has("morale_team"):
		var dm: float = float(effects["morale_team"])
		var reason: String = "dev-event: %s" % String(ev.get("type", ""))
		for emp in GameState.team:
			if emp.is_available():
				MoraleManager.apply_change(emp, dm, reason)
	# hype — относительный сдвиг (через apply_franchise_bonus как «общий + к хайпу»).
	if effects.has("hype"):
		var dh: float = float(effects["hype"])
		if dh > 0.0:
			HypeManager.apply_franchise_bonus(dh, "dev-event hype", 0.0)
	# reputation — прямой сдвиг.
	if effects.has("reputation"):
		var dr: float = float(effects["reputation"])
		ReputationManager.apply_change(dr, "dev-event: %s" % String(ev.get("type", "")))


# --- спавны (создание Dictionary события) ---

static func _spawn_market_downturn(escalation: int) -> Dictionary:
	var cost: float = MARKET_DOWNTURN_INVEST_COST * _escalation_mult(escalation)
	# P7-нарратив: flavor с fallback.
	var summary: String = "Рыночный спад: аудитория консолей сжимается ~30%% на полгода."
	var opt_invest: String = "Студия удержала видимость в спад."
	var opt_adapt: String = "Спад прошёл по студии без амортизации."
	var flavor: Dictionary = _pick_director_flavor("market_downturn")
	if not flavor.is_empty():
		summary = String(flavor.get("summary", summary))
		var fopts: Dictionary = flavor.get("options", {})
		opt_invest = String(fopts.get("invest_marketing", opt_invest))
		opt_adapt = String(fopts.get("adapt", opt_adapt))
	return {
		"type": "market_downturn",
		"escalation": escalation,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": summary,
		"options": [
			{"key": "invest_marketing", "label": "Усилить маркетинг (%.0f$, держим хайп)" % cost, "summary": opt_invest},
			{"key": "adapt", "label": "Адаптироваться (бесплатно, переждать)", "summary": opt_adapt},
		],
		"default": "adapt",
	}


static func _spawn_lawsuit(escalation: int) -> Dictionary:
	var settle: float = LAWSUIT_SETTLE_COST * _escalation_mult(escalation)
	var fight: float = LAWSUIT_FIGHT_COST * _escalation_mult(escalation)
	# P7-нарратив: 3 вариации иска (плагиат / лицензия / личный). Выбор по hash
	# текущей недели — детерминистично, не зависит от RNG.
	var summary: String = "Иск к студии: требуют сатисфакции."
	var opt_settle: String = "Студия откупилась — осадок остался."
	var opt_fight: String = "Студия отбилась через адвокатов — дорого."
	var flavor: Dictionary = _pick_director_flavor_indexed("lawsuit", TimeManager.current_week)
	if not flavor.is_empty():
		summary = String(flavor.get("summary", summary))
		var fopts: Dictionary = flavor.get("options", {})
		opt_settle = String(fopts.get("settle", opt_settle))
		opt_fight = String(fopts.get("fight", opt_fight))
	return {
		"type": "lawsuit",
		"escalation": escalation,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": summary,
		"options": [
			{"key": "settle", "label": "Урегулировать (%.0f$, −5 репутации)" % settle, "summary": opt_settle},
			{"key": "fight", "label": "Судиться (%.0f$, репутация цела)" % fight, "summary": opt_fight},
		],
		"default": "settle",
	}


static func _spawn_talent_poach(escalation: int) -> Dictionary:
	# Выбираем самого «сильного» сотрудника (max skill).
	if GameState.team.is_empty():
		return {}
	var best: Employee = null
	var best_skill: float = -1.0
	for emp in GameState.team:
		if not emp.is_available():
			continue
		var max_s: float = 0.0
		for s in ["design", "code", "art", "sound"]:
			max_s = max(max_s, emp.skill_for(s))
		if max_s > best_skill:
			best_skill = max_s
			best = emp
	if best == null:
		return {}
	var cost: float = TALENT_POACH_RETAIN_COST * _escalation_mult(escalation)
	# P7-нарратив: 3 вариации, выбор по hash(employee_id).
	var summary: String = "Конкурент переманивает %s (топ-сотрудник)." % best.employee_name
	var opt_retain: String = "%s остался." % best.employee_name
	var opt_let_go: String = "%s ушёл к конкурентам." % best.employee_name
	var flavor: Dictionary = _pick_director_flavor_indexed("talent_poach", _hash_str(best.id))
	if not flavor.is_empty():
		summary = String(flavor.get("summary", summary)).replace("{name}", best.employee_name)
		var fopts: Dictionary = flavor.get("options", {})
		opt_retain = String(fopts.get("retain", opt_retain)).replace("{name}", best.employee_name)
		opt_let_go = String(fopts.get("let_go", opt_let_go)).replace("{name}", best.employee_name)
	return {
		"type": "talent_poach",
		"escalation": escalation,
		"employee_id": best.id,
		"employee_name": best.employee_name,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": summary,
		"options": [
			{"key": "retain", "label": "Удержать бонусом (%.0f$, +%.0f морали)" % [cost, TALENT_POACH_RETAIN_MORALE], "summary": opt_retain},
			{"key": "let_go", "label": "Отпустить (минус сотрудник, удар по проекту)", "summary": opt_let_go},
		],
		"default": "let_go",
	}


static func _spawn_angel_investor(escalation: int) -> Dictionary:
	var big: float = ANGEL_BIG_MONEY * _escalation_mult(escalation)
	var small: float = ANGEL_SMALL_LOAN * _escalation_mult(escalation)
	# P7-нарратив: 3 вариации, выбор по hash(текущей недели).
	var summary: String = "Ангел-инвестор предлагает помощь."
	var opt_big: String = "Инвестор взял долю в студии."
	var opt_small: String = "Помощь без долгосрочных обязательств."
	var opt_decline: String = "Студия осталась независимой."
	var flavor: Dictionary = _pick_director_flavor_indexed("angel_investor", TimeManager.current_week)
	if not flavor.is_empty():
		summary = String(flavor.get("summary", summary))
		var fopts: Dictionary = flavor.get("options", {})
		opt_big = String(fopts.get("accept_big", opt_big))
		opt_small = String(fopts.get("small_loan", opt_small))
		opt_decline = String(fopts.get("decline", opt_decline))
	return {
		"type": "angel_investor",
		"escalation": escalation,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": summary,
		"options": [
			{"key": "accept_big", "label": "Принять долю (%.0f$, −5 репутации)" % big, "summary": opt_big},
			{"key": "small_loan", "label": "Скромный заём (%.0f$, без штрафа)" % small, "summary": opt_small},
			{"key": "decline", "label": "Отказаться", "summary": opt_decline},
		],
		"default": "small_loan",
	}


static func _spawn_genre_hype_wave(rng: RandomNumberGenerator, escalation: int) -> Dictionary:
	# Случайный жанр.
	var genres: Array = ContentLoader.genre_ids()
	if genres.is_empty():
		return {}
	var hot_genre: String = String(genres[rng.randi() % genres.size()])
	var genre_name: String = String(ContentLoader.get_genre(hot_genre).get("name", hot_genre))
	# P7-нарратив: по жанру выбираем конкретный текст из by_genre, либо default_template.
	var summary: String = "Хайп-волна на жанр «%s»." % genre_name
	var flavor_root: Dictionary = ContentLoader.get_event_flavor("genre_hype_wave")
	if not flavor_root.is_empty():
		var by_genre: Dictionary = flavor_root.get("by_genre", {})
		if by_genre.has(hot_genre):
			summary = String(by_genre[hot_genre])
		else:
			var tmpl: String = String(flavor_root.get("default_template", ""))
			if tmpl != "":
				summary = tmpl.replace("{genre}", genre_name)
	return {
		"type": "genre_hype_wave",
		"escalation": escalation,
		"hot_genre": hot_genre,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": summary,
		"options": [
			{"key": "ride", "label": "Поймать волну (+25 хайпа, если проект в жанре; иначе +15 репутации)", "summary": "Студия оседлала волну."},
			{"key": "skip", "label": "Пропустить", "summary": "Волна прошла мимо."},
		],
		"default": "ride",
	}


static func _spawn_expo_opportunity(escalation: int) -> Dictionary:
	var cost: float = EXPO_COST * _escalation_mult(escalation)
	# P7-нарратив: 2 вариации (Лас-Вегас / Европа), выбор по неделе.
	var summary: String = "Возможность представить проект на выставке."
	var opt_accept: String = "Выставка прошла удачно."
	var opt_skip: String = "Студия пропустила выставку."
	var flavor: Dictionary = _pick_director_flavor_indexed("expo_opportunity", TimeManager.current_week)
	if not flavor.is_empty():
		summary = String(flavor.get("summary", summary))
		var fopts: Dictionary = flavor.get("options", {})
		opt_accept = String(fopts.get("accept", opt_accept))
		opt_skip = String(fopts.get("skip", opt_skip))
	# P12 #11: подставляем {title} актуальным названием активного проекта.
	# Fallback «вашу игру» если проекта нет (событие иногда спавнится до старта).
	var project_title: String = "вашу игру"
	if GameState.has_active_project() and GameState.current_project != null:
		project_title = GameState.current_project.title
	summary = summary.replace("{title}", project_title)
	opt_accept = opt_accept.replace("{title}", project_title)
	opt_skip = opt_skip.replace("{title}", project_title)
	return {
		"type": "expo_opportunity",
		"escalation": escalation,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + DECISION_DEADLINE_WEEKS,
		"summary": summary,
		"options": [
			{"key": "accept", "label": "Участвовать (%.0f$, +%.0f хайпа активному проекту)" % [cost, EXPO_HYPE_BOOST], "summary": opt_accept},
			{"key": "skip", "label": "Пропустить", "summary": opt_skip},
		],
		"default": "skip",
	}


# --- применение выборов ---

static func _apply_market_downturn(ev: Dictionary, choice: String) -> void:
	var mult: float = _escalation_mult(int(ev.get("escalation", 0)))
	# Спад действует ВСЕГДА (это про мир) — audience × 0.7 на 26 недель.
	GameState.market_downturn_end_week = TimeManager.current_week + MARKET_DOWNTURN_DURATION_WEEKS
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "market_downturn_started",
		"end_week": GameState.market_downturn_end_week,
		"audience_factor": MARKET_DOWNTURN_AUDIENCE_FACTOR,
	})
	if choice == "invest_marketing":
		GameState.spend_money(MARKET_DOWNTURN_INVEST_COST * mult)
		if GameState.has_active_project():
			HypeManager.apply_franchise_bonus(15.0, "маркетинг в спад", 0.0)
	elif choice == "adapt":
		ReputationManager.apply_change(-1.0, "рыночный спад (адаптация)")


static func _apply_lawsuit(ev: Dictionary, choice: String) -> void:
	var mult: float = _escalation_mult(int(ev.get("escalation", 0)))
	if choice == "settle":
		GameState.spend_money(LAWSUIT_SETTLE_COST * mult)
		ReputationManager.apply_change(LAWSUIT_SETTLE_REPUTATION, "иск — урегулирование")
	else:  # fight
		GameState.spend_money(LAWSUIT_FIGHT_COST * mult)


static func _apply_talent_poach(ev: Dictionary, choice: String) -> void:
	var employee_id: String = String(ev.get("employee_id", ""))
	var emp: Employee = GameState.find_employee(employee_id)
	if emp == null:
		return
	var mult: float = _escalation_mult(int(ev.get("escalation", 0)))
	if choice == "retain":
		GameState.spend_money(TALENT_POACH_RETAIN_COST * mult)
		MoraleManager.apply_change(emp, TALENT_POACH_RETAIN_MORALE, "удержан против переманивания")
	else:  # let_go
		GameState.remove_employee(employee_id, "переманён конкурентом")
		MoralityTracker.record(MoralityTracker.WEIGHT_LET_GO, "talent_poach let_go: %s" % emp.employee_name)


static func _apply_angel_investor(ev: Dictionary, choice: String) -> void:
	var mult: float = _escalation_mult(int(ev.get("escalation", 0)))
	match choice:
		"accept_big":
			GameState.add_money(ANGEL_BIG_MONEY * mult)
			ReputationManager.apply_change(ANGEL_BIG_REPUTATION_PENALTY, "ангел получил долю")
			MoralityTracker.record(MoralityTracker.WEIGHT_ACCEPT_BIG, "ангел-инвестор: отдал долю студии")
		"small_loan":
			GameState.add_money(ANGEL_SMALL_LOAN * mult)
		"decline":
			pass


static func _apply_genre_hype_wave(ev: Dictionary, choice: String) -> void:
	if choice != "ride":
		return
	var hot_genre: String = String(ev.get("hot_genre", ""))
	if GameState.has_active_project() and GameState.current_project.genre_id == hot_genre:
		HypeManager.apply_franchise_bonus(HYPE_WAVE_BOOST, "хайп-волна на %s" % hot_genre, 0.0)
	else:
		ReputationManager.apply_change(HYPE_WAVE_REPUTATION_FALLBACK, "хайп-волна на %s (без активного проекта в жанре)" % hot_genre)


static func _apply_expo_opportunity(ev: Dictionary, choice: String) -> void:
	if choice != "accept":
		return
	if not GameState.has_active_project():
		return
	var mult: float = _escalation_mult(int(ev.get("escalation", 0)))
	GameState.spend_money(EXPO_COST * mult)
	HypeManager.apply_franchise_bonus(EXPO_HYPE_BOOST, "выставка", 0.0)


# --- P7-нарратив: helpers для flavor-вариаций ---
# market_downturn у нас одна вариация: берём первую без индексации.
static func _pick_director_flavor(event_type: String) -> Dictionary:
	var flavor_root: Dictionary = ContentLoader.get_event_flavor(event_type)
	if flavor_root.is_empty():
		return {}
	var variations: Array = flavor_root.get("variations", [])
	if variations.is_empty():
		return {}
	var picked: Variant = variations[0]
	if typeof(picked) != TYPE_DICTIONARY:
		return {}
	return picked


# Выбор вариации детерминистично по индексу-сидбейке. Для lawsuit/expo —
# по неделе, для talent_poach — по hash(employee_id).
static func _pick_director_flavor_indexed(event_type: String, seed_value: int) -> Dictionary:
	var flavor_root: Dictionary = ContentLoader.get_event_flavor(event_type)
	if flavor_root.is_empty():
		return {}
	var variations: Array = flavor_root.get("variations", [])
	if variations.is_empty():
		return {}
	var idx: int = abs(seed_value) % variations.size()
	var picked: Variant = variations[idx]
	if typeof(picked) != TYPE_DICTIONARY:
		return {}
	return picked


# Простая стабильная хеш-функция (как в EventsManager).
static func _hash_str(s: String) -> int:
	var h: int = 0
	for c in s:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return h
