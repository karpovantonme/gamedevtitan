class_name ContextAnimations
extends RefCounted

# Static helpers for context-specific event animations.
#
# All functions are static. Call as ContextAnimations.play_release_celebration(parent, palette).
#
# Dependencies:
#   - TweenHelpers (same package) — for common tween operations.
#   - assets/animation/confetti_particles.tscn — CPUParticles2D scene
#     (if the scene is missing, _make_confetti_instance builds one inline as fallback).
#
# Uses CPUParticles2D, not GPUParticles2D — project.godot uses the gl_compatibility
# renderer which does not support GPU particles.


const CONFETTI_SCENE_PATH := "res://assets/animation/confetti_particles.tscn"


# ─────────────────────────────────────────────────────────────────────
# Game release — confetti + pulse
# ─────────────────────────────────────────────────────────────────────

# Spawns confetti at the center of parent (CanvasLayer / Control).
# palette — accent color (e.g. genre color) blended with gold for variety.
# Non-blocking — particles queue_free themselves after their lifetime.
static func play_release_celebration(parent: CanvasItem, palette: Color = Color.GOLD) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var instance := _make_confetti_instance(palette)
	if instance == null:
		push_warning("[ContextAnimations] confetti instance is null — skipped")
		return
	# Position at center of parent.
	if parent is Control:
		var ctrl: Control = parent
		instance.position = ctrl.size * 0.5
	else:
		var viewport: Viewport = parent.get_viewport()
		if viewport != null:
			instance.position = viewport.get_visible_rect().size * 0.5
	parent.add_child(instance)
	# CPUParticles2D emitting defaults to false in tscn — restart for one-shot replay.
	if instance is CPUParticles2D:
		var p: CPUParticles2D = instance
		p.emitting = false
		p.restart()
		p.emitting = true
	# Auto-cleanup at 1.8 s (slightly longer than lifetime = 1.5 s).
	var tree: SceneTree = parent.get_tree()
	if tree != null:
		var tmr: SceneTreeTimer = tree.create_timer(1.8)
		tmr.timeout.connect(func() -> void:
			if is_instance_valid(instance):
				instance.queue_free())


# Builds a CPUParticles2D one-shot prefab. Loads from scene file if available,
# otherwise falls back to inline construction (safe for headless mode).
static func _make_confetti_instance(palette: Color) -> Node2D:
	var scene: PackedScene = null
	if ResourceLoader.exists(CONFETTI_SCENE_PATH):
		scene = load(CONFETTI_SCENE_PATH)
	if scene != null:
		var inst := scene.instantiate()
		if inst is CPUParticles2D:
			(inst as CPUParticles2D).color = _blend_with_gold(palette)
		return inst
	# Inline fallback.
	var p := CPUParticles2D.new()
	_configure_confetti_particles(p, palette)
	return p


# Shared particle configuration — used by both the scene loader and the fallback.
static func _configure_confetti_particles(p: CPUParticles2D, palette: Color) -> void:
	p.amount = 80
	p.lifetime = 1.5
	p.one_shot = true
	p.explosiveness = 0.6
	p.randomness = 0.5
	p.direction = Vector2(0.0, -1.0)
	p.spread = 60.0
	p.gravity = Vector2(0.0, 600.0)
	p.initial_velocity_min = 300.0
	p.initial_velocity_max = 500.0
	p.angular_velocity_min = -180.0
	p.angular_velocity_max = 180.0
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.0
	p.color = _blend_with_gold(palette)
	# Fade-out via color_ramp.
	var grad := Gradient.new()
	grad.add_point(0.0, Color(p.color.r, p.color.g, p.color.b, 1.0))
	grad.add_point(0.7, Color(p.color.r, p.color.g, p.color.b, 0.8))
	grad.add_point(1.0, Color(p.color.r, p.color.g, p.color.b, 0.0))
	p.color_ramp = grad


# Blend accent color 50/50 with gold for the confetti palette.
static func _blend_with_gold(accent: Color) -> Color:
	var gold := Color("#E5A93B")  # MUSTARD from Colors
	return gold.lerp(accent, 0.5)


# ─────────────────────────────────────────────────────────────────────
# Employee hire — bounce landing
# ─────────────────────────────────────────────────────────────────────

# employee_node — the avatar Control. Flies in from the upper right with bounce landing.
# Call before placing the avatar (saves target_pos, then animates to it).
static func play_hire_landing(employee_node: Control) -> Tween:
	if employee_node == null or not employee_node.is_inside_tree():
		return null
	var target_pos: Vector2 = employee_node.position
	return TweenHelpers.bounce_landing(employee_node, target_pos)


# ─────────────────────────────────────────────────────────────────────
# Burnout — desaturate + shake
# ─────────────────────────────────────────────────────────────────────

# Desaturates the employee node over 2 s + brief shake at the start.
# Emulates desaturation via modulate lerp toward grey (0.6, 0.6, 0.65, 1.0).
# Returns tween — caller can chain .finished.connect.
static func play_burnout_desaturate(employee_node: Control) -> Tween:
	if employee_node == null or not employee_node.is_inside_tree():
		return null
	TweenHelpers.shake_position(employee_node, 2.0, 0.5)
	var tw: Tween = employee_node.create_tween()
	tw.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(employee_node, "modulate", Color(0.6, 0.6, 0.65, 1.0), 2.0)
	return tw


# Restores color — e.g. on employee_returned signal.
static func play_burnout_recover(employee_node: Control) -> Tween:
	if employee_node == null or not employee_node.is_inside_tree():
		return null
	var tw: Tween = employee_node.create_tween()
	tw.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(employee_node, "modulate", Color.WHITE, 1.0)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Competitor release — slide-in notification
# ─────────────────────────────────────────────────────────────────────

# Spawns a competitor card in the upper-right corner of parent (CanvasLayer).
# Slides in, stays for 5 s, then slides out and frees itself.
# notification_data: Dictionary with {title, rating, console_id} (or similar).
static func play_competitor_slide(parent: CanvasItem, notification_data: Dictionary) -> Control:
	if parent == null or not parent.is_inside_tree():
		return null
	var card := _make_competitor_card(notification_data)
	parent.add_child(card)
	# Position: upper-right corner with 24 px margin.
	var viewport_rect: Rect2 = parent.get_viewport().get_visible_rect()
	card.position = Vector2(viewport_rect.size.x - card.size.x - 24.0, 80.0)
	TweenHelpers.slide_in_from_right(card, 0.6)
	# Slide out after 5 s.
	var tree: SceneTree = parent.get_tree()
	if tree != null:
		var tmr: SceneTreeTimer = tree.create_timer(5.0)
		tmr.timeout.connect(func() -> void:
			if is_instance_valid(card):
				var tw: Tween = TweenHelpers.slide_out_to_right(card, 0.4)
				if tw != null:
					tw.finished.connect(func() -> void:
						if is_instance_valid(card):
							card.queue_free()))
	return card


# Placeholder competitor card — paper bg + ink text to fit the design system.
# Replace with a proper scene when the final art is ready.
static func _make_competitor_card(data: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.size = Vector2(280, 96)
	card.custom_minimum_size = card.size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#FFF5E1")   # PAPER_2
	sb.border_color = Color("#1B1410")  # INK
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	card.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	card.add_child(vb)
	var title := Label.new()
	title.text = "Релиз: %s" % str(data.get("title", "?"))
	title.add_theme_color_override("font_color", Color("#1B1410"))
	vb.add_child(title)
	var rating := Label.new()
	rating.text = "Оценка: %d/100" % int(data.get("rating", 0))
	rating.add_theme_color_override("font_color", Color("#4A3F33"))  # INK_SOFT
	vb.add_child(rating)
	return card


# ─────────────────────────────────────────────────────────────────────
# Crisis — looping red pulse
# ─────────────────────────────────────────────────────────────────────

# Starts a crisis pulse loop on each CanvasItem in targets (chips, labels).
# Returns an Array of Tweens — caller stores them to call stop_crisis_pulse later.
static func play_crisis_pulse(targets: Array) -> Array:
	var tweens: Array = []
	for t in targets:
		if t is CanvasItem:
			var tw: Tween = TweenHelpers.crisis_pulse_loop(t)
			if tw != null:
				tweens.append(tw)
	return tweens


# Kills all pulse tweens — call when the crisis ends.
static func stop_crisis_pulse(tweens: Array) -> void:
	for tw in tweens:
		if tw is Tween and tw.is_valid():
			tw.kill()
