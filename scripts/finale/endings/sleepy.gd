extends Control

# Preload for FinaleStateConst — accesses the enum without a class_name runtime lookup.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Ending: "Sleepy".
# Condition: default — no other ending condition triggered.
# (FinaleManager.choose_ending → SLEEPY).
#
# Placeholder visual:
#   - Semi-transparent grey ColorRect overlay fading from alpha 0.0 → 1.0 over 90 s
#     over a dark studio background rect.
#   - 3 Narrator lines (end_sleepy_1..3) at fixed timings.
#   - Legacy "decent" or "modest" text depending on completed goals from FinaleManager.
#   - Final label with placeholder text.
#   - Duration: 90 seconds.
#
# No "Start over" button — screen quietly dissolves.
#
# Voice: Narrator.react("end_sleepy_N") — empty strings until Anton records them.

const ENDING_DURATION_SEC: float = 90.0
const OVERLAY_COLOR: Color = Color(0.15, 0.15, 0.15, 1.0)  # grey overlay
const FINAL_TEXT: String = "[TODO Антон: end_sleepy_3] Многие так и не закончили эту игру. Ты — один из них. И это тоже нормально."
const BG_PATH: String = "res://art/finale/sleepy.png"

@onready var _studio_bg: ColorRect = $StudioBG
@onready var _overlay: ColorRect = $Overlay
@onready var _narrator_label: Label = $VBox/NarratorLabel
@onready var _legacy_label: Label = $VBox/LegacyLabel
@onready var _final_label: Label = $VBox/FinalLabel

var _elapsed: float = 0.0
var _sequence_done: bool = false

var _narrator_lines: Array[String] = [
	"[TODO Антон: end_sleepy_1] …",  # near-silence beat
	"",  # ~30 s pause
	FINAL_TEXT,
]
var _narrator_timings: Array[float] = [5.0, 35.0, 70.0]
var _narrator_fired: Array[bool] = [false, false, false]
var _narrator_keys: Array[String] = ["end_sleepy_1", "end_sleepy_2", "end_sleepy_3"]


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_ui()
	_load_legacy_text()
	_start_overlay_tween()


func _process(delta: float) -> void:
	_elapsed += delta

	# Fire narrator lines at their scheduled timings.
	for i in range(_narrator_timings.size()):
		if not _narrator_fired[i] and _elapsed >= _narrator_timings[i]:
			_narrator_fired[i] = true
			_show_narrator_line(i)
			_narrator_react(_narrator_keys[i])
			if i == 2:
				_show_final_text()

	if not _sequence_done and _elapsed >= ENDING_DURATION_SEC:
		_sequence_done = true
		_on_finish()


# ---------- UI builder ----------

func _build_ui() -> void:
	# Background: real PNG when available, dark rect fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		move_child(tex, 0)
		_studio_bg.color = Color(0.0, 0.0, 0.0, 0.0)  # transparent — PNG beneath
	else:
		_studio_bg.color = Color(0.18, 0.15, 0.12, 1.0)

	# Overlay alpha starts at 0 — Tween raises it to 1 over 90 s.
	_overlay.color = OVERLAY_COLOR
	_overlay.modulate.a = 0.0

	_narrator_label.text = ""
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_narrator_label.add_theme_font_size_override("font_size", 18)
	_narrator_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85, 0.9))

	_legacy_label.text = ""
	_legacy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_legacy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legacy_label.add_theme_font_size_override("font_size", 13)
	_legacy_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 0.7))
	_legacy_label.visible = false

	_final_label.text = ""
	_final_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_final_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_final_label.add_theme_font_size_override("font_size", 16)
	_final_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9, 1.0))
	_final_label.modulate.a = 0.0


func _load_legacy_text() -> void:
	# Pick between "decent" (3-4 goals) and "modest" (0-2 goals) branches.
	# SLEEPY defaults to "modest" since it's the fallback ending.
	# _count_completed_goals is a protected method on FinaleManager, so we use
	# get_legacy_level_3_for_branch() and show the modest branch by default.
	var branch: String = "default_modest"
	if Engine.has_singleton("FinaleManager") and Engine.has_singleton("GameState"):
		var decent: String = FinaleManager.get_legacy_level_3_for_branch("default_decent")
		var modest: String = FinaleManager.get_legacy_level_3_for_branch("default_modest")
		if not decent.is_empty() and not modest.is_empty():
			_legacy_label.text = modest
		else:
			_legacy_label.text = modest
	else:
		_legacy_label.text = "Студия дошла. Не громко, но дошла. " \
			+ "Где-то на ретро-форуме раз в год вспоминают одну из ваших игр — " \
			+ "там было что-то особенное в музыке. Этого достаточно. Это даже много."


func _start_overlay_tween() -> void:
	# Gradual darkening over the full 90-second ending.
	var tw: Tween = create_tween()
	tw.set_ease(Tween.EASE_IN_OUT)
	tw.set_trans(Tween.TRANS_SINE)
	tw.tween_property(_overlay, "modulate:a", 1.0, ENDING_DURATION_SEC)


func _show_narrator_line(idx: int) -> void:
	if idx < _narrator_lines.size() and not _narrator_lines[idx].is_empty():
		_narrator_label.text = _narrator_lines[idx]


func _show_final_text() -> void:
	_legacy_label.visible = true
	_final_label.text = FINAL_TEXT
	_narrator_label.text = ""
	# Fade in both the final and legacy labels together.
	var tw: Tween = create_tween()
	tw.tween_property(_final_label, "modulate:a", 1.0, 6.0)
	var tw2: Tween = create_tween()
	tw2.tween_property(_legacy_label, "modulate:a", 1.0, 8.0)


func _narrator_react(key: String) -> void:
	if Engine.has_singleton("Narrator"):
		Narrator.react(key)


# ---------- Finish ----------

func _on_finish() -> void:
	# complete_ending() is the canonical way to set ENDING_DONE — never write finale_layer directly.
	FinaleManager.complete_ending(FinaleStateConst.Ending.SLEEPY)
	_show_future_epilog_offer()
	# Sleepy ending — no restart button; screen stays black after fade.
	# Uncomment to add a restart button:
	# var btn = Button.new(); btn.text = "Начать заново"


# Non-terminal endings offer the future epilog peek.
# Sleepy fades to grey but the studio survives in spirit — coda is appropriate.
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
