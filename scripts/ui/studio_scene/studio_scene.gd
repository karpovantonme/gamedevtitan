class_name StudioScene
extends Control

# Green-field studio room: the registry-driven replacement for StudioRoom's
# visual assembly. Implements the same external contract (see the Поток 0
# inventory in the vault): two signals out, two public methods, the same
# GameState/TimeManager subscriptions, wheel/Ctrl zoom with persistence and
# the DnD hire zone. Data and managers are untouched — only how the scene
# draws changed.
#
# Architecture: ONE RoomRegistry per era owns everything visible; ONE
# StudioSceneRenderer paints it in a deterministic pass. People are registry
# objects hit-tested by this root — there are no Button avatars, so the
# "global animator steals alpha every frame" class of bug cannot recur.
# Era switch cross-fades two renderer instances (the proven double-overlay
# pattern for draw-based content).

signal employee_clicked(employee_id: String)
signal project_poster_clicked()

const HiringDropZoneScript := preload("res://scripts/ui/hiring/hiring_drop_zone.gd")

const ZOOM_MIN: float = 0.5
const ZOOM_MAX: float = 2.5
const ZOOM_STEP_KEY: float = 0.1
const ZOOM_STEP_WHEEL: float = 0.15
const ZOOM_SAVE_DEBOUNCE: float = 0.5
const ERA_CROSSFADE_SEC: float = 0.8
const REVEAL_SEC: float = 0.45

var _registry: RoomRegistry = null
var _renderer: StudioSceneRenderer = null
# Live only during an era cross-fade.
var _renderer_old: StudioSceneRenderer = null
var _drawn_era_id: String = ""

var _user_zoom: float = 1.0
var _zoom_indicator: Label = null
var _zoom_indicator_tween: Tween = null
var _zoom_save_timer: Timer = null

var _hire_drop_zone: Control = null
var _ambient_timer: Timer = null
var _ambient_time: float = 0.0
var _hovered_employee: String = ""
var _seen_emp_ids: Array[String] = []
# Person objects mid-reveal: emp_id -> elapsed seconds. Deterministic ramp in
# _process (not tweens): a dead tween must never be able to hide the team.
var _revealing: Dictionary = {}
var _geometry_checked: bool = false


func _ready() -> void:
	clip_contents = true
	custom_minimum_size = Vector2(360, 320)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_load_zoom_from_settings()
	_build_scene(_current_era_id())
	_sync_people(false)

	GameState.team_changed.connect(_on_team_changed)
	GameState.employee_left.connect(_on_employee_left)
	GameState.morale_changed.connect(_on_morale_changed)
	GameState.project_started.connect(_on_project_state_changed)
	GameState.project_released.connect(_on_project_state_changed)
	if GameState.has_signal("burnout_started"):
		GameState.burnout_started.connect(_on_burnout_changed)
	if GameState.has_signal("employee_returned"):
		GameState.employee_returned.connect(_on_burnout_changed)
	TimeManager.tick.connect(_on_week_tick)
	resized.connect(_on_resized)

	_ambient_timer = Timer.new()
	_ambient_timer.wait_time = 0.1
	_ambient_timer.autostart = true
	_ambient_timer.timeout.connect(_on_ambient_tick)
	add_child(_ambient_timer)

	_zoom_save_timer = Timer.new()
	_zoom_save_timer.one_shot = true
	_zoom_save_timer.wait_time = ZOOM_SAVE_DEBOUNCE
	_zoom_save_timer.timeout.connect(_flush_zoom_to_settings)
	add_child(_zoom_save_timer)

	_hire_drop_zone = HiringDropZoneScript.new()
	_hire_drop_zone.name = "HireDropZone"
	_hire_drop_zone.candidate_dropped.connect(_on_dnd_candidate_dropped)
	add_child(_hire_drop_zone)
	# The zone is a hosted registry object: the registry owns its placement.
	var zone_obj := RoomRegistry.RoomObject.new()
	zone_obj.type = "drop_zone"
	zone_obj.slot = "hire"
	zone_obj.band = RoomRegistry.Band.EFFECTS
	zone_obj.hosted = _hire_drop_zone
	_registry.add(zone_obj)

	_zoom_indicator = Label.new()
	_zoom_indicator.name = "ZoomIndicator"
	_zoom_indicator.add_theme_font_size_override("font_size", 12)
	_zoom_indicator.modulate.a = 0.0
	add_child(_zoom_indicator)

	call_deferred("_on_resized")


# --- Contract surface ------------------------------------------------------

# Training feedback: a "★" rises above the trained person (same beat the old
# room had). Stage colour comes from the DS palette.
func on_employee_trained(emp_id: String, stage: String) -> void:
	var person := _person_for(emp_id)
	if person == null:
		return
	_spawn_overhead_glyph(person, "star", Colors.for_stage(stage))


# The project poster ships in the poster commit of this rebuild; until the
# default flips to the new scene this returns null and the only caller
# (shelf thumbnail animation) null-checks.
func get_project_poster() -> Control:
	var poster := _registry.get_object("poster_project", "right-wall")
	return poster.hosted if poster != null else null


# --- Scene building --------------------------------------------------------

func _current_era_id() -> String:
	var era: Dictionary = EraManager.current_era()
	return String(era.get("id", "era_dawn"))


func _build_scene(era_id: String) -> void:
	_registry = RoomRegistry.new()
	EraSceneSpecs.populate(_registry, era_id)
	var renderer := StudioSceneRenderer.new()
	renderer.name = "SceneRenderer"
	renderer.registry = _registry
	renderer.palette = EraSceneSpecs.palette_for(era_id)
	renderer.user_zoom = _user_zoom
	renderer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_renderer = renderer
	_drawn_era_id = era_id
	add_child(renderer)
	move_child(renderer, 0)


func _person_for(emp_id: String) -> RoomRegistry.RoomObject:
	for obj in _registry.all_objects():
		if obj.employee_id == emp_id:
			return obj
	return null


func _seat_index_taken(idx: int) -> bool:
	return _registry.get_object("person", "seat-%d" % idx) != null


# Builds/updates person objects from GameState.team. Seats hand out their
# anchor through the desk record (furniture anchors, not bare tiles).
func _sync_people(animate_new: bool) -> void:
	var team: Array = GameState.team
	for i in mini(team.size(), EraSceneSpecs.SEAT_TILES.size()):
		var emp: Employee = team[i]
		if _person_for(emp.id) != null:
			continue
		var slot: String = "seat-%d" % i
		if _registry.get_object("person", slot) != null:
			continue
		var desk := _registry.get_object("desk", slot)
		if desk == null:
			continue
		var person := RoomRegistry.RoomObject.new()
		person.type = "person"
		person.slot = slot
		person.band = RoomRegistry.Band.FLOOR_OBJECTS
		person.tile = EraSceneSpecs.seat_anchor(desk.tile)
		person.layer = 0  # behind the desk drawn at layer 1 on the same seat
		person.employee_id = emp.id
		person.draw = ScenePeople.draw_person
		person.anim = {
			"archetype": ScenePeople.archetype_for_id(emp.id),
			"phase": randf() * TAU,
			"pose": _current_pose(),
			"morale": emp.morale,
			"burnout": emp.burnout_active,
			"reveal": 0.0 if animate_new else 1.0,
			"base_lift": EraSceneSpecs.SEAT_BASE_LIFT,
		}
		_registry.add(person)
		if animate_new:
			_revealing[emp.id] = 0.0
		if not _seen_emp_ids.has(emp.id):
			_seen_emp_ids.append(emp.id)
		if animate_new:
			_spawn_overhead_glyph(person, "plus", Color("#8A5AB8"))
	_registry.mark_dirty()
	_request_redraw()


func _current_pose() -> String:
	return "working" if GameState.has_active_project() else "idle"


# --- Signal handlers -------------------------------------------------------

func _on_team_changed() -> void:
	_sync_people(true)


func _on_employee_left(employee: Employee, _reason: String) -> void:
	var person := _person_for(employee.id)
	if person == null:
		return
	# Reverse reveal, then drop the record (and with it any shadow/badge).
	_revealing.erase(employee.id)
	person.anim["leaving"] = true
	_seen_emp_ids.erase(employee.id)


func _on_morale_changed(employee: Employee, _delta: float, _reason: String) -> void:
	var person := _person_for(employee.id)
	if person != null:
		person.anim["morale"] = employee.morale
		_request_redraw()


func _on_burnout_changed(employee: Employee) -> void:
	var person := _person_for(employee.id)
	if person == null:
		return
	person.anim["burnout"] = employee.burnout_active
	_request_redraw()


func _on_project_state_changed(_payload = null) -> void:
	var pose: String = _current_pose()
	for obj in _registry.all_objects():
		if obj.type == "person":
			obj.anim["pose"] = pose
	_request_redraw()


func _on_week_tick(_week: int) -> void:
	var era_now: String = _current_era_id()
	if era_now != _drawn_era_id and _renderer_old == null:
		_start_era_crossfade(era_now)


func _on_dnd_candidate_dropped(candidate_id: String) -> void:
	# HiringManager.hire() already ran inside the drop zone; team_changed
	# does the seating. This hook stays for parity with the old room's log.
	push_warning("StudioScene: hired %s via DnD" % candidate_id)


func _on_resized() -> void:
	_relayout_drop_zone()
	_relayout_zoom_indicator()
	_request_redraw()


# --- Era cross-fade (double overlay) ---------------------------------------

func _start_era_crossfade(new_era_id: String) -> void:
	_renderer_old = _renderer
	var people_anim: Dictionary = {}
	for obj in _registry.all_objects():
		if obj.type == "person":
			people_anim[obj.slot] = {"anim": obj.anim.duplicate(), "emp": obj.employee_id}
	_build_scene(new_era_id)
	# Re-seat the same people in the new era's registry, state intact.
	for slot in people_anim.keys():
		var desk := _registry.get_object("desk", slot)
		if desk == null:
			continue
		var person := RoomRegistry.RoomObject.new()
		person.type = "person"
		person.slot = slot
		person.band = RoomRegistry.Band.FLOOR_OBJECTS
		person.tile = EraSceneSpecs.seat_anchor(desk.tile)
		person.layer = 0
		person.employee_id = String(people_anim[slot]["emp"])
		person.draw = ScenePeople.draw_person
		person.anim = people_anim[slot]["anim"]
		person.anim["base_lift"] = EraSceneSpecs.SEAT_BASE_LIFT
		_registry.add(person)
	# Re-host the drop zone in the new registry.
	var zone_obj := RoomRegistry.RoomObject.new()
	zone_obj.type = "drop_zone"
	zone_obj.slot = "hire"
	zone_obj.band = RoomRegistry.Band.EFFECTS
	zone_obj.hosted = _hire_drop_zone
	_registry.add(zone_obj)

	_renderer.modulate.a = 0.0
	move_child(_renderer, _renderer_old.get_index() + 1)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_renderer, "modulate:a", 1.0, ERA_CROSSFADE_SEC)
	tw.tween_property(_renderer_old, "modulate:a", 0.0, ERA_CROSSFADE_SEC)
	tw.chain().tween_callback(_finalize_era_crossfade)


func _finalize_era_crossfade() -> void:
	if _renderer_old != null and is_instance_valid(_renderer_old):
		_renderer_old.queue_free()
	_renderer_old = null


# --- Per-frame state -------------------------------------------------------

func _process(delta: float) -> void:
	if _revealing.is_empty() and not _has_leaving():
		return
	var done: Array[String] = []
	for emp_id in _revealing.keys():
		var t: float = float(_revealing[emp_id]) + delta
		_revealing[emp_id] = t
		var person := _person_for(emp_id)
		if person != null:
			person.anim["reveal"] = clampf(t / REVEAL_SEC, 0.0, 1.0)
		if t >= REVEAL_SEC:
			done.append(emp_id)
	for emp_id in done:
		_revealing.erase(emp_id)
	# Leaving people fade out on the same deterministic ramp, then unregister.
	for obj in _registry.all_objects().duplicate():
		if obj.type == "person" and obj.anim.get("leaving", false):
			var rev: float = float(obj.anim.get("reveal", 1.0)) - delta / REVEAL_SEC
			if rev <= 0.0:
				_registry.remove("person", obj.slot)
			else:
				obj.anim["reveal"] = rev
	_request_redraw()


func _has_leaving() -> bool:
	for obj in _registry.all_objects():
		if obj.type == "person" and obj.anim.get("leaving", false):
			return true
	return false


func _on_ambient_tick() -> void:
	_ambient_time += 0.1
	if _renderer != null:
		_renderer.ambient_time = _ambient_time
	if _renderer_old != null and is_instance_valid(_renderer_old):
		_renderer_old.ambient_time = _ambient_time
	_tick_effects(0.1)
	_request_redraw()
	if not _geometry_checked and OS.is_debug_build():
		_geometry_checked = true
		call_deferred("debug_assert_geometry")
		call_deferred("_debug_dump_people")


# Temporary boot diagnostics for the rebuild pass (alpha-poller discipline:
# created / created-but-hidden / created-and-overwritten are different bugs).
func _debug_dump_people() -> void:
	var team_n: int = GameState.team.size()
	var persons: Array[String] = []
	for obj in _registry.all_objects():
		if obj.type == "person":
			persons.append("%s reveal=%.2f rect=%s" % [obj.slot, float(obj.anim.get("reveal", -1.0)), obj.last_rect])
	print("[StudioScene] team=%d persons=[%s]" % [team_n, ", ".join(persons)])


func _request_redraw() -> void:
	if _renderer != null:
		_renderer.queue_redraw()
	if _renderer_old != null and is_instance_valid(_renderer_old):
		_renderer_old.queue_redraw()


# --- Input: zoom + person hit-testing --------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			match mb.button_index:
				MOUSE_BUTTON_WHEEL_UP:
					_apply_zoom(_user_zoom + ZOOM_STEP_WHEEL)
					get_viewport().set_input_as_handled()
				MOUSE_BUTTON_WHEEL_DOWN:
					_apply_zoom(_user_zoom - ZOOM_STEP_WHEEL)
					get_viewport().set_input_as_handled()
				MOUSE_BUTTON_LEFT:
					var hit: String = _employee_at(mb.position)
					if hit != "":
						employee_clicked.emit(hit)
						get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var over: String = _employee_at((event as InputEventMouseMotion).position)
		if over != _hovered_employee:
			_hovered_employee = over
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if over != "" else Control.CURSOR_ARROW
			_refresh_hover_tooltip()


func _employee_at(point: Vector2) -> String:
	for obj in _registry.clickables_topmost_first():
		if float(obj.anim.get("reveal", 1.0)) > 0.5 and obj.last_rect.has_point(point):
			return obj.employee_id
	return ""


func _refresh_hover_tooltip() -> void:
	if _hovered_employee == "":
		tooltip_text = ""
		return
	var emp: Employee = GameState.find_employee(_hovered_employee)
	tooltip_text = emp.employee_name if emp != null else ""


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if not event is InputEventKey:
		return
	var ke: InputEventKey = event
	if not ke.pressed or ke.echo:
		return
	if ke.ctrl_pressed:
		match ke.keycode:
			KEY_EQUAL, KEY_KP_ADD:
				_apply_zoom(_user_zoom + ZOOM_STEP_KEY)
				get_viewport().set_input_as_handled()
			KEY_MINUS, KEY_KP_SUBTRACT:
				_apply_zoom(_user_zoom - ZOOM_STEP_KEY)
				get_viewport().set_input_as_handled()
			KEY_0, KEY_KP_0:
				_apply_zoom(1.0)
				get_viewport().set_input_as_handled()


func _apply_zoom(new_zoom: float) -> void:
	_user_zoom = clampf(new_zoom, ZOOM_MIN, ZOOM_MAX)
	if _renderer != null:
		_renderer.user_zoom = _user_zoom
	if _renderer_old != null and is_instance_valid(_renderer_old):
		_renderer_old.user_zoom = _user_zoom
	_request_redraw()
	if _zoom_save_timer != null:
		_zoom_save_timer.start()
	_show_zoom_indicator()


func _relayout_zoom_indicator() -> void:
	if _zoom_indicator == null:
		return
	_zoom_indicator.size = Vector2(72, 24)
	_zoom_indicator.position = Vector2(size.x - 80.0, 8.0)


func _show_zoom_indicator() -> void:
	if _zoom_indicator == null:
		return
	_zoom_indicator.text = "%d%%" % int(round(_user_zoom * 100.0))
	_relayout_zoom_indicator()
	if _zoom_indicator_tween != null and _zoom_indicator_tween.is_valid():
		_zoom_indicator_tween.kill()
	_zoom_indicator.modulate.a = 1.0
	_zoom_indicator_tween = create_tween()
	_zoom_indicator_tween.tween_interval(1.5)
	_zoom_indicator_tween.tween_property(_zoom_indicator, "modulate:a", 0.0, 0.4)


func _load_zoom_from_settings() -> void:
	var data: Dictionary = SettingsManager.load_settings()
	_user_zoom = clampf(float(data.get("studio_zoom_level", 1.0)), ZOOM_MIN, ZOOM_MAX)


func _flush_zoom_to_settings() -> void:
	var data: Dictionary = SettingsManager.load_settings()
	data["studio_zoom_level"] = _user_zoom
	SettingsManager.save_settings(data)


func _relayout_drop_zone() -> void:
	if _hire_drop_zone == null or not is_instance_valid(_hire_drop_zone):
		return
	var zone_w: float = clampf(size.x * 0.45, 180.0, 320.0)
	var zone_h: float = 44.0
	_hire_drop_zone.position = Vector2((size.x - zone_w) * 0.5, size.y - zone_h - 8.0)
	_hire_drop_zone.size = Vector2(zone_w, zone_h)


# --- Overhead glyphs (hire "+", training "★") -------------------------------

func _spawn_overhead_glyph(person: RoomRegistry.RoomObject, glyph: String, color: Color) -> void:
	var obj := RoomRegistry.RoomObject.new()
	obj.type = "glyph"
	obj.slot = "%s-%d" % [person.slot, Time.get_ticks_msec()]
	obj.band = RoomRegistry.Band.EFFECTS
	obj.tile = person.tile
	obj.draw = StudioScene._draw_overhead_glyph
	obj.anim = {"glyph": glyph, "color": color, "age": 0.0}
	_registry.add(obj)


func _tick_effects(delta: float) -> void:
	for obj in _registry.all_objects().duplicate():
		if obj.type != "glyph":
			continue
		var age: float = float(obj.anim.get("age", 0.0)) + delta
		if age >= 1.2:
			_registry.remove(obj.type, obj.slot)
		else:
			obj.anim["age"] = age


static func _draw_overhead_glyph(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var age: float = float(obj.anim.get("age", 0.0))
	var alpha: float = clampf(age / 0.3, 0.0, 1.0) if age < 0.5 else clampf((1.2 - age) / 0.7, 0.0, 1.0)
	var color: Color = obj.anim.get("color", Color.WHITE)
	color.a = alpha
	var pos: Vector2 = r.iso_point(obj.tile) + Vector2(0, -r.s(110.0) - r.s(40.0) * (age / 1.2))
	if String(obj.anim.get("glyph", "plus")) == "star":
		var pts := PackedVector2Array()
		for i in 10:
			var ang: float = -PI / 2.0 + TAU * float(i) / 10.0
			var rad: float = r.s(9.0) if i % 2 == 0 else r.s(4.0)
			pts.append(pos + Vector2(cos(ang), sin(ang)) * rad)
		r.draw_colored_polygon(pts, color)
	else:
		r.draw_rect(Rect2(pos - Vector2(r.s(1.5), r.s(7.0)), Vector2(r.s(3.0), r.s(14.0))), color, true)
		r.draw_rect(Rect2(pos - Vector2(r.s(7.0), r.s(1.5)), Vector2(r.s(14.0), r.s(3.0))), color, true)


# --- Dev geometry asserts ---------------------------------------------------

# "Человек ЗА столом, голова НАД монитором" — checked from real frame
# geometry, not intentions. Push_error in dev so the etalon-diff run and
# --test snapshots fail loudly when composition regresses.
func debug_assert_geometry() -> bool:
	var ok: bool = true
	for obj in _registry.all_objects():
		if obj.type != "person":
			continue
		var head: Rect2 = obj.anchors.get("head", Rect2())
		if head.size == Vector2.ZERO:
			continue
		var desk := _registry.get_object("desk", obj.slot)
		if desk == null:
			continue
		var desk_top: Rect2 = desk.anchors.get("desk_top", Rect2())
		var monitor: Rect2 = desk.anchors.get("monitor_top", Rect2())
		if desk_top.size != Vector2.ZERO and head.intersects(desk_top):
			push_error("StudioScene geometry: head inside desk top (%s)" % obj.slot)
			ok = false
		if monitor.size != Vector2.ZERO and head.get_center().y > monitor.position.y:
			push_error("StudioScene geometry: head below monitor top (%s)" % obj.slot)
			ok = false
	return ok
