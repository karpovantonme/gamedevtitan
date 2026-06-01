extends Control

# Pass 24 / Agent-B — Sand mini-game for the GREEDY ending.
#
# Canonical brief: GameDev/studio/finale-stanley-parable-shaping.md §5.2 update
# 2026-05-30 + concepts-pack-3/finale-greedy.html. Post-apocalyptic finale,
# layer 3 of 3 (after static cave + auto-cinematic regression).
#
# Variant chosen (PO recommendation, draw-and-animate). Player drags a stick
# through the sand, leaving a darkened furrow. After the draw window closes,
# a tiny stick-figure runs along the furrow, animating the player's own crude
# level once and then fading. Sand variant (a) "atmospheric only" and (c)
# "full cellular physics" are intentionally NOT implemented; their entry
# points are kept as comments for future calibration.

signal minigame_finished

# ────────────────────────────────────────────────────────────────────────────
#  Variant flag.
# ────────────────────────────────────────────────────────────────────────────
# "draw_and_animate" — (b) PO default: brush + stick-figure pathwalk + fade.
# "atmospheric_draw" — (a) brush only, no figure. Not built.
# "full_sand_physics" — (c) cellular sand with gravity. Not built — overkill
# for a single ending, see Pass 24 kickoff Поток C.
const VARIANT: String = "draw_and_animate"

# ────────────────────────────────────────────────────────────────────────────
#  Phase durations (sec). Total ≈ 30 s.
# ────────────────────────────────────────────────────────────────────────────
const PHASE_INTRO_SEC: float = 2.5      # whisper line + fade-in of the sand panel
const PHASE_DRAW_SEC: float = 12.0      # player drags the stick
const PHASE_WALK_SEC: float = 6.0       # stick-figure pathwalk
const PHASE_OUTRO_SEC: float = 4.0      # sand sweeps over the drawing → black

# ────────────────────────────────────────────────────────────────────────────
#  Sand surface.
# ────────────────────────────────────────────────────────────────────────────
const SURFACE_W: int = 800
const SURFACE_H: int = 400
const BRUSH_RADIUS: int = 7
const TEXTURE_UPDATE_EVERY_N_FRAMES: int = 4

# Warm sand vs dark "wet" furrow. Picked off the finale-greedy.html palette
# (post-apocalyptic ochre + burnt umber).
const SAND_COLOR: Color = Color8(218, 178, 110, 255)
const FURROW_COLOR: Color = Color8(120, 90, 50, 255)
# Slight per-pixel noise so the surface does not look like a flat fill.
const SAND_NOISE_AMPLITUDE: int = 18

# ────────────────────────────────────────────────────────────────────────────
#  Stick figure.
# ────────────────────────────────────────────────────────────────────────────
const FIGURE_INK: Color = Color8(40, 30, 20, 230)
const FIGURE_HEAD_RADIUS: float = 6.0
const FIGURE_BODY_LEN: float = 14.0
const FIGURE_LIMB_LEN: float = 9.0

# ────────────────────────────────────────────────────────────────────────────
#  Layout (panel inside the parent Control).
# ────────────────────────────────────────────────────────────────────────────
const PANEL_MIN_MARGIN: int = 64        # min gap between panel and screen edges
const PANEL_TARGET_WIDTH: int = 880     # target panel width (will scale down
									#  if parent is narrower)
const PROMPT_FONT_SIZE: int = 16

# ────────────────────────────────────────────────────────────────────────────
#  Internal state.
# ────────────────────────────────────────────────────────────────────────────
var _image: Image
var _texture: ImageTexture
var _surface: TextureRect            # the sand panel — also mouse target
var _figure_layer: Node2D            # custom-drawn stick figure
var _prompt_label: Label             # "Нарисуй что-нибудь" / hint text
var _outro_overlay: ColorRect        # sand wash → black during outro

var _drawing: bool = false           # LMB held over the sand panel
var _last_draw_pos: Vector2 = Vector2.ZERO
var _texture_dirty_frames: int = 0
var _texture_needs_update: bool = false

var _figure_pos: Vector2 = Vector2.ZERO
var _figure_phase: float = 0.0       # for limb swing animation
var _figure_visible: bool = false
var _figure_alpha: float = 1.0

var _phase: int = 0                  # 0=intro, 1=draw, 2=walk, 3=outro, 4=done
var _phase_elapsed: float = 0.0
var _finished_emitted: bool = false


# ────────────────────────────────────────────────────────────────────────────
#  Lifecycle.
# ────────────────────────────────────────────────────────────────────────────

func _ready() -> void:
	# This Control fills its parent so we can both center the panel and catch
	# any stray clicks for prompts. Mouse handling on the inner TextureRect.
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	if VARIANT != "draw_and_animate":
		# Variants (a) and (c) are placeholders. Falling back to default.
		push_warning("[sand_minigame] variant '%s' not implemented; "
			% VARIANT + "falling back to 'draw_and_animate'.")

	_build_surface()
	_build_figure_layer()
	_build_prompt()
	_build_outro_overlay()

	_enter_intro()


func _process(delta: float) -> void:
	_phase_elapsed += delta

	match _phase:
		0:  # intro
			if _phase_elapsed >= PHASE_INTRO_SEC:
				_enter_draw()
		1:  # draw — wait out timer; player input is event-driven.
			if _phase_elapsed >= PHASE_DRAW_SEC:
				_enter_walk()
		2:  # walk — figure tween drives position, here we only advance the
			#  swing phase for limbs and trigger redraw.
			_figure_phase += delta * 12.0
			if is_instance_valid(_figure_layer):
				_figure_layer.queue_redraw()
			if _phase_elapsed >= PHASE_WALK_SEC:
				_enter_outro()
		3:  # outro
			if _phase_elapsed >= PHASE_OUTRO_SEC:
				_finish()

	# Throttled texture push: only update GPU every N frames while drawing.
	if _texture_needs_update:
		_texture_dirty_frames += 1
		if _texture_dirty_frames >= TEXTURE_UPDATE_EVERY_N_FRAMES:
			_texture.update(_image)
			_texture_dirty_frames = 0
			_texture_needs_update = false


func _gui_input(_event: InputEvent) -> void:
	# Reserved — global Control swallows nothing. Real input is on the
	# inner TextureRect via _on_surface_gui_input.
	pass


# ────────────────────────────────────────────────────────────────────────────
#  Build steps.
# ────────────────────────────────────────────────────────────────────────────

func _build_surface() -> void:
	_image = Image.create(SURFACE_W, SURFACE_H, false, Image.FORMAT_RGBA8)
	# Fill with sand color + a touch of per-pixel noise so it reads as
	# uneven sand under stark finale lighting.
	for y in range(SURFACE_H):
		for x in range(SURFACE_W):
			var n: int = (randi() % (SAND_NOISE_AMPLITUDE * 2 + 1)) - SAND_NOISE_AMPLITUDE
			var c: Color = Color8(
				clampi(int(SAND_COLOR.r8) + n, 0, 255),
				clampi(int(SAND_COLOR.g8) + n, 0, 255),
				clampi(int(SAND_COLOR.b8) + n, 0, 255),
				255
			)
			_image.set_pixel(x, y, c)
	_texture = ImageTexture.create_from_image(_image)

	_surface = TextureRect.new()
	_surface.texture = _texture
	_surface.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_surface.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_surface.mouse_filter = Control.MOUSE_FILTER_STOP
	# Centre the panel inside the parent Control. We deferred to give the
	# parent a chance to finish its own layout.
	_surface.set_anchors_preset(PRESET_CENTER)
	add_child(_surface)
	_surface.gui_input.connect(_on_surface_gui_input)
	call_deferred("_layout_surface")


func _layout_surface() -> void:
	var parent_size: Vector2 = get_parent_area_size()
	var target_w: float = float(min(PANEL_TARGET_WIDTH,
		int(parent_size.x) - PANEL_MIN_MARGIN * 2))
	target_w = max(target_w, 320.0)
	var scale: float = target_w / float(SURFACE_W)
	var target_h: float = float(SURFACE_H) * scale
	# Clamp height if the parent is very short.
	if target_h > parent_size.y - PANEL_MIN_MARGIN * 2:
		target_h = parent_size.y - PANEL_MIN_MARGIN * 2
		scale = target_h / float(SURFACE_H)
		target_w = float(SURFACE_W) * scale
	_surface.size = Vector2(target_w, target_h)
	_surface.position = (parent_size - _surface.size) * 0.5


func _build_figure_layer() -> void:
	# Custom Node2D draws head + body + limbs. Sits on top of the sand panel.
	_figure_layer = Node2D.new()
	_figure_layer.z_index = 5
	_figure_layer.modulate = Color(1, 1, 1, 0)  # start hidden
	_figure_layer.draw.connect(_on_figure_draw)
	add_child(_figure_layer)


func _build_prompt() -> void:
	_prompt_label = Label.new()
	_prompt_label.text = "Нарисуй уровень палкой на песке. Он оживёт."
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", PROMPT_FONT_SIZE)
	_prompt_label.add_theme_color_override("font_color",
		Color(0.92, 0.86, 0.70, 0.85))
	_prompt_label.add_theme_color_override("font_shadow_color",
		Color(0, 0, 0, 0.9))
	_prompt_label.add_theme_constant_override("shadow_offset_x", 1)
	_prompt_label.add_theme_constant_override("shadow_offset_y", 1)
	_prompt_label.set_anchors_preset(PRESET_TOP_WIDE)
	_prompt_label.offset_top = 20.0
	_prompt_label.offset_left = 0.0
	_prompt_label.offset_right = 0.0
	_prompt_label.modulate = Color(1, 1, 1, 0)
	add_child(_prompt_label)


func _build_outro_overlay() -> void:
	# Black wash, used to fade everything out at the very end so the next
	# finale beat (FinaleManager.complete_ending) starts from black.
	_outro_overlay = ColorRect.new()
	_outro_overlay.color = Color(0, 0, 0, 0)
	_outro_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outro_overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_outro_overlay.z_index = 10
	add_child(_outro_overlay)


# ────────────────────────────────────────────────────────────────────────────
#  Phase transitions.
# ────────────────────────────────────────────────────────────────────────────

func _enter_intro() -> void:
	_phase = 0
	_phase_elapsed = 0.0
	# Fade the prompt in over the intro window.
	var tw: Tween = create_tween()
	tw.tween_property(_prompt_label, "modulate:a", 1.0, PHASE_INTRO_SEC * 0.8)


func _enter_draw() -> void:
	_phase = 1
	_phase_elapsed = 0.0


func _enter_walk() -> void:
	_phase = 2
	_phase_elapsed = 0.0

	# Hide / dim the prompt so it does not clash with the figure animation.
	var tw: Tween = create_tween()
	tw.tween_property(_prompt_label, "modulate:a", 0.0, 0.6)

	var path: Array = _build_pixel_path()
	if path.is_empty():
		# Player drew nothing — skip walk straight to outro so the ending
		# still resolves. Variant (a) collapses here naturally.
		_enter_outro()
		return

	_figure_visible = true
	_figure_layer.modulate = Color(1, 1, 1, 1)
	_figure_pos = path[0]
	_figure_layer.queue_redraw()

	# Tween the figure position along the sorted path. We sample evenly so
	# constant-speed motion across however many pixels were drawn.
	var walk_tw: Tween = create_tween()
	var samples: int = min(path.size(), 60)  # cap for tween steps
	var step_time: float = PHASE_WALK_SEC * 0.9 / float(max(samples - 1, 1))
	var stride: int = max(int(path.size() / samples), 1)
	var prev_idx: int = 0
	for i in range(1, samples):
		var idx: int = min(i * stride, path.size() - 1)
		var target: Vector2 = path[idx]
		walk_tw.tween_method(_set_figure_position_lerp.bind(
			path[prev_idx], target), 0.0, 1.0, step_time)
		prev_idx = idx
	# Final fade-out of the figure as it "dissolves" with the sand.
	walk_tw.tween_property(self, "_figure_alpha", 0.0, 0.4)
	walk_tw.parallel().tween_property(_figure_layer,
		"modulate:a", 0.0, 0.4)


func _enter_outro() -> void:
	_phase = 3
	_phase_elapsed = 0.0

	# Sand "wash" — gentle blur of the furrow back toward sand colour. We
	# fake it by tweening the surface modulate down toward the sand tone,
	# then blacking out via _outro_overlay so the parent ending can pick up.
	if is_instance_valid(_surface):
		var tw: Tween = create_tween()
		tw.tween_property(_surface, "modulate",
			Color(0.6, 0.5, 0.35, 1.0), PHASE_OUTRO_SEC * 0.6)

	var black_tw: Tween = create_tween()
	black_tw.tween_property(_outro_overlay, "color",
		Color(0, 0, 0, 1.0), PHASE_OUTRO_SEC)


func _finish() -> void:
	if _finished_emitted:
		return
	_finished_emitted = true
	_phase = 4
	minigame_finished.emit()


# ────────────────────────────────────────────────────────────────────────────
#  Drawing handlers.
# ────────────────────────────────────────────────────────────────────────────

func _on_surface_gui_input(event: InputEvent) -> void:
	if _phase != 1:
		# Ignore input outside the draw window.
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drawing = true
				_last_draw_pos = _surface_to_image(mb.position)
				_paint_brush(_last_draw_pos)
			else:
				_drawing = false
	elif event is InputEventMouseMotion and _drawing:
		var mm: InputEventMouseMotion = event
		var cur: Vector2 = _surface_to_image(mm.position)
		# Draw a line between last and current to avoid gaps on fast drags.
		_paint_line(_last_draw_pos, cur)
		_last_draw_pos = cur


func _surface_to_image(pos: Vector2) -> Vector2:
	# The TextureRect uses EXPAND_IGNORE_SIZE + KEEP_ASPECT_CENTERED, so
	# pos is in TextureRect-local pixels. Map to the underlying Image.
	if _surface.size.x <= 0 or _surface.size.y <= 0:
		return Vector2.ZERO
	var tex_ratio: float = float(SURFACE_W) / float(SURFACE_H)
	var rect_ratio: float = _surface.size.x / _surface.size.y
	var draw_w: float = _surface.size.x
	var draw_h: float = _surface.size.y
	var off_x: float = 0.0
	var off_y: float = 0.0
	if rect_ratio > tex_ratio:
		# Pillarbox: texture vertically full, narrower horizontally.
		draw_w = _surface.size.y * tex_ratio
		off_x = (_surface.size.x - draw_w) * 0.5
	else:
		# Letterbox: texture horizontally full.
		draw_h = _surface.size.x / tex_ratio
		off_y = (_surface.size.y - draw_h) * 0.5
	var nx: float = (pos.x - off_x) / max(draw_w, 0.001)
	var ny: float = (pos.y - off_y) / max(draw_h, 0.001)
	return Vector2(nx * SURFACE_W, ny * SURFACE_H)


func _paint_brush(p: Vector2) -> void:
	var cx: int = int(round(p.x))
	var cy: int = int(round(p.y))
	for dy in range(-BRUSH_RADIUS, BRUSH_RADIUS + 1):
		for dx in range(-BRUSH_RADIUS, BRUSH_RADIUS + 1):
			if dx * dx + dy * dy > BRUSH_RADIUS * BRUSH_RADIUS:
				continue
			var x: int = cx + dx
			var y: int = cy + dy
			if x < 0 or x >= SURFACE_W or y < 0 or y >= SURFACE_H:
				continue
			# Slight darkness variance so the furrow does not look painted
			# with a single flat colour.
			var jitter: int = (randi() % 11) - 5
			var c: Color = Color8(
				clampi(int(FURROW_COLOR.r8) + jitter, 0, 255),
				clampi(int(FURROW_COLOR.g8) + jitter, 0, 255),
				clampi(int(FURROW_COLOR.b8) + jitter, 0, 255),
				255
			)
			_image.set_pixel(x, y, c)
	_texture_needs_update = true


func _paint_line(a: Vector2, b: Vector2) -> void:
	var dist: float = a.distance_to(b)
	if dist <= 1.0:
		_paint_brush(b)
		return
	var steps: int = int(dist) + 1
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		_paint_brush(a.lerp(b, t))


# ────────────────────────────────────────────────────────────────────────────
#  Pixel path extraction for the stick-figure walk.
# ────────────────────────────────────────────────────────────────────────────

func _build_pixel_path() -> Array:
	# Sample dark pixels into screen-space points sorted by X. Sampling stride
	# keeps the cost bounded — 800×400 = 320k pixels, we step in 4-pixel grid.
	var step: int = 4
	var dark_threshold_r: int = SAND_COLOR.r8 - 40
	var raw: Array = []
	for y in range(0, SURFACE_H, step):
		for x in range(0, SURFACE_W, step):
			var c: Color = _image.get_pixel(x, y)
			if int(c.r8) < dark_threshold_r:
				raw.append(_image_to_screen(Vector2(x, y)))
	if raw.is_empty():
		return raw
	raw.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	return raw


func _image_to_screen(p: Vector2) -> Vector2:
	# Inverse of _surface_to_image, returning a position in this Control's
	# coordinate space (the figure layer is a child of self).
	if _surface == null:
		return p
	var tex_ratio: float = float(SURFACE_W) / float(SURFACE_H)
	var rect_ratio: float = _surface.size.x / max(_surface.size.y, 0.001)
	var draw_w: float = _surface.size.x
	var draw_h: float = _surface.size.y
	var off_x: float = 0.0
	var off_y: float = 0.0
	if rect_ratio > tex_ratio:
		draw_w = _surface.size.y * tex_ratio
		off_x = (_surface.size.x - draw_w) * 0.5
	else:
		draw_h = _surface.size.x / tex_ratio
		off_y = (_surface.size.y - draw_h) * 0.5
	var sx: float = off_x + (p.x / SURFACE_W) * draw_w
	var sy: float = off_y + (p.y / SURFACE_H) * draw_h
	return _surface.position + Vector2(sx, sy)


# ────────────────────────────────────────────────────────────────────────────
#  Figure draw + tween setter.
# ────────────────────────────────────────────────────────────────────────────

func _set_figure_position_lerp(from: Vector2, to: Vector2, t: float) -> void:
	_figure_pos = from.lerp(to, t)
	if is_instance_valid(_figure_layer):
		_figure_layer.position = _figure_pos
		_figure_layer.queue_redraw()


func _on_figure_draw() -> void:
	if not _figure_visible:
		return
	# Stick figure drawn at origin (_figure_layer.position carries world pos).
	var head_y: float = -FIGURE_BODY_LEN - FIGURE_HEAD_RADIUS
	_figure_layer.draw_circle(Vector2(0, head_y),
		FIGURE_HEAD_RADIUS, FIGURE_INK)
	# Body.
	_figure_layer.draw_line(Vector2(0, -FIGURE_BODY_LEN),
		Vector2(0, 0), FIGURE_INK, 2.0)
	# Legs — alternate stride via sin of phase.
	var stride: float = sin(_figure_phase) * 0.6
	_figure_layer.draw_line(Vector2(0, 0),
		Vector2(FIGURE_LIMB_LEN * stride, FIGURE_LIMB_LEN),
		FIGURE_INK, 2.0)
	_figure_layer.draw_line(Vector2(0, 0),
		Vector2(-FIGURE_LIMB_LEN * stride, FIGURE_LIMB_LEN),
		FIGURE_INK, 2.0)
	# Arms — opposite phase to legs for natural gait.
	var arm_y: float = -FIGURE_BODY_LEN * 0.55
	_figure_layer.draw_line(Vector2(0, arm_y),
		Vector2(-FIGURE_LIMB_LEN * stride, arm_y + FIGURE_LIMB_LEN * 0.7),
		FIGURE_INK, 2.0)
	_figure_layer.draw_line(Vector2(0, arm_y),
		Vector2(FIGURE_LIMB_LEN * stride, arm_y + FIGURE_LIMB_LEN * 0.7),
		FIGURE_INK, 2.0)
