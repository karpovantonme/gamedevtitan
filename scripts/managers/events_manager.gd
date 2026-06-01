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

# Проход 13 / A2 — мировые события Antigravity (events.json, 600 шт.).
# Источник — AntigravityContent.events. Работает поверх life-events (рубеж 2)
# и dev-events (P10-S2), не вытесняет их.
#
# Поля события (Antigravity schema):
#   id (String)             — уникальный id, например "evt_dawn_001"
#   type (String)           — категория события (expo, tech, life, society...)
#   era (String)            — era_dawn / era_8bit / era_16bit / ... или "any"
#   voice (String)          — system / press / world / critic / investor
#   title, text             — заголовок и тело
#   cta_options (Array)     — варианты выбора [{label, effect}]
#   context_tags (Array)    — фильтр по составу студии (any_studio / small / large)
#   weight (int, опц.)      — 1-10, выше = чаще; если нет — считаем 5
#   cooldown_weeks (int, опц.) — индивидуальный кулдаун; если нет — 0
#
# Тек балансировка:
#   - Раз в WORLD_EVENT_MIN_GAP_WEEKS недель шанс спавна WORLD_EVENT_BASE_RATE.
#   - Если в pending_events уже 3+ — пропускаем (не дублируем спам).
#   - cooldown_weeks уважается через GameState.world_event_cooldowns.
const WORLD_EVENT_MIN_GAP_WEEKS: int = 6
const WORLD_EVENT_BASE_RATE: float = 0.45
const WORLD_EVENT_PENDING_CAP: int = 3
const WORLD_EVENT_DECISION_DEADLINE_WEEKS: int = 4

# Проход 21 / A2 — Слой 0 финала «Просачивание».
# Безымянные уведомления из data/finale/layer_0_notifications.json.
# Спавнятся раз в LAYER_0_SPAWN_INTERVAL_WEEKS при FinaleState.LAYER_0_BLEEDING.
# Не конфликтуют с обычными world/life events (параллельный поток).
const LAYER_0_NOTIFICATIONS_PATH: String = "res://data/finale/layer_0_notifications.json"
const LAYER_0_SPAWN_INTERVAL_WEEKS: int = 2

# Pass 30 / Stream A — "era arrived" + "platform retired" moments.
# When the year flips into a new era, fire a one-shot notification so the player
# feels the world shift instead of silently moving on. Likewise, when a console
# enters its obsolete tail, announce it ("the era moved on, this hardware didn't").
# Debounce on retire to avoid spamming if several consoles age out the same year.
const CONSOLE_RETIRE_DEBOUNCE_WEEKS: int = 8
const ERA_TRANSITION_DECISION_DEADLINE_WEEKS: int = 6
const CONSOLE_RETIRE_DECISION_DEADLINE_WEEKS: int = 4

# Cached era id between week ticks. Empty string before the first observation —
# we don't fire a transition on the very first tick of a fresh game.
static var _last_observed_era_id: String = ""
# Week of last console-retire spawn (debounce).
static var _last_console_retire_week: int = -10_000
# Console ids we've already announced as retiring, to avoid re-firing if the
# week-equality check is hit twice (e.g. headless advance reruns).
static var _announced_retired_consoles: Dictionary = {}


# Pass 30 / Stream A — reset transient era/retire trackers on a new game.
# Called from headless harnesses + SaveManager fresh-game flow.
static func reset_era_trackers() -> void:
	_last_observed_era_id = ""
	_last_console_retire_week = -10_000
	_announced_retired_consoles.clear()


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
	# Pass 30 / Stream A — piggy-back on the existing weekly sweep so we don't
	# need a fresh hook in GameState. Order matters only loosely: era arrival
	# first (the world shifted), then console retire (a casualty of that shift).
	maybe_spawn_era_transition_event(now)
	maybe_spawn_console_retire_event(now)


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
	# P13-A2 — world-events Antigravity: маркер ev["world_event"]=true.
	# Текущий слой — минимально-инвазивный: применяем effect только если он
	# знакомый (invest_time_and_money / ignore и т.д.). Эффекты — числа из
	# WORLD_EVENT_EFFECT_MAP; неизвестные effect'ы остаются «нарративом без
	# механики» (запись в event_log, без изменения денег/морали).
	if bool(ev.get("world_event", false)):
		_apply_world_choice(ev, choice)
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
		# Проход 17 / A #17 — контракты издателей.
		"publisher_offer":
			var choice_key: String = String(choice.get("key", ""))
			if choice_key == "accept":
				GameState.accept_publisher_contract(ev)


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


# =============================================================================
# Проход 21 / A2 — Слой 0 финала: просачивание (bleeding_1..bleeding_7).
# Вызывается из GameState._on_week_tick каждые LAYER_0_SPAWN_INTERVAL_WEEKS.
# Читает data/finale/layer_0_notifications.json через FileAccess напрямую
# (ContentLoader не подгружает data/finale/* в P21 — TODO интеграция в P22).
# =============================================================================

# Кэш загруженных уведомлений (lazy-load, инициализируется при первом вызове).
static var _layer_0_notifications: Array = []
static var _layer_0_notifications_loaded: bool = false

# Вызывать из GameState._on_week_tick когда FinaleManager в состоянии LAYER_0_BLEEDING.
# GameState.finale_layer == 1 означает LAYER_0_BLEEDING (FinaleStateConst.FinaleState.LAYER_0_BLEEDING).
static func maybe_spawn_layer_0_notification() -> void:
	# finale_layer: int — canonical layered model. LAYER_0_BLEEDING = 1.
	# The legacy String mirror finale_state has been removed.
	if GameState.finale_layer != 1:  # 1 = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
		return

	# Раз в LAYER_0_SPAWN_INTERVAL_WEEKS.
	if TimeManager.current_week % LAYER_0_SPAWN_INTERVAL_WEEKS != 0:
		return

	_spawn_layer_0_notification()


# Выбирает случайный bleeding_N из JSON и пушит в pending_events.
static func _spawn_layer_0_notification() -> void:
	var items: Array = _load_layer_0_notifications()
	if items.is_empty():
		return
	var idx: int = GameState.events_rng.randi() % items.size()
	var item: Dictionary = items[idx]
	# Собираем event-словарь совместимый с pending_events pipeline.
	# voice_anon: true — UI не показывает иконку источника.
	GameState._events_counter += 1
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "layer_0_notification",
		"layer_0_id": String(item.get("id", "")),
		"text": String(item.get("text", "")),
		"voice_clip": String(item.get("voice_clip", "")),
		"voice_anon": true,
		"tone": String(item.get("tone", "whisper")),
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + 1,
		"summary": String(item.get("text", "")),
		"options": [
			{"key": "dismiss", "label": "Закрыть", "summary": ""},
		],
		"default": "dismiss",
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev["id"],
		"event_type": "layer_0_notification",
		"layer_0_id": ev["layer_0_id"],
	})
	GameState.life_event_pending.emit(ev)


# Lazy-load + кэш уведомлений из data/finale/layer_0_notifications.json.
static func _load_layer_0_notifications() -> Array:
	if _layer_0_notifications_loaded:
		return _layer_0_notifications
	_layer_0_notifications_loaded = true
	if not FileAccess.file_exists(LAYER_0_NOTIFICATIONS_PATH):
		push_warning("[EventsManager/Layer0] file not found: %s" % LAYER_0_NOTIFICATIONS_PATH)
		return _layer_0_notifications
	var file := FileAccess.open(LAYER_0_NOTIFICATIONS_PATH, FileAccess.READ)
	if file == null:
		push_warning("[EventsManager/Layer0] cannot open: %s" % LAYER_0_NOTIFICATIONS_PATH)
		return _layer_0_notifications
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("[EventsManager/Layer0] JSON root is not object: %s" % LAYER_0_NOTIFICATIONS_PATH)
		return _layer_0_notifications
	var items: Variant = parsed.get("items", [])
	if typeof(items) == TYPE_ARRAY:
		_layer_0_notifications = items
	return _layer_0_notifications


static func _apply_quit_placeholders(template: String, name: String, trigger: String) -> String:
	var out: String = template.replace("{name}", name)
	out = out.replace("{trigger}", trigger)
	return out


# =============================================================================
# Pass 30 / Stream A — era arrival moments + console retire flavor.
# Both spawn lightweight "click to acknowledge" events. The player isn't deciding
# anything — these exist so the world doesn't silently roll over a meaningful
# threshold. Hooked from GameState._on_week_tick alongside other maybe_spawn_*.
# =============================================================================

# Watch the current year for an era flip. The very first observation in a
# session just records the era — we don't fire a transition for the starting
# epoch (the player already knows what era they're in).
static func maybe_spawn_era_transition_event(_week: int) -> void:
	var year: int = TimeManager.get_year()
	if _last_observed_era_id == "":
		# First observation: silently anchor. Era info already shown by HUD.
		_last_observed_era_id = String(EraManager.current_era().get("id", ""))
		return
	var observed: Dictionary = EraManager.observe_era_transition(year, _last_observed_era_id)
	if not bool(observed.get("changed", false)):
		return
	var new_era: Dictionary = observed.get("new_era", {})
	var prev_era_id: String = String(observed.get("prev_era_id", ""))
	_last_observed_era_id = String(observed.get("new_era_id", ""))
	_spawn_era_transition_event(new_era, prev_era_id)


# Spawn one "the new era arrived" notification. Plain prose, single OK button —
# this is a moment, not a choice. Tagline from data/eras.json carries the era
# voice, so the copy reads natural even though the wrapper is procedural.
static func _spawn_era_transition_event(new_era: Dictionary, prev_era_id: String) -> void:
	var new_name: String = String(new_era.get("name", ""))
	var new_id: String = String(new_era.get("id", ""))
	var tagline: String = String(new_era.get("tagline", ""))
	var prev_name: String = ""
	if prev_era_id != "":
		var prev_era: Dictionary = ContentLoader.get_era(prev_era_id)
		prev_name = String(prev_era.get("name", ""))
	var summary: String
	if prev_name != "":
		summary = "Эпоха «%s» закончилась. Наступила эпоха «%s»." % [prev_name, new_name]
	else:
		summary = "Наступила эпоха «%s»." % new_name
	if tagline != "":
		summary += "\n" + tagline
	var current_week: int = TimeManager.current_week
	GameState._events_counter += 1
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "era_transition",
		"era_transition": true,
		"new_era_id": new_id,
		"prev_era_id": prev_era_id,
		"title": "Эпоха %s" % new_name,
		"summary": summary,
		"created_week": current_week,
		"deadline_week": current_week + ERA_TRANSITION_DECISION_DEADLINE_WEEKS,
		"options": [
			{"key": "ok", "label": "Дальше", "summary": ""},
		],
		"default": "ok",
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": current_week,
		"type": "event_pending",
		"event_id": ev["id"],
		"event_type": "era_transition",
		"new_era_id": new_id,
		"prev_era_id": prev_era_id,
		"summary": summary,
	})
	GameState.life_event_pending.emit(ev)


# Walk the console roster; for any console that has just entered its first year
# past obsolete_year, fire a "platform retired" note. Debounce across weeks so
# multiple consoles aging the same year don't double-toast.
static func maybe_spawn_console_retire_event(_week: int) -> void:
	var current_year: int = TimeManager.get_year()
	var current_week: int = TimeManager.current_week
	if current_week - _last_console_retire_week < CONSOLE_RETIRE_DEBOUNCE_WEEKS:
		return
	# Cap pending so we don't pile on top of life/world events.
	if GameState.pending_events.size() >= WORLD_EVENT_PENDING_CAP:
		return
	for console_id in ContentLoader.console_ids():
		var id_str: String = String(console_id)
		if _announced_retired_consoles.has(id_str):
			continue
		var console: Dictionary = ContentLoader.get_console(id_str)
		if console.is_empty():
			continue
		var obsolete_year: int = int(console.get("obsolete_year", 9999))
		# Fire in the first year past obsolete_year — that's when the tail starts.
		if current_year != obsolete_year + 1:
			continue
		var release_year: int = int(console.get("release_year", 0))
		# Skip consoles the player never lived through (released after current year).
		if release_year > current_year:
			continue
		_announced_retired_consoles[id_str] = current_week
		_last_console_retire_week = current_week
		_spawn_console_retire_event(id_str, console)
		# One retire toast per debounce window — don't stack.
		return


static func _spawn_console_retire_event(console_id: String, console: Dictionary) -> void:
	var current_week: int = TimeManager.current_week
	var console_name: String = String(console.get("name", console_id))
	var summary: String = "Платформу «%s» снимают с производства. Разработчики уходят на новые поколения." % console_name
	GameState._events_counter += 1
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "console_retired",
		"console_retired": true,
		"console_id": console_id,
		"title": "Конец эпохи %s" % console_name,
		"summary": summary,
		"created_week": current_week,
		"deadline_week": current_week + CONSOLE_RETIRE_DECISION_DEADLINE_WEEKS,
		"options": [
			{"key": "noted", "label": "Понятно", "summary": ""},
		],
		"default": "noted",
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": current_week,
		"type": "event_pending",
		"event_id": ev["id"],
		"event_type": "console_retired",
		"console_id": console_id,
		"summary": summary,
	})
	GameState.life_event_pending.emit(ev)


# ---------------------------------------------------------------------------
# Проход 13 / A2 — мировые события Antigravity (events.json, 600 шт.).
# ---------------------------------------------------------------------------

# Эффекты «известных» CTA: ключ — поле effect из cta_options, значение —
# Dictionary с числовыми бонусами/штрафами. Любой неизвестный effect
# применяется как «нарратив без механики» (только лог + summary).
# Это сознательный минимально-инвазивный слой: 600 событий с произвольной
# семантикой effect'ов нельзя пере-механизировать руками — все эффекты идут
# через короткий список знакомых ключей.
const WORLD_EVENT_EFFECT_MAP: Dictionary = {
	# Деньги
	"invest_time_and_money":  {"money": -100.0,  "reputation": 0.5,  "log": "вложили время и деньги"},
	"use_db_tech":            {"money": -300.0,  "tech_bonus": true, "log": "внедрили базу"},
	"buy_console_license":    {"money": -400.0,  "log": "лицензия консоли"},
	"localize_europe":        {"money": -150.0,  "reputation": 1.0,  "log": "перевод на европейские"},
	"discount_offer":         {"money": -200.0,  "log": "оптовая скидка"},
	"sell_parts":             {"money": 200.0,   "log": "продали излишки"},
	# Репутация
	"share_scheme":           {"reputation": 1.5, "log": "поделились схемой"},
	"demo_game":              {"reputation": 1.0, "hype": 3.0, "log": "публичная демонстрация"},
	"support_tabletop":       {"money": -100.0, "reputation": 0.5, "log": "поддержали энтузиастов"},
	# Игнор / отказ
	"ignore":                 {"log": "проигнорировали"},
	"skip_db_tech":           {"log": "посчитали избыточным"},
	"stay_arcade":            {"log": "остались на аркадах"},
	"ignore_tabletop":        {"log": "сочли глупой забавой"},
	"local_focus":            {"log": "сосредоточились на внутреннем"},
}


# Главный вход: ищет подходящее world-событие в AntigravityContent и
# спавнит его в pending_events. Зовётся раз в week tick из GameState.
# Не делает ничего если:
#   - AntigravityContent не загружен;
#   - pending_events.size() >= WORLD_EVENT_PENDING_CAP;
#   - с прошлого world-event прошло < WORLD_EVENT_MIN_GAP_WEEKS;
#   - бросок RNG < WORLD_EVENT_BASE_RATE.
static func maybe_spawn_world_event() -> void:
	# AntigravityContent — autoload. Доступ через root (autoload — узел /root/<name>).
	# Если AntigravityContent ещё не готов или сломан — тихо пропускаем тик.
	var content: Node = _get_antigravity_content()
	if content == null:
		return
	if not bool(content.call("is_loaded")):
		return
	# Cap на pending — не спамим.
	if GameState.pending_events.size() >= WORLD_EVENT_PENDING_CAP:
		return
	# Глобальный gap между world-event'ами.
	var weeks_since: int = TimeManager.current_week - GameState.last_world_event_week
	if weeks_since < WORLD_EVENT_MIN_GAP_WEEKS:
		return
	# Шанс спавна.
	var rng_seed_offset: int = 0x4076E7
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ rng_seed_offset ^ TimeManager.current_week
	if rng.randf() >= WORLD_EVENT_BASE_RATE:
		return
	# Выбираем событие из эпохи. Уважаем cooldown через _pick_world_event.
	var era_id: String = String(EraManager.current_era().get("id", ""))
	var picked: Dictionary = _pick_world_event(content, era_id, rng)
	if picked.is_empty():
		return
	_spawn_world_event(picked)


# Получить AntigravityContent autoload-узел. Возвращает null если ещё не готов
# или autoload удалён.
static func _get_antigravity_content() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var node: Node = tree.root.get_node_or_null("AntigravityContent")
	if node == null:
		return null
	if not node.has_method("get_event"):
		return null
	return node


# Выбор события: фильтрация по era + cooldown_weeks + weight (RNG-вес).
# Возвращает {} если пул пуст.
static func _pick_world_event(content: Node, era_id: String, rng: RandomNumberGenerator) -> Dictionary:
	var events_arr: Array = content.get("events")
	if events_arr.is_empty():
		return {}
	var current_week: int = TimeManager.current_week
	# Сбор кандидатов с учётом эпохи, cooldown, и формирование weighted-пула.
	# weight: 1-10 (по умолчанию 5). Вероятность выбора = w / total_w.
	var candidates: Array = []
	var total_w: int = 0
	for ev in events_arr:
		if not ev is Dictionary:
			continue
		var ev_era: String = String(ev.get("era", ""))
		if era_id != "" and ev_era != era_id and ev_era != "any":
			continue
		var ev_id: String = String(ev.get("id", ""))
		if ev_id != "" and GameState.world_event_cooldowns.has(ev_id):
			if int(GameState.world_event_cooldowns[ev_id]) > current_week:
				continue
		var w: int = clampi(int(ev.get("weight", 5)), 1, 10)
		candidates.append({"ev": ev, "w": w})
		total_w += w
	if candidates.is_empty() or total_w <= 0:
		return {}
	var roll: int = rng.randi() % total_w
	var acc: int = 0
	for c in candidates:
		acc += int(c["w"])
		if roll < acc:
			return c["ev"]
	return candidates[candidates.size() - 1]["ev"]


# Спавн world-event в GameState.pending_events. Поля приводятся к формату
# remaining менеджера (id, options, default, deadline_week, summary).
# Маркер world_event:true → _apply_choice диспатчит в _apply_world_choice.
static func _spawn_world_event(ev: Dictionary) -> void:
	var current_week: int = TimeManager.current_week
	var ag_id: String = String(ev.get("id", ""))
	var title: String = String(ev.get("title", ""))
	var text: String = String(ev.get("text", ""))
	var voice: String = String(ev.get("voice", "world"))
	# Подстановки placeholder'ов (наша студия динамически — пока заглушка).
	var placeholders: Dictionary = {
		"title": title,
		"cost": "",
		"employee": GameState.team[0].employee_name if GameState.team.size() > 0 else "",
		"studio": GameState.studio_name,
	}
	text = _substitute_world_placeholders(text, placeholders)
	# Преобразуем cta_options в наш формат options. Минимум 2, иначе автогенерируем.
	var raw_options: Array = ev.get("cta_options", [])
	var options_out: Array = []
	for raw in raw_options:
		if not raw is Dictionary:
			continue
		var label_raw: Variant = raw.get("label", "")
		var effect_raw: Variant = raw.get("effect", "ignore")
		var label: String = "" if label_raw == null else _substitute_world_placeholders(str(label_raw), placeholders)
		var effect: String = "ignore" if effect_raw == null else String(effect_raw)
		# key = effect (стабилен между запусками)
		options_out.append({
			"key": effect,
			"label": label,
			"effect": effect,
			"summary": "",
		})
	if options_out.is_empty():
		options_out = [
			{"key": "ignore", "label": "Принять к сведению", "effect": "ignore", "summary": ""},
		]
	var default_key: String = String(options_out[options_out.size() - 1].get("key", "ignore"))
	# Формируем итоговое событие.
	GameState._events_counter += 1
	var packaged: Dictionary = {
		"id": GameState._events_counter,
		"type": String(ev.get("type", "world_event")),
		"world_event": true,
		"world_event_id": ag_id,
		"voice": voice,
		"title": title,
		"summary": text,
		"created_week": current_week,
		"deadline_week": current_week + WORLD_EVENT_DECISION_DEADLINE_WEEKS,
		"options": options_out,
		"default": default_key,
	}
	GameState.pending_events.append(packaged)
	GameState.event_log.append({
		"week": current_week,
		"type": "event_pending",
		"event_id": packaged.id,
		"event_type": packaged.type,
		"world_event": true,
		"world_event_id": ag_id,
		"summary": title,
	})
	GameState.life_event_pending.emit(packaged)
	GameState.last_world_event_week = current_week
	# Регистрируем cooldown: следующая возможность — current + cooldown_weeks.
	var cooldown: int = int(ev.get("cooldown_weeks", 0))
	if ag_id != "" and cooldown > 0:
		GameState.world_event_cooldowns[ag_id] = current_week + cooldown


# Применить выбор игрока по world-event. Эффект ищется по effect-ключу
# в WORLD_EVENT_EFFECT_MAP. Неизвестные effect'ы оставляют событие
# «нарративом без механики» (только лог).
static func _apply_world_choice(ev: Dictionary, choice: Dictionary) -> void:
	var effect_key: String = String(choice.get("effect", choice.get("key", "ignore")))
	var ag_id: String = String(ev.get("world_event_id", ""))
	var effects: Dictionary = WORLD_EVENT_EFFECT_MAP.get(effect_key, {})
	# Применяем числовые эффекты.
	if effects.has("money"):
		var dm: float = float(effects["money"])
		if dm < 0.0:
			GameState.spend_money(-dm)
		else:
			GameState.add_money(dm)
	if effects.has("reputation"):
		var dr: float = float(effects["reputation"])
		if not is_zero_approx(dr):
			ReputationManager.apply_change(dr, "мировое событие %s" % ag_id)
	if effects.has("hype"):
		# HypeManager имеет только private _set_hype. Минимально-инвазивно:
		# двигаем GameState.hype через прямой emit (не плодим публичные API
		# ради 600 событий с произвольной семантикой).
		var dh: float = float(effects["hype"])
		if not is_zero_approx(dh):
			GameState.hype = clampf(GameState.hype + dh, 0.0, 100.0)
			GameState.hype_changed.emit(GameState.hype, dh, "мировое событие %s" % ag_id)
	# Лог исхода (для UI/event_log).
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_resolved",
		"world_event": true,
		"world_event_id": ag_id,
		"choice": effect_key,
		"summary": String(effects.get("log", "")) if not effects.is_empty() else "нарративный исход",
	})


# Подстановка плейсхолдеров {title}/{cost}/{employee}/{studio}.
static func _substitute_world_placeholders(text: String, placeholders: Dictionary) -> String:
	var out: String = text
	for key in placeholders.keys():
		out = out.replace("{" + str(key) + "}", str(placeholders[key]))
	return out
