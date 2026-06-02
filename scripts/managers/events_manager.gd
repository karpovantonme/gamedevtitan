class_name EventsManager
extends RefCounted

# Life events for employees. Three types:
#   - burnout: morale below threshold for four weeks running. Employee disappears
#     for 8-16 weeks while payroll keeps ticking; the UI gets the branch before
#     the absence kicks in.
#   - parental_leave: PARENTAL_CHANCE_PER_YEAR roll per employee per year. Leave
#     lasts 20-40 weeks, payroll keeps ticking.
#   - quit_offer: low morale or an active conflict triggers an annual check.
#     Player can retain with a bonus or let them go (which hurts the project).
#
# Lifecycle:
#   1. check_triggers() runs each tick (from GameState._weekly_morale_pass).
#   2. The spawned event lands in GameState.pending_events and event_log
#      ("event_pending").
#   3. UI (or the headless harness) calls resolve(event_id, choice_key).
#   4. If deadline_week passes unresolved the `default` option is applied.
#
# All randomness uses GameState.events_rng for headless reproducibility.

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

# World events from Antigravity (events.json, ~600 entries). Runs alongside
# life and dev events, doesn't replace them.
#
# Antigravity event fields:
#   id (String)               — unique, e.g. "evt_dawn_001"
#   type (String)             — category (expo, tech, life, society, ...)
#   era (String)              — era_dawn / era_8bit / ... or "any"
#   voice (String)            — system / press / world / critic / investor
#   title, text               — heading and body
#   cta_options (Array)       — choices [{label, effect}]
#   context_tags (Array)      — studio composition filter (any_studio / small / large)
#   weight (int, optional)    — 1-10, higher = more likely (default 5)
#   cooldown_weeks (int, opt) — per-event cooldown (default 0)
#
# Spawn balance:
#   - WORLD_EVENT_BASE_RATE roll every WORLD_EVENT_MIN_GAP_WEEKS.
#   - Skip if 3+ events are already pending (no modal spam).
#   - cooldown_weeks is honoured via GameState.world_event_cooldowns.
const WORLD_EVENT_MIN_GAP_WEEKS: int = 6
const WORLD_EVENT_BASE_RATE: float = 0.45
const WORLD_EVENT_PENDING_CAP: int = 3
const WORLD_EVENT_DECISION_DEADLINE_WEEKS: int = 4

# Layer 0 finale notifications ("bleeding"). Anonymous notes from
# data/finale/layer_0_notifications.json. Spawn every LAYER_0_SPAWN_INTERVAL_WEEKS
# while in FinaleState.LAYER_0_BLEEDING. Independent of the regular event streams.
const LAYER_0_NOTIFICATIONS_PATH: String = "res://data/finale/layer_0_notifications.json"
const LAYER_0_SPAWN_INTERVAL_WEEKS: int = 2

# "Era arrived" + "platform retired" moments. When the year flips into a new
# era, fire a one-shot notification so the player feels the world shift. When
# a console enters its obsolete tail, announce it. Debounce on retire to avoid
# spamming if multiple consoles age out the same year.
const CONSOLE_RETIRE_DEBOUNCE_WEEKS: int = 8
const ERA_TRANSITION_DECISION_DEADLINE_WEEKS: int = 6
const CONSOLE_RETIRE_DECISION_DEADLINE_WEEKS: int = 4

# Cached era id between ticks. Empty before the first observation so we don't
# fire a transition on the very first tick of a fresh game.
static var _last_observed_era_id: String = ""
# Week of the last console-retire spawn (debounce key).
static var _last_console_retire_week: int = -10_000
# Console ids we've already announced as retiring, so we don't refire if the
# week-equality check hits twice (e.g. headless advance reruns).
static var _announced_retired_consoles: Dictionary = {}


# Reset transient era/retire trackers on a new game. Called from headless
# harnesses and SaveManager's fresh-game flow.
static func reset_era_trackers() -> void:
	_last_observed_era_id = ""
	_last_console_retire_week = -10_000
	_announced_retired_consoles.clear()


# Main entry: check triggers for every team member. Returns the list of newly
# spawned pending events.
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


# Drain overdue events: deadline passed -> apply the default option.
# resolve() removes the event from GameState.pending_events.
static func apply_default_outcomes() -> void:
	var now: int = TimeManager.current_week
	# Iterate over a copy — resolve mutates the original list.
	for ev in GameState.pending_events.duplicate():
		if int(ev.get("deadline_week", now + 1)) <= now:
			resolve(int(ev.get("id", -1)), String(ev.get("default", "")))
	# Piggy-back on the weekly sweep so we don't need a fresh hook in GameState.
	# Order: era arrival first (the world shifted), then console retire
	# (a casualty of that shift).
	maybe_spawn_era_transition_event(now)
	maybe_spawn_console_retire_event(now)


# Apply the player's choice.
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


# --- Triggers ---

static func _check_burnout(emp: Employee) -> Dictionary:
	if not emp.is_available():
		return {}
	if emp.morale < Employee.LOW_MORALE_THRESHOLD:
		emp.low_morale_streak += 1
	else:
		emp.low_morale_streak = 0
	if emp.low_morale_streak < BURNOUT_LOW_STREAK_THRESHOLD:
		return {}
	# By design: reset streak when an event spawns. If the player picks "talk"
	# and morale stays below LOW_MORALE_THRESHOLD, burnout re-triggers after
	# another BURNOUT_LOW_STREAK_THRESHOLD weeks. That's the intended story
	# ("we talked but the root cause is still there").
	emp.low_morale_streak = 0
	# Try a variation from data/event_flavor.json (deterministic by
	# _hash(emp.id) % variations). Falls back to plain text if missing.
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
	# Checked once a year on the employee's "anniversary" week, derived from
	# emp.id so it's reproducible.
	var year_anchor: int = int(_hash(emp.id) % TimeManager.WEEKS_PER_YEAR)
	if int(TimeManager.current_week % TimeManager.WEEKS_PER_YEAR) != year_anchor:
		return {}
	if GameState.events_rng.randf() >= PARENTAL_CHANCE_PER_YEAR:
		return {}
	var weeks: int = GameState.events_rng.randi_range(PARENTAL_LEAVE_MIN_WEEKS, PARENTAL_LEAVE_MAX_WEEKS)
	# Flavor variation with plain-text fallback.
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
	# Annual check — same anchor as parental but shifted so they don't collide.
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
	# Flavor variation with plain-text fallback.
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


# --- Choice application ---

static func _apply_choice(ev: Dictionary, choice: Dictionary) -> void:
	# Dev-events first — flagged by ev["dev_event"]=true with their own type set
	# from data/dev_events.json. Dispatching here keeps us decoupled from the
	# exact list of types.
	if bool(ev.get("dev_event", false)):
		DirectorEvents.apply_dev_choice(ev, String(choice.get("key", "")))
		return
	# World events (ev["world_event"]=true). Minimal layer: numeric effects from
	# WORLD_EVENT_EFFECT_MAP; unknown effects stay narrative-only (log entry,
	# no money / morale change).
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
		# Director events.
		"market_downturn", "lawsuit", "talent_poach", "angel_investor", "genre_hype_wave", "expo_opportunity":
			DirectorEvents.apply_choice(ev, String(choice.get("key", "")))
		# Endgame.
		"campaign_complete":
			EndgameManager.apply_campaign_complete(String(choice.get("key", "")))
		# Meta finale.
		"meta_finale_started":
			FinaleManager.apply_choice(ev, String(choice.get("key", "")))
		# Soft bankruptcy.
		"crisis":
			CrisisManager.apply_choice(ev, String(choice.get("key", "")))
		# Publisher contracts.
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
			# Leaving the studio. Extra effects (project hit, team morale) are
			# handled inside remove_employee's departure shock.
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
	# Simple stable hash for the employee's year_anchor. Folds every character
	# so close ids like starter_1 / starter_2 don't collide on the anchor.
	var h: int = 0
	for c in s:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return h


# --- Flavor variations ---
# For life events the variation is picked deterministically from employee_id —
# the same employee always gets the same voice across runs, different employees
# get different voices. Returns {} when the flavor file or key is missing so
# the in-code fallback kicks in.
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


# ---------------------------------------------------------------------------
# Layer 0 finale notifications ("bleeding"). Called from GameState._on_week_tick
# every LAYER_0_SPAWN_INTERVAL_WEEKS. Reads data/finale/layer_0_notifications.json
# directly via FileAccess. TODO: bring this into ContentLoader.
# ---------------------------------------------------------------------------

# Lazy-loaded cache of notifications.
static var _layer_0_notifications: Array = []
static var _layer_0_notifications_loaded: bool = false

# Called from GameState._on_week_tick while finale_layer == LAYER_0_BLEEDING.
# finale_layer is the canonical layered enum; LAYER_0_BLEEDING == 1.
static func maybe_spawn_layer_0_notification() -> void:
	if GameState.finale_layer != 1:  # 1 = FinaleStateConst.FinaleState.LAYER_0_BLEEDING
		return

	# Once per LAYER_0_SPAWN_INTERVAL_WEEKS.
	if TimeManager.current_week % LAYER_0_SPAWN_INTERVAL_WEEKS != 0:
		return

	_spawn_layer_0_notification()


# Pick a random bleeding_N entry and push it into pending_events.
static func _spawn_layer_0_notification() -> void:
	var items: Array = _load_layer_0_notifications()
	if items.is_empty():
		return
	var idx: int = GameState.events_rng.randi() % items.size()
	var item: Dictionary = items[idx]
	# Build an event dict compatible with the pending_events pipeline.
	# voice_anon: true — UI hides the source icon.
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


# Lazy-load and cache notifications from data/finale/layer_0_notifications.json.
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


# ---------------------------------------------------------------------------
# Era arrival moments + console retire flavor. Both spawn lightweight
# "click to acknowledge" events — the player isn't deciding anything, these
# exist so the world doesn't silently roll over a meaningful threshold.
# Hooked from GameState._on_week_tick alongside the other maybe_spawn_* calls.
# ---------------------------------------------------------------------------

# Watch the current year for an era flip. The first observation in a session
# only anchors the era — we don't fire a transition for the starting epoch
# (HUD already shows it).
static func maybe_spawn_era_transition_event(_week: int) -> void:
	var year: int = TimeManager.get_year()
	if _last_observed_era_id == "":
		# First observation: silently anchor.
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
# this is a moment, not a choice. The tagline from data/eras.json carries the
# era voice so the copy reads natural even though the wrapper is procedural.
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


# Walk the console roster; for any console that just entered its first year
# past obsolete_year, fire a "platform retired" note. Debounced across weeks so
# multiple consoles aging out the same year don't double-toast.
static func maybe_spawn_console_retire_event(_week: int) -> void:
	var current_year: int = TimeManager.get_year()
	var current_week: int = TimeManager.current_week
	if current_week - _last_console_retire_week < CONSOLE_RETIRE_DEBOUNCE_WEEKS:
		return
	# Don't pile on top of life/world events.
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
		# Skip consoles the player never lived through.
		if release_year > current_year:
			continue
		_announced_retired_consoles[id_str] = current_week
		_last_console_retire_week = current_week
		_spawn_console_retire_event(id_str, console)
		# One retire toast per debounce window.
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
# Antigravity world events (events.json, ~600 entries).
# ---------------------------------------------------------------------------

# Known CTA effects: key = effect field from cta_options, value = dict of numeric
# bonuses/penalties. Unknown effects fall through as "narrative only" — log entry
# without changing money / morale. A short list of known keys keeps the layer
# minimally invasive across hundreds of events.
const WORLD_EVENT_EFFECT_MAP: Dictionary = {
	# Money
	"invest_time_and_money":  {"money": -100.0,  "reputation": 0.5,  "log": "вложили время и деньги"},
	"use_db_tech":            {"money": -300.0,  "tech_bonus": true, "log": "внедрили базу"},
	"buy_console_license":    {"money": -400.0,  "log": "лицензия консоли"},
	"localize_europe":        {"money": -150.0,  "reputation": 1.0,  "log": "перевод на европейские"},
	"discount_offer":         {"money": -200.0,  "log": "оптовая скидка"},
	"sell_parts":             {"money": 200.0,   "log": "продали излишки"},
	# Reputation
	"share_scheme":           {"reputation": 1.5, "log": "поделились схемой"},
	"demo_game":              {"reputation": 1.0, "hype": 3.0, "log": "публичная демонстрация"},
	"support_tabletop":       {"money": -100.0, "reputation": 0.5, "log": "поддержали энтузиастов"},
	# Ignore / decline
	"ignore":                 {"log": "проигнорировали"},
	"skip_db_tech":           {"log": "посчитали избыточным"},
	"stay_arcade":            {"log": "остались на аркадах"},
	"ignore_tabletop":        {"log": "сочли глупой забавой"},
	"local_focus":            {"log": "сосредоточились на внутреннем"},
}


# Main entry. Picks a world event from AntigravityContent and spawns it.
# Called every week tick from GameState. No-ops when:
#   - AntigravityContent isn't ready;
#   - pending_events.size() >= WORLD_EVENT_PENDING_CAP;
#   - less than WORLD_EVENT_MIN_GAP_WEEKS since the last world event;
#   - RNG roll < WORLD_EVENT_BASE_RATE.
static func maybe_spawn_world_event() -> void:
	# AntigravityContent is an autoload (/root/<name>); silently skip if it's
	# not ready or unhealthy.
	var content: Node = _get_antigravity_content()
	if content == null:
		return
	if not bool(content.call("is_loaded")):
		return
	# Pending cap.
	if GameState.pending_events.size() >= WORLD_EVENT_PENDING_CAP:
		return
	# Global gap between world events.
	var weeks_since: int = TimeManager.current_week - GameState.last_world_event_week
	if weeks_since < WORLD_EVENT_MIN_GAP_WEEKS:
		return
	# Spawn chance.
	var rng_seed_offset: int = 0x4076E7
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.events_rng.seed ^ rng_seed_offset ^ TimeManager.current_week
	if rng.randf() >= WORLD_EVENT_BASE_RATE:
		return
	# Pick from the current era. _pick_world_event honours cooldowns.
	var era_id: String = String(EraManager.current_era().get("id", ""))
	var picked: Dictionary = _pick_world_event(content, era_id, rng)
	if picked.is_empty():
		return
	_spawn_world_event(picked)


# Get the AntigravityContent autoload node. Null if it's not ready or absent.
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


# Pick an event: filtered by era + cooldown_weeks, weighted by RNG.
# Returns {} on an empty pool.
static func _pick_world_event(content: Node, era_id: String, rng: RandomNumberGenerator) -> Dictionary:
	var events_arr: Array = content.get("events")
	if events_arr.is_empty():
		return {}
	var current_week: int = TimeManager.current_week
	# Build weighted candidate pool. weight: 1-10 (default 5); probability = w / total_w.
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


# Spawn a world event into GameState.pending_events, normalizing the fields to
# the rest of the manager's format (id, options, default, deadline_week, summary).
# The world_event:true marker makes _apply_choice dispatch to _apply_world_choice.
static func _spawn_world_event(ev: Dictionary) -> void:
	var current_week: int = TimeManager.current_week
	var ag_id: String = String(ev.get("id", ""))
	var title: String = String(ev.get("title", ""))
	var text: String = String(ev.get("text", ""))
	var voice: String = String(ev.get("voice", "world"))
	# Placeholder substitution (studio name dynamic, others static for now).
	var placeholders: Dictionary = {
		"title": title,
		"cost": "",
		"employee": GameState.team[0].employee_name if GameState.team.size() > 0 else "",
		"studio": GameState.studio_name,
	}
	text = _substitute_world_placeholders(text, placeholders)
	# Convert cta_options to our options format. Auto-generate one if missing.
	var raw_options: Array = ev.get("cta_options", [])
	var options_out: Array = []
	for raw in raw_options:
		if not raw is Dictionary:
			continue
		var label_raw: Variant = raw.get("label", "")
		var effect_raw: Variant = raw.get("effect", "ignore")
		var label: String = "" if label_raw == null else _substitute_world_placeholders(str(label_raw), placeholders)
		var effect: String = "ignore" if effect_raw == null else String(effect_raw)
		# key = effect (stable across runs)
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
	# Build the final event dict.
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
	# Register cooldown: next opportunity at current_week + cooldown_weeks.
	var cooldown: int = int(ev.get("cooldown_weeks", 0))
	if ag_id != "" and cooldown > 0:
		GameState.world_event_cooldowns[ag_id] = current_week + cooldown


# Apply the player's world-event choice. Effects come from WORLD_EVENT_EFFECT_MAP
# keyed by effect; unknown effects stay narrative-only (log entry, no mutation).
static func _apply_world_choice(ev: Dictionary, choice: Dictionary) -> void:
	var effect_key: String = String(choice.get("effect", choice.get("key", "ignore")))
	var ag_id: String = String(ev.get("world_event_id", ""))
	var effects: Dictionary = WORLD_EVENT_EFFECT_MAP.get(effect_key, {})
	# Numeric effects.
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
		# HypeManager only exposes a private _set_hype. Minimally invasive:
		# move GameState.hype directly and emit, rather than expanding the public
		# API for hundreds of events with ad-hoc semantics.
		var dh: float = float(effects["hype"])
		if not is_zero_approx(dh):
			GameState.hype = clampf(GameState.hype + dh, 0.0, 100.0)
			GameState.hype_changed.emit(GameState.hype, dh, "мировое событие %s" % ag_id)
	# Outcome log for UI / event_log.
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_resolved",
		"world_event": true,
		"world_event_id": ag_id,
		"choice": effect_key,
		"summary": String(effects.get("log", "")) if not effects.is_empty() else "нарративный исход",
	})


# Substitute the {title}/{cost}/{employee}/{studio} placeholders.
static func _substitute_world_placeholders(text: String, placeholders: Dictionary) -> String:
	var out: String = text
	for key in placeholders.keys():
		out = out.replace("{" + str(key) + "}", str(placeholders[key]))
	return out
