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
const ProjectPosterScript := preload("res://scripts/ui/studio_scene/project_poster.gd")

const ZOOM_MIN: float = 0.5
const ZOOM_MAX: float = 2.5
const ZOOM_STEP_KEY: float = 0.1
const ZOOM_STEP_WHEEL: float = 0.15
const ZOOM_SAVE_DEBOUNCE: float = 0.5
const ERA_CROSSFADE_SEC: float = 0.8
const REVEAL_SEC: float = 0.45
# Pulse-line refresh cadence matches the legacy room (every ~3 work ticks)
# so the player sees a breathing project status without flicker.
const PULSE_LINE_EVERY_TICKS: int = 3
# Poster hide sequence after release: a beat of celebration, then a soft fade.
const POSTER_HIDE_DELAY_SEC: float = 1.5
const POSTER_HIDE_FADE_SEC: float = 0.6
const POSTER_REVEAL_FADE_SEC: float = 0.4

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
var _project_poster: Control = null
# Counts work ticks between pulse-line refreshes; the line speaks in plain
# language ("↑Арт ↓Дизайн") and would jitter if updated every tick.
var _pulse_line_tick_counter: int = 0
# Local RNG for poster pulse-line variation; seeded so etalon-diff runs stay
# reproducible across reruns of the same save.
var _poster_rng := RandomNumberGenerator.new()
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
	# Poster lifecycle: reveal on start, refresh on progress, hide after release.
	# Kept separate from pose updates so each handler has one job.
	GameState.project_started.connect(_on_project_started_poster)
	GameState.project_progressed.connect(_on_project_progressed_poster)
	GameState.project_released.connect(_on_project_released_poster)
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

	# Project poster: a hosted Control on the right wall, between the shelf and
	# the cork board. The registry owns its slot; this root owns the pixels.
	_poster_rng.seed = 0xB051E2A
	_project_poster = ProjectPosterScript.new()
	_project_poster.name = "ProjectPoster"
	_project_poster.gui_input.connect(_on_poster_gui_input)
	add_child(_project_poster)
	_register_poster_hosted()

	_zoom_indicator = Label.new()
	_zoom_indicator.name = "ZoomIndicator"
	_zoom_indicator.add_theme_font_size_override("font_size", 12)
	_zoom_indicator.modulate.a = 0.0
	add_child(_zoom_indicator)

	call_deferred("_on_resized")
	# If a project is already active when the scene mounts (mid-game save load
	# or era cross-fade reseating), reveal the poster without waiting for the
	# next project_started signal — otherwise the player loses the cue.
	if GameState.has_active_project():
		call_deferred("_reveal_project_poster")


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
	# Workstation count grows with the studio: the era baseline (garage = 3)
	# extends when the team is larger, so nobody is ever left standing.
	var seat_count: int = maxi(EraSceneSpecs.base_seat_count(era_id), mini(GameState.team.size(), 6))
	EraSceneSpecs.populate(_registry, era_id, seat_count)
	var renderer := StudioSceneRenderer.new()
	renderer.name = "SceneRenderer"
	renderer.registry = _registry
	renderer.palette = EraSceneSpecs.palette_for(era_id)
	renderer.era_id = era_id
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
	# Six seats maximum; the desk lookup below is the real gate (desk count
	# follows the era baseline + team size in _build_scene).
	for i in mini(team.size(), 6):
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
			# Hash, not randf: micro-life stays desynced per person AND every
			# frame of the etalon-diff gate is reproducible.
			"phase": float(abs(hash(emp.id)) % 628) / 100.0,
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


# --- Project poster wiring -------------------------------------------------

func _register_poster_hosted() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if _registry == null:
		return
	# WALLS band keeps the poster behind avatars and quality-tick effects but
	# in front of the wall plane itself — matches the legacy depth layering.
	var poster_obj := RoomRegistry.RoomObject.new()
	poster_obj.type = "poster_project"
	poster_obj.slot = "right-wall"
	poster_obj.wall = "right"
	poster_obj.band = RoomRegistry.Band.WALLS
	poster_obj.hosted = _project_poster
	_registry.add(poster_obj)


func _on_poster_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			project_poster_clicked.emit()
			get_viewport().set_input_as_handled()


func _on_project_started_poster(_project) -> void:
	_reveal_project_poster()
	# Prime the pulse-line counter so the first tick after start refreshes
	# the line — the player should see the project breathe immediately.
	_pulse_line_tick_counter = PULSE_LINE_EVERY_TICKS - 1
	_refresh_poster_progress()


func _on_project_progressed_poster(_project) -> void:
	_refresh_poster_progress()


func _on_project_released_poster(_released_game) -> void:
	_hide_project_poster_delayed()


func _reveal_project_poster() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	_relayout_hosted()
	if _project_poster.has_method("refresh_from_state"):
		_project_poster.refresh_from_state()
	# A pending hide-timer from a previous release would re-hide the poster
	# the moment we revealed it; cancel before fading in.
	if _project_poster.has_meta("hide_timer"):
		var t: Variant = _project_poster.get_meta("hide_timer")
		if t != null and t is SceneTreeTimer:
			# SceneTreeTimer has no cancel API — clear the meta and the
			# guarded callback (see _do_hide_project_poster) will no-op.
			pass
		_project_poster.remove_meta("hide_timer")
	_project_poster.set_meta("hide_armed", false)
	_project_poster.mouse_filter = Control.MOUSE_FILTER_STOP
	# Tween bound to the poster node itself: if the scene is freed mid-fade
	# the captured `self` here is the poster, which survives era cross-fade.
	var tw: Tween = _project_poster.create_tween()
	tw.tween_property(_project_poster, "modulate:a", 1.0, POSTER_REVEAL_FADE_SEC)


func _refresh_poster_progress() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	# Dominant stage drives the bottom strip colour.
	if _project_poster.has_method("refresh_stage_strip"):
		_project_poster.refresh_stage_strip()
	# Mini-bar fills tween towards the current per-stage progress.
	var progresses: Dictionary = {}
	for stage in Project.STAGES:
		progresses[stage] = float(project.progress.get(stage, 0.0))
	if _project_poster.has_method("set_stage_progress"):
		_project_poster.set_stage_progress(progresses)
	# Hot-stage ring follows whichever stage is leading quality_per_tick.
	if _project_poster.has_method("set_hot_stage"):
		var hot: String = DevelopmentSim.hottest_stage(project, GameState.team)
		_project_poster.set_hot_stage(hot)
	# Pulse-line refreshes every ~3 ticks so the change reads as a sentence,
	# not as flicker. Plain language + colour: green flow, amber mix, red stall.
	_pulse_line_tick_counter += 1
	if _pulse_line_tick_counter < PULSE_LINE_EVERY_TICKS:
		return
	_pulse_line_tick_counter = 0
	_refresh_poster_pulse_line(project)


func _refresh_poster_pulse_line(project: Project) -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not _project_poster.has_method("set_pulse_line"):
		return
	var team: Array[Employee] = GameState.team
	var health: Dictionary = DevelopmentSim.stage_health(project, team)
	var hot_stages: Array[String] = []
	var cold_stages: Array[String] = []
	for stage in Project.STAGES:
		var label: String = String(health.get(stage, {}).get("label", "warm"))
		if label == "hot":
			hot_stages.append(stage)
		elif label == "cold":
			cold_stages.append(stage)
	var line_text: String = ""
	var line_color: Color = Colors.INK_SOFT
	if hot_stages.is_empty() and cold_stages.is_empty():
		var phrases: Array[String] = ["В потоке", "Идёт ровно", "Темп ровный"]
		line_text = phrases[_poster_rng.randi() % phrases.size()]
		line_color = Colors.LIME_2
	elif not hot_stages.is_empty() and cold_stages.is_empty():
		line_text = "↑ %s тащит" % _stage_label_ru(hot_stages[0])
		line_color = Colors.LIME_2
	elif not cold_stages.is_empty() and hot_stages.is_empty():
		line_text = "↓ %s буксует" % _stage_label_ru(cold_stages[0])
		line_color = Colors.MAGENTA_2
	else:
		# 120 px is too narrow for two full sentences — use short arrows.
		line_text = "↑%s ↓%s" % [_stage_label_ru(hot_stages[0]), _stage_label_ru(cold_stages[0])]
		line_color = Colors.MUSTARD_2
	_project_poster.set_pulse_line(line_text, line_color)


func _stage_label_ru(stage: String) -> String:
	match stage:
		"design": return "Дизайн"
		"code":   return "Код"
		"art":    return "Арт"
		"sound":  return "Звук"
		_:        return stage


func _hide_project_poster_delayed() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	# A SceneTreeTimer never blocks the main thread and never holds a hard
	# ref to the scene — exactly what the celebration beat wants. The guard
	# token below lets a re-reveal during the wait cancel this scheduled hide.
	_project_poster.set_meta("hide_armed", true)
	var t: SceneTreeTimer = get_tree().create_timer(POSTER_HIDE_DELAY_SEC)
	_project_poster.set_meta("hide_timer", t)
	t.timeout.connect(_do_hide_project_poster)


func _do_hide_project_poster() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	# A new project may have started mid-wait — in that case _reveal_*
	# cleared the armed flag and we must not punch a hole in the visible
	# poster.
	if not bool(_project_poster.get_meta("hide_armed", false)):
		return
	_project_poster.set_meta("hide_armed", false)
	# Tween bound to the poster itself for the same lambda-capture reason.
	var tw: Tween = _project_poster.create_tween()
	tw.tween_property(_project_poster, "modulate:a", 0.0, POSTER_HIDE_FADE_SEC)
	tw.tween_callback(func() -> void:
		if _project_poster != null and is_instance_valid(_project_poster):
			_project_poster.mouse_filter = Control.MOUSE_FILTER_IGNORE)


func _on_resized() -> void:
	_relayout_drop_zone()
	_relayout_hosted()
	_relayout_zoom_indicator()
	_request_redraw()


# Hosted Controls (right now: the project poster) anchor through registry
# slots, but their pixel rect comes from the renderer's wall geometry.
# Recompute every resize so the poster never floats off the wall.
func _relayout_hosted() -> void:
	if _renderer == null or not is_instance_valid(_renderer):
		return
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	_renderer.refresh_geometry()
	# Right wall, between the vinyl shelf (u≈0.63±0.085 → ≤0.715) and the
	# cork board (u≈0.88±0.055 → ≥0.825). u=0.77 ± 0.05 sits in the gap.
	# v=0.38 ± 0.10 keeps it above the corkboard and away from the seam.
	var quad: PackedVector2Array = _renderer.wall_rect("right", Vector2(0.77, 0.38), 0.05, 0.10)
	var bbox: Rect2 = Rect2(quad[0], Vector2.ZERO)
	for p in quad:
		bbox = bbox.expand(p)
	# The poster's intrinsic size is its design size; we centre that rect
	# inside the wall bbox so the sticker reads as a flat plaque, not a
	# stretched parallelogram. Layout pivots around centre for hover scale.
	var target_size: Vector2 = _project_poster.size
	if target_size == Vector2.ZERO:
		target_size = Vector2(120, 102)
	_project_poster.position = bbox.position + (bbox.size - target_size) * 0.5
	_project_poster.pivot_offset = target_size / 2.0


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
	# Re-host the poster too — the new era's registry must own its slot or
	# get_project_poster() would silently return null after the fade.
	_register_poster_hosted()
	_relayout_hosted()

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
