extends Control

# Preload for FinaleStateConst — accesses the enum without a class_name runtime lookup.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Ending: "Tranquility" — hidden ending.
# Condition: finale_idle_seconds >= 30*60 (player idle for 30 minutes inside the finale).
# Trigger fires via Narrator.react("meta_idle_30") / FinaleManager.choose_ending().
#
# Placeholder visual:
#   - Warm orange-pink ColorRect (sunset, Color(1.0, 0.6, 0.5, 1.0)).
#   - "Cat" — placeholder Control with custom _draw() rendering an orange ellipse + ears.
#     Replaced by a real cat asset when one becomes available in studio_room.
#   - Label with placeholder text below the cat shape.
#   - AudioStreamPlayer pre-wired for birds ambient audio (no stream yet).
#   - Narrator lines (end_tranquility_1..3) at NARRATOR_*_AT seconds.
#   - Slow warm fade-out to white over 12 seconds starting at FADEOUT_AT.
#
# No interactivity — observation only.
# Duration: 90 seconds.

const ENDING_DURATION_SEC: float = 90.0

# Narrator beat timings (seconds from start). Base values — the whole tail of
# the timeline shifts right when a clip needs more room (_apply_voice_pacing).
const NARRATOR_1_AT: float = 6.0    # end_tranquility_1: opening reflection
const NARRATOR_2_AT: float = 35.0   # silence — only birdsong
const NARRATOR_3_AT: float = 65.0   # closing thought (end_tranquility_2 recording)
const FADEOUT_AT: float = 78.0      # warm white fade begins here
# Breathing room appended to a clip before the next beat may start.
const VOICE_TAIL_SEC: float = 1.5

const BG_PATH: String = "res://art/finale/tranquility.png"
const CAT_SWAY_AMP: float = 3.0
const CAT_SWAY_FREQ: float = 0.18   # very slow — simulates sleeping breath

var _bg: ColorRect
var _cat_node: Control     # placeholder circle or future Sprite2D
var _cat_label: Label
var _narrator_label: Label
var _audio_player: AudioStreamPlayer
var _fade_overlay: ColorRect

var _elapsed: float = 0.0
var _finished: bool = false
var _narrator_1_done: bool = false
var _narrator_2_done: bool = false
var _narrator_3_done: bool = false
var _fade_started: bool = false

# Effective timeline — base constants shifted right by _apply_voice_pacing.
var _beat_at: Array[float] = [NARRATOR_1_AT, NARRATOR_2_AT, NARRATOR_3_AT]
var _beat_keys: Array[String] = ["end_tranquility_1", "", "end_tranquility_2"]
var _fadeout_at: float = FADEOUT_AT
var _duration_sec: float = ENDING_DURATION_SEC

# Cat base position (centered with a slight downward offset).
var _cat_base_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_apply_voice_pacing()
	_start_ending_sequence()


# Stretch the fixed timeline so a voiced beat keeps the floor until its clip
# ends plus a breath — the shared voice player stops the running stream on
# the next react(), so a too-short gap would cut the line mid-word.
func _apply_voice_pacing() -> void:
	if Narrator == null or not Narrator.has_method("voice_length_of_key"):
		return
	var shift: float = 0.0
	for i in range(_beat_at.size()):
		_beat_at[i] += shift
		if _beat_keys[i].is_empty():
			continue
		var clip_len: float = Narrator.voice_length_of_key(_beat_keys[i])
		if clip_len <= 0.0:
			continue
		var next_at: float = _fadeout_at + shift
		if i + 1 < _beat_at.size():
			next_at = _beat_at[i + 1] + shift
		var min_next: float = _beat_at[i] + clip_len + VOICE_TAIL_SEC
		if min_next > next_at:
			shift += min_next - next_at
	_fadeout_at += shift
	_duration_sec += shift


func _process(delta: float) -> void:
	if _finished:
		return
	_elapsed += delta

	# Fire narrator lines at their scheduled timings.
	if not _narrator_1_done and _elapsed >= _beat_at[0]:
		_narrator_1_done = true
		_play_narrator_1()
	if not _narrator_2_done and _elapsed >= _beat_at[1]:
		_narrator_2_done = true
		_play_narrator_2()
	if not _narrator_3_done and _elapsed >= _beat_at[2]:
		_narrator_3_done = true
		_play_narrator_3()

	if not _fade_started and _elapsed >= _fadeout_at:
		_fade_started = true
		_start_fadeout()

	if _elapsed >= _duration_sec:
		_trigger_finish()

	_animate_cat(delta)


# --- UI ---

func _build_ui() -> void:
	# Background: real PNG when available, warm sunset ColorRect fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		_bg = ColorRect.new()
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(0.0, 0.0, 0.0, 0.0)  # transparent placeholder
		add_child(_bg)
	else:
		_bg = ColorRect.new()
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(1.0, 0.6, 0.5, 1.0)
		add_child(_bg)

	# Attempt to load an existing cat asset from studio_room.
	_cat_node = _try_load_cat_asset()
	add_child(_cat_node)

	# Placeholder label below the cat shape.
	_cat_label = Label.new()
	_cat_label.text = "здесь спит кошка"
	_cat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cat_label.add_theme_font_size_override("font_size", 13)
	_cat_label.add_theme_color_override("font_color", Color(0.4, 0.2, 0.1, 0.6))
	_cat_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_cat_label.offset_top = 50.0
	_cat_label.offset_bottom = 80.0
	_cat_label.offset_left = -100.0
	_cat_label.offset_right = 100.0
	add_child(_cat_label)

	# AudioStreamPlayer pre-wired for ambient birds.
	# When assets/audio/birds_ambient.ogg is ready — set stream + autoplay here.
	_audio_player = AudioStreamPlayer.new()
	_audio_player.name = "BirdsAmbientPlayer"
	# [TODO Антон: _audio_player.stream = load("res://assets/audio/birds_ambient.ogg")]
	# _audio_player.autoplay = true
	# _audio_player.volume_db = -12.0
	add_child(_audio_player)

	# Narrator label — docked to the bottom of the screen.
	_narrator_label = Label.new()
	_narrator_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_narrator_label.offset_top = -90.0
	_narrator_label.offset_bottom = -30.0
	_narrator_label.offset_left = -350.0
	_narrator_label.offset_right = 350.0
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_narrator_label.add_theme_font_size_override("font_size", 18)
	_narrator_label.add_theme_color_override("font_color", Color(0.2, 0.1, 0.05, 0.0))
	_narrator_label.text = ""
	add_child(_narrator_label)

	# Warm white fade overlay — used for both the opening fade-in and the closing fade-out.
	_fade_overlay = ColorRect.new()
	_fade_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_overlay.color = Color(1.0, 0.95, 0.85, 0.0)
	add_child(_fade_overlay)


# Returns a placeholder cat Control. Replace with a real asset when available.
func _try_load_cat_asset() -> Control:
	# [TODO Артдир: replace with the real cat asset when ready]
	return _make_cat_placeholder()


func _make_cat_placeholder() -> Control:
	# Warm orange ellipse + ears drawn via Control._draw.
	var node := Control.new()
	node.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	node.offset_left = -45.0
	node.offset_right = 45.0
	node.offset_top = -25.0
	node.offset_bottom = 25.0
	node.draw.connect(_draw_cat.bind(node))
	_cat_base_pos = Vector2(0.0, 0.0)
	return node


func _draw_cat(node: Control) -> void:
	if not is_instance_valid(node):
		return
	var rect := node.get_rect()
	var center := rect.size * 0.5
	# Body — orange ellipse via polygon approximation (draw_ellipse does not exist in GDScript).
	var rx: float = 42.0
	var ry: float = 26.0
	var body_pts := PackedVector2Array()
	var seg: int = 32
	for i in range(seg):
		var angle: float = i * TAU / seg
		body_pts.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	node.draw_colored_polygon(body_pts, Color(0.9, 0.6, 0.3, 0.9))
	# Ears — two small triangles.
	var ear_l := PackedVector2Array([
		center + Vector2(-28.0, -20.0),
		center + Vector2(-18.0, -36.0),
		center + Vector2(-10.0, -20.0),
	])
	var ear_r := PackedVector2Array([
		center + Vector2(10.0, -20.0),
		center + Vector2(18.0, -36.0),
		center + Vector2(28.0, -20.0),
	])
	node.draw_colored_polygon(ear_l, Color(0.9, 0.6, 0.3, 0.9))
	node.draw_colored_polygon(ear_r, Color(0.9, 0.6, 0.3, 0.9))
	# Tail — arc.
	node.draw_arc(center + Vector2(30.0, 15.0), 20.0, PI * 0.5, PI * 1.5, 24, Color(0.85, 0.55, 0.25, 0.8), 3.0)


# Slow vertical sway simulating breathing — updates every frame.
var _cat_sway_phase: float = 0.0

func _animate_cat(delta: float) -> void:
	if not is_instance_valid(_cat_node):
		return
	_cat_sway_phase += CAT_SWAY_FREQ * delta * TAU
	var sway: float = sin(_cat_sway_phase) * CAT_SWAY_AMP
	_cat_node.offset_top = -25.0 + sway
	_cat_node.offset_bottom = 25.0 + sway
	_cat_node.queue_redraw()


# --- Sequence ---

func _start_ending_sequence() -> void:
	_elapsed = 0.0
	_finished = false
	_narrator_1_done = false
	_narrator_2_done = false
	_narrator_3_done = false
	_fade_started = false
	_cat_sway_phase = 0.0

	# Fade in from warm white.
	_fade_overlay.color = Color(1.0, 0.95, 0.85, 1.0)
	var tw := create_tween()
	tw.tween_property(_fade_overlay, "color", Color(1.0, 0.95, 0.85, 0.0), 3.0)


func _play_narrator_1() -> void:
	_show_narrator_key("end_tranquility_1")
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_tranquility_1", true)


func _play_narrator_2() -> void:
	# Silence — only birdsong; clear the text label. No voice clip here:
	# only _1 and _2 voice recordings exist, _2 plays at the closing beat below.
	_narrator_label.text = ""
	_narrator_label.modulate = Color(0.2, 0.1, 0.05, 0.0)


func _play_narrator_3() -> void:
	# Closing beat now lands on _2 — _3 recording was never made.
	# (Old end_tranquility_3 key remains as a silent backward-compatible fallback.)
	_show_narrator_key("end_tranquility_2")
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_tranquility_2", true)


func _show_narrator_text(text: String) -> void:
	_narrator_label.text = text
	var tw := create_tween()
	tw.tween_property(_narrator_label, "modulate", Color(0.2, 0.1, 0.05, 1.0), 2.0)
	tw.tween_interval(18.0)
	tw.tween_property(_narrator_label, "modulate", Color(0.2, 0.1, 0.05, 0.0), 3.0)


# Single source of narrator copy — Narrator.REACTION_MAP via text_of().
func _show_narrator_key(key: String) -> void:
	if Narrator == null or not Narrator.has_method("text_of"):
		return
	var text: String = Narrator.text_of(key)
	if not text.is_empty():
		_show_narrator_text(text)


func _start_fadeout() -> void:
	# Fade to warm white rather than black — bright ending, not dark.
	var tw := create_tween()
	tw.tween_property(_fade_overlay, "color", Color(1.0, 0.95, 0.85, 1.0), 12.0)


func _trigger_finish() -> void:
	if _finished:
		return
	_finished = true
	var tw := create_tween()
	tw.tween_interval(0.5)
	tw.tween_callback(_on_finish)


func _on_finish() -> void:
	# complete_ending() is the canonical way to set ENDING_DONE — never write finale_layer directly.
	FinaleManager.complete_ending(FinaleStateConst.Ending.TRANQUILITY)
	_show_future_epilog_offer()


# Non-terminal endings offer the future epilog peek.
# Tranquility is the warmest non-terminal beat — the coda fits naturally.
# Terminal endings (Greedy / Burned / Breaker) skip this entirely.
func _show_future_epilog_offer() -> void:
	var btn := Button.new()
	btn.text = "Заглянуть в будущее"
	btn.size_flags_horizontal = SIZE_SHRINK_CENTER
	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 1.0
	btn.anchor_bottom = 1.0
	btn.offset_left = -120.0
	btn.offset_right = 120.0
	btn.offset_top = -88.0
	btn.offset_bottom = -56.0
	btn.pressed.connect(func ():
		btn.queue_free()
		var epilog := preload("res://scripts/finale/future_epilog.gd").new()
		add_child(epilog)
	)
	add_child(btn)
