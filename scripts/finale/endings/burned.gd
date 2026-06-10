extends Control

# Preload for FinaleStateConst — accesses the enum without a class_name runtime lookup.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Ending: "Burned".
# Condition: team_high_burnout_count >= 3 (player crunch-drove the team; P14 burnout tracking).
#
# Placeholder visual:
#   - Dark-blue ColorRect background (hospital ward tone).
#   - ECGLine — Node2D with custom _draw() rendering an animated pulse waveform.
#   - HBoxContainer with "Yes" / "No" buttons and a LineEdit for a typed reply.
#   - Narrator label for the end_burned_* lines.
#
# Flow:
#   - Narrator asks "Was it worth it?".
#   - Player can type a reply or press Yes / No.
#   - "Yes" → warm end_burned_3a line.
#   - "No" or 2-min silence → cold end_burned_3b line + flatline ECG.
#   - Hard auto-finish after 45 s + 2 min wait.
#
# Voice: Narrator.react("end_burned_*", true) — force=true bypasses the layer guard.

const BG_PATH: String = "res://art/finale/burned.png"
const ECG_AMPLITUDE: float = 24.0
const ECG_FREQ: float = 1.2         # waves per second
const ECG_SPEED: float = 80.0       # pixels per second (scrolls the waveform left)
const AUTO_ANSWER_WAIT_SEC: float = 120.0   # 2 min silence → treat as "No"
const AUTO_FINISH_SEC: float = 45.0         # hard cap on total ending duration

# Narrator step indices.
const STEP_INTRO: int = 0     # end_burned_1: recognition beat
const STEP_QUESTION: int = 1  # end_burned_2: "Was it worth it?"
const STEP_REPLY: int = 2     # end_burned_3 — branch chosen by player answer

# Minimum delays between narrator lines (real-time seconds). Effective delay
# is max(base, clip length + VOICE_TAIL_SEC) — see _beat_delay.
const DELAY_INTRO_SEC: float = 5.0
const DELAY_QUESTION_SEC: float = 6.0
const DELAY_FINISH_AFTER_REPLY_SEC: float = 8.0
# Breathing room appended to a clip before the next beat may start.
const VOICE_TAIL_SEC: float = 1.5

var _bg: ColorRect
var _ecg: Node2D
var _narrator_label: Label
var _answer_container: VBoxContainer
var _line_edit: LineEdit
var _btn_yes: Button
var _btn_no: Button
var _fade_overlay: ColorRect

var _step: int = -1
var _elapsed: float = 0.0
var _question_elapsed: float = 0.0
var _question_active: bool = false
var _answered: bool = false
var _finished: bool = false

# ECG animation state.
var _ecg_offset: float = 0.0
var _ecg_phase: float = 0.0   # [0..1] during normal mode; used as decay timer during flatline
var _flatline: bool = false    # true after "No" answer or 2-min silence


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_start_ending_sequence()


func _process(delta: float) -> void:
	if _finished:
		return
	_elapsed += delta
	# Auto-finish hard cap.
	if _elapsed >= AUTO_FINISH_SEC + AUTO_ANSWER_WAIT_SEC:
		_trigger_finish()
		return
	# Silence counter — increments only while the question is live and unanswered.
	if _question_active and not _answered:
		_question_elapsed += delta
		if _question_elapsed >= AUTO_ANSWER_WAIT_SEC:
			_on_answer_silent()
	# ECG animation.
	_ecg_offset += ECG_SPEED * delta
	if not _flatline:
		_ecg_phase += ECG_FREQ * delta
	_ecg.queue_redraw()


# --- UI ---

func _build_ui() -> void:
	# Background: real PNG when available, dark-blue fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		# Semi-transparent overlay so ECG and text remain readable over the image.
		_bg = ColorRect.new()
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(0.0, 0.0, 0.1, 0.55)
		add_child(_bg)
	else:
		_bg = ColorRect.new()
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(0.1, 0.15, 0.3, 1.0)
		add_child(_bg)

	# ECG monitor — anchored to the upper third of the screen.
	_ecg = Node2D.new()
	var vp_h: float = get_viewport_rect().size.y
	_ecg.position = Vector2(0.0, vp_h * 0.3 if vp_h > 0.0 else 200.0)
	_ecg.draw.connect(_draw_ecg.bind(_ecg))
	add_child(_ecg)

	# Narrator label — centered, fades in/out per line.
	_narrator_label = Label.new()
	_narrator_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_narrator_label.add_theme_font_size_override("font_size", 20)
	_narrator_label.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0, 0.0))
	_narrator_label.custom_minimum_size = Vector2(600.0, 0.0)
	_narrator_label.text = ""
	add_child(_narrator_label)

	# Answer container — hidden until the question line plays.
	_answer_container = VBoxContainer.new()
	_answer_container.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_answer_container.offset_top = -160.0
	_answer_container.offset_bottom = -40.0
	_answer_container.offset_left = -250.0
	_answer_container.offset_right = 250.0
	_answer_container.modulate = Color(1.0, 1.0, 1.0, 0.0)
	add_child(_answer_container)

	_line_edit = LineEdit.new()
	_line_edit.placeholder_text = "напечатай ответ… или молчи"
	_line_edit.custom_minimum_size = Vector2(500.0, 40.0)
	_line_edit.text_submitted.connect(_on_text_submitted)
	_answer_container.add_child(_line_edit)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	_answer_container.add_child(btn_row)

	_btn_yes = Button.new()
	_btn_yes.text = "Да, стоило"
	_btn_yes.custom_minimum_size = Vector2(140.0, 40.0)
	_btn_yes.pressed.connect(_on_answer_yes)
	btn_row.add_child(_btn_yes)

	_btn_no = Button.new()
	_btn_no.text = "Нет"
	_btn_no.custom_minimum_size = Vector2(140.0, 40.0)
	_btn_no.pressed.connect(_on_answer_no)
	btn_row.add_child(_btn_no)

	# Fade overlay — transitions from alpha 0 to 1 at the end.
	_fade_overlay = ColorRect.new()
	_fade_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	add_child(_fade_overlay)


# Custom ECG draw — sinusoidal baseline with simplified QRS complexes.
func _draw_ecg(node: Node2D) -> void:
	if not is_instance_valid(node):
		return
	var vp_size: Vector2 = get_viewport_rect().size
	var w: float = vp_size.x
	var step: float = 4.0
	var points: PackedVector2Array = PackedVector2Array()

	var spike_period: float = 60.0 / ECG_FREQ  # seconds per beat

	for x in range(0, int(w) + int(step), int(step)):
		# Scroll-adjusted position.
		var t: float = (x + _ecg_offset) / (w * 0.5)
		var y: float
		if _flatline:
			# Flatline: slight initial tremor that damps to zero.
			y = sin(t * 0.3) * 2.0 * (1.0 - clamp(_ecg_phase, 0.0, 1.0))
		else:
			# Simplified QRS: sinusoidal baseline + periodic spike.
			var base: float = sin(t * TAU * 0.8) * 4.0
			var phase_in_period: float = fmod(t * ECG_FREQ, 1.0)
			var spike: float = 0.0
			if phase_in_period < 0.06:
				# P-wave.
				spike = sin(phase_in_period / 0.06 * PI) * ECG_AMPLITUDE * 0.25
			elif phase_in_period < 0.14:
				# Q — descending.
				spike = -(phase_in_period - 0.06) / 0.08 * ECG_AMPLITUDE * 0.4
			elif phase_in_period < 0.22:
				# R — peak.
				spike = ((phase_in_period - 0.14) / 0.08) * ECG_AMPLITUDE
			elif phase_in_period < 0.3:
				# S — descending.
				spike = (1.0 - (phase_in_period - 0.22) / 0.08) * ECG_AMPLITUDE
			elif phase_in_period < 0.5:
				# T-wave.
				var nt: float = (phase_in_period - 0.3) / 0.2
				spike = sin(nt * PI) * ECG_AMPLITUDE * 0.35
			y = base + spike
		points.append(Vector2(x, -y))

	if points.size() > 1:
		var line_color: Color = Color(0.0, 1.0, 0.4, 0.85) if not _flatline else Color(1.0, 0.2, 0.2, 0.7)
		node.draw_polyline(points, line_color, 2.0)


# --- Sequence ---

func _start_ending_sequence() -> void:
	_step = -1
	_elapsed = 0.0
	_answered = false
	_finished = false
	_ecg_offset = 0.0
	_ecg_phase = 0.0
	_flatline = false
	# Brief fade-in before the first line.
	var tw := create_tween()
	tw.tween_property(_narrator_label, "modulate", Color(0.85, 0.9, 1.0, 0.0), 0.0)
	tw.tween_interval(1.5)
	tw.tween_callback(_play_step_intro)


func _play_step_intro() -> void:
	_step = STEP_INTRO
	_show_narrator_key("end_burned_1")
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_burned_1", true)
	var tw := create_tween()
	tw.tween_interval(_beat_delay("end_burned_1", DELAY_INTRO_SEC))
	tw.tween_callback(_play_step_question)


func _play_step_question() -> void:
	_step = STEP_QUESTION
	_show_narrator_key("end_burned_2")
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_burned_2", true)
	_question_active = true
	_question_elapsed = 0.0
	# Reveal the answer UI with a short delay so the narrator line lands first.
	var tw := create_tween()
	tw.tween_interval(1.5)
	tw.tween_property(_answer_container, "modulate", Color.WHITE, 0.8)


func _on_answer_yes() -> void:
	if _answered or _finished:
		return
	_answered = true
	_question_active = false
	_hide_answer_ui()
	_show_narrator_key("end_burned_3a")
	# Positive reply branch — warm acknowledgement (3a recording).
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_burned_3a", true)
	var tw := create_tween()
	tw.tween_interval(_beat_delay("end_burned_3a", DELAY_FINISH_AFTER_REPLY_SEC))
	tw.tween_callback(_trigger_finish)


func _on_answer_no() -> void:
	if _answered or _finished:
		return
	_answered = true
	_question_active = false
	_hide_answer_ui()
	_flatline = true
	_ecg_phase = 0.0
	_show_narrator_key("end_burned_3b")
	# Negative reply branch — cold close-out (3b recording).
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_burned_3b", true)
	var tw := create_tween()
	tw.tween_interval(_beat_delay("end_burned_3b", DELAY_FINISH_AFTER_REPLY_SEC))
	tw.tween_callback(_trigger_finish)


func _on_answer_silent() -> void:
	if _answered or _finished:
		return
	_answered = true
	_question_active = false
	_hide_answer_ui()
	_flatline = true
	_ecg_phase = 0.0
	_show_narrator_key("end_burned_3b")
	# Silence treated as negative reply — same cold close-out (3b recording).
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_burned_3b", true)
	var tw := create_tween()
	tw.tween_interval(_beat_delay("end_burned_3b", DELAY_FINISH_AFTER_REPLY_SEC))
	tw.tween_callback(_trigger_finish)


func _on_text_submitted(text: String) -> void:
	if _answered or _finished:
		return
	var t_lower: String = text.strip_edges().to_lower()
	var yes_words: Array = ["да", "стоило", "yes", "worth", "worth it", "да,"]
	var is_yes: bool = false
	for w in yes_words:
		if t_lower.contains(w):
			is_yes = true
			break
	if is_yes:
		_on_answer_yes()
	else:
		_on_answer_no()


func _hide_answer_ui() -> void:
	var tw := create_tween()
	tw.tween_property(_answer_container, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.4)


func _show_narrator_text(text: String) -> void:
	_narrator_label.text = text
	var tw := create_tween()
	tw.tween_property(_narrator_label, "modulate", Color(0.85, 0.9, 1.0, 1.0), 0.5)
	tw.tween_interval(4.0)
	tw.tween_property(_narrator_label, "modulate", Color(0.85, 0.9, 1.0, 0.5), 1.0)


# Single source of narrator copy — Narrator.REACTION_MAP via text_of().
func _show_narrator_key(key: String) -> void:
	if Narrator == null or not Narrator.has_method("text_of"):
		return
	var text: String = Narrator.text_of(key)
	if not text.is_empty():
		_show_narrator_text(text)


# A beat holds the floor at least until its clip ends plus a breath — the
# next react() stops the running stream (single shared voice player).
func _beat_delay(key: String, base: float) -> float:
	if Narrator == null or not Narrator.has_method("voice_length_of_key"):
		return base
	var clip_len: float = Narrator.voice_length_of_key(key)
	if clip_len <= 0.0:
		return base
	return max(base, clip_len + VOICE_TAIL_SEC)


func _trigger_finish() -> void:
	if _finished:
		return
	_finished = true
	# Fade to black.
	var tw := create_tween()
	tw.tween_property(_fade_overlay, "color", Color(0.0, 0.0, 0.0, 1.0), 2.5)
	tw.tween_callback(_on_finish)


func _on_finish() -> void:
	# complete_ending() is the canonical way to set ENDING_DONE — never write finale_layer directly.
	FinaleManager.complete_ending(FinaleStateConst.Ending.BURNED)
