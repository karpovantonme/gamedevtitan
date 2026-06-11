class_name StudioScenePoster
extends Control

# Sticker poster pinned to the right wall: title, genre·console subtitle,
# four mini quality bars (Д/К/А/З), hot-stage highlight, pulse-line, and a
# bottom strip coloured by the dominant stage. The visual is the accepted UI
# from the legacy room — only its host moved from StudioRoom to StudioScene.
#
# Behaviour the host wires (signals stay outside this class):
#   * fade-in 0.4s on project_started
#   * refresh on project_progressed
#   * delayed hide on project_released (1.5s wait + 0.6s fade-out)
#   * click anywhere on the poster bubbles up via the host's signal
#
# All tweens here are created on `self` (`create_tween()` on a Node) so the
# captured `self` is always the live poster — never a freed lambda capture.

const POSTER_W: float = 120.0
const POSTER_H: float = 102.0

# Mini-bar layout (4×26 + 3×2 = 110px, centred in POSTER_W).
const MINI_BAR_W: float = 26.0
const MINI_BAR_H: float = 6.0
const MINI_BAR_SEP: float = 2.0
const MINI_BAR_Y: float = 62.0
const MINI_LABEL_Y: float = 70.0
const PULSE_LINE_Y: float = 82.0

# Single-letter stage glyphs over each mini-bar.
const STAGE_LETTERS: Dictionary = {
	"design": "Д",
	"code":   "К",
	"art":    "А",
	"sound":  "З",
}

var _title_label: Label = null
var _subtitle_label: Label = null
var _pulse_line_label: Label = null

# Mini-bars: stage -> ColorRect. Fills tween size.x 0→26*progress.
var _stage_bar_fills: Dictionary = {}
var _stage_bar_frames: Dictionary = {}

# Bottom strip colour follows the dominant stage; cached so _draw skips a
# redraw when the dominant stage didn't actually change.
var _stage_strip_color: Color = Colors.INK_SOFT
var _hot_stage: String = ""


func _ready() -> void:
	custom_minimum_size = Vector2(POSTER_W, POSTER_H)
	size = Vector2(POSTER_W, POSTER_H)
	# Starts as IGNORE while invisible so the invisible poster doesn't eat
	# clicks aimed at the room behind it. The host flips this to STOP on
	# fade-in and back to IGNORE after the post-release fade-out.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Подробности проекта (клик)"
	modulate.a = 0.0
	_build_text()
	_build_stage_bars()
	_build_pulse_line()
	# Hover scales around centre; pivot must follow the actual size.
	pivot_offset = size / 2.0
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func _build_text() -> void:
	_title_label = Label.new()
	_title_label.theme_type_variation = "h3"
	_title_label.add_theme_color_override("font_color", Colors.INK)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_label.text = ""
	_title_label.position = Vector2(8.0, 6.0)
	_title_label.size = Vector2(POSTER_W - 16.0, 22.0)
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
	_subtitle_label.size = Vector2(POSTER_W - 16.0, 20.0)
	_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle_label.clip_text = true
	# Trim from the tail only — clip_text alone on a centred label eats the
	# leading characters too when overflowing ("Экшн" became "кшн").
	_subtitle_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_subtitle_label)


func _build_stage_bars() -> void:
	var total_w: float = float(Project.STAGES.size()) * MINI_BAR_W + float(Project.STAGES.size() - 1) * MINI_BAR_SEP
	var start_x: float = (POSTER_W - total_w) / 2.0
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


func _build_pulse_line() -> void:
	_pulse_line_label = Label.new()
	_pulse_line_label.theme_type_variation = "xs"
	_pulse_line_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_pulse_line_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pulse_line_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_pulse_line_label.text = ""
	_pulse_line_label.position = Vector2(4.0, PULSE_LINE_Y)
	_pulse_line_label.size = Vector2(POSTER_W - 8.0, 12.0)
	_pulse_line_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pulse_line_label.clip_text = true
	add_child(_pulse_line_label)


func _draw() -> void:
	# Sticker shadow + paper body + ink border + dominant-stage strip.
	var shadow_rect := Rect2(Vector2(3, 3), size)
	draw_rect(shadow_rect, Color(0, 0, 0, 0.5), true)
	var bg_rect := Rect2(Vector2.ZERO, size)
	draw_rect(bg_rect, Colors.PAPER_2, true)
	draw_rect(bg_rect, Colors.INK, false, 1.5)
	var strip_rect := Rect2(Vector2(0, size.y - 4.0), Vector2(size.x, 4.0))
	draw_rect(strip_rect, _stage_strip_color, true)
	# Hot-stage highlight: a lime ring around the mini-bar currently leading
	# the quality tick. Drawn after the bars so it floats over the fills.
	if _hot_stage != "":
		var frame: ColorRect = _stage_bar_frames.get(_hot_stage)
		if frame != null and is_instance_valid(frame):
			var hot_rect := Rect2(frame.position - Vector2(2, 2), frame.size + Vector2(4, 4))
			draw_rect(hot_rect, Colors.LIME_2, false, 2.0)


# --- Public API used by the host -------------------------------------------

func refresh_from_state() -> void:
	if not GameState.has_active_project():
		return
	var project: Project = GameState.current_project
	if _title_label != null and is_instance_valid(_title_label):
		_title_label.text = _truncate(project.title, 16)
	var genre_name: String = ContentLoader.get_genre(project.genre_id).get("name", project.genre_id)
	var console_name: String = ContentLoader.get_console(project.console_id).get("name", project.console_id)
	if _subtitle_label != null and is_instance_valid(_subtitle_label):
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


func set_stage_progress(stage_progresses: Dictionary) -> void:
	for stage in Project.STAGES:
		var fill: ColorRect = _stage_bar_fills.get(stage)
		if fill == null or not is_instance_valid(fill):
			continue
		var p: float = clampf(float(stage_progresses.get(stage, 0.0)), 0.0, 1.0)
		var target_w: float = MINI_BAR_W * p
		# Kill any previous tween via meta so back-to-back ticks don't stack
		# duplicate animations on the same property.
		if fill.has_meta("active_tween"):
			var prev: Variant = fill.get_meta("active_tween")
			if prev != null and prev is Tween and (prev as Tween).is_valid():
				(prev as Tween).kill()
		var tw: Tween = create_tween()
		fill.set_meta("active_tween", tw)
		tw.tween_property(fill, "size:x", target_w, Spacing.MOTION_FAST)


func set_hot_stage(stage: String) -> void:
	if stage == _hot_stage:
		return
	_hot_stage = stage
	queue_redraw()


# Cross-fades the pulse-line text+colour so the player doesn't see a flash
# when the bottleneck label flips mid-tick.
func set_pulse_line(text: String, color: Color) -> void:
	if _pulse_line_label == null or not is_instance_valid(_pulse_line_label):
		return
	_pulse_line_label.add_theme_color_override("font_color", color)
	var tw: Tween = create_tween()
	tw.tween_property(_pulse_line_label, "modulate:a", 0.0, 0.15)
	tw.tween_callback(func() -> void:
		if is_instance_valid(_pulse_line_label):
			_pulse_line_label.text = text)
	tw.tween_property(_pulse_line_label, "modulate:a", 1.0, 0.15)


# --- Hover feedback (self-contained so a freed StudioScene can't leak it) ---

func _on_mouse_entered() -> void:
	pivot_offset = size / 2.0
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.set_parallel(true)
	tw.tween_property(self, "scale", Vector2(1.02, 1.02), 0.15)


func _on_mouse_exited() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.set_parallel(true)
	tw.tween_property(self, "scale", Vector2.ONE, 0.15)


# --- Helpers ---------------------------------------------------------------

static func _truncate(s: String, max_len: int) -> String:
	if s.length() <= max_len:
		return s
	return s.substr(0, max_len - 1) + "…"
