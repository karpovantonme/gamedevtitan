class_name StudioRoom
extends Control

# Preload hiring drop zone for drag-and-drop.
const HiringDropZoneScript := preload("res://scripts/ui/hiring/hiring_drop_zone.gd")

# Isometric studio room. 2:1 projection, tile_width=80px, tile_depth=40px.
#
# Employee sprite sheets (idle / typing / coffee-sip) are not yet shipped —
# the fallback uses circular SVG avatars (a correct fallback, not a stub).
#
# Work ticks — the headline feature: every game tick a coloured glyph + ×N
# bubble pops above each employee, colour = the current project stage.
#
# Clicking an employee emits employee_clicked(emp_id); the parent UI opens
# the employee modal.

signal employee_clicked(employee_id: String)
# Clicking the project poster opens the project modal.
signal project_poster_clicked()

# Scene is fluid: TILE_W/TILE_D/WALL_HEIGHT are dynamic vars recomputed in
# _draw from _compute_scale(). BASE_* are the minimum values when the Control
# is tiny; IDEAL_* is the target Control size at scale = 1.0. Hybrid: an 11×6
# grid with scale upper-bound 2.2 fills ~85% of a 1280×900 panel.
const BASE_TILE_W: float = 80.0
const BASE_TILE_D: float = 40.0
const BASE_WALL_HEIGHT: float = 180.0
const IDEAL_W: float = 1280.0
const IDEAL_H: float = 900.0
const SCALE_MIN: float = 1.0
const SCALE_MAX: float = 2.2
const FLOOR_TILES_X: int = 11
const FLOOR_TILES_Y: int = 6
# Current draw-time dimensions (recomputed in _draw / iso_point).
var TILE_W: float = BASE_TILE_W
var TILE_D: float = BASE_TILE_D
var WALL_HEIGHT: float = BASE_WALL_HEIGHT
# 6 SEATs on the 11×6 grid. X ∈ {1, 5, 9} gives three lanes of two seats with
# free tiles between rows so furniture and walkways have room.
const SEAT_POSITIONS_DEFAULT: Array[Vector2] = [
	Vector2(1, 1),
	Vector2(5, 1),
	Vector2(9, 1),
	Vector2(1, 4),
	Vector2(5, 4),
	Vector2(9, 4),
]
# Per-era seat layouts. The three live eras share the default for now; per-era
# layouts (matching L/P footprint presets) ship in a follow-up pass once Artdir
# nails down each era's room geometry. Legacy callers keep reading SEAT_POSITIONS
# directly; new logic should read _seat_positions() so per-era seats land cleanly.
# Static var rather than const because referencing another const array inside a
# const dictionary literal can trip Godot 4.6's GUI parser; static var sidesteps
# the issue while preserving the same shape.
static var _seat_positions_per_era: Dictionary = {}
# Source of truth for legacy direct callers (drawer / panels referencing
# StudioRoom.SEAT_POSITIONS). Always equals the default layout.
const SEAT_POSITIONS: Array[Vector2] = SEAT_POSITIONS_DEFAULT

# Per-era footprint masks (FLOOR_TILES_X * FLOOR_TILES_Y bytes, row-major,
# non-zero = tile is in the floor). Empty means "use the full 11x6 rectangle"
# — current behaviour for every live era. Future L/P shapes per era assign a
# non-empty PackedByteArray here. Stored as static var rather than const
# because PackedByteArray() is not a constant expression in Godot 4.6 (the
# GUI parser rejects it even though --check-only / --test let it slip).
static var _footprint_mask_per_era: Dictionary = {}
const WORK_TICK_INTERVAL_WEEKS: int = 1  # one per game tick
const WORK_TICK_LIFETIME: float = 1.4
const WORK_TICK_RISE: float = 60.0

# Render origin (centre of the room top in screen space).
var _origin: Vector2 = Vector2.ZERO

# Avatar controls keyed by employee_id (for click handling and tick anchoring).
var _avatars: Dictionary = {}

# Spawned work-tick controls (for cleanup and animation).
var _ticks: Array = []

# RNG for tick variety and position jitter.
var _rng := RandomNumberGenerator.new()

# Persistent "!" markers above avatars with unresolved life events.
# emp_id -> Control. Cleared on life_event_resolved.
var _life_event_markers: Dictionary = {}

# Tracks team ids so _on_team_changed can distinguish hire/fire from a
# wholesale rebuild — otherwise pop-in fires on everybody on every refresh.
var _seen_emp_ids: Array[String] = []

# 16×16 stage badges in the top-left of each avatar — persistent "team is in
# stage X" indicator. emp_id -> Control, colour = Colors.for_stage().
var _stage_badges: Dictionary = {}
# Last drawn dominant_stage (used to detect change and trigger a fade).
var _last_drawn_stage: String = ""

# Era-specific furniture overlay (teletype / 8-bit CRT / 16-bit colour CRT).
# Drawn as a separate Control over StudioRoom that paints a still-life on
# each desk. On era switch a second overlay is built and cross-faded over
# 0.8s, then the old one is queue_freed.
var _furniture_overlay: Control = null
var _furniture_overlay_next: Control = null  # only active during the cross-fade
var _drawn_era_id: String = ""

# Project poster on the right wall. Fades in on project_started (0.4s) and
# fades out 1.5s after the release celebration (0.6s).
var _project_poster: Control = null

# Ambient animation variables.
# A single _ambient_timer updates every flickering value every ~0.1s. Values
# are read in _draw, where queue_redraw() is also called. No per-element
# Timers.
var _ambient_time: float = 0.0          # accumulating ambient time
# Random phase offsets so the micro-life elements breathe out of step —
# synchronized sinusoids read as "the room is pulsing", not "alive".
var _phase_sun: float = randf() * TAU
var _phase_plant: float = randf() * TAU
var _phase_window: float = randf() * TAU
var _phase_monitor: float = randf() * TAU
# Intro reveal: 1 = base layer veiled, 0 = revealed. Driven by _start_room_intro.
var _intro_curtain_alpha: float = 0.0
# People-reveal timeline; <0 = idle (see _process).
var _intro_people_elapsed: float = -1.0
var _sun_flicker_alpha: float = 1.0     # window-sun alpha (0.85..1.0)
var _plant_sway_angle: float = 0.0      # plant sway angle in radians (±0.035)
var _window_light_alpha: float = 0.0    # floor daylight alpha (0.0..0.08)
var _monitor_flicker: float = 1.0       # monitor modulate multiplier (0.95..1.05)

# Sharp ambient flicker: drops _sun_flicker_alpha briefly every 8–15 s for 0.2 s,
# layered on top of the slow sin-based breathing so the room feels less metronomic
# without requiring a new lamp prop.
const LAMP_FLICKER_MIN_GAP: float = 8.0
const LAMP_FLICKER_MAX_GAP: float = 15.0
const LAMP_FLICKER_DURATION: float = 0.20
const LAMP_FLICKER_DEPTH: float = 0.18  # multiplies sun_flicker_alpha during the dip
var _lamp_flicker_timer: float = 0.0
var _lamp_flicker_next_gap: float = 10.0
var _lamp_flicker_active_left: float = 0.0
var _lamp_flicker_multiplier: float = 1.0   # 1.0 = no flicker, dips to 1.0-DEPTH

# Coffee steam particles: CPUParticles2D spawned over the corner cup, re-anchored
# in _relayout_seats so it tracks zoom/resize. GPUParticles2D is not used —
# project.godot runs the gl_compatibility renderer where GPU particles are unsupported.
var _coffee_steam: CPUParticles2D = null

# TeamBubbles — speech overlay above team members.
# Source: AntigravityContent.get_team_reply(trigger, era).
# _speech_bubbles: emp_id -> Control (active bubble, max one per employee).
# _last_idle_week: week of the last idle trigger (one bubble per 4 weeks).
# _last_salary_bubble_week: week of the last salary_paid bubble.
var _speech_bubbles: Dictionary = {}
var _last_idle_week: int = -99
var _last_salary_bubble_week: int = -99

# Drop zone for drag-and-drop hiring. Created in _ready() and positioned at
# the bottom of the studio. Does not interfere with the avatar AnimationPlayer.
var _hire_drop_zone: Control = null  # HiringDropZone instance

# Focus-shaped development visuals:
#   * `_focus_glow_halos` — per-employee halo pulsing ±10% alpha in the dominant_focus
#     stage colour (FOCUS-driven, not quality-driven). Moving the slider relights
#     the room within one tick.
#   * `_focus_prose_label` — bottom-left ticker that reads the focus profile in plain
#     language; refreshes every PROSE_REFRESH_TICKS ticks while a project is active.
#   * `_task_bubble_chance` — roll inside `_fire_idle_chatter` that swaps a generic
#     chatter line for a project-specific task line built at runtime from the dominant
#     focus stage + era.
var _focus_glow_halos: Dictionary = {}     # emp_id → Control halo, lives next to _stage_badges
var _focus_prose_label: Label = null
var _focus_prose_tick_counter: int = 0
const PROSE_REFRESH_TICKS: int = 3
const FOCUS_GLOW_PULSE_PERIOD: float = 2.0  # seconds for one breath cycle
const FOCUS_GLOW_ALPHA_MIN: float = 0.32
const FOCUS_GLOW_ALPHA_MAX: float = 0.55
const FOCUS_GLOW_DIAMETER: int = 28         # circle drawn behind the 16px badge
const TASK_BUBBLE_CHANCE: float = 0.55      # roll inside _fire_idle_chatter when project is active

# Room zoom. The player adjusts it via Ctrl+=/-/0 and the mouse wheel.
# _user_zoom multiplies the result of _compute_scale() so the entire iso
# render scales with it. Limits 0.5x..2.5x, step 0.1x (keys) and 0.15x (wheel).
const ZOOM_MIN: float = 0.5
const ZOOM_MAX: float = 2.5
const ZOOM_STEP_KEY: float = 0.1
const ZOOM_STEP_WHEEL: float = 0.15
var _user_zoom: float = 1.0
# Zoom indicator — Label in the top-right corner, visible for 1.5s.
var _zoom_indicator: Label = null
var _zoom_indicator_tween: Tween = null
# Debounce disk-write of the zoom value. Every wheel/key tick restarts the
# timer; the real SettingsManager.save_settings() runs 0.5s after the last
# change, avoiding dozens of disk writes during rapid scroll.
var _zoom_save_timer: Timer = null
const ZOOM_SAVE_DEBOUNCE: float = 0.5

# Layer-0 finale animation: "the cat turns its head toward the player".
# Trigger: every 30-60s while FinaleManager is at LAYER_0_BLEEDING.
# Implementation: Tween rotation on the procedurally drawn cat Control.
# _cat_control is a pivoted Control wrapper; _cat_look_active guards against
# re-entrant triggers while the animation plays.
const CAT_LOOK_MIN_INTERVAL: float = 30.0
const CAT_LOOK_MAX_INTERVAL: float = 60.0
const CAT_LOOK_DURATION: float = 2.5       # full cycle: rotate + pause + return
const CAT_LOOK_ANGLE: float = -0.4         # radians (~23°), "toward player"
# Casual "lived-in studio" cat glances outside finale: rarer (3–6 min) and shorter
# (1.2 s hold) so the room feels inhabited without being distracting.
# Finale mode (LAYER_0_BLEEDING) uses the longer, slower beat.
const CAT_LOOK_CASUAL_MIN_INTERVAL: float = 180.0  # 3 minutes
const CAT_LOOK_CASUAL_MAX_INTERVAL: float = 360.0  # 6 minutes
const CAT_LOOK_CASUAL_HOLD: float = 1.2            # short glance, then turns away
const CAT_LOOK_FINALE_HOLD: float = 3.0            # longer, ominous stare
var _cat_look_timer: float = 0.0           # real seconds until the next trigger
var _cat_look_next_interval: float = 40.0  # interval until the next animation
var _cat_look_active: bool = false         # is the animation currently playing?
var _cat_head_rotation: float = 0.0        # current head rotation angle (for _draw)
var _cat_look_in_finale_mode: bool = false # set when LAYER_0_BLEEDING is active


func _ready() -> void:
	clip_contents = true
	# 360×320 minimum: work-tick rise space (60px) + 48px avatar fits comfortably;
	# stretch_ratio 5.0 lets the column grow when the window is wider.
	custom_minimum_size = Vector2(360, 320)
	GameState.team_changed.connect(_on_team_changed)
	GameState.project_started.connect(_on_project_started)
	GameState.project_progressed.connect(_on_project_progressed)
	GameState.project_released.connect(_on_project_released)
	GameState.employee_left.connect(_on_employee_left)
	GameState.life_event_pending.connect(_on_life_event_pending)
	GameState.life_event_resolved.connect(_on_life_event_resolved)
	# morale_changed -> recalculate avatar pose (low_morale -> slouch, recovery -> upright).
	GameState.morale_changed.connect(_on_morale_changed)
	# Burnout/recover: desaturate + shake / fade back. Guard with has_signal — optional signals.
	if GameState.has_signal("burnout_started"):
		GameState.burnout_started.connect(_p20a2_on_burnout_started)
	if GameState.has_signal("employee_returned"):
		GameState.employee_returned.connect(_p20a2_on_employee_returned)
	# Release reaction routes to release_success (rating >= 70) or release_flop (<= 40).
	# Salary bubble removed — money is 5% weight in the idle chatter loop, not a per-payday blast.
	GameState.project_released.connect(_on_project_released_chatter)
	TimeManager.tick.connect(_on_week_tick)
	# Idle chatter timer fires every 25-40 real seconds, category-weighted.
	# Single-bubble enforcement is inside _trigger_team_bubble via _speech_bubbles.
	_setup_idle_chatter_timer()
	# Poster layout recalculates on resize, not every frame.
	resized.connect(_layout_project_poster)
	# Avatar / marker / badge positions recalculate on resize.
	resized.connect(_relayout_seats)
	_rng.seed = 0xD0117EAA
	# Child draw order (back to front): furniture overlay → project poster → avatars
	# → badges → work ticks → life-event markers.
	# Floor/walls/desks are painted in _draw (z-index 0); children layer above them.
	_drawn_era_id = String(EraManager.current_era().get("id", ""))
	_furniture_overlay = _make_furniture_overlay(_drawn_era_id)
	add_child(_furniture_overlay)
	_mount_props_layer()
	_mount_atmosphere_layer()
	_ensure_project_poster()
	_rebuild_seats()
	for emp in GameState.team:
		_seen_emp_ids.append(emp.id)
	# Show poster and spawn stage badges if a project is already active on startup.
	# _ensure_stage_badges checks has_active_project internally.
	if GameState.has_active_project():
		_ensure_project_poster_visible()
	_ensure_stage_badges()
	# Seat starters at frame zero. Without this synchronous call the freshly built
	# avatar Controls sit at position (0,0) for one frame — visible as a stray
	# circle in the top-left corner. _relayout_seats computes _origin itself, so
	# it is safe to call before the first _draw even if size is provisional.
	_relayout_seats()
	# Deferred re-layout still scheduled in case Control size changes after _ready.
	call_deferred("_relayout_seats")
	# Single shared ambient timer fires every 0.1s and updates all flickering vars.
	# Avoids spawning a separate Timer per scene element.
	var _ambient_tmr := Timer.new()
	_ambient_tmr.wait_time = 0.10
	_ambient_tmr.one_shot = false
	_ambient_tmr.timeout.connect(_on_ambient_tick)
	add_child(_ambient_tmr)
	_ambient_tmr.start()
	# Drag-and-drop hire drop zone; positioned at the bottom-centre by _relayout_drop_zone.
	_hire_drop_zone = HiringDropZoneScript.new()
	_hire_drop_zone.candidate_dropped.connect(_on_dnd_candidate_dropped)
	add_child(_hire_drop_zone)
	resized.connect(_relayout_drop_zone)
	call_deferred("_relayout_drop_zone")
	_load_zoom_from_settings()
	# Etalon entrance: the room builds up in a soft cascade, not all at once.
	call_deferred("_start_room_intro")
	# Zoom indicator — Label in the top-right corner, fades out after 1.5s.
	_zoom_indicator = Label.new()
	_zoom_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zoom_indicator.add_theme_color_override("font_color", Color("#2A2A2A"))
	_zoom_indicator.add_theme_font_size_override("font_size", 13)
	_zoom_indicator.modulate.a = 0.0
	_zoom_indicator.z_index = 10
	add_child(_zoom_indicator)
	_relayout_zoom_indicator()
	resized.connect(_relayout_zoom_indicator)
	# Debounce timer for persisting zoom; fires ZOOM_SAVE_DEBOUNCE seconds after last change.
	_zoom_save_timer = Timer.new()
	_zoom_save_timer.wait_time = ZOOM_SAVE_DEBOUNCE
	_zoom_save_timer.one_shot = true
	_zoom_save_timer.timeout.connect(_on_zoom_save_timeout)
	add_child(_zoom_save_timer)
	# Coffee steam position is finalised in _relayout_coffee_steam (called from _relayout_seats).
	_setup_coffee_steam()
	# Bottom-left prose ticker reflects the focus slider, not the accumulated quality on the poster.
	_setup_focus_prose_label()


func _notification(what: int) -> void:
	# Force-flush zoom on exit so a change is not lost if the window closes before the debounce fires.
	if what == NOTIFICATION_PREDELETE:
		if _zoom_save_timer != null and _zoom_save_timer.is_stopped() == false:
			_zoom_save_timer.stop()
			_flush_zoom_to_settings()


func _compute_scale() -> float:
	# Scale derived from Control size so floor+walls fill ~85% of the panel.
	# Takes min(width/native_w, height/native_h) so the scene fits without clipping.
	# native_w = (FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_W / 2
	# native_h = (FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_D / 2 + BASE_WALL_HEIGHT
	if size.x <= 0.0 or size.y <= 0.0:
		return SCALE_MIN
	var native_w: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_W * 0.5
	var native_h: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_D * 0.5 + BASE_WALL_HEIGHT
	# 0.98 target (not 0.96): room was not reaching the right edge of the Studio panel.
	# 0.98 → ~88% width fill, leaves a thin border without the room touching the edge.
	var sx: float = (size.x * 0.98) / native_w
	var sy: float = (size.y * 0.98) / native_h
	return clampf(min(sx, sy), SCALE_MIN, SCALE_MAX)


func _refresh_iso_scale() -> void:
	# _user_zoom stacks on top of the fit-to-panel scale.
	# 1.0x = "fills panel", 2.0x = double size, 0.5x = half.
	var s: float = _compute_scale() * _user_zoom
	TILE_W = BASE_TILE_W * s
	TILE_D = BASE_TILE_D * s
	WALL_HEIGHT = BASE_WALL_HEIGHT * s


# =============================================================================
# Room zoom — input, persistence, indicator.
# =============================================================================

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_apply_zoom(_user_zoom + ZOOM_STEP_WHEEL)
				get_viewport().set_input_as_handled()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_apply_zoom(_user_zoom - ZOOM_STEP_WHEEL)
				get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	# Ctrl+= / Ctrl++ zoom in; Ctrl+- zoom out; Ctrl+0 reset. Only when StudioRoom is visible.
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
	queue_redraw()
	call_deferred("_relayout_seats")
	_save_zoom_to_settings()
	_show_zoom_indicator()


func _relayout_zoom_indicator() -> void:
	if _zoom_indicator == null or not is_instance_valid(_zoom_indicator):
		return
	_zoom_indicator.size = Vector2(72, 24)
	_zoom_indicator.position = Vector2(size.x - 80.0, 8.0)


func _show_zoom_indicator() -> void:
	if _zoom_indicator == null or not is_instance_valid(_zoom_indicator):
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


func _save_zoom_to_settings() -> void:
	# Restart debounce timer instead of a synchronous disk write on every wheel tick.
	# Actual write happens in _on_zoom_save_timeout.
	if _zoom_save_timer != null:
		_zoom_save_timer.start()


func _on_zoom_save_timeout() -> void:
	_flush_zoom_to_settings()


func _flush_zoom_to_settings() -> void:
	var data: Dictionary = SettingsManager.load_settings()
	data["studio_zoom_level"] = _user_zoom
	SettingsManager.save_settings(data)


# =============================================================================


func _draw() -> void:
	# Recompute scale BEFORE any iso calculation so floor/walls don't use stale TILE_W.
	_refresh_iso_scale()
	# Origin.y must be >= WALL_HEIGHT + padding so wall decorations (anchored at
	# iso_point(x,0) - WALL_HEIGHT) don't clip into negative Y.
	# At scale 1.0 / WALL=180: origin.y=192, walls reach y≈12.
	# At scale 2.2 / WALL=396: origin.y=408, walls still reach y≈12.
	#
	# Iso-grid X-asymmetry: for an 11×6 grid the iso bbox spans 8.5·TILE_W but its
	# centre is +1.25·TILE_W to the right of origin.  A plain size.x/2 origin causes
	# the scene to sit left with empty space on the right.  Shift origin left by
	# 1.25·TILE_W so the iso bbox centre aligns with the Control centre.
	var floor_depth: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * TILE_D * 0.5
	var content_h: float = floor_depth + WALL_HEIGHT
	var top_pad: float = max(12.0, (size.y - content_h) * 0.5)
	var iso_center_offset_x: float = (float(FLOOR_TILES_X) - float(FLOOR_TILES_Y)) * TILE_W * 0.25
	_origin = Vector2(size.x / 2.0 - iso_center_offset_x, WALL_HEIGHT + top_pad)
	# Dark surround first — the room is an island of warm light (etalon).
	draw_rect(Rect2(Vector2.ZERO, size), _room_palette()["bg"], true)
	_draw_floor()
	_draw_floor_rug()
	_draw_floor_scuffs()
	# Per-seat pools of lamp light go under the furniture.
	_draw_seat_glows()
	# Diagonal semi-transparent light patch from the window (morning sun on the floor).
	_draw_window_light_patch()
	_draw_walls()
	_draw_wall_back_left_decor()   # posters, notice board
	_draw_wall_back_right_decor()  # window, shelf, kanban
	# Corner furniture: era-neutral, permanent "lived-in" dressing.
	_draw_corner_coffee()     # front-left — coffee corner
	_draw_corner_plant()      # back-left — plant
	_draw_corner_sofa()       # front-right — sofa + floor lamp
	_draw_door_mat()
	_draw_desks()
	_draw_floor_cables()
	_draw_desk_clutter()
	# Cat in the front-right corner (sleeping on a stack of release boxes).
	# Always drawn; head rotates toward the player during finale layer 0.
	_draw_cat_layer0()
	# Intro curtain: the drawn base reveals first, children cascade after
	# (see _start_room_intro). Children render above this, so the curtain
	# only veils the base layer.
	if _intro_curtain_alpha > 0.01:
		var veil: Color = _room_palette()["bg"]
		veil.a = _intro_curtain_alpha
		draw_rect(Rect2(Vector2.ZERO, size), veil, true)


# Isometric helpers.
func iso(tx: float, ty: float) -> Vector2:
	return Vector2((tx - ty) * TILE_W * 0.5, (tx + ty) * TILE_D * 0.5)


func iso_point(tile: Vector2) -> Vector2:
	return _origin + iso(tile.x, tile.y)


# Pixel-scale helper: keeps decor proportional at any zoom level.
# A 44px-wide poster at scale=1.0 grows to 82px at scale=1.87 instead of drowning.
func _s(value: float) -> float:
	return value * (TILE_W / BASE_TILE_W)


# === Etalon room palette (concepts-pack-3, sampled from the accepted frames) ===
# The etalon's core lighting idea: each room is an island of warm light inside
# a dark surround. bg = the dark surround, wall = both wall planes, floor_a/b =
# the checker pair, seam = tile grout, glow = the per-seat pool of lamp light.
const ERA_ROOM_PALETTE: Dictionary = {
	"era_dawn":   {"bg": Color("#150E09"), "wall": Color("#7E5E3C"), "floor_a": Color("#6E4626"), "floor_b": Color("#5A3719"), "seam": Color("#2C1E12"), "glow": Color("#A86A3A")},
	"era_8bit":   {"bg": Color("#16140C"), "wall": Color("#9C8A66"), "floor_a": Color("#8A7A52"), "floor_b": Color("#7A6A44"), "seam": Color("#332E1E"), "glow": Color("#4E7A66")},
	"era_16bit":  {"bg": Color("#12161C"), "wall": Color("#C2C8CE"), "floor_a": Color("#9AA1A8"), "floor_b": Color("#8B929A"), "seam": Color("#222932"), "glow": Color("#6A6AB8")},
	"era_cd":     {"bg": Color("#121418"), "wall": Color("#C2C2BC"), "floor_a": Color("#9A9A92"), "floor_b": Color("#8A8A82"), "seam": Color("#26282C"), "glow": Color("#6A7AA0")},
	"era_online": {"bg": Color("#0C1416"), "wall": Color("#2E9E8E"), "floor_a": Color("#C8A878"), "floor_b": Color("#B8986A"), "seam": Color("#1B2C31"), "glow": Color("#2E9E8E")},
	"era_modern": {"bg": Color("#0E1219"), "wall": Color("#E7EAEF"), "floor_a": Color("#C9CDD4"), "floor_b": Color("#BBC0C8"), "seam": Color("#202732"), "glow": Color("#8A93A5")},
	"era_future": {"bg": Color("#0B1418"), "wall": Color("#EAF0F2"), "floor_a": Color("#C8D0D6"), "floor_b": Color("#BAC2C9"), "seam": Color("#1C2E34"), "glow": Color("#4EC2D6")},
}


func _room_palette() -> Dictionary:
	var era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	return ERA_ROOM_PALETTE.get(era, ERA_ROOM_PALETTE["era_dawn"])


func _draw_floor() -> void:
	# Warm two-brown checker straight from the etalon frame of the era.
	var pal: Dictionary = _room_palette()
	var floor_color: Color = pal["floor_a"]
	var tile_dark: Color = pal["floor_b"]
	var seam: Color = pal["seam"]
	for ty in FLOOR_TILES_Y:
		for tx in FLOOR_TILES_X:
			if not _in_floor(tx, ty):
				continue
			var top: Vector2 = iso_point(Vector2(tx, ty))
			var right: Vector2 = iso_point(Vector2(tx + 1, ty))
			var bottom: Vector2 = iso_point(Vector2(tx + 1, ty + 1))
			var left: Vector2 = iso_point(Vector2(tx, ty + 1))
			var pts := PackedVector2Array([top, right, bottom, left])
			var fill: Color = floor_color if (tx + ty) % 2 == 0 else tile_dark
			draw_colored_polygon(pts, fill)
			draw_polyline(PackedVector2Array([top, right, bottom, left, top]), seam, 1.0)


# Per-era footprint mask gate. Empty mask => full 11x6 rectangle (current
# behaviour). Non-empty mask is row-major; zero bytes carve holes (L/P shapes
# Artdir prescribes later). Used by floor draw and props placement.
func _in_floor(tx: int, ty: int) -> bool:
	if tx < 0 or tx >= FLOOR_TILES_X or ty < 0 or ty >= FLOOR_TILES_Y:
		return false
	var era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var mask: PackedByteArray = _footprint_mask_for_era(era)
	if mask.is_empty():
		return true
	var idx: int = ty * FLOOR_TILES_X + tx
	if idx < 0 or idx >= mask.size():
		return false
	return mask[idx] != 0


# Lookup helper so external callers (studio_props) can ask "what shape is the
# room right now". Falls through to empty (full rectangle) when no entry exists.
func _footprint_mask_for_era(era_id: String) -> PackedByteArray:
	var entry: Variant = _footprint_mask_per_era.get(era_id, null)
	if entry == null:
		return PackedByteArray()
	return entry


# Per-era seat layout accessor. Live eras return the shared default array;
# Phase 2 eras fall through to the default. Callers wanting per-era layouts
# should read this instead of the legacy SEAT_POSITIONS constant.
func _seat_positions() -> Array:
	var era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var entry: Variant = _seat_positions_per_era.get(era, null)
	if entry == null:
		return SEAT_POSITIONS_DEFAULT
	return entry


func _draw_walls() -> void:
	# Etalon wall planes with a dark roofline trim along the top edge.
	var pal: Dictionary = _room_palette()
	var wall_tint: Color = pal["wall"]
	var trim: Color = pal["seam"]
	var trim_h: float = max(3.0, _s(4.0))
	var l_top: Vector2 = iso_point(Vector2(0, 0))
	var l_top_up: Vector2 = l_top + Vector2(0, -WALL_HEIGHT)
	var l_bot: Vector2 = iso_point(Vector2(0, FLOOR_TILES_Y))
	var l_bot_up: Vector2 = l_bot + Vector2(0, -WALL_HEIGHT)
	draw_colored_polygon(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot]), wall_tint)
	draw_colored_polygon(PackedVector2Array([l_top_up, l_top_up + Vector2(0, trim_h), l_bot_up + Vector2(0, trim_h), l_bot_up]), trim)
	draw_polyline(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot, l_top]), trim, 1.5)
	# Right wall.
	var r_top: Vector2 = iso_point(Vector2(0, 0))
	var r_top_up: Vector2 = r_top + Vector2(0, -WALL_HEIGHT)
	var r_bot: Vector2 = iso_point(Vector2(FLOOR_TILES_X, 0))
	var r_bot_up: Vector2 = r_bot + Vector2(0, -WALL_HEIGHT)
	draw_colored_polygon(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot]), wall_tint.darkened(0.06))
	draw_colored_polygon(PackedVector2Array([r_top_up, r_top_up + Vector2(0, trim_h), r_bot_up + Vector2(0, trim_h), r_bot_up]), trim)
	draw_polyline(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot, r_top]), trim, 1.5)


func _draw_desks() -> void:
	# Isometric box desks: diamond top + front-face + right-face.
	# Vertical thickness ≈ TILE_D × 0.65 (dining-table height, not coffee-table).
	# era_dawn only draws occupied seats — the garage starts sparse.
	var dawn_mode: bool = (_drawn_era_id == "era_dawn")
	var occupied_tiles: Array[Vector2] = []
	if dawn_mode:
		for ctrl in _avatars.values():
			if ctrl != null and is_instance_valid(ctrl) and ctrl.has_meta("tile"):
				var t: Vector2 = ctrl.get_meta("tile")
				if not occupied_tiles.has(t):
					occupied_tiles.append(t)
	for tile in SEAT_POSITIONS:
		# era_dawn: skip empty seats — garage starts with 1-2 desks.
		if dawn_mode and not occupied_tiles.has(tile):
			continue
		var center: Vector2 = iso_point(tile)
		var desk_w: float = TILE_W * 0.9
		var desk_d: float = TILE_D * 0.9
		var desk_thickness: float = TILE_D * 0.65
		# Top diamond face.
		var top_n: Vector2 = center + Vector2(0, -desk_d * 0.4)              # far corner
		var top_e: Vector2 = center + Vector2(desk_w * 0.4, -desk_d * 0.05)  # right
		var top_s: Vector2 = center + Vector2(0, desk_d * 0.3)               # near
		var top_w: Vector2 = center + Vector2(-desk_w * 0.4, -desk_d * 0.05) # left
		var top_pts := PackedVector2Array([top_n, top_e, top_s, top_w])
		# Front face: trapezoid from top_w/top_s down by desk_thickness.
		var front_bl: Vector2 = top_w + Vector2(0, desk_thickness)
		var front_br: Vector2 = top_s + Vector2(0, desk_thickness)
		var front_pts := PackedVector2Array([top_w, top_s, front_br, front_bl])
		# Right face: trapezoid from top_s/top_e down.
		var right_br: Vector2 = top_e + Vector2(0, desk_thickness)
		var right_pts := PackedVector2Array([top_s, top_e, right_br, front_br])
		# Soft oval shadow on the floor — drawn before the desk so the desk body covers the base.
		var sh_cx: float = center.x
		var sh_cy: float = center.y + desk_thickness * 0.9
		var sh_rx: float = TILE_W * 0.48
		var sh_ry: float = TILE_D * 0.30
		var sh_pts := PackedVector2Array()
		var sh_col: Color = Colors.INK
		sh_col.a = 0.15
		for si in 16:
			var ang: float = (float(si) / 16.0) * TAU
			sh_pts.append(Vector2(sh_cx + cos(ang) * sh_rx, sh_cy + sin(ang) * sh_ry))
		draw_colored_polygon(sh_pts, sh_col)
		# Draw side faces first (behind the top face).
		draw_colored_polygon(front_pts, Colors.INK_SOFT.darkened(0.18))
		draw_polyline(PackedVector2Array([top_w, top_s, front_br, front_bl, top_w]), Colors.INK, 1.0)
		draw_colored_polygon(right_pts, Colors.INK_SOFT.darkened(0.30))
		draw_polyline(PackedVector2Array([top_s, top_e, right_br, front_br, top_s]), Colors.INK, 1.0)
		# Top face drawn last (on top of side faces).
		draw_colored_polygon(top_pts, Colors.INK_SOFT)
		draw_polyline(PackedVector2Array([top_n, top_e, top_s, top_w, top_n]), Colors.INK, 1.0)
		# Thin highlight strip along the far edge of the desk top.
		var highlight_col: Color = Colors.PAPER_2
		highlight_col.a = 0.55
		draw_line(top_n + Vector2(0, max(1.0, _s(1.0))), top_e + Vector2(0, max(1.0, _s(1.0))), highlight_col, max(1.0, _s(1.2)))


# =============================================================================
# Era-neutral office dressing: rug, scuffs, wall art, corners, cables, clutter.
# All coordinates go through iso_point(Vector2) / _origin — resize-safe.
# Palette: Colors.* only (PAPER_*/INK_*/era-tints/MUSTARD/ORANGE/...).
# Z-order: floor → rug → scuffs → walls → wall-decor → corners → desks →
#   cables/clutter → furniture overlay (children) → poster (children) → avatars.
# =============================================================================

# Central runner rug between back row (y=1) and front row (y=4) desks.
# Tones derive from the era floor palette so the rug reads as fabric texture,
# never as a highlight (the etalon floor carries no bright runner).
func _draw_floor_rug() -> void:
	var pal: Dictionary = _room_palette()
	var t0: Vector2 = iso_point(Vector2(2.5, 2.1))
	var t1: Vector2 = iso_point(Vector2(8.5, 2.1))
	var t2: Vector2 = iso_point(Vector2(8.5, 3.1))
	var t3: Vector2 = iso_point(Vector2(2.5, 3.1))
	var pts := PackedVector2Array([t0, t1, t2, t3])
	var rug_fill: Color = (pal["floor_a"] as Color).lightened(0.05)
	var rug_line: Color = pal["seam"]
	draw_colored_polygon(pts, rug_fill)
	draw_polyline(PackedVector2Array([t0, t1, t2, t3, t0]), rug_line, max(1.0, _s(1.0)))
	# Three thin stripe lines along the rug — fabric texture suggestion.
	for i in 3:
		var f: float = 0.25 + float(i) * 0.25
		var a: Vector2 = t0.lerp(t3, f)
		var b: Vector2 = t1.lerp(t2, f)
		draw_line(a, b, rug_line, max(1.0, _s(1.0)))


# --- Room intro cascade (artdir animation spec: items never appear at once) ---
# Stage timings: base reveal 0.35 s → furniture +0.15 s → poster/props +0.30 s
# → people one by one (stagger 0.08 s). Easing lives here, in one place.
const INTRO_BASE_SEC: float = 0.35
const INTRO_STAGE_DELAY: float = 0.15
const INTRO_CHILD_SEC: float = 0.25
const INTRO_PEOPLE_AT: float = 0.40
const INTRO_PEOPLE_STAGGER: float = 0.08


func _start_room_intro() -> void:
	# Base drawn layer: a bg-colored curtain fades out (children render above
	# it, so they cascade independently below).
	_intro_curtain_alpha = 1.0
	var tw: Tween = create_tween()
	tw.tween_method(func(v: float) -> void:
		_intro_curtain_alpha = v
		queue_redraw(), 1.0, 0.0, INTRO_BASE_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# Furniture still-lifes follow the base.
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
		_fade_in_child(_furniture_overlay, INTRO_STAGE_DELAY, INTRO_CHILD_SEC)
	# Props layer (PNG props, when they exist) joins with the furniture beat.
	if _props_layer != null and is_instance_valid(_props_layer):
		_fade_in_child(_props_layer, INTRO_STAGE_DELAY * 2.0, INTRO_CHILD_SEC)
	# People come last, one by one — they are the heroes of the frame.
	# The reveal is driven from _process, not Tween/SceneTreeTimer: tweens on
	# these wraps were silently frozen/reset during the prologue-to-main
	# hand-off on 4.6 (caught by an alpha poller), a plain per-frame ramp is
	# deterministic regardless of pause/visibility juggling around boot.
	for emp_id in _avatars.keys():
		var av: Control = _avatars[emp_id]
		if av == null or not is_instance_valid(av) or av.has_meta("leaving"):
			continue
		av.set_meta("spawning", true)
		av.modulate.a = 0.0
	_intro_people_elapsed = 0.0
	set_process(true)


func _process(delta: float) -> void:
	# Only alive while the intro people-reveal is running.
	if _intro_people_elapsed < 0.0:
		set_process(false)
		return
	_intro_people_elapsed += delta
	var idx: int = 0
	var all_done: bool = true
	for emp_id in _avatars.keys():
		var av: Control = _avatars[emp_id]
		if av == null or not is_instance_valid(av) or av.has_meta("leaving"):
			continue
		var k: float = clampf((_intro_people_elapsed - INTRO_PEOPLE_AT - float(idx) * INTRO_PEOPLE_STAGGER) / INTRO_CHILD_SEC, 0.0, 1.0)
		idx += 1
		av.modulate.a = 1.0 - (1.0 - k) * (1.0 - k)
		if k < 1.0:
			all_done = false
		else:
			av.remove_meta("spawning")
	if all_done:
		_intro_people_elapsed = -1.0
		set_process(false)


func _fade_in_child(node: CanvasItem, delay: float, dur: float) -> void:
	node.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_interval(delay)
	tw.tween_property(node, "modulate:a", 1.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


# Soft pool of lamp light under each occupied seat — the etalon gives every
# workplace its own warm halo, which is what makes the room read as "lived in
# light" instead of a flat plan.
func _draw_seat_glows() -> void:
	var glow: Color = _room_palette()["glow"]
	for emp_id in _avatars.keys():
		var ctrl: Control = _avatars[emp_id]
		if ctrl == null or not is_instance_valid(ctrl) or not ctrl.has_meta("tile"):
			continue
		if ctrl.has_meta("leaving"):
			continue
		var c: Vector2 = iso_point(ctrl.get_meta("tile"))
		for ring in 3:
			var rx: float = _s(44.0 + float(ring) * 14.0)
			var g: Color = glow
			g.a = 0.14 - float(ring) * 0.04
			var pts := PackedVector2Array()
			for j in 20:
				var ang: float = (float(j) / 20.0) * TAU
				pts.append(c + Vector2(cos(ang) * rx, sin(ang) * rx * 0.5))
			draw_colored_polygon(pts, g)


# Entry mat by the front-right edge — the etalon's purple doormat; a quiet
# "this room has a door" beat shared by every era frame.
func _draw_door_mat() -> void:
	var m0: Vector2 = iso_point(Vector2(8.4, 5.35))
	var m1: Vector2 = iso_point(Vector2(9.4, 5.35))
	var m2: Vector2 = iso_point(Vector2(9.4, 5.95))
	var m3: Vector2 = iso_point(Vector2(8.4, 5.95))
	var mat_fill := Color("#493B5B")
	draw_colored_polygon(PackedVector2Array([m0, m1, m2, m3]), mat_fill)
	draw_polyline(PackedVector2Array([m0, m1, m2, m3, m0]), mat_fill.darkened(0.35), max(1.0, _s(1.0)))


# Dark smudge ellipses on the floor — worn-in marks that make the space feel lived-in.
func _draw_floor_scuffs() -> void:
	# Worn-in marks darken the floor, never lighten it (dark etalon palette).
	var scuff_color: Color = _room_palette()["seam"]
	scuff_color.a = 0.35
	var spots: Array[Vector2] = [
		Vector2(1.2, 4.3),  # front-left desk
		Vector2(5.3, 4.4),  # front-centre desk
		Vector2(9.4, 4.3),  # front-right desk
		Vector2(0.6, 5.4),  # coffee corner
		Vector2(3.0, 2.8),  # centre aisle (between row Y=1 and Y=4)
		Vector2(7.2, 2.7),  # right aisle
		Vector2(5.0, 5.2),  # in front of sofa (high traffic)
	]
	for tile in spots:
		var c: Vector2 = iso_point(tile)
		# 16-point polygon approximating an iso-aligned ellipse.
		var pts := PackedVector2Array()
		var rx: float = _s(14.0)
		var ry: float = _s(5.5)
		for i in 16:
			var ang: float = (float(i) / 16.0) * TAU
			pts.append(c + Vector2(cos(ang) * rx, sin(ang) * ry))
		draw_colored_polygon(pts, scuff_color)


# Soft yellow light patch cast by the right-wall window onto the floor.
# Trapezoid shape: narrow at the wall (tile 3.5–6.0, y=0.2), wide further in (tile 4–7.5, y=2.0).
# Alpha animated via _window_light_alpha for a gentle breathing effect.
func _draw_window_light_patch() -> void:
	var light_color: Color = Colors.MUSTARD_TINT
	light_color.a = _window_light_alpha
	var p0: Vector2 = iso_point(Vector2(3.5, 0.2))
	var p1: Vector2 = iso_point(Vector2(6.0, 0.2))
	var p2: Vector2 = iso_point(Vector2(7.5, 2.0))
	var p3: Vector2 = iso_point(Vector2(4.0, 2.0))
	draw_colored_polygon(PackedVector2Array([p0, p1, p2, p3]), light_color)


# Thin cable lines from the back wall to each back-row desk (tile X={1,5,9}).
func _draw_floor_cables() -> void:
	var back_x_anchors: Array[Vector2] = [
		iso_point(Vector2(1.0, 0.05)),  # cable origin at back wall, X=1
		iso_point(Vector2(5.0, 0.05)),
		iso_point(Vector2(9.0, 0.05)),
	]
	var back_seats: Array[Vector2] = [
		iso_point(Vector2(1.0, 1.0)),
		iso_point(Vector2(5.0, 1.0)),
		iso_point(Vector2(9.0, 1.0)),
	]
	for i in 3:
		var a: Vector2 = back_x_anchors[i]
		var d: Vector2 = back_seats[i]
		# Slight lateral sag on alternating cables so they don't overlap.
		var mid: Vector2 = a.lerp(d, 0.5) + Vector2((-_s(3.0) if i % 2 == 0 else _s(3.0)), 0.0)
		var prev: Vector2 = a
		var steps: int = 8
		for s in steps:
			var t: float = float(s + 1) / float(steps)
			# Quadratic Bézier.
			var inv: float = 1.0 - t
			var p: Vector2 = inv * inv * a + 2.0 * inv * t * mid + t * t * d
			draw_line(prev, p, Colors.INK_2, max(1.0, _s(1.2)))
			prev = p


# Posters and whiteboard on the back-left wall.
# Left wall runs from iso_point(0,0) to iso_point(0,FLOOR_TILES_Y), lifted by -WALL_HEIGHT.
# All sizes/offsets go through _s() so they scale with the room zoom.
func _draw_wall_back_left_decor() -> void:
	# Cluster posters above the back-row work zone (seats at y=1) so wall decor
	# reads as "stuff over the desks" rather than scattered across the room. Two
	# posters sit at y=0.6 and y=1.5, tightly grouped; the whiteboard moves to
	# y=3.6 between the work zone and the front row, where it acts as a
	# transition rather than competing with the posters for the eye.
	var p1_anchor: Vector2 = iso_point(Vector2(0.0, 0.6)) + Vector2(_s(8.0), -WALL_HEIGHT + _s(28.0))
	_draw_wall_poster(p1_anchor, _s(44.0), _s(56.0), Colors.MAGENTA, Colors.MUSTARD)
	var p2_anchor: Vector2 = iso_point(Vector2(0.0, 1.5)) + Vector2(_s(8.0), -WALL_HEIGHT + _s(34.0))
	_draw_wall_poster(p2_anchor, _s(38.0), _s(52.0), Colors.ORANGE, Colors.LIME_2)
	var w_anchor: Vector2 = iso_point(Vector2(0.0, 3.6)) + Vector2(_s(8.0), -WALL_HEIGHT + _s(38.0))
	_draw_wall_whiteboard(w_anchor, _s(60.0), _s(40.0))


# Window, bookshelf, and kanban board on the back-right wall.
# Tile-X positions spread across the 11-tile wall; sizes go through _s() for zoom correctness.
func _draw_wall_back_right_decor() -> void:
	var win_anchor: Vector2 = iso_point(Vector2(3.0, 0.0)) + Vector2(0.0, -WALL_HEIGHT + _s(26.0))
	_draw_wall_window(win_anchor, _s(70.0), _s(50.0))
	var shelf_anchor: Vector2 = iso_point(Vector2(6.5, 0.0)) + Vector2(0.0, -WALL_HEIGHT + _s(70.0))
	_draw_wall_shelf(shelf_anchor, _s(56.0), _s(14.0))
	var kb_anchor: Vector2 = iso_point(Vector2(9.4, 0.0)) + Vector2(0.0, -WALL_HEIGHT + _s(110.0))
	_draw_wall_kanban(kb_anchor, _s(48.0), _s(36.0))


# Poster: paper bg + ink border + 2 colour stripes (retro sticker style).
# Inner offsets are fractions of w/h so details scale with the room zoom.
# Shape is an iso-aligned parallelogram on the left wall (slope = -TILE_D/TILE_W).
# All inner elements (stripes, bars, triangle) use _iso_pt_in_quad so they follow
# the same iso tilt as the parallelogram itself.
func _draw_wall_poster(anchor: Vector2, w: float, h: float, c1: Color, c2: Color) -> void:
	# Left wall: right edge of the poster is higher than the left edge.
	var slope_y: float = -TILE_D / TILE_W
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
	var pts: PackedVector2Array = _iso_aligned_rect(left_anchor, w, h, slope_y)
	# pts = [tl, tr, br, bl]
	# Unified light source: window sun in the upper-right of the room. Shadows
	# fall down-left away from it (negative X, positive Y). Previously every
	# poster cast its own bottom-right shadow which read as ad-hoc lighting.
	var sh_off: float = max(2.0, w * 0.04)
	var shadow_pts := PackedVector2Array()
	for p in pts:
		shadow_pts.append(p + Vector2(-sh_off, sh_off))
	draw_colored_polygon(shadow_pts, Color(0, 0, 0, 0.25))
	draw_colored_polygon(pts, Colors.PAPER_2)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, max(1.5, w * 0.03))
	# Top colour stripe.
	var px_pad: float = 0.09
	var stripe_top_y: float = 0.10
	var stripe_bot_y: float = stripe_top_y + max(0.07, 4.0 / h)
	draw_colored_polygon(PackedVector2Array([
		_iso_pt_in_quad(pts, px_pad, stripe_top_y),
		_iso_pt_in_quad(pts, 1.0 - px_pad, stripe_top_y),
		_iso_pt_in_quad(pts, 1.0 - px_pad, stripe_bot_y),
		_iso_pt_in_quad(pts, px_pad, stripe_bot_y),
	]), c1)
	# Three ink bars as a stylised logo mark.
	for i in 3:
		var bar_y_top: float = 0.36 + float(i) * 0.10
		var bar_y_bot: float = bar_y_top + max(0.04, 2.0 / h)
		var bar_w_frac: float = 0.4 + float(i) * 0.15
		draw_colored_polygon(PackedVector2Array([
			_iso_pt_in_quad(pts, px_pad, bar_y_top),
			_iso_pt_in_quad(pts, px_pad + bar_w_frac * (1.0 - px_pad * 2.0), bar_y_top),
			_iso_pt_in_quad(pts, px_pad + bar_w_frac * (1.0 - px_pad * 2.0), bar_y_bot),
			_iso_pt_in_quad(pts, px_pad, bar_y_bot),
		]), Colors.INK_SOFT)
	# Bottom accent triangle.
	var tri := PackedVector2Array([
		_iso_pt_in_quad(pts, 0.14, 0.86),
		_iso_pt_in_quad(pts, 0.42, 0.86),
		_iso_pt_in_quad(pts, 0.28, 0.68),
	])
	draw_colored_polygon(tri, c2)


# Bilinear interpolation of a point (ux, uy) in [0..1]² inside a parallelogram
# quad = [tl, tr, br, bl]. Used to draw inner elements (stripes, triangles, icons)
# that follow the same iso tilt as the parallelogram container.
func _iso_pt_in_quad(quad: PackedVector2Array, ux: float, uy: float) -> Vector2:
	var top: Vector2 = quad[0].lerp(quad[1], ux)
	var bot: Vector2 = quad[3].lerp(quad[2], ux)
	return top.lerp(bot, uy)


# Whiteboard: paper bg + ink border + 4 marker lines.
# Inner offsets are fractions of w/h. Shape is an iso-aligned parallelogram
# on the left wall (slope = -TILE_D/TILE_W).
func _draw_wall_whiteboard(anchor: Vector2, w: float, h: float) -> void:
	var slope_y: float = -TILE_D / TILE_W
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
	var pts: PackedVector2Array = _iso_aligned_rect(left_anchor, w, h, slope_y)
	# Dark frame slightly larger than the board surface.
	var fr_pad: float = max(2.0, w * 0.035)
	var frame_pts: PackedVector2Array = _iso_aligned_rect(
		left_anchor + Vector2(-fr_pad, 0.0), w + fr_pad * 2.0, h + fr_pad * 2.0, slope_y)
	draw_colored_polygon(frame_pts, Colors.INK_SOFT)
	draw_colored_polygon(pts, Colors.PAPER_2.lerp(Colors.LIME_TINT, 0.18))
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, max(1.2, w * 0.022))
	# Four marker lines, each slightly shorter than the previous.
	var line_colors: Array[Color] = [Colors.BLUE_2, Colors.MAGENTA_2, Colors.VIOLET_2, Colors.MUSTARD_2]
	var line_step_uy: float = 0.18
	for i in 4:
		var ly_top: float = 0.13 + float(i) * line_step_uy
		var ly_bot: float = ly_top + max(0.035, 1.5 / h)
		var lw_frac: float = 0.7 - float(i) * 0.1
		draw_colored_polygon(PackedVector2Array([
			_iso_pt_in_quad(pts, 0.06, ly_top),
			_iso_pt_in_quad(pts, 0.06 + lw_frac, ly_top),
			_iso_pt_in_quad(pts, 0.06 + lw_frac, ly_bot),
			_iso_pt_in_quad(pts, 0.06, ly_bot),
		]), line_colors[i])
	# Small post-it note, bottom-right.
	var stick_w_frac: float = max(0.20, 8.0 / w)
	var stick_h_frac: float = max(0.20, 8.0 / h)
	var s_x0: float = 0.95 - stick_w_frac
	var s_y0: float = 0.90 - stick_h_frac
	draw_colored_polygon(PackedVector2Array([
		_iso_pt_in_quad(pts, s_x0, s_y0),
		_iso_pt_in_quad(pts, s_x0 + stick_w_frac, s_y0),
		_iso_pt_in_quad(pts, s_x0 + stick_w_frac, s_y0 + stick_h_frac),
		_iso_pt_in_quad(pts, s_x0, s_y0 + stick_h_frac),
	]), Colors.MUSTARD)
	draw_polyline(PackedVector2Array([
		_iso_pt_in_quad(pts, s_x0, s_y0),
		_iso_pt_in_quad(pts, s_x0 + stick_w_frac, s_y0),
		_iso_pt_in_quad(pts, s_x0 + stick_w_frac, s_y0 + stick_h_frac),
		_iso_pt_in_quad(pts, s_x0, s_y0 + stick_h_frac),
		_iso_pt_in_quad(pts, s_x0, s_y0),
	]), Colors.MUSTARD_2, max(0.8, w * 0.014))


# Returns a 4-point iso-aligned parallelogram [tl, tr, br, bl] in screen space.
# anchor = left-centre edge; w/h in screen pixels; wall_slope_y = vertical drop per
# horizontal pixel along the wall plane.
#   Right wall: +TILE_D/TILE_W (right edge is lower).
#   Left wall:  -TILE_D/TILE_W (right edge is higher).
func _iso_aligned_rect(anchor: Vector2, w: float, h: float, wall_slope_y: float) -> PackedVector2Array:
	var slope: float = w * wall_slope_y
	var tl: Vector2 = anchor + Vector2(0.0, -h * 0.5)
	var tr: Vector2 = anchor + Vector2(w,   -h * 0.5 + slope)
	var br: Vector2 = anchor + Vector2(w,    h * 0.5 + slope)
	var bl: Vector2 = anchor + Vector2(0.0,  h * 0.5)
	return PackedVector2Array([tl, tr, br, bl])


# Window on the right wall: sky gradient + frame + tree silhouette.
# Inner details (frame, sun, tree) use fractions of w/h so they scale with zoom.
# Shape is an iso-aligned parallelogram: right wall slope = +TILE_D/TILE_W.
func _draw_wall_window(anchor: Vector2, w: float, h: float) -> void:
	var slope_y: float = TILE_D / TILE_W
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
	var pts: PackedVector2Array = _iso_aligned_rect(left_anchor, w, h, slope_y)
	# pts = [tl, tr, br, bl]
	var tl: Vector2 = pts[0]
	var tr: Vector2 = pts[1]
	var br: Vector2 = pts[2]
	var bl: Vector2 = pts[3]
	# Dawn looks out at night (etalon: moon over dark hills — the garage era
	# works late); later eras keep the day view. Flat fills + silhouettes only.
	var is_night: bool = (_drawn_era_id if _drawn_era_id != "" else "era_dawn") == "era_dawn"
	var frame_col: Color = Color("#392514") if is_night else Colors.INK_SOFT
	var sky_col: Color = Color("#3E4E6E") if is_night else Colors.BLUE_TINT
	var hill_col: Color = Color("#3C4A2E") if is_night else Colors.BLUE_2.lerp(Colors.INK, 0.3)
	var orb_col: Color = Color("#FED88A") if is_night else Colors.MUSTARD
	var halo_base: Color = Color("#FED88A") if is_night else Colors.MUSTARD_TINT
	var fr_pad: float = max(3.0, w * 0.045)
	var frame_pts: PackedVector2Array = _iso_aligned_rect(
		left_anchor + Vector2(-fr_pad, 0.0), w + fr_pad * 2.0, h + fr_pad * 2.0, slope_y)
	draw_colored_polygon(frame_pts, frame_col)
	draw_colored_polygon(pts, sky_col)
	# Distant hill silhouette along the lower quarter of the window.
	var hill_pts := PackedVector2Array([
		tl.lerp(bl, 0.65),
		tl.lerp(tr, 0.30).lerp(bl.lerp(br, 0.30), 0.55),
		tl.lerp(tr, 0.55).lerp(bl.lerp(br, 0.55), 0.62),
		tl.lerp(tr, 0.80).lerp(bl.lerp(br, 0.80), 0.50),
		tr.lerp(br, 0.58),
		br,
		bl,
	])
	draw_colored_polygon(hill_pts, hill_col)
	# Moon at night / sun at day (top-right zone). Alpha breathes via
	# _sun_flicker_alpha with sharp glints from _lamp_flicker_multiplier.
	var orb_center: Vector2 = tl.lerp(tr, 0.78).lerp(bl.lerp(br, 0.78), 0.30)
	var orb_r: float = max(5.0, min(w, h) * 0.08)
	var orb: Color = orb_col
	orb.a = _sun_flicker_alpha * _lamp_flicker_multiplier
	draw_circle(orb_center, orb_r, orb)
	var halo_col: Color = halo_base
	halo_col.a = _sun_flicker_alpha * 0.30 * _lamp_flicker_multiplier * (0.6 if is_night else 1.0)
	draw_circle(orb_center, orb_r * 1.8, halo_col)
	# Mullion cross (iso-space aligned).
	var mull_w: float = max(2.5, w * 0.04)
	var mid_left: Vector2 = tl.lerp(bl, 0.5)
	var mid_right: Vector2 = tr.lerp(br, 0.5)
	var mid_top: Vector2 = tl.lerp(tr, 0.5)
	var mid_bot: Vector2 = bl.lerp(br, 0.5)
	draw_line(mid_top, mid_bot, frame_col, mull_w)
	draw_line(mid_left, mid_right, frame_col, mull_w)
	draw_polyline(PackedVector2Array([tl, tr, br, bl, tl]), frame_col.darkened(0.3), max(1.5, w * 0.025))


# Bookshelf on the right wall: iso-aligned shelf plank + 5 coloured book spines.
# Shelf plank is an iso-parallelogram (slope = +TILE_D/TILE_W). Book spines
# are positioned so each successive book rises along the wall plane — the shelf
# reads as receding into depth, not as a flat horizontal strip.
func _draw_wall_shelf(anchor: Vector2, w: float, h: float) -> void:
	var slope_y: float = TILE_D / TILE_W
	var shelf_t: float = max(3.0, h * 0.18)
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, shelf_t * 0.5)
	var shelf_quad: PackedVector2Array = _iso_aligned_rect(left_anchor, w, shelf_t, slope_y)
	draw_colored_polygon(shelf_quad, Colors.INK_SOFT)
	draw_polyline(PackedVector2Array([shelf_quad[0], shelf_quad[1], shelf_quad[2], shelf_quad[3], shelf_quad[0]]), Colors.INK, max(0.6, w * 0.010))
	# Three dust specks on the shelf surface, right of the books.
	var dust_col: Color = Colors.INK
	dust_col.a = 0.28
	for di in 3:
		var dust_ux: float = 0.70 + float(di) * 0.09
		var dp: Vector2 = _iso_pt_in_quad(shelf_quad, dust_ux, 0.35)
		draw_circle(dp, max(0.8, w * 0.012), dust_col)
	var book_colors: Array[Color] = [Colors.MAGENTA_2, Colors.BLUE_2, Colors.LIME_2, Colors.ORANGE_2, Colors.VIOLET_2]
	var book_base_w: float = w * 0.11
	var book_x: float = anchor.x - w * 0.5 + w * 0.06
	# Top edge of the shelf at the leftmost point; books "rise" as they move right.
	var shelf_top_y_at_left: float = anchor.y - shelf_t * 0.5
	for i in book_colors.size():
		var bh: float = h + float(i % 3) * (h * 0.10) - h * 0.05
		var bw: float = book_base_w + float(i % 2) * (w * 0.03)
		var dx_from_left: float = book_x - (anchor.x - w * 0.5)
		var y_at_book_x: float = shelf_top_y_at_left + dx_from_left * slope_y
		var b_tl: Vector2 = Vector2(book_x, y_at_book_x - bh)
		var b_tr: Vector2 = Vector2(book_x + bw, y_at_book_x - bh + bw * slope_y)
		var b_br: Vector2 = Vector2(book_x + bw, y_at_book_x + bw * slope_y)
		var b_bl: Vector2 = Vector2(book_x, y_at_book_x)
		var book_quad := PackedVector2Array([b_tl, b_tr, b_br, b_bl])
		draw_colored_polygon(book_quad, book_colors[i])
		draw_polyline(PackedVector2Array([b_tl, b_tr, b_br, b_bl, b_tl]), Colors.INK, max(0.8, w * 0.013))
		var stripe_h_frac: float = max(0.05, 1.0 / bh)
		draw_colored_polygon(PackedVector2Array([
			_iso_pt_in_quad(book_quad, 0.12, 0.5),
			_iso_pt_in_quad(book_quad, 0.88, 0.5),
			_iso_pt_in_quad(book_quad, 0.88, 0.5 + stripe_h_frac),
			_iso_pt_in_quad(book_quad, 0.12, 0.5 + stripe_h_frac),
		]), Colors.PAPER_2)
		book_x += bw + w * 0.025


# Mini-kanban board on the right wall: 3 columns × stickies.
# All elements use _iso_pt_in_quad so they follow the right-wall iso slope.
func _draw_wall_kanban(anchor: Vector2, w: float, h: float) -> void:
	var slope_y: float = TILE_D / TILE_W
	var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
	var pts: PackedVector2Array = _iso_aligned_rect(left_anchor, w, h, slope_y)
	draw_colored_polygon(pts, Colors.PAPER_3)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, max(1.0, w * 0.022))
	var hdr_h_frac: float = max(0.11, 4.0 / h)
	draw_colored_polygon(PackedVector2Array([
		_iso_pt_in_quad(pts, 0.0, 0.0),
		_iso_pt_in_quad(pts, 1.0, 0.0),
		_iso_pt_in_quad(pts, 1.0, hdr_h_frac),
		_iso_pt_in_quad(pts, 0.0, hdr_h_frac),
	]), Colors.INK_SOFT)
	# Column separators.
	var sep_pad_uy: float = 0.10
	for i in range(1, 3):
		var ux: float = float(i) / 3.0
		draw_line(_iso_pt_in_quad(pts, ux, sep_pad_uy), _iso_pt_in_quad(pts, ux, 1.0 - sep_pad_uy), Colors.INK_SOFT, max(0.8, w * 0.015))
	# Sticky notes: 3/2/1 per column (Done → In Progress → Todo).
	var col_colors: Array[Color] = [Colors.MUSTARD_TINT, Colors.BLUE_TINT, Colors.LIME_TINT]
	var col_borders: Array[Color] = [Colors.MUSTARD_2, Colors.BLUE_2, Colors.LIME_2]
	var col_w_frac: float = 1.0 / 3.0
	var sticker_h_frac: float = max(0.19, 7.0 / h)
	var sticker_gap_frac: float = max(0.06, 2.0 / h)
	var col_pad_frac: float = 0.08 / 3.0
	for col in 3:
		var col_x_start: float = float(col) * col_w_frac
		var n: int = 3 - col
		for row in n:
			var sx0: float = col_x_start + col_pad_frac
			var sy0: float = 0.20 + float(row) * (sticker_h_frac + sticker_gap_frac)
			var sx1: float = col_x_start + col_w_frac - col_pad_frac
			var sy1: float = sy0 + sticker_h_frac
			var sticker_quad := PackedVector2Array([
				_iso_pt_in_quad(pts, sx0, sy0),
				_iso_pt_in_quad(pts, sx1, sy0),
				_iso_pt_in_quad(pts, sx1, sy1),
				_iso_pt_in_quad(pts, sx0, sy1),
			])
			draw_colored_polygon(sticker_quad, col_colors[col])
			draw_polyline(PackedVector2Array([sticker_quad[0], sticker_quad[1], sticker_quad[2], sticker_quad[3], sticker_quad[0]]), col_borders[col], max(0.6, w * 0.012))


# Coffee nook: front-left corner, outside any seat tile (tile 0, FLOOR_Y−0.4).
func _draw_corner_coffee() -> void:
	# Etalon air rule: the young garage keeps only the plant and the
	# doormat; comfort furniture arrives as the studio grows.
	if GameState.team.size() < 4:
		return
	var base: Vector2 = iso_point(Vector2(0.0, FLOOR_TILES_Y - 0.4))
	var counter_top: Vector2 = base + Vector2(_s(8.0), _s(-16.0))
	var counter_w: float = _s(56.0)
	var counter_d: float = _s(18.0)
	var top_pts := PackedVector2Array([
		counter_top + Vector2(0, -counter_d * 0.4),
		counter_top + Vector2(counter_w * 0.5, -counter_d * 0.08),
		counter_top + Vector2(counter_w * 0.5, counter_d * 0.3),
		counter_top + Vector2(0, counter_d * 0.7),
		counter_top + Vector2(-counter_w * 0.5, counter_d * 0.3),
		counter_top + Vector2(-counter_w * 0.5, -counter_d * 0.08),
	])
	draw_colored_polygon(top_pts, Colors.PAPER_3.darkened(0.10))
	draw_polyline(top_pts + PackedVector2Array([top_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Cabinet legs.
	var leg_h: float = _s(14.0)
	var leg_left: Vector2 = counter_top + Vector2(-counter_w * 0.4, counter_d * 0.3)
	var leg_right: Vector2 = counter_top + Vector2(counter_w * 0.4, counter_d * 0.3)
	draw_line(leg_left, leg_left + Vector2(0, leg_h), Colors.INK_SOFT, max(1.0, _s(1.5)))
	draw_line(leg_right, leg_right + Vector2(0, leg_h), Colors.INK_SOFT, max(1.0, _s(1.5)))
	draw_line(leg_left + Vector2(0, leg_h), leg_right + Vector2(0, leg_h), Colors.INK_SOFT, max(1.0, _s(1.5)))
	# Coffee machine: two-section box on the counter.
	var machine_base: Vector2 = counter_top + Vector2(_s(-10.0), _s(-4.0))
	var m_w: float = _s(16.0)
	var m_h: float = _s(18.0)
	var body_rect := Rect2(machine_base.x - m_w * 0.5, machine_base.y - m_h, m_w, m_h * 0.7)
	draw_rect(body_rect, Colors.INK_SOFT.darkened(0.10), true)
	draw_rect(body_rect, Colors.INK, false, max(1.0, _s(1.2)))
	draw_circle(body_rect.position + Vector2(m_w * 0.75, _s(3.0)), max(1.2, _s(1.5)), Colors.LIME_2)
	var spout_y: float = body_rect.end.y - 1
	draw_line(Vector2(body_rect.position.x + m_w * 0.4, spout_y), Vector2(body_rect.position.x + m_w * 0.4, spout_y + _s(4.0)), Colors.INK_SOFT, max(1.0, _s(1.5)))
	# Glass carafe (lower section).
	var pot_rect := Rect2(body_rect.position.x, body_rect.end.y + _s(2.0), m_w, m_h * 0.35)
	draw_rect(pot_rect, Colors.ORANGE_2.lerp(Colors.INK, 0.3), true)
	draw_rect(pot_rect, Colors.INK, false, max(0.8, _s(0.8)))
	# Coffee cup next to the machine.
	var cup_center: Vector2 = counter_top + Vector2(_s(14.0), _s(-3.0))
	var cup_r: float = max(2.5, _s(3.5))
	draw_circle(cup_center, cup_r, Colors.PAPER_2)
	draw_arc(cup_center, cup_r, 0, TAU, 18, Colors.INK, max(1.0, _s(1.0)), true)
	draw_arc(cup_center + Vector2(_s(4.0), 0), max(2.0, _s(2.5)), -PI * 0.4, PI * 0.4, 10, Colors.INK, max(1.0, _s(1.0)), true)


# Potted plant on the left wall, between back and middle desk rows (tile 0.3, 2.7).
# Positioned clear of all SEAT tiles. Procedural polygon plant with sway.
func _draw_corner_plant() -> void:
	var base: Vector2 = iso_point(Vector2(0.3, 2.7)) + Vector2(_s(-8.0), _s(-2.0))
	# plant_potted.png is sticker-style art (cream die-cut backing) and rendered
	# as a blank white card at room scale on the P39 frames — a style alien in
	# the paper+ink room. The procedural pot stays until a clean-cut asset
	# lands (asset-gap-register). Empty space beats a white square.
	# Pot: trapezoid shape.
	var pot_top_y: float = base.y
	var pot_pts := PackedVector2Array([
		base + Vector2(_s(-10.0), 0),
		base + Vector2(_s(10.0), 0),
		base + Vector2(_s(7.0), _s(16.0)),
		base + Vector2(_s(-7.0), _s(16.0)),
	])
	draw_colored_polygon(pot_pts, Colors.ORANGE_2.lerp(Colors.INK, 0.20))
	draw_polyline(PackedVector2Array([pot_pts[0], pot_pts[1], pot_pts[2], pot_pts[3], pot_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Soil strip across the pot opening.
	draw_rect(Rect2(base.x - _s(9.0), pot_top_y - 1, _s(18.0), max(2.0, _s(2.0))), Colors.INK_2, true)
	# Three leaf ellipses, rotated by _plant_sway_angle (sinusoid driven by _ambient_time).
	var sway: float = _plant_sway_angle
	var cos_s: float = cos(sway)
	var sin_s: float = sin(sway)
	var leaf_colors: Array[Color] = [Colors.LIME_2, Colors.LIME_2.darkened(0.10), Colors.LIME.lerp(Colors.INK, 0.15)]
	var leaf_offsets: Array[Vector2] = [Vector2(_s(-6.0), _s(-10.0)), Vector2(0, _s(-16.0)), Vector2(_s(7.0), _s(-8.0))]
	for i in 3:
		var raw_offset: Vector2 = leaf_offsets[i]
		var swayed: Vector2 = Vector2(
			raw_offset.x * cos_s - raw_offset.y * sin_s,
			raw_offset.x * sin_s + raw_offset.y * cos_s
		)
		var lc: Vector2 = base + swayed
		var lpts := PackedVector2Array()
		var rx: float = _s(5.0 + float(i) * 0.5)
		var ry: float = _s(8.0 + float(i % 2) * 1.5)
		for j in 14:
			var ang: float = (float(j) / 14.0) * TAU
			var ex: float = cos(ang) * rx
			var ey: float = sin(ang) * ry - ry * 0.2
			lpts.append(lc + Vector2(ex * cos_s - ey * sin_s, ex * sin_s + ey * cos_s))
		draw_colored_polygon(lpts, leaf_colors[i])
		draw_polyline(lpts + PackedVector2Array([lpts[0]]), Colors.INK_SOFT, max(0.6, _s(0.6)))


# Sofa + floor lamp in the front-right corner.
func _draw_corner_sofa() -> void:
	# Etalon air rule: the young garage keeps only the plant and the
	# doormat; comfort furniture arrives as the studio grows.
	if GameState.team.size() < 4:
		return
	var base: Vector2 = iso_point(Vector2(float(FLOOR_TILES_X) - 0.2, float(FLOOR_TILES_Y) - 0.3))
	var seat_w: float = _s(50.0)
	var seat_d: float = _s(22.0)
	var seat_top: Vector2 = base + Vector2(_s(-12.0), _s(-16.0))
	# Seat base (top-down diamond).
	var seat_pts := PackedVector2Array([
		seat_top + Vector2(0, -seat_d * 0.45),
		seat_top + Vector2(seat_w * 0.5, -seat_d * 0.1),
		seat_top + Vector2(seat_w * 0.5, seat_d * 0.3),
		seat_top + Vector2(0, seat_d * 0.6),
		seat_top + Vector2(-seat_w * 0.5, seat_d * 0.3),
		seat_top + Vector2(-seat_w * 0.5, -seat_d * 0.1),
	])
	draw_colored_polygon(seat_pts, Colors.VIOLET_TINT.lerp(Colors.PAPER_3, 0.4))
	draw_polyline(seat_pts + PackedVector2Array([seat_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Backrest panel behind the seat.
	var back_top: Vector2 = seat_top + Vector2(-seat_w * 0.5, -seat_d * 0.45)
	var back_w: float = seat_w
	var back_h: float = _s(18.0)
	var back_pts := PackedVector2Array([
		back_top + Vector2(0, 0),
		back_top + Vector2(back_w, -seat_d * 0.35),
		back_top + Vector2(back_w, -back_h - seat_d * 0.35),
		back_top + Vector2(0, -back_h),
	])
	draw_colored_polygon(back_pts, Colors.VIOLET_TINT.lerp(Colors.INK, 0.18))
	draw_polyline(back_pts + PackedVector2Array([back_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	# Cushion on the seat.
	var pillow_center: Vector2 = seat_top + Vector2(seat_w * 0.18, -seat_d * 0.08)
	var pillow_rect := Rect2(pillow_center.x - _s(6.0), pillow_center.y - _s(4.0), _s(12.0), _s(8.0))
	draw_rect(pillow_rect, Colors.MAGENTA_TINT, true)
	draw_rect(pillow_rect, Colors.MAGENTA_2, false, max(0.8, _s(0.8)))
	# Stitching seams on the seat surface.
	var seam_col: Color = Colors.INK
	seam_col.a = 0.40
	# Centre seam running along the seat midline.
	var seam_mid_l: Vector2 = seat_top + Vector2(-seat_w * 0.5, 0)
	var seam_mid_r: Vector2 = seat_top + Vector2(seat_w * 0.5, 0)
	draw_line(seam_mid_l, seam_mid_r, seam_col, max(0.8, _s(0.8)))
	var back_mid_l: Vector2 = back_pts[0].lerp(back_pts[3], 0.5)
	var back_mid_r: Vector2 = back_pts[1].lerp(back_pts[2], 0.5)
	draw_line(back_mid_l, back_mid_r, seam_col, max(0.8, _s(0.8)))
	var lamp_base: Vector2 = base + Vector2(_s(20.0), _s(-4.0))
	draw_rect(Rect2(lamp_base.x - _s(4.0), lamp_base.y - _s(2.0), _s(8.0), _s(2.0)), Colors.INK_SOFT, true)
	var lamp_h: float = _s(38.0)
	draw_line(lamp_base, lamp_base + Vector2(0, -lamp_h), Colors.INK_SOFT, max(1.0, _s(1.5)))
	var shade_top: Vector2 = lamp_base + Vector2(0, -lamp_h)
	var shade_pts := PackedVector2Array([
		shade_top + Vector2(_s(-5.0), 0),
		shade_top + Vector2(_s(5.0), 0),
		shade_top + Vector2(_s(8.0), _s(10.0)),
		shade_top + Vector2(_s(-8.0), _s(10.0)),
	])
	draw_colored_polygon(shade_pts, Colors.MUSTARD)
	draw_polyline(PackedVector2Array([shade_pts[0], shade_pts[1], shade_pts[2], shade_pts[3], shade_pts[0]]), Colors.MUSTARD_2, max(1.0, _s(1.0)))


# Desk clutter drawn below the furniture overlay (era-specific overlay sits on top).
# Objects are placed at the desk edges so they don't conflict with the era still-life centre.
func _draw_desk_clutter() -> void:
	# Air rule from the etalon: a 2-3 person garage holds almost nothing on
	# the floor. Clutter returns as the studio grows — growth should be felt.
	if GameState.team.size() < 4:
		return
	# Waste bin under the back-left desk.
	var bin_tile: Vector2 = Vector2(1.0, 1.6)
	var bin_center: Vector2 = iso_point(bin_tile)
	# Trapezoid bucket.
	var bin_pts := PackedVector2Array([
		bin_center + Vector2(_s(-5.0), _s(-6.0)),
		bin_center + Vector2(_s(5.0), _s(-6.0)),
		bin_center + Vector2(_s(3.0), _s(6.0)),
		bin_center + Vector2(_s(-3.0), _s(6.0)),
	])
	draw_colored_polygon(bin_pts, Colors.INK_SOFT.darkened(0.10))
	draw_polyline(PackedVector2Array([bin_pts[0], bin_pts[1], bin_pts[2], bin_pts[3], bin_pts[0]]), Colors.INK, max(1.0, _s(1.0)))
	var paper_r: float = max(2.0, _s(2.5))
	draw_circle(bin_center + Vector2(_s(-1.0), _s(-7.0)), paper_r, Colors.PAPER_2)
	draw_arc(bin_center + Vector2(_s(-1.0), _s(-7.0)), paper_r, 0, TAU, 12, Colors.INK_SOFT, max(0.6, _s(0.6)), true)
	# Sticky notes on the edge of the back-centre desk (tile 5, 1).
	var stick_anchor: Vector2 = iso_point(Vector2(5.0, 1.0)) + Vector2(_s(-22.0), _s(-6.0))
	for i in 2:
		var sx: float = stick_anchor.x + float(i) * _s(4.0)
		var sy: float = stick_anchor.y - float(i) * _s(2.0)
		var sc: Color = Colors.MUSTARD if i % 2 == 0 else Colors.LIME
		draw_rect(Rect2(sx, sy, _s(4.0), _s(5.0)), sc, true)
		draw_rect(Rect2(sx, sy, _s(4.0), _s(5.0)), sc.darkened(0.15), false, max(0.4, _s(0.4)))
	# Pizza box on the front-centre desk (tile 5, 4).
	var pizza_anchor: Vector2 = iso_point(Vector2(5.0, 4.0)) + Vector2(_s(-26.0), _s(-3.0))
	var pizza_rect := Rect2(pizza_anchor.x, pizza_anchor.y, _s(16.0), _s(10.0))
	draw_rect(pizza_rect, Colors.PAPER_3, true)
	draw_rect(pizza_rect, Colors.ORANGE_2, false, max(1.0, _s(1.0)))
	draw_line(Vector2(pizza_rect.position.x, pizza_rect.position.y + _s(5.0)), Vector2(pizza_rect.end.x, pizza_rect.position.y + _s(5.0)), Colors.ORANGE_2, max(0.5, _s(0.5)))
	# Soda can on the front-right desk (tile 9, 4).
	var can_anchor: Vector2 = iso_point(Vector2(9.0, 4.0)) + Vector2(_s(20.0), _s(-8.0))
	var can_rect := Rect2(can_anchor.x, can_anchor.y, _s(5.0), _s(10.0))
	draw_rect(can_rect, Colors.MAGENTA, true)
	draw_rect(can_rect, Colors.INK, false, max(0.8, _s(0.8)))
	draw_rect(Rect2(can_rect.position.x, can_rect.position.y + _s(3.0), _s(5.0), _s(2.0)), Colors.PAPER_2, true)
	# Coffee mug on the front-left desk (tile 1, 4).
	var mug_anchor: Vector2 = iso_point(Vector2(1.0, 4.0)) + Vector2(_s(20.0), _s(-4.0))
	var mug_r: float = max(2.5, _s(3.5))
	draw_circle(mug_anchor, mug_r, Colors.PAPER_2)
	draw_arc(mug_anchor, mug_r, 0, TAU, 16, Colors.INK, max(1.0, _s(1.0)), true)
	draw_arc(mug_anchor + Vector2(_s(4.0), 0), max(1.5, _s(2.0)), -PI * 0.4, PI * 0.4, 8, Colors.INK, max(1.0, _s(1.0)), true)
	# Paper stack on the back-right desk (tile 9, 1).
	var pap_anchor: Vector2 = iso_point(Vector2(9.0, 1.0)) + Vector2(_s(-24.0), _s(-2.0))
	for i in 3:
		var py: float = pap_anchor.y + float(i) * _s(-1.0)
		var px: float = pap_anchor.x + float(i % 2) * _s(1.0)
		var pr := Rect2(px, py, _s(10.0), _s(6.0))
		draw_rect(pr, Colors.PAPER_2, true)
		draw_rect(pr, Colors.INK_SOFT, false, max(0.5, _s(0.5)))


# Cat ambient decor, front-right corner (tile ~10, 5). Curled-up body + head that
# turns toward the player when _cat_head_rotation != 0 (ambient idle layer 0).
# Hidden outside finale mode until Cloud Design ships a paper+ink silhouette
# that matches the room — the current procedural silhouette read as stylistically
# off in the 2026-06-03 playtest. Finale beat (LAYER_0_BLEEDING) still draws it
# so the "the cat looks at the player" moment continues to work.
func _draw_cat_layer0() -> void:
	if not _cat_look_in_finale_mode:
		return
	var cat_tile: Vector2 = Vector2(10.2, 5.3)
	var cat_center: Vector2 = iso_point(cat_tile)
	var cat_color: Color = Colors.INK_SOFT.lerp(Colors.PAPER_3, 0.5)
	var cat_outline: Color = Colors.INK
	var body_w: float = _s(16.0)
	var body_h: float = _s(9.0)
	draw_ellipse_outline_or_fill(cat_center, body_w, body_h, cat_color, true)
	draw_ellipse_outline_or_fill(cat_center, body_w, body_h, cat_outline, false)
	# Tail: quadratic Bézier curving right-down.
	var tail_start: Vector2 = cat_center + Vector2(_s(6.0), _s(2.0))
	var tail_ctrl: Vector2 = cat_center + Vector2(_s(13.0), _s(8.0))
	var tail_end: Vector2 = cat_center + Vector2(_s(8.0), _s(11.0))
	draw_bezier_curve_line(tail_start, tail_ctrl, tail_end, cat_outline, max(1.0, _s(1.2)))
	# Head: small circle rotated via draw_set_transform (pivot = head centre).
	var head_radius: float = _s(5.5)
	var head_offset: Vector2 = Vector2(-body_w * 0.55, -body_h * 0.6)
	var head_base: Vector2 = cat_center + head_offset
	draw_set_transform(head_base, _cat_head_rotation, Vector2.ONE)
	draw_circle(Vector2.ZERO, head_radius, cat_color)
	draw_arc(Vector2.ZERO, head_radius, 0.0, TAU, 16, cat_outline, max(1.0, _s(1.0)))
	# Ears.
	var ear_l := PackedVector2Array([
		Vector2(-head_radius * 0.5, -head_radius * 0.7),
		Vector2(-head_radius * 0.05, -head_radius * 1.3),
		Vector2(head_radius * 0.2, -head_radius * 0.6),
	])
	var ear_r := PackedVector2Array([
		Vector2(head_radius * 0.0, -head_radius * 0.7),
		Vector2(head_radius * 0.55, -head_radius * 1.3),
		Vector2(head_radius * 0.65, -head_radius * 0.5),
	])
	draw_colored_polygon(ear_l, cat_color)
	draw_polyline(PackedVector2Array([ear_l[0], ear_l[1], ear_l[2], ear_l[0]]), cat_outline, max(0.7, _s(0.7)))
	draw_colored_polygon(ear_r, cat_color)
	draw_polyline(PackedVector2Array([ear_r[0], ear_r[1], ear_r[2], ear_r[0]]), cat_outline, max(0.7, _s(0.7)))
	# Eyes: small dots normally; larger + orange when head is turned (looking at player).
	var eye_color: Color = cat_outline
	var eye_r: float = max(0.8, _s(1.0))
	if abs(_cat_head_rotation) > 0.05:
		eye_r = max(1.2, _s(1.6))
		eye_color = Colors.ORANGE
	draw_circle(Vector2(-head_radius * 0.35, -head_radius * 0.1), eye_r, eye_color)
	draw_circle(Vector2(head_radius * 0.35, -head_radius * 0.1), eye_r, eye_color)
	draw_set_transform(Vector2.ZERO)


# Ellipse helper — CanvasItem has no built-in draw_ellipse.
func draw_ellipse_outline_or_fill(center: Vector2, rx: float, ry: float, color: Color, filled: bool) -> void:
	var pts := PackedVector2Array()
	var steps: int = 24
	for i in steps:
		var a: float = float(i) / float(steps) * TAU
		pts.append(center + Vector2(cos(a) * rx * 0.5, sin(a) * ry * 0.5))
	if filled:
		draw_colored_polygon(pts, color)
	else:
		pts.append(pts[0])
		draw_polyline(pts, color, max(1.0, _s(1.0)))


# Quadratic Bézier polyline — used for the cat tail.
func draw_bezier_curve_line(start: Vector2, ctrl: Vector2, end: Vector2, color: Color, width: float) -> void:
	var steps: int = 12
	var prev: Vector2 = start
	for i in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var p: Vector2 = (1.0 - t) * (1.0 - t) * start + 2.0 * (1.0 - t) * t * ctrl + t * t * end
		draw_line(prev, p, color, width)
		prev = p


# --- Seated employee avatars (Control children) ---

func _rebuild_seats() -> void:
	for c in _avatars.values():
		(c as Node).queue_free()
	_avatars.clear()
	queue_redraw()
	# Y-sort: back row (y=1) added first, front row (y=3) last → front renders on top.
	# Godot 4 child order == draw order.
	var ordered_indices: Array[int] = []
	for i in min(GameState.team.size(), SEAT_POSITIONS.size()):
		ordered_indices.append(i)
	ordered_indices.sort_custom(func(a: int, b: int) -> bool:
		var ta: Vector2 = SEAT_POSITIONS[a]
		var tb: Vector2 = SEAT_POSITIONS[b]
		if ta.y != tb.y:
			return ta.y < tb.y
		return ta.x < tb.x)
	for i in ordered_indices:
		var emp: Employee = GameState.team[i]
		var seat: Vector2 = SEAT_POSITIONS[i]
		var avatar := _make_seated_avatar(emp, seat)
		add_child(avatar)
		_avatars[emp.id] = avatar


func _make_seated_avatar(emp: Employee, tile: Vector2) -> Control:
	# Avatar is 76×76 px — people are the heroes of the frame (etalon: the
	# person reads larger than the monitor, the face is legible from across
	# the room). clip_contents=true prevents SVG native size (96×96) from
	# overflowing. PRESET_FULL_RECT must NOT be set on any child TextureRect —
	# it would override the explicit size and cause avatars to overflow onto desks.
	# pivot_offset = (size_px/2, size_px) so pose tilts rotate around the shoulder
	# line rather than the top-left corner.
	var size_px: int = 76
	var wrap := Button.new()
	wrap.flat = true
	wrap.focus_mode = Control.FOCUS_NONE
	wrap.custom_minimum_size = Vector2(size_px, size_px)
	wrap.size = Vector2(size_px, size_px)
	# Pivot at bottom-centre (the "neck" point) so tilt rotates the head around the
	# shoulders, not the corner. tilt=0.04 rad works without a visible lateral jump.
	wrap.pivot_offset = Vector2(size_px / 2.0, size_px)
	wrap.clip_contents = true
	# _relayout_seats will apply a -42 px Y offset so the seat sits behind the desk top.
	wrap.set_meta("tile", tile)
	wrap.set_meta("emp_id", emp.id)
	# Pose meta prevents duplicate tweens when the signal fires faster than a tween finishes.
	wrap.set_meta("pose", "")
	wrap.pressed.connect(_on_seat_pressed.bind(emp.id))
	wrap.tooltip_text = "%s — %s" % [emp.employee_name, _role_hint_for(emp)]
	# Try atlas sheet first. When per-archetype 1024² sheets (3 eras × 3 poses) exist,
	# AtlasTexture handles pose/era changes as a region swap. Falls through to legacy
	# single-portrait path when the sheet file is absent.
	var arch: String = _archetype_for(emp)
	var era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var era_silhouette: String = String(ERA_ID_TO_SILHOUETTE.get(era, "early"))
	var initial_pose: String = wrap.get_meta("pose", "idle")
	if initial_pose == "":
		initial_pose = "idle"
	var atlas_path: String = _atlas_path_for_archetype(arch)
	# DS15: per-era canon portrait wins over atlas + legacy + ERA_TREAT shader.
	# Canon art already encodes the era look (8bit pixel, CD frame, future
	# hologram), so the shader pass is skipped on this branch. Falls through
	# to atlas / legacy paths when canon_id is empty or the file is absent.
	var canon_id: String = emp.canon_id if "canon_id" in emp else ""
	var canon_tex: Texture2D = null
	if canon_id != "":
		canon_tex = EraPortrait.texture_for(canon_id, era)
	if canon_tex != null:
		var tex := TextureRect.new()
		tex.texture = canon_tex
		# Pixel eras (8bit/16bit) need NEAREST — otherwise the default linear
		# filter blurs the deliberate pixel grid into a grey wash.
		if EraPortrait.is_pixel_era(era):
			tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.custom_minimum_size = Vector2(size_px, size_px)
		tex.size = Vector2(size_px, size_px)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(tex)
		wrap.set_meta("portrait_tex", tex)
		wrap.set_meta("canon_id", canon_id)
	elif ResourceLoader.exists(atlas_path):
		var sheet: Texture2D = load(atlas_path)
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet
		atlas.region = _atlas_region_for(arch, era_silhouette, initial_pose)
		var tex := TextureRect.new()
		tex.texture = atlas
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.custom_minimum_size = Vector2(size_px, size_px)
		tex.size = Vector2(size_px, size_px)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(tex)
		wrap.set_meta("atlas_tex", atlas)   # cached for later region updates
		wrap.set_meta("archetype", arch)
		# P35 era treatment + cached portrait reference for the era-crossfade
		# refresh path. See _finalize_era_crossfade for the per-era reapply.
		EraAvatarTreat.apply_to(tex, era)
		wrap.set_meta("portrait_tex", tex)
	else:
		# Legacy single-portrait path: era-specific PNG for hire_* candidates,
		# SVG portraits for starters and custom employee ids.
		var svg_path: String
		if emp.id.begins_with("hire_"):
			svg_path = _avatar_png_for(emp)
		else:
			svg_path = _avatar_svg_for(emp.id)
		if ResourceLoader.exists(svg_path):
			var tex := TextureRect.new()
			tex.texture = load(svg_path)
			# For Antigravity PNG portraits (native 1024×1024) EXPAND_IGNORE_SIZE
			# prevents the TextureRect from inflating to texture size. For old SVG
			# portraits (96×96) behaviour is identical — STRETCH_KEEP_ASPECT_CENTERED
			# centres within the explicit 56×56 bounds.
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex.custom_minimum_size = Vector2(size_px, size_px)
			tex.size = Vector2(size_px, size_px)
			# No PRESET_FULL_RECT — that would override the explicit size.
			tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
			wrap.add_child(tex)
			# P35 era treatment — same shader path as the atlas branch above.
			EraAvatarTreat.apply_to(tex, era)
			wrap.set_meta("portrait_tex", tex)
		else:
			var lbl := Label.new()
			lbl.theme_type_variation = "h3"
			lbl.text = emp.employee_name.substr(0, 1).to_upper()
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			wrap.add_child(lbl)
	# Overlay draws a deterministic scarf (colour from emp.id hash) and blink strip.
	# Scarf differentiates 6 seats visually even when two employees share an SVG portrait.
	var overlay := _AvatarOverlay.new()
	overlay.size = Vector2(size_px, size_px)
	overlay.custom_minimum_size = Vector2(size_px, size_px)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.scarf_color = _scarf_color_for(emp.id)
	overlay.era_id = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	wrap.add_child(overlay)
	wrap.set_meta("overlay", overlay)
	# Mood glyph above the head (bulb/halo/droplet/cloud). Replaces raw morale numbers.
	# Tooltip carries prose description for hover-reads.
	var mood := _MoodGlyph.new()
	mood.set_kind(_MoodGlyph.kind_from_morale(emp.morale))
	mood.position_above(Vector2(size_px, size_px))
	wrap.add_child(mood)
	wrap.set_meta("mood_glyph", mood)
	_start_blink_loop(overlay)
	_update_avatar_pose_for_emp(emp)
	_install_hover_feedback(wrap, 1.05)
	# Idle float: ±1 px Y sine, random phase so avatars don't bob in sync.
	_p20a2_attach_idle(wrap)
	# P35 aging overlay — veteran-level wrinkles/grey hair drawn on top of the
	# era-treated portrait. Skipped silently if hired_era_id is missing or the
	# AgeOverlay class isn't installed yet (Stream B).
	EraAvatarTreat.attach_age_overlay(wrap, emp, era, size_px)
	return wrap


func _avatar_svg_for(employee_id: String) -> String:
	# Returns the best available portrait path for this employee id.
	# Priority: starter override PNG → team pool PNG (hash pick) → legacy SVG fallback.
	# hire_* ids use a separate staff pool; see _avatar_png_for.
	const STARTER_OVERRIDES: Dictionary = {
		"starter_1": "res://assets/generated/characters/avatar_designer_m_01.png",
		"starter_2": "res://assets/generated/characters/avatar_coder_m_01.png",
	}
	const TEAM_POOL: Array[String] = [
		"res://assets/generated/characters/avatar_artist_f_01.png",
		"res://assets/generated/characters/avatar_artist_m_01.png",
		"res://assets/generated/characters/avatar_coder_f_01.png",
		"res://assets/generated/characters/avatar_coder_m_01.png",
		"res://assets/generated/characters/avatar_designer_f_01.png",
		"res://assets/generated/characters/avatar_designer_m_01.png",
		"res://assets/generated/characters/avatar_sound_m_01.png",
	]
	const HIRE_POOL: Array[String] = [
		"res://assets/generated/characters/avatar_staff_artist_f_02.png",
		"res://assets/generated/characters/avatar_staff_coder_m_02.png",
		"res://assets/generated/characters/avatar_staff_designer_f_02.png",
		"res://assets/generated/characters/avatar_staff_junior_m_02.png",
		"res://assets/generated/characters/avatar_staff_sound_m_02.png",
		"res://assets/generated/characters/avatar_staff_writer_f_01.png",
	]
	const SVG_FALLBACK: Array[String] = [
		"res://assets/characters/alisa.svg",
		"res://assets/characters/anya.svg",
		"res://assets/characters/dima.svg",
		"res://assets/characters/igor.svg",
	]
	# 1) Starter overrides.
	if STARTER_OVERRIDES.has(employee_id):
		var override_path: String = String(STARTER_OVERRIDES[employee_id])
		if ResourceLoader.exists(override_path):
			return override_path
	# Deterministic hash by emp.id — preserves stable assignments across reloads.
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	# 2) hire_* → staff pool.
	if employee_id.begins_with("hire_"):
		for i in HIRE_POOL.size():
			var p: String = HIRE_POOL[(h + i) % HIRE_POOL.size()]
			if ResourceLoader.exists(p):
				return p
	# 3) All others → team pool.
	for i in TEAM_POOL.size():
		var p: String = TEAM_POOL[(h + i) % TEAM_POOL.size()]
		if ResourceLoader.exists(p):
			return p
	# 4) Legacy SVG fallback.
	return SVG_FALLBACK[h % SVG_FALLBACK.size()]


# Era-specific portraits for hire_* candidates.
# Selects avatar_<spec>_era<N>.png based on dominant skill and current era index.
# Falls back to _avatar_svg_for when assets are absent or era is unknown.

# ---------------------------------------------------------------------------
# Avatar atlas helpers.
# Atlas: res://art/char_atlas.png (1024×1024).
# Layout from data/art/char_atlas.json:
#   6 archetype rows × 9 columns (3 era silhouettes × 3 poses). Cell 108×162 px.
#   Region key: "<archetype>_<era_silhouette>_<pose>" → {x, y, w, h}.
# Game-era ids map to silhouettes via ERA_ID_TO_SILHOUETTE.
# ---------------------------------------------------------------------------

const CHAR_ATLAS_PATH: String = "res://art/char_atlas.png"
const CHAR_ATLAS_JSON: String = "res://data/art/char_atlas.json"

# "explorer" and "craftsman" from earlier passes are remapped at the boundary.
const ARCH_INDEX: Dictionary = {
	"creator":       0,
	"perfectionist": 1,
	"researcher":    2,
	"team":          3,
	"leader":        4,
	"crafter":       5,
}

# Game-era id → Artdir export id (used in atmo_spec.json / props_manifest.json).
const ERA_ID_TO_ARTDIR: Dictionary = {
	"era_dawn":   "e1_dawn",
	"era_8bit":   "e2_8bit",
	"era_16bit":  "e3_16bit",
	"era_cd":     "e4_cd",
	"era_online": "e5_online",
	"era_hd":     "e6_hd",
	"era_modern": "e7_modern",
	"era_future": "e89_future",
}

# Game-era id → silhouette key in char_atlas.json.
# Phase 2 eras reuse "late" until Artdir ships per-era silhouettes.
const ERA_ID_TO_SILHOUETTE: Dictionary = {
	"era_dawn":   "early",
	"era_8bit":   "mid",
	"era_16bit":  "late",
	"era_cd":     "late",
	"era_online": "late",
	"era_hd":     "late",
	"era_modern": "late",
	"era_future": "late",
}

# In-engine pose → atlas pose. Atlas only has idle/work/happy; multiple in-engine
# states map to the same atlas key.
const POSE_TO_ATLAS: Dictionary = {
	"idle":       "idle",
	"resting":    "idle",
	"low_morale": "idle",
	"working":    "work",
	"work":       "work",
	"happy":      "happy",
}

# Loaded lazily from CHAR_ATLAS_JSON. Empty until first lookup.
var _char_atlas_regions: Dictionary = {}


func _load_char_atlas_regions() -> void:
	if not _char_atlas_regions.is_empty():
		return
	if not FileAccess.file_exists(CHAR_ATLAS_JSON):
		push_warning("char_atlas.json missing at %s" % CHAR_ATLAS_JSON)
		return
	var f := FileAccess.open(CHAR_ATLAS_JSON, FileAccess.READ)
	if f == null:
		push_warning("char_atlas.json cannot be opened")
		return
	var raw_text: String = f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_warning("char_atlas.json malformed (root is not a Dictionary)")
		return
	var regions = parsed.get("regions", {})
	if regions is Dictionary:
		_char_atlas_regions = regions


func _atlas_region_for(arch: String, era_silhouette: String, pose: String) -> Rect2:
	# Falls back to Rect2(0,0,108,162) when a region is missing — guarantees
	# AtlasTexture has a valid region even if the JSON ships incomplete.
	if _char_atlas_regions.is_empty():
		_load_char_atlas_regions()
	var pose_key: String = String(POSE_TO_ATLAS.get(pose, "idle"))
	var key: String = "%s_%s_%s" % [arch, era_silhouette, pose_key]
	var raw = _char_atlas_regions.get(key, null)
	if not (raw is Dictionary):
		return Rect2(0, 0, 108, 162)
	var r: Dictionary = raw
	return Rect2(
		float(r.get("x", 0)),
		float(r.get("y", 0)),
		float(r.get("w", 108)),
		float(r.get("h", 162)),
	)


func _atlas_path_for_archetype(_arch: String) -> String:
	# Single shared sheet for every archetype — see char_atlas.json meta.sheet.
	# ResourceLoader.exists() falls through to the legacy PNG path in
	# _make_seated_avatar while the painted sheet is still in the iterator
	# pipeline (H3 illustrator delivery).
	return CHAR_ATLAS_PATH


func _archetype_for(emp: Employee) -> String:
	# Once Employee exposes a stable archetype field this returns it directly.
	# Until then a deterministic hash from emp.id keeps avatars stable across
	# reloads while staying visually varied across archetypes.
	if emp.has_method("get_archetype"):
		var raw: String = String(emp.get_archetype())
		# Normalise legacy archetype names to the atlas vocabulary.
		match raw:
			"explorer":  return "researcher"
			"craftsman": return "crafter"
			_:           return raw
	var archetypes: Array = ARCH_INDEX.keys()
	var idx: int = abs(hash(emp.id)) % archetypes.size()
	return String(archetypes[idx])


func _dominant_spec(emp: Employee) -> String:
	# Returns "artist"/"coder"/"designer"/"sound" based on highest skill value.
	var best_key: String = "art"
	var best_val: float = -1.0
	for k in ["art", "code", "design", "sound"]:
		var v: float = float(emp.skills.get(k, 0.0))
		if v > best_val:
			best_val = v
			best_key = k
	match best_key:
		"art":    return "artist"
		"code":   return "coder"
		"design": return "designer"
		"sound":  return "sound"
		_:        return "artist"


func _avatar_png_for(emp: Employee) -> String:
	# Era-specific portrait for hire_* candidates. Starter overrides (Алекс/Бора)
	# still go through _avatar_svg_for directly; this function is only called for hire_*.
	const ERA_IDX: Dictionary = {
		"era_dawn":   1,
		"era_8bit":   2,
		"era_16bit":  3,
		"era_3d":     4,
		"era_online": 5,
		"era_modern": 6,
	}
	var era_data: Dictionary = EraManager.current_era()
	var era_id: String = String(era_data.get("id", "era_dawn"))
	var era_n: int = int(ERA_IDX.get(era_id, 0))
	if era_n == 0:
		return _avatar_svg_for(emp.id)
	var spec: String = _dominant_spec(emp)
	var direct: String = "res://assets/generated/evolution/avatars/avatar_%s_era%d.png" % [spec, era_n]
	if ResourceLoader.exists(direct):
		return direct
	# Try other specs for this era index.
	for fallback_spec in ["artist", "coder", "designer", "sound"]:
		var p: String = "res://assets/generated/evolution/avatars/avatar_%s_era%d.png" % [fallback_spec, era_n]
		if ResourceLoader.exists(p):
			return p
	return _avatar_svg_for(emp.id)


# Deterministic scarf colour from emp.id — gives each seat a distinct hue
# even when two employees share an SVG portrait.
func _scarf_color_for(employee_id: String) -> Color:
	var palette: Array[Color] = [Colors.MAGENTA, Colors.BLUE, Colors.LIME, Colors.MUSTARD, Colors.ORANGE, Colors.VIOLET]
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	return palette[h % palette.size()]


# Blink loop for the avatar overlay: every 3–5 s a brief (80 ms) black bar
# sweeps the eye-line. Recursively reschedules itself.
func _start_blink_loop(overlay: Control) -> void:
	if not is_instance_valid(overlay):
		return
	var delay: float = randf_range(3.0, 5.0)
	var t: SceneTreeTimer = get_tree().create_timer(delay)
	t.timeout.connect(func() -> void:
		if not is_instance_valid(overlay):
			return
		overlay.set("blinking", true)
		overlay.queue_redraw()
		var t2: SceneTreeTimer = get_tree().create_timer(0.08)
		t2.timeout.connect(func() -> void:
			if not is_instance_valid(overlay):
				return
			overlay.set("blinking", false)
			overlay.queue_redraw()
			_start_blink_loop(overlay)))


# Avatar pose machine.
# low_morale (morale < 30): slightly hunched, small scale-down.
# working (active project): 0.04 rad forward tilt.
# resting: upright, no tilt.
# "pose" meta prevents launching a tween on top of an in-progress tween.
func _update_avatar_pose_for_emp(emp: Employee) -> void:
	if emp == null or not _avatars.has(emp.id):
		return
	var wrap = _avatars[emp.id]
	if wrap == null or not is_instance_valid(wrap):
		return
	var ctrl: Control = wrap as Control
	var new_pose: String = "resting"
	if emp.morale < 30.0:
		new_pose = "low_morale"
	elif GameState.has_active_project():
		new_pose = "working"
	var prev_pose: String = String(ctrl.get_meta("pose", ""))
	if prev_pose == new_pose:
		return
	ctrl.set_meta("pose", new_pose)
	# When an atlas sheet is active, update the region to the matching pose cell.
	# Pose names in _update_avatar_pose_for_emp use "working"/"low_morale"/"resting"
	# while the atlas grid uses "idle"/"working"/"happy". Map accordingly.
	var atlas: AtlasTexture = ctrl.get_meta("atlas_tex", null)
	if atlas != null:
		var atlas_pose: String
		match new_pose:
			"working":    atlas_pose = "working"
			"low_morale": atlas_pose = "idle"
			_:            atlas_pose = "idle"
		var atlas_era: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
		var atlas_silhouette: String = String(ERA_ID_TO_SILHOUETTE.get(atlas_era, "early"))
		var atlas_arch: String = String(ctrl.get_meta("archetype", "creator"))
		atlas.region = _atlas_region_for(atlas_arch, atlas_silhouette, atlas_pose)
	var tw: Tween = ctrl.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	match new_pose:
		"working":
			tw.tween_property(ctrl, "rotation", 0.04, 0.25)
			tw.parallel().tween_property(ctrl, "scale", Vector2.ONE, 0.25)
		"low_morale":
			tw.tween_property(ctrl, "rotation", -0.05, 0.3)
			tw.parallel().tween_property(ctrl, "scale", Vector2(0.92, 0.92), 0.3)
		_:
			tw.tween_property(ctrl, "rotation", 0.0, 0.25)
			tw.parallel().tween_property(ctrl, "scale", Vector2.ONE, 0.25)


func _update_all_avatar_poses() -> void:
	for emp in GameState.team:
		_update_avatar_pose_for_emp(emp)


# Role label from dominant skill — used in avatar tooltip.
# Duplicated from phase_0_ui.gd so StudioRoom stays self-contained (no get_parent()).
func _role_hint_for(emp: Employee) -> String:
	var best_stage: String = ""
	var best_value: float = -1.0
	for stage in ["design", "code", "art", "sound"]:
		var v: float = emp.skill_for(stage)
		if v > best_value:
			best_value = v
			best_stage = stage
	if best_value < 0.55:
		return "универсал"
	match best_stage:
		"design": return "дизайнер"
		"code":   return "программист"
		"art":    return "художник"
		"sound":  return "звуковик"
	return "член команды"


# HiringDropZone sits at the bottom-centre of the room panel, always visible.
# Position computed on layout changes (resized + team_changed), not per frame.
func _relayout_drop_zone() -> void:
	if _hire_drop_zone == null or not is_instance_valid(_hire_drop_zone):
		return
	var zone_w: float = clampf(size.x * 0.45, 180.0, 320.0)
	var zone_h: float = 44.0
	var zone_x: float = (size.x - zone_w) * 0.5
	var zone_y: float = size.y - zone_h - 8.0
	_hire_drop_zone.position = Vector2(zone_x, zone_y)
	_hire_drop_zone.size = Vector2(zone_w, zone_h)


# DnD hire callback. HiringManager.hire() has already run inside HiringDropZone.drop_data.
# GameState.add_employee emits team_changed → _on_team_changed rebuilds the seat.
func _on_dnd_candidate_dropped(candidate_id: String) -> void:
	push_warning("HiringDropZone: hired %s via DnD" % candidate_id)


func _relayout_seats() -> void:
	# Recompute _origin here — _relayout_seats may fire before the first _draw
	# (via call_deferred in _ready). Without this, avatars land at iso_point()
	# computed with stale TILE_W values. Must match the formula in _draw exactly.
	_refresh_iso_scale()
	var floor_depth: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * TILE_D * 0.5
	var content_h: float = floor_depth + WALL_HEIGHT
	var top_pad: float = max(12.0, (size.y - content_h) * 0.5)
	var iso_center_offset_x: float = (float(FLOOR_TILES_X) - float(FLOOR_TILES_Y)) * TILE_W * 0.25
	_origin = Vector2(size.x / 2.0 - iso_center_offset_x, WALL_HEIGHT + top_pad)
	# Skip avatars in fade-out (employee leaving) — their tween owns position.
	# The "leaving" meta replaces the old modulate-alpha proxy: a spawn tween
	# frozen mid-flight (dev-skip boot race) left avatars stuck invisible at
	# stale positions forever, because alpha<0.99 also blocked re-seating.
	for emp_id in _avatars.keys():
		var ctrl: Control = _avatars[emp_id]
		if ctrl == null or not is_instance_valid(ctrl):
			continue
		if ctrl.has_meta("leaving"):
			continue
		var tile: Vector2 = ctrl.get_meta("tile")
		var iso_pos: Vector2 = iso_point(tile)
		# -42 Y keeps the feet planted where the 56 px avatar used to sit while
		# the taller 76 px frame lifts the head clear above the monitor.
		ctrl.position = iso_pos - ctrl.size / 2.0 - Vector2(0, 42)
		# Recovery: an avatar that is neither leaving nor mid-spawn must be
		# fully visible — a dead spawn tween must never hide the team.
		if ctrl.modulate.a < 0.99 and not ctrl.has_meta("spawning"):
			ctrl.modulate.a = 1.0
			ctrl.scale = Vector2.ONE
	# Life event markers track their avatar (top-right).
	for emp_id in _life_event_markers.keys():
		var marker: Control = _life_event_markers[emp_id]
		if marker == null or not is_instance_valid(marker):
			continue
		if not _avatars.has(emp_id):
			continue
		var avatar: Control = _avatars[emp_id]
		if avatar == null or not is_instance_valid(avatar):
			continue
		marker.position = avatar.position + Vector2(avatar.size.x - marker.size.x, -20.0)
	# Stage badges: top-left of avatar (does not overlap life-marker on right or work-tick at centre).
	for emp_id in _stage_badges.keys():
		var badge: Control = _stage_badges[emp_id]
		if badge == null or not is_instance_valid(badge):
			continue
		if not _avatars.has(emp_id):
			continue
		var av: Control = _avatars[emp_id]
		if av == null or not is_instance_valid(av):
			continue
		# Etalon callout: the badge floats centred ABOVE the head, one style
		# for every era — not pinned to the avatar's corner.
		badge.position = av.position + Vector2((av.size.x - 16.0) * 0.5, -24.0)
	# Focus glow halos: same anchor as badges, inset by (FOCUS_GLOW_DIAMETER − 16) / 2
	# so the 28 px halo sits centred behind the 16 px badge (6 px inset each side).
	for emp_id in _focus_glow_halos.keys():
		var halo: Control = _focus_glow_halos[emp_id]
		if halo == null or not is_instance_valid(halo):
			continue
		if not _avatars.has(emp_id):
			continue
		var av_h: Control = _avatars[emp_id]
		if av_h == null or not is_instance_valid(av_h):
			continue
		var center_offset_h: float = float(FOCUS_GLOW_DIAMETER - 16) * 0.5
		halo.position = av_h.position + Vector2((av_h.size.x - 16.0) * 0.5 - center_offset_h, -24.0 - center_offset_h)
	# Coffee steam re-anchors to the cup position which moves when the scale changes.
	_relayout_coffee_steam()


func _on_seat_pressed(employee_id: String) -> void:
	employee_clicked.emit(employee_id)


# --- Signals ---

func _on_team_changed() -> void:
	# Incremental update: pop-in new avatars, leave existing ones unchanged.
	# Removal is handled by _on_employee_left (fade-out + erase).
	var current_ids: Array[String] = []
	for emp in GameState.team:
		current_ids.append(emp.id)
	var added: Array[String] = []
	for id in current_ids:
		if not _seen_emp_ids.has(id):
			added.append(id)
	# Removals are handled via employee_left signal (fade-out → _avatars.erase).
	# Any leftover here is a desync that will be ignored safely.
	for emp_id in added:
		var emp: Employee = GameState.find_employee(emp_id)
		if emp == null:
			continue
		# Find first unoccupied seat.
		var seat_idx: int = -1
		for i in SEAT_POSITIONS.size():
			var occupied: bool = false
			for existing_id in _avatars.keys():
				var existing: Control = _avatars[existing_id]
				if existing != null and existing.has_meta("tile") and existing.get_meta("tile") == SEAT_POSITIONS[i]:
					occupied = true
					break
			if not occupied:
				seat_idx = i
				break
		if seat_idx < 0:
			continue
		var avatar := _make_seated_avatar(emp, SEAT_POSITIONS[seat_idx])
		add_child(avatar)
		_avatars[emp.id] = avatar
		# Seat the fresh avatar at its iso target before _animate_new_avatar runs.
		# Bounce-landing captures avatar.position as the destination — without
		# this pre-seat the new hire would bounce-land at (0,0) and leave a stray
		# circle in the top-left corner until the next resize fired.
		_relayout_seats()
		_animate_new_avatar(avatar)
		if GameState.has_active_project():
			_create_stage_badge_for(emp.id)
			_ensure_focus_glow_for(emp.id)
	_seen_emp_ids = current_ids
	if _coffee_steam != null and is_instance_valid(_coffee_steam):
		_coffee_steam.emitting = GameState.team.size() >= 4
	queue_redraw()
	_relayout_seats()


# New avatar entrance: bounce from off-screen (TweenHelpers.bounce_landing) + lime "+" glyph.
func _animate_new_avatar(avatar: Control) -> void:
	if avatar == null:
		return
	# No bounce before the room has a settled layout (early dev-skip boot):
	# the tween would capture a garbage target and strand the avatar
	# off-screen. Static placement via _relayout_seats is already correct.
	if size.x < 2.0 or size.y < 2.0:
		return
	var final_pos: Vector2 = avatar.position
	avatar.set_meta("spawning", true)
	var tw: Tween = TweenHelpers.bounce_landing(avatar, final_pos)
	if tw != null:
		# Settle guarantee — whatever happens to the tween, the avatar ends
		# visible at its seat (the relayout recovery path needs the meta gone).
		tw.finished.connect(func() -> void:
			if is_instance_valid(avatar):
				avatar.remove_meta("spawning")
				avatar.modulate.a = 1.0
				avatar.scale = Vector2.ONE)
	else:
		avatar.remove_meta("spawning")
	_spawn_overhead_glyph(avatar, "+", Colors.LIME_2, 1.2)
	_trigger_team_bubble("hire")


func _on_project_started(_project) -> void:
	_ensure_project_poster_visible()
	_ensure_stage_badges()
	_update_all_avatar_poses()
	# Prime the counters so pulse-line and hot-stage update on the very next tick.
	_pulse_line_tick_counter = PULSE_LINE_EVERY_TICKS - 1
	_refresh_poster_hot_stage()
	_refresh_poster_pulse_line()
	_ensure_focus_glows_for_all()
	_focus_prose_tick_counter = PROSE_REFRESH_TICKS - 1
	_refresh_focus_prose_line()


func _on_project_progressed(_project) -> void:
	# 2–3 quality ticks per progress step, colour-coded (LIME/MUSTARD/MAGENTA) by
	# tick quality so the player sees the "hot vs. slow" signal each week.
	_spawn_quality_ticks()
	_refresh_stage_badges()
	_refresh_poster_stage_strip()
	_refresh_poster_stage_bars()
	_refresh_poster_hot_stage()
	_refresh_poster_pulse_line()
	_refresh_all_focus_glows()


func _on_project_released(_rg) -> void:
	_play_release_celebration()
	_hide_all_stage_badges()
	_hide_project_poster_delayed()
	_hide_all_focus_glows()
	_refresh_focus_prose_line()
	# Delay pose reset so the jump tween (~0.3 s) in _play_release_celebration
	# can finish before rotation tween begins. Without the delay the Y axis drifts.
	var t := Timer.new()
	t.one_shot = true
	t.wait_time = 0.4
	add_child(t)
	t.start()
	t.timeout.connect(func():
		_update_all_avatar_poses()
		if is_instance_valid(t):
			t.queue_free())


func _on_employee_left(employee: Employee, _reason: String) -> void:
	# Fade-out + scale + slide down, then queue_free.
	if not _avatars.has(employee.id):
		return
	var avatar: Control = _avatars[employee.id]
	if avatar == null or not is_instance_valid(avatar):
		_avatars.erase(employee.id)
		return
	if _life_event_markers.has(employee.id):
		var marker: Control = _life_event_markers[employee.id]
		if is_instance_valid(marker):
			marker.queue_free()
		_life_event_markers.erase(employee.id)
	# Fade the stage badge in parallel with the avatar fade.
	if _stage_badges.has(employee.id):
		var badge: Control = _stage_badges[employee.id]
		if is_instance_valid(badge):
			var btw: Tween = create_tween()
			btw.tween_property(badge, "modulate:a", 0.0, Spacing.MOTION_BASE)
			btw.tween_callback(func():
				if is_instance_valid(badge):
					badge.queue_free())
		_stage_badges.erase(employee.id)
	# Halo follows the badge: fade together so the disc doesn't outlive the stage indicator.
	if _focus_glow_halos.has(employee.id):
		var halo_left: Control = _focus_glow_halos[employee.id]
		if is_instance_valid(halo_left):
			if halo_left.has_meta("pulse_tween"):
				var prev_left: Variant = halo_left.get_meta("pulse_tween")
				if prev_left != null and prev_left is Tween and (prev_left as Tween).is_valid():
					(prev_left as Tween).kill()
			var htw: Tween = create_tween()
			htw.tween_property(halo_left, "modulate:a", 0.0, Spacing.MOTION_BASE)
			htw.tween_callback(func():
				if is_instance_valid(halo_left):
					halo_left.queue_free())
		_focus_glow_halos.erase(employee.id)
	avatar.set_meta("leaving", true)
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(avatar, "modulate:a", 0.0, 1.5)
	tw.tween_property(avatar, "scale", Vector2(0.7, 0.7), 1.5)
	tw.tween_property(avatar, "position:y", avatar.position.y + 40.0, 1.5)
	tw.chain().tween_callback(func():
		if is_instance_valid(avatar):
			avatar.queue_free())
	_avatars.erase(employee.id)
	_seen_emp_ids.erase(employee.id)
	_trigger_team_bubble("fire")


# Morale signal handler: updates pose (working/resting/low_morale) and mood glyph.
# Mood glyph lets the player read morale state without seeing a raw number.
func _on_morale_changed(employee: Employee, _delta: float, _reason: String) -> void:
	if employee == null:
		return
	_update_avatar_pose_for_emp(employee)
	if _avatars.has(employee.id):
		var wrap = _avatars[employee.id]
		if wrap != null and is_instance_valid(wrap):
			var glyph_v: Variant = (wrap as Control).get_meta("mood_glyph", null)
			if glyph_v != null and glyph_v is _MoodGlyph and is_instance_valid(glyph_v as Node):
				(glyph_v as _MoodGlyph).set_kind(_MoodGlyph.kind_from_morale(employee.morale))


func _on_life_event_pending(event: Dictionary) -> void:
	var emp_id: String = String(event.get("employee_id", ""))
	if emp_id == "":
		return
	if not _avatars.has(emp_id):
		return
	if _life_event_markers.has(emp_id):
		return
	var avatar: Control = _avatars[emp_id]
	if avatar == null or not is_instance_valid(avatar):
		return
	var marker := _make_life_event_marker()
	add_child(marker)
	marker.position = avatar.position + Vector2(avatar.size.x - marker.size.x, -20.0)
	_life_event_markers[emp_id] = marker
	# Pop-in animation; marker stays until event is resolved.
	marker.modulate.a = 0.0
	marker.scale = Vector2(0.6, 0.6)
	marker.pivot_offset = marker.size / 2.0
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(marker, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw.tween_property(marker, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	# Hide stage badge while a life event is pending (they occupy the same space).
	_hide_stage_badge_for(emp_id)
	var ev_type: String = String(event.get("type", ""))
	if "crunch" in ev_type or "burnout" in ev_type or "overtime" in ev_type:
		_trigger_team_bubble("crunch_start")


func _on_life_event_resolved(event: Dictionary, _choice_key: String) -> void:
	var emp_id: String = String(event.get("employee_id", ""))
	if emp_id == "" or not _life_event_markers.has(emp_id):
		return
	var marker: Control = _life_event_markers[emp_id]
	if marker == null or not is_instance_valid(marker):
		_life_event_markers.erase(emp_id)
		return
	var tw: Tween = create_tween()
	tw.tween_property(marker, "modulate:a", 0.0, 0.4)
	tw.tween_callback(func():
		if is_instance_valid(marker):
			marker.queue_free())
	_life_event_markers.erase(emp_id)
	_show_stage_badge_for(emp_id)
	var ev_type: String = String(event.get("type", ""))
	if "crunch" in ev_type or "burnout" in ev_type or "overtime" in ev_type:
		_trigger_team_bubble("crunch_end")


# Public: shows a training star above the avatar. Called by phase_0_ui after training completes.
func on_employee_trained(emp_id: String, stage: String) -> void:
	if not _avatars.has(emp_id):
		return
	var avatar: Control = _avatars[emp_id]
	if avatar == null or not is_instance_valid(avatar):
		return
	var color: Color = Colors.for_stage(stage)
	_spawn_overhead_glyph(avatar, "★", color, 1.2)


# Floating glyph above an avatar that fades out and drifts upward.
# Used for hire "+" (lime) and training "★" (stage colour).
func _spawn_overhead_glyph(avatar: Control, text: String, color: Color, lifetime: float) -> void:
	if avatar == null:
		return
	var lbl := Label.new()
	lbl.text = text
	lbl.theme_type_variation = "h3"
	lbl.add_theme_color_override("font_color", color)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lbl)
	await get_tree().process_frame
	if not is_instance_valid(lbl):
		return
	lbl.position = avatar.position + Vector2((avatar.size.x - lbl.size.x) / 2.0, -16.0)
	lbl.modulate.a = 0.0
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 1.0, lifetime * 0.3)
	tw.tween_property(lbl, "modulate:a", 0.0, lifetime * 0.7).set_delay(lifetime * 0.3)
	tw.tween_property(lbl, "position:y", lbl.position.y - 40.0, lifetime)
	tw.chain().tween_callback(lbl.queue_free)


# =============================================================================
# Team speech bubbles.
# Event path (_trigger_team_bubble): release / crunch / hire / era_change reactions.
# Idle path (_setup_idle_chatter_timer → _fire_idle_chatter): 25–40 s real-time
# loop, category-weighted (work 45% / life 20% / world 15% / relationship 15% / money 5%).
# Max 1 bubble per employee. Lifetime 3–5 s. Fade-in 0.2 s, fade-out 0.4 s.
# =============================================================================

const IDLE_CHATTER_MIN_SEC: float = 25.0
const IDLE_CHATTER_MAX_SEC: float = 40.0
# Warm-start: first bubble fires quickly (5–12 s) so the room feels alive immediately.
const IDLE_CHATTER_WARM_MIN_SEC: float = 5.0
const IDLE_CHATTER_WARM_MAX_SEC: float = 12.0
var _idle_chatter_timer: Timer = null
var _idle_chatter_first_fired: bool = false


func _setup_idle_chatter_timer() -> void:
	if _idle_chatter_timer != null and is_instance_valid(_idle_chatter_timer):
		return
	_idle_chatter_timer = Timer.new()
	_idle_chatter_timer.one_shot = true
	_idle_chatter_timer.autostart = false
	add_child(_idle_chatter_timer)
	_idle_chatter_timer.timeout.connect(_fire_idle_chatter)
	# First fire uses the warm window so the room speaks within seconds.
	_idle_chatter_timer.start(_rng.randf_range(IDLE_CHATTER_WARM_MIN_SEC, IDLE_CHATTER_WARM_MAX_SEC))


func _fire_idle_chatter() -> void:
	# Skip cleanly when there's nobody home, when a bubble is already up
	# (max 1 on the studio at a time per PO directive), or when we're paused
	# in a modal. The timer keeps rescheduling itself so we recover naturally.
	if not _avatars.is_empty() and _speech_bubbles.is_empty():
		var era_id: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
		var text: String = ""
		# When a project is active and the roll wins, substitute a project-specific
		# task line built at runtime from the dominant focus stage + era.
		# The player sees "Бор пишет ИИ-боссов" because their slider says code,
		# not because JSON happened to roll a code-flavoured line.
		if GameState.has_active_project() and _rng.randf() < TASK_BUBBLE_CHANCE:
			text = _build_focus_task_bubble_text(era_id)
		if text == "":
			text = AntigravityContent.pick_team_chatter(era_id)
		if text != "":
			_spawn_bubble_for_text(text)
	# Re-arm: warm-start is one-shot, every subsequent fire uses the regular cadence.
	_idle_chatter_first_fired = true
	if _idle_chatter_timer != null and is_instance_valid(_idle_chatter_timer):
		_idle_chatter_timer.start(_rng.randf_range(IDLE_CHATTER_MIN_SEC, IDLE_CHATTER_MAX_SEC))


# Verdict-aware release reaction. Falls back to "project_released" pool for neutral ratings (40–70).
func _on_project_released_chatter(released_game) -> void:
	if released_game == null:
		return
	var rating: int = int(released_game.get("rating"))
	if rating >= 70:
		_trigger_team_bubble("release_success")
	elif rating <= 40:
		_trigger_team_bubble("release_flop")
	else:
		_trigger_team_bubble("project_released")


func _trigger_team_bubble(trigger: String) -> void:
	if _avatars.is_empty():
		return
	var era_id: String = _drawn_era_id if _drawn_era_id != "" else "era_dawn"
	var text: String = AntigravityContent.get_team_reply(trigger, era_id)
	if text == "":
		return
	_spawn_bubble_for_text(text)


# Shared bubble-spawn: one bubble at a time, random avatar, lifetime 3.5–4.5 s.
func _spawn_bubble_for_text(text: String) -> void:
	if _avatars.is_empty() or text == "":
		return
	if not _speech_bubbles.is_empty():
		return
	var candidates: Array = []
	for emp_id in _avatars.keys():
		if not _speech_bubbles.has(emp_id):
			candidates.append(emp_id)
	if candidates.is_empty():
		return
	var picked_id: String = String(candidates[_rng.randi() % candidates.size()])
	var avatar: Control = _avatars.get(picked_id)
	if avatar == null or not is_instance_valid(avatar):
		return
	var bubble := _make_speech_bubble(text)
	add_child(bubble)
	var bx: float = avatar.position.x + (avatar.size.x - bubble.size.x) * 0.5
	var by: float = avatar.position.y - bubble.size.y - 8.0
	bubble.position = Vector2(bx, by)
	bubble.position.x = clampf(bubble.position.x, 4.0, size.x - bubble.size.x - 4.0)
	bubble.position.y = clampf(bubble.position.y, 4.0, size.y - bubble.size.y - 4.0)
	bubble.modulate.a = 0.0
	var tw_in := create_tween()
	tw_in.tween_property(bubble, "modulate:a", 1.0, 0.20)
	_speech_bubbles[picked_id] = bubble
	var lifetime: float = _rng.randf_range(3.5, 4.5)
	var tw_out := create_tween()
	tw_out.tween_interval(lifetime)
	tw_out.tween_property(bubble, "modulate:a", 0.0, 0.40)
	tw_out.tween_callback(func() -> void:
		_speech_bubbles.erase(picked_id)
		if is_instance_valid(bubble):
			bubble.queue_free())


# 240×80 px fits 2–3 lines at font_size=15.
func _make_speech_bubble(text: String) -> Control:
	var panel := _SpeechBubblePanel.new()
	panel.bubble_text = text
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(240.0, 80.0)
	panel.size = Vector2(240.0, 80.0)
	return panel


# "!" life-event marker (permanent; does not fade like a work-tick).
func _make_life_event_marker() -> Control:
	var wrap := Control.new()
	var diameter: int = 24
	wrap.custom_minimum_size = Vector2(diameter, diameter)
	wrap.size = Vector2(diameter, diameter)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var circle := _CircleDraw.new()
	circle.diameter = diameter
	circle.color = Colors.MAGENTA
	circle.position = Vector2.ZERO
	circle.size = Vector2(diameter, diameter)
	wrap.add_child(circle)
	var glyph := Label.new()
	glyph.text = "!"
	glyph.theme_type_variation = "h3"
	glyph.add_theme_color_override("font_color", Colors.PAPER_2)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.size = Vector2(diameter, diameter)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(glyph)
	return wrap


# Release celebration: every avatar jumps + confetti burst.
func _play_release_celebration() -> void:
	# Each avatar jumps at a random 0-100 ms delay for a cascade effect.
	for emp_id in _avatars.keys():
		var avatar: Control = _avatars[emp_id]
		if avatar == null or not is_instance_valid(avatar):
			continue
		var delay: float = _rng.randf_range(0.0, 0.1)
		var start_y: float = avatar.position.y
		var tw: Tween = create_tween().set_trans(Tween.TRANS_QUART)
		tw.tween_interval(delay)
		tw.tween_property(avatar, "position:y", start_y - 16.0, 0.15).set_ease(Tween.EASE_OUT)
		tw.tween_property(avatar, "position:y", start_y, 0.15).set_ease(Tween.EASE_IN)
	# Confetti: 8–12 ColorRect squares (4×4 px), random stage colours, fall down.
	var count: int = _rng.randi_range(8, 12)
	var stage_colors: Array[Color] = [Colors.BLUE, Colors.VIOLET, Colors.ORANGE, Colors.LIME, Colors.MAGENTA, Colors.MUSTARD]
	for _i in count:
		var c := ColorRect.new()
		c.size = Vector2(4, 4)
		c.color = stage_colors[_rng.randi() % stage_colors.size()]
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
		c.position = Vector2(_rng.randf_range(size.x * 0.2, size.x * 0.8), 40.0)
		var target_y: float = c.position.y + _rng.randf_range(120.0, 220.0)
		var target_x: float = c.position.x + _rng.randf_range(-40.0, 40.0)
		var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
		tw.tween_property(c, "position:y", target_y, 1.0)
		tw.tween_property(c, "position:x", target_x, 1.0)
		tw.tween_property(c, "modulate:a", 0.0, 1.0)
		tw.chain().tween_callback(c.queue_free)


func _on_week_tick(week: int) -> void:
	queue_redraw()
	# Era change detection: cross-fade furniture overlay (0.8 s) on era transition.
	var current_era_id: String = String(EraManager.current_era().get("id", ""))
	if current_era_id != "" and current_era_id != _drawn_era_id:
		_start_era_furniture_crossfade(current_era_id)
		_trigger_team_bubble("era_change")
	# Idle micro-animation every ~3rd tick (body-bounce) — "time is passing" signal
	# even when there is no active project and work-ticks are not spawning.
	if week % 3 == 0 and not _avatars.is_empty():
		_play_idle_microanim()
	# `deadline_close` keeps week-tick gating because it's tied to the project ETA.
	# General idle chatter moved to a real-time 25–40 s timer (see _setup_idle_chatter_timer).
	if week - _last_idle_week >= 4 and GameState.has_active_project():
		var proj: Project = GameState.current_project
		var end_week_v: Variant = proj.get("estimated_end_week")
		if end_week_v != null:
			var weeks_left: int = max(0, int(end_week_v) - week)
			if weeks_left <= 3:
				_last_idle_week = week
				_trigger_team_bubble("deadline_close")
	_focus_prose_tick_counter += 1
	if _focus_prose_tick_counter >= PROSE_REFRESH_TICKS:
		_focus_prose_tick_counter = 0
		_refresh_focus_prose_line()


# Ambient tick at 10 fps (0.1 s interval) — drives all slow sinusoidal animations.
# One queue_redraw() per tick covers all updated variables.
func _on_ambient_tick() -> void:
	_ambient_time += 0.10
	# Each element keeps its own random phase (artdir storyboard: random phase
	# per node, so the room breathes instead of pulsing in lockstep).
	# Sun alpha: 0.85–1.0, period ≈5 s.
	_sun_flicker_alpha = 0.85 + 0.15 * (0.5 + 0.5 * sin(_phase_sun + _ambient_time * TAU / 5.0))
	# Plant sway: ±0.035 rad, period ≈6 s.
	_plant_sway_angle = 0.035 * sin(_phase_plant + _ambient_time * TAU / 6.0)
	# Window light patch alpha: 0.0–0.08, period ≈8 s.
	_window_light_alpha = 0.04 + 0.04 * sin(_phase_window + _ambient_time * TAU / 8.0)
	# Monitor screen flicker: 0.95–1.05, period ≈4 s.
	_monitor_flicker = 1.0 + 0.05 * sin(_phase_monitor + _ambient_time * TAU / 4.0)
	# Apply to furniture overlay (rgb only; alpha is owned by the crossfade tween).
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay) and _furniture_overlay_next == null:
		var f: float = _monitor_flicker
		_furniture_overlay.modulate.r = f
		_furniture_overlay.modulate.g = f
		_furniture_overlay.modulate.b = f
	_tick_cat_look_timer(0.10)
	_tick_lamp_flicker(0.10)
	queue_redraw()


# Sharp ambient flicker state machine:
#   gap-counting -> active dip (0.2 s) -> gap-counting with a new random gap.
# Produces a brief, noticeable dim of the room key light every 8–15 seconds.
func _tick_lamp_flicker(delta: float) -> void:
	if _lamp_flicker_active_left > 0.0:
		_lamp_flicker_active_left -= delta
		if _lamp_flicker_active_left <= 0.0:
			_lamp_flicker_active_left = 0.0
			_lamp_flicker_multiplier = 1.0
		return
	_lamp_flicker_timer += delta
	if _lamp_flicker_timer >= _lamp_flicker_next_gap:
		_lamp_flicker_timer = 0.0
		_lamp_flicker_next_gap = _rng.randf_range(LAMP_FLICKER_MIN_GAP, LAMP_FLICKER_MAX_GAP)
		_lamp_flicker_active_left = LAMP_FLICKER_DURATION
		_lamp_flicker_multiplier = 1.0 - LAMP_FLICKER_DEPTH


# Cat head-turn timer. Called every 0.1 s from _on_ambient_tick.
# Outside finale: 3–6 min interval, 1.2 s glance — the room feels inhabited.
# Inside LAYER_0_BLEEDING: 30–60 s interval, 3 s stare — an unsettling vibe.
func _tick_cat_look_timer(delta: float) -> void:
	var is_layer_0: bool = (GameState.finale_layer == 1)
	# Mode switch: re-roll the next interval when we cross the finale boundary,
	# so leaving/entering finale doesn't carry a stale "wait 4 minutes" budget.
	if is_layer_0 != _cat_look_in_finale_mode:
		_cat_look_in_finale_mode = is_layer_0
		_cat_look_timer = 0.0
		_cat_look_next_interval = _roll_next_cat_look_interval()
	if _cat_look_active:
		return

	_cat_look_timer += delta
	if _cat_look_timer >= _cat_look_next_interval:
		_cat_look_timer = 0.0
		_cat_look_next_interval = _roll_next_cat_look_interval()
		_play_cat_look_anim()


func _roll_next_cat_look_interval() -> float:
	if _cat_look_in_finale_mode:
		return _rng.randf_range(CAT_LOOK_MIN_INTERVAL, CAT_LOOK_MAX_INTERVAL)
	return _rng.randf_range(CAT_LOOK_CASUAL_MIN_INTERVAL, CAT_LOOK_CASUAL_MAX_INTERVAL)


# Tween _cat_head_rotation: 0 → CAT_LOOK_ANGLE → hold → 0.
# _draw_cat_layer0 applies this via draw_set_transform on the head circle.
func _play_cat_look_anim() -> void:
	if _cat_look_active:
		return
	_cat_look_active = true
	# Hold duration depends on mode — finale stare lasts longer, casual peek is brief.
	var hold: float = CAT_LOOK_FINALE_HOLD if _cat_look_in_finale_mode else CAT_LOOK_CASUAL_HOLD
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_method(func(angle: float) -> void: _cat_head_rotation = angle; queue_redraw(),
		0.0, CAT_LOOK_ANGLE, 0.4)
	tw.tween_interval(hold)
	tw.tween_method(func(angle: float) -> void: _cat_head_rotation = angle; queue_redraw(),
		CAT_LOOK_ANGLE, 0.0, 0.6)
	tw.tween_callback(func() -> void: _cat_look_active = false)


# Body-bounce for one random avatar, pose- and morale-aware:
#   resting + high_morale (>80): fast pep Y-pulse (±4 px, 1.2 s period)
#   resting + low_morale (<30): slow heavy pulse (±3 px, 2.8 s period)
#   resting + normal: gentle fade-breathing
#   working: "typing" — Y-pulse ±2 px + brief modulate dim
func _play_idle_microanim() -> void:
	var ids: Array = _avatars.keys()
	if ids.is_empty():
		return
	var pick_id: String = String(ids[_rng.randi() % ids.size()])
	var avatar: Control = _avatars.get(pick_id)
	if avatar == null or not is_instance_valid(avatar):
		return
	if avatar.modulate.a < 0.99:
		return
	var pose: String = String(avatar.get_meta("pose", "resting"))
	var emp_id: String = String(avatar.get_meta("emp_id", ""))
	var morale: float = 50.0
	for emp in GameState.team:
		if emp.id == emp_id:
			morale = emp.morale
			break
	var base_y: float = avatar.position.y
	if pose == "working":
		# Typing pulse: ±2 px Y + brief dim. Also flicks the overlay "typing hands" flag.
		var ov: Variant = avatar.get_meta("overlay", null)
		if ov != null and ov is _AvatarOverlay and is_instance_valid(ov as Node):
			var overlay_ref: _AvatarOverlay = ov as _AvatarOverlay
			overlay_ref.typing_hands = true
			overlay_ref.queue_redraw()
			var t_off := get_tree().create_timer(0.9)
			t_off.timeout.connect(func() -> void:
				if is_instance_valid(overlay_ref):
					overlay_ref.typing_hands = false
					overlay_ref.queue_redraw())
		var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.set_parallel(true)
		tw.tween_property(avatar, "position:y", base_y - 2.0, 0.18)
		tw.tween_property(avatar, "modulate:a", 0.94, 0.18)
		tw.chain().set_parallel(true)
		tw.tween_property(avatar, "position:y", base_y, 0.18)
		tw.tween_property(avatar, "modulate:a", 1.0, 0.18)
	elif morale < 30.0:
		# Low-morale heavy droop: ±3 px, 2.8 s period.
		var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(avatar, "position:y", base_y + 3.0, 1.4)
		tw.tween_property(avatar, "position:y", base_y, 1.4)
	elif morale > 80.0:
		# High-morale pep hop: ±4 px, quick.
		var tw: Tween = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(avatar, "position:y", base_y - 4.0, 0.30)
		tw.tween_property(avatar, "position:y", base_y, 0.35)
	else:
		# Normal resting: fade-breath.
		var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(avatar, "modulate:a", 0.92, Spacing.MOTION_FAST)
		tw.tween_property(avatar, "modulate:a", 1.0, Spacing.MOTION_FAST)


# --- Work-ticks ---

# 2–3 quality-coloured ticks per progress step.
# Burst size: 2 for team ≤3, 3 for team 4+.
# First tick in a burst uses dominant_stage; subsequent ticks pick random stages
# so the player reads "team works on everything simultaneously."
# Quality label (hot/warm/cold) drives the ring colour:
#   hot = employee skill >avg+20% on dominant; cold = <avg−20%; warm = in between.
func _spawn_quality_ticks() -> void:
	if GameState.team.is_empty() or not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	var team: Array[Employee] = GameState.team
	var burst: int = 2 if team.size() <= 3 else 3
	var dominant: String = project.dominant_stage()
	var skills_dom: Array[float] = []
	for emp in team:
		skills_dom.append(emp.skill_for(dominant))
	var avg_skill_dom: float = 0.0
	for v in skills_dom:
		avg_skill_dom += v
	if not skills_dom.is_empty():
		avg_skill_dom /= float(skills_dom.size())
	for i in burst:
		var emp_idx: int = _pick_weighted_employee_idx(team, dominant)
		var emp: Employee = team[emp_idx]
		if not emp.is_available():
			continue
		var emp_skill: float = emp.skill_for(dominant)
		var weeks_in_dev: int = project.weeks_in_dev(TimeManager.current_week)
		var quality_code: float = float(project.quality.get("code", 0.0))
		var tick_type: String = dominant
		if i > 0:
			tick_type = Project.STAGES[_rng.randi() % Project.STAGES.size()] if Project.STAGES.size() > 0 else dominant
		var multiplier: int = max(1, int(emp_skill * 4.0))
		# Early project: bias toward research; later: occasional bug/debug.
		if weeks_in_dev < 2 and tick_type == "design":
			if _rng.randf() < 0.30:
				tick_type = "research"
				multiplier = 1
		elif _rng.randf() < 0.08 and weeks_in_dev < 2:
			tick_type = "research"
			multiplier = 1
		else:
			var bug_chance: float = 0.04
			if (tick_type == "code" or tick_type == "art") and quality_code < 30.0:
				bug_chance = 0.12
			if _rng.randf() < bug_chance:
				if tick_type == "code" and quality_code > 50.0:
					tick_type = "debug"
				else:
					tick_type = "bug"
				multiplier = 1
		var quality_label: String = _tick_quality_label(emp_skill, avg_skill_dom, tick_type)
		_spawn_tick_with_quality(emp.id, tick_type, multiplier, quality_label)


# Weighted random pick: higher skill_for(stage) = higher weight. Minimum weight 0.25.
func _pick_weighted_employee_idx(team: Array[Employee], stage: String) -> int:
	if team.is_empty():
		return 0
	var weights: Array[float] = []
	var total: float = 0.0
	for emp in team:
		var w: float = max(0.25, emp.skill_for(stage))
		weights.append(w)
		total += w
	if total <= 0.0:
		return _rng.randi() % team.size()
	var r: float = _rng.randf() * total
	var acc: float = 0.0
	for i in weights.size():
		acc += weights[i]
		if r <= acc:
			return i
	return weights.size() - 1


# Tick quality: "hot" if skill ≥ avg×1.20, "cold" if ≤ avg×0.80, else "warm".
# bug/debug/research are type-locked regardless of skill.
func _tick_quality_label(emp_skill: float, avg_skill: float, tick_type: String) -> String:
	if tick_type == "bug":
		return "cold"
	if tick_type == "debug":
		return "warm"
	if tick_type == "research":
		return "warm"
	if avg_skill <= 0.01:
		return "warm"
	var ratio: float = emp_skill / avg_skill
	if ratio >= 1.20:
		return "hot"
	if ratio <= 0.80:
		return "cold"
	return "warm"


func _spawn_random_tick() -> void:
	if GameState.team.is_empty():
		return
	if not GameState.has_active_project():
		return
	var emp_idx: int = _rng.randi() % min(GameState.team.size(), SEAT_POSITIONS.size())
	var emp: Employee = GameState.team[emp_idx]
	if not emp.is_available():
		return
	var project: Project = GameState.current_project
	var stage: String = project.dominant_stage()
	# quality scale: ~0–600+ (QUALITY_PER_SKILL=9.0 × stage weight), NOT 0–1.
	# Thresholds 30/50 are correct for late-game values.
	var weeks_in_dev: int = project.weeks_in_dev(TimeManager.current_week)
	var quality_code: float = float(project.quality.get("code", 0.0))
	var tick_type: String = stage
	var multiplier: int = max(1, int(emp.skill_for(stage) * 4.0))
	if weeks_in_dev < 2 and stage == "design":
		if _rng.randf() < 0.30:
			tick_type = "research"
			multiplier = 1
	elif _rng.randf() < 0.08 and weeks_in_dev < 2:
		tick_type = "research"
		multiplier = 1
	else:
		var bug_chance: float = 0.04
		if (stage == "code" or stage == "art") and quality_code < 30.0:
			bug_chance = 0.12
		if _rng.randf() < bug_chance:
			if stage == "code" and quality_code > 50.0:
				tick_type = "debug"
			else:
				tick_type = "bug"
			multiplier = 1
	_spawn_tick(emp.id, tick_type, multiplier)


func _spawn_tick(employee_id: String, tick_type: String, multiplier: int) -> void:
	_spawn_tick_with_quality(employee_id, tick_type, multiplier, "warm")


# Quality ring colour: LIME (hot) / MUSTARD (warm) / MAGENTA (cold).
# multiplier > 1 → burst mode: individual circles 150 ms apart.
func _spawn_tick_with_quality(employee_id: String, tick_type: String, multiplier: int, quality_label: String) -> void:
	if multiplier > 1:
		_spawn_burst_ticks(employee_id, tick_type, multiplier, quality_label)
		return
	_spawn_single_tick(employee_id, tick_type, quality_label, 0.0)


# Burst: each circle spawns 150 ms after the previous one (GDT-style).
func _spawn_burst_ticks(employee_id: String, tick_type: String, count: int, quality_label: String) -> void:
	for k in count:
		var delay: float = float(k) * 0.15
		var timer := get_tree().create_timer(delay)
		timer.timeout.connect(func() -> void:
			if not is_instance_valid(self):
				return
			_spawn_single_tick(employee_id, tick_type, quality_label, 0.0, true))


# Single tick circle. solo=true (burst mode) → 26 px, no "×N" label.
func _spawn_single_tick(employee_id: String, tick_type: String, quality_label: String, _delay: float, solo: bool = false) -> void:
	if not _avatars.has(employee_id):
		return
	var anchor: Control = _avatars[employee_id]
	var tick := _make_tick(tick_type, 1, quality_label, solo)
	add_child(tick)
	# ±16 X / 0..-10 Y jitter so burst circles don't stack on top of each other.
	var jitter: Vector2 = Vector2(_rng.randf_range(-16, 16), _rng.randf_range(-10, 0))
	tick.position = anchor.position + Vector2(anchor.size.x / 2.0 - tick.size.x / 2.0, -24) + jitter
	tick.modulate.a = 0.0
	tick.scale = Vector2(0.7, 0.7)
	tick.pivot_offset = tick.size / 2.0
	var pop := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(tick, "modulate:a", 1.0, 0.18)
	pop.parallel().tween_property(tick, "scale", Vector2.ONE, 0.18)
	var rise := create_tween().set_trans(Tween.TRANS_LINEAR)
	rise.tween_property(tick, "position:y", tick.position.y - WORK_TICK_RISE, WORK_TICK_LIFETIME)
	var fade := create_tween().set_trans(Tween.TRANS_LINEAR)
	fade.tween_property(tick, "modulate:a", 0.0, WORK_TICK_LIFETIME * 0.7).set_delay(WORK_TICK_LIFETIME * 0.3)
	# Erase from _ticks before queue_free to prevent dead-reference accumulation.
	fade.tween_callback(func():
		_ticks.erase(tick)
		if is_instance_valid(tick):
			tick.queue_free())
	_ticks.append(tick)


func _make_tick(tick_type: String, multiplier: int, quality_label: String = "warm", solo: bool = false) -> Control:
	var wrap := Control.new()
	# Diameter scales with quality: hot → 34 px (more noticeable), cold → 24 px (quieter).
	# solo=true (burst mode): fixed small 26 px, no "×N" label.
	var diameter: int = 28
	if solo:
		diameter = 26
	elif quality_label == "hot":
		diameter = 34
	elif quality_label == "cold":
		diameter = 24
	var tick_width: int = diameter if solo else diameter * 2
	wrap.custom_minimum_size = Vector2(tick_width, diameter)
	wrap.size = Vector2(tick_width, diameter)
	# Decorative: must not block clicks on avatars beneath.
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tick_color: Color = _tick_color(tick_type)
	var circle := _CircleDraw.new()
	circle.diameter = diameter
	circle.color = tick_color
	# Ring outline colour: LIME (hot) / INK (warm) / MAGENTA (cold).
	circle.outline_color = _tick_outline_color(quality_label)
	circle.outline_width = 3.0
	circle.position = Vector2(0, 0)
	circle.size = Vector2(diameter, diameter)
	wrap.add_child(circle)
	var glyph := Label.new()
	glyph.text = _tick_glyph(tick_type)
	glyph.theme_type_variation = "h3"
	glyph.add_theme_color_override("font_color", Colors.PAPER_2)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.size = Vector2(diameter, diameter)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(glyph)
	# "×N" multiplier label — only in non-burst (solo=false) mode.
	if not solo and multiplier > 1:
		var mul := Label.new()
		mul.theme_type_variation = "caps"
		mul.text = "×%d" % multiplier
		mul.position = Vector2(diameter + 4, 4)
		mul.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(mul)
	return wrap


func _tick_color(tick_type: String) -> Color:
	match tick_type:
		"design", "code", "art", "sound":
			return Colors.for_stage(tick_type)
		"bug":
			return Colors.MAGENTA
		"debug":
			# debug = quality work, not a problem; MUSTARD rather than MAGENTA.
			return Colors.MUSTARD
		_:
			return Colors.MUSTARD


# Ring outline colour by quality label.
func _tick_outline_color(quality_label: String) -> Color:
	match quality_label:
		"hot":  return Colors.LIME_2
		"cold": return Colors.MAGENTA_2
		_:      return Colors.INK


func _tick_glyph(tick_type: String) -> String:
	match tick_type:
		"design": return "Д"
		"code":   return "К"
		"art":    return "А"
		"sound":  return "З"
		"bug":    return "!"
		"debug":  return "~"
		"research": return "?"
		_:        return "✦"


# =============================================================================
# Era-specific furniture overlay.
# Three still-lifes (typewriter / 8-bit CRT / 16-bit CRT), drawn primitives only.
# Cross-fade 0.8 s on era change; does not block simulation.
# =============================================================================

func _make_furniture_overlay(era_id: String) -> Control:
	var overlay := _FurnitureOverlay.new()
	overlay.era_id = era_id
	overlay.parent_room = self
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.clip_contents = false
	return overlay


func _start_era_furniture_crossfade(new_era_id: String) -> void:
	if new_era_id == _drawn_era_id:
		return
	# If a crossfade is already in progress, snap the previous one immediately.
	if _furniture_overlay_next != null and is_instance_valid(_furniture_overlay_next):
		if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
			_furniture_overlay.queue_free()
		_furniture_overlay = _furniture_overlay_next
		_furniture_overlay_next = null
	_furniture_overlay_next = _make_furniture_overlay(new_era_id)
	_furniture_overlay_next.modulate.a = 0.0
	add_child(_furniture_overlay_next)
	# Insert new overlay just after the old one (before poster and avatars) to avoid
	# z-order leakage over player-facing elements.
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
		move_child(_furniture_overlay_next, _furniture_overlay.get_index() + 1)
	var tw: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_LINEAR)
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
		tw.tween_property(_furniture_overlay, "modulate:a", 0.0, 0.8)
	tw.tween_property(_furniture_overlay_next, "modulate:a", 1.0, 0.8)
	tw.chain().tween_callback(_finalize_era_crossfade.bind(new_era_id))


func _finalize_era_crossfade(new_era_id: String) -> void:
	if _furniture_overlay != null and is_instance_valid(_furniture_overlay):
		_furniture_overlay.queue_free()
	_furniture_overlay = _furniture_overlay_next
	_furniture_overlay_next = null
	_drawn_era_id = new_era_id
	# Update era_id on all avatar overlays so scarf colour reflects the new epoch
	# without rebuilding the avatars.
	_update_avatar_overlays_era(new_era_id)
	# DS15 + P35 — swap the per-era canon texture (if available) or re-apply the
	# era shader to each seated portrait, then refresh the aging level. Material
	# lookup is cached per era, so the shader path is a swap of an existing ref.
	for emp_id in _avatars.keys():
		var wrap: Control = _avatars[emp_id]
		if wrap == null or not is_instance_valid(wrap):
			continue
		var portrait: CanvasItem = wrap.get_meta("portrait_tex", null)
		var canon_id: String = String(wrap.get_meta("canon_id", ""))
		var canon_tex: Texture2D = null
		if canon_id != "":
			canon_tex = EraPortrait.texture_for(canon_id, new_era_id)
		if portrait != null and is_instance_valid(portrait) and canon_tex != null and portrait is TextureRect:
			# Canon swap: replace the texture in place, toggle NEAREST filter for
			# pixel eras, and strip any leftover ERA_TREAT material so the canon
			# art reads as authored (the file already encodes the era look).
			var canon_rect: TextureRect = portrait as TextureRect
			canon_rect.texture = canon_tex
			canon_rect.material = null
			if EraPortrait.is_pixel_era(new_era_id):
				canon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			else:
				canon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
		elif portrait != null and is_instance_valid(portrait):
			EraAvatarTreat.apply_to(portrait, new_era_id)
		var emp: Employee = _lookup_team_employee(String(emp_id))
		if emp != null:
			EraAvatarTreat.attach_age_overlay(wrap, emp, new_era_id, 56)
	_refresh_props_layer(new_era_id)
	_refresh_atmosphere_layer(new_era_id)


# Helper used by _finalize_era_crossfade — GameState.team is a small array, a
# linear scan keeps this dependency-free (no new index map) and avoids stale
# references when the team list mutates.
func _lookup_team_employee(emp_id: String) -> Employee:
	for emp in GameState.team:
		if emp != null and emp.id == emp_id:
			return emp
	return null


# Atmosphere overlay (atmo_spec.json) lives ABOVE everything else inside the
# studio so light, vignette, grain and tone all blend over furniture and avatars.
# Mounting failure (script missing during a build) must not break the room — we
# null-guard and let the rest of the scene render in legacy mode.
var _atmosphere_layer: Control = null

func _mount_atmosphere_layer() -> void:
	var script: GDScript = load("res://scripts/ui/studio_atmosphere.gd")
	if script == null:
		return
	_atmosphere_layer = script.new()
	if _atmosphere_layer == null:
		return
	_atmosphere_layer.name = "Atmosphere"
	add_child(_atmosphere_layer)
	if _atmosphere_layer.has_method("apply_era"):
		_atmosphere_layer.call("apply_era", _drawn_era_id)

func _refresh_atmosphere_layer(era_id: String) -> void:
	if _atmosphere_layer != null and is_instance_valid(_atmosphere_layer) and _atmosphere_layer.has_method("apply_era"):
		_atmosphere_layer.call("apply_era", era_id)


# Props layer (props_manifest.json) sits between furniture overlay and avatars.
# Same null-guard story as atmosphere.
var _props_layer: Control = null

func _mount_props_layer() -> void:
	var script: GDScript = load("res://scripts/ui/studio_props.gd")
	if script == null:
		return
	_props_layer = script.new()
	if _props_layer == null:
		return
	_props_layer.name = "Props"
	add_child(_props_layer)
	# studio_props needs a back-reference to ask for iso_point and per-era
	# seats; without this _seat_positions() returns an empty array and every
	# on-desk prop falls through to an "out of seats" warning.
	_props_layer.set("parent_room", self)
	if _props_layer.has_method("populate_for_era"):
		_props_layer.call("populate_for_era", _drawn_era_id)

func _refresh_props_layer(era_id: String) -> void:
	if _props_layer != null and is_instance_valid(_props_layer) and _props_layer.has_method("populate_for_era"):
		_props_layer.call("populate_for_era", era_id)


# Coffee steam: tiny upward-drifting wisps from the corner cup.
# CPUParticles2D (gl_compatibility renderer — GPUParticles2D unavailable in compat mode).
# Position is anchored in _relayout_coffee_steam against iso_point() so the
# steam tracks scene resize and zoom.
func _setup_coffee_steam() -> void:
	if _coffee_steam != null:
		return
	var p := CPUParticles2D.new()
	p.amount = 8
	p.lifetime = 1.6
	p.preprocess = 1.0       # avoid the cold-start empty puff at scene mount
	p.emitting = true
	p.one_shot = false
	p.explosiveness = 0.0
	p.randomness = 0.4
	p.direction = Vector2(0.0, -1.0)
	p.spread = 18.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 8.0
	p.initial_velocity_max = 14.0
	p.scale_amount_min = 1.0
	p.scale_amount_max = 1.6
	p.color = Color(1.0, 1.0, 1.0, 0.55)
	# Slow horizontal drift so the steam plume doesn't read as a straight line.
	p.angular_velocity_min = -10.0
	p.angular_velocity_max = 10.0
	# Fade through alpha gradient — wisps dissolve before they leave the cup zone.
	var grad := Gradient.new()
	grad.add_point(0.0, Color(1.0, 1.0, 1.0, 0.0))
	grad.add_point(0.25, Color(1.0, 1.0, 1.0, 0.55))
	grad.add_point(1.0, Color(1.0, 1.0, 1.0, 0.0))
	p.color_ramp = grad
	# 4x4 white square texture stand-in: omitting texture leaves CPUParticles2D
	# drawing 1px points, which read as noise. A small built-in PlaceholderTexture2D
	# gives consistent fluffy dots without bundling an asset.
	var tex := PlaceholderTexture2D.new()
	tex.size = Vector2(4, 4)
	p.texture = tex
	# Steam follows the coffee corner's growth gate — no plume over an
	# invisible cup while the studio is still a 2-3 person garage.
	p.emitting = GameState.team.size() >= 4
	add_child(p)
	_coffee_steam = p


func _relayout_coffee_steam() -> void:
	if _coffee_steam == null or not is_instance_valid(_coffee_steam):
		return
	# Mirror the cup centre maths from _draw_corner_coffee:
	#   base       = iso_point(0, FLOOR_TILES_Y - 0.4)
	#   counter_top = base + (_s(8), _s(-16))
	#   cup_center = counter_top + (_s(14), _s(-3))
	var base: Vector2 = iso_point(Vector2(0.0, float(FLOOR_TILES_Y) - 0.4))
	var counter_top: Vector2 = base + Vector2(_s(8.0), _s(-16.0))
	var cup_center: Vector2 = counter_top + Vector2(_s(14.0), _s(-3.0))
	# Spawn just above the cup lip so wisps look like they're rising out.
	_coffee_steam.position = cup_center + Vector2(0.0, -max(2.0, _s(2.0)))


func _update_avatar_overlays_era(era_id: String) -> void:
	for emp_id in _avatars.keys():
		var avatar: Control = _avatars[emp_id]
		if avatar == null or not is_instance_valid(avatar):
			continue
		var ov: Variant = avatar.get_meta("overlay", null)
		if ov != null and ov is _AvatarOverlay and is_instance_valid(ov as Node):
			(ov as _AvatarOverlay).era_id = era_id
			(ov as _AvatarOverlay).queue_redraw()


# =============================================================================
# Stage badges: persistent 16×16 icon above each avatar showing dominant_stage.
# Offset (-12, -20) from avatar — doesn't conflict with life-event marker (right)
# or work-tick (centre). All 6 badges share the same stage colour (team in sync).
# Hidden when: no active project / employee in life event / employee training.
# =============================================================================

func _ensure_stage_badges() -> void:
	if not GameState.has_active_project():
		_last_drawn_stage = ""
		return
	var project: Project = GameState.current_project
	var stage: String = project.dominant_stage()
	_last_drawn_stage = stage
	for emp_id in _avatars.keys():
		if not _stage_badges.has(emp_id):
			_create_stage_badge_for(emp_id)


func _create_stage_badge_for(emp_id: String) -> void:
	if not GameState.has_active_project():
		return
	if _stage_badges.has(emp_id):
		return
	if not _avatars.has(emp_id):
		return
	var project: Project = GameState.current_project
	var stage: String = project.dominant_stage()
	var badge := _make_stage_badge(stage)
	add_child(badge)
	var avatar: Control = _avatars[emp_id]
	if avatar != null and is_instance_valid(avatar):
		badge.position = avatar.position + Vector2((avatar.size.x - 16.0) * 0.5, -24.0)
	# If employee is under a life-event, start hidden — event resolution will fade it in.
	var hidden_by_event: bool = _life_event_markers.has(emp_id)
	if hidden_by_event:
		badge.modulate.a = 0.0
	else:
		# Pop-in fade.
		badge.modulate.a = 0.0
		var tw: Tween = create_tween()
		tw.tween_property(badge, "modulate:a", 1.0, Spacing.MOTION_BASE)
	_stage_badges[emp_id] = badge


func _make_stage_badge(stage: String) -> Control:
	var wrap := Control.new()
	var diameter: int = 16
	wrap.size = Vector2(diameter, diameter)
	wrap.custom_minimum_size = Vector2(diameter, diameter)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.pivot_offset = Vector2(diameter, diameter) * 0.5
	var circle := _CircleDraw.new()
	circle.diameter = diameter
	circle.color = Colors.for_stage(stage)
	circle.position = Vector2.ZERO
	circle.size = Vector2(diameter, diameter)
	wrap.add_child(circle)
	# Stage glyph (Д/К/А/З) — white letter centred on the circle.
	var glyph := Label.new()
	glyph.text = _stage_glyph(stage)
	glyph.theme_type_variation = "xs"
	glyph.add_theme_color_override("font_color", Colors.PAPER_2)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.size = Vector2(diameter, diameter)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(glyph)
	wrap.set_meta("stage", stage)
	return wrap


func _stage_glyph(stage: String) -> String:
	match stage:
		"design": return "Д"
		"code":   return "К"
		"art":    return "А"
		"sound":  return "З"
		_:        return "·"


func _refresh_stage_badges() -> void:
	# dominant_stage changed: fade-recolour all badges simultaneously.
	if not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	var new_stage: String = project.dominant_stage()
	if new_stage == _last_drawn_stage:
		return
	_last_drawn_stage = new_stage
	# Per badge: fade alpha 1→0→recolour→1.
	for emp_id in _stage_badges.keys():
		var badge: Control = _stage_badges[emp_id]
		if badge == null or not is_instance_valid(badge):
			continue
		# Skip badges hidden by life-event (alpha=0): they will recolour on resolve.
		if _life_event_markers.has(emp_id):
			badge.set_meta("stage", new_stage)
			# Recolour immediately — badge is invisible so there's no visible pop.
			_recolor_stage_badge(badge, new_stage)
			continue
		var tw: Tween = create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(badge, "modulate:a", 0.0, Spacing.MOTION_BASE * 0.5)
		tw.tween_callback(_recolor_stage_badge.bind(badge, new_stage))
		tw.tween_property(badge, "modulate:a", 1.0, Spacing.MOTION_BASE * 0.5)


func _recolor_stage_badge(badge: Control, stage: String) -> void:
	if badge == null or not is_instance_valid(badge):
		return
	# Children: one _CircleDraw and one Label — recolour both.
	for child in badge.get_children():
		if child is _CircleDraw:
			(child as _CircleDraw).color = Colors.for_stage(stage)
			(child as _CircleDraw).queue_redraw()
		elif child is Label:
			(child as Label).text = _stage_glyph(stage)
	badge.set_meta("stage", stage)


func _hide_stage_badge_for(emp_id: String) -> void:
	if not _stage_badges.has(emp_id):
		return
	var badge: Control = _stage_badges[emp_id]
	if badge == null or not is_instance_valid(badge):
		return
	var tw: Tween = create_tween()
	tw.tween_property(badge, "modulate:a", 0.0, Spacing.MOTION_BASE)


func _show_stage_badge_for(emp_id: String) -> void:
	if not GameState.has_active_project():
		return
	if not _avatars.has(emp_id):
		return
	if not _stage_badges.has(emp_id):
		# Badge not yet created: employee hired before project started.
		_create_stage_badge_for(emp_id)
		return
	var badge: Control = _stage_badges[emp_id]
	if badge == null or not is_instance_valid(badge):
		return
	# Stage may have changed while badge was hidden — recolour before fade-in.
	var stage: String = GameState.current_project.dominant_stage()
	_recolor_stage_badge(badge, stage)
	var tw: Tween = create_tween()
	tw.tween_property(badge, "modulate:a", 1.0, Spacing.MOTION_BASE)


func _hide_all_stage_badges() -> void:
	for emp_id in _stage_badges.keys():
		var badge: Control = _stage_badges[emp_id]
		if badge == null or not is_instance_valid(badge):
			continue
		var tw: Tween = create_tween()
		tw.tween_property(badge, "modulate:a", 0.0, Spacing.MOTION_BASE)
		tw.tween_callback(func():
			if is_instance_valid(badge):
				badge.queue_free())
	_stage_badges.clear()
	_last_drawn_stage = ""


# =============================================================================
# Project poster: right wall, 120×102, paper bg + ink border + stage strip.
# Fade-in on project_started (0.4 s); fade-out 1.5 s after release celebration.
# Z-order: above desks, below avatars and work-ticks.
# =============================================================================

const POSTER_W: float = 120.0
# Height expanded from 80 → 102 to fit the pulse-line below the mini-bars.
# stage_strip sits at y=98; pulse_line at y=80.
const POSTER_H: float = 102.0
const POSTER_PADDING: float = 8.0


func _ensure_project_poster() -> void:
	if _project_poster != null and is_instance_valid(_project_poster):
		return
	_project_poster = _ProjectPoster.new()
	(_project_poster as _ProjectPoster).set_room(self)
	_project_poster.size = Vector2(POSTER_W, POSTER_H)
	_project_poster.custom_minimum_size = Vector2(POSTER_W, POSTER_H)
	# Poster is clickable (STOP consumes the event). Starts as IGNORE while
	# invisible so it doesn't block clicks on the room behind it. Switched
	# back to STOP on fade-in (_ensure_project_poster_visible).
	_project_poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_project_poster.gui_input.connect(_on_poster_gui_input)
	_project_poster.tooltip_text = "Подробности проекта (клик)"
	_project_poster.modulate.a = 0.0
	# add_child order = back→front. Poster is added here; avatars and badges
	# are added later via _on_team_changed — so they end up in front of the poster.
	# This matches the intended depth: desks → poster → avatars.
	add_child(_project_poster)
	_install_hover_feedback(_project_poster, 1.02)
	_layout_project_poster()


func _on_poster_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			project_poster_clicked.emit()
			get_viewport().set_input_as_handled()


func _layout_project_poster() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	# Right wall runs from _origin to iso_point(FLOOR_TILES_X, 0).
	# Place poster on the wall, towards the front corner, slightly above mid-wall.
	var wall_top: Vector2 = iso_point(Vector2(FLOOR_TILES_X * 0.55, 0))
	var pos: Vector2 = wall_top + Vector2(-POSTER_W * 0.5, -WALL_HEIGHT * 0.55)
	_project_poster.position = pos


func _ensure_project_poster_visible() -> void:
	_ensure_project_poster()
	(_project_poster as _ProjectPoster).refresh_from_state()
	# Restore STOP so the poster catches clicks while visible.
	_project_poster.mouse_filter = Control.MOUSE_FILTER_STOP
	# Fade-in 0.4 s.
	if _project_poster.has_meta("hide_timer"):
		var t: Variant = _project_poster.get_meta("hide_timer")
		if t != null and t is Timer and is_instance_valid(t):
			(t as Timer).queue_free()
		_project_poster.remove_meta("hide_timer")
	var tw: Tween = create_tween()
	tw.tween_property(_project_poster, "modulate:a", 1.0, 0.4)


func _refresh_poster_stage_strip() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	(_project_poster as _ProjectPoster).refresh_stage_strip()


func _refresh_poster_stage_bars() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	var progresses: Dictionary = {}
	for stage in Project.STAGES:
		progresses[stage] = float(project.progress.get(stage, 0.0))
	(_project_poster as _ProjectPoster).set_stage_progress(progresses)


func _refresh_poster_hot_stage() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	var hot: String = DevelopmentSim.hottest_stage(GameState.current_project, GameState.team)
	(_project_poster as _ProjectPoster).set_hot_stage(hot)


# Pulse line: plain-language project status beneath the mini-bars on the poster.
# Updates every PULSE_LINE_EVERY_TICKS work ticks. Colour-coded: green = flowing,
# red = bottleneck, amber = mixed. Never shows raw numbers.
var _pulse_line_tick_counter: int = 0
const PULSE_LINE_EVERY_TICKS: int = 3


func _refresh_poster_pulse_line() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	if not GameState.has_active_project():
		return
	_pulse_line_tick_counter += 1
	if _pulse_line_tick_counter < PULSE_LINE_EVERY_TICKS:
		return
	_pulse_line_tick_counter = 0
	var project: Project = GameState.current_project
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
		# All stages balanced — no notable skew.
		var phrases: Array[String] = [
			"В потоке",
			"Идёт ровно",
			"Темп ровный",
		]
		line_text = phrases[_rng.randi() % phrases.size()]
		line_color = Colors.LIME_2
	elif hot_stages.size() >= 1 and cold_stages.is_empty():
		var stage_label: String = _stage_label_ru(hot_stages[0])
		line_text = "↑ %s тащит" % stage_label
		line_color = Colors.LIME_2
	elif cold_stages.size() >= 1 and hot_stages.is_empty():
		var stage_label: String = _stage_label_ru(cold_stages[0])
		line_text = "↓ %s буксует" % stage_label
		line_color = Colors.MAGENTA_2
	else:
		# Mixed: poster is 120 px wide — use short arrow forms instead of full words.
		var hot_label: String = _stage_label_ru(hot_stages[0])
		var cold_label: String = _stage_label_ru(cold_stages[0])
		line_text = "↑%s ↓%s" % [hot_label, cold_label]
		line_color = Colors.MUSTARD_2
	(_project_poster as _ProjectPoster).set_pulse_line(line_text, line_color)


func _stage_label_ru(stage: String) -> String:
	match stage:
		"design": return "Дизайн"
		"code":   return "Код"
		"art":    return "Арт"
		"sound":  return "Звук"
		_:        return stage


# =============================================================================
# Focus-to-room feedback: three visuals that tie the focus slider to what the
# player sees in the room without opening any modal.
#   1. Hot-focus glow — pulsing halo behind each stage badge, coloured by the
#      dominant focus stage (player's intent). Badge shows dominant quality
#      stage; glow shows where the player is pushing focus. Relights within 1 tick.
#   2. Reactive prose ticker — bottom-left Label that reads the focus profile
#      in plain language (e.g. "Графика в потоке, звук буксует").
#   3. Task-bubble factory — when a project is active, idle chatter may be
#      replaced by a project-specific task line from a (focus stage, era) template.
# =============================================================================

# Genitive/subject noun for a stage id used in prose-flow sentences
# ("движок в потоке"), distinct from the header-chip form in _stage_label_ru ("Код").
func _stage_label_prose(stage: String) -> String:
	match stage:
		"design": return "механики"
		"code":   return "движок"
		"art":    return "графика"
		"sound":  return "звук"
		_:        return stage


# --- Part 1: Hot-focus glow ----------------------------------------------

# Create or refresh a halo behind the stage badge for `emp_id`.
# Coloured by the project's dominant_focus stage; slightly bigger than the badge
# so the colour rim peeks out. Positioned by _relayout_seats.
func _ensure_focus_glow_for(emp_id: String) -> void:
	if not GameState.has_active_project():
		return
	if not _avatars.has(emp_id):
		return
	if _focus_glow_halos.has(emp_id):
		return
	var halo := _make_focus_glow_circle()
	# Insert BEFORE the badge in the tree so it draws underneath.
	# `_stage_badges[emp_id]` may not exist yet on the very first frame —
	# we still create the halo and let `_refresh_focus_glow_color` paint it.
	add_child(halo)
	if _stage_badges.has(emp_id):
		var badge_ctrl: Control = _stage_badges[emp_id]
		if badge_ctrl != null and is_instance_valid(badge_ctrl):
			move_child(halo, badge_ctrl.get_index())
	_focus_glow_halos[emp_id] = halo
	_refresh_focus_glow_color(halo)
	# Position right now; `_relayout_seats` will keep it in sync on resize.
	var avatar: Control = _avatars[emp_id]
	if avatar != null and is_instance_valid(avatar):
		var center_offset: float = float(FOCUS_GLOW_DIAMETER - 16) * 0.5
		halo.position = avatar.position + Vector2((avatar.size.x - 16.0) * 0.5 - center_offset, -24.0 - center_offset)
	# Start the pulse — looped tween ±10% alpha around the midpoint.
	_start_focus_glow_pulse(halo)


func _make_focus_glow_circle() -> Control:
	var wrap := Control.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.size = Vector2(FOCUS_GLOW_DIAMETER, FOCUS_GLOW_DIAMETER)
	wrap.custom_minimum_size = wrap.size
	var circle := _CircleDraw.new()
	circle.diameter = FOCUS_GLOW_DIAMETER
	circle.color = Colors.MUSTARD  # placeholder, overwritten by _refresh_focus_glow_color
	circle.outline_color = Color(0, 0, 0, 0)  # halo: no outline ring
	circle.outline_width = 0.0
	circle.position = Vector2.ZERO
	circle.size = wrap.size
	circle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(circle)
	return wrap


# Repaint the halo with the current dominant_focus colour. Called on focus
# changes (project_started, _on_project_progressed) and on construction.
func _refresh_focus_glow_color(halo: Control) -> void:
	if halo == null or not is_instance_valid(halo):
		return
	if not GameState.has_active_project():
		return
	var stage: String = ProjectManager.dominant_focus(GameState.current_project)
	if stage == "":
		return
	var col: Color = Colors.for_stage(stage)
	col.a = 1.0  # alpha is animated separately via modulate
	for child in halo.get_children():
		if child is _CircleDraw:
			(child as _CircleDraw).color = col
			(child as _CircleDraw).queue_redraw()


# Looped breathing tween — alpha oscillates between MIN and MAX. Starts at
# midpoint so the appearance is gentle, not a sudden pop.
func _start_focus_glow_pulse(halo: Control) -> void:
	if halo == null or not is_instance_valid(halo):
		return
	if halo.has_meta("pulse_tween"):
		var prev: Variant = halo.get_meta("pulse_tween")
		if prev != null and prev is Tween and (prev as Tween).is_valid():
			(prev as Tween).kill()
	halo.modulate.a = (FOCUS_GLOW_ALPHA_MIN + FOCUS_GLOW_ALPHA_MAX) * 0.5
	var tw: Tween = create_tween().set_loops()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(halo, "modulate:a", FOCUS_GLOW_ALPHA_MAX, FOCUS_GLOW_PULSE_PERIOD * 0.5)
	tw.tween_property(halo, "modulate:a", FOCUS_GLOW_ALPHA_MIN, FOCUS_GLOW_PULSE_PERIOD * 0.5)
	halo.set_meta("pulse_tween", tw)


# Refresh every halo's colour at once. Called on tick when dominant_focus
# might have changed (player moved the slider).
func _refresh_all_focus_glows() -> void:
	if not GameState.has_active_project():
		return
	for emp_id in _focus_glow_halos.keys():
		var halo: Control = _focus_glow_halos[emp_id]
		_refresh_focus_glow_color(halo)


# Hide every halo (project released or none active). queue_free immediately
# so they don't linger as transparent ghosts.
func _hide_all_focus_glows() -> void:
	for emp_id in _focus_glow_halos.keys():
		var halo: Control = _focus_glow_halos[emp_id]
		if halo != null and is_instance_valid(halo):
			if halo.has_meta("pulse_tween"):
				var prev: Variant = halo.get_meta("pulse_tween")
				if prev != null and prev is Tween and (prev as Tween).is_valid():
					(prev as Tween).kill()
			halo.queue_free()
	_focus_glow_halos.clear()


# Spawn halos for everyone who has a badge but no halo yet — called from
# `_on_project_started` and `_on_team_changed` (new hire mid-project).
func _ensure_focus_glows_for_all() -> void:
	if not GameState.has_active_project():
		return
	for emp_id in _avatars.keys():
		_ensure_focus_glow_for(emp_id)


# --- Part 2: Reactive prose ticker --------------------------------------

func _setup_focus_prose_label() -> void:
	if _focus_prose_label != null and is_instance_valid(_focus_prose_label):
		return
	_focus_prose_label = Label.new()
	_focus_prose_label.theme_type_variation = "small"
	_focus_prose_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_focus_prose_label.text = ""
	_focus_prose_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_focus_prose_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_focus_prose_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# clip + size: panel-relative box pinned to bottom-left so resize keeps it
	# legible without overlapping the hire drop zone (bottom-centre).
	_focus_prose_label.custom_minimum_size = Vector2(360.0, 22.0)
	_focus_prose_label.size = Vector2(360.0, 22.0)
	_focus_prose_label.clip_text = true
	_focus_prose_label.z_index = 5  # above floor draw, below modal overlays
	add_child(_focus_prose_label)
	_relayout_focus_prose_label()
	resized.connect(_relayout_focus_prose_label)


func _relayout_focus_prose_label() -> void:
	if _focus_prose_label == null or not is_instance_valid(_focus_prose_label):
		return
	# Bottom-left corner with breathing room from the hire drop zone (centred).
	# Drop zone is ~ size.x * 0.5 wide at bottom; we sit to its left.
	_focus_prose_label.position = Vector2(12.0, size.y - 32.0)


# Refresh the prose ticker. Called from `_on_week_tick` every
# PROSE_REFRESH_TICKS ticks while a project is active. Idle state shows
# "Студия копит идеи" so the corner is never blank but never lies either.
func _refresh_focus_prose_line() -> void:
	if _focus_prose_label == null or not is_instance_valid(_focus_prose_label):
		return
	if not GameState.has_active_project():
		_focus_prose_label.text = "Студия копит идеи"
		_focus_prose_label.add_theme_color_override("font_color", Colors.INK_FAINT)
		return
	var project: Project = GameState.current_project
	var profile: Dictionary = ProjectManager.focus_profile_summary(project)
	var dominant: String = String(profile.get("dominant", ""))
	var weak: String = String(profile.get("weak", ""))
	var dom_pct: float = float(profile.get("dominant_pct", 0.0))
	var weak_pct: float = float(profile.get("weak_pct", 0.0))
	var dom_human: String = _stage_label_prose(dominant) if dominant != "" else ""
	var weak_human: String = _stage_label_prose(weak) if weak != "" else ""
	var line: String = ""
	# Strong dominant + starved weak → both halves of the sentence ("X в потоке, Y буксует").
	# Strong dominant only → single half ("Y выходит ровно").
	# Even profile → "команда копается ровно" (no one stage stands out).
	if dom_pct >= 0.40 and weak_pct > 0.0 and weak_pct <= 0.10 and dominant != weak:
		line = "%s в потоке, %s буксует" % [dom_human.capitalize(), weak_human]
	elif dom_pct >= 0.45:
		line = "%s выходит ровно" % dom_human.capitalize()
	elif weak_pct > 0.0 and weak_pct <= 0.10 and weak != "":
		line = "Команда копается в том, что %s отстаёт" % weak_human
	else:
		# Balanced focus — show neutral state without naming a stage.
		var balanced_lines: Array[String] = [
			"Темп ровный",
			"Команда выровнена",
			"Идёт без перекосов",
		]
		line = balanced_lines[_rng.randi() % balanced_lines.size()]
	# Tint matches the dominant focus colour so the ticker visually reinforces
	# the glow over the avatars (player reads room + ticker as one signal).
	var tint: Color = Colors.INK_SOFT
	if dominant != "":
		tint = Colors.for_stage(dominant)
	_focus_prose_label.add_theme_color_override("font_color", tint)
	_focus_prose_label.text = line


# --- Part 3: Task-bubble factory ----------------------------------------

# Build a project-specific work line ("Бор пишет ИИ-боссов") from the
# dominant focus stage + the current era. Returns "" when there is no
# active project or no avatar to attribute the line to — callers fall back
# to AntigravityContent.pick_team_chatter.
func _build_focus_task_bubble_text(era_id: String) -> String:
	if not GameState.has_active_project():
		return ""
	if _avatars.is_empty():
		return ""
	var project: Project = GameState.current_project
	var stage: String = ProjectManager.dominant_focus(project)
	if stage == "":
		return ""
	var name: String = _pick_employee_first_name()
	if name == "":
		return ""
	var templates: Array[String] = _focus_task_templates_for(stage, era_id)
	if templates.is_empty():
		return ""
	var template: String = templates[_rng.randi() % templates.size()]
	return template.replace("{name}", name)


# Era-aware templates per stage. Era lexicon is staggered:
#   * era_dawn  — text-only / paper-mock vocabulary (no sprites, no pixels)
#   * era_8bit  — early-pixel vocabulary (sprites, palettes, beeper sound)
#   * era_16bit — sample / parallax vocabulary
# Unknown era falls back to era_8bit (the safest middle ground).
func _focus_task_templates_for(stage: String, era_id: String) -> Array[String]:
	# Defensive: missing era_id → middle ground.
	var era: String = era_id if era_id != "" else "era_8bit"
	if era != "era_dawn" and era != "era_8bit" and era != "era_16bit":
		era = "era_16bit"
	match stage:
		"design":
			match era:
				"era_dawn":
					return ["{name} расписывает правила на бумаге", "{name} рисует схему боя карандашом", "{name} собирает идеи в тетради"]
				"era_8bit":
					return ["{name} раскладывает уровни на сетке", "{name} расписывает баланс боссов", "{name} вычитывает прогрессию"]
				_:
					return ["{name} расписывает баланс боссов", "{name} вычитывает прогрессию", "{name} собирает дерево способностей"]
		"code":
			match era:
				"era_dawn":
					return ["{name} крутит таблицу состояний", "{name} ловит сбой в логике хода", "{name} переписывает обсчёт очков"]
				"era_8bit":
					return ["{name} ловит баг в коллизиях", "{name} оптимизирует под кассету", "{name} переписывает скроллинг"]
				_:
					return ["{name} ловит баг в инвентаре", "{name} оптимизирует загрузку", "{name} переписывает физику прыжка"]
		"art":
			match era:
				"era_dawn":
					return ["{name} перебирает обложку", "{name} красит иллюстрацию для коробки", "{name} тянет шрифт для титульного"]
				"era_8bit":
					return ["{name} рисует спрайты врагов", "{name} перебирает палитру", "{name} тянет тайлсет для уровня"]
				_:
					return ["{name} рисует обложку", "{name} перебирает палитру", "{name} крутит анимацию атаки"]
		"sound":
			match era:
				"era_dawn":
					return ["{name} насвистывает мотив для титульного", "{name} расписывает партитуру вручную", "{name} ищет ритм для финала"]
				"era_8bit":
					return ["{name} крутит чип-тюн на канале 1", "{name} ищет звук удара в трёх тонах", "{name} собирает джингл для меню"]
				_:
					return ["{name} подкручивает динамики", "{name} ищет звук удара", "{name} сводит саундтрек уровня"]
		_:
			return []


# Pick a random employee first name (just the first word of `employee_name`).
# Short, fits inside a 240×80 bubble, doesn't shout the last name twice.
func _pick_employee_first_name() -> String:
	if GameState.team.is_empty():
		return ""
	var emp: Employee = GameState.team[_rng.randi() % GameState.team.size()]
	if emp == null:
		return ""
	var full: String = String(emp.employee_name)
	if full == "":
		return ""
	var parts: PackedStringArray = full.split(" ", false)
	if parts.is_empty():
		return ""
	return parts[0]


# Returns the current poster Control for shelf-flight cloning in phase_0_ui.
# Called before _hide_project_poster_delayed fires. Returns null if poster is invisible.
func get_project_poster() -> Control:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return null
	return _project_poster


func _hide_project_poster_delayed() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	# 1.5 s delay after release, then fade-out 0.6 s via Timer (non-blocking).
	var t := Timer.new()
	t.one_shot = true
	t.wait_time = 1.5
	add_child(t)
	t.start()
	_project_poster.set_meta("hide_timer", t)
	t.timeout.connect(_do_hide_project_poster)


func _do_hide_project_poster() -> void:
	if _project_poster == null or not is_instance_valid(_project_poster):
		return
	var tw: Tween = create_tween()
	tw.tween_property(_project_poster, "modulate:a", 0.0, 0.6)
	# Switch to IGNORE once hidden so the invisible poster doesn't eat room clicks.
	tw.tween_callback(func():
		if _project_poster != null and is_instance_valid(_project_poster):
			_project_poster.mouse_filter = Control.MOUSE_FILTER_IGNORE)


# =============================================================================
# Hover feedback helper for interactive scene objects (avatars, poster, etc.).
# Connects mouse_entered/exited → Tween scale + modulate, 0.15 s EASE_OUT.
# CURSOR_POINTING_HAND is set explicitly because Controls have no Button parent.
# =============================================================================

func _install_hover_feedback(ctrl: Control, scale_to: float = 1.05) -> void:
	ctrl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ctrl.pivot_offset = ctrl.size / 2.0
	var base_modulate: Color = ctrl.modulate
	ctrl.mouse_entered.connect(func():
		if not is_instance_valid(ctrl):
			return
		var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.set_parallel(true)
		tw.tween_property(ctrl, "scale", Vector2(scale_to, scale_to), 0.15)
		tw.tween_property(ctrl, "modulate:r", minf(ctrl.modulate.r * 1.12, 1.0), 0.15)
		tw.tween_property(ctrl, "modulate:g", minf(ctrl.modulate.g * 1.08, 1.0), 0.15)
		tw.tween_property(ctrl, "modulate:b", minf(ctrl.modulate.b * 0.96, 1.0), 0.15))
	ctrl.mouse_exited.connect(func():
		if not is_instance_valid(ctrl):
			return
		var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.set_parallel(true)
		tw.tween_property(ctrl, "scale", Vector2.ONE, 0.15)
		tw.tween_property(ctrl, "modulate:r", base_modulate.r, 0.15)
		tw.tween_property(ctrl, "modulate:g", base_modulate.g, 0.15)
		tw.tween_property(ctrl, "modulate:b", base_modulate.b, 0.15))


# =============================================================================
# Idle / burnout avatar helpers.
# =============================================================================

# Attach an infinite ±1 px Y breathing tween to a TextureRect child of the
# avatar wrap. Random phase prevents all avatars syncing. Moves only the child
# TextureRect.position.y so it doesn't conflict with pose tweens that touch
# wrap.rotation and wrap.scale.
func _p20a2_attach_idle(wrap: Control) -> void:
	if wrap == null or not wrap.is_inside_tree():
		return
	var target: Control = null
	for child in wrap.get_children():
		if child is TextureRect or child is Label:
			target = child
			break
	if target == null:
		return
	# Idempotent: skip if already attached (safe on _on_team_changed rebuilds).
	if wrap.has_meta("p20a2_idle_attached"):
		return
	wrap.set_meta("p20a2_idle_attached", true)
	var phase: float = _rng.randf_range(0.0, 2.0)  # random start phase: 0–2 s offset
	var period: float = 2.0
	var tw: Tween = target.create_tween()
	tw.set_loops()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(phase)
	tw.tween_property(target, "position:y", -1.0, period * 0.5).from(0.0)
	tw.tween_property(target, "position:y", 0.0, period * 0.5)


func _p20a2_on_burnout_started(employee) -> void:
	if employee == null:
		return
	var emp_id: String = String(employee.id) if "id" in employee else ""
	if emp_id == "" or not _avatars.has(emp_id):
		return
	var avatar: Control = _avatars[emp_id]
	if avatar == null or not is_instance_valid(avatar):
		return
	ContextAnimations.play_burnout_desaturate(avatar)


func _p20a2_on_employee_returned(employee) -> void:
	if employee == null:
		return
	var emp_id: String = String(employee.id) if "id" in employee else ""
	if emp_id == "" or not _avatars.has(emp_id):
		return
	var avatar: Control = _avatars[emp_id]
	if avatar == null or not is_instance_valid(avatar):
		return
	ContextAnimations.play_burnout_recover(avatar)


# =============================================================================
# Inner classes.
# _FurnitureOverlay: era-specific desk still-life drawn per desk.
# _ProjectPoster:    rectangular poster + text + stage strip on the right wall.
# =============================================================================

# Overlay drawn on top of the SVG avatar:
#   scarf_color — colour band that visually differentiates employees.
#   blinking    — when true, draws a short black stripe on the eye line.
#   era_id      — affects scarf saturation: era_dawn → 0.6, era_8bit/16bit → 1.0.
#   typing_hands — when true (working pose), draws short horizontal dashes
#                  at the bottom of the avatar to suggest hands on a keyboard.
# mouse_filter=IGNORE so the avatar click reaches the wrap underneath.
class _AvatarOverlay extends Control:
	var scarf_color: Color = Color.WHITE
	var blinking: bool = false
	var era_id: String = "era_dawn"
	var typing_hands: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
		queue_redraw()

	func _draw() -> void:
		# Scarf saturation reflects the era: dawn → muted (lerp to grey 0.35),
		# 8-bit → boosted (lerp to white 0.12), 16-bit → unchanged.
		var draw_scarf: Color = scarf_color
		if era_id == "era_dawn":
			draw_scarf = scarf_color.lerp(Color(0.55, 0.50, 0.45, 1.0), 0.35)
		elif era_id == "era_8bit":
			draw_scarf = scarf_color.lerp(Color.WHITE, 0.12)
		# Scarf: visible band in the lower third. Height ~7 px + 2 px outline.
		var scarf_y: float = size.y * 0.62
		var scarf_h: float = max(4.0, size.y * 0.14)
		var scarf_x: float = size.x * 0.12
		var scarf_w: float = size.x * 0.76
		draw_rect(Rect2(scarf_x, scarf_y, scarf_w, scarf_h), draw_scarf, true)
		draw_rect(Rect2(scarf_x, scarf_y, scarf_w, scarf_h), Colors.INK, false, max(1.5, size.y * 0.04))
		# Scarf knot — small square on the left edge.
		var knot_size: float = max(3.0, size.y * 0.06)
		draw_rect(Rect2(scarf_x - knot_size * 0.4, scarf_y + scarf_h * 0.2, knot_size, knot_size * 1.3), draw_scarf.darkened(0.15), true)
		draw_rect(Rect2(scarf_x - knot_size * 0.4, scarf_y + scarf_h * 0.2, knot_size, knot_size * 1.3), Colors.INK, false, max(1.0, size.y * 0.03))
		# Blink: black stripe on the eye line, covers SVG eyes for ~80 ms.
		if blinking:
			var eye_y: float = size.y * 0.40
			var eye_h: float = max(2.0, size.y * 0.06)
			draw_rect(Rect2(size.x * 0.28, eye_y, size.x * 0.44, eye_h), Colors.INK, true)
		# Typing hands: 2 short horizontal dashes below the scarf, ~1 s flicker
		# toggled by _play_idle_microanim in the working branch.
		if typing_hands:
			var hands_y: float = size.y * 0.86
			var hands_col: Color = Colors.INK
			hands_col.a = 0.75
			var hw: float = size.x * 0.22
			draw_line(Vector2(size.x * 0.22, hands_y), Vector2(size.x * 0.22 + hw, hands_y), hands_col, max(1.5, size.y * 0.04))
			draw_line(Vector2(size.x * 0.55, hands_y), Vector2(size.x * 0.55 + hw, hands_y), hands_col, max(1.5, size.y * 0.04))


# Mood indicator: a small icon above the avatar head derived from morale (0..100).
#   inspired (>= 80) — glowing bulb (filled yellow circle + rays)
#   steady   (>= 60) — soft warm halo ring, no glyph
#   tired    (>= 30) — hanging cool-blue droplet
#   lost     (<  30) — small grey cloud
# Pure procedural draw — no PNG. Lives inside the avatar wrap so it tracks
# layout and zoom automatically. Also drives the tooltip text.
class _MoodGlyph extends Control:
	enum Kind { INSPIRED, STEADY, TIRED, LOST }

	var kind: int = Kind.STEADY

	# Glyph footprint inside the avatar wrap (px). The wrap itself is 56×56
	# typically; we draw at the very top, centred horizontally.
	const GLYPH_SIZE: float = 16.0
	const GLYPH_MARGIN_TOP: float = -22.0  # negative = above the avatar wrap

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS  # let tooltip work
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		custom_minimum_size = Vector2(GLYPH_SIZE + 8.0, GLYPH_SIZE + 8.0)
		size = custom_minimum_size

	# Replace Godot's dark system tooltip with a paper+ink panel that matches the
	# warm-paper design language. Called automatically by the engine when a tooltip
	# is about to appear.
	func _make_custom_tooltip(for_text: String) -> Object:
		var box := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Colors.PAPER_3
		style.border_color = Colors.INK_FAINT
		style.set_border_width_all(1)
		style.corner_radius_top_left = 4
		style.corner_radius_top_right = 4
		style.corner_radius_bottom_left = 4
		style.corner_radius_bottom_right = 4
		style.content_margin_left = 8.0
		style.content_margin_right = 8.0
		style.content_margin_top = 4.0
		style.content_margin_bottom = 4.0
		box.add_theme_stylebox_override("panel", style)
		var lbl := Label.new()
		lbl.text = for_text
		lbl.add_theme_color_override("font_color", Colors.INK)
		lbl.add_theme_font_size_override("font_size", 13)
		box.add_child(lbl)
		return box

	func set_kind(new_kind: int) -> void:
		if kind == new_kind:
			return
		kind = new_kind
		tooltip_text = _tooltip_for_kind(kind)
		queue_redraw()

	# Position helper — call after the wrap is laid out so we sit cleanly
	# centred above the avatar.
	func position_above(wrap_size: Vector2) -> void:
		position = Vector2((wrap_size.x - size.x) * 0.5, GLYPH_MARGIN_TOP)

	func _tooltip_for_kind(k: int) -> String:
		match k:
			Kind.INSPIRED: return "Сейчас он вдохновлён — идеи сами идут."
			Kind.STEADY:   return "Спокойно работает — день идёт ровно."
			Kind.TIRED:    return "Выгорает понемногу. Не помешает передышка."
			Kind.LOST:     return "Совсем потерял огонь. Кажется, ему сейчас тяжело."
		return ""

	func _draw() -> void:
		var center: Vector2 = size * 0.5
		match kind:
			Kind.INSPIRED:
				_draw_bulb(center)
			Kind.STEADY:
				_draw_halo(center)
			Kind.TIRED:
				_draw_droplet(center)
			Kind.LOST:
				_draw_cloud(center)

	# Inspired — a tiny light-bulb with three rays. Filled MUSTARD on a dark
	# outline; rays push outwards in three directions for "иду с идеей".
	func _draw_bulb(center: Vector2) -> void:
		var r: float = GLYPH_SIZE * 0.32
		# Rays first so they sit behind the bulb.
		var ray_col: Color = Colors.MUSTARD
		ray_col.a = 0.75
		var ray_len: float = GLYPH_SIZE * 0.42
		for ang_deg in [-60, 0, 60]:
			var ang: float = deg_to_rad(float(ang_deg) - 90.0)
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(center + dir * (r + 2.0), center + dir * (r + ray_len), ray_col, 1.5)
		# Bulb body — filled circle with INK outline.
		draw_circle(center, r, Colors.MUSTARD)
		draw_arc(center, r, 0.0, TAU, 16, Colors.INK, 1.0, true)
		# Filament — small "T" hint below the bulb.
		var stem_y: float = center.y + r * 0.6
		draw_line(Vector2(center.x - r * 0.45, stem_y), Vector2(center.x + r * 0.45, stem_y), Colors.INK, 1.0)

	# Steady — a warm ring; the room is calm and the work happens.
	func _draw_halo(center: Vector2) -> void:
		var r: float = GLYPH_SIZE * 0.36
		var halo: Color = Colors.LIME
		halo.a = 0.85
		draw_arc(center, r, 0.0, TAU, 24, halo, 2.0, true)

	# Tired — a droplet pointing down. Cool BLUE colour, INK outline.
	func _draw_droplet(center: Vector2) -> void:
		var w: float = GLYPH_SIZE * 0.44
		var h: float = GLYPH_SIZE * 0.62
		var top := Vector2(center.x, center.y - h * 0.5)
		var pts := PackedVector2Array()
		var segments: int = 16
		# Build a droplet outline: a circle for the lower half, a triangle
		# tapering to `top`.
		for i in segments:
			var t: float = float(i) / float(segments) * PI
			# Lower half — semicircle.
			pts.append(Vector2(center.x + cos(PI - t) * w * 0.5, center.y + sin(PI - t) * w * 0.5 + h * 0.10))
		pts.append(top)
		var droplet_col: Color = Colors.BLUE
		droplet_col.a = 0.85
		draw_colored_polygon(pts, droplet_col)
		# Outline.
		var outline := PackedVector2Array(pts)
		outline.append(pts[0])
		draw_polyline(outline, Colors.INK, 1.0, true)

	# Lost — a small grey cloud (three bumps + flat bottom).
	func _draw_cloud(center: Vector2) -> void:
		var cloud_col: Color = Color(0.62, 0.62, 0.66, 0.95)
		var bump_r: float = GLYPH_SIZE * 0.22
		var y: float = center.y
		# Three slightly-overlapping bumps from left to right.
		draw_circle(Vector2(center.x - bump_r * 1.2, y), bump_r * 0.85, cloud_col)
		draw_circle(Vector2(center.x,              y - bump_r * 0.25), bump_r, cloud_col)
		draw_circle(Vector2(center.x + bump_r * 1.2, y), bump_r * 0.85, cloud_col)
		# Flat bottom — a rect to even out the silhouette.
		var bottom := Rect2(
			center.x - bump_r * 1.6, y,
			bump_r * 3.2, bump_r * 0.55
		)
		draw_rect(bottom, cloud_col)
		# Outline (lazy — just an arc over the bumps + the flat bottom).
		draw_line(Vector2(bottom.position.x, bottom.position.y + bottom.size.y),
				Vector2(bottom.position.x + bottom.size.x, bottom.position.y + bottom.size.y),
				Colors.INK, 1.0)

	static func kind_from_morale(morale: float) -> int:
		if morale >= 80.0: return Kind.INSPIRED
		if morale >= 60.0: return Kind.STEADY
		if morale >= 30.0: return Kind.TIRED
		return Kind.LOST


class _FurnitureOverlay extends Control:
	var era_id: String = "era_dawn"
	var parent_room: StudioRoom = null

	# Scale helper — all pixel constants are multiplied by (TILE_W/BASE_TILE_W)
	# so the still-life scales with the room zoom rather than staying fixed.
	func _s(value: float) -> float:
		if parent_room == null:
			return value
		return parent_room._s(value)

	# Draw the background of a left-wall era poster as an iso-aligned parallelogram
	# (slope = -TILE_D/TILE_W) so it sits flush on the wall, not as an axis-aligned
	# rectangle sticking out. anchor = poster centre in screen space; w, h = nominal size.
	func _draw_era_poster_iso_bg(anchor: Vector2, w: float, h: float, bg_color: Color) -> void:
		if parent_room == null:
			return
		var slope_y: float = -parent_room.TILE_D / parent_room.TILE_W
		var left_anchor: Vector2 = anchor + Vector2(-w * 0.5, 0.0)
		var pts: PackedVector2Array = parent_room._iso_aligned_rect(left_anchor, w, h, slope_y)
		# Shadow: shifted parallelogram.
		var sh_off: float = max(1.5, w * 0.04)
		var shadow_pts := PackedVector2Array()
		for p in pts:
			shadow_pts.append(p + Vector2(sh_off, sh_off))
		draw_colored_polygon(shadow_pts, Color(0, 0, 0, 0.30))
		# Poster background.
		draw_colored_polygon(pts, bg_color)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Colors.INK, max(1.0, w * 0.04))

	# PNG cache for still-life assets. ResourceLoader.load() on every _draw() is
	# too expensive — cache lazily on first access. Returns null on missing file
	# so callers fall back to procedural drawing.
	static var _png_cache: Dictionary = {}

	func _get_png(path: String) -> Texture2D:
		if _png_cache.has(path):
			return _png_cache[path] as Texture2D
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Texture2D:
				tex = res
		_png_cache[path] = tex
		return tex

	# Draw a PNG centred on `center` at `w×h`. Returns false when the asset is
	# absent so the caller can fall back to the procedural draw.
	func _draw_centered_png(path: String, center: Vector2, w: float, h: float, mod: Color = Color.WHITE) -> bool:
		var tex: Texture2D = _get_png(path)
		if tex == null:
			return false
		var dest_rect := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_texture_rect(tex, dest_rect, false, mod)
		return true

	func _draw() -> void:
		if parent_room == null:
			return
		# Era wall tint is drawn first so desk still-lifes and trophies sit on top.
		match era_id:
			"era_dawn":  _draw_dawn_wall_tint()
			"era_8bit":  _draw_8bit_wall_tint()
			"era_16bit": _draw_16bit_wall_tint()
		# Desk still-life: seat_idx passed for deterministic variation so desks
		# don't look identical. era_dawn: draw only on occupied seats (garage feel).
		var occupied_dawn: Array[Vector2] = []
		if era_id == "era_dawn":
			for ctrl in parent_room._avatars.values():
				if ctrl != null and is_instance_valid(ctrl as Node) and ctrl.has_meta("tile"):
					var t: Vector2 = ctrl.get_meta("tile")
					if not occupied_dawn.has(t):
						occupied_dawn.append(t)
		var seat_idx: int = 0
		for tile in StudioRoom.SEAT_POSITIONS:
			if era_id == "era_dawn" and not occupied_dawn.has(tile):
				seat_idx += 1
				continue
			var center: Vector2 = parent_room.iso_point(tile)
			match era_id:
				"era_dawn":  _draw_dawn_desk(center, seat_idx)
				"era_8bit":  _draw_8bit_desk(center, seat_idx)
				"era_16bit": _draw_16bit_desk(center, seat_idx)
				_:           _draw_dawn_desk(center, seat_idx)
			seat_idx += 1
		# Era wall decor and floor props sit above the base room draw (window,
		# shelf, kanban) in the child chain, so era-specific trophies and posters
		# read as layered on top of the lived-in office.
		match era_id:
			"era_dawn":
				_draw_dawn_wall_decor()
				_draw_dawn_floor_props()
				_draw_dawn_garage_extras(occupied_dawn)
			"era_8bit":
				_draw_8bit_wall_decor()
				_draw_8bit_floor_props()
			"era_16bit":
				_draw_16bit_wall_decor()
				_draw_16bit_floor_props()

	# Dawn era (1972-1982): amber/green phosphor teletype, punched cards, reel cassette,
	# Anglepoise lamp. seat_idx deterministically varies the aux prop (reel vs oscilloscope).
	# All pixel constants go through _s() so the still-life scales with room zoom.
	# If desk_dawn_pc.png is present it replaces the procedural draw.
	func _draw_dawn_desk(center: Vector2, seat_idx: int = 0) -> void:
		# PNG path: ~96×80 screen pixels, centred on the desk tile + Y offset -8.
		var desk_png_path: String = "res://assets/generated/office_dawn/desk_dawn_pc.png"
		var desk_anchor: Vector2 = center + Vector2(0, _s(-8.0))
		var desk_png_w: float = _s(96.0)
		var desk_png_h: float = _s(80.0)
		if _draw_centered_png(desk_png_path, desk_anchor, desk_png_w, desk_png_h):
			return
		# Procedural fallback: CRT teletype with wood-grain bottom panel (Atari 2600 era).
		var tt_anchor: Vector2 = center + Vector2(0, _s(-10.0))
		var tt_w: float = _s(34.0)
		var tt_h: float = _s(16.0)
		# Wood base — protrudes below the body.
		var wood_rect := Rect2(
			tt_anchor.x - tt_w * 0.55,
			tt_anchor.y + tt_h * 0.40,
			tt_w * 1.1,
			_s(4.0),
		)
		draw_rect(wood_rect, Colors.ORANGE_2.lerp(Colors.INK, 0.45), true)
		draw_rect(wood_rect, Colors.INK, false, max(0.8, _s(0.8)))
		# Teletype body — beige plastic.
		var tt_pts := PackedVector2Array([
			tt_anchor + Vector2(-tt_w * 0.5, -tt_h * 0.5),
			tt_anchor + Vector2(tt_w * 0.5, -tt_h * 0.5),
			tt_anchor + Vector2(tt_w * 0.5, tt_h * 0.5),
			tt_anchor + Vector2(-tt_w * 0.5, tt_h * 0.5),
		])
		draw_colored_polygon(tt_pts, Colors.PAPER_4)
		draw_polyline(PackedVector2Array([tt_pts[0], tt_pts[1], tt_pts[2], tt_pts[3], tt_pts[0]]), Colors.INK, max(1.0, _s(1.2)))
		# Screen: amber phosphor on even seats, green on odd — same office, different vendors.
		var screen_rect := Rect2(
			tt_anchor.x - tt_w * 0.36,
			tt_anchor.y - tt_h * 0.36,
			tt_w * 0.72,
			tt_h * 0.55,
		)
		var phosphor_bg: Color = Colors.INK_2
		var phosphor_fg: Color
		if seat_idx % 2 == 0:
			phosphor_fg = Colors.MUSTARD  # amber
		else:
			phosphor_fg = Colors.LIME_2   # green phosphor
		draw_rect(screen_rect, phosphor_bg, true)
		# Screen glyph: 3 text-line strips + blinking cursor block.
		for i in 3:
			var ly: float = screen_rect.position.y + _s(1.5) + float(i) * _s(2.4)
			var lw_frac: float = 0.65 - float(i) * 0.12
			var lr := Rect2(screen_rect.position.x + _s(1.2), ly, screen_rect.size.x * lw_frac, max(0.8, _s(0.9)))
			draw_rect(lr, phosphor_fg, true)
		var cursor_rect := Rect2(
			screen_rect.position.x + screen_rect.size.x * 0.42,
			screen_rect.position.y + _s(7.0),
			max(1.2, _s(1.6)),
			max(1.2, _s(1.6)),
		)
		draw_rect(cursor_rect, phosphor_fg, true)
		# Keyboard: 2 rows on the lower half of the body.
		for row in 2:
			var ky: float = tt_anchor.y + _s(3.0) + float(row) * _s(2.2)
			var key_rect := Rect2(tt_anchor.x - tt_w * 0.42, ky, tt_w * 0.84, max(0.8, _s(1.2)))
			draw_rect(key_rect, Colors.INK_SOFT.darkened(0.15), true)
		# Paper tape hanging off the front edge.
		var paper_color: Color = Colors.PAPER_2.lerp(Colors.INK_SOFT, 0.35)
		var paper_top: Vector2 = tt_anchor + Vector2(tt_w * 0.30, tt_h * 0.50 + _s(4.0))
		draw_line(paper_top, paper_top + Vector2(_s(1.0), _s(18.0)), paper_color, max(1.5, _s(2.2)))
		# Punched card stack in the back-left corner: 4 cards with slight offset.
		var cards_anchor: Vector2 = center + Vector2(_s(-22.0), _s(-12.0))
		for k in 4:
			var off: Vector2 = Vector2(float(k) * _s(0.8), float(k) * _s(-0.6))
			var card_rect := Rect2(cards_anchor + off, Vector2(_s(10.0), _s(4.0)))
			draw_rect(card_rect, Colors.PAPER_2.darkened(0.06), true)
			draw_rect(card_rect, Colors.INK_SOFT, false, max(0.5, _s(0.5)))
			# 3 micro punch holes — IBM punched card pattern.
			for hole in 3:
				var hx: float = card_rect.position.x + _s(1.5) + float(hole) * _s(2.8)
				var hy: float = card_rect.position.y + _s(1.5)
				draw_rect(Rect2(hx, hy, max(0.6, _s(0.8)), max(0.6, _s(0.8))), Colors.INK_2, true)
		# Aux prop: reel tape deck on odd seats, mini oscilloscope on even.
		var aux_anchor: Vector2 = center + Vector2(_s(22.0), _s(-10.0))
		if seat_idx % 2 == 1:
			var reel_panel := Rect2(aux_anchor.x - _s(8.0), aux_anchor.y - _s(4.0), _s(16.0), _s(8.0))
			draw_rect(reel_panel, Colors.PAPER_3, true)
			draw_rect(reel_panel, Colors.INK, false, max(0.8, _s(0.8)))
			var reel_r: float = max(2.0, _s(2.5))
			var reel_l: Vector2 = aux_anchor + Vector2(_s(-4.0), 0)
			var reel_r_pos: Vector2 = aux_anchor + Vector2(_s(4.0), 0)
			draw_circle(reel_l, reel_r, Colors.INK_SOFT)
			draw_circle(reel_l, reel_r * 0.4, Colors.MUSTARD_2)
			draw_circle(reel_r_pos, reel_r, Colors.INK_SOFT)
			draw_circle(reel_r_pos, reel_r * 0.4, Colors.MUSTARD_2)
			draw_line(reel_l + Vector2(reel_r, 0), reel_r_pos + Vector2(-reel_r, 0), Colors.INK_2, max(0.8, _s(0.8)))
		else:
			# Mini oscilloscope: square body + round screen + sine wave.
			var osc_center: Vector2 = aux_anchor
			var osc_r: float = max(3.5, _s(5.0))
			draw_rect(Rect2(osc_center.x - osc_r, osc_center.y - osc_r, osc_r * 2.0, osc_r * 2.0), Colors.PAPER_4, true)
			draw_rect(Rect2(osc_center.x - osc_r, osc_center.y - osc_r, osc_r * 2.0, osc_r * 2.0), Colors.INK, false, max(0.6, _s(0.6)))
			draw_circle(osc_center, osc_r * 0.75, Colors.INK_2)
			# Sine wave: 8 segments.
			var prev_pt: Vector2 = osc_center + Vector2(-osc_r * 0.7, 0)
			for j in 8:
				var t: float = (float(j + 1) / 8.0) * TAU
				var px: float = osc_center.x - osc_r * 0.7 + (osc_r * 1.4) * (float(j + 1) / 8.0)
				var py: float = osc_center.y + sin(t) * osc_r * 0.3
				draw_line(prev_pt, Vector2(px, py), Colors.LIME_2, max(0.8, _s(0.8)))
				prev_pt = Vector2(px, py)
		# Anglepoise lamp in the back-left corner.
		var lamp_base: Vector2 = center + Vector2(_s(-18.0), _s(-3.0))
		var lamp_top: Vector2 = lamp_base + Vector2(0, _s(-14.0))
		draw_line(lamp_base, lamp_top, Colors.INK_SOFT, max(1.0, _s(1.5)))
		var shade_pts := PackedVector2Array([
			lamp_top + Vector2(_s(-3.0), 0),
			lamp_top + Vector2(_s(3.0), 0),
			lamp_top + Vector2(_s(6.0), _s(6.0)),
			lamp_top + Vector2(_s(-6.0), _s(6.0)),
		])
		draw_colored_polygon(shade_pts, Colors.MUSTARD_TINT)
		draw_polyline(PackedVector2Array([shade_pts[0], shade_pts[1], shade_pts[2], shade_pts[3], shade_pts[0]]), Colors.MUSTARD_2, max(0.8, _s(1.0)))
		var mug_center: Vector2 = center + Vector2(tt_w * 0.45, _s(8.0))
		var mug_r: float = max(2.5, _s(3.5))
		draw_circle(mug_center, mug_r, Colors.ORANGE_2)
		draw_arc(mug_center, mug_r, 0, TAU, 16, Colors.INK, max(1.0, _s(1.0)), true)
		# seat_idx=2: Atari 2600 box trophy — lore: the console that led the 1983 crash.
		# Only one per studio so it's noticeable.
		if seat_idx == 2:
			var box_anchor: Vector2 = center + Vector2(_s(-16.0), _s(8.0))
			var box_rect := Rect2(box_anchor.x, box_anchor.y, _s(14.0), _s(8.0))
			draw_rect(box_rect, Colors.ORANGE_2, true)
			draw_rect(Rect2(box_rect.position.x, box_rect.position.y + box_rect.size.y * 0.35, box_rect.size.x, box_rect.size.y * 0.30), Colors.ORANGE_2.lerp(Colors.INK, 0.55), true)
			draw_rect(box_rect, Colors.INK, false, max(0.8, _s(0.8)))
			var logo_c: Vector2 = box_rect.position + Vector2(box_rect.size.x * 0.78, box_rect.size.y * 0.22)
			draw_rect(Rect2(logo_c.x - _s(1.5), logo_c.y - _s(0.5), _s(3.0), _s(1.0)), Colors.PAPER_2, true)
			draw_rect(Rect2(logo_c.x - _s(0.5), logo_c.y - _s(1.5), _s(1.0), _s(3.0)), Colors.PAPER_2, true)
		# seat_idx=4: soldering iron on the desk — garage aesthetic leaking out.
		if seat_idx == 4:
			var iron_anchor: Vector2 = center + Vector2(_s(-12.0), _s(10.0))
			draw_rect(Rect2(iron_anchor.x, iron_anchor.y, _s(10.0), _s(3.0)), Colors.MUSTARD_2.lerp(Colors.INK, 0.30), true)
			draw_rect(Rect2(iron_anchor.x, iron_anchor.y, _s(10.0), _s(3.0)), Colors.INK, false, max(0.5, _s(0.5)))
			var tip_start: Vector2 = iron_anchor + Vector2(_s(10.0), _s(1.5))
			var tip_end: Vector2 = tip_start + Vector2(_s(6.0), _s(-1.0))
			draw_line(tip_start, tip_end, Colors.INK_SOFT, max(0.8, _s(1.2)))
			draw_circle(tip_end, max(0.8, _s(1.0)), Colors.ORANGE)

	# Subtle warm tint on back walls, drawn over the base PAPER_3 wall colour.
	# alpha=0.10 so it tints rather than repaints. Left and right wall polygons
	# match the geometry from _draw_walls.
	func _draw_dawn_wall_tint() -> void:
		var pr := parent_room
		if pr == null:
			return
		var tint: Color = Colors.LIME_TINT.lerp(Colors.ORANGE_2, 0.45)
		tint.a = 0.10
		var l_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var l_top_up: Vector2 = l_top + Vector2(0, -pr.WALL_HEIGHT)
		var l_bot: Vector2 = pr.iso_point(Vector2(0, pr.FLOOR_TILES_Y))
		var l_bot_up: Vector2 = l_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot]), tint)
		var r_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var r_top_up: Vector2 = r_top + Vector2(0, -pr.WALL_HEIGHT)
		var r_bot: Vector2 = pr.iso_point(Vector2(pr.FLOOR_TILES_X, 0))
		var r_bot_up: Vector2 = r_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot]), tint)

	# Dawn wall trophies drawn on top of the base era-neutral decor (window, shelf, kanban).
	func _draw_dawn_wall_decor() -> void:
		var pr := parent_room
		if pr == null:
			return
		_draw_dawn_left_wall_posters()
		_draw_dawn_right_wall_shelf_trophies()
		_draw_dawn_right_wall_window_garage()
		_draw_dawn_right_wall_kanban_pixels()

	# Left-wall mini posters: Pong (y=2.2) and Space Invaders (y=3.9).
	# poster_dawn_01.png / poster_dawn_02.png replace the procedural draw when present.
	func _draw_dawn_left_wall_posters() -> void:
		var pr := parent_room
		# Air rule: one accent per wall segment. The base décor already hangs
		# three accents on the left wall; the mini posters join later, when a
		# grown team has "settled in" the place.
		if GameState.team.size() < 4:
			return
		var pong_anchor: Vector2 = pr.iso_point(Vector2(0.0, 2.2)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(50.0))
		if not _draw_centered_png("res://assets/generated/office_dawn/poster_dawn_01.png", pong_anchor, pr._s(30.0), pr._s(22.0)):
			_draw_dawn_pong_poster(pong_anchor, pr._s(30.0), pr._s(22.0))
		var si_anchor: Vector2 = pr.iso_point(Vector2(0.0, 3.9)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(56.0))
		if not _draw_centered_png("res://assets/generated/office_dawn/poster_dawn_02.png", si_anchor, pr._s(30.0), pr._s(36.0)):
			_draw_dawn_invaders_poster(si_anchor, pr._s(30.0), pr._s(36.0))

	# Pong poster: paper bg + INK border, two vertical paddles + small ball dot.
	# Frame is an iso-parallelogram on the left-wall plane so it looks stuck to the wall.
	# Inner content stays axis-aligned — acceptable for placeholder stage.
	func _draw_dawn_pong_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.INK_2)
		var paddle_w: float = max(1.5, w * 0.05)
		var paddle_h: float = h * 0.30
		draw_rect(Rect2(rect.position.x + w * 0.10, rect.position.y + h * 0.35, paddle_w, paddle_h), Colors.PAPER_2, true)
		draw_rect(Rect2(rect.position.x + w * 0.85 - paddle_w, rect.position.y + h * 0.22, paddle_w, paddle_h), Colors.PAPER_2, true)
		var ball_size: float = max(1.5, w * 0.06)
		draw_rect(Rect2(rect.position.x + w * 0.55 - ball_size * 0.5, rect.position.y + h * 0.48 - ball_size * 0.5, ball_size, ball_size), Colors.PAPER_2, true)
		# Centre dashes — characteristic Pong dividing line.
		var dash_count: int = 4
		var dash_w: float = max(0.8, w * 0.02)
		var dash_h: float = max(0.8, h * 0.08)
		for d in dash_count:
			var dy: float = rect.position.y + h * 0.05 + float(d) * (h * 0.95 - dash_h) / float(dash_count - 1)
			draw_rect(Rect2(rect.position.x + w * 0.50 - dash_w * 0.5, dy, dash_w, dash_h * 0.5), Colors.PAPER_3, true)

	# Space Invaders poster: paper bg + INK border, 3 rows of 4 pixel invaders,
	# bottom "base" cannon. Frame is an iso-parallelogram on the left wall.
	func _draw_dawn_invaders_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.INK_2)
		# 3 rows of 4 invaders (4-px H-silhouette). Row colours: LIME / MUSTARD / MAGENTA.
		var row_colors: Array[Color] = [Colors.LIME, Colors.MUSTARD, Colors.MAGENTA]
		var pad: float = w * 0.08
		var cell: float = (w - pad * 2.0) / 16.0  # 4 invaders × 4 widths each
		for row in 3:
			for col in 4:
				var ix: float = rect.position.x + pad + float(col) * (cell * 4.0)
				var iy: float = rect.position.y + h * 0.10 + float(row) * (h * 0.18)
				# Each invader: H shape — centre bar + 2 legs + 2 "eyes".
				var p: float = max(0.8, cell * 0.8)
				draw_rect(Rect2(ix, iy, cell * 3.0, p), row_colors[row], true)
				draw_rect(Rect2(ix, iy + p * 1.2, p, p), row_colors[row], true)
				draw_rect(Rect2(ix + cell * 2.0, iy + p * 1.2, p, p), row_colors[row], true)
				draw_rect(Rect2(ix + cell * 0.7, iy + p * 2.4, p * 0.7, p * 0.7), row_colors[row], true)
				draw_rect(Rect2(ix + cell * 2.2, iy + p * 2.4, p * 0.7, p * 0.7), row_colors[row], true)
		var base_w: float = w * 0.18
		var base_h: float = h * 0.10
		var base_x: float = rect.position.x + (w - base_w) * 0.5
		var base_y: float = rect.position.y + h * 0.86
		draw_rect(Rect2(base_x, base_y, base_w, base_h * 0.7), Colors.PAPER_2, true)
		var barrel_w: float = max(1.2, w * 0.03)
		draw_rect(Rect2(base_x + base_w * 0.5 - barrel_w * 0.5, base_y - base_h * 0.5, barrel_w, base_h * 0.6), Colors.PAPER_2, true)

	# Right-wall shelf trophies layered over the procedural bookshelf spine row:
	# Atari trophy (far right) + Byte magazine + punch-card deck.
	# Falls back to PNG when bookshelf_dawn.png is available (PNG includes shelf + trophies).
	func _draw_dawn_right_wall_shelf_trophies() -> void:
		var pr := parent_room
		# Same anchor as _draw_wall_back_right_decor: tile x=6.5, offset -WALL_HEIGHT + _s(70).
		var shelf_anchor: Vector2 = pr.iso_point(Vector2(6.5, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(70.0))
		# PNG replacement: bookshelf_dawn.png ~56×42, raised slightly to sit on top
		# of the procedural shelf baseline.
		if _draw_centered_png("res://assets/generated/office_dawn/bookshelf_dawn.png", shelf_anchor + Vector2(0, pr._s(-12.0)), pr._s(60.0), pr._s(44.0)):
			return
		# Shelf contents at w=56. Left: Byte magazine facing the viewer.
		var byte_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-22.0), pr._s(-10.0))
		var byte_rect := Rect2(byte_anchor.x, byte_anchor.y, pr._s(8.0), pr._s(11.0))
		draw_rect(byte_rect, Colors.MUSTARD, true)
		draw_rect(byte_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		# "B" masthead: 3 parallel strokes.
		for b in 3:
			var by: float = byte_rect.position.y + pr._s(2.0) + float(b) * pr._s(2.5)
			draw_rect(Rect2(byte_rect.position.x + pr._s(1.5), by, pr._s(5.0), max(0.5, pr._s(0.8))), Colors.INK, true)
		# Centre: stack of 3 punch-cards.
		var deck_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-2.0), pr._s(-6.0))
		for d in 3:
			var off: Vector2 = Vector2(float(d) * pr._s(0.6), float(d) * pr._s(-0.5))
			var card_rect := Rect2(deck_anchor + off, Vector2(pr._s(11.0), pr._s(5.0)))
			draw_rect(card_rect, Colors.PAPER_2.darkened(0.04), true)
			draw_rect(card_rect, Colors.INK_SOFT, false, max(0.4, pr._s(0.4)))
			for hole in 3:
				var hx: float = card_rect.position.x + pr._s(1.2) + float(hole) * pr._s(3.0)
				var hy: float = card_rect.position.y + pr._s(1.5)
				draw_rect(Rect2(hx, hy, max(0.5, pr._s(0.7)), max(0.5, pr._s(0.7))), Colors.INK_2, true)
		# Right: Atari 2600 trophy — orange body, wood-grain strip, four toggle switches.
		var atari_anchor: Vector2 = shelf_anchor + Vector2(pr._s(18.0), pr._s(-9.0))
		var atari_rect := Rect2(atari_anchor.x, atari_anchor.y, pr._s(14.0), pr._s(9.0))
		draw_rect(atari_rect, Colors.ORANGE_2, true)
		draw_rect(Rect2(atari_rect.position.x, atari_rect.position.y, atari_rect.size.x, atari_rect.size.y * 0.40), Colors.ORANGE_2.lerp(Colors.INK, 0.55), true)
		draw_rect(atari_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		for sw in 4:
			var sx: float = atari_rect.position.x + pr._s(1.0) + float(sw) * pr._s(3.0)
			var sy: float = atari_rect.position.y + pr._s(1.5)
			draw_rect(Rect2(sx, sy, max(0.6, pr._s(0.8)), max(0.6, pr._s(0.8))), Colors.MUSTARD, true)

	# Right-wall window: garage canopy beam above + 70s station-wagon silhouette
	# in the lower glass pane. Falls back to PNG when window_dawn.png is available.
	func _draw_dawn_right_wall_window_garage() -> void:
		var pr := parent_room
		# Same anchor as _draw_wall_back_right_decor: tile x=3.0, -WALL_HEIGHT + _s(26).
		var win_anchor: Vector2 = pr.iso_point(Vector2(3.0, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(26.0))
		var w: float = pr._s(70.0)
		var h: float = pr._s(50.0)
		# PNG replacement overlays the procedural window when the asset exists.
		if _draw_centered_png("res://assets/generated/office_dawn/window_dawn.png", win_anchor, w, h):
			return
		var rect := Rect2(win_anchor.x - w * 0.5, win_anchor.y - h * 0.5, w, h)
		var beam_h: float = max(3.0, pr._s(4.5))
		var beam_rect := Rect2(rect.position.x - pr._s(6.0), rect.position.y - beam_h - pr._s(3.0), rect.size.x + pr._s(12.0), beam_h)
		draw_rect(beam_rect, Colors.ORANGE_2.lerp(Colors.INK, 0.40), true)
		draw_rect(beam_rect, Colors.INK, false, max(0.8, pr._s(0.8)))
		var post_w: float = max(2.0, pr._s(3.0))
		var post_h: float = h * 0.30
		draw_rect(Rect2(rect.position.x - post_w * 0.5, rect.position.y - pr._s(2.0), post_w, post_h), Colors.ORANGE_2.lerp(Colors.INK, 0.40), true)
		draw_rect(Rect2(rect.end.x - post_w * 0.5, rect.position.y - pr._s(2.0), post_w, post_h), Colors.ORANGE_2.lerp(Colors.INK, 0.40), true)
		# 70s station-wagon silhouette in the lower glass pane.
		var car_w: float = w * 0.50
		var car_h: float = h * 0.16
		var car_x: float = rect.position.x + w * 0.15
		var car_y: float = rect.position.y + h * 0.68
		var car_body := Rect2(car_x, car_y, car_w, car_h)
		draw_rect(car_body, Colors.INK.lerp(Colors.ORANGE_2, 0.30), true)
		var win_w: float = car_w * 0.20
		var win_h: float = car_h * 0.45
		draw_rect(Rect2(car_x + car_w * 0.08, car_y + car_h * 0.10, win_w, win_h), Colors.BLUE_TINT.darkened(0.30), true)
		draw_rect(Rect2(car_x + car_w * 0.36, car_y + car_h * 0.10, win_w, win_h), Colors.BLUE_TINT.darkened(0.30), true)
		draw_rect(Rect2(car_x + car_w * 0.66, car_y + car_h * 0.10, win_w, win_h), Colors.BLUE_TINT.darkened(0.30), true)
		draw_line(Vector2(car_x, car_y + car_h * 0.65), Vector2(car_x + car_w, car_y + car_h * 0.65), Colors.INK, max(0.6, pr._s(0.6)))
		var wheel_r: float = car_h * 0.35
		draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h + wheel_r * 0.20), wheel_r, Colors.INK)
		draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h + wheel_r * 0.20), wheel_r, Colors.INK)
		draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h + wheel_r * 0.20), wheel_r * 0.35, Colors.PAPER_3)
		draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h + wheel_r * 0.20), wheel_r * 0.35, Colors.PAPER_3)

	# era_dawn kanban overlay: semi-transparent invader pixel art on top of the
	# era-neutral stickers — hints the epoch arrived while the board stayed the same.
	func _draw_dawn_right_wall_kanban_pixels() -> void:
		var pr := parent_room
		var kb_anchor: Vector2 = pr.iso_point(Vector2(9.4, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(110.0))
		var w: float = pr._s(48.0)
		var h: float = pr._s(36.0)
		var rect := Rect2(kb_anchor.x - w * 0.5, kb_anchor.y - h * 0.5, w, h)
		var cell_w: float = w / 12.0
		var cell_h: float = h / 9.0
		var pixel_color: Color = Colors.MAGENTA
		pixel_color.a = 0.20
		var pattern: Array = [
			[0,0,1,0,0,0,0,0,1,0,0,0],
			[0,0,0,1,0,0,0,1,0,0,0,0],
			[0,0,1,1,1,1,1,1,1,1,0,0],
			[0,1,1,0,1,1,1,1,0,1,1,0],
			[1,1,1,1,1,1,1,1,1,1,1,1],
			[1,0,1,1,1,1,1,1,1,1,0,1],
			[1,0,1,0,0,0,0,0,0,1,0,1],
			[0,0,0,1,1,0,0,1,1,0,0,0],
			[0,0,0,0,0,0,0,0,0,0,0,0],
		]
		for row in pattern.size():
			for col in (pattern[row] as Array).size():
				if int((pattern[row] as Array)[col]) == 1:
					var px: float = rect.position.x + float(col) * cell_w
					var py: float = rect.position.y + float(row) * cell_h
					draw_rect(Rect2(px, py, cell_w * 0.85, cell_h * 0.85), pixel_color, true)

	# Floor props for era_dawn: crate + toolcase + tape roll + thick cable.
	# Placed near the left wall, away from seats and the avatar fade-overlay zone.
	func _draw_dawn_floor_props() -> void:
		var pr := parent_room
		# Etalon air rule: the young garage floor carries only the plant and
		# the doormat; workshop clutter arrives with the team.
		if GameState.team.size() < 4:
			return
		# Crate: tile (0.3, 1.6) — above the procedural plant at (0.3, 2.7).
		var crate_center: Vector2 = pr.iso_point(Vector2(0.3, 1.6))
		_draw_dawn_crate(crate_center, pr._s(20.0), pr._s(14.0))
		# Toolcase: tile (4.5, 0.6) — between window (tx=3) and shelf (tx=6.5) near the right wall.
		var case_center: Vector2 = pr.iso_point(Vector2(4.5, 0.6))
		_draw_dawn_toolcase(case_center, pr._s(22.0), pr._s(10.0))
		var tape_center: Vector2 = pr.iso_point(Vector2(0.6, 2.3))
		_draw_dawn_tape_roll(tape_center, pr._s(5.0))
		# No trunk cable: the crate-to-desk line crossed open floor (read as
		# debris on Anton's screen), and any wall route overdraws the desk
		# still-lifes because floor props paint after desks. The thin wall
		# stubs from _draw_floor_cables already carry the lived-in wiring.

	# Wooden crate: iso-diamond top + front parallelogram + right side.
	func _draw_dawn_crate(center: Vector2, w: float, h: float) -> void:
		var top_pts := PackedVector2Array([
			center + Vector2(0, -h * 0.40),
			center + Vector2(w * 0.50, -h * 0.10),
			center + Vector2(0, h * 0.20),
			center + Vector2(-w * 0.50, -h * 0.10),
		])
		draw_colored_polygon(top_pts, Colors.ORANGE_2.lerp(Colors.INK, 0.30))
		draw_polyline(PackedVector2Array([top_pts[0], top_pts[1], top_pts[2], top_pts[3], top_pts[0]]), Colors.INK, max(1.0, parent_room._s(1.0)))
		var front_pts := PackedVector2Array([
			top_pts[2],
			top_pts[3],
			top_pts[3] + Vector2(0, h * 0.60),
			top_pts[2] + Vector2(0, h * 0.60),
		])
		draw_colored_polygon(front_pts, Colors.ORANGE_2.lerp(Colors.INK, 0.45))
		draw_polyline(PackedVector2Array([front_pts[0], front_pts[1], front_pts[2], front_pts[3], front_pts[0]]), Colors.INK, max(1.0, parent_room._s(1.0)))
		for k in 2:
			var py: float = front_pts[1].y + h * 0.18 + float(k) * h * 0.20
			draw_line(Vector2(front_pts[1].x, py), Vector2(front_pts[0].x, py), Colors.INK, max(0.6, parent_room._s(0.6)))
		var side_pts := PackedVector2Array([
			top_pts[1],
			top_pts[2],
			top_pts[2] + Vector2(0, h * 0.60),
			top_pts[1] + Vector2(0, h * 0.60),
		])
		draw_colored_polygon(side_pts, Colors.ORANGE_2.lerp(Colors.INK, 0.55))
		draw_polyline(PackedVector2Array([side_pts[0], side_pts[1], side_pts[2], side_pts[3], side_pts[0]]), Colors.INK, max(1.0, parent_room._s(1.0)))

	# Toolcase: flat rectangle with a U-shaped handle and two latch dots.
	func _draw_dawn_toolcase(center: Vector2, w: float, h: float) -> void:
		var pr := parent_room
		var rect := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_rect(rect, Colors.INK_SOFT.darkened(0.10), true)
		draw_rect(rect, Colors.INK, false, max(0.8, pr._s(0.8)))
		var handle_w: float = w * 0.30
		var handle_h: float = pr._s(3.0)
		var handle_rect := Rect2(center.x - handle_w * 0.5, rect.position.y - handle_h * 1.2, handle_w, handle_h)
		draw_line(
			Vector2(handle_rect.position.x, handle_rect.end.y),
			Vector2(handle_rect.position.x + pr._s(2.0), handle_rect.position.y),
			Colors.INK, max(0.8, pr._s(1.0))
		)
		draw_line(
			Vector2(handle_rect.position.x + pr._s(2.0), handle_rect.position.y),
			Vector2(handle_rect.end.x - pr._s(2.0), handle_rect.position.y),
			Colors.INK, max(0.8, pr._s(1.0))
		)
		draw_line(
			Vector2(handle_rect.end.x - pr._s(2.0), handle_rect.position.y),
			Vector2(handle_rect.end.x, handle_rect.end.y),
			Colors.INK, max(0.8, pr._s(1.0))
		)
		draw_circle(Vector2(rect.position.x + w * 0.25, rect.position.y + h * 0.55), max(0.8, pr._s(1.0)), Colors.MUSTARD)
		draw_circle(Vector2(rect.position.x + w * 0.75, rect.position.y + h * 0.55), max(0.8, pr._s(1.0)), Colors.MUSTARD)
		draw_line(Vector2(rect.position.x, rect.position.y + h * 0.50), Vector2(rect.end.x, rect.position.y + h * 0.50), Colors.INK, max(0.5, pr._s(0.5)))

	# Insulating tape roll: concentric circles, outer diameter r.
	func _draw_dawn_tape_roll(center: Vector2, r: float) -> void:
		draw_circle(center, r, Colors.MAGENTA_2)
		draw_circle(center, r * 0.75, Colors.MAGENTA_2.lerp(Colors.INK, 0.40))
		draw_circle(center, r * 0.38, Colors.PAPER_2)
		draw_circle(center, r * 0.18, Colors.INK_2)
		draw_arc(center, r, 0, TAU, 24, Colors.INK, max(0.6, parent_room._s(0.6)), true)

	# era_dawn garage extras: floppy cabinet near the left wall +
	# soldering station on the first unoccupied seat tile.
	# occupied_dawn: list of occupied tile Vector2s (from _avatars).
	func _draw_dawn_garage_extras(occupied_dawn: Array[Vector2]) -> void:
		var pr := parent_room
		if pr == null:
			return
		# Same air rule as the floor props — extras arrive with the team.
		if GameState.team.size() < 4:
			return
		var cabinet_center: Vector2 = pr.iso_point(Vector2(0.4, 0.5)) + Vector2(pr._s(4.0), -pr._s(20.0))
		_draw_dawn_floppy_cabinet(cabinet_center)
		# Place a soldering station on the first unoccupied seat tile (garage-engineer workbench).
		for tile in StudioRoom.SEAT_POSITIONS:
			if occupied_dawn.has(tile):
				continue
			var iron_center: Vector2 = pr.iso_point(tile) + Vector2(pr._s(-6.0), pr._s(-8.0))
			_draw_dawn_soldering_station(iron_center)
			break

	# Floppy/tape cabinet: vertical body with drawer rows.
	func _draw_dawn_floppy_cabinet(center: Vector2) -> void:
		var pr := parent_room
		var cw: float = pr._s(18.0)
		var ch: float = pr._s(28.0)
		var rect := Rect2(center.x - cw * 0.5, center.y - ch, cw, ch)
		draw_rect(Rect2(rect.position + Vector2(2, 2), rect.size), Color(0, 0, 0, 0.22), true)
		draw_rect(rect, Colors.INK_SOFT.darkened(0.20), true)
		draw_rect(rect, Colors.INK, false, max(0.8, pr._s(0.8)))
		var drawer_h: float = ch / 5.0
		for d in 4:
			var dy: float = rect.position.y + pr._s(2.0) + float(d) * (drawer_h + pr._s(0.5))
			var drw_rect := Rect2(rect.position.x + pr._s(1.0), dy, cw - pr._s(2.0), drawer_h * 0.85)
			draw_rect(drw_rect, Colors.INK_SOFT.darkened(0.08), true)
			draw_rect(drw_rect, Colors.INK, false, max(0.5, pr._s(0.5)))
			var handle_cx: float = drw_rect.position.x + drw_rect.size.x * 0.5
			var handle_y: float = drw_rect.position.y + drw_rect.size.y * 0.5
			draw_line(
				Vector2(handle_cx - pr._s(3.0), handle_y),
				Vector2(handle_cx + pr._s(3.0), handle_y),
				Colors.MUSTARD_2, max(1.0, pr._s(1.2))
			)
		var shelf_top: float = rect.position.y - pr._s(1.0)
		for k in 3:
			var floppy_rect := Rect2(
				rect.position.x + pr._s(1.0) + float(k) * pr._s(0.6),
				shelf_top - pr._s(3.0) - float(k) * pr._s(0.8),
				cw - pr._s(2.0),
				pr._s(3.0)
			)
			draw_rect(floppy_rect, Colors.PAPER_3.darkened(0.08), true)
			draw_rect(floppy_rect, Colors.INK_SOFT, false, max(0.4, pr._s(0.4)))
		draw_rect(
			Rect2(rect.position.x + pr._s(2.0), rect.position.y + pr._s(1.0), cw - pr._s(4.0), pr._s(3.5)),
			Colors.MUSTARD_TINT, true
		)

	# Soldering station: base + handle + iron tip (orange hot-tip) + two smoke wisps.
	func _draw_dawn_soldering_station(center: Vector2) -> void:
		var pr := parent_room
		var base_rect := Rect2(center.x - pr._s(10.0), center.y, pr._s(20.0), pr._s(4.0))
		draw_rect(base_rect, Colors.INK_SOFT.darkened(0.20), true)
		draw_rect(base_rect, Colors.INK, false, max(0.6, pr._s(0.6)))
		draw_circle(
			Vector2(base_rect.end.x - pr._s(4.0), base_rect.position.y + pr._s(2.0)),
			max(1.5, pr._s(2.0)), Colors.LIME_2.darkened(0.30)
		)
		var handle_start: Vector2 = center + Vector2(-pr._s(6.0), -pr._s(2.0))
		var handle_end: Vector2 = handle_start + Vector2(pr._s(11.0), pr._s(0.0))
		draw_line(handle_start, handle_end, Colors.MUSTARD_2.lerp(Colors.INK, 0.25), max(2.0, pr._s(2.5)))
		var tip_start: Vector2 = handle_end
		var tip_end: Vector2 = tip_start + Vector2(pr._s(7.0), -pr._s(1.5))
		draw_line(tip_start, tip_end, Colors.INK_SOFT, max(1.0, pr._s(1.2)))
		draw_circle(tip_end, max(0.8, pr._s(1.2)), Colors.ORANGE)
		var smoke_base: Vector2 = tip_end + Vector2(0, -pr._s(3.0))
		draw_line(smoke_base, smoke_base + Vector2(-pr._s(1.5), -pr._s(5.0)), Colors.INK_SOFT.lerp(Colors.PAPER_2, 0.5), max(0.6, pr._s(0.8)))
		draw_line(smoke_base + Vector2(pr._s(2.0), -pr._s(1.0)), smoke_base + Vector2(pr._s(1.0), -pr._s(6.0)), Colors.INK_SOFT.lerp(Colors.PAPER_2, 0.5), max(0.6, pr._s(0.8)))

	# =========================================================================
	# Era "8-bit" (1983-1988): industry revival after the 1983 crash.
	# Palette: MUSTARD gold + sprite MAGENTA/BLUE/LIME (NES palette).
	# =========================================================================

	# Colour CRT + 8-bit screen sprite + NES pad + cartridges.
	# seat_idx=2: plumber figurine; seat_idx=4: quality-seal trophy.
	# All pixel constants go through _s() so the still-life scales with the iso scene.
	func _draw_8bit_desk(center: Vector2, seat_idx: int = 0) -> void:
		var tv_anchor: Vector2 = center + Vector2(0, _s(-10.0))
		var tv_w: float = _s(32.0)
		var tv_h: float = _s(18.0)
		var tv_pts := PackedVector2Array([
			tv_anchor + Vector2(-tv_w * 0.5, -tv_h * 0.5),
			tv_anchor + Vector2(tv_w * 0.5, -tv_h * 0.5),
			tv_anchor + Vector2(tv_w * 0.5, tv_h * 0.5),
			tv_anchor + Vector2(-tv_w * 0.5, tv_h * 0.5),
		])
		draw_colored_polygon(tv_pts, Colors.PAPER_3.lerp(Colors.INK_FAINT, 0.20))
		draw_polyline(PackedVector2Array([tv_pts[0], tv_pts[1], tv_pts[2], tv_pts[3], tv_pts[0]]), Colors.INK, max(1.0, _s(1.2)))
		var grille := Rect2(tv_anchor.x - tv_w * 0.45, tv_anchor.y + tv_h * 0.30, tv_w * 0.90, _s(2.0))
		draw_rect(grille, Colors.INK_SOFT, true)
		var screen_rect := Rect2(
			tv_anchor.x - tv_w * 0.40,
			tv_anchor.y - tv_h * 0.40,
			tv_w * 0.80,
			tv_h * 0.55,
		)
		draw_rect(screen_rect, Colors.INK_2, true)
		# Each seat_idx gets a different 8-bit screen sprite so the 6 desks don't look identical.
		_draw_8bit_screen_sprite(screen_rect, seat_idx)
		# NES controller: flat 2:1 rectangle, dark grey, 4 round buttons + D-pad cross.
		var pad_anchor: Vector2 = center + Vector2(0, _s(6.0))
		var pad_w: float = _s(20.0)
		var pad_h: float = _s(6.0)
		var pad_rect := Rect2(pad_anchor.x - pad_w * 0.5, pad_anchor.y - pad_h * 0.5, pad_w, pad_h)
		draw_rect(pad_rect, Colors.INK_SOFT.darkened(0.25), true)
		draw_rect(pad_rect, Colors.INK, false, max(0.6, _s(0.6)))
		var dpad_c: Vector2 = pad_anchor + Vector2(-pad_w * 0.30, 0)
		var dp_s: float = max(1.0, _s(1.3))
		draw_rect(Rect2(dpad_c.x - dp_s * 1.5, dpad_c.y - dp_s * 0.5, dp_s * 3.0, dp_s), Colors.INK_2, true)
		draw_rect(Rect2(dpad_c.x - dp_s * 0.5, dpad_c.y - dp_s * 1.5, dp_s, dp_s * 3.0), Colors.INK_2, true)
		# Select/Start — two thin centre bars.
		draw_rect(Rect2(pad_anchor.x - _s(2.5), pad_anchor.y - _s(0.5), _s(2.0), _s(1.0)), Colors.PAPER_4, true)
		draw_rect(Rect2(pad_anchor.x + _s(0.5), pad_anchor.y - _s(0.5), _s(2.0), _s(1.0)), Colors.PAPER_4, true)
		draw_circle(pad_anchor + Vector2(pad_w * 0.22, 0), max(0.8, _s(1.2)), Colors.MAGENTA_2)
		draw_circle(pad_anchor + Vector2(pad_w * 0.36, 0), max(0.8, _s(1.2)), Colors.MAGENTA_2)
		# Stack of 3 NES cartridges — grey body + coloured label stripe on top.
		var cart_anchor: Vector2 = center + Vector2(_s(-22.0), _s(-10.0))
		var cart_colors: Array[Color] = [Colors.MAGENTA, Colors.BLUE, Colors.LIME_2]
		for k in 3:
			var off: Vector2 = Vector2(float(k) * _s(0.7), float(k) * _s(-0.6))
			var crect := Rect2(cart_anchor + off, Vector2(_s(11.0), _s(5.0)))
			draw_rect(crect, Colors.INK_FAINT.darkened(0.05), true)
			draw_rect(crect, Colors.INK, false, max(0.4, _s(0.5)))
			draw_rect(Rect2(crect.position.x + _s(1.0), crect.position.y + _s(0.6), crect.size.x - _s(2.0), _s(1.5)), cart_colors[k], true)
		# Soda cup in the far-right corner — cola aesthetic already in offices pre-90s.
		var cup_center: Vector2 = center + Vector2(tv_w * 0.40, _s(2.0))
		var cup_w: float = _s(5.0)
		var cup_h: float = _s(8.0)
		var cup_rect := Rect2(cup_center.x - cup_w * 0.5, cup_center.y - cup_h * 0.5, cup_w, cup_h)
		draw_rect(cup_rect, Colors.PAPER_2, true)
		draw_rect(cup_rect, Colors.INK, false, max(0.5, _s(0.5)))
		draw_line(cup_rect.position + Vector2(_s(1.0), _s(-1.0)), cup_rect.position + Vector2(_s(3.0), _s(-4.0)), Colors.INK, max(0.6, _s(0.6)))
		# seat_idx=2: plumber figurine trophy — hat + moustache + overalls.
		if seat_idx == 2:
			var mario_anchor: Vector2 = center + Vector2(_s(-16.0), _s(6.0))
			var m_s: float = _s(1.6)  # «pixel size»
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y, m_s * 3.0, m_s), Colors.MAGENTA_2, true)
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y + m_s, m_s * 3.0, m_s), Colors.MUSTARD_TINT, true)
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y + m_s * 2.0, m_s * 3.0, m_s * 0.5), Colors.INK, true)
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y + m_s * 2.5, m_s * 3.0, m_s * 2.0), Colors.BLUE_2, true)
			draw_rect(Rect2(mario_anchor.x + m_s * 0.4, mario_anchor.y + m_s * 3.0, m_s * 0.5, m_s * 0.5), Colors.MUSTARD, true)
			draw_rect(Rect2(mario_anchor.x + m_s * 2.1, mario_anchor.y + m_s * 3.0, m_s * 0.5, m_s * 0.5), Colors.MUSTARD, true)
			draw_rect(Rect2(mario_anchor.x, mario_anchor.y, m_s * 3.0, m_s * 4.5), Colors.INK, false, max(0.4, _s(0.4)))
		# seat_idx=4: quality-seal trophy — gold disc with cross stamp (lore: post-1983 crash licence guarantee).
		if seat_idx == 4:
			var seal_anchor: Vector2 = center + Vector2(_s(-12.0), _s(8.0))
			var seal_r: float = max(2.5, _s(4.0))
			draw_circle(seal_anchor, seal_r, Colors.MUSTARD)
			draw_arc(seal_anchor, seal_r, 0, TAU, 24, Colors.MUSTARD_2, max(0.6, _s(0.8)), true)
			draw_circle(seal_anchor, seal_r * 0.65, Colors.MUSTARD_2)
			draw_line(seal_anchor + Vector2(-seal_r * 0.5, 0), seal_anchor + Vector2(seal_r * 0.5, 0), Colors.INK_2, max(0.5, _s(0.7)))
			draw_line(seal_anchor + Vector2(0, -seal_r * 0.5), seal_anchor + Vector2(0, seal_r * 0.5), Colors.INK_2, max(0.5, _s(0.7)))

	# Draws a pixel 8-bit sprite inside screen_rect (the CRT screen on the desk).
	# 6 patterns cycle by seat_idx so the 6 desks look like different games running.
	func _draw_8bit_screen_sprite(rect: Rect2, seat_idx: int) -> void:
		var cols: int = 8
		var rows: int = 6
		var cell_w: float = rect.size.x / float(cols)
		var cell_h: float = rect.size.y / float(rows)
		# 6 patterns, selected by (seat_idx % 6).
		var patterns: Array = [
			# 0: plumber — hat + body + legs
			[[0,0,0,1,1,0,0,0],
			 [0,0,1,1,1,1,0,0],
			 [0,0,2,2,3,2,0,0],
			 [0,0,1,4,1,4,0,0],
			 [0,1,1,1,1,1,1,0],
			 [0,0,5,5,5,5,0,0]],
			# 1: Dragon Warrior knight — helm + shield
			[[0,0,0,4,4,0,0,0],
			 [0,0,2,2,2,2,0,0],
			 [0,2,2,3,3,2,2,0],
			 [0,2,2,2,2,2,2,0],
			 [0,0,2,5,5,2,0,0],
			 [0,0,2,5,5,2,0,0]],
			# 2: Space Invader (coloured version)
			[[0,0,3,0,0,3,0,0],
			 [0,0,0,3,3,0,0,0],
			 [0,3,3,3,3,3,3,0],
			 [3,3,0,3,3,0,3,3],
			 [3,3,3,3,3,3,3,3],
			 [0,3,0,0,0,0,3,0]],
			# 3: hero + brick row — hero head above, two brick rows below
			[[0,0,0,4,4,0,0,0],
			 [0,0,4,4,4,4,0,0],
			 [0,0,1,3,1,3,0,0],
			 [0,0,1,1,1,1,0,0],
			 [5,5,5,5,5,5,5,5],
			 [5,5,5,5,5,5,5,5]],
			# 4: mushroom power-up
			[[0,0,4,4,4,4,0,0],
			 [0,3,3,3,3,3,3,0],
			 [3,3,3,2,2,3,3,3],
			 [3,2,2,3,3,2,2,3],
			 [0,2,2,2,2,2,2,0],
			 [0,0,2,2,2,2,0,0]],
			# 5: pixel hero face — helm + eyes
			[[0,0,4,4,4,4,0,0],
			 [0,4,4,4,4,4,4,0],
			 [0,2,3,2,2,3,2,0],
			 [0,2,2,2,2,2,2,0],
			 [0,0,2,1,1,2,0,0],
			 [0,0,2,2,2,2,0,0]],
		]
		# Palette: 0=transparent, 1=MUSTARD, 2=BLUE_2, 3=MAGENTA_2, 4=LIME, 5=ORANGE_2
		var palette: Array[Color] = [
			Color.TRANSPARENT,
			Colors.MUSTARD,
			Colors.BLUE_2,
			Colors.MAGENTA_2,
			Colors.LIME,
			Colors.ORANGE_2,
		]
		var p_idx: int = seat_idx % patterns.size()
		var pattern: Array = patterns[p_idx]
		for row in pattern.size():
			var row_arr: Array = pattern[row] as Array
			for col in row_arr.size():
				var pi: int = int(row_arr[col])
				if pi <= 0:
					continue
				var px: float = rect.position.x + float(col) * cell_w
				var py: float = rect.position.y + float(row) * cell_h
				draw_rect(Rect2(px, py, cell_w, cell_h), palette[pi], true)

	# 8-bit wall tint: warm MUSTARD-green wash at alpha=0.12 — "golden hour" post-crash.
	func _draw_8bit_wall_tint() -> void:
		var pr := parent_room
		if pr == null:
			return
		var tint: Color = Colors.MUSTARD.lerp(Colors.LIME_TINT, 0.30)
		tint.a = 0.12
		var l_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var l_top_up: Vector2 = l_top + Vector2(0, -pr.WALL_HEIGHT)
		var l_bot: Vector2 = pr.iso_point(Vector2(0, pr.FLOOR_TILES_Y))
		var l_bot_up: Vector2 = l_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot]), tint)
		var r_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var r_top_up: Vector2 = r_top + Vector2(0, -pr.WALL_HEIGHT)
		var r_bot: Vector2 = pr.iso_point(Vector2(pr.FLOOR_TILES_X, 0))
		var r_bot_up: Vector2 = r_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot]), tint)

	# 8-bit wall decor layered on top of the era-neutral base:
	# left wall posters + right wall shelf + window view + kanban overlay.
	func _draw_8bit_wall_decor() -> void:
		var pr := parent_room
		if pr == null:
			return
		_draw_8bit_left_wall_posters()
		_draw_8bit_right_wall_shelf_trophies()
		_draw_8bit_right_wall_window_yard()
		_draw_8bit_right_wall_kanban_pixels()

	# Left-wall 8-bit posters: plumber (y=2.2) and Dragon Warrior (y=3.9).
	func _draw_8bit_left_wall_posters() -> void:
		var pr := parent_room
		var mario_anchor: Vector2 = pr.iso_point(Vector2(0.0, 2.2)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(50.0))
		_draw_8bit_mario_poster(mario_anchor, pr._s(30.0), pr._s(38.0))
		var dw_anchor: Vector2 = pr.iso_point(Vector2(0.0, 3.9)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(56.0))
		_draw_8bit_dragonwarrior_poster(dw_anchor, pr._s(30.0), pr._s(36.0))

	# Plumber poster: paper bg + INK border, large pixel-mario sprite (8×10 grid).
	# Frame is an iso-parallelogram on the left-wall plane.
	func _draw_8bit_mario_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.BLUE_TINT)
		# 8×10 big-pixel plumber sprite centred on the poster.
		var pad: float = w * 0.10
		var pcell: float = (w - pad * 2.0) / 8.0
		var px0: float = rect.position.x + pad
		var py0: float = rect.position.y + h * 0.20
		var pattern: Array = [
			[0,0,1,1,1,1,0,0],
			[0,1,1,1,1,1,1,0],
			[0,2,2,3,3,2,0,0],
			[0,2,3,2,3,3,0,0],
			[0,2,2,3,3,3,3,0],
			[0,0,2,2,2,2,0,0],
			[0,4,4,2,2,4,4,0],
			[4,4,4,2,2,4,4,4],
			[5,5,2,0,0,2,5,5],
			[0,5,5,0,0,5,5,0],
		]
		var palette: Array[Color] = [
			Color.TRANSPARENT,
			Colors.MAGENTA_2,    # 1 hat
			Colors.MUSTARD_TINT, # 2 skin
			Colors.INK,          # 3 eyes/moustache
			Colors.BLUE_2,       # 4 overalls
			Colors.MAGENTA,      # 5 shoes
		]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				draw_rect(Rect2(px0 + float(col) * pcell, py0 + float(row) * pcell, pcell, pcell), palette[pi], true)
		# Bottom brick row.
		var brick_y: float = rect.end.y - h * 0.10
		for k in 6:
			var bx: float = rect.position.x + pad + float(k) * pcell
			draw_rect(Rect2(bx, brick_y, pcell - max(0.4, w * 0.005), pcell * 0.6), Colors.ORANGE_2, true)

	# Dragon Warrior poster: paper bg + pixel knight + lightning-bolt sword.
	# Frame is an iso-parallelogram on the left-wall plane.
	func _draw_8bit_dragonwarrior_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.VIOLET.lerp(Colors.INK_2, 0.45))
		var pad: float = w * 0.10
		var pcell: float = (w - pad * 2.0) / 8.0
		var px0: float = rect.position.x + pad
		var py0: float = rect.position.y + h * 0.20
		var pattern: Array = [
			[0,0,1,1,1,1,0,0],
			[0,1,1,2,2,1,1,0],
			[1,1,3,1,1,3,1,1],
			[1,1,1,4,4,1,1,1],
			[0,5,5,5,5,5,5,0],
			[0,5,5,1,1,5,5,0],
			[0,0,5,1,1,5,0,0],
			[0,0,2,0,0,2,0,0],
		]
		var palette: Array[Color] = [
			Color.TRANSPARENT,
			Colors.MUSTARD,       # 1 — gold armour
			Colors.MAGENTA_2,     # 2 — plume
			Colors.INK_2,         # 3 — visor slot
			Colors.LIME_2,        # 4 — eyes
			Colors.BLUE_2,        # 5 — cape
		]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				draw_rect(Rect2(px0 + float(col) * pcell, py0 + float(row) * pcell, pcell, pcell), palette[pi], true)
		var sw_start: Vector2 = rect.position + Vector2(w * 0.78, h * 0.35)
		var sw_end: Vector2 = rect.position + Vector2(w * 0.92, h * 0.85)
		draw_line(sw_start, sw_end, Colors.MUSTARD, max(1.0, w * 0.03))
		var title_h: float = h * 0.10
		draw_rect(Rect2(rect.position.x + w * 0.10, rect.end.y - title_h * 1.4, w * 0.80, title_h), Colors.MUSTARD, true)
		draw_rect(Rect2(rect.position.x + w * 0.10, rect.end.y - title_h * 1.4, w * 0.80, title_h), Colors.INK, false, max(0.5, w * 0.012))

	# 8-bit shelf: NES console (replaces Atari), cassette stack + Famitsu journal on top of 5 neutral spines.
	func _draw_8bit_right_wall_shelf_trophies() -> void:
		var pr := parent_room
		var shelf_anchor: Vector2 = pr.iso_point(Vector2(6.5, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(70.0))
		var fami_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-22.0), pr._s(-10.0))
		var fami_rect := Rect2(fami_anchor.x, fami_anchor.y, pr._s(8.0), pr._s(11.0))
		draw_rect(fami_rect, Colors.MAGENTA, true)
		draw_rect(fami_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		# "F" glyph: top bar + mid bar + vertical stroke.
		draw_rect(Rect2(fami_rect.position.x + pr._s(1.5), fami_rect.position.y + pr._s(1.8), pr._s(5.0), max(0.5, pr._s(0.8))), Colors.PAPER_2, true)
		draw_rect(Rect2(fami_rect.position.x + pr._s(1.5), fami_rect.position.y + pr._s(4.0), pr._s(3.5), max(0.5, pr._s(0.7))), Colors.PAPER_2, true)
		draw_rect(Rect2(fami_rect.position.x + pr._s(1.5), fami_rect.position.y + pr._s(1.8), max(0.5, pr._s(0.8)), pr._s(8.0)), Colors.PAPER_2, true)
		# Cartridge cassette stack — 3 cases, each with a coloured label + 2 sprite-hint pixels.
		var deck_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-2.0), pr._s(-7.0))
		var cart_labels: Array[Color] = [Colors.MAGENTA_2, Colors.LIME_2, Colors.BLUE_2]
		for d in 3:
			var off: Vector2 = Vector2(float(d) * pr._s(0.6), float(d) * pr._s(-0.5))
			var crect := Rect2(deck_anchor + off, Vector2(pr._s(11.0), pr._s(6.0)))
			draw_rect(crect, Colors.INK_FAINT.darkened(0.05), true)
			draw_rect(crect, Colors.INK, false, max(0.4, pr._s(0.5)))
			var lrect := Rect2(crect.position.x + pr._s(1.0), crect.position.y + pr._s(0.5), crect.size.x - pr._s(2.0), pr._s(2.0))
			draw_rect(lrect, cart_labels[d], true)
			draw_rect(Rect2(lrect.position.x + pr._s(1.5), lrect.position.y + pr._s(0.5), max(0.4, pr._s(0.7)), max(0.4, pr._s(0.7))), Colors.PAPER_2, true)
			draw_rect(Rect2(lrect.position.x + pr._s(4.0), lrect.position.y + pr._s(0.5), max(0.4, pr._s(0.7)), max(0.4, pr._s(0.7))), Colors.PAPER_2, true)
		# NES console: flat grey body + cartridge slot recess + Power/Reset buttons + LED.
		var nes_anchor: Vector2 = shelf_anchor + Vector2(pr._s(18.0), pr._s(-8.0))
		var nes_rect := Rect2(nes_anchor.x, nes_anchor.y, pr._s(14.0), pr._s(8.0))
		draw_rect(nes_rect, Colors.PAPER_3.lerp(Colors.INK_FAINT, 0.10), true)
		draw_rect(nes_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		var tray := Rect2(nes_rect.position.x + pr._s(1.0), nes_rect.position.y + pr._s(1.0), nes_rect.size.x - pr._s(2.0), pr._s(3.0))
		draw_rect(tray, Colors.INK_SOFT, true)
		draw_rect(tray, Colors.INK, false, max(0.4, pr._s(0.4)))
		draw_rect(Rect2(nes_rect.position.x + pr._s(2.0), nes_rect.end.y - pr._s(2.5), pr._s(1.5), pr._s(1.0)), Colors.MAGENTA_2, true)
		draw_rect(Rect2(nes_rect.position.x + pr._s(4.5), nes_rect.end.y - pr._s(2.5), pr._s(1.5), pr._s(1.0)), Colors.INK_SOFT.darkened(0.2), true)
		draw_circle(Vector2(nes_rect.position.x + pr._s(9.0), nes_rect.end.y - pr._s(2.0)), max(0.5, pr._s(0.6)), Colors.MAGENTA)

	# 8-bit window: multi-storey yard view (building silhouettes) + parked 80s sedan at the bottom.
	func _draw_8bit_right_wall_window_yard() -> void:
		var pr := parent_room
		var win_anchor: Vector2 = pr.iso_point(Vector2(3.0, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(26.0))
		var w: float = pr._s(70.0)
		var h: float = pr._s(50.0)
		var rect := Rect2(win_anchor.x - w * 0.5, win_anchor.y - h * 0.5, w, h)
		# Sky drawn first so building silhouettes layer on top (80s mall-sunset pink-to-blue).
		var sky_rect := Rect2(rect.position.x, rect.position.y, rect.size.x, h * 0.78)
		draw_rect(sky_rect, Colors.MAGENTA_TINT.lerp(Colors.BLUE_TINT, 0.40), true)
		# 4 building silhouettes at varying heights; ~33% of windows lit (mustard squares).
		var bld_colors: Array[Color] = [
			Colors.INK.lerp(Colors.BLUE_2, 0.50),
			Colors.INK.lerp(Colors.VIOLET, 0.35),
			Colors.INK.lerp(Colors.MUSTARD_2, 0.25),
			Colors.INK.lerp(Colors.BLUE_2, 0.30),
		]
		var bld_xs: Array[float] = [w * 0.05, w * 0.25, w * 0.46, w * 0.68]
		var bld_widths: Array[float] = [w * 0.18, w * 0.20, w * 0.20, w * 0.24]
		var bld_heights: Array[float] = [h * 0.38, h * 0.55, h * 0.45, h * 0.62]
		for b in 4:
			var bx: float = rect.position.x + bld_xs[b]
			var by: float = rect.position.y + h * 0.78 - bld_heights[b]
			var bw: float = bld_widths[b]
			var bh: float = bld_heights[b]
			draw_rect(Rect2(bx, by, bw, bh), bld_colors[b], true)
			var rows: int = max(2, int(bh / pr._s(6.0)))
			var cols: int = max(2, int(bw / pr._s(5.0)))
			for r in rows:
				for cc in cols:
					if (r * cols + cc) % 3 != 0:  # ~33% of windows lit
						continue
					var wx: float = bx + pr._s(1.0) + float(cc) * pr._s(4.5)
					var wy: float = by + pr._s(2.0) + float(r) * pr._s(5.0)
					if wx + pr._s(1.8) > bx + bw or wy + pr._s(1.6) > by + bh - pr._s(1.0):
						continue
					draw_rect(Rect2(wx, wy, pr._s(1.8), pr._s(1.6)), Colors.MUSTARD_TINT, true)
		# 80s boxy sedan parked at the bottom of the glass — low roof + 3 windows + hubcaps.
		var car_w: float = w * 0.44
		var car_h: float = h * 0.14
		var car_x: float = rect.position.x + w * 0.18
		var car_y: float = rect.position.y + h * 0.78
		var car_body := Rect2(car_x, car_y, car_w, car_h * 0.70)
		draw_rect(car_body, Colors.INK.lerp(Colors.VIOLET_2, 0.25), true)
		var roof_w: float = car_w * 0.68
		var roof_x: float = car_x + (car_w - roof_w) * 0.5
		draw_rect(Rect2(roof_x, car_y - car_h * 0.40, roof_w, car_h * 0.45), Colors.INK.lerp(Colors.VIOLET_2, 0.25), true)
		var wh: float = car_h * 0.30
		var ww: float = roof_w * 0.28
		for i in 3:
			draw_rect(Rect2(roof_x + roof_w * (0.05 + 0.32 * float(i)), car_y - car_h * 0.30, ww, wh), Colors.BLUE_TINT.darkened(0.30), true)
		var wheel_r: float = car_h * 0.30
		draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h * 0.78), wheel_r, Colors.INK)
		draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h * 0.78), wheel_r, Colors.INK)
		draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h * 0.78), wheel_r * 0.40, Colors.PAPER_3)
		draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h * 0.78), wheel_r * 0.40, Colors.PAPER_3)
		var fr_pad: float = max(3.0, w * 0.045)
		var frame := Rect2(rect.position - Vector2(fr_pad, fr_pad), rect.size + Vector2(fr_pad * 2, fr_pad * 2))
		draw_rect(frame, Colors.INK_SOFT, false, max(1.0, pr._s(1.2)))
		var mull_w: float = max(2.5, w * 0.04)
		# Cross mullion — vertical and horizontal dividers.
		draw_line(
			Vector2(rect.position.x + w * 0.5, rect.position.y),
			Vector2(rect.position.x + w * 0.5, rect.end.y),
			Colors.INK_SOFT, mull_w
		)
		draw_line(
			Vector2(rect.position.x, rect.position.y + h * 0.5),
			Vector2(rect.end.x, rect.position.y + h * 0.5),
			Colors.INK_SOFT, mull_w
		)
		draw_rect(rect, Colors.INK, false, max(1.5, w * 0.025))

	# 8-bit kanban overlay: mushroom pixel pattern at alpha=0.55 over the neutral sticker base.
	func _draw_8bit_right_wall_kanban_pixels() -> void:
		var pr := parent_room
		var kb_anchor: Vector2 = pr.iso_point(Vector2(9.4, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(110.0))
		var w: float = pr._s(48.0)
		var h: float = pr._s(36.0)
		var rect := Rect2(kb_anchor.x - w * 0.5, kb_anchor.y - h * 0.5, w, h)
		var cell_w: float = w / 12.0
		var cell_h: float = h / 9.0
		# MUSTARD + MAGENTA_2 at alpha=0.55: 0.22 was too faint over dense stickers.
		var color_a: Color = Colors.MUSTARD
		color_a.a = 0.55
		var color_b: Color = Colors.MAGENTA_2
		color_b.a = 0.55
		# Mushroom power-up pixel pattern (12×9 grid).
		var pattern: Array = [
			[0,0,0,2,2,2,2,0,0,0,0,0],
			[0,0,2,2,2,2,2,2,0,0,0,0],
			[0,2,2,1,1,2,2,1,1,2,0,0],
			[2,2,1,1,1,1,1,1,1,1,2,0],
			[2,1,1,1,1,1,1,1,1,1,2,0],
			[0,1,1,1,1,1,1,1,1,1,0,0],
			[0,0,1,1,1,1,1,1,1,0,0,0],
			[0,0,0,1,1,1,1,1,0,0,0,0],
			[0,0,0,0,0,0,0,0,0,0,0,0],
		]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				var px: float = rect.position.x + float(col) * cell_w
				var py: float = rect.position.y + float(row) * cell_h
				var c: Color = color_a if pi == 1 else color_b
				draw_rect(Rect2(px, py, cell_w * 0.85, cell_h * 0.85), c, true)

	# era_8bit floor props: game boxes (replace dawn tool crates) + cartridge tape roll + controller cable.
	func _draw_8bit_floor_props() -> void:
		var pr := parent_room
		# Etalon air rule — see _draw_dawn_floor_props.
		if GameState.team.size() < 4:
			return
		var box_center: Vector2 = pr.iso_point(Vector2(0.3, 1.6))
		_draw_8bit_game_box(box_center, pr._s(22.0), pr._s(14.0))
		var box2_center: Vector2 = pr.iso_point(Vector2(4.5, 0.6))
		_draw_8bit_game_box(box2_center, pr._s(20.0), pr._s(12.0))
		var tape_center: Vector2 = pr.iso_point(Vector2(0.6, 2.3))
		_draw_8bit_cartridge_tape(tape_center, pr._s(5.0))
		# No box-to-seat controller cable: it crossed four tiles of open floor
		# (same "debris across the walkway" read as the dawn trunk cable).
		# Wall stubs from _draw_floor_cables carry the wiring texture.

	# Game box: iso-diamond top (MAGENTA) + checkerboard logo + front parallelogram (MAGENTA_2).
	func _draw_8bit_game_box(center: Vector2, w: float, h: float) -> void:
		var top_pts := PackedVector2Array([
			center + Vector2(0, -h * 0.40),
			center + Vector2(w * 0.50, -h * 0.10),
			center + Vector2(0, h * 0.20),
			center + Vector2(-w * 0.50, -h * 0.10),
		])
		draw_colored_polygon(top_pts, Colors.MAGENTA)
		draw_polyline(PackedVector2Array([top_pts[0], top_pts[1], top_pts[2], top_pts[3], top_pts[0]]), Colors.INK, max(1.0, parent_room._s(1.0)))
		# 3×3 checkerboard logo stamp on the lid.
		var pr := parent_room
		var px_s: float = max(1.0, pr._s(1.5))
		var lc: Vector2 = center + Vector2(0, -h * 0.10)
		for dy in 3:
			for dx in 3:
				if (dx + dy) % 2 == 0:
					draw_rect(Rect2(lc.x - px_s * 1.5 + float(dx) * px_s, lc.y - px_s * 1.5 + float(dy) * px_s, px_s, px_s), Colors.MUSTARD, true)
		var front_pts := PackedVector2Array([
			top_pts[2],
			top_pts[3],
			top_pts[3] + Vector2(0, h * 0.60),
			top_pts[2] + Vector2(0, h * 0.60),
		])
		draw_colored_polygon(front_pts, Colors.MAGENTA_2)
		draw_polyline(PackedVector2Array([front_pts[0], front_pts[1], front_pts[2], front_pts[3], front_pts[0]]), Colors.INK, max(1.0, pr._s(1.0)))
		draw_circle(front_pts[0] + Vector2(w * 0.30, h * 0.25), max(1.0, pr._s(1.5)), Colors.MUSTARD)
		var side_pts := PackedVector2Array([
			top_pts[1],
			top_pts[2],
			top_pts[2] + Vector2(0, h * 0.60),
			top_pts[1] + Vector2(0, h * 0.60),
		])
		draw_colored_polygon(side_pts, Colors.MAGENTA_2.darkened(0.20))
		draw_polyline(PackedVector2Array([side_pts[0], side_pts[1], side_pts[2], side_pts[3], side_pts[0]]), Colors.INK, max(1.0, pr._s(1.0)))

	# Cartridge tape roll: concentric rings in MUSTARD_2/MUSTARD/MAGENTA_2 (gold + magenta palette).
	func _draw_8bit_cartridge_tape(center: Vector2, r: float) -> void:
		draw_circle(center, r, Colors.MUSTARD_2)
		draw_circle(center, r * 0.75, Colors.MUSTARD)
		draw_circle(center, r * 0.45, Colors.MAGENTA_2)
		draw_circle(center, r * 0.20, Colors.INK_2)
		draw_arc(center, r, 0, TAU, 24, Colors.INK, max(0.6, parent_room._s(0.6)), true)

	# =========================================================================
	# Era: 16-bit (1989-1995) — console war, attitude marketing, RPG from the East.
	# Palette: VIOLET + BLUE_2, 90s neon mall-sunset.
	# =========================================================================

	# 16-bit desk: Sony Trinitron-style monitor + two rival controllers (Sega vs Nintendo)
	# + mascot figurines at certain seats + Mode-7 poster between desks.
	func _draw_16bit_desk(center: Vector2, seat_idx: int = 0) -> void:
		# Trinitron proportions: taller than the 8-bit TV, thinner bezel.
		var mon_anchor: Vector2 = center + Vector2(0, _s(-10.0))
		var mon_w: float = _s(30.0)
		var mon_h: float = _s(20.0)
		var mon_pts := PackedVector2Array([
			mon_anchor + Vector2(-mon_w * 0.5, -mon_h * 0.5),
			mon_anchor + Vector2(mon_w * 0.5, -mon_h * 0.5),
			mon_anchor + Vector2(mon_w * 0.5, mon_h * 0.5),
			mon_anchor + Vector2(-mon_w * 0.5, mon_h * 0.5),
		])
		draw_colored_polygon(mon_pts, Colors.INK_SOFT.darkened(0.15))
		draw_polyline(PackedVector2Array([mon_pts[0], mon_pts[1], mon_pts[2], mon_pts[3], mon_pts[0]]), Colors.INK, max(1.0, _s(1.2)))
		var screen_rect := Rect2(
			mon_anchor.x - mon_w * 0.42,
			mon_anchor.y - mon_h * 0.42,
			mon_w * 0.84,
			mon_h * 0.70,
		)
		draw_rect(screen_rect, Colors.INK_2, true)
		_draw_16bit_screen_sprite(screen_rect, seat_idx)
		# Brand stripe at monitor base.
		var logo := Rect2(mon_anchor.x - _s(4.0), mon_anchor.y + mon_h * 0.30, _s(8.0), _s(1.5))
		draw_rect(logo, Colors.BLUE.lerp(Colors.LIME, 0.40), true)
		# Both controllers on every desk — the faction conflict, even at one workstation.
		var pad_y: float = center.y + _s(5.0)
		_draw_sega_pad(Vector2(center.x - _s(11.0), pad_y))
		_draw_snes_pad(Vector2(center.x + _s(11.0), pad_y))
		# Mascot figurine at specific seats.
		if seat_idx == 1:
			_draw_16bit_sonic_figure(center + Vector2(_s(-19.0), _s(-2.0)))
		elif seat_idx == 3:
			_draw_16bit_mario_figure(center + Vector2(_s(-19.0), _s(-2.0)))
		# Mode-7 mini-poster on a stand at seats 2 and 5: trapezoid floor grid + sunset sky.
		if seat_idx == 2 or seat_idx == 5:
			var m7_anchor: Vector2 = center + Vector2(_s(19.0), _s(-6.0))
			var m7_w: float = _s(10.0)
			var m7_h: float = _s(8.0)
			var m7_rect := Rect2(m7_anchor.x - m7_w * 0.5, m7_anchor.y - m7_h * 0.5, m7_w, m7_h)
			var floor_pts := PackedVector2Array([
				m7_rect.position + Vector2(m7_w * 0.10, m7_h * 0.50),
				m7_rect.position + Vector2(m7_w * 0.90, m7_h * 0.50),
				m7_rect.position + Vector2(m7_w, m7_h),
				m7_rect.position + Vector2(0, m7_h),
			])
			draw_colored_polygon(floor_pts, Colors.BLUE_2)
			var sky := Rect2(m7_rect.position, Vector2(m7_w, m7_h * 0.50))
			draw_rect(sky, Colors.MAGENTA_TINT.lerp(Colors.BLUE_TINT, 0.30), true)
			# 3 perspective grid lines — characteristic Mode 7 look.
			for k in 3:
				var ly: float = m7_rect.position.y + m7_h * (0.55 + float(k) * 0.13)
				draw_line(Vector2(m7_rect.position.x + m7_w * (0.10 - 0.06 * float(k)), ly), Vector2(m7_rect.end.x - m7_w * (0.10 - 0.06 * float(k)), ly), Colors.LIME_2, max(0.4, _s(0.5)))
			draw_rect(m7_rect, Colors.INK, false, max(0.5, _s(0.5)))
		# CD/RPG cartridge stack on the desk corner.
		var stack_anchor: Vector2 = center + Vector2(_s(18.0), _s(4.0))
		for k in 2:
			var cd_off: Vector2 = Vector2(float(k) * _s(0.5), float(k) * _s(-0.8))
			var cd_rect := Rect2(stack_anchor + cd_off, Vector2(_s(7.0), _s(2.0)))
			draw_rect(cd_rect, Colors.VIOLET.lerp(Colors.INK_2, 0.30), true)
			draw_rect(cd_rect, Colors.INK, false, max(0.4, _s(0.4)))
			draw_rect(Rect2(cd_rect.position.x + _s(1.0), cd_rect.position.y + _s(0.3), cd_rect.size.x - _s(2.0), _s(1.0)), Colors.PAPER_2, true)

	# 16-bit screen sprite: richer palette (5-8 colours). 6 patterns, selected by seat_idx % 6.
	func _draw_16bit_screen_sprite(rect: Rect2, seat_idx: int) -> void:
		var cols: int = 10
		var rows: int = 7
		var cell_w: float = rect.size.x / float(cols)
		var cell_h: float = rect.size.y / float(rows)
		var patterns: Array = [
			# 0: Sonic-style hedgehog — blue profile with spines.
			[[0,0,0,0,4,4,4,0,0,0],
			 [0,0,0,4,4,4,4,4,0,0],
			 [0,0,4,4,4,2,2,4,4,0],
			 [0,4,4,5,4,4,4,4,4,4],
			 [4,4,4,4,4,4,3,4,4,0],
			 [0,4,4,4,4,3,3,4,0,0],
			 [0,0,0,1,1,0,0,1,0,0]],
			# 1: RPG character (FF-style) — red cloak + helmet.
			[[0,0,0,2,2,2,0,0,0,0],
			 [0,0,2,2,2,2,2,0,0,0],
			 [0,2,3,2,2,3,2,0,0,0],
			 [0,2,2,4,4,2,2,0,0,0],
			 [0,5,5,5,5,5,5,0,0,0],
			 [0,5,5,1,1,5,5,0,0,0],
			 [0,0,1,1,1,1,0,0,0,0]],
			# 2: Pseudo-3D car (F-Zero-style).
			[[0,0,0,0,5,5,0,0,0,0],
			 [0,0,0,5,5,5,5,0,0,0],
			 [0,0,5,3,3,3,3,5,0,0],
			 [0,5,5,5,5,5,5,5,5,0],
			 [5,5,2,2,5,5,2,2,5,5],
			 [4,5,5,5,5,5,5,5,5,4],
			 [4,4,0,4,4,4,4,0,4,4]],
			# 3: Pixel heroine — long hair, teal dress.
			[[0,0,0,1,1,1,0,0,0,0],
			 [0,0,1,1,4,4,1,1,0,0],
			 [0,1,1,2,2,2,2,1,1,0],
			 [0,1,1,4,3,3,4,1,1,0],
			 [0,0,6,6,6,6,6,6,0,0],
			 [0,6,6,6,6,6,6,6,6,0],
			 [0,6,5,6,0,0,6,5,6,0]],
			# 4: Fighting-game silhouette.
			[[0,0,2,2,0,0,0,2,2,0],
			 [0,2,2,2,0,0,2,2,2,0],
			 [0,4,4,4,4,4,4,4,4,0],
			 [4,4,5,5,4,4,5,5,4,4],
			 [0,4,4,4,4,4,4,4,4,0],
			 [0,0,1,1,0,0,1,1,0,0],
			 [0,0,1,0,0,0,0,1,0,0]],
			# 5: Logo block — M-shape.
			[[2,2,0,0,0,0,0,0,2,2],
			 [2,2,2,0,0,0,0,2,2,2],
			 [2,2,2,2,0,0,2,2,2,2],
			 [2,2,3,2,2,2,2,3,2,2],
			 [2,4,4,4,4,4,4,4,4,2],
			 [0,5,5,5,5,5,5,5,5,0],
			 [0,0,5,0,0,0,0,5,0,0]],
		]
		# Palette: 0=transparent, 1=MUSTARD, 2=MAGENTA_2, 3=INK, 4=BLUE_2, 5=LIME, 6=VIOLET.
		var palette: Array[Color] = [
			Color.TRANSPARENT,    # 0
			Colors.MUSTARD,       # 1
			Colors.MAGENTA_2,     # 2
			Colors.INK,           # 3
			Colors.BLUE_2,        # 4
			Colors.LIME,          # 5
			Colors.VIOLET,        # 6
		]
		var p_idx: int = seat_idx % patterns.size()
		var pattern: Array = patterns[p_idx]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				var px: float = rect.position.x + float(col) * cell_w
				var py: float = rect.position.y + float(row) * cell_h
				draw_rect(Rect2(px, py, cell_w, cell_h), palette[pi], true)

	# Sega Genesis 3-button controller (1989): oval dark-grey body, D-pad left, A/B/C right.
	func _draw_sega_pad(center: Vector2) -> void:
		var w: float = _s(13.0)
		var h: float = _s(5.0)
		var body := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_rect(body, Colors.INK_SOFT.darkened(0.30), true)
		draw_rect(body, Colors.INK, false, max(0.4, _s(0.4)))
		# Rounded ends via two circles.
		draw_circle(Vector2(body.position.x, center.y), h * 0.50, Colors.INK_SOFT.darkened(0.30))
		draw_circle(Vector2(body.end.x, center.y), h * 0.50, Colors.INK_SOFT.darkened(0.30))
		var dp_c: Vector2 = center + Vector2(-w * 0.30, 0)
		var dp_s: float = max(0.8, _s(1.1))
		draw_rect(Rect2(dp_c.x - dp_s * 1.5, dp_c.y - dp_s * 0.4, dp_s * 3.0, dp_s * 0.8), Colors.INK_2, true)
		draw_rect(Rect2(dp_c.x - dp_s * 0.4, dp_c.y - dp_s * 1.5, dp_s * 0.8, dp_s * 3.0), Colors.INK_2, true)
		for k in 3:
			draw_circle(center + Vector2(w * 0.05 + float(k) * w * 0.13, 0), max(0.6, _s(0.9)), Colors.BLUE)

	# Super Nintendo controller (1990): grey-violet body, D-pad left, XYAB diamond right, L/R shoulders.
	func _draw_snes_pad(center: Vector2) -> void:
		var w: float = _s(13.0)
		var h: float = _s(6.0)
		var body := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_rect(body, Colors.VIOLET.lerp(Colors.INK_FAINT, 0.50).darkened(0.10), true)
		draw_rect(body, Colors.INK, false, max(0.4, _s(0.4)))
		draw_circle(Vector2(body.position.x, center.y), h * 0.45, Colors.VIOLET.lerp(Colors.INK_FAINT, 0.50).darkened(0.10))
		draw_circle(Vector2(body.end.x, center.y), h * 0.45, Colors.VIOLET.lerp(Colors.INK_FAINT, 0.50).darkened(0.10))
		var dp_c: Vector2 = center + Vector2(-w * 0.30, h * 0.05)
		var dp_s: float = max(0.8, _s(1.1))
		draw_rect(Rect2(dp_c.x - dp_s * 1.5, dp_c.y - dp_s * 0.4, dp_s * 3.0, dp_s * 0.8), Colors.INK_2, true)
		draw_rect(Rect2(dp_c.x - dp_s * 0.4, dp_c.y - dp_s * 1.5, dp_s * 0.8, dp_s * 3.0), Colors.INK_2, true)
		# A/B/X/Y diamond: A=right(MAGENTA), B=bottom(MUSTARD), X=top(BLUE), Y=left(LIME).
		var btn_c: Vector2 = center + Vector2(w * 0.25, 0)
		var br: float = max(0.5, _s(0.8))
		draw_circle(btn_c + Vector2(br * 1.5, 0), br, Colors.MAGENTA_2)
		draw_circle(btn_c + Vector2(0, br * 1.5), br, Colors.MUSTARD)
		draw_circle(btn_c + Vector2(0, -br * 1.5), br, Colors.BLUE)
		draw_circle(btn_c + Vector2(-br * 1.5, 0), br, Colors.LIME_2)
		var sh_y: float = body.position.y - _s(0.8)
		draw_rect(Rect2(body.position.x + _s(1.0), sh_y, _s(2.5), _s(0.8)), Colors.INK_SOFT, true)
		draw_rect(Rect2(body.end.x - _s(3.5), sh_y, _s(2.5), _s(0.8)), Colors.INK_SOFT, true)

	# Sonic figurine: BLUE_2 disc body + backward spines + muzzle + red sneakers.
	func _draw_16bit_sonic_figure(anchor: Vector2) -> void:
		var s: float = max(0.8, _s(1.2))
		draw_circle(anchor, s * 2.5, Colors.BLUE_2)
		var spikes := PackedVector2Array([
			anchor + Vector2(-s * 2.0, -s * 0.5),
			anchor + Vector2(-s * 4.5, -s * 1.0),
			anchor + Vector2(-s * 2.0, s * 0.5),
		])
		draw_colored_polygon(spikes, Colors.BLUE_2)
		var spikes2 := PackedVector2Array([
			anchor + Vector2(-s * 2.0, s * 0.5),
			anchor + Vector2(-s * 4.0, s * 1.5),
			anchor + Vector2(-s * 1.0, s * 1.5),
		])
		draw_colored_polygon(spikes2, Colors.BLUE_2)
		draw_circle(anchor + Vector2(s * 1.2, 0), s * 1.0, Colors.MUSTARD_TINT)
		draw_circle(anchor + Vector2(s * 1.4, -s * 0.4), s * 0.30, Colors.INK)
		draw_rect(Rect2(anchor.x - s * 1.2, anchor.y + s * 2.0, s * 1.4, s * 0.6), Colors.MAGENTA_2, true)
		draw_rect(Rect2(anchor.x + s * 0.0, anchor.y + s * 2.0, s * 1.4, s * 0.6), Colors.MAGENTA_2, true)
		draw_arc(anchor, s * 2.5, 0, TAU, 16, Colors.INK, max(0.4, _s(0.4)), true)

	# Mario figurine (SNES era): rounder than the 8-bit pixel version — red cap + face + overalls.
	func _draw_16bit_mario_figure(anchor: Vector2) -> void:
		var s: float = max(0.8, _s(1.2))
		draw_circle(anchor + Vector2(0, -s * 1.0), s * 1.6, Colors.MAGENTA_2)
		# Face circle.
		draw_circle(anchor + Vector2(0, s * 0.3), s * 1.3, Colors.MUSTARD_TINT)
		draw_rect(Rect2(anchor.x - s * 1.0, anchor.y + s * 0.5, s * 2.0, s * 0.4), Colors.INK, true)
		draw_rect(Rect2(anchor.x - s * 0.6, anchor.y + s * 0.05, s * 0.30, s * 0.30), Colors.INK, true)
		draw_rect(Rect2(anchor.x + s * 0.3, anchor.y + s * 0.05, s * 0.30, s * 0.30), Colors.INK, true)
		draw_rect(Rect2(anchor.x - s * 1.4, anchor.y + s * 1.2, s * 2.8, s * 1.5), Colors.BLUE_2, true)
		draw_circle(anchor + Vector2(-s * 0.6, s * 1.7), s * 0.20, Colors.MUSTARD)
		draw_circle(anchor + Vector2(s * 0.6, s * 1.7), s * 0.20, Colors.MUSTARD)
		draw_rect(Rect2(anchor.x - s * 1.4, anchor.y + s * 2.5, s * 1.3, s * 0.5), Colors.ORANGE_2, true)
		draw_rect(Rect2(anchor.x + s * 0.1, anchor.y + s * 2.5, s * 1.3, s * 0.5), Colors.ORANGE_2, true)
		draw_arc(anchor + Vector2(0, -s * 1.0), s * 1.6, PI, TAU, 12, Colors.INK, max(0.4, _s(0.4)), true)

	# 16-bit wall tint: teal-violet wash at alpha=0.14 — "mall sunset" 1990s atmosphere.
	func _draw_16bit_wall_tint() -> void:
		var pr := parent_room
		if pr == null:
			return
		var tint: Color = Colors.VIOLET.lerp(Colors.BLUE_TINT, 0.40)
		tint.a = 0.14
		var l_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var l_top_up: Vector2 = l_top + Vector2(0, -pr.WALL_HEIGHT)
		var l_bot: Vector2 = pr.iso_point(Vector2(0, pr.FLOOR_TILES_Y))
		var l_bot_up: Vector2 = l_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([l_top, l_top_up, l_bot_up, l_bot]), tint)
		var r_top: Vector2 = pr.iso_point(Vector2(0, 0))
		var r_top_up: Vector2 = r_top + Vector2(0, -pr.WALL_HEIGHT)
		var r_bot: Vector2 = pr.iso_point(Vector2(pr.FLOOR_TILES_X, 0))
		var r_bot_up: Vector2 = r_bot + Vector2(0, -pr.WALL_HEIGHT)
		draw_colored_polygon(PackedVector2Array([r_top, r_top_up, r_bot_up, r_bot]), tint)

	# 16-bit wall decor: console-war posters on left wall + shelf trophies + mall window + two-faction kanban.
	func _draw_16bit_wall_decor() -> void:
		var pr := parent_room
		if pr == null:
			return
		_draw_16bit_left_wall_posters()
		_draw_16bit_right_wall_shelf_trophies()
		_draw_16bit_right_wall_window_mall()
		_draw_16bit_right_wall_kanban_two_factions()

	# Left wall: Sega-style poster (y=2.2) + Nintendo-style poster (y=3.9) — the console war.
	func _draw_16bit_left_wall_posters() -> void:
		var pr := parent_room
		var sega_anchor: Vector2 = pr.iso_point(Vector2(0.0, 2.2)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(50.0))
		_draw_16bit_sega_poster(sega_anchor, pr._s(30.0), pr._s(38.0))
		var nin_anchor: Vector2 = pr.iso_point(Vector2(0.0, 3.9)) + Vector2(pr._s(8.0), -pr.WALL_HEIGHT + pr._s(56.0))
		_draw_16bit_nintendo_poster(nin_anchor, pr._s(30.0), pr._s(36.0))

	# Sega-style poster: dark-blue bg + BLUE_2 spiral logo + GENESIS stripe + attitude tagline.
	# Frame is an iso-parallelogram on the left-wall plane.
	func _draw_16bit_sega_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.BLUE_2.darkened(0.30))
		# Genesis-style concentric-ring logo in LIME_2.
		var spiral_c: Vector2 = rect.position + Vector2(w * 0.5, h * 0.35)
		var spiral_r: float = min(w, h) * 0.20
		draw_arc(spiral_c, spiral_r, 0, TAU, 32, Colors.LIME_2, max(1.2, w * 0.04), true)
		draw_arc(spiral_c, spiral_r * 0.55, 0, TAU, 24, Colors.LIME_2, max(1.0, w * 0.03), true)
		draw_circle(spiral_c, max(1.0, w * 0.02), Colors.LIME)
		# Slogan stripe: white band with 3 magenta attitude bars.
		var slogan_h: float = h * 0.14
		var slogan_y: float = rect.position.y + h * 0.65
		var slogan_rect := Rect2(rect.position.x + w * 0.08, slogan_y, w * 0.84, slogan_h)
		draw_rect(slogan_rect, Colors.PAPER_2, true)
		draw_rect(slogan_rect, Colors.MAGENTA_2, false, max(0.6, w * 0.02))
		for k in 3:
			var lx: float = slogan_rect.position.x + w * 0.06 + float(k) * w * 0.20
			draw_rect(Rect2(lx, slogan_y + slogan_h * 0.30, w * 0.10, slogan_h * 0.40), Colors.MAGENTA_2, true)
		# Lightning bolt in the corner — attitude accent.
		var bolt := PackedVector2Array([
			rect.position + Vector2(w * 0.15, h * 0.15),
			rect.position + Vector2(w * 0.22, h * 0.30),
			rect.position + Vector2(w * 0.17, h * 0.30),
			rect.position + Vector2(w * 0.24, h * 0.50),
		])
		draw_polyline(bolt, Colors.MUSTARD, max(1.2, w * 0.04))

	# Nintendo-style poster: red bg + mustard "N" logo + SUPER stripe at the bottom.
	# Frame is an iso-parallelogram on the left-wall plane.
	func _draw_16bit_nintendo_poster(anchor: Vector2, w: float, h: float) -> void:
		var rect := Rect2(anchor.x - w * 0.5, anchor.y - h * 0.5, w, h)
		_draw_era_poster_iso_bg(anchor, w, h, Colors.MAGENTA_2)
		# SNES face-button diamond: A/B/X/Y colour reference.
		var btn_c: Vector2 = rect.position + Vector2(w * 0.5, h * 0.32)
		var br: float = min(w, h) * 0.07
		draw_circle(btn_c + Vector2(br * 2.0, 0), br, Colors.MAGENTA)
		draw_circle(btn_c + Vector2(0, br * 2.0), br, Colors.MUSTARD)
		draw_circle(btn_c + Vector2(0, -br * 2.0), br, Colors.BLUE_2)
		draw_circle(btn_c + Vector2(-br * 2.0, 0), br, Colors.LIME_2)
		# Slogan stripe: gold MUSTARD band + 4 pixel-cube details.
		var slogan_h: float = h * 0.12
		var slogan_y: float = rect.position.y + h * 0.62
		var slogan_rect := Rect2(rect.position.x + w * 0.10, slogan_y, w * 0.80, slogan_h)
		draw_rect(slogan_rect, Colors.MUSTARD, true)
		draw_rect(slogan_rect, Colors.INK, false, max(0.6, w * 0.02))
		for k in 4:
			var lx: float = slogan_rect.position.x + w * 0.06 + float(k) * w * 0.17
			draw_rect(Rect2(lx, slogan_y + slogan_h * 0.30, w * 0.06, slogan_h * 0.50), Colors.INK, true)
		var sub_h: float = h * 0.08
		var sub_y: float = rect.end.y - sub_h * 1.5
		draw_rect(Rect2(rect.position.x + w * 0.20, sub_y, w * 0.60, sub_h), Colors.PAPER_2, true)
		draw_rect(Rect2(rect.position.x + w * 0.20, sub_y, w * 0.60, sub_h), Colors.INK, false, max(0.4, w * 0.015))
		# 3×4 RPG character pixel stamp in the corner.
		var ch_x: float = rect.position.x + w * 0.10
		var ch_y: float = rect.position.y + h * 0.10
		var cp: float = max(0.6, w * 0.025)
		var pattern: Array = [[1,1,1],[2,3,2],[2,2,2],[4,0,4]]
		var palette: Array[Color] = [Color.TRANSPARENT, Colors.MUSTARD, Colors.PAPER_2, Colors.MAGENTA, Colors.BLUE_2]
		for row in pattern.size():
			var ra: Array = pattern[row] as Array
			for col in ra.size():
				var pi: int = int(ra[col])
				if pi <= 0:
					continue
				draw_rect(Rect2(ch_x + float(col) * cp, ch_y + float(row) * cp, cp, cp), palette[pi], true)

	# 16-bit shelf: SNES + Genesis side by side + RPG cartridge stack with kanji-hint box art.
	func _draw_16bit_right_wall_shelf_trophies() -> void:
		var pr := parent_room
		var shelf_anchor: Vector2 = pr.iso_point(Vector2(6.5, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(70.0))
		# Left: 3 RPG cartridge boxes — cross + circle kanji hint on each.
		var rpg_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-22.0), pr._s(-9.0))
		var rpg_colors: Array[Color] = [Colors.VIOLET, Colors.MAGENTA_2, Colors.LIME_2]
		for d in 3:
			var off: Vector2 = Vector2(float(d) * pr._s(0.7), float(d) * pr._s(-0.7))
			var rrect := Rect2(rpg_anchor + off, Vector2(pr._s(10.0), pr._s(8.0)))
			draw_rect(rrect, rpg_colors[d], true)
			draw_rect(rrect, Colors.INK, false, max(0.4, pr._s(0.5)))
			var kc: Vector2 = rrect.position + rrect.size * 0.30
			draw_rect(Rect2(kc.x - pr._s(1.5), kc.y - pr._s(0.4), pr._s(3.0), pr._s(0.8)), Colors.PAPER_2, true)
			draw_rect(Rect2(kc.x - pr._s(0.4), kc.y - pr._s(1.5), pr._s(0.8), pr._s(3.0)), Colors.PAPER_2, true)
			draw_arc(kc + Vector2(pr._s(5.0), 0), pr._s(1.4), 0, TAU, 12, Colors.PAPER_2, max(0.4, pr._s(0.4)), true)
		# Centre: SNES (beige-violet) — 2 eject bumps + A/B/X/Y colour dots.
		var snes_anchor: Vector2 = shelf_anchor + Vector2(pr._s(-2.0), pr._s(-9.0))
		var snes_rect := Rect2(snes_anchor.x, snes_anchor.y, pr._s(14.0), pr._s(8.0))
		draw_rect(snes_rect, Colors.PAPER_3.lerp(Colors.VIOLET_TINT, 0.50), true)
		draw_rect(snes_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		draw_circle(snes_rect.position + Vector2(pr._s(5.0), pr._s(1.5)), max(0.6, pr._s(0.8)), Colors.MAGENTA)
		draw_circle(snes_rect.position + Vector2(pr._s(10.0), pr._s(1.5)), max(0.6, pr._s(0.8)), Colors.BLUE)
		var dots_y: float = snes_rect.end.y - pr._s(2.0)
		draw_circle(snes_rect.position + Vector2(pr._s(3.0), dots_y), max(0.4, pr._s(0.5)), Colors.MAGENTA)
		draw_circle(snes_rect.position + Vector2(pr._s(5.0), dots_y), max(0.4, pr._s(0.5)), Colors.MUSTARD)
		draw_circle(snes_rect.position + Vector2(pr._s(7.0), dots_y), max(0.4, pr._s(0.5)), Colors.BLUE)
		draw_circle(snes_rect.position + Vector2(pr._s(9.0), dots_y), max(0.4, pr._s(0.5)), Colors.LIME_2)
		# Right: Genesis (black) — LIME ring logo + 2 switches.
		var gen_anchor: Vector2 = shelf_anchor + Vector2(pr._s(16.0), pr._s(-9.0))
		var gen_rect := Rect2(gen_anchor.x, gen_anchor.y, pr._s(14.0), pr._s(8.0))
		draw_rect(gen_rect, Colors.INK_SOFT.darkened(0.40), true)
		draw_rect(gen_rect, Colors.INK, false, max(0.5, pr._s(0.6)))
		var glogo_c: Vector2 = gen_rect.position + Vector2(pr._s(7.0), pr._s(3.0))
		draw_circle(glogo_c, max(1.2, pr._s(1.8)), Colors.BLUE)
		draw_arc(glogo_c, max(1.2, pr._s(1.8)), 0, TAU, 16, Colors.LIME, max(0.6, pr._s(0.8)), true)
		draw_rect(Rect2(gen_rect.position.x + pr._s(2.0), gen_rect.end.y - pr._s(2.0), pr._s(2.0), pr._s(1.0)), Colors.PAPER_3, true)
		draw_rect(Rect2(gen_rect.position.x + pr._s(5.0), gen_rect.end.y - pr._s(2.0), pr._s(2.0), pr._s(1.0)), Colors.PAPER_3, true)

	# 16-bit window: neon mall exterior — silhouette + neon strips + crowd queue for the game department.
	func _draw_16bit_right_wall_window_mall() -> void:
		var pr := parent_room
		var win_anchor: Vector2 = pr.iso_point(Vector2(3.0, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(26.0))
		var w: float = pr._s(70.0)
		var h: float = pr._s(50.0)
		var rect := Rect2(win_anchor.x - w * 0.5, win_anchor.y - h * 0.5, w, h)
		# Pink-violet 90s mall sunset sky.
		draw_rect(rect, Colors.MAGENTA_TINT.lerp(Colors.VIOLET_TINT, 0.40), true)
		# Mall silhouette: flat box store + teal neon stripe under the roofline.
		var mall_w: float = w * 0.70
		var mall_h: float = h * 0.40
		var mall_x: float = rect.position.x + (w - mall_w) * 0.5
		var mall_y: float = rect.position.y + h * 0.30
		draw_rect(Rect2(mall_x, mall_y, mall_w, mall_h), Colors.INK_2.lerp(Colors.VIOLET, 0.20), true)
		var neon_y: float = mall_y + mall_h * 0.10
		draw_rect(Rect2(mall_x + mall_w * 0.05, neon_y, mall_w * 0.90, h * 0.025), Colors.LIME, true)
		draw_rect(Rect2(mall_x + mall_w * 0.05, neon_y + h * 0.05, mall_w * 0.90, h * 0.020), Colors.MAGENTA, true)
		# 3 shopfront windows lit with MUSTARD_TINT warmth.
		var win_h2: float = mall_h * 0.40
		var win_w2: float = mall_w * 0.25
		var win_y2: float = mall_y + mall_h * 0.55
		for i in 3:
			var wx: float = mall_x + mall_w * 0.05 + float(i) * (mall_w * 0.30)
			draw_rect(Rect2(wx, win_y2, win_w2, win_h2), Colors.MUSTARD_TINT, true)
			draw_rect(Rect2(wx, win_y2, win_w2, win_h2), Colors.INK, false, max(0.4, w * 0.012))
		# Queue of 5 people in front of the game-department window — head oval + body rect.
		var queue_y: float = mall_y + mall_h - h * 0.03
		for i in 5:
			var qx: float = mall_x + mall_w * 0.32 + float(i) * (mall_w * 0.07)
			draw_circle(Vector2(qx, queue_y - h * 0.08), max(1.0, h * 0.022), Colors.INK)
			draw_rect(Rect2(qx - w * 0.012, queue_y - h * 0.06, w * 0.024, h * 0.06), Colors.INK, true)
		# Parking lot with 2 boxy 90s wagons.
		var lot_y: float = rect.position.y + h * 0.80
		draw_rect(Rect2(rect.position.x, lot_y, rect.size.x, h * 0.20), Colors.INK_2.darkened(0.10), true)
		for i in 2:
			var car_x: float = rect.position.x + w * (0.15 + float(i) * 0.55)
			var car_y: float = lot_y + h * 0.025
			var car_w: float = w * 0.20
			var car_h: float = h * 0.08
			draw_rect(Rect2(car_x, car_y, car_w, car_h * 0.65), Colors.INK.lerp(Colors.BLUE_2, 0.30), true)
			draw_rect(Rect2(car_x + car_w * 0.18, car_y - car_h * 0.40, car_w * 0.64, car_h * 0.45), Colors.INK.lerp(Colors.BLUE_2, 0.30), true)
			for k in 2:
				draw_rect(Rect2(car_x + car_w * 0.20 + float(k) * car_w * 0.30, car_y - car_h * 0.30, car_w * 0.20, car_h * 0.30), Colors.BLUE_TINT.darkened(0.20), true)
			var wheel_r: float = car_h * 0.30
			draw_circle(Vector2(car_x + car_w * 0.20, car_y + car_h * 0.65), wheel_r, Colors.INK)
			draw_circle(Vector2(car_x + car_w * 0.80, car_y + car_h * 0.65), wheel_r, Colors.INK)
		var fr_pad: float = max(3.0, w * 0.045)
		var frame := Rect2(rect.position - Vector2(fr_pad, fr_pad), rect.size + Vector2(fr_pad * 2, fr_pad * 2))
		draw_rect(frame, Colors.INK_SOFT, false, max(1.0, pr._s(1.2)))
		# Cross mullion.
		var mull_w: float = max(2.5, w * 0.04)
		draw_line(
			Vector2(rect.position.x + w * 0.5, rect.position.y),
			Vector2(rect.position.x + w * 0.5, rect.end.y),
			Colors.INK_SOFT, mull_w
		)
		draw_line(
			Vector2(rect.position.x, rect.position.y + h * 0.5),
			Vector2(rect.end.x, rect.position.y + h * 0.5),
			Colors.INK_SOFT, mull_w
		)
		draw_rect(rect, Colors.INK, false, max(1.5, w * 0.025))

	# 16-bit kanban: LIME left half + MAGENTA right half at alpha=0.45 — the two-faction split.
	# 0.18 was too faint over the neutral sticker layer; 0.45 reads without covering the base.
	func _draw_16bit_right_wall_kanban_two_factions() -> void:
		var pr := parent_room
		var kb_anchor: Vector2 = pr.iso_point(Vector2(9.4, 0.0)) + Vector2(0, -pr.WALL_HEIGHT + pr._s(110.0))
		var w: float = pr._s(48.0)
		var h: float = pr._s(36.0)
		var rect := Rect2(kb_anchor.x - w * 0.5, kb_anchor.y - h * 0.5, w, h)
		var teal: Color = Colors.LIME
		teal.a = 0.45
		draw_rect(Rect2(rect.position, Vector2(w * 0.5, h)), teal, true)
		var pink: Color = Colors.MAGENTA
		pink.a = 0.45
		draw_rect(Rect2(rect.position + Vector2(w * 0.5, 0), Vector2(w * 0.5, h)), pink, true)
		# Faction stamps in corners: "S" (top-left) / "N" (top-right).
		var sa: Vector2 = rect.position + Vector2(w * 0.12, h * 0.18)
		draw_rect(Rect2(sa.x - pr._s(2.5), sa.y - pr._s(2.5), pr._s(5.0), pr._s(5.0)), Colors.LIME_2, true)
		draw_rect(Rect2(sa.x - pr._s(1.5), sa.y - pr._s(1.5), pr._s(0.8), pr._s(1.5)), Colors.PAPER_2, true)
		draw_rect(Rect2(sa.x + pr._s(0.7), sa.y - pr._s(1.5), pr._s(0.8), pr._s(1.5)), Colors.PAPER_2, true)
		draw_rect(Rect2(sa.x - pr._s(1.5), sa.y, pr._s(3.0), pr._s(0.6)), Colors.PAPER_2, true)
		# Bottom-left: "G" (Genesis) — arc on LIME_2 tile.
		var ga: Vector2 = rect.position + Vector2(w * 0.12, h * 0.78)
		draw_rect(Rect2(ga.x - pr._s(2.5), ga.y - pr._s(2.5), pr._s(5.0), pr._s(5.0)), Colors.LIME_2, true)
		draw_arc(ga, pr._s(1.5), PI * 0.5, PI * 1.7, 12, Colors.PAPER_2, max(0.4, pr._s(0.6)), true)
		# Top-right: "N" (Nintendo) — two strokes + diagonal on MAGENTA_2 tile.
		var na: Vector2 = rect.position + Vector2(w * 0.88, h * 0.18)
		draw_rect(Rect2(na.x - pr._s(2.5), na.y - pr._s(2.5), pr._s(5.0), pr._s(5.0)), Colors.MAGENTA_2, true)
		draw_rect(Rect2(na.x - pr._s(1.5), na.y - pr._s(1.5), pr._s(0.8), pr._s(3.0)), Colors.PAPER_2, true)
		draw_rect(Rect2(na.x + pr._s(0.7), na.y - pr._s(1.5), pr._s(0.8), pr._s(3.0)), Colors.PAPER_2, true)
		draw_line(na + Vector2(-pr._s(1.0), -pr._s(1.0)), na + Vector2(pr._s(1.0), pr._s(1.0)), Colors.PAPER_2, max(0.4, pr._s(0.5)))
		var ssa: Vector2 = rect.position + Vector2(w * 0.88, h * 0.78)
		draw_rect(Rect2(ssa.x - pr._s(2.5), ssa.y - pr._s(2.5), pr._s(5.0), pr._s(5.0)), Colors.MAGENTA_2, true)
		# SNES face-button diamond stamp: A/B/X/Y colours.
		draw_circle(ssa + Vector2(pr._s(1.0), 0), max(0.3, pr._s(0.5)), Colors.MAGENTA)
		draw_circle(ssa + Vector2(0, pr._s(1.0)), max(0.3, pr._s(0.5)), Colors.MUSTARD)
		draw_circle(ssa + Vector2(0, -pr._s(1.0)), max(0.3, pr._s(0.5)), Colors.BLUE)
		draw_circle(ssa + Vector2(-pr._s(1.0), 0), max(0.3, pr._s(0.5)), Colors.LIME_2)
		draw_line(rect.position + Vector2(w * 0.5, 0), rect.position + Vector2(w * 0.5, h), Colors.INK, max(0.6, pr._s(0.8)))

	# era_16bit floor props: CD stack + skateboard + soda can + lone CD.
	func _draw_16bit_floor_props() -> void:
		var pr := parent_room
		# Etalon air rule — see _draw_dawn_floor_props.
		if GameState.team.size() < 4:
			return
		var cd_center: Vector2 = pr.iso_point(Vector2(0.3, 1.6))
		_draw_16bit_cd_stack(cd_center)
		var skate_center: Vector2 = pr.iso_point(Vector2(0.6, 2.4))
		_draw_16bit_skateboard(skate_center)
		var soda_center: Vector2 = pr.iso_point(Vector2(4.5, 0.6))
		_draw_16bit_soda_can(soda_center)
		var cd2_center: Vector2 = pr.iso_point(Vector2(2.0, 2.5))
		_draw_16bit_single_cd(cd2_center)

	# 3 CDs in a stack: each disc = shadow + violet-teal body + centre hole + rainbow sheen arc.
	func _draw_16bit_cd_stack(center: Vector2) -> void:
		var pr := parent_room
		var r: float = pr._s(8.0)
		for k in 3:
			var off: Vector2 = Vector2(float(k) * pr._s(1.0), float(k) * pr._s(-1.0))
			var c: Vector2 = center + off
			draw_circle(c + Vector2(0, pr._s(1.5)), r * 0.9, Color(0, 0, 0, 0.30))
			draw_circle(c, r, Colors.VIOLET.lerp(Colors.LIME_TINT, 0.40))
			draw_arc(c, r, 0, TAU, 24, Colors.INK, max(0.5, pr._s(0.6)), true)
			draw_circle(c, r * 0.20, Colors.INK_2)
			draw_arc(c, r * 0.75, -PI * 0.3, PI * 0.3, 16, Colors.PAPER_2, max(0.4, pr._s(0.5)), true)

	# Single CD lying face-up: smaller radius than the stack, magenta-violet tint.
	func _draw_16bit_single_cd(center: Vector2) -> void:
		var pr := parent_room
		var r: float = pr._s(6.0)
		draw_circle(center, r, Colors.MAGENTA.lerp(Colors.VIOLET_TINT, 0.40))
		draw_arc(center, r, 0, TAU, 20, Colors.INK, max(0.5, pr._s(0.6)), true)
		draw_circle(center, r * 0.20, Colors.INK_2)
		draw_arc(center, r * 0.70, PI * 0.2, PI * 0.8, 14, Colors.PAPER_2, max(0.4, pr._s(0.5)), true)

	# Skateboard: MAGENTA_2 oval deck + LIME graffiti stripe + 4 wheels + truck axles.
	func _draw_16bit_skateboard(center: Vector2) -> void:
		var pr := parent_room
		var w: float = pr._s(28.0)
		var h: float = pr._s(7.0)
		var body := Rect2(center.x - w * 0.5, center.y - h * 0.30, w, h * 0.60)
		draw_rect(body, Colors.MAGENTA_2, true)
		draw_circle(Vector2(body.position.x, center.y), h * 0.30, Colors.MAGENTA_2)
		draw_circle(Vector2(body.end.x, center.y), h * 0.30, Colors.MAGENTA_2)
		draw_rect(Rect2(body.position.x + w * 0.10, center.y - h * 0.05, w * 0.80, h * 0.15), Colors.LIME, true)
		draw_rect(Rect2(body.position.x + w * 0.10, center.y - h * 0.05, w * 0.80, h * 0.15), Colors.INK, false, max(0.3, pr._s(0.3)))
		var wheel_r: float = max(1.0, pr._s(1.5))
		var wheel_y: float = center.y + h * 0.30
		draw_circle(Vector2(center.x - w * 0.40, wheel_y), wheel_r, Colors.INK)
		draw_circle(Vector2(center.x - w * 0.25, wheel_y), wheel_r, Colors.INK)
		draw_circle(Vector2(center.x + w * 0.25, wheel_y), wheel_r, Colors.INK)
		draw_circle(Vector2(center.x + w * 0.40, wheel_y), wheel_r, Colors.INK)
		draw_line(Vector2(center.x - w * 0.40, wheel_y - h * 0.05), Vector2(center.x - w * 0.25, wheel_y - h * 0.05), Colors.INK_SOFT, max(0.5, pr._s(0.6)))
		draw_line(Vector2(center.x + w * 0.25, wheel_y - h * 0.05), Vector2(center.x + w * 0.40, wheel_y - h * 0.05), Colors.INK_SOFT, max(0.5, pr._s(0.6)))

	# 90s soda can: MAGENTA_2 body + silver lid + pull-tab + tilted logo stripe.
	func _draw_16bit_soda_can(center: Vector2) -> void:
		var pr := parent_room
		var w: float = pr._s(7.0)
		var h: float = pr._s(14.0)
		var body := Rect2(center.x - w * 0.5, center.y - h * 0.5, w, h)
		draw_rect(body, Colors.MAGENTA_2, true)
		draw_rect(body, Colors.INK, false, max(0.5, pr._s(0.6)))
		draw_rect(Rect2(body.position.x, body.position.y - pr._s(0.5), w, pr._s(1.5)), Colors.PAPER_3, true)
		draw_rect(Rect2(body.position.x, body.position.y - pr._s(0.5), w, pr._s(1.5)), Colors.INK, false, max(0.4, pr._s(0.4)))
		draw_circle(Vector2(center.x, body.position.y), max(0.5, pr._s(0.7)), Colors.INK_SOFT)
		# White logo band with 3 tilted stripes — Coke/Pepsi 90s aesthetic.
		var logo := Rect2(body.position.x + pr._s(1.0), body.position.y + h * 0.35, body.size.x - pr._s(2.0), pr._s(4.0))
		draw_rect(logo, Colors.PAPER_2, true)
		for k in 3:
			var lx1: float = logo.position.x + pr._s(0.5) + float(k) * pr._s(1.8)
			var ly1: float = logo.position.y + pr._s(0.5)
			var lx2: float = lx1 + pr._s(1.0)
			var ly2: float = logo.end.y - pr._s(0.5)
			draw_line(Vector2(lx1, ly1), Vector2(lx2, ly2), Colors.MAGENTA_2, max(0.5, pr._s(0.7)))


class _ProjectPoster extends Control:
	var _room: StudioRoom = null
	var _title_label: Label = null
	var _subtitle_label: Label = null
	var _stage_strip_color: Color = Colors.INK_SOFT
	var _strip_dirty: bool = true
	# 4 mini progress bars (D/C/A/S) below title+meta.
	# Each bar: frame ColorRect + fill ColorRect inside. Fill tweens size.x 0→26*progress.
	const MINI_BAR_W: float = 26.0
	const MINI_BAR_H: float = 6.0
	const MINI_BAR_SEP: float = 2.0
	const MINI_BAR_Y: float = 62.0
	const MINI_LABEL_Y: float = 70.0
	const PULSE_LINE_Y: float = 82.0
	const STAGE_LETTERS: Dictionary = {
		"design": "Д",
		"code":   "К",
		"art":    "А",
		"sound":  "З",
	}
	var _stage_bar_fills: Dictionary = {}  # stage -> ColorRect fill (size.x tweened)
	var _stage_bar_frames: Dictionary = {} # stage -> ColorRect frame background
	var _pulse_line_label: Label = null
	var _hot_stage: String = ""

	func set_room(room: StudioRoom) -> void:
		_room = room

	func _ready() -> void:
		_build_text()
		_build_stage_bars()
		_build_pulse_line()

	func _build_text() -> void:
		_title_label = Label.new()
		_title_label.theme_type_variation = "h3"
		_title_label.add_theme_color_override("font_color", Colors.INK)
		_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_title_label.text = ""
		_title_label.position = Vector2(8.0, 6.0)
		_title_label.size = Vector2(StudioRoom.POSTER_W - 16.0, 22.0)
		_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_title_label.clip_text = true
		_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		add_child(_title_label)
		_subtitle_label = Label.new()
		_subtitle_label.theme_type_variation = "small"
		_subtitle_label.add_theme_color_override("font_color", Colors.INK_SOFT)
		_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_subtitle_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_subtitle_label.text = ""
		_subtitle_label.position = Vector2(8.0, 30.0)
		_subtitle_label.size = Vector2(StudioRoom.POSTER_W - 16.0, 20.0)
		_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_subtitle_label.clip_text = true
		# Trim overflow from the tail only — clip_text alone on a centred
		# label eats the leading characters too when the text is wider than
		# the box ("Экшн" became "кшн").
		_subtitle_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		add_child(_subtitle_label)

	# 4 vertical mini-bars (26×6 px) below title+meta, centred in POSTER_W (4×26+3×2=110 px).
	func _build_stage_bars() -> void:
		var total_w: float = float(Project.STAGES.size()) * MINI_BAR_W + float(Project.STAGES.size() - 1) * MINI_BAR_SEP
		var start_x: float = (StudioRoom.POSTER_W - total_w) / 2.0
		for i in Project.STAGES.size():
			var stage: String = Project.STAGES[i]
			var x: float = start_x + float(i) * (MINI_BAR_W + MINI_BAR_SEP)
			var frame := ColorRect.new()
			frame.color = Colors.INK_SOFT
			frame.position = Vector2(x, MINI_BAR_Y)
			frame.size = Vector2(MINI_BAR_W, MINI_BAR_H)
			frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(frame)
			_stage_bar_frames[stage] = frame
			var fill := ColorRect.new()
			fill.color = Colors.for_stage(stage)
			fill.position = Vector2(x, MINI_BAR_Y)
			fill.size = Vector2(0.0, MINI_BAR_H)
			fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(fill)
			_stage_bar_fills[stage] = fill
			var letter := Label.new()
			letter.text = STAGE_LETTERS.get(stage, "?")
			letter.theme_type_variation = "xs"
			letter.add_theme_color_override("font_color", Colors.INK_SOFT)
			letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			letter.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			letter.position = Vector2(x - 2.0, MINI_LABEL_Y)
			letter.size = Vector2(MINI_BAR_W + 4.0, 10.0)
			letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(letter)

	func set_stage_progress(stage_progresses: Dictionary) -> void:
		for stage in Project.STAGES:
			var fill: ColorRect = _stage_bar_fills.get(stage)
			if fill == null or not is_instance_valid(fill):
				continue
			var p: float = clampf(float(stage_progresses.get(stage, 0.0)), 0.0, 1.0)
			var target_w: float = MINI_BAR_W * p
			# Kill the previous tween via meta to avoid accumulation; Godot tweens on
			# the same property would continue smoothly but can stack up.
			if fill.has_meta("active_tween"):
				var prev: Variant = fill.get_meta("active_tween")
				if prev != null and prev is Tween and (prev as Tween).is_valid():
					(prev as Tween).kill()
			var tw: Tween = create_tween()
			fill.set_meta("active_tween", tw)
			tw.tween_property(fill, "size:x", target_w, Spacing.MOTION_FAST)

	# Pulse-line label below mini-bars: plain-language project status updated every ~3 ticks.
	# Shows the player "project breathing" directly on the poster.
	func _build_pulse_line() -> void:
		_pulse_line_label = Label.new()
		_pulse_line_label.theme_type_variation = "xs"
		_pulse_line_label.add_theme_color_override("font_color", Colors.INK_SOFT)
		_pulse_line_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_pulse_line_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_pulse_line_label.text = ""
		_pulse_line_label.position = Vector2(4.0, PULSE_LINE_Y)
		_pulse_line_label.size = Vector2(StudioRoom.POSTER_W - 8.0, 12.0)
		_pulse_line_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pulse_line_label.clip_text = true
		add_child(_pulse_line_label)

	# Hot-stage highlight: draws a border around the mini-bar for the stage contributing
	# the most quality_per_tick. queue_redraw() so the border renders in _draw over ColorRects.
	func set_hot_stage(stage: String) -> void:
		if stage == _hot_stage:
			return
		_hot_stage = stage
		queue_redraw()

	# Updates pulse-line text with colour; cross-fades so the change doesn't flash.
	func set_pulse_line(text: String, color: Color) -> void:
		if _pulse_line_label == null or not is_instance_valid(_pulse_line_label):
			return
		_pulse_line_label.add_theme_color_override("font_color", color)
		# Fade-out → text swap → fade-in.
		var tw: Tween = create_tween()
		tw.tween_property(_pulse_line_label, "modulate:a", 0.0, 0.15)
		tw.tween_callback(func():
			if is_instance_valid(_pulse_line_label):
				_pulse_line_label.text = text)
		tw.tween_property(_pulse_line_label, "modulate:a", 1.0, 0.15)

	func _draw() -> void:
		# Sticker shadow.
		var shadow_rect := Rect2(Vector2(3, 3), size)
		draw_rect(shadow_rect, Color(0, 0, 0, 0.5), true)
		var bg_rect := Rect2(Vector2.ZERO, size)
		draw_rect(bg_rect, Colors.PAPER_2, true)
		# Ink-border 1.5px.
		draw_rect(bg_rect, Colors.INK, false, 1.5)
		var strip_rect := Rect2(Vector2(0, size.y - 4.0), Vector2(size.x, 4.0))
		draw_rect(strip_rect, _stage_strip_color, true)
		if _hot_stage != "":
			var frame: ColorRect = _stage_bar_frames.get(_hot_stage)
			if frame != null and is_instance_valid(frame):
				var hot_rect := Rect2(frame.position - Vector2(2, 2), frame.size + Vector2(4, 4))
				draw_rect(hot_rect, Colors.LIME_2, false, 2.0)

	func refresh_from_state() -> void:
		if not GameState.has_active_project():
			return
		var project: Project = GameState.current_project
		_title_label.text = _truncate(project.title, 16)
		var genre_name: String = ContentLoader.get_genre(project.genre_id).get("name", project.genre_id)
		var console_name: String = ContentLoader.get_console(project.console_id).get("name", project.console_id)
		# Genre stays a full word; the tail ellipsizes via overrun trimming.
		# Manual truncation + clip_text on a centred label clipped BOTH edges
		# when the text overflowed — the player saw "кшн · Лесопилка".
		_subtitle_label.text = "%s · %s" % [genre_name, console_name]
		refresh_stage_strip()
		var fresh_progresses: Dictionary = {}
		for stage in Project.STAGES:
			fresh_progresses[stage] = float(project.progress.get(stage, 0.0))
		set_stage_progress(fresh_progresses)
		_hot_stage = ""
		if _pulse_line_label != null and is_instance_valid(_pulse_line_label):
			_pulse_line_label.text = ""
		queue_redraw()

	func refresh_stage_strip() -> void:
		if not GameState.has_active_project():
			return
		var project: Project = GameState.current_project
		var stage: String = project.dominant_stage()
		var new_color: Color = Colors.for_stage(stage)
		if new_color != _stage_strip_color:
			_stage_strip_color = new_color
			queue_redraw()

	static func _truncate(s: String, max_len: int) -> String:
		if s.length() <= max_len:
			return s
		return s.substr(0, max_len - 1) + "…"


# --- Helper class: Circle drawer (inner) ---

class _CircleDraw extends Control:
	var diameter: int = 28
	var color: Color = Colors.MUSTARD
	# Outline colour reflects tick quality: LIME = hot, INK = warm, MAGENTA_2 = cold.
	# Default INK + 2 px preserves existing usage in badges, life-event markers, poster.
	var outline_color: Color = Colors.INK
	var outline_width: float = 2.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r: float = float(diameter) / 2.0
		var center: Vector2 = Vector2(r, r)
		draw_circle(center + Vector2(3, 3), r, Color(0, 0, 0, 0.55))
		draw_circle(center, r, color)
		draw_arc(center, r - outline_width * 0.5, 0, TAU, 32, outline_color, outline_width, true)


# Speech bubble panel: light bg Color(1,1,1,0.92), 1 px INK border, 15 px dark text,
# 12 px padding. Width set by caller (up to 240 px), text wraps inside.
class _SpeechBubblePanel extends Control:
	var bubble_text: String = ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y - 10.0  # 10 px reserved for tail triangle
		var sh_rect := Rect2(Vector2(2, 2), Vector2(w, h))
		draw_rect(sh_rect, Color(0, 0, 0, 0.18), true)
		var bg_rect := Rect2(Vector2.ZERO, Vector2(w, h))
		draw_rect(bg_rect, Color(1.0, 1.0, 1.0, 0.92), true)
		draw_rect(bg_rect, Color("#2A2A2A"), false, 1.0)
		var tail_cx: float = w * 0.5
		var tail_pts := PackedVector2Array([
			Vector2(tail_cx - 8.0, h),
			Vector2(tail_cx + 8.0, h),
			Vector2(tail_cx, h + 10.0),
		])
		draw_colored_polygon(tail_pts, Color(1.0, 1.0, 1.0, 0.92))
		draw_polyline(PackedVector2Array([tail_pts[0], tail_pts[2], tail_pts[1]]), Color("#2A2A2A"), 1.0)
		if bubble_text == "":
			return
		var font: Font = get_theme_default_font()
		var font_size: int = 15
		var padding_x: float = 12.0
		var padding_y: float = 8.0
		var max_w: float = w - padding_x * 2.0
		var words: PackedStringArray = bubble_text.split(" ")
		var lines: PackedStringArray = PackedStringArray()
		var line: String = ""
		for word in words:
			var test_line: String = (line + " " + word).strip_edges() if line != "" else word
			if font.get_string_size(test_line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_w and line != "":
				lines.append(line)
				line = word
			else:
				line = test_line
		if line != "":
			lines.append(line)
		var line_h: float = float(font_size) + 4.0
		var total_lines: int = min(lines.size(), 3)
		var text_block_h: float = float(total_lines) * line_h
		var start_y: float = padding_y + (h - padding_y * 2.0 - text_block_h) * 0.5 + float(font_size)
		for i in total_lines:
			draw_string(font, Vector2(padding_x, start_y + float(i) * line_h), lines[i], HORIZONTAL_ALIGNMENT_LEFT, max_w, font_size, Color("#2A2A2A"))
