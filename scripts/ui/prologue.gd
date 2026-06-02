class_name PrologueScene
extends Control

# Prologue visual scene.
#
# "December 1971. A garage in suburban California."
#
# Independent from PrologueManager (prologue_manager.gd handles the in-game
# tutorial). This scene is the narrative intro shown before the run starts.
#
# State machine:
#   STAGE_BLACK_TEXT     -> black screen + amber text (1.0s + next button)
#   STAGE_FADE_IN        -> garage scene reveals (2.5s)
#   STAGE_INTRO_TEXT     -> intro line with typewriter effect
#   STAGE_STUDIO_NAME    -> studio name input (LineEdit)
#   STAGE_CONSOLE_CHOICE -> first-target picker (3 options)
#   STAGE_STINGER        -> warm stinger (3s)
#   STAGE_FADE_OUT       -> fade to black (1.2s)
#   EXIT                 -> emit prologue_completed + queue_free
#
# Signal:
#   prologue_completed(studio_name: String, console_choice: String)

signal prologue_completed(studio_name: String, console_choice: String)

# Style palette.
const AMBER       := Color("#FFA040")
const AMBER_DIM   := Color("#7A4010")
const AMBER_FAINT := Color("#3A2000")
const BG_BLACK    := Color("#0A0800")

# Intro variants — random pick for replayability.
const INTRO_VARIANTS: Array[String] = [
	"Ты — молодой инженер с идеей.\nУ тебя есть паяльник, $5 000 и желание\nсоздать игру, в которую захотят играть.",
	"Декабрь. Гараж почти пустой.\nНа верстаке — паяльник и чашка кофе.\nВ кармане — $5 000 и одна большая идея.",
	"Другие строят ракеты и телевизоры.\nТы хочешь строить игры.\nИ у тебя есть ровно $5 000 чтобы начать.",
	"Здесь никто ещё не знает слово «геймдев».\nИндустрии ещё нет.\nНо у тебя есть гараж, паяльник и идея.",
]

# Stinger text.
const STINGER_TEXT := "Удачи.\nИндустрии ещё нет —\nты её создаёшь."

# First-target picker options.
const CONSOLE_OPTIONS: Array[Dictionary] = [
	{"key": "magnavox", "label": "Magnavox-совместимая", "desc": "Войти в существующий рынок аркадных приставок"},
	{"key": "custom_board", "label": "Собственная плата",   "desc": "Разработать свою архитектуру с нуля"},
	{"key": "arcade_only",  "label": "Только аркадные автоматы", "desc": "Монетные автоматы — самый надёжный рынок сейчас"},
]

# Stages.
enum Stage {
	BLACK_TEXT,
	FADE_IN,
	INTRO_TEXT,
	STUDIO_NAME,
	CONSOLE_CHOICE,
	STINGER,
	FADE_OUT,
	EXIT,
}

# Durations in seconds (excluding interactive waits).
const DURATION_BLACK_TEXT    := 1.0
const DURATION_FADE_IN       := 2.5
const DURATION_STINGER       := 3.5
const DURATION_FADE_OUT      := 1.2

# Fonts and sizes.
const FONT_SIZE_MAIN  := 22
const FONT_SIZE_SMALL := 16
const FONT_SIZE_TITLE := 14

# Garage scene — window_dawn as the parallax background.
const GARAGE_BG_PATH := "res://assets/generated/office_dawn/window_dawn.png"
const DESK_PATH      := "res://assets/generated/office_dawn/desk_dawn_pc.png"

var _stage: Stage = Stage.BLACK_TEXT
var _stage_alpha: float = 0.0   # 0..1 fade for the current stage
var _garage_alpha: float = 0.0  # 0..1 for the garage scene
var _snow_time: float = 0.0

# Typewriter.
var _full_intro_text: String = ""
var _displayed_chars: int = 0
var _typewriter_timer: float = 0.0
const TYPEWRITER_SPEED := 0.04  # seconds per character

# Input.
var _studio_input: LineEdit
var _console_btns: Array[Button] = []
var _selected_console: String = "magnavox"

# UI layers.
var _text_layer: Control      # amber text for BLACK_TEXT / INTRO / STINGER
var _input_layer: Control     # STUDIO_NAME
var _choice_layer: Control    # CONSOLE_CHOICE
var _next_btn: Button         # forward button
var _skip_btn: Button         # skip prologue

# Garage assets (lazy-loaded).
var _garage_tex: Texture2D
var _desk_tex: Texture2D

# Snowflakes (drawn via _draw).
var _snowflakes: Array[Vector2] = []
const SNOW_COUNT := 60

# Overlay fade (black ColorRect drawn over the scene).
var _fade_overlay: ColorRect

# Current tween.
var _tween: Tween

# Result data.
var _studio_name_result: String = ""
var _console_choice_result: String = "magnavox"


# ─── INIT ─────────────────────────────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_deferred("size", get_parent_area_size())
	mouse_filter = MOUSE_FILTER_STOP

	# Generate snowflakes.
	_gen_snowflakes()

	# Load garage assets.
	if ResourceLoader.exists(GARAGE_BG_PATH):
		_garage_tex = load(GARAGE_BG_PATH)
	if ResourceLoader.exists(DESK_PATH):
		_desk_tex = load(DESK_PATH)

	# Fade overlay — topmost layer.
	_fade_overlay = ColorRect.new()
	_fade_overlay.color = BG_BLACK
	_fade_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_overlay.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_fade_overlay)

	# Skip button — bottom-right, available until STAGE_FADE_OUT.
	_build_skip_btn()

	# Start at the first stage.
	_enter_stage(Stage.BLACK_TEXT)


func _gen_snowflakes() -> void:
	_snowflakes.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1971
	for i in SNOW_COUNT:
		_snowflakes.append(Vector2(rng.randf(), rng.randf()))


# ─── DRAW ─────────────────────────────────────────────────────────────────────

func _draw() -> void:
	var sz := size
	if sz == Vector2.ZERO:
		sz = get_viewport_rect().size

	# Black background.
	draw_rect(Rect2(Vector2.ZERO, sz), BG_BLACK)

	# Garage background — fades in starting from STAGE_FADE_IN.
	if _garage_alpha > 0.001:
		_draw_garage(sz)

	# Snow — only while garage_alpha > 0.
	if _garage_alpha > 0.1:
		_draw_snow(sz)

	# Stage-specific text.
	match _stage:
		Stage.BLACK_TEXT:
			_draw_black_text(sz)
		Stage.INTRO_TEXT:
			_draw_intro_text(sz)
		Stage.STINGER:
			_draw_stinger_text(sz)


func _draw_garage(sz: Vector2) -> void:
	var alpha: float = clamp(_garage_alpha, 0.0, 1.0)
	var col := Color(1, 1, 1, alpha * 0.35)  # translucent

	if _garage_tex != null:
		# Stretched to fill the screen.
		draw_texture_rect(_garage_tex, Rect2(Vector2.ZERO, sz), false, col)
	else:
		# Fallback: a simple garage silhouette via draw_*.
		_draw_garage_primitive(sz, alpha)

	if _desk_tex != null:
		# Bench in the bottom third.
		var desk_w: float = sz.x * 0.4
		var desk_h: float = desk_w * 0.6
		var desk_pos := Vector2((sz.x - desk_w) * 0.5, sz.y * 0.62)
		draw_texture_rect(_desk_tex, Rect2(desk_pos, Vector2(desk_w, desk_h)), false,
			Color(1, 1, 1, alpha * 0.28))


func _draw_garage_primitive(sz: Vector2, alpha: float) -> void:
	# Window — translucent rectangle with a frame.
	var win_col := Color(AMBER.r, AMBER.g, AMBER.b, alpha * 0.12)
	var win_border := Color(AMBER.r, AMBER.g, AMBER.b, alpha * 0.25)
	var win_rect := Rect2(sz.x * 0.38, sz.y * 0.12, sz.x * 0.24, sz.y * 0.22)
	draw_rect(win_rect, win_col)
	draw_rect(win_rect, win_border, false, 2.0)
	# Window cross-frame.
	var wc := win_rect.get_center()
	draw_line(Vector2(wc.x, win_rect.position.y), Vector2(wc.x, win_rect.end.y),
		win_border, 1.5)
	draw_line(Vector2(win_rect.position.x, wc.y), Vector2(win_rect.end.x, wc.y),
		win_border, 1.5)
	# Bench.
	var bench_col := Color(AMBER.r, AMBER.g, AMBER.b, alpha * 0.15)
	var bench_rect := Rect2(sz.x * 0.1, sz.y * 0.65, sz.x * 0.8, sz.y * 0.06)
	draw_rect(bench_rect, bench_col)
	# Soldering iron — line on the bench.
	var sol_col := Color(AMBER.r, AMBER.g, AMBER.b, alpha * 0.4)
	draw_line(
		Vector2(sz.x * 0.35, sz.y * 0.63),
		Vector2(sz.x * 0.52, sz.y * 0.66),
		sol_col, 2.5)
	draw_circle(Vector2(sz.x * 0.52, sz.y * 0.66), 4.0,
		Color(AMBER.r, AMBER.g * 1.2, 0.0, alpha * 0.55))


func _draw_snow(sz: Vector2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1971
	for i in _snowflakes.size():
		var fx: float = _snowflakes[i].x
		var fy: float = fmod(_snowflakes[i].y + _snow_time * (0.04 + rng.randf() * 0.06), 1.0)
		var px: float = fx * sz.x
		var py: float = fy * sz.y
		var r: float = rng.randf_range(1.0, 2.5)
		var a: float = clamp(_garage_alpha * 0.6, 0.0, 0.6)
		draw_circle(Vector2(px, py), r, Color(1, 1, 1, a))


func _draw_black_text(sz: Vector2) -> void:
	var font := ThemeDB.fallback_font
	var col := Color(AMBER.r, AMBER.g, AMBER.b, _stage_alpha)
	var text := "Декабрь 1971.\nГараж в пригороде Калифорнии."
	# Split into lines.
	var lines := text.split("\n")
	var line_h: float = FONT_SIZE_MAIN + 8.0
	var total_h: float = lines.size() * line_h
	var start_y: float = sz.y * 0.42 - total_h * 0.5 + FONT_SIZE_MAIN
	for li in lines.size():
		var line_w: float = font.get_string_size(lines[li], HORIZONTAL_ALIGNMENT_LEFT,
			-1, FONT_SIZE_MAIN).x
		var lx: float = (sz.x - line_w) * 0.5
		draw_string(font, Vector2(lx, start_y + li * line_h), lines[li],
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE_MAIN, col)


func _draw_intro_text(sz: Vector2) -> void:
	if _displayed_chars <= 0:
		return
	var font := ThemeDB.fallback_font
	var visible: String = _full_intro_text.substr(0, _displayed_chars)
	var lines := visible.split("\n")
	var line_h: float = FONT_SIZE_MAIN + 10.0
	var total_h: float = 3.0 * line_h  # reserve three lines
	var start_y: float = sz.y * 0.38 - total_h * 0.5 + FONT_SIZE_MAIN
	var col := Color(AMBER.r, AMBER.g, AMBER.b, _stage_alpha)
	for li in lines.size():
		var line_w: float = font.get_string_size(lines[li], HORIZONTAL_ALIGNMENT_LEFT,
			-1, FONT_SIZE_MAIN).x
		var lx: float = (sz.x - line_w) * 0.5
		draw_string(font, Vector2(lx, start_y + li * line_h), lines[li],
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE_MAIN, col)


func _draw_stinger_text(sz: Vector2) -> void:
	var font := ThemeDB.fallback_font
	var col := Color(AMBER.r, AMBER.g, AMBER.b, _stage_alpha)
	var lines := STINGER_TEXT.split("\n")
	var line_h: float = FONT_SIZE_MAIN + 10.0
	var total_h: float = lines.size() * line_h
	var start_y: float = sz.y * 0.42 - total_h * 0.5 + FONT_SIZE_MAIN
	for li in lines.size():
		var line_w: float = font.get_string_size(lines[li], HORIZONTAL_ALIGNMENT_LEFT,
			-1, FONT_SIZE_MAIN).x
		var lx: float = (sz.x - line_w) * 0.5
		draw_string(font, Vector2(lx, start_y + li * line_h), lines[li],
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE_MAIN, col)


# ─── PROCESS ──────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	# Snow drifts whenever garage_alpha > 0.
	if _garage_alpha > 0.01:
		_snow_time += delta
		queue_redraw()

	# Typewriter.
	if _stage == Stage.INTRO_TEXT and _displayed_chars < _full_intro_text.length():
		_typewriter_timer += delta
		var chars_to_show: int = int(_typewriter_timer / TYPEWRITER_SPEED)
		if chars_to_show > _displayed_chars:
			_displayed_chars = min(chars_to_show, _full_intro_text.length())
			queue_redraw()
			# Enable the forward button as soon as the full text is visible.
			if _displayed_chars >= _full_intro_text.length() and _next_btn != null:
				_next_btn.visible = true


# ─── STATE MACHINE ─────────────────────────────────────────────────────────────

func _enter_stage(stage: Stage) -> void:
	_stage = stage
	_hide_all_layers()
	_set_next_btn_text(stage)

	# Kill any previous tween.
	if _tween != null and _tween.is_valid():
		_tween.kill()

	match stage:
		Stage.BLACK_TEXT:
			_stage_alpha = 0.0
			_garage_alpha = 0.0
			_fade_overlay.modulate.a = 1.0
			queue_redraw()
			# Fade the text in over 0.8s, then reveal the forward button.
			_tween = create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			_tween.tween_method(_set_stage_alpha, 0.0, 1.0, 0.8)
			_tween.tween_callback(func():
				if _next_btn != null:
					_next_btn.visible = true)

		Stage.FADE_IN:
			_stage_alpha = 0.0
			if _next_btn != null:
				_next_btn.visible = false
			# Fade the garage scene in and the fade overlay out together.
			_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			_tween.set_parallel(true)
			_tween.tween_method(_set_garage_alpha, 0.0, 1.0, DURATION_FADE_IN)
			_tween.tween_property(_fade_overlay, "modulate:a", 0.0, DURATION_FADE_IN)
			_tween.set_parallel(false)
			_tween.tween_callback(func():
				_enter_stage(Stage.INTRO_TEXT))

		Stage.INTRO_TEXT:
			_stage_alpha = 1.0
			_displayed_chars = 0
			_typewriter_timer = 0.0
			# Random intro variant.
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			_full_intro_text = INTRO_VARIANTS[rng.randi() % INTRO_VARIANTS.size()]
			if _next_btn != null:
				_next_btn.visible = false  # revealed once the typewriter finishes
			queue_redraw()

		Stage.STUDIO_NAME:
			_stage_alpha = 1.0
			_displayed_chars = 0
			_full_intro_text = ""
			_input_layer = _build_studio_name_layer()
			add_child(_input_layer)
			move_child(_fade_overlay, get_child_count() - 1)
			move_child(_skip_btn, get_child_count() - 1)
			move_child(_next_btn, get_child_count() - 1)
			if _next_btn != null:
				_next_btn.visible = true
			queue_redraw()

		Stage.CONSOLE_CHOICE:
			_stage_alpha = 1.0
			_displayed_chars = 0
			_full_intro_text = ""
			_choice_layer = _build_console_choice_layer()
			add_child(_choice_layer)
			move_child(_fade_overlay, get_child_count() - 1)
			move_child(_skip_btn, get_child_count() - 1)
			move_child(_next_btn, get_child_count() - 1)
			if _next_btn != null:
				_next_btn.visible = true
			queue_redraw()

		Stage.STINGER:
			_stage_alpha = 0.0
			if _choice_layer != null:
				_choice_layer.queue_free()
				_choice_layer = null
			if _next_btn != null:
				_next_btn.visible = false
			queue_redraw()
			_tween = create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			_tween.tween_method(_set_stage_alpha, 0.0, 1.0, 0.8)
			_tween.tween_interval(DURATION_STINGER - 0.8)
			_tween.tween_callback(func():
				_enter_stage(Stage.FADE_OUT))

		Stage.FADE_OUT:
			if _skip_btn != null:
				_skip_btn.visible = false
			_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
			_tween.tween_property(_fade_overlay, "modulate:a", 1.0, DURATION_FADE_OUT)
			_tween.tween_callback(func():
				_enter_stage(Stage.EXIT))

		Stage.EXIT:
			_collect_results()
			prologue_completed.emit(_studio_name_result, _console_choice_result)
			queue_free()


func _hide_all_layers() -> void:
	# Remove from tree immediately so the next stage does not overlap.
	if _text_layer != null and is_instance_valid(_text_layer):
		if _text_layer.is_inside_tree():
			remove_child(_text_layer)
		_text_layer.queue_free()
		_text_layer = null
	if _input_layer != null and is_instance_valid(_input_layer):
		if _input_layer.is_inside_tree():
			remove_child(_input_layer)
		_input_layer.queue_free()
		_input_layer = null
		_studio_input = null
	if _choice_layer != null and is_instance_valid(_choice_layer):
		if _choice_layer.is_inside_tree():
			remove_child(_choice_layer)
		_choice_layer.queue_free()
		_choice_layer = null
		_console_btns.clear()


func _collect_results() -> void:
	# studio_name.
	if _studio_input != null and is_instance_valid(_studio_input):
		var entered: String = _studio_input.text.strip_edges()
		if entered.length() > 0:
			_studio_name_result = entered
		else:
			_studio_name_result = "Безымянная студия"
	else:
		_studio_name_result = "Безымянная студия"
	_console_choice_result = _selected_console


# ─── Tween setters ───────────────────────────────────────────────────────────

func _set_stage_alpha(v: float) -> void:
	_stage_alpha = v
	queue_redraw()


func _set_garage_alpha(v: float) -> void:
	_garage_alpha = v
	queue_redraw()


# ─── BUILD UI LAYERS ──────────────────────────────────────────────────────────

func _build_skip_btn() -> void:
	_skip_btn = Button.new()
	_skip_btn.text = "Пропустить пролог"
	_skip_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	# Amber style with a dark backing to avoid beige-on-beige.
	var sn := StyleBoxFlat.new()
	sn.bg_color = Color(0, 0, 0, 0.55)
	sn.border_color = AMBER_DIM
	sn.set_border_width_all(1)
	sn.corner_radius_top_left     = 3
	sn.corner_radius_top_right    = 3
	sn.corner_radius_bottom_left  = 3
	sn.corner_radius_bottom_right = 3
	sn.set_content_margin_all(8.0)
	_skip_btn.add_theme_stylebox_override("normal", sn)

	var sh := StyleBoxFlat.new()
	sh.bg_color = Color(AMBER.r, AMBER.g, AMBER.b, 0.18)
	sh.border_color = AMBER
	sh.set_border_width_all(1)
	sh.corner_radius_top_left     = 3
	sh.corner_radius_top_right    = 3
	sh.corner_radius_bottom_left  = 3
	sh.corner_radius_bottom_right = 3
	sh.set_content_margin_all(8.0)
	_skip_btn.add_theme_stylebox_override("hover", sh)
	_skip_btn.add_theme_stylebox_override("pressed", sh)

	_skip_btn.add_theme_color_override("font_color",         AMBER)
	_skip_btn.add_theme_color_override("font_hover_color",   Color(1, 0.85, 0.3, 1.0))
	_skip_btn.add_theme_color_override("font_pressed_color", Color(1, 0.85, 0.3, 1.0))
	_skip_btn.add_theme_font_size_override("font_size", FONT_SIZE_SMALL)

	_skip_btn.anchor_left   = 1.0
	_skip_btn.anchor_right  = 1.0
	_skip_btn.anchor_top    = 1.0
	_skip_btn.anchor_bottom = 1.0
	_skip_btn.offset_left   = -180.0
	_skip_btn.offset_right  =  -16.0
	_skip_btn.offset_top    =  -52.0
	_skip_btn.offset_bottom =  -16.0

	_skip_btn.pressed.connect(_on_skip_pressed)
	add_child(_skip_btn)

	# "Next stage" button — bottom centre.
	_next_btn = Button.new()
	_next_btn.text = "Дальше →"
	_next_btn.visible = false
	_next_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var ns := StyleBoxFlat.new()
	ns.bg_color = Color(0, 0, 0, 0.6)
	ns.border_color = AMBER_DIM
	ns.set_border_width_all(1)
	ns.corner_radius_top_left     = 4
	ns.corner_radius_top_right    = 4
	ns.corner_radius_bottom_left  = 4
	ns.corner_radius_bottom_right = 4
	ns.set_content_margin_all(14.0)
	_next_btn.add_theme_stylebox_override("normal", ns)

	var hs := StyleBoxFlat.new()
	hs.bg_color = Color(AMBER.r, AMBER.g, AMBER.b, 0.18)
	hs.border_color = AMBER
	hs.set_border_width_all(1)
	hs.corner_radius_top_left     = 4
	hs.corner_radius_top_right    = 4
	hs.corner_radius_bottom_left  = 4
	hs.corner_radius_bottom_right = 4
	hs.set_content_margin_all(14.0)
	_next_btn.add_theme_stylebox_override("hover", hs)

	_next_btn.add_theme_color_override("font_color",       AMBER)
	_next_btn.add_theme_color_override("font_hover_color", Color(1, 0.85, 0.3, 1.0))
	_next_btn.add_theme_font_size_override("font_size", FONT_SIZE_MAIN)

	_next_btn.anchor_left   = 0.5
	_next_btn.anchor_right  = 0.5
	_next_btn.anchor_top    = 1.0
	_next_btn.anchor_bottom = 1.0
	_next_btn.offset_left   = -110.0
	_next_btn.offset_right  =  110.0
	_next_btn.offset_top    = -82.0
	_next_btn.offset_bottom = -22.0

	_next_btn.pressed.connect(_on_next_pressed)
	add_child(_next_btn)


func _set_next_btn_text(stage: Stage) -> void:
	if _next_btn == null:
		return
	match stage:
		Stage.BLACK_TEXT:
			_next_btn.text = "Дальше →"
		Stage.INTRO_TEXT:
			_next_btn.text = "Продолжить →"
		Stage.STUDIO_NAME:
			_next_btn.text = "Утвердить имя →"
		Stage.CONSOLE_CHOICE:
			_next_btn.text = "Начать делать игру →"
		_:
			_next_btn.text = "Дальше →"


func _build_studio_name_layer() -> Control:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = MOUSE_FILTER_IGNORE

	# Prompt label.
	var lbl_prompt := Label.new()
	lbl_prompt.text = "Как назовёшь студию?"
	lbl_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_prompt.add_theme_color_override("font_color", AMBER_DIM)
	lbl_prompt.add_theme_font_size_override("font_size", FONT_SIZE_SMALL)
	lbl_prompt.set_anchors_preset(Control.PRESET_CENTER)
	lbl_prompt.offset_top    = -90.0
	lbl_prompt.offset_bottom = -62.0
	lbl_prompt.offset_left   = -200.0
	lbl_prompt.offset_right  =  200.0
	layer.add_child(lbl_prompt)

	# LineEdit.
	_studio_input = LineEdit.new()
	_studio_input.placeholder_text = "Название студии (до 24 симв.)"
	_studio_input.max_length = 24
	_studio_input.caret_blink = true
	_studio_input.caret_blink_interval = 0.55

	# LineEdit style — explicit StyleBox so it does not look like a default
	# system widget against the warm-paper UI.
	var le_style := StyleBoxFlat.new()
	le_style.bg_color = Color(0.05, 0.025, 0.0, 0.85)
	le_style.border_color = AMBER_DIM
	le_style.set_border_width_all(1)
	le_style.corner_radius_top_left     = 3
	le_style.corner_radius_top_right    = 3
	le_style.corner_radius_bottom_left  = 3
	le_style.corner_radius_bottom_right = 3
	le_style.set_content_margin_all(10.0)
	_studio_input.add_theme_stylebox_override("normal", le_style)

	var le_focus := StyleBoxFlat.new()
	le_focus.bg_color = Color(0.05, 0.025, 0.0, 0.95)
	le_focus.border_color = AMBER
	le_focus.set_border_width_all(2)
	le_focus.corner_radius_top_left     = 3
	le_focus.corner_radius_top_right    = 3
	le_focus.corner_radius_bottom_left  = 3
	le_focus.corner_radius_bottom_right = 3
	le_focus.set_content_margin_all(10.0)
	_studio_input.add_theme_stylebox_override("focus", le_focus)

	_studio_input.add_theme_color_override("font_color",             AMBER)
	_studio_input.add_theme_color_override("font_placeholder_color", AMBER_FAINT)
	_studio_input.add_theme_color_override("caret_color",            AMBER)
	_studio_input.add_theme_font_size_override("font_size", FONT_SIZE_MAIN)

	_studio_input.set_anchors_preset(Control.PRESET_CENTER)
	_studio_input.offset_left   = -220.0
	_studio_input.offset_right  =  220.0
	_studio_input.offset_top    =  -24.0
	_studio_input.offset_bottom =   24.0

	layer.add_child(_studio_input)
	_studio_input.call_deferred("grab_focus")

	return layer


func _build_console_choice_layer() -> Control:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = MOUSE_FILTER_IGNORE

	# Layout: prompt on top, three buttons beneath, vertically centred.
	const BTN_HEIGHT: float = 76.0
	const BTN_SPACING: float = 14.0
	const PROMPT_GAP: float = 30.0  # gap between prompt and first button
	const PROMPT_HEIGHT: float = 28.0

	var btn_count := CONSOLE_OPTIONS.size()
	var stack_height: float = BTN_HEIGHT * btn_count + BTN_SPACING * max(btn_count - 1, 0)
	var total_height: float = PROMPT_HEIGHT + PROMPT_GAP + stack_height
	var top: float = -total_height * 0.5

	# Prompt label.
	var lbl_prompt := Label.new()
	lbl_prompt.text = "На какую платформу будешь делать первую игру?"
	lbl_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_prompt.add_theme_color_override("font_color", AMBER_DIM)
	lbl_prompt.add_theme_font_size_override("font_size", FONT_SIZE_SMALL)
	lbl_prompt.set_anchors_preset(Control.PRESET_CENTER)
	lbl_prompt.offset_top    = top
	lbl_prompt.offset_bottom = top + PROMPT_HEIGHT
	lbl_prompt.offset_left   = -320.0
	lbl_prompt.offset_right  =  320.0
	layer.add_child(lbl_prompt)

	_console_btns.clear()

	# Three card-buttons with explicit spacing.
	var btn_top: float = top + PROMPT_HEIGHT + PROMPT_GAP
	for i in CONSOLE_OPTIONS.size():
		var opt: Dictionary = CONSOLE_OPTIONS[i]
		var btn := _build_choice_btn(opt.label, opt.desc, opt.key == _selected_console)
		btn.set_anchors_preset(Control.PRESET_CENTER)
		btn.offset_left   = -300.0
		btn.offset_right  =  300.0
		btn.offset_top    = btn_top + float(i) * (BTN_HEIGHT + BTN_SPACING)
		btn.offset_bottom = btn.offset_top + BTN_HEIGHT
		btn.pressed.connect(_on_console_btn_pressed.bind(i))
		layer.add_child(btn)
		_console_btns.append(btn)

	return layer


func _build_choice_btn(label_text: String, desc_text: String, selected: bool) -> Button:
	var btn := Button.new()
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.focus_mode = Control.FOCUS_ALL

	var bg_col := Color(AMBER.r, AMBER.g, AMBER.b, 0.15) if selected else Color(0, 0, 0, 0.0)
	var brd_col := AMBER if selected else AMBER_DIM

	var sn := StyleBoxFlat.new()
	sn.bg_color = bg_col
	sn.border_color = brd_col
	sn.set_border_width_all(1)
	sn.corner_radius_top_left     = 3
	sn.corner_radius_top_right    = 3
	sn.corner_radius_bottom_left  = 3
	sn.corner_radius_bottom_right = 3
	sn.set_content_margin_all(10.0)
	btn.add_theme_stylebox_override("normal", sn)

	var hs := StyleBoxFlat.new()
	hs.bg_color = Color(AMBER.r, AMBER.g, AMBER.b, 0.2)
	hs.border_color = AMBER
	hs.set_border_width_all(1)
	hs.corner_radius_top_left     = 3
	hs.corner_radius_top_right    = 3
	hs.corner_radius_bottom_left  = 3
	hs.corner_radius_bottom_right = 3
	hs.set_content_margin_all(10.0)
	btn.add_theme_stylebox_override("hover", hs)

	btn.add_theme_color_override("font_color",       AMBER if selected else AMBER_DIM)
	btn.add_theme_color_override("font_hover_color", AMBER)
	btn.add_theme_font_size_override("font_size", FONT_SIZE_MAIN)

	# Button text: label + description.
	btn.text = label_text + "\n" + desc_text
	btn.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	btn.clip_text = false
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	return btn


# ─── HANDLERS ─────────────────────────────────────────────────────────────────

func _on_next_pressed() -> void:
	if Engine.is_editor_hint():
		return
	match _stage:
		Stage.BLACK_TEXT:
			_next_btn.visible = false
			_stage_alpha = 0.0
			queue_redraw()
			_enter_stage(Stage.FADE_IN)
		Stage.INTRO_TEXT:
			# Skip the typewriter if the text is not yet fully shown.
			if _displayed_chars < _full_intro_text.length():
				_displayed_chars = _full_intro_text.length()
				queue_redraw()
			else:
				_enter_stage(Stage.STUDIO_NAME)
		Stage.STUDIO_NAME:
			_enter_stage(Stage.CONSOLE_CHOICE)
		Stage.CONSOLE_CHOICE:
			_enter_stage(Stage.STINGER)


func _on_skip_pressed() -> void:
	# Preserve whatever has been typed if we were already on STUDIO_NAME.
	_collect_results()
	# Jump to FADE_OUT.
	if _stage != Stage.FADE_OUT and _stage != Stage.EXIT:
		_enter_stage(Stage.FADE_OUT)


func _on_console_btn_pressed(idx: int) -> void:
	_selected_console = CONSOLE_OPTIONS[idx].key
	# Refresh button visuals.
	for i in _console_btns.size():
		var selected: bool = (i == idx)
		var btn: Button = _console_btns[i]
		var bg_col := Color(AMBER.r, AMBER.g, AMBER.b, 0.15) if selected else Color(0, 0, 0, 0.0)
		var brd_col := AMBER if selected else AMBER_DIM

		var sn := StyleBoxFlat.new()
		sn.bg_color = bg_col
		sn.border_color = brd_col
		sn.set_border_width_all(1)
		sn.corner_radius_top_left     = 3
		sn.corner_radius_top_right    = 3
		sn.corner_radius_bottom_left  = 3
		sn.corner_radius_bottom_right = 3
		sn.set_content_margin_all(10.0)
		btn.add_theme_stylebox_override("normal", sn)
		btn.add_theme_color_override("font_color", AMBER if selected else AMBER_DIM)


# ─── DEV HELPER ────────────────────────────────────────────────────────────────

# Dev helper — used by the dev flag to jump straight to a stage.
func dev_jump_to_stage(stage: Stage) -> void:
	_selected_console = "magnavox"
	_studio_name_result = "Dev Studio"
	# Past FADE_IN the garage must already be revealed.
	if stage == Stage.INTRO_TEXT or stage == Stage.STUDIO_NAME or stage == Stage.CONSOLE_CHOICE:
		_garage_alpha = 1.0
		if _fade_overlay != null:
			_fade_overlay.modulate.a = 0.0
	_enter_stage(stage)
