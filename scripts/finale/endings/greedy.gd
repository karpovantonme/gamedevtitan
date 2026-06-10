extends Control

# Preload for FinaleStateConst — accesses the enum without a class_name runtime lookup.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")
# Sand mini-game scene played after the 60-second auto-cinematic regression.
const SandMinigameScript = preload("res://scripts/finale/sand_minigame.gd")

# Ending: "Greedy".
# Condition: bankruptcy_history == true OR money < 0
# (FinaleManager.choose_ending → GREEDY).
#
# Visual:
#   - ColorRect fades from grey to black over the ending duration.
#   - Era labels regress from Era 9 back to Era 1 every 5 seconds.
#   - Final frame shows an ASCII abacus label.
#   - 4 Narrator beats (end_greedy_1..4) at fixed timings; copy comes from
#     Narrator.text_of(), no local duplicates.
#   - Negative legacy text from _level_3_data.
#   - Duration: 60 seconds (stretched if clips need room), then sand mini-game (~30 s).

const ENDING_DURATION_SEC: float = 60.0
# Breathing room appended to a clip before the next beat may start.
const VOICE_TAIL_SEC: float = 1.5
const BG_START_COLOR: Color = Color(0.55, 0.55, 0.55, 1.0)
const BG_END_COLOR: Color = Color(0.0, 0.0, 0.0, 1.0)
const BG_PATH: String = "res://art/finale/greedy.png"
# Player-facing era regression labels — untouched.
const ERA_LABELS: Array = [
	"Эра 9: Распределённые миры",
	"Эра 8: Облачные платформы",
	"Эра 7: Мобильный рынок",
	"Эра 6: HD-консоли",
	"Эра 5: Первые 3D",
	"Эра 4: 16-битные хиты",
	"Эра 3: 8-битная классика",
	"Эра 2: Аркадный бум",
	"Эра 1: Рассвет",
	"",  # abacus reveal
]

@onready var _bg: ColorRect = $BG
@onready var _era_label: Label = $VBox/EraLabel
@onready var _narrator_label: Label = $VBox/NarratorLabel
@onready var _abacus_label: Label = $VBox/AbacusLabel
@onready var _legacy_label: Label = $VBox/LegacyLabel

var _elapsed: float = 0.0
var _era_tick: float = 0.0
var _era_index: int = 0
var _sequence_done: bool = false
# Guard so the mini-game is spawned exactly once; ending completion is gated on its signal.
var _minigame_spawned: bool = false
var _minigame: Control = null

# Absolute timings (seconds from start) at which each beat fires.
var _narrator_timings: Array[float] = [2.0, 18.0, 50.0, 56.0]
var _narrator_fired: Array[bool] = [false, false, false, false]
var _narrator_keys: Array[String] = [
	"end_greedy_1", "end_greedy_2", "end_greedy_3", "end_greedy_4"
]
var _duration_sec: float = ENDING_DURATION_SEC


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_ui()
	_load_legacy_text()
	_apply_voice_pacing()
	_start_bg_tween()


func _process(delta: float) -> void:
	_elapsed += delta
	_era_tick += delta

	# Advance era regression one step every 5 seconds.
	if _era_tick >= 5.0 and _era_index < ERA_LABELS.size():
		_era_tick = 0.0
		_era_label.text = ERA_LABELS[_era_index]
		_era_index += 1
		if _era_index >= ERA_LABELS.size():
			_show_abacus()

	# Fire narrator lines at their scheduled timings.
	for i in range(_narrator_timings.size()):
		if not _narrator_fired[i] and _elapsed >= _narrator_timings[i]:
			_narrator_fired[i] = true
			_show_narrator_line(i)
			_narrator_react(_narrator_keys[i])

	# After the auto-cinematic ends, hand off to the sand mini-game rather than
	# completing the ending immediately — completion fires on minigame_finished.
	if not _sequence_done and _elapsed >= _duration_sec:
		_sequence_done = true
		_spawn_sand_minigame()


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
	# Background: real PNG under the darkening overlay, ColorRect fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		move_child(tex, 0)
		# Start transparent — Tween darkens it to opaque black over ENDING_DURATION_SEC.
		_bg.color = Color(0.0, 0.0, 0.0, 0.0)
	else:
		_bg.color = BG_START_COLOR

	_era_label.text = ERA_LABELS[0]
	_era_index = 1
	_era_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_era_label.add_theme_font_size_override("font_size", 18)
	_era_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8, 1.0))

	_narrator_label.text = ""
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_narrator_label.add_theme_font_size_override("font_size", 18)
	_narrator_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.85, 1.0))

	_abacus_label.text = ""
	_abacus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_abacus_label.add_theme_font_size_override("font_size", 24)
	_abacus_label.add_theme_color_override("font_color", Color(0.7, 0.6, 0.4, 1.0))
	_abacus_label.visible = false

	_legacy_label.text = ""
	_legacy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_legacy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legacy_label.add_theme_font_size_override("font_size", 13)
	_legacy_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5, 0.8))
	_legacy_label.visible = false


func _load_legacy_text() -> void:
	# FinaleManager is a static class_name service — call it directly; the old
	# Engine.has_singleton guard was always false, so the real legacy text
	# never reached the player.
	_legacy_label.text = FinaleManager.get_legacy_level_3_for_branch("negative")


func _start_bg_tween() -> void:
	var tw: Tween = create_tween()
	tw.set_ease(Tween.EASE_IN)
	tw.set_trans(Tween.TRANS_QUAD)
	tw.tween_property(_bg, "color", BG_END_COLOR, _duration_sec)


func _show_abacus() -> void:
	_abacus_label.visible = true
	_abacus_label.text = "○●○●○●○●○●  ○●○●○●○●○●  ○●○●○●○●○●\n= = = = = = = = = = =\n[счёты]"
	_legacy_label.visible = true
	var tw: Tween = create_tween()
	tw.tween_property(_legacy_label, "modulate:a", 1.0, 4.0)


func _show_narrator_line(idx: int) -> void:
	if idx < _narrator_keys.size():
		var text: String = _line_text(_narrator_keys[idx])
		if not text.is_empty():
			_narrator_label.text = text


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
	FinaleManager.complete_ending(FinaleStateConst.Ending.GREEDY)
	# Terminal ending — no "Start over" button; screen simply fades to black.


# ---------- Sand mini-game hand-off ----------

func _spawn_sand_minigame() -> void:
	if _minigame_spawned:
		return
	_minigame_spawned = true

	# Dim the auto-cinematic backdrop so the sand panel reads as the focal element.
	# The era/narrator labels have already played their last line by this point.
	if is_instance_valid(_bg):
		# The regression tween has driven _bg to BG_END_COLOR (opaque black or
		# the PNG-darkening end colour). Drop it to half alpha so the sand panel
		# sits above a recognisable silhouette rather than pure black.
		var dim_tw: Tween = create_tween()
		dim_tw.tween_property(_bg, "modulate:a", 0.5, 0.8)

	_minigame = SandMinigameScript.new()
	_minigame.name = "SandMinigame"
	add_child(_minigame)
	_minigame.minigame_finished.connect(_on_sand_minigame_finished)


func _on_sand_minigame_finished() -> void:
	_on_finish()
