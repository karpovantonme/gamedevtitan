extends Control

# Preload for FinaleStateConst — accesses the enum without a class_name runtime lookup.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Ending: "Breaker".
# Condition: broke_ui_count >= 5 (player actively broke the UI in Layer 2).
#
# Placeholder visual: mock Godot editor.
#   - Dark editor-style background.
#   - HSplitContainer with two panels:
#       Left (Scene Tree): VBoxContainer mimics the node tree.
#       Right (Code Editor): TextEdit with typewriter-printed fake GDScript.
#         "narrator.alive = true" blinks between true / false while the player decides.
#   - "narrator.alive =" HBoxContainer at the bottom — player can "toggle" the variable.
#   - Narrator line label overlaid on top.
#
# Flow:
#   - Narrator invites the player "behind the scenes".
#   - Offers to let the player turn him off (narrator.alive = false).
#   - Player presses "false" → end_breaker_3a line.
#   - Player presses "true" / compiles → end_breaker_3b line.
#   - Auto-finish after 45 s.
#
# Duration: ~45 s.

const AUTO_FINISH_SEC: float = 45.0
const BG_PATH: String = "res://art/finale/breaker.png"
# Breathing room appended to a clip before the next beat may start.
const VOICE_TAIL_SEC: float = 1.5

# Fake GDScript lines appended one by one by the typewriter effect.
const FAKE_CODE_LINES: Array = [
	"extends Node",
	"",
	"# FinaleManager — finale controller",
	"",
	"var narrator: Narrator",
	"var player_profile: PlayerProfile",
	"",
	"func finale() -> void:",
	'\tnarrator.alive = true  # <-- here',
	'\t# [TODO: finale completion]',
	'\t_choose_ending(player_profile)',
	"",
	"func _choose_ending(p: PlayerProfile) -> void:",
	'\tif p.broke_ui_count >= 5:',
	'\t\t_play_ending("breaker")',
	'\t# ...',
]

# Time between each typed code line (typewriter effect).
const CODE_LINE_INTERVAL: float = 0.35

# Index of the "narrator.alive" line in FAKE_CODE_LINES.
const ALIVE_LINE_IDX: int = 8

var _bg: ColorRect
var _split: HSplitContainer
var _scene_tree_panel: VBoxContainer
var _code_edit: TextEdit
var _narrator_label: Label
var _edit_container: HBoxContainer
var _btn_false: Button
var _btn_compile: Button
var _status_label: Label
var _fade_overlay: ColorRect

var _elapsed: float = 0.0
var _answered: bool = false
var _finished: bool = false
var _code_built: String = ""
var _alive_value: String = "true"
var _typewriter_line: int = 0
var _typewriter_timer: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_start_ending_sequence()


func _process(delta: float) -> void:
	if _finished:
		return
	_last_delta = delta
	_elapsed += delta

	# Auto-finish.
	if _elapsed >= AUTO_FINISH_SEC:
		_trigger_finish()
		return

	# Typewriter: append one code line at a time.
	if _typewriter_line < FAKE_CODE_LINES.size():
		_typewriter_timer += delta
		if _typewriter_timer >= CODE_LINE_INTERVAL:
			_typewriter_timer = 0.0
			_code_built += FAKE_CODE_LINES[_typewriter_line] + "\n"
			_code_edit.text = _code_built
			_code_edit.scroll_vertical = _code_edit.get_line_count()
			_typewriter_line += 1
			# Once we pass the narrator.alive line — start blinking.
			if _typewriter_line > ALIVE_LINE_IDX:
				_start_alive_blink()

	_update_alive_line()


# --- UI ---

func _build_ui() -> void:
	# Background: real PNG when available, dark editor-style fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		# Dark semi-transparent overlay keeps the mock-editor UI readable.
		_bg = ColorRect.new()
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(0.0, 0.0, 0.0, 0.65)
		add_child(_bg)
	else:
		_bg = ColorRect.new()
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(0.12, 0.12, 0.14, 1.0)
		add_child(_bg)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", 0)
	add_child(vbox)

	# SplitContainer (editor).
	_split = HSplitContainer.new()
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.split_offset = 220
	vbox.add_child(_split)

	# === Left panel — Scene Tree ===
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(220.0, 0.0)
	_split.add_child(left_panel)

	var left_vbox := VBoxContainer.new()
	left_panel.add_child(left_vbox)

	var tree_header := Label.new()
	tree_header.text = "  Scene Tree"
	tree_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0, 0.9))
	tree_header.add_theme_font_size_override("font_size", 12)
	left_vbox.add_child(tree_header)

	var sep := HSeparator.new()
	left_vbox.add_child(sep)

	_scene_tree_panel = VBoxContainer.new()
	_scene_tree_panel.add_theme_constant_override("separation", 2)
	left_vbox.add_child(_scene_tree_panel)

	# Simulated scene tree nodes.
	var tree_items: Array = [
		{"indent": 0, "name": "Main"},
		{"indent": 1, "name": "FinaleManager"},
		{"indent": 2, "name": "Narrator"},
		{"indent": 2, "name": "Player"},
		{"indent": 1, "name": "StudioScene"},
		{"indent": 2, "name": "Cat"},
	]
	for item in tree_items:
		var item_label := Label.new()
		item_label.text = "  ".repeat(item["indent"] + 1) + "o " + item["name"]
		item_label.add_theme_font_size_override("font_size", 11)
		item_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85, 0.8))
		_scene_tree_panel.add_child(item_label)

	# === Right panel — Code editor ===
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.add_child(right_panel)

	var right_vbox := VBoxContainer.new()
	right_panel.add_child(right_vbox)

	var code_header := Label.new()
	code_header.text = "  finale_manager.gd"
	code_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0, 0.9))
	code_header.add_theme_font_size_override("font_size", 12)
	right_vbox.add_child(code_header)

	var sep2 := HSeparator.new()
	right_vbox.add_child(sep2)

	_code_edit = TextEdit.new()
	_code_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_code_edit.editable = false
	_code_edit.syntax_highlighter = null
	_code_edit.add_theme_color_override("font_color", Color(0.9, 0.9, 0.8, 0.9))
	_code_edit.add_theme_color_override("background_color", Color(0.08, 0.08, 0.10, 1.0))
	_code_edit.add_theme_font_size_override("font_size", 13)
	right_vbox.add_child(_code_edit)

	# === Bottom bar — narrator.alive control ===
	_edit_container = HBoxContainer.new()
	_edit_container.custom_minimum_size = Vector2(0.0, 48.0)
	_edit_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_edit_container.add_theme_constant_override("separation", 12)
	_edit_container.modulate = Color(1.0, 1.0, 1.0, 0.0)
	vbox.add_child(_edit_container)

	var prompt_lbl := Label.new()
	prompt_lbl.text = "narrator.alive ="
	prompt_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.6, 0.9))
	_edit_container.add_child(prompt_lbl)

	_btn_compile = Button.new()
	_btn_compile.text = "true"
	_btn_compile.custom_minimum_size = Vector2(90.0, 32.0)
	_btn_compile.pressed.connect(_on_set_true)
	_edit_container.add_child(_btn_compile)

	_btn_false = Button.new()
	_btn_false.text = "false"
	_btn_false.custom_minimum_size = Vector2(90.0, 32.0)
	_btn_false.pressed.connect(_on_set_false)
	_edit_container.add_child(_btn_false)

	# Status label — shows the result of the player's action.
	_status_label = Label.new()
	_status_label.text = ""
	_status_label.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5, 0.8))
	_status_label.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_status_label)

	_narrator_label = Label.new()
	_narrator_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_narrator_label.offset_top = 24.0
	_narrator_label.offset_bottom = 80.0
	_narrator_label.offset_left = -350.0
	_narrator_label.offset_right = 350.0
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_narrator_label.add_theme_font_size_override("font_size", 17)
	_narrator_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.8, 0.0))
	_narrator_label.text = ""
	add_child(_narrator_label)

	# Fade overlay.
	_fade_overlay = ColorRect.new()
	_fade_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	add_child(_fade_overlay)


# --- narrator.alive blink ---

var _blink_started: bool = false
var _blink_timer: float = 0.0
const BLINK_PERIOD: float = 1.8  # seconds between true / false flip
var _last_delta: float = 0.0     # delta from _process, used in _update_alive_line

func _start_alive_blink() -> void:
	if not _blink_started:
		_blink_started = true


func _update_alive_line() -> void:
	if not _blink_started or _answered:
		return
	if _typewriter_line <= ALIVE_LINE_IDX:
		return
	_blink_timer += _last_delta
	if _blink_timer >= BLINK_PERIOD:
		_blink_timer = 0.0
		_alive_value = "false" if _alive_value == "true" else "true"
		_rebuild_code_with_alive()


func _rebuild_code_with_alive() -> void:
	# Replace the narrator.alive line in _code_built with the current value.
	var lines: PackedStringArray = _code_built.split("\n")
	if ALIVE_LINE_IDX < lines.size():
		lines[ALIVE_LINE_IDX] = '\tnarrator.alive = %s  # <-- here' % _alive_value
	_code_edit.text = "\n".join(lines)


# --- Sequence ---

func _start_ending_sequence() -> void:
	_elapsed = 0.0
	_answered = false
	_finished = false
	_typewriter_line = 0
	_typewriter_timer = 0.0
	_code_built = ""
	_alive_value = "true"
	_blink_started = false
	_blink_timer = 0.0

	var tw := create_tween()
	tw.tween_interval(1.0)
	tw.tween_callback(_play_step_1)


func _play_step_1() -> void:
	_show_narrator_key("end_breaker_1")
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_breaker_1", true)
	var tw := create_tween()
	tw.tween_interval(_beat_delay("end_breaker_1", 6.0))
	tw.tween_callback(_play_step_2)


func _play_step_2() -> void:
	_show_narrator_key("end_breaker_2")
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_breaker_2", true)
	# Reveal the narrator.alive control.
	var tw := create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(_edit_container, "modulate", Color.WHITE, 0.8)


func _on_set_false() -> void:
	if _answered or _finished:
		return
	_answered = true
	_alive_value = "false"
	_rebuild_code_with_alive()
	_hide_edit_ui()
	_status_label.text = "  // narrator.alive = false → [compile ok]"
	_show_narrator_key("end_breaker_3a")
	# Switched-off branch — 3a recording ("you can turn me off, but I'm already here").
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_breaker_3a", true)
	var tw := create_tween()
	tw.tween_interval(_beat_delay("end_breaker_3a", 10.0))
	tw.tween_callback(_trigger_finish)


func _on_set_true() -> void:
	if _answered or _finished:
		return
	_answered = true
	_alive_value = "true"
	_rebuild_code_with_alive()
	_hide_edit_ui()
	_status_label.text = "  // Compiling… [OK] narrator.alive retained"
	_show_narrator_key("end_breaker_3b")
	# Compiled / kept-alive branch — 3b recording ("brave; you made me alive").
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react("end_breaker_3b", true)
	var tw := create_tween()
	tw.tween_interval(_beat_delay("end_breaker_3b", 10.0))
	tw.tween_callback(_trigger_finish)


func _hide_edit_ui() -> void:
	var tw := create_tween()
	tw.tween_property(_edit_container, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.4)


func _show_narrator_text(text: String) -> void:
	_narrator_label.text = text
	var tw := create_tween()
	tw.tween_property(_narrator_label, "modulate", Color(1.0, 0.95, 0.8, 1.0), 0.5)
	tw.tween_interval(5.0)
	tw.tween_property(_narrator_label, "modulate", Color(1.0, 0.95, 0.8, 0.5), 1.0)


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
	var tw := create_tween()
	tw.tween_property(_fade_overlay, "color", Color(0.0, 0.0, 0.0, 1.0), 2.0)
	tw.tween_callback(_on_finish)


func _on_finish() -> void:
	FinaleManager.complete_ending(FinaleStateConst.Ending.BREAKER)
