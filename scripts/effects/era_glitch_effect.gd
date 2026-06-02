class_name EraGlitchEffect
extends CanvasLayer

# Era-specific glitch effects overlaid on top of all UI when the player
# releases a game with bug_count > 30. Meta-mechanic — buggy games
# visually break the simulator world.
#
# API:
#   trigger(era_id, severity)        — severity 0..1, where 1 = bug_count=100
#   trigger_for_release(rg)          — derives era + severity from a ReleasedGame
#   is_active() -> bool
#
# Duration: 5-10 real-time seconds depending on severity.
# Dismiss: auto-fade or the "✕" button in the top-right corner.
#
# Effects per era:
#   era_8bit    — NES palette shift: ColorRect modulate flicker + scanline overlay
#   era_16bit   — position shake + dot-scanline overlay
#   era_cd*     — RGB split (3 offset ColorRects)
#   era_online  — OS "not responding" dialog, dismissed via "No" button
#   era_modern  — glassmorphism crack: diagonal ColorRect fragments
#   era_future* — alpha noise overlay + "SIGNAL LOST" label

# Signals for external subscribers (phase_0_ui and tests).
signal glitch_started(era_id: String, severity: float)
signal glitch_ended(era_id: String)

# Bug count thresholds.
const BUG_THRESHOLD_TRIGGER: int = 30   # below this — no glitch
const BUG_THRESHOLD_HARD: int = 50      # severity > 0.5: harder effects
const BUG_THRESHOLD_CRASH: int = 80     # severity > 0.8: crash-mode

# Duration: 5 s at low severity, 10 s at severity=1.
const DURATION_MIN: float = 5.0
const DURATION_MAX: float = 10.0

# Glitch-frame rate for the _process-driven animation.
const ANIM_FPS_NORMAL: float = 8.0
const ANIM_FPS_HARD: float = 20.0

var _active: bool = false
var _era_id: String = ""
var _severity: float = 0.0
var _overlay_root: Control       # root Control that holds all effect nodes
var _dismiss_timer: Timer        # child Timer — freed automatically with the parent
var _anim_player: AnimationPlayer
var _glitch_timer: float = 0.0   # accumulator for per-frame glitch updates
var _glitch_interval: float = 0.1


func _ready() -> void:
	# layer = 100 — above the main UI (which lives at layer 0), below debug overlays (1000+).
	layer = 100
	# Root Control that parent all effect children.
	_overlay_root = Control.new()
	_overlay_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.visible = false
	add_child(_overlay_root)
	# Child Timer: freed automatically with the parent, unlike SceneTreeTimer
	# which would fire its callback even after queue_free.
	_dismiss_timer = Timer.new()
	_dismiss_timer.one_shot = true
	_dismiss_timer.autostart = false
	_dismiss_timer.timeout.connect(_on_auto_dismiss)
	add_child(_dismiss_timer)
	set_process(false)


func _process(delta: float) -> void:
	if not _active:
		return
	_glitch_timer += delta
	if _glitch_timer >= _glitch_interval:
		_glitch_timer = 0.0
		_on_glitch_frame()


# --- Public API ---

func is_active() -> bool:
	return _active


# Derive bug_count from rating: rating=100 → bug_count≈0, rating=0 → bug_count≈100.
# Project does not store bug_count explicitly, so we reverse it from the rating.
static func bug_count_from_rating(rating: int) -> int:
	return clampi(100 - rating, 0, 100)


# Entry point from the release flow.
func trigger_for_release(rg: ReleasedGame) -> void:
	if rg == null:
		return
	var bc: int = bug_count_from_rating(rg.rating)
	if bc <= BUG_THRESHOLD_TRIGGER:
		return
	# Determine the era at the time of release.
	var rel_year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_dict: Dictionary = EraManager.era_at_year(rel_year)
	var era_id: String = String(era_dict.get("id", ""))
	if era_id == "":
		era_id = String(EraManager.current_era().get("id", "era_8bit"))
	# Map bug count linearly onto severity 0..1.
	var severity: float = clampf(float(bc - BUG_THRESHOLD_TRIGGER) / float(100 - BUG_THRESHOLD_TRIGGER), 0.0, 1.0)
	trigger(era_id, severity)


# Primary entry point — direct call with era_id and severity.
func trigger(era_id: String, severity: float) -> void:
	if _active:
		_dismiss_immediately()
	_era_id = era_id
	_severity = clampf(severity, 0.0, 1.0)
	_glitch_interval = ANIM_FPS_NORMAL / 60.0 if _severity < 0.8 else ANIM_FPS_HARD / 60.0
	_build_overlay(era_id, _severity)
	_overlay_root.visible = true
	_active = true
	set_process(true)
	# Start the auto-dismiss child Timer.
	var duration: float = lerpf(DURATION_MIN, DURATION_MAX, _severity)
	_dismiss_timer.start(duration)
	glitch_started.emit(era_id, _severity)


# --- Overlay builders ---

func _build_overlay(era_id: String, severity: float) -> void:
	# Clear any leftover children from a previous glitch.
	for c in _overlay_root.get_children():
		c.queue_free()
	# Dispatch to the per-era builder.
	match era_id:
		"era_8bit":
			_build_8bit(severity)
		"era_16bit":
			_build_16bit(severity)
		"era_cd_calm", "era_cd_crunch", "era_cd":
			_build_cd(severity)
		"era_online":
			_build_online(severity)
		"era_modern":
			_build_modern(severity)
		"era_future", "era_future1", "era_future2_distributed", "era_hd":
			_build_future(severity)
		_:
			# Fallback for unknown eras — basic RGB split.
			_build_cd(severity)
	# Add the dismiss button for all eras except era_online (which has its own "No" button).
	if era_id != "era_online":
		_add_dismiss_button()


# --- era_8bit: NES palette flicker ---

func _build_8bit(severity: float) -> void:
	# Base tint overlay.
	var base := ColorRect.new()
	base.name = "GlitchBase8bit"
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.color = Color(0.0, 0.0, 0.0, 0.15 + severity * 0.15)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(base)
	# Scanline overlay — horizontal bands.
	var scanlines := Control.new()
	scanlines.name = "Scanlines8bit"
	scanlines.set_anchors_preset(Control.PRESET_FULL_RECT)
	scanlines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(scanlines)
	# Palette glitch rect — modulation changes each frame in _on_glitch_frame.
	var glitch_rect := ColorRect.new()
	glitch_rect.name = "PaletteGlitch"
	glitch_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	glitch_rect.color = Color(1.0, 0.0, 0.0, 0.0)  # starts transparent
	glitch_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(glitch_rect)


# --- era_16bit: shake + dot-matrix overlay ---

func _build_16bit(severity: float) -> void:
	# Shake wrapper — position is jittered each frame in _on_glitch_frame.
	var shake_wrap := Control.new()
	shake_wrap.name = "ShakeWrap16bit"
	shake_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	shake_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(shake_wrap)
	# Dot-matrix overlay.
	var dot_overlay := ColorRect.new()
	dot_overlay.name = "DotOverlay16bit"
	dot_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	dot_overlay.color = Color(0.0, 0.0, 0.2, 0.08 + severity * 0.1)
	dot_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(dot_overlay)
	# Flicker rect on top — white flash that fades in/out.
	var flicker := ColorRect.new()
	flicker.name = "FlickerRect16bit"
	flicker.set_anchors_preset(Control.PRESET_FULL_RECT)
	flicker.color = Color(1.0, 1.0, 1.0, 0.0)
	flicker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(flicker)


# --- era_cd: RGB split (3 offset ColorRects) ---

func _build_cd(severity: float) -> void:
	# Three layers: R shifted left, G centered, B shifted right.
	# Simulates early-OpenGL texture z-fighting / CD read error.
	var offset: float = 4.0 + severity * 8.0
	# Red channel layer.
	var r_rect := ColorRect.new()
	r_rect.name = "CDRed"
	r_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	r_rect.color = Color(1.0, 0.0, 0.0, 0.12 + severity * 0.08)
	r_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(r_rect)
	# Blue channel layer — shifted right.
	var b_rect := ColorRect.new()
	b_rect.name = "CDBlue"
	b_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	b_rect.color = Color(0.0, 0.0, 1.0, 0.10 + severity * 0.08)
	b_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(b_rect)
	# Green tint — texture bleed.
	var g_rect := ColorRect.new()
	g_rect.name = "CDGreen"
	g_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	g_rect.color = Color(0.0, 1.0, 0.2, 0.06 + severity * 0.06)
	g_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(g_rect)
	# UV jitter rect — a half-screen strip that moves each frame.
	var jitter := ColorRect.new()
	jitter.name = "CDJitter"
	# Not full_rect — a band covering 50% width that repositions each frame.
	jitter.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	jitter.color = Color(0.8, 0.6, 0.0, 0.0)
	jitter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(jitter)


# --- era_online: OS "not responding" dialog ---

func _build_online(_severity: float) -> void:
	# Background dim.
	var dim := ColorRect.new()
	dim.name = "OnlineDim"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay_root.add_child(dim)
	# OS Error Window — imitating Win98/early OS.
	var win := PanelContainer.new()
	win.name = "OSErrorWindow"
	win.set_anchors_preset(Control.PRESET_CENTER)
	win.custom_minimum_size = Vector2(420, 200)
	win.pivot_offset = Vector2(210, 100)
	win.mouse_filter = Control.MOUSE_FILTER_STOP
	# Win98-style flat grey StyleBox.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.753, 0.753, 0.753, 1.0)   # Win98 silver
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(0.6, 0.6, 0.6, 1.0)
	sb.corner_radius_top_left = 0
	sb.corner_radius_top_right = 0
	win.add_theme_stylebox_override("panel", sb)
	_overlay_root.add_child(win)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	win.add_child(vbox)
	# Title bar.
	var title_bar := PanelContainer.new()
	var title_sb := StyleBoxFlat.new()
	title_sb.bg_color = Color(0.0, 0.0, 0.502, 1.0)  # Win98 blue title bar
	title_sb.corner_radius_top_left = 0
	title_sb.corner_radius_top_right = 0
	title_bar.add_theme_stylebox_override("panel", title_sb)
	vbox.add_child(title_bar)
	var title_lbl := Label.new()
	title_lbl.text = "  Симулятор.exe"
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	title_lbl.add_theme_font_size_override("font_size", 13)
	title_bar.add_child(title_lbl)
	# Content area.
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	var content_margin := MarginContainer.new()
	content_margin.add_theme_constant_override("margin_left", 20)
	content_margin.add_theme_constant_override("margin_right", 20)
	content_margin.add_theme_constant_override("margin_top", 20)
	content_margin.add_theme_constant_override("margin_bottom", 16)
	content_margin.add_child(content)
	vbox.add_child(content_margin)
	# Icon + message row.
	var msg_row := HBoxContainer.new()
	msg_row.add_theme_constant_override("separation", 12)
	content.add_child(msg_row)
	# Error icon (placeholder red square with ✕).
	var icon_rect := ColorRect.new()
	icon_rect.custom_minimum_size = Vector2(40, 40)
	icon_rect.color = Color(1.0, 0.0, 0.0, 1.0)
	msg_row.add_child(icon_rect)
	var icon_x := Label.new()
	icon_x.text = "✕"
	icon_x.add_theme_color_override("font_color", Color.WHITE)
	icon_x.add_theme_font_size_override("font_size", 24)
	icon_x.set_anchors_preset(Control.PRESET_CENTER)
	icon_x.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon_x.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon_x.custom_minimum_size = Vector2(40, 40)
	# Wrap both in a Control so the ✕ overlays the red rect.
	var icon_wrap := Control.new()
	icon_wrap.custom_minimum_size = Vector2(40, 40)
	icon_wrap.add_child(icon_rect)
	icon_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon_wrap.add_child(icon_x)
	icon_x.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon_x.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon_x.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	msg_row.add_child(icon_wrap)
	var msg_lbl := Label.new()
	msg_lbl.text = "Симулятор не отвечает.\n\nЗавершить процесс?"
	msg_lbl.add_theme_font_size_override("font_size", 13)
	msg_lbl.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1, 1.0))
	msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_row.add_child(msg_lbl)
	# Button row.
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(btn_row)
	var btn_yes := Button.new()
	btn_yes.text = "Да"
	btn_yes.custom_minimum_size = Vector2(80, 28)
	btn_yes.add_theme_font_size_override("font_size", 13)
	btn_row.add_child(btn_yes)
	var btn_no := Button.new()
	btn_no.text = "Нет"
	btn_no.custom_minimum_size = Vector2(80, 28)
	btn_no.add_theme_font_size_override("font_size", 13)
	btn_row.add_child(btn_no)
	# Both buttons dismiss — intentional game joke: you can't actually quit.
	btn_yes.pressed.connect(_dismiss_with_fade)
	btn_no.pressed.connect(_dismiss_with_fade)


# --- era_modern: glassmorphism crack ---

func _build_modern(severity: float) -> void:
	# White semi-transparent layer simulates the glassmorphism blur.
	var blur := ColorRect.new()
	blur.name = "ModernBlurOverlay"
	blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	blur.color = Color(1.0, 1.0, 1.0, 0.08 + severity * 0.1)
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(blur)
	# "Cracks" — thin diagonal ColorRects at deterministic random positions.
	var crack_count: int = 3 + int(severity * 5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42  # deterministic crack pattern — same every time
	for i in crack_count:
		var crack := ColorRect.new()
		crack.name = "Crack%d" % i
		# Random position and size per crack.
		var cx: float = rng.randf_range(0.05, 0.9)
		var cy: float = rng.randf_range(0.05, 0.9)
		var cw: float = rng.randf_range(0.01, 0.02)
		var ch: float = rng.randf_range(0.1, 0.4)
		crack.anchor_left = cx
		crack.anchor_top = cy
		crack.anchor_right = cx + cw
		crack.anchor_bottom = cy + ch
		crack.color = Color(1.0, 1.0, 1.0, 0.3 + severity * 0.2)
		crack.rotation = rng.randf_range(-0.8, 0.8)
		crack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay_root.add_child(crack)
	# Text glitch label — jitters position each frame.
	var glitch_label := Label.new()
	glitch_label.name = "ModernGlitchLabel"
	glitch_label.text = "SYSTEM ERROR"
	glitch_label.add_theme_font_size_override("font_size", int(18 + severity * 12))
	glitch_label.add_theme_color_override("font_color", Color(0.2, 0.6, 1.0, 0.3 + severity * 0.3))
	glitch_label.set_anchors_preset(Control.PRESET_CENTER)
	glitch_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glitch_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(glitch_label)


# --- era_future / era_hd: holographic flicker ---

func _build_future(severity: float) -> void:
	# Holographic tint — blue/green alpha noise.
	var holo_base := ColorRect.new()
	holo_base.name = "FutureHoloBase"
	holo_base.set_anchors_preset(Control.PRESET_FULL_RECT)
	holo_base.color = Color(0.0, 0.8, 1.0, 0.06 + severity * 0.12)
	holo_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(holo_base)
	# Horizontal scanline strips.
	for i in range(0, 20):
		var strip := ColorRect.new()
		strip.name = "FutureStrip%d" % i
		var y_frac: float = float(i) / 20.0
		strip.anchor_left = 0.0
		strip.anchor_right = 1.0
		strip.anchor_top = y_frac
		strip.anchor_bottom = y_frac + 0.025
		strip.color = Color(0.0, 1.0, 0.9, 0.04 + severity * 0.04)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay_root.add_child(strip)
	# "SIGNAL LOST" label — flickers each frame.
	var signal_label := Label.new()
	signal_label.name = "SignalLostLabel"
	signal_label.text = "SIGNAL LOST"
	signal_label.add_theme_font_size_override("font_size", int(28 + severity * 20))
	signal_label.add_theme_color_override("font_color", Color(0.0, 1.0, 0.9, 0.7 + severity * 0.25))
	signal_label.set_anchors_preset(Control.PRESET_CENTER)
	signal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	signal_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(signal_label)
	# Noise flicker rect — alpha changes in _on_glitch_frame.
	var noise_rect := ColorRect.new()
	noise_rect.name = "FutureNoiseRect"
	noise_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	noise_rect.color = Color(0.0, 0.8, 1.0, 0.0)
	noise_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(noise_rect)


# --- Dismiss button (✕) ---

func _add_dismiss_button() -> void:
	var btn := Button.new()
	btn.text = "✕"
	btn.tooltip_text = "Закрыть глитч"
	btn.custom_minimum_size = Vector2(32, 32)
	btn.add_theme_font_size_override("font_size", 16)
	# Anchor to the top-right corner.
	btn.anchor_left = 1.0
	btn.anchor_top = 0.0
	btn.anchor_right = 1.0
	btn.anchor_bottom = 0.0
	btn.offset_left = -40.0
	btn.offset_top = 8.0
	btn.offset_right = -8.0
	btn.offset_bottom = 40.0
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb_normal := StyleBoxFlat.new()
	sb_normal.bg_color = Color(0.1, 0.1, 0.1, 0.6)
	sb_normal.corner_radius_top_left = 4
	sb_normal.corner_radius_top_right = 4
	sb_normal.corner_radius_bottom_left = 4
	sb_normal.corner_radius_bottom_right = 4
	btn.add_theme_stylebox_override("normal", sb_normal)
	btn.add_theme_color_override("font_color", Color.WHITE)
	_overlay_root.add_child(btn)
	btn.pressed.connect(_dismiss_with_fade)


# --- Per-frame glitch callbacks ---

func _on_glitch_frame() -> void:
	if not _active:
		return
	match _era_id:
		"era_8bit":
			_glitch_frame_8bit()
		"era_16bit":
			_glitch_frame_16bit()
		"era_cd_calm", "era_cd_crunch", "era_cd":
			_glitch_frame_cd()
		"era_modern":
			_glitch_frame_modern()
		"era_future", "era_future1", "era_future2_distributed", "era_hd":
			_glitch_frame_future()


func _glitch_frame_8bit() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var glitch_rect: ColorRect = _overlay_root.get_node_or_null("PaletteGlitch")
	if glitch_rect == null:
		return
	# NES palette: random hue from one of the four channels.
	var r: float = rng.randf_range(0.0, 1.0) if rng.randf() > 0.5 else 0.0
	var g: float = rng.randf_range(0.0, 1.0) if rng.randf() > 0.5 else 0.0
	var b: float = rng.randf_range(0.0, 1.0) if rng.randf() > 0.5 else 0.0
	var alpha: float = 0.0 if rng.randf() > (_severity * 0.7 + 0.1) else rng.randf_range(0.05, 0.25)
	glitch_rect.color = Color(r, g, b, alpha)


func _glitch_frame_16bit() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Shake: random position offset on overlay_root.
	var shake_amp: float = 2.0 + _severity * 6.0
	_overlay_root.position = Vector2(
		rng.randf_range(-shake_amp, shake_amp),
		rng.randf_range(-shake_amp * 0.5, shake_amp * 0.5)
	)
	# Flicker rect alpha.
	var flicker: ColorRect = _overlay_root.get_node_or_null("FlickerRect16bit")
	if flicker != null:
		flicker.color.a = 0.0 if rng.randf() > 0.3 else rng.randf_range(0.0, 0.15)


func _glitch_frame_cd() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Move the jitter band to a random position each frame.
	var jitter: ColorRect = _overlay_root.get_node_or_null("CDJitter")
	if jitter != null:
		var jitter_x: float = rng.randf_range(0.0, 0.6)
		var jitter_h: float = rng.randf_range(0.02, 0.12)
		jitter.anchor_left = jitter_x
		jitter.anchor_right = jitter_x + 0.4
		jitter.anchor_top = rng.randf_range(0.0, 0.9)
		jitter.anchor_bottom = jitter.anchor_top + jitter_h
		jitter.color = Color(rng.randf(), rng.randf(), rng.randf(), rng.randf_range(0.0, 0.18 * _severity))
	# Shift red/blue layers for the RGB split illusion.
	var r_rect: ColorRect = _overlay_root.get_node_or_null("CDRed")
	var b_rect: ColorRect = _overlay_root.get_node_or_null("CDBlue")
	if r_rect != null:
		var offset: float = rng.randf_range(-6.0, -1.0) * _severity
		r_rect.position.x = offset
	if b_rect != null:
		var offset: float = rng.randf_range(1.0, 6.0) * _severity
		b_rect.position.x = offset


func _glitch_frame_modern() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Jitter the glitch label position.
	var lbl: Label = _overlay_root.get_node_or_null("ModernGlitchLabel")
	if lbl != null:
		lbl.position.x = rng.randf_range(-3.0, 3.0) * _severity
		lbl.position.y = rng.randf_range(-2.0, 2.0) * _severity
		lbl.modulate.a = rng.randf_range(0.3, 1.0) if rng.randf() > 0.4 else 0.1


func _glitch_frame_future() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Alpha noise flicker.
	var noise_rect: ColorRect = _overlay_root.get_node_or_null("FutureNoiseRect")
	if noise_rect != null:
		noise_rect.color.a = rng.randf_range(0.0, 0.3 * _severity)
	# "SIGNAL LOST" random visibility.
	var lbl: Label = _overlay_root.get_node_or_null("SignalLostLabel")
	if lbl != null:
		lbl.visible = rng.randf() > 0.3
		if lbl.visible:
			lbl.modulate.a = rng.randf_range(0.5, 1.0)


# --- Dismiss ---

func _on_auto_dismiss() -> void:
	_dismiss_with_fade()


func _dismiss_with_fade() -> void:
	if not _active:
		return
	_active = false
	set_process(false)
	# Stop the timer so the callback does not fire twice.
	if _dismiss_timer != null and not _dismiss_timer.is_stopped():
		_dismiss_timer.stop()
	# Reset any shake offset that may still be applied.
	_overlay_root.position = Vector2.ZERO
	# Fade-out tween.
	var tw := create_tween()
	tw.tween_property(_overlay_root, "modulate:a", 0.0, 0.4)
	tw.tween_callback(_dismiss_cleanup)


func _dismiss_cleanup() -> void:
	var era := _era_id
	_overlay_root.visible = false
	_overlay_root.modulate.a = 1.0
	for c in _overlay_root.get_children():
		c.queue_free()
	_era_id = ""
	_severity = 0.0
	glitch_ended.emit(era)


func _dismiss_immediately() -> void:
	_active = false
	set_process(false)
	if _dismiss_timer != null and not _dismiss_timer.is_stopped():
		_dismiss_timer.stop()
	_overlay_root.visible = false
	_overlay_root.modulate.a = 1.0
	_overlay_root.position = Vector2.ZERO
	for c in _overlay_root.get_children():
		c.queue_free()
	_era_id = ""
	_severity = 0.0
