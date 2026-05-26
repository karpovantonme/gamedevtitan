class_name EventsManager
extends RefCounted

# Атом «Жизнь сотрудников» из слоя людей (карта механик, раздел 5.6).
# Три типа жизненных событий рубежа 2:
#   - burnout: выгорание (мораль < 20 четыре недели подряд) — сотрудник «выпадает»
#     на 8-16 недель, payroll идёт; UI/headless получает развилку до момента выпадения.
#   - parental_leave: декрет (случайный шанс PARENTAL_CHANCE_PER_YEAR раз в год на сотрудника).
#     20-40 недель отсутствия, payroll идёт.
#   - quit_offer: уход с предложением. Низкая мораль или активный конфликт → ежегодная
#     проверка. Игрок может удержать бонусом или отпустить (удар по проекту — блок 4).
#
# Жизненный цикл:
#   1) `check_triggers` каждый tick (зовётся из GameState._weekly_morale_pass).
#   2) Найденное событие записывается в `GameState.pending_events` как Dictionary
#      и в `event_log` как «event_pending».
#   3) Игрок (UI) или headless-«игрок» вызывают `resolve(event_id, choice_key)`.
#   4) Если до `deadline_week` не разрешено — применяется option `default`.
#
# Все случайности проходят через RNG (`GameState.events_rng`) — детерминизм для headless.

const BURNOUT_LOW_STREAK_THRESHOLD: int = 4
const BURNOUT_LEAVE_MIN_WEEKS: int = 8
const BURNOUT_LEAVE_MAX_WEEKS: int = 16
const BURNOUT_DECISION_DEADLINE_WEEKS: int = 3

const PARENTAL_CHANCE_PER_YEAR: float = 0.03
const PARENTAL_LEAVE_MIN_WEEKS: int = 20
const PARENTAL_LEAVE_MAX_WEEKS: int = 40
const PARENTAL_DECISION_DEADLINE_WEEKS: int = 2

const QUIT_LOW_MORALE_THRESHOLD: float = 25.0
const QUIT_DECISION_DEADLINE_WEEKS: int = 2
const QUIT_RETENTION_BONUS: float = 15000.0
const QUIT_RETENTION_MORALE_BOOST: float = 30.0

const COST_BURNOUT_REST: float = 5000.0
const COST_PARENTAL_FULL_PAY: float = 10000.0


# Главный вход: проверка триггеров для всех сотрудников в команде.
# Возвращает список новых событий, добавленных в pending.
static func check_triggers(team: Array[Employee]) -> Array:
	var spawned: Array = []
	for emp in team:
		if not _has_pending_for(emp.id):
			var ev: Dictionary = _check_burnout(emp)
			if not ev.is_empty():
				_register(ev)
				spawned.append(ev)
				continue
			ev = _check_parental(emp)
			if not ev.is_empty():
				_register(ev)
				spawned.append(ev)
				continue
			ev = _check_quit(emp, team)
			if not ev.is_empty():
				_register(ev)
				spawned.append(ev)
	return spawned


# Проверка просроченных событий (deadline прошёл) — применяем default-выбор.
# resolve() сама удаляет событие из GameState.pending_events.
static func apply_default_outcomes() -> void:
	var now: int = TimeManager.current_week
	# Копия — resolve мутирует исходный список во время итерации.
	for ev in GameState.pending_events.duplicate():
		if int(ev.get("deadline_week", now + 1)) <= now:
			resolve(int(ev.get("id", -1)), String(ev.get("default", "")))


# Применить выбор игрока.
static func resolve(event_id: int, choice_key: String) -> bool:
	var idx: int = -1
	for i in GameState.pending_events.size():
		if int(GameState.pending_events[i].get("id", -1)) == event_id:
			idx = i
			break
	if idx == -1:
		return false
	var ev: Dictionary = GameState.pending_events[idx]
	var choice: Dictionary = _find_choice(ev, choice_key)
	if choice.is_empty():
		return false
	_apply_choice(ev, choice)
	GameState.pending_events.remove_at(idx)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_resolved",
		"event_id": event_id,
		"event_type": ev.get("type", ""),
		"employee_id": ev.get("employee_id", ""),
		"choice": choice_key,
		"summary": choice.get("summary", ""),
	})
	GameState.life_event_resolved.emit(ev, choice_key)
	return true


# --- триггеры ---

static func _check_burnout(emp: Employee) -> Dictionary:
	if not emp.is_available():
		return {}
	if emp.morale < Employee.LOW_MORALE_THRESHOLD:
		emp.low_morale_streak += 1
	else:
		emp.low_morale_streak = 0
	if emp.low_morale_streak < BURNOUT_LOW_STREAK_THRESHOLD:
		return {}
	# By design: сбрасываем streak при спавне события. Если игрок выбрал "talk",
	# а мораль ниже LOW_MORALE_THRESHOLD удерживается — выгорание триггернётся
	# заново через BURNOUT_LOW_STREAK_THRESHOLD недель. Это не баг: «поговорил,
	# но корневая проблема осталась» — естественный сюжет.
	emp.low_morale_streak = 0
	# P7-нарратив: пытаемся достать вариацию из data/event_flavor.json (через
	# детерминированный _hash(emp.id) % variations). Если файла нет или поля
	# отсутствуют — fallback на сухой текст («медицинская карточка»).
	var flavor: Dictionary = _pick_variation_flavor("burnout", emp.id)
	var summary: String = "%s выгорает: четвёртая неделя на низкой морали." % emp.employee_name
	var opt_summaries: Dictionary = {
		"rest": "%s ушёл в оплачиваемый отпуск — вернётся с подъёмом сил." % emp.employee_name,
		"talk": "%s остался работать, поговорили — стало легче." % emp.employee_name,
		"ignore": "%s выгорел полностью — выпал из работы." % emp.employee_name,
	}
	if not flavor.is_empty():
		summary = _apply_employee_placeholder(String(flavor.get("summary", summary)), emp.employee_name)
		var fopts: Dictionary = flavor.get("options", {})
		for key in ["rest", "talk", "ignore"]:
			if fopts.has(key):
				opt_summaries[key] = _apply_employee_placeholder(String(fopts[key]), emp.employee_name)
	return {
		"type": "burnout",
		"employee_id": emp.id,
		"employee_name": emp.employee_name,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + BURNOUT_DECISION_DEADLINE_WEEKS,
		"summary": summary,
		"options": [
			{
				"key": "rest",
				"label": "Оплачиваемый отпуск (%.0f$, неделя без работы, +20 морали)" % COST_BURNOUT_REST,
				"summary": opt_summaries["rest"],
			},
			{
				"key": "talk",
				"label": "Поговорить (+10 морали, бесплатно)",
				"summary": opt_summaries["talk"],
			},
			{
				"key": "ignore",
				"label": "Игнорировать — выгорание пойдёт своим чередом",
				"summary": opt_summaries["ignore"],
			},
		],
		"default": "ignore",
	}


static func _check_parental(emp: Employee) -> Dictionary:
	if not emp.is_available():
		return {}
	# Проверяем раз в год — на «годовщину» сотрудника по неделям года.
	# Привязка через emp.id для воспроизводимости.
	var year_anchor: int = int(_hash(emp.id) % TimeManager.WEEKS_PER_YEAR)
	if int(TimeManager.current_week % TimeManager.WEEKS_PER_YEAR) != year_anchor:
		return {}
	if GameState.events_rng.randf() >= PARENTAL_CHANCE_PER_YEAR:
		return {}
	var weeks: int = GameState.events_rng.randi_range(PARENTAL_LEAVE_MIN_WEEKS, PARENTAL_LEAVE_MAX_WEEKS)
	# P7-нарратив: flavor + fallback на сухой текст.
	var flavor: Dictionary = _pick_variation_flavor("parental_leave", emp.id)
	var summary: String = "%s уходит в декрет/семейный отпуск на ~%d недель." % [emp.employee_name, weeks]
	var opt_summaries: Dictionary = {
		"full_pay": "%s ушёл с полной компенсацией — команда оценила." % emp.employee_name,
		"minimum": "%s ушёл по минимуму — команда заметила." % emp.employee_name,
	}
	if not flavor.is_empty():
		summary = _apply_parental_placeholders(String(flavor.get("summary", summary)), emp.employee_name, weeks)
		var fopts: Dictionary = flavor.get("options", {})
		for key in ["full_pay", "minimum"]:
			if fopts.has(key):
				opt_summaries[key] = _apply_parental_placeholders(String(fopts[key]), emp.employee_name, weeks)
	return {
		"type": "parental_leave",
		"employee_id": emp.id,
		"employee_name": emp.employee_name,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + PARENTAL_DECISION_DEADLINE_WEEKS,
		"leave_weeks": weeks,
		"summary": summary,
		"options": [
			{
				"key": "full_pay",
				"label": "Полная компенсация (%.0f$, +5 морали всей команде)" % COST_PARENTAL_FULL_PAY,
				"summary": opt_summaries["full_pay"],
			},
			{
				"key": "minimum",
				"label": "Минимум по закону (−3 морали команде)",
				"summary": opt_summaries["minimum"],
			},
		],
		"default": "minimum",
	}


static func _check_quit(emp: Employee, team: Array[Employee]) -> Dictionary:
	if not emp.is_available():
		return {}
	# Ежегодная проверка (тот же anchor, что у декрета, но смещённый, чтобы не совпадали).
	var year_anchor: int = int((_hash(emp.id) + 26) % TimeManager.WEEKS_PER_YEAR)
	if int(TimeManager.current_week % TimeManager.WEEKS_PER_YEAR) != year_anchor:
		return {}
	var in_conflict: bool = false
	for c in RelationshipsManager.active_conflicts(team):
		if String(c[0]) == emp.id or String(c[1]) == emp.id:
			in_conflict = true
			break
	if emp.morale >= QUIT_LOW_MORALE_THRESHOLD and not in_conflict:
		return {}
	var trigger_reason: String = "конфликт с коллегой" if in_conflict else "низкая мораль"
	# P7-нарратив: flavor + fallback на сухой текст.
	var flavor: Dictionary = _pick_variation_flavor("quit_offer", emp.id)
	var summary: String = "%s хочет уволиться (%s)." % [emp.employee_name, trigger_reason]
	var opt_summaries: Dictionary = {
		"retain": "%s остался — бонусом удержали." % emp.employee_name,
		"let_go": "%s ушёл из студии." % emp.employee_name,
	}
	if not flavor.is_empty():
		summary = _apply_quit_placeholders(String(flavor.get("summary", summary)), emp.employee_name, trigger_reason)
		var fopts: Dictionary = flavor.get("options", {})
		for key in ["retain", "let_go"]:
			if fopts.has(key):
				opt_summaries[key] = _apply_quit_placeholders(String(fopts[key]), emp.employee_name, trigger_reason)
	return {
		"type": "quit_offer",
		"employee_id": emp.id,
		"employee_name": emp.employee_name,
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + QUIT_DECISION_DEADLINE_WEEKS,
		"trigger": trigger_reason,
		"summary": summary,
		"options": [
			{
				"key": "retain",
				"label": "Удержать бонусом (%.0f$, +%.0f морали)" % [QUIT_RETENTION_BONUS, QUIT_RETENTION_MORALE_BOOST],
				"summary": opt_summaries["retain"],
			},
			{
				"key": "let_go",
				"label": "Отпустить (минус сотрудник, удар по команде)",
				"summary": opt_summaries["let_go"],
			},
		],
		"default": "let_go",
	}


# --- применение выбора ---

static func _apply_choice(ev: Dictionary, choice: Dictionary) -> void:
	# P10-S2 — dev-events приоритетно: они отличаются от life-events флагом
	# ev["dev_event"]=true и имеют свой набор типов из data/dev_events.json.
	# Диспатч идёт первым, чтобы не зависеть от точного списка типов.
	if bool(ev.get("dev_event", false)):
		DirectorEvents.apply_dev_choice(ev, String(choice.get("key", "")))
		return
	match String(ev.get("type", "")):
		"burnout":
			_apply_burnout(ev, choice, GameState.find_employee(String(ev.get("employee_id", ""))))
		"parental_leave":
			_apply_parental(ev, choice, GameState.find_employee(String(ev.get("employee_id", ""))))
		"quit_offer":
			_apply_quit(ev, choice, GameState.find_employee(String(ev.get("employee_id", ""))))
		"retro_boom":
			RetroManager.apply_choice(ev, String(choice.get("key", "")))
		# Дирижёрские события — рубеж 5.
		"market_downturn", "lawsuit", "talent_poach", "angel_investor", "genre_hype_wave", "expo_opportunity":
			DirectorEvents.apply_choice(ev, String(choice.get("key", "")))
		# Эндгейм — рубеж 6.
		"campaign_complete":
			EndgameManager.apply_campaign_complete(String(choice.get("key", "")))
		# Мета-финал — рубеж 7.
		"meta_finale_started":
			FinaleManager.apply_choice(ev, String(choice.get("key", "")))
		# P4: мягкое банкротство.
		"crisis":
			CrisisManager.apply_choice(ev, String(choice.get("key", "")))


static func _apply_burnout(_ev: Dictionary, choice: Dictionary, emp: Employee) -> void:
	if emp == null:
		return
	match String(choice.get("key", "")):
		"rest":
			GameState.spend_money(COST_BURNOUT_REST)
			emp.unavailable_until_week = TimeManager.current_week + 1
			MoraleManager.apply_change(emp, 20.0, "оплачиваемый отпуск")
		"talk":
			MoraleManager.apply_change(emp, 10.0, "разговор о выгорании")
		"ignore", _:
			var weeks: int = GameState.events_rng.randi_range(BURNOUT_LEAVE_MIN_WEEKS, BURNOUT_LEAVE_MAX_WEEKS)
			emp.unavailable_until_week = TimeManager.current_week + weeks
			MoraleManager.apply_change(emp, -20.0, "полное выгорание")


static func _apply_parental(ev: Dictionary, choice: Dictionary, emp: Employee) -> void:
	if emp == null:
		return
	var weeks: int = int(ev.get("leave_weeks", PARENTAL_LEAVE_MIN_WEEKS))
	emp.unavailable_until_week = TimeManager.current_week + weeks
	match String(choice.get("key", "")):
		"full_pay":
			GameState.spend_money(COST_PARENTAL_FULL_PAY)
			for other in GameState.team:
				if other.id != emp.id:
					MoraleManager.apply_change(other, 5.0, "поддержка коллеги в декрете")
		"minimum", _:
			for other in GameState.team:
				if other.id != emp.id:
					MoraleManager.apply_change(other, -3.0, "минимум по закону коллеге")


static func _apply_quit(_ev: Dictionary, choice: Dictionary, emp: Employee) -> void:
	if emp == null:
		return
	match String(choice.get("key", "")):
		"retain":
			GameState.spend_money(QUIT_RETENTION_BONUS)
			MoraleManager.apply_change(emp, QUIT_RETENTION_MORALE_BOOST, "удержан бонусом")
		"let_go", _:
			# Уход из студии. Дополнительные эффекты (удар по проекту, мораль команды) — блок 4.
			GameState.remove_employee(emp.id, "уволился")
			MoralityTracker.record(MoralityTracker.WEIGHT_LET_GO, "let_go: ушедший сотрудник %s" % emp.employee_name)


# --- helpers ---

static func _has_pending_for(employee_id: String) -> bool:
	for ev in GameState.pending_events:
		if String(ev.get("employee_id", "")) == employee_id:
			return true
	return false


static func _register(ev: Dictionary) -> void:
	GameState._events_counter += 1
	ev["id"] = GameState._events_counter
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": ev.get("type", ""),
		"employee_id": ev.get("employee_id", ""),
		"summary": ev.get("summary", ""),
	})
	GameState.life_event_pending.emit(ev)


static func _find_choice(ev: Dictionary, key: String) -> Dictionary:
	for opt in ev.get("options", []):
		if String(opt.get("key", "")) == key:
			return opt
	return {}


static func _hash(s: String) -> int:
	# Простая стабильная хеш-функция для year_anchor сотрудника.
	# Используем текущий символ, а не первый — иначе starter_1 и starter_2
	# (отличаются последним символом) ловят одинаковый anchor.
	var h: int = 0
	for c in s:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return h


# --- P7-нарратив: flavor-вариации событий ---
# Стратегия: для life-events (burnout/parental/quit) выбор вариации
# детерминистично от employee_id, чтобы один и тот же Алекс получал стабильный
# тон, но разные сотрудники — разный. Если data/event_flavor.json не загружен
# или ключ отсутствует — возвращаем {} и in-code fallback используется.
static func _pick_variation_flavor(event_type: String, employee_id: String) -> Dictionary:
	var flavor_root: Dictionary = ContentLoader.get_event_flavor(event_type)
	if flavor_root.is_empty():
		return {}
	var variations: Array = flavor_root.get("variations", [])
	if variations.is_empty():
		return {}
	var idx: int = _hash(employee_id) % variations.size()
	var picked: Variant = variations[idx]
	if typeof(picked) != TYPE_DICTIONARY:
		return {}
	return picked


static func _apply_employee_placeholder(template: String, name: String) -> String:
	return template.replace("{name}", name)


static func _apply_parental_placeholders(template: String, name: String, weeks: int) -> String:
	var out: String = template.replace("{name}", name)
	out = out.replace("{weeks}", str(weeks))
	return out


static func _apply_quit_placeholders(template: String, name: String, trigger: String) -> String:
	var out: String = template.replace("{name}", name)
	out = out.replace("{trigger}", trigger)
	return out
