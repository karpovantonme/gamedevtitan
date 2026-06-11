class_name SceneEffects
extends RefCounted

# Visible scene behaviours that live on top of the registry: work ticks, stage
# badges + halos, life-event markers, idle/release speech bubbles, the right-
# corner cat, the coffee corner with its CPU steam, and the morale droplet.
#
# Everything here is a draw-callable on a registry object — the scene root
# (StudioScene) creates the records and feeds anim state through obj.anim.
# Two registry conventions matter:
#   * Effect objects sit in band EFFECTS so they paint above every person and
#     desk in the deterministic order.
#   * A person's screen anchor comes from obj.anchors["head"] (filled by
#     ScenePeople.draw_person on the previous frame); falling back to iso_point
#     keeps the very first frame from misaligning before head geometry exists.

const HiringDropZoneScript := preload("res://scripts/ui/hiring/hiring_drop_zone.gd")

# Work-tick visuals (zarya values match the legacy room: rise 60px in 1.4s,
# 12 simultaneous ticks max so a busy team never carpets the floor).
const TICK_LIFETIME: float = 1.4
const TICK_RISE: float = 60.0
const TICK_MAX_ALIVE: int = 12

# Speech bubbles: panel size, idle cadence (with a warm-start so the room
# speaks within seconds of mount), and a single-bubble policy from the legacy.
const BUBBLE_WIDTH: float = 240.0
const BUBBLE_HEIGHT: float = 80.0
const IDLE_CHATTER_MIN_SEC: float = 25.0
const IDLE_CHATTER_MAX_SEC: float = 40.0
const IDLE_CHATTER_WARM_MIN_SEC: float = 5.0
const IDLE_CHATTER_WARM_MAX_SEC: float = 12.0
const BUBBLE_LIFETIME_MIN: float = 3.5
const BUBBLE_LIFETIME_MAX: float = 4.5
const TASK_BUBBLE_CHANCE: float = 0.30

# Stage badge + focus halo (legacy 16px badge + 28px halo with a 2s pulse).
const BADGE_DIAMETER: float = 16.0
const HALO_DIAMETER: float = 28.0
const HALO_PERIOD: float = 2.0

# Cat ambient look constants — casual rhythm outside the finale, ominous beat
# while LAYER_0_BLEEDING (GameState.finale_layer == 1) is active.
const CAT_LOOK_CASUAL_MIN_INTERVAL: float = 180.0
const CAT_LOOK_CASUAL_MAX_INTERVAL: float = 360.0
const CAT_LOOK_CASUAL_HOLD: float = 1.2
const CAT_LOOK_FINALE_MIN_INTERVAL: float = 30.0
const CAT_LOOK_FINALE_MAX_INTERVAL: float = 60.0
const CAT_LOOK_FINALE_HOLD: float = 3.0
const CAT_LOOK_ANGLE: float = -0.4


# --- Work ticks -----------------------------------------------------------

# Burst-style spawn (legacy room: 2-3 glyphs above one weighted person,
# staggered ~150 ms apart). The scene root passes us a stagger callback that
# adds each glyph record into the registry — we just decide who and how many.
static func spawn_work_tick_burst(scene_root: Node, registry: RoomRegistry,
		project, team: Array, ambient_rng: RandomNumberGenerator) -> void:
	if team.is_empty() or project == null:
		return
	# Cap concurrent glyphs so a flurry of progress doesn't carpet the room.
	var alive: int = 0
	for obj in registry.all_objects():
		if obj.type == "tick":
			alive += 1
	if alive >= TICK_MAX_ALIVE:
		return
	var burst: int = 2 if team.size() <= 3 else 3
	var dominant: String = String(project.dominant_stage())
	var avg_skill_dom: float = 0.0
	for emp in team:
		avg_skill_dom += float(emp.skill_for(dominant))
	if team.size() > 0:
		avg_skill_dom /= float(team.size())
	# Render order picks the person who is "most likely doing this stage"
	# weighted-randomly — bursts read as the team, not a single avatar.
	for i in burst:
		var emp = _pick_weighted_employee(team, dominant, ambient_rng)
		if emp == null or not emp.is_available():
			continue
		var stage: String = dominant if i == 0 else _random_stage(ambient_rng)
		var quality_label: String = _tick_quality_label(
			float(emp.skill_for(dominant)), avg_skill_dom)
		var delay: float = float(i) * 0.15
		var emp_id: String = emp.id
		# Stagger each tick by 150 ms via a SceneTreeTimer — never await, so an
		# era cross-fade in flight cannot leave a coroutine pointing at the
		# freed old registry.
		var t: SceneTreeTimer = scene_root.get_tree().create_timer(delay)
		t.timeout.connect(func() -> void:
			if not is_instance_valid(scene_root):
				return
			SceneEffects.add_work_tick(registry, emp_id, stage, quality_label, ambient_rng))


static func add_work_tick(registry: RoomRegistry, emp_id: String, stage: String,
		quality_label: String, rng: RandomNumberGenerator) -> void:
	var person: RoomRegistry.RoomObject = null
	for obj in registry.all_objects():
		if obj.type == "person" and obj.employee_id == emp_id:
			person = obj
			break
	if person == null:
		return
	var tick := RoomRegistry.RoomObject.new()
	tick.type = "tick"
	# Unique slot per spawn — ms-resolution is fine, ticks live 1.4s.
	tick.slot = "%s-%d-%d" % [emp_id, Time.get_ticks_msec(), rng.randi() % 9999]
	tick.band = RoomRegistry.Band.EFFECTS
	tick.tile = person.tile
	tick.draw = SceneEffects.draw_work_tick
	# ±16px X / 0..-10px Y jitter so a burst doesn't pile on one column.
	tick.anim = {
		"age": 0.0,
		"emp": emp_id,
		"stage": stage,
		"quality": quality_label,
		"jitter": Vector2(rng.randf_range(-16.0, 16.0), rng.randf_range(-10.0, 0.0)),
	}
	registry.add(tick)


# Hot/warm/cold reading drives the ring colour (LIME_2 / INK / MAGENTA_2).
static func _tick_quality_label(emp_skill: float, avg_skill: float) -> String:
	if avg_skill <= 0.01:
		return "warm"
	var ratio: float = emp_skill / avg_skill
	if ratio >= 1.20:
		return "hot"
	if ratio <= 0.80:
		return "cold"
	return "warm"


static func _pick_weighted_employee(team: Array, stage: String,
		rng: RandomNumberGenerator):
	var total: float = 0.0
	var weights: Array[float] = []
	for emp in team:
		var w: float = maxf(0.25, float(emp.skill_for(stage)))
		weights.append(w)
		total += w
	if total <= 0.0:
		return team[rng.randi() % team.size()]
	var r: float = rng.randf() * total
	var acc: float = 0.0
	for i in weights.size():
		acc += weights[i]
		if r <= acc:
			return team[i]
	return team[team.size() - 1]


static func _random_stage(rng: RandomNumberGenerator) -> String:
	var stages: Array = ["design", "code", "art", "sound"]
	return String(stages[rng.randi() % stages.size()])


# Tick draw: a coloured disc, ring tinted by the quality label, fades in fast
# and rises while it ages out (legacy lifetime 1.4s).
static func draw_work_tick(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var age: float = float(obj.anim.get("age", 0.0))
	if age >= TICK_LIFETIME:
		return
	var person_head: Vector2 = _person_head_anchor(r, obj)
	# Pop-in 0.18s, hold, then fade across the remaining lifetime.
	var alpha: float = clampf(age / 0.18, 0.0, 1.0)
	var fade_start: float = TICK_LIFETIME * 0.30
	if age > fade_start:
		alpha = clampf((TICK_LIFETIME - age) / (TICK_LIFETIME - fade_start), 0.0, 1.0)
	var rise: float = TICK_RISE * (age / TICK_LIFETIME)
	var jitter: Vector2 = obj.anim.get("jitter", Vector2.ZERO)
	var center: Vector2 = person_head + Vector2(jitter.x, -r.s(8.0) - r.s(rise)) + Vector2(0, jitter.y)
	var stage: String = String(obj.anim.get("stage", "design"))
	var quality: String = String(obj.anim.get("quality", "warm"))
	var fill: Color = _tick_color(stage)
	fill.a = alpha
	var diameter: float = r.s(13.0)
	if quality == "hot":
		diameter = r.s(17.0)
	elif quality == "cold":
		diameter = r.s(12.0)
	# Drop shadow first so the disc reads against the wall.
	r.draw_circle(center + Vector2(2, 2), diameter, Color(0, 0, 0, 0.35 * alpha))
	r.draw_circle(center, diameter, fill)
	var ring: Color = _tick_outline_color(quality)
	ring.a = alpha
	r.draw_arc(center, diameter - r.s(1.0), 0, TAU, 28, ring, r.s(2.0), true)
	# Stage glyph (Д/К/А/З/!/~/?). Drawn in PAPER_2 so it pops against the disc.
	var glyph_color: Color = Colors.PAPER_2
	glyph_color.a = alpha
	var font: Font = ThemeDB.fallback_font
	if font != null:
		var glyph: String = _tick_glyph(stage)
		var font_size: int = int(maxf(8.0, r.s(11.0)))
		var sz: Vector2 = font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		r.draw_string(font, center + Vector2(-sz.x * 0.5, font_size * 0.36),
			glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, glyph_color)


static func _tick_color(stage: String) -> Color:
	match stage:
		"design", "code", "art", "sound":
			return Colors.for_stage(stage)
		"bug":
			return Colors.MAGENTA
		"debug":
			return Colors.MUSTARD
		_:
			return Colors.MUSTARD


static func _tick_outline_color(quality_label: String) -> Color:
	match quality_label:
		"hot":  return Colors.LIME_2
		"cold": return Colors.MAGENTA_2
		_:      return Colors.INK


static func _tick_glyph(stage: String) -> String:
	match stage:
		"design": return "Д"
		"code":   return "К"
		"art":    return "А"
		"sound":  return "З"
		"bug":    return "!"
		"debug":  return "~"
		"research": return "?"
		_:        return "·"


# --- Stage badge + focus halo --------------------------------------------

# One badge object per person while a project is active. The halo pulses
# behind the badge — same draw callable handles both, so we keep one record
# per person rather than two parallel sets.
static func ensure_stage_badges(registry: RoomRegistry) -> void:
	for obj in registry.all_objects().duplicate():
		if obj.type != "person":
			continue
		var emp_id: String = obj.employee_id
		if emp_id == "":
			continue
		var slot: String = "badge-%s" % emp_id
		if registry.get_object("stage_badge", slot) != null:
			continue
		var badge := RoomRegistry.RoomObject.new()
		badge.type = "stage_badge"
		badge.slot = slot
		badge.band = RoomRegistry.Band.EFFECTS
		badge.tile = obj.tile
		badge.draw = SceneEffects.draw_stage_badge
		badge.anim = {"emp": emp_id, "hidden": false}
		registry.add(badge)


static func clear_stage_badges(registry: RoomRegistry) -> void:
	for obj in registry.all_objects().duplicate():
		if obj.type == "stage_badge":
			registry.remove(obj.type, obj.slot)


static func set_badge_hidden(registry: RoomRegistry, emp_id: String, hidden: bool) -> void:
	var badge := registry.get_object("stage_badge", "badge-%s" % emp_id)
	if badge != null:
		badge.anim["hidden"] = hidden


static func draw_stage_badge(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	if bool(obj.anim.get("hidden", false)):
		return
	if not GameState.has_active_project():
		return
	var project = GameState.current_project
	if project == null:
		return
	var emp_id: String = String(obj.anim.get("emp", ""))
	if emp_id == "":
		return
	# Anchor to the head rect filled by ScenePeople on the previous frame.
	var person: RoomRegistry.RoomObject = null
	for o in r.registry.all_objects():
		if o.type == "person" and o.employee_id == emp_id:
			person = o
			break
	if person == null:
		return
	var center: Vector2 = _person_head_anchor(r, person) + Vector2(0, -r.s(20.0))
	# Halo: alpha pulse 0.32 → 0.55 over a 2-second period, phase by emp hash
	# (no randf here — etalon-diff stays reproducible).
	var phase: float = float(abs(hash(emp_id)) % 628) / 100.0
	var t: float = 0.5 + 0.5 * sin(r.ambient_time * TAU / HALO_PERIOD + phase)
	var halo_alpha: float = lerpf(0.32, 0.55, t)
	var stage: String = String(project.dominant_stage())
	var stage_color: Color = Colors.for_stage(stage)
	var halo: Color = stage_color
	halo.a = halo_alpha
	r.draw_circle(center, r.s(HALO_DIAMETER * 0.5), halo)
	# Badge body + ring.
	r.draw_circle(center, r.s(BADGE_DIAMETER * 0.5), stage_color)
	r.draw_arc(center, r.s(BADGE_DIAMETER * 0.5) - r.s(1.0), 0, TAU, 24, Colors.INK, r.s(1.5), true)
	# Stage glyph in PAPER_2.
	var font: Font = ThemeDB.fallback_font
	if font != null:
		var glyph: String = _tick_glyph(stage)
		var font_size: int = int(maxf(8.0, r.s(10.0)))
		var sz: Vector2 = font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		r.draw_string(font, center + Vector2(-sz.x * 0.5, font_size * 0.36),
			glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, Colors.PAPER_2)


# --- Life-event "!" marker -----------------------------------------------

# Adds a permanent "!" above the employee until the event resolves. The badge
# below it is hidden through set_badge_hidden so they never overlap visually.
static func add_life_event_marker(registry: RoomRegistry, emp_id: String) -> void:
	var slot: String = "life-%s" % emp_id
	if registry.get_object("life_event", slot) != null:
		return
	var marker := RoomRegistry.RoomObject.new()
	marker.type = "life_event"
	marker.slot = slot
	marker.band = RoomRegistry.Band.EFFECTS
	# tile is the person's tile — refreshed at draw time from the anchors.
	marker.draw = SceneEffects.draw_life_event_marker
	marker.anim = {"emp": emp_id, "age": 0.0}
	registry.add(marker)


static func remove_life_event_marker(registry: RoomRegistry, emp_id: String) -> void:
	registry.remove("life_event", "life-%s" % emp_id)


static func draw_life_event_marker(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var emp_id: String = String(obj.anim.get("emp", ""))
	if emp_id == "":
		return
	var person: RoomRegistry.RoomObject = null
	for o in r.registry.all_objects():
		if o.type == "person" and o.employee_id == emp_id:
			person = o
			break
	if person == null:
		return
	# A small pop-in over the first 0.3s, then steady — markers stay until the
	# event resolves, so we don't fade them out on a timer.
	var age: float = float(obj.anim.get("age", 0.0))
	var alpha: float = clampf(age / 0.3, 0.0, 1.0)
	var center: Vector2 = _person_head_anchor(r, person) + Vector2(0, -r.s(20.0))
	var radius: float = r.s(11.0)
	var fill: Color = Colors.MAGENTA
	fill.a = alpha
	r.draw_circle(center + Vector2(2, 2), radius, Color(0, 0, 0, 0.35 * alpha))
	r.draw_circle(center, radius, fill)
	r.draw_arc(center, radius - r.s(1.0), 0, TAU, 24, Colors.INK, r.s(1.5), true)
	var font: Font = ThemeDB.fallback_font
	if font != null:
		var font_size: int = int(maxf(9.0, r.s(13.0)))
		var sz: Vector2 = font.get_string_size("!", HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		var c: Color = Colors.PAPER_2
		c.a = alpha
		r.draw_string(font, center + Vector2(-sz.x * 0.5, font_size * 0.36),
			"!", HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, c)


# --- Mood droplet (legacy _MoodGlyph TIRED simplified) -------------------

# A small blue droplet above the head when morale slips under 25. Mounted by
# the scene root on demand and removed when morale recovers — keeps the
# registry tidy instead of toggling alpha every frame.
static func set_mood_droplet(registry: RoomRegistry, emp_id: String, visible: bool) -> void:
	var slot: String = "mood-%s" % emp_id
	if not visible:
		registry.remove("mood_droplet", slot)
		return
	if registry.get_object("mood_droplet", slot) != null:
		return
	var glyph := RoomRegistry.RoomObject.new()
	glyph.type = "mood_droplet"
	glyph.slot = slot
	glyph.band = RoomRegistry.Band.EFFECTS
	glyph.draw = SceneEffects.draw_mood_droplet
	glyph.anim = {"emp": emp_id}
	registry.add(glyph)


static func draw_mood_droplet(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var emp_id: String = String(obj.anim.get("emp", ""))
	var person: RoomRegistry.RoomObject = null
	for o in r.registry.all_objects():
		if o.type == "person" and o.employee_id == emp_id:
			person = o
			break
	if person == null:
		return
	# Anchor: slightly to the right of the head so it doesn't fight the badge.
	var center: Vector2 = _person_head_anchor(r, person) + Vector2(r.s(14.0), -r.s(8.0))
	var w: float = r.s(9.0)
	var h: float = r.s(13.0)
	var droplet := PackedVector2Array()
	for i in 16:
		var t: float = float(i) / 16.0 * PI
		droplet.append(center + Vector2(cos(PI - t) * w * 0.5, sin(PI - t) * h * 0.5 + h * 0.10))
	droplet.append(center + Vector2(0, -h * 0.5))
	var col: Color = Colors.BLUE
	col.a = 0.85
	r.draw_colored_polygon(droplet, col)


# --- Coffee corner + steam (hosted CPUParticles2D) -----------------------

# The coffee corner becomes a registry record once the team grows past three:
# a draw-callable paints the counter and cup, and a hosted CPUParticles2D
# (gl_compatibility — GPU particles aren't available in compat mode) is the
# only "real" Control we attach. Visibility is gated on team size so the
# garage stays a garage.
const COFFEE_TILE: Vector2 = Vector2(0.0, 5.6)


static func mount_coffee_corner(registry: RoomRegistry, scene_root: Node) -> CPUParticles2D:
	# Drawn floor object: counter + machine + cup, painted in the registry pass.
	if registry.get_object("coffee_corner", "main") == null:
		var corner := RoomRegistry.RoomObject.new()
		corner.type = "coffee_corner"
		corner.slot = "main"
		corner.band = RoomRegistry.Band.FLOOR_OBJECTS
		corner.tile = COFFEE_TILE
		corner.layer = 0
		corner.draw = SceneEffects.draw_coffee_corner
		corner.shadow = {"kind": "ellipse", "color": Color(0, 0, 0, 0.22), "w": 64.0, "h": 18.0}
		registry.add(corner)
	# Hosted particles: gated on team size + parented to the scene root so it
	# moves with the renderer. The scene root re-hosts on era cross-fade.
	var steam: CPUParticles2D = scene_root.get_node_or_null("CoffeeSteam") as CPUParticles2D
	if steam == null:
		steam = CPUParticles2D.new()
		steam.name = "CoffeeSteam"
		steam.amount = 8
		steam.lifetime = 1.6
		steam.preprocess = 1.0
		steam.emitting = true
		steam.one_shot = false
		steam.explosiveness = 0.0
		steam.randomness = 0.4
		steam.direction = Vector2(0.0, -1.0)
		steam.spread = 18.0
		steam.gravity = Vector2.ZERO
		steam.initial_velocity_min = 8.0
		steam.initial_velocity_max = 14.0
		steam.scale_amount_min = 1.0
		steam.scale_amount_max = 1.6
		steam.color = Color(1.0, 1.0, 1.0, 0.55)
		steam.angular_velocity_min = -10.0
		steam.angular_velocity_max = 10.0
		var grad := Gradient.new()
		grad.add_point(0.0, Color(1.0, 1.0, 1.0, 0.0))
		grad.add_point(0.25, Color(1.0, 1.0, 1.0, 0.55))
		grad.add_point(1.0, Color(1.0, 1.0, 1.0, 0.0))
		steam.color_ramp = grad
		# Soft radial dot — a placeholder texture would render as the engine's
		# debug checker. Radial gradient reads as a wisp at particle scale.
		var grad_tex := GradientTexture2D.new()
		grad_tex.width = 8
		grad_tex.height = 8
		grad_tex.fill = GradientTexture2D.FILL_RADIAL
		grad_tex.fill_from = Vector2(0.5, 0.5)
		grad_tex.fill_to = Vector2(0.5, 0.0)
		var dot := Gradient.new()
		dot.add_point(0.0, Color(1, 1, 1, 1))
		dot.add_point(1.0, Color(1, 1, 1, 0))
		grad_tex.gradient = dot
		steam.texture = grad_tex
		scene_root.add_child(steam)
	if registry.get_object("coffee_steam", "main") == null:
		var steam_obj := RoomRegistry.RoomObject.new()
		steam_obj.type = "coffee_steam"
		steam_obj.slot = "main"
		steam_obj.band = RoomRegistry.Band.EFFECTS
		steam_obj.tile = COFFEE_TILE
		steam_obj.hosted = steam
		registry.add(steam_obj)
	return steam


static func draw_coffee_corner(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	if GameState.team.size() < 4:
		return
	var base: Vector2 = r.iso_point(obj.tile)
	var counter_top: Vector2 = base + Vector2(r.s(8.0), r.s(-16.0))
	var counter_w: float = r.s(56.0)
	var counter_d: float = r.s(18.0)
	# Counter top: hexagonal slab so the iso parallelogram reads cleanly.
	var top_pts := PackedVector2Array([
		counter_top + Vector2(0, -counter_d * 0.4),
		counter_top + Vector2(counter_w * 0.5, -counter_d * 0.08),
		counter_top + Vector2(counter_w * 0.5, counter_d * 0.3),
		counter_top + Vector2(0, counter_d * 0.7),
		counter_top + Vector2(-counter_w * 0.5, counter_d * 0.3),
		counter_top + Vector2(-counter_w * 0.5, -counter_d * 0.08),
	])
	r.draw_colored_polygon(top_pts, Colors.PAPER_3.darkened(0.10))
	r.draw_polyline(top_pts + PackedVector2Array([top_pts[0]]), Colors.INK, maxf(1.0, r.s(1.0)))
	# Cabinet legs + brace.
	var leg_h: float = r.s(14.0)
	var leg_left: Vector2 = counter_top + Vector2(-counter_w * 0.4, counter_d * 0.3)
	var leg_right: Vector2 = counter_top + Vector2(counter_w * 0.4, counter_d * 0.3)
	r.draw_line(leg_left, leg_left + Vector2(0, leg_h), Colors.INK_SOFT, maxf(1.0, r.s(1.5)))
	r.draw_line(leg_right, leg_right + Vector2(0, leg_h), Colors.INK_SOFT, maxf(1.0, r.s(1.5)))
	r.draw_line(leg_left + Vector2(0, leg_h), leg_right + Vector2(0, leg_h), Colors.INK_SOFT, maxf(1.0, r.s(1.5)))
	# Coffee machine.
	var machine_base: Vector2 = counter_top + Vector2(r.s(-10.0), r.s(-4.0))
	var m_w: float = r.s(16.0)
	var m_h: float = r.s(18.0)
	var body_rect := Rect2(machine_base.x - m_w * 0.5, machine_base.y - m_h, m_w, m_h * 0.7)
	r.draw_rect(body_rect, Colors.INK_SOFT.darkened(0.10), true)
	r.draw_rect(body_rect, Colors.INK, false, maxf(1.0, r.s(1.2)))
	r.draw_circle(body_rect.position + Vector2(m_w * 0.75, r.s(3.0)), maxf(1.2, r.s(1.5)), Colors.LIME_2)
	# Cup next to the machine — also the steam's anchor.
	var cup_center: Vector2 = counter_top + Vector2(r.s(14.0), r.s(-3.0))
	var cup_r: float = maxf(2.5, r.s(3.5))
	r.draw_circle(cup_center, cup_r, Colors.PAPER_2)
	r.draw_arc(cup_center, cup_r, 0, TAU, 18, Colors.INK, maxf(1.0, r.s(1.0)), true)
	r.draw_arc(cup_center + Vector2(r.s(4.0), 0), maxf(2.0, r.s(2.5)),
		-PI * 0.4, PI * 0.4, 10, Colors.INK, maxf(1.0, r.s(1.0)), true)
	# Record the cup's screen position so the scene root can move the steam node.
	obj.anchors["cup"] = Rect2(cup_center, Vector2.ZERO)


# --- Cat: right-corner ambient + ominous finale variant ------------------

# A registry record drawn at draw time from anim state. The scene root drives
# the head-rotation tween directly on obj.anim["head_rotation"] — keeping
# tweens on the scene root rather than the obj (RefCounted) avoids the
# "tween bound to a freed RefCounted" class of bug.
const CAT_TILE: Vector2 = Vector2(10.2, 5.3)


static func mount_cat(registry: RoomRegistry) -> void:
	if registry.get_object("cat", "main") != null:
		return
	var cat := RoomRegistry.RoomObject.new()
	cat.type = "cat"
	cat.slot = "main"
	cat.band = RoomRegistry.Band.FLOOR_OBJECTS
	cat.tile = CAT_TILE
	cat.layer = 0
	cat.draw = SceneEffects.draw_cat
	cat.anim = {"head_rotation": 0.0, "look_timer": 0.0,
		"next_interval": CAT_LOOK_CASUAL_MIN_INTERVAL,
		"finale_mode": false, "look_active": false}
	registry.add(cat)


static func draw_cat(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var cat_center: Vector2 = r.iso_point(obj.tile)
	var cat_color: Color = Colors.INK_SOFT.lerp(Colors.PAPER_3, 0.5)
	var cat_outline: Color = Colors.INK
	var body_w: float = r.s(16.0)
	var body_h: float = r.s(9.0)
	r._draw_ellipse(cat_center, Vector2(body_w * 0.5, body_h * 0.5), cat_color)
	# Tail: simple quadratic Bézier polyline curving right-down.
	var tail_start: Vector2 = cat_center + Vector2(r.s(6.0), r.s(2.0))
	var tail_ctrl: Vector2 = cat_center + Vector2(r.s(13.0), r.s(8.0))
	var tail_end: Vector2 = cat_center + Vector2(r.s(8.0), r.s(11.0))
	var prev: Vector2 = tail_start
	for i in range(1, 13):
		var t: float = float(i) / 12.0
		var p: Vector2 = (1.0 - t) * (1.0 - t) * tail_start + 2.0 * (1.0 - t) * t * tail_ctrl + t * t * tail_end
		r.draw_line(prev, p, cat_outline, maxf(1.0, r.s(1.2)))
		prev = p
	# Head: a small circle with ears, rotated through draw_set_transform.
	var head_radius: float = r.s(5.5)
	var head_offset: Vector2 = Vector2(-body_w * 0.55, -body_h * 0.6)
	var head_base: Vector2 = cat_center + head_offset
	var rotation: float = float(obj.anim.get("head_rotation", 0.0))
	r.draw_set_transform(head_base, rotation, Vector2.ONE)
	r.draw_circle(Vector2.ZERO, head_radius, cat_color)
	r.draw_arc(Vector2.ZERO, head_radius, 0.0, TAU, 16, cat_outline, maxf(1.0, r.s(1.0)))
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
	r.draw_colored_polygon(ear_l, cat_color)
	r.draw_polyline(PackedVector2Array([ear_l[0], ear_l[1], ear_l[2], ear_l[0]]), cat_outline, maxf(0.7, r.s(0.7)))
	r.draw_colored_polygon(ear_r, cat_color)
	r.draw_polyline(PackedVector2Array([ear_r[0], ear_r[1], ear_r[2], ear_r[0]]), cat_outline, maxf(0.7, r.s(0.7)))
	var eye_color: Color = cat_outline
	var eye_r: float = maxf(0.8, r.s(1.0))
	if absf(rotation) > 0.05:
		eye_r = maxf(1.2, r.s(1.6))
		eye_color = Colors.ORANGE
	r.draw_circle(Vector2(-head_radius * 0.35, -head_radius * 0.1), eye_r, eye_color)
	r.draw_circle(Vector2(head_radius * 0.35, -head_radius * 0.1), eye_r, eye_color)
	r.draw_set_transform(Vector2.ZERO)


# --- Speech bubble panel + helpers ---------------------------------------

# A hosted Control: the panel paints the bubble + tail itself. The scene
# root creates one at a time (legacy one-bubble policy) and binds the
# fade-in/fade-out tween to the panel node — bubbles outlive an era
# cross-fade by being parented to the scene root, not to the renderer.
class SpeechBubblePanel extends Control:
	var bubble_text: String = ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y - 10.0  # 10 px reserved for the tail triangle
		r_draw_panel(w, h)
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
		var total_lines: int = mini(lines.size(), 3)
		var text_block_h: float = float(total_lines) * line_h
		var start_y: float = padding_y + (h - padding_y * 2.0 - text_block_h) * 0.5 + float(font_size)
		for i in total_lines:
			draw_string(font, Vector2(padding_x, start_y + float(i) * line_h),
				lines[i], HORIZONTAL_ALIGNMENT_LEFT, max_w, font_size, Color("#2A2A2A"))

	func r_draw_panel(w: float, h: float) -> void:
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
		draw_polyline(PackedVector2Array([tail_pts[0], tail_pts[2], tail_pts[1]]),
			Color("#2A2A2A"), 1.0)


static func make_speech_bubble(text: String) -> Control:
	var panel := SpeechBubblePanel.new()
	panel.bubble_text = text
	panel.custom_minimum_size = Vector2(BUBBLE_WIDTH, BUBBLE_HEIGHT)
	panel.size = Vector2(BUBBLE_WIDTH, BUBBLE_HEIGHT)
	return panel


# --- Shared anchor helper -------------------------------------------------

# Look the head anchor up from the person object's last frame; fall back to
# an iso_point above the seat for the first frame before ScenePeople has
# filled obj.anchors.
static func _person_head_anchor(r: StudioSceneRenderer, person: RoomRegistry.RoomObject) -> Vector2:
	if person == null:
		return Vector2.ZERO
	var head: Rect2 = person.anchors.get("head", Rect2())
	if head.size != Vector2.ZERO:
		return head.get_center() - Vector2(0, head.size.y * 0.5)
	# Fallback: same offset ScenePeople uses for the head center.
	var base: Vector2 = r.iso_point(person.tile) - Vector2(0, r.s(float(person.anim.get("base_lift", 0.0))))
	var torso_h: float = r.s(52.0)
	var head_r: float = r.s(19.0)
	return Vector2(base.x, base.y - torso_h - head_r * 0.72)
