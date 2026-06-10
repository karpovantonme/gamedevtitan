extends Control

# Preload for FinaleStateConst — accesses the enum without a class_name runtime lookup.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Ending: "Sleepy".
# Condition: default — no other ending condition triggered.
# (FinaleManager.choose_ending → SLEEPY).
#
# Visual:
#   - Semi-transparent grey ColorRect overlay fading from alpha 0.0 → 1.0 over 90 s
#     over a dark studio background rect.
#   - 3 Narrator beats (end_sleepy_1..3) at fixed timings; copy comes from
#     Narrator.text_of(), no local duplicates.
#   - Legacy "modest" text from FinaleManager.
#   - Duration: 90 seconds (stretched if the closing clip needs more room).
#
# No "Start over" button — screen quietly dissolves.

const ENDING_DURATION_SEC: float = 90.0
const OVERLAY_COLOR: Color = Color(0.15, 0.15, 0.15, 1.0)  # grey overlay
const BG_PATH: String = "res://art/finale/sleepy.png"
# Breathing room appended to a clip before the next beat may start.
const VOICE_TAIL_SEC: float = 1.5

@onready var _studio_bg: ColorRect = $StudioBG
@onready var _overlay: ColorRect = $Overlay
@onready var _narrator_label: Label = $VBox/NarratorLabel
@onready var _legacy_label: Label = $VBox/LegacyLabel
@onready var _final_label: Label = $VBox/FinalLabel

var _elapsed: float = 0.0
var _sequence_done: bool = false
var _duration_sec: float = ENDING_DURATION_SEC

var _narrator_timings: Array[float] = [5.0, 35.0, 70.0]
var _narrator_fired: Array[bool] = [false, false, false]
var _narrator_keys: Array[String] = ["end_sleepy_1", "end_sleepy_2", "end_sleepy_3"]


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_ui()
	_load_legacy_text()
	_apply_voice_pacing()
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

	if not _sequence_done and _elapsed >= _duration_sec:
		_sequence_done = true
		_on_finish()


# Stretch the fixed timeline so a voiced beat keeps the floor until its clip
# ends plus a breath — the shared voice player stops the running stream on
# the next react(), so a too-short gap would cut the line mid-word.
func _apply_voice_pacing() -> void:
	if Narrator == null or not Narrator.has_method("voice_length_of_key"):
		return
	var shift: float = 0.0
	for i in range(_narrator_timings.size()):
		_narrator_timings[i] += shift
		var clip_len: float = Narrator.voice_length_of_key(_narrator_keys[i])
		if clip_len <= 0.0:
			continue
		var next_at: float = _duration_sec + shift
		if i + 1 < _narrator_timings.size():
			next_at = _narrator_timings[i + 1] + shift
		var min_next: float = _narrator_timings[i] + clip_len + VOICE_TAIL_SEC
		if min_next > next_at:
			shift += min_next - next_at
	_duration_sec += shift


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

	# Overlay alpha starts at 0 — Tween raises it to 1 over the full ending.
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
	# FinaleManager is a static class_name service — call it directly; the old
	# Engine.has_singleton guard was always false, so the real legacy text
	# never reached the player.
	_legacy_label.text = FinaleManager.get_legacy_level_3_for_branch("default_modest")


func _start_overlay_tween() -> void:
	# Gradual darkening over the full ending duration.
	var tw: Tween = create_tween()
	tw.set_ease(Tween.EASE_IN_OUT)
	tw.set_trans(Tween.TRANS_SINE)
	tw.tween_property(_overlay, "modulate:a", 1.0, _duration_sec)


func _show_narrator_line(idx: int) -> void:
	if idx < _narrator_keys.size():
		var text: String = _line_text(_narrator_keys[idx])
		if not text.is_empty():
			_narrator_label.text = text


func _show_final_text() -> void:
	_legacy_label.visible = true
	_final_label.text = _line_text("end_sleepy_3")
	_narrator_label.text = ""
	# Fade in both the final and legacy labels together.
	var tw: Tween = create_tween()
	tw.tween_property(_final_label, "modulate:a", 1.0, 6.0)
	var tw2: Tween = create_tween()
	tw2.tween_property(_legacy_label, "modulate:a", 1.0, 8.0)


# Single source of narrator copy — Narrator.REACTION_MAP via text_of().
func _line_text(key: String) -> String:
	if Narrator != null and Narrator.has_method("text_of"):
		return Narrator.text_of(key)
	return ""


func _narrator_react(key: String) -> void:
	# Narrator may not be registered in headless tests — silently skip if absent.
	# force=true: ending beats must cut through both the layer guard and the
	# cooldown (narrator.gd contract — "Ending sequences use force=true").
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react(key, true)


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
